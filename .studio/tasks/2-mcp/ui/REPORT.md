# REPORT — 2-mcp/ui (Tool schemas & viewer integration)

**Ячейка:** 2-mcp/ui — MCP tool schemas & viewer integration (Task 4)  
**Дата:** 2026-11-29  
**Статус:** PLAN + TEST DONE → ждём APPROVED для impl  
**Исполнитель:** ячейка 2-mcp/ui (MGP STUDIOS)

## Что сделано (только файлы)
- `.studio/tasks/2-mcp/ui/PLAN.md` — строгие JSON Schema для 16 тулов (таблица required: `session`/`url`/`quality`/`scale`/`script`), `additionalProperties:false`, ошибки `{ok:false, error:"missing --url"}` вместо 500, viewer-интеграция (SSE `text/event-stream` 10fps q25 scale 0.5, `mcpServers.powernet` stdio+sse).
- `.studio/tasks/2-mcp/ui/PROGRESS.md` — прогресс ячейки.
- `agent-browser/tests/test_mcp_schemas.js` — 38 asserts, оффлайн, exit 0/1. Проверяет missing/invalid/extra/unknown + формат ошибки. Прогон: `node agent-browser/tests/test_mcp_schemas.js` → **PASS 38/38**.
- `agent-browser/mcp-server.js` — не патчили (plan-фаза), но схемы зафиксированы для патча `TOOL_SCHEMAS` + `validate()` до `switch` (см. PLAN.md).

## Ключевое решение
- Без новых зависимостей (без zod/ajv) — ручная валидация 40 строк, до `portOf()`/`cdpSend()` чтобы CDP-таймаут не маскировал ошибку схемы.
- `browser_screenshot` расширяется `quality:1-100 (default 25)` + `scale:0.1-1.0 (default 0.5)` + `format:jpeg|png` — проброс в `cdpScreenshot` (jpeg q25 640×400 как `PowerNet.Screenshots.ps1` TTL 1h).
- `session`/`id` = `default` запрещён, лишний ключ → `unexpected --<field>`, невалидный url → `invalid --url` (через `new URL` + allow `about:/data:/file:`).

## Проверка
```
node agent-browser/tests/test_mcp_schemas.js
# [result] 38 pass, 0 fail — PASS
```

## Следующий шаг (программист)
Патч `agent-browser/mcp-server.js:12-30` (константа TOOL_SCHEMAS) и `50-55` (ранний `validate` → `return err(...)`), проброс `quality`/`scale` в `cdpScreenshot`. Затем повтор теста + live smoke `callTool("browser_open", {})` → `{ok:false, error:"missing --url"}`.

## Вне scope (не делали)
- SSE MCP-транспорт (ячейка 2-mcp/logic), Rust-валидация в powernetd, resize/запись сессии.

---
**Для оркестратора:** ячейка 2-mcp/ui готова к проверке. Просьба внести в `ORCHESTRATOR_INBOX.md`:
`- [ ] 2026-11-29 ЭТАП 2 — mcp/ui — plan+test — tasks/2-mcp/ui/PLAN.md — @2-mcp/ui`
