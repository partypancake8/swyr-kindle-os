#!/usr/bin/env python3
"""The main kernel slot of STAGE C (GATE.txt, STAGE C), on the Mac. Never touches a Kindle.
usage: slot-c.py FOLDER OUR-uImage     writes the box for gate-c-slot.sh: what both directions between stage B and stage C need, and SUMS. Says the sum of SUMS"""
import hashlib, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import slot as S
A, CHOICE, B = 0x1000, 0x6F0000, 0x700000               # the same three numbers are in gate-c.S and in flash-kernel of rescue 7
NAME = b'swyr gate C 2.6.31-rt11-kos'                   # stage.sh takes the slot for ours by the version in here
KEPT = 0x06E40168                                       # the fifth mark: the other place runs and is good. The first three are gate.S's
ONCE, TRYING, FAILED = S.ONCE, S.TRYING, S.FAILED
def gate(code=None):
    g = code or S.rd(S.HERE + '/gate-c.bin')
    if len(g) > 448: sys.exit('gate-c.bin is too big')
    g = g.ljust(448, b'\0'); return S.head(g, 0x72000000, NAME) + g
def fits(d):
    """M3: only a kernel whose early crash restarts and whose flash-kernel knows this gate may stand behind it. flash-kernel has the same rule"""
    n = d[32:64].rstrip(b'\0').decode('latin1').split(' ')
    return n[:2] == ['swyr', 'rescue'] and len(n) > 2 and n[2].isdigit() and int(n[2]) >= 7
def word(which): return S.pad({'a': b'aaaa', 'b': b'bbbb'}[which])
def place(d, which):
    d = S.pad(S.kernel(d, 'for place ' + which)); room = CHOICE - A if which == 'a' else S.SLOT - B
    if len(d) > room: sys.exit('too big for place %s: %d of %d' % (which, len(d), room))
    return d
def slot(a, b, default, rest=0, code=None):
    """a whole slot of 14 MiB. a, b: uImages, or None for nothing there"""
    s = bytearray([rest]) * S.SLOT; s[:512] = gate(code)
    if a: d = place(a, 'a'); s[A:A + len(d)] = d
    if b: d = place(b, 'b'); s[B:B + len(d)] = d
    s[CHOICE:CHOICE + 4096] = word(default); return s
def box(ours):
    """ours: the proven uImage, for both places. The first gate and Amazon's kernel come from slot.py"""
    d = S.kernel(S.rd(ours), ours)
    if not fits(d): sys.exit('only rescue 7 or later may stand behind this gate: ' + ours)
    one, amazon = S.box(ours); g = gate(); f = {n: one[n] for n in ('gate.4k', 'copy.4k', 'choice-amazon.4k', 'kos-sector', 'kos_gate-amazon.ko', 'kos_gate-ours.ko')}
    f.update({'gate-c.4k': S.pad(g), 'a.img': place(d, 'a'), 'a.size': b'%d\n' % len(d), 'amazon.img': amazon, 'word-b.4k': word('b'), **{n: S.rd(S.HERE + '/' + n) for n in ('gate-slot.sh', 'gate-c-slot.sh')}})
    # sums of what is read back, not of files: the gates' own sectors, the seven sectors behind the first gate, Amazon's kernel without its first block and behind the first gate
    s = dict(f, **{'a.uImage': d, 'gate-c.512': g, 'gate.512': one['gate.4k'][:512], 'tail.7': amazon[512:S.B], 'rest-amazon': amazon[S.B:], 'whole-gate': one['gate.4k'] + amazon[S.B:]})
    f['SUMS'] = ''.join('%s  %s\n' % (hashlib.sha256(x).hexdigest(), n) for n, x in s.items()).encode(); return f
if __name__ == '__main__':
    if len(sys.argv) != 3: sys.exit(__doc__)
    f = box(sys.argv[2]); os.makedirs(sys.argv[1], exist_ok=True)
    for n, d in f.items():
        with open(os.path.join(sys.argv[1], n), 'wb') as o: o.write(d)
    print(hashlib.sha256(f['SUMS']).hexdigest())
