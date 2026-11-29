# PROGRESS — Publishing (Task 7)

- [x] Прочитан `docs/superpowers/plans/2026-11-29-powernet-v3.md` Task 7 и `.studio/TASKS.md` (publishing)
- [x] Прочитан `README.md` (v2), `powernetd/Cargo.toml` (name powernetd 0.1.0), `agent-browser/package.json`, `POWERNET.ps1` v3.0.0
- [x] Создана папка `.studio/tasks/publish/` + `PLAN.md`
- [x] `package.json` корень — `@mgp-studios/powernet` author `MGP STUDIOS BY gosha244` (3.0.0, files+bin+repository)
- [x] `powernetd/Cargo.toml` — name `powernet` authors `MGP STUDIOS BY gosha244`, version 3.0.0, [[bin]] powernetd
- [x] `scripts/publish.ps1` — PS 5.1, npm publish --access public + cargo publish, checks metadata
- [x] `scripts/test_publish_dry.ps1` — npm pack --dry-run + cargo publish --dry-run, ASCII only
- [x] `README.md` — бейджи npm/crates.io/author + Install секции npm/cargo, заголовок v3
- [x] Dry-run прогнан: `powershell -File scripts/test_publish_dry.ps1` → npm PASS, cargo PASS (metadata ok, verify offline warnings)
- [x] `REPORT.md` создан

> Каждый пункт отмечается по факту записи файла.
