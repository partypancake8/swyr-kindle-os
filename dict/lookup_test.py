"""Runs TESTLIST.txt the way the reader asks: its own cleaning of the selection, then the word and its small letters, exact.
usage: python lookup_test.py mac SETDIR OUT.tsv        with this Mac's sdcv
       python lookup_test.py before OUT.tsv            the same words in the old dictionary, only for its time and memory
       python lookup_test.py kindle OUT.tsv            on the Kindle, with the reader's sdcv, over KINDLE_SSH (see put-on-kindle.sh)
Ends with 0 if at least 95 % are right and each took at most 3 s. WRONG: found, but by reading it is not what is meant."""
import sys, os, re, json, subprocess, time, html
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import P, plain
HERE = os.path.dirname(os.path.abspath(__file__)); K = os.environ.get('KINDLE_SSH')
WRONG = set()
NAMES = ['Money and business', 'Dictionary', 'Words from your books', 'Encyclopedia']
def sel(s):                                     # KOReader's cleanSelection, letters as they are
    s = plain(s); s = re.sub(rf'^[{P}]+|[{P}]+$', '', s); s = re.sub(r"'s$", '', s)
    s = re.sub(r"^[LSDMNTlsdmnt]'", '', s); return re.sub(r"^[Qq][Uu]'", '', s).strip()
if sys.argv[1] == 'before': NAMES = ['English-English Wiktionary dictionary (en-en)']
terms = [l.rstrip('\n').split('\t') for l in open(os.path.join(HERE, 'TESTLIST.txt'), encoding='utf8') if l.strip() and l[0] != '#']
def q(w): a = sel(w); return [a] + ([a.lower()] if a.lower() != a else [])
def sh(x): return "'" + x.replace("'", "'\\''") + "'"
OPT = '--utf8-input --utf8-output --json-output --non-interactive'
U = ' '.join('-u ' + sh(n) for n in NAMES)
out, mem = [], []
if sys.argv[1] == 'mac':
    for w, _ in terms:
        t = time.time(); r = subprocess.run(f'sdcv {OPT} --data-dir {sh(sys.argv[2])} --exact-search {U} -- ' + ' '.join(map(sh, q(w))), shell=True, capture_output=True, text=True).stdout
        out.append((time.time() - t, r))
else:
    s = ['cd /opt/koreader', 'rm -f /tmp/dict-t']
    for w, _ in terms:
        s.append(f"s=$(cut -d' ' -f1 /proc/uptime); ./sdcv {OPT} --data-dir /mnt/us/koreader/data/dict --exact-search {U} -- {' '.join(map(sh, q(w)))} >/tmp/dict-t 2>/dev/null; "
                 "e=$(cut -d' ' -f1 /proc/uptime); echo \"@@ $s $e $(sed -n 's/^MemFree: *\\([0-9]*\\).*/\\1/p;s/^Cached: *\\([0-9]*\\).*/\\1/p' /proc/meminfo | tr '\\n' ' ')\"; cat /tmp/dict-t")
    s.append('rm -f /tmp/dict-t')
    r = subprocess.run([K, '/bin/sh -s'], input='\n'.join(s) + '\n', capture_output=True, text=True).stdout
    for b in re.split(r'^@@ ', r, flags=re.M)[1:]:
        h, _, body = b.partition('\n'); h = h.split(); out.append((float(h[1]) - float(h[0]), body)); mem.append((int(h[2]), int(h[2]) + int(h[3])))
assert len(out) == len(terms), (len(out), len(terms))
miss = []
with open(sys.argv[-1], 'w', encoding='utf8') as f:
    for (w, src), (t, r) in zip(terms, out):
        res = []
        for l in r.splitlines():
            if l.startswith('['): res += json.loads(l)
        res.sort(key=lambda x: NAMES.index(x['dict']))
        line = ''
        for x in res[:1]:
            line = re.sub(r'<h1>(.*?)</h1>', r'\1 | ', x['definition']); line = html.unescape(re.sub(r'<[^>]+>', ' ', line)); line = re.sub(r'\s+', ' ', line).strip()
        if len(line) < 20: miss.append(w)
        f.write(f"{w}\t{'found' if len(line) >= 20 else 'NOT FOUND'}\t{t:.2f}\t{', '.join(dict.fromkeys(x['dict'] for x in res))}\t{line[:150]}\n")
ts = sorted(t for t, _ in out)
print(len(terms), 'terms,', len(terms) - len(miss), 'found', f'{100*(1-len(miss)/len(terms)):.1f}%', 'median %.2f s, slowest %.2f s' % (ts[len(ts)//2], ts[-1]))
if mem:
    open(sys.argv[-1] + '.mem', 'w').write('%d %d\n' % (min(m[0] for m in mem), min(m[1] for m in mem))); print('lowest free memory %d kB, lowest free + cache %d kB' % (min(m[0] for m in mem), min(m[1] for m in mem)))
if sys.argv[1] == 'before': sys.exit(0)
print('missing:', miss)
wrong = [w for w, _ in terms if w in WRONG and w not in miss]; right = len(terms) - len(miss) - len(wrong)
print('wrong:', wrong); print(f'right: {right} of {len(terms)}, {100*right/len(terms):.1f}%')
sys.exit(0 if right >= .95 * len(terms) and ts[-1] <= 3 else 1)
