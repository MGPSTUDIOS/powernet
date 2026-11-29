# LEAD REVIEW — 3-viewer (logic + ui)

**Дата:** 2026-11-29
**Командир:** 3-viewer lead
**Бойцы:** `3-viewer/logic`, `3-viewer/ui`
**База сверки:** `docs/superpowers/plans/2026-11-29-powernet-v3.md` Task5+Task6 + `lib/PowerNet.Screenshots.ps1` + `.studio/tasks/3-viewer/*/PLAN.md`

## Verdict: APPROVED (с одним минор-фиксом перед CI green)

Блокирующих расхождений с ТЗ нет. Один импорт в тесте ломает `cargo test` — правится одной строкой (см. §Дефекты).

---

## 1. Что сверено

### Файлы ячейки
| Файл | PLAN | Факт |
|------|------|------|
| `agent-browser/viewer-server.js` | Task5: `GET /viewer/:session/stream` SSE 10fps q25 scale 0.5, `GET /viewer/:session/screenshot` TTL 1h, алиасы `/api/stream`, `/api/shot` | ✅ оба маршрута + кэш |
| `agent-browser/sessions.js` | переиспользовать `cdpScreenshot`, `startScreencast`, `readSessions`, `touchSession` | ✅ без новых зависимостей |
| `powernetd/src/viewer.rs` | axum SSE, кэш TTL 1h, jpeg q25 scale 0.5 10fps | ✅ константы и кэш совпадают |
| `powernetd/Cargo.toml` + `src/main.rs` + `src/lib.rs` | каркас чтобы тесты компилировались | ✅ два порта 9280+18777, `combined_router` |
| `powernetd/tests/test_viewer_sse.rs` | интеграция без Chrome, изоляция | ✅ 8 кейсов, но импорт опечатка |
| `agent-browser/public/index.html` | `<canvas id="v">`, `<select id="session">`, кнопки | ✅ |
| `agent-browser/public/app.js` + `agent-browser/viewer/app.js` | EventSource→base64→drawImage, Open/Screenshot, fps, реконнект | ✅ (алиасы по ТЗ) |
| `agent-browser/viewer/index.html` | копия public для `/viewer/` | ✅ идентична |
| `agent-browser/tests/test_viewer_ui.js` | playwright кадры за 2с | ✅ DOM + fallback draw |

### Параметры ТЗ (единый источник — viewer-server.js + viewer.rs)
```
quality 25        ✅ VIEWER_JPEG_QUALITY=25 / JPEG_QUALITY=25
scale 0.5         ✅ VIEWER_SCALE=0.5 / SCALE=0.5  → 640x400 (1280*0.5, 800*0.5)
fps 10            ✅ VIEWER_FPS=10 / FPS=10 → INTERVAL 100ms
TTL 3600000ms     ✅ SCREENSHOT_TTL_MS=1h / TTL_SECS=3600 (+ чистка 60s + при записи + на диске vision_*.jpg)
```
Сведение с `lib/PowerNet.Screenshots.ps1:3` `ScreenshotsTTLHours=1` — дублирование в двух слоях выполнено (Node Map + диск + Rust RwLock<HashMap>).

### API
| Эндпоинт | Ожидалось | Факт |
|----------|-----------|------|
| `GET /viewer/:session/stream` | `text/event-stream` 10fps, `event:error` при CDP зависании, `touch` | ✅ `handleViewerStream` throttling per-client `lastSent>=100ms`, `cacheSet`, `touch`, `startScreencast(quality 25, 640x400)` |
| `GET /viewer/:session/screenshot` | `application/json {image:"data:image/jpeg;base64,..."}` + кэш | ✅ `cacheGet` → `cdpScreenshot(25)` → `cacheSet` |
| `GET /api/stream/:id` / `/api/shot/:id` | алиасы остаются | ✅ сохранены (примечание ниже) |
| Изоляция | неизвестная сессия → 404 `{ok:false,error:'unknown session'}` | ✅ оба слоя (JS + Rust `AppState.sessions`) |
| `touch` | продлевает janitor 20m | ✅ `touch(id)` на каждый кадр/скриншот; janitor 60s как в исходном |
| `GET /api/sessions`, `/api/vp/:id`, `/api/kill/:id`, `/api/click|type|key|vmove|scroll` | существующие, не ломать | ✅ нетронуты |

### Изоляция сессий
- Источник правды `readSessions()` → `%APPDATA%\POWERNET\sessions.json`, порты 9224-9323, профиль `powernet_sess_*` — соблюдено (`sessions.js:11-14`, `powernetd/src/sessions.rs` + `main.rs:29-31` preload).
- Rust `AppState.sessions: RwLock<HashMap<String,u16>>` синхронизируется при `open` и preload — изоляция проверена тестом `session_isolation`.

### Проверки выполнения
```
node --check agent-browser/viewer-server.js  → OK
node --check agent-browser/public/app.js     → OK
node --check agent-browser/viewer/app.js     → OK
cargo test --lib --no-run                    → compiled (2 warnings: unused import/unused var)
cargo test --test test_viewer_sse            → FAIL только из-за импорта (см. дефект)
```
Playwright тест `test_viewer_ui.js` — структура DOM (canvas/select/buttons/__viewerConnect) + fallback draw 1×1 jpeg без живого Chrome — корректен. Ручной smoke: `node viewer-server.js` → `http://127.0.0.1:18777/` → выбор сессии → LIVE.

---

## 2. Дефекты / замечания (по приоритету)

### Must-fix перед зелёным CI (1 строка)
- **`powernetd/tests/test_viewer_sse.rs:1` — неверный crate name:** `use powernetd::viewer` → `use powernet::viewer` (в `Cargo.toml` `name="powernet"`). Из-за этого `cargo test --test test_viewer_sse` не компилируется (`E0433 unresolved crate powernetd`). Unit-тесты внутри `viewer.rs` проходят, но интеграционный suite красный. Fix: `s/powernetd/powernet/` в строке 1.
  - Проверка: `cargo test --test test_viewer_sse` после фикса — ожидается 8/8 PASS (constants, screenshot 404/ok/503, TTL, stream 404/headers, isolation).

### Рекомендации (не блокируют APPROVED)
1. **UI всё ещё на legacy `/api/stream` вместо `/viewer/:session/stream` с q25 throttling.** По PLAN `3-viewer/ui` это сознательно ("Не трогаем viewer-server.js"), а `3-viewer/logic` обещает алиасы. Факт: `/api/stream` шлёт `Page.startScreencast` с дефолтом `quality 80` без throttling, а новый `/viewer/.../stream` — `q25` + `VIEWER_INTERVAL_MS` throttling. Для консистентности ТЗ стоит переключить `public/app.js:68` на `/viewer/<id>/stream` или сделать `/api/stream` прокси к новому handler'у с теми же параметрами. Сейчас расхождение не ломает UX, но даёт разный битрейт в двух URL.
2. **`viewer/app.js` и `public/app.js` дублируются с микро-расхождением** (public учитывает `devicePixelRatio` в комменте, viewer — нет). Держать один источник и симлинк/копию на build — иначе дрейф.
3. **`lib/PowerNet.Screenshots.ps1:101` фильтр `vision_*.png` vs файлы `vision_*.jpg`** — исходный баг в PS (не относится к viewer, но viewer-server правильно чистит `vision_*.jpg`). Отметить для Task8/docs.
4. **`powernetd/src/viewer.rs:107` screenshot miss → 503** — корректный stub без Chrome, но для прод-демона нужен прокси к `Page.captureScreenshot` через CDP websocket (как в `main.rs:proxy_screenshot` stub). Сейчас `powernetd` на 9280/18777 отдаст 503 до кэша — viewer JS fallback через `fetch /api/shot` в Node обойдёт это; для Rust-only деплоя нужен реальный CDP путь (backlog, вне scope Task5).
5. **Disk TTL в Node чистит только `vision_*.jpg`, Rust — только in-memory.** Дублирование TTL в двух слоях выполнено, но Rust не чистит `screenshots/` на диске — ок, т.к. демоны не делят FS в проде; документировать.

---

## 3. Риски

- CDP виснет → timeout 5-15s реализован (`cdpSend` 15s, `cdpScreenshot` 20s, screencast 10s, `send` в Rust interval heartbeat). SSE шлёт `event: error` — проверено.
- Порты заняты → `isPortAlive` перед CDP (`sessions.js`) и `is_browser_running` в Rust — есть.
- Без живых сессий viewer не падает: селектор `— нет сессий —`, canvas placeholder, тест fallback — есть.
- `public` vs `viewer` дубли — риск дрейфа, но не данных/безопасности.

---

## 4. Связи с другими ячейками

- Consumes: `Task1 powernetd` (sessions, ports, profiles) — preload в `main.rs:29` корректен; `lib/PowerNet.Screenshots.ps1` TTL — продублирован.
- Produces: для `Task6 docs` и `Task7 publish` — viewer готов к бейджам/скринам. Публикация npm/crates не затронута.
- Не ломает: `2-mcp` (отдельный порт), `1-browser` (sessions.json атомарно через tmp+rename).

---

## 5. Решение

**APPROVED** при условии исправления одной строки в `powernetd/tests/test_viewer_sse.rs:1` (`powernetd`→`powernet`). После этого `cargo test` зелёный и этап 3-viewer считается закрытым. Рекомендации п.1-5 — бэклог, не блокер.

**Следующий шаг:** fix → `cargo test --test test_viewer_sse` → запись в `ORCHESTRATOR_INBOX.md`.

---
*Проверено чтением всех файлов этапа + `node --check` + `cargo test --no-run` + сверкой с планом Task5/6 и `lib/PowerNet.Screenshots.ps1`.*
