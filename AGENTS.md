# AGENTS.md — обязательно для любого ИИ в этом проекте

> НЕ открывай видимый браузер. Никогда. Ни окном, ни флагом, ни "на секунду посмотреть".
> Только скрытный headless PowerNet. Видимое окно мешает разработчикам — это бан по проекту.

## Что такое скрытный PowerNet

Headless-браузер под CDP-контролем: ты управляешь страницей (клики, ввод, JS, скриншоты
в чат), а на экране человека ничего не появляется и фокус не крадётся.

## Как работать (только так)

1. Через MCP (предпочтительно): `tools.powernet.session_create` → `browser_open`,
   `browser_js`, `browser_click_*`, `browser_fill`, `browser_screenshot` и др.
2. Через CLI: `POWERNET.cmd` только с headless-сессиями (`--action session-create`,
   `--session <id> --action ...`). Без GUI-режима.

## Запрещено

- `--headless false`, headed-сессии, `window.open`, `Start-Process msedge/chrome`,
  `native-*` действия (двигают реальную мышь человека) — только с `--allow-native`
  и явного разрешения человека.
- Просить человека "посмотри скрин на экране" — скриншоты только `browser_screenshot`
  в чат.

Проверка живости — только `fetch http://127.0.0.1:9280/status` / CDP-порты, не глазами.
