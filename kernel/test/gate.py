"""Part of gate.sh: every slot, started by the published bootloader in an emulated processor, with every mark."""
import os, struct, sys, zlib
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE + '/../gate')
import emulate as E, slot as S
ONCE, TRYING, FAILED, DAMAGED = S.ONCE, S.TRYING, S.FAILED, S.DAMAGED
O = sys.argv[1]; fail = 0; count = 0
A = S.rd(S.STORE + '/fw/uImage'); U = S.rd(S.STORE + '/kernel/out/uImage'); K = {'amazon': A, 'ours': U}
code, sym, _ = E.published()
def say(c, m):
    global fail
    fail |= not c; print(('ok    ' if c else 'FAIL  ') + 'gate: ' + m, flush=True)
def start(s, **k):
    global count
    count += 1; return E.Start(code, sym, s, **k)
plain = {n: start(d) for n, d in K.items()}
for n, r in plain.items(): say(r.runs(K) == n and not r.gate, 'without a gate the bootloader starts %s: r0 %x r1 %d r2 %08x, control %08x, aux %x' % (n, r.regs['r0'], r.regs['r1'], r.regs['r2'], r.regs['control'], r.regs['aux']))
DOG = [0xB573, 0xB577, 0x5555, 0xAAAA]      # 90 s, and bit 3 clear: set, it would switch the Kindle off instead of restarting it early in a start (GATE.txt)
def wrong(r, kernel, mark, gate=True):
    """'' if this start ended as it must: the right kernel, whole, with registers and tags of a plain start, the mark, the watchdog"""
    top = [v for a, v in r.events if a == E.LPGR and v >> 28]
    if top: return 'a mark with one of the bits 31 to 28: %08x' % top[0]
    if any(v & 8 for a, v in r.events if a == E.WDOG): return 'the watchdog armed with bit 3, OFF instead of a restart'
    if kernel in ('prompt', 'rest'):
        if r.end != kernel.upper(): return 'end %s' % r.end
        if kernel == 'rest' and (r.dog != DOG or r.io[E.CLPCR] & 3): return 'rests without the watchdog'
        return ''
    if r.end != 'JUMP': return 'end %s' % r.end
    if r.runs(K) != kernel: return 'runs %s' % r.runs(K)
    p = plain[kernel]
    if r.regs != p.regs: return 'registers %s, plain %s' % (r.regs, p.regs)
    if r.tags != p.tags: return 'other tags'
    if r.mark != mark: return 'mark left %08x' % r.mark
    if r.gate != gate: return 'gate %s' % r.gate
    if r.dog != (DOG if gate and kernel == 'ours' else []): return 'watchdog %s' % r.dog
    if not r.touched <= {E.LPGR, E.WDOG, E.WDOG + 2}: return 'touched %s' % r.touched
    return ''
def table(must):
    """mark before -> kernel, mark after"""
    if must == 'amazon': return [(m, 'amazon', m, False) for m in (0, ONCE, TRYING)]
    if must == 'dark': return [(0, 'prompt', 0, False), (ONCE, 'prompt', ONCE, False)]
    if must == 'oursonly': return [(m, 'ours', TRYING, True) for m in (0, ONCE, TRYING, FAILED)]     # Amazon's kernel damaged behind the gate
    d = ('ours', TRYING) if must == 'ours' else ('amazon', None)
    return [(m, d[0], m if d[1] is None else d[1], True) for m in (0, 0xFFFFFFFF, DAMAGED, 0x02345678)] + [(ONCE, 'ours', TRYING, True), (TRYING, 'amazon', FAILED, True), (FAILED, 'amazon', FAILED, True)]
def all_marks(s, must): return [x for x in (wrong(start(s, mark=m), k, n, g) for m, k, n, g in table(must)) if x]

seen = {}
for l in open(O + '/list'):
    h, must, label = l.rstrip('\n').split(' ', 2)
    if (h, must) not in seen:
        seen[h, must] = all_marks(S.rd(O + '/slots/' + h), must)
    say(not seen[h, must], 'after "%s": %s %s' % (label, {'amazon': "Amazon's kernel, whatever the mark", 'gate': "Amazon's by default, all seven marks right", 'ours': 'ours by default, all seven marks right', 'oursonly': 'ours, whatever the mark, never dark', 'dark': 'THE PROMPT, dark'}[must], seen[h, must] or ''))
say(len(seen) >= 5, '%d different slots came from the writer' % len(seen))

def hit(state, *where):
    s = S.slot(state)
    for at, d in where: s[at:at + len(d)] = d
    return s
flip = lambda at: (at, bytes([S.slot('amazon')[at] ^ 0x10]))
OURS, AFIRST, CHOICE = S.OURS, S.AFIRST, S.CHOICE
be = lambda n: struct.pack('>I', n)
def one(label, s, kernel, mark, before=0, **k): x = wrong(start(s, mark=before, **k), kernel, mark); say(not x, '%s: %s, mark after it %08x %s' % (label, kernel, mark, x))
for st, m in ('amazon', ONCE), ('ours', 0):
    for l, w in ('one bit in it', flip(OURS + 64 + 3000000)), ('its last word', flip(OURS + len(U) - 1)), ('its first word', flip(OURS + 64)), ('the checksum in its header', flip(OURS + 24)), \
        ('size 0', (OURS + 12, be(0))), ('size FFFFFFFF', (OURS + 12, be(0xFFFFFFFF))), ('size 7FFFFFFC', (OURS + 12, be(0x7FFFFFFC))), ('an odd size', (OURS + 12, be(len(U) - 63))), ('a smaller size', (OURS + 12, be(4096))), \
        ('gone, FF everywhere', (OURS, b'\xff' * len(U))), ('gone, 00 everywhere', (OURS, bytes(len(U)))), ('half written over an older one', (OURS + 2000000, b'\x5a' * 3000000)):
        one('our kernel damaged, %s, %s' % (l, 'once' if m else 'ours the default'), hit(st, w), 'amazon', DAMAGED, m)
for l, w in ('one bit in it', flip(2000000)), ('its copied first sector', flip(AFIRST + 100)), ('gone, 00 everywhere', (512, bytes(len(A) - 512))):
    for m, b in ('no mark', 0), ('TRYING', TRYING), ('FAILED', FAILED): one("Amazon's kernel damaged, %s, %s" % (l, m), hit('amazon', w), 'ours', TRYING, b)
for h in 'ignored', 'ones': one("Amazon's kernel damaged and the register does not hold (%s)" % h, hit('amazon', flip(2000000)), 'ours', 0 if h == 'ignored' else 0xFFFFFFFF, 0, hold=h)
for m in 0, ONCE, TRYING, FAILED: one('both kernels damaged, mark %08x' % m, hit('amazon', flip(2000000), flip(OURS + 9999)), 'rest', DAMAGED, m)
one('ours the default, both damaged', hit('ours', flip(2000000), flip(OURS + 9999)), 'rest', DAMAGED)
one('a bootloader that reads less than the whole slot (job iram rules it out)', S.slot('amazon'), 'rest', DAMAGED, 0, read_only=4096)
one('the register ignores writes, once', S.slot('amazon'), 'amazon', ONCE, ONCE, hold='ignored')
one('the register ignores writes, ours the default', S.slot('ours'), 'amazon', 0, 0, hold='ignored')
one('the register reads as ones, ours the default', S.slot('ours'), 'amazon', 0xFFFFFFFF, 0, hold='ones')
one('the register is slow to show a write, once', S.slot('amazon'), 'ours', TRYING, ONCE, hold='slow')

# a life: each start gets the mark the one before left. "hang" and "no login": nobody clears it. "good": the running system does
def life(label, st, steps):
    s = S.slot(st); m = 0; out = []
    for do, want in steps:
        if do == 'once': m = ONCE
        if do == 'battery empty': m = 0
        if do == 'good': m = 0
        r = start(s, mark=m); m = r.mark; out.append(r.runs(K))
        if out[-1] != want: return say(False, '%s: %s, start %d should be %s' % (label, out, len(out), want))
    say(True, label + ': ' + ', '.join(out))
life('once, it hangs, then ordinary restarts', 'amazon', [('once', 'ours'), ('hang', 'amazon'), ('', 'amazon'), ('', 'amazon')])
life('once, good, then ordinary restarts', 'amazon', [('once', 'ours'), ('good', 'amazon'), ('', 'amazon')])
life('three times once, all good', 'amazon', [('once', 'ours'), ('good', 'amazon'), ('once', 'ours'), ('good', 'amazon'), ('once', 'ours'), ('good', 'amazon')])
life('ours the default, all good', 'ours', [('', 'ours'), ('good', 'ours'), ('good', 'ours')])
life('ours the default, a start without a login: Amazon\'s until a running system clears the mark', 'ours', [('', 'ours'), ('hang', 'amazon'), ('', 'amazon'), ('', 'amazon'), ('good', 'ours')])
life('ours the default, a hang, the battery runs empty: one more try, then Amazon\'s again', 'ours', [('', 'ours'), ('hang', 'amazon'), ('battery empty', 'ours'), ('hang', 'amazon')])
life('ours the default, it hangs, and the register LOSES the mark at every restart: ours for ever, the state that job mark rules out', 'ours', [('', 'ours'), ('battery empty', 'ours'), ('battery empty', 'ours')])

# power gone inside the one block: the first k bytes are the new ones, or the last ones are
def torn(old, new, at, n):
    for k in n:
        for l, d in ('first %d bytes new' % k, new[at:at + k] + old[at + k:at + 512]), ('first %d bytes old' % k, old[at:at + k] + new[at + k:at + 512]):
            s = bytearray(old); s[at:at + 512] = d; yield l, s
for l, a, b in ('switch', 'prepared', 'amazon'), ('remove', 'amazon', 'prepared'), ('remove, ours the default', 'ours', None):
    x, y = S.slot(a), S.slot(b) if b else S.slot('ours')
    if not b: y[:512] = A[:512]
    ends = [start(s, mark=m).end for _, s in torn(x, y, 0, range(64, 512, 64)) for m in (0, ONCE)]
    say(set(ends) == {'PROMPT'}, 'power lost inside the one sector of "%s", %d ways: always the prompt, never half a gate that runs. DARK' % (l, len(ends)))
# one request of 512 bytes, but the chip may keep its sectors in bigger pieces: the new sector is whole or not, the other 3584 bytes of the block are gone
for l, a, b, want in ('switch', 'prepared', 'amazon', ('ours', TRYING)), ('remove', 'amazon', 'prepared', ('prompt', 0)):
    x, y = S.slot(a), S.slot(b); bad = []; n = 0
    for k in 512, 1024, 2048, 4032:
        for rest in 0, 0xFF:
            s = bytearray(x); s[:k] = y[:k]; s[k:4096] = bytes([rest]) * (4096 - k); n += 1
            bad += [q for q in [wrong(start(s), *want)] if q]
    say(not bad, '"%s", the new sector is there but the bytes behind it in the block are 00 or FF, %d ways: %s %s' % (l, n, 'OURS starts, unasked, under the watchdog' if want[0] == 'ours' else 'always the prompt. DARK', bad or ''))
for l, a, b in ('default-ours', 'amazon', 'ours'), ('default-amazon', 'ours', 'amazon'):
    x, y = S.slot(a), S.slot(b); bad = []; n = 0
    for k, s in torn(x, y, CHOICE, [1, 2, 3] + list(range(64, 512, 64))):
        n += 1; bad += all_marks(s, 'ours' if s[CHOICE:CHOICE + 4] == b'ours' else 'gate')
    say(not bad, 'power lost inside the one sector of "%s", %d ways: the default is the old one or the new one, all marks right %s' % (l, n, bad or ''))
print('%d starts' % count); print('GATE CASES ' + ('FAILED' if fail else 'PASSED')); sys.exit(fail)
