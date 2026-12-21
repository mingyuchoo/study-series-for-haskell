import { expect, test } from '@playwright/test';

test.describe('Stocks responsive E2E', () => {
  test('renders watchlist, detail, chart crosshair, ticket, Escape close, and theme across viewports', async ({ page }, testInfo) => {
    const errors = [];
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/');
    await expect(page.locator('.stock-row')).toHaveCount(7);
    await expect(page.locator('stock-sparkline canvas')).toHaveCount(7);

    const projectName = testInfo.project.name;

    if (projectName === 'desktop') {
      await expect(page.locator('.detail-split')).toBeVisible();
      await expect(page.locator('.quote-code')).toHaveText('ORBX');
    } else if (projectName === 'tablet') {
      await expect(page.locator('.desktop-split')).toBeVisible();
      await expect(page.locator('.detail-single')).toBeVisible();
    } else {
      await expect(page.locator('.desktop-split')).toHaveCount(0);
      await page.getByRole('button', { name: 'Orbex Freight' }).click();
      await expect(page.locator('.mobile-trade-bar')).toBeVisible();
    }

    const chart = page.locator('stock-chart');
    await expect(chart).toBeVisible();
    const box = await chart.boundingBox();
    if (box) {
      await page.mouse.move(box.x + box.width * 0.4, box.y + box.height * 0.5);
      await expect(page.locator('.chart-crosshair')).toHaveClass(/is-visible/);
      await page.mouse.move(0, 0);
    }

    await page.getByRole('tab', { name: '1D' }).click();
    await expect(page.getByText('MA5')).toBeVisible();
    await page.getByRole('tab', { name: 'Intraday' }).click();

    if (projectName === 'mobile') {
      await page.locator('.mobile-trade-bar').getByRole('button', { name: 'Buy' }).click();
      await expect(page.locator('.sheet-card')).toBeVisible();
    } else {
      await page.locator('.quote-trade-buttons').getByRole('button', { name: 'Buy' }).click();
      await expect(page.locator('.modal-card.ticket-card')).toBeVisible();
    }

    await page.keyboard.press('Escape');
    await expect(page.locator('.ticket-card')).toHaveCount(0);

    const themeBtn = page.locator('button[aria-label^="Switch theme"]');
    await themeBtn.click();
    await expect(page.locator('html')).toHaveClass(/light/);
    await themeBtn.click();
    await expect(page.locator('html')).toHaveClass(/dark/);

    if (projectName === 'mobile') {
      await page.getByRole('button', { name: 'Back' }).click();
      await expect(page.locator('.watchlist-pane')).toBeVisible();
    }

    const languageBtn = page.locator('button[data-language]');
    await expect(languageBtn).toHaveAttribute('data-language', 'en');
    await expect(page.locator('html')).toHaveAttribute('lang', 'en');
    await languageBtn.click();
    await expect(languageBtn).toHaveAttribute('data-language', 'ko');
    await expect(page.locator('html')).toHaveAttribute('lang', 'ko');
    await expect(page).toHaveTitle('주식');
    await expect(page.getByRole('tab', { name: '거래 상위' })).toBeVisible();
    await expect(page.getByRole('button', { name: '로그인' })).toBeVisible();

    await page.reload();
    await expect(page.locator('button[data-language]')).toHaveAttribute('data-language', 'ko');
    await expect(page.getByRole('tab', { name: '거래 상위' })).toBeVisible();

    await page.locator('button[data-language]').click();
    await expect(page.locator('html')).toHaveAttribute('lang', 'en');
    await expect(page).toHaveTitle('Stocks');
    await expect(page.getByRole('tab', { name: 'Active' })).toBeVisible();

    expect(errors).toEqual([]);
  });
});
