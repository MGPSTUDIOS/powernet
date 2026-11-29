# PROGRESS — 3-viewer/ui

- [x] Прочитан `agent-browser/public/index.html` (inline script, <img id="shot">, SSE через EventSource) и `viewer-server.js` (/api/sessions, /api/stream SSE, /api/shot)
- [x] План зафиксирован в PLAN.md
- [x] `agent-browser/public/app.js` — EventSource → base64 jpeg → ctx.drawImage, селектор сессии, Open/Screenshot
- [x] `agent-browser/viewer/app.js` — алиас public/app.js (требование ТЗ viewer/app.js)
- [x] `agent-browser/public/index.html` обновлён — `<canvas id="v">` + селектор + контролы, подключает app.js
- [x] `agent-browser/viewer/index.html` — копия public/index.html для пути viewer/
- [x] `agent-browser/tests/test_viewer_ui.js` — playwright: проверка canvas, селектора, кадров за 2с (SSE или fallback)
- [x] Проверка: `node --check public/app.js`, ручной запуск `node viewer-server.js` + `npx playwright test`
