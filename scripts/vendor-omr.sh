#!/bin/bash
# Makes omr/, the photo reader the website runs in a worker (#100).
#
# Run: bash scripts/vendor-omr.sh
#
# omr/ is not this project's code. It is homr-web, a TypeScript port of homr
# (https://github.com/liebharc/homr), as published on npm, bundled into one
# file with esbuild and changed in no other way, beside the one WebAssembly
# build of ONNX Runtime it loads. homr-web is AGPL-3.0-only, so the exact
# version and how the bundle was made are written down here and in
# omr/README.md: anyone can make the same file from the same source.
#
# The page does not import any of it. It starts omr/worker.js as a Worker and
# talks to it in messages (omrStart, omrRead in index.html).
#
# Needs node and npm, and the network. Nothing here runs in the page or in a
# check; it is run by hand when the version below changes.
set -euo pipefail

HOMR_WEB=0.6.3
ESBUILD=0.28.2

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cd "$WORK"
npm init -y > /dev/null
npm install --silent --no-audit --no-fund "homr-web@$HOMR_WEB" "esbuild@$ESBUILD"
# opencv.js names node's modules on a path a browser never takes.
npx esbuild node_modules/homr-web/dist/worker.js --bundle --format=esm --platform=browser \
  --external:fs --external:path --external:crypto --external:module \
  --external:worker_threads --external:os --external:url \
  --log-level=warning --outfile="$ROOT/omr/worker.js"
ORT="node_modules/onnxruntime-web"
cp "$ORT/dist/ort-wasm-simd-threaded.jsep.mjs" "$ORT/dist/ort-wasm-simd-threaded.jsep.wasm" "$ROOT/omr/"
cp node_modules/homr-web/LICENSE "$ROOT/omr/LICENSE"
cp node_modules/homr-web/NOTICE "$ROOT/omr/NOTICE"
node -e "
const v = n => require('./node_modules/' + n + '/package.json').version;
console.log(['homr-web', 'onnxruntime-web', '@techstark/opencv-js', 'delaunator'].map(n => n + ' ' + v(n)).join('\n'));" > "$ROOT/omr/VERSIONS"
echo "[VENDOR] omr/ made from homr-web $HOMR_WEB:"
cat "$ROOT/omr/VERSIONS"
( cd "$ROOT/omr" && shasum -a 256 worker.js ort-wasm-simd-threaded.jsep.mjs ort-wasm-simd-threaded.jsep.wasm )
