"""Part of jobs/iram.sh, runs on the Mac: is what lies in the chip's memory the bootloader that started this Kindle, and what does that very
code do with both kernels, with damaged ones and with the gate? usage: iram-check.py DUMP      code 0: the gate may be used, as far as A goes"""
import hashlib, os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) + '/..')
import emulate as E, slot as S
AT = E.BASE - E.IRAM; ONCE, TRYING, FAILED, DAMAGED = S.ONCE, S.TRYING, S.FAILED, S.DAMAGED; fail = 0
def say(c, m):
    global fail
    fail |= not c; print(('ok    ' if c else 'FAIL  ') + m, flush=True)
def end(m): print(m); print('BOOTLOADER: NOT USABLE FOR THE GATE. Way C of BOOTLOADER-START.txt'); sys.exit(1)
d = E.rd(sys.argv[1]); code, sym, all_ = E.published()
if len(d) != 0x20000: end('not 128 KB')
print('sha256 %s' % hashlib.sha256(d).hexdigest())
v = sorted(set(re.findall(rb'U-Boot 20[ -~]{8,60}', d[AT:])))
say(len(v) >= 1, 'version text: %s' % b' | '.join(v).decode())
if not v: end('the upper part of the memory holds no bootloader any more')
data, bss = 0x169EC - 0x7000, len(code)                       # .data begins, the file ends: out-uboot/u-boot.map
odd = sum(a != b for a, b in zip(d[AT + 1152:], code[1152:data]))
print('      program and texts: %d of %d bytes are not those of our build of the published source; variables: %d of %d'
      % (odd, data - 1152, sum(a != b for a, b in zip(d[AT + data:], code[data:])), bss - data))
# each function that the emulation answers for is found by its own instructions, leaving out jumps and addresses, which move with every build
order = sorted(set(all_.values())); W = struct.unpack('<%dI' % (len(d) // 4), d); C = struct.unpack('<%dI' % (len(code) // 4), code); moved = 0
free = lambda w: w >> 24 & 0xE == 0xA or 0xF8000000 <= w < 0xF8020000
def text(mem, base, w):                                       # the message a word points to, if it does
    i = w - base
    if not 0 <= i < len(mem): return None
    t = bytes(mem[i:i + 200]).split(b'\0')[0]
    return t if len(t) >= 20 and all(9 <= c < 127 for c in t) else None
def messages(words, mem, base):                               # message -> the places of the words that point to it
    m = {}
    for i, w in enumerate(words):
        t = text(mem, base, w)
        if t: m.setdefault(t, []).append(i)
    return m
MC, MW = messages(C, code, E.BASE), messages(W[:len(d) // 4], d, E.IRAM)
def same_messages(a, n, i):
    """messages that in both builds only one place points to: inside this function of ours (at a, n words) and inside the n words from i there"""
    return [t for t, x in MC.items() if len(x) == 1 and (a - E.BASE) // 4 <= x[0] < (a - E.BASE) // 4 + n and len(MW.get(t, [])) == 1 and i <= MW[t][0] < i + n]
def goes(w, pc): return pc + 8 + ((w & 0xFFFFFF) - ((w & 0x800000) << 1)) * 4 if w >> 24 in (0xEA, 0xEB) else None
def by_caller(a, known):
    """where a function of ours that calls the one at a lies there word for word and only once, and calls every function already found at its new place: where its call goes"""
    found = set(); new = {E.published()[1][n]: x for n, x in known.items()}
    for p, q in zip(order, order[1:]):
        f = C[(p - E.BASE) // 4:(q - E.BASE) // 4]; call = [k for k, x in enumerate(f) if goes(x, p + k * 4) == a]
        if not call or not 8 <= len(f) <= 600 or sum(not free(x) for x in f) < 5: continue
        at = [i for i in range(AT // 4, len(W) - len(f)) if all(x == y or free(x) and free(y) for x, y in zip(f, W[i:i + len(f)]))]
        if len(at) != 1: continue
        to = [(goes(x, p + k * 4), goes(W[at[0] + k], E.IRAM + (at[0] + k) * 4)) for k, x in enumerate(f)]
        if any(new.get(t, u) != u for t, u in to) or not any(t in new for t, u in to): continue
        found |= {to[k][1] for k in call}
    return found.pop() if len(found) == 1 else None
known = {}
for name in list(sym):
    a = sym[name]; b = next(x for x in order if x > a); f = C[(a - E.BASE) // 4:(b - E.BASE) // 4][:200]
    if W[(a - E.IRAM) // 4:][:len(f)] == f: known[name] = a; continue
    moved += 1
    best = sorted(((sum(free(x) or x == y for x, y in zip(f, W[i:i + len(f)])), i) for i in range(AT // 4, len(W) - len(f))), reverse=True)[:2]
    good = best[0][0] >= len(f) * .9 and best[1][0] < best[0][0] and sum(not free(x) for x in f) >= 3
    if not good:                                                # an older or newer source of it: then its own messages must say which function it is, and nothing else may be near
        t = same_messages(a, len(f), best[0][1])
        if (len(t) >= 2 and best[0][0] >= len(f) * .4 or len(t) == 1 and best[0][0] >= len(f) * .8) and best[1][0] < best[0][0]:
            say(True, 'another source: function %s at %08x, only %d of %d words, but it alone has its messages (%d): %s' % (name, E.IRAM + best[0][1] * 4, best[0][0], len(f), len(t), ascii(t[0].decode().strip()[:50])))
            known[name] = sym[name] = E.IRAM + best[0][1] * 4; continue
        t = by_caller(a, known)
        if t:
            say(True, 'another source: function %s at %08x, where a caller that is the same in both calls it' % (name, t)); known[name] = sym[name] = t; continue
    if not good and name == 'hang': del sym[name]; continue     # too short to be sure of, and only a stop
    say(good, 'another build: function %s found at %08x, %d of %d words' % (name, E.IRAM + best[0][1] * 4, best[0][0], len(f)))
    if not good: end('it cannot be run without this function')
    known[name] = sym[name] = E.IRAM + best[0][1] * 4
if not moved: print('      every function the emulation needs is where the published source puts it')
d = E.unused(d) or end('its heap was not found, it cannot be run again')
A, U = S.rd(S.STORE + '/fw/uImage'), S.rd(S.STORE + '/kernel/out/uImage'); K = {'amazon': A, 'ours': U}
def flip(s, at): s = bytearray(s); s[at] ^= 0x10; return s
def try_(what, slot, want, mark=0, left=None, like=None):
    r = E.Start(d, sym, slot, mark=mark); got = r.runs(K) or r.end.lower()
    c = got == want and (left is None or r.mark == left) and (like is None or r.regs is None or (r.regs == like.regs and r.tags == like.tags))
    say(c, '%s: %s%s' % (what, got, '' if c else ', wanted ' + want)); return r
plain = {n: try_("%s kernel alone" % n, k, n) for n, k in K.items()}
r = plain['amazon']; reads = [x for x in r.reads if x[0] == 'user' and x[1] == 0x41000]; r.regs or end('it does not start a kernel here')
print('      registers r0 %x r1 %d r2 %08x, control %08x, aux %x' % tuple(r.regs[x] for x in ('r0', 'r1', 'r2', 'control', 'aux')))
total = max([x[3] for x in reads] or [0])
say(total >= S.SLOT and all(x[2] == 0x70800000 for x in reads if x[3] == total), 'it reads %d bytes of the slot to 70800000, needed: %d' % (total, S.SLOT))
say(r.regs == {**r.regs, 'r0': 0, 'r1': 2955, 'r2': 0x70000100} and not r.regs['control'] & 0x1005, 'registers, caches and translation at the jump are those the gate was made for')
try_('a kernel with one bad bit', flip(U, 3000000), 'prompt'); try_('a kernel with a bad header', flip(U, 20), 'prompt')
g, o = S.slot('amazon'), S.slot('ours'); k = plain
try_('prepared, no gate yet', S.slot('prepared'), 'amazon', like=k['amazon'])
try_('gate, no mark', g, 'amazon', 0, 0, k['amazon']); try_('gate, once', g, 'ours', ONCE, TRYING, k['ours']); try_('gate, trying', g, 'amazon', TRYING, FAILED, k['amazon'])
try_('gate, failed', g, 'amazon', FAILED, FAILED, k['amazon']); try_('gate, once, ours damaged', flip(g, S.OURS + 3000000), 'amazon', ONCE, DAMAGED, k['amazon'])
try_('gate, ours the default', o, 'ours', 0, TRYING, k['ours']); try_('gate, ours the default, trying', o, 'amazon', TRYING, FAILED, k['amazon'])
try_("gate, Amazon's damaged", flip(g, 2000000), 'ours', 0, TRYING, k['ours']); try_('gate, both damaged', flip(flip(g, 2000000), S.OURS + 3000000), 'rest'); try_('a damaged gate', flip(g, 200), 'prompt')
f, _ = S.box(); print('tried with gate.4k %s\n           ours.img %s' % tuple(hashlib.sha256(f[n]).hexdigest() for n in ('gate.4k', 'ours.img')))   # gate-slot.sh wants its own gate named here
print('BOOTLOADER: ' + ('NOT USABLE FOR THE GATE. Way C of BOOTLOADER-START.txt' if fail else
      'IT TAKES THE GATE AND BOTH KERNELS, %d of %d bytes differ from the published source' % (odd, data - 1152))); sys.exit(fail)
