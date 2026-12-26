"""Part of jobs/rest.sh, on the Mac: what is in the rest of the slot? Every line can be checked with xxd on the file it names."""
import collections, glob, hashlib, math, os, re, struct, sys
f = sys.argv[1]; d = open(f, 'rb').read(); B = 4096; AT = 0x4A0000
STORE = os.environ.get('KOS_STORE', '/Users/owner/kindle-build')
print('sha256 %s, %d bytes, slot bytes %d to %d' % (hashlib.sha256(d).hexdigest(), len(d), AT, AT + len(d) - 1))
def verdict(code, m): print('REST: ' + m); sys.exit(code)
# first of all: did anything change since an earlier read? Whatever lies there now, a place that changes is used
blocks = [d[i:i + B] for i in range(0, len(d), B)]; others = []
boot = lambda p: open(p[:-4] + '.boot').read().strip() if os.path.exists(p[:-4] + '.boot') else ''
for g in sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(f)), 'rest-*.bin'))):
    if os.path.samefile(f, g): continue
    e = open(g, 'rb').read()
    if len(e) != len(d): continue
    n = [i for i in range(len(blocks)) if e[i * B:i * B + B] != blocks[i]]
    if n: verdict(1, 'IN USE: %d blocks changed since %s, the first at slot byte %d' % (len(n), os.path.basename(g), AT + n[0] * B))
    others.append(boot(g))
if len(set(d)) == 1: verdict(0, 'UNUSED, every byte is %02X, in this read and %d earlier ones' % (d[0], len(others)))
one = lambda b: b.count(b[0]) == B
runs = []
for i, b in enumerate(blocks):
    k = 'all %02X' % b[0] if one(b) else 'data'
    if runs and runs[-1][0] == k: runs[-1][2] = i
    else: runs.append([k, i, i])
print('%d of %d blocks hold data. The first pieces:' % (sum(not one(b) for b in blocks), len(blocks)))
for k, a, z in runs[:12]: print('      slot bytes %8d to %8d: %s' % (AT + a * B, AT + (z + 1) * B - 1, k))
known = {}
for n, p in ("Amazon's kernel", 'fw/uImage'), ('our kernel', 'kernel/out/uImage'):
    k = open(os.path.join(STORE, p), 'rb').read(); known.update({k[i:i + B]: n for i in range(0, len(k) - B + 1, B) if not one(k[i:i + B])})
for n, c in collections.Counter(known[b] for b in blocks if b in known).items(): print('      %d blocks are the same as blocks of %s' % (c, n))
for m in re.finditer(rb'\x27\x05\x19\x56', d):
    h = d[m.start():m.start() + 64]
    if len(h) == 64: print('      a kernel image header at slot byte %d: "%s", %d bytes' % (AT + m.start(), h[32:].split(b'\0')[0].decode('latin1'), struct.unpack('>I', h[12:16])[0]))
for x in sorted(set(re.findall(rb'Linux version [ -~]{10,90}', d)))[:3]: print('      text: ' + x.decode())
q = collections.Counter(b''.join(b for b in blocks if not one(b))[:1 << 22]); t = sum(q.values()); print('      %.1f bits of 8 in each byte of the data' % -sum(c / t * math.log2(c / t) for c in q.values()))
starts = len(set(x for x in others + [boot(f)] if x))
print('      the same in %d earlier reads, %d different starts of the Kindle' % (len(others), starts))
if starts >= 3: verdict(0, 'UNUSED, old data that nothing changed over %d starts. This file is the way back to it' % starts)
verdict(2, 'OLD DATA, not known yet whether something writes there. Read again until 3 different starts are seen')
