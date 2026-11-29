# План ячейки docs/forks — Task 8

**Роль:** доки, аудит форков, Wordwall realism
**Задача из master-плана:** Task 8 · `docs/superpowers/plans/2026-11-29-powernet-v3.md`

## Цель

Зафиксировать intent v3 в `docs/superpowers/specs/`, опубликовать `docs/FORKS_AUDIT.md` (топ-5 форков что украсть) и закрыть realism-инвариант Wordwall тестом `tests/test_wordwall_realism.ps1` (AddHomeworkSubmission только после 18с+ и time 35-50с).

## Файлы ячейки

- Create: `docs/superpowers/specs/2026-11-29-powernet-v3-design.md` (копия intent из brainstorm/plans)
- Create: `docs/FORKS_AUDIT.md` (5 форков + что красть/игнорить)
- Create: `.studio/tasks/docs/{PLAN,PROGRESS,REPORT}.md`
- Create: `tests/test_wordwall_realism.ps1` (Assert-Realism + 7 кейсов, exit 1 на FAIL)

## Зависимости

Потребляет Tasks 1-7 (powernetd, shim, MCP, viewer). Отдаёт доку для публикации `@mgp-studios/powernet` и `MGP-STUDIOS/powernet` README.

## Шаги (5 из плана)

1. **Failing test:** `tests/test_wordwall_realism.ps1` — `Assert-Realism -elapsed 8 -submittedTime 8200` должен Throw. До фиксы — FAIL.
2. **Run fail:** `powershell -File tests/test_wordwall_realism.ps1` → FAIL.
3. **Implement:**
   - `docs/superpowers/specs/2026-11-29-powernet-v3-design.md` — перенос Global Constraints + Architecture + Review Focus из plans.
   - `docs/FORKS_AUDIT.md` — 5 форков (playwright-mcp, stagehand, chromiumoxide, agent-browser forks, puppeteer MCP) + backlog.
   - `tests/test_wordwall_realism.ps1` — функция `Assert-WordwallRealism` (elapsed≥18, time 35-50с) + helper `Should-Throw`.
4. **Run pass:** `powershell -File tests/test_wordwall_realism.ps1` → PASS (7/7).
5. **Commit:** `git add docs/ tests/ .studio/tasks/docs/` → `docs: audit forks and realism fix`

## Интерфейсы

- Consumes: `powernetd/src/*`, `agent-browser/*`, `POWERNET.ps1` (real-play flow Reject-all → Start → 12s wait → submit)
- Produces: спека для `lib/PowerNet.Screenshots.ps1` TTL 1h и viewer q25/scale 0.5 инвариантов

## Риски / вне скоупа

- Реальная сеть Wordwall не трогается (только локальный assert на elapsed/time).
- Публикация npm/crates — ячейка 7, здесь только доки.
- Форки POWERNET прямые отсутствуют — берём ближайшие аналоги (честно указано).
