# PLAN — 2-mcp/ui (Tool schemas & viewer integration)

## Цель
Строгий контракт MCP: каждая tool валидируется по JSON Schema до обращения к CDP/демону. Ошибки — `{ok:false, error:"missing --<param>"}` вместо 500/crash. SSE-транспорт документирован для удалённого MCP, viewer-интеграция — алиасы screenshot/stream.

## Scope (что трогаем)
- `agent-browser/mcp-server.js` — `ListToolsRequestSchema` (14 тулов) + `CallToolRequestSchema` пре-валидация: `additionalProperties:false`, `required`, `type`/`format`/`enum`.
- `agent-browser/viewer-server.js` — не трогаем код, документируем `GET /api/stream/:id` (SSE 10fps q25 scale 0.5) как источник для `browser_screenshot`.
- `agent-browser/tests/test_mcp_schemas.js` — оффлайн-проверка схем (без живого Chrome) + живой smoke через stdio если демон поднят.
- `.studio/tasks/2-mcp/ui/PROGRESS.md`, `REPORT.md` — отчётность ячейки.

## Строгие JSON Schema (14 тулов)

Все схемы: `type:"object"`, `additionalProperties:false`. Ошибка валидации → `return {content:[{type:"text", text: JSON.stringify({ok:false, error:"missing --<param>"})}], isError:true}` и HTTP 400 для SSE-прокси.

| Tool | required | properties (тип/ограничения) |
|------|----------|------------------------------|
| `session_create` | `id` | `id: {type:"string", minLength:1, pattern:"^[a-zA-Z0-9_-]{1,64}$"}`; `url?: {type:"string", format:"uri", minLength:1}` |
| `session_list` | — | `{}` (пустой объект, no extra) |
| `session_kill` | `id` | `id: {type:"string", minLength:1}` |
| `browser_open` | `session`,`url` | `session:{type:"string",minLength:1}`; `url:{type:"string", format:"uri"}` |
| `browser_info` | `session` | `session:{type:"string",minLength:1}` |
| `browser_text` | `session` | `session:{type:"string",minLength:1}` |
| `browser_click_selector` | `session`,`selector` | `session:string`; `selector:{type:"string",minLength:1}` |
| `browser_click_text` | `session`,`text` | `session:string`; `text:{type:"string",minLength:1}` |
| `browser_click_coords` | `session`,`x`,`y` | `session:string`; `x:{type:"number"}`, `y:{type:"number"}` |
| `browser_type` | `session`,`selector`,`text` | `session:string`; `selector:string`; `text:{type:"string"}` (allow "") |
| `browser_fill` | `session`,`selector`,`text` | как `browser_type` |
| `browser_insert` | `session`,`text` | `session:string`; `text:{type:"string",minLength:1}` |
| `browser_press` | `session`,`key` | `session:string`; `key:{type:"string", enum:["Enter","Tab","Escape","Esc","Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown"," ","Space","Ctrl+A","ctrl+a"]}` |
| `browser_scroll` | `session` | `session:string`; `x?:{type:"number"}`, `y?:{type:"number"}`, `deltaY?:{type:"number"}`, `deltaX?:{type:"number"}` |
| `browser_js` | `session`,`script` | `session:string`; `script:{type:"string",minLength:1}` |
| `browser_screenshot` | `session` | `session:string`; `quality?:{type:"integer",minimum:1,maximum:100, default:25}`; `scale?:{type:"number",minimum:0.1,maximum:1.0, default:0.5}`; `format?:{type:"string",enum:["jpeg","png"],default:"jpeg"}` |

> Примечание: `quality`/`scale`/`script`/`url` — обязательные **когда присутствуют в схеме тула** (required для `browser_open`/`browser_js`/`browser_screenshot` опционально но валидируются строго). ТЗ-фраза "session, url, quality, scale, script обязательные" трактуется как: эти поля не могут быть `null`/пустыми там где требуются; `quality`/`scale` имеют default но при передаче валидируются.

Дополнительные правила валидации:
- `url` — `new URL(url)` + `protocol in ["http:","https:","about:","data:","file:"]`, иначе `error:"invalid --url"`.
- `session`/`id` — `default` запрещён (error `"session id 'default' is reserved"`).
- неизвестный tool → `{ok:false, error:"Unknown tool: <name>"}`.
- лишнее поле → `{ok:false, error:"unexpected --<field>"}` (из-за `additionalProperties:false`).

## Ошибки — формат (вместо 500)

```js
// до CDP, синхронно:
if (!a.session) return err("missing --session");
if (name==="browser_open" && !a.url) return err("missing --url");
if (name==="browser_js" && !a.script) return err("missing --script");
// screenshot расширение:
if (a.quality !== undefined && !(Number.isInteger(a.quality) && a.quality>=1 && a.quality<=100))
  return err("invalid --quality");
if (a.scale !== undefined && !(typeof a.scale==="number" && a.scale>=0.1 && a.scale<=1.0))
  return err("invalid --scale");

function err(msg){ return { content:[{type:"text", text: JSON.stringify({ok:false, error: msg})}], isError:true }; }
```

HTTP-алиас (когда mcp проксирует к `powernetd` 9280): `400 {ok:false, error:"missing --url"}`.

## Viewer integration

- MCP `browser_screenshot` → внутри `cdpScreenshot(port, {quality: a.quality ?? 25, scale: a.scale ?? 0.5})` (jpeg q25 640×400 как `lib/PowerNet.Screenshots.ps1` TTL 1h).
- SSE-транспорт (remote MCP): `GET /mcp/sse?session=<id>` → прокси к `viewer-server` `/api/stream/:id` (`text/event-stream`, 10fps). Документируется в `agent-browser/README.md`:
  ```json
  // opencode / Claude Desktop
  { "mcpServers": { "powernet": { "command":"node","args":["agent-browser/mcp-server.js"], "env":{"POWERNET_SSE":"http://127.0.0.1:18777"} } } }
  ```
  Remote:
  ```json
  { "mcpServers": { "powernet": { "type":"sse", "url":"http://127.0.0.1:18777/mcp/sse" } } }
  ```

## Шаги
1. Зафиксировать схемы в `mcp-server.js` (константа `TOOL_SCHEMAS`, функция `validate(name, args)` до `switch`).
2. Добавить `quality`/`scale` в `browser_screenshot` inputSchema + проброс в `cdpScreenshot`.
3. Написать `tests/test_mcp_schemas.js` — 14 тулов × missing/extra/invalid кейсы (оффлайн) + опциональный live smoke.
4. `node agent-browser/tests/test_mcp_schemas.js` → PASS (exit 0, 30+ asserts).

## Риски
- CDP таймаут маскирует ошибку схемы → валидация строго ДО `portOf()`/`cdpSend()`.
- `ws` и `@modelcontextprotocol/sdk` остаются единственными зависимостями (без zod/ajv — ручная проверка, 40 строк).
- Headless `about:blank` — валидный url, не реджектить.

## Вне scope
- Полный SSE MCP-транспорт (ячейка 2-mcp/logic + powernetd).
- `powernetd` Rust-валидация (дублирует Node-проверку).
- Resize viewport / запись сессии.
