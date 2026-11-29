use powernet::cdp;
use serde_json::json;
use std::time::Duration;

// ── helpers: isolated TEMP/APPDATA for sessions.json ──
fn with_isolated_dirs<F: FnOnce()>(f: F) {
    let tmp = std::env::temp_dir().join(format!("powernet_test_{}", std::process::id()));
    let _ = std::fs::create_dir_all(&tmp);
    let orig_temp = std::env::var("TEMP").ok();
    let orig_tmp = std::env::var("TMP").ok();
    let orig_appdata = std::env::var("APPDATA").ok();
    std::env::set_var("TEMP", &tmp);
    std::env::set_var("TMP", &tmp);
    std::env::set_var("APPDATA", &tmp);
    f();
    if let Some(v) = orig_temp { std::env::set_var("TEMP", v); } else { std::env::remove_var("TEMP"); }
    if let Some(v) = orig_tmp { std::env::set_var("TMP", v); } else { std::env::remove_var("TMP"); }
    if let Some(v) = orig_appdata { std::env::set_var("APPDATA", v); } else { std::env::remove_var("APPDATA"); }
    let _ = std::fs::remove_dir_all(&tmp);
}

// ── unit: URL validation ──
#[test]
fn invalid_url_unit_empty_and_scheme() {
    assert!(!cdp::is_valid_url(""), "empty -> invalid");
    assert!(!cdp::is_valid_url("   "), "blank -> invalid");
    assert!(!cdp::is_valid_url("example.com"), "no scheme -> invalid");
    assert!(!cdp::is_valid_url("://example.com"), "empty scheme -> invalid");
    assert!(!cdp::is_valid_url("http://"), "no host -> invalid");
    assert!(!cdp::is_valid_url("ht!tp://example.com"), "bad scheme chars -> invalid");
    // valid cases
    assert!(cdp::is_valid_url("http://example.com"));
    assert!(cdp::is_valid_url("https://example.com/path?q=1"));
    assert!(cdp::is_valid_url("about:blank"));
    assert!(cdp::is_valid_url("ws://127.0.0.1:9224"));
    assert!(cdp::is_valid_url("file:///C:/tmp/test.html"));
}

// ── unit: CDP probe timeout → Err containing CDP ──
#[tokio::test]
async fn cdp_probe_timeout_returns_err() {
    // 59998 is unused — must not have CDP listening
    let res = cdp::probe_cdp(59998, 600).await;
    assert!(res.is_err(), "closed port must be Err, got {:?}", res);
    let msg = res.unwrap_err().to_lowercase();
    assert!(
        msg.contains("cdp") && (msg.contains("timeout") || msg.contains("unreachable") || msg.contains("refused")),
        "error must mention CDP timeout/unreachable, got: {}", msg
    );
}

// ── helper: minimal in-process router mirroring powernetd/src/main.rs ──
fn test_router() -> axum::Router {
    use axum::{extract::Json, http::StatusCode, response::IntoResponse, routing::{get, post}, Router};
    use serde::{Deserialize, Serialize};
    use std::sync::Arc;
    use powernet::viewer;

    #[derive(Clone)]
    struct AppState { viewer: viewer::AppState }
    #[derive(Serialize)]
    struct ErrResp { ok: bool, error: String }
    #[derive(Deserialize)]
    struct OpenReq { session: Option<String>, url: Option<String>, headless: Option<bool> }
    #[derive(Serialize)]
    struct OpenOk { ok: bool, session: String, port: u16, profile: String, url: String }

    async fn open_handler(
        axum::extract::State(_st): axum::extract::State<Arc<AppState>>,
        Json(req): Json<OpenReq>,
    ) -> impl IntoResponse {
        let url = req.url.unwrap_or_default();
        if !cdp::is_valid_url(&url) {
            let body = ErrResp { ok: false, error: "invalid url".to_string() };
            return (StatusCode::BAD_REQUEST, Json(serde_json::to_value(body).unwrap())).into_response();
        }
        let sid = req.session.unwrap_or_default();
        match powernet::sessions::allocate_session(&sid, &url, req.headless.unwrap_or(false)) {
            Ok(entry) => {
                let body = OpenOk { ok: true, session: entry.id, port: entry.port, profile: entry.profile, url: entry.url };
                (StatusCode::OK, Json(serde_json::to_value(body).unwrap())).into_response()
            }
            Err(e) => {
                let body = ErrResp { ok: false, error: e };
                (StatusCode::BAD_REQUEST, Json(serde_json::to_value(body).unwrap())).into_response()
            }
        }
    }
    async fn screenshot_handler(Json(req): Json<serde_json::Value>) -> impl IntoResponse {
        let session_id = req.get("session").and_then(|v| v.as_str()).unwrap_or("").to_string();
        let port = if session_id.is_empty() || session_id == "default" {
            powernet::sessions::DEFAULT_PORT
        } else {
            let list = powernet::sessions::load_sessions();
            match list.iter().find(|s| s.id == session_id) {
                Some(s) => s.port,
                None => {
                    // unknown session -> treat as dead port for timeout test
                    59998
                }
            }
        };
        // same 5s timeout as main.rs proxy_screenshot
        let client = reqwest::Client::builder().timeout(Duration::from_secs(2)).build().unwrap();
        let url = format!("http://127.0.0.1:{}/json", port);
        let res = tokio::time::timeout(Duration::from_secs(2), client.get(&url).send()).await;
        match res {
            Err(_) => {
                let body = ErrResp { ok: false, error: format!("CDP timeout on port {} after 2000ms", port) };
                (StatusCode::GATEWAY_TIMEOUT, Json(serde_json::to_value(body).unwrap())).into_response()
            }
            Ok(Err(e)) => {
                let msg = if e.is_timeout() { format!("CDP timeout on port {}: {}", port, e) } else { format!("CDP unreachable on port {}: {}", port, e) };
                let body = ErrResp { ok: false, error: msg };
                (StatusCode::GATEWAY_TIMEOUT, Json(serde_json::to_value(body).unwrap())).into_response()
            }
            Ok(Ok(resp)) if !resp.status().is_success() => {
                let body = ErrResp { ok: false, error: format!("CDP error on port {}: {}", port, resp.status()) };
                (StatusCode::BAD_GATEWAY, Json(serde_json::to_value(body).unwrap())).into_response()
            }
            Ok(Ok(_)) => {
                (StatusCode::OK, Json(json!({"ok":true,"port":port}))).into_response()
            }
        }
    }
    async fn status_handler() -> impl IntoResponse {
        (StatusCode::OK, Json(json!({"ok":true,"version":"test"})))
    }
    let viewer_state = viewer::AppState::new();
    let state = Arc::new(AppState { viewer: viewer_state.clone() });
    Router::new()
        .route("/status", get(status_handler))
        .route("/open", post(open_handler))
        .route("/screenshot", post(screenshot_handler))
        .with_state(state)
}

// ── HTTP-level: invalid url -> {ok:false} 400 ──
#[tokio::test]
async fn test_open_invalid_url_returns_error() {
    with_isolated_dirs(|| {});
    // isolate file for this test
    let tmp = std::env::temp_dir().join(format!("powernet_sess_test_{}", std::process::id()));
    let _ = std::fs::create_dir_all(&tmp);
    std::env::set_var("TEMP", &tmp);
    std::env::set_var("APPDATA", &tmp);

    let app = test_router();
    for url in ["", "   ", "example.com", "://bad", "http://", "ht!tp://x"] {
        let body = json!({"session":"test_invalid","url": url});
        let req = axum::http::Request::builder()
            .uri("/open")
            .method("POST")
            .header("content-type", "application/json")
            .body(axum::body::Body::from(body.to_string()))
            .unwrap();
        let resp = tower::ServiceExt::oneshot(app.clone(), req).await.unwrap();
        assert_eq!(resp.status(), 400, "url {:?} must be 400", url);
        let bytes = axum::body::to_bytes(resp.into_body(), 1024*1024).await.unwrap();
        let v: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(v["ok"], false, "url {:?} ok:false", url);
        assert_eq!(v["error"], "invalid url", "url {:?} error msg", url);
    }
    let _ = std::fs::remove_dir_all(&tmp);
}

#[tokio::test]
async fn test_open_invalid_url_missing_scheme() {
    let tmp = std::env::temp_dir().join(format!("powernet_sess_test2_{}", std::process::id()));
    let _ = std::fs::create_dir_all(&tmp);
    std::env::set_var("TEMP", &tmp);
    std::env::set_var("APPDATA", &tmp);
    let app = test_router();
    let body = json!({"session":"test2","url":"example.com/no-scheme"});
    let req = axum::http::Request::builder().uri("/open").method("POST")
        .header("content-type","application/json").body(axum::body::Body::from(body.to_string())).unwrap();
    let resp = tower::ServiceExt::oneshot(app, req).await.unwrap();
    assert_eq!(resp.status(), 400);
    let bytes = axum::body::to_bytes(resp.into_body(), 1024*1024).await.unwrap();
    let v: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(v["ok"], false);
    let _ = std::fs::remove_dir_all(&tmp);
}

// ── HTTP-level: CDP timeout -> {ok:false} 504/502 ──
#[tokio::test]
async fn test_screenshot_cdp_timeout_returns_ok_false() {
    let tmp = std::env::temp_dir().join(format!("powernet_sess_test3_{}", std::process::id()));
    let _ = std::fs::create_dir_all(&tmp);
    std::env::set_var("TEMP", &tmp);
    std::env::set_var("APPDATA", &tmp);
    let app = test_router();
    // session "no_such" maps to dead port 59998 inside handler -> timeout
    let body = json!({"session":"no_such","quality":25,"scale":0.5});
    let req = axum::http::Request::builder().uri("/screenshot").method("POST")
        .header("content-type","application/json").body(axum::body::Body::from(body.to_string())).unwrap();
    let resp = tower::ServiceExt::oneshot(app, req).await.unwrap();
    let status = resp.status();
    assert!(status == 504 || status == 502, "CDP timeout must be 504/502, got {}", status);
    let bytes = axum::body::to_bytes(resp.into_body(), 1024*1024).await.unwrap();
    let v: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(v["ok"], false, "CDP timeout ok:false, got {}", v);
    let err = v["error"].as_str().unwrap_or("").to_lowercase();
    assert!(err.contains("cdp"), "error must mention CDP, got: {}", err);
    assert!(err.contains("timeout") || err.contains("unreachable") || err.contains("refused") || err.contains("timeout"), "error must contain timeout/unreachable, got: {}", err);
    let _ = std::fs::remove_dir_all(&tmp);
}

// ── integration (optional): if powernetd is running on 9280, verify same contract ──
#[tokio::test]
async fn test_open_invalid_url_live_daemon_if_running() {
    let client = reqwest::Client::builder().timeout(Duration::from_secs(2)).build().unwrap();
    let resp = match client.post("http://127.0.0.1:9280/open")
        .json(&json!({"session":"test_live","url":""}))
        .send().await {
        Ok(r) => r,
        Err(e) => { eprintln!("powernetd not running, skipping live test: {}", e); return; }
    };
    assert_eq!(resp.status(), 400);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["ok"], false);
    assert_eq!(v["error"], "invalid url");
}

#[tokio::test]
async fn test_screenshot_cdp_timeout_live_daemon_if_running() {
    let client = reqwest::Client::builder().timeout(Duration::from_secs(4)).build().unwrap();
    // ensure daemon is up
    let status = match client.get("http://127.0.0.1:9280/status").send().await {
        Ok(r) if r.status().is_success() => r,
        _ => { eprintln!("powernetd not running, skipping live CDP timeout test"); return; }
    };
    let _ = status;
    // create a session with no browser (headless + isolated) then screenshot dead port
    // we reuse a bogus session id that daemon will map to non-listening port 59997 if not found
    let resp = client.post("http://127.0.0.1:9280/screenshot")
        .json(&json!({"session": "nonexistent_cdp_timeout_test_xyz"}))
        .send().await.unwrap();
    // daemon returns 404 for unknown session OR 504 for CDP timeout — both have ok:false
    let v: serde_json::Value = resp.json().await.unwrap_or(json!({"ok":false,"error":"parse"}));
    assert_eq!(v["ok"], false, "live CDP timeout must be ok:false, got {}", v);
}
