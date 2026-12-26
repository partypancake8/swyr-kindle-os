"""Part of check.sh 17: the next kernel, "rescue 7", beside the proven one. usage: next.py KERNEL-RESULTS KERNEL-FOLDER FOLDER
Leaves in FOLDER what test/next-flash.sh needs: both ramdisks, both kernels, Amazon's, and the first MB of a slot with each gate."""
import hashlib, importlib.util, os, re, struct, sys, zlib
K, HERE, T = sys.argv[1:4]; fail = 0; sys.path.insert(0, HERE + '/gate'); os.makedirs(T, exist_ok=True)
def say(c, m):
    global fail
    fail |= not c; print(('ok    ' if c else 'FAIL  ') + m)
def rd(p):
    with open(p, 'rb') as f: return f.read()
sha = lambda d: hashlib.sha256(d).hexdigest()
PROVEN = {K + '/out/uImage': 'c14b9822495b9931e657134b63e0ec66601228ed0071775d8d47265312dc3478', HERE + '/kexec/kexec-boot': '64458d677eb4f710f8342db9e4119a55112455c568cb0f865d55ebbd1a31b1a4',
          HERE + '/gate/gate.bin': '134d0b9c238c15082c6f2134711f16ca42599b2072bc350037903b7e4857877d'}
for p, s in PROVEN.items(): say(sha(rd(p)) == s, 'the proven file is as it was: %s' % p)
old, new = rd(K + '/out/uImage'), rd(K + '/out-next/uImage')
name = lambda d: d[32:64].rstrip(b'\0').decode()
banner = lambda d: re.search(rb'Linux version \S+ \([^)]*\) \(.*?\) (#[^\n\0]*)', d).group(1).decode()
say(name(new) == 'swyr rescue 7 2.6.31-rt11-kos' and banner(new).startswith('#7 '), 'its name in the image is "%s", its version text %s' % (name(new), banner(new)))
say(name(old) == 'Linux-2.6.31-rt11-kos' and banner(old).startswith('#1 ') and b'rescue 7' not in old, 'the proven one has neither: "%s", %s' % (name(old), banner(old)))
def ramdisk(d):
    head = re.compile(rb'070701[0-9a-fA-F]{104}'); best = b''; m = head.search(d)
    while m:
        o = p = m.start(); r = {}
        while head.match(d, p):
            h = [int(d[p + 6 + i * 8:p + 14 + i * 8], 16) for i in range(13)]; n = d[p + 110:p + 110 + h[11] - 1]
            s = o + ((p - o + 110 + h[11] + 3) & ~3); p = o + ((s - o + h[6] + 3) & ~3); r[n.decode('latin1').lstrip('/')] = (h[1], h[2], h[3], h[9], h[10], d[s:s + h[6]])
            if n == b'TRAILER!!!':
                if p - o > len(best): best = d[o:p]; files = r
                break
        m = head.search(d, max(p, o + 6))
    return best, files
(a, x), (b, y) = ramdisk(old), ramdisk(new)
root = HERE + '/next/root'; ours = {os.path.relpath(os.path.join(d, f), root) for d, _, ff in os.walk(root) for f in ff} | {'lib/kos_gate.ko'}
diff = {n for n in x.keys() | y.keys() if x.get(n) != y.get(n)}
say(diff == ours and len(x) > 300, 'its ramdisk differs from that of rescue 4 in these files only: %s' % ' '.join(sorted(diff)))
patches = sorted(os.listdir(HERE + '/next/patches')); say(patches == ['0005-early-crash-restarts.patch'], 'and its kernel by %s' % ' '.join(patches))
q = lambda n: rd(HERE + '/kexec/' + n).decode().split('\n')
more = [l for l in q('kexec-boot.next') if l not in q('kexec-boot')]
say(len(more) == 1 and more[0].startswith('\tsleep 5\t') and [l for l in q('kexec-boot.next') if l != more[0]] == q('kexec-boot'), 'kexec-boot.next is kexec-boot and one line: %s' % more[0].strip()[:40])
m = importlib.util.module_from_spec(importlib.util.spec_from_file_location('slot_c', HERE + '/gate/slot-c.py')); m.__spec__.loader.exec_module(m)
import slot as S
def dressed(d, name=None, at=None):
    """the same kernel under another name, or with one byte of it changed, and with good sums again"""
    d = bytearray(d)
    if name: d[32:64] = name.encode().ljust(32, b'\0')
    if at: d[at] ^= 1
    d[24:28] = struct.pack('>I', zlib.crc32(bytes(d[64:]))); d[4:8] = bytes(4); d[4:8] = struct.pack('>I', zlib.crc32(bytes(d[:64]))); return bytes(d)
five, six, other = dressed(new, 'swyr rescue 5 2.6.31-rt11-kos'), dressed(new, 'swyr rescue 6 2.6.31-rt11-kos'), dressed(new, at=len(new) - 5000)
say([m.fits(x) for x in (new, other, six, five, old, rd(S.STORE + '/fw/uImage'))] == [True, True, False, False, False, False], 'slot-c.py lets rescue 7 behind the gate of stage C, and not rescue 6, rescue 5, rescue 4 or Amazon\'s')
torn = m.slot(new, other, 'a'); torn[m.B + 3000000] ^= 1
with open(T + '/starts', 'w') as f: f.write(banner(new) + '\n')
for w, p in ('five', '5'), ('six', '6'):
    if os.path.exists(K + '/old/uImage.rescue' + p):
        with open(T + '/%s.cpio' % w, 'wb') as f: f.write(ramdisk(rd(K + '/old/uImage.rescue' + p))[0])
for n, d in {'old.cpio': a, 'new.cpio': b, 'old.img': old, 'new.img': new, 'amazon.img': rd(S.STORE + '/fw/uImage'), 'gate1': S.slot('amazon', 0), 'five.img': five, 'six.img': six, 'other.img': other,
             'gateC-a': m.slot(new, other, 'a'), 'gateC-b': m.slot(new, other, 'b'), 'gateC-torn': torn, 'gateC-amazon': m.slot(new, rd(S.STORE + '/fw/uImage'), 'b')}.items():
    with open(T + '/' + n, 'wb') as f: f.write(d)
sys.exit(fail)
