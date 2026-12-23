#!/usr/bin/env python3
"""Put each App Store capture under its headline (#101).

    python3 ios/scripts/compose-store-shots.py <captures dir> <out dir>

Writes <lang>/0N-name.png, 1320 x 2868, RGB with no alpha: Apple fails any
alpha during processing, after the upload has reported success. A search
result shows the first three, so those three carry the reason to download.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1320, 2868
BG, TOP = (14, 17, 23), (38, 45, 66)
WHITE, GOLD, LINE = (245, 246, 250), (255, 213, 79), (66, 74, 98)
HERE = os.path.dirname(os.path.abspath(__file__))
PHOTO = os.path.join(HERE, "..", "MellophoneTests", "Fixtures", "photo-band-room-march.png")

# Two lines each: the first white, the second gold.
SHOTS = [
    ("01-photo-to-music", {
        "en": ("Take a photo.", "Hear your part."),
        "es": ("Toma una foto.", "Escucha tu parte."),
        "fr": ("Prends une photo.", "Écoute ta partie.")}),
    ("02-note-check", {
        "en": ("Play a note.", "See if you hit it."),
        "es": ("Toca una nota.", "Mira si le diste."),
        "fr": ("Joue une note.", "Vois si c'est la bonne.")}),
    ("03-valves", {
        "en": ("Tap any note.", "See the valves."),
        "es": ("Toca cualquier nota.", "Mira los pistones."),
        "fr": ("Touche une note.", "Vois les pistons.")}),
    ("04-wrong-note", {
        "en": ("Right valves,", "wrong note? It tells you."),
        "es": ("¿Pistones correctos,", "nota equivocada?"),
        "fr": ("Bons pistons,", "mauvaise note ? Tu le sais.")}),
    ("05-your-horn", {
        "en": ("Trumpet, mello, horn,", "euphonium and tuba."),
        "es": ("Trompeta, melófono,", "corno, eufonio y tuba."),
        "fr": ("Trompette, mellophone,", "cor, euphonium et tuba.")}),
    ("06-tuner", {
        "en": ("Tune up", "before rehearsal."),
        "es": ("Afina", "antes del ensayo."),
        "fr": ("Accorde-toi", "avant la répétition.")}),
]


def font(size):
    f = ImageFont.truetype("/System/Library/Fonts/SFNSRounded.ttf", size)
    f.set_variation_by_name("Heavy")
    return f


def rounded(image, radius, border=6):
    """The picture with round corners and a thin edge, as a phone has."""
    big = Image.new("RGBA", (image.width + 2 * border, image.height + 2 * border), (0, 0, 0, 0))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius + border, fill=LINE)
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, image.width - 1, image.height - 1), radius, fill=255)
    big.paste(image, (border, border), mask)
    return big


def canvas(lines):
    page = Image.new("RGB", (W, H))
    draw = ImageDraw.Draw(page)
    for y in range(H):
        t = min(1, y / 1500)
        draw.line((0, y, W, y), fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BG)))
    # One size for both lines, as large as the longer one allows.
    size = 136
    while max(draw.textlength(s, font=font(size)) for s in lines) > W - 130:
        size -= 2
    for i, (text, colour) in enumerate(zip(lines, (WHITE, GOLD))):
        draw.text((W / 2, 200 + i * 158), text, font=font(size), fill=colour, anchor="mm")
    return page


def fit(image, width):
    return image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)


def main(captures, out):
    # The part of the photo with the music on it; the rest is empty paper.
    photo = Image.open(PHOTO).convert("RGB").crop((0, 60, 3024, 3060))
    for lang in ("en", "es", "fr"):
        os.makedirs(os.path.join(out, lang), exist_ok=True)
        for n, (name, words) in enumerate(SHOTS, 1):
            path = os.path.join(captures, f"{lang}-{n}.png")
            if not os.path.exists(path):
                continue
            shot = Image.open(path).convert("RGB")
            page = canvas(words[lang])
            if n == 1:
                # simctl saves a sideways screen in the portrait frame.
                shot = shot.rotate(90, expand=True)
                taken = rounded(fit(photo, 1240), 64)
                page.paste(taken, ((W - taken.width) // 2, 480), taken)
                draw = ImageDraw.Draw(page)
                screen = rounded(fit(shot, 1240), 64)
                top = 480 + taken.height + 210
                draw.polygon([(W / 2 - 60, top - 142), (W / 2 + 60, top - 142), (W / 2, top - 68)], fill=GOLD)
                page.paste(screen, ((W - screen.width) // 2, top), screen)
            else:
                screen = rounded(fit(shot, 1100), 120)
                page.paste(screen, ((W - screen.width) // 2, 480), screen)
            page.save(os.path.join(out, lang, name + ".png"), optimize=True)
            print(f"[SHOTS] {lang}/{name}.png")


if __name__ == "__main__":
    main(*sys.argv[1:3])
