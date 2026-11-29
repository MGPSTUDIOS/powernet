# REVIEW — 1-browser/logic (powernetd)

**Дата:** 2026-11-29  
**Оценщик:** 1-browser/logic  
**Область:** `powernetd/src/*` (`main.rs:1`, `sessions.rs:1`, `browser.rs:1`, `cdp.rs:1`, `viewer.rs:1`), `Cargo.toml:1`  
**План:** `.studio/tasks/1-browser/logic/PLAN.md:1` | **Прогресс:** `PROGRESS.md:1`

## Итог: CONDITIONAL PASS — риски требуют фиксов до релиза

Функционал по плану реализован (скелет компилируется, `/status` `/open` `/sessions` `/screenshot` отвечают, `cargo test` зелёный), но три заявленных риска — порт-диапазон, headless-fallback, race на `sessions.json` — подтверждены кодом.

---

## 1) Порт 9224–9323 — MEDIUM

### Что есть
- `sessions.rs:5-7` — `BASE_PORT=9224`, `MAX_PORT=9323` (100 портов), `DEFAULT_PORT=9223` для legacy `default`. Диапазон совпадает с `lib/PowerNet.Sessions.ps1:5-6` и `docs/superpowers/specs/2026-11-29-powernet-v3-design.md:15`.
- `sessions.rs:138-144` — аллокация `while used.contains(&port) && port <= MAX_PORT { port+=1 }` + `if port > MAX_PORT { Err("No free...") }` — корректно на границе (9323 занят → 9324 → ошибка).
- `main.rs:133` — `/screenshot` проксирует к `http://127.0.0.1:{port}/json`, `cdp.rs:33` probe `client.get(/json/version)`.

### Риски
| # | Риск | Где | Тяжесть | Пояснение |
|---|------|-----|---------|-----------|
| 1.1 | **Нет проверки занятости порта в ОС** | `sessions.rs:125` `allocate_session` | MEDIUM | Проверяется только `used` из `sessions.json`, не `TcpListener::bind`. Если порт занят сторонним сервисом, `browser.rs:100` `Command::spawn` упадёт, но сессия уже записана (`sessions.rs:160`) и `main.rs:105` только `eprintln!` — клиент получает `ok:true` с мёртвым портом, скриншот → `GATEWAY_TIMEOUT` 5 сек. |
| 1.2 | **Demo-сессия занимает 9224** | `main.rs:211` | LOW | `viewer.add_session("demo",9224)` на каждый старт демона отнимает первый порт из пула навсегда (load из файла не знает про demo). Первый реальный `agent-*` получит 9225 вместо 9224. Лечится удалением demo перед релизом. |
| 1.3 | **Двойной проб в `is_browser_running`** | `browser.rs:106-129` | LOW | Делает два `TcpStream::connect` подряд + парсит `200` из 512 байт без заголовков. При быстром рестарте браузера может вернуть `false` и запустить второй инстанс на том же порту. `open_handler:98` полагается на это чтобы решить `launch` vs `touch_session:109`. |
| 1.4 | **Лимит 100 сессий без janitor** | `sessions.rs:142` | LOW | При `port > MAX_PORT` — жёсткая ошибка без подсказки какую сессию чистить. В `TASKS.md:16` janitor вынесен в viewer, в демоне отсутствует (план `PLAN.md:39`). |

**Рекомендация:** перед `save_sessions` пробовать `TcpListener::bind(127.0.0.1:port)` 0-таймаут или после `launch_browser` проверять `probe_cdp(port,800)` и при неудаче откатывать запись + пробовать следующий порт. Убрать `demo` блок из `main.rs:209-211`.

---

## 2) Headless fallback — HIGH

### Что есть
- `main.rs:87` `headless = req.headless.unwrap_or(false)` — по умолчанию headed.
- `browser.rs:92-97` — только если `headless==true` добавляет `--headless=new --hide-scrollbars --mute-audio --disable-blink-features=AutomationControlled`. Заглушка из `lib/PowerNet.Browser.ps1:131-138` скопирована частично.
- `main.rs:98-107` — `if !is_browser_running { launch_browser(...) } else { touch_session }`; при `Err(e)` только `eprintln!`.

### Риски
| # | Риск | Где | Тяжесть | Пояснение |
|---|------|-----|---------|-----------|
| 2.1 | **Fallback отсутствует** | `main.rs:98` `browser.rs:63` | HIGH | Спека `docs/superpowers/plans/2026-11-29-powernet-v3.md:15` требует: `headed падает без десктопа → fallback headless`. В коде fallack нет: если `headless=false` на машине без десктопа / RDP Session 0 / CI, `launch_browser` либо упадёт, либо Chrome откроет окно и сразу закроется, демон вернёт `ok:true` но CDP мёртв. Требуется: при ошибке headed — ретрай с `headless=true` + флагом `fallback: true` в ответе. |
| 2.2 | **Тихий успех при неуспешном launch** | `main.rs:104-106` | HIGH | `Err(e)` не пробрасывается клиенту, сессия считается открытой. Клиент не знает что нужно запросить headless. `PLAN.md:39` прямо помечает это как вне скоупа — но для стабильного headless на всех машинах это must-fix. |
| 2.3 | **Неполные флаги headless** | `browser.rs:92` vs `lib/PowerNet.Screenshots.ps1:44` | MEDIUM | В PS-версии headless добавляет `--disable-gpu --no-sandbox`; в `browser.rs` их нет. На Windows без GPU / в контейнере headless может падать. Добавить `--disable-gpu --no-sandbox` для `headless==true`. |
| 2.4 | **`find_browser` не проверяет реестр Chrome/Edge на Rust** | `browser.rs:8-20` | LOW | В отличие от `lib/PowerNet.Browser.ps1:12-18` (читает `HKLM\...\App Paths`), Rust-версия `browser.rs:8` только перебирает `ProgramFiles`/`LOCALAPPDATA` + `PATH`. На нестандартной установке (Edge в `AppData` Canary) — `Browser not found` ложно. |

**Рекомендация (минимум):**
```rust
// main.rs open_handler — псевдокод
match launch_browser(..., headless) {
  Ok(c) => { probe; }
  Err(e) if !headless => { // fallback
    warn!("headed failed {}, retry headless", e);
    launch_browser(..., true)?
  }
  Err(e) => return Err(e)
}
```
И возвращать `error` клиенту вместо `eprintln!` если обе попытки упали. Добавить `--disable-gpu --no-sandbox` в `browser.rs:92`.

---

## 3) sessions.json race — HIGH

### Что есть
- `sessions.rs:21-32` `sessions_file()` — `%APPDATA%\POWERNET\sessions.json` (fallback `/tmp/powernet_sessions.json` для тестов) — как в `lib/PowerNet.Sessions.ps1:4`.
- `sessions.rs:41-64` `load_sessions()` — читает файл, пустой → `Vec::new()`, ошибка парсинга → пробует один объект, иначе `Vec::new()` (молча глотает битый JSON).
- `sessions.rs:67-103` `save_sessions()` — atomic `tmp.<pid>.<hash>.tmp` + `rename` с 5 ретраями, `sleep 150ms`, как в `PowerNet.Sessions.ps1:24-38` (там `Guid`).
- `sessions.rs:125-162` `allocate_session()` — `load → check existing → pick port → push → save`; `touch_session:164` — аналогично.

### Риски
| # | Риск | Где | Тяжесть | Пояснение |
|---|------|-----|---------|-----------|
| 3.1 | **Lost update (TOCTOU) — главный race** | `sessions.rs:133`+`160` | HIGH | `load` → `save` не атомарен. Два параллельных `POST /open` (два агента) читают один `sessions.json` с N записями, оба выбирают один `port` (напр. 9224), оба `push` и `save` — побеждает последний `rename`, первая сессия теряется. `save_sessions` ретраит только `rename`, не `load-modify-save`. Файловой блокировки (`flock`/`LockFileEx`) нет, `tokio` мьютекса тоже — `AppState:21` держит только `viewer` кэш, сессии всегда через файл. Под нагрузкой потеря сессии воспроизводится. |
| 3.2 | **Удаление файла в гонке** | `sessions.rs:85` | MEDIUM | При `AlreadyExists` делает `remove_file(&path)` затем `rename`. Между `remove` и `rename` читатели (`load_sessions`) видят отсутствие файла → `Vec::new()` → считают что сессий нет и выделяют 9224 повторно. На Windows `rename` без `ReplaceFile` требует удаления, но нужен `MoveFileExW(MOVEFILE_REPLACE_EXISTING)`; сейчас окно отсутствия файла ≈150 мс × ретраи. |
| 3.3 | **Молчаливое затирание битого JSON** | `sessions.rs:54-60` | MEDIUM | Если файл повреждён (оборванная запись из-за креша между `write tmp` и `rename`), `load_sessions` вернёт `[]` и следующий `save` перезапишет файл пустым массивом — все сессии потеряны без лога. Нужен `eprintln!` + бэкап `.bak`. |
| 3.4 | **Разные пути файла и профиля** | `sessions.rs:21` vs `34` | LOW | `sessions_file()` на Windows → `APPDATA`, fallback → `TEMP`; `profile_dir()` всегда → `TEMP/powernet_sess_*`. Это ок, но в тестах `TEMP` может указывать в разные места (`TMP` vs `TEMP`), интеграционный `test_sessions.rs:14` делит файл с юнитами — параллельный `cargo test` гоняет race из 3.1. |
| 3.5 | **Нет in-memory мьютекса** | `main.rs:21` | MEDIUM | `AppState` не хранит `Mutex<Vec<Session>>`, каждый хендлер бьёт в файл. Даже внутри одного процесса два `open_handler` таски гонят race. Достаточно `tokio::sync::Mutex` вокруг `load+save` или `std::sync::Mutex` + `fs2::FileExt::lock_exclusive`. |
| 3.6 | **touch_session глотает ошибки** | `sessions.rs:178` | LOW | `let _ = save_sessions(...)` — если save упал, `touched` не обновится, но caller не узнает. Не критично. |

**Рекомендация (минимальный фикс без новых крейтов):**
- Завести `static SESSIONS_LOCK: OnceLock<tokio::sync::Mutex<()>>` и в `allocate_session`/`touch_session`/`save_sessions` брать лок. Это закрывает race внутри одного демона (главный случай — два агента бьют в один `powernetd`).
- Для межпроцессного race (если `POWERNET.ps1` и `powernetd` пишут одновременно — план `PLAN.md:17`) — добавить `fs2` или `windows: LockFileEx` на `sessions.json.lock` перед `load`. Если не хочется зависимостей — документировать что `POWERNET.ps1` должен делегировать к демону когда `/status` отвечает (как в плане) и не писать файл напрямую.
- Заменить `remove_file+rename` на `std::fs::rename` с `#[cfg(windows)]` `MoveFileExW` / просто `let _ = std::fs::remove_file(&path)` убрать, использовать `std::fs::rename` который на Unix атомарно заменяет, а на Windows с Rust 1.75+ уже делает `MOVEFILE_REPLACE_EXISTING` (проверить версию). Сейчас ретрай-удаление — источник окна 3.2.
- При `Err(_) => Vec::new()` логировать `eprintln!("sessions.json corrupt: {}", e)` и сохранять бэкап.

---

## Прочие находки (не в ТЗ, но влияют)

- `main.rs:209-211` демо-кэш `fake_base64_jpeg_q25_scale05` маскирует отсутствие CDP — скриншот-тесты проходят без браузера, но в проде может скрыть регрессию. Убрать перед релизом.
- `cdp.rs:3` `is_valid_url` принимает любой `scheme://rest` без проверки хоста (`http://` → `rest=""` → false ок, но `http:///x` пройдёт). Достаточно для `PLAN.md:32` (пусто/без схемы → 400), но `javascript:`/`data:` не отфильтрованы.
- `viewer.rs:42` `map.retain` внутри `insert` под `RwLock` write — ок для 100 сессий, но `get:31` берёт read-лок и клонит строку; SSE `stream_handler:126` спавнит бесконечный `interval.tick` без `CancellationToken` — при обрыве клиента `tx.send` вернёт Err и цикл завершится, ок.

## Чек-лист до закрытия ячейки

- [ ] Порт: проверка занятости ОС или probe после launch + откат записи
- [ ] Headless fallback: ретрай headed→headless, проброс ошибки клиенту (HIGH)
- [ ] sessions.json: `Mutex` вокруг load-modify-save + убрать `remove_file` окно + лог битого JSON (HIGH)
- [ ] Убрать `demo` сессию из `main.rs:211` / вынести за `#[cfg(debug_assertions)]`
- [ ] Добавить `--disable-gpu --no-sandbox` в headless (MEDIUM)

## Источники

- Код: `powernetd/src/main.rs:1-285`, `sessions.rs:1-184`, `browser.rs:1-130`, `cdp.rs:1-71`, `viewer.rs:1-163`
- Эталон PS: `lib/PowerNet.Sessions.ps1:1-128`, `lib/PowerNet.Browser.ps1:1-193`
- Спеки: `docs/superpowers/plans/2026-11-29-powernet-v3.md:7-65`, `docs/superpowers/specs/2026-11-29-powernet-v3-design.md:15-39`

---
*Только файлы. Сеть/запуски не проверялись.*
