"""The SEC list cuts long texts short; get the full page of those terms, one after the other.  usage: python -I fetch_sec.py sec.html outdir"""
import sys, os, re, time, urllib.request
t = open(sys.argv[1], encoding='utf8').read(); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
rows = re.findall(r'<div class="views-row"><h2[^>]*><a href="(/introduction-investing/investing-basics/glossary/([^"/]+))"[^>]*>.*?</a></h2>(.*?)(?=<div class="views-row">|$)', t, re.S)
n = 0
for url, slug, body in rows:
    f = os.path.join(out, re.sub(r'[^\w-]', '_', slug) + '.html')
    if '\u2026' not in body or os.path.exists(f): continue
    try:
        r = urllib.request.urlopen(urllib.request.Request('https://www.investor.gov' + url, headers={'User-Agent': 'dict-builder/1.0'}), timeout=40).read()
        open(f, 'wb').write(r); n += 1
    except Exception as e: print(slug, e)
    time.sleep(0.3)
print(len(rows), 'terms', n, 'fetched')
