#!/bin/sh
# check.sh: proves the brand folder is complete. Exit 0 only when every line says ok.
# Needs python3 with Pillow, lua and luac on the Mac. Writes only in its scratch folder.
B=$(cd "$(dirname "$0")" && pwd)
export B
export LOGO=/Users/owner/logo/swyrlogowhite.svg
export T=/Users/owner/kindle-tmp/kindle-os-brand/check
REAL=/Users/owner/kindle-tmp/kindle-control/backup/device-full/koreader/settings.reader.lua
mkdir -p "$T"
bad=0
ok() { echo "ok    $*"; }
no() { echo "FAIL  $*"; bad=1; }

# 1. Screens: size, depth, pure black and white, and the real logo in each. Then the preview.
python3 - <<'PY' || bad=1
import os, re, sys
from PIL import Image
B, LOGO = os.environ["B"], os.environ["LOGO"]
fail = 0
def say(good, text):
    global fail
    print(("ok    " if good else "FAIL  ") + text)
    fail |= not good

# The logo as a table of cells, straight from the path data in the SVG.
cells = set()
for x, y, w in re.findall(r"M(\d+) (\d+)h(\d+)v1h-\d+z", open(LOGO).read()):
    cells |= {(int(x) + i, int(y)) for i in range(int(w))}
say(len(cells) > 500, "logo read from %s, %d cells" % (LOGO, len(cells)))

names = ["boot", "sleep", "shutdown"]
if os.path.exists(B + "/screens/updating.png"): names.append("updating")
images = {}
for n in names:
    p = "%s/screens/%s.png" % (B, n)
    if not os.path.exists(p):
        say(False, n + ".png is missing"); continue
    head = open(p, "rb").read(26)
    im = Image.open(p); im.load(); images[n] = im
    say(im.size == (758, 1024) and head[24] == 8 and head[25] == 0,
        "%s.png is %dx%d, %d bit, PNG colour type %d (0 is grayscale)" % (n, *im.size, head[24], head[25]))
    if im.mode != "L": say(False, n + " mode " + im.mode); continue
    W, H = im.size; px = im.load()
    grey = [(x, y) for y in range(H) for x in range(W) if 0 < px[x, y] < 255]
    # An antialiased edge pixel always has pure black and pure white within two pixels.
    loose = 0
    for x, y in grey:
        near = {px[i, j] for i in range(max(0, x-2), min(W, x+3)) for j in range(max(0, y-2), min(H, y+3))}
        loose += not (0 in near and 255 in near)
    say(loose == 0 and len(grey) < 0.01 * W * H,
        "%s.png is pure black and white, %d edge pixels, %d stray greys" % (n, len(grey), loose))
    # The first block of dark rows from the top is the logo.
    dark = [any(px[x, y] < 128 for x in range(W)) for y in range(H)]
    y0 = y1 = y = dark.index(True); gap = 0
    while y < H and gap < 20:
        if dark[y]: y1, gap = y, 0
        else: gap += 1
        y += 1
    xs = [x for x in range(W) if any(px[x, y] < 128 for y in range(y0, y1 + 1))]
    x0, w, h = xs[0], xs[-1] - xs[0] + 1, y1 - y0 + 1
    s = w // 42
    same = s > 0 and w == 42 * s and h == 40 * s and all(
        (px[x0 + cx * s + s // 2, y0 + cy * s + s // 2] == 0) == ((cx, cy) in cells)
        for cx in range(42) for cy in range(40))
    say(same, "%s.png logo matches the SVG cell for cell, %d px per cell" % (n, s))
    raw = "%s/screens/%s.raw" % (B, n)
    say(os.path.exists(raw) and open(raw, "rb").read() == im.tobytes(), n + ".raw holds the same pixels, 758 bytes per row")

# One labelled grid holding every screen at full size.
p = B + "/preview.png"
if os.path.exists(p):
    pv = Image.open(p).convert("L"); W, H = pv.size; data = pv.tobytes()
    say(True, "preview.png is %dx%d" % (W, H))
    for n, im in images.items():
        r = next(r for r in range(1024) if len(set(im.crop((0, r, 758, r + 1)).tobytes())) > 1)
        row = im.crop((0, r, 758, r + 1)).tobytes()
        at, q = None, data.find(row)
        while q >= 0 and at is None:
            x, y = q % W, q // W - r
            if x + 758 <= W and y >= 0 and y + 1024 <= H and pv.crop((x, y, x + 758, y + 1024)).tobytes() == im.tobytes():
                at = (x, y)
            q = data.find(row, q + 1)
        label = at and at[1] > 70 and min(pv.crop((at[0], at[1] - 70, at[0] + 758, at[1] - 10)).tobytes()) < 60
        say(bool(label), "preview.png shows %s with a label above it" % n)
else:
    say(False, "preview.png is missing")
say([f for f in os.listdir(B) if f.endswith(".png")] == ["preview.png"], "one preview file only")
sys.exit(1 if fail else 0)
PY

# 2. The render script uses the real logo file.
if grep -q "$LOGO" "$B/render.py" 2>/dev/null; then ok "render.py reads the real logo file"; else no "render.py does not name the logo file"; fi

# 3. Syntax.
lua_files=$(find "$B" -name '*.lua' -type f)
[ -n "$lua_files" ] || no "no Lua files"
for f in $lua_files; do
	if luac -p "$f"; then ok "lua syntax ${f#"$B"/}"; else no "lua syntax $f"; fi
done
for f in $(find "$B" -name '*.sh' -type f); do
	if sh -n "$f"; then ok "sh -n ${f#"$B"/}"; else no "sh -n $f"; fi
done

# 4. The name is always lowercase, in contents and in file names.
if grep -rla '[S]wyr' "$B" || find "$B" -name '*[S]wyr*' | grep .; then no "capital S found"; else ok "the name is lowercase everywhere"; fi
if LC_ALL=C grep -rlI "$(printf '\342\200\224')" "$B"; then no "em dash found"; else ok "no em dashes"; fi

# 5. The settings tool on a copy of a real file: only the named keys change,
#    a backup is kept, and running it twice is the same as once.
cat >"$T/compare.lua" <<'LUA'
local before, after, keys = dofile(arg[1]), dofile(arg[2]), dofile(arg[3])
local function flat(t, p, out)
    for k, v in pairs(t) do
        local n = p .. tostring(k)
        if type(v) == "table" and next(v) then flat(v, n .. ".", out)
        else out[n] = type(v) == "table" and "{}" or type(v) .. ":" .. tostring(v) end
    end
    return out
end
local function allowed(k)
    for _, e in ipairs(keys) do
        if k == e.key or k:sub(1, #e.key + 1) == e.key .. "." then return true end
    end
end
local a, b, n = flat(before, "", {}), flat(after, "", {}), 0
for k in pairs(b) do
    if a[k] ~= b[k] then
        n = n + 1
        if not allowed(k) then print("changed " .. k); os.exit(1) end
    end
end
for k in pairs(a) do if b[k] == nil then print("lost " .. k); os.exit(1) end end
if n == 0 then print("nothing changed"); os.exit(1) end
print(n .. " settings changed, all named in keys.lua, nothing lost")
LUA
S="$T/settings.reader.lua"
rm -f "$T/settings.reader.lua.before-swyr"
cp "$REAL" "$S" && chmod 600 "$S"
if sh "$B/koreader/apply-settings.sh" "$S" >"$T/apply.log" 2>&1; then
	cp "$S" "$T/once.lua"
	sh "$B/koreader/apply-settings.sh" "$S" >>"$T/apply.log" 2>&1 || no "apply-settings: second run failed"
	if r=$(lua "$T/compare.lua" "$REAL" "$S" "$B/koreader/keys.lua"); then ok "apply-settings: $r"; else no "apply-settings: $r"; fi
	if cmp -s "$T/once.lua" "$S"; then ok "apply-settings: a second run changes nothing"; else no "apply-settings: second run differs"; fi
	if cmp -s "$REAL" "$S.before-swyr"; then ok "apply-settings: the backup is the original"; else no "apply-settings: no good backup"; fi
else
	no "apply-settings.sh failed, see $T/apply.log"
fi

# 5b. One fixed picture at every sleep: the logo with the name, the same as at the start.
if cmp -s "$B/screens/sleep.png" "$B/screens/boot.png"; then ok "the sleep picture is the start picture"; else no "the sleep picture is another one than the start picture"; fi
if grep -q '"screensaver_type"\] = "random_image"' "$S" && [ "$(ls "$B/system/usr/share/swyr/koreader-sleep" | wc -l | tr -d ' ')" = 1 ]; then ok "sleep: one folder, one picture"; else no "sleep: not the one swyr picture"; fi

# 6. The other pieces exist.
for f in INTEGRATION.txt SOURCES.txt system/etc/os-release system/etc/hostname system/etc/motd system/etc/issue; do
	if [ -s "$B/$f" ]; then ok "$f"; else no "$f is missing"; fi
done
if [ "$(cat "$B/system/etc/hostname")" = swyr-reader ] && grep -qx 'NAME="swyr"' "$B/system/etc/os-release"; then
	ok "OS name swyr, hostname swyr-reader"
else
	no "OS name or hostname"
fi

if [ $bad = 0 ]; then echo "ALL OK"; else echo "NOT READY"; fi
exit $bad
