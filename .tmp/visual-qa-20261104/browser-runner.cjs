const { chromium } = require('/home/hugo/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const readline = require('node:readline');
const fs = require('node:fs');
const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
(async () => {
  globalThis.context = await chromium.launchPersistentContext(__dirname + '/browser-profile-host-light', {
    executablePath: '/usr/lib/chromium/chromium', headless: false,
    viewport: { width: 1440, height: 900 }, args: ['--window-size=1460,1020'],
  });
  globalThis.page = context.pages()[0] || await context.newPage();
  page.setDefaultTimeout(8000);
  page.setDefaultNavigationTimeout(30000);
  globalThis.network = [];
  globalThis.browserErrors = [];
  globalThis.evidence = '/home/hugo/Bureau/miadounou/docs/testing/evidence/admin-visual-20261104';
  globalThis.fs = fs;
  globalThis.snap = async (label, width, height) => {
    await page.setViewportSize({ width, height });
    await page.waitForTimeout(600);
    await page.screenshot({ path: evidence + '/' + label + '-' + width + '.png', timeout: 15000 });
    return label + '-' + width + '.png';
  };
  page.on('response', r => {
    const u = new URL(r.url());
    if (u.host === 'localhost:3000' || r.status() >= 400) network.push({ path: u.pathname, status: r.status(), method: r.request().method() });
  });
  page.on('pageerror', e => browserErrors.push(String(e)));
  page.on('requestfailed', r => browserErrors.push('requestfailed ' + new URL(r.url()).pathname + ' ' + r.failure()?.errorText));
  page.on('console', m => { if (m.type() === 'error') browserErrors.push(m.text().replace(/(token|authorization)[^\n]*/gi, '[redacted]')); });
  await page.goto('http://localhost:3001', { waitUntil: 'domcontentloaded' });
  console.log('BROWSER_READY');
  const rl = readline.createInterface({ input: process.stdin, terminal: false });
  for await (const line of rl) {
    try {
      let timer;
      const result = await Promise.race([
        new AsyncFunction(JSON.parse(line).code)(),
        new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('Commande expirée après 45 secondes')), 45000); }),
      ]).finally(() => clearTimeout(timer));
      console.log('RESULT ' + JSON.stringify(result ?? null));
    } catch(e) { console.log('COMMAND_ERROR ' + e.message); }
  }
})().catch(e => { console.error(e.message); process.exitCode = 1; });
