"""books-plan.py < listing

Decides which files of the books drive are Amazon's and go. Touches nothing, only prints. Knows no list of
titles: what counts is what the listing, made on the Kindle a moment ago, says about each file.
listing, one line per item:
    f SIZE PATH    a file under documents/          d PATH    a folder there
    p PATH         a book there that is encrypted, read from the book file itself (Mobi header, encryption 2)
    t SIZE NAME    a file at the top of the books drive
Output, tab separated: file|dir|top|kept, reason, path, size. Folders come after their files, deepest first.
Goes:   the encrypted store books, every book with _sample in its name, Amazon's letters, the Kindle user guide,
        *.tmp.sa.decompressed, each with its .sdr folder, .sdr folders with an Amazon name whose book is no
        longer there, Amazon's crash dumps, in documents/ and at the top of the drive, and its indexer's dumps
        at the top. A folder goes when everything in it goes. An empty one that was empty before stays.
Stays:  everything else, so every EPUB with its reading places, KOReader, KUAL, dictionaries, My Clippings and all
        of system/. A rule that would reach one of those stops the whole plan.
"""
import re
import sys

BOOK = ('.azw3', '.azw', '.azw2', '.mobi', '.prc', '.kfx', '.epub', '.pdf', '.txt')
# PROCESS_PID_035-juno_6011_celeste_yoshime3-268989_crash_Jan_01_12.00.00_2026.tgz and .txt from Amazon's dmcc.sh, .core and .part from its
# dump-stack. The process is cvm, Indexer or any other
DUMP = re.compile(r'[A-Za-z0-9._+-]+_\d+_\d{3}-juno_[A-Za-z0-9_]+-\d+(_crash_[A-Z][a-z]{2}_\d\d_[\d.]+_\d{4}\.(tgz|txt|html)|\.core|\.part)')
INDEX = re.compile(r'Indexer_Dump_\d+\.txt')
SAMPLE = re.compile(r'.*_B0[0-9A-Z]{8}_sample\.[A-Za-z0-9]+')
NEVER = re.compile(r'(?i)dictionaries(/|$)|My Clippings|.*\.(epub|pdf|lua|sh|azw2|run_hotfix)$|.*KUAL')

files, dirs, locked, top = {}, set(), set(), {}
for line in sys.stdin:
    line = line.rstrip('\n')
    kind, _, rest = line.partition(' ')
    if kind in 'ft':
        size, _, path = rest.partition(' ')
        (files if kind == 'f' else top)[path] = int(size)
    elif kind == 'd':
        dirs.add(rest)
    elif kind == 'p':
        locked.add(rest)
    elif line:
        sys.exit('listing not understood: ' + line)
if not files or not dirs:
    sys.exit('the listing is empty')
if locked - set(files):
    sys.exit('the listing contradicts itself: ' + sorted(locked - set(files))[0])

plan = {}
for f in files:
    name = f.rsplit('/', 1)[-1]
    if '.sdr/' in f or f.lower().startswith('dictionaries/'):
        continue
    if f in locked:
        plan[f] = 'protected'
    elif SAMPLE.fullmatch(name) and f.lower().endswith(BOOK) and not f.lower().endswith(('.epub', '.pdf')):
        plan[f] = 'sample'
    elif '/' not in f and DUMP.fullmatch(name):
        plan[f] = 'dump'
    elif '/' not in f and (name.endswith('.tmp.sa.decompressed') or name.startswith('Kindle_Users_Guide.') or '_PSNL!' in name):
        plan[f] = 'leftover'

sdr = {}
stems = {}
for f in files:
    if '.sdr/' not in f and f.endswith(BOOK) and plan.get(f) != 'dump':
        stems.setdefault(f.rsplit('.', 1)[0], []).append(f)
for d in dirs:
    if not d.endswith('.sdr') or '.sdr/' in d or d.lower().startswith('dictionaries'):
        continue
    owners = stems.get(d[:-4], [])
    if owners:
        if all(o in plan for o in owners):
            sdr[d] = plan[owners[0]]
    elif re.search(r'_B0[0-9A-Z]{8}(_sample)?\.sdr$|_PSNL!', d):
        sdr[d] = 'leftover'
    else:
        print('kept', 'folder without a book, but not Amazon\'s', d, '', sep='\t')

for d, why in sdr.items():
    for f in files:
        if f.startswith(d + '/'):
            # KOReader keeps its reading places in the same folder. They stay, and the folder with them.
            if f.lower().endswith(('.lua', '.lua.old')):
                print('kept', 'KOReader\'s', f, files[f], sep='\t')
            else:
                plan[f] = why
gone_dirs = {d: w for s, w in sdr.items() for d in dirs if d == s or d.startswith(s + '/')}
gone_dirs = {d: w for d, w in gone_dirs.items() if not any(f.startswith(d + '/') and f not in plan for f in files)}
for d in sorted(dirs, key=lambda x: -x.count('/')):      # the deepest first, so a folder of folders goes too
    inside = [f for f in files if f.startswith(d + '/')]
    if d not in gone_dirs and inside and not NEVER.match(d) and all(f in plan for f in inside) \
            and all(x in gone_dirs for x in dirs if x.startswith(d + '/')):
        gone_dirs[d] = 'empty then'
for p in list(plan) + list(gone_dirs):
    if NEVER.match(p) or p.startswith('/') or '..' in p.split('/') or '\t' in p:
        sys.exit('refused: ' + p)
for f in sorted(files):
    if f not in plan and '/' in f and '.sdr/' not in f and re.search(r'\.(azw3?|mobi|prc|kfx)$', f) and not f.startswith('dictionaries/'):
        print('kept', 'not encrypted', f, files[f], sep='\t')
for f in sorted(plan):
    print('file', plan[f], f, files[f], sep='\t')
for f in sorted(top):
    if DUMP.fullmatch(f) or INDEX.fullmatch(f):
        print('top', 'dump', f, top[f], sep='\t')
for d in sorted(gone_dirs, key=lambda x: (-x.count('/'), x)):
    print('dir', gone_dirs[d], d, '', sep='\t')
