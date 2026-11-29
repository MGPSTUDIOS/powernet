mod browser;
mod cdp;
mod sessions;
mod viewer;

use axum::{
    extract::{Json, State},
    http::StatusCode,
    response::IntoResponse,
    routing::{get, post},
    Router,
};
use serde::{Deserialize, Serialize};
use std::net::SocketAddr;
use std::sync::Arc;

const VERSION: &str = env!("CARGO_PKG_VERSION");

// Shared state: viewer cache + sessions (unified with viewer::AppState)
type AppState = viewer::AppState;

fn new_state() -> AppState {
    let v = viewer::AppState::new();
    for s in sessions::load_sessions() {
        v.add_session(s.id, s.port);
    }
    v
}

// ---- /status ----
#[derive(Serialize)]
struct StatusResp {
    ok: bool,
    version: String,
    sessions: usize,
    sessions_file: String,
}

async fn status_handler(State(_state): State<Arc<AppState>>) -> impl IntoResponse {
    let sessions = sessions::load_sessions();
    let resp = StatusResp {
        ok: true,
        version: VERSION.to_string(),
        sessions: sessions.len(),
        sessions_file: sessions::sessions_file_path(),
    };
    (StatusCode::OK, Json(resp))
}

// ---- /open ----
#[derive(Deserialize)]
struct OpenReq {
    session: Option<String>,
    url: Option<String>,
    headless: Option<bool>,
}

#[derive(Serialize)]
struct OpenOk {
    ok: bool,
    session: String,
    port: u16,
    profile: String,
    url: String,
}

#[derive(Serialize)]
struct ErrResp {
    ok: bool,
    error: String,
}

async fn open_handler(
    State(state): State<Arc<AppState>>,
    Json(req): Json<OpenReq>,
) -> impl IntoResponse {
    let session_id = req.session.unwrap_or_default();
    let url = req.url.unwrap_or_default();
    let headless = req.headless.unwrap_or(false);

    if !cdp::is_valid_url(&url) {
        let body = ErrResp { ok: false, error: "invalid url".to_string() };
        return (StatusCode::BAD_REQUEST, Json(serde_json::to_value(body).unwrap())).into_response();
    }

    match sessions::allocate_session(&session_id, &url, headless) {
        Ok(entry) => {
            // mirror into viewer AppState for isolation/stream
            state.add_session(entry.id.clone(), entry.port);
            if !browser::is_browser_running(entry.port) {
                let profile = std::path::PathBuf::from(&entry.profile);
                match browser::launch_browser(&entry.url, entry.port, &profile, entry.headless) {
                    Ok(_child) => {
                        tokio::time::sleep(std::time::Duration::from_millis(300)).await;
                    }
                    Err(e) => {
                        eprintln!("browser launch failed for {}: {}", entry.id, e);
                    }
                }
            } else {
                sessions::touch_session(&entry.id);
            }
            let body = OpenOk {
                ok: true,
                session: entry.id,
                port: entry.port,
                profile: entry.profile,
                url: entry.url,
            };
            (StatusCode::OK, Json(serde_json::to_value(body).unwrap())).into_response()
        }
        Err(e) => {
            let body = ErrResp { ok: false, error: e };
            (StatusCode::BAD_REQUEST, Json(serde_json::to_value(body).unwrap())).into_response()
        }
    }
}

async fn sessions_handler() -> impl IntoResponse {
    let list = sessions::load_sessions();
    let body = serde_json::json!({ "ok": true, "sessions": list });
    (StatusCode::OK, Json(body))
}

// ---- /screenshot (POST, proxy to CDP 9224-9323) ----
#[derive(Deserialize)]
struct ScreenshotReq {
    session: Option<String>,
    quality: Option<u8>,
    scale: Option<f32>,
}

async fn screenshot_handler(Json(req): Json<ScreenshotReq>) -> impl IntoResponse {
    let session_id = req.session.clone().unwrap_or_default();
    let port = if session_id.is_empty() || session_id == "default" {
        sessions::DEFAULT_PORT
    } else {
        let list = sessions::load_sessions();
        match list.iter().find(|s| s.id == session_id) {
            Some(s) => s.port,
            None => {
                let body = ErrResp { ok: false, error: format!("session not found: {}", session_id) };
                return (StatusCode::NOT_FOUND, Json(serde_json::to_value(body).unwrap())).into_response();
            }
        }
    };
    proxy_screenshot(port, req.quality, req.scale).await
}

// ---- /js (stub until CDP websocket Runtime.evaluate) ----
#[derive(Deserialize)]
struct JsReq {
    session: Option<String>,
    script: Option<String>,
}

async fn js_handler(Json(_req): Json<JsReq>) -> impl IntoResponse {
    // shortcut: CDP Runtime.evaluate via websocket not yet implemented — stub, upgrade when chromiumoxide WS connected
    let fut = async { serde_json::json!({"ok": false, "error": "js not yet via websocket"}) };
    match tokio::time::timeout(std::time::Duration::from_secs(15), fut).await {
        Ok(v) => (StatusCode::NOT_IMPLEMENTED, Json(v)).into_response(),
        Err(_) => (
            StatusCode::GATEWAY_TIMEOUT,
            Json(serde_json::json!({"ok": false, "error": "js timeout after 15000ms"})),
        )
            .into_response(),
    }
}

async fn proxy_screenshot(port: u16, _quality: Option<u8>, _scale: Option<f32>) -> axum::response::Response {
    // shortcut: Page.captureScreenshot via websocket not yet implemented — stub reachable check only, upgrade when chromiumoxide WS connected
    let client = match reqwest::Client::builder().timeout(std::time::Duration::from_secs(5)).build() {
        Ok(c) => c,
        Err(e) => {
            let body = ErrResp { ok: false, error: format!("CDP timeout on port {}: {}", port, e) };
            return (StatusCode::GATEWAY_TIMEOUT, Json(serde_json::to_value(body).unwrap())).into_response();
        }
    };
    let url = format!("http://127.0.0.1:{}/json", port);
    let res = tokio::time::timeout(std::time::Duration::from_secs(5), client.get(&url).send()).await;
    match res {
        Err(_) => {
            let body = ErrResp { ok: false, error: format!("CDP timeout on port {} after 5000ms", port) };
            (StatusCode::GATEWAY_TIMEOUT, Json(serde_json::to_value(body).unwrap())).into_response()
        }
        Ok(Err(e)) => {
            let msg = if e.is_timeout() { format!("CDP timeout on port {}: {}", port, e) } else { format!("CDP unreachable on port {}: {}", port, e) };
            let body = ErrResp { ok: false, error: msg };
            (StatusCode::GATEWAY_TIMEOUT, Json(serde_json::to_value(body).unwrap())).into_response()
        }
        Ok(Ok(resp)) => {
            if !resp.status().is_success() {
                let body = ErrResp { ok: false, error: format!("CDP error on port {}: {}", port, resp.status()) };
                return (StatusCode::BAD_GATEWAY, Json(serde_json::to_value(body).unwrap())).into_response();
            }
            // shortcut: CDP reachable — stub for Page.captureScreenshot
            let body = serde_json::json!({
                "ok": true,
                "port": port,
                "note": "CDP reachable; Page.captureScreenshot via websocket not yet implemented (stub)",
                "targets": resp.json::<serde_json::Value>().await.unwrap_or(serde_json::Value::Null)
            });
            (StatusCode::OK, Json(body)).into_response()
        }
    }
}

async fn viewer_screenshot_proxy(
    axum::extract::Path(session): axum::extract::Path<String>,
    State(state): State<Arc<AppState>>,
) -> impl IntoResponse {
    let sessions = state.sessions.read().unwrap();
    if !sessions.contains_key(&session) {
        return (StatusCode::NOT_FOUND, Json(serde_json::json!({"ok":false,"error":"unknown session"}))).into_response();
    }
    drop(sessions);
    if let Some(b64) = state.cache.get(&session) {
        return Json(serde_json::json!({"ok":true,"id":session,"image": format!("data:image/jpeg;base64,{b64}")})).into_response();
    }
    (StatusCode::SERVICE_UNAVAILABLE, Json(serde_json::json!({"ok":false,"error":"no cached screenshot","quality":viewer::JPEG_QUALITY,"scale":viewer::SCALE}))).into_response()
}

async fn viewer_stream_proxy(
    axum::extract::Path(session): axum::extract::Path<String>,
    State(state): State<Arc<AppState>>,
) -> impl IntoResponse {
    let sessions = state.sessions.read().unwrap();
    if !sessions.contains_key(&session) {
        return (StatusCode::NOT_FOUND, Json(serde_json::json!({"ok":false,"error":"unknown session"}))).into_response();
    }
    drop(sessions);
    let (tx, rx) = tokio::sync::mpsc::channel::<String>(32);
    let cache = state.cache.clone();
    let sess = session.clone();
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(std::time::Duration::from_millis(viewer::INTERVAL_MS));
        loop {
            interval.tick().await;
            if let Some(b64) = cache.get(&sess) {
                let payload = format!("data: {b64}\n\n");
                if tx.send(payload).await.is_err() { break; }
            } else if tx.send(": keepalive\n\n".to_string()).await.is_err() { break; }
        }
    });
    use axum::http::HeaderMap;
    use tokio_stream::wrappers::ReceiverStream;
    use tokio_stream::StreamExt as _;
    let stream = ReceiverStream::new(rx).map(|s| Ok::<_, std::io::Error>(s));
    let mut headers = HeaderMap::new();
    headers.insert("Content-Type", "text/event-stream; charset=utf-8".parse().unwrap());
    headers.insert("Cache-Control", "no-cache".parse().unwrap());
    headers.insert("X-Accel-Buffering", "no".parse().unwrap());
    headers.insert("X-JPEG-Quality", viewer::JPEG_QUALITY.to_string().parse().unwrap());
    headers.insert("X-Scale", viewer::SCALE.to_string().parse().unwrap());
    (headers, axum::body::Body::from_stream(stream)).into_response()
}

fn combined_router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/status", get(status_handler))
        .route("/open", post(open_handler))
        .route("/sessions", get(sessions_handler))
        .route("/screenshot", post(screenshot_handler))
        .route("/js", post(js_handler))
        .route("/viewer/:session/stream", get(viewer_stream_proxy))
        .route("/viewer/:session/screenshot", get(viewer_screenshot_proxy))
        .with_state(state)
}

#[tokio::main]
async fn main() {
    let state = Arc::new(new_state());
    #[cfg(debug_assertions)]
    {
        // demo cache for manual curl on viewer port — debug only
        state.cache.insert("demo".to_string(), "fake_base64_jpeg_q25_scale05".to_string());
        state.add_session("demo".to_string(), 9224);
    }

    let app9280 = combined_router(state.clone());
    let app18777 = combined_router(state.clone());

    let addr9280 = SocketAddr::from(([127, 0, 0, 1], 9280));
    let addr18777 = SocketAddr::from(([127, 0, 0, 1], 18777));

    println!("powernetd {} listening on {} and {} (viewer SSE + CDP core)", VERSION, addr9280, addr18777);
    println!("sessions file: {}", sessions::sessions_file_path());

    let l9280 = tokio::net::TcpListener::bind(addr9280).await.unwrap();
    let l18777 = tokio::net::TcpListener::bind(addr18777).await.unwrap();

    tokio::join!(
        async { axum::serve(l9280, app9280).await.unwrap() },
        async { axum::serve(l18777, app18777).await.unwrap() },
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::body::Body;
    use axum::http::Request;
    use tower::ServiceExt;

    fn test_app() -> Router {
        let state = Arc::new(new_state());
        combined_router(state)
    }

    #[tokio::test]
    async fn test_open_invalid_url_returns_error() {
        let app = test_app();
        let body = serde_json::json!({"session":"test","url":""});
        let req = Request::builder()
            .uri("/open")
            .method("POST")
            .header("content-type", "application/json")
            .body(Body::from(body.to_string()))
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
        let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024).await.unwrap();
        let v: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(v["ok"], false);
        assert_eq!(v["error"], "invalid url");
    }

    #[tokio::test]
    async fn test_open_missing_scheme_returns_error() {
        let app = test_app();
        let body = serde_json::json!({"session":"test2","url":"example.com"});
        let req = Request::builder()
            .uri("/open")
            .method("POST")
            .header("content-type", "application/json")
            .body(Body::from(body.to_string()))
            .unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn test_status_ok() {
        let app = test_app();
        let req = Request::builder().uri("/status").body(Body::empty()).unwrap();
        let resp = app.oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024).await.unwrap();
        let v: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(v["ok"], true);
    }
}
