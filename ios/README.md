# Honk It Up!, iOS

The native app, shipping as **Honk It Up!** (`INFOPLIST_KEY_CFBundleDisplayName`).
The web version in this repo's `index.html` carries the same name since #12, is
the functional specification, and stays live as the fallback for anyone on
Android or a Chromebook.

Tracked as issue #2, built in phases: #3 scaffold and metronome, #4 note model
and trainer, #5 scales and drill, #6 timer and log, #7 ship.

## Why this is not a web view

Issue #2 lays out the full argument. The short version is that a `WKWebView`
wrapper around `index.html` would be rejected under App Store Review Guideline
4.2, and it would also be a worse instrument:

- A metronome driven by `setInterval` drifts, because JavaScript timers schedule
  the *sound*. This app schedules against the audio clock instead, so the
  scheduler's jitter is not the click's jitter.
- Practising means the phone is face down or in a pocket. That needs the `audio`
  background mode and a real `AVAudioSession`; a web view gets suspended.
- The click has to sound with the ringer switch off.
- A downbeat you can feel is useful when you are playing loudly.

## Collect nothing

No accounts, no analytics, no crash reporting SDK, no ads, and no network code
at all. There is no `URLSession` in the target. The practice log lives in
`UserDefaults` on the device and there is no backend to send it to. The App
Store privacy label reads "Data Not Collected".

This is not an aspiration, it is a constraint: the people who will use this are
likely to include minors. If a future feature seems to need a server, that is a
decision to take back to issue #2, not to implement.

**The microphone** (#22) is the one sensor the app uses, and it does not change
any of the above. It is on while the note check screen is open and at no other
time: not in the background, not during playback, not on any other screen. The
tuner (#32) is that screen, opened from the Trainer, and not a second one. Each
tenth of a second of audio is measured, reduced to a pitch and a 240 point
picture, and overwritten by the next. There is no file, no buffer longer than
a tenth of a second and no code path that could send it anywhere, because there is no network
code. Apple's definition of "collected" is data that leaves the device, so the
label still reads "Data Not Collected". The usage string is in `project.yml`
and says this in a sentence a parent would accept.

**Photos** (#98) come in through the system's picker (`PhotosPicker`), which
runs outside the app and hands back only the pictures that were picked. The
app never sees the library, so there is no permission to ask for and no usage
string. A picked picture is flattened into a page of a chart, kept in
Application Support/Charts with the rest, and goes nowhere. There is no camera
in the app.

## Building

`xcodegen` is required (`brew install xcodegen`).

```sh
cd ios
xcodegen generate                   # project.yml -> Mellophone.xcodeproj
open Mellophone.xcodeproj
```

Command line, simulator:

```sh
xcodebuild -project Mellophone.xcodeproj -scheme Mellophone \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

Tests:

```sh
xcodebuild -project Mellophone.xcodeproj -scheme Mellophone \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/DerivedData test
```

Before either, on a build Mac that has anything else to do:

```sh
bash scripts/quiet-simulator.sh     # boots the test simulator with indexing off
```

A freshly booted simulator runs Spotlight's indexers and the media analysis
services behind them, and with the suite running beside them that was enough
to nearly stop the machine. The script disables the four services inside the
simulator and is safe to run every time. It exits 1, naming the service, if
any of the four is not listed as disabled afterwards. Its first version
counted every line that named a service, enabled ones included, and could
not fail (#37).

### `project.yml` is the source of truth

`Mellophone.xcodeproj` is generated. Anything hand-edited in it is silently
reverted by the next `xcodegen generate`, and the drift is invisible until an
upload fails. That applies especially to `CURRENT_PROJECT_VERSION`: bump it in
`project.yml`.

The project is committed anyway, so a clone can be opened in Xcode without
running XcodeGen first. Same convention as the sibling repo `Ryan4n6/TPS-iOS`.

### Settings that are load-bearing

These came out of real App Store failures in `TPS-iOS`. Each one is commented in
`project.yml` with the outage it prevents; the short list:

| Setting | What breaks without it |
|---|---|
| `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: NO` | Every build lands as "Missing Compliance", invisible to TestFlight testers and un-addable to a beta group |
| `TARGETED_DEVICE_FAMILY: 1` | Upload validation rejects the build for not declaring all four iPad multitasking orientations |
| `CODE_SIGNING_ALLOWED: YES` | The archive is unsigned, so any entitlements file is ignored and its entitlements silently do not ship |
| `UIBackgroundModes: [audio]` via the partial `Mellophone/Info.plist` | iOS suspends the engine when the screen locks, which is most of the time this app is in use. Note it CANNOT be done with `INFOPLIST_KEY_UIBackgroundModes`: the key is an array, that build setting is accepted silently, and the key never reaches the built plist. Verify it in the BUILT app, not the settings |

## Languages and text size

### Text size (#66)

Measured on 2026-10-28: the app drew the same picture at the default text
size and at Accessibility XXXL. Every font was a fixed point size. Now:

- `.scaledFont(size, weight, design:)` in `App/Theme.swift`. `@ScaledMetric`
  grows each size on the curve of the text style nearest it (`ScaledFont.style
  (for:)`), so a 12 pt caption grows like Apple's caption and a 40 pt number
  like a large title. `TextSizeTests` reads the sources and fails on a
  `.font(.system(size:))` outside the three drawn ones (the valve numbers and
  the round step buttons).
- A fixed `.frame(height:)` around text clipped it; those are floors now.
- `.controlTextCap()` stops a row of side by side controls at the first
  accessibility size: at AX5 the chart header read "Sampl e...rch" and a
  stepper "FRO M". Prose and headings grow all the way.
- The card view stops at `.xxxLarge`: the director's page cannot reflow.
- `[TEXTSIZE]` is logged at launch and on every change.

Check a layout change with `xcrun simctl ui <id> content_size large`, then
`accessibility-large` and `accessibility-extra-extra-extra-large`, a
screenshot of every screen at each.

### Spanish and French (#67)

`Mellophone/Resources/Localizable.xcstrings` (and `InfoPlist.xcstrings` for
the microphone prompt) is the one place a translation lives, for both
products: the web app's table is checked against it by
`scripts/check-language.js`.

- **Adding a string.** `Text("literal")`, `Button("literal")`,
  `Label("literal", ...)` and a literal passed to a `LocalizedStringResource`
  parameter are extracted by the compiler (`SWIFT_EMIT_LOC_STRINGS`). A string
  built in code is `String(localized: "...")`. A helper that shows a caller's
  words takes `LocalizedStringResource`, never `String`: a `String` handed to
  `Text` is shown as it is, untranslated, with no warning anywhere.
- **One sentence, one key.** "Aim \(higher)" glued onto a sentence cannot be
  translated; it is two keys. A number that changes the words is a plural in
  the catalog, English included ("1 cent high").
- **Moving translations.** `xcodebuild -exportLocalizations -project
  Mellophone.xcodeproj -scheme Mellophone -localizationPath <dir>
  -exportLanguage es -exportLanguage fr` lists every key Xcode extracted;
  `-importLocalizations` brings a translator's XLIFF back. `LanguageTests`
  fails on a key missing from either language or a translation that drops or
  changes an argument.
- **French puts the gender on the possessive**, "ton mellophone" but "ta
  trompette", so `Instrument.inSentence` carries it in French and the
  sentences around it do not. Spanish "tu" has no gender and stays in the
  sentence.
- **The Spanish is Latin American**: Configuración (the iOS Settings app's
  name there), presionado, confía, agregar, corno francés. A reviewer reading
  as a band student caught Spain's words in the first draft.
- **Note names are data** (`Model/NoteNames.swift`). The fingering
  derivation, the drill's answer check, the saved range and the chart reader
  all compare "Bb4"; only the screen shows "Si♭4". The octave count was
  measured, not assumed: Spanish in the Americas calls middle C Do4 (the
  scientific index; es.wikipedia "Índice acústico científico"), French calls
  it Do3 (the Franco-Belgian index). The Note names setting is under the
  practice range, stored as `mello-note-names`, and defaults by language.

## Submitting to the App Store

The archive-and-upload half is `scripts/testflight.sh`. The submit half is not, and it
has a trap in it.

**Field-by-field preflight lies. A dry-run review submission does not.** Reading the
version record attribute by attribute reported everything filled in, and Apple still
refused the submission on four counts. The one that a field read can never catch is
pricing: with no price schedule the app is simply not submittable, and there is no
empty field anywhere to notice, because the resource does not exist until you create it.

So the only honest preflight is to ask Apple:

```sh
# create a submission, try to add the version, read the errors, then clean up
python3 scripts/asc.py post /v1/reviewSubmissions \
  '{"data":{"type":"reviewSubmissions","attributes":{"platform":"IOS"},
    "relationships":{"app":{"data":{"type":"apps","id":"6802899812"}}}}}'
python3 scripts/asc.py post /v1/reviewSubmissionItems \
  '{"data":{"type":"reviewSubmissionItems","relationships":{
    "reviewSubmission":{"data":{"type":"reviewSubmissions","id":"<SID>"}},
    "appStoreVersion":{"data":{"type":"appStoreVersions","id":"<VID>"}}}}}'
```

A 409 on the second call carries `meta.associatedErrors`, which names every blocker at
once. That single call found all four of these, on an app record that every other check
called complete:

| blocker | fix |
| --- | --- |
| `contentRightsDeclaration` missing | `PATCH /v1/apps/{id}` -> `DOES_NOT_USE_THIRD_PARTY_CONTENT` |
| `copyright` missing | `PATCH /v1/appStoreVersions/{id}` -> `2026 Massfeller LLC` |
| `APP_PRICING_REQUIRED` | `POST /v1/appPriceSchedules`, free price point, base territory USA |
| `APP_DATA_USAGES_REQUIRED` | web UI only, see below |

**`reviewSubmissions` has no DELETE.** Allowed operations are CREATE, GET, UPDATE. A
cleanup `DELETE` fails with 403 and, if its return value is not checked, leaves an empty
draft submission on the account every time the dry run is used. `PATCH {canceled: true}`
does not work either: an unsubmitted draft returns 409. The only way to remove one is
App Store Connect -> the version page -> Draft Submissions -> Delete Submission.

**App Privacy cannot be set from the API at all.** `/v1/appDataUsages`,
`/v1/appDataUsageCategories`, `/v1/appDataUsageDataProtections` and both spellings of the
publish-state relationship all return `PATH_ERROR`, meaning the path does not exist rather
than that the record is empty. It is App Store Connect -> App Privacy -> Get Started ->
"No, we do not collect data from this app" -> **Publish**. Saving is not enough, the
blocker asks for *published* answers. Our answer is the true one and is asserted by the
build: `testflight.sh` fails the upload if any networking symbol appears in the binary.

Submitting, once the dry run comes back clean, is `PATCH /v1/reviewSubmissions/{id}`
with `{"submitted": true}`. Release type on 2.0 is AFTER_APPROVAL, read back from App
Store Connect on 2026-10-22: approval puts it on the store with nobody pressing a
button. This file said MANUAL until then, which was never checked against the record.
Being findable is the point of #7, so it stays. To hold a release instead, PATCH
`releaseType` to `MANUAL` on the version before review finishes.

### Getting a build to a TestFlight tester

The version has to exist in App Store Connect first, or `testflight.sh` stops at step
1 (2.6 did, 2026-12-30). `POST /v1/appStoreVersions` with the `versionString` and
`releaseType` `AFTER_APPROVAL` makes a private draft and submits nothing.

`scripts/testflight.sh` only uploads. A build nobody was given is a build
nobody sees: the one group, "Preview", is internal and does NOT get every
build on its own (`hasAccessToAllBuilds` is false). After the upload reports
`VALID`:

```sh
# give the group the build
python3 scripts/asc.py post /v1/builds/<BUILD>/relationships/betaGroups \
  '{"data":[{"type":"betaGroups","id":"<GROUP>"}]}'
# what the tester reads under "What to Test"
python3 scripts/asc.py patch /v1/betaBuildLocalizations/<LOC> \
  '{"data":{"type":"betaBuildLocalizations","id":"<LOC>","attributes":{"whatsNew":"..."}}}'
# send, or send again, the invitation email
python3 scripts/asc.py post /v1/betaTesterInvitations \
  '{"data":{"type":"betaTesterInvitations","relationships":{
    "betaTester":{"data":{"type":"betaTesters","id":"<TESTER>"}},
    "app":{"data":{"type":"apps","id":"6802899812"}}}}}'
```

The ids come from `/v1/betaGroups?filter[app]=6802899812`,
`/v1/betaTesters?filter[apps]=6802899812` and
`/v1/builds/<BUILD>/betaBuildLocalizations`. The first call answers with an
empty body when it works; read `/v1/betaGroups/<GROUP>/builds` back to be
sure. An internal group needs no beta review. A build uploaded while a
version is waiting for App Review does not touch the submission: the build
under review stays the one that was attached to it.

Build 5 went to the Preview group this way on 2026-10-13, with the tuner in
it.
Build 6 followed on 2026-10-19 with the card view and printed lyre cards
(#43), the printed tempos (#41), the reader fixes (#39) and the tuner fix
(#37).
Build 7 (version 2.1, #51) followed on 2026-10-25 with repeats and endings
(#46), picture charts (#49) and the card view drawing its music at all: every
card opened blank in the simulator, on drawing code unchanged since build 6,
and no test looked at the pixels. `CardStripsTests` now counts the ink.
Build 8 (version 2.2, #55) followed on 2026-10-26 with hand claps (#53), was
approved the same day and went on sale at 16:53Z.
Build 9 (version 2.3, #63) followed on 2026-10-28 with D.S., D.C. and codas
(#48), and went to App Review the same day. Its screenshots were not retaken:
the one line #48 changed is under the chart's name on the bars screen, and
none of the six shows that screen.
Build 10 (still 2.3, #70) replaced it in the queue three hours later, with
text that follows the phone's size (#66), Spanish and French (#67) and the
jumps a page prints but the app skips said on screen (#64). Build 9 had not
been opened by a reviewer.
Builds 11 and 12 (version 2.4) went to the Preview group on 2026-12-14 and
2026-12-16: a photo of the page read on the phone (#100), then the photo
made level (#106), with the tuba, the bass clef euphonium and bass clef
charts (#72, #73) that had been waiting since 2.3. Build 12 went to App
Review on 2026-12-21 (submission `f65e3a78`) and was approved and
released on 2026-12-23 at 08:58Z. The
description, keywords, promotional text and What's New changed in all five
locales, because the listing said a photo is not read and named four horns;
the review notes gained "NEW IN 2.4: A PHOTO OF THE PAGE". The screenshots
were not retaken and none shows a photo or a tuba (#101).

**2.6 (build 14)** carries the twelve keys and the chromatic lines (#93), loop and
tap and hold on a scale's notes (#110), sharps drawn as sharps (#90), a screen that
stays on while a chart is open (#111) and the rating
box (#101, `ReviewPrompt`). Apple shows that box at most three times a year, never
says whether it did, and shows nothing at all in a TestFlight build, so "it did not
come up" on a phone is not a bug report until the store build is out.
Build 15 adds the polish found by looking at every screen on 2026-12-31:

- **Metronome** (#114): "Tap tempo" (`Audio/TapTempo.swift`, the average of up to
  six taps; a two second gap or a gap 30 percent off the ones before starts
  over), steps of one that run while held, and the tempo and meter kept.
- **Timer and log** (#113): a run is kept (`mello-timer-banked`,
  `mello-timer-started`), so an app iOS dropped comes back to the time; one left
  going over four hours is dropped. Clear Log asks. "Last 7 days" over the list.
- **Drill** (#115): the staff first, answers in even columns, the right one green
  and a wrong tap red. A range moved on the Trainer replaces a question it no
  longer holds.
- **Launch** (#116): `UILaunchScreen` in `Info.plist` names `LaunchBackground`.
  The generated launch screen was an empty dictionary, which iOS draws white.

**2.5 (build 13) is the store screenshots and a share card** (#101).
Submitted on 2026-12-23 (submission `66104bf8`), released the same day at 21:30Z.
Screenshots of a released version are locked, so new ones need a new version
and a new version needs a build. Six portrait shots with a headline each, in
English, Spanish and French, replaced a set that led with one sideways screen
and no words. "Tell your section" on the Trainer shares a line of TEXT with the
store link in it and not a URL, because the share sheet fetches a URL's
preview over the network and this app makes no requests.

**Remaking the store shots** is three commands, on an iPhone 17 Pro Max
simulator with a debug build installed from anywhere:

```
bash ios/scripts/store-shots.sh <udid> <Mellophone.app> <captures>
python3 ios/scripts/compose-store-shots.py <captures> <composed>
python3 ios/scripts/upload-store-shots.py <appStoreVersion id> <composed>
```

The first drives the six screens with the launch arguments and waits for each
to be drawn and still. Shot 1 is a real read of `photo-band-room-march.png` by
the app's own reader. The second holds the headlines. The third swaps the sets
in all five locales without ever leaving one empty. Look at every picture
before the third: a headline has to say what its picture shows. Delete the Pro
Max simulator afterwards. A brand new simulator takes about ten minutes to
settle, with the load average in the hundreds.

**Replacing a build that is waiting for review.** `PATCH
/v1/reviewSubmissions/{id}` with `{"canceled": true}` works on a submission in
`WAITING_FOR_REVIEW` (it answers `CANCELING` and the version goes to
`DEVELOPER_REJECTED`), unlike an unsubmitted draft. The version is then
editable: attach the new build, change the text, and send a NEW submission
through the dry run. A new version cannot be created while one is in review,
so this is the only way to get a second build out before the first is
approved.

**Listing a new language.** Each locale is an `appStoreVersionLocalization`
(description, keywords, promotional text, What's New, URLs) and an
`appInfoLocalization` (name, subtitle, privacy URL). Creating the first makes
Apple create the second, so a POST of it answers 409 DUPLICATE: read what
exists and PATCH it. Each locale needs its own `APP_IPHONE_67` screenshot set,
or the English shots are shown. The description refuses ♭ ("can't contain the
following character(s)"), so a key is spelled "Si bemol" there, and it is
held to 4000 characters, which a translation of a full English description
overruns. Spanish goes to es-MX and es-ES, French to fr-FR and fr-CA, one
text each: no "camión", no "preparatoria", no "atinarle".

**App Store Connect answers 500 and times out** on a run of many calls. Retry
the call; the operation it reported as failed may already have happened (a
DELETE that timed out had gone through).

**The store shots are taken in each language** on the iPhone 17 Pro Max
(`-AppleLanguages (es) -AppleLocale es_MX`), the same six screens. Look at
the chart list first: a simulator that has been used for testing holds Sam's
charts, and one of them was on the Scales tab.

**A new version record does not carry everything over.** 2.2 was created with
`POST /v1/appStoreVersions` while 2.1 was on the store. The description and
all six screenshots came across from 2.1; the promotional text did NOT, and
came back `None`. Read every field of the new localization back before the
dry run, and set what is missing from the version before it. 2.3 dropped it
the same way, so expect it every time.

**Create the version record before `testflight.sh`.** Its preflight asks App
Store Connect for the `MARKETING_VERSION` and stops with "has no version" if the
record does not exist yet. Nothing is built or uploaded, so run it again once
`POST /v1/appStoreVersions` has answered.

**Apple adds age rating questions, and an unanswered one blocks the submit.**
The 2.3 dry run came back 409 on `socialMedia`, a question that was not on the
form when 2.2 went in and reads `None` on the live record too. It is answered
on the age rating declaration of the app info that is in
`PREPARE_FOR_SUBMISSION` (`GET /v1/apps/{id}/appInfos`, then
`/v1/appInfos/{id}/ageRatingDeclaration`), not on the version: a GET of
`/v1/ageRatingDeclarations/{version id}`, the path the error names, is a 403.
Our answer is false, because the app makes no network requests.

### What the 2.0 submission added to this (October 2026)

**Do the dry run on the submission you mean to send.** Create ONE review submission and
add the version to it. A 201 on the item is the clean preflight, and that same submission
is then the one that gets `{"submitted": true}`. Nothing is left behind to delete in the
web UI, which is where three empty drafts came from the first time.

**The version record is renamed, not replaced.** 1.1 was never released, so its record
became 2.0 with `PATCH /v1/appStoreVersions/{id}` and `{"versionString": "2.0"}`.
`MARKETING_VERSION` in `project.yml` has to say the same thing before the upload.

**Screenshots.**

- A set holds ten. Replacing six with six means upload four, wait for `COMPLETE`, delete
  the old six, upload the last two. Deleting first leaves the listing with none if an
  upload then fails.
- `xcrun simctl io <device> screenshot` writes a PNG with an alpha channel, and Apple
  fails any alpha during processing, after the upload has reported success. Flatten onto
  black first, and poll `assetDeliveryState`.
- The generated launch screen is white. On a slow machine a capture taken on a fixed
  delay is a white frame with a status bar on it. Measure the capture's brightness and
  wait for a dark one, then pull every image back from `imageAsset.templateUrl` and look
  at what Apple is actually holding.
- A landscape shot (2868x1320) goes into the same `APP_IPHONE_67` set as the
  portrait ones and processes to `COMPLETE`; 2.1 leads with the sideways card view.
  `simctl io screenshot` saves a landscape screen in the portrait frame, so rotate
  it 90 degrees before flattening. Shut the iPhone 17 down and boot the iPhone 17
  Pro Max for the 1320x2868 size, then swap back: one simulator at a time.
- The shots are taken from a debug build with the launch arguments in `CLAUDE.md`
  (`-openChart`, `-tapNote`, `-checkNote`, `-listenFake`), on a simulator with
  `simctl status_bar override`. They show the sample chart, because that is the only
  chart we own.

**A simulator that has been up for days can wedge the whole build.** `simctl` calls
hang, `xcodebuild test` sits at its first step, and its media analysis daemon holds a
core. `xcrun simctl shutdown all`, `xcrun simctl erase "iPhone 17"`, then
`build-for-testing` and `test-without-building` as two steps, got a full run through
on a machine that had stalled five in a row.

**Stacked pull requests after a fast-forward.** Pushing `main` forward marks only the
PR based on `main` as merged. For each of the others, push its BASE branch forward to
`main` as well, lowest first, and GitHub records it as merged instead of leaving it
open with nothing to merge.

## How the metronome works

`Audio/BeatSchedule.swift` holds the arithmetic and nothing else, so it can be
tested without a device, a session, or a speaker.

The failure being avoided is an accumulating cursor:

```
next = previous + period      // every rounding error is inherited, forever
```

At 44,100 Hz and 137 BPM a beat is 19,313.868… samples. Truncating loses about
0.87 samples per beat. `MellophoneTests/BeatScheduleTests` measures this: after
50,000 beats the accumulating version is off by more than nine tenths of a
second. Every beat is instead computed from a fixed anchor:

```
beat(i) = anchor + round(i * period)
```

which is never more than half a sample from ideal, about 10 µs at 48 kHz, at any
beat count.

`Audio/Metronome.swift` wraps that in an `AVAudioEngine`. The shape is:

- A `DispatchSourceTimer` wakes roughly every 40 ms and keeps 250 ms of clicks
  queued on an `AVAudioPlayerNode`, each with an explicit `AVAudioTime` sample
  position. **The scheduler is allowed to be late; the schedule is not.**
- The beat dots and the haptic are driven from the same audio clock, not from an
  independent UI timer, so the display cannot drift against the sound.
- Changing tempo re-anchors and flushes the queued buffers, carrying the current
  beat-in-measure across so a nudge mid-bar does not move the downbeat.
- Interruptions (a phone call), route loss (headphones pulled), and engine
  configuration changes (a Bluetooth route change moving the sample rate) each
  have an explicit handler.

`DriftReadout` in `Views/MetronomeView.swift` is a `#if DEBUG` panel that shows
beats sounded, audio-clock and wall-clock elapsed, their skew, and the worst
schedule error so far. It exists so the timing claim can be answered with a
measurement taken on the device instead of an assertion about the design.

## The note data is generated, not transcribed

`Mellophone/Model/NoteData.swift` is produced from `index.html` by
`scripts/sync-note-data.py`. Do not edit it by hand.

```sh
python3 ios/scripts/sync-note-data.py            # regenerate
python3 ios/scripts/sync-note-data.py --check    # fail if it drifted
```

Issue #2 asks for the tables to be "lifted, not retyped from memory". They are
not retyped at all. One wrong frequency or fingering is close to invisible in
review, being a single digit in a table of 37 rows, and completely wrong in the
hand, so the fix is to never transcribe it by hand in the first place. Run
`--check` before shipping to prove the Swift still matches the page.

## The fingering chart is derived, not remembered

Every three-valve brass instrument shares one chart relative to its own written
notes. The open notes are C4, G4, C5, E5, G5, C6, and everything else is the
nearest partial above it lowered by valves: 2 is one semitone, 1 is two, 1+2 is
three, 2+3 is four, 1+3 is five, 1+2+3 is six. Three valves reach six and no
further.

Seven rows disagreed with that once (#9). F#3, Gb3, G3 and Ab3 carried a
neighbouring note's fingering; C#4 and Db4 used the combination that is only
correct an octave higher; and F3 was in the table at all, despite needing seven
semitones. Published charts confirm all of it, including the subtlety that C# is
`1+2+3` low and `1+2` an octave up because they come off different partials.

That mattered more than a normal data bug: the drill prints the fingering as
CORRECTIVE feedback, so a wrong value actively teaches the wrong thing, and the
Same Fingering card groups by exact string equality on the fingering.

Two guards, because the table is fully derivable and should never again be a
list of remembered facts:

- `scripts/sync-note-data.py` derives the chart and REFUSES TO GENERATE if
  `index.html` disagrees, naming each offending row.
- `MellophoneTests/FingeringChartTests` asserts the same thing about the shipped
  data, pins the six rows that were wrong by name, and checks the table against a
  published trumpet chart.

## Range

(The tuba's span is E1 to F4 and the bass clef euphonium's E2 to Bb4, each off
its published chart, with working ranges Bb1 to F3 and Bb2 to F4: #72, below.)

Written F#3 to C6 is the instrument's span, and it is what is expected of a
**drum corps lead player**. Players on the range:

> "F# below the staff is the lowest the mello can play."
>
> "the usable range stops around a C above the staff... Even then, above the
> staff can be iffy."

The treble staff tops out at F5, so "above the staff" is G5 upward. The chart
covers everything, but the practice range DEFAULTS to **C4 to G5**, which is
where a high school player actually lives. Widening it is one tap away.

## Four instruments, two differences

`Model/Instrument.swift`. Most of the app was already instrument-agnostic
without anyone intending it: the staff, the reading drill, the metronome and the
timer all depend on written pitch. Only two things differ per instrument, plus
what an imported chart sounds like (see "A chart sounds like the horn" below).

**Fingerings.** A mellophone and a trumpet sit in the same place in the harmonic
series relative to their written notes, so they share a chart. A French horn's F
side sits an OCTAVE LOWER, which packs more partials into the staff and gives it
many more open notes:

| | open written notes |
|---|---|
| Mellophone, trumpet, euphonium (treble clef) | C4, G4, C5, E5, G5, C6 |
| French horn, F side | G3, C4, E4, G4, C5, D5, E5, G5, C6 |
| Euphonium, bass clef (concert pitch, #72) | Bb2, F3, Bb3, D4, F4, Bb4 |
| Tuba and sousaphone (concert pitch, #72) | Bb1, F2, Bb2, D3, F3, Bb3, D4, F4 |

Written E4 is open on a horn and `1+2` on the other two. Written D5 is open on a
horn and `1`.

**Concert keys.** Written F is concert Bb on an F instrument and concert Eb on a
Bb trumpet. The written half of a scale's name is the fact; the concert half is
computed from it. Lip slurs and long tones are exercises rather than keys and
pass through untouched.

Fingerings are DERIVED from each instrument's partials rather than stored, for
the reason in the section above: a table of remembered facts is the wrong shape
for something this mechanical. `InstrumentTests` checks the derivation against
the published trumpet chart, against the published Single F Horn chart (Stewart
Schlazer), and against the stored mellophone table, so the three cannot drift
apart.

**The euphonium is the treble clef one (#25).** A euphonium or marching baritone
part comes in two forms. "Baritone T.C." is read exactly like a trumpet part,
same valves note for note, and sounds a major ninth under the page: that is the
`euphonium` here, and it costs one row, the trumpet's partials with a
transposition of 14. A bass clef part is the same valves under different note
names on a different staff at concert pitch: that is `euphoniumBass` since #72,
below. The fingerings are pinned against the Mouthpiece Express
*Euphonium, Baritone, Valve Trombone Basic Fingering Chart*, rendered and read
on 2026-10-10. That chart is printed in bass clef at concert pitch, E2 to Bb4,
so the test reads each of its 31 notes a major ninth up and asks for the same
fingering; all 31 agree, and they cover every note in the app's table. A
control reads the chart an octave up instead and requires most of it to
disagree. The four valve line in the caveat (4 for 1+3, 2+4 for 1+2+3) is how
the fourth valve is built, a perfect fourth, and is NOT pinned to a chart.

So is the Same Fingering card's grouping: `Note.sameFingering(on:)` lives in
`Model/Instrument.swift` next to the derivation it depends on, and the Trainer
calls it rather than carrying its own copy. `Note` itself knows nothing about
instruments. It briefly had a `sameFingering` that filtered the stored mellophone
column, which was unused, instrument-blind, and covered by a test that no longer
touched the card it was named after (#13).

Known gaps, stated in the app rather than left to be discovered: the horn's Bb
side is different, and the horn plays lower than this chart goes because the
note table was built around the mellophone's floor of F#3.

## Historical: this app was mellophone and trumpet only

Mellophone and trumpet share the chart above, so a trumpet player can read their
own part against it. Their scale LABELS differ though: written F is concert Bb on
an F instrument and concert Eb on trumpet (#10).

**French horn does not share it.** Its F side sits an octave lower in the
harmonic series, so it has far more open notes in the staff: G3, C4, E4, G4, C5,
D5, E5, G5, C6 are all open on horn. Written E4 is open on horn and `1+2` here.
A horn player can use the staff reading, the drill, the scales and the metronome,
but not the fingering chart, the Same Fingering card, or the valve diagram.

## The staff

`Views/StaffView.swift` draws in the same coordinate space as the web version's
SVG, five lines at y = 60, 80, 100, 120, 140 (F5 D5 B4 G4 E4), with two
differences.

**The conversion is `staffPosition + 20`, not `staffPos * 0.5 + 30`.** The web
version halves the scale, so no line note lands on its line and the whole range
collapses into the top half of the staff. That is issue #8, a real bug in the
live web app that this port found. It is the one place the native app is
deliberately not faithful to the spec, because a note-reading drill that draws
the wrong note teaches the wrong thing. `StaffGeometryTests` pins the five line
notes to their lines and explicitly asserts the web formula is NOT in use, so
nobody restores fidelity by accident.

**The canvas is 230 tall and there are three ledger lines below**, not two. F3
is the bottom of the written range and sits at y = 200, which the web version's
200-tall space could never have shown.

### Nothing on the staff depends on a font

The clef and both accidentals are vector paths.

- **The treble clef has to be.** No font shipped with iOS covers U+1D11E, the
  MUSICAL SYMBOL G CLEF. Checked against all 264 font files in the iOS 26.5
  runtime: zero hits. It would render as an empty box on a phone. Desktop
  browsers have a fallback that covers it, which is why the web version got away
  with setting it as text for as long as it did.

  It is **filled artwork, not a stroke** (#14). It began as a hand-drawn
  centreline stroked at a constant width, which reads as a squiggle: a real
  clef's weight swells and tapers and a constant-width stroke cannot. Both
  products now draw the same paths, from `scripts/treble-clef.svg` via
  `scripts/make-treble-clef.py`, which writes `Views/TrebleClef.swift` and takes
  `--check` to fail if the two have drifted. Placement is measured, not
  eyeballed: the source glyph is 276.164 square with its spiral at (148, 172),
  scaled to 135 units (6.75 staff spaces) and translated so that spiral lands on
  the G4 line at y = 120. A clef whose spiral is not on the G line is decoration.
- **The sharp and flat did not have to be, and are anyway.** Both are in the
  Basic Multilingual Plane and iOS does carry them, but not in the same faces:
  25 fonts have U+266F and only 13 have U+266D. Times New Roman is a concrete
  example with the sharp and without the flat. Asking for a serif glyph and
  letting CoreText fall back risks drawing the two accidentals in two different
  typefaces on the same staff.

## Scales play as one buffer

The web version fires a `setTimeout` per note, so every note inherits the
timer's jitter and the run wobbles. `Audio/ScalePlayer.swift` renders the WHOLE
SCALE into one buffer with each note at an exact sample offset and hands it over
in a single call. The spacing is then a property of the buffer rather than of
anything that has to wake up on time, so it cannot wobble.

Notes are summed rather than overwritten where they overlap, because at the
fastest speed a note's release is still sounding when the next begins and
overwriting would chop it off mid-decay. The buffer is scaled back if the sum
pushes past full scale; clipping a scale run is far more audible than it being
slightly quieter.

**Looped, the run is padded to a whole interval per note** (#110). A run ends when
its last note does, a tenth of a note before the next would start, so looped as it
was every time round would come in early. `ScalePlayer.padded` adds the silence and
the buffer is scheduled with `.loops`; the highlight is the same clock, modulo the
note count. Each run has a number, because a stopped run's buffer calls back on the
main queue after the next one may have started.

**Twenty-three lines since #93**, in three parts (`ScaleGroup`). The detail still
opens under the row, and a tap scrolls the row to the top, because the detail that
closes above it is taller than a phone. A tap on a note sounds it at the scale's own
(written) pitch; a hold opens the note check, which listens for what the horn
SOUNDS, as it does everywhere. A lip slur's notes can only be tapped: the check
shows the chart's valves and the slur holds others.

## Charts play a few bars at a time

A student can bring in the PDF of their own part (Scales tab, "Your Charts"),
and hear it. The reader that turns the PDF into a `Score` is described in
`docs/superpowers/specs/2026-09-06-score-import-design.md`. This section is
about what happens after it.

**`Audio/PartTimeline.swift` is arithmetic and nothing else.** A score, one line
of it, a range of bars and a tempo go in; entries in seconds come out. No audio
and no clock, so "which note is sounding at second 41.3 of bars 12 to 20 on the
bottom line at 84" is a unit test (`PartTimelineTests`).

**`Audio/PartPlayer.swift` puts buffers end to end.** A scale is ten seconds and
renders as one buffer. A four page chart at a slow tempo is ten minutes, over a
hundred megabytes that way, so the timeline is cut into chunks of at least three
seconds ON BAR LINES and each is rendered while the ones before it sound. They
are queued with `at: nil`, two deep, so each buffer's length places the next.
That is the metronome's rule and it is here for the metronome's reason: nothing
is scheduled against the player's clock, so a stalled clock cannot stop the
music being queued.

Three things in there that look like they could be simpler and cannot:

- **Chunk boundaries are rounded from their own position**, never summed from
  the lengths before them. That is `BeatSchedule`'s rule. A sum of rounded bar
  lengths wanders, and over 256 bars the highlight would slide off the sound.
- **`ToneSequence.render` takes an exact frame count**, and returns silence for
  a chunk with no notes in it. Returning nil for "no events" was right for a
  scale and would drop every bar of rest from a part, pulling the rest of it
  early.
- **`stop()` waits for a render in flight** before flushing the player. Without
  the wait the render can finish after the flush and leave its buffer queued on
  a stopped player, where it plays in front of the next count-in.

**The mixer and the wavetable build use Accelerate**, and the reason is the
debug build, which is what `scripts/run-device.sh` installs. Pressing Play on a
real chart in the simulator took about 1.5 s to ready the first bars. Two causes,
measured separately: `ToneSequence` cleared, summed, peak-scanned and scaled with
plain loops (about 0.9 s once those were on vDSP), and `SawtoothTable` built each
table with 2048 x harmonics calls to `sin()`, 143 ms a table, several tables
needed cold (about 0.35 s once that was on vForce). The player logs both halves
of the wait on every Play in debug, `engine N ms, first bars N ms`, because a
cold engine and a slow render look the same from outside.

**A tempo number counts the pulse, not the bottom number.** `Pulse` gives a
quarter in 4/4, a half in 2/2 and a DOTTED quarter in 6/8, because a 6/8 march
marked 120 is felt in two. The screen says what the number counts. Since #41
the number starts at the page's tempo when the chart prints one; see "The
page's tempo" below.

**A chart opens at the first bar with a note in it, and a rest is counted out
loud.** Both came from the first listen on a phone (2026-10-10). Sam's opener
sits out fifteen bars, so starting at bar 1 was 36 seconds of silence after the
count-in, on a still screen, and read as the app having broken. Now the range
starts where the player comes in and a gold line says so; "Whole part" goes
back to bar 1. Through a whole bar of rest the pinned card shows the beat, 1 to
4, with "rest, bar 4 of 15" under it. The beat comes from
`PartTimeline.beat(at:)` off the audio clock and is counted from the bar line,
so a short bar does not put every later count out of step. A time that lands
exactly on a beat can divide out to 1.9999999999999998 (72 bpm, bar 2), which
is what the small nudge in that function is for and why its test runs at 72.

**A part is phrases, not a row of separate notes** (2026-10-10, from the same
first listen: "extremely choppy and gated from note to note"). The scale
renderer gives every note 100 ms of fade to silence and 40 ms of fade back in,
and the part player clipped each note short on top of that. At 120 an eighth
note is 250 ms, so more than half of every one was fade. Measured on the
authored fixture, the sound was below half its held level for **100 ms** at
every join. Now it is **10 to 14 ms**, which is a tongue and not a gate.

- `PartTimeline.phrased` marks each note `tonguedIn` and `carriesOn`: two notes
  are one phrase when the second starts where the first ends, and a rest or the
  end of the range is a breath. It is decided there and carried on the note
  because a part is rendered a few bars at a time and the renderer cannot see
  the buffer before its own.
- `TonePlayer.render` takes an `Articulation`. A note that carries on is held
  for all of its written length and closes in its last 20 ms; a note tongued in
  rises in 10 ms to a small bump and opens its filter less far than the first
  note after a breath. `Articulation.separate` is the default and is the old
  path untouched, so scales and tapped notes render what they always did.
- **No slide between notes.** A valved horn does not glide; the pitch is on the
  next note within a few milliseconds. What it does do is ARRIVE: each note
  opens a few cents under (18 after a breath, 6 when tongued) and is home
  inside 80 ms. After that it is exactly on pitch. There is no drift and no
  vibrato on purpose, because a student tunes their ear to this.
- **Slurs are not read**, so every note in a phrase is tongued.

**A room** (`PartRoom`: Dry, Room, Hall; `mello-part-room`, default Room).
`AVAudioUnitReverb` between the part's player and the mixer, changed live from
the Sound chips. Dry BYPASSES the unit, so the test that compares the engine's
output with the rendered samples still holds to 1%. Two things were learned
from the real engine, both now pinned by `PartPlayerTests`:

- The reverb will not initialise with a mono OUTPUT (error -10868). Mono in,
  stereo out.
- **The main mixer must exist before the engine starts.** `AudioEngineHost`
  used to start the engine and let the mixer be made on first use, which works
  for a player wired straight into it. A chain wired into a mixer made late
  connects without complaint and then raises "player started when in a
  disconnected state" on play. Reproduced on a bare engine outside the app:
  every order of connecting failed, and only making the mixer first, or
  restarting the engine, fixed it.

**Tap a note to hear it** (2026-10-10, from Ryan trying to play a part off the
phone: there was no way to spot check one pitch). A tap sounds that note for
1.2 s and leaves it on the pinned staff with its valves, outlined in the list,
until the passage is played or its start is moved. It goes through the part's
own player (`PartPlayer.sound`), so it comes out of the same room, and a tap in
the middle of a run stops the run instead of sounding over it. The price is the
old gesture: a tap anywhere on a bar used to move the start of the range, and
now only the bar NUMBER does, drawn as a key so it reads as one. The space
between two notes swallows a tap on purpose. A range that moves because a thumb
missed a note by four points is worse than a tap that does nothing.

**Hold a note to check yourself against it** (#22, 2026-10-10, the second half
of the same request). A sheet with the note on the staff and its valves, a
button that plays it, and the microphone listening to the horn: the screen
names what it hears, says how many cents out it is and which way, and ticks
the note once it has been HELD in tune for about 0.6 s: two readings while the
listener decides the sound is a note at all (#34), and four more in tune.

- **Transposition is the whole risk.** Everywhere else a written C5 is 523 Hz,
  because nothing else ever had to agree with a real instrument. A mellophone
  playing C5 puts concert F4, 349 Hz, into the microphone. `NoteCheck` compares
  against the SOUNDING pitch (`Instrument.transpositionSemitones`), and "Hear
  it" on that screen plays the sounding pitch too, since that is the sound to
  match, and says under the button which concert note that is. Since #24 the
  note tapped in the list and the part itself play that same pitch, through
  the one function `Instrument.sounding`. `NoteCheckTests` pins this against
  published frequencies and shows a written 523 Hz being judged a wrong note.
- **A wrong note is named, and the valves are judged separately.** Past half a
  semitone the screen says which written note it was. If that note takes the
  same fingering it says "Right valves, wrong note", which is the brass miss a
  student cannot find by looking at their fingers.
- **In tune is 20 cents either way**, not 5. The phone knows nothing about the
  tuning slide and this is a student checking they have the right note.
- **The detector is the one from the tests.** `Pitch` (YIN) moved from
  `ScalePitchTests` into the app, so the detector that ships is the one that
  was calibrated. It gained a `doubt` limit, strict for a microphone (0.25) and
  loose for the tests (0.5), because most of what a microphone hears is not a
  note. Its range was extended down to 70 Hz and calibrated there first.
- **The session changes category for the life of the sheet.**
  `AudioSessionController` has a `Mode`: `.playback` as always, `.listening`
  as `.playAndRecord` with `defaultToSpeaker` and `allowBluetoothA2DP`. Players
  call `activate()` on every sound and it sets up for the CURRENT mode, so the
  reference tone does not put the session back and switch the microphone off.
  Leaving sets `.playback` with no options again at once. The metronome is
  stopped when the sheet opens: a click in the room is a pitch to a microphone.
- **`PitchListener` has its own engine, input only.** It never asks the shared
  engine for its input node, which would mean rebuilding that engine under the
  metronome.
- **It goes deaf while the app plays** (`cover(for:)`). The speaker is two
  centimetres from the microphone, and the reference tone is the target pitch.
  A reading already in flight when the tone starts is dropped as well; a test
  caught one sitting on the screen for the whole tone.
- **The scope is smoothed, and that was decided by looking.** Drawn raw through
  a real microphone the wave was a scribble with thirty peaks over a sine with
  six. It is averaged over half its own period, twice, which leaves close to
  the fundamental alone, and drawn across six cycles OF THE TARGET from the
  point its fundamental rises through zero. On pitch it lies on the gold line;
  flat it is stretched and falls behind; sharp it runs ahead.

What was checked and how. `NoteCheckTests` and `PitchAnalysisTests` run the
shipping detector on the app's own rendered tone at the sounding pitch of every
note on every instrument (worst error 0.015 cents), with a control that a
semitone out is caught for every note, and on silence and white noise. The
verdict and wording tests feed numbers in. `ListeningSessionTests` switches the
simulator's real session there and back, and drives the listener with a debug
stand-in for the microphone (`-listenFake <Hz>`), which exercises everything
after the microphone and not the microphone. Beyond the tests, the real input
path was run once in the simulator, which uses the Mac's microphone: a 277.18
Hz tone played from the Mac's speakers was heard as 277.2 Hz and confirmed, a
272 Hz tone as 33 cents flat, and the quiet room as nothing.

**The tuba and the bass clef euphonium (#72).** Both read bass clef at concert
pitch, so the page is the sound (`transpositionSemitones` 0). What it took:

- **The note table grew down to E1.** Thirty rows, E1 to F3, which no treble
  horn plays and which store `""` in the mellophone column. Everything a
  student picks from or is drilled on is the horn's slice (`Instrument.notes`,
  `selectable`, `range(from:to:)`), so the mellophone's lists are exactly the
  31 notes they were, and a test says so.
- **Fingerings** from the Mouthpiece Express *4 Valve & 3 Valve BBb Tuba,
  Euphonium & Sousaphone* chart, rendered and read circle by circle on
  2026-11-03: all 53 spellings, E1 to F4, from the open notes Bb1 F2 Bb2 D3 F3
  Bb3 D4 F4. C4 is 1 on that chart, so the 9th partial is left out the way the
  trumpet's 7th is. The control is the chart read a semitone out (an octave out
  agrees on 29 of 53, the series repeating by octaves).
- **A bass staff** on the same five lines, every note 12 steps higher, four
  ledger lines each side (`StaffGeometry.layout(.bass)`), and Bravura's F clef
  placed by measurement (`scripts/make-bass-clef.py`).
- **Exercises on the horn's page.** The stored scales are the treble horns'
  written notes; `Scale.notes(on:)` moves them 26 semitones down for a tuba and
  14 for the euphonium, spelled by the interval, so a lip slur is still the
  open series and a scale is named by its concert key alone ("Concert Eb").
- **Pitch.** At the old 50 Hz floor the tuba's E1 was not heard and F1 came
  back as 49 Hz, the floor itself. At 36 Hz every note of every horn comes back
  within 0.02 cents, and the tuba's with its first seven harmonics filtered off
  within 0.03. The scope drew nothing for E1 or F1 in 8192 samples and draws
  them on target in 16384.
- **Sound.** On the speaker test the tuba's quietest note sat 40.2 dB under its
  loudest as the plain tone and 10.4 dB with the filter held open, so a bass
  horn's notes are played with it open everywhere (`Instrument.brightnessFloor`).
- **Not verified:** a tuba, any tuba. A Bb1 at 58 Hz sits on the US mains hum,
  60 Hz; `quietest` and `HeldPitch` stand between them as for every horn, and
  that has not met a tuba or a tuba player's room. Charts in bass clef are read
  since #73: see "A part in bass clef" below.

**The low end, for the euphonium (#25).** Its bottom note sounds E2, 82 Hz, a
fifth under anything the detector had been asked for, so three things were
measured before it was offered. The detector's floor moved from 70 to 50 Hz, so
the pedal Bb under the horn (58 Hz) is named and not met with an empty screen;
every semitone from there to G6 comes back within 3 cents at 44.1 and 48 kHz.
A phone's microphone hears almost nothing that low, so the same sweep was run
with everything under 300 Hz filtered off and the fundamental shown to be gone:
the notes are still named, because YIN measures how often the wave repeats and
overtones alone repeat at the fundamental. And the scope drew nothing for the
bottom three notes, because six cycles of a low E are longer than the 4096
samples the pitch is measured on; the listener now keeps 8192 for the picture
(`PitchListener.scopeWindow`) and still measures on the newest 4096. The
filter in that test is a guess at a phone and not a measurement of one.

The speaker has the same problem the other way round, and the plan for #25
missed it until a test failed. The app's tone is a sawtooth through a lowpass
that settles at one and a half times the note, so a low E keeps its second
harmonic 11 dB down and its fourth 30, and a phone's speaker makes very little
under about 300 Hz: "Hear it" would have played the right note where nobody
could hear it. Measured as the energy left above 300 Hz, the quietest reference
note sat 26.8 dB under the loudest on a euphonium and 20.1 dB on a mellophone
or a horn, which means this was already true of the bottom of the mellophone
in #22. The note check now holds that filter open to 700 Hz
(`NoteCheck.referenceBrightnessFloor`, `TonePlayer.render(brightnessFloor:)`),
which brings every horn inside 8.6 dB. Nothing else in the app passes a floor,
and a test holds `render` to the same samples as before when none is given.
This is a measurement of the signal. Nobody has listened to it on a phone.

Lowering the floor was also checked for what it costs in a noisy room, since a
lower floor gives the detector more wrong octaves to fall into. With white
noise or a low hum up to 5 dB under the note, 50 Hz and 70 Hz give the same
answers (252 right of 258 either way, the 6 misses being an octave down). They
part only when the noise is as loud as the note, where neither is usable.

**Heard on a phone, once.** On 2026-10-11 Ryan ran a debug build of `0e91848`
on his iPhone, held a note in the sample chart, and played two notes on a horn
he had not played before. The note check called both. That is one player, one
horn and one room, and it is the only time this has heard a brass instrument.

**Still not verified:** a student's unsteady note, a band room, a euphonium.
And on a phone: whether "Hear it" comes out of the speaker with the session set
to record, and whether playback is normal again after the sheet closes. Nobody
has reported either one yet.

**Sounded by ear** (`PartPlaybackTests`), the same way the scales are. The
fixture PDF goes through the real reader, the chunks are rendered and joined
exactly as the player queues them, and the YIN detector names the note at each
position the timeline claims one. A control plays bars 3 and 4 and listens for
bars 1 and 2, and has to hear all eight notes as wrong.

**And recorded off the real engine** (`PartPlayerTests`). One test taps the
engine's mixer while the real `PartPlayer` plays in real time, then checks the
ten second recording two ways. It is compared sample for sample with the
count-in and the chunks laid end to end, which has to explain it to within 1%,
and the YIN detector names every note against the note table. The first proves
the schedule and the second proves the notes; either alone can be fooled. This
is the test that notices a late chunk, a hole at a seam, or a player that says
it is playing and is silent. It was watched failing: with each scheduled click
shortened by 50 samples, 4.5 ms in all, the mismatch went from under 1% to 468%.

It has already earned its keep. `PartPlayer` used to detach its node in
`deinit`, so a player per opened chart would not pile nodes up on the shared
engine. Every state-only test passed. This one raised an AVFoundation exception:
taking a node off the RUNNING engine left the next player's node outside the
output chain. Hence one `PartPlayer`, owned by the charts card.

What the tests are NOT. The timeline and bar-list tests run on scores built by
hand, which proves the arithmetic and not the reading. Sam's real charts are in
no automated test, because they cannot be committed; they were opened and played
in the simulator and looked at. Nothing automated touches the file picker,
OneDrive, a locked screen or a speaker.

**Charts are copied into Application Support/Charts** (`Model/ChartLibrary`).
The file picker returns a security-scoped OneDrive address that does not survive
a relaunch, and a part gets opened daily for weeks, often with no signal. A
chart that turns out to be unreadable is removed again straight away. Nothing in
that folder shipped with the app.

**Not verified by listening on a phone yet.** Everything above is tests plus the
simulator, which shows the highlight following and logs what was scheduled, and
cannot tell you how it sounds on a speaker or what happens when the screen
locks mid-part.

**The screen stays on, and a stall is repaired** (#111). `ScreenAwake` holds the
screen while a chart or the note check is open and while a scale plays, because a
phone locks 30 seconds after the last touch and a horn takes both hands. A hold runs
out after 20 minutes with nothing happening; a playing chart renews it every bar. The
metronome does not hold it: that one is made for a pocket. For a phone locked by hand,
`PartPlayer.hasStalled` watches the only honest signal, the player's own clock, and
after a second of it standing still rebuilds the graph the way the metronome does and
goes on from the start of the bars it stopped in. Three rebuilds with no progress
stops the part. A test pauses the engine under a run to prove the repair; what a
locked phone really does to a part has not been seen. Logs `[AWAKE]` and
`[PART] STALLED`.

Debug launch arguments, in the pattern of `-startScale`:

    xcrun simctl launch booted com.massfeller.mellophone \
      -startTab scales -openChart /path/to/chart.pdf -partFrom 16 -autoPlayPart YES

`-tapNote 6` taps the sixth note in the list, which is the only way to see a
tapped note in the simulator from a script. `-checkNote 6` holds it, which
opens the note check, and `-listenFake 277.18` makes that screen hear a steady
tone at that pitch in place of the microphone. Without `-listenFake` the
simulator listens through the Mac's own microphone, once it has been allowed:

    xcrun simctl privacy booted grant microphone com.massfeller.mellophone

## Tuning the horn (#32)

Sam asked to be able to tune his instrument from the app. "Tune your horn"
sits under the instrument picker on the Trainer tab and opens the note check
on a tuning note.

- **It is the note check, not a second screen.** The app's promise is that the
  microphone is on in exactly one place. `NoteCheckView` now takes a list of
  targets, one for a note held in a chart and two for a horn's tuning notes,
  and `PitchListener` still has one caller. What differs is carried by
  `NoteCheck.Purpose`.
- **The director says the concert pitch and the screen says the horn's note.**
  `Instrument.tuningNotes`:

  | Horn | Concert F | Concert Bb |
  |---|---|---|
  | Mellophone, French horn | written C5, open | written F4, valve 1 |
  | Trumpet, euphonium (treble clef) | written G4, open | written C5, open |
  | Euphonium (bass clef) | F3, open | Bb3, open |
  | Tuba | F2, open | Bb2, open |

  The open C5 comes first on every horn, because the main slide is set by an
  open note: a note with a valve down is also tuned by that valve's slide.
- **Ten cents, not twenty.** The note check's question is "is this the right
  note" and it calls anything inside 20 cents right. A horn 15 cents out is the
  right note and needs its slide moved, so the tuner's band is 10 and the
  number of cents is on the screen the whole time. Not 5: the detector could
  support it, a student's held note cannot.
- **It says which way the slide goes.** Sharp is a horn that is too short, so
  the slide comes out; flat, it goes in. A test pins the two sentences so they
  cannot be swapped.
- **"Hear it" borrows a player** (`ReferenceTone`). The chart lends its
  `PartPlayer` and the Trainer its `TonePlayer`. A player is a node that stays
  on the shared engine for good, so one made per sheet would pile up.
- **The metronome is stopped on the way in**, as it is for the note check.

**Measured, before it was trusted.** The detector had only ever been asked for
"within 20 cents". Outside the suite, in a release build of `Pitch.swift` and
`PitchAnalysis.swift` on their own: every cent from 40 flat to 40 sharp, five
tones each with random overtone phases, at the four sounding pitches (F3
174.61, Bb3 233.08, F4 349.23, Bb4 466.16 Hz), at 44.1 and 48 kHz, clean, with
noise 26 dB down, and with noise and nothing under 300 Hz. 9,720 readings,
none without a pitch, worst error 0.09 cents. The suite repeats a cut of that
on every run (`testANoteAFewCentsOutIsReadToHalfACentAtEveryTuningPitch`, 272
tones, every fifth cent, worst 0.095 cents) and checks the verdict is the right
one each time.

**Hand-built input:** all of it. The tones are twelve steady overtones made in
the test, and the verdict and wording tests feed numbers straight in. They
prove the arithmetic and the detector's precision on a steady tone.

**It has tuned a real horn, once.** On 2026-10-13 Ryan tuned a trumpet with it
on his iPhone: concert Bb on the open C5 and concert F on the open G4. The
phone's own log has 27 notes confirmed in tune, between 9.8 cents low and 7.7
high, and the screen calling the G he fell onto while aiming at C5 by name.
What that session found wrong is the next section.

**Not verified:** a mellophone, which is the horn it was asked for. "Hear it"
was not pressed in that session, so the Trainer's `TonePlayer` sounding while
the session records has still not been heard on a phone, and the same button
through the chart's player is unreported too.

To look at it in the simulator without a horn:

    xcrun simctl launch booted com.massfeller.mellophone -tune YES -listenFake 353.3

`-tuneNote 2` opens it on the second tuning note.

## Only a held note is heard (#34)

The first time the tuner was used on a real horn it also reacted to the new
mail sound from a computer in the room. Two changes, both made from
measurements and both in `Audio/PitchAnalysis.swift`.

**What was measured.** The phone's `diagnostic.log` from that session, one
reading in ten: 234 readings with a pitch, 143 of them within a semitone of
the note being tuned. Every reading between level 0.005 and 0.010 (13 of
them) was at 58 to 61 Hz: the room's mains hum, shown as a note whenever
nobody was playing. The horn ran from 0.011 to 0.446, middle 0.157. And the
20 alert and mail sounds that ship with macOS, through `PitchAnalysis.frame`
in 4,800 sample blocks as the phone hands them over: 15 of the 20 were given
a pitch. Glass holds 391 to 393 Hz for six readings running, steadier than a
student and longer than a note had to be held to be ticked.

- **The silence floor is 0.010**, where it was 0.005. That takes all 13 hum
  readings and none of the horn's.
- **A pitch is passed on only once it is HELD** (`HeldPitch`): three readings
  in a row within half a semitone of each other, none of them under half the
  level of the loudest of the last three. The second half is the one that
  catches a chime. A chime's pitch is steady; what gives it away is that it
  was struck, and is dying from its first tenth of a second (Glass: 0.090,
  0.031, 0.015, 0.011). A blown note is as loud as the player blows it.
- **One reading somewhere else does not lose a held note**, which is the
  octave error the listener's median of three used to absorb. Two in a row is
  a new note.
- **The tick still comes six readings after the note starts.** The listener
  now holds back two, so `NoteConfirmation.readingsNeeded` went from six to
  four.
- **Every sound let go is logged with its reason** (`[LISTEN] IGNORED`, `LOST`,
  `HELD` in the debug file log). `LOST ... it was dying away` in the middle of
  a note, followed by `HELD` at the same pitch, is the gate dropping a real
  horn, and is what to look for after the next session.

**After, measured the same way.** 20 sounds, 8 places each could land in the
blocks, at full level, three tenths and one tenth: 480 runs. Before, 359 put
a pitch on the screen. After, 34: Game Center's invite, which ends on a note
it sustains (every run), Mail Fetch Error (1 reading at 95 Hz, 8 runs) and
Glass (1 reading, 2 runs). None is shown for more than three readings and a
tick needs four. The suite repeats this on every run against
the 18 of those sounds in `/System/Library/Sounds` and Mail, read off the Mac
the simulator runs on (`testNoMacAlertSoundCanBeTakenForANote`, four places
each: 58 of 72 runs pitched, 4 reach the screen). Nothing of Apple's is in the repo, and the
test skips with a message where the files cannot be read.

**In a real room, the same day.** Ryan tuned the trumpet again on the build
with the gate in it, and his mail sound went off in the middle of a note: the
needle did not move. That session's log: 31 notes held, 13 confirmed, 77
sounds with a pitch let go before they were shown.

**And what that log found wrong with the gate.** Ten of the 31 held notes
were dropped as "dying" and picked up again at the same pitch inside a
second, which on the screen is the reading going blank for three tenths of a
second in the middle of a note. Four were the attack, which is louder than
the note behind it; the rest were air sagging and coming back. So the rule
is now two numbers. While a sound is still being decided it must not fall
under half, as before, and that is where every chime is caught. A note that
is already held is only let go under a QUARTER (`dyingOnceHeld`). Chosen on
the same 480 runs: at a quarter no alert sound is shown for more than three
readings, at 0.15 Game Center's invite is shown for seven.

**Hand-built input:** the other six `HeldPitchTests`. The dying chime's
levels were read off Glass and typed in; the wandering horn, the sagging air
and the loud attack are made in the test from what the log showed.

**Not verified:**

- The 20 sounds went from their files straight into the detector. One real
  sound has been through a room and a phone, once.
- A horn through the two-number rule. The quarter is set from the chimes'
  side; from the horn's side there is only the count of ten drops under the
  old rule, not the levels they dropped to.
- A sound that really is a held note still reads as one: someone singing, a
  held note on a keyboard, the horn in the next chair. Every tuner has that.
- A room that hums louder than 0.010 still shows its hum. A range per
  instrument would stop that on three of the four horns and is not built.

## The check screen fits the phone (#35)

The tuner is used with a horn in both hands, and on Ryan's iPhone 16 Pro its
last line ran off the bottom whenever concert Bb was chosen. Measured off his
screenshots: concert F fitted with nothing to spare and concert Bb overflowed
by exactly the one line its caption wrapped onto. It had been fitting by luck.

- **Each thing is said once.** In the tuner the line under the picker and the
  line under "Hear it" said the same thing, so the second is gone there. The
  note check out of a chart has no picker and keeps it.
- **The screen measures itself** (`ViewThatFits` in `NoteCheckView`): the whole
  layout where it fits; a tighter one where it does not (shorter wave, no
  legend, no warm-up tip); and a scroll view only on a phone too short for
  that. Nothing that is USED is dropped in the tight one, and the microphone
  promise is never dropped.
- **The trap in it:** a `ViewThatFits` in a `VStack` is offered half the
  height, and picks the tight layout on a phone with room to spare. It is
  given `maxHeight: .infinity` for that reason.

Looked at in the simulator at the iPhone 17's height (the same 874 points as
the 16 Pro) and, with `-checkHeight 600`, as a shorter phone would show it.
**Not verified:** a real small phone. There is one simulator on the build Mac
and booting a second is what the script above exists to avoid.

    xcrun simctl launch booted com.massfeller.mellophone -tune YES -listenFake 353 -checkHeight 600

## The instrument is on every screen (#36)

Every fingering, concert key and listened-for pitch is worked out for one
instrument, and the only place that said which was a picker half way down the
Trainer. The first session with the tuner shows the cost in its log: opened
for a mellophone, closed, the instrument changed, opened again.

`InstrumentChip` is a drawing of the horn, its short name and a menu of the
four. It sits in a strip pinned over every tab (`PageScaffold`), in the
header of a chart and in the header of the note check and tuner.

- **The picture is the horn that is selected** (`BrassGlyph`, five drawings
  for six horns since #72; the euphonium draws as itself in either clef).
  The first build drew one generic horn for all four, on the argument that
  four brass silhouettes at 17 points could not be told apart. Ryan's answer
  was that a picture that does not match the horn tells nobody anything.
  They can be told apart when each is drawn by what sets it apart: a trumpet
  is long and slim, a mellophone is a short trumpet behind a bell as tall as
  the horn, a French horn is a coil with the bell hanging off it, a
  euphonium stands up with the bell at the top. Filled parts, no font and no
  image, like the clef. Each part is filled on its own, because two parts
  wound opposite ways in one path cut a hole where they cross.
- **The website draws the same five** (#79): `HORN_DRAWINGS` in `index.html`
  is this file's parts number for number, as inline SVG on the web chip and
  horn buttons. `node scripts/check-glyphs.js` reads `BrassGlyph.swift` and
  `Instrument.glyph` as text and fails on any difference, so change a drawing
  here and then there. Rendered side by side on 2026-11-03, the web's ink
  overlapped the Swift's by 99.3 to 99.9 percent per horn.
- **On a strip of its own**, because "Note Recognition Drill" leaves no room
  beside it, and pinned, because its point is to be in the same corner
  whatever is on the screen.
- **Changing it on the note check or the tuner re-aims that screen.** Whoever
  opened it says what the same thing is on another horn (`retarget`): the same
  written note out of a chart, but a different written note for the same
  concert pitch in the tuner. The tuning note is found on the new horn's list
  by its concert name (`NoteCheckTarget.position`), never by its place: every
  horn lists its open note first, which is concert F on a mellophone and
  concert Bb on a trumpet, and keeping the place moved a student from F to Bb
  (#37). `testChangingHornsOnTheTunerKeepsTheConcertPitch` checks every pair
  of horns by the pitch they sound, with a control showing the old rule fails it.
- **Changing it on a chart stops the chart**, as changing the line does. What
  was playing was rendered at the old horn's pitch.
- **Every change is logged in one place**, `Preferences.instrument`, as
  `[INSTRUMENT]`, whichever control made it.
- The Trainer keeps its own picker. It is where the caveat about the horn's
  fingerings is said.

**Not verified:** on a phone. Looked at in the simulator only, and the menu
itself cannot be opened from a script.

## Two games on the Drill tab (#117)

Valve Blitz (press the valves for the note, then Blow) and Name It (tap one of
four names), sixty seconds each. The website's `?play` preview (#95) is the
specification: stars at 8, 18 and 30. `Model/NoteGame.swift` is the rules and
the scores, `Views/GameView.swift` the screen.

- **They open from a card on the Drill tab**, not a tab of their own: a sixth
  tab becomes a "More" list.
- **The clock starts on the first tap**, not when the screen opens. The website
  starts at once.
- **A round that does not reach its end is not kept**: closing it, changing the
  horn, or leaving the app.
- **Buttons act when the finger lands** (`onTouchDown`), because a `Button`
  waits for the lift. It hangs on a `@GestureState`, which the system puts back
  when a touch is cancelled; a flag cleared in `onEnded` would leave a valve
  dead.
- **The games borrow the drill's `TonePlayer`.** A player node stays on the
  shared engine for good, so a new one a round would pile up.
- The streak counts the student's own calendar days, and a round with nothing
  right is not a day.
- Not here yet: Scale Run, levels, daily goals and horn colors (#97).

Debug: `-startTab drill -openGame blitz` (or `name`), and `-gameScore 21` for the
result screen. Checked by `NoteGameTests`.

## A chart sounds like the horn (#24)

Until October 2026 every sound in the app was the literal frequency of the
written note. That is right for the Trainer and the scales, which are about
reading, and wrong for a part, which is for playing along with: a mellophone
reading C sounds the F under it, so the app was a fifth above the student for
the whole chart, and "Hear it" on the note check (which had to be the sounding
pitch, because a microphone hears the real horn) disagreed with the same note
tapped in the bar list.

Now a chart plays at the pitch the selected instrument makes.

- **`Instrument.sounding(_:)` is the one place the factor lives.** The note
  check listens for it, "Hear it" plays it, the part plays it and a tapped note
  plays it. Two copies of that sum would be two chances for the app to call a
  student flat against its own sound.
- **`PartTimeline.Entry.frequency` is still the written pitch.** The staff, the
  valves and the note check all read the page. Only what is rendered moves:
  `PartTimeline.chunks` and `PartView.hear`. The note check is handed the
  written pitch and lowers it itself, so an entry that carried the sounding
  pitch would be lowered twice.
- **A timeline built with no instrument is the page as written**, with the
  plain tone. The bar list is laid out from one, and every test that names
  notes off the page uses one. The timeline that is HEARD comes from
  `PartModel.prepare(bpm:instrument:)`, where the instrument has no default.
- **The filter is held open to 700 Hz**, the same floor the note check's
  reference uses and for the same reason: a euphonium part goes down to 82 Hz
  and a phone speaker makes very little under about 300. The measurement is
  in `NoteCheckTests` (every note, every horn, energy left above 300 Hz).
  Notes that sound B4 (494 Hz) and up are not changed by it: the filter
  settles at one and a half times the pitch, which is over 700 from there.
  Everything under that is brighter in its held part than the plain tone,
  which takes in the middle of a mellophone part (written C5 to E5 sounds
  F4 to A4). This said "above the F over middle C" until #37.
- **The screen says whose pitch it is**, under the Sound chips, because a part
  played for the wrong horn is a fourth or more out and nothing else on the
  screen would say why.

The Trainer, the scales, the drill and the web app still play written pitch.
`index.html` is their spec and `ScalePitchTests` pins them there; changing
those is a change to both products and is not this.

**Measured** (`PartPlaybackTests`, 2026-10-12, iPhone 17 simulator):

| What was played | Notes | Heard at the horn's pitch | Worst |
|---|---|---|---|
| Sample chart, mellophone | 52 | 52 | under 0.05 cents |
| Sample chart, French horn | 52 | 52 | under 0.05 cents |
| Sample chart, trumpet | 52 | 52 | under 0.05 cents |
| Sample chart, euphonium | 52 | 52 | under 0.05 cents |
| A real mellophone part, top line, bars the reader is sure of | 200 | 200 | 1.9 cents |

The sample chart goes through the real reader out of the app bundle and is
rendered the way the player renders it. Each note is also required to be more
than 150 cents from the WRITTEN pitch, which is the control: the old behaviour
fails it on every note. The opening note is checked against a number typed in
by hand (written F4 is concert Bb3 on an F horn, 233.08 Hz).

The real part is one of Sam's charts and is not in the repo, so that test
skips on a clone. It has 326 notes on the top line; the 126 in bars the reader
flags as suspect are left out, because the reader is not sure what is in
them and this test is about pitch, not about the reader.

**Hand-built input:** `PartTimelineTests` and `PartModelTests` check what is
asked of the renderer (the frequency and the filter floor on each event, the
tapped note's pitch) on scores typed into the test. They prove the arithmetic,
not the sound.

**Not verified:** what it is like to play along with. Nobody has yet held a
horn up to a part playing at this pitch, and the brighter low notes have been
measured for energy and not listened to.

## The sample chart (#28)

A new install has no chart, and reading one is the centre of the app. So the
app ships one: `Mellophone/Resources/Sample Chart - Band Room March.pdf`,
sixteen bars written for this app. `ChartLibrary.withSample()` copies it into
the library on the first run and sets `mello-sample-chart-seeded`, so a student
who removes it does not get it back.

It is ours, and that is the whole condition for being in the bundle. Its
source is `scripts/sample-chart.musicxml`, written by
`scripts/make-sample-chart.py` from a table of notes, and MuseScore engraves
the PDF from that (the command is in the file's header). The tune is written to
use what the reader does: a key signature, a natural against it, beamed
eighths in twos and fours, dotted quarters, a rest inside a bar and two whole
bars of rest to count. `SampleChartTests` reads the bundled file with the real
importer and compares every note and length with the table it was composed
from.

## Beams are read as shapes (#29)

That test failed the first time it ran. Bars 2 and 13 of the sample, four
eighths under one beam, came back as four quarters.

The reader took a path for a beam when its BOUNDING BOX was 2 to 15 half-spaces
wide and 0.6 to 2.6 thick. A beam over four eighths measures 15.8 and 24.5
wide, and the ceiling could not just be raised, because it is what keeps out a
multi-measure rest's H-bar at 20 to 66. The box of a sloping beam is also
taller than the beam: 2.5 half-spaces around a slab 1.0 thick.

MuseScore fills a beam as a four cornered slab with upright ends, so
`ScoreBuilder` now reads the corners where they are there to read:

- thickness is the height of the slab's end, not of the box;
- whether a beam sits on a stem is asked at that stem's x, along the slope;
- a path wider than 15 is a beam only if it joins two stems that carry notes,
  which an H-bar never does.

A path with no corners, which is every beam the unit tests build by hand, is
judged by its box as before.

Measured on Sam's two charts, before and after, bar by bar. Florida reads
identically. PEAK changed in five bars and every change is a correction: bars
162, 166, 167 and 224 had four beamed eighths read as quarters, and three of
the four sixteenths in bar 240 were quarters and are now sixteenths. Three bars
left the suspect list (166, 167, 224) and none joined it.

**Was left wrong, fixed in #39:** the fourth sixteenth in that PEAK bar. It is
a note on the top line whose stem runs down to the bottom one, which is exactly
what a barline looks like. Keeping such a stem as a stem was tried twice here
and backed out, because it stayed a barline too. #39 found the same shape had
been adding bars all along (the bar numbers in this section were the reader's,
not the page's: "bar 240" is printed bar 235), and takes it out of the barlines
as well.

## The reader against Sam's charts (#39)

"Really bad at matching notes." Measured by reading both of Sam's charts in a
scratch harness and checking every bar against the rendered page, and against
the number the page prints at the start of every line.

| What was wrong | Where | Cause |
|---|---|---|
| Bar numbers drifted, +5 by the end of PEAK (reader 256, page 251) | PEAK from bar 27; Florida bar 18 cut in two | A stem exactly as tall as the staff (a note on the bottom line stem up, or on the top line stem down) read as a barline |
| Two whole bars vanished | Florida 14 and 35 | MuseScore draws the staff once per bar; the fitter's 40 point floor dropped a 39.68 point bar and everything in it |
| D played as Db | PEAK 34, 35 | A key change in the middle of a line was never read |
| Triplets played straight | PEAK 18, 49, 51, 68 to 72, 83 to 88, 185, 188, 198, 244 | Tuplet numbers are text glyphs (OpusTextStd, Edwin-Italic) and the reader drops text fonts |
| One note of a flagged chord played a quarter | Florida 7, 9, 40, 42 | The flag was asked about head by head |
| A second played as two notes in a row | PEAK 26 | Chords were grouped by x, and a second's heads sit either side of the stem |
| A sixteenth where a quarter is | PEAK 83 | A slur counted as two beams (stroke and fill) |
| A whole-bar rest read as four beats in 2/4 | PEAK 138 | A whole rest fills its bar in any meter |
| A natural lost through a tie | PEAK 51 | Ties were not read |

How each is told apart, all measured on the charts:

- **A stem is a staff-height line with a notehead on its end**: 2.50 to 2.63
  half-spaces left of it at the bottom line, or 0.13 right of it at the top.
  No real barline has a notehead nearer than 4.13 before or 2.67 after.
- **A key change is a run of accidentals that belong to no notehead,
  starting just after a barline.** All three on both charts sit at 2.19
  half-spaces.
- **A tuplet number is a lone digit with a bracket or a beam where a tuplet
  number's would be.** The bracket's two lines flank the number (left one ends
  0.4 before it, right one starts 3.2 after); without one, the beam it sits on
  is the span. Brackets are found before beams, because half a MuseScore
  bracket has the box of a beam.
- **A curve is never a beam.** `PlacedPath.hasCurves` is recorded by the PDF
  reader, since a curve keeps only its endpoint in `vertices`.
- **A tie is a level curve between NEIGHBOURING noteheads on the same step**,
  or from the start of a line to a note matching the last chord of the line
  before. The tied note takes the first one's spelling.

After: every line of PEAK (31) and of Florida (4) starts on the bar the page
prints, and neither chart has a suspect bar left (PEAK had 27, Florida 2).
`reader-traps.pdf`, engraved from `MellophoneTests/Fixtures/reader-traps.musicxml`,
holds one of each and is read bar by bar in `ChartReaderTrapsTests`; the same
file checks Sam's charts where they exist on the machine.

**Not fixed:** a tied note is still sounded again, through the 10 to 14 ms
phrase dip rather than a fresh attack, and without the scoop up to pitch. The
renderer works a few bars at a time and cannot hold one tone across two
buffers, and a tie across a barline is exactly that.

**Not verified:** any engraver but MuseScore 4 and Sibelius (Opus fonts), and
any chart but these two and our fixture. A Finale or Dorico part, or a scan,
has not been tried. (A Finale part as an ePrint picture has since, #49.)

## The page's tempo (#41)

Sam asked why the app did not read the printed tempo and time signature and
default to them. Measured on both of his charts against the rendered pages:

- **The time signature was already read, and right.** PEAK is 4/4 with one bar
  of 2/4 at 138; Florida is 2/4. The reader has the same, bar for bar. What
  looked like the wrong number of notes in a bar on build 5 was the #39
  reader, which left 27 of PEAK's bars not adding up.
- **The tempo was not read at all.** Every glyph of a tempo mark is in a text
  font, and the reader drops text fonts when it gives glyphs to a staff. PEAK
  prints twelve tempos and Florida one; the app played both at one number.

How a mark is found (`Import/TempoMarks.swift`): a note glyph, an optional
dot, "=", digits, on one baseline with nothing but blanks between. The note is
a SMuFL metronome or note codepoint in any font (MuseScore's is U+ECA5 in
LelandText), or a letter in Sibelius's Opus Text (`q` is a quarter). A `q` in
any other font is a letter. Anything after the "=" but digits, a metric
modulation say, is not a tempo.

Where it takes effect: the staff under it, from the START of the bar it is
printed in. Not from the note under its left edge, because a word or a box
before the note pushes it right: "Part 2 A Tempo" put PEAK's 106 past its
whole multi-bar rest and "Fast" put 205 over the third rest of its bar. PEAK's
104 sits 0.81 half-spaces BEFORE the barline it follows, so a barline within 2
half-spaces ahead of a mark is the one it starts from (every other mark sits
3.63 or more after its barline). All twelve of PEAK's and Florida's one land on
the bar the page prints them over.

How it plays: the number by Play is the tempo the range starts at, and opens
at the page's for that bar ("as printed" under it). Slowing it is a SHARE of
the page, kept for the chart while it is open, and every later change plays at
the same share: PEAK at 90 from bar 1 plays bar 27's "Faster 160" at 120.
Tapping the number goes back to the page. A chart with no readable mark plays
at the student's own number throughout, `mello-part-tempo`, as before.
`PartTimeline` places each note from the last tempo change, never by adding up
note lengths, so a long section cannot drift.

**Not read:** ritardando and accelerando written as words, a mark printed in
the middle of a bar (it lands on the barline before it), a mark under the
staff, a metric modulation. Repeats were not played either until #46, below.

**Not verified:** Finale (Maestro) and Dorico marks. A Dorico mark should be
SMuFL codepoints and read, but no Dorico part has been tried. Not tried on a
phone.

## The director's page, as lyre cards (#43)

Sam reads songs he is still learning off lyre cards in a marching band flip
folder, and the bar list of note names taught him the names and not the page.
The card view shows the chart as the director's own page instead: a few
lines to a card, sideways, with the note being played boxed on it and the
rest of the page dimmed. It is the default ("The page"); "Note names" is the
old list, and both carry the switch (`mello-part-view`).

- **Nothing is redrawn.** Each line is cut out of the user's own PDF
  (`CardStrips`, `CGPDFPage`) and the box comes from where the reader found
  the notehead. Seven competing apps were read from their APKs on 2026-10-18
  and none reads the PDF itself; all seven turn the page into a picture, and
  only one boxes the exact note on the real page. Ours can because
  `ScoreBuilder` keeps every glyph's position (`NotePlace`, `SystemPlace`).
- **A line is cut to its own ink**, the tempo mark over it and the dynamics
  under it, and anything further than 14 half spaces over or 10 under is the
  page's (the title, the footer) and left out. Lines are stacked with no gap:
  the director's spacing between lines is what a lyre card throws away.
- **Four lines to a card** by default, 3 or 2 in the settings
  (`mello-card-lines`). Four PEAK lines are 352 points tall at full width and
  a phone on its side has about 310, so the card is fitted to the height.
- **The box follows the player's audio clock** through
  `PartModel.eventIDs(inSlot:)`; it has no clock of its own. The card turns
  on the downbeat of its first bar, and a card swiped to by hand while it
  plays comes back at the next note.
- **Touch:** tap a note to hear it, hold it to check it; tap a bar to start
  there; hold a bar and drag to loop. The hold comes first so it does not
  fight the swipe that turns the card.
- **Only this screen turns sideways** (`OrientationLock`). The plist allows
  landscape so the app can choose; the delegate answers portrait everywhere
  else. The note check opened from a card turns the phone upright again,
  because sideways its meter fell under the fold.
- **Printing** (`LyreCardPDF`): cards 17.8 x 13.4 cm for Sam's 18.0 x 13.6 cm
  sleeve, nothing in the top 2.2 cm (the ring strip, measured off the
  product photo), one scale for the whole chart so the staff is the same size
  on every card, a line never split. Letter or A4 two to a sheet with cut
  lines, or card size pages. Vector, built on the phone, out through the
  share sheet.
- **Checking it:** `PlacementTests`, `LyreCardsTests`, `CardGeometryTests`,
  `LyreCardPrintTests` on our own `card-turns` fixture (two pages, seven
  lines). Every PEAK card was rendered with every box drawn and looked at.

## Repeats and 1st and 2nd endings (#46)

The reader used to merge a repeat barline into a plain one, and the timeline
played the page top to bottom, so Florida played its 1st and 2nd endings back
to back and never went back to bar 7. A chart now plays the way a band
plays it: Florida is 1 to 38, 7 to 36, 39 to 42.

What the page prints, measured on Florida and on our own fixture:

- **A repeat sign is a pair of dots** (SMuFL U+E044) at steps 3 and 5 up from
  the bottom line. An end repeat's dots sit 1.7 to 1.8 half spaces BEFORE the
  first rule of their barline, a start repeat's 2.4 to 3.9 after it (3.9 is
  the :||: sign, three rules 7.3 points wide). Which side says which;
  `repeatDotReach` is 5.
- **A start repeat at the head of a line is not a barline.** A single staff
  has no barline at its left end, so MuseScore draws the start repeat after
  the clef and key, and the reader took it for a barline closing an empty
  bar: the fixture's 16 bars read as 17, numbered one high from line 3. A
  first barline with dots to its right and no note, rest or multi-bar rest
  before it is now dropped.
- **An ending is an unfilled bracket and a number.** One open path, up the
  hook and along the top (and down again on a closed ending), its hook 4.40
  half spaces tall with its foot 2.19 over the top line; "1." in a text font
  on the hook's foot. Both are required (`Import/RepeatMarks.swift`). It
  belongs to the bar its hook stands at.

How it plays (`Import/PlayOrder.swift`, pure arithmetic): an end repeat goes
back to the last start repeat before it, or with none, to the bar after the
last end repeat, or to the top; it is taken once, or once more for every extra
pass its endings name ("1. 2." then "3."). An ending is skipped on any pass
it does not name and runs to the end repeat that closes it. Bar numbers stay
the page's: bar 7 the second time is still bar 7.

- **The tempo follows the page.** A repeated bar plays at the tempo printed
  for it, wherever the performance has got to.
- **A range is cut from the performance**, from the first time its first bar
  comes up to the next time its last bar does. The whole part and the default
  opening at the entrance take the repeat, a loop of the 1st ending alone
  stays two bars, and a stretch inside the repeat plays once.
- **The bar list and the cards stay the page**, in printed order. The card
  turns back to bar 7 when the music does, and both screens say "Takes the
  repeat" when the range will.

**Checking it:** `RepeatTests`. The play order on hand-built marks; our own
`repeats` fixture (MuseScore 4, `MellophoneTests/Fixtures/repeats.musicxml`)
read end to end, holding an end repeat with no start, a :||:, a 1st ending at
the head of a line, a start repeat at the head of a line and a two-bar 1st
ending; Florida and PEAK where they exist. PEAK prints no repeat sign and still
reads bar for bar as it did before; so does Florida.

**Jumps (#48).** D.S., D.C., the segno, the coda, To Coda and Fine. Neither
of Sam's charts prints one, so they were measured on two charts of our own,
engraved by MuseScore 4 from `jumps-ds.musicxml` and `jumps-dc.musicxml`:

- The segno and the coda sign are SMuFL U+E047 and U+E048, set in
  BravuraText, a TEXT face, so they are read off the whole page
  (`RepeatMarks.jumps`) and not from the staff's glyphs, which drop text faces.
- The words are text glyphs with tabs between them ("D.S.\tal\tCoda"). A
  whole line must BE the jump, read without spaces, stops or case, and a line
  is only read from its left end, so the title "Jumps D.S. al Coda" and the
  "Fine" at the end of a longer phrase are not taken for one. The title is
  also further over the staff than any mark is allowed to be.
- Each mark is for the bar it stands over. MuseScore set them left-aligned at
  the START of their bar once the MusicXML put the direction at the start of
  the bar; a direction after a bar's last note was engraved over the NEXT bar,
  which is a fixture mistake and not a reading one.
- `PlayOrder` takes a jump once, after any repeat in its bar. On the way back
  a repeat already taken is played through and only its last ending sounds,
  as a band plays it; a repeat never yet played (inside a coda) is taken. To
  Coda and Fine count only on the way back. A D.S. with no segno read is not
  taken, rather than guessed as a D.C.

**Not read:** jumps on a picture page (the screen says to take them from the
page); a D.S. printed right-aligned at its bar's end, or Sibelius's and
Finale's segno and coda codepoints, none of them seen yet. A repeat sign or
ending in a Sibelius (Opus) part has not been seen, and neither has an ending
bracket that breaks across two lines.

## A chart that is a picture of the page (#49)

Sam opened a J.W. Pepper ePrint and got "no readable notation". An ePrint
printed to PDF (Chrome's PDFium) is one picture per page, 450 ppi, with no
music font and no paths in it, and a student handed one has no way to get the
notation program's file. Most school charts will arrive like that, or as a
scan, so the reader now reads pictures.

**How:** `Import/RasterPageReader.swift` draws each picture page at its own
resolution and `Import/RasterRecognizer.swift` turns the pixels into the SAME
`PageGeometry` the vector reader makes: staff lines, stems, barlines, beams,
ties, end caps and endings as paths; noteheads, rests, clefs, accidentals,
flags, dots, digits, tuplet numbers and metronome marks as glyphs, placed
where Leland would put them under the font name `RasterSMuFL`. Then
`ScoreBuilder` reads it unchanged, so every rule measured into it (bars,
rhythm, ties, tuplets, repeats, tempo, the bar sum check, suspect bars, the
card view's places) holds for a picture too. Nothing goes over the network:
no Vision, no model, plain arithmetic on the pixels. A picture is only read
when no page carries a music font, because a vector page reads exactly.

Every threshold is in staff spaces and was measured, not guessed, against our
charts drawn as pictures, where the vector read of the same page is the
answer, and against the ePrint. What decided each:

- **A filled notehead is the deepest ink on a part.** From a distance map,
  0.47 to 0.51 spaces to the nearest paper; the next deepest are a time
  signature digit 0.38, a clef 0.34, a rest 0.30. A core that deep finds the
  head whatever touches it: 46 of 46, 85 of 85 and 239 of 239 on the sample,
  Florida and PEAK, none extra.
- **A hollow head is a hole, but a hole is not a head.** Holes are found with
  the staff lines IN, because taking them out opened 24 of PEAK's 50 half
  notes, whose ring is the line for a few pixels; a head on a line has its
  hole cut in two and the halves are rejoined. Then the hole must be an oval
  (filling at most 0.87 of its box and flat along neither side: a pocket of
  paper between a barline, two lines and a sharp fills 0.90 and is flat top
  and bottom, a hand clap's x closes a triangle against a line), ringed by a
  wall measured from the hole's own edge row by row, and a half note's stem
  must end at it or at another head of its chord. A whole note has no
  upright near it and even walls; a bold 8 has those too and is narrower.
- **Ledger lines go only where a note sits on them.** The crossbar of a bold
  4 is a short thin rule a space over the staff, and taking it out read
  every 4 in PEAK's rest counts as a 1.
- **Digits are matched, not recognised as text.** Vision returned nothing for
  a lone "4" or "13" and took 8 seconds a crop. `Import/RasterDigits.swift`
  matches a digit against a 10 by 14 grid of every digit in the open fonts
  MuseScore installs (Leland, Bravura, Gootville, Petaluma, MuseJazz, Edwin,
  Campania), baked into `RasterDigitTemplates.swift` by
  `scripts/make-digit-templates.swift`. Baked, not drawn from the phone's
  fonts: the simulator and the Mac carry different faces and read PEAK's
  rest counts differently. A digit that is not plainly itself (a margin under
  0.005 over the next best) ends a tempo mark, because a wrong tempo is worse
  than none (#41); a 3 and a 5 in a rounded sans face are told apart by the
  top left.
- **A tie is bent all along.** A quarter of the way in, an arc is about three
  quarters as far off its chord as at the middle; a tuplet bracket is a
  straight line between hooks and was read as a tie on every PEAK triplet.
- **A page printed again is read once.** The ePrint was a four copy purchase:
  its two pages four times over. A page whose ink matches an earlier one to
  the pixel is skipped and kept as an empty page, so every other page keeps
  its own index for the card view.

**What it reads now**, drawn as pictures at 450 ppi: our sample chart, the
repeat fixture, `card-turns` and `one-octave-f-major` exactly as their vector
reads; Florida exactly but one note of a chord in bar 36; PEAK in 240 of 251
bars, with the bar sum check flagging every one whose rhythm is wrong, its key,
and 10 of its 12 tempo marks, none wrong. The ePrint reads as its 96 bars with
"♩ = 76" and "♩ = 160", the 13, 8 and 12 bar rests, the tied whole notes, the
cautionary naturals and the key change, and since #53 its 17 bars of hand
claps, 45 claps, with no bar flagged.
1.5 seconds for its eight pages on the Mac, 199 MB at the most.

**Checking it:** `RasterReaderTests`. Our two charts as committed picture PDFs
(`Fixtures/repeats-picture.pdf`, `Fixtures/band-room-march-picture.pdf`),
each read against its vector original; a page printed three times read once;
a picture with no staff refused; Sam's charts where they exist, Florida and
PEAK drawn into pictures in the test. The heavy loops are written on raw
buffers with while loops: in the debug build the tests run, a range iterator
and the generic `min` cost 90 seconds a page, now 2.8.

**Not read yet:** an x notehead on a half or whole note (none seen on a part
yet); some tuplet groups and a dotted rest on PEAK; two
whole notes stacked a third apart in spaces, which look exactly like the
pocket the reader refuses. A phone photo of paper (skew, light, curl) is
flattened first since #98, "A photo of the page" below. A clean
scan at 300 ppi reads our charts exactly and Florida within 8 lines, measured,
not promised.

### Hand claps (#53)

A band part prints hand claps as x noteheads on stems, and the Arabian
Dances ePrint has 17 bars of them. A student alone has nothing to count those
bars against, so an x is read for its rhythm and played as a clap.

- **Read like a black notehead, for its rhythm only.** Stems, beams, flags,
  dots and tuplets give its length the way they give a black head's. Its line
  on the staff is not a pitch: no accidental, no tie, no fingering.
  `ScoreEvent.isClap` is set, `note` is nil and `writtenName` is empty, as for
  a rest, and `isRest` is false, so the bar sum check counts it and the card
  view boxes it. `hasPitch` is the question for "can this be fingered,
  played as a note or checked".
- **Vector pages:** SMuFL's `noteheadXBlack`, U+E0A9, which is what
  MuseScore prints (17 of them in our fixture). No Petrucci (Sibelius, Finale)
  x has been seen yet, so none is mapped.
- **Pictures:** an x has nothing deep or hollow to find it by, so it is found
  from its stem (`RasterRecognizer.crossHeads`): at the free end of a stem no
  head claimed, both diagonals of a box are ink and the four pockets between
  the arms are paper, judged on the page with its lines in and a staff line's
  rows left out. Measured on our fixture drawn at 450 ppi (Leland's x is 1.4
  spaces wide with arms a third of a space thick, between two lines) and on
  the ePrint (1.1 spaces square, arms a fifth of a space, on the middle line).
  No x was found on Florida, PEAK, the sample or the other fixtures as
  pictures. It reads them in the same time as before, optimized or not,
  measured 2026-10-25; the first version, with ranges and closures, tripled
  PEAK's time in the debug build, so it probes one column at the stem's tip
  before it builds anything and works on one small patch with while loops.
- **Heard as a clap** (`Audio/ClapSound.swift`): four cracks of band passed
  noise 7 to 9 ms apart and a short tail, 0.15 s, from a fixed seed so every
  clap is the same clap. Laid into a part's chunk at its exact sample like a
  note, never moved to the horn's pitch. A tap on a clap claps
  (`PartPlayer.clap`); holding one does nothing, since there is no pitch to
  check. The list says "clap", the card's top row "Clap".
- **Checking it:** `HandClapTests` reads `Fixtures/hand-claps.pdf` (ours,
  engraved from `hand-claps.musicxml`, whose header lists every bar) and
  measures the sound: no pitch at a YIN doubt of 0.2 with a horn tone as the
  control, claps on the beats the page puts them on and silence on its rest,
  and the same samples on every horn. `RasterReaderTests` reads the same
  fixture drawn as a picture, and the ePrint's bars 66 to 82 as printed.

## A part in bass clef (#73)

A tuba or a bass clef euphonium gets its part in bass clef, at concert pitch.
Measured on 2026-11-06 against `MellophoneTests/Fixtures/bass-clef.pdf`, a
tuba part written for this (E1 to F4, ledger lines both ways, notes that
take their flat or sharp from the key, two key changes, a one-bar last line),
before anything changed:

| | Vector page | The same page as a picture |
|---|---|---|
| Notes right | 42 of 42 | 0 of 41: every note read as treble, Bb1 as G3 |
| Key | 2 flats | none |
| Lines found | 3 | 2: the last line, 15% of the page, was not a staff |

- **The vector reader needed nothing.** `ScoreBuilder` already anchored an F
  clef on F3 and read the key signature from the clef's anchor, so bass
  positions came out right. The anchor's comment said "untested"; it is
  measured now, on MuseScore only.
- **The picture reader finds the F clef from its dots** (`RasterResidue`):
  a curl 2.19 x 3.55 spaces in Leland, and two dots 0.42 across at steps 5.0
  and 7.0, either side of the F line, just right of it. Every F clef has the
  dots and nothing else puts two there at the head of a staff, so the size
  ranges are loose for engravers not measured yet and the dots decide.
- **Accidentals are looked for down to step -10** (`lowestAccidentalStep`).
  It was -6, a treble horn's sharp on F#3; a tuba's E1 natural sits at -9.
- **A short last line is found** (#89, `PixelStaffFinder.shortStaves`). A
  staff line had to cross a fifth of the page, and a one-bar last line is
  15%. Lowering the floor for the whole page would let a long beam count as
  a line and break the staff it sits in, so a second look runs once the full
  staves are known and holds a short one to their space, margin and line
  weight. Every golden, Sam's three charts included, is unchanged by it.
- **A part played on a horn that does not read its clef plays as printed**
  (`PartModel.readsClef`, `soundingHorn`, `clefNote`). A tuba part on a
  mellophone used to play a fifth under the page, Bb1 as Eb1. Now the staff
  draws in the part's clef, no valves show, holding a note sounds it rather
  than opening the note check, and one line names the horns that read it.
  A treble part on a tuba gets the same, since tuba valves for a
  mellophone's written notes are as wrong.
- **Not read yet:** a part that changes clef between lines plays as its
  first line's and logs `[IMPORT] the part changes clef`; a clef change in
  the middle of a line is not read at all. No Sibelius or Finale bass part,
  and no real tuba part, has been read: that is Ben's part, the last step of
  #73.

## A photo of the page (#98)

Sam said he could not add a picture of his music. Two things were in the way.
The picker took PDFs only, and it was the Files picker, where a photo he had
just taken is not. And a phone photo would not have read anyway: the picture
reader (#49) wants level staff lines and even paper, and a photo is turned,
tilted, curled and lit from one side.

**What comes in now:** "Add a chart" is a menu, "Choose a file" (Files: a PDF,
or a JPEG, PNG or HEIC) and "Choose photos" (the Photos library, up to twelve,
in the order picked). Each PDF is a chart as before. Pictures picked together
are the pages of ONE chart, named for the first file, or by the student when
they came from Photos, where every picture is called IMG and a number. A name
already taken gets a number (`ChartLibrary.unusedName`), and `add(pdf:named:)`
never writes over a chart that is there.

**What happens to a picture** (`Import/PicturePages.swift`): its pixels as
gray, turned the way the camera held it, no bigger than 4032 on the long
side; flattened (`Import/PhotoFlattener.swift`); its ink level settled
(`Import/PhotoLevels.swift`); and kept as one page of an ordinary PDF of
pictures, which the reader reads exactly as it reads a scan. Nothing about
the reader knows the page was once a photo. The page is stored lossless
(about 200 to 350 KB), never as a JPEG, because the ink level was settled on
those exact pixels.

**How a photo is flattened.** No Vision, no model, the reader's kind of
arithmetic:

1. **The light is evened.** The paper's brightness is the 90th percentile of
   each tile, a median over its neighbours drops a tile under a thumb, and
   every pixel is divided by the paper under it.
2. **The staves are followed.** Down each strip of the photo, five rows of ink
   a staff's lines apart, each next row predicted from the last two (a page
   leaning away has lines that close up); strip to strip into a chain; a cubic
   through each chain, plus a table of what the cubic misses; then outward
   along the five lines to where they stop.
3. **The page is drawn again on the staves' own grid.** Each staff carries a
   ruler, how many of its own spaces a point is from its left end, counted
   along the line. A column of the new page is the same count on every staff,
   so the points it joins were one above another on the paper. That undoes a
   turn, a tilt and a curl without naming any of them. The page comes out at
   24 pixels to a staff space whatever the photo was, a whole number of points
   wide.
4. **The camera's angle is allowed for.** A page seen from one side is drawn
   narrower than it is, 12% at twenty degrees. The corners of the staves and
   the lens's focal length (from the photo's EXIF where it has one, a phone's
   usual 26 mm where it has not) say by how much, by Zhang and He's whiteboard
   arithmetic.
5. **It is sharpened by how soft it measures**, from how dark the middle of a
   staff line gets, and not at all when the lines are sharp. Sharpening a sharp
   photo notched the lines beside every x notehead and each clap read as a
   half note.
6. **The ink level is set where a staff line comes out an eighth of a space
   thick**, which is what an engraved line is.

**The ink level is then settled by reading.** The reader cuts ink from paper
at one level, and on a photo a symbol can read right at one level and wrong at
the next: a repeat barline read as a 1/1 time signature at exactly one of
five. So the flattened page is read at five levels and the one kept is the one
whose bars most of the others agree with (`PhotoLevels.pick`). Measured on 48
simulated photos: the best single level read 28 of them fully right with 49
wrong bars between the rest, the vote 35 with 30. It costs five reads once,
when the picture is added: about 1.2 seconds a photo on the Mac.

**A picture that is already a page is left alone.** A screenshot or an export
with 16 pixels or more to a staff space (about 230 pixels an inch), level and
evenly lit, is kept pixel for pixel.
A smaller one is drawn bigger first, through sixteen neighbours (Catmull-Rom)
where a photo uses four: on clean pictures of our six charts at 130 to 220
pixels an inch that took 102 wrong bars to 65, and on photos already near the
size they are drawn at it read a little worse (61 of 78 right against 64), so
each gets its own.

**One change to the reader itself**, on both products: a hollow notehead cut
in two by a ledger line is put back together when its halves' centres are
within 0.45 of a space, where it was 0.35. A clean picture measures 0.31 and
a flattened photo 0.38, so every half note on a ledger line was lost from
every photo. No golden file moved, Sam's three charts included.

**What was measured, and it is all simulated.** No photo from a real phone
has been through this yet. `MellophoneTests/PhotoSimulator.swift` draws one
of our charts at 300 ppi and photographs it with a pinhole camera: pitch, yaw
and roll, the paper sagging, light falling off, a shadow, blur, sensor noise,
a JPEG, 12 megapixels. Its lens is real (a page squeezed the way no lens
squeezes one proved nothing); its paper is flatter and its light kinder than a
band room's. Each read is compared bar by bar with the clean picture of the
same chart, which reads as its vectors do. Six charts by thirteen kinds of
photo, bars that differ:

| chart | flat | turned | tilted | head | yawed | steep | sag | dim | geo | light | blur | held | soft |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Sample chart | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok |
| hand-claps | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | 1 | 3 |
| bass-clef | ok | ok | 1 | 3 | 2 | 1 | 1 | ok | 1 | ok | ok | 2 | 10 |
| repeats | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok | ok |
| reader-traps | ok | ok | ok | ok | ok | 1 | ok | ok | 1 | ok | 1 | ok | ok |
| jumps-ds | ok | ok | ok | 1 | ok | ok | ok | ok | ok | ok | ok | ok | ok |

64 of 78 fully right, 29 wrong bars in the other 14. "tilted" is twenty
degrees up the page, "head" twenty degrees down it, "steep" thirty-two,
"held" everything at once mildly, "soft" three passes of blur. The bass clef
chart is the weak one: a flat's bowl read as a whole note, a beam lost.

Clean pictures of the same charts at smaller sizes, bars that differ from the
vectors (reader-traps' picture differs in 2 at any size, which is #49's):

| pixels an inch | 300 | 220 | 170 | 150 | 130 | 110 |
|---|---|---|---|---|---|---|
| Sample chart | ok | ok | ok | ok | ok | none |
| hand-claps | ok | 2 | 2 | 1 | 8 | none |
| bass-clef | ok | ok | 6 | 2 | 4 | none |
| repeats | ok | ok | ok | ok | 8 | none |
| reader-traps | 2 | 2 | 2 | 8 | 9 | none |
| jumps-ds | ok | ok | ok | 1 | 10 | none |

**What does not read**, measured, so nobody has to find out:

- **A small picture.** Under about 12 pixels to a staff space (170 pixels an
  inch) the read thins out, and under 9 there is nothing: a screenshot of a
  whole page on a phone (about 140 pixels an inch) is too small, a screenshot
  zoomed in to half the page is not.
- **A small photo taken at an angle.** The same hand-held photo at 7
  megapixels in place of 12 lost the staff furthest from the camera: its lines
  are a pixel wide and come out in dashes. A picture sent through a messaging
  app that shrinks it is this case.
- **A badly blurred one.** Two pixels of blur with a strong shadow flattens to
  a page that looks right to the eye and reads almost nothing.
- **D.S., D.C. and codas**, as on any picture page (#48), and the screen says
  so.

When it fails the screen says how to take the photo again: flat, in good
light, the music filling the picture, held still.

**Checking it:** `PhotoReaderTests`, 19 tests, each going the way the app
goes (the picture's bytes to `PicturePages.chart`, the PDF to a file, the file
to `ScoreImporter`): six kinds of photo read as their vectors do, the same
photo NOT flattened does not (the negative control), a clean picture kept
pixel for pixel, a small one drawn bigger, several pictures as pages, a
picture with no music refused, bytes that are not a picture, a picture of one
gray, the vote, and the library's names. The website's port of all of it is
held to this one pixel for pixel by `scripts/check-score.js`, on the two
pictures in `Fixtures/photo-*.png`: `scripts/score-golden/dump.swift` prints
every stage for a photo (the light, the staff spacing, each staff's curve,
the flattened page, the level kept) and the port has to print the same.
**A change to the flattener on either side is a change on both.**

**Not done:** a camera in the app (VisionKit's scanner would do the flattening
for us, and is a second thing to test); flattening a crooked scan that
arrives as a PDF; a real photo of Sam's part from Sam's phone, which is the
test that matters and is his to take.

## A photo read by homr (#100)

A photo of the page is read on the phone by homr
(https://github.com/liebharc/homr), the open source reader that was trained
on camera pictures. This app's own reader (#98, above) was built on our own
engraving and read none of ten real pictures of sheet music; homr read our
test photo bar for bar and six of the ten.

**What is in the build**

| piece | where | whose |
| --- | --- | --- |
| the engine | `Vendor/omr-homr-ios`, Swift package `OMRHomrIOS` | a Swift port of homr by yishengjiang99 (github.com/yishengjiang99/omr-sheet-cam at 0586a35), AGPL-3.0-or-later. Not ours. `VENDORED.md` in it lists the two things changed. |
| ONNX Runtime 1.24.2 | a binary the package's manifest names | Microsoft's, MIT. SwiftPM checks it against the checksum Microsoft's own package declared. |
| three models, 98 MB | `Models/models/`, copied into the app as `models/` | homr's (segnet 308, encoder and decoder 617). Not in git: `bash scripts/fetch-photo-models.sh`, which checks each SHA-256. |
| `Engine/PhotoReader.swift` | ours | the only file that touches the engine |
| `Import/HomrMusicXML.swift` | ours | the engine's symbols written as MusicXML |

**The path of a photo.** `PhotoReader.chart(from:)` turns the picture the way
the camera held it and makes it no bigger than 2400 on its long side, hands
its pixels to the engine, and takes back the first voice's symbols and a grid
for every staff. `HomrMusicXML` writes those symbols as MusicXML, so what is
kept is the SHAPE the website keeps (`ChartReading`: MusicXML, a box per
staff with its tilt, an x per note) and `MusicXMLScore` is the one converter for both
products. The page that is kept is the photo made level (below), as a JPEG in a PDF 612
points wide, and the reading rides beside it as `<name>.reading.json`.
`ScoreImporter` opens a chart with a reading from the reading and never asks
the engine again. Removing a chart removes its reading.

**The kept page is the photo made level (#106).** A photo is seldom level,
and a part whose staves slope across the card is hard to read. The engine's
grid says how each staff lies, so `PageLevel` (`Import/PageLevel.swift`)
moves the picture up or down, column by column, until every staff's middle
line is straight: by the staff's own slope at the staff, by a blend of its
neighbours' between staves, and never sideways, so a note's x is still what
the engine said. The reading then has level boxes with no `tilt`. It is the
website's `levelPixels` in `index.html`, the same arithmetic: change one and
change the other.

| measured on the test photo, 1800 x 2400 | |
|---|---|
| each staff's drop across its width, as taken | 75, 80 and 60 rows |
| the same staves in the levelled picture, measured by the website's `staffLie` | -2, 2 and -2 rows |
| time to level, release build on this Mac | 0.11 s |

What it does not do: a page that curls stays curled (a straight line per
staff is what is measured), and stems keep the lean the camera gave them.
Build 11 kept the photo as taken with a `tilt` on every staff; those charts
still open, and the next paragraph is how. `HomrReaderTests` measures the
kept PDF's staves with nothing the app uses and expects them level.

**A reading can say how each staff lies.** The
test photo's staves end 80 rows lower on the right than they start on the
left, twice their own height. A staff's box in the reading is its own five
lines at the middle of its width (`h` is top line to bottom line), and
`tilt` is how much further down the page its right end is, from a straight
line fitted through the engine's grid. `MusicXMLScore` slides each note down
the staff by its x and lets the line's strip reach both ends. Before that a
level box put the playing note's box most of a staff off the note at both
ends of every line. The website's engine gives only a box around the whole
sloping staff, so the page measures the tilt itself in the picture's pixels
(`staffLie` in `index.html`) and lands within two rows of 2400 of this
engine's answer on the same photo. Check a change by drawing
the places from `scripts/score-golden/reading-phone-band-room-march.txt`
over the photo and LOOKING. What that picture also shows: a note's height
is right, and its x is only as good as the engine's attention, up to a
note's width to one side in places.

**homr reads the bottom number of a time signature and not the top.** Its
vocabulary has `timeSignature/4` and nothing for the 3 in 3/4. The top number
is what most bars under that signature add up to (`HomrMusicXML.meters`), most
and not the first because a part often opens on a pickup.

**homr's accidental is the note's own.** A B in F major comes as `B4 b`
whether or not a flat is printed on it, so the key is not applied a second
time.

**What is left out on purpose:** a piano's left hand (`lower` positions),
grace notes, dynamics, slurs and ties. One line of music is what a band part
is. A second part on the page (a second voice in homr's sense) is not read.

**A build without the models still builds.** `PhotoReader.isAvailable` is
false, the charts card falls back to the #98 path and says so in the log, the
engine tests skip loudly, and `testflight.sh` refuses to upload it. That is
so a clone opens and runs without a 98 MB download.

**Nothing goes over the network.** The models are in the bundle and
`testflight.sh` now looks for networking symbols inside every framework in
the archive as well as the app's own binary.

**Apple refuses the framework as Microsoft ships it.** ONNX Runtime's
Info.plist says its minimum iOS is 15.1 and the binary linked for this app
says 17.0, and the upload comes back "Invalid Bundle ... does not support the
minimum OS Version specified in the Info.plist" (90208). The first upload of
build 11 got exactly that, and nothing local warns of it. `testflight.sh`
now sets every embedded framework's plist to what its binary says before
the export, and fails if altool prints UPLOAD FAILED, which it does with
exit status 0.

**The licence.** homr and the Swift port are AGPL. The charts card says "Uses
homr (https://github.com/liebharc/homr), licensed under AGPL-3.0", the words
homr asks an app to carry, and the source of everything in the build is in
this public repository. Ryan settled the question on 2026-12-21: the app
ships as it is. Version 2.4 build 12 went to App Review that day and went live on 2026-12-23.

**Measured** (2026-12-14):

| where | what | result |
| --- | --- | --- |
| Mac (Intel i7), the engine's own command line, release build, CPU | `photo-band-room-march.png`, 3024 x 4032 | 16 of 16 bars identical to the PDF's, 52 notes, 24 s (the staff finder is 13 s of it) |
| same | `photo-small-band-room-march.png` | 16 of 16, 24 s |
| same | ten real pictures (#100) | 6 read as music, 3 no staff found, 1 bad staff geometry. homr itself: 5, and the sixth is the page with a dynamic on it, which read once the vocabulary had the token |
| simulator, debug build, CPU | the test photo through `PhotoReader` | 56 notes and rests, every bar right, 325 s. A debug build runs the engine's Swift unoptimized, which is all of that time |
| simulator, debug build, CoreML | the same | 3 staves found, 69 WRONG notes |
| iPhone 16 Pro, iOS 27.2, optimized build, CPU | the test photo through `PhotoReader`, picked up from the app's Documents | 16 of 16 bars identical to the PDF's, 56 notes and rests each with a place, 3 staves: 0.2 s to start and 6.9 s to read |
| same phone, CoreML | the same | 16 of 16 as well: 10.1 s to start (the first time, compiling the encoder) and 12.8 s to read |

**The models run on the CPU** (`PhotoReader.processor`), because on a real
phone it is the faster of the two and both are right: 7 seconds a page
against 23. CoreML is the engine's own default; it stays behind
`-photoEngine coreML` in a debug build. In the Intel simulator CoreML reads
the test photo WRONG (69 notes), which is the simulator and not CoreML, and
is one more reason the tests run the CPU. Not measured: an older phone, an
iPad, memory, and any photo a student took. To measure on a phone,
unlocked (a locked phone takes no development build and launches nothing):
build Release with `SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG` (optimized,
with the file log and the launch arguments), copy a picture into the app's
Documents with `devicectl device copy to`, launch with `-- <bundle id>
-startTab scales -openChart <name>.png -photoEngine cpu` and then `coreML`,
and read `Documents/diagnostic.log` back: each read writes `[OMR]` lines
with its seconds, staves and notes. The reading itself is in `Library/
Application Support/Charts/<name>.reading.json`.

**Check a change** with `HomrReaderTests`: the symbols recorded for the test
photo have to come out as the sample chart's sixteen bars with no engine at
all, and then the engine itself reads the photo file in the simulator and
has to say the same. The second is slow in the simulator, three to five
minutes, because a debug build runs the engine's Swift unoptimized. It
writes its reading to the simulator's tmp and prints where: that file is
`Fixtures/reading-phone-band-room-march.json`, which `make-golden.sh` and
`check-score.js` hold the website's converter to, so copy it over when the
engine's answer changes.

## The wavetable cache

`SawtoothTable` caches single-cycle band-limited sawtooths by harmonic count.
The table depends only on how many harmonics fit under Nyquist, not on the
pitch, so there are at most 64 distinct tables in the app. Rebuilding per note
cost about 131,000 `sin()` calls each time and dominated rendering: the test
suite went from 53 seconds to 19 when this landed.

## The engine lies when it stalls

The single hardest bug in this app so far, and the one most likely to be
reintroduced by someone tidying up "defensive" code.

**Symptom:** the click died the moment the phone locked and the screen went
dark. It kept working when the app was merely backgrounded with the phone
unlocked.

**Everything that was NOT wrong**, each checked on the device rather than
reasoned about:

| checked | result |
|---|---|
| `UIBackgroundModes` in the built app | present |
| `UIBackgroundModes` read from inside the RUNNING process | present |
| background time iOS grants | unlimited, so it is treated as a background-audio app |
| `AVAudioSession` category | `.playback`, no options |
| `setActive(true)` during the stall | succeeds |
| `engine.isRunning` during the stall | `true` |
| player node `isPlaying` during the stall | `true` |
| the player's buffer queue during the stall | full |
| the device's render clock during the stall | still advancing |
| CoreHaptics (disabled for one build to test it) | not the cause |

Every indicator reported health while no sound came out. **The only signal that
told the truth was the player node's own sample time, which stopped moving.**
Rebuilding the audio graph brought the click back **on a still-dark screen**,
which is how we know the system had been willing to play the whole time.

**Fix:** `Metronome.detectAndRepairStall()`. The scheduler already wakes every
40 ms, so it watches the player's clock and, after half a second of no movement
with a full queue, tears the graph down and rebuilds it, resuming from the next
unplayed beat. Measured after the fix: one recovery at the moment of locking,
then skew flat at a constant offset for the rest of the run, which is a click
that is perfectly even and merely behind wall clock by the dead time it lost.
Even spacing is the job; wall alignment is not.

The queue-full condition is load-bearing. If the queue were empty, silence would
be our own fault for not feeding it, and restarting the engine would be the
wrong response and would mask a real scheduling bug.

**Two lessons worth keeping:**

1. **Do not trust `engine.isRunning`.** It stays `true` across a stall. So do
   `setActive`, the session state, and the device clock. Trust only whether the
   player's sample time advances.
2. **A debugger changes the answer.** The first "background audio works"
   evidence was gathered under `devicectl --console`, which holds the process
   alive and made a broken feature look fine. Diagnostics for anything involving
   suspension have to come from a file the app writes itself, launched from the
   home screen with nothing attached. See `FileLog`.

## A second bug the same investigation found

The scheduler used to compute its lookahead horizon from `player.playerTime`
and queue only the beats falling inside it. When that clock stalls, the horizon
freezes, so nothing is queued, so the player has nothing to render, so its clock
never advances. A deadlock where each half waits on the other.

Beats are now scheduled **back to back** with `at: nil`, four queued at a time,
so the scheduler never asks what time it is. Timing survives because each buffer
is one whole beat long and its LENGTH places the next beat, with the fractional
period absorbed by alternating between two adjacent lengths. See
`BeatSchedule.bufferLength(forOffset:)` and its tests.

## Haptics are foreground only

CoreHaptics will not play while the app is backgrounded or the device is locked.
That is an iOS rule, not a gap here. The click keeps going, the buzz does not,
and the toggle's subtitle says so, because a feature that silently stops working
reads as broken.

## Divergences from the web version

Recorded here and in issue #2, per its requirement that anything not carried
over is a conscious decision with a reason.

- **A photo of the page is read by homr on both sides, by two different
  programs** (#100). The website runs homr-web in the browser and downloads
  the models on a first photo. The app may download nothing and cannot take
  homr-web (AGPL-only), so it runs a Swift port of homr with the models in
  the bundle: "A photo read by homr" above. The two meet at
  `Import/MusicXMLScore.swift`, which turns either engine's reading into a
  `Score` and is the same code on both. They do not run the same models
  (the website's port is on homr's 396, the app's on 617), so the same photo
  can read a little differently in each.

- **The drill has no text field** (#5). Typing "Bb4" on a phone keyboard while
  holding a mellophone is the wrong input for the situation. The website has the
  same grid of answers since #115 and keeps typing where there is a mouse.
- **The fingering chart is a section of the Trainer tab**, not a permanently
  visible block below every panel. iOS collapses a sixth tab into a "More" list,
  which is worse than a scroll.
- **The staff maths is corrected**, per issue #8 and the section above.
- **`mello-scale-speed` persists.** It did here first; the web version wrote
  it and never read it back until #56 fixed it there too.
- **Charts are on both since #58.** The web version runs a port of this
  reader, timeline and renderer, held to this one line for line by
  `scripts/check-score.js` against goldens made from these sources
  (`scripts/score-golden/make-golden.sh`), Sam's charts included where they
  are on the machine. What the web does not have: sideways lyre cards and
  printed cards (its page view is the director's lines in a column), and
  CCITT, JBIG2 and JPX images in a scan. Its rooms are made from decaying
  noise, not Apple's reverb presets.
- **A picture of the page is taken on both since #98.** The web copy is the
  same flattener and the same vote, held to this one pixel for pixel. What
  differs is around it: the browser decodes the picture (so HEIC only where
  the browser reads it), there is no EXIF focal length (a phone's usual lens
  is assumed), the phone's own picker offers its camera beside its library,
  and every chart made from pictures is asked for a name.
- **The note check and the tuner are on both since #57.** The web copy is the
  same detector, gate and words (`scripts/check-pitch.js` ports
  `NoteCheckTests`), on `getUserMedia`. Its screen scrolls where this one
  measures itself (#35), because a browser's height is the browser's.
- **The instrument can be changed from any screen** (#36), and on the web
  from the chip under the title since #57.
- **Dark only.** The web version is dark, band rooms are dim, and a white screen
  on a music stand at a night game is hostile.
- **iPhone-only, portrait, for v1.** An iPad version of a music-stand app is
  appealing and is not ruled out; shipping the configuration that is already
  proven comes first.
