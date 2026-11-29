// POWERNET MCP v3 — stdio bridge to powernetd (no shell, no direct CDP).
// Every tool proxies fetch(http://127.0.0.1:9280/...) and returns {ok,...}.
// Run: node mcp-server.v3.js  (configure as stdio mcpServer in Cursor/Claude/opencode)
import { Server } from '@modelcontextprotocol/sdk/server/index.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { CallToolRequestSchema, ListToolsRequestSchema } from '@modelcontextprotocol/sdk/types.js';

const DAEMON = (process.env.POWERNETD_URL || 'http://127.0.0.1:9280').replace(/\/$/, '');

// helper: fetch daemon, never shell, timeout 30s for CDP
async function daemonFetch(path, body = null, timeoutMs = 30000) {
  const url = `${DAEMON}${path.startsWith('/') ? path : '/' + path}`;
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const opts = { signal: ctrl.signal, headers: { 'Content-Type': 'application/json' } };
    let res;
    if (body === null) res = await fetch(url, { ...opts, method: 'GET' });
    else res = await fetch(url, { ...opts, method: 'POST', body: JSON.stringify(body) });
    const json = await res.json().catch(() => ({ ok: false, error: `bad json ${res.status}` }));
    // daemon may return {ok:false} with 400 — pass through
    if (typeof json.ok === 'undefined') json.ok = res.ok;
    return json;
  } catch (e) {
    const msg = e.name === 'AbortError' ? `CDP timeout ${path}` : String(e.message || e);
    // daemon unreachable branch — distinguish from CDP timeout
    if (msg.includes('fetch failed') || msg.includes('ECONNREFUSED') || msg.includes('connect'))
      return { ok: false, error: `daemon unreachable ${DAEMON}: ${msg}` };
    return { ok: false, error: msg };
  } finally { clearTimeout(t); }
}

function textObj(s) { return { content: [{ type: 'text', text: String(s) }] }; }
function jsonText(obj) { return textObj(JSON.stringify(obj)); }

const server = new Server({ name: 'powernet-agent-browser-v3', version: '3.0.0' }, { capabilities: { tools: {} } });

server.setRequestHandler(ListToolsRequestSchema, async () => ({
  tools: [
    { name: 'open', description: 'Open URL in powernetd session (proxy to POST /open)', inputSchema: { type: 'object', properties: { session: { type: 'string', description: 'session id' }, url: { type: 'string', description: 'http(s):// URL or about:blank' } }, required: ['session', 'url'] } },
    { name: 'screenshot', description: 'Capture session screenshot via powernetd (POST /screenshot)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, quality: { type: 'number' }, scale: { type: 'number' } }, required: ['session'] } },
    { name: 'js', description: 'Evaluate JS in session page via powernetd (POST /js)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, script: { type: 'string', description: 'JS expression' } }, required: ['session', 'script'] } },
    { name: 'sessions_list', description: 'List powernetd sessions (GET /sessions)', inputSchema: { type: 'object', properties: {}, additionalProperties: false } },
    { name: 'close', description: 'Close/kill session via powernetd (POST /close)', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
    // extras to reach 14 — all via fetch as well
    { name: 'navigate', description: 'Alias of open — navigate session to URL', inputSchema: { type: 'object', properties: { session: { type: 'string' }, url: { type: 'string' } }, required: ['session', 'url'] } },
    { name: 'click', description: 'Click at x,y or selector via powernetd (POST /click)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, x: { type: 'number' }, y: { type: 'number' }, selector: { type: 'string' }, text: { type: 'string' } }, required: ['session'] } },
    { name: 'type', description: 'Type text into session via powernetd (POST /type)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, selector: { type: 'string' }, text: { type: 'string' } }, required: ['session', 'text'] } },
    { name: 'press', description: 'Press key via powernetd (POST /press)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, key: { type: 'string', description: 'Enter/Tab/Escape/Backspace/Arrow*' } }, required: ['session', 'key'] } },
    { name: 'scroll', description: 'Wheel scroll via powernetd (POST /scroll)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, x: { type: 'number' }, y: { type: 'number' }, deltaY: { type: 'number' }, deltaX: { type: 'number' } }, required: ['session'] } },
    { name: 'info', description: 'Get url/title/readyState via powernetd (POST /info)', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
    { name: 'text', description: 'Get page text via powernetd (POST /text)', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
    { name: 'session_create', description: 'Create/reuse isolated session (POST /open with about:blank fallback)', inputSchema: { type: 'object', properties: { id: { type: 'string' }, url: { type: 'string' } }, required: ['id'] } },
    { name: 'session_kill', description: 'Kill session (alias of close, POST /close)', inputSchema: { type: 'object', properties: { id: { type: 'string' } }, required: ['id'] } },
  ],
}));

server.setRequestHandler(CallToolRequestSchema, async (req) => {
  const { name, arguments: a = {} } = req.params;
  try {
    switch (name) {
      case 'open':
      case 'navigate': {
        const session = String(a.session || '').trim();
        const url = String(a.url || '').trim();
        if (!url) return jsonText({ ok: false, error: 'invalid url' });
        const r = await daemonFetch('/open', { session, url });
        return jsonText(r);
      }
      case 'screenshot': {
        const session = String(a.session || '').trim();
        if (!session) return jsonText({ ok: false, error: 'missing --session' });
        const r = await daemonFetch('/screenshot', { session, quality: a.quality, scale: a.scale });
        if (r.ok && r.data) {
          // r.data is base64 jpeg — return as image content (agent vision)
          return { content: [{ type: 'image', data: r.data, mimeType: 'image/jpeg' }, { type: 'text', text: JSON.stringify({ ok: true, session }) }] };
        }
        if (r.ok && r.image) {
          const b64 = String(r.image).replace(/^data:image\/\w+;base64,/, '');
          return { content: [{ type: 'image', data: b64, mimeType: 'image/jpeg' }, { type: 'text', text: JSON.stringify({ ok: true, session }) }] };
        }
        return jsonText(r);
      }
      case 'js': {
        const session = String(a.session || '').trim();
        const script = String(a.script || '');
        if (!script) return jsonText({ ok: false, error: 'missing --script' });
        const r = await daemonFetch('/js', { session, script });
        return jsonText(r);
      }
      case 'sessions_list': {
        const r = await daemonFetch('/sessions', null);
        // normalize: daemon may return {ok,sessions} or array
        return jsonText(r);
      }
      case 'close':
      case 'session_kill': {
        const session = String(a.session || a.id || '').trim();
        if (!session) return jsonText({ ok: false, error: 'missing --session' });
        const r = await daemonFetch('/close', { session });
        return jsonText(r);
      }
      case 'session_create': {
        const id = String(a.id || '').trim();
        if (!id) return jsonText({ ok: false, error: 'missing --id' });
        const url = String(a.url || 'about:blank');
        const r = await daemonFetch('/open', { session: id, url });
        return jsonText(r);
      }
      case 'click': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/click', { session, x: a.x, y: a.y, selector: a.selector, text: a.text });
        return jsonText(r);
      }
      case 'type': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/type', { session, selector: a.selector, text: a.text });
        return jsonText(r);
      }
      case 'press': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/press', { session, key: a.key });
        return jsonText(r);
      }
      case 'scroll': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/scroll', { session, x: a.x, y: a.y, deltaY: a.deltaY, deltaX: a.deltaX });
        return jsonText(r);
      }
      case 'info': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/info', { session });
        return jsonText(r);
      }
      case 'text': {
        const session = String(a.session || '').trim();
        const r = await daemonFetch('/text', { session });
        return jsonText(r);
      }
      default:
        return { content: [{ type: 'text', text: JSON.stringify({ ok: false, error: `Unknown tool: ${name}` }) }], isError: true };
    }
  } catch (e) {
    return { content: [{ type: 'text', text: JSON.stringify({ ok: false, error: String(e.message || e) }) }], isError: true };
  }
});

const transport = new StdioServerTransport();
await server.connect(transport);
console.error('[powernet-mcp-v3] ready — bridge to ' + DAEMON + ' (no shell, fetch only)');
