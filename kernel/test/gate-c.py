"""Part of gate-c.sh: the gate of stage C, started by the bootloader that was READ FROM THE KINDLE (device-backup/gate/iram-*.1) in an emulated processor.
usage: gate-c.py FOLDER [table]      FOLDER/without: gates with one rule taken out. "table": print the table of GATE.txt and end"""
import contextlib, glob, importlib.util, io, os, struct, sys, zlib
HERE = os.path.dirname(os.path.abspath(__file__)); G = HERE + '/../gate'; sys.path.insert(0, G)
import emulate as E, slot as S
def module(name, path):
    m = importlib.util.module_from_spec(importlib.util.spec_from_file_location(name, path)); m.__spec__.loader.exec_module(m); return m
C = module('slot_c', G + '/slot-c.py'); O = sys.argv[1]; only = sys.argv[2:] == ['table']; fail = 0; count = 0
ONCE, TRYING, FAILED, KEPT = C.ONCE, C.TRYING, C.FAILED, C.KEPT; OTHER = 0x02345678
def say(c, m):
    global fail
    fail |= not c
    if not only or not c: print(('ok    ' if c else 'FAIL  ') + 'gate C: ' + m, flush=True)

# the real bootloader: jobs/iram-check.py finds its functions; its first half is run here as it is, up to the place where it begins to start kernels
def real():
    dump = sorted(glob.glob(S.STORE + '/device-backup/gate/iram-*.1'))[-1]; src = S.rd(G + '/jobs/iram-check.py').decode(); cut = "A, U = S.rd(S.STORE + '/fw/uImage')"
    if src.count(cut) != 1: sys.exit('FAIL  iram-check.py looks different')
    env = {'__name__': 'half', '__file__': G + '/jobs/iram-check.py'}; old = sys.argv; sys.argv = ['iram-check.py', dump]
    try:
        with contextlib.redirect_stdout(io.StringIO()): exec(compile(src[:src.index(cut)], 'iram-check.py', 'exec'), env)
    finally: sys.argv = old
    return env['d'], env['sym'], dump, env['v']
code, sym, dump, version = real()
AMAZON, FOUR = S.rd(S.STORE + '/fw/uImage'), S.rd(S.STORE + '/kernel/out/uImage')
NEW = S.rd(os.environ.get('KOS_NEXT', S.STORE + '/kernel/out-next/uImage'))
def twin(d):
    """a second kernel that may stand behind this gate: the same one with a byte changed near its end, and good sums again"""
    d = bytearray(d); d[len(d) - 5000] ^= 1
    d[24:28] = struct.pack('>I', zlib.crc32(bytes(d[64:]))); d[4:8] = bytes(4); d[4:8] = struct.pack('>I', zlib.crc32(bytes(d[:64]))); return bytes(d)
OLD = twin(NEW)
say(C.fits(NEW) and C.fits(OLD) and not C.fits(FOUR) and not C.fits(AMAZON), 'both kernels in these cases may stand behind it, rescue 4 (c14b9822) may not')
K = {'new': NEW, 'old': OLD, 'amazon': AMAZON}
say(NEW != OLD, 'started by %s, read from the Kindle: %s' % (version[0].decode(), os.path.basename(dump)))
def start(s, **k):
    global count
    count += 1; return E.Start(code, sym, s, **k)
plain = {n: start(d) for n, d in K.items()}
for n, r in plain.items(): say(r.runs(K) == n, 'without a gate it starts the kernel "%s"' % n)
DOG = [0xB573, 0xB577, 0x5555, 0xAAAA]
def ends(r, gate=2):
    """what this start came to, and what is wrong with it. gate: 2 the one of stage C, 1 the first one, 0 none"""
    bad = []
    if any(v >> 28 for a, v in r.events if a == E.LPGR): bad.append('a mark with one of the bits 31 to 28')
    if any(v & 8 for a, v in r.events if a == E.WDOG): bad.append('the watchdog armed with bit 3')
    if r.end == 'REST':
        if r.dog != DOG or r.io[E.CLPCR] & 3: bad.append('rests without the watchdog')
        return 'none', bad
    n = r.runs(K) if r.end == 'JUMP' else r.end
    if n not in K: return str(n).lower(), bad
    if r.regs != plain[n].regs or r.tags != plain[n].tags: bad.append('other registers or tags than a plain start')
    if gate == 2 and r.dog != DOG: bad.append('no watchdog')
    if gate and not r.touched <= {E.LPGR, E.WDOG, E.WDOG + 2}: bad.append('touched %s' % r.touched)
    return n, bad

# ---- the rule, one start: (mark, what is damaged, register) -> which place, mark after. d the default place, o the other
NAMES = {0: 'none', ONCE: 'once', TRYING: 'trying', FAILED: 'failed', KEPT: 'kept', OTHER: 'unknown'}
RULE = {0: 'd', OTHER: 'd', ONCE: 'o', TRYING: 'o', FAILED: 'd', KEPT: 'o'}
STANDS = (TRYING, FAILED, KEPT)
turn = lambda p: {'d': 'o', 'o': 'd'}[p]
def must(mark, hurt='', hold='yes'):
    p = RULE[mark]
    if p in hurt: p = turn(p)
    if p in hurt: return 'none', mark
    if hold == 'ignored' and mark not in STANDS and turn(p) not in hurt: p = turn(p)
    return p, mark if hold == 'ignored' else {'d': TRYING, 'o': FAILED}[p]
def flip(s, at): s[at] ^= 0x10
def slot(word, hurt='', gate=None):
    # the kernel of the default place is always the new one, the old one lies in the other
    s = C.slot(*((NEW, OLD) if word == 'a' else (OLD, NEW)), word, code=gate)
    at = {'d': C.A if word == 'a' else C.B, 'o': C.B if word == 'a' else C.A}
    for p in hurt: flip(s, at[p] + 64 + 3000000)
    return s
def run(word, mark, hurt='', hold='yes', gate=None, **k):
    r = start(slot(word, hurt, gate), mark=mark, hold=hold, **k); n, bad = ends(r)
    return {'new': 'd', 'old': 'o'}.get(n, n), r.mark, bad
seen = {}
for word in 'a', 'b':
    for hurt in '', 'd', 'o', 'do':
        for hold in ('yes', 'ignored'):
            for m in RULE:
                p, after, bad = run(word, m, hurt, hold); seen[word, m, hurt, hold] = p, after
                w = must(m, hurt, hold)
                if (p, after) != w or bad: say(False, 'word %s, mark %s, damaged %s, register %s: place %s, mark %08x %s, wanted %s' % (word, NAMES[m], hurt or '-', hold, p, after, bad, w))
say(not fail, '%d states, each word, each mark, each damage, a register that holds or not: every one ends as the rule says, always under the watchdog' % len(seen))

# ---- the table of GATE.txt, out of what was seen
P = {'d': 'default', 'o': 'other', 'none': 'NONE, rests'}
def table():
    out = ['     mark before    next start   mark after   nobody calls it good   mark lost    register does      default      other        both',
           '                                             the start after it     meanwhile    not hold           damaged      damaged      damaged']
    for m in 0, ONCE, TRYING, FAILED, KEPT, OTHER:
        s = lambda mark, hurt='', hold='yes': seen['a', mark, hurt, hold]
        p, after = s(m); row = [NAMES[m], P[p], NAMES[after], P[s(after)[0]], P[s(0)[0]], P[s(m, '', 'ignored')[0]], P[s(m, 'd')[0]], P[s(m, 'o')[0]], P[s(m, 'do')[0]]]
        out.append(('     ' + ''.join(c.ljust(w) for c, w in zip(row, (15, 13, 13, 23, 13, 19, 13, 13, 12)))).rstrip())
    return out
say(all(seen['a', *k] == seen['b', *k] for k in {x[1:] for x in seen}), 'the table is the same with the word "a" and with "b"')
if only: print('\n'.join(table())); sys.exit(fail)
doc = S.rd(G + '/GATE.txt').decode()
say('\n'.join(table()) in doc, 'the table in GATE.txt is the one these starts give')

# ---- whole lives, over the states seen above. Each kernel: good (it runs, and is called good), mute (it runs, with a login, nobody calls it good), hang
def life(d, o, mark, n=12, hold='yes', lost=(), word='a'):
    """the places of n starts one after the other, H for each that hangs"""
    out = []
    for i in range(n):
        if i in lost: mark = 0
        p, mark = seen[word, mark, '', hold]; k = {'d': d, 'o': o}[p]
        out.append(p.upper() if k == 'hang' else p)
        if k == 'good' and hold == 'yes': mark = {TRYING: 0, FAILED: KEPT}[mark]        # what "passed" does in stage C
    return ''.join(out)
def every(label, test, **k):
    bad = []
    for word in 'a', 'b':
        for m in RULE: 
            for lost in [()] + [(i,) for i in range(8)]:
                l = life(mark=m, lost=lost, word=word, **k)
                if not test(l): bad.append('%s %s %s: %s' % (word, NAMES[m], lost, l))
    say(not bad, label + ' ' + ' | '.join(bad[:3]))
every('the default hangs, the other is good: one hang, then the other for good. A lost mark costs one hang more', lambda l: 'DDD' not in l and l.endswith('oo') and l.count('D') <= 2, d='hang', o='good')
every('the other hangs, the default is good: at most one hang, then the default for good', lambda l: 'OO' not in l and l.endswith('dd') and l.count('O') <= 1, d='good', o='hang')
every('the default hangs, nobody ever calls the other good: every second start at the latest has a login', lambda l: 'DDD' not in l and l.count('DD') <= 1, d='hang', o='mute')
every('the other hangs, nobody ever calls the default good: the same', lambda l: 'OO' not in l, d='mute', o='hang')
every('both are good: the default stays, or the other once it was chosen', lambda l: len(set(l[-4:])) == 1, d='good', o='good')
say(set(life('hang', 'hang', 0)) == {'D', 'O'}, 'WORST: both kernels hang: %s for ever, no login. Two faults, the way out is the chip\'s USB start' % life('hang', 'hang', 0))
say(set(life('hang', 'good', 0, hold='ignored')) == {'o'}, 'the register does not hold and the default hangs: the other at every start')
say(set(life('good', 'hang', 0, hold='ignored')) == {'O'}, 'two faults: the register does not hold and the other hangs: %s, no login. Job C ruled the first out' % life('good', 'hang', 0, hold='ignored')[:4])
say(life('hang', 'good', 0, 4, lost=range(4)) == 'DDDD', 'two faults: the mark is lost at every restart and the default hangs: DDDD, no login. Job C ruled the first out')

# ---- single things
be = lambda n: struct.pack('>I', n)
def one(label, s, kernel, after, gate=2, **k):
    r = start(s, **k); n, bad = ends(r, gate)
    say(n == kernel and not bad and r.mark == after, '%s: %s, mark after it %08x %s' % (label, n, r.mark, bad or '')); return r
def hit(at, d): s = slot('a'); s[at:at + len(d)] = d; return s
n = len(NEW)
HITS = [('its last word', C.A + n - 1, None), ('the checksum in its header', C.A + 24, None), ('size 0', C.A + 12, be(0)), ('size FFFFFFFF', C.A + 12, be(0xFFFFFFFF)), ('size 7FFFFFFC', C.A + 12, be(0x7FFFFFFC)),
        ('an odd size', C.A + 12, be(n - 63)), ('a smaller size', C.A + 12, be(4096)), ('gone, FF everywhere', C.A, b'\xff' * n), ('gone, 00 everywhere', C.A, bytes(n)), ('half written over an older one', C.A + 2000000, b'\x5a' * 3000000)]
def struck(at, d, gate=None):
    s = slot('a', gate=gate)
    if d is None: flip(s, at)
    else: s[at:at + len(d)] = d
    return s
for l, at, d in HITS: one('the default is damaged, %s' % l, struck(at, d), 'old', FAILED)
one('the register reads as ones', slot('a'), 'old', 0xFFFFFFFF, hold='ones')
one('the register is slow to show a write', slot('a'), 'new', TRYING, hold='slow')
one('a bootloader that reads less than the whole slot', slot('a'), 'none', 0, read_only=4096)
one('Amazon\'s kernel as the default in place B, as in the step from stage B', C.slot(OLD, AMAZON, 'b'), 'amazon', TRYING)

# ---- power lost
def cuts(old, new, at, size, n):
    for i in range(n + 1):
        k = size * i // n
        for a, b in (old, new), (new, old):
            if a is new and k in (0, size): continue
            s = bytearray(old); s[at:at + size] = b[at:at + k] + a[at + k:at + size]; yield s
def step(label, old, new, at, size, n, want, gate=2, marks=(0,)):
    bad = []; i = 0
    for s in cuts(old, new, at, size, n):
        for m in marks:
            i += 1; r = start(s, mark=m); x, b = ends(r, gate)
            if x not in want or b: bad.append('%s %s' % (x, b))
    say(not bad, '%s, power lost in it, before or after it, %d ways: %s %s' % (label, i, ' or '.join(want), bad[:3] or ''))
x, y = slot('a'), slot('b'); y[:] = x; y[C.CHOICE:C.CHOICE + 4096] = C.word('b')
step('the word, a to b', x, y, C.CHOICE, 512, 128, ['new', 'old'], marks=(0,))
y = slot('a'); y[C.B:] = C.slot(None, NEW, 'a')[C.B:]
step('a new kernel into the other place, the default runs', x, y, C.B, len(S.pad(OLD)), 6, ['new'], marks=(0,)); 
step('the same, and the start before was not called good', x, y, C.B, len(S.pad(OLD)), 6, ['new', 'old'], marks=(TRYING,))

# from stage B to stage C, with Amazon's system whole until the last step. Every step leaves something that starts
s0 = S.slot('amazon', rest=0); a = S.pad(AMAZON); w = lambda s, at, d: bytes(s[:at]) + d + bytes(s[at + len(d):])
s1 = w(s0, C.B, a); s2 = w(s1, C.CHOICE, C.word('b')); s3 = w(s2, 0, C.gate()); s4 = w(s3, C.A, S.pad(OLD)); s5 = w(s4, C.CHOICE, C.word('a')); s6 = w(s5, C.B, S.pad(NEW))
M = (0, TRYING, FAILED)
step("B to C, 1: Amazon's kernel whole into place B, under the first gate", s0, s1, C.B, len(a), 6, ['amazon'], 1, (0, FAILED))
step('B to C, 2: the word b, under the first gate', s1, s2, C.CHOICE, 512, 4, ['amazon'], 1, (0, FAILED))
step('B to C, 3: the gate, one sector, whole or not at all', s2, s3, 0, 512, 1, ['amazon'], 1, (0, FAILED))
say({start(s).end for s in cuts(s2, s3, 0, 512, 8)} == {'JUMP', 'PROMPT'}, 'B to C, 3, torn INSIDE the sector: the prompt, DARK. The one such moment, as in every switch of a gate')
step('B to C, 4: a proven kernel of ours into place A', s3, s4, C.A, len(S.pad(OLD)), 6, ['amazon'], marks=(0,))
# the start of A was called good: kept, and the word still says B. Clear the mark FIRST, then turn the word, both before the next restart (S1)
sixth = [ends(start(s, mark=m))[0] for s, m in ((s4, KEPT), (s4, 0), (s5, 0))]
say(sixth == ['old', 'amazon', 'old'], 'B to C, 5 in the right order, power lost after each half: %s. A whole kernel each time, and at the end ours' % sixth)
say([ends(start(s, mark=m))[0] for s, m in ((s4, KEPT), (s5, KEPT))] == ['old', 'amazon'], 'B to C, 5 in the wrong order, the word first: a power loss before the clear starts Amazon\'s, with every start that is called good')
one('B to C, 4 done, once', s4, 'old', FAILED, mark=ONCE); one('B to C, 4 done, that start was not called good', s4, 'amazon', TRYING, mark=FAILED); one('B to C, 4 done, it was called good', s4, 'old', FAILED, mark=KEPT)
step('B to C, 5: the word a', s4, s5, C.CHOICE, 512, 8, ['old', 'amazon'])
step("B to C, 6: a second kernel of ours over Amazon's", s5, s6, C.B, len(S.pad(NEW)), 6, ['old'])
# and back, C to B, only while Amazon's system is on partition 1. s6: ours in both places, the word a
def back():
    k = list(cuts0(s6, C.B, a, 6)); yield 'Amazon\'s kernel into place B', k, 2, ['amazon', 'new', 'old']
    b1 = w(s6, C.B, a); yield 'the word b', list(cuts0(b1, C.CHOICE, C.word('b')[:512], 4)), 2, ['old', 'amazon']
    b2 = w(b1, C.CHOICE, C.word('b')); z = bytes(s0); part = z[512:C.CHOICE]
    yield 'Amazon\'s bytes from 512 on over place A', list(cuts0(b2, 512, part, 6)), 2, ['old', 'amazon']
    b3 = w(b2, 512, part); yield 'the first gate, one sector', [b3, w(b3, 0, z[:512])], None, ['amazon']
def cuts0(s, at, d, n): return [w(s, at, d[:len(d) * i // n]) for i in range(n + 1)]
for label, states, g, want in back():
    got = [ends(start(s, mark=m), g or (2 if i == 0 else 1)) for i, s in enumerate(states) for m in (0, TRYING, FAILED)]
    say(all(x in want and not b for x, b in got) and got[-1][0] == want[-1], 'C to B, %s, cut off in %d ways: %s %s' % (label, len(got), ' or '.join(want), [x for x in got if x[0] not in want or x[1]][:2] or ''))
say(all(l in doc for l in ('clear the mark, then turn the word', 'FROM STAGE C BACK TO STAGE B', 'Rescue 4 (c14b9822) and rescue 5 (b9eed0fa) stand in neither place', 'Place B is the last resort')), 'GATE.txt has the order of 5, the way back, and which kernels stand where')
# the writer itself: every slot that gate-c-writer.sh left, after every write and in the middle of it, with the marks that can stand then
seen_w = {}; wrong = []; lines = [l.split(' ', 3) for l in S.rd(O + '/writer/list').decode().splitlines()]
for s, m, may, label in lines:
    if (s, m) not in seen_w:
        d = S.rd(O + '/writer/slots/' + s); r = start(d, mark=int(m, 16)); seen_w[s, m] = ('dark', []) if r.end == 'PROMPT' else ends(r, 1 if d[32:43] == b'swyr gate 1' else 2)
    n, b = seen_w[s, m]
    if n not in may.split(',') or b: wrong.append('%s, mark %s: %s %s, wanted %s' % (label, m, n, b or '', may))
for x in wrong: say(False, 'writer: ' + x)
say(len(lines) > 80 and not wrong and {n for n, _ in seen_w.values()} == {'amazon', 'new', 'dark'}, 'writer: %d states it leaves, %d different starts: each starts a whole kernel, and the one it should. Dark only after code 5' % (len(lines), len(seen_w)))
# from step 6 on nothing of Amazon's is started by any mark
say({ends(start(s6, mark=m))[0] for m in RULE} == {'old', 'new'}, 'B to C done: whatever the mark, a kernel of ours')
torn = [start(s).end for s in cuts(w(slot('a'), 0, bytes(512)), slot('a'), 0, 512, 8)]
say(set(torn) == {'JUMP', 'PROMPT'} and torn.count('JUMP') == 1, 'a torn gate never runs in part')

# ---- the tests above see it when a rule is missing
def rows(gate):
    for m in RULE:
        for hurt, hold in ('', 'yes'), ('', 'ignored'), ('d', 'yes'), ('o', 'yes'): yield 'mark %s, damaged %s, register %s' % (NAMES[m], hurt or '-', hold), lambda m=m, h=hurt, o=hold: run('a', m, h, o, gate, seconds=8), must(m, hurt, hold)
    yield 'the word b', lambda: run('b', 0, gate=gate, seconds=8), must(0)
    for l, at, d in HITS:
        def f(at=at, d=d): r = start(struck(at, d, gate), seconds=8); x, bad = ends(r); return {'new': 'd', 'old': 'o'}.get(x, x), r.mark, bad
        yield 'the default is damaged, ' + l, f, ('o', FAILED)
def first(gate):
    for l, f, w in rows(gate):
        p, m, bad = f()
        if (p, m) != w or bad: return '%s: %s %s' % (l, p, bad or 'mark %08x' % m)
say(first(None) is None, 'the gate itself passes the short table')
for l in open(O + '/without/list'):
    k, what = l.rstrip('\n').split(' ', 1); f = first(S.rd(O + '/without/%s.bin' % k)); say(f, 'without the rule in line %s (%s) it fails: %s' % (k, what[:40], f))
f = first(S.rd(G + '/gate.bin')); say(f, 'the first gate in this layout fails: %s' % f)
print('%d starts' % count); print('GATE C CASES ' + ('FAILED' if fail else 'PASSED')); sys.exit(fail)
