use powernet::viewer::{AppState, router, JPEG_QUALITY, SCALE, FPS, TTL_SECS, INTERVAL_MS, MAX_WIDTH, MAX_HEIGHT};
use axum::{body::Body, http::{Request, StatusCode}};
use std::time::Duration;
use tower::ServiceExt;

async fn get(router: axum::Router, uri: &str) -> (StatusCode, axum::http::HeaderMap, serde_json::Value) {
    let req = Request::builder().uri(uri).body(Body::empty()).unwrap();
    let res = router.oneshot(req).await.unwrap();
    let status = res.status();
    let headers = res.headers().clone();
    let bytes = axum::body::to_bytes(res.into_body(), 1024*1024).await.unwrap();
    let json: serde_json::Value = if bytes.is_empty() { serde_json::Value::Null } else { serde_json::from_slice(&bytes).unwrap_or(serde_json::Value::Null) };
    (status, headers, json)
}

#[tokio::test]
async fn constants_match_spec() {
    assert_eq!(JPEG_QUALITY, 25);
    assert_eq!(SCALE, 0.5);
    assert_eq!(FPS, 10);
    assert_eq!(INTERVAL_MS, 100);
    assert_eq!(TTL_SECS, 3600);
    assert_eq!(MAX_WIDTH, 640);
    assert_eq!(MAX_HEIGHT, 400);
}

#[tokio::test]
async fn screenshot_unknown_session_404() {
    let state = AppState::new();
    state.add_session("exists".to_string(), 9224);
    let (status, _, j) = get(router(state), "/viewer/unknown/screenshot").await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(j["error"], "unknown session");
}

#[tokio::test]
async fn screenshot_cached_returns_image() {
    let state = AppState::new();
    state.add_session("sess1".to_string(), 9224);
    state.cache.insert("sess1".to_string(), "abc123".to_string());
    let (status, _, j) = get(router(state), "/viewer/sess1/screenshot").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(j["ok"], true);
    assert_eq!(j["id"], "sess1");
    assert!(j["image"].as_str().unwrap().starts_with("data:image/jpeg;base64,"));
}

#[tokio::test]
async fn screenshot_miss_returns_503_with_hints() {
    let state = AppState::new();
    state.add_session("empty".to_string(), 9224);
    let (status, _, j) = get(router(state), "/viewer/empty/screenshot").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(j["quality"], 25);
    assert_eq!(j["scale"], 0.5);
}

#[tokio::test]
async fn cache_ttl_expires_after_1h() {
    let state = AppState::new();
    state.cache.insert_aged("sessTTL".to_string(), "old".to_string(), Duration::from_secs(TTL_SECS + 1));
    assert!(state.cache.get("sessTTL").is_none());
    state.cache.evict_expired();
    assert_eq!(state.cache.len(), 0);
    state.cache.insert("sessTTL".to_string(), "fresh".to_string());
    assert_eq!(state.cache.get("sessTTL").unwrap(), "fresh");
}

#[tokio::test]
async fn stream_unknown_session_404() {
    let state = AppState::new();
    state.add_session("exists".to_string(), 9224);
    let (status, _, _) = get(router(state), "/viewer/nope/stream").await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn stream_headers_are_sse_with_quality_scale() {
    let state = AppState::new();
    state.add_session("s1".to_string(), 9224);
    state.cache.insert("s1".to_string(), "frame_q25".to_string());
    let router = router(state);
    let req = Request::builder().uri("/viewer/s1/stream").body(Body::empty()).unwrap();
    let res = router.oneshot(req).await.unwrap();
    assert_eq!(res.status(), StatusCode::OK);
    assert_eq!(res.headers().get("content-type").unwrap(), "text/event-stream; charset=utf-8");
    assert_eq!(res.headers().get("cache-control").unwrap(), "no-cache");
    assert_eq!(res.headers().get("x-jpeg-quality").unwrap(), "25");
    assert_eq!(res.headers().get("x-scale").unwrap(), "0.5");
}

#[tokio::test]
async fn session_isolation() {
    let state = AppState::new();
    state.add_session("alice".to_string(), 9224);
    state.add_session("bob".to_string(), 9225);
    state.cache.insert("alice".to_string(), "alice_frame".to_string());
    let r = router(state.clone());
    let (s1, _, j1) = get(r, "/viewer/alice/screenshot").await;
    assert_eq!(s1, StatusCode::OK);
    assert!(j1["image"].as_str().unwrap().contains("alice_frame"));
    let (s2, _, _) = get(router(state), "/viewer/bob/screenshot").await;
    assert_eq!(s2, StatusCode::SERVICE_UNAVAILABLE);
}
