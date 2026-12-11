import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { chromium, expect } from '@playwright/test';

test('Warp Stocks supports per-user markets, auth, SQLite orders, theme toggle, and smooth FPS', { timeout: 45000 }, async (t) => {
  const portCheck = createServer();
  portCheck.listen(8000, '127.0.0.1');
  await once(portCheck, 'listening');
  await new Promise((resolve) => portCheck.close(resolve));

  const root = fileURLToPath(new URL('../../', import.meta.url));
  const installRoot = execFileSync('stack', ['path', '--local-install-root'], { cwd: root, encoding: 'utf8' }).trim();
  const workspace = await mkdtemp(join(tmpdir(), 'warp-stocks-'));
  let browser;
  let server;
  t.after(async () => {
    await browser?.close();
    if (server && server.exitCode === null && server.signalCode === null) {
      const exited = once(server, 'exit');
      server.kill();
      await exited;
    }
    await rm(workspace, { recursive: true, force: true });
  });

  const executable = process.platform === 'win32' ? 'warp-t04-stocks-exe.exe' : 'warp-t04-stocks-exe';
  server = spawn(join(installRoot, 'bin', executable), [], {
    cwd: workspace,
    env: { ...process.env, FRONTEND_ASSETS_DIR: join(root, 'apps', 'frontend', 'www') },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let output = '';
  server.stdout.on('data', (data) => { output += data; });
  server.stderr.on('data', (data) => { output += data; });

  let ready = false;
  for (let attempt = 0; attempt < 100; attempt += 1) {
    assert.equal(server.exitCode, null, output);
    try {
      const response = await fetch('http://127.0.0.1:8000/api/users');
      assert.equal(response.status, 200);
      assert.deepEqual(await response.json(), []);
      ready = true;
      break;
    } catch (error) {
      if (attempt === 99) throw error;
      await setTimeout(50);
    }
  }
  assert.ok(ready, output);

  browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 1440, height: 960 } });
  const page1 = await context.newPage();
  const page2 = await context.newPage();
  const errors = [];
  page1.on('pageerror', (err) => errors.push(err.message));
  page2.on('pageerror', (err) => errors.push(err.message));

  await page1.goto('http://127.0.0.1:8000/');
  await expect(page1.locator('.stock-row')).toHaveCount(22, { timeout: 10000 });
  await expect(page1.locator('stock-sparkline canvas')).toHaveCount(22);
  await expect(page1.locator('stock-chart canvas')).toHaveCount(1);
  await expect(page1.locator('stock-depth canvas')).toHaveCount(1);
  await expect(page1.locator('stock-tape canvas')).toHaveCount(1);
  await expect(page1.locator('stock-ranges canvas')).toHaveCount(1);

  await page2.goto('http://127.0.0.1:8000/');
  await expect(page2.locator('.stock-row')).toHaveCount(22, { timeout: 10000 });

  await expect(page1.locator('.market-strip .icon-pill')).toBeDisabled();
  await expect(page1.locator('.ms-session')).toHaveText('Day 1');

  await page1.getByRole('button', { name: 'Show breadth' }).click();
  await expect(page1.locator('.sector-row')).toHaveCount(6);

  await page1.getByRole('button', { name: 'Novasem Devices' }).click();
  await expect(page1.locator('.quote-code')).toHaveText('NVSM');

  await page1.getByRole('tab', { name: '1D' }).click();
  await expect(page1.getByText('MA5')).toBeVisible();
  await page1.getByRole('tab', { name: 'Intraday' }).click();

  await page1.getByRole('button', { name: 'Show ten levels' }).click();
  await expect(page1.locator('.book-row')).toHaveCount(20);

  await page1.getByRole('button', { name: 'Sign up' }).click();
  await page1.getByPlaceholder('Alex Kim').fill('Grace Hopper');
  await page1.getByPlaceholder('alex@example.com').fill('grace@example.com');
  await page1.getByPlaceholder('At least 6 characters').fill('compiler42');
  await page1.getByRole('button', { name: 'Create account' }).click();
  await expect(page1.getByText('Grace Hopper')).toBeVisible();

  const ownPause = page1.getByRole('button', { name: 'Pause the market' });
  await expect(ownPause).toBeEnabled({ timeout: 10000 });
  await Promise.all([
    page1.waitForResponse((res) => res.url().endsWith('/api/market/pause') && res.status() === 204),
    ownPause.click(),
  ]);
  await expect(page1.getByRole('button', { name: 'Resume the market' })).toBeVisible();
  const clock1Paused = await page1.locator('.ms-clock').textContent();
  const clock2Before = await page2.locator('.ms-clock').textContent();
  await setTimeout(400);
  assert.equal(await page1.locator('.ms-clock').textContent(), clock1Paused);
  assert.notEqual(await page2.locator('.ms-clock').textContent(), clock2Before);
  await Promise.all([
    page1.waitForResponse((res) => res.url().endsWith('/api/market/resume') && res.status() === 204),
    page1.getByRole('button', { name: 'Resume the market' }).click(),
  ]);
  await page1.getByRole('button', { name: 'Novasem Devices' }).click();

  await page1.locator('.quote-trade-buttons').getByRole('button', { name: 'Buy' }).click();
  await page1.getByRole('button', { name: 'Review buy' }).click();
  await page1.getByRole('button', { name: 'Place buy order' }).click();
  await expect(page1.getByText('Buy order placed')).toBeVisible();
  await expect(page1.getByRole('button', { name: 'Saved orders' })).toContainText('Orders (1)');

  await page1.getByRole('button', { name: 'Saved orders' }).click();
  await expect(page1.locator('.saved-order-row')).toHaveCount(1);
  await expect(page1.locator('.saved-order-row')).toContainText('NVSM');
  await page1.getByRole('button', { name: 'Close orders' }).click();

  await page1.getByRole('button', { name: 'Log out' }).click();
  await expect(page1.getByRole('button', { name: 'Sign in' })).toBeVisible();

  await page1.getByRole('button', { name: 'Sign in' }).click();
  await page1.getByPlaceholder('alex@example.com').fill('grace@example.com');
  await page1.getByPlaceholder('At least 6 characters').fill('compiler42');
  await page1.locator('form.auth-card button[type="submit"]').click();
  await expect(page1.getByText('Grace Hopper')).toBeVisible();
  await expect(page1.getByRole('button', { name: 'Saved orders' })).toContainText('Orders (1)');

  await page1.getByRole('button', { name: 'Account settings' }).click();
  await page1.locator('form.auth-card input.text-input').fill('Rear Admiral Grace');
  await page1.getByRole('button', { name: 'Save changes' }).click();
  await expect(page1.getByText('Rear Admiral Grace')).toBeVisible();

  await page1.getByRole('button', { name: 'Account settings' }).click();
  await page1.keyboard.press('Escape');
  await expect(page1.locator('form.auth-card')).toHaveCount(0);

  await page1.getByRole('button', { name: 'Account settings' }).click();
  await page1.getByRole('button', { name: 'Delete account' }).click();
  await page1.getByRole('button', { name: 'Delete permanently' }).click();
  await expect(page1.getByRole('button', { name: 'Sign in' })).toBeVisible();

  const themeBtn = page1.locator('button[aria-label^="Switch theme"]');
  await themeBtn.click();
  await expect(page1.locator('html')).toHaveClass(/light/);
  await themeBtn.click();
  await expect(page1.locator('html')).toHaveClass(/dark/);

  const perf = await page1.evaluate(
    () =>
      new Promise((resolve) => {
        let frames = 0;
        const deltas = [];
        let last = performance.now();
        const start = last;
        function step(now) {
          deltas.push(now - last);
          last = now;
          frames += 1;
          if (now - start >= 1500) {
            deltas.sort((a, b) => a - b);
            const p95 = deltas[Math.floor(deltas.length * 0.95)] || 0;
            const fps = Math.round((frames * 1000) / (now - start));
            const footer = document.querySelector('.watchlist-footer')?.textContent || '';
            resolve({ fps, p95, footer });
          } else {
            requestAnimationFrame(step);
          }
        }
        requestAnimationFrame(step);
      }),
  );

  process.stdout.write(`Live benchmark: ${perf.fps} FPS, p95=${perf.p95.toFixed(2)}ms | ${perf.footer}\n`);
  assert.ok(perf.fps >= 30, `Expected smooth FPS, got ${perf.fps} (p95 ${perf.p95.toFixed(1)}ms)`);
  assert.deepEqual(errors, []);
  assert.doesNotMatch(output, /tick failed|failed to boot/);
});
