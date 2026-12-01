// Drives the LG app with remote-control keys in a 1920x1080 Chromium against tools/mock-server.js, saving a
// screenshot of each screen and failing on any script error.  node tools/ui-test.js <outdir>
const { chromium } = require(process.env.PW || 'playwright');
const out = process.argv[2] || '/tmp/huefin-webos-shots';
require('fs').mkdirSync(out, { recursive: true });

(async () => {
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
  const errors = [];
  page.on('pageerror', e => errors.push('pageerror: ' + e.message));
  page.on('console', m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) errors.push('console: ' + m.text()); });
  const key = async (k, n = 1, wait = 180) => { for (let i = 0; i < n; i++) { await page.keyboard.press(k); await page.waitForTimeout(wait); } };
  const shot = async (name, wait = 600) => { await page.waitForTimeout(wait); await page.screenshot({ path: `${out}/${name}.png` }); console.log('shot', name); };
  const focused = () => page.evaluate(() => { const f = document.querySelector('.focus'); return f ? (f.className + ' | ' + (f.textContent || '').trim().slice(0, 60)) : 'none'; });
  const step = async (label) => console.log('  focus after', label, '→', await focused());

  await page.goto('http://localhost:8000/');
  await page.evaluate(() => localStorage.clear());
  await page.reload();
  await shot('01-login', 900);

  // Sign in: server, user, wrong password first.
  await page.fill('input[type=text] >> nth=0', 'localhost:8096');
  await page.fill('input[type=text] >> nth=1', 'Trae');
  await page.fill('input[type=password]', 'nope');
  await page.click('text=Sign In');
  await page.waitForTimeout(900);
  console.log('  error shown:', await page.textContent('.err'));
  await page.fill('input[type=password]', 'pw');
  await page.click('text=Sign In');
  await page.mouse.move(1915, 5);   // the pointer focuses what it hovers (Magic Remote); keep it out of the way
  await shot('02-home', 1800);
  await step('home load');
  await key('ArrowDown'); await step('down');
  await shot('03-home-row1');
  await key('ArrowDown'); await key('ArrowRight', 2); await step('down right right');
  await shot('04-home-row2');
  await key('ArrowDown', 3); await step('down x3');
  await shot('05-home-lower');

  // Library tab.
  await key('Escape'); await step('back to tabs');
  await key('ArrowRight'); await step('tab right');
  await shot('06-library', 900);
  await key('ArrowDown'); await key('Enter'); await shot('07-grid', 1200); await step('grid');
  await key('ArrowDown'); await key('ArrowRight', 2); await step('grid move');
  await key('Enter'); await shot('08-detail-movie', 1500); await step('detail');

  // Play from details: player, controls, audio menu.
  await key('Enter'); await page.waitForTimeout(2500); await shot('09-player', 200); await step('player');
  await key('ArrowDown'); await shot('10-player-controls', 400); await step('controls');
  await key('ArrowRight'); await key('Enter'); await shot('11-audio-menu', 500); await step('audio menu');
  await key('ArrowDown'); await key('Enter'); await page.waitForTimeout(500);
  await key('ArrowDown'); await key('ArrowRight', 2); await key('Enter'); await shot('12-subs-menu', 500); await step('subs menu');
  await key('ArrowDown'); await key('Enter'); await page.waitForTimeout(1500); await shot('13-player-subs', 200);
  await key('ArrowRight', 3, 60); await page.waitForTimeout(150); await shot('14-seeking', 50);
  await page.waitForTimeout(1200);
  await key('Escape'); await page.waitForTimeout(300); await key('Escape'); await page.waitForTimeout(800); await step('closed player');
  await shot('15-after-player', 400);
  await key('Escape'); await key('Escape'); await page.waitForTimeout(500); await step('back to library');

  // A show: seasons and episodes.
  await key('Escape'); await key('ArrowLeft'); await page.waitForTimeout(800); await key('ArrowDown', 2);
  const showCard = await page.$('.card >> text=Bluey');
  if (showCard) { await showCard.evaluate(e => e.click()); await shot('16-detail-show', 1600); await key('ArrowDown'); await step('season pills'); await key('ArrowDown'); await step('episodes'); await shot('17-episodes', 500); }
  // An episode: intro skip button.
  await key('Enter'); await page.waitForTimeout(4500); await shot('18-episode-skip-intro', 100); await step('episode playing');
  await key('Escape'); await page.waitForTimeout(800); await key('Escape'); await page.waitForTimeout(600);

  // Search.
  await key('Escape'); await page.waitForTimeout(300);
  for (let i = 0; i < 3; i++) await key('ArrowRight');
  await step('search tab'); await key('ArrowDown'); await step('search box');
  await page.keyboard.type('dun'); await page.waitForTimeout(1200); await shot('19-search', 300);

  // Settings.
  await key('Escape'); await key('ArrowUp'); await key('ArrowRight', 2); await shot('20-settings', 900); await step('settings');
  await key('ArrowDown'); await key('Enter'); await shot('21-quality-menu', 500);
  await key('Escape');

  const log = await (await page.request.get('http://localhost:8096/__log')).json();
  console.log('server calls:\n  ' + log.map(l => l.slice(0, 160)).join('\n  '));
  console.log('ERRORS:', errors.length ? errors.join('\n') : 'none');
  await browser.close();
  process.exit(errors.length ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
