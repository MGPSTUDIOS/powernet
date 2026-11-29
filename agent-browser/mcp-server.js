// POWERNET MCP server (stdio). CDP-only virtual input: never moves the real mouse.
// Run: node mcp-server.js   (configure in opencode / Claude Desktop as stdio command)
import { Server } from '@modelcontextprotocol/sdk/server/index.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { CallToolRequestSchema, ListToolsRequestSchema } from '@modelcontextprotocol/sdk/types.js';
import { readSessions, ensureSession, killSession, touchSession, cdpSend, cdpEvaluate, cdpScreenshot, vclick, vmove, isPortAlive } from './sessions.js';

const server = new Server({ name: 'powernet-agent-browser', version: '1.0.0' }, { capabilities: { tools: {} } });

const esc = (s) => String(s ?? '').replace(/\\/g, '\\\\').replace(/'/g, "\\'");

server.setRequestHandler(ListToolsRequestSchema, async () => ({
  tools: [
    { name: 'session_create', description: 'Create (or reuse) an isolated headless browser session for an agent', inputSchema: { type: 'object', properties: { id: { type: 'string' }, url: { type: 'string' } }, required: ['id'] } },
    { name: 'session_list', description: 'List agent browser sessions with liveness', inputSchema: { type: 'object', properties: {} } },
    { name: 'session_kill', description: 'Kill an agent browser session', inputSchema: { type: 'object', properties: { id: { type: 'string' } }, required: ['id'] } },
    { name: 'browser_open', description: 'Navigate session browser to URL (virtual, no focus steal)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, url: { type: 'string' } }, required: ['session', 'url'] } },
    { name: 'browser_info', description: 'Get url/title/readyState of session page', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
    { name: 'browser_text', description: 'Get readable text of session page', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
    { name: 'browser_click_selector', description: 'Click element by CSS selector (JS click, virtual)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, selector: { type: 'string' } }, required: ['session', 'selector'] } },
    { name: 'browser_click_text', description: 'Click element by exact visible text (virtual)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, text: { type: 'string' } }, required: ['session', 'text'] } },
    { name: 'browser_click_coords', description: 'Virtual CDP mouse click at page coords (does NOT move real cursor)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, x: { type: 'number' }, y: { type: 'number' } }, required: ['session', 'x', 'y'] } },
    { name: 'browser_type', description: 'Type into input by selector (virtual mouse glides to field, clicks, types)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, selector: { type: 'string' }, text: { type: 'string' } }, required: ['session', 'selector', 'text'] } },
    { name: 'browser_fill', description: 'Replace field content via virtual mouse+keyboard: glide, click, Ctrl+A, type', inputSchema: { type: 'object', properties: { session: { type: 'string' }, selector: { type: 'string' }, text: { type: 'string' } }, required: ['session', 'selector', 'text'] } },
    { name: 'browser_insert', description: 'Insert text at focused element via CDP (works with React/contenteditable)', inputSchema: { type: 'object', properties: { session: { type: 'string' }, text: { type: 'string' } }, required: ['session', 'text'] } },
    { name: 'browser_press', description: 'Press key (Enter, Tab, Escape, Backspace, arrows) via CDP', inputSchema: { type: 'object', properties: { session: { type: 'string' }, key: { type: 'string' } }, required: ['session', 'key'] } },
    { name: 'browser_scroll', description: 'Virtual wheel scroll via CDP', inputSchema: { type: 'object', properties: { session: { type: 'string' }, x: { type: 'number' }, y: { type: 'number' }, deltaY: { type: 'number' } }, required: ['session'] } },
    { name: 'browser_js', description: 'Evaluate JS in session page', inputSchema: { type: 'object', properties: { session: { type: 'string' }, script: { type: 'string' } }, required: ['session', 'script'] } },
    { name: 'browser_screenshot', description: 'Capture session page screenshot (base64 jpeg, for agent vision)', inputSchema: { type: 'object', properties: { session: { type: 'string' } }, required: ['session'] } },
  ],
}));

function portOf(session) {
  const list = readSessions();
  const e = list.find(s => s.id === session);
  if (!e) throw new Error(`Unknown session '${session}'. Create it with session_create first.`);
  return e.port;
}

const KEYMAP = {
  Enter: { key: 'Enter', code: 'Enter', win: 13 }, Tab: { key: 'Tab', code: 'Tab', win: 9 },
  Escape: { key: 'Escape', code: 'Escape', win: 27 }, Esc: { key: 'Escape', code: 'Escape', win: 27 },
  Backspace: { key: 'Backspace', code: 'Backspace', win: 8 }, ' ': { key: ' ', code: 'Space', win: 32 },
  Space: { key: ' ', code: 'Space', win: 32 }, ArrowLeft: { key: 'ArrowLeft', code: 'ArrowLeft', win: 37 },
  ArrowUp: { key: 'ArrowUp', code: 'ArrowUp', win: 38 }, ArrowRight: { key: 'ArrowRight', code: 'ArrowRight', win: 39 },
  ArrowDown: { key: 'ArrowDown', code: 'ArrowDown', win: 40 }, Delete: { key: 'Delete', code: 'Delete', win: 46 },
  Home: { key: 'Home', code: 'Home', win: 36 }, End: { key: 'End', code: 'End', win: 35 },
};

server.setRequestHandler(CallToolRequestSchema, async (req) => {
  const { name, arguments: a = {} } = req.params;
  try {
    if (typeof a.session === 'string') touchSession(a.session);
    if (typeof a.id === 'string') touchSession(a.id);
    switch (name) {
      case 'session_create': {
        const e = await ensureSession(a.id, a.url || 'about:blank');
        if (a.url) { await cdpSend(e.port, 'Page.navigate', { url: a.url }).catch(() => {}); }
        return text(`session '${e.id}' on port ${e.port}`);
      }
      case 'session_list': {
        const list = readSessions();
        const out = [];
        for (const s of list) out.push({ ...s, alive: await isPortAlive(s.port) });
        return text(JSON.stringify({ count: out.length, sessions: out }));
      }
      case 'session_kill': {
        const ok = await killSession(a.id);
        return text(ok ? `killed '${a.id}'` : `unknown session '${a.id}'`);
      }
      case 'browser_open': {
        const port = portOf(a.session);
        await cdpSend(port, 'Page.navigate', { url: a.url });
        await new Promise(r => setTimeout(r, 2000));
        const title = await cdpEvaluate(port, 'document.title').catch(() => '');
        return text(`opened ${a.url} title=${title}`);
      }
      case 'browser_info': {
        const port = portOf(a.session);
        const url = await cdpEvaluate(port, 'document.URL');
        const title = await cdpEvaluate(port, 'document.title');
        const rs = await cdpEvaluate(port, 'document.readyState');
        return text(JSON.stringify({ url, title, readyState: rs }));
      }
      case 'browser_text': {
        const port = portOf(a.session);
        const t = await cdpEvaluate(port, '(document.body.innerText||document.documentElement.textContent||"").slice(0,12000)');
        return text(String(t || '').replace(/\s+/g, ' ').trim());
      }
      case 'browser_click_selector': {
        const port = portOf(a.session);
        const r = await cdpEvaluate(port, `(()=>{const el=document.querySelector('${esc(a.selector)}');if(!el)return 'NOT_FOUND';el.scrollIntoView({block:'center'});el.click();return el.tagName+':'+(el.textContent||'').trim().slice(0,80)})()`);
        if (r === 'NOT_FOUND') throw new Error('NOT_FOUND: ' + a.selector);
        return text(`clicked ${r}`);
      }
      case 'browser_click_text': {
        const port = portOf(a.session);
        const r = await cdpEvaluate(port, `(()=>{const t='${esc(a.text)}';const all=document.querySelectorAll('a,button,[role=button],span,div');for(const el of all){const tx=(el.innerText||'').trim();if(tx===t){const r=el.getBoundingClientRect();if(r.width>0&&r.height>0)return JSON.stringify({x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2),tag:el.tagName});}}return 'NOT_FOUND'})()`);
        if (r === 'NOT_FOUND') throw new Error('NOT_FOUND: ' + a.text);
        const pt = JSON.parse(r);
        await vmove(port, pt.x, pt.y);
        await cdpEvaluate(port, `(()=>{const t='${esc(a.text)}';const all=document.querySelectorAll('a,button,[role=button],span,div');for(const el of all){if((el.innerText||'').trim()===t){const r=el.getBoundingClientRect();if(r.width>0&&r.height>0){el.click();return 'OK';}}}return 'GONE'})()`);
        touchSession(a.session);
        return text(`vclicked '${a.text}' at ${pt.x},${pt.y} (cursor glide)`);
      }
      case 'browser_click_coords': {
        const port = portOf(a.session);
        const x = Math.round(Number(a.x)), y = Math.round(Number(a.y));
        await vclick(port, x, y);
        touchSession(a.session);
        return text(`vclicked ${x},${y} (virtual cursor glide, real mouse untouched)`);
      }
      case 'browser_type': {
        const port = portOf(a.session);
        // Command drives the virtual mouse: glide to field, click (focus), then type.
        const f = await cdpEvaluate(port, `(()=>{const el=document.querySelector('${esc(a.selector)}');if(!el)return 'NOT_FOUND';const r=el.getBoundingClientRect();return JSON.stringify({x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)});})()`);
        if (f === 'NOT_FOUND') throw new Error('NOT_FOUND: ' + a.selector);
        const pt = JSON.parse(f);
        await vmove(port, pt.x, pt.y);
        await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mousePressed', x: pt.x, y: pt.y, button: 'left', clickCount: 1 });
        await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseReleased', x: pt.x, y: pt.y, button: 'left', clickCount: 1 });
        await cdpSend(port, 'Input.insertText', { text: String(a.text ?? '') });
        touchSession(a.session);
        return text(`vtyped ${(a.text || '').length} chars into ${a.selector} at ${pt.x},${pt.y}`);
      }
      case 'browser_fill': {
        const port = portOf(a.session);
        const f2 = await cdpEvaluate(port, `(()=>{const el=document.querySelector('${esc(a.selector)}');if(!el)return 'NOT_FOUND';const r=el.getBoundingClientRect();return JSON.stringify({x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)});})()`);
        if (f2 === 'NOT_FOUND') throw new Error('NOT_FOUND: ' + a.selector);
        const pt2 = JSON.parse(f2);
        await vmove(port, pt2.x, pt2.y);
        await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mousePressed', x: pt2.x, y: pt2.y, button: 'left', clickCount: 1 });
        await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseReleased', x: pt2.x, y: pt2.y, button: 'left', clickCount: 1 });
        await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyDown', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
        await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyUp', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
        await cdpSend(port, 'Input.insertText', { text: String(a.text ?? '') });
        touchSession(a.session);
        return text(`vfilled ${a.selector} with ${(a.text || '').length} chars`);
      }
      case 'browser_insert': {
        const port = portOf(a.session);
        await cdpSend(port, 'Input.insertText', { text: String(a.text ?? '') });
        return text(`inserted ${(a.text || '').length} chars`);
      }
      case 'browser_press': {
        const port = portOf(a.session);
        let k = a.key;
        if (k === 'Ctrl+V' || k === 'ctrl+v') throw new Error('Ctrl+V is disabled in MCP mode (session clipboard is empty). Use browser_insert.');
        if (k === 'Ctrl+A' || k === 'ctrl+a') {
          await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyDown', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
          await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyUp', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
          return text('pressed Ctrl+A');
        }
        const m = KEYMAP[k] || KEYMAP[String(k).charAt(0).toUpperCase() + String(k).slice(1)];
        if (!m) throw new Error('Unknown key: ' + k);
        await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyDown', ...m, windowsVirtualKeyCode: m.win, nativeVirtualKeyCode: m.win });
        await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyUp', ...m, windowsVirtualKeyCode: m.win, nativeVirtualKeyCode: m.win });
        return text(`pressed ${k}`);
      }
      case 'browser_scroll': {
        const port = portOf(a.session);
        await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseWheel', x: Number(a.x ?? 640), y: Number(a.y ?? 400), deltaX: 0, deltaY: Number(a.deltaY ?? -600) });
        return text('scrolled (virtual)');
      }
      case 'browser_js': {
        const port = portOf(a.session);
        const r = await cdpEvaluate(port, String(a.script));
        return text(typeof r === 'string' ? r : JSON.stringify(r));
      }
      case 'browser_screenshot': {
        const port = portOf(a.session);
        const b64 = await cdpScreenshot(port);
        return { content: [{ type: 'image', data: b64, mimeType: 'image/jpeg' }] };
      }
      default: throw new Error('Unknown tool: ' + name);
    }
  } catch (e) {
    return { content: [{ type: 'text', text: `ERROR: ${e.message}` }], isError: true };
  }
});

function text(t) { return { content: [{ type: 'text', text: String(t) }] }; }

const transport = new StdioServerTransport();
await server.connect(transport);
console.error('[powernet-mcp] ready (CDP-only, real mouse untouched)');
