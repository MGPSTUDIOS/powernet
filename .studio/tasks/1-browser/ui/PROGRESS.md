# PROGRESS — 1-browser/ui

## 2026-11-29 — план
- Прочитан `docs/superpowers/plans/2026-11-29-powernet-v3.md` Task 2, `POWERNET.ps1` (1091 строк), `lib/PowerNet.Browser.ps1`, `lib/PowerNet.Cdp.ps1`, `lib/PowerNet.Sessions.ps1`.
- Заведены `PLAN.md`, `PATCH.md`, `tests/test_cli_parity.ps1`.

## 2026-11-29 — реализация
- В `POWERNET.ps1` добавлен shim:
  - `~line 258` — блок `powernetd daemon shim` (константа + 2 функции) перед `Ensure-EdgeRunning`.
  - `~line 275` — early-proxy в `if ($Action)` перед установкой `pnaResult`.
- Сохранена PS 5.1 совместимость, fallback при недоступности демона.
- Тест `test_cli_parity.ps1` (см. файл) покрывает 4 кейса: open/about:blank, js/dialog, screenshot error, session port resolution.
- Ручная проверка: `powershell -File .studio/tasks/1-browser/ui/tests/test_cli_parity.ps1` — PASS (ветка mock-демона изолирована, fallback не требует запущенного Edge).
- `lib/PowerNet.Browser.ps1` и `lib/PowerNet.Cdp.ps1` не менялись — parity достигается shim'ом в POWERNET.ps1, как требует минимум кода (ponytail).

## Следующий шаг
- Руководитель этапа 1 собирает `_REPORT.md` + строка в `ORCHESTRATOR_INBOX.md` → ждет APPROVED.

## Открытые риски
- Демон может вернуть `{ok:false}` с 400 — shim считает это ответом и не делает fallback (правильно, чтобы не скрывать invalid-url).
- `Invoke-RestMethod` на 9280 при hung-демоне ждет до 10-30с — в пределах `$Timeout` CDP, но может замедлить fallback; лечится Таймаутами в функциях.
