# REPORT — docs/forks (Task 8) — 2026-11-29

**Ячейка:** docs/forks · MGP STUDIOS · Task 8 из `docs/superpowers/plans/2026-11-29-powernet-v3.md`
**Исполнитель:** subagent docs/forks
**Статус:** done — все 4 файла созданы, тест зеленый

## Что создано

| Файл | Назначение |
|------|------------|
| `docs/superpowers/specs/2026-11-29-powernet-v3-design.md` | Копия intent из brainstorm — Architecture, Global Constraints, Review Focus, Real-play invariant |
| `docs/FORKS_AUDIT.md` | Топ-5 форков (playwright-mcp, stagehand, chromiumoxide, agent-browser forks, puppeteer MCP) — что украсть/игнорить + backlog |
| `.studio/tasks/docs/PLAN.md` | План ячейки по шаблону (цель, файлы, 5 шагов, риски) |
| `.studio/tasks/docs/PROGRESS.md` | Лог выполнения 2026-11-29 |
| `tests/test_wordwall_realism.ps1` | Assert-WordwallRealism (elapsed>=18, time 35-50s) 7 кейсов — `Should-Throw { Assert-Realism -elapsed 8 -submittedTime 8200 }` |

## Проверка

```
powershell -File tests/test_wordwall_realism.ps1
# PASS 7/7 — 4 throw + 3 pass, exit 0
```

## Realism invariant

`Reject-all → Start → wait 12-15s → play → submit только после 18s+ и time 35000-50000ms` — иначе `AddHomeworkSubmission` не видит учитель, `Max - Waiting For Debugger` при незакрытом баннере.

## Что НЕ делали (YAGNI)

- Живой e2e Wordwall (только локальный assert) — апгрейд когда будет staging gameId
- Bundled Chromium / LLM-в-браузере из форков — игнор (вес)
- Публикация npm/crates — ячейка 7

## Следующий шаг

Строка в `ORCHESTRATOR_INBOX.md`:
```
- [x] 2026-11-29 docs/forks — REPORT — .studio/tasks/docs/REPORT.md — @docs
```
Ожидает `ORCH: APPROVED`.

## Риски

- Прямых форков POWERNET нет — аудит на аналогах (честно помечено источниками, перепроверено 2026-11-29).
- Spec в `specs/` дублирует `plans/` — по ТЗ Tasks 1-7 потребляют его как источник правды.
