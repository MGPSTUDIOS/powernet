# agent-browser — параллельные виртуальные браузеры для агентов

Человек пользуется компьютером, агенты работают в **изолированных headless-браузерах**.
Реальная мышь/клавиатура/фокус **никогда не трогаются** — только CDP.

## Почему Node.js, а не Python / C++

- Node 24 уже стоит. Python 3.14 тоже есть, но тогда было бы два рантайма
  (MCP + вьювер + CDP-клиент). Один Node покрывает всё.
- C++ (g++ 15 есть) — оверхед: CDP/WebSocket/JSON/MCP вручную, сборка GUI
  долгая, а браузер всё равно Chromium. Профита ноль.
- dotnet SDK и Rust в системе отсутствуют — тянуть тулчейны ради этой задачи не надо.
- Вьювер — сначала Node HTTP + окно Chrome `--app` (выглядит как отдельное
  приложение, ноль новых зависимостей). При желании позже завернуть в Electron,
  код переедет без изменений.

## Состав

| Файл | Что делает |
|---|---|
| `sessions.js` | Общие сессии: порты 9224–9323, профили `%TEMP%\powernet_sess_*`, CDP-клиент (`ws`) |
| `mcp-server.js` | MCP stdio-сервер, 15 tools, только виртуальный ввод |
| `viewer-server.js` | HTTP `127.0.0.1:18777` — сетка сессий со скриншотами |
| `launch-app.js` | Открывает вьювер отдельным `--app`-окном |
| `public/index.html` | Морда вьювера |

Общее хранилище сессий с PowerShell: `%APPDATA%\POWERNET\sessions.json`.

## Запуск

```cmd
cd "C:\Users\GeGubarenkov\Desktop\POWERSHELL NET\agent-browser"
npm install
node viewer-server.js        :: вьювер http://127.0.0.1:18777
node launch-app.js           :: вьювер отдельным окном-приложением
node mcp-server.js           :: MCP stdio (сам не запускай, его зовёт клиент)
```

Или из корня: `viewer-app.cmd`.

## MCP в opencode

В `opencode.json`:

```json
{
  "mcp": {
    "powernet": {
      "type": "local",
      "command": ["node", "C:/Users/GeGubarenkov/Desktop/POWERSHELL NET/agent-browser/mcp-server.js"]
    }
  }
}
```

Tools: `session_create/list/kill`, `browser_open/info/text`,
`browser_click_selector/click_text/click_coords`, `browser_type/insert/press/scroll/js/screenshot`.

Запреты в MCP-режиме: `native-*` нет вообще, `Ctrl+V/Ctrl+A` отклоняются
(нет общего буфера с человеком) — вместо них `browser_insert`.

## PowerShell-сессии (без MCP)

```powershell
.\POWERNET.cmd --action session-create --id agent-1 --url https://example.com
.\POWERNET.cmd --session agent-1 --action info        # CDP, мышь не двигается
.\POWERNET.cmd --session agent-1 --action text
.\POWERNET.cmd --session agent-1 --action click-coords --x 300 --y 400
.\POWERNET.cmd --session agent-1 --action type-cdp --text "hello"
.\POWERNET.cmd --session agent-1 --action press --key Enter
.\POWERNET.cmd --session agent-1 --action cdp-scroll --deltaY -600
.\POWERNET.cmd --action session-list
.\POWERNET.cmd --action session-kill --id agent-1
```

`native-*` теперь по умолчанию заблокированы:
`{"ok":false,...}` + подсказка CDP-замены. Форс: `--allow-native`.
