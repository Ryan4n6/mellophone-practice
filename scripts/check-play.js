#!/usr/bin/env node
// scripts/check-play.js
//
// The Play preview's arithmetic (#95), run out of index.html with no page:
// what counts as a note in a Scale Run, what a streak is, and that a goal
// pays once. The harm this guards is a kid being told he played a scale he
// did not, or losing a streak he kept.
//
//   node scripts/check-play.js

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

const html = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const script = html.split('<script>')[1].split('</script>')[0].replace(/\ninit\(\);\n/, '\n');
const ctx = { console, localStorage: { getItem: () => null, setItem: () => {}, removeItem: () => {} } };
vm.createContext(ctx);
vm.runInContext(script, ctx);
const run = code => vm.runInContext(code, ctx);

let failures = 0, checks = 0;
function eq(got, want, what) {
  checks++;
  if (JSON.stringify(got) !== JSON.stringify(want)) { failures++; console.log(`  FAIL ${what}: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`); }
}

console.log('a Scale Run, as the microphone hears it');
// Readings 60 ms apart, five to a note, on every key and every horn: the whole
// line is followed, at the pitch that horn puts in the room.
const followed = run(`(() => { const out = [];
  for (const key of Object.keys(INSTRUMENTS)) for (const scale of arcadeRuns()) {
    const notes = scaleNotesFor(scale, key), r = arcadeRunNew(notes.map(n => soundingFrequency(n.freq, key)));
    let now = 0;
    for (const n of notes) for (let k = 0; k < 5; k++) arcadeRunTake(r, soundingFrequency(n.freq, key) * 1.01, now += 60);
    if (r.at !== notes.length) out.push(key + ' ' + scale.name + ' stopped at ' + r.at);
  } return out; })()`);
eq(followed, [], 'every line is followed to its last note on every horn');
eq(run(`(() => { const notes = scaleNotesFor(SCALES[0], 'mellophone'), r = arcadeRunNew(notes.map(n => soundingFrequency(n.freq, 'mellophone')));
  let now = 0; for (const n of notes) for (let k = 0; k < 5; k++) arcadeRunTake(r, n.freq, now += 60); return r.at; })()`), 0,
  'the page\'s own written pitch, a fifth above a mellophone, counts for nothing');
eq(run(`(() => { const r = arcadeRunNew([440, 494]); return [arcadeRunTake(r, 440, 0), arcadeRunTake(r, 300, 60), arcadeRunTake(r, 440, 120), arcadeRunTake(r, 440, 180)]; })()`),
  [false, false, false, true], 'one reading alone is not a note, two running are');
eq(run(`(() => { const r = arcadeRunNew([440, 440]); let hits = 0, now = 0; for (let k = 0; k < 4; k++) if (arcadeRunTake(r, 440, now += 60)) hits++; return hits; })()`), 1,
  'a held note does not pay for the same note twice inside 350 ms');
eq(run(`(() => { const r = arcadeRunNew([440, 440]); let hits = 0, now = 0; for (let k = 0; k < 12; k++) if (arcadeRunTake(r, 440, now += 60)) hits++; return hits; })()`), 2,
  'and does after it, so nobody is stuck on a doubled note');
eq(run(`[arcadeRunStars(12, 22), arcadeRunStars(20, 22), arcadeRunStars(60, 22)]`), [3, 2, 1], 'stars for time');

console.log('streaks');
eq(run(`arcadeStreak(['2026-12-03', '2026-12-04', '2026-12-05'], '2026-12-05')`), 3, 'three days ending today');
eq(run(`arcadeStreak(['2026-12-03', '2026-12-04'], '2026-12-05')`), 2, 'still alive before today is played');
eq(run(`arcadeStreak(['2026-12-02', '2026-12-03'], '2026-12-05')`), 0, 'a missed day ends it');
eq(run(`arcadeStreak(['2026-11-30', '2026-12-01'], '2026-12-01')`), 2, 'across a month');
eq(run(`arcadeDay(new Date(2026, 11, 5, 23, 30))`), '2026-12-05', 'the day is the student\'s own, late at night too');

console.log('goals and awards');
const awards = run(`(() => { const save = arcadeFreshSave(), day = '2026-12-05';
  const a = arcadeAward(save, { kind: 'run', scale: arcadeKeyOfDay(day).name, stars: 3, seconds: 11, mic: true }, day);
  const b = arcadeAward(save, { kind: 'blitz', score: 20 }, day);
  const c = arcadeAward(save, { kind: 'name', score: 9 }, day);
  const d = arcadeAward(save, { kind: 'blitz', score: 20 }, day);
  return { a: a.gains, b: b.gains, c: c.gains, d: d.gains, xp: save.xp, stars: arcadeTotalStars(save), days: save.days, unlocked: c.unlocked && c.unlocked.name }; })()`);
eq(awards.a, ['Scale Run +45', 'Goal +25'], 'the key of the day pays its goal');
eq(awards.c, ['Name It +9', 'Goal +25', 'All three +50'], 'the third goal pays the triple');
eq(awards.d, ['Valve Blitz +20'], 'a goal pays once a day');
eq(awards.days, ['2026-12-05'], 'one day, however many games');
eq(awards.unlocked, 'Ice', 'six stars unlock the first horn color');
eq(run(`arcadeTheme(Object.assign(arcadeFreshSave(), { theme: 'ultra' })).key`), 'gold', 'a color not yet earned is not worn');
eq(run(`new Set(arcadeMajors().map((s, i) => arcadeKeyOfDay(arcadeDayName(20000 + i)).name)).size`), 12, 'twelve days go round all twelve keys');

console.log('the preview stays a preview');
eq(run(`arcade.on`), false, 'off until a browser asks for it');
eq(/<div id="panel-play" class="panel"><\/div>/.test(html), true, 'the panel is empty in the markup, so nothing of it is read or translated');

console.log(`\n${checks - failures}/${checks} checks passed`);
process.exit(failures ? 1 : 0);
