"""Part of gate.sh: no word that any file here writes into the mark's register may have one of the bits 31 to 28 (GATE.txt, THE WORDS).
Looks at every number of 32 bits in every text file under kernel/gate and kernel/test. Whatever has one of the four bits must be in the list below, and
nothing in the list is a mark. usage: gate-words.py KERNEL-FOLDER"""
import os, re, sys
top = sys.argv[1]; fail = 0
def say(c, m):
    global fail
    fail |= not c; print(('ok    ' if c else 'FAIL  ') + 'words: ' + m)
# numbers that are no marks: addresses, checksums, instructions, sizes in decimal, the date in the names of the files read from the Kindle, and the words that the module's test shows to be refused
REFUSED = {'test/gate-module.c': {'4b4f5331', '5a4b5301', 'ffffffff'}}
OTHERS = set('''10686464 10702848 10711040 12582912 14000000 14680063 14680064 16000000 20261225 1f000000 1f000fff 27051956 30000000 380c7f4e 40000000 40eb3371 53f98000 53fa0024 53fa4000 53fa401c
53fbc040 53fbc084 53fbc098 53fbc0b4 53fd0004 53fd0008 53fd4048 53fd4054 63f80000 63f84000 63f88000 60000000 6b6f732d 70000000 70000100 70008000 70800000 72000000
62626262 7372756f 7ff00000 7ffffffc 7fffffff a0000000 c0000000 c0008000 b9eed0fa c14b9822 cf000000 e59ff014 edb88320 f0000000 f7e00000 f8000000 f8007000 f801fff0 f8020000 ffff0fff ffffffff'''.split())
numbers = re.compile(r'(?<![0-9A-Za-z_])(?:0[xX])?([0-9A-Fa-f]{8}|[0-9A-Fa-f]{7}(?=\$))(?![0-9A-Za-z_])')
bad = []; low = set(); files = 0
for folder in 'gate', 'test':
    for d, _, names in os.walk(os.path.join(top, folder)):
        for n in sorted(names):
            p = os.path.join(d, n); r = os.path.relpath(p, top); b = open(p, 'rb').read()
            if b'\0' in b or n == 'gate-words.py': continue
            files += 1
            for i, l in enumerate(b.decode().split('\n'), 1):
                for w in numbers.findall(l):
                    w = w.lower(); v = int(w.ljust(8, '0'), 16)
                    if not v >> 28: low.add(v); continue
                    if w in OTHERS or w in REFUSED.get(r, ()): continue
                    bad.append('%s:%d %s' % (r, i, w))
say(not bad, 'no number with one of the bits 31 to 28 in %d files but the known addresses, sums and sizes %s' % (files, bad or ''))
rd = lambda p: open(os.path.join(top, p)).read()
one = lambda p, x: int(re.search(x, rd(p)).group(1), 16)
sys.path.insert(0, os.path.join(top, 'gate')); import slot as S
three = {(one('gate/gate.S', r'\.equ ONCE,\s*0x(\w+)'), one('gate/gate.S', r'\.equ NEXT,\s*0x(\w+)')), (one('gate/kos_gate.c', r'define ONCE 0x(\w+)'), one('gate/kos_gate.c', r'define NEXT 0x(\w+)')), (S.ONCE, S.TRYING - S.ONCE)}
marks = [S.ONCE, S.TRYING, S.FAILED, S.DAMAGED]
say(len(three) == 1, 'gate.S, kos_gate.c and slot.py have the same words: ' + ' '.join('%08X' % w for w in marks))
kept = S.ONCE + one('gate/gate-c.S', r'\.equ KEPT,\s*0x(\w+)')
say((one('gate/gate-c.S', r'\.equ ONCE,\s*0x(\w+)'), one('gate/gate-c.S', r'\.equ NEXT,\s*0x(\w+)')) in three and kept == one('gate/slot-c.py', r'KEPT = 0x(\w+)') and kept not in marks, 'the gate of stage C has the same words, and a fifth, kept: %08X' % kept)
tests = [int(w, 16) for w in re.findall(r'\bw=(\w{8})\b', rd('gate/jobs/mark.sh'))]
say(len(tests) == 4 and len(set(tests + marks + [kept])) == 9, 'four words of job C, none of them a mark: ' + ' '.join('%08X' % w for w in tests))
# If the chip's start-up program took them as its start settings after all (bit 28 is said to order that): manual p. 2905-2906, 431-432
def settings(w): return dict(internal=w >> 24 & 3 == 2, fuses=w >> 26 & 1 == 1, test=w >> 27 & 1 == 0, emmc=w >> 5 & 7 == 3, normal=w >> 4 & 1 == 0, bus4=w >> 13 & 7 == 0, port3=w >> 20 & 3 == 2)
say(all(all(settings(w).values()) and w & 0xFFFF == 0x0168 and not w >> 16 & 3 for w in marks + [kept] + tests), 'each of the nine, read as start settings, says: from fuses, eMMC, port 3, 4 bits, ordinary start')
sys.exit(fail)
