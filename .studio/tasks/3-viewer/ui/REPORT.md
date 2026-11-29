# REPORT — 3-viewer/ui — Human viewer canvas

## Что сделано
- `agent-browser/public/index.html` — переписан: `<canvas id="v">`, `<select id="session">`, кнопки `#open`/`#shotBtn`, подключает `app.js`
- `agent-browser/public/app.js` — EventSource → base64 jpeg → `ctx.drawImage`, селектор сессий, контролы Open (window.open url) / Screenshot (fetch /api/shot + draw + download), счётчик fps/2с, реконнект 2с
- `agent-browser/viewer/index.html` + `agent-browser/viewer/app.js` — алиасы по ТЗ (viewer/app.js)
- `agent-browser/tests/test_viewer_ui.js` — playwright: проверка DOM (canvas, селектор, кнопки) и кадров за 2с (SSE или fallback draw)

## Как проверить
```ps
node agent-browser/viewer-server.js
# в другом терминале
npx playwright test agent-browser/tests/test_viewer_ui.js --reporter=list
# или вручную: http://127.0.0.1:18777/ — выбрать сессию, видеть LIVE поток
node --check agent-browser/public/app.js
```

## Связи
- Использует существующие `GET /api/sessions`, `GET /api/stream/:id` (SSE), `GET /api/shot/:id` из `viewer-server.js` — без изменений сервера
- Совместимо с janitor 20m и `startScreencast` из `sessions.js`

## Риски
- Без живой сессии тест кадров проверяет ручной `__viewerDraw` 1×1 jpeg — не требует Chrome
- SSE base64 битый — пропуск кадра, не падает

## Файлы
- `.studio/tasks/3-viewer/ui/PLAN.md`
- `.studio/tasks/3-viewer/ui/PROGRESS.md`
- `.studio/tasks/3-viewer/ui/REPORT.md`
- `agent-browser/public/index.html`
- `agent-browser/public/app.js`
- `agent-browser/viewer/index.html`
- `agent-browser/viewer/app.js`
- `agent-browser/tests/test_viewer_ui.js`
