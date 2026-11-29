# 1-browser/ui — План (headless only)

> ONLY_POWERNER_HEADLESS — работа только через headless POWERNET, без окон.

**Основание:** `.studio/README.md §Ограничения (2026-11-29)` и `.studio/comms/2026-11-29-browser-removed.md` — функция открытия браузера удалена, разрешён только headless `wordwall@9227` и `powernetd` `127.0.0.1:9280` через `fetch`/CDP.

## Цель
`POWERNET.ps1` сохраняет CLI-совместимость v2 (`--session <id> --action open/screenshot/js ...`), но весь доступ — только через headless POWERNET: если `http://127.0.0.1:9280/status` отвечает — проксирует к демону (`fetch` к 9280), иначе fallback к PS/CDP flow который также работает только с headless сессией на 9227. Никаких окон.

## Scope
- Трогаем: `POWERNET.ps1:1-200` (парсер args), `POWERNET.ps1:258-285` (helper + Action Mode), shim к демону.
- Не трогаем: сессии Rust, MCP, viewer. Не добавляем зависимости.
- Риски: демон недоступен → fallback остаётся headless.
- Демон вернул ошибку (`ok:false`) → прокидываем JSON без повтора.

## Шаги
1. **Failing test** — `tests/test_cli_parity.ps1`: `about:blank` open через shim должен вернуть `ok:true` (с демоном или без, но только headless). До шима — падает на делегации.
2. **Run fail** — `powershell -File tests/test_cli_parity.ps1` → FAIL.
3. **Implement shim** (только fetch к headless):
   - Константа `$script:PowerNetDaemonUrl = 'http://127.0.0.1:9280'`
   - `Test-PowerNetDaemonAvailable` — `Invoke-WebRequest http://127.0.0.1:9280/status` timeout 1с.
   - `Invoke-PowerNetDaemonProxy` — `POST http://127.0.0.1:9280/open` `{session,url}`, `POST /screenshot` `{session,path,quality,scale}`, `POST /js` `{session,script}` — всё к headless, CDP проверка `fetch http://127.0.0.1:9227/json` при необходимости.
   - В `if ($Action)` первым блоком: если action in open/screenshot/js и демон доступен → прокси → `WriteLine(json)` → `exit 0`; иначе fallthrough к существующему headless flow.
4. **Run pass** — тот же тест → PASS (с демоном и без).
5. **Commit** — по правилам оркестратора.

## Интерфейсы
- Consumes: `GET http://127.0.0.1:9280/status`, `POST /open`, `POST /screenshot`, `POST /js` от powernetd (Task 1). Таймауты: 1с/status, 10с/open, 30с/screenshot, 15с/js. Доп. проверка headless CDP: `GET http://127.0.0.1:9227/json`.
- Produces: тот же stdout JSON `{ok:bool, ...}` — для MCP/viewer без разницы откуда пришел ответ.

## Критерии готовности
- Демон поднят → `POWERNET.ps1 --session wordwall --action open --url about:blank` уходит в демон на 9280 (headless).
- Демон выключен → тот же вызов идет через headless CDP flow на 9227.
- `screenshot` и `js` аналогично — всегда `fetch` к headless, скрин через `.../screenshot`.
- Тест покрывает обе ветки.

## Что пропущено намеренно (YAGNI)
- Прокси всех 30+ actions — только 3 критичных (open/screenshot/js).
- Ретрай/очередь — делегируем демону.
- Изменения Browser.ps1/Cdp.ps1 — не нужны для shim.

> Примечание: любые прежние упоминания открытия окна заменены на `fetch` к `127.0.0.1:9280` / `127.0.0.1:9227` (CDP). ONLY_POWERNER_HEADLESS
