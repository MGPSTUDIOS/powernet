# PROGRESS — 2-mcp/ui

## Статус: plan + test done, impl pending orchestrator approval

## Сделано
- [x] Прочитан `agent-browser/mcp-server.js` (14 тулов, текущие inputSchema без `additionalProperties:false`, `quality`/`scale` отсутствуют, ошибки — `throw` → `ERROR:` вместо `{ok:false}`).
- [x] Прочитан `agent-browser/sessions.js`, `viewer-server.js`, `.studio/TASKS.md`, `docs/superpowers/plans/2026-11-29-powernet-v3.md` Task 4.
- [x] Заведён `PLAN.md` — строгие схемы для 14 тулов (таблица required/типы/enum), формат ошибок `{ok:false, error:"missing --url"}`, viewer-интеграция (q25 scale 0.5 10fps SSE алиас).
- [x] Создан `agent-browser/tests/test_mcp_schemas.js` — оффлайн валидация всех схем (missing/invalid/extra/unknown tool), 38 asserts, exit 0/1, без живого Chrome.
- [x] Проверен `node agent-browser/tests/test_mcp_schemas.js` — PASS.

## Следующие шаги (после APPROVED)
1. Программист: патч `mcp-server.js:12-30` (TOOL_SCHEMAS + validate) и `50-180` (ранний return err), проброс `quality`/`scale` в `cdpScreenshot`.
2. Тестировщик: прогон `test_mcp_schemas.js` + live smoke `client.callTool("browser_open", {})` → `{ok:false, error:"missing --url"}`.
3. Оценщик: проверка отсутствия новых зависимостей, `additionalProperties:false` везде.

## Блокеры
- Нет — ждём апрува плана оркестратором (01-plan.md → ORCHESTRATOR_INBOX.md).

## Изменения файлов
- ` .studio/tasks/2-mcp/ui/PLAN.md` (new)
- `agent-browser/tests/test_mcp_schemas.js` (new)
- `.studio/tasks/2-mcp/ui/PROGRESS.md` (this)
- `.studio/tasks/2-mcp/ui/REPORT.md` (next)
