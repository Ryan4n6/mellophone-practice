#!/usr/bin/env python3
"""The band room poster: one US Letter page with a QR code (#101).

    python3 scripts/make-poster.py [out.pdf]

Writes poster.pdf at the root of the site, so a director can be sent a link
to it. Needs Chrome, qrencode, node, pdftocairo (poppler) and macOS's Futura.

One picture, read from across a room: a line of a real part, and a phone laid
over it that has the same bars and is playing them. The music is our own
sample chart's engraving, enlarged as vectors, so nothing here is a screenshot
to retake when a screen changes. The phone is drawn after the card view: the
note, its valves, Play, and the box on the note that is sounding.

One code and not two: a wall has iPhones and Androids in front of it, and the
website runs on both and shows an iPhone the app first. ?from=poster is what
edge/worker.js counts, so a scan can be told from any other open.
White paper and light gold on purpose: a dark page empties a school printer,
and this one still reads when the printer has no colour.
"""
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
CHART = os.path.join(ROOT, "ios", "Mellophone", "Resources", "Sample Chart - Band Room March.pdf")
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
ADDRESS = "https://honkitup.themassfellers.com/?from=poster"
INK, GOLD = "#14171f", "#f9d65c"
HORNS = [("trumpet", "Trumpet"), ("mellophone", "Mellophone"), ("frenchHorn", "French horn"),
         ("euphonium", "Euphonium"), ("tuba", "Tuba")]

# Where things are on the chart's own page, in points, read off its first line:
# the window the poster shows, the part of it the phone covers, and the head of
# the D5 in bar 2, which a mellophone plays on valve 1.
SCALE = 3.4
WINDOW_X, STAFF_MID = 133.5, 136.8
PHONE = (193.5, 116.6, 110, 40)     # x, y, width, height of the screen
SOUNDING = (269.9, 131.8)


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def horn_drawings():
    """The website's own drawings, so the poster cannot show a different horn."""
    page = open(os.path.join(ROOT, "index.html")).read()
    code = page[page.index("const HORN_DRAWINGS = {"):]
    code = code[:re.search(r"\nfunction hornSVG.*?\n}\n", code, re.S).end()]
    names = ",".join(f"'{k}'" for k, _ in HORNS)
    drawn = run("node", "-e", code + f";console.log([{names}].map(hornSVG).join('\\n'))").strip().split("\n")
    assert len(drawn) == len(HORNS) and all("<svg" in d for d in drawn), "[POSTER] a horn did not draw"
    return "".join(f"<li>{d}<span>{name}</span></li>" for d, (_, name) in zip(drawn, HORNS))


def picture():
    """The line of music, and the phone over it showing the same bars."""
    chart = run("pdftocairo", "-svg", "-f", "1", "-l", "1", CHART, "-")
    chart = chart[chart.index("<defs>"):chart.rindex("</svg>")]
    # The page's own white would cover the box on the sounding note.
    chart, whites = re.subn(r'<rect [^>]*fill="rgb\(100%, 100%, 100%\)"[^>]*/>', "", chart)
    print(f"[POSTER] {whites} white page background(s) taken out")
    x, y, w, h = PHONE
    bar, rim = 13, 2.6
    nx, ny = SOUNDING
    mid = y - bar / 2 + .4
    f = 'font-family="Futura" font-weight="bold"'
    valve = lambda i, down: (
        f'<circle cx="{x + 25 + i * 9}" cy="{mid}" r="3.7" fill="{GOLD if down else "none"}" stroke="{GOLD if down else "#6b7080"}" stroke-width=".5"/>'
        f'<text x="{x + 25 + i * 9}" y="{mid + 1.7}" font-size="4.8" text-anchor="middle" {f} fill="{INK if down else "#9a9fad"}">{i + 1}</text>')
    return f"""<svg class="music" viewBox="{WINDOW_X} {STAFF_MID - 36} {612 / SCALE} 72">
<defs><g id="chart">{chart}</g>
<clipPath id="line"><rect x="133.6" y="104" width="400" height="60"/></clipPath>
<clipPath id="screen"><path d="M{x} {y}h{w}v{h - 5}a5 5 0 0 1 -5 5h{10 - w}a5 5 0 0 1 -5 -5z"/></clipPath></defs>
<g transform="rotate(-4 {WINDOW_X + 306 / SCALE} {STAFF_MID})">
<use href="#chart" clip-path="url(#line)"/>
<rect x="{x - rim}" y="{y - bar - rim}" width="{w + 2 * rim}" height="{h + bar + 2 * rim}" rx="8.5" fill="{INK}" stroke="#fff" stroke-width="2.4" paint-order="stroke"/>
<text x="{x + 4}" y="{mid + 2.9}" font-size="8.4" {f} fill="{GOLD}">D5</text>{valve(0, True)}{valve(1, False)}{valve(2, False)}
<rect x="{x + w - 30}" y="{mid - 4.4}" width="26" height="8.8" rx="2.6" fill="{GOLD}"/>
<path d="M{x + w - 26} {mid - 2.3}v4.6l3.9 -2.3z" fill="{INK}"/>
<text x="{x + w - 20.4}" y="{mid + 2}" font-size="5.6" {f} fill="{INK}">Play</text>
<g clip-path="url(#screen)"><rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#fff"/>
<rect x="{nx - 1.5}" y="{ny - 9}" width="11" height="31" rx="2.6" fill="{GOLD}"/>
<use href="#chart"/></g>
</g></svg>"""


def main(out):
    qr = run("qrencode", "-t", "SVG", "-l", "Q", "-m", "4", "--svg-path", "-o", "-", ADDRESS)
    qr = qr[qr.index("<svg"):]
    html = f"""<!doctype html><meta charset="utf-8"><title>Honk It Up! band room poster</title><style>
@page {{ size: 612pt 792pt; margin: 0 }}
* {{ box-sizing: border-box; margin: 0; padding: 0 }}
body {{ width: 612pt; height: 792pt; position: relative; overflow: hidden; background: #fff; color: {INK};
  font-family: Futura; font-weight: 500; -webkit-print-color-adjust: exact }}
h1, h2 {{ font-family: "Futura-CondensedExtraBold", Futura; font-stretch: condensed; font-weight: 800 }}
h1 {{ position: absolute; left: 34pt; top: 17pt; font-size: 130pt; line-height: .87; letter-spacing: -.025em; white-space: nowrap }}
.music {{ position: absolute; left: 0; top: 289pt; width: 612pt; height: {72 * SCALE}pt; overflow: visible }}
.answer {{ position: absolute; left: 0; right: 0; bottom: 0; height: 276pt; background: {GOLD}; padding: 24pt 34pt 0 }}
.code {{ position: absolute; left: 34pt; top: 24pt; width: 164pt; height: 164pt; background: #fff }}
.code svg {{ width: 100%; height: 100%; display: block }}
.say {{ margin-left: 184pt }}
h2 {{ font-size: 50pt; line-height: .92; letter-spacing: -.01em; margin: -6pt 0 13pt }}
.name {{ font-family: "Futura-CondensedExtraBold", Futura; font-stretch: condensed; font-weight: 800; font-size: 25pt; line-height: 1 }}
.say p {{ font-size: 13pt; line-height: 1.28; margin-top: 8pt }}
ul {{ position: absolute; left: 34pt; right: 34pt; bottom: 24pt; list-style: none; display: flex; justify-content: space-between }}
li {{ display: flex; align-items: center; gap: 6pt; font-size: 11.5pt }}
li svg {{ width: 27pt; height: 25pt }}
</style>
<h1>How does<br>this go?</h1>
{picture()}
<div class="answer"><div class="code">{qr}</div>
<div class="say"><h2>Take a photo.<br>Hear your part.</h2>
<p><span class="name">Honk It Up!</span> Free. No ads, no account.</p>
<p>iPhone and iPad: get the app. Android and Chromebook: it runs in your browser, so add your first photo on wifi.<br><b>honkitup.themassfellers.com</b></p></div>
<ul>{horn_drawings()}</ul></div>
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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "poster.pdf"))
