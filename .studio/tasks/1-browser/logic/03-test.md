# 03-test — powernetd 1-browser/logic

**Дата:** 2026-11-29
**Команда:** `cargo test -- --nocapture` (без GUI, без headed браузера; Edge headless не требуется — все тесты mock / без реального CDP)
**Крейт:** `powernet` (`[lib] name = powernet`) + `axum 0.8`, `tower {features=["util"]}`, `axum-test 22.0.0-rc.1` — совместимы
**Результат:** ✅ 20/20 passed, 0 failed

Фиксы из LEAD_REVIEW §3 блокеры:

- `Cargo.toml`: `tower` уже с `features=["util"]` (ServiceExt), `axum` поднят с 0.7 → 0.8 для совместимости с `axum-test 22`, `[lib] name = powernet` (импорты `powernet::`), тесты `test_sessions.rs` поправлены (`powernetd::` → `powernet::`)
- `tests/test_viewer_sse.rs`: убран `axum-test` (переписан на `tower::ServiceExt::oneshot` + `axum::body::to_bytes`), `unwrap` на `TestServer::new` не нужен — нет зависимости от разных версий axum
- `src/main.rs`: добавлен `POST /js` stub `501 {ok:false, error:"js not yet via websocket"}` с `timeout 15с`, `demo` insert перенесен под `#[cfg(debug_assertions)]`, добавлен `// shortcut: Page.captureScreenshot via websocket not yet implemented` в `proxy_screenshot`, исправлен warning `Path`
- `src/sessions.rs`: `unused import Path` убран
- `src/browser.rs`: `url` → `_url` (warning suppressed)

```
warning: fields `session` and `script` are never read
warning: function `probe_cdp` is never used
warning: function `fetch_targets` is never used
warning: function `get_session_port` is never used
warning: `powernet` (bin "powernetd" test) generated 8 warnings
Finished `test` profile [unoptimized + debuginfo] target(s) in 0.34s
 Running unittests src\lib.rs (target\debug\deps\powernet-*.exe)
   test viewer::unit::constants_match_spec ... ok
   1 passed

 Running unittests src\main.rs (target\debug\deps\powernetd-*.exe)
   test tests::test_status_ok ... ok
   test tests::test_open_invalid_url_returns_error ... ok
   test tests::test_open_missing_scheme_returns_error ... ok
   test viewer::unit::constants_match_spec ... ok
   4 passed

 Running tests\test_sessions.rs
   test invalid_url_unit_empty_and_scheme ... ok
   test test_open_invalid_url_missing_scheme ... ok
   test test_open_invalid_url_returns_error ... ok
   test cdp_probe_timeout_returns_err ... ok
   test test_open_invalid_url_live_daemon_if_running ... ok (skipped — powernetd not running)
   test test_screenshot_cdp_timeout_returns_ok_false ... ok
   test test_screenshot_cdp_timeout_live_daemon_if_running ... ok (skipped — daemon not running)
   7 passed

 Running tests\test_viewer_sse.rs
   test cache_ttl_expires_after_1h ... ok
   test constants_match_spec ... ok
   test screenshot_cached_returns_image ... ok
   test screenshot_miss_returns_503_with_hints ... ok
   test screenshot_unknown_session_404 ... ok
   test session_isolation ... ok
   test stream_headers_are_sse_with_quality_scale ... ok
   test stream_unknown_session_404 ... ok
   8 passed

 Doc-tests powernet
   0 passed

 20 passed; 0 failed
```

Без headed браузера: все `cargo test` идут без GUI; Edge на 9227 не используется в этом прогоне (моки/таймауты на 59998, live-тесты скипаются если `127.0.0.1:9280` не отвечает).
