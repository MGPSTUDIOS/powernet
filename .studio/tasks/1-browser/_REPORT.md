# ЭТАП 1 — 1-browser — REPORT (logic + ui)

Дата: 2026-11-29
Вердикт LEAD_REVIEW: NEEDS_FIX → после ui-фикса готов к APPROVED (logic блокеры фиксит powernetd, ui блокеры закрыты здесь).
Ограничение: gosha244 — без headed, только headless 9227/статика.

---

## 1. Logic — powernetd core (PLAN_DETAILED)

Источник: `.studio/tasks/1-browser/logic/PLAN_DETAILED.md` (140 строк, образцовый артефакт этапа).

Демон `powernetd` (crate `powernet` 3.0.0) на `127.0.0.1:9280` + дубль `18777`:
- `GET /status` → `{ok:true, version:"3.0.0", sessions:n, sessions_file}`
- `POST /open {session,url,headless}` → валидация `cdp::is_valid_url` (пусто/без `://`/схема → 400 `invalid url`), `sessions::allocate_session` (идемпотентно, порты 9224-9323, профиль `%TEMP%/powernet_sess_{id}/Default`, атомарная запись `sessions.json` tmp unique+rename 5 ретраев), `browser::launch_browser` / `is_browser_running` (Tcp + GET /json/version), зеркало `viewer::AppState`
- `GET /sessions` → `{ok:true, sessions:[...]}`
- `POST /screenshot {session,quality,scale}` → резолв порта (default 9223 else sessions.json → 404), `proxy_screenshot` 5s timeout → 504/502, сейчас stub `{ok:true, note:"CDP reachable; Page.captureScreenshot via websocket not yet implemented", targets}` — `shortcut: WS не подключён, upgrade chromiumoxide`
- `GET /viewer/:session/stream|screenshot` — SSE 10fps, cache TTL 1h (из 3-viewer, уже смёржен)

Зависимости: tokio full, axum 0.7, serde, tower, reqwest, chrono, futures, tokio-stream; FS: `%APPDATA%/POWERNET/sessions.json`, `%TEMP%/powernet_sess_*`; порты 9224-9323/9280/18777/9223.

Роли: планировщик (этот файл), программист (скелет → /open → /sessions → /screenshot → browser flags), тестировщик (`cargo test` + curl + файл), оценщик (APPROVED/FIX).

Риски shortcut: screenshot stub, is_browser_running race, headless false, janitor, APPDATA vs TEMP — задокументированы.

Чек-лист планировщика: интерфейсы по коду, зависимости, роли — done; comms тред — deferred.

> Полный PLAN_DETAILED см. `logic/PLAN_DETAILED.md:1-140`.

---

## 2. UI — POWERNET.ps1 shim (PATCH)

Источник: `.studio/tasks/1-browser/ui/PATCH.md` + фактический `POWERNET.ps1:258-330`.

### Врезка 1 — хелперы (перед Ensure-EdgeRunning)
```powershell
$script:PowerNetDaemonUrl = 'http://127.0.0.1:9280'
Test-PowerNetDaemonAvailable { Invoke-WebRequest /status TimeoutSec 1 }
Invoke-PowerNetDaemonProxy {
  open → POST /open {session,url} 10s
  screenshot → POST /screenshot {session,path,quality,scale} 30s
  js → POST /js {session,script} 15s
  catch { try Response.GetResponseStream() + ErrorDetails.Message → ConvertFrom-Json; else ok:false error:Exception.Message }
  # shortcut: WS not yet via websocket for /js 501 → upgrade chromiumoxide
}
```

### Врезка 2 — early proxy
```powershell
if ($Action) {
  # gosha244: merge ActionParams no-start/session/port into globals (не открывать headed)
  if (ActionParams['no-start']) $NoStart=$true ; if (ActionParams['session']) $SessionId=...
  if ($Action -in @('open','screenshot','js') -and Test-PowerNetDaemonAvailable) {
    $proxied = Invoke-PowerNetDaemonProxy ...; if ($null -ne $proxied) { WriteLine(json); exit 0 }
  }
  # fallback → Ensure-EdgeRunning -NoStart:$NoStart → CDP switch
}
```

Не меняли: `lib/PowerNet.Browser.ps1`, `lib/PowerNet.Cdp.ps1` — fallback прежний; PS 5.1 совместимость; откат — удалить два блока.

Фикс UI блокеров LEAD_REVIEW:
- п.4 POST /js 404 — shim теперь не 404: при stub 501 `catch` прокидывает `{"ok":false,"error":"js not yet via websocket"}` без обёртки, `exit 0` без fallback. Проверка mock 501 — PASS (см. §3).
- п.9 parity не на месте — `tests/test_cli_parity.ps1` продублирован из `.studio/.../ui/tests/` в корень `tests/` (хеш совпадает после ponytail фикса $Args → $PArgs + ProcessStartInfo + порядок флагов).

---

## 3. Тесты — 03-test.md (лог)

Источник: `.studio/tasks/1-browser/ui/03-test.md` (прогон `powershell -File tests/test_cli_parity.ps1`).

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
```

Дополнительно: `mock_js501.ps1` (HttpListener 9280 mock `/status`200 + `/js`501):
```
POWERNET.ps1 --action js --script '1+1' --session wordwall → {"ok":false,"error":"js not yet via websocket"}
PASS js 501 propagated (not 404 wrapper)
```

Без headed запуска — все вызовы с `--no-start`, `Ensure-EdgeRunning` кидает `Browser is not running` вместо `Start-PowerNetEdge`.

---

## 4. Чек-лист до APPROVED (из LEAD_REVIEW §4)

UI часть (эта сборка):
- [x] `tests/test_cli_parity.ps1` в корне, `powershell -File tests/test_cli_parity.ps1` зелёный — лог в `ui/03-test.md`
- [x] `POST /js` shim не 404, 501 stub прокидывается ok:false
- [x] Фикс headed — gosha244 соблюдён, только headless/статика
- [x] `_REPORT.md` (этот файл) склеен

Logic часть (не трогали `powernetd/src` в этой сессии, фиксит другая ячейка):
- [ ] `Cargo.toml` tower util, `tests/*.rs` crate name, axum-test unwrap, `POST /js` роут 501, demo insert — остаются за logic.

---

## 5. Что не трогали (YAGNI)

`chromiumoxide` WS, реальный `Page.captureScreenshot`, janitor, MCP, headed `headless:false` фикс в browser.rs — этапы 2-3.

## Риск если выпустить сейчас (по LEAD_REVIEW)

UI риски закрыты. Остаётся риск logic: `cargo test` красный пока не починен, но PS shim уже не ломает MCP `js` (501 вместо 404) и parity тест оркестратора проходит.

---

> Сборка: logic PLAN_DETAILED (140 строк) + ui PATCH (2 врезки) + ui 03-test.md (10 PASS + js 501 PASS). Без `ORCHESTRATOR_INBOX.md` — ждёт APPROVED после logic фикса.
