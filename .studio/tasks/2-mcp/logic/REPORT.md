# REPORT — 2-mcp/logic (Task 3)

**Ячейка:** 2-mcp/logic — MCP stdio/SSE bridge к powernetd
**Дата:** 2026-11-29
**Ветка:** main (без git — файлы в рабочей копии)

## Что сделано
- `agent-browser/mcp-server.v3.js` — новый MCP stdio-сервер (bridge), оставляет `mcp-server.js` нетронутым:
  - `Server` + `StdioServerTransport` (`@modelcontextprotocol/sdk`)
  - `DAEMON = process.env.POWERNETD_URL || http://127.0.0.1:9280`
  - helper `daemonFetch(path, body, 30s)` — чистый `fetch` + `AbortController`, без `child_process`/`shell`
  - `ListTools` — 14 тулов: `open`, `screenshot`, `js`, `sessions_list`, `close`, `navigate`, `click`, `type`, `press`, `scroll`, `info`, `text`, `session_create`, `session_kill` (требование ≥10 выполнено; 5 обязательных присутствуют)
  - `CallTool` — каждый case делает `fetch(DAEMON+/<route>)` и возвращает `{ok,...}` как `content: [{type:'text', text: JSON.stringify({ok...})}]` (для `screenshot` — дополнительно `image/jpeg` base64)
  - валидация: `open` с пустым `url` → `{ok:false,error:"invalid url"}` без обращения к демону; `daemon unreachable` → `{ok:false,error:"daemon unreachable ..."}`
- `agent-browser/tests/test_mcp_tools.js` — smoke-тест MCP по JSON-RPC:
  - поднимает мок-демон на 9280 если реального нет (handlers для всех 14 роутов)
  - `spawn(node mcp-server.v3.js)` → `initialize` → `tools/list` → `tools/call open/screenshot/js/sessions_list/close` + негативный `open url=""` → asserts, `PASS`
- `.studio/tasks/2-mcp/logic/{PLAN,PROGRESS}.md`

## Проверка
```
node agent-browser/tests/test_mcp_tools.js
# tools: open, screenshot, js, sessions_list, close, navigate, click, type, press, scroll, info, text, session_create, session_kill
# open: {"ok":true,"session":"test","port":9224,"url":"https://example.com"}
# screenshot ok: true
# js: {"ok":true,"result":"42","session":"test"}
# sessions_list: {"ok":true,"sessions":[]}
# open bad url: {"ok":false,"error":"invalid url"}
# PASS — 14 tools via fetch bridge, no shell
```
- `fetch(` в файле — 3 вхождения; `spawn/exec/child_process/shell` — 0; `DAEMON` содержит `127.0.0.1:9280`.

## Файлы
- `agent-browser/mcp-server.v3.js` — создан
- `agent-browser/tests/test_mcp_tools.js` — создан
- `.studio/tasks/2-mcp/logic/PLAN.md` — создан
- `.studio/tasks/2-mcp/logic/PROGRESS.md` — создан
- `.studio/tasks/2-mcp/logic/REPORT.md` — этот файл
- `agent-browser/mcp-server.js` — не изменён (совместимость v1)

## Интеграция с powernetd (Task 1)
Ожидает от демона:
- `GET /status`, `GET /sessions`, `POST /open {session,url}`, `POST /screenshot {session,quality,scale}`, `POST /js {session,script}`, `POST /close {session}`, `POST /click|/type|/press|/scroll|/info|/text`
- Если демон возвращает `{ok:false}` с 400 — проксирует как есть; таймаут 30с → `{ok:false,error:"CDP timeout ..."}`.

## Что не делали (вне скоупа ячейки)
- SSE-транспорт MCP — ячейка 2-mcp/ui
- Строгие JSON Schema валидации (missing --url → 400) — ячейка 2-mcp/ui
- Прямой CDP/WebSocket — ответственность powernetd

## Риски
- Демон должен отвечать JSON с полем `ok`; иначе bridge ставит `ok: res.ok`.
- `screenshot` с реальным CDP вернёт большой base64 — MCP-клиент должен поддерживать `image` content.
