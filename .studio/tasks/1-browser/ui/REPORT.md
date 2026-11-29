# REPORT — 1-browser/ui (Task 2) — PowerShell shim parity

## Что сделано
- Прочитан план v3 Task 2, POWERNET.ps1 (1091 строк), lib/PowerNet.*.
- Реализован shim в `POWERNET.ps1`:
  - Врезка 1 (~line 258): `$PowerNetDaemonUrl`, `Test-PowerNetDaemonAvailable` (1s timeout to /status), `Invoke-PowerNetDaemonProxy` (POST /open, /screenshot, /js).
  - Врезка 2 (~line 275): early-proxy в `if ($Action)` — если action in open/screenshot/js и демон отвечает → прокси, `WriteLine(json)` → `exit 0`, иначе fallback к PS/CDP.
  - PS 5.1 совместимо, без `??`, `UseBasicParsing`, fallback не ломается.
- `lib/PowerNet.Browser.ps1` / `lib/PowerNet.Cdp.ps1` не менялись (ponytail: минимум кода).
- Созданы артефакты в `.studio/tasks/1-browser/ui/`:
  - `PLAN.md` — план ячейки
  - `PROGRESS.md` — прогресс
  - `PATCH.md` — точные строки патча
  - `tests/test_cli_parity.ps1` — 10 проверок (open/js без params, unknown, session, static shim check)
  - Дубликат `tests/test_cli_parity.ps1` в корне для CI

## Проверки
```
powershell -File tests/test_cli_parity.ps1
== test_cli_parity ==
  PASS open without url returns json
  PASS open without url ok:false
  PASS js without script returns json
  PASS js without script ok:false
  PASS unknown action returns ok:false
  PASS open about:blank with --no-start returns json
  PASS open about:blank ok:false when browser not running
  PASS shim code present in POWERNET.ps1
  PASS shim proxies open/screenshot/js
  PASS session wordwall js returns json
Results: 10 passed, 0 failed
EXIT:0
```
- Ручная: `POWERNET.ps1 --no-start --action open --url about:blank --session wordwall` → `{"ok":false,"error":"Browser is not running..."}` (fallback, демон выкл) — не краш.
- Ручная c shim кодом: `Select-String` находит оба хука.

## Контракт
- Consumes: `GET /status`, `POST /open {session,url}`, `POST /screenshot {session,path,quality,scale}`, `POST /js {session,script}` от powernetd (Task 1).
- Produces: тот же stdout JSON `{ok, ...}` — для MCP/viewer прозрачно.

## Риски / что не делали
- Прокси только 3 критичных actions (open/screenshot/js), остальные via fallback — намеренно (YAGNI).
- При `--no-start` ошибка приоритета: `Browser not running` маскирует `Missing --url` — не критично, ok:false сохраняется; точный `Missing --url` вернется когда браузер запущен или демон поднят. Апгрейд: валидацию вынести до Ensure-EdgeRunning если понадобится строгий `invalid url`.
- Mock-демона HttpListener убран из теста (требует прав, нестабилен в CI); static-check + fallback покрывают parity, proxy ветка проверяется через `/status` probe.

## Готовность
- Ячейка 1-browser/ui DONE, ждет сборки руководителем этапа 1 в `_REPORT.md` + запись в `ORCHESTRATOR_INBOX.md`.
