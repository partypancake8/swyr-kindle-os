"""screen-read.py FONT.c RAW OUT.png

RAW: a line "STRIDE HEIGHT", then that many bytes of 8 bit grey, from prove-kernel.sh (d_screen).
Writes the picture and prints the text on it. The rescue system draws with the kernel's 8x16 font, twice
or five times enlarged, from x = 40 on (kernel/rescue/screen-text.c), so every letter can be compared
with the font bit by bit. Exit 1 if there is no text.
"""
import re
import struct
import sys
import zlib

font, raw, png = sys.argv[1:4]
src = re.sub(r'/\*.*?\*/', '', open(font, encoding='latin1').read(), flags=re.S)
bits = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]{2}\b', src[src.index('fontdata_8x16[FONTDATAMAX]'):])][:4096]
head, data = open(raw, 'rb').read().split(b'\n', 1)
stride, height = map(int, head.split())
if len(data) != stride * height or len(bits) != 4096:
    sys.exit('the picture is not complete: %d bytes, %d expected' % (len(data), stride * height))
width = min(stride, 758)
paper = max(set(data[:stride]), key=data[:stride].count)
rows = [data[y * stride:y * stride + width] for y in range(height)]


def chunk(kind, body):
    return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))


shown = [r if paper > 127 else bytes(255 - b for b in r) for r in rows]       # the panel may hold it inverted
with open(png, 'wb') as f:
    f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 0, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(b''.join(b'\0' + r for r in shown))) + chunk(b'IEND', b''))

letters = {}
for c in range(32, 127):
    letters.setdefault(bytes(bits[c * 16:c * 16 + 16]), chr(c))


def line(y, z):
    """the text drawn with its top at y, or None if something there is not a letter"""
    out = ''
    if y + 16 * z > height:
        return None
    for x in range(40, width - 8 * z + 1, 8 * z):
        cell = []
        for r in range(16):
            b = 0
            for k in range(8):
                block = {rows[y + r * z + i][x + k * z + j] != paper for i in range(z) for j in range(z)}
                if len(block) != 1:
                    return None
                b = b << 1 | block.pop()
            cell.append(b)
        c = letters.get(bytes(cell))
        if c is None:
            return None
        out += c
    return out.rstrip() or None


text, y = [], 0
while y < height - 32:
    for z in (5, 2):
        t = line(y, z) if any(b != paper for b in rows[y + 2 * z][40:]) or any(b != paper for r in rows[y:y + 16 * z] for b in r[40:]) else None
        if t:
            text.append(t)
            y += 16 * z
            break
    else:
        y += 1
if not text:
    sys.exit('no text found')
print(' '.join(text))
