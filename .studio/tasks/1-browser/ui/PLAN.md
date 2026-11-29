# План ячейки 1-browser/ui — PowerShell shim parity (Task 2)

## Цель
POWERNET.ps1 сохраняет CLI-совместимость v2: `POWERNET.ps1 --session <id> --action open/screenshot/js ...` работает как раньше, но если `http://127.0.0.1:9280/status` отвечает (powernetd из Task 1 поднят) — проксирует к демону, иначе fallback к текущему PS/CDP flow.

## Scope
- Трогаем: `POWERNET.ps1:1-200` (парсер args — уже есть --browser/--session/--port), `POWERNET.ps1:258-285` (helper + Action Mode), `lib/PowerNet.Browser.ps1` и `lib/PowerNet.Cdp.ps1` — только если нужно для parity (в текущем плане не меняем, оставляем как fallback).
- Не трогаем: сессии Rust, MCP, viewer. Не добавляем зависимости.
- Риски: демон недоступен → fallback не ломается; демон вернул ok:false → прокидываем JSON без повтора CDP; PS 5.1 совместимость (без `??`, BOM-опасный Set-Content не используем).

## Шаги (5 из плана)
1. **Failing test** — `tests/test_cli_parity.ps1`: `about:blank` open через shim должен вернуть `ok:true` (с демоном или без). До шима — тест падает на проверке делегации.
2. **Run fail** — `powershell -File tests/test_cli_parity.ps1` → FAIL.
3. **Implement shim**:
   - Константа `$script:PowerNetDaemonUrl = 'http://127.0.0.1:9280'`
   - `Test-PowerNetDaemonAvailable` — `Invoke-WebRequest /status` timeout 1с.
   - `Invoke-PowerNetDaemonProxy` — POST `/open` `{session,url}`, POST `/screenshot` `{session,path,quality,scale}`, POST `/js` `{session,script}`.
   - В `if ($Action)` первым блоком: если action in open/screenshot/js и демон доступен → прокси → `WriteLine(json)` → `exit 0`; иначе fallthrough к существующему switch.
4. **Run pass** — тот же тест → PASS (с демоном и без — оба ok).
5. **Commit** — по правилам оркестратора (делает руководитель этапа).

## Интерфейсы
- Consumes: `GET /status`, `POST /open`, `POST /screenshot`, `POST /js` от powernetd (Task 1). Таймауты: 1с/status, 10с/open, 30с/screenshot, 15с/js.
- Produces: тот же stdout JSON `{ok:bool, ...}` что и раньше — для MCP/viewer нет разницы откуда пришел ответ.

## Критерии готовности
- Демон поднят → `POWERNET.ps1 --session wordwall --action open --url about:blank` уходит в демон (логика в PATCH.md).
- Демон выключен → тот же вызов идет через `Ensure-EdgeRunning`/`Page.navigate` как в v2.
- `screenshot` и `js` аналогично.
- Тест покрывает обе ветки (mock демон и реальный fallback — см. PROGRESS).

## Что пропущено намеренно (YAGNI)
- Прокси всех 30+ actions — только 3 критичных (open/screenshot/js), остальные оставили fallback.
- Ретрай/логика очереди — делегируем демону.
- Изменения Browser.ps1/Cdp.ps1 — не нужны для shim, оставили как есть.
