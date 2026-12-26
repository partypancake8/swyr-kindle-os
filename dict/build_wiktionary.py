"""English Wiktionary (kaikki.org extract) -> articles and keys.  usage: python -I build_wiktionary.py en.jsonl glossary.json book-phrases.txt OUTDIR"""
import sys, os, json, re, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

SRC, GLOSS, BOOK, OUT = sys.argv[1:5]
onlycap = {l.split('\t')[0] for l in open(BOOK, encoding='utf8') if l.endswith('\t1\n')}   # always a name in the phrase list, such as Aristotle
POS = {'adj': 'adjective', 'adv': 'adverb', 'name': 'name', 'prep_phrase': 'phrase', 'intj': 'interjection', 'conj': 'conjunction', 'prep': 'preposition',
       'pron': 'pronoun', 'num': 'number', 'det': 'determiner', 'abbrev': 'abbreviation', 'adv_phrase': 'phrase', 'proverb': 'proverb', 'phrase': 'phrase'}
SKIP_POS = {'character', 'symbol', 'punct', 'romanization', 'infix', 'circumfix', 'interfix'}
DROP_FORM = {'table-tags', 'inflection-template', 'class', 'romanization', 'canonical', 'error-unrecognized-form', 'archaic', 'obsolete'}
OLD = {'obsolete', 'archaic', 'dated', 'historical', 'rare', 'dialectal', 'nonstandard', 'uncommon', 'regional'}
SLANG = {'slang', 'Cockney'}
PRON = ['my', 'your', 'his', 'her', 'its', 'our', 'their']
LATIN = re.compile(r"^[\x20-\u024f\u1e00-\u1eff\u2010-\u2019&]+$")

ent = collections.OrderedDict()      # headword -> [(pos, senses)]
alias = collections.defaultdict(list)  # clean key -> headwords
gl1 = {}                              # headword -> first real explanation (for short forms)
prop = set()
for line in open(SRC, encoding='utf8'):
    d = json.loads(line)
    w = plain(d['word']); pos = d.get('pos', '')
    if d.get('lang_code') != 'en' or pos in SKIP_POS or not LATIN.match(w) or len(w) > 80: continue
    senses = []; to = []; real = False; parent = None
    for s in d.get('senses', []):
        tags = set(s.get('tags', [])); g = s.get('raw_glosses') or s.get('glosses')
        if not g or 'no-gloss' in tags: continue
        base = [x['word'] for x in s.get('form_of', []) + s.get('alt_of', []) if x.get('word')]
        abbr = tags & {'abbreviation', 'initialism', 'acronym', 'contraction', 'clipping', 'ellipsis'}
        g = [text(x) for x in g]
        t = g[-1] if len(g) == 1 else (g[0].rstrip('.:; ') + ': ' + g[-1] if len(g[0]) < 120 else g[-1])
        if len(g) > 1 and g[0] == parent: t = g[-1]
        parent = g[0]; ex = ''
        for e in s.get('examples', []):
            x = text(e.get('text', '')); 
            if 15 < len(x) < 130 and e.get('type') != 'quotation' and 'ref' not in e: ex = x; break
        if base and not abbr:
            to += base[:1]
        else: real = True
        if not base and w not in gl1: gl1[w] = re.sub(r'^\([^)]*\) ', '', s['glosses'][-1])
        m = re.match(r'^(?:\([^)]*\) )?Synonym of ([^.;:,(]+)\.?$', t)
        if m and not base: base = [m.group(1)]; abbr = True
        senses.append((bool(base) and not abbr, bool(tags & OLD) or bool(tags & SLANG), t, ex, base[0] if base and abbr else ''))
    if not senses: continue
    if real or not to: ent.setdefault(w, []).append((pos, senses))
    for t in to: alias[clean(w)].append(plain(t))
    if pos == 'name': prop.add(w)
    for f in d.get('forms', []):
        tg = set(f.get('tags', [])); x = plain(f.get('form', ''))
        if tg & DROP_FORM or x in ('', '-', '?') or len(x) > 80 or not LATIN.match(x) or x.startswith(('more ', 'most ', 'further ', 'furthest ')): continue
        alias[clean(x)].append(w)
print(len(ent), 'headwords', flush=True)

gloss = json.load(open(GLOSS))         # single word money terms, they stand at the end of the word's article
bykey = collections.OrderedDict()
for w in ent: bykey.setdefault(clean(w), []).append(w)
bykey.pop('', None)

for k in list(gloss):                  # "bonds" belongs to bond
    if k not in bykey:
        for s in singulars(k):
            if s in bykey:
                t = gloss.pop(k)
                gloss.setdefault(s, t); break

def article(k, ws):
    small = [w for w in ws if w == w.lower()]
    first = k in onlycap or not any(not s[1] for w in small for _, ss in ent[w] for s in ss)     # the name before the word
    ws = sorted(ws, key=lambda w: ((w == w.lower()) if first else (w != w.lower()), w)); out = []
    many = sum(len(ent[w]) for w in ws)
    for w in ws:
        out.append(f'<h1>{esc(w)}</h1>')
        for pos, senses in sorted(ent[w], key=lambda x: first and x[0] != 'name'):
            senses = sorted(senses, key=lambda s: (s[0], s[1]))
            lim = 4 if many > 5 else 6 if many > 2 else 9
            li = []
            seen = set()
            for form, old, t, ex, base in senses[:lim]:
                if t in seen: continue
                seen.add(t)
                t = shorten(t, 420)
                if base and base != w and plain(base) in gl1: t = t.rstrip('.') + ': ' + shorten(gl1[plain(base)], 260)
                li.append(f'<li>{esc(t)}' + (f' <i>{esc(ex)}</i>' if ex else '') + '</li>')
            p = POS.get(pos, pos.replace('_', ' '))
            out.append(f'<p><i>{p}</i></p>' + ('<ol>' + ''.join(li) + '</ol>' if len(li) > 1 else '<p>' + li[0][4:-5] + '</p>'))
    if k in gloss: out.append(f'<p><b>In finance</b></p><p>{esc(gloss.pop(k))}</p>')
    return ''.join(out)

arts = []; keys = {}
for k, ws in bykey.items():
    keys[k] = [len(arts)]; arts.append(article(k, ws))
for k, t in list(gloss.items()):
    if k not in keys: keys[k] = [len(arts)]; arts.append(f'<h1>{esc(k)}</h1><p>{esc(t)}</p>')
head = dict((k, v[0]) for k, v in keys.items())

def resolve(k, depth=0):
    if k in head: return [head[k]]
    if depth > 3: return []
    r = []
    for t in alias.get(k, []):
        t = clean(t)
        if t != k:
            for i in resolve(t, depth + 1):
                if i not in r: r.append(i)
    return r[:3]
for k in list(alias):
    if k and k not in keys:
        r = resolve(k)
        if r: keys[k] = r

def add(k, i):
    if k and k not in keys: keys[k] = [i] if isinstance(i, int) else i
for k, v in list(keys.items()):
    if "one's" in k or "someone's" in k or "somebody's" in k:
        for p in PRON: add(re.sub(r"(some)?(one|body)'s", p, k), v)
    if 'oneself' in k:
        for p in ('myself', 'yourself', 'himself', 'herself', 'itself', 'ourselves', 'themselves'): add(k.replace('oneself', p), v)
for k, v in list(keys.items()):
    if '-' in k.strip('-'): add(k.replace('-', ' '), v); 
    elif k.count(' ') == 1: add(k.replace(' ', '-'), v)
nouns = {clean(w) for w, e in ent.items() if ' ' in w and any(p in ('noun', 'name') for p, _ in e)}
for k in nouns:
    if k in head:
        if not k.startswith('the '): add('the ' + k, head[k])
        a = k.split(' ')
        if a[-1].isalpha() and not a[-1].endswith('s'): add(' '.join(a[:-1] + [plural(a[-1])]), head[k])
for k, v in list(keys.items()):
    if k.startswith(('the ', 'a ', 'an ')): add(k.split(' ', 1)[1], v)

for k, v in list(keys.items()):
    u = k.translate(ACC)
    if u != k: add(u, v)
json.dump(sorted(keys), open(os.path.join(OUT, 'wiktionary-keys.json'), 'w'))
from css import CSS
write_dict(os.path.join(OUT, 'set', '2-dictionary'), 'dictionary', 'Dictionary', 'English Wiktionary, CC BY-SA 4.0, via kaikki.org', arts, keys, CSS)
