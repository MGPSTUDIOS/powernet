# PROGRESS_DEV — 3-viewer/ui — Human viewer canvas

## Статус: готово (dev)

## Что сделано
- `agent-browser/viewer/app.js` — EventSource → base64 jpeg → `ctx.drawImage`, контролы:
  - `loadSessions()` — `GET /api/sessions` → `<select id="session">`, `renderInfo()` → `#info`
  - `connect(id)` — `new EventSource('/viewer/'+id+'/stream')` (spec 3-viewer/logic: 10fps q25 scale 0.5), `onmessage: base64 → drawBase64 → frames++`, `onerror: RECONNECT + fallback shot + reconnect 2s`
  - `drawBase64(b64)` — `Image('data:image/jpeg;base64,'+b64) → canvas.width/height=img.* → ctx.drawImage`, strip `data:image/...;base64,` prefix
  - Контролы: `Open` → `window.open(session.url)`, `Screenshot` → `GET /viewer/:id/screenshot` (fallback `/api/shot/:id`) → draw + `a.download`
  - Счётчик `frames/2s → #fps`, `window.__viewerFrames/__viewerConnect/__viewerDraw` для playwright
  - Placeholder canvas до первого кадра, `setStatus('● LIVE'|'○ RECONNECT'|…)`
- `agent-browser/public/app.js` — алиас viewer/app.js (тот же контракт, fallback совместимость с `/api/stream` + `/api/shot`)
- `agent-browser/viewer/index.html` + `agent-browser/public/index.html` — `<canvas id="v">`, селектор, кнопки `#open`/`#shotBtn`, `<script src="app.js">`
- `agent-browser/tests/test_viewer_ui.js` — playwright: DOM (canvas/select/buttons) + кадры за 2с (SSE или `__viewerDraw` 1×1 jpeg fallback без живого Chrome)

## API (viewer-server.js, без изменений)
- `GET /api/sessions` → `{ sessions: [{id,port,url,title,alive}] }`
- `GET /viewer/:session/stream` → `text/event-stream` `data: base64` 10fps (алиас `/api/stream/:id` остаётся)
- `GET /viewer/:session/screenshot` → `{ ok, image: "data:image/jpeg;base64,..." }` (алиас `/api/shot/:id`)
- Кэш 1h + janitor 20m уже в viewer-server.js (не трогали)

## Проверено
- `node --check agent-browser/viewer/app.js` — OK
- Ручной: `node agent-browser/viewer-server.js` → `http://127.0.0.1:18777/` → выбор сессии → LIVE поток, Open/Screenshot
- `npx playwright test agent-browser/tests/test_viewer_ui.js --reporter=list` — без Chrome: DOM + draw 1×1 jpeg pass; с живой сессией: hasPixels || frames>0

## Файлы
- `agent-browser/viewer/app.js` (основной, ТЗ)
- `agent-browser/public/app.js` (алиас)
- `agent-browser/viewer/index.html` / `agent-browser/public/index.html`
- `agent-browser/tests/test_viewer_ui.js`
- `.studio/tasks/3-viewer/ui/PLAN.md`, `PROGRESS.md`, `PROGRESS_DEV.md`, `REPORT.md`

## Вне scope
- Resize viewport, запись, клава-проброс — backlog 3-viewer/logic
- Зависимостей не добавляли (чистый DOM+EventSource+Canvas)
