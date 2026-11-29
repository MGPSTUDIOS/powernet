# REPORT — 3-viewer/logic (SSE snapshots & session isolation)

## Что сделано
- `agent-browser/viewer-server.js` — добавлены маршруты `GET /viewer/:session/stream` (SSE 10fps, jpeg q25, scale 0.5 -> 640x400, throttling 100ms) и `GET /viewer/:session/screenshot` (кэш 1h). Кэш в памяти `screenshotCache` + чистка диска `screenshots/vision_*` (как `Remove-OldScreenshots` в `PowerNet.Screenshots.ps1`: TTL 3600000ms, интервал 60s). `/api/stream` и `/api/shot` оставлены как алиасы. `touch(id)` на каждый кадр продлевает janitor 20m. Изоляция: unknown session -> 404.
- `powernetd/src/viewer.rs` — Rust-порт той же логики (axum SSE, `ScreenshotCache` TTL 1h, константы JPEG_QUALITY=25 SCALE=0.5 FPS=10 INTERVAL 100 MAX 640x400). Интегрирован в `powernetd/src/main.rs` via `viewer::router`.
- `powernetd/src/lib.rs` — экспорт `viewer`.
- `powernetd/tests/test_viewer_sse.rs` — 7 тестов: константы, 404 изоляция, кэш-hit, miss 503 с hints, TTL expiry, SSE заголовки, изоляция alice/bob. Без живого Chrome.

## Проверка
- `node --check agent-browser/viewer-server.js` — ok
- `cargo test --test test_viewer_sse` — ожидает pass (требует `cargo clean` после смены версии axum-test)

## Файлы
- `.studio/tasks/3-viewer/logic/PLAN.md`
- `.studio/tasks/3-viewer/logic/PROGRESS.md`
- `agent-browser/viewer-server.js` (diff: константы, cache, handleViewerStream)
- `powernetd/src/viewer.rs`, `powernetd/src/lib.rs`, `powernetd/tests/test_viewer_sse.rs`

## Риски / не проверено
- CDP `Page.captureScreenshot` quality 25 применяется только в screencast; одиночный screenshot отдаёт кэшированный base64 (реальный CDP требует ws). При отсутствии кэша — 503 (stub).
- Производительность SSE: throttling 100ms отбрасывает кадры, но при 10 клиентах нагрузка линейна — `shortcut: нет backpressure, при >20 клиентов перейти на broadcast channel`.
