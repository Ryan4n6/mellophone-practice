#!/usr/bin/env node
// The drill, the tap tempo, the practice timer and the log (#113 to #116).
//
//     node scripts/check-practice.js
//
// First the arithmetic, run out of index.html with no browser: the taps and
// answers are the ones ios/MellophoneTests/PracticePolishTests.swift gives the
// app's TapTempo and PracticeTimer. Then the page itself in headless Chrome:
// a drill answered twice counts once, the timer counts time the page was not
// there for, Clear Log asks first, the tempo is remembered, and on a wide
// window the fingering chart sits beside the tab. About fifteen seconds.
'use strict';
const fs = require('fs'), path = require('path'), http = require('http'), vm = require('vm');
const { launchChrome, sleep } = require('./lib/chrome');
const ROOT = path.resolve(__dirname, '..');
const html = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');

let passes = 0, failures = 0;
const same = (what, got, want) => {
  if (JSON.stringify(got) === JSON.stringify(want)) { passes++; return; }
  failures++; console.log(`  FAIL ${what}: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`);
};

const ctx = { console: { log() {}, info() {}, warn() {}, error() {}, debug() {} }, Intl,
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} } };
vm.createContext(ctx);
vm.runInContext(html.split('<script>')[1].split('</script>')[0].replace(/\ninit\(\);\n/, '\n'), ctx);
const { tapTempo, timerRestore, recentPractice, formatTime } =
  vm.runInContext('({ tapTempo, timerRestore, recentPractice, formatTime })', ctx);

console.log('tap tempo');
const tempos = taps => { let held = []; return taps.map(at => { const r = tapTempo(held, at); held = r.taps; return r.bpm; }); };
same('steady', tempos([10, 10.5, 11, 11.5]), [null, 120, 120, 120]);
same('an uneven hand averages out', tempos([0, 0.52, 0.98, 1.51, 2.0]), [null, 115, 122, 119, 120]);
same('a new tempo is followed', tempos([0, 0.5, 1, 1.4, 1.7, 2.0]), [null, 120, 120, 129, 200, 200]);
same('a long gap starts over', tempos([0, 0.5, 3, 4]), [null, 120, null, 60]);
same('held to the slider\'s ends', tempos([0, 0.1, 5, 6.9]), [null, 220, null, 40]);
same('two taps at one moment are one', tempos([5, 5, 5.5]), [null, null, 120]);

console.log('timer and log');
const now = 1800000000000, H = 3600000;
const restore = o => timerRestore(JSON.stringify(o), now);
same('a run is picked up', restore({ banked: 60, startedAt: now - 2400000 }), { banked: 60, startedAt: now - 2400000 });
same('a forgotten run is dropped, the bank kept', restore({ banked: 60, startedAt: now - 9 * H }), { banked: 60, startedAt: null });
same('a forgotten run alone is nothing', restore({ banked: 0, startedAt: now - 9 * H }), null);
same('a clock set back is not trusted', restore({ banked: 0, startedAt: now + H }), null);
same('paused', restore({ banked: 95, startedAt: null }), { banked: 95, startedAt: null });
same('not a timer', timerRestore('{oops', now), null);
same('the last seven days', recentPractice([{ at: now, seconds: 300 }, { at: now - 6 * 24 * H, seconds: 200 },
  { at: now - 8 * 24 * H, seconds: 100 }, { date: '1/1/2026', seconds: 50 }], now), 500);
same('over an hour', formatTime(4500), '1:15:00');
same('under an hour', formatTime(605), '10:05');

(async () => {
  const server = http.createServer((req, res) => {
    if (new URL(req.url, 'http://x').pathname !== '/') { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(html);
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${server.address().port}/`;
  const chrome = await launchChrome();
  const ev = chrome.evaluate;
  const open = async () => {
    const loaded = chrome.once('Page.loadEventFired', 15000).catch(() => null);
    await chrome.send('Page.navigate', { url: base }); await loaded; await sleep(300);
  };
  const tab = i => ev(`document.querySelectorAll('.tab')[${i}].click(); true`);
  try {
    await chrome.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
    await open();
    console.log('drill');
    await tab(2);
    await ev(`document.getElementById('drillAudio').checked = false; true`);
    same('every note of the range can be tapped', await ev(`[...document.querySelectorAll('.drill-answer')].map(b => b.dataset.note).join() === getRange().map(n => n.name).join()`), true);
    const twice = await ev(`(() => { const asked = drillNote.name;
      const all = [...document.querySelectorAll('.drill-answer')], wrong = all.find(b => b.dataset.note !== asked);
      wrong.click(); answerDrill(asked); answerDrill(asked);
      return { total: drillTotal, correct: drillCorrect, right: all.filter(b => b.classList.contains('right')).map(b => b.dataset.note).join() === asked,
        wrong: wrong.classList.contains('wrong'), off: all.every(b => b.disabled), still: drillNote.name === asked }; })()`);
    same('a second answer does not count, and both notes are marked', twice, { total: 1, correct: 0, right: true, wrong: true, off: true, still: true });
    await sleep(2300);
    same('then one new question', await ev(`!drillPending && document.querySelectorAll('.drill-answer:disabled').length === 0`), true);
    same('a moved range moves the answers', await ev(`(() => { const lo = document.getElementById('rangeLow'), hi = document.getElementById('rangeHigh');
      lo.value = 'C4'; hi.value = 'E4'; saveRange(); const names = [...document.querySelectorAll('.drill-answer')].map(b => b.dataset.note);
      return names.join() + ' ' + names.includes(drillNote.name); })()`), 'C4,C#4,D4,Eb4,E4 true');
    same('the staff is above the answers and the switches', await ev(`(() => { const y = id => document.getElementById(id).getBoundingClientRect().top;
      return y('drillStaff') < y('drillAnswers') && y('drillAnswers') < y('drillSharps'); })()`), true);

    console.log('metronome');
    await tab(3);
    same('step by one', await ev(`document.querySelector('.tempo-btn[data-step="1"]').click(); tempo`), 121);
    const held = await ev(`(async () => { const b = document.querySelector('.tempo-btn[data-step="1"]');
      b.dispatchEvent(new PointerEvent('pointerdown')); await new Promise(r => setTimeout(r, 900));
      b.dispatchEvent(new PointerEvent('pointerup')); b.dispatchEvent(new MouseEvent('click', { detail: 1 })); const at = tempo;
      await new Promise(r => setTimeout(r, 300)); return at > 122 && tempo === at; })()`);
    same('held, it runs, and stops when let go', held, true);
    await ev(`setTempo(132); document.querySelector('[data-beats="3"]').click(); true`);
    await open(); await tab(3);
    same('remembered', await ev(`[tempo, timeSig, document.getElementById('tempoDisplay').textContent, document.querySelectorAll('.beat-dot').length, document.querySelector('[data-beats].active').textContent]`), [132, 3, '132', 3, '3/4']);

    console.log('timer');
    await tab(4);
    await ev(`saveSession(); true`);
    same('too short is said', await ev(`!document.getElementById('timerNotice').hidden && /10/.test(document.getElementById('timerNotice').textContent)`), true);
    same('no Clear Log on an empty log', await ev(`document.getElementById('logClear').hidden`), true);
    // The page is thrown away with the timer running, and opened forty minutes on.
    await ev(`toggleTimer(); const k = JSON.parse(localStorage.getItem('mello-timer')); k.startedAt -= 2400000; localStorage.setItem('mello-timer', JSON.stringify(k)); true`);
    await open(); await tab(4);
    same('forty minutes away are counted', await ev(`timerRunning && timerSeconds >= 2400 && timerSeconds < 2415`), true);
    await ev(`saveSession(); true`);
    same('logged, and the timer is back at nothing', await ev(`[JSON.parse(localStorage.getItem('mello-practice-log')).length, timerSeconds, localStorage.getItem('mello-timer'), document.querySelector('.log-week').textContent.startsWith('Last 7 days: 40:')]`), [1, 0, null, true]);
    await ev(`document.getElementById('logClear').click(); true`);
    same('Clear Log asks first', await ev(`[JSON.parse(localStorage.getItem('mello-practice-log')).length, document.getElementById('logClearAsk').hidden]`), [1, false]);
    await ev(`document.querySelector('#logClearAsk .btn-secondary').click(); true`);
    same('Cancel keeps it', await ev(`[JSON.parse(localStorage.getItem('mello-practice-log')).length, document.getElementById('logClear').hidden]`), [1, false]);
    await ev(`document.getElementById('logClear').click(); document.querySelector('#logClearAsk .btn-danger').click(); true`);
    same('and Clear Log clears it', await ev(`[localStorage.getItem('mello-practice-log'), document.getElementById('logClear').hidden]`), [null, true]);

    console.log('a wide window');
    const beside = `(() => { const c = document.getElementById('chartCard').getBoundingClientRect(), p = document.querySelector('.panel.active').getBoundingClientRect(); return [c.left >= p.right, Math.abs(c.top - p.top) < 2, document.documentElement.scrollWidth <= innerWidth]; })()`;
    for (const width of [1000, 1366]) {
      await chrome.send('Emulation.setDeviceMetricsOverride', { width, height: 768, deviceScaleFactor: 1, mobile: false });
      await open();
      for (let i = 0; i < 5; i++) { await tab(i); same(`${width} tab ${i}: the chart is beside it`, await ev(beside), [true, true, true]); }
    }
    await tab(1);
    same('and stays on screen down a long tab', await ev(`(async () => { window.scrollTo(0, 1500); await new Promise(r => setTimeout(r, 100));
      const c = document.getElementById('chartCard').getBoundingClientRect(); return scrollY > 1000 && c.top >= 0 && c.bottom <= innerHeight; })()`), true);
    await chrome.send('Emulation.setDeviceMetricsOverride', { width: 768, height: 1024, deviceScaleFactor: 1, mobile: false });
    await open();
    same('768: the chart is under it', (await ev(beside))[0], false);
  } catch (e) { same('the check ran to the end', e.message, 'yes'); }
  finally {
    await chrome.close(); server.close();
    fs.rmSync(chrome.profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  }
  console.log(`\n${passes}/${passes + failures} passed`);
  process.exit(failures ? 1 : 0);
})();
