# PROGRESS_DEV — 3-viewer/logic (dev journal)

## Spec
- SSE 10fps (`VIEWER_FPS=10`, `INTERVAL 100ms`), powernetd `FPS=10 INTERVAL_MS=100`
- screenshot jpeg q25 scale 0.5 (`640x400`), Rust `JPEG_QUALITY 25 SCALE 0.5 MAX 640x400`
- TTL 1h mem+disk (`screenshots/vision_*.jpg`), eviction 60s + on write, `SCREENSHOT_TTL_MS 3600000`
- isolation: unknown session -> 404 `{ok:false, error:"unknown session"}`

## Done
- `powernetd/src/viewer.rs:1` — константы `JPEG_QUALITY 25 SCALE 0.5 FPS 10 INTERVAL_MS 100 TTL 3600 MAX 640x400`, `ScreenshotCache` (RwLock+Instant, retain expired), `AppState {cache,sessions}`, `GET /viewer/:session/stream` SSE (tokio interval 100ms + keepalive `: keepalive`, headers `Content-Type text/event-stream Cache-Control no-cache X-Accel-Buffering no X-JPEG-Quality 25 X-Scale 0.5`), `GET /viewer/:session/screenshot` (404 -> cache hit -> 503 with quality/scale), unit `constants_match_spec`
- `agent-browser/viewer-server.js:18` — `VIEWER_JPEG_QUALITY 25 VIEWER_SCALE 0.5 VIEWER_FPS 10 VIEWER_INTERVAL_MS 100 SCREENSHOT_TTL_MS 1h`, `screenshotCache Map + cacheGet/cacheSet/cleanCache` (disk `screenshots/vision_*`), `GET /viewer/:session/stream` SSE 10fps throttling (`lastSent` + `VIEWER_INTERVAL_MS`, `startScreencast` q25 640x400, `touch(id)` per frame, 404 unknown), `GET /viewer/:session/screenshot` (cache first -> `cdpScreenshot(port,25)` -> cache), `X-JPEG-Quality` path via screencast opts
- `agent-browser/sessions.js:168` — `cdpScreenshot(port, quality=25)` (was 75), `startScreencast` opts `quality/maxWidth/maxHeight` forwarded to `Page.startScreencast`
- `powernetd/src/main.rs:195` — merge `viewer::router` в оба listener 9280/18777, preload sessions
- check: `node --check viewer-server.js` ok

## Verify
- `node --check agent-browser/viewer-server.js` — pass
- `cargo test --lib -- viewer::unit` — constants/ttl/cache (без Chrome)

## Leftover
- реальный CDP `Page.captureScreenshot` scale clip + `Page.screencastFrame` в powernetd — заглушка cache (требует живого Chrome)
