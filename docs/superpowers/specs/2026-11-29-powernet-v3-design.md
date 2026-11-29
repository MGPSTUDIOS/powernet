# POWERNET v3 — Design Spec (intent из brainstorm)

> Копия intent из `docs/superpowers/plans/2026-11-29-powernet-v3.md` · 2026-11-29 · MGP STUDIOS / gosha244

## Intent (что строим)

Первоклассный браузер для ИИ-агентов: параллельно изолированные сессии Edge/Chrome по CDP, MCP для агентов и SSE-вьюер для человека. Быстрее консоли, без shell-прослойки, headless-стабилен на всех машинах.

**Пользователь — ИИ-агент (opencode/Claude), наблюдатель — человек через viewer.**

## Architecture

```
Rust-демон powernetd (tokio + chromiumoxide + axum)  ← владеет всем
  ├─ CDP 127.0.0.1:9224-9323 (сессия = порт + профиль %TEMP%/powernet_sess_*)
  ├─ HTTP 127.0.0.1:9280  GET /status, POST /open, /sessions, /screenshot, /js
  ├─ SSE  /viewer/:session/stream  10fps jpeg q25 scale 0.5  TTL cache 1h
  └─ sessions.json %APPDATA%\POWERNET\sessions.json (atomic tmp+rename UTF-8)

Node — тонкие клиенты к демону (без CDP напрямую, без shell)
  ├─ agent-browser/mcp-server.js  stdio + (опц. SSE)  14 тулов, schema-валидация ДО CDP
  └─ agent-browser/viewer-server.js  http://127.0.0.1:18777  janitor 20m

PowerShell-шим POWERNET.ps1  сохраняет совместимость v2
  └─ если 127.0.0.1:9280/status отвечает → прокси open/screenshot/js к демону, иначе fallback к PS/CDP
```

## Tech Stack

Rust (tokio, chromiumoxide, axum, serde), Node 20 (ws, @modelcontextprotocol/sdk), PowerShell 5.1, Edge/Chrome CDP, MCP stdio/SSE.

## Global Constraints

- Browser: edge|chrome|auto, headless и headed (headed без десктопа → fallback headless)
- MCP быстрее консоли: прямой `fetch(9280)` без shell
- Rust новее Python — новая логика только на Rust
- Публикация: `npm @mgp-studios/powernet` + `crates.io powernet`, автор `MGP STUDIOS BY gosha244`, GitHub `MGP-STUDIOS/powernet`
- Только оркестратор пишет заказчику; рабочие — только в `.studio/tasks/*/`
- Sess isolation: каждая сессия — свой порт и профиль, общий `sessions.json`
- Версия 3.x, PS 5.1 без `??`, без `Set-Content` на кириллицу (UTF-8 BOM через `[IO.File]::WriteAllText`)

## Interfaces (контракт v3)

| Слой | Метод | Ошибка |
|------|-------|--------|
| powernetd | `POST /open {session,url}` | `400 {ok:false,error:"invalid url"}` пусто/без схемы — не крашит демон |
| powernetd | `POST /screenshot {session,quality,scale}` | `{ok:false,error:"CDP timeout ..."}` 30с таймаут, не вешает соседние сессии |
| viewer | `GET /viewer/:session/stream` | `text/event-stream` 10fps, 404 если unknown session |
| viewer | `GET /viewer/:session/screenshot` | `{ok:false,error:"unknown session"}` |
| mcp | `callTool open {session,url}` | `{ok:false,error:"missing --url"}` / `"invalid --url"` 400, не 500 |

## Real-play (Wordwall) — realism invariant

```
Reject-all cookies → Start → ждать 12-15с (игра грузится, canvas)
→ играть → ждать минимум 18с total, human-time 35-50с
→ только потом POST /MyResultsAjax/AddHomeworkSubmission
```

Нарушение (быстрый <10с submit, time <18с или time вне 35-50с) → учитель не видит результат, `Max - Waiting For Debugger` ест CDP если баннер не закрыт.

## Review Focus (что проверяет ревью на PR)

1. `open` невалидный URL → `{ok:false,error:"invalid url"}` не краш
2. `screenshot` CDP таймаут 30с → `{ok:false,error:"CDP timeout ..."}` изоляция
3. 2 параллельные сессии на один hwId → вторая не перезатирает профиль первой (разные `powernet_sess_*` и порты)
4. cookie banner не закрыт → click зависает (нужен reject-all перед name-entry)
5. `/AddHomeworkSubmission` без 12-15с ожидания → time 35-50с обязателен

## Task Map

1. `1-browser/logic` — Rust powernetd core
2. `1-browser/ui` — PS shim parity
3. `2-mcp/logic` — MCP stdio bridge к powernetd
4. `2-mcp/ui` — strict JSON Schemas + SSE док
5. `3-viewer/logic` — SSE 10fps q25 scale 0.5 TTL 1h
6. `3-viewer/ui` — human canvas (EventSource → base64 → drawImage)
7. Publishing — npm/crates метаданные
8. Docs/forks/Wordwall realism — этот док + FORKS_AUDIT.md + test_wordwall_realism.ps1

## Что НЕ делаем (YAGNI)

- Полный chromiumoxide capture-screenshot через WS (заглушка → апгрейд когда нужен)
- Ретрай-очередь в PS шиме (делегируем демону)
- Record/resize viewport (backlog 3-viewer)
- Python-логика (заменена Rust)
