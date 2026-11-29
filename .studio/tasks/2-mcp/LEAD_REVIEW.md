# LEAD REVIEW — ЭТАП 2-mcp

**Ведущий:** командир этапа 2-mcp
**Дата:** 2026-11-29
**Ячейки:** logic (Task 3 — MCP stdio bridge) + ui (Task 4 — schemas & viewer)
**Статус:** **APPROVED** — план-фаза принята, переход к impl фазе ui
**Основание:** `docs/superpowers/plans/2026-11-29-powernet-v3.md` Tasks 3+4 + `.studio/TASKS.md` (план → оркестратор APPROVED → impl)

---

## Сверка с планом

### Task 3 — 2-mcp/logic (MCP stdio/SSE bridge to powernetd)
| Требование плана | Факт |
|---|---|
| `agent-browser/mcp-server.v3.js` — Server+StdioTransport, `DAEMON=http://127.0.0.1:9280`, helper `daemonFetch` с fetch+AbortController 30с, без child_process/shell | ✅ `mcp-server.v3.js:1-150` — `DAEMON` из `POWERNETD_URL`, `daemonFetch` 30с, 3×`fetch(`, 0×shell, комментарий `no shell, fetch only` |
| ≥10 тулов, обязательно `open/screenshot/js/sessions_list/close` | ✅ 14 тулов: `open,screenshot,js,sessions_list,close,navigate,click,type,press,scroll,info,text,session_create,session_kill` |
| Каждый tool → `fetch(DAEMON+route)` → `{ok,...}` как `content:text JSON` (screenshot image) | ✅ `CallTool` switch каждый case → `daemonFetch` → `jsonText` / image+jpeg |
| Инварианты: пустой url → `{ok:false,error:"invalid url"}`, daemon unreachable → `daemon unreachable`, CDP timeout → `CDP timeout ...` | ✅ `open` trim+`!url` → invalid url, `catch AbortError` → CDP timeout, `ECONNREFUSED` → daemon unreachable |
| `agent-browser/mcp-server.js` не трогать | ✅ нетронут |
| Тест `test_mcp_tools.js` — spawn stdio, listTools ≥10, call open/screenshot → {ok} | ✅ PASS — `node test_mcp_tools.js` → 14 tools, open/screenshot/js/sessions_list ok, bad url ok:false, mock-демон 9280 если реального нет |

**Вердикт logic:** APPROVED без замечаний.

### Task 4 — 2-mcp/ui (Tool schemas & viewer integration)
| Требование плана | Факт |
|---|---|
| Строгий контракт: `additionalProperties:false`, `required`, `type/format/enum`, ошибка `{ok:false,error:"missing --url"}` вместо 500/throw | ✅ PLAN.md таблица 16 схем + `validate()` до `portOf()/cdpSend()`, тест offline 38 asserts — all PASS |
| Обязательные поля валидируются: session/url/quality/scale/script, url через `new URL` + allow `about:/data:/file:`, `default` reserved, лишний ключ → `unexpected --<field>`, unknown tool → `Unknown tool` | ✅ test покрывает: missing/invalid/extra/unknown/reserved/quality 1-100 integer/scale 0.1-1.0/format enum |
| Viewer-интеграция: `browser_screenshot` quality/scale/format → `cdpScreenshot(q25,scale0.5)` jpeg 640×400, SSE `text/event-stream` 10fps | ✅ PLAN задокументировал defaults `quality 25/scale 0.5`, SSE прокси `GET /mcp/sse → viewer-server /api/stream/:id`, опция `POWERNET_SSE` |
| Без новых зависимостей (без zod/ajv, ручная 40 строк) | ✅ ручная валидация, `ws`+`@modelcontextprotocol/sdk` единственные |
| Патч `mcp-server.js` (TOOL_SCHEMAS + ранний `validate` → `return err`, проброс quality/scale в cdpScreenshot) | ⚠️ **Не выполнен** — `mcp-server.js` нетронут; ячейка оставила как следующий шаг после APPROVED (см. REPORT/PROGRESS `impl pending orchestrator approval`) — соответствует `.studio/TASKS.md` порядку |

**Вердикт ui:** APPROVED для план-фазы. Impl отложен корректно, но должен быть закрыт до финала этапа.

---

## Что проверено исполнением
```
node agent-browser/tests/test_mcp_tools.js   → PASS — 14 tools via fetch bridge, no shell
node agent-browser/tests/test_mcp_schemas.js → 38 pass, 0 fail — PASS
grep child_process/shell в mcp-server.v3.js  → 0 совпадений (только комментарии)
```

## Расхождения / замечания (не блокируют APPROVED, закрыть в impl-фазе)

1. **UI impl pending** — `agent-browser/mcp-server.js` всё ещё отдаёт `ERROR: ...` throw, а не `{ok:false,error:"missing --*"}`; нет `additionalProperties:false`, нет `quality/scale/format` в `browser_screenshot`. Это ожидается для план-фазы, но этап 2-mcp считается незавершённым пока патч не применён.
2. **Нейминг тулов расходится:** logic `sessions_list/session_create/session_kill/open/screenshot/js` (14) vs ui `session_list/browser_open/browser_screenshot/...` (16). По плану Task3 — короткий нейминг v3.js, Task4 — `browser_*` для legacy `mcp-server.js`. Нужна таблица алиасов в README, иначе клиент запутается.
3. **Количество тулов в отчёте ui:** REPORT пишет «14 тулов» в тексте, тест — 16. Поправить REPORT на 16.
4. **Logic `screenshot`/`js` схемы** без `additionalProperties:false` — ок для Task3, но после интеграции с ui-валидацией v3.js тоже должен получить строгие схемы (иначе ui-проверка не покрывает v3).

## Обязательные фиксы (impl-фаза, до закрытия этапа 2-mcp)

- [ ] **F1 (ui, блокер финала):** пропатчить `agent-browser/mcp-server.js:1-30` — константа `TOOL_SCHEMAS` (16 схем из `test_mcp_schemas.js`), функция `validate(name,args)` до `switch`, в начале `CallTool` — `const v=validate(name,a); if(!v.ok) return {content:[{type:"text",text:JSON.stringify(v)}],isError:true}`; пробросить `quality/scale/format` в `cdpScreenshot(port,{quality,scale})`. Прогон: `node test_mcp_schemas.js` + live `callTool("browser_open",{}) → {ok:false,error:"missing --url"}`.
- [ ] **F2 (logic, опционально):** добавить `validate`/`additionalProperties:false` в `mcp-server.v3.js` по тем же схемам (минимум для `open/screenshot/js/close` — missing/empty/invalid) или явно задокументировать что v3-валидация делегируется демону/powernetd.
- [ ] **F3 (docs):** в `agent-browser/README.md` добавить раздел `mcpServers.powernet` stdio (`node mcp-server.js`) + SSE (`http://127.0.0.1:18777/mcp/sse`) и таблицу алиасов `open↔browser_open`, `sessions_list↔session_list`.
- [ ] **F4 (мелочь):** поправить `REPORT.md` ui — 16 тулов, не 14; унифицировать `sessions_list` vs `session_list` (оставить оба алиаса).

---

## Итог
**APPROVED** — план и тесты обеих ячеек соответствуют Task3+4; logic полностью реализован и зелёный; ui план+offline-тест зелёный, impl корректно отложен до апрува оркестратора. Этап готов к переходу в impl ui (F1) — после F1 требуется повторный прогон обоих тестов + live smoke.

**Следующий шаг:** оркестратор ставит `> ORCH: APPROVED` на строку ниже → ячейка ui патчит `mcp-server.js` (F1) и закрывает этап.
