# PLAN — Publishing (Task 7) — npm + crates.io

**Роль:** npm + crates.io (ячейка publishing, Task 7 из `docs/superpowers/plans/2026-11-29-powernet-v3.md`)
**Цель:** `npm pack` и `cargo publish` dry-run проходят с именем `@mgp-studios/powernet` / `powernet` и автором `MGP STUDIOS BY gosha244`.

## Scope (что трогаем)
- `package.json` (корень) — name `@mgp-studios/powernet`, version `3.0.0`, author `MGP STUDIOS BY gosha244`, bin/files/repository/bugs/homepage/keywords/engines/license
- `powernetd/Cargo.toml` — name `powernet` (bin остаётся `powernetd`), version `3.0.0`, authors `MGP STUDIOS BY gosha244`, repository/homepage/readme/license/description/keywords/categories
- `scripts/publish.ps1` — релиз: `npm publish --access public` + `cargo publish` (с проверками)
- `scripts/test_publish_dry.ps1` — тест: `npm pack --dry-run` + `cargo publish --dry-run` (PS 5.1, UTF-8)
- `README.md` — бейджи npm/crates.io/author + Install секции для npm и cargo
- optionally `.cargo/config.toml` — alias/proxy не нужен, оставляем пустым если нет требований

## Вне scope
- Реальная публикация в реестры (только dry-run)
- Сборка бинаря, подпись, GitHub Release — backlog
- Изменение `agent-browser/package.json` (остаётся `powernet-agent-browser` как внутренний workspace)

## Интерфейсы
- Consumes: артефакты Tasks 1-6 (powernetd бинарь, mcp-server, viewer)
- Produces: dry-run зелёный, `npm pack` листит файлы из `files[]`, `cargo --manifest-path powernetd/Cargo.toml publish --dry-run` проходит без `invalid authors`

## Шаги
1. Создать `package.json` корень, обновить `powernetd/Cargo.toml`.
2. Добавить `scripts/publish.ps1` и `scripts/test_publish_dry.ps1` (PS 5.1 совместимо, без `??`).
3. Обновить `README.md` бейджами.
4. Прогнать `powershell -File scripts/test_publish_dry.ps1` → PASS.
5. `npm pack --dry-run` должен показать name `@mgp-studios/powernet`; `cargo publish --dry-run` — author MGP.

## Риски
- `npm pack --dry-run` требует Node 20 — fallback: `node --version` + сообщение.
- `cargo publish --dry-run` требует rust toolchain — если нет, тест скипает с warn (жёлтый), но метаданные проверяются grep-ом.
- Нельзя ломать существующий `powernetd` билд: `[[bin]] name = "powernetd"` сохраняет путь `src/main.rs`.

## Проверка Plan mode
Только файлы, без сборки/публикации в сеть.
