#!/usr/bin/env python3
"""The band room poster: one US Letter page with a QR code (#101).

    python3 scripts/make-poster.py <captures dir> [out.pdf]

<captures dir> is what ios/scripts/store-shots.sh wrote (en-1.png, en-2.png,
en-5.png). Writes poster.pdf at the root of the site, so a director can be
sent a link to it. Needs Chrome, qrencode and Pillow.

One code and not two: a wall has iPhones and Androids in front of it, and the
website runs on both and shows an iPhone the app first. ?from=poster is what
edge/worker.js counts, so a scan can be told from any other open.
White paper on purpose: a dark page empties a school printer.
"""
import base64
import io
import os
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PHOTO = os.path.join(ROOT, "ios", "MellophoneTests", "Fixtures", "photo-band-room-march.png")
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
ADDRESS = "https://honkitup.themassfellers.com/?from=poster"


def picture(image, width):
    image = image.convert("RGB")
    image = image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
    out = io.BytesIO()
    image.save(out, "JPEG", quality=88)
    return "data:image/jpeg;base64," + base64.b64encode(out.getvalue()).decode()


def main(captures, out):
    shot = lambda n: Image.open(os.path.join(captures, f"en-{n}.png"))
    photo = picture(Image.open(PHOTO).crop((0, 60, 3024, 2560)), 900)
    chart = picture(shot(1).rotate(90, expand=True), 1200)  # simctl saves a sideways screen upright
    check, horn = shot(2), shot(5)
    # Without the status bar, and as tall as the photo and its chart beside it.
    top = lambda im: picture(im.crop((0, round(im.height * .06), im.width, round(im.height * .995))), 700)
    qr = subprocess.run(["qrencode", "-t", "SVG", "-l", "Q", "-m", "4", "--svg-path", "-o", "-", ADDRESS],
                        check=True, capture_output=True, text=True).stdout
    qr = qr[qr.index("<svg"):]
    html = f"""<!doctype html><meta charset="utf-8"><title>Honk It Up! band room poster</title><style>
@page {{ size: 8.5in 11in; margin: 0 }}
* {{ box-sizing: border-box; margin: 0 }}
body {{ width: 8.5in; height: 11in; padding: .5in .55in; font-family: ui-rounded, -apple-system, sans-serif;
  color: #14171f; display: flex; flex-direction: column; justify-content: space-between; overflow: hidden }}
h1 {{ font-size: 53pt; line-height: 1.02; font-weight: 900; letter-spacing: -.01em }}
.pics {{ display: grid; grid-template-columns: 2.9in 1fr 1fr; gap: .25in }}
.pics img {{ width: 100%; display: block; border-radius: .13in }}
.pics p {{ font-size: 14.5pt; font-weight: 800; line-height: 1.15; margin-bottom: .1in; min-height: 2.3em }}
.arrow {{ text-align: center; font-size: 17pt; line-height: 1.35 }}
.scan {{ display: flex; gap: .35in; align-items: center; border: 4pt solid #14171f; border-radius: .25in; padding: .15in .3in .15in .15in }}
.scan svg {{ width: 2.85in; height: 2.85in; flex: none }}
h2 {{ font-size: 33pt; font-weight: 900; line-height: 1.05 }}
.scan p {{ font-size: 15pt; line-height: 1.3; margin-top: .12in; font-weight: 600 }}
.scan .url {{ font-size: 13.5pt; font-weight: 800; white-space: nowrap }}
footer {{ font-size: 11pt; font-weight: 600; color: #444 }}
</style>
<h1>Take a photo of<br>your part. Hear it.</h1>
<div class="pics">
 <div><p>Your page, played back so you know how it goes.</p><img src="{photo}"><div class="arrow">&#9660;</div><img src="{chart}"></div>
 <div><p>Play a note. See if you hit it.</p><img src="{top(check)}"></div>
 <div><p>Every note's valves, for your horn.</p><img src="{top(horn)}"></div>
</div>
<div class="scan">{qr}<div><h2>Honk It Up!</h2>
 <p>Free. No ads. No account.</p>
 <p>iPhone and iPad: get the app.<br>Android and Chromebook: it runs in your browser.</p>
 <p class="url">honkitup.themassfellers.com</p></div></div>
<footer>Trumpet, mellophone, French horn, euphonium, tuba and sousaphone. Tuner and metronome too. In a browser, add your first photo on wifi: it downloads the reader once, about 150 MB.</footer>
"""
    with tempfile.TemporaryDirectory() as tmp:
        page = os.path.join(tmp, "poster.html")
        with open(page, "w") as f:
            f.write(html)
        subprocess.run([CHROME, "--headless=new", f"--user-data-dir={tmp}/profile", "--no-first-run",
                        "--no-pdf-header-footer", f"--print-to-pdf={os.path.abspath(out)}", "file://" + page],
                       check=True, capture_output=True, timeout=90)
    print(f"[POSTER] {out}: {os.path.getsize(out)} bytes, code opens {ADDRESS}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "poster.pdf"))
