# PLAN — 3-viewer/ui — Human viewer canvas

## Цель
Человек смотрит сессии агентов как обычный сайт: выбор сессии, живой стрим 10fps, кнопки Open/Screenshot.

## Scope — что трогаем
- `agent-browser/public/index.html` — добавить `<canvas id="v">`, селектор `<select id="session">`, кнопки `Open/Screenshot`, подключить `app.js`
- `agent-browser/public/app.js` (алиас `agent-browser/viewer/app.js`) — весь UI: EventSource → base64 jpeg → ctx.drawImage
- `agent-browser/viewer/index.html` — копия public для адреса `viewer/`
- `agent-browser/tests/test_viewer_ui.js` — playwright: кадры за 2с

## Не трогаем
- `viewer-server.js`, `sessions.js` — уже дают `/api/sessions`, `/api/stream/:id` (SSE), `/api/shot/:id` (json base64)
- Стили — переиспользуем существующие из public/index.html, без фреймворков

## API viewer (существующий)
```
GET /api/sessions          -> { sessions: [{id,port,url,title,alive}] }
GET /api/stream/:id        -> text/event-stream, data: base64 jpeg (SSE)
GET /api/shot/:id          -> { ok, image: "data:image/jpeg;base64,..." }
```

## Логика app.js (минимальная)
1. `loadSessions()` — fetch /api/sessions → заполнить `<select>`
2. `connect(id)` — close старый EventSource, `new EventSource('/api/stream/'+id)`, `onmessage: base64 → Image → ctx.drawImage`
3. `draw(base64)` — `img.src='data:image/jpeg;base64,'+data`, `img.onload: canvas.width=img.width; canvas.height=img.height; ctx.drawImage(img,0,0)`
4. Контролы: `Open` → `window.open(session.url)`, `Screenshot` → fetch /api/shot + draw + download
5. Счётчик кадров `frames/2s → fps`, реконнект при `onerror` через 2s

## Риски
- SSE рвётся — реконнект + fallback на /api/shot
- base64 битый — try/catch, пропуск кадра
- Нет сессий — селектор пустой, canvas placeholder

## Вне scope
- Resize viewport, запись, клавиатурный проброс — backlog logic
- Зависимостей не добавляем (чистый DOM + EventSource + Canvas)
