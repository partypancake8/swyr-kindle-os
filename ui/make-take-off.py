#!/usr/bin/env python3
"""make-take-off.py   writes take-off.sh: one line with the exact name for every file the look puts on the Kindle."""
import pathlib
here = pathlib.Path(__file__).parent
names = ["patches/2-swyr-ui.lua"] + sorted(f"icons/{p.name}" for p in (here / "icons").iterdir())
out = ["#!/bin/sh",
       "# take-off.sh   runs on the Kindle, sent by remove.sh. Written by make-take-off.py. The patch goes first.",
       "# The icons folder goes only when it is empty. The look changed no setting, so there is none to put back.",
       "cd /mnt/us/koreader || exit 1"]
out += [f"rm -f {n}" for n in names]
out += ["[ ! -d icons ] || rmdir icons", "left=0", "[ ! -e icons ] && [ ! -e patches/2-swyr-ui.lua ] || left=1", "sync", "exit $left", ""]
(here / "take-off.sh").write_text("\n".join(out))
