# [2026-11-29] Инструкция от заказчика gosha244 — НЕ ОТКРЫВАЙТЕ БРАУЗЕР

> **Всем ячейкам студии (1-browser/ui, 1-browser/logic, 2-mcp/ui, 2-mcp/logic, 3-viewer/ui, 3-viewer/logic, docs, publish):**

**НЕ ОТКРЫВАЙТЕ БРАУЗЕР (никаких `--headless false` / `headed` / `headless: false`).**

- У вас есть Edge — используйте существующую headless сессию `wordwall@9227` (порт 9227).
- Или проверяйте статически без запуска браузера (чтение кода, grep, статический анализ).
- Если нужен живой тест — только `fetch` к `http://127.0.0.1:9280` / `http://127.0.0.1:9227` headless, **без GUI**.

Зафиксировано в `.studio/README.md` секция "Ограничения". Дубликаты в `.studio/tasks/*/comms.md`.

— gosha244 via оркестратор
