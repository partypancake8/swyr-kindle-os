#!/usr/bin/env python3
"""compare.py OFF_LOG ON_LOG   the two runs of the checklist must say the same, but for the look named here."""
import re, sys
def norm(line, on):
    line = re.sub("[\u2066-\u2069\u200e\u200f]", "", line)
    if line.startswith("WORDS "):
        out = []
        for w in line[6:].split(" | "):
            w = w.strip()
            w = re.sub(r"^(\d+) \uf016$", r"\1", w)              # the file sign beside the count became a book icon
            if w in ("\u2b06 ../", "\u2b06 .."): w = "UP"         # the up row
            if on and w in ("Library", "Up one folder"): w = "UP"
            if on and w == "Nothing here yet": continue           # added to empty lists, "No items" stays below
            if w.endswith("/") and len(w) > 1: w = w[:-1]         # the slash behind a folder
            if re.fullmatch(r"\d?\d:\d\d.*", w): w = "CLOCK"
            w = re.sub(r"(\d{4}-\d\d-\d\d )?\d?\d:\d\d(:\d\d)?", "TIME", w)   # the time of the run, and its day
            out.append(w)
        line = "WORDS " + " | ".join(out)
    return line
a, b = ([norm(l.rstrip("\n"), i) for l in open(p)] for i, p in enumerate(sys.argv[1:3]))
diff = [(i, x, y) for i, (x, y) in enumerate(zip(a, b)) if x != y]
for i, x, y in diff:
    xs, ys = x.split(" | "), y.split(" | ")
    print(f"line {i+1}\n  off: {' | '.join(w for w in xs if w not in ys)[:300]}\n  on:  {' | '.join(w for w in ys if w not in xs)[:300]}")
for name, l in (("off", a), ("on", b)):
    p = [x for x in l if x.startswith("PASS")]; f = [x for x in l if x.startswith(("FAIL", "ERROR"))]
    print(f"look {name}: {len(p)} passed, {len(f)} failed, {sum(x.startswith('STATE') for x in l)} screens"); print(*f, sep="\n")
print(f"{len(a)} lines off, {len(b)} lines on, {len(diff)} different")
sys.exit(bool(diff) or len(a) != len(b))
