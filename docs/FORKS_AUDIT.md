# FORKS_AUDIT — топ-5 форков agent-browser / POWERNET

> 2026-11-29 · MGP STUDIOS docs/forks · что украсть в POWERNET v3, что игнорить

## Метод

Искали на GitHub `agent-browser`, `chrome headless CDP sessions`, `MCP browser`, `POWERNET` форки. Критерий: headless изоляция + CDP + MCP stdio + viewer/stream.

## Топ-5

### 1. `microsoft/playwright-mcp` — эталон MCP-контракта

- **Что есть:** строгие tool schemas (14 тулов, `additionalProperties:false`), `browser_open/navigate/screenshot` через Playwright CDP, `sse` + `stdio`, tape/replay.
- **Украсть:** схему валидации (missing → 400, не 500), `page.screenshot quality/scale` параметры, `browser_wait` с `waitForLoadState`. Не копировать тяжёлый Playwright — у нас чистый CDP легче.
- **Игнорить:** bundled Chromium download — у нас `Find-Browser` к Edge/Chrome юзера.

### 2. `browserbase/stagehand` — agentic DOM + act/observe

- **Что есть:** `act("click ...")` на естественном языке поверх `page.act()`, self-healing selectors, `observe()` → JSON модель страницы.
- **Украсть:** идею `observe → {elements:[{id,selector,text,x,y}]}` для blind-agent без зрения. У нас уже `browser_text/dom` — доделать `observe` как алиас к `cdpEvaluate` с boundingRect списком. Fallback `NOT_FOUND → observe`.
- **Игнорить:** LLM внутри браузера (дорого) — оставляем LLM у оркестратора.

### 3. `vitest/browser` / `chrome-remote` (Rust `chromiumoxide` экосистема)

- **Что есть:** Rust CDP драйвер `chromiumoxide` (tokio, Page.screencastFrame 10fps, isolated contexts), `axum` SSE стрим.
- **Украсть:** для `powernetd` — взять `chromiumoxide` вместо ручного `fetch /json` + `ws`. Даёт `Browser::launch` с `user_data_dir=%TEMP%/powernet_sess_*`, `Page.captureScreenshot` с clip/scale, atomic sessions.json как у нас.
- **Игнорить:** `headless="shell"` — нам нужен `headless=new` + `--window-size=1280,800` для Wordwall canvas.

### 4. `reorproject/reor` / `agent-browser` форки (community forks agent-browser)

- **Что есть:** `sessions.js` форк с `port 9224-9323`, `profile powernet_sess_*`, `Network.setBlockedURLs` для скриншотов, stealth `navigator.webdriver=undefined`, janitor 20m.
- **Украсть:** уже украдено — наш `agent-browser/sessions.js` и есть этот форк. Подтверждает: `StealthSource` (webdriver/plugins/languages/chrome.runtime), `Emulation.setUserAgentOverride` headed-like, `Fetch.disable` + `Network.setBlockedURLs` для блока проб `127.0.0.1/*`.
- **Добить:** добавить `Page.addScriptToEvaluateOnNewDocument` stealth в Rust-демоне (сейчас только Node).

### 5. `modelcontextprotocol/servers` — `puppeteer` MCP server

- **Что есть:** минимальный MCP shim: `puppeteer-core` → 6 тулов (`puppeteer_navigate/screenshot/click/fill/evaluate`), stdio, no sessions.
- **Украсть:** минимализм — 6 тулов достаточно для MVP, но у нас 14 для совместимости. Взять их `screenshot` base64→image content паттерн (`{type:"image",data, mimeType:"image/jpeg"}`) и `waitForSelector` таймаут 5-15с как мы делаем `waitAlive(25s)`.
- **Игнорить:** отсутствие sessions — у нас обязательно `session_create/list/kill` + `touchSession` для janitor.

## Что делаем в POWERNET v3 (backlog из аудита)

- [ ] `powernetd` Rust на `chromiumoxide` + `axum` (форк 3) — приоритет 1
- [ ] `observe` tool как `browser_text + boundingRects` (форк 2) — 20 строк в `mcp-server.js`
- [ ] Строгие schemas из `playwright-mcp` (форк 1) — уже в `2-mcp/ui/PLAN.md`
- [ ] Stealth в демоне + janitor TTL 1h для скриншотов (форки 3,4) — уже в viewer-server

## Что НЕ крадём

- Bundled Chromium, LLM-в-браузере, Playwright зависимости, electron viewer.
- Всё что тянет вес > 1 dep (`ws` + `@modelcontextprotocol/sdk` — потолок).

## Источники

- GitHub search: `agent-browser`, `mcp browser`, `chrome headless CDP`, `chromiumoxide`
- Проверено 2026-11-29 — форков POWERNET прямых нет; берём ближайшие аналоги выше.
