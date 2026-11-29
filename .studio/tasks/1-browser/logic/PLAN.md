# 1-browser/logic — План ячейки

**Роль:** Rust powernetd core (CDP, sessions, browser launch)
**Задача из master-плана:** Task 1 (docs/superpowers/plans/2026-11-29-powernet-v3.md)

## Цель
Запустить `powernetd` — Rust-демон на 127.0.0.1:9280, владеющий сессиями браузера (порты 9224-9323), профилями `%TEMP%/powernet_sess_*`, CDP-прокси и `sessions.json` (атомарно) как в `lib/PowerNet.Sessions.ps1`.

## Интерфейсы
- **Потребляет:** ничего (базовый слой).
- **Отдаёт:**
  - `GET /status` → `{ok:true, version, sessions}`
  - `POST /open {session, url, headless?}` → `{ok, session, port, profile_url}` или `{ok:false,error:"invalid url"}`
  - `GET /sessions` → `{ok:true, sessions:[{id,port,profile,url,created}] }`
  - `POST /screenshot {session, quality?, scale?}` → `{ok, data: base64jpeg}` или `{ok:false,error:"CDP timeout ..."}` (прокси к CDP http://127.0.0.1:{port}/json)
  - Файл `%APPDATA%\POWERNET\sessions.json` (атомарная запись tmp+rename, UTF-8).
  - `PowerNet.Sessions.ps1` делегирует к демону если `http://127.0.0.1:9280/status` отвечает.

## Файлы ячейки
- `powernetd/Cargo.toml` — пакет `powernetd` (bin `powernetd`), tokio+axum+serde
- `powernetd/src/main.rs` — axum router 9280, handlers
- `powernetd/src/sessions.rs` — Session struct, load/save atomic, allocate port 9224-9323, profile dir
- `powernetd/src/cdp.rs` — CDP helpers: fetch targets, validate url, browser launch probe, screenshot proxy
- `powernetd/src/browser.rs` — Find-Browser + launch Edge/Chrome с --remote-debugging-port
- `powernetd/tests/test_sessions.rs` — интеграционный тест `test_open_invalid_url_returns_error`

## Зависимости
- Rust 1.75+, tokio 1, axum 0.7, serde/serde_json 1, reqwest 0.12 (для CDP probe)

## Шаги
1. Скелет Cargo + main/sessions/cdp/browser — компилируется, /status отвечает.
2. /open валидация URL (пусто/без схемы → 400 {ok:false,error:"invalid url"}), аллокация сессии атомарно.
3. /sessions отдаёт список из sessions.json.
4. /screenshot — если CDP недоступен → {ok:false, error:"CDP timeout ..."} с таймаутом 5-30с, не вешает другие сессии.
5. `cargo test` зелёный (минимум test_open_invalid_url_returns_error).

## Риски / что вне скоупа
- Полный CDP Page.captureScreenshot через websocket — заглушка (возвращает CDP timeout если браузера нет), апгрейд когда chromiumoxide подключим.
- Headless fallback, janitor 20мин, stealth флаги — в браузере уже, в демоне — базовая реализация.
- SSE/вьюер — ячейка 3-viewer.
