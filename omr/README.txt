The photo reader
================

This folder is not Honk It Up!'s own code. It is the program that reads a
photo of a page of music, and it runs on your device: your photo is never
sent anywhere.

What it is
----------
homr-web 0.6.3, by jymen (https://github.com/jymen/homr-web), a TypeScript
port of homr 0.7.0, "Homer's Optical Music Recognition", by Christian
Liebhardt (https://github.com/liebharc/homr). Both are licensed under the
GNU Affero General Public License, version 3. The licence is in LICENSE and
the credits homr-web gives are in NOTICE.

  worker.js                          homr-web's worker, with the libraries it
                                     uses (OpenCV.js, Apache-2.0; ONNX Runtime
                                     Web, MIT; delaunator, ISC), put into one
                                     file with esbuild and changed in no
                                     other way
  ort-wasm-simd-threaded.jsep.mjs    ONNX Runtime Web 1.30.0 (MIT), as
  ort-wasm-simd-threaded.jsep.wasm   published on npm
  VERSIONS                           the exact versions

The source
----------
The source of every file here is public, and the same files can be made from
it:

  homr-web   https://www.npmjs.com/package/homr-web/v/0.6.3
             https://github.com/jymen/homr-web
  homr       https://github.com/liebharc/homr
  how these files were made from it:
             scripts/vendor-omr.sh in
             https://github.com/Ryan4n6/mellophone-practice

How Honk It Up! uses it
-----------------------
The page starts worker.js as a separate Worker, hands it a picture, and gets
back MusicXML and where each staff and note is on the page. Nothing of
homr-web is copied into the page, and the page works without it for every
chart that is not a photo.

The models
----------
The reader's trained models are homr's own, unchanged, from its
"onnx_checkpoints" release (https://github.com/liebharc/homr/releases). They
are licensed CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/).
homr builds on oemer (https://github.com/BreezeWhite/oemer, MIT) for the
segmentation models and on Polyphonic-TrOMR
(https://github.com/NetEase/Polyphonic-TrOMR, Apache-2.0) for the
transformer. They are downloaded the first time a photo is added, about
100 to 160 MB depending on the device, and kept in the browser.
