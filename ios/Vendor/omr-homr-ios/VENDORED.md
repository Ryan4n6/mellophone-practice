# omr-homr-ios, as vendored in Honk It Up!

This folder is a copy of `Packages/omr-homr-ios` from
https://github.com/yishengjiang99/omr-sheet-cam at commit 0586a35
(2026-11-25), a Swift port of homr (https://github.com/liebharc/homr).
It is licensed AGPL-3.0-or-later; `LICENSE` and `NOTICE` are the author's
own and are unchanged. It is not this project's code.

Copied on 2026-12-14 (#100). Changed from the original in exactly these ways:

1. `Tests/` and `Sources/omr-test/` are not copied, and `Package.swift` no
   longer names the `omr-test` product, its target, or the test target.
   Nothing else in the manifest is changed.
2. `Sources/OMRHomrIOS/Resources/Vocab/vocabulary.json`: 25 rhythm tokens
   added at the end (ids 260 to 284): `dynamic_pppp` through `dynamic_empty`,
   `clef_G2_8vb`, `clef_G2_8va`, `clef_F4_8vb`, `clef_F4_8va`,
   `octaveShift_8va`, `octaveShift_8vb`, `octaveShiftStop`. homr appended
   these to `build_rhythm()` in `homr/transformer/vocabulary.py` after this
   port was made, and its current models (617) emit them. Without them a
   page with a dynamic on it fails with `invalidVocabulary: Decoder rhythm id
   263`. The first 260 ids are untouched.

No Swift source file is changed. To update: copy the folder again and redo
the two steps above (the second only until the port carries the tokens).

The models it runs are homr's, fetched by `ios/scripts/fetch-photo-models.sh`.
ONNX Runtime 1.24.2 comes as the binary the manifest names; its checksum,
f7100a99...600b54, is the one Microsoft's own Swift package declared for that
release.
