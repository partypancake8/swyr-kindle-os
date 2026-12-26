#!/usr/bin/env python3
"""Fills ui/icons from the Phosphor pack and from the swyr logo. Run: python3 -I make-icons.py PHOSPHOR_PACKAGE_DIR
The drawings are not changed. Only fill="currentColor" becomes black, as the reader's SVG code does not know that word."""
import pathlib, sys
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
PACK = pathlib.Path(sys.argv[1]) / "assets"
OUT = HERE / "icons"

# The reader's own icon names that get the pack's drawing (same meaning, same place).
OVERRIDE = {
    "home": "house", "plus": "plus", "check": "check", "close": "x", "exit": "x", "cancel": "x", "edit": "pencil-simple",
    "chevron.left": "caret-left", "chevron.right": "caret-right", "chevron.up": "caret-up",
    "chevron.first": "caret-double-left", "chevron.last": "caret-double-right", "back.top": "arrow-u-up-left",
    "bookmark": "bookmark-simple", "book.opened": "book-open", "info": "info",
    "notice-info": "info", "notice-question": "question", "notice-warning": "warning",
    "appbar.filebrowser": "books", "appbar.settings": "gear-six", "appbar.tools": "wrench", "appbar.search": "magnifying-glass",
    "appbar.menu": "list", "appbar.navigation": "compass", "appbar.typeset": "text-aa", "appbar.textsize": "text-t",
    "appbar.crop": "crop", "appbar.rotation": "device-rotate", "appbar.contrast": "circle-half", "appbar.pageview": "article",
    "appbar.pagefit": "frame-corners",
}
# Icons only our patch asks for, by the pack's own name: swyr.<name>
LINE = """
files eye sliders funnel sort-ascending arrows-down-up shuffle-simple play sun moon-stars wifi-high device-mobile hand-tap
compass file-text translate device-tablet timer books export chart-line-up cloud archive newspaper note-pencil user-circle
qr-code dots-three-circle battery-high bookmarks arrows-clockwise lightbulb wrench terminal puzzle-piece bandaids gear-six bug
gear magnifying-glass book-bookmark clock-counter-clockwise cards globe list-magnifying-glass globe-hemisphere-west heart
stack bookmark-simple cloud-arrow-down lifebuoy sign-out hand-waving info chart-bar moon power arrow-clockwise
list-bullets book-open map-trifold grid-four arrow-bend-up-right fast-forward skip-forward arrow-u-up-left arrow-u-up-right
paint-brush text-t text-aa magnifying-glass-plus rows gauge highlighter layout frame-corners cursor-text flag link
folder folder-open folder-plus file check-square pencil-simple trash scissors copy clipboard-text check-circle pause-circle
image article house star eraser rewind list-checks x translate usb upload-simple clock lock bell keyboard ruler
eye-slash folder-star images
""".split()
FILL = "palette cooking-pot book-open music-notes book-bookmark flask airplane-tilt folder arrow-u-up-left books".split()

def take(weight, name, target):
    svg = (PACK / weight / f"{name}-{weight}.svg").read_text()
    assert 'fill="currentColor"' in svg and "<script" not in svg, name
    (OUT / f"{target}.svg").write_text(svg.replace('fill="currentColor"', 'fill="#000000"').strip() + "\n")

OUT.mkdir(exist_ok=True)
for ours, theirs in OVERRIDE.items():
    take("bold", theirs, ours)
for name in sorted(set(LINE)):
    take("bold", name, "swyr." + name)
for name in FILL:
    take("fill", name, "swyr.fill." + name)

# The logo, from the finished sleep picture (8 pixels per cell there), one pixel per cell here.
pic = Image.open(HERE.parent / "brand/screens/sleep.png").convert("L").crop((211, 266, 547, 586))
pic.resize((42, 40), Image.NEAREST).save(OUT / "swyr.logo.png")
print(len(list(OUT.iterdir())), "icons")
