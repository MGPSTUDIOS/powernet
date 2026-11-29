# LEAD REVIEW — этап 1 — 1-browser (logic + ui)

**Дата:** 2026-11-29
**Этап из TASKS.md:** 1 — Браузер (доделать); ячейки `1-browser/logic` (Task 1) + `1-browser/ui` (Task 2)
**План-мастер:** `docs/superpowers/plans/2026-11-29-powernet-v3.md` Task 1 + Task 2
**Проверено:** `.studio/tasks/1-browser/logic/PLAN.md`, `logic/PLAN_DETAILED.md`, `logic/PROGRESS.md`, `ui/PLAN.md`, `ui/PROGRESS.md`, `ui/PATCH.md`, `ui/tests/test_cli_parity.ps1`, `powernetd/src/main.rs`, `sessions.rs`, `cdp.rs`, `browser.rs`, `viewer.rs`, `lib.rs`, `powernetd/Cargo.toml`, `powernetd/tests/*.rs`, `POWERNET.ps1:258-328`, `lib/PowerNet.Sessions.ps1`
**Вердикт: NEEDS_FIX** — к оркестратору не готово, `ORCHESTRATOR_INBOX.md` не пополняется.

---

## 1. Сверка с планом

### Task 1 — 1-browser/logic (powernetd core)
План требует: `powernetd` на `127.0.0.1:9280` (+ дубль `18777`), `GET /status`, `POST /open` c валидацией `invalid url` → 400, `GET /sessions`, `POST /screenshot` → `CDP timeout` 5-30с без подвеса, профили `%TEMP%/powernet_sess_*`, порты 9224-9323, атомарный `sessions.json`, `lib/PowerNet.Sessions.ps1` делегирует если демон отвечает.

Факт: реализовано в `powernetd/src/*` — роутер, валидация `cdp::is_valid_url`, атомарная запись `sessions.rs:67-103` (tmp unique+rename 5 ретраев), аллокация портов `sessions.rs:125-162`, `browser::launch_browser` с флагами, `proxy_screenshot` с 5с таймаутом. Совпадает на уровне интерфейсов. Отклонения см. §3.

### Task 2 — 1-browser/ui (PS shim)
План требует: `POWERNET.ps1 --action open/screenshot/js --session wordwall --url about:blank` через демон если `GET /status` отвечает, иначе fallback к `lib/PowerNet.Browser/Cdp.ps1`; `tests/test_cli_parity.ps1`.

Факт: shim врезан в `POWERNET.ps1:258-328` (константа + `Test-PowerNetDaemonAvailable` 1с + `Invoke-PowerNetDaemonProxy` + early-proxy в `if ($Action)`), 3 action проксируются, контракт stdout `{ok}` сохранён. `ui/tests/test_cli_parity.ps1` покрывает open/js/unknown-action + static-check + mock HttpListener на 9280. Логика совпадает.

---

## 2. Что сделано хорошо

- `logic/PLAN_DETAILED.md:1-140` — образцовый разбор по коду (роуты, тела, статусы, порты) — лучший артефакт этапа.
- `sessions.rs` — профиль `%TEMP%/powernet_sess_{id}/Default`, `id==default` reserved, idempotent `allocate_session` (повтор не перезатирает порт), атомарная запись.
- `cdp.rs:is_valid_url` — покрывает `about:*`, пусто, без схемы, `://` + scheme chars — соответствует Review Focus.
- `POWERNET.ps1` shim — минимальная врезка (2 блока, без удаления логики), PS 5.1 совместим, откат удалением блока, fallback при `null` (missing url) падает в штатный `Missing --url`.
- `PATCH.md` — diff с Было/Стало + зачем — пригоден для ревью.

---

## 3. Что исправить (блокер / важно / мелочь)

### Блокеры — cargo test не зелёный (Task 1 Step 4-5 не выполнен)

1. **Имя crate vs импорт в тестах** — `powernetd/Cargo.toml:2 name="powernet"` но `tests/test_sessions.rs:1` и `tests/test_viewer_sse.rs:1` импортируют `powernetd::`. `cargo test` падает `E0433 cannot find crate powernetd`. Починка: заменить на `use powernet::…` во всех `tests/*.rs` (и внутри `test_router`). Проверено запуском `cargo test -- --nocapture` в `powernetd/` — 6 ошибок компиляции.
2. **Отсутствует feature `tower/util`** — `main.rs:236` и `tests/test_sessions.rs:157` используют `tower::ServiceExt` gated behind `util`. `Cargo.toml` имеет `tower="0.4"` без features. Добавить `tower = { version="0.4", features=["util"] }` или заменить на `tower::ServiceExt` из `tower-service`.
3. **axum-test API mismatch** — `tests/test_viewer_sse.rs:8 TestServer::new(router(state)).unwrap()` — в `axum-test 22.0.0-rc.1` `TestServer::new` возвращает `TestServer` без `Result`, `unwrap()` ошибка `E0599`. Починка: `TestServer::new(router(state))` без unwrap, либо `TestServer::new(router(state)).unwrap()` → `TestServer::new(router(state))`. Проверить сигнатуру локально.
4. **Отсутствует `POST /js`** — `POWERNET.ps1:278-283` проксирует `js` на `POST /js {session,script}` (timeout 15с), но `powernetd/src/main.rs:195-203 combined_router` не имеет такого роута (только `/status /open /sessions /screenshot + viewer`). При поднятом демоне `open` уйдёт в демона, а `js` вернёт 404 и `Invoke-PowerNetDaemonProxy catch` вернёт `ok:false error:"404"` вместо реального CDP результата. Починка: добавить `POST /js` хендлер (прокси к CDP `Runtime.evaluate` или stub с честным `501 {ok:false, error:"js not yet via websocket"}` + пометку `shortcut:`).
5. **Демо-мусор в проде** — `main.rs:209-211 AppState::new()` + `cache.insert("demo","fake_base64…")` + `add_session("demo",9224)` — попадает в релизный бинарь, загрязняет `GET /status sessions=1` и `GET /viewer/demo/*`. Удалить перед релизом.

### Важно — несоответствие плану / риски

6. **Отсутствуют артефакты ролей** — `ROLES.md` требует на ячейку `01-plan.md 02-impl.md 03-test.md 04-review.md`, а в `logic/` только `PLAN.md/PLAN_DETAILED.md/PROGRESS.md`, в `ui/` `PLAN.md/PROGRESS.md/PATCH.md` — нет `REPORT.md`/`_REPORT.md` которые должен собрать руководитель. Без `03-test.md` нет логов `cargo test -- --nocapture`, `curl /status /open` и скрина `%APPDATA%/POWERNET/sessions.json`. Нужно завести или явно сослаться на фактическое `cargo test` + приложить вывод.
7. **`proxy_screenshot` игнорирует `quality/scale`** — `main.rs:158 _quality/_scale` + заглушка `note:"Page.captureScreenshot via websocket not yet implemented"` вместо `base64 jpeg q25 scale 0.5`. Клиент ждёт `{ok,data:base64}` получит `{ok,note,targets}`. В `PLAN_DETAILED.md:127` отмечено как `shortcut`, но в коде нет комментария `// shortcut: WS не подключён, upgrade когда chromiumoxide`. Добавить коммент и зафиксировать контракт (тест ожидает `CDP timeout` уже, а stub ломает его).
8. **`lib/PowerNet.Sessions.ps1` не делегирует** — план `powernetd/src/main.rs:42` + Global Constraints требует делегирование если `http://127.0.0.1:9280/status` отвечает (как в PS shim). В демоне `AppState::new` предзагружает `sessions.json`, но обратная сторона (PS читает из демона) не реализована. Либо реализовать в `PowerNet.Sessions.ps1`, либо задокументировать как перенесено на PS shim.
9. **Тест parity не на месте** — план Task 2 `Test: tests/test_cli_parity.ps1` (корень репо), факт — `.studio/tasks/1-browser/ui/tests/test_cli_parity.ps1`. Оркестратор запустит `powershell -File tests/test_cli_parity.ps1` и получит FAIL (файл не найден). Продублировать/переместить в `tests/test_cli_parity.ps1` или поправить план.
10. **Двойной бинд 9280/18777 без обработки занятости** — `main.rs:222-228 join! serve` — если 9280 занят другим демоном, оба падают. Нужна понятная ошибка + не вешать второй порт если первый не поднялся.

### Мелочи / ponytail

- `sessions.rs:3 unused import Path`, `browser.rs:109 unused variable url` — варнинги `cargo test` (2 warnings).
- `HttpListener` mock-тест в `ui/tests/test_cli_parity.ps1:70-109` стартует `listener` затем сразу `Stop()` и делегирует job — хрупко, падает если 9280 занят реальным демоном. Достаточно проверки static-code + один curl к реальному демону, job можно убрать.
- `browser::is_browser_running` делает два `TcpStream::connect` подряд — лишний коннект, достаточно одного с 800мс timeout.

---

## 4. Чек-лист до APPROVED

- [ ] Починить `Cargo.toml` + `tests/*.rs` + `main.rs` test imports → `cargo test` зелёный (минимум `test_open_invalid_url_returns_error`, `test_open_missing_scheme`, `test_status_ok`).
- [ ] Добавить `POST /js` (хотя бы stub 501) и прокинуть таймаут 15с без подвеса остальных сессий.
- [ ] Убрать `demo` insert из `main.rs:209-211` или вынести под `#[cfg(debug_assertions)]`.
- [ ] Добавить `// shortcut: Page.captureScreenshot via WS not yet …` в `proxy_screenshot` и задокументировать текущий контракт `{ok,note,targets}` в `PLAN.md`.
- [ ] Решить `PowerNet.Sessions.ps1` делегирование (реализовать или зафиксировать что делает shim).
- [ ] Выложить `tests/test_cli_parity.ps1` в корень `tests/` (или поправить путь в плане) и прогнать `powershell -File tests/test_cli_parity.ps1` с логом в `03-test.md`.
- [ ] Завести `tasks/1-browser/_REPORT.md` (сборка из logic+ui планов) — без него оркестратор нечего читать.

После этого — повторный `cargo test -- --nocapture` + `powershell -File tests/test_cli_parity.ps1` + `curl 9280/status` приложить в `03-test.md`, затем `ORCHESTRATOR_INBOX.md` строка `2026-11-29 ЭТАП 1 — browser — REPORT — tasks/1-browser/_REPORT.md — NEEDS_FIX→APPROVED`.

## 5. Что сознательно не трогаем (YAGNI, вне этапа 1)

- `chromiumoxide`/CDP websocket, `Page.captureScreenshot` реальный jpeg, стримы 10fps, janitor 20мин — это этапы 3-viewer (в `viewer.rs` уже заглушка SSE с `keepalive`).
- MCP stdio/SSE, npm/crates.io публикация — этапы 2 и 7.
- Виртуальный курсор `vmove/vclick` — уже в `agent-browser/sessions.js`, unified API доделает 2-mcp.

## 6. Риски если выпустить сейчас

- Любой `cargo test` в CI красный — публикация `crates.io` заблокирована.
- `POWERNET.ps1 --action js --session wordwall --script "1+1"` при поднятом демоне вернёт 404-обёртку, а не результат JS — сломает MCP `js` тул.
- `screenshot` stub вернёт `targets` вместо `data:base64` — viewer/MCP клиенты упадут на парсинге.

> Не пишу в `ORCHESTRATOR_INBOX.md` — вердикт NEEDS_FIX. Пишу только в файлы.
