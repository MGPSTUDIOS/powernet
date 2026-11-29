// viewer/app.js — EventSource -> base64 jpeg -> canvas, контролы
// API: GET /viewer/:id/stream (SSE 10fps q25 0.5x), GET /viewer/:id/screenshot, fallback /api/stream + /api/shot (viewer-server.js)
const canvas = document.getElementById('v');
const ctx = canvas.getContext('2d');
const sel = document.getElementById('session');
const openBtn = document.getElementById('open');
const shotBtn = document.getElementById('shotBtn');
const fpsEl = document.getElementById('fps');
const statusEl = document.getElementById('status');
const infoEl = document.getElementById('info');

let es = null, frames = 0, sessions = [], active = null, reconnectTimer = null;

async function loadSessions() {
  try {
    const r = await fetch('/api/sessions').then(r => r.json());
    sessions = r.sessions || [];
    sel.innerHTML = '';
    if (!sessions.length) {
      const o = document.createElement('option'); o.textContent = '— нет сессий —'; o.value = ''; sel.appendChild(o);
      setStatus('нет сессий');
      return;
    }
    for (const s of sessions) {
      const o = document.createElement('option');
      o.value = s.id; o.textContent = `${s.id} :${s.port} ${s.alive ? '●' : '○'} ${s.title || ''}`.trim();
      o.title = s.url || '';
      sel.appendChild(o);
    }
    if (!active || !sessions.find(s => s.id === active)) active = sessions[0].id;
    sel.value = active;
    renderInfo();
    connect(active);
  } catch { setStatus('ошибка загрузки сессий'); }
}

function renderInfo() {
  const s = sessions.find(x => x.id === active);
  if (infoEl) infoEl.textContent = s ? `${s.id} :${s.port} ${s.url || ''}` : '—';
}
function setStatus(t) { if (statusEl) statusEl.textContent = t; }

function drawBase64(b64) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => {
      canvas.width = img.width;
      canvas.height = img.height;
      canvas.style.width = '100%';
      canvas.style.height = 'auto';
      ctx.drawImage(img, 0, 0);
      resolve(true);
    };
    img.onerror = reject;
    img.src = 'data:image/jpeg;base64,' + b64.replace(/^data:image\/[^;]+;base64,/, '');
  });
}

function sseUrl(id) { return '/viewer/' + encodeURIComponent(id) + '/stream'; }
function shotUrl(id) { return '/viewer/' + encodeURIComponent(id) + '/screenshot'; }

function connect(id) {
  if (es) { try { es.close(); } catch {} es = null; }
  if (reconnectTimer) { clearTimeout(reconnectTimer); reconnectTimer = null; }
  if (!id) return;
  active = id;
  renderInfo();
  setStatus('подключение…');
  try {
    es = new EventSource(sseUrl(id));
    es.onopen = () => setStatus('● LIVE');
    es.onmessage = async (ev) => {
      if (!ev.data) return;
      try { await drawBase64(ev.data); frames++; } catch {}
    };
    es.onerror = () => {
      setStatus('○ RECONNECT');
      try { es.close(); } catch {}
      es = null;
      reconnectTimer = setTimeout(() => {
        fetch(shotUrl(id)).then(r => r.json()).then(j => {
          if (j.ok && j.image) drawBase64(j.image).catch(() => {});
          else return fetch('/api/shot/' + encodeURIComponent(id)).then(r => r.json()).then(j2 => {
            if (j2.ok && j2.image) drawBase64(j2.image).catch(() => {});
          }).catch(() => {});
        }).catch(() => {});
        connect(id);
      }, 2000);
    };
  } catch { setStatus('ошибка SSE'); }
}

if (sel) sel.addEventListener('change', () => connect(sel.value));
if (openBtn) openBtn.addEventListener('click', () => {
  const s = sessions.find(x => x.id === active);
  window.open(s?.url || 'about:blank', '_blank');
});
if (shotBtn) shotBtn.addEventListener('click', async () => {
  if (!active) return;
  setStatus('скриншот…');
  try {
    let j = await fetch(shotUrl(active)).then(r => r.json()).catch(() => null);
    if (!j || !j.ok) j = await fetch('/api/shot/' + encodeURIComponent(active)).then(r => r.json());
    if (j.ok && j.image) {
      await drawBase64(j.image.replace(/^data:image\/[^;]+;base64,/, ''));
      const a = document.createElement('a');
      a.href = j.image; a.download = active + '-' + Date.now() + '.jpg'; a.click();
      setStatus('скриншот готов');
    } else setStatus('ошибка скриншота: ' + (j.error || ''));
  } catch { setStatus('ошибка скриншота'); }
});

setInterval(() => {
  if (fpsEl) fpsEl.textContent = (frames / 2).toFixed(1) + ' fps';
  window.__viewerFrames = frames;
  frames = 0;
}, 2000);

ctx.fillStyle = '#0b0e13'; ctx.fillRect(0, 0, canvas.width, canvas.height);
ctx.fillStyle = '#8b94a3'; ctx.font = '14px system-ui';
ctx.fillText('выбери сессию — ждём кадр…', 16, 24);

loadSessions();
setInterval(loadSessions, 5000);
window.__viewerConnect = connect;
window.__viewerDraw = drawBase64;
