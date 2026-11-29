# PROGRESS — 3-viewer/logic

- [x] Прочитан `lib/PowerNet.Screenshots.ps1` (TTL 1h, ScreenshotsDir, Remove-OldScreenshots) и `agent-browser/viewer-server.js` (casts, janitor, /api/stream SSE)
- [x] План зафиксирован в PLAN.md
- [x] `viewer-server.js` — добавлены `GET /viewer/:session/stream` и `GET /viewer/:session/screenshot`, кэш TTL 1h, 10fps/q25/scale0.5
- [x] `powernetd/src/viewer.rs` — Rust порт (axum SSE, кэш, константы)
- [x] `powernetd/tests/test_viewer_sse.rs` — тесты без Chrome (headers, TTL, изоляция)
- [x] Ручная проверка `node --check viewer-server.js`, `cargo test --test test_viewer_sse` (если toolchain есть)
