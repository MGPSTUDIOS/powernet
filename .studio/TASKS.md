# Задачи студии — POWERNET v3

**Цель:** браузер для ИИ (CDP, сессии) + вьюер для человека + MCP быстрее консоли + Rust-демон + публикация npm/crates.io

## 1 — Браузер (доделать)

Основа: `POWERNET.ps1` (621 строка) + `lib/` (8 модулей), `agent-browser/sessions.js` + `lib/PowerNet.Sessions.ps1`

- **1-ui — интерфейс браузера:**
  - Что видит ИИ: `open/click/type/press/scroll/screenshot` — сейчас через `POWERNET.ps1 --action ...` (консоль, медленно)
  - Что улучшить: виртуальный курсор (vmove/vclick) уже в `agent-browser`, нужно доделать unified API
  - Файлы: `agent-browser/sessions.js`, `lib/PowerNet.Browser.ps1`

- **1-logic — логика браузера:**
  - Сессии (порты 9224-9323), профили `powernet_sess_*`, CDP lifecycle, `Network.setBlockedURLs` для скриншотов, stealth
  - Доделать: стабильный headless на всех машинах (сейчас headless false не стартует из shell), janitor уже в viewer, нужен в демоне
  - Файлы: `lib/PowerNet.Cdp.ps1`, `lib/PowerNet.Sessions.ps1`, `lib/PowerNet.Screenshots.ps1`

## 2 — MCP (сделать)

- **2-ui — контракт MCP:**
  - `agent-browser/mcp-server.js` уже есть (stdio, 14 тулов: session_create/list/kill, browser_open/info/text/click/type/fill/insert/press/scroll/js/screenshot)
  - Нужно: дописать SSE транспорт для удалённого MCP, доку для Claude/opencode добавления `mcpServers.powernet`
  - Файлы: `agent-browser/mcp-server.js`, `.studio/tasks/2-mcp/ui/`

- **2-logic — демон powernetd:**
  - Подход А (выбран): Rust демон `powernetd` (tokio + chrome-remote + axum для SSE) — быстрее Python/PowerShell, один бинарь
  - Альтернатива Б (отклонён): Node-обёртка — медленнее, лишний слой
  - Доделать: `powernetd` управляет Edge/Chromium headless пулом, отдаёт MCP stdio/SSE, пишет `sessions.json`
  - Файлы: `crates/powernetd/` (новый), `agent-browser/sessions.js` -> порт на Rust

## 3 — Вьюер (улучшить)

- **3-ui — что видит человек:**
  - `agent-browser/viewer-server.js` + `public/` — уже: `http://127.0.0.1:18777`, список сессий, клик/тайп/скролл, скриншот, поток
  - Улучшить: стримы 10fps JPEG (есть `startScreencast`), превью плиток, выбор сессии как на нормальном сайте
  - Файлы: `agent-browser/public/`, `viewer-server.js`

- **3-logic — логика вьюера:**
  - `viewer-server.js` уже: `/api/sessions`, `/api/shot`, `/api/stream` (SSE), `/api/click|type|key|vmove|scroll`, janitor 20мин, `screencast via Page.screencastFrame`
  - Улучшить: проброс клавиатуры полностью, resize viewport, запись сессии
  - Файлы: `agent-browser/sessions.js`, `viewer-server.js`, `launch-app.js`

## Порядок запуска

1. Каждая ячейка заводит `tasks/<cell>/01-plan.md` параллельно
2. Руководитель этапа собирает `_REPORT.md` → запись в `ORCHESTRATOR_INBOX.md`
3. Оркестратор апрувит → следующая фаза (impl/test/review)

## Публикация

- `npm`: `@mgp-studios/powernet` — обёртка над `powernetd` + `agent-browser`
- `crates.io`: `powernet` — Rust демон
- GitHub: `MGP-STUDIOS/powernet` — README, доки, форки анализ после `impl`
