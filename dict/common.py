"""Shared parts: how the reader cleans a selection, and how a StarDict dictionary is written."""
import re, struct, subprocess, os, html

APOS = {'\u2019': "'", '\u2018': "'", '\u02bc': "'", '\u00a0': ' ', '\u2010': '-', '\u2011': '-', '\u2013': '-', '\u2014': '-', '\u2212': '-'}
_AT = str.maketrans(APOS)
P = re.escape('!"#$%&\'()*+,-./:;<=>?@[\\]^_`{|}~')

def plain(s):
    return re.sub(r'\s+', ' ', s.translate(_AT)).strip()

_SH = str.maketrans({**APOS, '\u2013': '\u2013', '\u2212': '-', '\u2014': ' - '})
def text(s):
    """For text that is shown: keeps the short dash, a long one becomes a spaced one."""
    return re.sub(r'\s+', ' ', s.translate(_SH)).strip()

def clean(s):
    """What KOReader's cleanSelection leaves of a selection (typed with plain marks), in lower case."""
    s = plain(s)
    s = re.sub(rf'^[{P}]+|[{P}]+$', '', s)
    s = re.sub(r"'s$", '', s)
    s = re.sub(r"^[lsdmnt]'", '', s, flags=re.I)
    s = re.sub(r"^qu'", '', s, flags=re.I)
    return s.strip().lower()

VOW = 'aeiou'
def plural(w):
    if w.endswith(('s', 'x', 'z', 'ch', 'sh')): return w + 'es'
    if w.endswith('y') and len(w) > 1 and w[-2] not in VOW: return w[:-1] + 'ies'
    return w + 's'

def singulars(w):
    r = []
    if w.endswith('ies') and len(w) > 4: r.append(w[:-3] + 'y')
    if re.search(r'(s|x|z|ch|sh)es$', w): r.append(w[:-2])
    if w.endswith('s') and not w.endswith('ss') and len(w) > 3: r.append(w[:-1])
    return r

def esc(s): return html.escape(s, quote=False)

def shorten(t, limit):
    """Cut at the end of a sentence, so nothing ends in the middle."""
    if len(t) <= limit: return t
    best = 0
    for m in re.finditer(r'(?<=[a-z0-9)\]"”%])[.!?](?=["”)]?\s+["“(]?[A-Z0-9])', t):
        if m.end() <= limit and not re.search(r'\b(?:c|ca|St|Dr|Mr|Mrs|Jr|Sr|vs|No|Inc|Ltd|Co|Corp|approx|lit|b|d|r|fl)\.$', t[:m.end()]): best = m.end()
        elif m.end() > limit: break
    if best > limit * 0.3: return t[:best]
    return t[:limit].rsplit(' ', 1)[0].rstrip(',;:') + ' …'

def write_dict(folder, base, name, descr, arts, keys, css):
    """arts: list of html strings. keys: {key: [article numbers, best first]}. All keys are lower case and
    stand in the .idx itself (several keys may point at one article), so there is no .syn, which sdcv would
    have to walk through at every lookup."""
    os.makedirs(folder, exist_ok=True)
    p = os.path.join(folder, base)
    pos = []; off = 0
    with open(p + '.dict', 'wb') as f:
        for a in arts:
            b = a.encode(); f.write(b); pos.append(struct.pack('>II', off, len(b))); off += len(b)
    n = size = 0
    with open(p + '.idx', 'wb') as f:
        for kb, v in sorted(((k.encode(), v) for k, v in keys.items()), key=lambda x: (x[0].lower(), x[0])):
            if not kb or len(kb) > 250: continue
            for i in v:
                f.write(kb + b'\0' + pos[i]); n += 1; size += len(kb) + 9
    subprocess.run(['dictzip', '-f', p + '.dict'], check=True)
    with open(p + '.ifo', 'w') as f:
        f.write("StarDict's dict ifo file\nversion=3.0.0\n" + f'bookname={name}\nwordcount={n}\nidxfilesize={size}\nsametypesequence=h\ndescription={descr}\n')
    with open(p + '.css', 'w') as f: f.write(css)
    print(f'{name}: {len(arts)} articles, {n} keys, idx {size/1e6:.1f} MB, dict.dz {os.path.getsize(p+".dict.dz")/1e6:.1f} MB', flush=True)

import unicodedata
class Acc(dict):
    def __missing__(self, c):
        ch = chr(c); d = unicodedata.normalize('NFD', ch)
        r = ''.join(x for x in d if not unicodedata.combining(x)) if len(d) > 1 else {'ø': 'o', 'ł': 'l', 'æ': 'ae', 'œ': 'oe', 'ß': 'ss', 'đ': 'd'}.get(ch, ch)
        self[c] = r; return r
ACC = Acc()
