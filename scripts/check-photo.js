#!/usr/bin/env node
// scripts/check-photo.js
//
// A photo of the page, added as a chart, in a real browser (#98, #100).
//
// A photo is read by homr, which is not this project's code: omr/worker.js,
// started by the page as a Worker of its own. This drives a headless Chrome
// through all of it with the photo kept in ios/MellophoneTests/Fixtures: the
// file picker taking a picture, the naming row, the reader, the page kept as
// a JPEG in a PDF in IndexedDB with what the reader said beside it, and the
// chart opening from that. The chart has to read bar for bar as the sample
// chart that ships (the photo is a photo of that chart).
//
//     bash scripts/fetch-omr-models.sh     once: the reader's models, 212 MB
//     node scripts/check-photo.js
//
// With the models in omr-models/ the real reader runs, four pages of it, and
// the check takes three to five minutes. Without them it says so and runs
// everything round the reader on the answer the real reader gave for this
// photo (Fixtures/reading-photo-band-room-march.json), in about fifteen
// seconds. Run it after touching the charts card, chartPicked, the picture
// code, musicXmlScore or omr/.
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { launchChrome, sleep } = require('./lib/chrome');

const ROOT = path.resolve(__dirname, '..');
const FIX = path.join(ROOT, 'ios', 'MellophoneTests', 'Fixtures');
const MODELS = path.join(ROOT, 'omr-models');
// RECORDED=1 runs on the reader's recorded answer even where the models are:
// fifteen seconds, and everything the page itself does to a photo.
// --live is the deployed site: its own page, its own reader, and the models
// from the release through the Worker, which nothing local can prove. It
// reads the one photo and stops.
const LIVE = process.argv.includes('--live') ? 'https://honkitup.themassfellers.com/' : null;
const REAL = LIVE !== null || (!process.env.RECORDED && fs.existsSync(MODELS) && fs.readdirSync(MODELS).filter(n => n.endsWith('.onnx')).length === 5);
const TYPES = { '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.txt': 'text/plain; charset=utf-8',
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript',
  '.webmanifest': 'application/manifest+json', '.png': 'image/png' };

let failures = 0, passes = 0;
function check(ok, what, detail) {
  if (ok) passes++;
  else { failures++; console.log(`  FAIL ${what}${detail !== undefined ? `: ${detail}` : ''}`); }
}

// Each bar as the notes in it, the way PhotoLevels compares two readings.

// The line the page logs after making a photo level: what it was and what
// the levelled picture measures as now.
const info0 = lines => lines.some(l => /\[OMR\] IMG_4821\.png: 3 of 3 staves made level in \d+ ms, the steepest dropped (7\d|8\d) rows and now drops -?[0-2]$/.test(l));
const BARS = `(() => {
  const bars = {};
  for (const e of part.score.events) {
    const name = eventIsRest(e) ? 'r' : e.isClap ? 'x' : e.writtenName;
    bars[e.measure] = (bars[e.measure] || '') + name + ':' + Math.round(e.durationBeats * 1000) + ' ';
  }
  return JSON.stringify(bars);
})()`;

(async () => {
  console.log('A photo of the page (#98, #100): picked, named, read by homr, kept and opened in a real browser');
  if (LIVE) console.log(`  the deployed site, ${LIVE}: its reader and its models, several minutes`);
  else if (REAL) console.log('  the real reader, from omr-models/: three to five minutes');
  else console.log(`  SKIPPED the real reader: ${process.env.RECORDED ? 'RECORDED=1 was asked for' : 'no omr-models/ on this machine (bash scripts/fetch-omr-models.sh)'}.\n  Everything round it runs on the answer the real reader gave for this photo.`);
  const server = http.createServer((req, res) => {
    let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (p.endsWith('/')) p += 'index.html';
    // A model is asked for as /omr-models/<its sha256>/<its name>, which is
    // how the live site serves it; here they are one flat folder.
    const model = /^\/omr-models\/[0-9a-f]{64}\/([^/]+\.onnx)$/.exec(p);
    const file = model ? path.join(MODELS, model[1]) : path.join(ROOT, path.normalize(p));
    if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store', 'Content-Length': fs.statSync(file).size });
    fs.createReadStream(file).pipe(res);
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const base = LIVE || `http://127.0.0.1:${server.address().port}/index.html`;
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
    // The models come from this server, not the live site; and with none
    // here, the reader is stood in for by its own recorded answer.
    if (!LIVE) await chrome.evaluate(`localStorage.setItem('mello-omr-models', '/omr-models/'); true`);
    if (!REAL) {
      const recorded = JSON.parse(fs.readFileSync(path.join(FIX, 'reading-photo-band-room-march.json'), 'utf8')).pages[0];
      await chrome.evaluate(`window.__recorded = ${JSON.stringify({ ok: true, musicXml: recorded.musicXml, staves: recorded.staves, noteColumns: recorded.columns, crop: { x0: 0, y0: 0, x1: 1, y1: 1 } })};
        window.omrStart = async () => { omr.worker = { postMessage() {}, terminate() {} }; omr.backend = 'recorded'; return {}; };
        window.omrRead = async () => window.__recorded; true`);
    }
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
    check(await chrome.evaluate(`!document.getElementById('chartNamingNote').hidden`), 'the first photo is told about the download before it starts');
    await chrome.evaluate(`document.getElementById('chartName').value = '  Fight   Song (photo) \\u{1F3BA}  '; chartNamed(true); true`);
    check(await chrome.evaluate(`document.getElementById('chartMessage').textContent`) === 'Getting the photo reader. This happens once and is about 150 MB.', 'it says it is getting the reader', await chrome.evaluate(`document.getElementById('chartMessage').textContent`));
    if (await until(OPEN, 300000, 'the photo opens as a chart')) {
      check(await chrome.evaluate(`document.getElementById('chartTitle').textContent`) === 'Fight Song (photo) \u{1F3BA}', 'under the name typed, tidied', await chrome.evaluate(`document.getElementById('chartTitle').textContent`));
      const got = await chrome.evaluate(BARS);
      check(got === want, 'the photo reads bar for bar as the chart it is a photo of', got === want ? '' : `\n    want ${want}\n    got  ${got}`);
      check(await chrome.evaluate(`part.score.raster === true`), 'read as a picture page');
      // Every note where it is on the page: inside its own line, left to
      // right in the order played, and a line for each of the three printed.
      const placed = await chrome.evaluate(`(() => { const s = part.score; let inside = 0, order = true, last = null;
        for (const e of s.events) { const y = s.systems[e.place.system]; if (e.place.x >= y.x0 - 1 && e.place.x <= y.x1 + 1 && e.place.y >= y.inkBottom && e.place.y <= y.inkTop) inside++;
          if (e.voice === 0) { if (last && last.system === e.place.system && e.place.x < last.x - 0.01) order = false; last = e.place; } }
        return { events: s.events.length, inside, order, lines: s.systems.length, bars: s.systems.map(y => y.bars.length).join(',') }; })()`);
      check(placed.inside === placed.events && placed.order && placed.lines === 3 && placed.bars === '5,7,4', 'every note is placed on its own line of the photo', JSON.stringify(placed));
      // This photo was taken at an angle: its staves drop 60 to 81 rows of
      // 2400 across the page. The page measures how each staff lies inside
      // the outline homr-web boxes, and keeps the picture made LEVEL (#106).
      // Where each staff ends up is where the iOS engine's own grid puts its
      // middle, to a row or two; and the page measures the levelled picture
      // again and says in the log what is left.
      const lies = await chrome.evaluate(`listCharts().then(all => all[all.length - 1].reading.pages[0].staves)`);
      const truth = JSON.parse(fs.readFileSync(path.join(FIX, 'reading-phone-band-room-march.json'), 'utf8')).pages[0].staves;
      const off = lies.map((l, i) => Math.max(Math.abs(l.cy - truth[i].cy), Math.abs(l.h - truth[i].h)));
      check(lies.length === 3 && lies.every(l => l.tilt === undefined) && off.every(d => d < 0.0015), 'every staff is kept level, where it was at its middle',
        `cy, h, tilt: ${lies.map(l => [l.cy, l.h, l.tilt].map(v => typeof v === 'number' ? v.toFixed(4) : v).join(' ')).join(' | ')}; want ${truth.map(l => [l.cy, l.h].map(v => v.toFixed(4)).join(' ')).join(' | ')}`);
      // And each note is on its staff where the staff is under it: within
      // its five lines and three ledger lines either way, which a level
      // box missed by more than that at both ends of every line.
      const onStaff = await chrome.evaluate(`listCharts().then(all => { const page = all[all.length - 1].reading.pages[0], s = part.score; let on = 0;
        for (const e of s.events) { const box = page.staves.slice().sort((a, b) => a.cy - b.cy)[e.place.system];
          const middle = (1 - (box.cy + (box.tilt || 0) * (e.place.x / page.width - box.cx) / box.w)) * page.height;
          if (Math.abs(e.place.y - middle) <= (4 + 6) * box.h * page.height / 8) on++; }
        return { on, events: s.events.length }; })`);
      check(onStaff.on === onStaff.events && onStaff.events === 56, 'and every note is boxed on its staff, not beside it', JSON.stringify(onStaff));
      check(info0(await chrome.evaluate(`window.__info`)), 'and the log says the picture was made level, measured again');
      const kept = await chrome.evaluate(`listCharts().then(all => { const c = all[all.length - 1]; const head = new TextDecoder('latin1').decode(c.bytes.subarray(0, 8)); const text = new TextDecoder('latin1').decode(c.bytes.subarray(0, 2000)); return { size: c.bytes.length, head, jpeg: /DCTDecode/.test(text), engine: c.reading ? c.reading.engine : null, pages: c.reading ? c.reading.pages.length : 0 }; })`);
      check(kept.head.startsWith('%PDF-1.4') && kept.jpeg, 'kept as a PDF of the photo as a JPEG', JSON.stringify(kept));
      check(/^homr-web /.test(kept.engine || '') && kept.pages === 1, 'with what the reader said beside it', JSON.stringify(kept));
      check(kept.size > 50000 && kept.size < 3000000, 'which is a sensible size', kept.size);
      const info = await chrome.evaluate(`window.__info.filter(l => /\\[OMR\\]|\\[CHARTS\\]/.test(l))`);
      check(info.some(l => /\[OMR\] IMG_4821\.png: 1800 x 2400, 3 staves, 56 notes, read in/.test(l)), 'and the log says what was read', info.join(' | '));
      check(info.some(l => /\[CHARTS\] Fight Song.*1 page\(s\) from 1 picture\(s\), 16 bars/.test(l)), 'and what was kept', info.join(' | '));
      check(await chrome.evaluate(`omr.worker === null`), 'and the reader is let go when it is done');
      // SHOT=<file.png> keeps a picture of the photo's own lines on the
      // chart screen, with a note in the second line picked, to look at.
      if (process.env.SHOT) {
        await chrome.evaluate(`(() => { const entry = makeTimeline(part.score, 0, part.score.playOrder, 100, instrument).entries.find(e => e.event.measure === 7 && e.frequency !== null); hearEntry(entry);
          document.getElementById('chartPage').scrollIntoView({ block: 'start' }); return true; })()`);
        await sleep(400);
        fs.writeFileSync(process.env.SHOT, Buffer.from((await chrome.send('Page.captureScreenshot', { format: 'png' })).data, 'base64'));
      }
      // Opened again, it is read from what was kept: no reader, at once.
      await fresh();
      await chrome.evaluate(`window.__info = []; [...document.querySelectorAll('#chartList .chart-open')].pop().click(); true`);
      if (await until(OPEN, 8000, 'the photo opens again from what was kept')) {
        check(await chrome.evaluate(BARS) === want, 'and reads the same', '');
        check(await chrome.evaluate(`omr.worker === null && window.__info.some(l => /\\[OMR\\] .* opened from its reading/.test(l))`), 'without the reader');
      }
    }
    await fresh();
    check((await titles()).length === 2, 'two charts in the list', (await titles()).join(', '));
    if (LIVE) {
      const from = await chrome.evaluate(`performance.getEntriesByType('resource').map(r => r.name).filter(n => /omr-models|omr\\/worker/.test(n)).map(n => n.replace(/[0-9a-f]{64}/, 'sha')).join(' ')`);
      console.log(`  fetched: ${from || 'nothing the page itself asked for (the reader fetches in its own worker)'}`);
      throw Object.assign(new Error('live'), { done: true });
    }

    // 2. Two pictures at once are two pages of one chart, in name order, and
    // a named file offers its own name.
    await chrome.evaluate(`window.__info = []; true`);
    await pick([path.join(FIX, 'photo-small-band-room-march.png'), path.join(FIX, 'photo-band-room-march.png')]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'two pictures are asked for one name');
    check(await chrome.evaluate(`document.getElementById('chartName').value`) === 'photo-band-room-march', 'the first by name offers its name', await chrome.evaluate(`document.getElementById('chartName').value`));
    check(await chrome.evaluate(`document.getElementById('chartNamingNote').hidden`), 'the download is not announced a second time');
    await chrome.evaluate(`chartNamed(true); true`);
    if (await until(OPEN, 400000, 'two pictures open as one chart')) {
      const pages = await chrome.evaluate(`JSON.stringify([...new Set(part.score.systems.map(s => s.page))])`);
      check(pages === '[0,1]', 'of two pages', pages);
      check(await chrome.evaluate(`part.score.events.filter(e => !eventIsRest(e)).length`) === 2 * notes, 'with every note of both', await chrome.evaluate(`part.score.events.filter(e => !eventIsRest(e)).length`));
    }
    await fresh();

    // 3. The same name again does not make two rows a student cannot tell apart.
    await pick([path.join(FIX, 'photo-small-band-room-march.png')]);
    await until(`!document.getElementById('chartNaming').hidden`, 5000, 'a third picture is asked for a name');
    await chrome.evaluate(`document.getElementById('chartName').value = 'photo-band-room-march'; chartNamed(true); true`);
    await until(OPEN, 300000, 'the small clean picture opens');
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
    if (!e.done) check(false, 'the check ran to the end', e.message);
  } finally {
    await chrome.close();
    server.close();
    fs.rmSync(chrome.profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    fs.rmSync(scratch, { recursive: true, force: true });
  }
  console.log(`\n${passes}/${passes + failures} passed`);
  process.exit(failures ? 1 : 0);
})();
