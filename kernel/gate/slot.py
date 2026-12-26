#!/usr/bin/env python3
"""Lays out the main kernel slot with the gate (GATE.txt), on the Mac. Never touches a Kindle.
usage: slot.py FOLDER [OUR-uImage]     writes the box for gate-slot.sh: the blocks of every step and SUMS, and says the sum of SUMS
As a module: box() the same in memory, slot(state) a whole slot of 14 MiB."""
import hashlib, os, struct, sys, zlib
HERE = os.path.dirname(os.path.abspath(__file__))
STORE = os.environ.get('KOS_STORE', '/Users/owner/kindle-build')
B = 4096; SLOT = 14 << 20
AFIRST, CHOICE, OURS = 0x4A0000, 0x4F0000, 0x500000     # the same three numbers are in gate.S and gate-slot.sh
AMAZON = '898a5d0d2c0903643b1149c1f134be89'             # md5 of S/fw/uImage, 1184 blocks
NAME = b'swyr gate 1 2.6.31-rt11-lab126'                # stage.sh takes the slot for Amazon's by the version in here, which is what it starts by itself
ONCE, TRYING, FAILED, DAMAGED = range(0x06200168, 0x06300168, 0x40000)  # the marks, the same words as in gate.S and kos_gate.c

def rd(p):
    with open(p, 'rb') as f: return f.read()
def pad(d): return d + b'\0' * (-len(d) % B)
def head(data, load, name):
    h = lambda c: struct.pack('>7I4B32s', 0x27051956, c, 0, len(data), load, load, zlib.crc32(data), 5, 2, 2, 0, name)
    return h(zlib.crc32(h(0)))
def kernel(d, what):
    """a uImage that both u-boot and the gate would take, without anything behind it"""
    h = struct.unpack('>7I4B32s', d[:64]); n = h[3]
    if not (h[0] == 0x27051956 and zlib.crc32(d[:4] + bytes(4) + d[8:64]) == h[1] and h[4] == h[5] == 0x70008000 and h[7:10] == (5, 2, 2)
            and n % 4 == 0 and 0 < n <= 0x7F0000 and len(d) >= n + 64 and zlib.crc32(d[64:64 + n]) == h[6]): sys.exit('not a kernel for this slot: ' + what)
    return d[:64 + n]
def box(ours=None):
    a = rd(STORE + '/fw/uImage'); o = ours or STORE + '/kernel/out/uImage'
    if hashlib.md5(a).hexdigest() != AMAZON: sys.exit("not Amazon's kernel: " + STORE + '/fw/uImage')
    kernel(a, "Amazon's"); o = pad(kernel(rd(o), o)); g = rd(HERE + '/gate.bin')
    if len(g) > 448 or len(o) > SLOT - OURS: sys.exit('too big')
    g = g.ljust(448, b'\0'); g = head(g, 0x72000000, NAME) + g
    f = {'gate.4k': g + a[512:B], 'amazon.4k': a[:B], 'copy.4k': pad(a[:512]), 'choice-amazon.4k': pad(b'amzn'), 'choice-ours.4k': pad(b'ours'), 'ours.img': o,
         **{n: rd(HERE + '/' + n) for n in ('kos-sector', 'kos_gate-amazon.ko', 'kos_gate-ours.ko')}}
    s = dict(f, **{'whole-amazon': a, 'whole-gate': g + a[512:], 'rest-amazon': a[B:]})      # what blocks 0 to 1183 must read as, before and after the switch
    f['SUMS'] = ''.join('%s  %s\n' % (hashlib.sha256(d).hexdigest(), n) for n, d in s.items()).encode()
    return f, a
def slot(state, rest=0xFF, ours=None):
    """none, prepared, amazon (gate, Amazon's the default), ours (gate, ours the default)"""
    f, a = box(ours); s = bytearray([rest]) * SLOT; s[:len(a)] = a
    if state != 'none':
        for at, n in (AFIRST, 'copy.4k'), (CHOICE, 'choice-ours.4k' if state == 'ours' else 'choice-amazon.4k'), (OURS, 'ours.img'): s[at:at + len(f[n])] = f[n]
    if state in ('amazon', 'ours'): s[:B] = f['gate.4k']
    return s
if __name__ == '__main__':
    if not 2 <= len(sys.argv) <= 3: sys.exit(__doc__)
    f, _ = box(sys.argv[2] if len(sys.argv) > 2 else None); os.makedirs(sys.argv[1], exist_ok=True)
    for n, d in f.items():
        with open(os.path.join(sys.argv[1], n), 'wb') as o: o.write(d)
    print(hashlib.sha256(f['SUMS']).hexdigest())
