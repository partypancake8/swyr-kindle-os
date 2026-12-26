"""Free money and business glossaries (SEC, CFTC, OpenStax) and an optional list of your own words, book_words.txt.
usage: python -I build_glossary.py DL_GLOSSARY OUTDIR
Terms of two or more words become the dictionary that is asked first. Single words (option, margin) are written
to glossary.json: build_wiktionary.py puts them at the end of the word's own article, so that "margin" in a
novel does not begin with a stock exchange."""
import sys, os, re, glob, json, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
from common import text as tx
from css import CSS
from selectolax.lexbor import LexborHTMLParser as HTMLParser
D, OUT = sys.argv[1:3]
terms = collections.OrderedDict()     # clean key -> [name, [(source, text)]]
alt = {}
def put(name, text, src):
    name = plain(re.sub(r'\s+', ' ', name)); text = tx(text)
    text = re.sub(r'\s*(?:For more information|To learn more|Learn more|Read more|You can (?:read|learn) more|See also:).*$', '', text, flags=re.S | re.I) or text
    names = [name]
    m = re.match(r'^(.*?)\s*\(([^)]*)\)\s*(.*)$', name)
    if m:
        names = [m.group(1) + (' ' + m.group(3) if m.group(3) else '')]
        if re.match(r"^[A-Z][A-Za-z&]{1,7}s?$", m.group(2)): alt.setdefault(clean(m.group(2)), clean(names[0]))
    if ' / ' in names[0] or re.search(r' or ', names[0]):
        parts = re.split(r' / | or ', names[0]); names = parts
    k = clean(names[0])
    if not k or len(text) < 15 or len(k) > 70: return
    if names[0] != names[0].upper() and src != 'SEC' : pass
    for n in names[1:]: alt.setdefault(clean(n), k)
    text = text[0].upper() + text[1:]
    if text[-1] not in '.!?)"': text += '.'
    terms.setdefault(k, [names[0], []])[1].append((src, shorten(text, 900)))

t = open(os.path.join(D, 'sec.html'), encoding='utf8').read()
for slug, name, body in re.findall(r'<div class="views-row"><h2[^>]*><a href="/introduction-investing/investing-basics/glossary/([^"/]+)"[^>]*>(.*?)</a></h2>(.*?)(?=<div class="views-row">|$)', t, re.S):
    f = os.path.join(D, 'sec', re.sub(r'[^\w-]', '_', slug) + '.html')
    if os.path.exists(f):
        n = HTMLParser(open(f, encoding='utf8').read()).css_first('.node--type-glossary-term .field--name-body')
    else: n = HTMLParser(body).css_first('.entity-list-summary')
    if n:
        ps = [tx(p.text()) for p in n.css('p, li')] or [plain(n.text())]
        put(HTMLParser(name).text(), ' '.join(p for p in ps if p), 'SEC')
h = HTMLParser(open(os.path.join(D, 'cftc.html'), encoding='utf8', errors='replace').read())
for e in h.css('.glossary_entry'):
    a, b = e.css_first('.title'), e.css_first('.glossary_entry_content')
    if a and b and not re.match(r'^\s*See\b', b.text()): put(a.text().rstrip(':'), b.text(), 'CFTC')
    elif a and b: alt.setdefault(clean(plain(a.text())), clean(re.sub(r'^\s*See\s+|\.\s*$', '', plain(b.text()))))
for f in sorted(glob.glob(os.path.join(D, 'os_*.html'))):
    for dl in HTMLParser(open(f, encoding='utf8').read()).css('dl'):
        a, b = dl.css_first('dt'), dl.css_first('dd')
        if a and b: put(a.text(), b.text(), 'OpenStax')

single = {k: v for k, v in terms.items() if ' ' not in k and '-' not in k}
multi = {k: v for k, v in terms.items() if k not in single}
arts, keys = [], {}
for k, (name, defs) in multi.items():
    defs = sorted(defs, key=lambda d: ['OpenStax', 'SEC', 'CFTC'].index(d[0])); seen = []
    for d in defs:
        if d[0] not in [s[0] for s in seen]: seen.append(d)
    keys[k] = [len(arts)]
    arts.append(f'<h1>{esc(name)}</h1>' + ''.join(f'<p>{esc(x)}</p>' for _, x in seen[:2]))
def add(k, v):
    if k and k not in keys and (' ' in k or '-' in k or k.isalnum()): keys[k] = v
for a, k in alt.items():
    if k in keys and (' ' in a or '-' in a): add(a, keys[k])
for k, v in list(keys.items()):
    w = k.split(' ')
    if w[-1].isalpha():
        add(' '.join(w[:-1] + [plural(w[-1])]) if not w[-1].endswith('s') else '', v)
        for s in singulars(w[-1]): add(' '.join(w[:-1] + [s]), v)
for k, v in list(keys.items()):
    if '-' in k: add(k.replace('-', ' '), v)
    elif k.count(' ') == 1: add(k.replace(' ', '-'), v)
for k, v in list(keys.items()): add('the ' + k, v); add('a ' + k, v)
write_dict(os.path.join(OUT, 'set', '1-money'), 'money', 'Money and business', 'SEC and CFTC glossaries (public domain), OpenStax key terms (CC BY-NC-SA 4.0)', arts, keys, CSS)
g = {k: v[1][0][1] for k, v in single.items()}
for a, k in alt.items():                       # ETF, IPO, NAV: short forms are single words
    if ' ' not in a and a not in g and k in terms: g[a] = terms[k][0] + ': ' + terms[k][1][0][1]
json.dump(g, open(os.path.join(OUT, 'glossary.json'), 'w'))
print(len(g), 'single words for the dictionary')

arts, keys = [], {}
for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'book_words.txt'), encoding='utf8'):
    if l.startswith('#') or l.count('|') != 3: continue
    name, other, book, text = [x.strip() for x in l.split('|')]
    for n in [name] + [o.strip() for o in other.split(',') if o.strip()]:
        for q in (n, 'the ' + n): keys.setdefault(clean(q), [len(arts)])
    arts.append(f'<h1>{esc(name)}</h1><p>{esc(text)}</p><p><i>A word from the book {esc(book)}.</i></p>')
write_dict(os.path.join(OUT, 'set', '3-books'), 'books', 'Words from your books', 'Your own list', arts, keys, CSS)
