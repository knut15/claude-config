// Runs every web case from design.config.cjs: viewport x theme, page overflow, off-screen controls,
// automated accessibility (axe, WCAG A/AA tags) and screenshot comparison.
// Copy to tests/design/design-matrix.spec.ts. Automated checks do not replace keyboard/focus review.
import { createRequire } from 'node:module';
import { join } from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';

const require = createRequire(join(process.cwd(), 'package.json'));
const { expandCases, loadConfig } = require('./design-cases.cjs');

for (const c of expandCases(loadConfig())) {
  test(c.title, async ({ page }) => {
    await page.setViewportSize(c.viewport);
    await page.emulateMedia({ colorScheme: c.theme, reducedMotion: 'reduce' });
    await page.goto(c.url);
    await expect(page.locator(c.ready).first()).toBeVisible();
    await page.evaluate(() => document.fonts.ready);

    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(overflow, 'horizontal page overflow (px)').toBeLessThanOrEqual(0);

    // Interactive elements pushed outside the viewport horizontally, outside any intended scroll container.
    const offscreen = await page.evaluate(() => {
      const interactive = 'a[href],button,input,select,textarea,[role="button"],[role="link"],[tabindex]:not([tabindex="-1"])';
      const inScroller = (el: Element) => {
        for (let p = el.parentElement; p && p !== document.body; p = p.parentElement) {
          const s = getComputedStyle(p);
          if (/(auto|scroll)/.test(s.overflowX) && p.scrollWidth > p.clientWidth) return true;
        }
        return false;
      };
      return [...document.querySelectorAll(interactive)]
        .filter(el => {
          const r = el.getBoundingClientRect();
          return r.width > 0 && r.height > 0 && (r.left < -0.5 || r.right > window.innerWidth + 0.5) && !inScroller(el);
        })
        .map(el => el.outerHTML.slice(0, 120));
    });
    expect(offscreen, 'controls outside the viewport').toEqual([]);

    const axe = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    expect(axe.violations.map(v => `${v.id}: ${v.nodes.map(n => n.target.join(' ')).join(', ')}`), 'axe violations').toEqual([]);

    if (c.screenshot !== false) {
      await expect(page).toHaveScreenshot(`${c.key}.png`, { fullPage: true, animations: 'disabled', caret: 'hide' });
    }
  });
}
