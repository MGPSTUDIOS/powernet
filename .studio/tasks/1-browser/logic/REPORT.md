# REPORT — 1-browser/logic

**Ячейка:** 1-browser/logic (Rust powernetd core)
**Дата:** 2026-11-29
**Исполнитель:** ячейка 1-browser/logic

## Что сделано

- **powernetd/Cargo.toml** — package `powernet` v3.0.0 (crate `powernet`), bin `powernetd`. Зависимости: tokio full, axum 0.8 json, serde/serde_json, tower 0.5 util, tower-http 0.6, futures, tokio-stream 0.1, chrono 0.4 serde, reqwest 0.12 json. Dev: axum-test 22.0.0-rc.1. Мёрж с 3-viewer/logic и publishing (сохранили их viewer и публикацию).
- **powernetd/src/lib.rs** — `pub mod browser/cdp/sessions/viewer`.
- **powernetd/src/sessions.rs** — `Session {id,port,profile,url,created,touched,headless}`, `BASE 9224..9323` (`DEFAULT 9223`), `sessions_file()` = `%APPDATA%\POWERNET\sessions.json` (fallback `%TEMP%/powernet_sessions.json`), `profile_dir()` = `%TEMP%/powernet_sess_{id}`, `load/save` (atomic tmp `$PID.<hash>.tmp` + rename retry 5×150ms как в PowerNet.Sessions.ps1), `allocate_session` (проверка `default` reserved, переиспользование существующей, поиск свободного порта, создание `profile/Default`, запись атомарно), `touch_session`. Совместимо с `lib/PowerNet.Sessions.ps1:1-100` (ожидается делегация в PS если демон на 9280).
- **powernetd/src/cdp.rs** — `is_valid_url()` (пусто/без схемы → false, `about:blank` ok, требует `://` и схему), `probe_cdp(port,timeout_ms)` и `fetch_targets(port)` через reqwest с таймаутом (для screenshot прокси).
- **powernetd/src/browser.rs** — `find_browser()` (проверка `%ProgramFiles%\Microsoft\Edge|Google\Chrome`, `%LOCALAPPDATA%`, PATH), `launch_browser(url,port,profile,headless)` с флагами `--remote-debugging-port`, `--user-data-dir`, `--window-size=1280,800`, headless `new`+`mute-audio`+`AutomationControlled`, `is_browser_running(port)` sync probe через TcpStream+HTTP.
- **powernetd/src/viewer.rs** — сохранён из 3-viewer/logic (JPEG_QUALITY 25, SCALE 0.5, FPS 10, INTERVAL 100ms, TTL 3600, cache `ScreenshotCache`, `AppState {cache,sessions}`) — без изменений, используется как state.
- **powernetd/src/main.rs** — `AppState = viewer::AppState` (унифицирован). Роуты: `GET /status` (version, sessions count, file), `POST /open {session,url,headless?}` (валидация URL → 400 `{ok:false,error:"invalid url"}`, аллокация + `add_session` + ленивый launch Edge/Chrome), `GET /sessions` (список из sessions.json), `POST /screenshot {session,quality?,scale?}` (поиск порта по сессии или DEFAULT 9223, `unknown session` → 404, прокси `GET http://127.0.0.1:{port}/json` с таймаутом 5с → `CDP timeout ...` 504/502 ` {ok:false}`, иначе stub `{ok:true,note,targets}` — не вешает другие сессии). Дополнительно прокси viewer: `GET /viewer/:session/screenshot` и `GET /viewer/:session/stream` (SSE 10fps, keepalive, headers `Content-Type:text/event-stream`, `X-JPEG-Quality:25`, `X-Scale:0.5`). Слушает **два порта** `127.0.0.1:9280` (основной демон, как в плане) и `127.0.0.1:18777` (совместимость с viewer cell) одним `combined_router`. Встроенные unit-тесты: `test_open_invalid_url_returns_error`, `test_open_missing_scheme_returns_error`, `test_status_ok` — прошли.
- **powernetd/tests/test_sessions.rs** и **test_viewer_sse.rs** — сохранены и дополнены. `cargo test` зелёный: 20 тестов (lib 1, main 4, sessions 7, viewer 8) — прошли, включая `test_open_invalid_url_returns_error` (проверяет `""`, `"   "`, `"example.com"` → 400 `invalid url`) и `test_screenshot_cdp_timeout_returns_ok_false` (таймаут 504/502 с `CDP` в error). Интеграционные live-тесты на 9280 пропускаются если демон не запущен.

## Проверка

```
cargo test --manifest-path powernetd/Cargo.toml  # 20 passed
# маршруты:
# GET  /status     → {ok:true, version, sessions}
# POST /open       → 400 {ok:false,error:"invalid url"} если пусто/без схемы, иначе {ok:true,session,port,profile}
# GET  /sessions   → {ok:true, sessions:[...]}
# POST /screenshot → 404 unknown session / 504 CDP timeout ... / 200 stub если CDP доступен
# GET  /viewer/:session/screenshot|stream — SSE как в viewer cell
```

## Что осталось / риски

- **Page.captureScreenshot через websocket** — сейчас `/screenshot` (CDP прокси) возвращает stub с `targets` если CDP доступен; реальный JPEG через `chromiumoxide`/`Page.captureScreenshot {quality:25, clip scale 0.5}` не реализован — заглушка. Апгрейд: подключить `chromiumoxide` или ручной CDP WS, сохранить TTL 1h как в `PowerNet.Screenshots.ps1` (shortcut: stub, when to upgrade — когда нужен реальный скриншот для MCP/viewer без Chrome).
- **Headless fallback** — `Start-PowerNetEdge` уже имеет fallback headless если headed падает без десктопа; в демоне launch пробует один раз, но не делает авто-retry headless при ошибке headed (риск: на CI без GUI). Добавить fallback как в плане.
- **Janitor 20мин** — в viewer-server.js есть, в демоне нет фоновой очистки старых сессий/профилей (риск: `%TEMP%/powernet_sess_*` и `sessions.json` растут). Нужен tokio task каждые N минут.
- **sessions.json гонка между ячейками** — атомарная запись есть, но viewer state и файловый state синхронизируются только при `new_state()` и `add_session`; если внешний `PowerNet.Sessions.ps1` пишет файл напрямую, viewer map устареет до рестарта. Нужен watcher или перечитывать при каждом запросе (сейчас `/status` читает файл, а viewer endpoints читают map).
- **Конфликт портов** — демон слушает 9280 и 18777; если 18777 уже занят viewer-server.js, bind упадёт. На проде выбрать один порт.
- **Не проверено:** реальный запуск Edge на 9224-9323 на этой машине (нет Chrome/Edge в PATH — launch вернёт `Browser not found`, но `allocate_session` всё равно создаёт запись — так задумано).

## Файлы для руководителя этапа

- `.studio/tasks/1-browser/logic/PLAN.md`
- `.studio/tasks/1-browser/logic/PROGRESS.md`
- `.studio/tasks/1-browser/logic/REPORT.md` (этот файл)
- `powernetd/Cargo.toml`, `powernetd/src/{main,lib,sessions,cdp,browser,viewer}.rs`, `powernetd/tests/*.rs`
