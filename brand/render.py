#!/usr/bin/env python3
"""render.py: draws every swyr screen from the real logo file, headless.

    python3 render.py            screens/*.png and screens/*.raw
    python3 render.py preview    the same, then preview.png (needs the KOReader
                                 screenshots saved in SHOTS)

Needs Pillow and rsvg-convert. The logo is read from its own file and never redrawn;
the only change is its fill, white in the file, black here for the white page.
"""
import io, os, subprocess, sys
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
LOGO = "/Users/owner/logo/swyrlogowhite.svg"
FONT = os.path.join(HERE, "koreader/overlay/fonts/swyr/Inter-Bold.ttf")
SHOTS = "/Users/owner/kindle-tmp/kindle-os-brand/shots"

W, H = 758, 1024
CELL = 8            # screen pixels per logo cell: whole numbers keep every edge on a pixel
TEXT = 60           # letter size in pixels, 7 mm on the 212 dpi panel
GAP = 64            # logo to text

SCREENS = {
    "boot": "swyr",
    "sleep": "swyr",            # the same picture as at the start: one logo screen, whatever the Kindle does
    "shutdown": "powered off",
    "updating": "updating",
}


def logo(cell):
    svg = open(LOGO).read()
    assert svg.count('fill="#fff"') == 1, "the logo file changed, look at it before rendering"
    side = str(42 * cell)
    png = subprocess.run(["rsvg-convert", "-w", side, "-h", side, "-b", "white"],
                         input=svg.replace('fill="#fff"', 'fill="#000"').encode(),
                         stdout=subprocess.PIPE, check=True).stdout
    return Image.open(io.BytesIO(png)).convert("L")


def screen(text):
    im = Image.new("L", (W, H), 255)
    mark = logo(CELL)
    font = ImageFont.truetype(FONT, TEXT)
    top = (H - mark.height - GAP - TEXT) // 2 - 24      # a little above the middle looks centred
    im.paste(mark, ((W - mark.width) // 2, top))
    ImageDraw.Draw(im).text((W // 2, top + mark.height + GAP + TEXT), text, font=font, fill=0, anchor="ms")
    # Greys that are nearly white or black, or that do not sit on a black and white edge,
    # only blur on e-ink: make them plain.
    im = im.point(lambda v: 0 if v < 64 else 255 if v > 191 else v)
    px, out = im.load(), im.copy()
    for y in range(top + mark.height, H - 2):
        for x in range(2, W - 2):
            if 0 < px[x, y] < 255:
                near = {px[i, j] for i in range(x - 2, x + 3) for j in range(y - 2, y + 3)}
                if not {0, 255} <= near:
                    out.putpixel((x, y), 0 if px[x, y] < 128 else 255)
    return out


def preview(tiles):
    cols, gap, head = 3, 70, 90
    rows = -(-len(tiles) // cols)
    sheet = Image.new("L", (gap + cols * (W + gap), gap // 2 + rows * (H + head + gap)), 255)
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype(FONT, 44)
    for i, (label, im) in enumerate(tiles):
        x = gap + (i % cols) * (W + gap)
        y = gap // 2 + (i // cols) * (H + head + gap) + head
        draw.text((x, y - 26), label, font=font, fill=0, anchor="ls")
        draw.rectangle((x - 4, y - 4, x + W + 3, y + H + 3), outline=0, width=4)
        sheet.paste(im, (x, y))
    return sheet


def main():
    os.makedirs(HERE + "/screens", exist_ok=True)
    done = {}
    for name, text in SCREENS.items():
        im = done[name] = screen(text)
        im.save("%s/screens/%s.png" % (HERE, name), optimize=True)
        with open("%s/screens/%s.raw" % (HERE, name), "wb") as f:
            f.write(im.tobytes())
    if sys.argv[1:] == ["preview"]:
        shot = lambda n: Image.open("%s/%s.png" % (SHOTS, n)).convert("L")
        preview([
            ("boot", done["boot"]),
            ("first screen (mock)", shot("browser")),
            ("book page, bar on (mock)", shot("page-bar")),
            ("every sleep", done["sleep"]),
            ("shutdown", done["shutdown"]),
            ("installing an update", done["updating"]),
        ]).save(HERE + "/preview.png", optimize=True)


main()
