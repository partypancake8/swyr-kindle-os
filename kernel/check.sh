#!/bin/bash
# Proves the kernel is ours, valid for the Kindle Paperwhite 1 bootloader, and
# has this board's drivers. Written before the build. Needs only python3.
#   1. source: the tarball is byte for byte the one Amazon publishes
#   2. image: legacy uImage, both checksums good, ARM/Linux/uncompressed, same
#      load and entry address as the stock kernel, fits the 14 MiB kernel slot
#   3. ours: payload equals the Image built next to it and matches its vmlinux,
#      the version banner is our builder and not Amazon's, not the stock image
#   4. config: read back out of the image itself, equals the shipped .config,
#      and has every driver this board needs
#   5. drivers: each one really is in System.map or present as a module, every
#      module is ARM, carries this kernel's version, resolves all its symbols
#      and is not a copy of a stock module
# Then the rescue ramdisk (written before the build that added it; needs Docker):
#   6. the image carries a built-in ramdisk, ours, and the cable network is built in
#   7. what is in it: init, static ARM programs only, the owner's public key, no Amazon file
#   8. it runs: busybox, the SSH server (with a real login by key), the repair
#      programs and flash commands, on an emulated Cortex-A8 with this kernel's version
#   9. size, against the kernel slot and against the bootloader's load window
# Then kernel/kexec, the way to start our kernel without flashing (written before its build):
#  10. the module: built for Amazon's running kernel, same version string and same layout as
#      its own modules, every name it needs is in the real stock kernel image
#  11. the loader program starts on an emulated Cortex-A8 under the stock kernel's version,
#      takes our kernel and refuses damaged files; kexec-boot parses with the Kindle's own shell
# Then the second rescue system:
#  12. it differs from the first one (out/uImage.rescue1) in the ramdisk, "panic=10" and the watchdog driver only:
#      same options otherwise, all 8 modules byte for byte the same, so those of an image built before still fit
#  13. test/cases.sh: the ramdisk of this very uImage runs as the first program of a 2.6.31 on an emulated
#      Cortex-A8 board and does the right thing in every kind of trouble, with its real waiting times
#      The board has the watchdog driver this uImage has, and is given its words about crashes on the command line.
#  14. test/kexec-cases.sh: kexec-boot on that board, under Amazon's watchdog driver: the test of the chip, crashes, and
#      drivers that hang on the way to the jump. KOS_KEXEC_BOOT=FILE runs only 14 and 15, with another kexec-boot
#  15. test/kexec-amazon.sh: kexec-boot with Amazon's own shell and programs and this Kindle's own list of disks, each guard with what it must refuse
#  16. the gate (gate/GATE.txt): test/gate.sh, every step of its writer and every slot that a cut-off leaves, started by the published
#      bootloader in an emulated processor, no word with one of the bits 31 to 28 for the register of the mark (test/gate-words.py, gate-module.c), the
#      watchdog without bit 3, each condition of gate-slot.sh not met; test/gate-jobs.sh, the three device jobs against a pretend Kindle. KOS_GATE=1 runs only 16. It needs
#      Unicorn: made once in S/kernel/uc-venv, from the net
# KOS_UIMAGE=FILE runs only 13, with another uImage; KOS_CASES="..." only some of its cases.
# KOS_OUT=out-next: all of it for the next kernel, "rescue 7" (next/, build.sh next, build.sh board-next): 1 to 13 for that uImage, 13 with its own cases too, 14 and
#      15 for kexec/kexec-boot.next, 16 as it is, for the proven kernel and the first gate. Then only for the next kernel:
#  17. nothing of the proven files changed; the ramdisk differs from rescue 4's in the files of next/ only; flash-kernel with a gate in the slot;
#      test/early-crash.py, a crash before the power chip's driver; test/gate-c.sh, the gate of stage C with both kernels
# Exit 0 only if all of it holds.
set -u
K="${KOS_KERNEL:-/Users/owner/kindle-build/kernel}"
STOCK="${KOS_STOCK:-/Users/owner/kindle-build/fw}"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../engine.sh"	# which Docker
SPAREPUB="${KOS_KEYPUB2:-/Users/owner/kindle-build/keys/kindle-login-spare.pub}"
SPARE="${KOS_KEY2:-/Users/owner/.ssh/kindle-login-spare}"
export KOS_OUT="${KOS_OUT:-out}"; NEXT=; board=test-board; boot=kexec-boot
[ "$KOS_OUT" = out ] || { NEXT=1; board=test-board-next; boot=kexec-boot.next; export KOS_LATE=1; }
T="${KOS_CHECK_TMP:-$K/check${KOS_OUT#out}}"
mkdir -p "$T"
# kexec_cases KEXEC-BOOT LOGDIR, with the ramdisk 13 took out of the uImage: 14
kexec_cases() {
	[ -s "$K/test-board2/kos_kexec.ko" ] || { echo "FAIL  no test kernel, run build.sh board2"; return 1; }
	mkdir -p "$2"
	PATH="/usr/local/bin:$PATH" docker run --rm --privileged --network none -v "$T/cases/ramdisk.cpio:/ramdisk.cpio:ro" -v "$K/test-board2:/board:ro" -v "$1:/kexec-boot:ro" \
		-v "$HERE/kexec/kos-kexec:/kos-kexec:ro" -v "$STOCK/stock:/stock:ro" -v "$HERE/test/kexec-cases.sh:/cases.sh:ro" -v "$2:/o" kindle-os-tools bash /cases.sh ${KOS_CASES:-} >"$2/cases.log" 2>&1
	grep -E '^(ok|FAIL|KEXEC)' "$2/cases.log"
	[ "$(tail -1 "$2/cases.log")" = "KEXEC CASES PASSED" ]
}
amazon_cases() { # KEXEC-BOOT LOG: 15
	KOS_STOCK="$STOCK" bash "$HERE/test/kexec-amazon.sh" "$1" >"$2" 2>&1; local r=$?
	grep -E '^(ok|FAIL|AMAZON)' "$2"
	return $r
}
gate_cases() { # 16
	KOS_STORE="$(dirname "$K")" bash "$HERE/test/gate.sh" >"$T/gate.log" 2>&1; local r=$?; grep -E '^(ok|FAIL|GATE)' "$T/gate.log"
	KOS_STORE="$(dirname "$K")" bash "$HERE/test/gate-jobs.sh" >"$T/gate-jobs.log" 2>&1 || r=1; grep -E '^(ok|FAIL|JOB)' "$T/gate-jobs.log"
	return $r
}
next_cases() { # 17
	local r=0
	python3 -B "$HERE/test/next.py" "$K" "$HERE" "$T/next" || r=1
	PATH="/usr/local/bin:$PATH" docker run --rm --privileged --network none -v "$T/next:/n:ro" -v "$HERE/test/next-flash.sh:/cases.sh:ro" kindle-os-tools bash /cases.sh >"$T/next-flash.log" 2>&1; grep -E '^(ok|FAIL|FLASH)' "$T/next-flash.log"
	[ "$(tail -1 "$T/next-flash.log")" = "FLASH CASES PASSED" ] || r=1
	"$K/uc-venv/bin/python" -B "$HERE/test/early-crash.py" "$K/$KOS_OUT" || r=1
	KOS_STORE="$(dirname "$K")" KOS_NEXT="$K/$KOS_OUT/uImage" bash "$HERE/test/gate-c.sh" >"$T/gate-c.log" 2>&1 || r=1; grep -E '^(ok|FAIL|GATE)' "$T/gate-c.log"
	return $r
}
if [ -n "${KOS_GATE:-}" ]; then gate_cases; exit; fi
if [ -n "${KOS_NEXT_ONLY:-}" ]; then next_cases; exit; fi
if [ -n "${KOS_KEXEC_BOOT:-}" ]; then kexec_cases "$KOS_KEXEC_BOOT" "$T/kexec-cases-other"; nine=$?; amazon_cases "$KOS_KEXEC_BOOT" "$T/kexec-amazon-other.log" && [ $nine = 0 ]; exit; fi
# cases UIMAGE LOGDIR: 13
cases() {
	mkdir -p "$2"
	python3 -I - "$1" "$2/ramdisk.cpio" <<'PY' || return 1
import sys, re
d = open(sys.argv[1], 'rb').read()
# the ramdisk lies in the kernel as it is: the longest chain of cpio entries that ends with the trailer
head = re.compile(rb'070701[0-9a-fA-F]{104}')
best = b''; m = head.search(d)
while m:
    o = p = m.start()
    while head.match(d, p):
        h = [int(d[p + 6 + i * 8:p + 14 + i * 8], 16) for i in range(13)]
        n = d[p + 110:p + 110 + h[11] - 1]
        s = o + ((p - o + 110 + h[11] + 3) & ~3); p = o + ((s - o + h[6] + 3) & ~3)
        if n == b'TRAILER!!!':
            if p - o > len(best): best = d[o:p]
            break
    m = head.search(d, max(p, o + 6))
open(sys.argv[2], 'wb').write(best)
sys.exit(len(best) < 100000)
PY
	# the board with the watchdog driver of this uImage, and its panic= out of its own command line
	b=test-board2; ! grep -aq "mxc_wdt_kernel_feed" "$1" || b=$board
	words=$(python3 -I -c 'import sys, zlib, re
d = open(sys.argv[1], "rb").read(); c = zlib.decompressobj(31).decompress(d[d.index(b"IKCFG_ST") + 8:]).decode()
print(" ".join(re.findall(r"\bpanic=\d+", re.search(r"CONFIG_CMDLINE=\"(.*)\"", c).group(1))))' "$1")
	echo "      board: $b, words about crashes in this uImage: ${words:-none}"
	[ -s "$K/$b/zImage" ] || { echo "FAIL  no test kernel, run build.sh board board2 board-next"; return 1; }
	PATH="/usr/local/bin:$PATH" docker run --rm -i --privileged --network none -e PANIC="$words" -e NEXT=$NEXT -v "$2/ramdisk.cpio:/ramdisk.cpio:ro" -v "$K/$b/zImage:/zImage:ro" \
		-v "$HERE/test/cases.sh:/cases.sh:ro" -v "$2:/o" kindle-os-tools bash /cases.sh ${KOS_CASES:-} >"$2/cases.log" 2>&1 <"$SPARE"
	grep -E '^(ok|FAIL|RESCUE)' "$2/cases.log"
	[ "$(tail -1 "$2/cases.log")" = "RESCUE CASES PASSED" ]
}
if [ -n "${KOS_UIMAGE:-}" ]; then cases "$KOS_UIMAGE" "$T/cases-other"; exit; fi
python3 -I - "$K" "$STOCK" <<'PY'
import sys, os, struct, zlib, hashlib, re, glob
K, STOCK = sys.argv[1:3]
OUT = K + '/' + os.environ['KOS_OUT']
fail = 0
def ok(m): print('ok    ' + m)
def bad(m):
    global fail
    fail = 1
    print('FAIL  ' + m)
def test(c, good, wrong=None):
    if c: ok(good)
    else: bad(wrong or good)
    return bool(c)
def rd(p):
    try:
        with open(p, 'rb') as f: return f.read()
    except OSError as e:
        bad('cannot read %s: %s' % (p, e.strerror)); return b''
def done():
    print('CHECK FAILED' if fail else 'CHECK PASSED'); sys.exit(fail)

# 1. source
SRC = K + '/dl/Kindle_src_5.6.1.1_2634130033.tar.gz'
SRC_SHA = '1383f968c63df16809522b249799a76e194f18e2d803ebf049878e898e410b45'
h = hashlib.sha256()
try:
    with open(SRC, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''): h.update(b)
except OSError: pass
test(h.hexdigest() == SRC_SHA, 'source tarball is Amazon\'s 5.6.1.1 release', 'source tarball missing or altered')

# 2. image format
def uimage(d):
    f = struct.unpack('>7I4B32s', d[:64])
    return dict(magic=f[0], hcrc=f[1], time=f[2], size=f[3], load=f[4], ep=f[5], dcrc=f[6],
                os=f[7], arch=f[8], type=f[9], comp=f[10], name=f[11].rstrip(b'\0').decode('latin1'))
IMG = OUT + '/uImage'
img = rd(IMG)
stock = rd(STOCK + '/uImage')
if len(img) < 64 or len(stock) < 64: done()
u, s = uimage(img), uimage(stock)
body = img[64:]
ok('image: %s, %d bytes, sha256 %s' % (IMG, len(img), hashlib.sha256(img).hexdigest()))
test(u['magic'] == 0x27051956, 'uImage magic')
test(zlib.crc32(img[:4] + b'\0\0\0\0' + img[8:64]) & 0xffffffff == u['hcrc'], 'header checksum good', 'header checksum wrong')
test(u['size'] == len(body) and zlib.crc32(body) & 0xffffffff == u['dcrc'], 'data size and checksum good', 'data size or checksum wrong')
test((u['os'], u['arch'], u['type'], u['comp']) == (5, 2, 2, 0), 'Linux, ARM, kernel, uncompressed', 'wrong image type fields')
test(all(u[k] == s[k] for k in ('os', 'arch', 'type', 'comp', 'load', 'ep')) and u['load'] == 0x70008000,
     'type, load and entry address identical to the stock kernel (0x%08x)' % u['load'], 'type or addresses differ from stock')
test(len(img) <= 14 * 1024 * 1024, 'fits the bootloader\'s 14 MiB kernel slot', 'too big for the kernel slot')
test(body[:4] == stock[64:68], 'first ARM instruction is the kernel entry, same as stock', 'does not start with the ARM kernel entry')

# 3. ours
image, vml = rd(OUT + '/Image'), rd(OUT + '/vmlinux')
test(image == body, 'payload equals the Image we built', 'payload is not the built Image')
def elf(d):
    """sections and symbols of a little endian 32 bit ELF"""
    if d[:7] != b'\x7fELF\x01\x01\x01': return None
    h = struct.unpack('<HHIIIIIHHHHHH', d[16:52])
    sh = [struct.unpack('<10I', d[h[5] + i * h[10]:h[5] + i * h[10] + 40]) for i in range(h[11])]
    st = sh[h[12]]
    def cstr(o): return d[o:d.index(b'\0', o)].decode('latin1')
    secs = [(cstr(st[4] + x[0]),) + x[1:] for x in sh]
    syms = []
    for x in sh:
        if x[1] == 2:
            so = sh[x[6]][4]
            for o in range(x[4], x[4] + x[5], 16):
                n, v, z, i, _, sx = struct.unpack('<IIIBBH', d[o:o + 16])
                if n: syms.append((cstr(so + n), v, i >> 4, sx))
    return dict(type=h[0], machine=h[1], entry=h[3], secs=secs, syms=syms)
e = elf(vml)
if not test(e and e['machine'] == 40 and e['type'] == 2, 'vmlinux is an ARM executable', 'vmlinux is not an ARM executable'): done()
base = 0xC0008000
diff = 0; checked = 0
for n, t, fl, addr, off, size, *_ in e['secs']:
    if t == 1 and fl & 2 and size and addr >= base:
        checked += size
        if image[addr - base:addr - base + size] != vml[off:off + size]: diff += 1
test(checked > 2000000 and not diff, 'Image matches vmlinux section by section (%d bytes)' % checked, 'Image does not match vmlinux')
m = re.search(rb'Linux version (\S+) \(([^)]*)\) \((.*?)\) (#[^\n\0]*)', body)
banner = m.group(0).decode('latin1') if m else ''
rel = m.group(1).decode() if m else ''
test(m and m.group(2).startswith(b'kindle-os@') and b'jenkins' not in body and b'amazon.com' not in body,
     'built by us: ' + banner, 'banner is not ours, or Amazon build strings remain: ' + banner)
test(hashlib.sha256(img).digest() != hashlib.sha256(stock).digest() and rel != '2.6.31-rt11-lab126', 'is not the stock kernel')
test(b'recovery-util' not in body and b'u-boot.bin.sig' not in body, 'Amazon\'s recovery program is not inside the image', 'Amazon\'s recovery program is inside the image')

# 4. config
i = body.find(b'IKCFG_ST')
inner = zlib.decompressobj(31).decompress(body[i + 8:]) if i >= 0 else b''
cfgb = rd(OUT + '/.config')
test(inner and inner == cfgb, 'config stored inside the image equals %s/.config' % OUT, 'config inside the image is missing or differs')
cfg = dict(l.split('=', 1) for l in inner.decode('latin1').splitlines() if re.match(r'CONFIG_\w+=', l))
# area: option -> (symbol when built in, module file when modular)
NEED = {
 'board':        {'MACH_MX50_YOSHIME': ('__mach_desc_MX50_YOSHI', None), 'CPU_V7': ('__v7_setup', None), 'MMC_IMX_ESDHCI': ('sdhci_probe', None), 'MMC_BLOCK': ('mmc_blk_probe', None), 'SERIAL_MXC_CONSOLE': ('mxcuart_console_', None)},
 'e-ink':        {'FB_MXC': ('', None), 'FB_MXC_EINK_PANEL': ('mxc_epdc_fb_probe', 'mxc_epdc_fb.ko'), 'FB_EINK_WAVEFORM': ('einkwf_', 'eink_fb_waveform.ko'), 'REGULATOR_PAPYRUS_V2': ('papyrus_', None), 'MXC_PXP': ('pxp_probe', None)},
 'touch':        {'TOUCHSCREEN_CYPRESS': ('cyttsp_', 'cyttsp.ko'), 'INPUT_EVDEV': ('evdev_', None), 'I2C_MXC': ('mxci2c_probe', None)},
 'wifi':         {'ATH6K_LEGACY': ('ar6000_', 'ar6003.ko'), 'WIRELESS_EXT': ('wireless_send_event', None), 'PACKET': ('packet_', None)},
 'usb gadget':   {'USB_GADGET': ('', None), 'USB_ARC': ('fsl_udc_', 'arcotg_udc_yoshime.ko'), 'USB_ETH': ('eth_bind', 'g_ether.ko'), 'USB_FILE_STORAGE': ('fsg_', 'g_file_storage.ko')},
 'front light':  {'YOSHIME_FL': ('yoshime_fl_', None), 'YOSHIME_FL_PWM': ('', None), 'MXC_PWM': ('pwm_', None)},
 'power':        {'MXC_PMIC_MC13892': ('mc13892_', None), 'REGULATOR_MC13892': ('mc13892_reg', None), 'BATTERY_YOSHI': ('yoshi_battery_', None), 'MXC_MC13892_ADC': ('mc13892_adc_', None), 'YOSHI_PBUTTON': ('yoshi_power_button_', None), 'YOSHIME_HALL': ('yoshime_hall_', None), 'RTC_MC13892': ('mxc_rtc_probe', None), 'SUSPEND': ('suspend_devices_and_enter', None), 'CPU_FREQ_IMX': ('mxc_set_target', None), 'MXC_WATCHDOG': ('mxc_wdt_', None)},
 'small system': {'EXT3_FS': ('ext3_', None), 'VFAT_FS': ('vfat_', None), 'TMPFS': ('shmem_', None), 'BLK_DEV_LOOP': ('loop_', None), 'SQUASHFS': ('squashfs_', None), 'UNIX98_PTYS': ('', None), 'INOTIFY_USER': ('inotify_', None), 'INPUT_UINPUT': ('uinput_', 'uinput.ko'), 'NLS_UTF8': ('init_nls_utf8', 'nls_utf8.ko'), 'IP_PNP': ('', None)},
}
smap = rd(OUT + '/System.map').decode('latin1')
names = [l.split()[2] for l in smap.splitlines() if len(l.split()) == 3]
nameset = set(names)
real = {n for n, v, b, sx in e['syms'] if sx}
test(len(nameset) > 5000 and len(nameset - real) < 5, 'System.map belongs to this vmlinux (%d names)' % len(nameset), 'System.map does not match vmlinux')
mods = {os.path.basename(p): p for p in glob.glob(OUT + '/modules/lib/modules/' + (rel or 'none') + '/**/*.ko', recursive=True)}
for area, opts in NEED.items():
    miss = []; got = []
    for o, (sym, ko) in opts.items():
        v = cfg.get('CONFIG_' + o)
        if v == 'y' and (not sym or any(re.search('^(' + sym + ')', n) for n in nameset)): got.append(o + '=y')
        elif v == 'm' and ko and ko in mods: got.append('%s=m (%s)' % (o, ko))
        elif v == 'm' and not sym and not ko: got.append(o + '=m')
        else: miss.append('%s=%s' % (o, v))
    test(not miss, area + ': ' + ', '.join(got), area + ' missing: ' + ', '.join(miss))

# 5. modules
exports = {n[10:] for n in nameset if n.startswith('__ksymtab_') and not n.startswith('__ksymtab_strings')}
info = {}
for n, p in sorted(mods.items()):
    d = rd(p); x = elf(d)
    if not x or x['machine'] != 40 or x['type'] != 1: bad(n + ' is not an ARM module'); continue
    info[n] = (d, x)
    exports |= {q[0][10:] for q in x['syms'] if q[0].startswith('__ksymtab_')}
stockmods = {hashlib.sha256(rd(p)).hexdigest() for p in glob.glob(STOCK + '/stock/lib/modules/**/*.ko', recursive=True)}
test(stockmods, 'stock modules found for comparison (%d)' % len(stockmods))
nver = nres = 0
for n, (d, x) in info.items():
    v = re.search(rb'vermagic=(\S+)', d)
    if not v or v.group(1).decode() != rel: bad(n + ' was built for another kernel'); nver += 1
    un = sorted({q[0] for q in x['syms'] if q[3] == 0 and q[2] == 1} - exports)
    if un: bad('%s has unresolved symbols: %s' % (n, ' '.join(un[:8]))); nres += 1
    if hashlib.sha256(d).hexdigest() in stockmods or b'jenkins' in d: bad(n + ' is a stock module'); nres += 1
test(info and not nver and not nres, '%d modules: ARM, version %s, all symbols resolve, none copied from stock' % (len(info), rel), 'module problems')
test(os.path.getsize(OUT + '/modules/lib/modules/%s/modules.dep' % rel) > 0 if rel and os.path.exists(OUT + '/modules/lib/modules/%s/modules.dep' % rel) else False, 'modules.dep present')
# what the install scripts ask: SHA256SUMS names the uImage and every driver, and each sum is right
sums = dict(l.split('  ', 1)[::-1] for l in rd(OUT + '/SHA256SUMS').decode().splitlines()); must = ['uImage'] + [os.path.relpath(p, OUT) for p in mods.values()]
test(len(must) == 9 and set(must) <= set(sums) and all(hashlib.sha256(rd(OUT + '/' + f)).hexdigest() == s for f, s in sums.items()), 'SHA256SUMS names the uImage and all 8 drivers, and its %d sums are right' % len(sums), 'SHA256SUMS does not name all of: %s, or a sum is wrong' % ' '.join(must))
done()
PY
one=$?

echo
KEYPUB="${KOS_KEYPUB:-/Users/owner/.ssh/kindle-login-owner.pub}"
python3 -I - "$K" "$STOCK" "$KEYPUB" "$T" "$SPAREPUB" "$HERE" <<'PY'
import sys, os, re, struct, zlib, hashlib, glob
K, STOCK, KEYPUB, T, SPAREPUB, HERE = sys.argv[1:7]
OUT = K + '/' + os.environ['KOS_OUT']; NEXT = os.environ['KOS_OUT'] != 'out'
fail = 0
def test(c, good, wrong=None):
    global fail
    if not c: fail = 1
    print(('ok    ' + good) if c else ('FAIL  ' + (wrong or good)))
    return bool(c)
def rd(p):
    try:
        with open(p, 'rb') as f: return f.read()
    except OSError: return b''
def stop():
    print('RESCUE CONTENT CHECK ' + ('FAILED' if fail else 'PASSED')); sys.exit(fail)
sha = lambda d: hashlib.sha256(d).hexdigest()

# 6. present, ours, network built in
img = rd(OUT + '/uImage'); body = img[64:]
smap = {}
for l in rd(OUT + '/System.map').decode('latin1').splitlines():
    f = l.split()
    if len(f) == 3: smap.setdefault(f[2], int(f[0], 16))
a, b = smap.get('__initramfs_start', 0), smap.get('__initramfs_end', 0)
raw = body[a - 0xC0008000:b - 0xC0008000] if b > a else b''
cpio = zlib.decompressobj(31).decompress(raw) if raw[:2] == b'\x1f\x8b' else raw
def unpack(d):
    r, o = {}, 0
    while d[o:o + 6] in (b'070701', b'070702'):
        h = [int(d[o + 6 + i * 8:o + 14 + i * 8], 16) for i in range(13)]
        n = d[o + 110:o + 110 + h[11] - 1].decode('latin1')
        s = (o + 110 + h[11] + 3) & ~3
        if n == 'TRAILER!!!': return r
        r['/' + n.lstrip('/')] = dict(mode=h[1], uid=h[2], gid=h[3], data=d[s:s + h[6]], dev=(h[9], h[10]))
        o = (s + h[6] + 3) & ~3
    return r
fs = unpack(cpio)
if not test(len(fs) > 20, 'built-in ramdisk: %d entries, %d bytes in the image, %d unpacked' % (len(fs), len(raw), len(cpio)),
            'no built-in ramdisk of ours in the image (%d bytes, %d entries)' % (len(raw), len(fs))): stop()
cfg = dict(l.split('=', 1) for l in rd(OUT + '/.config').decode('latin1').splitlines() if re.match(r'CONFIG_\w+=', l))
test(len(cfg.get('CONFIG_INITRAMFS_SOURCE', '""')) > 2 and cfg.get('CONFIG_BLK_DEV_INITRD') == 'y', 'ramdisk support in the config')
need = {'USB_GADGET': None, 'USB_ARC': 'fsl_udc_probe', 'USB_ETH': 'eth_bind', 'NET': None, 'INET': None, 'PACKET': None,
        'EXT3_FS': 'ext3_fill_super', 'VFAT_FS': None, 'BLK_DEV_LOOP': None, 'MMC_IMX_ESDHCI': None, 'UNIX98_PTYS': None}
miss = [o for o, s in need.items() if cfg.get('CONFIG_' + o) != 'y' or (s and s not in smap)]
test(not miss, 'built into the kernel, no module needed: ' + ' '.join(need), 'not built in: ' + ' '.join(miss))
test('g_ether_on' in smap or any(n.startswith('__param_') and n.endswith('_on') for n in smap) or b'\0g_ether.on\0' in body,
     'the cable network can be switched on and off while running (g_ether.on)')

# 7. contents
init = fs.get('/init', dict(mode=0, data=b''))
test(init['mode'] & 0o170111 == 0o100111 and init['data'].startswith(b'#!'), '/init is an executable script (%d bytes)' % len(init['data']), '/init is missing or not a script')
elfs = {n: e['data'] for n, e in fs.items() if e['mode'] & 0o170000 == 0o100000 and e['data'][:4] == b'\x7fELF'}
def elfinfo(d):
    t, m = struct.unpack('<HH', d[16:20]); ph, n = struct.unpack('<I', d[28:32])[0], struct.unpack('<H', d[44:46])[0]
    fl = struct.unpack('<I', d[36:40])[0]
    types = [struct.unpack('<I', d[ph + i * 32:ph + i * 32 + 4])[0] for i in range(n)]
    return t, m, fl, types
progs = []; badelf = []
for n, d in sorted(elfs.items()):
    t, m, fl, types = elfinfo(d)
    if n.endswith('.ko'):
        if m != 40 or t != 1: badelf.append(n)
        continue
    progs.append(n)
    if m != 40 or t != 2 or fl >> 24 != 5 or fl & 0x400 or 3 in types or 2 in types: badelf.append(n)
test(progs and not badelf, 'programs, all static ARM EABI5: ' + ', '.join('%s %d' % (n, len(elfs[n])) for n in progs), 'not static ARM EABI5: ' + ' '.join(badelf))
def real(n):
    for _ in range(5):
        e = fs.get(n)
        if not e: return None
        if e['mode'] & 0o170000 != 0o120000: return n
        n = os.path.normpath(os.path.join(os.path.dirname(n), e['data'].rstrip(b'\0').decode()))
test(real('/bin/busybox') in elfs and real('/bin/sh') in elfs, 'busybox and /bin/sh present')
test(real('/usr/sbin/dropbear') in elfs, 'SSH server present')
ak = fs.get('/root/.ssh/authorized_keys', dict(mode=0, data=b'', uid=9))
want = [b' '.join(rd(k).split()[:2]) for k in (KEYPUB, SPAREPUB)]
test(all(want) and [b' '.join(l.split()[:2]) for l in ak['data'].strip().splitlines()] == want, 'authorized_keys is exactly %s and %s' % (KEYPUB, SPAREPUB), 'authorized_keys does not match %s and %s' % (KEYPUB, SPAREPUB))
perm = [n for n, m in (('/root/.ssh/authorized_keys', 0o600), ('/root/.ssh', 0o700), ('/root', 0o700)) if n not in fs or fs[n]['mode'] & 0o7777 != m or fs[n]['uid']]
test(not perm, 'key file and folders belong to root and are private', 'wrong permissions: ' + ' '.join(perm))
test(not any(b'PRIVATE KEY' in e['data'] for n, e in fs.items() if n not in elfs), 'no private login key inside')
hk = [n for n in fs if re.search(r'/host_\w+$', n)]
test(hk and all(fs[n]['mode'] & 0o77 == 0 and fs[n]['data'][:20].find(b'ssh-') == 4 for n in hk), 'host key inside: ' + ' '.join(hk), 'no usable host key inside')
nodes = {'/dev/console': (5, 1), '/dev/null': (1, 3), '/dev/urandom': (1, 9), '/dev/ptmx': (5, 2), '/dev/mmcblk0': (179, 0),
         '/dev/mmcblk0p1': (179, 1), '/dev/mmcblk0p3': (179, 3), '/dev/mmcblk0p4': (179, 4), '/dev/loop0': (7, 0)}
badn = [n for n, d in nodes.items() if n not in fs or fs[n]['dev'] != d or fs[n]['mode'] & 0o170000 not in (0o20000, 0o60000)]
test(not badn, 'device nodes in the ramdisk: ' + ' '.join(nodes), 'device nodes missing or wrong: ' + ' '.join(badn))
# Amazon: nothing identical to any stock file, none of their names or build marks
stockh = {}
for root in (STOCK + '/stock', os.path.dirname(STOCK) + '/work/initramfs'):
    for d, _, ff in os.walk(root):
        for f in ff:
            p = os.path.join(d, f)
            if os.path.isfile(p) and not os.path.islink(p) and os.path.getsize(p) > 64: stockh[sha(rd(p))] = p
hit = [n for n, e in fs.items() if len(e['data']) > 64 and sha(e['data']) in stockh]
mark = [n for n, d in elfs.items() if re.search(rb'jenkins|recovery-util|/opt/amazon|com\.lab126', d)]
test(len(stockh) > 1000 and not hit and not mark, 'no Amazon file: nothing matches any of %d stock files, no Amazon build marks' % len(stockh), 'Amazon file inside: ' + ' '.join(hit + mark))
mine = {sha(rd(p)) for p in glob.glob(OUT + '/modules/**/*.ko', recursive=True) + glob.glob(K + '/rescue/bin/*') + ([HERE + '/gate/kos_gate-ours.ko'] if NEXT else [])}
alien = [n for n, d in elfs.items() if sha(d) not in mine]
test(not alien, 'every program and module in it is one we compiled', 'not from our build: ' + ' '.join(alien))
src = {('/' + os.path.relpath(p, HERE + '/rescue/root')): rd(p) for p in glob.glob(HERE + '/rescue/root/**', recursive=True) if os.path.isfile(p)}
if NEXT: src.update({('/' + os.path.relpath(p, HERE + '/next/root')): rd(p) for p in glob.glob(HERE + '/next/root/**', recursive=True) if os.path.isfile(p)})
old = [n for n, d in src.items() if fs.get(n, {}).get('data') != d]
test(src and not old, 'the %d scripts and settings in it are the ones in rescue/root%s' % (len(src), ' and next/root' if NEXT else ''), 'older in the image than in the source: ' + ' '.join(old))
with open(T + '/ramdisk.cpio', 'wb') as f: f.write(cpio)
stop()
PY
two=$?

echo
three=1
[ -s "$T/ramdisk.cpio" ] && [ $two = 0 ] && {
cat >"$T/run.sh" <<'IN'
# In a throwaway container: /r is the ramdisk, its programs run on an emulated Cortex-A8.
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
fail=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
refused() { grep -q "^nothing written: " /fk.log && ok "$1 refuses: $(tail -1 /fk.log | cut -c18-)" || { bad "$1"; cat /fk.log; }; }
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-kos
mkdir /r && cd /r && cpio -idm --quiet --no-absolute-filenames </ramdisk.cpio || bad "ramdisk does not unpack"
[ -e /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc none /proc/sys/fs/binfmt_misc
[ -e /proc/sys/fs/binfmt_misc/arm ] || [ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || echo ':qemu-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-arm-static:F' >/proc/sys/fs/binfmt_misc/register
mount -t proc proc /r/proc; mount -t devpts devpts /r/dev/pts 2>/dev/null; mkdir -p /r/tmp /r/run
R() { chroot /r /usr/bin/env "$@"; }
u=$(chroot /r /bin/busybox uname -rm 2>&1)
[ "$u" = "2.6.31-rt11-kos armv7l" ] && ok "busybox runs: $u, $(chroot /r /bin/busybox 2>&1 | head -1 | cut -d'(' -f1)" || bad "busybox: $u"
for f in /init $(cd /r && grep -rlE '^#! ?/bin/(busybox )?sh' sbin usr/sbin usr/share 2>/dev/null | sed 's,^,/,'); do
	chroot /r /bin/busybox sh -n "$f" && s="$s $f" || bad "sh -n $f"
done
case " $s " in *" /init "*) ok "sh -n passes:$s" ;; *) bad "/init not checked" ;; esac
miss=
for a in dd mount umount tar gzip gunzip wget scp losetup sha256sum mdev insmod dmesg vi hexdump fdisk reboot poweroff switch_root ifconfig udhcpd e2fsck mke2fs fsck.vfat flash-kernel flash-root leave-rescue mount-books; do
	chroot /r /bin/busybox sh -c "PATH=/sbin:/bin:/usr/sbin:/usr/bin; command -v $a" >/dev/null || miss="$miss $a"
done
[ -z "$miss" ] && ok "repair commands all there" || bad "missing commands:$miss"
chroot /r /sbin/e2fsck -V 2>&1 | grep -q '^e2fsck 1' && ok "$(chroot /r /sbin/e2fsck -V 2>&1 | head -1)" || bad "e2fsck does not run"

# the SSH server: listens, refuses a stranger, lets the key in the file log in
v=$(chroot /r /usr/sbin/dropbear -V 2>&1); case "$v" in Dropbear*) ;; *) bad "dropbear -V: $v" ;; esac
ip link set lo up 2>/dev/null || chroot /r /sbin/ifconfig lo 127.0.0.1 up
ssh-keygen -q -t ecdsa -N '' -f /good; ssh-keygen -q -t ecdsa -N '' -f /stranger
cp /r/root/.ssh/authorized_keys /ak.real; cat /good.pub >>/r/root/.ssh/authorized_keys
H=$(ls /r/etc/dropbear/host_* | head -1); H=${H#/r}
chroot /r /usr/sbin/dropbear -F -s -e -r "$H" -D /root/.ssh -p 2223 2>/db.log &
O="-p 2223 -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20"
for i in 1 2 3 4 5 6 7 8; do sleep 1; g=$(ssh $O -i /good root@127.0.0.1 'id -u; uname -r' 2>/ssh.err | tr '\n' ' '); [ -n "$g" ] && break; done
[ "$g" = "0 2.6.31-rt11-kos " ] && ok "SSH server runs, login by key works: $v" || { bad "login by key: '$g'"; cat /ssh.err /db.log; }
ssh $O -i /stranger root@127.0.0.1 true 2>/dev/null && bad "a stranger's key got in" || ok "another key is refused"
ssh $O -o PubkeyAuthentication=no -o PreferredAuthentications=password -v root@127.0.0.1 true 2>&1 | tr -d '\r' | grep -q 'can continue: publickey$' && ok "keys only, no passwords" || bad "the server offers something besides keys"
echo hello >/tmp/x; scp -O -P 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -i /good /tmp/x root@127.0.0.1:/tmp/x && [ "$(cat /r/tmp/x)" = hello ] && ok "scp in works" || bad "scp in"
cp /ak.real /r/root/.ssh/authorized_keys

# flash commands, against files standing in for the storage chip
W=/r/tmp; cp /uImage $W/k.img; truncate -s 20M $W/chip; head -c 266240 /dev/urandom | dd of=$W/chip conv=notrunc 2>/dev/null
printf 'DIAG' | dd of=$W/chip bs=1 seek=$((0xE41000)) conv=notrunc 2>/dev/null
b1=$(head -c 266240 $W/chip | sha256sum)
F() { chroot /r /bin/busybox env PATH=/sbin:/bin:/usr/sbin:/usr/bin KOS_DISK=/tmp/chip KOS_ROOTDEV=/tmp/root "$@"; }
F flash-kernel /tmp/k.img >/fk.log 2>&1 && n=$(stat -c %s /uImage) && [ "$(tail -c +266241 $W/chip | head -c $n | sha256sum)" = "$(sha256sum </uImage)" ] &&
	[ "$(head -c 266240 $W/chip | sha256sum)" = "$b1" ] && [ "$(tail -c +$((0xE41000 + 1)) $W/chip | head -c 4)" = DIAG ] &&
	ok "flash-kernel writes at byte 0x41000, verifies, touches nothing before the slot or after it" || { bad "flash-kernel"; cat /fk.log; }
s1=$(sha256sum <$W/chip)
{ cat /uImage; head -c 12000000 /dev/zero; } >$W/big.img; F flash-kernel /tmp/big.img >/fk.log 2>&1 && bad "flash-kernel took a kernel bigger than the slot" || refused flash-kernel
cp /uImage $W/torn.img; printf 'X' | dd of=$W/torn.img bs=1 seek=100000 conv=notrunc 2>/dev/null; F flash-kernel /tmp/torn.img >/fk.log 2>&1 && bad "flash-kernel took a damaged kernel" || refused flash-kernel
[ "$(sha256sum <$W/chip)" = "$s1" ] && ok "a refused file changes nothing" || bad "a refused file was written"
truncate -s 8M $W/root $W/fs.img; mke2fs -q -F -t ext3 $W/fs.img; F flash-root /tmp/fs.img >/fk.log 2>&1 && cmp -s $W/root $W/fs.img && ok "flash-root writes and verifies" || { bad "flash-root"; cat /fk.log; }
gzip -c $W/fs.img >$W/fs.img.gz; head -c 8388608 /dev/zero >$W/root; F flash-root - <$W/fs.img.gz >/fk.log 2>&1 && cmp -s $W/root $W/fs.img && ok "flash-root takes a compressed image from standard input" || { bad "flash-root from standard input"; cat /fk.log; }
truncate -s 9M $W/fs9.img; mke2fs -q -F -t ext3 $W/fs9.img; F flash-root /tmp/fs9.img >/fk.log 2>&1 && bad "flash-root took an image bigger than the partition" || refused flash-root
[ $fail = 0 ] && echo "RESCUE RUN CHECK PASSED" || echo "RESCUE RUN CHECK FAILED"
exit $fail
IN
PATH="/usr/local/bin:$PATH" docker run --rm --privileged --network none -v "$T/ramdisk.cpio:/ramdisk.cpio:ro" -v "$T/run.sh:/run.sh:ro" \
	-v "$K/$KOS_OUT/uImage:/uImage:ro" kindle-os-tools bash /run.sh >"$T/run.log" 2>&1
three=$?; cat "$T/run.log"
# the last line must be there: a script that stopped halfway proves nothing
[ "$(tail -1 "$T/run.log")" = "RESCUE RUN CHECK PASSED" ] || three=1; }
[ $three = 0 ] || [ $two = 0 ] || echo "FAIL  the ramdisk was not run, see above"

echo
# 9. size
z=$(stat -f %z "$K/$KOS_OUT/uImage" 2>/dev/null || stat -c %s "$K/$KOS_OUT/uImage" 2>/dev/null || echo 0)
four=1
# The bootloader copies the image up from 0x70800000 to 0x70008000: past 0x7F8000 bytes it would overwrite itself.
if [ "$z" -gt 0 ] && [ "$z" -le 14680064 ] && [ "$z" -le $((0x7F8000)) ]; then
	four=0; echo "ok    size: $z bytes, kernel slot 14680064 bytes, $((14680064 - z)) free; under the bootloader's $((0x7F8000)) byte copy window"
else echo "FAIL  size: $z bytes (slot 14680064, copy window $((0x7F8000)))"; fi

echo
X="$(cd "$(dirname "$0")" && pwd)/kexec"
python3 -I - "$(dirname "$X")" "$STOCK" <<'PY'
import sys, os, re, struct, glob
HERE, STOCK = sys.argv[1:3]
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
from kallsyms import load, kallsyms
fail = 0
def test(c, good, wrong=None):
    global fail
    if not c: fail = 1
    print(('ok    ' + good) if c else ('FAIL  ' + (wrong or good)))
    return bool(c)
def rd(p):
    try:
        with open(p, 'rb') as f: return f.read()
    except OSError: return b''
def ko(d):
    """what decides whether a module loads: version string, layout, relocations, names"""
    if d[:7] != b'\x7fELF\x01\x01\x01': return None
    h = struct.unpack('<HHIIIIIHHHHHH', d[16:52])
    if h[0] != 1 or h[1] != 40: return None
    sh = [struct.unpack('<10I', d[h[5] + i * h[10]:h[5] + i * h[10] + 40]) for i in range(h[11])]
    st = sh[h[12]]
    cs = lambda o: d[o:d.index(b'\0', o)].decode('latin1')
    nm = [cs(st[4] + x[0]) for x in sh]
    syms = []
    for x in sh:
        if x[1] == 2:
            so = sh[x[6]][4]
            for o in range(x[4], x[4] + x[5], 16):
                n, v, z, i, _, sx = struct.unpack('<IIIBBH', d[o:o + 16]); syms.append((cs(so + n), v, i >> 4, sx))
    rel, hooks = set(), {}
    for n, x in zip(nm, sh):
        if x[1] != 9: continue
        for o in range(x[4], x[4] + x[5], 8):
            at, inf = struct.unpack('<II', d[o:o + 8]); rel.add(inf & 255)
            if n == '.rel.gnu.linkonce.this_module': hooks[syms[inf >> 8][0]] = at
    mi = d[sh[nm.index('.modinfo')][4]:][:sh[nm.index('.modinfo')][5]] if '.modinfo' in nm else b''
    info = dict(l.split(b'=', 1) for l in mi.split(b'\0') if b'=' in l)
    tm = [x[5] for n, x in zip(nm, sh) if n == '.gnu.linkonce.this_module']
    return dict(vermagic=info.get(b'vermagic', b'').decode(), license=info.get(b'license', b''), this=tm[0] if tm else 0, hooks=hooks,
                rel=rel, flags=h[6], versions='__versions' in nm, need={q[0] for q in syms if q[3] == 0 and q[2] == 1})
stock = {os.path.basename(p): ko(rd(p)) for p in glob.glob(STOCK + '/stock/lib/modules/**/*.ko', recursive=True)}
stock = {n: m for n, m in stock.items() if m}
m = ko(rd(HERE + '/kexec/kos_kexec.ko'))
if test(m and stock, 'kexec module present, %d stock modules to compare with' % len(stock), 'no kexec module, or no stock modules'):
    vm = {x['vermagic'] for x in stock.values()}
    test(vm == {m['vermagic']} and m['vermagic'].startswith('2.6.31-rt11-lab126 '), 'version string "%s" is byte for byte that of all stock modules' % m['vermagic'], 'version string %r, stock %r' % (m['vermagic'], vm))
    test({x['this'] for x in stock.values()} == {m['this']}, 'struct module has the size of the stock ones (%d bytes)' % m['this'], 'struct module %d, stock %s' % (m['this'], {x['this'] for x in stock.values()}))
    test(set(m['hooks']) == {'init_module', 'cleanup_module'} and all(x['hooks'].get(k, v) == v for x in stock.values() for k, v in m['hooks'].items()), 'start and stop functions sit at the same places in it: %s' % m['hooks'], 'module hooks differ: %s' % m['hooks'])
    test(m['flags'] == next(iter(stock.values()))['flags'] and m['rel'] <= set().union(*(x['rel'] for x in stock.values())), 'same ELF flags, and only relocation kinds the stock modules use too')
    test(m['license'] == b'GPL', 'license GPL, so it may use the GPL exports')
    ks = kallsyms(load(STOCK + '/uImage'))
    count = {}
    for _, t, n in ks: count[n] = count.get(n, 0) + 1
    exp = {n[10:] for n in count if n.startswith('__ksymtab_') and not n.startswith('__ksymtab_strings')}
    miss = sorted(m['need'] - exp)
    test(len(exp) > 2000 and m['need'] and not miss, 'all %d functions it links to are exported by the real stock kernel image' % len(m['need']), 'not exported by the stock kernel: ' + ' '.join(miss))
    look = re.findall(r'^\s*\[\w+\]\s*=\s*\{ "(\w+)"', rd(HERE + '/kexec/kos_kexec_main.c').decode(), re.M)
    odd = [n for n in look if count.get(n) != 1 or n.encode() not in rd(HERE + '/kexec/kos_kexec.ko')]
    test(len(look) > 10 and not odd, 'all %d names it looks up while loading are in the stock kernel exactly once' % len(look), 'missing or not unique in the stock kernel: ' + ' '.join(odd))
    test(not m['versions'] and not any(x['versions'] for x in stock.values()) and not any(n.startswith('__crc_') for n in count), 'no symbol checksums to match: neither the stock kernel nor any stock module has them')
# the modules of the gate (part 16): the mark under Amazon's kernel and under ours, and the crash of jobs/mark.sh
K = os.path.dirname(STOCK) + '/kernel/' + os.environ['KOS_OUT']
for f, img, mods in ('kos_gate-amazon', STOCK + '/uImage', STOCK + '/stock/lib/modules'), ('kos_crash', STOCK + '/uImage', STOCK + '/stock/lib/modules'), ('kos_gate-ours', K + '/uImage', K + '/modules'):
    m = ko(rd(HERE + '/gate/' + f + '.ko')); them = [x for x in (ko(rd(q)) for q in glob.glob(mods + '/**/*.ko', recursive=True)) if x]
    if not test(m and them, 'gate/%s.ko present' % f, 'no gate/%s.ko, or nothing to compare with' % f): continue
    exp = {n[10:] for _, _, n in kallsyms(load(img)) if n.startswith('__ksymtab_')}
    test({x['vermagic'] for x in them} == {m['vermagic']} and {x['this'] for x in them} == {m['this']} and m['flags'] == them[0]['flags'] and all(x['hooks'].get(k, v) == v for x in them for k, v in m['hooks'].items()),
         '%s: version string "%s", layout and flags are those of the %d modules of that kernel' % (f, m['vermagic'], len(them)))
    test(m['need'] and m['need'] <= exp, '%s: all %d functions it links to are exported by that kernel' % (f, len(m['need'])), '%s: not exported: %s' % (f, m['need'] - exp))
p = rd(HERE + '/kexec/kos-kexec')
ph, n = (struct.unpack('<I', p[28:32])[0], struct.unpack('<H', p[44:46])[0]) if p[:4] == b'\x7fELF' else (0, 0)
kinds = {struct.unpack('<I', p[ph + i * 32:ph + i * 32 + 4])[0] for i in range(n)}
test(1 in kinds and struct.unpack('<HH', p[16:20]) == (2, 40) and not kinds & {2, 3}, 'loader program: static, ARM, %d bytes' % len(p), 'loader program missing or not a static ARM program')
sys.exit(fail)
PY
five=$?
cat >"$T/kexec.sh" <<'IN'
[ -f /.dockerenv ] || { echo "only inside a container"; exit 1; }
fail=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=1; }
export QEMU_CPU=cortex-a8 QEMU_UNAME=2.6.31-rt11-lab126 QEMU_LD_PREFIX=/stock
P=/x/kos-kexec; Q="qemu-arm-static $P"
o=$($Q 2>&1); [ $? = 2 ] && case "$o" in "usage: kos-kexec"*) true ;; *) false ;; esac && ok "it starts under the stock kernel's version" || bad "it does not start: $o"
o=$($Q --verify /uImage 2>&1) && ok "it takes our kernel: $o" || bad "it refuses our kernel: $o"
o=$($Q --verify /stock.uImage 2>&1) && ok "it takes Amazon's kernel too" || bad "it refuses Amazon's kernel: $o"
no() { o=$($Q --verify $2 2>&1) && bad "it took $1" || { case "$o" in "not started: "*) ok "$1: ${o#not started: }" ;; *) bad "$1: $o" ;; esac; }; }
cp /uImage /t1; printf X | dd of=/t1 bs=1 seek=2000000 conv=notrunc 2>/dev/null; no "one changed byte" /t1
head -c 3000000 /uImage >/t2; no "a file cut off" /t2
cp /uImage /t3; printf '\x71' | dd of=/t3 bs=1 seek=16 conv=notrunc 2>/dev/null; no "a changed header" /t3
head -c 3000000 /dev/zero >/t4; no "something else" /t4
o=$($Q --load /uImage 2>&1) && bad "it claims to have loaded without the module" || { case "$o" in */proc/kos-kexec*) ok "without the module it stops: $(echo "$o" | tail -1)" ;; *) bad "without the module: $o" ;; esac; }
S="qemu-arm-static -L /stock /stock/bin/busybox"
$S sh -n /x/$BOOT && ok "$BOOT parses with the Kindle's own shell: $($S 2>&1 | head -1 | cut -d'(' -f1)" || bad "kexec-boot does not parse"
o=$($S sh /x/$BOOT /uImage 2>&1); case "$o" in "not started: "*) ok "kexec-boot refuses to run here: ${o#not started: }" ;; *) bad "kexec-boot on a machine that is no Kindle: $o" ;; esac
[ $fail = 0 ] && echo "KEXEC RUN CHECK PASSED" || echo "KEXEC RUN CHECK FAILED"
exit $fail
IN
PATH="/usr/local/bin:$PATH" docker run --rm --network none -e BOOT=$boot -v "$X:/x:ro" -v "$T/kexec.sh:/kexec.sh:ro" -v "$K/$KOS_OUT/uImage:/uImage:ro" -v "$STOCK/uImage:/stock.uImage:ro" -v "$STOCK/stock:/stock:ro" \
	kindle-os-tools bash /kexec.sh >"$T/kexec.log" 2>&1
six=$?; cat "$T/kexec.log"
[ "$(tail -1 "$T/kexec.log")" = "KEXEC RUN CHECK PASSED" ] || six=1

echo
# 12. what changed since the first rescue system
python3 -I - "$K" <<'PY'
import sys, zlib, glob, hashlib, os
K = sys.argv[1]; bad = 0
def cfg(p):
    d = open(p, 'rb').read(); return zlib.decompressobj(31).decompress(d[d.index(b'IKCFG_ST') + 8:])
def say(c, m):
    global bad
    bad |= not c; print(('ok    ' if c else 'FAIL  ') + m)
a, b = K + '/out/uImage.rescue1', K + '/' + os.environ['KOS_OUT'] + '/uImage'
say(hashlib.sha256(open(a, 'rb').read()).hexdigest() == '874a8971352436806c9c96141c5abb5feb4dd777eba3e9561e99ad5ccb0901ed', 'the first rescue kernel is kept: ' + a)
x, y = cfg(a).decode().splitlines(), cfg(b).decode().splitlines()
line = [l for l in x if l.startswith('CONFIG_CMDLINE=')][0]
say([l for l in x if l != line] == [l for l in y if not l.startswith('CONFIG_CMDLINE=')], 'every kernel option is the same as in it, except the command line')
say(line[:-1] + ' panic=10"' in y, 'the command line is Amazon\'s with panic=10 added')
u = open(b, 'rb').read()
say(b'\nWINDOW=300\t' in u and b'\n\techo $WINDOW >$WD/mxc_wdt_kernel_feed\n' in u, 'after the hand-over the kernel feeds for a window of 300 seconds')
say(b'mxc_wdt_kernel_feed' in open(b, 'rb').read(), 'the watchdog driver has the time limit')
mods = lambda r: {os.path.basename(p): hashlib.sha256(open(p, 'rb').read()).hexdigest() for p in glob.glob(r + '/modules/**/*.ko', recursive=True)}
x, y = mods(K + '/old/out-rescue1'), mods(K + '/' + os.environ['KOS_OUT'])
say(len(x) == 8 and x == y, 'all 8 modules are byte for byte the same as before')
sys.exit(bad)
PY
seven=$?
echo
cases "$K/$KOS_OUT/uImage" "$T/cases"
eight=$?
echo
kexec_cases "$HERE/kexec/$boot" "$T/kexec-cases"
nine=$?
amazon_cases "$HERE/kexec/$boot" "$T/kexec-amazon.log"
ten=$?
echo
gate_cases
eleven=$?
twelve=0
if [ -n "$NEXT" ]; then echo; next_cases; twelve=$?; fi

if [ $twelve = 0 ] && [ $eleven = 0 ] && [ $seven = 0 ] && [ $eight = 0 ] && [ $nine = 0 ] && [ $ten = 0 ] && [ $one = 0 ] && [ $two = 0 ] && [ $three = 0 ] && [ $four = 0 ] && [ $five = 0 ] && [ $six = 0 ]; then echo "ALL CHECKS PASSED"; exit 0; fi
echo "CHECKS FAILED (kernel $one, ramdisk contents $two, ramdisk run $three, size $four, kexec module $five, kexec program $six, unchanged rest $seven, rescue cases $eight, kexec cases $nine, Amazon's programs $ten, gate $eleven, next kernel $twelve)"; exit 1
