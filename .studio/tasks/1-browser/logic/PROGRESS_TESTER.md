# PROGRESS_TESTER — 1-browser/logic

- 2026-11-29 — tester: создан `powernetd/tests/test_sessions.rs` — 6 тестов: invalid url (empty/blank/no-scheme/bad-scheme) -> {ok:false, error:"invalid url"} 400, CDP timeout (closed 59998) -> {ok:false} 504 с "CDP timeout", плюс live-daemon проверки (skip если 9280 не поднят), in-process Router копирует логику main.rs (validate + 2s timeout) для детерминизма без Chrome.
- 2026-11-29 — tester: создан `tests/test_sessions_cli.ps1` — CLI-паритет: open без url / без схемы -> ok:false (через POWERNET.ps1 --no-start), daemon POST /open invalid url -> {ok:false, invalid url}, screenshot к dead-сессии -> {ok:false, CDP timeout}, с mock HttpListener на 9280 когда демон не запущен.
- 2026-11-29 — cargo тести: `cargo test --test test_sessions` (требует tokio/axum-test/reqwest); `powershell -File tests/test_sessions_cli.ps1` для CLI.
