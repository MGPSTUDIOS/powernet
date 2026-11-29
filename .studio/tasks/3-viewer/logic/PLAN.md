# PLAN — 3-viewer/logic (SSE snapshots & session isolation)

## Цель
Изолированные headless-сессии + стримы для человека. Дублирует TTL-логику `lib/PowerNet.Screenshots.ps1` (1h, `vision_*.jpg`) в двух слоях: Node (viewer-server) и Rust (powernetd).

## Scope (что трогаем)
- `agent-browser/viewer-server.js` — добавить `GET /viewer/:session/stream` (SSE) и `GET /viewer/:session/screenshot` c параметрами из ТЗ.
- `agent-browser/sessions.js` — переиспользуем `cdpScreenshot`, `startScreencast`, `readSessions`, `touchSession` (без новых зависимостей).
- `powernetd/src/viewer.rs` — Rust-порт той же логики (axum SSE, кэш TTL 1h, jpeg q25, scale 0.5, 10fps).
- `powernetd/Cargo.toml`, `powernetd/src/main.rs` — минимальный каркас чтобы тесты компилировались.
- `powernetd/tests/test_viewer_sse.rs` — интеграция без живого Chrome.

## API
```
GET /viewer/:session/stream      -> text/event-stream  10fps, jpeg quality 25, scale 0.5 (640x400)
GET /viewer/:session/screenshot  -> application/json { image: "data:image/jpeg;base64,..." }
     |-> кэш в памяти + на диске screenshots/  TTL 1h (как Remove-OldScreenshots)
GET /api/stream/:id , /api/shot/:id — остаются, алиасы на новые
```

## Параметры (по ТЗ)
- `quality: 25` (было 75/80)
- `scale: 0.5` -> maxWidth 640, maxHeight 400
- `fps: 10` -> интервал 100ms, throttling на сервере (отбрасываем кадры чаще 100ms)
- `TTL: 3600000ms` (1h) — чистка по интервалу 60s (как janitor) + при записи

## Изоляция сессий
- `readSessions()` — источник правды (`%APPDATA%\POWERNET\sessions.json`), port 9224-9323, profile `powernet_sess_*`.
- `touch(id)` на каждый кадр/скриншот продлевает janitor 20m.
- Неизвестная сессия -> 404 json `{ ok:false, error:'unknown session' }`.

## Риски
- CDP виснет -> timeout 5-15s, SSE шлёт `event: error`.
- Порты заняты -> `isPortAlive` перед CDP.

## Вне scope
- Resize viewport, запись сессии, SSE для MCP — backlog.
- Не добавляем зависимости (ws уже есть, axum/tokio для Rust — минимум).
