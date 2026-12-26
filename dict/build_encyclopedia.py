"""Opening paragraphs of English Wikipedia (a Kiwix "mini" file) -> articles and keys.
usage: python -I build_encyclopedia.py ZIM views.tsv book-phrases.txt OUTDIR BUDGET_MB [limit]
Kept: every article whose title, or another name of it, is in the phrase list, then the most read ones until the budget is full."""
import sys, os, re, collections, multiprocessing as mp, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *
from css import CSS
from selectolax.lexbor import LexborHTMLParser as HTMLParser
from libzim.reader import Archive
ZIM, VIEWS, BOOK, OUT, BUDGET = sys.argv[1:6]; BUDGET = float(BUDGET) * 1e6
LIMIT = int(sys.argv[6]) if len(sys.argv) > 6 else 0

DROP = ('style, script, sup.reference, sup.noprint, .reference, table, figure, .hatnote, .mw-empty-elt, .IPA, .ext-phonos, .rt-commentedText, .noexcerpt, '
        '.nomobile, .navbox, .infobox, .sidebar, .thumb, .shortdescription, .ambox, .mw-editsection, #coordinates, .geo-inline, .geo-nondefault, .mw-ref, .legend, math, .mwe-math-element, [title*="pronunciation respelling"]')
# "(Japanese: 鳥居)", "(Latin:; 26 April": a script the reader may not know, and what is left when the sound signs are gone
FOREIGN = re.compile(r'(?:\b[A-Z][a-z]+(?: [A-Z][a-z]+)?: )?[\u0370-\u1dff\u2e80-\ud7ff\uf900-\uffef][^;,()]*[\u0370-\u1dff\u2e80-\ud7ff\uf900-\uffef](?=\s*[;,)])')
EMPTYLANG = re.compile(r'(?<=[(;,])(\s*)(?:[A-Z][a-z]+(?: [A-Z][a-z]+)?):\s*(?=[;,)])')
LATIN = re.compile(r"^[\x20-\u024f\u1e00-\u1eff\u2010-\u2019&]+$")
def tidy(t):
    t = re.sub(r'\[(?:\d+|[a-z]|citation needed|note \d+)\]', '', text(t))
    t = re.sub(r'\u200b|\ufeff|\u2060|\u200e', '', t)
    t = FOREIGN.sub('', t)
    for _ in range(3):
        t = EMPTYLANG.sub(r'\1', t)
        t = re.sub(r'\(\s*(?:[;,:]\s*|(?:or|also|listen|pronounced|pronunciation|US|UK|IPA|respelling)\s*[;,:]?\s*)+\)', '', t)
        t = re.sub(r'\(\s*(?:[;,:]\s*|(?:listen|pronounced|IPA)\s*[;,:]?\s+)+', '(', t)
        t = re.sub(r'\s*[;,:]\s*\)', ')', t); t = re.sub(r'\(\s*\)', '', t); t = re.sub(r'([;,])\s*(?:[;,]\s*)+', r'\1 ', t)
    t = re.sub(r'\s+([,.;:)])', r'\1', t); t = re.sub(r'\(\s+', '(', t)
    return re.sub(r'\s{2,}', ' ', t).strip()

_a = None
def work(job):
    """-> (path, kind, [paragraphs])"""
    global _a
    if _a is None: _a = Archive(ZIM)
    path, limit = job
    try: h = HTMLParser(bytes(_a.get_entry_by_path(path).get_item().content).decode('utf8', 'replace'))
    except Exception: return path, 'bad', []
    dis = h.css_first('meta[property="mw:PageProp/disambiguation"]') is not None
    root = h.css_first('section') or h.css_first('.mw-parser-output') or h.body
    if root is None: return path, 'bad', []
    for n in root.css(DROP): n.decompose()
    if dis or re.match(r'^.{0,80}(?:may|can|most often|most commonly|commonly|usually|often)? ?(?:also )?refers? to:?$', tidy((root.css_first('p') or root).text())[:140]):
        li = [tidy(x.text()) for x in root.css('li')]
        return path, 'dis', [shorten(x, 160) for x in li if 8 < len(x)][:10]
    out, size = [], 0
    for p in root.css('p, ul, ol, blockquote'):
        if p.tag in ('ul', 'ol'):
            t = '; '.join(tidy(x.text()) for x in p.css('li')) if out and out[-1].endswith(':') else ''
        else: t = tidy(p.text())
        if len(t) < 25 or (not out and p.tag != 'p'): continue
        if size and size + len(t) > limit:
            t = shorten(t, limit - size) if limit - size > 220 else ''
            if t.endswith('…'): t = ''
        if not size: t = shorten(t, limit)
        if t: out.append(t); size += len(t)
        if size > limit * 0.75: break
    return path, 'art', out

def main():
    views = {}
    for l in open(VIEWS, encoding='utf8', errors='replace'):
        a, _, b = l.rstrip('\n').rpartition('\t'); views[a] = int(b)
    book = {}
    for l in open(BOOK, encoding='utf8'):
        k, _, c = l.rstrip('\n').rpartition('\t'); book[k] = bool(int(c) & 1)
    print(len(views), 'titles with views,', len(book), 'book phrases', flush=True)
    a = Archive(ZIM); arts = {}; red = collections.defaultdict(list)
    for i in range(a.entry_count):
        e = a.get_entry_by_id(i); t = e.path.replace('_', ' ')
        if e.is_redirect:
            if LATIN.match(t) and len(t) <= 80 and not t.startswith('_'): red[e.get_redirect_entry().path].append(t)
        elif e.get_item().mimetype.startswith('text/html'): arts[e.path] = t
    print(len(arts), 'articles', sum(map(len, red.values())), 'other names', flush=True)
    BAD = re.compile(r'^(List of|Lists of|Index of|Outline of|Timeline of|\d{1,4}$|\d+s$|\d{4} in |Deaths in|Portal:|Wikipedia:|Template:|Category:|Main Page|User:)')
    def inbook(t):
        k = clean(re.sub(r'\s*\([^)]*\)$', '', t))
        if k not in book: return False
        return ' ' in k or (book[k] and len(k) > 2)
    score = {}
    for p, t in arts.items():
        if BAD.match(t) or not LATIN.match(t) or len(t) > 100: continue
        v = views.get(t, 0) + sum(views.get(r, 0) for r in red.get(p, []))
        b = v > 0 and (inbook(t) or any(inbook(r) for r in red.get(p, [])))
        score[p] = (b, v)
    order = sorted(score, key=lambda p: score[p], reverse=True)
    print(sum(1 for p in score if score[p][0]), 'articles named in the books', flush=True)
    if LIMIT: order = order[:LIMIT]
    byview = sorted(order, key=lambda p: -score[p][1]); rank = {p: i for i, p in enumerate(byview)}
    jobs = [(p, 1150 if rank[p] < 60000 else 850 if rank[p] < 250000 else 600) for p in order]
    texts, names, seen, used = [], [], {}, 0.0
    keyc = collections.defaultdict(list)
    def aliases(p):
        """key -> how well it fits: 5 the title, 4 another name, 3 the title without "(film)", 2 plural or other form, 1 with "the" """
        t = arts[p]; out = {}
        def put(k, n):
            if k and out.get(k, 0) < n: out[k] = n
        for x in [t] + red.get(p, []):
            k = clean(x); own = x == t
            if not k or not (own or views.get(x, 0) > 0 or k in book or rank[p] < 30000): continue
            exact = k == plain(x).lower()
            low = 0.5 if x[1:] == x[1:].lower() else 0        # "Instant gratification" fits a phrase better than an album "Instant Gratification"
            put(k, (5 if own else 4 + low * 2.4) + (low if own else 0) if exact else 2)
            if '/' in x: put(k.replace('/', '-'), 2); put(k.replace('/', ' '), 2)
            m = re.match(r'^(.*?)\s*\([^)]*\)$', x)
            if m and (own or views.get(x, 0) > 0): put(clean(m.group(1)), 3)
            m = re.match(r'^([^,]+ [^,]+), [A-Z]', x)
            if m and own: put(clean(m.group(1)), 3)
            w = x.split(' ')
            if len(w) > 1 and '(' not in x and w[-1].isalpha() and w[-1].islower() and (own or rank[p] < 150000):
                if not w[-1].endswith('s'): put(clean(' '.join(w[:-1] + [plural(w[-1])])), 2)
                else:
                    for q in singulars(w[-1]): put(clean(' '.join(w[:-1] + [q])), 2)
        for k in list(out):
            n = min(out[k], 2)
            if '-' in k.strip('-'): put(k.replace('-', ' '), n)
            if k.startswith('the '): put(k[4:], n)
            elif ' ' in k and rank[p] < 150000 and '(' not in k and out[k] >= 3: put('the ' + k, 1)
            if ' & ' in k: put(k.replace(' & ', ' and '), n)
            if '.' in k: put(k.replace('.', ''), n)
            u = k.translate(ACC)
            if u != k: put(u, n)
        return out
    with mp.Pool(4) as pool:
        for path, kind, ps in pool.imap(work, jobs, chunksize=200):
            if not ps or kind == 'bad': continue
            t = arts[path]
            if kind == 'dis':
                if len(ps) < 2: continue
                name = re.sub(r' \(disambiguation\)$', '', t)
                h = f'<h1>{esc(name)}</h1><p>This name can mean:</p><ul>' + ''.join(f'<li>{esc(x)}</li>' for x in ps) + '</ul>'
            else: h = f'<h1>{esc(t)}</h1>' + ''.join(f'<p>{esc(x)}</p>' for x in ps)
            i = len(texts); texts.append(h)
            al = aliases(path); 
            for k, n in al.items(): keyc[k].append((0 if kind == 'dis' else n, score[path][1], i))
            used += len(h.encode()) * RATIO + sum(len(k.encode()) + 9 for k in al)
            if used > BUDGET: break
        pool.terminate()
    keys = {}
    for k, c in keyc.items():
        if len(k) > 90: continue
        # best first: how well the name fits, then how much the article is read; the others only when they are read
        # a good deal too; a list of meanings last; three at most
        c.sort(key=lambda x: (x[0], x[1]), reverse=True)
        good = [x for x in c if x[0]]; top = [x[2] for x in good[:1]] + [x[2] for x in good[1:] if x[0] >= 3 and x[1] * 5 >= good[0][1]]
        keys[k] = list(dict.fromkeys(top[:3] if top else [])) or []
        dis = [x[2] for x in c if not x[0]][:1]
        if dis and len(keys[k]) != 1: keys[k] = keys[k][:2] + dis
        elif dis and good[0][0] < 4: keys[k] += dis
        if not keys[k]: del keys[k]
    for k, cap in book.items():        # "the X", "a X" as running text has it
        w = k.split(' ', 1)
        if len(w) == 2 and w[0] in ('the', 'a', 'an') and k not in keys and w[1] in keys and (' ' in w[1] or cap): keys[k] = keys[w[1]]
    write_dict(os.path.join(OUT, 'set', '4-encyclopedia'), 'encyclopedia', 'Encyclopedia', 'Opening paragraphs of English Wikipedia, CC BY-SA 4.0, via Kiwix', texts, keys, CSS)

RATIO = 0.40
if __name__ == '__main__': main()
