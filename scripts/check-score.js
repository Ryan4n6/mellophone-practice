// scripts/check-score.js
//
// The web app's chart reader and player held to the iOS app's, line for line
// (#58). For every chart in scripts/score-golden/, the reader block and the
// part code are run out of index.html and print what the Swift dump prints:
// every event's pitch, length, onset, tie and place on the page, every line
// and bar, the tempos, the repeats, the order the bars play in, the whole
// part's timeline at 100 for a mellophone, and the loudness of the first two
// chunks rendered. Any difference is a failure, and the line it is on is
// shown.
//
//     node scripts/check-score.js
//
// The golden files are made from the shipping Swift sources by
// scripts/score-golden/make-golden.sh. Sam's charts, where they are on this
// machine (ios/MellophoneTests/Fixtures/local/, never committed), are checked
// the same way against goldens in that folder; elsewhere they are skipped,
// and it says so.
//
// A photo of a page (#98) is checked the same way, one step earlier: the
// photo in Fixtures/photo-*.png goes through the page's flattener, and every
// stage (the light, the staff spacing, each staff's curve, the flattened
// page, the ink level the vote kept) has to print what the Swift flattener
// printed, each picture as a sum over every pixel. Then the page is made into
// a PDF by the page's own writer and read like any other chart.
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const zlib = require('zlib');

const ROOT = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');
const reader = html.split('<script type="text/plain" id="chart-reader">')[1].split('</script>')[0];
const page = html.split('<script>')[1].split('</script>')[0].replace(/\ninit\(\);\n/, '\n');
const quiet = { log() {}, info() {}, warn() {}, error() {}, debug() {} };
const ctx = { console: quiet, localStorage: { getItem: () => null, setItem() {}, removeItem() {} } };
vm.createContext(ctx);
// The page script first, for NOTES and the instrument table, then the reader,
// the way the browser has them once loadChartReader has run.
vm.runInContext(page + '\n;globalThis.__page = { NOTES };', ctx);
vm.runInContext(reader, ctx);
const api = vm.runInContext('({ readScore, playOrderRuns, makeTimeline, timelineChunks, timelineSlotAt, timelineMeasureAt, timelineBeatAt, renderSequence, PDFDocument, readPageGeometry, photoEvenLight, photoLineAndSpace, photoFollowStaves, flattenPhoto, settlePhotoLevels, picturePdf, musicXmlScore })', ctx);

// Swift's %.4f rounds an exact half to the even digit and toFixed rounds it
// up. Both print the double's exact value otherwise, so they part only on a
// true tie, and a double is a tie at the fifth decimal only when it is an odd
// number of 32nds (10^5 holds five twos). A reading's x is a fraction of the
// page times its width and lands there: 479.53125. Times 32 is exact, where
// times 10000 is not and called neighbours of a half a half.
const f = v => {
  const n = v * 32;
  if (Number.isInteger(n) && Math.abs(n) % 2 === 1) {
    const down = Math.floor(n * 625 / 2);
    return ((down % 2 === 0 ? down : down + 1) / 1e4).toFixed(4);
  }
  return v.toFixed(4);
};
const sd = x => Number.isInteger(x) ? x.toFixed(1) : String(x);
function dump(bytes, name) {
  // What an engine read on a photo (#100) is a reading, not a PDF.
  const r = /\.json$/.test(name) ? { score: api.musicXmlScore(JSON.parse(Buffer.from(bytes).toString('utf8'))) } : api.readScore(bytes, name);
  if (r.error) return [`ERROR ${r.error}`];
  const s = r.score, out = [];
  for (const e of s.events) {
    const kind = e.isClap ? 'clap' : (e.note === null && e.outOfRangeName === null) ? 'rest' : (e.outOfRangeName !== null ? 'out' : 'note');
    const place = e.place ? `${e.place.system} ${f(e.place.x)} ${f(e.place.y)}` : '-';
    out.push(`E ${e.measure} v${e.voice} ${kind} ${e.writtenName || '-'} ${e.note ? e.note.name : '-'} on ${f(e.onsetBeats)} dur ${f(e.durationBeats)} tie ${e.tiedFromPrevious ? 1 : 0} at ${place}`);
  }
  s.systems.forEach((y, i) => out.push(`S ${i} page ${y.page} lines ${y.lineYs.map(f).join(',')} x ${f(y.x0)}..${f(y.x1)} hs ${f(y.halfSpace)} ink ${f(y.inkTop)} ${f(y.inkBottom)} bars ${y.bars.map(b => `${b.measure}:${f(b.x0)}-${f(b.x1)}`).join(' ')}`));
  out.push(`K key ${s.keySignature} clef ${s.clef} time ${s.timeSignature.beats}/${s.timeSignature.unit} voices ${s.voiceCount}`);
  out.push(`U units ${[...s.beatUnits.keys()].sort((a, b) => a - b).map(k => `${k}:${s.beatUnits.get(k)}`).join(' ')}`);
  out.push(`X suspect ${[...s.suspectMeasures].sort((a, b) => a - b).join(',')}`);
  out.push(`Y unreadable ${s.unreadableSymbols.map(c => c.toString(16).toUpperCase().padStart(4, '0')).join(',')}`);
  out.push(`T tempos ${s.tempos.map(t => `${t.printed}@${t.measure}/${f(t.onsetBeats)}x${sd(t.noteQuarters)}`).join(' ')}`);
  const arr = set => `[${[...set].sort((a, b) => a - b).join(', ')}]`;
  out.push(`R starts ${arr(s.repeats.starts)} ends ${arr(s.repeats.ends)} endings [${[...s.repeats.endings.keys()].sort((a, b) => a - b).map(k => `"${k}:[${s.repeats.endings.get(k).join(', ')}]"`).join(', ')}]`);
  const rep = s.repeats, opt = v => v === null || v === undefined ? '-' : v;
  out.push(`J segno ${opt(rep.segno)} coda ${opt(rep.coda)} tocoda ${opt(rep.toCoda)} fine ${opt(rep.fine)} jumps ${[...rep.jumps.keys()].sort((a, b) => a - b).map(k => `${k}:${rep.jumps.get(k).back === 'daCapo' ? 'DC' : 'DS'}-${rep.jumps.get(k).until}`).join(',')}`);
  out.push(`O order ${api.playOrderRuns(s.playOrder)}`);
  const t = api.makeTimeline(s, 0, s.playOrder, 100, 'mellophone');
  out.push(`L duration ${f(t.duration)} spp ${f(t.secondsPerPulse)} countin ${t.countInBeats} pulse ${t.pulse.name}`);
  for (const e of t.entries) out.push(`N ${e.slot} ${e.event.measure} ${f(e.start)} ${f(e.duration)} ${e.frequency === null ? '-' : f(e.frequency)} ${e.articulation.tonguedIn ? 1 : 0}${e.articulation.carriesOn ? 1 : 0} ${f(e.articulation.settleCents)}`);
  for (const m of t.measures) out.push(`M ${m.number} ${f(m.start)}`);
  for (let k = 0; ; k++) {
    // Swift's stride over doubles multiplies, start + k * step, never sums.
    const x = k * 0.37;
    if (!(x < t.duration)) break;
    const sl = api.timelineSlotAt(t, x), me = api.timelineMeasureAt(t, x), be = api.timelineBeatAt(t, x);
    out.push(`A ${f(x)} ${sl === null ? '-' : sl} ${me === null ? '-' : me} ${be === null ? '-' : be}`);
  }
  api.timelineChunks(t, 48000).forEach((c, i) => {
    out.push(`C ${c.startFrame} ${c.frames} ${c.events.length}`);
    for (const e of c.events) out.push(`  e ${f(e.frequency)} ${f(e.onset)} ${f(e.duration)} ${e.isClap ? 1 : 0} ${f(e.isClap ? 0 : e.brightnessFloor)}`);
    if (i < 2) {
      const samples = api.renderSequence(c.events, 0.5, 48000, c.frames);
      let sum = 0, peak = 0;
      for (const v of samples) { sum += v * v; peak = Math.max(peak, Math.abs(v)); }
      out.push(`  r ${Math.sqrt(sum / Math.max(samples.length, 1)).toFixed(9)} ${peak.toFixed(9)}`);
    }
  });
  return out;
}

// An 8 bit gray PNG, not interlaced, to its pixels: the one kind the photo
// fixtures are. The file's own values, with no colour management between.
function grayPng(bytes) {
  if (bytes.readUInt32BE(0) !== 0x89504e47) throw new Error('not a PNG');
  let at = 8, width = 0, height = 0;
  const data = [];
  while (at < bytes.length) {
    const length = bytes.readUInt32BE(at), type = bytes.toString('latin1', at + 4, at + 8);
    const body = bytes.subarray(at + 8, at + 8 + length);
    if (type === 'IHDR') {
      width = body.readUInt32BE(0); height = body.readUInt32BE(4);
      if (body[8] !== 8 || body[9] !== 0 || body[12] !== 0) throw new Error(`a photo fixture must be 8 bit gray, not interlaced (depth ${body[8]}, colour type ${body[9]}, interlace ${body[12]})`);
    } else if (type === 'IDAT') data.push(body);
    at += 12 + length;
  }
  const raw = zlib.inflateSync(Buffer.concat(data));
  const pixels = new Uint8Array(width * height);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (width + 1)], row = y * (width + 1) + 1, out = y * width;
    for (let x = 0; x < width; x++) {
      const a = x ? pixels[out + x - 1] : 0, b = y ? pixels[out - width + x] : 0, c = x && y ? pixels[out - width + x - 1] : 0;
      let predicted = 0;
      if (filter === 1) predicted = a;
      else if (filter === 2) predicted = b;
      else if (filter === 3) predicted = (a + b) >> 1;
      else if (filter === 4) { const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c); predicted = pa <= pb && pa <= pc ? a : pb <= pc ? b : c; }
      pixels[out + x] = (raw[row + x] + predicted) & 255;
    }
  }
  return { width, height, pixels };
}

// What dump.swift prints for a photo: the flattener's stages, then the chart.
function photoDump(bytes, name) {
  const sum = pixels => { let h = 2166136261; for (let i = 0; i < pixels.length; i++) h = Math.imul(h ^ pixels[i], 16777619) >>> 0; return h.toString(16).padStart(8, '0'); };
  const g = v => v.toFixed(6);
  const gray = grayPng(bytes);
  const out = [`P photo ${gray.width} ${gray.height} ${sum(gray.pixels)}`];
  const lit = api.photoEvenLight(gray);
  out.push(`P light even ${lit.even ? 1 : 0} black ${lit.black} white ${lit.white} ${sum(lit.image.pixels)} ${sum(lit.soft.pixels)}`);
  const unit = api.photoLineAndSpace(lit.image);
  if (unit) {
    out.push(`P unit line ${unit.line} space ${unit.space}`);
    for (const staff of api.photoFollowStaves(lit.image, unit.line, unit.space)) {
      out.push(`P staff curve ${staff.curve.map(g).join(',')} spacing ${staff.spacing.map(g).join(',')} x ${g(staff.xa)}..${g(staff.xb)} ends ${g(staff.left)}..${g(staff.right)} bend ${g(staff.bend)} miss ${staff.miss.length} ${g(staff.miss.reduce((a, b) => a + b, 0))}`);
    }
  } else out.push('P unit none');
  const flat = api.flattenPhoto(gray, null);
  out.push(`P flat ${flat.image.width} ${flat.image.height} space ${flat.space === null ? '-' : f(flat.space)} staves ${flat.staves} changed ${flat.changed ? 1 : 0} ${sum(flat.image.pixels)}`);
  const settled = api.settlePhotoLevels(flat);
  out.push(`P cut ${settled.cut} ${sum(settled.page.image.pixels)}`);
  // The browser compresses a page before the writer is called; so does this.
  const page = { image: settled.page.image, space: settled.page.space, deflated: new Uint8Array(zlib.deflateSync(Buffer.from(settled.page.image.pixels))) };
  return out.concat(dump(api.picturePdf([page]), name));
}

// The loudness lines compare within a hair: the two renderers agree to 1e-12
// on every sample, which can still tip the ninth decimal of a sum.
function same(a, b) {
  if (a === b) return true;
  const ma = /^ {2}r (\S+) (\S+)$/.exec(a), mb = /^ {2}r (\S+) (\S+)$/.exec(b);
  return !!(ma && mb && Math.abs(ma[1] - mb[1]) < 1e-7 && Math.abs(ma[2] - mb[2]) < 1e-7);
}

let failures = 0, charts = 0;
function check(pdf, golden) {
  charts++;
  const started = Date.now();
  const want = fs.readFileSync(golden, 'utf8').trimEnd().split('\n');
  const got = /\.png$/.test(pdf) ? photoDump(fs.readFileSync(pdf), path.basename(pdf)) : dump(new Uint8Array(fs.readFileSync(pdf)), path.basename(pdf));
  const seconds = ((Date.now() - started) / 1000).toFixed(1);
  const n = Math.max(want.length, got.length);
  let bad = 0, first = -1;
  for (let i = 0; i < n; i++) if (!same(want[i], got[i])) { bad++; if (first < 0) first = i; }
  const events = want.filter(l => l.startsWith('E ')).length;
  if (!bad) { console.log(`  same   ${path.basename(pdf)}: ${events} events, ${want.length} lines, ${seconds} s`); return; }
  failures++;
  console.log(`  FAIL   ${path.basename(pdf)}: ${bad} of ${n} lines differ, first at line ${first + 1}`);
  console.log(`    swift: ${want[first]}`);
  console.log(`    web:   ${got[first]}`);
}

const GOLDEN = path.join(__dirname, 'score-golden');
const FIX = path.join(ROOT, 'ios', 'MellophoneTests', 'Fixtures');
const sources = new Map(fs.readdirSync(FIX).filter(n => n.endsWith('.pdf')).map(n => [n.replace(/\.pdf$/, '').replace(/ /g, '_'), path.join(FIX, n)]));
sources.set('Sample_Chart_-_Band_Room_March', path.join(ROOT, 'ios', 'Mellophone', 'Resources', 'Sample Chart - Band Room March.pdf'));
// Photos of a page (#98), each a PNG so every decoder gives the same pixels.
for (const n of fs.readdirSync(FIX).filter(n => /^photo-.*\.png$/.test(n))) sources.set(n.replace(/\.png$/, ''), path.join(FIX, n));

// What homr read on a photo of our own chart (#100), and a page of traps.
for (const n of fs.readdirSync(FIX).filter(n => /^reading-.*\.json$/.test(n))) sources.set(n.replace(/\.json$/, ''), path.join(FIX, n));

console.log('our charts');
for (const g of fs.readdirSync(GOLDEN).filter(n => n.endsWith('.txt')).sort()) {
  const pdf = sources.get(g.replace(/\.txt$/, ''));
  if (!pdf) { failures++; console.log(`  FAIL   ${g}: no PDF for this golden file`); continue; }
  check(pdf, path.join(GOLDEN, g));
}
for (const name of sources.keys()) if (!fs.existsSync(path.join(GOLDEN, name + '.txt'))) { failures++; console.log(`  FAIL   ${name}: a chart with no golden file, run scripts/score-golden/make-golden.sh`); }

console.log("Sam's charts, local only");
const LOCAL = path.join(FIX, 'local');
const localGolden = path.join(LOCAL, 'golden');
if (fs.existsSync(localGolden)) {
  for (const g of fs.readdirSync(localGolden).filter(n => n.endsWith('.txt')).sort()) {
    const pdf = fs.readdirSync(LOCAL).find(n => n.replace(/\.pdf$/, '').replace(/ /g, '_') + '.txt' === g);
    if (pdf) check(path.join(LOCAL, pdf), path.join(localGolden, g));
  }
} else console.log('  SKIPPED: no ios/MellophoneTests/Fixtures/local/golden on this machine');

// A part opened on a horn that does not read its clef (#73): BassClefChartTests
// on iOS, the same answers. A tuba part on a mellophone used to play a fifth
// under the page (Bb1 as Eb1); it plays as printed, with no valves and one
// line saying which horns read it.
console.log('a part in the other clef (#73)');
let clefChecks = 0, clefFailures = 0;
function clefOk(cond, what, detail) {
  clefChecks++;
  if (!cond) { clefFailures++; console.log(`  FAIL   ${what}${detail !== undefined ? `: ${detail}` : ''}`); }
}
{
  const read = n => api.readScore(new Uint8Array(fs.readFileSync(path.join(FIX, n))), n).score;
  const fns = vm.runInContext('({ partReadsClef: typeof partReadsClef === "function" ? partReadsClef : null, partSoundingHorn: typeof partSoundingHorn === "function" ? partSoundingHorn : null, partClefNote: typeof partClefNote === "function" ? partClefNote : null, timelineRendered })', ctx);
  const bass = read('bass-clef.pdf'), treble = read('repeats.pdf');
  clefOk(bass && bass.clef === 'bass' && treble.clef === 'treble', 'the score knows its clef', `${bass && bass.clef} ${treble && treble.clef}`);
  clefOk(!!(fns.partReadsClef && fns.partSoundingHorn && fns.partClefNote), 'partReadsClef, partSoundingHorn and partClefNote exist');
  if (fns.partReadsClef && fns.partSoundingHorn && fns.partClefNote && bass) {
    for (const horn of ['mellophone', 'frenchHorn', 'trumpet', 'euphonium', 'tuba', 'euphoniumBass']) {
      const t = api.makeTimeline(bass, 0, bass.playOrder, 96, fns.partSoundingHorn(bass, horn));
      const bb1 = t.entries.find(e => e.event.writtenName === 'Bb1').frequency;
      clefOk(Math.abs(fns.timelineRendered(t, bb1) - bb1) < 0.001, `${horn} plays a tuba's Bb1 as printed`, fns.timelineRendered(t, bb1));
    }
    const t = api.makeTimeline(treble, 0, treble.playOrder, 96, fns.partSoundingHorn(treble, 'mellophone'));
    const w = t.entries.find(e => e.frequency !== null).frequency;
    clefOk(Math.abs(fns.timelineRendered(t, w) - w * Math.pow(2, -7 / 12)) < 0.001, 'a treble part on a mellophone is still a fifth under the page');
    clefOk(fns.partReadsClef(bass, 'tuba') && fns.partReadsClef(bass, 'euphoniumBass') && !fns.partReadsClef(bass, 'mellophone') && !fns.partReadsClef(bass, 'euphonium'), 'the bass horns read a bass part, the treble ones do not');
    clefOk(fns.partClefNote(bass, 'tuba') === null && fns.partClefNote(treble, 'mellophone') === null, 'no line when the horn reads the part');
    clefOk(fns.partClefNote(bass, 'mellophone') === 'This part is in bass clef, for the tuba or Euphonium B.C. It plays as printed, with no valves shown. Change the instrument at the top of this screen to see them.', 'the line for a bass part', fns.partClefNote(bass, 'mellophone'));
    clefOk(fns.partClefNote(treble, 'tuba') === 'This part is in treble clef, for the mellophone, horn, trumpet or Euphonium T.C. It plays as printed, with no valves shown. Change the instrument at the top of this screen to see them.', 'the line for a treble part', fns.partClefNote(treble, 'tuba'));
  }
  console.log(`  ${clefChecks - clefFailures}/${clefChecks} checks passed`);
}

console.log(`\n${charts - failures}/${charts} charts read and play exactly as the iOS app reads and plays them`);
process.exit(failures || clefFailures ? 1 : 0);
