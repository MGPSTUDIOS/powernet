# 1-browser/logic — План (headless only)

> ONLY_POWERNER_HEADLESS — работа только через headless POWERNET, без окон.

**Основание:** `.studio/README.md §Ограничения (2026-11-29)` и `.studio/comms/2026-11-29-browser-removed.md` — функция открытия браузера удалена, разрешён только headless доступ через `powernetd` `127.0.0.1:9280` и `wordwall@9227` (CDP).

## Цель
Rust-демон `powernetd` на `127.0.0.1:9280`, владеющий сессиями (порты 9224-9323), профилями `%TEMP%/powernet_sess_*` и CDP-прокси. Весь доступ — только `fetch`/CDP к headless, без открытия окон.

## Интерфейсы (только headless)
- `GET http://127.0.0.1:9280/status` → `{ok:true, version, sessions}` — health-check.
- `POST http://127.0.0.1:9280/open {session, url}` → `{ok, session, port, profile, url}` или `{ok:false,error:"invalid url"}` — всегда запускает с `--headless=new`, без параметра выбора режима.
- `GET http://127.0.0.1:9280/sessions` → `{ok:true, sessions:[{id,port,profile,url,created}]}`.
- `POST http://127.0.0.1:9280/screenshot {session, quality?, scale?}` → `{ok, data: base64jpeg}` или `{ok:false,error:"CDP timeout ..."} `— прокси к `http://127.0.0.1:{port}/json` / CDP, проверка `fetch http://127.0.0.1:9227/json`.
- Файл `%APPDATA%\POWERNET\sessions.json` (атомарно tmp+rename). `PowerNet.Sessions.ps1` делегирует к демону если `http://127.0.0.1:9280/status` отвечает.

## Как проверяем (без окон)
- Статически: `grep`/`read` по коду, без запуска окна.
- Живые проверки только: `curl http://127.0.0.1:9280/status`, `fetch http://127.0.0.1:9227/json`, `POST /open` с `about:blank`, `POST /screenshot` — всё к headless.
- Скриншот — через `.../screenshot` headless endpoint, не через окно.

## Файлы ячейки
- `powernetd/Cargo.toml`, `powernetd/src/main.rs`, `powernetd/src/sessions.rs`, `powernetd/src/cdp.rs`, `powernetd/src/browser.rs` (всегда флаги headless)
- `powernetd/tests/test_sessions.rs`

## Шаги
1. Скелет Cargo + main/sessions/cdp/browser — компилируется, `/status` отвечает на 9280.
2. `/open` валидация URL → 400 `{ok:false,error:"invalid url"}`, аллокация сессии атомарно, запуск браузера только headless.
3. `/sessions` отдаёт список из sessions.json.
4. `/screenshot` — таймаут 5-30с, не вешает другие сессии, stub до подключения CDP websocket.
5. `cargo test` зелёный.

## Что вне скоупа
- Полный CDP `Page.captureScreenshot` через websocket — заглушка, апгрейд с `chromiumoxide`.
- Janitor 20мин, SSE/вьюер — ячейка 3-viewer.
- MCP stdio/SSE — ячейка 2-mcp.

> Примечание: любые прежние упоминания открытия окна заменены на `fetch` к `127.0.0.1:9280` / `127.0.0.1:9227` (CDP). ONLY_POWERNER_HEADLESS
