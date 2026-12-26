#!/usr/bin/env python3
"""Unpack a little-endian cramfs image: uncramfs.py image outdir"""
import os, struct, sys, zlib
d = open(sys.argv[1], 'rb').read()
out = sys.argv[2]
assert struct.unpack('<I', d[:4])[0] == 0x28cd3d45, 'not cramfs'
def inode(o):
    a, b, c = struct.unpack('<III', d[o:o+12])
    return dict(mode=a & 0xffff, size=b & 0xffffff, namelen=(c & 63) * 4, off=(c >> 6) * 4)
def data(i):
    n = (i['size'] + 4095) // 4096
    p = i['off'] + 4 * n
    r = b''
    for k in range(n):
        e = struct.unpack('<I', d[i['off']+4*k:i['off']+4*k+4])[0]
        want = min(4096, i['size'] - 4096 * k)
        r += zlib.decompress(d[p:e]) if e > p else b'\0' * want
        p = e
    return r
def walk(i, path):
    t = i['mode'] & 0o170000
    if t == 0o040000:
        os.makedirs(path, exist_ok=True)
        o = i['off']; end = o + i['size']
        while o < end:
            c = inode(o)
            name = d[o+12:o+12+c['namelen']].rstrip(b'\0').decode()
            walk(c, os.path.join(path, name))
            o += 12 + c['namelen']
    elif t == 0o100000:
        open(path, 'wb').write(data(i)); os.chmod(path, i['mode'] & 0o777)
    elif t == 0o120000:
        if not os.path.islink(path): os.symlink(data(i).decode(), path)
walk(inode(64), out)
