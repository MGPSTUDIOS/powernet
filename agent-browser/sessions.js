// Shared session manager: isolated headless Chromium per agent.
// Store is the same sessions.json that PowerShell uses:
//   %APPDATA%\POWERNET\sessions.json  [{id, port, profile, url, created}]
// Browsers run headless -> real mouse/keyboard/focus are NEVER touched.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import WebSocket from 'ws';

const APPDATA = process.env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming');
const STORE = path.join(APPDATA, 'POWERNET', 'sessions.json');
const BASE_PORT = 9224;
const MAX_PORT = 9323;

export function readSessions() {
  try {
    if (!fs.existsSync(STORE)) return [];
    const raw = fs.readFileSync(STORE, 'utf8').trim();
    if (!raw) return [];
    const data = JSON.parse(raw);
    return Array.isArray(data) ? data : [data];
  } catch { return []; }
}

export function writeSessions(list) {
  fs.mkdirSync(path.dirname(STORE), { recursive: true });
  const tmp = STORE + '.' + process.pid + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(list), 'utf8');
  fs.renameSync(tmp, STORE);
}

export function findBrowser() {
  const candidates = [
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    path.join(process.env.LOCALAPPDATA || '', 'Google\\Chrome\\Application\\chrome.exe'),
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  ];
  for (const c of candidates) {
    try { if (c && fs.existsSync(c)) return c; } catch {}
  }
  return 'chrome.exe'; // PATH fallback
}

export async function isPortAlive(port) {
  try {
    const res = await fetch(`http://127.0.0.1:${port}/json/version`, { signal: AbortSignal.timeout(2000) });
    return res.ok;
  } catch { return false; }
}

async function waitAlive(port, timeoutMs = 25000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    if (await isPortAlive(port)) return true;
    await new Promise(r => setTimeout(r, 500));
  }
  return false;
}

export async function ensureSession(id, url = 'about:blank') {
  if (!id || id === 'default') throw new Error("session id 'default' is reserved");
  let list = readSessions();
  let entry = list.find(s => s.id === id);
  if (entry && await isPortAlive(entry.port)) { entry.touched = new Date().toISOString(); writeSessions(list); return entry; }
  // allocate port
  const used = new Set(list.map(s => s.port));
  let port = BASE_PORT;
  while (used.has(port) && port <= MAX_PORT) port++;
  if (port > MAX_PORT) throw new Error('No free session ports');
  const profile = path.join(os.tmpdir(), `powernet_sess_${id}`);
  fs.mkdirSync(profile, { recursive: true });
  if (entry) entry.port = port;
  else {
    entry = { id, port, profile, url, created: new Date().toISOString(), touched: new Date().toISOString() };
    list.push(entry);
  }
  writeSessions(list);

  const browser = findBrowser();
  const args = [
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check',
    '--disable-background-networking', '--disable-sync',
    '--disable-breakpad', '--disable-features=TranslateUI',
    '--headless=new', '--window-size=1280,800',
    '--hide-scrollbars', '--mute-audio',
    '--disable-blink-features=AutomationControlled',
    url,
  ];
  const child = spawn(browser, args, { detached: true, stdio: 'ignore', windowsHide: true });
  child.unref();
  const alive = await waitAlive(port);
  if (!alive) throw new Error(`Browser for session ${id} did not start on port ${port}`);
  await applyStealth(port).catch(() => {});
  return entry;
}

export function touchSession(id) {
  if (!id || id === 'default') return;
  try {
    const list = readSessions();
    let dirty = false;
    const now = new Date().toISOString();
    for (const s of list) if (s.id === id && s.touched !== now) { s.touched = now; dirty = true; }
    if (dirty) writeSessions(list);
  } catch {}
}

export async function killSession(id) {
  const list = readSessions();
  const entry = list.find(s => s.id === id);
  writeSessions(list.filter(s => s.id !== id));
  if (!entry) return false;
  try {
    // Best effort: close via CDP, then fall back to taskkill by port filter is done by PS side.
    await cdpSend(entry.port, 'Browser.close').catch(() => {});
  } catch {}
  await new Promise(r => setTimeout(r, 800));
  return true;
}

// --- minimal CDP helpers (virtual input only) ---

async function pageWsUrl(port) {
  const res = await fetch(`http://127.0.0.1:${port}/json`, { signal: AbortSignal.timeout(5000) });
  const targets = await res.json();
  const page = targets.find(t => t.type === 'page') || targets[0];
  if (!page?.webSocketDebuggerUrl) throw new Error('No page target');
  return page.webSocketDebuggerUrl;
}

export function cdpSend(port, method, params = {}, timeoutMs = 15000) {
  return cdpSendToUrlPromise(port, method, params, timeoutMs);
}

async function cdpSendToUrlPromise(port, method, params, timeoutMs) {
  const wsUrl = await pageWsUrl(port);
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl, { maxPayload: 64 * 1024 * 1024 });
    const id = Math.floor(Math.random() * 1e9);
    const timer = setTimeout(() => { try { ws.close(); } catch {} reject(new Error(`CDP timeout ${method}`)); }, timeoutMs);
    ws.on('open', () => ws.send(JSON.stringify({ id, method, params })));
    ws.on('message', (data) => {
      try {
        const msg = JSON.parse(data.toString());
        if (msg.id === id) {
          clearTimeout(timer);
          ws.close();
          if (msg.error) reject(new Error(msg.error.message || JSON.stringify(msg.error)));
          else resolve(msg);
        }
      } catch {}
    });
    ws.on('error', (e) => { clearTimeout(timer); reject(e); });
  });
}

export async function cdpEvaluate(port, expression, timeoutMs = 15000) {
  const r = await cdpSend(port, 'Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }, timeoutMs);
  if (r?.result?.exceptionDetails) throw new Error('JS error: ' + (r.result.exceptionDetails.text || 'exception'));
  return r?.result?.result?.value;
}

export async function cdpScreenshot(port, quality = 25) {
  // Snapshot JPEG q25 scale 0.5 (spec 3-viewer/logic). Never touches the screen.
  const r = await cdpSend(port, 'Page.captureScreenshot', { format: 'jpeg', quality }, 20000);
  return r?.result?.data || null; // base64
}

// Stealth: hide headless/automation traces from bot checks (login.mos.ru etc).
export const STEALTH_SOURCE = `(() => {
try {
  Object.defineProperty(navigator, 'webdriver', { get: () => undefined });
  Object.defineProperty(navigator, 'plugins', { get: () => [{}, {}, {}, {}, {}] });
  Object.defineProperty(navigator, 'languages', { get: () => ['ru-RU', 'ru', 'en-US', 'en'] });
  if (!window.chrome) Object.defineProperty(window, 'chrome', { get: () => ({ runtime: {} }) });
  const origQuery = window.navigator.permissions && window.navigator.permissions.query;
  if (origQuery) {
    window.navigator.permissions.query = (p) => (p && p.name === 'notifications')
      ? Promise.resolve({ state: Notification.permission })
      : origQuery(p);
  }
} catch (e) {}
})()`;

export async function applyStealth(port) {
  await cdpSend(port, 'Page.addScriptToEvaluateOnNewDocument', { source: STEALTH_SOURCE });
  // Headed-like UA (drop any Headless token).
  await cdpSend(port, 'Emulation.setUserAgentOverride', {
    userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
    acceptLanguage: 'ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7',
    platform: 'Win32',
  });
  // Page probes of the DevTools port must FAIL fast (refused-like).
  // A hanging probe is treated as "devtools open".
  await cdpSend(port, 'Fetch.disable').catch(() => {});
  await cdpSend(port, 'Network.setBlockedURLs', { urls: ['http://127.0.0.1/*', 'http://localhost/*', 'http://127.0.0.1:*/*'] }).catch(() => {});
}

// Live screencast: persistent CDP session, frames at ~10-15fps.
// onFrame(base64, sessionId) per Page.screencastFrame. Returns async stop().
export async function startScreencast(port, onFrame, opts = {}) {
  const wsUrl = await pageWsUrl(port);
  const ws = new WebSocket(wsUrl, { maxPayload: 64 * 1024 * 1024 });
  let cdpId = 1000;
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++cdpId;
    const timer = setTimeout(() => reject(new Error('CDP timeout ' + method)), 10000);
    const handler = (data) => {
      try {
        const msg = JSON.parse(data.toString());
        if (msg.id === id) { clearTimeout(timer); ws.off('message', handler); resolve(msg); }
      } catch {}
    };
    ws.on('message', handler);
    ws.send(JSON.stringify({ id, method, params }));
  });
  let stopped = false;
  ws.on('message', (data) => {
    if (stopped) return;
    try {
      const msg = JSON.parse(data.toString());
      if (msg.method === 'Page.screencastFrame' && msg.params) {
        onFrame(msg.params.data, msg.params.sessionId);
        ws.send(JSON.stringify({ id: ++cdpId, method: 'Page.screencastFrameAck', params: { sessionId: msg.params.sessionId } }));
      }
    } catch {}
  });
  await new Promise((resolve, reject) => {
    ws.on('open', resolve);
    ws.on('error', reject);
    setTimeout(() => reject(new Error('screencast connect timeout')), 10000);
  });
  await send('Page.startScreencast', {
    format: 'jpeg',
    quality: opts.quality || 80,
    maxWidth: opts.maxWidth || 1280,
    maxHeight: opts.maxHeight || 800,
    everyNthFrame: opts.everyNthFrame || 1,
  });
  return async () => {
    stopped = true;
    try { await send('Page.stopScreencast'); } catch {}
    try { ws.close(); } catch {}
  };
}

// Glide-only move (no click). Falls back to instant move if animation stalls.
export async function vmove(port, x, y, dur = 450) {
  const moveJs = `(function(){var X=${x},Y=${y},D=${dur};return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\\"27\\" height=\\"27\\" viewBox=\\"0 0 24 24\\"><path d=\\"M5 3l14 7-6 2-2 6z\\" fill=\\"#3d7bff\\" stroke=\\"white\\" stroke-width=\\"1.5\\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()`;
  try { await cdpEvaluate(port, moveJs, 8000); } catch { /* FALLBACK_NO_ANIM: click anyway */ }
  await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
}
export async function vclick(port, x, y, dur = 450) {
  const moveJs = `(function(){var X=${x},Y=${y},D=${dur};return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\\"27\\" height=\\"27\\" viewBox=\\"0 0 24 24\\"><path d=\\"M5 3l14 7-6 2-2 6z\\" fill=\\"#3d7bff\\" stroke=\\"white\\" stroke-width=\\"1.5\\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()`;
  try { await cdpEvaluate(port, moveJs, 8000); } catch { /* FALLBACK_NO_ANIM: click anyway */ }
  await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
  await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await cdpSend(port, 'Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  const ripJs = `(function(){var d=document.createElement("div");d.style.cssText="position:fixed;left:${x - 14}px;top:${y - 14}px;width:28px;height:28px;border:3px solid #3d7bff;border-radius:50%;z-index:2147483647;pointer-events:none;opacity:0.9;";document.body.appendChild(d);setTimeout(function(){d.remove();},450);return "OK";})()`;
  await cdpEvaluate(port, ripJs, 5000).catch(() => {});
}
