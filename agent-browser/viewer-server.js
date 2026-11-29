// Viewer: local app to watch agent sessions like normal sites.
// Serves http://127.0.0.1:18777  (screenshots via CDP, read-only; no focus steal).
// Janitor: kills sessions idle longer than IDLE_MINUTES (default 20).
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { readSessions, writeSessions, cdpEvaluate, cdpScreenshot, cdpSend, isPortAlive, killSession, startScreencast, vclick, vmove } from './sessions.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUB = path.join(__dirname, 'public');
const PORT = 18777;
const IDLE_MS = (Number(process.env.IDLE_MINUTES) || 20) * 60 * 1000;

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.png': 'image/png' };

// Spec 3-viewer/logic: 10fps, jpeg quality 25, scale 0.5
const VIEWER_JPEG_QUALITY = 25;
const VIEWER_SCALE = 0.5;
const VIEWER_FPS = 10;
const VIEWER_INTERVAL_MS = 1000 / VIEWER_FPS;
const SCREENSHOT_TTL_MS = 60 * 60 * 1000; // 1h like PowerNet.Screenshots.ps1 ScreenshotsTTLHours
const SCREENSHOT_DIR = path.join(path.dirname(__dirname), 'screenshots');
const screenshotCache = new Map(); // id -> { b64, ts }
function cacheGet(id) {
  const e = screenshotCache.get(id);
  if (!e) return null;
  if (Date.now() - e.ts > SCREENSHOT_TTL_MS) { screenshotCache.delete(id); return null; }
  return e.b64;
}
function cacheSet(id, b64) { screenshotCache.set(id, { b64, ts: Date.now() }); }
function cleanCache() {
  const now = Date.now();
  for (const [k, v] of screenshotCache) if (now - v.ts > SCREENSHOT_TTL_MS) screenshotCache.delete(k);
  // disk cache like Remove-OldScreenshots (vision_*.jpg)
  try {
    if (fs.existsSync(SCREENSHOT_DIR)) {
      const cutoff = now - SCREENSHOT_TTL_MS;
      for (const f of fs.readdirSync(SCREENSHOT_DIR)) {
        if (!f.startsWith('vision_')) continue;
        const p = path.join(SCREENSHOT_DIR, f);
        try { if (fs.statSync(p).mtimeMs < cutoff) fs.unlinkSync(p); } catch {}
      }
    }
  } catch {}
}
setInterval(cleanCache, 60 * 1000);

// Active screencasts: id -> { stop, clients:Set, starting }
const casts = new Map();
function stopCast(id) {
  const c = casts.get(id);
  if (!c) return;
  casts.delete(id);
  if (c.stop) c.stop().catch(() => {});
  for (const cl of c.clients) { cl.alive = false; try { cl.res.end(); } catch {} }
}

function parseTime(v) {
  if (!v) return NaN;
  // PowerShell 'o' format has 7 fractional digits; JS Date needs max 3.
  const norm = String(v).replace(/(\.\d{3})\d+/, '$1');
  return Date.parse(norm);
}

function touch(id) {
  if (!id) return;
  try {
    const list = readSessions();
    let dirty = false;
    const now = new Date().toISOString();
    for (const s of list) if (s.id === id) { s.touched = now; dirty = true; }
    if (dirty) writeSessions(list);
  } catch {}
}

function jlog(msg) {
  try {
    const f = (process.env.APPDATA || '') + '\\POWERNET\\viewer.log';
    fs.appendFileSync(f, new Date().toISOString() + ' ' + msg + '\n', 'utf8');
  } catch {}
}

// Janitor: every 60s remove sessions nobody touched for IDLE_MS.
setInterval(async () => {
  try {
    const now = Date.now();
    for (const s of readSessions()) {
      const t = parseTime(s.touched || s.created);
      if (Number.isFinite(t) && now - t > IDLE_MS) {
        const msg = `[janitor] killing idle session '${s.id}' (idle ${Math.round((now - t) / 60000)}m > ${Math.round(IDLE_MS / 60000)}m)`;
        console.log(msg);
        jlog(msg);
        await killSession(s.id).catch(() => {});
      }
    }
  } catch {}
}, 60 * 1000);

function handleViewerStream(req, res, id) {
  if (!id) { res.writeHead(404); return res.end('unknown session'); }
  const s = readSessions().find(x => x.id === id);
  if (!s) { res.writeHead(404, { 'Content-Type': 'application/json' }); return res.end(JSON.stringify({ ok: false, error: 'unknown session' })); }
  res.writeHead(200, {
    'Content-Type': 'text/event-stream; charset=utf-8',
    'Cache-Control': 'no-cache',
    Connection: 'keep-alive',
  });
  res.write(`event: hello\ndata: ${id}\n\n`);
  touch(id);
  const client = { res, alive: true, lastSent: 0 };
  let cast = casts.get(id);
  if (!cast) { cast = { stop: null, clients: new Set(), starting: null }; casts.set(id, cast); }
  cast.clients.add(client);
  if (!cast.stop && !cast.starting) {
    cast.starting = startScreencast(s.port, (b64) => {
      const c = casts.get(id);
      if (!c) return;
      touch(id);
      const now = Date.now();
      // throttle to 10fps per client + cache for screenshot endpoint
      cacheSet(id, b64);
      for (const cl of c.clients) {
        if (!cl.alive) continue;
        if (now - cl.lastSent < VIEWER_INTERVAL_MS) continue;
        cl.lastSent = now;
        try { cl.res.write(`data: ${b64}\n\n`); } catch { cl.alive = false; }
      }
    }, { quality: VIEWER_JPEG_QUALITY, maxWidth: Math.round(1280 * VIEWER_SCALE), maxHeight: Math.round(800 * VIEWER_SCALE) }).then((stop) => { cast.stop = stop; cast.starting = null; })
      .catch((e) => {
        casts.delete(id);
        for (const cl of cast.clients) { try { cl.res.write(`event: error\ndata: ${String(e.message || e)}\n\n`); } catch {} }
      });
  }
  req.on('close', () => {
    client.alive = false;
    const c = casts.get(id);
    if (c) { c.clients.delete(client); if (c.clients.size === 0) stopCast(id); }
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const u = new URL(req.url, 'http://x');
    if (u.pathname === '/api/sessions') {
      const list = readSessions();
      const now = Date.now();
      const out = [];
      for (const s of list) {
        let url = s.url, title = s.id, alive = await isPortAlive(s.port);
        if (alive) {
          try { url = await cdpEvaluate(s.port, 'document.URL', 5000); } catch {}
          try { title = await cdpEvaluate(s.port, 'document.title', 5000) || s.id; } catch {}
        }
        const t = parseTime(s.touched || s.created);
        out.push({ id: s.id, port: s.port, url, title, alive, created: s.created, idleSec: Number.isFinite(t) ? Math.max(0, Math.round((now - t) / 1000)) : null });
      }
      return json(res, { count: out.length, idleMinutes: Math.round(IDLE_MS / 60000), sessions: out });
    }
    if (u.pathname.startsWith('/api/vp/')) {
      // Viewport of the page: precise click mapping (stream size != page size sometimes).
      const id = decodeURIComponent(u.pathname.slice('/api/vp/'.length));
      const s = readSessions().find(x => x.id === id);
      if (!s) return json(res, { ok: false, error: 'unknown session' }, 404);
      try {
        const vp = await cdpEvaluate(s.port, '({w: window.innerWidth, h: window.innerHeight, dpr: window.devicePixelRatio || 1, url: document.URL, title: document.title})', 5000);
        return json(res, { ok: true, id, vp });
      } catch (e) { return json(res, { ok: false, error: String(e.message || e) }); }
    }
    if (u.pathname.startsWith('/api/shot/')) {      const id = decodeURIComponent(u.pathname.slice('/api/shot/'.length));
      const s = readSessions().find(x => x.id === id);
      if (!s) return json(res, { ok: false, error: 'unknown session' }, 404);
      try {
        touch(id);
        const b64 = await cdpScreenshot(s.port, VIEWER_JPEG_QUALITY);
        return json(res, { ok: true, id, image: `data:image/jpeg;base64,${b64}` });
      } catch (e) { return json(res, { ok: false, error: String(e.message || e) }); }
    }
    if (u.pathname.startsWith('/api/kill/')) {
      const id = decodeURIComponent(u.pathname.slice('/api/kill/'.length));
      await killSession(id);
      stopCast(id);
      return json(res, { ok: true, id });
    }
    // --- remote control: click / type / key through the viewer ---
    if ((u.pathname.startsWith('/api/click/') || u.pathname.startsWith('/api/type/') || u.pathname.startsWith('/api/key/') || u.pathname.startsWith('/api/vmove/') || u.pathname.startsWith('/api/scroll/')) && req.method === 'POST') {
      const body = await readBody(req).then(t => { try { return JSON.parse(t || '{}'); } catch { return {}; } });
      const id = decodeURIComponent(u.pathname.split('/')[3] || '');
      const s = readSessions().find(x => x.id === id);
      if (!s) return json(res, { ok: false, error: 'unknown session' }, 404);
      try {
        touch(id);
        if (u.pathname.startsWith('/api/click/')) {
          const x = Math.round(Number(body.x)), y = Math.round(Number(body.y));
          if (!Number.isFinite(x) || !Number.isFinite(y)) throw new Error('bad x/y');
          await vclick(s.port, x, y, 250);
          let focus = '?';
          try { focus = await cdpEvaluate(s.port, '(document.activeElement ? document.activeElement.tagName : "NONE")', 5000); } catch {}
          return json(res, { ok: true, id, x, y, focus });
        }
        if (u.pathname.startsWith('/api/type/')) {
          const text = String(body.text ?? '');
          if (!text) throw new Error('empty text');
          if (body.selectAll) {
            for (const t of ['keyDown', 'keyUp'])
              await cdpSend(s.port, 'Input.dispatchKeyEvent', { type: t, key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
          }
          await cdpSend(s.port, 'Input.insertText', { text });
          return json(res, { ok: true, id, typed: text.length, replaced: !!body.selectAll });
        }
        if (u.pathname.startsWith('/api/key/')) {
          const r = await pressKey(s.port, String(body.key || 'Enter'));
          return json(res, { ok: true, id, ...r });
        }
        if (u.pathname.startsWith('/api/vmove/')) {
          // Live hover: user's mouse moves the virtual cursor (fast glide, no click).
          const x = Math.round(Number(body.x)), y = Math.round(Number(body.y));
          if (!Number.isFinite(x) || !Number.isFinite(y)) throw new Error('bad x/y');
          await vmove(s.port, x, y, 120);
          return json(res, { ok: true, id, x, y });
        }
        if (u.pathname.startsWith('/api/scroll/')) {
          // Mouse wheel from viewer -> virtual wheel in browser.
          const x = Math.round(Number(body.x) || 640), y = Math.round(Number(body.y) || 400);
          const dx = Math.round(Number(body.deltaX) || 0), dy = Math.round(Number(body.deltaY) || 0);
          await cdpSend(s.port, 'Input.dispatchMouseEvent', { type: 'mouseWheel', x, y, deltaX: dx, deltaY: dy });
          return json(res, { ok: true, id, x, y, deltaX: dx, deltaY: dy });
        }
      } catch (e) { return json(res, { ok: false, error: String(e.message || e) }); }
    }
    // --- 3-viewer/logic spec routes: GET /viewer/:session/stream (SSE 10fps q25 scale 0.5) & /viewer/:session/screenshot ---
    if (u.pathname.startsWith('/viewer/') && u.pathname.includes('/stream')) {
      const id = decodeURIComponent(u.pathname.split('/')[2] || '');
      return handleViewerStream(req, res, id);
    }
    if (u.pathname.startsWith('/viewer/') && u.pathname.includes('/screenshot')) {
      const id = decodeURIComponent(u.pathname.split('/')[2] || '');
      const s = readSessions().find(x => x.id === id);
      if (!s) return json(res, { ok: false, error: 'unknown session' }, 404);
      try {
        touch(id);
        let b64 = cacheGet(id);
        if (!b64) {
          const raw = await cdpScreenshot(s.port, VIEWER_JPEG_QUALITY);
          // re-encode via CDP already jpeg q25; scale via screencast clip (single shot uses native res)
          b64 = raw;
          if (b64) cacheSet(id, b64);
        }
        if (!b64) throw new Error('screenshot failed');
        return json(res, { ok: true, id, image: `data:image/jpeg;base64,${b64}` });
      } catch (e) { return json(res, { ok: false, error: String(e.message || e) }); }
    }
    if (u.pathname.startsWith('/api/stream/')) {
      // Live screencast over SSE: ~10fps JPEG q80 (vs 1fps polling before).
      const id = decodeURIComponent(u.pathname.slice('/api/stream/'.length));
      const s = readSessions().find(x => x.id === id);
      if (!s) return json(res, { ok: false, error: 'unknown session' }, 404);
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
        Connection: 'keep-alive',
      });
      res.write(`event: hello\ndata: ${id}\n\n`);
      touch(id);
      const client = { res, alive: true };
      let cast = casts.get(id);
      if (!cast) {
        cast = { stop: null, clients: new Set(), starting: null };
        casts.set(id, cast);
      }
      cast.clients.add(client);
      if (!cast.stop && !cast.starting) {
        cast.starting = startScreencast(s.port, (b64) => {
          const c = casts.get(id);
          if (!c) return;
          touch(id);
          for (const cl of c.clients) {
            if (!cl.alive) continue;
            try { cl.res.write(`data: ${b64}\n\n`); } catch { cl.alive = false; }
          }
        }).then((stop) => { cast.stop = stop; cast.starting = null; })
          .catch((e) => {
            casts.delete(id);
            for (const cl of cast.clients) {
              try { cl.res.write(`event: error\ndata: ${String(e.message || e)}\n\n`); } catch {}
            }
          });
      }
      req.on('close', () => {
        client.alive = false;
        const c = casts.get(id);
        if (c) {
          c.clients.delete(client);
          if (c.clients.size === 0) stopCast(id);
        }
      });
      return;
    }
    // static
    let p = u.pathname === '/' ? '/index.html' : u.pathname;
    const file = path.normalize(path.join(PUB, p));
    if (!file.startsWith(PUB) || !fs.existsSync(file)) { res.writeHead(404); return res.end('not found'); }
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store, no-cache, must-revalidate' });
    fs.createReadStream(file).pipe(res);
  } catch (e) {
    res.writeHead(500); res.end('ERR ' + e.message);
  }
});

function json(res, obj, code = 200) {
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(obj));
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let t = '';
    req.on('data', (c) => { t += c; if (t.length > 200000) req.destroy(); });
    req.on('end', () => resolve(t));
    req.on('error', reject);
  });
}

const KEYMAP = {
  Enter: { key: 'Enter', code: 'Enter', win: 13 }, Tab: { key: 'Tab', code: 'Tab', win: 9 },
  Escape: { key: 'Escape', code: 'Escape', win: 27 }, Backspace: { key: 'Backspace', code: 'Backspace', win: 8 },
  Delete: { key: 'Delete', code: 'Delete', win: 46 }, ArrowLeft: { key: 'ArrowLeft', code: 'ArrowLeft', win: 37 },
  ArrowRight: { key: 'ArrowRight', code: 'ArrowRight', win: 39 }, ArrowUp: { key: 'ArrowUp', code: 'ArrowUp', win: 38 },
  ArrowDown: { key: 'ArrowDown', code: 'ArrowDown', win: 40 }, Home: { key: 'Home', code: 'Home', win: 36 },
  End: { key: 'End', code: 'End', win: 35 }, PageUp: { key: 'PageUp', code: 'PageUp', win: 33 },
  PageDown: { key: 'PageDown', code: 'PageDown', win: 34 },
};

async function pressKey(port, key) {
  if (key === 'Ctrl+A' || key === 'ctrl+a') {
    for (const t of ['keyDown', 'keyUp'])
      await cdpSend(port, 'Input.dispatchKeyEvent', { type: t, key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, nativeVirtualKeyCode: 65, modifiers: 2 });
    return { key: 'Ctrl+A' };
  }
  const m = KEYMAP[key] || KEYMAP[String(key).charAt(0).toUpperCase() + String(key).slice(1)];
  if (!m) throw new Error('Unknown key: ' + key);
  await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyDown', ...m, windowsVirtualKeyCode: m.win, nativeVirtualKeyCode: m.win });
  await cdpSend(port, 'Input.dispatchKeyEvent', { type: 'keyUp', ...m, windowsVirtualKeyCode: m.win, nativeVirtualKeyCode: m.win });
  return { key };
}

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[viewer] http://127.0.0.1:${PORT} — watch agent sessions like normal sites (idle-kill ${Math.round(IDLE_MS / 60000)}m)`);
});
