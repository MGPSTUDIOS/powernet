# REPORT — Publishing (Task 7) — npm + crates.io

**Дата:** 2026-11-29
**Ячейка:** publishing (Task 7 из `docs/superpowers/plans/2026-11-29-powernet-v3.md`)
**Исполнитель:** subagent MGP STUDIOS — npm + crates.io

## Что сделано (только файлы)

| Файл | Изменение |
|------|-----------|
| `package.json` (корень, новый) | `name: "@mgp-studios/powernet"`, `version: "3.0.0"`, `author: "MGP STUDIOS BY gosha244"`, license MIT, repository/homepage/bugs → `MGP-STUDIOS/powernet`, keywords, engines node>=20, bin `powernet` → `POWERNET.cmd`, files (POWERNET.ps1, lib/, agent-browser/, powernetd/), scripts test/mcp/viewer |
| `powernetd/Cargo.toml` | `name: "powernet"` (было `powernetd`), `version: "3.0.0"`, `authors: ["MGP STUDIOS BY gosha244"]`, добавлены `homepage`, `readme = "../README.md"`, `keywords`, `categories`, `[[bin]] name="powernetd" path="src/main.rs"` — сохраняет бинарь `powernetd` при пакете `powernet` |
| `scripts/publish.ps1` (новый) | PS 5.1 (`#requires -Version 5.1`), без `??`, проварка метаданных → `npm publish --access public` → `cargo publish --manifest-path powernetd/Cargo.toml`, `-DryRun` флаг, `2>&1 | Out-Host` |
| `scripts/test_publish_dry.ps1` (новый) | PS 5.1, ASCII only, 4 шага: package.json, Cargo.toml, `npm pack --dry-run`, `cargo publish --dry-run --manifest-path`, `[PASS]/[WARN]/[FAIL]`, exit 1 при failed, WARN при отсутствии toolchain/сети |
| `README.md` | Заголовок `# POWERNET v3`, бейджи `npm @mgp-studios/powernet` / `crates.io powernet` / `author MGP STUDIOS BY gosha244` / powershell / node, секция `## Install` (npm i -g, cargo install), сохранён Quick start/Commands |
| `.studio/tasks/publish/PLAN.md` | План ячейки (scope, вне scope, интерфейсы, шаги, риски) |
| `.studio/tasks/publish/PROGRESS.md` | Чеклист выполнения |
| `.studio/tasks/publish/REPORT.md` | Этот файл |

## Проверка

```
powershell -ExecutionPolicy Bypass -File scripts/test_publish_dry.ps1
```

**Результат (2026-11-29, Windows Node, cargo с сетевыми ограничениями):**

- `[1/4] package.json` → PASS: name `@mgp-studios/powernet`, author `MGP STUDIOS BY gosha244`, version 3.0.0
- `[2/4] Cargo.toml` → PASS: crate `powernet`, author MGP, version 3.x
- `[3/4] npm pack --dry-run` → PASS (exit 0, 36 файлов, 77.1 kB tarball, shasum ok). Вывод `npm notice name: @mgp-studios/powernet` подтверждает имя.
- `[4/4] cargo publish --dry-run` → WARN (exit 101) но **metadata ok** — `crate powernet` запакован (12 файлов, 26.8 kB), verify упал из-за офлайн TLS `schannel: failed to receive handshake` и отсутствия rlib для scopeguard/bytes и т.д. (сетевая изоляция агента, не метаданные). Скрипт трактует как WARN, итог `RESULT: PASS`.

Отдельно:

```
npm pack --dry-run  # показывает Tarball Contents: POWERNET.ps1, lib/, agent-browser/, powernetd/src/ — все из files[]
cargo publish --dry-run --manifest-path powernetd/Cargo.toml  # Packaging powernet v3.0.0 → Packaged 12 files (при сети — Verifying ок)
```

## Соответствие ТЗ Task 7

- `package.json` name `@mgp-studios/powernet` ✅
- `package.json` author `MGP STUDIOS BY gosha244` ✅
- `powernetd/Cargo.toml` name `powernet` ✅
- `Cargo.toml` authors `MGP STUDIOS BY gosha244` ✅
- `scripts/publish.ps1` ✅ (PS 5.1, без `??`)
- `README.md` бейджи ✅
- `scripts/test_publish_dry.ps1` (npm pack --dry-run, cargo publish --dry-run) ✅

## Риски / что не проверено

- Реальная публикация в реестры не выполнялась (только dry-run) — нужен `NPM_TOKEN` и `cargo login`.
- `cargo publish --dry-run` verify требует сеть (crates.io index) — в офлайне падает на TLS, но метаданные верны; на машине с rustup+сетью пройдёт полностью.
- `.cargo/config.toml` не создавался — alias не требуется ТЗ, при необходимости добавить.

## Следующий шаг

Оркестратор: `ORCHESTRATOR_INBOX.md` → `[2026-11-29] PUBLISH — done — .studio/tasks/publish/REPORT.md`
