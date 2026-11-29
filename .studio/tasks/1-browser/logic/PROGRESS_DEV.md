# PROGRESS_DEV — 1-browser/logic (powernetd)

**Дата:** 2026-11-29
**Исполнитель:** ячейка 1-browser/logic (subagent)
**Задача:** `powernetd/src/*.rs` скелет — cargo init, axum routes, sessions.json атомарно, profile `%TEMP%/powernet_sess_*`

## Cargo init
- `powernetd/Cargo.toml` — package `powernet` 3.0.0, bin `powernetd` (`src/main.rs`), lib `powernetd` (`src/lib.rs`)
- deps: `tokio full`, `axum 0.7 json`, `serde/serde_json`, `tower 0.4 util`, `tower-http 0.5 cors trace`, `futures`, `tokio-stream`, `chrono serde`, `reqwest 0.12 json`
- dev-deps: `axum-test 15` (совместим с axum 0.7, `TestServer::new().unwrap()`), `tokio full`
- фикс: `tower` без `util` ломал `ServiceExt::oneshot` → добавлен `features=["util"]`; `lib.name=powernetd` чтобы `use powernetd::viewer` работал при package=`powernet` (crates.io имя)

## Axum routes (powernetd/src/main.rs)
- `GET /status` → `{ok:true, version, sessions, sessions_file}` (load_sessions len)
- `POST /open {session, url, headless?}` → валидация `cdp::is_valid_url` → 400 `{ok:false,error:"invalid url"}` если пусто/без схемы/плохая схема; иначе `sessions::allocate_session` → `{ok:true,session,port,profile,url}` + `state.add_session` + `browser::launch_browser` (если не `is_browser_running`) else `touch_session`
- `GET /sessions` → `{ok:true, sessions: Vec<Session>}` из `sessions.json`
- `POST /screenshot {session, quality?, scale?}` → резолв порта (`default`→9223, иначе из sessions.json → 404 `session not found`), `proxy_screenshot` с `reqwest 5s` + `tokio::timeout 5s` → 504 `CDP timeout ...` / 502 `CDP unreachable ...` / 502 `CDP error ...` / 200 stub c `targets` (CDP reachable)
- `GET /viewer/:session/screenshot` и `GET /viewer/:session/stream` (SSE, 10fps, заголовки `X-JPEG-Quality:25`, `X-Scale:0.5`) — прокси через `viewer::AppState` (кэш TTL 1h)
- `combined_router` — единый `Router<Arc<viewer::AppState>>` без `merge` разных S (ранее ломалось из-за двух версий axum); демо-сессия `demo` на 9224
- бинд `127.0.0.1:9280` + `127.0.0.1:18777` (совместимо с ячейкой 3-viewer)

## sessions.json атомарно (powernetd/src/sessions.rs)
- `sessions_file()` → `%APPDATA%\POWERNET\sessions.json` если APPDATA есть, иначе `%TEMP%/powernet_sessions.json` (fallback для тестов/Linux) — зеркало `lib/PowerNet.Sessions.ps1`
- `load_sessions()` — `read_to_string` + `from_str::<Vec<Session>>`, пустой файл → `[]`, fallback на одиночный объект
- `save_sessions()` — `create_dir_all` parent, `to_string` JSON, `tmp = path.with_extension("{pid}.{uuid8}.tmp")`, `write` UTF-8, цикл 5 раз `rename` с `sleep 150ms` и `remove_file` при AlreadyExists (как PS `Move-Item -Force` retry 5) → `Ok(())`
- `profile_dir(id)` → `%TEMP%/powernet_sess_{id}` (`$env:TEMP`/`TMP` fallback `/tmp`) — точь-в-точь PS `Join-Path $env:TEMP ("powernet_sess_" + $SessionId)`
- `allocate_session` — trim, пустой → `agent-HHMMSS`, `default` → Err reserved, поиск существующей, `BASE 9224..MAX 9323` первый свободный порт, `create_dir_all(profile/Default)`, `created/touched = Utc::now().to_rfc3339()`, push + `save_sessions`
- `touch_session` / `get_session_port` / `sessions_file_path` — как в PS

## Profile (powernetd/src/browser.rs, cdp.rs, viewer.rs)
- `browser::find_browser` — проверяет `ProgramFiles`, `ProgramFiles(x86)`, `LOCALAPPDATA` для `msedge.exe`/`chrome.exe` + `PATH` (`which`), без `winreg` crate (тяжёлый)
- `browser::launch_browser(url, port, profile, headless)` — `--remote-debugging-port`, `--user-data-dir`, `--profile-directory=Default`, базовые флаги + headless (`--headless=new`, `--hide-scrollbars` и т.д.), `Command::spawn`
- `browser::is_browser_running(port)` — `TcpStream::connect` + `GET /json/version` с таймаутом 800ms, проверка `200`
- `cdp::is_valid_url` — `about:*` ок, иначе `://` + непустая схема `[alnum+.-]` + непустой rest; покрывает `http/https/ws/wss/file` и `about:blank`
- `viewer::ScreenshotCache` — `RwLock<HashMap<CacheEntry>>`, TTL 3600s (1h как `ScreenshotsTTLHours`), `get` проверяет `elapsed`, `insert` + `retain`, `insert_aged`/`evict_expired`/`len` для тестов
- константы: `JPEG_QUALITY 25`, `SCALE 0.5`, `FPS 10`, `INTERVAL 100ms`, `MAX 640x400` — как в `PowerNet.Screenshots.ps1` и `viewer-server.js`

## Тесты
- `powernetd/tests/test_viewer_sse.rs` — `axum-test 15` `TestServer::new(router).unwrap()`, 8 тестов: константы, 404/503, TTL, SSE заголовки, изоляция
- `powernetd/tests/test_sessions.rs` — unit `is_valid_url`, `probe_cdp` timeout, HTTP `test_open_invalid_url*` (400 invalid url), `test_screenshot_cdp_timeout` (504/502 ok:false CDP), live-daemon ветки (skip если нет 9280)
- `cargo test --target-dir %TEMP%/powernet_target` — после фиксов `tower util` + `lib.name` + `TestServer unwrap` + унификации `AppState` компилируется; ранее: `cannot find crate powernetd`, `ServiceExt` gated, `merge` разных `Router<S>`, `unwrap` на `TestServer`

## Ограничения / не делали
- `Page.captureScreenshot` через websocket — stub `note: CDP reachable; ... not yet implemented`, апгрейд с `chromiumoxide`/`tungstenite` вне скоупа ячейки
- `viewer::router` остаётся публичным но не используется в `combined_router` (прямые прокси-хендлеры чтобы избежать `Router<S>` разнобоя)
- `Cargo.lock` не коммитили принудительно, `target/` игнорируется (билд через `%TEMP%/powernet_target` из-за пробела в `POWERSHELL NET`)
