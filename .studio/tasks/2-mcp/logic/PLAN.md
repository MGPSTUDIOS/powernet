# 2-mcp/logic — План ячейки

**Роль:** MCP stdio/SSE bridge к powernetd
**Задача из master-плана:** Task 3 (docs/superpowers/plans/2026-11-29-powernet-v3.md)

## Цель
Тонкий Node MCP-сервер на stdio, который не трогает shell/PowerShell и не говорит с CDP напрямую — каждый tool проксирует `fetch(http://127.0.0.1:9280/<action>)` к Rust-демону `powernetd` (Task 1), возвращает `{ok,...}`. Совместим с Cursor/Claude/opencode как `mcpServers.powernet`.

## Интерфейсы
- **Потребляет:** `powernetd` API (Task 1): `GET /status`, `GET /sessions`, `POST /open`, `POST /screenshot`, `POST /js`, `POST /navigate`, `POST /click`, `POST /type`, `POST /press`, `POST /scroll`, `POST /close`, `POST /info`, `POST /text` (+ aliases).
- **Отдаёт:** MCP stdio server с тулами (минимум 10 из 14):
  `open`, `screenshot`, `js`, `sessions_list`, `close`, `navigate`, `click`, `type`, `press`, `scroll`, `info`, `text`, `sessions_create`, `sessions_kill` — все через `fetch`, без `child_process`/`shell`.
- Инвариант: невалидный URL → `{ok:false,error:"invalid url"}` (проксирует 400 демона, не краш); CDP таймаут → `{ok:false,error:"CDP timeout ..."}`.

## Файлы ячейки
- `agent-browser/mcp-server.v3.js` — новый bridge (оставляет `mcp-server.js` нетронутым; план разрешает `mcp-server.v3.js` или патч `mcp-server.js:1-80`)
- `agent-browser/tests/test_mcp_tools.js` — smoke: spawn MCP stdio, `listTools` ≥10, `callTool open/screenshot` → `{ok}`
- `.studio/tasks/2-mcp/logic/{PLAN,PROGRESS,REPORT}.md`

## Зависимости
- Node 20 (native `fetch`), `@modelcontextprotocol/sdk` (уже в `agent-browser/package.json`)
- `powernetd` на `127.0.0.1:9280` (если не поднят — tool возвращает `{ok:false,error:"daemon unreachable"}` а не зависает)

## Шаги
1. Скелет `mcp-server.v3.js`: `Server` + `StdioServerTransport`, константа `DAEMON=http://127.0.0.1:9280`, helper `daemonFetch(path, body, timeoutMs)`.
2. `ListTools` — 14 схем с `inputSchema` (session/url/script/text/x/y/key/...).
3. `CallTool` — switch по каждому tool → `fetch(DAEMON+route)` → парсит JSON → `text(JSON.stringify({ok,...}))` или `image` для screenshot.
4. Тест `test_mcp_tools.js`: `spawn("node","mcp-server.v3.js")`, JSON-RPC `initialize`+`tools/list`+`tools/call`, asserts.
5. `node agent-browser/tests/test_mcp_tools.js` зелёный (10+ тулов, мок-демон опционально).

## Риски / вне скоупа
- SSE-транспорт MCP — ячейка 2-mcp/ui; здесь только stdio.
- Валидация схем (missing --url) — ячейка 2-mcp/ui; здесь базовая прокси-валидация (пустой url → 400).
- Полный CDP `Page.captureScreenshot` — ответственность демона; bridge не трогает CDP/WS напрямую.
