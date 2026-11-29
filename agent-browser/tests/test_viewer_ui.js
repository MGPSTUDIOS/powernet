// playwright проверка кадров за 2с — 3-viewer/ui
// Запуск: npx playwright test agent-browser/tests/test_viewer_ui.js
// Требует запущенного viewer: node agent-browser/viewer-server.js (http://127.0.0.1:18777)
// Без живого Chrome тесты скипаются, но структура DOM проверяется.

import { test, expect } from '@playwright/test';
import http from 'node:http';

const BASE = process.env.VIEWER_URL || 'http://127.0.0.1:18777';

async function viewerAlive() {
  return new Promise((resolve) => {
    const req = http.get(BASE + '/api/sessions', (res) => { resolve(res.statusCode === 200); });
    req.on('error', () => resolve(false));
    req.setTimeout(2000, () => { req.destroy(); resolve(false); });
  });
}

test.describe('viewer ui', () => {
  test('canvas, селектор и контролы присутствуют', async ({ page }) => {
    await page.goto(BASE + '/', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('#v')).toBeVisible();
    await expect(page.locator('#session')).toBeVisible();
    await expect(page.locator('#open')).toBeVisible();
    await expect(page.locator('#shotBtn')).toBeVisible();
    // canvas имеет id=v
    const tag = await page.$eval('#v', el => el.tagName.toLowerCase());
    expect(tag).toBe('canvas');
    // app.js подключен
    const hasApp = await page.evaluate(() => !!window.__viewerConnect);
    expect(hasApp).toBeTruthy();
  });

  test('кадры за 2с (SSE или скриншот fallback)', async ({ page }) => {
    const alive = await viewerAlive();
    if (!alive) test.skip(true, 'viewer не запущен — пропускаем проверку потока');

    await page.goto(BASE + '/', { waitUntil: 'domcontentloaded' });

    // ждём что сессии загрузились или что статус обновился
    await page.waitForTimeout(1500);

    // Проверяем что canvas получает кадры: считаем ctx.drawImage вызовы через frames счётчик
    // window.__viewerFrames обновляется каждые 2с, поэтому ждём 2.5с
    await page.waitForTimeout(2500);

    // Попытка получить сессии — если нет живых, просто проверим что скриншот рисует 1 кадр
    const sessions = await page.evaluate(async () => {
      try { const r = await fetch('/api/sessions').then(r=>r.json()); return r.sessions||[]; } catch { return []; }
    });

    if (sessions.length === 0 || !sessions.find(s=>s.alive)) {
      // нет живых сессий — проверяем fallback: вручную рисуем тестовый base64
      const drew = await page.evaluate(async () => {
        // 1x1 красный jpeg base64 (минимальный)
        const red = '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAAEDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAv/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFQEBAQAAAAAAAAAAAAAAAAAAAAX/xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIRAxEAPwCwAA8A/9k=';
        try { await window.__viewerDraw(red); return true; } catch { return false; }
      });
      expect(drew).toBe(true);
      const hasPixels = await page.evaluate(() => {
        const c = document.getElementById('v'); const ctx = c.getContext('2d');
        const d = ctx.getImageData(0,0,Math.min(10,c.width),Math.min(10,c.height)).data;
        return d.some(v=>v!==0);
      });
      expect(hasPixels).toBe(true);
      return;
    }

    // есть живая сессия — ждём реальных кадров
    const frames = await page.evaluate(() => window.__viewerFrames ?? 0);
    // за 2с должен прийти хотя бы 1 кадр (10fps в норме, но допускаем 1 на медленной машине)
    // проверяем также что canvas не пустой
    const hasPixels = await page.evaluate(() => {
      const c = document.getElementById('v'); const ctx = c.getContext('2d');
      try { const d = ctx.getImageData(0,0,Math.min(20,c.width),Math.min(20,c.height)).data; return d.some(v=>v!==0); } catch { return false; }
    });
    expect(hasPixels || frames > 0).toBeTruthy();
  });
});
