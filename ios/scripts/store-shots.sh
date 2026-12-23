#!/bin/bash
# Take the App Store screenshots in every language the app speaks (#101).
#
#   bash ios/scripts/store-shots.sh <simulator udid> <Mellophone.app> <out dir>
#   LANGS="es" SHOTS="1 4" bash ios/scripts/store-shots.sh ...   # just those
#
# The simulator has to be an iPhone 17 Pro Max: Apple wants 1320 x 2868. The
# app has to be a DEBUG build, because the launch arguments that drive the
# screens are not in a release one. compose-store-shots.py then puts each
# capture under its headline.
#
# Shot 1 is a real read: the photo in Fixtures/ goes through the app's own
# reader the first time (minutes in a debug build) and the chart it makes is
# kept in the simulator, so the other languages open it at once.
set -euo pipefail
UDID="$1"; APP="$2"; OUT="$3"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ID=com.massfeller.mellophone
LANGS="${LANGS:-en es fr}"; SHOTS="${SHOTS:-1 2 3 4 5 6}"
mkdir -p "$OUT"

xcrun simctl install "$UDID" "$APP"
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged \
  --batteryLevel 100 --wifiBars 3 --cellularBars 4 --dataNetwork wifi
DATA="$(xcrun simctl get_app_container "$UDID" $ID data)"
CHARTS="$DATA/Library/Application Support/Charts"
SAMPLE="$CHARTS/Sample Chart - Band Room March.pdf"
PHOTO="$CHARTS/Band Room March.pdf"

start() { xcrun simctl launch --terminate-running-process "$UDID" $ID "$@" >/dev/null; }

# Wait until the screen has been drawn and has stopped moving. A capture on a
# fixed delay is a white launch screen on a slow day. The note check's scope
# never stops, so "stopped" is a small difference and not none.
capture() {
  local to="$1" last="" now i
  for i in $(seq 1 40); do
    xcrun simctl io "$UDID" screenshot "$to.new.png" >/dev/null 2>&1
    if [[ -n "$last" ]] && python3 -I - "$last" "$to.new.png" <<'P'
import sys
from PIL import Image, ImageChops, ImageStat
a, b = (Image.open(p).convert("L").resize((330, 717)) for p in sys.argv[1:])
dark = ImageStat.Stat(b.crop((0, 0, 330, 25))).mean[0] < 90   # the app is dark, the launch screen is white
sys.exit(0 if dark and ImageStat.Stat(ImageChops.difference(a, b)).mean[0] < 3 else 1)
P
    then mv "$to.new.png" "$to"; rm -f "$to.last.png"; echo "[SHOTS] $(basename "$to") after $i looks"; return; fi
    mv "$to.new.png" "$to.last.png"; last="$to.last.png"
    sleep 1
  done
  echo "[SHOTS] $to never settled" >&2; return 1
}

if [[ ! -f "$SAMPLE" ]]; then
  start -startTab scales
  for i in $(seq 1 60); do [[ -f "$SAMPLE" ]] && break; sleep 1; done
fi
if [[ ! -f "${PHOTO%.pdf}.reading.json" ]]; then
  echo "[SHOTS] reading the photo with the app's own reader, this takes minutes"
  mkdir -p "$DATA/Documents"
  cp "$HERE/MellophoneTests/Fixtures/photo-band-room-march.png" "$DATA/Documents/Band Room March.png"
  start -startTab scales -openChart "Band Room March.png"
  for i in $(seq 1 900); do [[ -f "${PHOTO%.pdf}.reading.json" ]] && break; sleep 1; done
  [[ -f "${PHOTO%.pdf}.reading.json" ]] || { echo "[SHOTS] the photo was not read" >&2; exit 1; }
fi

for lang in $LANGS; do
  case $lang in en) locale=en_US;; es) locale=es_MX;; fr) locale=fr_FR;; esac
  L=(-AppleLanguages "($lang)" -AppleLocale $locale)
  for n in $SHOTS; do
    case $n in
      1) start "${L[@]}" -startTab scales -openChart "$PHOTO" -partView music -tapNote 8 ;;
      2) start "${L[@]}" -startTab scales -openChart "$SAMPLE" -partView names -checkNote 3 -listenFake 349.2 ;;
      3) start "${L[@]}" -startTab scales -openChart "$SAMPLE" -partView names -tapNote 5 ;;
      # Written C5 on a mellophone is open, and so is G4: the horn is playing
      # the G4 (concert C4), which no fingering chart can tell a student.
      4) start "${L[@]}" -startTab scales -openChart "$SAMPLE" -partView names -checkNote 3 -listenFake 261.6 ;;
      5) start "${L[@]}" -mello-instrument tuba -startNote G2 ;;
      6) start "${L[@]}" -tune YES -listenFake 352 ;;
    esac
    sleep 3
    capture "$OUT/$lang-$n.png"
  done
done
