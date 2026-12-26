#!/bin/bash
# Checks services/. Read only apart from a temporary folder. Never touches the Kindle.
#   check.sh          run every check, exit 0 only if all pass
#   check.sh --list   print every stock-system call found in KOReader: token, file:line
#
# DEPENDENCIES.txt rows, separated by " | ":
#   kind | what (one or more tokens, separated by "; ") | source file:line list | what it is for | replacement | provable off the device
# The replacement is one of
#   file: <paths under services/, separated by ", "> [- note]
#   kernel: <path> [- note]
#   rootfs: <what provides it>
#   koreader: <file KOReader ships itself>
#   not needed: <reason>
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
KO="${KO:-/Users/owner/kindle-tmp/kindle-control/backup/device-full/koreader}"
STOCK="${STOCK:-/Users/owner/kindle-build/fw/stock}"
export HERE KO STOCK
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }

python3 -I - "${1:-}" <<'PY' || fail=1
import os, re, struct, sys
HERE, KO, STOCK = (os.environ[k] for k in ("HERE", "KO", "STOCK"))
KEYWORDS = set("if then else elif fi for while until do done case esac in function select time exec eval export unset set local "
               "return exit break continue cd pwd echo printf test [ [[ true false kill trap wait read shift command type env sh ash bash".split())
progs = set()
for d in ("bin", "sbin", "usr/bin", "usr/sbin"):
    progs |= set(os.listdir(os.path.join(STOCK, d)))
progs -= KEYWORDS
hits = set()                                   # (token, file, line)

LCOM, LSTR = re.compile(r"--\[(=*)\["), re.compile(r"\[(=*)\[")

def strip_lua(s):
    """Blank out comments, keep strings and line numbers."""
    out, i, n = [], 0, len(s)
    while i < n:
        m = LCOM.match(s, i)
        if m or s.startswith("--", i):
            if m:
                e = s.find("]" + m.group(1) + "]", i); e = n if e < 0 else e + 2 + len(m.group(1))
            else:
                e = s.find("\n", i); e = n if e < 0 else e
            out.append(re.sub(r"[^\n]", " ", s[i:e])); i = e; continue
        m = LSTR.match(s, i)
        if m:
            e = s.find("]" + m.group(1) + "]", i); e = n if e < 0 else e + 2 + len(m.group(1))
            out.append(s[i:e]); i = e; continue
        c = s[i]
        if c in "\"'":
            j = i + 1
            while j < n and s[j] != c:
                j += 2 if s[j] == "\\" else 1
            out.append(s[i:j + 1]); i = j + 1; continue
        out.append(c); i += 1
    return "".join(out)

PATH = re.compile(r"(?<![\w.}%/~])/(?:sys|proc|dev|etc|usr|var|lib|bin|sbin|opt|mnt|tmp)/[\w./+-]*[\w+-]")
PAIR = re.compile(r"""["'](com\.lab126\.\w+)["']\s*,\s*["'](\w+)["']""")
SHPAIR = re.compile(r"lipc-(?:get|set)-prop\s+(?:-\w+\s+)*(com\.[\w.]+)\s+(\w+)")

def words(text):
    for piece in re.split(r"[;&|\n(){}`]|\$\(|\bthen\b|\bdo\b|\belse\b|\bif\b|\bwhile\b|\buntil\b|!", text):
        piece = re.sub(r"^(\s*[A-Za-z_]\w*=(\"[^\"]*\"|'[^']*'|\S*))*\s*", "", piece)
        w = re.match(r"[\w./+-]+", piece)
        if w and (w.group() in progs or w.group().startswith(("./", "lipc-"))) and w.group() not in KEYWORDS:
            yield w.group()

def common(s, rel):
    ln = lambda p: s.count("\n", 0, p) + 1
    for m in PATH.finditer(s): hits.add((m.group(), rel, ln(m.start())))
    for m in PAIR.finditer(s): hits.add((m.group(1) + " " + m.group(2), rel, ln(m.start(1))))
    for m in SHPAIR.finditer(s): hits.add((m.group(1) + " " + m.group(2), rel, ln(m.start())))
    for m in re.finditer(r"killall\s+-\w+\s+([\w.]+)", s): hits.add(("process " + m.group(1), rel, ln(m.start())))
    return ln

def lua(rel):
    s = strip_lua(open(os.path.join(KO, rel), encoding="utf-8", errors="replace").read())
    ln = common(s, rel)
    for m in re.finditer(r"""require,?\s*\(?\s*["'](lib\w*lipc\w*)["']""", s): hits.add((m.group(1), rel, ln(m.start())))
    for m in re.finditer(r"os\.getenv\([\"'](\w+)[\"']\)", s):
        if m.group(1) in ("STOP_FRAMEWORK", "AWESOME_STOPPED", "CVM_STOPPED", "PILLOW_HARD_DISABLED", "PILLOW_SOFT_DISABLED", "EXT_FONT_DIR", "STARDICT_DATA_DIR"):
            hits.add(("env " + m.group(1), rel, ln(m.start())))
    for m in re.finditer(r"(?:os\.execute|io\.popen|util\.which)\s*\(", s):
        depth, j = 1, m.end()
        while j < len(s) and depth:
            depth += {"(": 1, ")": -1}.get(s[j], 0); j += 1
        for lit in re.finditer(r"\[\[(.*?)\]\]|\"((?:\\.|[^\"\\])*)\"|'((?:\\.|[^'\\])*)'", s[m.start():j], re.S):
            for w in words(next(g for g in lit.groups() if g is not None)): hits.add((w, rel, ln(m.start())))

def shell(rel):
    raw = open(os.path.join(KO, rel), encoding="utf-8", errors="replace").read()
    s = "\n".join(re.sub(r"(^|\s)#.*", "", l) for l in raw.split("\n"))
    ln = common(s, rel)
    for i, l in enumerate(s.split("\n"), 1):
        for w in words(l): hits.add((w, rel, i))
        m = re.search(r"TOGGLED_SERVICES=\"([^\"]*)\"", l)
        for w in (m.group(1).split() if m else []): hits.add(("job " + w, rel, i))
        for m in re.finditer(r"(?:^|\s)(?:start|stop) (lab126\w*)", l): hits.add(("job " + m.group(1), rel, i))

OTHER = re.compile(r"^frontend/device/(kobo|cervantes|pocketbook|remarkable|sony-prstux|android|sdl|bookeen|dummy)|^ffi/(kobolight|input_pocketbook|input_android|input_SDL|framebuffer_(ion|sunxi|pocketbook|android|SDL|qtfb)|qtfb|blight|SDL)|^(l10n|jit|help|cache|history|screenshots|settings|clipboard|common/(turbo|Spore))/")
for root, dirs, files in os.walk(KO):
    dirs.sort()
    for f in sorted(files):
        rel = os.path.relpath(os.path.join(root, f), KO)
        if OTHER.match(rel) or rel.startswith(("settings.reader", "history.lua", "defaults")): continue
        if f.endswith(".lua"): lua(rel)
        elif f.endswith(".sh") or f == "spinning_zsync": shell(rel)

def needed(p):
    d = open(p, "rb").read()
    if d[:5] != b"\x7fELF\x01": return []
    phoff, = struct.unpack_from("<I", d, 28); phsz, phn = struct.unpack_from("<HH", d, 42)
    seg = [struct.unpack_from("<8I", d, phoff + i * phsz) for i in range(phn)]
    dyn = [s for s in seg if s[0] == 2]
    if not dyn: return []
    ents = [struct.unpack_from("<II", d, dyn[0][1] + i) for i in range(0, dyn[0][4], 8)]
    st = next(v for t, v in ents if t == 5)
    off = next(st - s[2] + s[1] for s in seg if s[0] == 1 and s[2] <= st < s[2] + s[5])
    return [d[off + v:d.index(b"\0", off + v)].decode() for t, v in ents if t == 1]
shipped = {f for r, _, fs in os.walk(KO) for f in fs}
for root, _, files in os.walk(KO):
    for f in files:
        p = os.path.join(root, f); rel = os.path.relpath(p, KO)
        with open(p, "rb") as h: magic = h.read(4)
        if magic != b"\x7fELF": continue
        for lib in needed(p):
            if lib not in shipped: hits.add((lib, rel, 0))
        for m in re.finditer(rb"com\.lab126\.\w+|lipc-[a-z-]+[a-z]", open(p, "rb").read()):
            if b"libopenlipclua" not in rel.encode(): hits.add((m.group().decode(), rel, 0))
        if f == "libkoreader-input.so":
            for m in re.findall(rb"goingToScreenSaver[\w,]*", open(p, "rb").read()):
                for ev in m.decode().split(","): hits.add(("event " + ev, rel, 0))

where = lambda f, l: f"{f}:{l}" if l else f
if sys.argv[1] == "--list":
    for t, f, l in sorted(hits): print(t, where(f, l), sep="\t")
    sys.exit(0)

bad = 0
def no(msg):
    global bad; bad += 1
    if bad <= 40: print("FAIL ", msg)
rows, cover = 0, {}
for n, line in enumerate(open(os.path.join(HERE, "DEPENDENCIES.txt"), encoding="utf-8"), 1):
    line = line.rstrip("\n")
    if not line.strip() or line.startswith("#"): continue
    c = [x.strip() for x in line.split(" | ")]
    if len(c) != 6: no(f"DEPENDENCIES.txt:{n}: {len(c)} columns, expected 6"); continue
    rows += 1
    if not all(c): no(f"DEPENDENCIES.txt:{n}: empty column")
    if not re.match(r"(file|kernel|rootfs|koreader|not needed): *\S", c[4]): no(f"DEPENDENCIES.txt:{n}: no replacement: {c[4]!r}")
    if c[4].startswith("file:"):
        for p in c[4][5:].split(" - ")[0].split(","):
            if not p.strip() or not os.path.isfile(os.path.join(HERE, p.strip())): no(f"DEPENDENCIES.txt:{n}: missing file {p.strip()!r}")
    if c[4].startswith("kernel:") and not re.match(r"kernel: */(sys|proc|dev)/|kernel: *netlink", c[4]): no(f"DEPENDENCIES.txt:{n}: kernel interface without a path")
    if not re.match(r"(yes|no|partly)\b", c[5]): no(f"DEPENDENCIES.txt:{n}: last column must start with yes, no or partly")
    for t in c[1].split("; "):
        cover.setdefault(t.strip(), set()).update(x.strip() for x in c[2].split(","))
print(f"info  {len(hits)} uses of {len({h[0] for h in hits})} stock-system things found in KOReader, {rows} rows in DEPENDENCIES.txt")
for t, f, l in sorted(hits):
    if where(f, l) not in cover.get(t, ()): no(f"not listed: {t} at {where(f, l)}")
for t, srcs in cover.items():
    for s in srcs:
        f, _, l = s.partition(":")
        p = os.path.join(KO, f)
        if not os.path.isfile(p): no(f"row {t!r} names a KOReader file that does not exist: {f}"); continue
        if l and not 0 < int(l) <= open(p, "rb").read().count(b"\n") + 1: no(f"row {t!r}: no line {s}")
if bad: print(f"FAIL  dependency table: {bad} problems"); sys.exit(1)
print("ok    every stock-system call in KOReader is listed with its file and line, and every row has a replacement that exists")
PY
[ "${1:-}" = --list ] && exit "$fail"

n=0; b=0
while IFS= read -r -d '' f; do
	head -1 "$f" | grep -aqE '^#! ?/(usr/)?bin/(env )?(ba|da|a)?sh' || case "$f" in *.sh) ;; *) continue ;; esac
	n=$((n + 1))
	if head -1 "$f" | grep -q bash; then bash -n "$f" || { bad "bash -n $f"; b=1; }
	else sh -n "$f" && dash -n "$f" || { bad "sh -n $f"; b=1; }; fi
done < <(find "$HERE" -type f -print0)
[ "$n" -ge 8 ] || { bad "only $n shell scripts found"; b=1; }
[ "$b" -eq 0 ] && ok "$n shell scripts pass sh -n"

n=0; b=0
while IFS= read -r -d '' f; do
	n=$((n + 1)); luac -p "$f" || { bad "Lua syntax: $f"; b=1; }
done < <(find "$HERE" -type f -name '*.lua' -print0)
[ "$n" -ge 4 ] || { bad "only $n Lua files found"; b=1; }
[ "$b" -eq 0 ] && ok "$n Lua files pass a Lua syntax check"

# Build for the target and run the services against a simulated Kindle.
if "$HERE/tests/run.sh"; then ok "services work together on a simulated Paperwhite (tests/run.sh)"; else bad "tests/run.sh"; fi

[ "$fail" -eq 0 ] && echo "PASS" || echo "NOT PASSED"
exit "$fail"
