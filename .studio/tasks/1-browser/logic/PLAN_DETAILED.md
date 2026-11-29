# 1-browser/logic — PLAN_DETAILED

> Ячейка: логика браузера (Rust `powernetd`, порты 9224-9323) | Студия MGP STUDIOS | Дата 2026-11-29

## 1. Цель ячейки
Вынести CDP-логику из `POWERNET.ps1` + `lib/*` в Rust-демон `powernetd` (бинарь `powernetd`, crate `powernet` 3.0.0).
Демон владеет сессиями, профилями `powernet_sess_*`, lifecycle браузера, CDP-прокси, атомарным `sessions.json` и отдаёт HTTP API на `127.0.0.1:9280` (+ дубль `127.0.0.1:18777` для viewer).

Вне скоупа ячейки: MCP stdio/SSE (2-mcp), вьюер SSE/screencast (3-viewer), виртуальный курсор (1-browser/ui).

## 2. Интерфейсы powernetd (факт из `powernetd/src/main.rs`)

### 2.1 `GET /status`
- **Запрос:** без тела/параметров.
- **Хендлер:** `status_handler` (`main.rs:45`) — читает `sessions::load_sessions()`, считает `len()`.
- **Ответ `200`:** `StatusResp` (`main.rs:39`)
  ```json
  { "ok": true, "version": "3.0.0", "sessions": 2, "sessions_file": "C:\\Users\\...\\AppData\\Roaming\\POWERNET\\sessions.json" }
  ```
- **Ошибок нет** (всегда 200, `ok:true`). Используется как health-check для `lib/PowerNet.Sessions.ps1` (делегирование к демону если отвечает).

### 2.2 `POST /open`
- **Тело:** `OpenReq` (`main.rs:60`) `{ "session": "agent-120000" | null, "url": "https://example.com" | null, "headless": false | null }`.
- **Валидация:** `cdp::is_valid_url` (`cdp.rs:3`) — пусто → 400, нет `://` или схема не alphanumeric/`+.-` → 400, `about:*` разрешён, остальное `rest` после `://` не пусто.
  - Ошибка: `400 { "ok": false, "error": "invalid url" }` (`main.rs:90`).
- **Аллокация:** `sessions::allocate_session(&sid, &url, headless)` (`sessions.rs:125`):
  - `sid` trim, если пусто → `agent-HHMMSS`, `default` запрещён.
  - Если `sid` уже есть → вернуть существующий (идемпотентно).
  - Иначе найти свободный порт `9224..=9323`, создать `profile_dir` (`TEMP/powernet_sess_{sid}/Default`), записать `Session {id,port,profile,url,created,touched,headless}` атомарно.
- **Запуск браузера:** `browser::is_browser_running(port)` (`browser.rs:106`, TCP connect + `GET /json/version` содержит `200`). Если не запущен → `browser::launch_browser(url, port, profile, headless)` (`browser.rs:63`, флаги `--remote-debugging-port`, `--user-data-dir`, `--headless=new` и т.д.). Ошибка запуска логируется, но не фейлит `allocate` (ленивый старт).
  - Если уже запущен → `sessions::touch_session(&id)` обновляет `touched = Utc::now().to_rfc3339`.
- **Синхронизация:** `state.viewer.add_session(id, port)` — зеркало в `viewer::AppState` для изоляции.
- **Ответ `200`:** `OpenOk` (`main.rs:67`) `{ "ok": true, "session": "agent-120000", "port": 9224, "profile": "C:\\...\\powernet_sess_agent-120000", "url": "https://example.com" }`.
- **Ошибки аллокации:** `400 { "ok": false, "error": "No free session ports." | "Session id 'default' is reserved." }`.

### 2.3 `GET /sessions`
- **Хендлер:** `sessions_handler` (`main.rs:127`) — `sessions::load_sessions()`.
- **Ответ `200`:** `{ "ok": true, "sessions": [ Session{id,port,profile,url,created,touched,headless} ] }`.
- Прямое чтение файла, без кэша.

### 2.4 `POST /screenshot`
- **Тело:** `ScreenshotReq` (`main.rs:135`) `{ "session": "agent-120000" | "default" | null, "quality": 0..100 | null, "scale": 0.1..1.0 | null }`.
- **Резолв порта:** `session` пусто/`default` → `DEFAULT_PORT=9223`, иначе поиск в `sessions.json` → `404 {ok:false, error:"session not found: ..."}`.
- **Прокси:** `proxy_screenshot(port, quality, scale)` (`main.rs:158`):
  - `reqwest::Client` timeout 5s → `GET http://127.0.0.1:{port}/json` с `tokio::time::timeout(5s)`.
  - Таймаут/недостижим → `504 GATEWAY_TIMEOUT {ok:false, error:"CDP timeout on port N after 5000ms"|"CDP unreachable ..."}`.
  - `!is_success` → `502 BAD_GATEWAY`.
  - **Сейчас заглушка:** если CDP достижим, возвращает `200 {ok:true, port, note:"CDP reachable; Page.captureScreenshot via websocket not yet implemented (stub)", targets: <json>}` — реальный `Page.captureScreenshot` через websocket ещё не подключён (ожидает `chromiumoxide`/CDP WS).
  - `quality`/`scale` пока не прокидываются в CDP (игнорируются, зарезервированы для `viewer` где `JPEG_QUALITY=25`, `SCALE=0.5`).

### 2.5 Доп. маршруты (из `viewer::router`, смёржены в `combined_router`)
- `GET /viewer/:session/stream` — SSE 10fps (из 3-viewer/logic, но уже в демоне).
- `GET /viewer/:session/screenshot` — кэш `ScreenshotCache` с TTL 1h, `404 unknown session` / `503 no cached screenshot`.

## 3. Зависимости

### 3.1 Внутренние модули (`powernetd/src/`)
| Модуль | Отвечает | Зависит от |
|---|---|---|
| `main.rs` | axum роутер на `:9280`+`:18777`, хендлеры, `AppState {viewer}` | `sessions`, `cdp`, `browser`, `viewer` |
| `sessions.rs` | `Session` struct, `sessions_file()` (`%APPDATA%/POWERNET/sessions.json` иначе `TEMP/powernet_sessions.json`), `load/save atomic (tmp unique+rename, 5 ретраев)`, `allocate/touch/get_port/profile_dir` | `chrono`, `serde`, `std::fs` |
| `cdp.rs` | `is_valid_url`, `probe_cdp(port, timeout_ms)`, `fetch_targets(port)` | `reqwest` |
| `browser.rs` | `find_browser("auto"/"edge"/"chrome")` (ProgramFiles + PATH), `launch_browser(url,port,profile,headless)`, `is_browser_running(port)` (TcpStream) | `std::process::Command`, ENV |
| `viewer.rs` | `ScreenshotCache` (TTL 3600s), `AppState {cache, sessions}`, `/viewer/*` хендлеры, константы `JPEG_QUALITY=25, SCALE=0.5, FPS=10, INTERVAL_MS=100` | `axum`, `tokio-stream` |
| `lib.rs` | реэкспорт модулей | — |

### 3.2 Внешние crate (`powernetd/Cargo.toml`)
`tokio full 1`, `axum 0.7 json`, `serde 1 derive`, `serde_json 1`, `tower 0.4`, `tower-http 0.5 cors/trace`, `futures 0.3`, `tokio-stream 0.1`, `chrono 0.4 serde`, `reqwest 0.12 json` ; dev: `axum-test 22 rc1`.

### 3.3 Файловая система / ОС
- `%APPDATA%\POWERNET\sessions.json` (Windows) / `TEMP/powernet_sessions.json` (fallback/тесты) — атомарная запись обязательна (как `lib/PowerNet.Sessions.ps1`).
- `%TEMP%\powernet_sess_{id}\Default` — профили Edge/Chrome.
- Порты `9224-9323` (браузеры), `9280` (powernetd), `18777` (viewer-дубль), `9223` default.

### 3.4 Зависимости от других ячеек
- **Потребляет:** ничего (базовый слой).
- **Отдаёт:** `GET /status|/sessions`, `POST /open|/screenshot`, файл `sessions.json` — для `1-browser/ui` (unified API), `2-mcp/logic` (MCP поверх демона), `3-viewer/logic` (стримы).
- **Обратная совместимость:** `lib/PowerNet.Sessions.ps1` делегирует к `http://127.0.0.1:9280/status` если отвечает.

## 4. Разбивка по ролям

### Планировщик (ты сейчас)
- **Делает:** этот файл (`PLAN_DETAILED.md`), актуализирует `PLAN.md` если расходится с кодом.
- **Пишет:** `PLAN_DETAILED.md` + `comms/YYYY-MM-DD-1-browser-logic-plan.md` (вопросы к другим ячейкам).
- **Критерии готовности:** интерфейсы описаны по коду (`main.rs`+`cdp/sessions/browser/viewer.rs`), зависимости и порты зафиксированы, риски названы.

### Программист
- **Вход:** `PLAN_DETAILED.md`, `TASKS.md §1-logic`, существующий `powernetd/src/*`.
- **Задачи (порядок):**
  1. Скелет `Cargo.toml`+`main/sessions/cdp/browser` — `cargo check` зелёный, `GET /status` отвечает.
  2. `POST /open` валидация (`is_valid_url`) + атомарная аллокация + `touch` + `viewer.add_session`.
  3. `GET /sessions` — чтение файла.
  4. `POST /screenshot` — таймаут 5s, не блокирует другие сессии, stub `note` пока без WS.
  5. `browser::launch_browser` — флаги stealth/headless, `find_browser` без `winreg`.
- **Файлы трогает:** `powernetd/Cargo.toml`, `powernetd/src/main.rs`, `sessions.rs`, `cdp.rs`, `browser.rs`, `lib.rs` ; не трогает `viewer.rs` сверх `AppState` зеркала.
- **Выход:** компилирующийся `cargo build`, `cargo test` проходит минимум `test_open_invalid_url_returns_error`.
- **Ponytail:** не добавлять `chromiumoxide`/WS, janitor 20мин, SSE — это другие ячейки.

### Тестировщик
- **Вход:** код программиста + `PLAN_DETAILED.md`.
- **Пишет:** `03-test.md` (логи/скрины), дополняет `powernetd/tests/test_sessions.rs`.
- **Проверки:**
  - `cargo test` — 3 теста из `main.rs` (`invalid url`, `missing scheme`, `status ok`) + интеграционный `test_sessions.rs`.
  - Ручные `curl`: `GET :9280/status`, `POST :9280/open {session,url}` (валидный/пустой/без схемы), `GET :9280/sessions`, `POST :9280/screenshot {session}` с несуществующей сессией (404) и остановленным браузером (504).
  - Проверить файл `%APPDATA%/POWERNET/sessions.json` создаётся атомарно (tmp+rename), профиль `powernet_sess_*` создаётся.
  - Скрин/логи приложить в `03-test.md`.
- **Инструменты:** `cargo test -- --nocapture`, `curl`/`Invoke-RestMethod`, `Test-Path` для файлов.

### Оценщик
- **Вход:** `01-plan.md`+`02-impl.md`+`03-test.md` + код.
- **Пишет:** `04-review.md` — оценка + что переделать.
- **Ищет:**
  - Оверинжиниринг (лишние crate, абстракции, опции): напр. `which`/`find_browser` без `winreg` — ок, не усложнять.
  - Дыры: `sessions.json` гонка (tmp+rename ок?), `is_browser_running` даёт false-positive (TcpStream без HTTP 200), `screenshot` игнорирует `quality/scale` — задокументировать как `shortcut`.
  - Что удалить: дубли роутов `:9280`/`:18777`, demo-кэш `fake_base64_jpeg_q25_scale05` из `main.rs:210`.
  - Безопасность: порты только `127.0.0.1`, нет CORS шире, нет секретов в логах.
- **Выход:** `APPROVED` или `FIX: ...` с конкретными строками (`main.rs:210`, `browser.rs:106`).

## 5. Порядок запуска и артефакты
1. Планировщик → `PLAN_DETAILED.md` (этот файл) параллельно с другими ячейками `01-plan.md`.
2. Программист → `02-impl.md` + код.
3. Тестировщик → `03-test.md` + `cargo test`.
4. Оценщик → `04-review.md`.
5. Руководитель этапа 1 (`1-browser`) собирает `tasks/1-browser/_REPORT.md` из `ui`+`logic` ×4 и пушит строку в `ORCHESTRATOR_INBOX.md`.

## 6. Риски и `shortcut`
- `POST /screenshot` — stub (`note: Page.captureScreenshot via websocket not yet implemented`) → `shortcut: WS не подключён, upgrade когда добавим chromiumoxide/tungstenite, пока CDP проба через /json`. Риск: клиент ждёт base64, получает `targets` — задокументировать.
- `is_browser_running` — sync TcpStream, `probe_cdp` — async reqwest → два пути проверки; возможен race при быстром `POST /open` ×2 на один `sid` (idempotent ок, но порт может дважды аллоцироваться) — решается атомарным `save_sessions`.
- Headless `false` не стартует из shell (известно из `TASKS.md`) — обход через `headless:true` по умолчанию, фикс в `browser.rs` флагами `--headless=new` только при `headless==true`.
- Janitor 20мин пока только в `viewer-server.js`, в демоне нет — `shortcut: janitor вынести в powernetd позже, пока ручной kill`.
- `sessions.json` в `%APPDATA%` vs `TEMP` — тесты пишут в TEMP, прод в APPDATA; не смешивать.

## 7. Чек-лист планировщика
- [x] Прочитан `powernetd/src/main.rs` (285 строк), `sessions.rs` (184), `cdp.rs` (71), `viewer.rs` (163), `browser.rs` (130), `Cargo.toml`, `.studio/TASKS.md`, `ROLES.md`, `tasks/1-browser/logic/PLAN.md`
- [x] Интерфейсы зафиксированы по коду (статусы, тела, ошибки)
- [x] Зависимости внутренние/внешние/файловые перечислены
- [x] Роли разбиты с входами/выходами/файлами
- [ ] `comms/` тред создан (если нужны вопросы к 1-ui/2-mcp/3-viewer)

> Только файлы. Код не трогал.
