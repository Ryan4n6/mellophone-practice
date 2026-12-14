#!/usr/bin/env node
// scripts/check-photo.js
//
// A picture of the page, added as a chart, in a real browser (#98).
//
// scripts/check-score.js already holds the flattener to the iOS app's, pixel
// for pixel, in node. What node cannot run is everything around it: the
// file picker taking a picture, the browser decoding it, the naming row, the
// worker, the browser's own compression, the PDF kept in IndexedDB and the
// chart opening from it. This drives a headless Chrome through all of that
// with the photo kept in ios/MellophoneTests/Fixtures, and expects the chart
// it makes to read bar for bar as the sample chart that ships (the photo is
// a photo of that chart).
//
//     node scripts/check-photo.js
//
// About fifteen seconds. Run it after touching the charts card, chartPicked,
// the picture code or the PHOTO section of the reader block.
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { launchChrome, sleep } = require('./lib/chrome');

const ROOT = path.resolve(__dirname, '..');
const FIX = path.join(ROOT, 'ios', 'MellophoneTests', 'Fixtures');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript',
  '.webmanifest': 'application/manifest+json', '.png': 'image/png' };

let failures = 0, passes = 0;
function check(ok, what, detail) {
  if (ok) passes++;
  else { failures++; console.log(`  FAIL ${what}${detail !== undefined ? `: ${detail}` : ''}`); }
}

// Each bar as the notes in it, the way PhotoLevels compares two readings.
const BARS = `(() => {
  const bars = {};
  for (const e of part.score.events) {
    const name = eventIsRest(e) ? 'r' : e.isClap ? 'x' : e.writtenName;
    bars[e.measure] = (bars[e.measure] || '') + name + ':' + Math.round(e.durationBeats * 1000) + ' ';
  }
  return JSON.stringify(bars);
})()`;

(async () => {
  console.log('A picture of the page (#98): picked, named, flattened, kept and opened in a real browser');
  const server = http.createServer((req, res) => {
    let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (p.endsWith('/')) p += 'index.html';
    const file = path.join(ROOT, path.normalize(p));
    if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(fs.readFileSync(file));
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${server.address().port}/index.html`;
  const chrome = await launchChrome();
  // A phone names its photos like this, which is no name for a chart.
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'honk-photo-'));
  const camera = path.join(scratch, 'IMG_4821.png');
  fs.copyFileSync(path.join(FIX, 'photo-band-room-march.png'), camera);
  const notPicture = path.join(scratch, 'IMG_0001.jpg');
  fs.writeFileSync(notPicture, 'this is not a picture, whatever it is called');

  const pick = async files => {
    const r = await chrome.send('Runtime.evaluate', { expression: `document.querySelector('#chartAdd input')` });
    await chrome.send('DOM.setFileInputFiles', { files, objectId: r.result.objectId });
  };
  const until = async (expression, ms, what) => {
    const end = Date.now() + ms;
    while (Date.now() < end) { if (await chrome.evaluate(expression)) return true; await sleep(150); }
    check(false, what, `not within ${ms / 1000} s`);
    return false;
  };
  // The chart screen keeps its last state when it is closed, so "it opened"
  // is asked of a screen put back to loading first.
  const fresh = () => chrome.evaluate(`closeChart(); showChartState('loading'); part.score = null; true`);
  const OPEN = `!document.getElementById('chartReady').hidden && !!part.score`;
  const titles = () => chrome.evaluate(`[...document.querySelectorAll('#chartList .chart-title')].map(e => e.textContent)`);

  try {
    await chrome.send('Emulation.setDeviceMetricsOverride', { width: 375, height: 700, deviceScaleFactor: 2, mobile: true });
    const loaded = chrome.once('Page.loadEventFired', 15000).catch(() => null);
    await chrome.send('Page.navigate', { url: base });
    await loaded;
    await until(`document.querySelectorAll('#chartList .chart-title').length === 1`, 8000, 'the sample chart is in the list');
    await chrome.evaluate(`window.__errors = []; const e = console.error; console.error = (...a) => { window.__errors.push(a.join(' ')); e.apply(console, a); };
      window.__info = []; const i = console.info; console.info = (...a) => { window.__info.push(a.join(' ')); i.apply(console, a); }; true`);
    await fresh();
    const accept = await chrome.evaluate(`(() => { const i = document.querySelector('#chartAdd input'); return i.accept + ' ' + i.multiple; })()`);
    check(/image\/\*/.test(accept) && /pdf/.test(accept) && / true$/.test(accept), 'the picker takes PDFs and pictures, several at once', accept);

    // The answer: the sample chart that ships, read from its PDF.
    await chrome.evaluate(`document.querySelector('#chartList .chart-open').click(); true`);
    await until(OPEN, 15000, 'the sample chart opens');
    const want = await chrome.evaluate(BARS);
    check(Object.keys(JSON.parse(want)).length === 16, 'the sample chart has sixteen bars', Object.keys(JSON.parse(want)).length);
    const notes = await chrome.evaluate(`part.score.events.filter(e => !eventIsRest(e)).length`);
    await fresh();

    // 1. A photo with a camera's name: asked for a name, "My part" offered.
    await pick([camera]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'a picture is asked for a name');
    check(await chrome.evaluate(`document.getElementById('chartName').value`) === 'My part', 'a camera file name is not offered as the name', await chrome.evaluate(`document.getElementById('chartName').value`));
    const fits = await chrome.evaluate(`Math.max(document.documentElement.scrollWidth, innerWidth)`);
    check(fits <= 375, 'the naming row fits a 375 phone', fits);
    await chrome.evaluate(`document.getElementById('chartName').value = '  Fight   Song (photo) \\u{1F3BA}  '; chartNamed(true); true`);
    check(await chrome.evaluate(`document.getElementById('chartMessage').textContent`) === 'Reading the picture', 'it says it is reading the picture');
    if (await until(OPEN, 90000, 'the photo opens as a chart')) {
      check(await chrome.evaluate(`document.getElementById('chartTitle').textContent`) === 'Fight Song (photo) \u{1F3BA}', 'under the name typed, tidied', await chrome.evaluate(`document.getElementById('chartTitle').textContent`));
      const got = await chrome.evaluate(BARS);
      check(got === want, 'the photo reads bar for bar as the chart it is a photo of', got === want ? '' : `\n    want ${want}\n    got  ${got}`);
      check(await chrome.evaluate(`part.score.raster === true`), 'read as a picture page');
      const kept = await chrome.evaluate(`listCharts().then(all => { const c = all[all.length - 1]; const head = new TextDecoder('latin1').decode(c.bytes.subarray(0, 8)); const text = new TextDecoder('latin1').decode(c.bytes.subarray(0, 2000)); return { size: c.bytes.length, head, flate: /FlateDecode/.test(text), gray: /DeviceGray/.test(text) }; })`);
      check(kept.head.startsWith('%PDF-1.4') && kept.flate && kept.gray, 'kept as a PDF of one compressed gray picture', JSON.stringify(kept));
      check(kept.size > 20000 && kept.size < 1500000, 'which is a sensible size', kept.size);
      const info = await chrome.evaluate(`window.__info.filter(l => /\\[PHOTO\\]|\\[CHARTS\\]/.test(l))`);
      check(info.some(l => /\[PHOTO\] IMG_4821\.png: 3024 x 4032, 3 staves, flattened to 2712 x 1704/.test(l)), 'and the log says what was done to it', info.join(' | '));
      check(info.some(l => /\[CHARTS\] Fight Song.*1 page\(s\) from 1 picture\(s\)/.test(l)), 'and what was kept', info.join(' | '));
    }
    await fresh();
    check((await titles()).length === 2, 'two charts in the list', (await titles()).join(', '));

    // 2. Two pictures at once are two pages of one chart, in name order, and
    // a named file offers its own name.
    await chrome.evaluate(`window.__info = []; true`);
    await pick([path.join(FIX, 'photo-small-band-room-march.png'), path.join(FIX, 'photo-band-room-march.png')]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'two pictures are asked for one name');
    check(await chrome.evaluate(`document.getElementById('chartName').value`) === 'photo-band-room-march', 'the first by name offers its name', await chrome.evaluate(`document.getElementById('chartName').value`));
    await chrome.evaluate(`chartNamed(true); true`);
    if (await until(OPEN, 120000, 'two pictures open as one chart')) {
      const pages = await chrome.evaluate(`JSON.stringify([...new Set(part.score.systems.map(s => s.page))])`);
      check(pages === '[0,1]', 'of two pages', pages);
      check(await chrome.evaluate(`part.score.events.filter(e => !eventIsRest(e)).length`) === 2 * notes, 'with every note of both', await chrome.evaluate(`part.score.events.filter(e => !eventIsRest(e)).length`));
    }
    await fresh();

    // 3. The same name again does not make two rows a student cannot tell apart.
    await pick([path.join(FIX, 'photo-small-band-room-march.png')]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'a third picture is asked for a name');
    await chrome.evaluate(`document.getElementById('chartName').value = 'photo-band-room-march'; chartNamed(true); true`);
    await until(OPEN, 90000, 'the small clean picture opens');
    check(await chrome.evaluate(BARS) === want, 'a small clean picture reads as the chart too');
    await fresh();
    const list = await titles();
    check(list.includes('photo-band-room-march') && list.includes('photo-band-room-march 2'), 'a name already taken gets a number', list.join(', '));

    // 4. Cancel adds nothing; a file that is not a picture says so and adds nothing.
    await pick([camera]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'asked again');
    await chrome.evaluate(`chartNamed(false); true`);
    check(await chrome.evaluate(`document.getElementById('chartNaming').hidden`) && (await titles()).length === list.length, 'Cancel adds nothing');
    await pick([notPicture]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'a bad picture is still asked for a name');
    await chrome.evaluate(`chartNamed(true); true`);
    await until(`!chartsWorking`, 30000, 'a file that is not a picture is given up on');
    check(await chrome.evaluate(`document.getElementById('chartMessage').textContent`) === 'Could not open that file. Save it to this device first, then add it again.', 'and says it could not be opened', await chrome.evaluate(`document.getElementById('chartMessage').textContent`));
    check((await titles()).length === list.length, 'and adds nothing');
    check(!(await chrome.evaluate(`document.getElementById('chartAdd').classList.contains('busy')`)), 'and the button works again');

    // 5. A PDF picked with the same picker still opens as it always did.
    await fresh();
    await pick([path.join(FIX, 'repeats.pdf')]);
    await until(OPEN, 20000, 'a PDF still opens');
    check(await chrome.evaluate(`document.getElementById('chartTitle').textContent`) === 'repeats', 'under its file name', await chrome.evaluate(`document.getElementById('chartTitle').textContent`));
  } catch (e) {
    check(false, 'the check ran to the end', e.message);
  } finally {
    await chrome.close();
    server.close();
    fs.rmSync(chrome.profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    fs.rmSync(scratch, { recursive: true, force: true });
  }
  console.log(`\n${passes}/${passes + failures} passed`);
  process.exit(failures ? 1 : 0);
})();
