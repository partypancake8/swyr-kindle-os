#!/usr/bin/env python3
"""Read the symbol table a 2.6.31 ARM kernel carries inside its own image.
usage: kallsyms.py IMAGE_OR_UIMAGE        prints "address type name" """
import sys, struct
def load(path):
    d = open(path, 'rb').read()
    return d[64:] if d[:4] == b'\x27\x05\x19\x56' else d
def kallsyms(d, base=0xC0008000):
    n = len(d) // 4
    w = struct.unpack('<%dI' % n, d[:n * 4])
    best = (0, 0); i = 0
    while i < n:
        if 0xC0000000 <= w[i] < 0xC2000000:
            j = i
            while j + 1 < n and w[j] <= w[j + 1] < 0xC2000000: j += 1
            if j - i > best[1] - best[0]: best = (i, j)
            i = j + 1
        else: i += 1
    s, e = best; e += 1
    al = lambda o: (o + 15) & ~15
    p = al(e * 4); num = struct.unpack('<I', d[p:p + 4])[0]
    assert abs(num - (e - s)) < 64, (num, e - s)
    s = e - num
    p = al(p + 4); names = []
    for _ in range(num):
        l = d[p]; names.append(d[p + 1:p + 1 + l]); p += 1 + l
    p = al(p); p = al(p + 4 * ((num + 255) // 256))
    tok = []
    for _ in range(256):
        q = d.index(b'\0', p); tok.append(d[p:q]); p = q + 1
    out = []
    for a, x in zip(w[s:e], names):
        t = b''.join(tok[c] for c in x).decode('latin1'); out.append((a, t[0], t[1:]))
    return out
if __name__ == '__main__':
    for a, t, nme in kallsyms(load(sys.argv[1])): print('%08x %s %s' % (a, t, nme))
