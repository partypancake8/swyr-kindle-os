#!/usr/bin/env python3
"""How close is a kernel image to Amazon's stock one, function by function.
usage: compare-stock.py STOCK_IMAGE OUR_IMAGE
Functions are compared with branch targets and pointers masked, because the
stock image carries Amazon's 1.1 MB recovery ramdisk in front of the code."""
import sys, struct, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kallsyms import load, kallsyms
B = 0xC0008000
a, b = load(sys.argv[1]), load(sys.argv[2])
sa, sb = kallsyms(a), kallsyms(b)
print('symbols: stock %d, ours %d' % (len(sa), len(sb)))
na, nb = [x[2] for x in sa], [x[2] for x in sb]
print('same names in the same order: %s; only in stock %d, only in ours %d' % (na == nb, len(set(na) - set(nb)), len(set(nb) - set(na))))
def funcs(d, s):
    out = {}; cnt = {}
    for i, (ad, t, n) in enumerate(s):
        if t not in 'tT': continue
        j = i + 1
        while j < len(s) and s[j][0] == ad: j += 1
        if j == len(s) or n.startswith('$'): continue
        cnt[n] = cnt.get(n, 0) + 1
        out[(n, cnt[n])] = d[ad - B:s[j][0] - B]
    return out
def mask(c):
    w = struct.unpack('<%dI' % (len(c) // 4), c[:len(c) & ~3]); r = []
    for x in w:
        if (x & 0x0E000000) == 0x0A000000: x &= 0xFF000000      # branch
        elif 0xC0000000 <= x < 0xC1000000: x = 0xC0000000       # kernel pointer
        r.append(x)
    return r
fa, fb = funcs(a, sa), funcs(b, sb)
both = [k for k in fa if k in fb]
size = [k for k in both if len(fa[k]) != len(fb[k])]
diff = [k for k in both if len(fa[k]) == len(fb[k]) and mask(fa[k]) != mask(fb[k])]
print('functions in both: %d; different size: %d; same size, different code: %d; identical: %d' % (len(both), len(size), len(diff), len(both) - len(size) - len(diff)))
print('different size:', ' '.join('%s(%d/%d)' % (k[0], len(fa[k]), len(fb[k])) for k in size[:40]))
print('different code:', ' '.join(k[0] for k in diff[:60]))
