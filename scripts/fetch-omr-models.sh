#!/bin/bash
# Gets the photo reader's five model files into omr-models/ (#100).
#
# Run: bash scripts/fetch-omr-models.sh
#
# They are homr's own models (https://github.com/liebharc/homr, weights
# CC BY-SA 4.0), unchanged, from its "onnx_checkpoints" release. They are 212 MB
# and are NOT in git (omr-models/ is ignored): the website serves them from
# https://honkitup.themassfellers.com/omr-models/<sha256>/<file>, and this
# folder is where scripts/check-photo.js looks for them to run the real reader
# on this machine. Each file is checked against the SHA-256 the reader itself
# asks for, so a wrong or half download is never kept.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/omr-models"
SOURCE="https://github.com/liebharc/homr/releases/download/onnx_checkpoints"
mkdir -p "$OUT"

# sha256, file. A browser with WebGPU takes the two fp16 files and the decoder
# (102 MB); one without takes the two full ones and the decoder (157 MB).
MODELS="
60f495496cb41473c0521d0811d8f44b9d5cff892d287974a8aebb3eaee2fa83 segnet_308-3296ccd40960f90ca6ab9c035cca945675d30a0f_fp16.onnx
6ed36640db4ef5d223098b6d5efe4eda97c66b24a2c72faab8a018c749003a8d segnet_308-3296ccd40960f90ca6ab9c035cca945675d30a0f.onnx
9db62d5a6a13c8df2df321af3bcf72c7f81a95d4f876d4f0c202b28f8658087e encoder_pytorch_model_396-f6feedb42ff90087d898b0941a55d040fa6b2903_fp16.onnx
4c16df852b3789f2676b0d49f0545dab0740e4005f7b472c5252add642f5d5eb encoder_pytorch_model_396-f6feedb42ff90087d898b0941a55d040fa6b2903.onnx
3e10fd5ae52d0b86792721922fcd954c283a7ed365de7446425bdabe38f3e57d decoder_pytorch_model_396-f6feedb42ff90087d898b0941a55d040fa6b2903.onnx
"

echo "$MODELS" | while read -r sha file; do
  [ -n "$sha" ] || continue
  if [ -f "$OUT/$file" ] && [ "$(shasum -a 256 "$OUT/$file" | cut -d' ' -f1)" = "$sha" ]; then
    echo "[MODELS] have $file"
    continue
  fi
  # Each archive is unpacked in a folder of its own and only the one file
  # named here is taken out of it.
  work="$(mktemp -d)"
  echo "[MODELS] getting $file"
  curl -sSL --fail -o "$work/model.zip" "$SOURCE/${file%.onnx}.zip"
  unzip -q -o "$work/model.zip" -d "$work/out"
  found="$(find "$work/out" -name "$file" -type f | head -1)"
  if [ -z "$found" ] || [ "$(shasum -a 256 "$found" | cut -d' ' -f1)" != "$sha" ]; then
    echo "[MODELS] FAILED: $file is missing from its archive or is not the file the reader asks for" >&2
    rm -rf "$work"
    exit 1
  fi
  mv "$found" "$OUT/$file"
  rm -rf "$work"
done
echo "[MODELS] all five are in $OUT"
