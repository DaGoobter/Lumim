// Drives the newer parts of the LG app (Studios & Networks, Live TV, Requests) against tools/mock-server.js.
// The TV's webOS service is stood in for by services/com.huefin.app.service/fetch.js itself, run in Node.
//   node tools/ui-test-tabs.js <outdir>
const { chromium } = require(process.env.PW || 'playwright');
const path = require('path');
const huefinFetch = require(path.join(__dirname, '..', 'services', 'com.huefin.app.service', 'fetch.js'));
const out = process.argv[2] || '/tmp/huefin-webos-tabs';
require('fs').mkdirSync(out, { recursive: true });

(async () => {
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
  const errors = [];
  page.on('pageerror', e => errors.push('pageerror: ' + e.message));
  page.on('console', m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) errors.push('console: ' + m.text()); });
  await page.exposeFunction('__huefinFetch', p => new Promise(r => huefinFetch(p, r)));
  await page.addInitScript(() => {
    window.PalmServiceBridge = function () { const self = this;
      this.call = (uri, params) => window.__huefinFetch(JSON.parse(params)).then(r => { r.returnValue = true; self.onservicecallback(JSON.stringify(r)); }); };
  });
  const key = async (k, n = 1, wait = 180) => { for (let i = 0; i < n; i++) { await page.keyboard.press(k); await page.waitForTimeout(wait); } };
  const shot = async (name, wait = 600) => { await page.waitForTimeout(wait); await page.screenshot({ path: `${out}/${name}.png` }); console.log('shot', name); };
  const focused = () => page.evaluate(() => { const f = document.querySelector('.focus'); return f ? (f.className + ' | ' + (f.textContent || '').trim().slice(0, 70)) : 'none'; });
  const step = async (label) => console.log('  focus after', label, '→', await focused());

  await page.goto('http://localhost:8000/');
  await page.evaluate(() => localStorage.clear());
  await page.reload();
  await page.waitForTimeout(700);
  await page.fill('input[type=text] >> nth=0', 'localhost:8096');
  await page.fill('input[type=text] >> nth=1', 'Trae');
  await page.fill('input[type=password]', 'pw');
  await page.click('text=Sign In');
  await page.mouse.move(1915, 5);   // keep the pointer out of the way (it focuses what it hovers, like the Magic Remote)
  await page.waitForTimeout(2000);

  // Home: go down to the bottom rows.
  await key('ArrowDown', 8, 250); await step('home bottom');
  await shot('01-home-studios', 800);
  await key('ArrowDown', 2, 250); await step('networks');
  await shot('02-home-networks', 600);
  await key('Enter'); await shot('03-brand', 1200); await step('brand screen');
  await key('Escape'); await page.waitForTimeout(500);

  // Library tab: studios and networks under the libraries.
  await key('Escape'); await key('ArrowRight'); await page.waitForTimeout(900);
  await key('ArrowDown', 2, 250); await step('library studios'); await shot('04-library', 600);
  await key('Escape');

  // Live TV.
  await key('ArrowRight'); await page.waitForTimeout(1200); await shot('05-live', 300);
  await key('ArrowDown'); await step('guide'); await key('ArrowRight'); await step('guide right'); await key('ArrowDown'); await step('guide down');
  await shot('06-live-focus', 300);
  await key('ArrowLeft', 4); await step('channel'); await key('Enter'); await page.waitForTimeout(2500); await shot('07-live-playing', 200); await step('live player');
  await key('Escape'); await page.waitForTimeout(800);

  // Requests: connects from the shared sign-in, shows requests and trending.
  await key('Escape'); await key('ArrowRight', 2); await page.waitForTimeout(2000); await shot('08-requests', 300); await step('requests tab');
  await key('ArrowDown'); await step('into requests'); await key('ArrowDown'); await step('row'); await shot('09-requests-focus', 300);
  await key('ArrowDown'); await key('Enter'); await shot('10-request-menu', 500); await step('menu');
  await key('Enter'); await page.waitForTimeout(800); await shot('11-requested', 300);

  const log = await (await page.request.get('http://localhost:8096/__log')).json();
  console.log('server calls:\n  ' + log.filter(l => /SEERR|DisplayPref|LiveTv|studio/i.test(l)).map(l => l.slice(0, 160)).join('\n  '));
  console.log('ERRORS:', errors.length ? errors.join('\n') : 'none');
  await browser.close();
  process.exit(errors.length ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
