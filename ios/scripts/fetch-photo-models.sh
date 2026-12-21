#!/usr/bin/env bash
#
# fetch-photo-models.sh: the three models the photo reader runs (#100).
#
#   bash ios/scripts/fetch-photo-models.sh
#
# They are homr's (https://github.com/liebharc/homr, release onnx_checkpoints),
# 98 MB together, and go in the app bundle as models/, because this app makes
# no network calls: a student's phone never downloads them. They are not in git.
# Each is checked against the SHA-256 below, the files version 2.4 was measured
# with, and a file that does not match is not kept.
#
# A build with no models still builds and still runs: a photo is then read by
# the app's own reader (#98), which reads our engraving and little else.
# testflight.sh refuses to upload such a build.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Models/models"
SOURCE="https://github.com/liebharc/homr/releases/download/onnx_checkpoints"

MODELS=(
  "60f495496cb41473c0521d0811d8f44b9d5cff892d287974a8aebb3eaee2fa83 segnet_308-3296ccd40960f90ca6ab9c035cca945675d30a0f_fp16"
  "a61d3617e62845aa32622794c614c57e336b60e58efeae7febf3ab5f44e8c90a encoder_pytorch_model_617-b37c78a93962ecd3b4d64c17c1e4e9452e695497_fp16"
  "a9ec701ded132e720807b1d0910bc6ee0677cba1c2807a4d4c82cdf5ba48c691 decoder_pytorch_model_617-b37c78a93962ecd3b4d64c17c1e4e9452e695497"
)

mkdir -p "$DEST"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for entry in "${MODELS[@]}"; do
  want="${entry%% *}"
  stem="${entry#* }"
  file="$DEST/$stem.onnx"
  if [[ -f "$file" ]] && [[ "$(shasum -a 256 "$file" | cut -d' ' -f1)" == "$want" ]]; then
    echo "have   $stem.onnx"
    continue
  fi
  echo "fetch  $stem.zip"
  curl -fL --retry 3 -sS -o "$WORK/$stem.zip" "$SOURCE/$stem.zip"
  mkdir -p "$WORK/$stem"
  unzip -q -o "$WORK/$stem.zip" -d "$WORK/$stem"
  found="$(find "$WORK/$stem" -name "$stem.onnx" | head -1)"
  [[ -n "$found" ]] || { echo "FATAL: $stem.zip holds no $stem.onnx" >&2; exit 1; }
  have="$(shasum -a 256 "$found" | cut -d' ' -f1)"
  [[ "$have" == "$want" ]] || { echo "FATAL: $stem.onnx is $have, expected $want" >&2; exit 1; }
  mv "$found" "$file"
  echo "kept   $stem.onnx"
done

# An older model left beside a newer one would be picked by name order.
for file in "$DEST"/*.onnx; do
  keep=0
  for entry in "${MODELS[@]}"; do [[ "$(basename "$file")" == "${entry#* }.onnx" ]] && keep=1; done
  [[ "$keep" -eq 1 ]] || { echo "remove $(basename "$file") (not one of the three)"; rm -f "$file"; }
done
echo "done: $(du -sh "$DEST" | cut -f1) in $DEST"
