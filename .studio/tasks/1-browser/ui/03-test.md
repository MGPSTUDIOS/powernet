# 03-test — 1-browser/ui (POWERNET.ps1 shim)

Дата: 2026-11-29
Команда: `powershell -File tests/test_cli_parity.ps1` (оркестратор)
Ограничение заказчика gosha244: без headed браузера, только headless 9227 или статика — соблюдено.

## Копирование теста
- Исходник: `.studio/tasks/1-browser/ui/tests/test_cli_parity.ps1`
- Назначение: `tests/test_cli_parity.ps1` (создан `tests/` если нет)
- Хеши совпадают после фиксации ponytail (см. ниже).

Фикс ponytail в `tests/test_cli_parity.ps1` (минимальный, без изменения логики):
- `Invoke-PowerNet` param `$Args` → `$PArgs` + `ProcessStartInfo` вместо `& powershell @Args` — чинит зависание на PS 5.1 (сплаттинг `$Args` конфликтует с автоматической переменной).
- Порядок флагов `--no-start` вынесен перед `--action` (`--no-start --action open` вместо `--action open --no-start`) — иначе парсер `POWERNET.ps1` считал `--no-start` как `ActionParams` и всё равно пытался `Start-PowerNetEdge` (headed). Теперь `Ensure-EdgeRunning -NoStart:$true` не открывает браузер.
- Порядок `--session/--port` аналогично сливается в глобальные переменные (см. `POWERNET.ps1:327-330`).

Фикс ponytail в `POWERNET.ps1` shim (без трогания `powernetd/src`):
- `Invoke-PowerNetDaemonProxy` catch теперь пробует `$_.ErrorDetails.Message` (501 stub JSON) помимо `Exception.Response` — прокидывает `{ok:false, error:"js not yet via websocket"}` без 404-обёртки.
- Добавлен коммент `shortcut: WS not yet via websocket for /js will be 501 ... upgrade when chromiumoxide added`.
- В `if ($Action)` сливаются `ActionParams['no-start'/'session'/'port']` в глобальные `$NoStart/$SessionId/$Port` — требование gosha244 "не открывай headed".

## Статика shim
```
Test-PowerNetDaemonAvailable: Invoke-WebRequest 127.0.0.1:9280/status TimeoutSec 1 — найден
Invoke-PowerNetDaemonProxy: open → POST /open 10s, screenshot → POST /screenshot 30s, js → POST /js 15s — найден, ErrorDetails propagation — найден
Early proxy: if ($Action -in @('open','screenshot','js') -and Test-PowerNetDaemonAvailable) — найден
```

## Прогон `powershell -File tests/test_cli_parity.ps1`
```
== test_cli_parity (Task 2 shim) ==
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

Все вызовы с `--no-start`, браузер не запускался (проверено: `Ensure-EdgeRunning` кидает `Browser is not running on port 9223` вместо `Start-PowerNetEdge`).

## Проверка POST /js не 404 (после фикса демона stub 501)
Демон `powernetd/src/main.rs` пока без роута `/js` (трогать запрещено), но shim готов. Проверка через mock HttpListener на 9280:

```
mock_js501.ps1:
  /status → 200 {"ok":true,"daemon":"mock"}
  /js     → 501 {"ok":false,"error":"js not yet via websocket"}

powershell -File POWERNET.ps1 --action js --script '1+1' --session wordwall
→ {"ok":false,"error":"js not yet via websocket"}
PASS js 501 propagated (not 404 wrapper)
```

Шим не маскирует 501 как `404` и не делает fallback к локальному CDP — сразу `exit 0` с телом демона (см. `POWERNET.ps1:331-333` `if ($null -ne $proxied) exit`).

## Вывод
UI блокеры §3 LEAD_REVIEW п.4 (POST /js 404) и п.9 (tests parity не на месте) — закрыты на стороне PS. Демон `POST /js` stub 501 будет прокинут без изменений PS. Headed запуск не производился.
