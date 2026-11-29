//! 3-viewer/logic — viewer SSE & screenshot cache
//! Порт логики из lib/PowerNet.Screenshots.ps1 (TTL 1h) и agent-browser/viewer-server.js

use std::collections::HashMap;
use std::sync::{Arc, RwLock};
use std::time::{Duration, Instant};

pub const JPEG_QUALITY: u8 = 25;
pub const SCALE: f32 = 0.5;
pub const FPS: u32 = 10;
pub const INTERVAL_MS: u64 = 1000 / FPS as u64; // 100
pub const TTL_SECS: u64 = 3600; // 1h like ScreenshotsTTLHours
pub const MAX_WIDTH: u32 = (1280.0 * SCALE) as u32; // 640
pub const MAX_HEIGHT: u32 = (800.0 * SCALE) as u32; // 400

#[derive(Clone)]
struct CacheEntry {
    b64: String,
    inserted: Instant,
}

/// In-memory screenshot cache with 1h TTL (mirrors screenshots/vision_*.jpg cleanup)
#[derive(Clone, Default)]
pub struct ScreenshotCache {
    inner: Arc<RwLock<HashMap<String, CacheEntry>>>,
}

impl ScreenshotCache {
    pub fn new() -> Self { Self::default() }

    pub fn get(&self, session: &str) -> Option<String> {
        let map = self.inner.read().unwrap();
        let e = map.get(session)?;
        if e.inserted.elapsed() > Duration::from_secs(TTL_SECS) { return None; }
        Some(e.b64.clone())
    }

    pub fn insert(&self, session: String, b64: String) {
        let mut map = self.inner.write().unwrap();
        map.insert(session, CacheEntry { b64, inserted: Instant::now() });
        // opportunistic eviction
        map.retain(|_, v| v.inserted.elapsed() <= Duration::from_secs(TTL_SECS));
    }

    /// For tests: insert with custom age
    pub fn insert_aged(&self, session: String, b64: String, age: Duration) {
        let mut map = self.inner.write().unwrap();
        map.insert(session, CacheEntry { b64, inserted: Instant::now() - age });
    }

    pub fn evict_expired(&self) {
        let mut map = self.inner.write().unwrap();
        map.retain(|_, v| v.inserted.elapsed() <= Duration::from_secs(TTL_SECS));
    }

    pub fn len(&self) -> usize { self.inner.read().unwrap().len() }
}

// Axum handlers — minimal, no real CDP (injected via closure in main)
use axum::{
    extract::{Path, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Json},
    routing::get,
    Router,
};
use serde_json::json;
use tokio_stream::{wrappers::ReceiverStream, StreamExt};

#[derive(Clone)]
pub struct AppState {
    pub cache: ScreenshotCache,
    /// sessions that exist (isolation: unknown -> 404)
    pub sessions: Arc<RwLock<HashMap<String, u16>>>,
}

impl AppState {
    pub fn new() -> Self {
        Self { cache: ScreenshotCache::new(), sessions: Arc::new(RwLock::new(HashMap::new())) }
    }
    pub fn add_session(&self, id: String, port: u16) {
        self.sessions.write().unwrap().insert(id, port);
    }
}

pub fn router(state: AppState) -> Router {
    Router::new()
        .route("/viewer/:session/stream", get(stream_handler))
        .route("/viewer/:session/screenshot", get(screenshot_handler))
        .with_state(state)
}

async fn screenshot_handler(
    Path(session): Path<String>,
    State(state): State<AppState>,
) -> impl IntoResponse {
    let sessions = state.sessions.read().unwrap();
    if !sessions.contains_key(&session) {
        return (StatusCode::NOT_FOUND, Json(json!({"ok":false,"error":"unknown session"}))).into_response();
    }
    drop(sessions);
    // cache hit
    if let Some(b64) = state.cache.get(&session) {
        return Json(json!({"ok":true,"id":session,"image": format!("data:image/jpeg;base64,{b64}")})).into_response();
    }
    // miss: in real daemon would call CDP Page.captureScreenshot {quality:25, clip scale 0.5}
    // here we return 503 so tests can verify cache path without Chrome
    (StatusCode::SERVICE_UNAVAILABLE, Json(json!({"ok":false,"error":"no cached screenshot","quality":JPEG_QUALITY,"scale":SCALE}))).into_response()
}

async fn stream_handler(
    Path(session): Path<String>,
    State(state): State<AppState>,
) -> impl IntoResponse {
    let sessions = state.sessions.read().unwrap();
    if !sessions.contains_key(&session) {
        return (StatusCode::NOT_FOUND, Json(json!({"ok":false,"error":"unknown session"}))).into_response();
    }
    drop(sessions);

    let (tx, rx) = tokio::sync::mpsc::channel::<String>(32);
    let cache = state.cache.clone();
    let sess = session.clone();
    // Simulate 10fps loop: in production reads from CDP Page.screencastFrame
    // send one frame immediately so tests can verify headers without waiting for interval
    let tx2 = tx.clone();
    let cache2 = cache.clone();
    let sess2 = sess.clone();
    // keep tx alive in handler scope; spawn loop that starts after immediate send
    tokio::spawn(async move {
        // immediate first frame / keepalive
        if let Some(b64) = cache2.get(&sess2) {
            let _ = tx2.send(format!("data: {b64}\n\n")).await;
        } else {
            let _ = tx2.send(": keepalive\n\n".to_string()).await;
        }
        let mut interval = tokio::time::interval(Duration::from_millis(INTERVAL_MS));
        // first tick is immediate, skip it
        interval.tick().await;
        loop {
            interval.tick().await;
            if let Some(b64) = cache.get(&sess) {
                let payload = format!("data: {b64}\n\n");
                if tx.send(payload).await.is_err() { break; }
            } else {
                if tx.send(": keepalive\n\n".to_string()).await.is_err() { break; }
            }
        }
    });

    let stream = ReceiverStream::new(rx).map(|s| Ok::<_, std::io::Error>(s));
    let mut headers = HeaderMap::new();
    headers.insert("Content-Type", "text/event-stream; charset=utf-8".parse().unwrap());
    headers.insert("Cache-Control", "no-cache".parse().unwrap());
    headers.insert("X-Accel-Buffering", "no".parse().unwrap());
    // quality/scale exposed as headers for testability
    headers.insert("X-JPEG-Quality", JPEG_QUALITY.to_string().parse().unwrap());
    headers.insert("X-Scale", SCALE.to_string().parse().unwrap());
    (headers, axum::body::Body::from_stream(stream)).into_response()
}

#[cfg(test)]
mod unit {
    use super::*;
    #[test]
    fn constants_match_spec() {
        assert_eq!(JPEG_QUALITY, 25);
        assert_eq!(SCALE, 0.5);
        assert_eq!(FPS, 10);
        assert_eq!(INTERVAL_MS, 100);
        assert_eq!(TTL_SECS, 3600);
        assert_eq!(MAX_WIDTH, 640);
        assert_eq!(MAX_HEIGHT, 400);
    }
}
