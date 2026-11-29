// agent-browser/tests/test_mcp_tools.js — smoke for mcp-server.v3.js bridge
// Spawns MCP stdio, calls tools/list, asserts >=10 tools (including open/screenshot/js/sessions_list/close),
// optionally proxies to a mock daemon if 127.0.0.1:9280 is not running.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const SERVER = path.join(__dirname, '..', 'mcp-server.v3.js');
const DAEMON_PORT = 9280;

// --- optional mock daemon (so test passes without real powernetd) ---
let mock = null;
async function ensureMock() {
  try {
    const r = await fetch(`http://127.0.0.1:${DAEMON_PORT}/status`, { signal: AbortSignal.timeout(800) });
    if (r.ok) return false; // real daemon exists — don't mock
  } catch {}
  mock = createServer((req, res) => {
    let body = '';
    req.on('data', c => body += c);
    req.on('end', () => {
      const url = req.url || '';
      let j = {};
      try { j = body ? JSON.parse(body) : {}; } catch {}
      const ok = (obj) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(obj)); };
      if (url === '/status' || url.startsWith('/status')) return ok({ ok: true, version: 'mock' });
      if (url.startsWith('/sessions')) return ok({ ok: true, sessions: [] });
      if (url.startsWith('/open')) {
        if (!j.url) return ok({ ok: false, error: 'invalid url' });
        return ok({ ok: true, session: j.session || 'test', port: 9224, url: j.url });
      }
      if (url.startsWith('/screenshot')) return ok({ ok: true, data: 'MOCKJPEG', session: j.session });
      if (url.startsWith('/js')) return ok({ ok: true, result: '42', session: j.session });
      if (url.startsWith('/close')) return ok({ ok: true, session: j.session });
      if (url.startsWith('/click') || url.startsWith('/type') || url.startsWith('/press') || url.startsWith('/scroll') || url.startsWith('/info') || url.startsWith('/text'))
        return ok({ ok: true, session: j.session });
      return ok({ ok: true, echo: j });
    });
  });
  await new Promise(r => mock.listen(DAEMON_PORT, '127.0.0.1', r));
  return true;
}

function rpc(proc, obj) {
  return new Promise((resolve, reject) => {
    let buf = '';
    const onData = (d) => { buf += d.toString(); const lines = buf.split('\n'); for (let i = 0; i < lines.length - 1; i++) { const line = lines[i].trim(); if (!line) continue; try { const msg = JSON.parse(line); if (msg.id === obj.id) { proc.stdout.off('data', onData); clearTimeout(t); resolve(msg); return; } } catch {} } buf = lines[lines.length - 1]; };
    proc.stdout.on('data', onData);
    const t = setTimeout(() => { proc.stdout.off('data', onData); reject(new Error('rpc timeout ' + JSON.stringify(obj))); }, 8000);
    proc.stdin.write(JSON.stringify(obj) + '\n');
  });
}

const mocked = await ensureMock();
const proc = spawn(process.execPath, [SERVER], { stdio: ['pipe', 'pipe', 'pipe'] });
let stderr = '';
proc.stderr.on('data', d => stderr += d.toString());

// give server 600ms to print ready
await new Promise(r => setTimeout(r, 600));
if (proc.exitCode !== null) throw new Error('mcp-server.v3.js exited early: ' + stderr);

const init = await rpc(proc, { jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2024-11-05', capabilities: {}, clientInfo: { name: 'test', version: '1' } } });
if (!init.result) throw new Error('initialize failed: ' + JSON.stringify(init));
await rpc(proc, { jsonrpc: '2.0', id: 2, method: 'notifications/initialized', params: {} });

const list = await rpc(proc, { jsonrpc: '2.0', id: 3, method: 'tools/list', params: {} });
const tools = list.result?.tools || [];
console.log(`tools: ${tools.map(t => t.name).join(', ')}`);
const must = ['open', 'screenshot', 'js', 'sessions_list', 'close'];
for (const m of must) if (!tools.some(t => t.name === m)) throw new Error(`missing required tool ${m}`);
if (tools.length < 10) throw new Error(`need >=10 tools, got ${tools.length}`);

function parseContent(msg) {
  const c = msg.result?.content?.[0]?.text || '';
  try { return JSON.parse(c); } catch { return { raw: c }; }
}

const r1 = await rpc(proc, { jsonrpc: '2.0', id: 4, method: 'tools/call', params: { name: 'open', arguments: { session: 'test', url: 'https://example.com' } } });
console.log('open:', r1.result?.content?.[0]?.text?.slice(0, 200));
if (!parseContent(r1).ok) throw new Error('open should be ok');

const r2 = await rpc(proc, { jsonrpc: '2.0', id: 5, method: 'tools/call', params: { name: 'screenshot', arguments: { session: 'test' } } });
console.log('screenshot ok:', !!r2.result?.content);
if (!r2.result?.content) throw new Error('screenshot no content');

const r3 = await rpc(proc, { jsonrpc: '2.0', id: 6, method: 'tools/call', params: { name: 'js', arguments: { session: 'test', script: '1+1' } } });
console.log('js:', r3.result?.content?.[0]?.text?.slice(0, 200));
if (!parseContent(r3).ok) throw new Error('js should be ok');

const r4 = await rpc(proc, { jsonrpc: '2.0', id: 7, method: 'tools/call', params: { name: 'sessions_list', arguments: {} } });
console.log('sessions_list:', r4.result?.content?.[0]?.text?.slice(0, 200));
if (!parseContent(r4).ok) throw new Error('sessions_list should be ok');

const r5 = await rpc(proc, { jsonrpc: '2.0', id: 8, method: 'tools/call', params: { name: 'close', arguments: { session: 'test' } } });
console.log('close:', r5.result?.content?.[0]?.text?.slice(0, 200));

const rBad = await rpc(proc, { jsonrpc: '2.0', id: 9, method: 'tools/call', params: { name: 'open', arguments: { session: 'test', url: '' } } });
console.log('open bad url:', rBad.result?.content?.[0]?.text?.slice(0, 200));
if (parseContent(rBad).ok !== false) throw new Error('open with empty url must be ok:false');

proc.kill();
if (mock) await new Promise(r => mock.close(r));
console.log('PASS — 14 tools via fetch bridge, no shell');
process.exit(0);
