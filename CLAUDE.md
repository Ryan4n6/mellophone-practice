# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A practice tool for the mellophone, the French horn, the trumpet, the euphonium (treble or bass clef) and the tuba: harmonic series, scales, note recognition drill, metronome, practice timer, practice log, fingering chart.

There are now **two products in this repo**, and they are built to different rules:

Both products are called **Honk It Up!** (#12). The Xcode target and this repo are still named for the mellophone, which is history, not the product name.

- **The web app**, `index.html`, is the whole tool in one file (markup, styles, script, in that order). It stays live and is the fallback for anyone on Android or a Chromebook, and since #56 to #58 it has the iOS app's tuner, its metronome timing and its charts, and since #68 its languages. Everything under "Hard constraint" and "Architecture" below is about this file.
- **The iOS app**, `ios/`, is a native SwiftUI app that treats `index.html` as its functional specification. It is not a web view wrapper, and the reasons are in issue #2 and `ios/README.md`. Read `ios/README.md` before touching anything in `ios/`.

The data tables in `index.html` (`NOTES`, `SCALES`) are the source of truth for **both** products. Every `SCALES` entry carries a required `desc`, a plain-English line saying what the exercise is and why you would play it: the names are the words a band director says out loud and mean nothing to a fifteen year old who has not heard them yet, so the name stays and the description explains it (#15). Every note in a scale renders with its fingering for the selected instrument, because a fingering app that shows a student a bare list of letters is not doing its job. An exercise played on ONE valve combination carries `hold` and shows that instead: E5 is open on a mellophone AND is the sixth partial of the 1+2 series, so a 1+2 lip slur showing the chart answer tells a student to lift their fingers mid-slur (#16). The chart fingering and "can I play this note with these valves down" are different questions.

**The twelve major keys are a band book's scale pages (#92):** written F, C, G, D, A, E, B, F#, Db, Ab, Eb, Bb, each stored as the whole printed line (the scale up and down, then the arpeggio 1 3 5 8 5 3 1), then two chromatic octaves and four chromatic exercises. A line a horn book starts on low F is stored an octave up, because a mellophone's lowest note is F#3. Store only names that have a `NOTES` row AND survive the move to a bass horn's page: never Db or Gb (a tuba's copy lands on Cb or Fb, which have no row), and a sharp key's G#, D#, A# as the flats the table has. What the student reads is `scaleNoteNames`, which spells a key's chips in the key for the horn's own page (G# in A major, E# in F# major); it is display only, so the fingering and the sound are the stored row's. The chosen scale's card sits above the list and a tap scrolls to it. The iOS app has the same twenty-three since #93: `Scale.shownNames(on:)` is the spelling's twin, pinned to the book's key signatures in `ScaleSpellingTests`, the list is in three parts (`ScaleGroup`, sorted by what a scale is), and its detail opens under the row.

**A note is drawn the way the page spells it (#90):** `NOTES` has no G#, D# or A# rows, so anything that draws a written name on a staff goes through `spelledNote` / `Note.spelled`, which works the staff place out from the letter, and never `NOTES.find` / `Note.named`. Do not add the rows: every black key would be in the drill and the pickers twice. `semitoneValue` is arithmetic on the letter for the same reason; as a list of known spellings it left a chart's E#, B#, Cb and Fb with no fingering.

**Scales loop on both products (#110)**, off until asked for, `mello-scale-loop`. On iOS a tap on a scale's note sounds it and a hold opens the note check on it, except in a lip slur, whose valves are not the chart's.

**The audio is tested by ear, arithmetically** (`MellophoneTests/ScalePitchTests.swift`). Every other audio test checks the sound is present and well behaved; none would notice the app playing A440 for every note of every scale. This one measures the fundamental of each rendered note with a YIN detector and names it back, to 15 cents. Two rules it was built under: the detector is calibrated against synthetic tones of known pitch BEFORE it is allowed to judge the app (plain autocorrelation locks onto subharmonics and reported octave-down errors that looked exactly like the app playing wrong notes), and a negative control proves a deliberately swapped note is actually caught. A correction goes into `index.html` first, then gets carried into the Swift model with `python3 ios/scripts/sync-note-data.py`.

**The fingering chart is derived, not remembered, in both products.** Open notes are written C4, G4, C5, E5, G5, C6; everything else is the nearest partial above it lowered by valves (2 = 1 semitone, 1 = 2, 1+2 = 3, 2+3 = 4, 1+3 = 5, 1+2+3 = 6). Three valves reach six, which is why the lowest note is F#3 and not F3. The generator refuses to run if the table disagrees, `FingeringChartTests` asserts the same about the shipped data, and the web app's `verifyFingerings()` re-checks it in the browser on every load and logs `[FINGERING]`. Seven rows were wrong once (#9) and the drill prints fingerings as corrective feedback, so a wrong value teaches the wrong thing.

**Fingerings are per-instrument and derived, never stored per instrument** (`Model/Instrument.swift`, and its twin `INSTRUMENTS` / `fingeringFor` / `scaleDisplayName` in `index.html` since #11). Mellophone and trumpet share a chart; French horn does not, because its F side sits an octave lower in the harmonic series, so written E4 is open on horn and `1+2` on the other two. Scale names store the WRITTEN key as fact and compute the concert half, since written F is concert Bb on an F instrument and concert Eb on a trumpet. `InstrumentTests` pins all of it against two published charts, verified note by note on 2026-08-20 and agreeing on all 31 notes in range: Brian Kay's *Intermediate Trumpet Method* chart (brassstages.com/acrobat/trumpetchart.PDF), which is laid out by overtone series and shows E5 in both the open and the 1-2 column, and the Mouthpiece Express *Single F French Horn Basic Fingering Chart* (starcitymusic.com). **Render the PDFs and read them; do not trust a search summary.** The first summary returned for the horn chart said written E4 is fingered 2 and D5 is 1+2, and the actual chart gives both as open, which is what this app says. **The euphonium is the treble clef one** (#25): the trumpet's chart, sounding a major ninth (14 semitones) under the page, pinned against the Mouthpiece Express euphonium chart, which is printed in bass clef at concert pitch and agrees on all 31 notes read a ninth up. **The tuba and the bass clef euphonium read bass clef at concert pitch** (#72): `transposition` 0, a bass staff, and charts of their own. The tuba (and sousaphone, fingered the same) is pinned against the Mouthpiece Express *4 Valve & 3 Valve BBb Tuba, Euphonium & Sousaphone* chart (cdn.shopify.com/s/files/1/0968/0109/5812/files/fingerings_tuba.pdf), all 53 spellings E1 to F4: open notes Bb1 F2 Bb2 D3 F3 Bb3 D4 F4, the 9th partial (C4) left out because the chart gives C4 as 1. The bass clef euphonium reads the euphonium chart as printed. The chart's four valve fingerings (E1 and B1 2+4, F1 and C2 4) are in the tuba's caveat, not its chart, until someone says how many valves Ben's horn has. Bass clef charts are read since #73, on vector and picture pages, and a part opened on a horn that does not read its clef plays as printed with no valves. All of it is pinned in `TubaTests` and `scripts/check-instruments.js`. It pins the Same Fingering card's grouping too (`Note.sameFingering(on:)`, in `Instrument.swift` next to the derivation, called by the Trainer rather than reimplemented there; #13). The two implementations are the same derivation on purpose: change one and change the other.

**Range:** F#3 to C6 is the treble horns' span and what is expected of a drum corps lead player. The practice range defaults to C4 to G5, which is where a high school player lives. The tuba's span is E1 to F4 and its working range Bb1 to F3, the bass clef euphonium's E2 to Bb4 and Bb2 to F4: the mellophone's range moved to the same place in each horn's series (#72). Every span is `Instrument.span` / `INSTRUMENTS[k].span`, and a saved range a newly chosen horn does not play resets to its working range (`[RANGE]`).

**Play is a preview behind `?play` (#95):** games, goals and a streak on top of the tools (Scale Run by microphone, Valve Blitz, Name It; stars, a level, three goals a day, a key of the day, horn colours that unlock). It exists only in a browser that opened the page with `?play` (kept in `mello-arcade`; `?play=off` forgets it), and `arcadeInit` does nothing otherwise, so the page a visitor gets is unchanged. Everything is the `arcade*` functions and `.pg-*` styles; progress is `mello-arcade-save`. Rules: it decides nothing about music (notes, fingerings and sounding pitch come from `NOTES`, `SCALES`, `fingeringFor`, `soundingFrequency`); the microphone is the tuner's `listenStart`, on only while a Scale Run is being played, and every way out of a game goes through `arcadeLeave` or `arcadeFinish`, which switch it off; a screen is a number, a big button and at most one short line. Its words are English and are NOT in `STRINGS` on purpose (the panel is built by script so `check-language.js` never reads them): translate them when it stops being a preview, and that is also when the tabs get folded for everyone. The iOS app has Valve Blitz and Name It since #117, translated in its catalog. Headless Chrome's fake microphone is silent on this Mac; to test a Scale Run by ear, hand the page a recording as its stream (a `MediaStreamDestination` returned from a replaced `getUserMedia`).

## Commands

The web app has no build, no bundler and no package manager. It has one check script, which is developer tooling and never ships.

- Run it: `open index.html` (or drag it into a browser).
- Check the fingering derivation: `node scripts/check-instruments.js`. Same published trumpet, Single F Horn, euphonium and tuba charts `InstrumentTests` and `TubaTests` use on the iOS side, plus the stored `NOTES` table and each horn's slice of it. Run it after touching `NOTES`, `SCALES`, `INSTRUMENTS` or `fingeringFor`.
- Check the metronome: `node scripts/check-metronome.js` (#56). Runs the scheduler out of `index.html` against an audio clock it controls and a timer that wakes late, and asserts every click lands on `anchor + i * period`.
- Check the tuner and note check: `node scripts/check-pitch.js` (#57). The iOS `NoteCheckTests` ported: the detector calibrated against tones made in the script, the verdicts and words, `HeldPitch` against the real macOS alert sounds (via `afconvert`, skipped loudly elsewhere), and the scope. About ten seconds.
- Check the chart reader and player: `node scripts/check-score.js` (#58). Runs the reader block and the part code out of `index.html` on every chart in `scripts/score-golden/` and expects, line for line, what the iOS reader and timeline print for it: every event, line, bar, tempo, repeat, the play order, the whole part's timeline and the loudness of its first rendered chunks. Sam's charts are checked too where they are on the machine, against goldens kept beside them in `Fixtures/local/golden/`. A photo (`Fixtures/photo-*.png`, #98) is checked one step earlier: every stage of the flattener has to print what the Swift flattener printed, each picture as a sum over every pixel. About 30 seconds.
- Check a photo of the page in a real browser: `node scripts/check-photo.js` (#98, #100). The photo in `ios/MellophoneTests/Fixtures/` picked through the page's own file field in headless Chrome: named, read by homr in its worker, kept in IndexedDB as a JPEG page with the reading beside it, opened, and expected to read bar for bar as the sample chart it is a photo of, every note placed on its own line. Also the chart opening again with no reader, two pictures as two pages, a name already taken, Cancel, a file that is not a picture, and a PDF through the same picker. With the models in `omr-models/` (`bash scripts/fetch-omr-models.sh`, 212 MB, not in git) the real reader runs and it takes about four minutes; without them it says so and runs on the reader's recorded answer in fifteen seconds. `RECORDED=1` forces the recorded answer. `--live` after a deploy is the one check of the whole chain: the deployed page reads the photo with its own reader and the models from the release through the Worker. Run it after touching the charts card, `chartPicked`, the picture code, `musicXmlScore` or `omr/`.
- Remake the golden files: `bash scripts/score-golden/make-golden.sh`, which builds `scripts/score-golden/dump.swift` against the app's own Swift sources. Run it after changing the Swift reader or timeline and commit the goldens that move with that change; the web port then has to be made to match.
- Check the languages: `node scripts/check-language.js` (#68). The note naming rule, the drill's Do Re Mi answers, every key the page asks for in both languages with its arguments, and every key shared with the iOS catalog holding the catalog's translation. Run it after adding any text to the page.
- Check the horn drawings: `node scripts/check-glyphs.js` (#79). The website's `HORN_DRAWINGS` against `ios/Mellophone/Views/BrassGlyph.swift` and `Instrument.glyph`, read as text, number for number. Run it after touching a drawing on either side.
- Check what search engines and link previews see: `node scripts/check-seo.js` (#83). The title, description, canonical, Open Graph and Twitter tags, the JSON-LD (the free web app and the free iOS app), `og-image.png` at 1200 x 630, `sitemap.xml`, and that the head still makes the page load nothing. `69b727d14809608d988288d897af67eb.txt` is the IndexNow key that lets Bing be told about a change; it is public by design.
- Check the drill, tap tempo, timer and log: `node scripts/check-practice.js` (#113 to #116). The tap tempo and timer arithmetic on the same numbers `PracticePolishTests` uses, then the page in headless Chrome: one answer a question, time counted while the page was gone, Clear Log asks first, and the fingering chart beside the tab from 1000 wide. Fifteen seconds.
- Check the Play preview's arithmetic: `node scripts/check-play.js` (#95). What counts as a note in a Scale Run on every key and horn (and that the page's written pitch counts for nothing on a mellophone), streaks, and that a goal pays once.
- Those that say nothing about Chrome load the page's `<script>` with no DOM, so nothing at the top level of the script may touch `document` or `window`; listeners go in `init()`.
- Check that it opens with no signal: `node scripts/check-offline.js` (#78). The one check that cannot run in node: it drives a real headless Chrome over the DevTools protocol against a local copy of the site, switches the server off, and expects the Trainer; then puts a new page on the server and expects the old one at once and the new one on the open after. About fifteen seconds. Run it after touching `sw.js`, the manifest or the page's `<head>`.
- Check every screen fits a phone: `node scripts/check-layout.js` (#81). Each tab and the tuner at 320 and 375, in all three languages, on a treble and a bass horn, in headless Chrome, then as an iPhone for the app's card (#101); fails on a page wider than the phone. One element too wide makes a phone zoom the whole page out. A `<select>` is as wide as its longest option and a flex item will not shrink below its content without `min-width: 0`, so run it after adding a picker, a row of buttons or a translation. Both browser checks share `scripts/lib/chrome.js`.
- Check the new address: `node scripts/check-edge.js` (#1), then `--live` after a deploy. The page is served at https://honkitup.themassfellers.com by `edge/worker.js` (and still at its first name, https://mellophone.themassfellers.com, which must never redirect either, #86), a Cloudflare Worker that passes every request through to the github.io copy, adds `no-transform` (without it Cloudflare's Bot Fight Mode injects a script that makes the page load something) and counts each request in Workers Analytics Engine (`honk_it_up_hits`: kind, path, country, language, crawler or not, which name; no IP, no user agent). The local run is the Worker's own code against the real GitHub Pages. Deploy it from `edge/` with `env -u CLOUDFLARE_API_TOKEN npx wrangler deploy`; it only changes when `edge/` does.
- Deploy: push to `main`. GitHub Pages serves the repo root at https://ryan4n6.github.io/mellophone-practice/, and the new address serves the same files through the Worker. **Never set a custom domain on Pages**: github.io would then 301 every old address, and the offline worker on an installed phone turned a 301 into `net::ERR_FAILED` on every open after the first (#1, now step 5 of `check-offline.js`), while the browser keeps each student's log and charts per address. The canonical, Open Graph and sitemap name the new address; `privacy.html` says what is counted.
- The band room poster: `python3 scripts/make-poster.py` (#101) writes `poster.pdf`, US Letter, served at https://honkitup.themassfellers.com/poster.pdf. One picture: a line of the sample chart, enlarged as vectors, with a phone over it playing the same bars; it uses no screenshots, so a changed screen does not date it. Look at it in gray too (schools print that way) and read its QR code back before printing.
- How many people open it: query `honk_it_up_hits` with the Analytics Engine SQL API (`$CLOUDFLARE_API_TOKEN` works), e.g. `SELECT blob1 AS kind, blob3 AS country, count() FROM honk_it_up_hits WHERE blob5 = 'person' AND timestamp > NOW() - INTERVAL '7' DAY GROUP BY kind, country`. `open` is a navigation, `refresh` is the offline worker revalidating a copy already on screen (also an open), `page-other` is previews and scanners. `blob6` is `honkitup` or `mellophone`, which name was used (from #86; earlier rows have none). `blob7` is `poster` when the band room poster's QR code was scanned (`?from=poster`, #101), else empty; a new source is a name added to `SOURCES` in `edge/worker.js`. The iOS side is App Store Connect Analytics.

## Hard constraint: nothing loads over the network

**One exception, since #100, and it is the only one:** a photo of a page is read by homr, which is 40 MB of someone else's program (`omr/`) and 100 to 160 MB of models. Neither is in `index.html` and neither is fetched until a student adds a photo; the page says so before the first one. Everything else below stands: the page itself still loads nothing, and every other feature works with no signal. Do not use this as a precedent for a second fetch.

No CDN scripts, no external stylesheets, no web fonts, no remote images, no fetch. The point of the app is that it works in a band room or on a bus with no signal, so every asset must be inline. The treble clef is inline SVG path data, drawn twice because each staff carries its own copy of the block (#14); the accidentals are still Unicode glyphs in a generic `serif`, and the UI font is the system stack. The clef artwork and its placement are shared with the iOS app: `ios/scripts/treble-clef.svg` is the source, `ios/scripts/make-treble-clef.py` regenerates the Swift, and the `<g transform>` in `index.html` carries the same scale and translate. A G clef is only a G clef if its spiral sits on the G4 line, y=120 in both products, so those numbers are measured rather than nudged. Do not introduce a dependency that requires a build step or a request, and do not split the file. The only files beside it that the page uses are `sw.js`, `manifest.webmanifest` and three icons (#78), plus what crawlers read (`og-image.png`, `sitemap.xml`, `robots.txt`, the IndexNow key; #83, #1): until then the live site gave `ERR_INTERNET_DISCONNECTED` with no signal, because nothing kept a copy of the page. The worker holds no app code, serves from its cache at once and refreshes in the background (a push shows on the second open), and the page runs the same without it. Bump its `CACHE` name only when its file list changes. The chart reader (#58) obeys the same rule: it is the text of a `<script type="text/plain" id="chart-reader">` block, run once by `loadChartReader` and handed to a Web Worker as a Blob, so one copy serves both and nothing is fetched. The sample chart rides along as base64 (`SAMPLE_CHART_PDF`).

## Architecture

### `NOTES` is the source of truth

The rows run from E1 to C6 since #72: E1 to F3 are for the bass clef horns and store `finger: ""`, because the column is the mellophone's chart and the mellophone cannot play them (the generator and `verifyFingerings` both check that). Every list a student picks from is the selected horn's slice, `instrumentNotes` / `instrumentSelectable` on the web and `Instrument.notes` / `selectable` on iOS, never the whole table. Exercises move to a bass horn's page with `scaleNotesFor` / `Scale.notes(on:)`, so a tuba's lip slur is Bb1 F2 Bb2.

One array of `{ name, freq, staffPos, finger, accidental }` at the top of the script drives everything downstream: the fingering chart, the range dropdowns, the drill pool, the harmonic-series card, and scale playback (scales store note *names* and look them up in `NOTES`). Adding or correcting a note means editing that one row.

- `freq` is the literal frequency of the named pitch. No F-transposition is applied to audio. The mellophone's transposition shows up only in the `SCALES` labels, which name both ("Concert Bb (Written F)").
- `finger` is the stored mellophone chart and the thing `verifyFingerings()` checks the derivation against. Nothing renders it directly any more: the trainer label, the chart rows, the drill's corrective feedback and the "Same Fingering (Harmonic Series)" card all call `fingeringFor(name)` for the selected instrument, and that card groups by the derived value because a horn's longer open series separates notes a mellophone cannot. The strings are still equality keys and still light the valve diagram via `finger.includes('1'|'2'|'3')`, so they must be written consistently: `"1+2"`, never `"2+1"`.
- `NATURAL_NOTES` is `NOTES` minus flats that have a sharp enharmonic at the same frequency. Use it for anything the user picks from (range selects, fingering chart); use full `NOTES` for lookups, drills, and enharmonic matching.

### `staffPos` is a staff coordinate, not an SVG y

`staffPos` counts diatonic steps down from the top of the drawing area in units of 10 (C6 = 0, F3 = 180), and `drawNoteOnStaff` converts it with `y = staffPos * 0.5 + 30`. Enharmonic pairs deliberately get *different* `staffPos` values (F#3 sits on the F line, Gb3 on the G line), which is why the table has separate rows for them. Stem direction flips at `y < 100`, and the four ledger lines are pre-drawn in the SVG and toggled by `visibility`.

### Three staves, one draw function

The trainer and the drill each have a full copy of the staff SVG with the same element ids, distinguished by a prefix: `''` for the trainer, `'d-'` for the drill. The check screen's is `'c-'`, and is CLONED from the trainer's at load (`buildCheckStaff`) rather than pasted a third time. `drawNoteOnStaff(svgId, note, prefix)` takes that prefix. Another staff is another clone with a new prefix.

Each staff draws treble or bass clef for the selected horn (#72). The bass staff keeps the same five lines and draws every note 12 steps (120 units) higher, `staffPos - 100` where treble is `staffPos + 20`, with the viewBox opened to `0 -60 420 310` for four ledger lines each side. The F clef is Bravura's (SIL OFL), `ios/scripts/bass-clef.svg`, placed by `ios/scripts/make-bass-clef.py` with its dots either side of the F3 line (y = 80); the `<g transform>` in both staffs carries the same numbers. `StaffGeometry.layout(_:)` is the iOS twin.

### Panels and global handlers

Five tab panels (`#panel-trainer|scales|drill|metro|timer`) toggled by a single `.active` class; the fingering chart card sits below all of them and is always visible. Every handler is a global function invoked from an inline `onclick` in the markup. Two of them, `showPanel` and `setTimeSig`, read the implicit global `event` to find the button that was clicked, so converting the file to a module or to `addEventListener` will silently break tab and time-signature highlighting.

### Audio

One lazily created `AudioContext` shared by everything (`getAudioCtx`), created on first user gesture so autoplay policy is satisfied. `playTone` builds a fresh sawtooth oscillator into a lowpass filter into a gain node per note, with a filter sweep and an ADSR for a brass-ish attack; volume comes straight off the `#volume` slider. The metronome is a separate sine blip (1200 Hz on beat 1, 800 Hz otherwise) booked on the WebAudio clock from a fixed anchor, `metroBeatTime = anchor + offset * 60 / tempo`, the arithmetic of iOS `BeatSchedule` (#56). A 25 ms timer only BOOKS clicks inside a 120 ms lookahead; it used to play each click at "now" from `setInterval`, so every late timer was heard. A tempo or meter change re-anchors one new period after the last booked click and carries the place in the bar. The beat dots read the audio clock. Run `scripts/check-metronome.js` after touching it.

The tuner (#57) is the iOS note check ported: `yinFundamental`, `pitchFrame`, `HeldPitch`, `checkVerdict` and `checkWords` are the same arithmetic as `Pitch.swift`, `PitchAnalysis.swift` and `NoteCheck.swift`, with the same measured constants, and are pinned by `scripts/check-pitch.js`. Change one copy and change the other. The microphone is opened by `listenStart` for the check screen only and stopped by `closeCheck` and by the page being hidden; it feeds an `AnalyserNode` and nothing else, never the speakers, and nothing is kept. Echo cancellation, noise suppression and gain control are turned OFF in the request, because each reshapes a held note. `getUserMedia` needs https or localhost, which GitHub Pages is.

### Charts (#58)

The iOS chart reader, ported, not reimagined. `PDFDocument` and `inflate` are this file's own PDF parser (CoreGraphics does it on iOS); `readPageGeometry` is PDFGlyphReader; `fitStaves`, `buildScore` and the `sb*` functions are StaffFitter and ScoreBuilder; `rasterRead` and the rest of the PICTURE PAGES section are the #49 picture reader; `makeTimeline`, `timelineChunks`, `renderTone`, `renderSequence` and `renderClap` are PartTimeline, TonePlayer, ToneSequence and ClapSound. Each keeps Swift's arithmetic where it changes an answer: `swiftRound` rounds half away from zero, integer division truncates, the distance map is 32 bit, a box is built the way a CGRect is. `scripts/check-score.js` holds all of it to the Swift output, so **a change to the reader on either side is a change on both**, and the golden files say which side moved.

- A picture page is read in a worker; a JPEG scan is decoded by the browser first (`predecodeImages`). CCITT, JBIG2 and JPX images are read on iOS and not here, and say so in the log.
- Charts live in IndexedDB (`honk-charts`), the student's files, never uploaded. The sample is copied in once (`mello-sample-chart-seeded`), so removing it sticks.
- Played on the WebAudio clock: each chunk is rendered a few bars ahead and started at its exact frame. The timer only renders.
- "The page" is the director's PDF drawn on a canvas (`renderPageCanvas`, TrueType outlines read from the file) and cut into lines as the iOS card view cuts them (`lineStrip`), with every head of the slot sounding boxed. A chart in a font that is not TrueType shows note names instead. There are no sideways cards and no printed lyre cards on the web.
- A photo of the page is a chart too (#98), and since #100 it is read by **homr**, not by this file's reader: ours read 0 of 10 real pictures of sheet music and homr 5, and all 16 bars of our own test photo. `omr/` is homr-web 0.6.3 (a TypeScript port of homr 0.7.0, AGPL-3.0-only, made by `scripts/vendor-omr.sh` and changed in no way); it is **not this project's code and none of it is in `index.html`**. The page starts `omr/worker.js` as a Worker of its own and talks to it in messages (`omrStart`, `omrRead`, `omrStop`, written here against its protocol). Keep it that way: do not import from `omr/`, do not paste from it, do not edit it. `pictureJpeg` makes the JPEG that is read (long side 2400), `picturePdf` keeps the levelled one as the page, and what homr said (MusicXML, a box per staff, an x per note) is kept on the chart record as `reading`. **The kept page is the photo made level (#106).** homr-web boxes a staff's OUTLINE, which on a photo taken at an angle is the staff plus how far it drops across the page, so the page measures how each staff lies in the picture's own pixels (`staffLie`: the drop that makes the rows of ink sharpest, then five peaks evenly spaced), then moves the picture up or down column by column until every staff's middle line is level (`levelPixels`: each staff's own slope at the staff, a blend between staves, x never changes), and keeps THAT as the page with level boxes and no `tilt`. It measures the levelled picture again and logs what is left. `pictureJpeg` is what is read and `levelPicture` is what is kept, each drawn from the file and let go, because a phone cannot hold a picture's pixels while the reader works. A straight line per staff is what is measured: a curled page stays curled. A staff it cannot find five lines in goes along with its neighbours; a picture with none is kept as taken. A reading can still carry a `tilt` (the iOS engine's first build wrote them, and `Fixtures/reading-phone-band-room-march.json` holds both converters to it). `check-photo.js` holds each levelled staff to where the iOS engine's own grid puts its middle on the same photo. `musicXmlScore` (reader block) turns a reading into a score and is `ios/Mellophone/Import/MusicXMLScore.swift` line for line, held to it by `check-score.js` on `Fixtures/reading-*.json`; a chart with a reading never goes through `readScore`. The models are five files, 212 MB, homr's own (CC BY-SA 4.0): release assets of this repo (`omr-models-1`), handed out with CORS by `edge/worker.js` at `/omr-models/<sha256>/<file>`, kept by homr-web in the browser after the first photo, and skipped by `sw.js`. `mello-omr-ready` says the first download has happened; `mello-omr-models` points the page at other models and is for `check-photo.js` only. Logs `[OMR]`. Measured: 25 to 60 s a page in headless Chrome on an Intel Mac with WebGPU. **Never measured on a phone.** The PHOTO section of the reader block (the #98 flattener) is no longer called by the page; it stays, held to the Swift by `check-score.js`, until the iOS app has homr too. Pictures picked together are one chart, asked for a name in the card (`chartNaming`), never in a browser dialog.
- Preferences: `mello-part-tempo`, `mello-part-count-in`, `mello-part-view` (`music` or `names`), `mello-part-room` (`dry`, `room`, `hall`), the iOS names.

### Languages and text size (#68)

The page speaks English, Spanish and French, and every font size is in rem so the browser's text size moves all of it (on an iPhone, `html { font: -apple-system-body }` is how Safari hands a page the phone's size). It is the iOS app's rules ported (#66, #67):

- **Text goes through `t(key, ...args)`**, keyed by the English, with the iOS catalog's `%@` / `%lld` arguments and its plural rules (`STRINGS`, `PLURALS_EN`, between the BEGIN/END STRINGS markers). A sentence is one key, never glued from pieces. The markup is translated in place by `localizePage`, which keeps the icon in front of a word; text the script writes calls `t()` itself. A key the iOS app also has must carry the catalog's translation, and `check-language.js` fails if it does not.
- **Note names are data; `showNote` is what is shown.** Letters, or Do Re Mi counted the way the language counts octaves: Spanish Do4 is middle C, French Do3 (measured, see `NoteNames.swift`). The drill reads typed solfège back with `parseNoteAnswer`. Fingering values stay `"Open"`; `showFingering` translates the word.
- Changing the language or the note names reloads the page.

### The iPhone app's card (#101)

The page says the app exists: `#appPlug`, the last card on the page, a link to the App Store with no country in it. To an iPhone or iPad `placeAppPlug` puts it first, above the tabs, with "Not now", which keeps `mello-app-plug` = `later` and sends it back to the bottom for good. It is a link and loads nothing. The reason it is there: over 90 days the App Store counted 2 visitors sent by a web page while the site had about 80 opens a month, and Safari's own banner (the `apple-itunes-app` tag) shows in Safari only. There is no Google Analytics and there will not be: the page loads nothing, and the only count is the Worker's (`honk_it_up_hits`), which never sees a visit to the github.io address. Logs `[APP]`.

### The drill, the icons and a wide window (#114 to #116)

The drill is answered by tapping a grid of the practice range (`buildDrillAnswers`), as on iOS; the text field shows only where there is a mouse. `drillPending` means a result is showing and nothing else may answer. Whatever changes the range, the horn or the sharps and flats calls `refreshDrill`, so the note asked can always be tapped. `tapTempo` is `Audio/TapTempo.swift` line for line. Icons are the `<symbol>`s at the top of the body through `icon()` and `setButton()`, never emoji and never U+25B6, which is a blue box on some phones. From 1000 wide the fingering chart sits beside the tab and stays there (`@media (min-width: 1000px)`), except in the Play preview.

### Persistence

`localStorage`, keys prefixed `mello-`: `mello-range-low`, `mello-range-high`, `mello-instrument`, `mello-scale-speed`, `mello-practice-log`, `mello-language` (`en`, `es`, `fr`; the browser's language until chosen), `mello-note-names` (`letters`, `solfege`, `solfegeFrench`, the iOS raw values) and `mello-note-names-chosen`, and `mello-app-plug` (`later` once "Not now" is tapped on the app's card, #101). `mello-instrument` holds the same raw values the iOS app uses (`mellophone`, `frenchHorn`, `trumpet`) and falls back to mellophone with a `[INSTRUMENT]` console error if it holds anything else. The practice log is a JSON array of `{date, seconds}`, newest first, capped at 50 entries. `mello-scale-loop` is `1` or `0`. `mello-metro-tempo` and `mello-metro-beats` are the metronome's last tempo and meter on both products (#114). `mello-timer` is a running or paused practice timer, `{banked, startedAt}` (iOS: `mello-timer-banked`, `mello-timer-started`): the timer counts from the wall clock, never from ticks, and a run left going over four hours is dropped (#113). A log entry also has `at`, a time in ms, since #113; older ones do not and are left out of "Last 7 days". `mello-scale-speed` is read back by `loadScaleSpeed` since #56; for years it was written and never read. `saveSession` does not log a session under 10 seconds, and says so.

## The iOS app (`ios/`)

Full detail is in `ios/README.md`. What matters before you touch it:

- **`ios/project.yml` is the source of truth**, not `Mellophone.xcodeproj`. The project is generated by XcodeGen and is committed only so a clone opens in Xcode. Anything hand-edited in the pbxproj is silently reverted by the next `xcodegen generate`, and the drift stays invisible until an upload fails. That includes `CURRENT_PROJECT_VERSION`.
- **Several build settings are load-bearing and were paid for with real App Store failures** in the sibling repo `Ryan4n6/TPS-iOS`. Each is commented in `project.yml` with the outage it prevents. Do not tidy them away. The expensive one is `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: NO`, without which every build lands as "Missing Compliance", invisible to TestFlight testers.
- **The microphone is on for one screen only** (the note check, #22), and what it hears is measured and dropped: no file, no recording, nothing kept past a tenth of a second. That is what keeps the "Data Not Collected" label true. Do not add a second caller of `PitchListener`, and do not let it run in the background. The tuner (#32) is that same screen opened from the Trainer, not a second one: a new thing that needs to listen gets a `NoteCheck.Purpose`, not a listener of its own.
- **Nothing goes over the network, ever.** No accounts, no analytics, no crash reporting SDK, no ads, no `URLSession`. The users are likely to include minors, the privacy label reads "Data Not Collected", and there is no backend. If a feature seems to need a server, that goes back to issue #2 as a decision, it does not get implemented.
- **The metronome's timing is the product.** `Audio/BeatSchedule.swift` computes every beat from a fixed anchor (`beat(i) = anchor + round(i * period)`) rather than by advancing a cursor, because an accumulating cursor is what makes the web version drift. `MellophoneTests/BeatScheduleTests` measures the difference. If you change that file, run those tests.
- **The scheduler never asks what time it is.** Beats are scheduled back to back with `at: nil`, four queued at a time, and each buffer is one whole beat long so its LENGTH places the next beat. The earlier design queued beats falling inside a lookahead horizon computed from `player.playerTime`; when that clock stalls the horizon freezes, nothing is queued, the player has nothing to render, and its clock never advances. A deadlock where each half waits on the other. Do not reintroduce absolute scheduling against the player timeline.
- **Do not trust `engine.isRunning`, and do not delete the stall watchdog.** When the device locks, the audio graph stops rendering while every indicator reports health: `isRunning` stays true, the session reactivates without error, the device render clock keeps advancing, the player reports playing with a full queue. The only honest signal is whether the player's sample time advances. `Metronome.detectAndRepairStall` rebuilds the graph after half a second of no movement, and without it the click dies every time the phone goes dark. The full evidence table is in `ios/README.md`.
- **A debugger changes the answer.** `devicectl --console` holds the process alive, which made a broken background feature look like a working one and got issue #3 closed on invalid evidence. Anything involving suspension has to be diagnosed from a file the app writes itself (`FileLog`), launched from the home screen with nothing attached.
- **Haptics are foreground only.** CoreHaptics will not play backgrounded or locked. That is iOS, not a gap here, and the toggle's subtitle says so.
- **Beat dots and haptics read the audio clock**, they do not run their own timer, so the display cannot drift against the sound.
- Debug builds show a live timing readout at the bottom of the Metronome tab: beats, audio-clock vs wall-clock elapsed, skew, worst schedule error. That panel is how timing claims get answered with a measurement instead of an assertion.

### Running it on hardware

`bash ios/scripts/run-device.sh` builds, signs headlessly against the Massfeller LLC App Store Connect key, installs and launches with `--terminate-existing`. That last flag matters: installing over a running app does not restart it, so without it you screenshot the old build.

### Imported charts

A student's own part, read from the director's PDF and played back (#19). Entry
is the "Your Charts" card at the top of the Scales tab, because all five tabs
are taken and a sixth becomes a "More" list.

- **`PartTimeline` decides what sounds when, `PartPlayer` only queues it.** The
  timeline is pure arithmetic and is where a playback bug should be reproduced
  as a test first. The player renders a few bars at a time and queues them two
  deep with `at: nil`. Do not schedule a part against the player's clock, for
  the same reason as the metronome.
- **`durationBeats` is in the measure's own unit**, an eighth in 6/8 and a
  quarter in 4/4. Convert through `Score.beatUnit(of:)` bar by bar. One factor
  for the whole part plays a meter change at the wrong speed.
- **A nil `note` is not a rest.** An out of range pitch has no table row and
  still sounds; `PartTimeline.frequency(of:)` is the one place that decides.
- **A chart opens at the first bar with a note in it** (`PartModel.entrance`),
  not at bar 1, and whole bars of rest are counted on screen from
  `PartTimeline.beat(at:)`. A student alone has no band to count against.
- **A part is rendered as phrases.** `PartTimeline.phrased` marks which notes
  run together and `TonePlayer.render(articulation:)` joins them with a 10 to
  14 ms dip in place of the 100 ms hole a scale note leaves. Scales still use
  `Articulation.separate`, the old path. No glide and no pitch drift: a note
  may arrive from a few cents under and is then exactly on pitch.
- **The engine's main mixer is made before the engine starts**
  (`AudioEngineHost.start`). Do not remove that line: an effect chain wired
  into a mixer made on a running engine leaves its player disconnected. The
  part's reverb (`PartRoom`, `mello-part-room`) is mono in, stereo out, and is
  bypassed for Dry.
- **A chart plays at the pitch the selected horn makes** (#24), a fifth under
  the page on a mellophone or F horn, a tone on a trumpet, a ninth on a
  euphonium, so a student can play along. `Instrument.sounding` is the one
  place the factor lives and the note check uses the same one.
  `PartTimeline.Entry.frequency` stays the WRITTEN pitch (staff, valves and
  the note check read it); only `chunks` and the tapped note are lowered, and
  both hold the filter open to 700 Hz like "Hear it". A timeline built with
  no instrument renders the page as written and is for layout and tests only:
  `PartModel.prepare` takes the instrument with no default on purpose. The
  Trainer, the scales, the drill and the web app still play written pitch.
- **A tap on a note sounds it and puts it on the staff** (`PartModel.pick`,
  `PartPlayer.sound`). The bar NUMBER is what moves the range now, tap to start
  and hold to end, and the gaps between notes swallow a tap on purpose.
- **The tuner is the note check opened on a tuning note** (#32): "Tune your
  horn" under the Trainer's instrument picker. `Instrument.tuningNotes` says
  what each horn reads for concert F and concert Bb, open note first, because
  the main slide is set by an open note. `NoteCheck.Purpose.tuning` halves the
  in tune band to 10 cents and says which way the slide goes: sharp comes OUT.
  `NoteCheckView` borrows its "Hear it" player from whoever opened it
  (`ReferenceTone`), the chart's `PartPlayer` or the Trainer's `TonePlayer`,
  and never makes one. iOS only.
- **The listener only passes on a note that is being HELD** (`HeldPitch`,
  #34): three readings on one note, none dying away, and a silence floor of
  0.010. A new mail chime has a steadier pitch than a student; what marks it
  is that it was struck. "Dying" is under half while a sound is being
  decided and under a quarter once it is held, because a real attack and
  real air both sag. The numbers came off two real sessions and 20 real
  alert sounds, and `ios/README.md` says what still gets through. Do not
  move any of them without measuring both the chimes and the horn first.
- **The instrument is on every screen** (`InstrumentChip`, #36): pinned over
  each tab by `PageScaffold` and in the headers of the chart and the check
  screen. A new screen that depends on the instrument gets the chip. Its
  picture is the selected horn, one drawing each in `BrassGlyph`, so a fifth
  instrument needs a fifth drawing and not a borrowed one (and the same one in
  the website's `HORN_DRAWINGS`, held to the Swift by `check-glyphs.js`, #79). The
  check screen is re-aimed through its `retarget` closure when it changes,
  and the tuner keeps the concert pitch by NAME, not list position (#37).
- **The check screen fits the phone by measuring itself** (`ViewThatFits`,
  #35), full, then tight, then scrolling. Add a line of text to it and look
  at it in the simulator with both tuning notes and `-checkHeight 600`.
- **Run `bash ios/scripts/quiet-simulator.sh` before a test run or a
  simulator launch.** It turns the simulator's indexing off. One simulator,
  the iPhone 17; do not boot a second.
- **Holding a note opens the note check** (`NoteCheckView`, `NoteCheck`,
  `PitchListener`). It compares the microphone against the SOUNDING pitch for
  the selected instrument, a fifth under written on an F horn, never against
  `Note.frequency`: the Trainer and the scales play written pitch and a real
  horn does not. The audio session is `.playAndRecord` only while that sheet is open
  (`AudioSessionController.Mode`), and `.playback` with no options otherwise,
  which the metronome on a locked screen depends on.
- **`Pitch` (YIN) lives in the app now**, in `Audio/Pitch.swift`, and the tests
  use that one. It was calibrated before it was trusted; calibrate again
  before widening its range or changing its thresholds. The floor is 50 Hz
  since the euphonium (#25), measured down to its pedal Bb with the
  fundamental filtered out, and the scope is cut from a buffer twice as long
  as the one the pitch is measured on (`PitchListener.scopeWindow`), because
  six cycles of a low E do not fit in one.
- **"Hear it" on the note check holds the tone's filter open to 700 Hz**
  (`NoteCheck.referenceBrightnessFloor`). The tone's filter follows the note,
  and a sounding pitch an octave under the staff left nothing a phone speaker
  can make. The note check and a chart (#24) pass a floor; the Trainer, the
  scales and the drill pass none and render the samples they always did. The
  floor changes every note sounding under B4 (494 Hz), not only the low ones.
- **The tuba and the bass clef euphonium** (#72). Every list of notes goes
  through the horn (`Instrument.notes`, `selectable`, `range`), never
  `Note.all`; the staff takes the horn's `clef`; a bass horn's notes are
  played with the filter held open (`Instrument.brightnessFloor`), or a
  tuba's E1 is silence on a phone. The detector's floor is 36 Hz and the
  scope keeps 16384 samples, both measured for the tuba's E1, 41 Hz. A
  tuba's Bb1 sits on the 60 Hz mains hum and nobody has played a tuba at
  this yet. The Trainer's horn picker is a grid of six with each horn's
  drawing; the euphonium is one horn read in two clefs and draws as itself.
- **The text follows the phone's text size** (#66). Every size goes through
  `.scaledFont(size, weight)` (`Theme.swift`), never `.font(.system(size:))`,
  and `TextSizeTests` fails the build on a fixed size. A height that holds
  text is a floor (`minHeight`), not a height. A row of controls side by
  side gets `.controlTextCap()`, the card view stops at `.xxxLarge`. Look at
  a change at the default size and at AX5 (`xcrun simctl ui <id>
  content_size accessibility-extra-extra-extra-large`).
- **The app speaks Spanish and French** (#67), from
  `Resources/Localizable.xcstrings`, which is the one source for the
  translations on both products. A `Text("literal")` is looked up on its own;
  a string built in code is `String(localized:)`, and a helper that shows a
  caller's words takes a `LocalizedStringResource`, never a `String`. One
  sentence is one key, plurals are the catalog's (English too: "1 cent
  high"), and a French horn name carries its possessive (`inSentence`). The
  Spanish is Latin American (Configuración, presionado, corno francés).
  `LanguageTests` checks every key in both languages with its arguments.
  How to add a string and move translations is in `ios/README.md`.
- **Note names are data; `NoteNaming.show` is what the student reads**
  (#67): letters, or Do Re Mi counted the way the language counts octaves,
  Spanish Do4 and French Do3 for middle C (measured). The setting is under
  the practice range (`mello-note-names`) and defaults by language.
- **Suspect bars are shown and played, never hidden and never "fixed".** The
  screen says to trust the page.
- **Charts are copied to Application Support/Charts** and are the user's files.
  Sam's charts still never go in git and never go in a build.
- **The app ships ONE chart, and it is ours** (#28): `Resources/Sample Chart -
  Band Room March.pdf`, sixteen bars written for this app, engraved from
  `ios/scripts/sample-chart.musicxml`. `ChartLibrary.withSample()` copies it
  in once per install (`mello-sample-chart-seeded`), so removing it sticks.
  It is what a new install, a reviewer and the App Store screenshots open.
  Nothing else may go in the bundle as music: the App Store record declares
  no third party content. `SampleChartTests` reads it back note for note.
- **A beam is read as the shape it is** (#29). A slab's thickness is the height
  of its end and its line is followed along the slope; a path wider than 15
  half-spaces is a beam only if it joins two stems that carry notes. Raising
  the width ceiling instead lets a multi-measure rest's H-bar in.
- **The reader's bar numbers are the page's** (#39). Check a change against
  Sam's charts by the number printed at the start of every line, which is
  what `ChartReaderTrapsTests` does where the charts exist. A staff-height
  line with a notehead on its end is a stem, not a barline; a key change can
  come mid-line; tuplet numbers are TEXT glyphs, so they come from the page
  and not the staff's glyphs; a curve is never a beam; a tie joins
  neighbours on one step. A tied note still re-sounds through the phrase dip.
- **A chart plays at the tempos it prints** (#41, `Import/TempoMarks.swift`).
  A mark takes effect from the start of the bar it is printed in, and the
  student's number is a share of the page that every later change keeps. A
  chart with no readable mark plays at `mello-part-tempo`. The time signature
  was already read right; check both against the twelve marks PEAK prints.
- **A chart opens as the director's own page** (#43, `CardView`): lines cut
  from the user's PDF, never redrawn, the playing note boxed from the
  reader's `NotePlace`, sideways for this screen only (`OrientationLock`).
  Printed lyre cards (`LyreCardPDF`) fit an 18.0 x 13.6 cm sleeve with the
  top 2.2 cm clear for the rings. Check a change by rendering every PEAK card
  with its boxes and looking at it, and by opening a chart in the simulator:
  the strips are held by a `@StateObject` (`CardStripsHolder`), because a
  `@State` set in `onAppear` stayed nil and every card opened as white paper
  in the simulator, on drawing code unchanged since build 6, with every test
  green (#51).
- **A chart that is a picture of the page is read from its pixels** (#49,
  `Import/RasterRecognizer.swift`): an ePrint or a scan becomes the same
  `PageGeometry` a vector page does and `ScoreBuilder` reads it unchanged.
  Check a change against our charts drawn as pictures, where the vector read
  is the answer (`RasterReaderTests`), and against the ePrint. Digit templates
  are baked by `scripts/make-digit-templates.swift`, never drawn from the
  device's fonts.
- **A photo is read by homr on the phone** (#100, `Engine/PhotoReader.swift`,
  `Import/HomrMusicXML.swift`, `ios/README.md` "A photo read by homr"). The
  engine is `Vendor/omr-homr-ios`, a Swift port of homr that is **not this
  project's code** (AGPL-3.0-or-later): do not edit its Swift, and anything
  changed in it goes in its `VENDORED.md`. `PhotoReader` is the only file
  that imports it. Its three models (98 MB, homr's) ride in the bundle as
  `models/`, fetched by `bash ios/scripts/fetch-photo-models.sh` and not in
  git; a build without them falls back to the #98 flattener and
  `testflight.sh` will not upload it. What is kept is the photo as the page
  and the website's `ChartReading` beside it (`<name>.reading.json`), so
  `MusicXMLScore.swift` is the one converter on both products. homr gives
  only the BOTTOM number of a time signature; the top is worked out from the
  bars. **The kept page is the photo made level** (#106,
  `Import/PageLevel.swift`, the website's `levelPixels`): the engine's grid
  says how each staff lies, and the picture is moved up or down, column by
  column, until every staff's middle line is straight, so the reading's
  boxes are level and carry no `tilt`. Build 11 kept the photo as taken with
  a `tilt` on every staff, and those charts still open: the converter slides
  each note down a tilted staff. A curled page stays curled. The models run on the **CPU** (`PhotoReader.processor`): measured
  on an iPhone 16 Pro on 2026-12-14 it read the test photo right in 7
  seconds, against 23 through CoreML, and in the Intel simulator CoreML
  reads it wrong. Not measured: an older phone, an iPad, a student's photo.
  Check a change with `HomrReaderTests` (five minutes of it is the engine
  reading one photo in a debug build). **The licence**: homr and the Swift
  port are AGPL; the charts card credits homr in the words homr asks for,
  and everything in the build is in this public repository. Ryan settled it
  on 2026-12-21: it ships as it is, and a release is not held on it.
- **A photo of the page is flattened, then read as a scan** (#98,
  `Import/PhotoFlattener.swift`, `PhotoLevels.swift`, `PicturePages.swift`).
  "Add a chart" takes image files and the Photos library (`PhotosPicker`: no
  permission, the app never sees the library); pictures picked together are
  the pages of one chart. The flattened page is what is kept, lossless, and
  the reader does not know it was a photo. The ink level is settled by
  reading the page at five levels and keeping the one most agree with. Every
  number in it was measured on SIMULATED photos (`PhotoSimulator`, in the
  tests); no real phone photo has been through it, and `ios/README.md` has
  the table and what does not read (small pictures, small photos at an
  angle, heavy blur). Check a change with `PhotoReaderTests`, then
  `make-golden.sh` and `check-score.js`: the website runs a port held to
  this one pixel for pixel, so a change to either flattener is a change to
  both. `ChartLibrary.add(pdf:named:)` never writes over a chart that is
  there.
- **A hand clap is an x notehead, read for its rhythm and played as a clap**
  (#53, `ScoreEvent.isClap`, `Audio/ClapSound.swift`). It has no pitch: no
  fingering, never moved to the horn's pitch, nothing to check. Ask
  `hasPitch`, not `!isRest`, before fingering, playing or checking a note.
  On a picture page an x is found from its free stem end
  (`RasterRecognizer.crossHeads`); check a change against
  `Fixtures/hand-claps.pdf` and the ePrint's bars 66 to 82.
- **A chart plays its repeats and 1st and 2nd endings** (#46,
  `Import/PlayOrder.swift`): a range is cut from the performance, the bar
  list and cards stay the page, and a bar played again keeps its page tempo.
  A start repeat at the head of a line is not a barline. The jumps too (#48):
  segno and coda (SMuFL U+E047, U+E048) and the words D.S., D.C., To Coda and
  Fine are read off the page into `Repeats` and the bar they stand over, and a
  jump is taken once; after it a repeat already taken plays through and only
  the last ending sounds. Measured on MuseScore only (`Fixtures/jumps-ds.pdf`,
  `jumps-dc.pdf`); not read on a picture page, and the screen says so. A
  printed jump that is not played (a D.S. with no sign read, a To Coda with
  no coda after it) is said on the chart screen too (#64).
- **A chart carries its clef** (#73, `Score.clef`, the first line's). A
  bass clef part on a treble horn, or a treble part on a bass horn, plays as
  printed, draws in its own clef, shows no valves and no note check, and
  says which horns read it (`PartModel.readsClef` / `soundingHorn` /
  `clefNote`, `partReadsClef` on the web). The picture reader finds an F
  clef from its two dots either side of the F line. Check a change against
  `Fixtures/bass-clef.pdf` and its picture, `BassClefChartTests`.
- **The web app reads charts with a port of `Import/` and the timeline (#58).**
  After changing either, run `bash scripts/score-golden/make-golden.sh` and
  `node scripts/check-score.js`: a golden that moves is the web port's to
  follow, in the same change.
- **One `PartPlayer`, owned by the charts card, never one per chart.** Its node
  stays attached to the shared engine for good. Detaching it from the running
  engine broke every player after it, and only the test that records the real
  engine's output saw that (`PartPlayerTests`). Run that suite after touching
  the player.
- **Version 2.5 build 13 is live on the App Store** (store screenshots with
  headlines and the "Tell your section" share card, #101; released
  2026-12-23 21:30Z),
  apps.apple.com/us/app/honk-it-up/id6802899812. Listed in es-MX, es-ES,
  fr-FR and fr-CA too. The text in all five locales says photos and the
  tuba. Before it: 2.4 build 12 (a photo of the page
  read on the phone, #100, and made level, #106; the tuba, the bass clef
  euphonium and bass clef charts, #72, #73; 2026-12-23), 2.3 build 10
  (D.S. and D.C., #48; Spanish and French, #67; text size, #66; #70;
  2026-10-28), 2.2 build 8 (hand claps, #55, 2026-10-26), 2.1 build 7
  (#51) and 2.0 build 4 (#7, 2026-10-24). 2.6 is being filled on `feat/ios-2.6`; build 16 is its latest. Each next
  version goes through the same steps. The submit steps and what went wrong on the way are in
  `ios/README.md` under "Submitting to the App Store". The App Store
  screenshots show the sample chart; remake them with `store-shots.sh`,
  `compose-store-shots.py` (the headlines) and `upload-store-shots.py` if the
  chart or the note check screen changes. A released version's screenshots
  are locked, so new ones ride a new version.
- **Valve Blitz and Name It are on the Drill tab** (#117, `Model/NoteGame.swift`,
  `Views/GameView.swift`): the `?play` preview's two games that need no
  microphone, with its star scores. The clock starts on the first tap, a round
  left early is not kept, and the games borrow the drill's `TonePlayer`.
  Scores and streak are `mello-games`. Levels, goals and horn colors wait for
  Scale Run (#97). Logs `[PLAY]`.
- **The launch screen is `UILaunchScreen` in `Mellophone/Info.plist`** (#116), the app's own background. The generated one is empty, which iOS draws white.
- **The screen is held on through `ScreenAwake` only** (#111), while a chart or
  the note check is open or a scale plays, never for the metronome. Do not
  set `isIdleTimerDisabled` anywhere else.
- **Apple's rating box is asked for in one place** (`ReviewPrompt`, #101):
  after three good moments (a note confirmed, a chart played to its end) on
  two different days, once a version, 120 days apart, and only from the
  `onDismiss` of the tuner, a chart or a scale's note check. Never on launch
  and never over a chart or the microphone. Logs `[REVIEW]`.
- **The share card shares TEXT, never a `URL`** (#101,
  `TrainerView.shareCard`): the share sheet fetches a URL's preview over the
  network, and this app makes no requests. Logs `[SHARE]`.
- **The note check has heard a real horn, once.** On 2026-10-11 Ryan held a
  note in the sample chart on his iPhone, played two notes, and it called
  both (#22). On 2026-10-13 he tuned a trumpet with the tuner, 27 notes
  confirmed (#32). Still not reported from a phone: "Hear it" through the speaker
  while the session records, and playback after the sheet closes. `PartPlayer`
  repairs a stall since #111, proved by pausing the engine and not yet by
  locking a real phone.
- Preferences: `mello-part-tempo` (40 to 220, default 100, for charts that
  print no tempo),
  `mello-part-count-in`, `mello-part-view` (`music` or `names`) and
  `mello-card-lines` (2 to 4, default 4). Debug launch args: `-openChart <path>`, `-partFrom <bar>`,
  `-autoPlayPart YES`, `-tapNote <n>`, `-checkNote <n>`, `-listenFake <Hz>`,
  `-tune YES` with `-tuneNote <n>` for the tuner, `-startScale <name>` with
  `-scaleNote <n>` for a scale and the check on its note, `-checkHeight <points>`, and
  `-partView music|names`.

### Measuring the score reader against a real chart

`ios/Mellophone/Import/` needs nothing from the app but `Log` and `NoteData`, so
copy those files plus a `Log` stub into a scratch directory and build a
throwaway `swiftc` binary against a real PDF. That cycle is 45 seconds against 5
to 10 minutes for `xcodebuild test`, and every bug in the reader so far (the
subpath split, the H-bar, the MuseScore segments, the upside down staff) was
found by reading numbers off Sam's charts rather than by a unit test. Render a
crop of the page with `CGContext.drawPDFPage` and LOOK at it before believing a
reading. Sam's charts are copyrighted and never go in git.

### Divergences from the web version

Deliberate, and listed in `ios/README.md` with reasons. The notable one: the drill has no text field, because typing "Bb4" on a phone keyboard while holding a horn is the wrong input for the situation (the website keeps one for a computer).
