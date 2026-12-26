"""Wikipedia page views of two days -> title <tab> views.  usage: python -I views.py out.tsv day1.bz2 day2.bz2"""
import sys, subprocess, collections
c = collections.Counter()
for f in sys.argv[2:]:
    p = subprocess.Popen(['bzip2', '-dc', f], stdout=subprocess.PIPE)
    for l in p.stdout:
        if not l.startswith(b'en.wikipedia '): continue
        a = l.split(b' ')
        try: c[a[1]] += int(a[-2])
        except (ValueError, IndexError): pass
with open(sys.argv[1], 'wb') as o:
    for k, v in c.items(): o.write(k.replace(b'_', b' ') + b'\t' + str(v).encode() + b'\n')
print(len(c), c.most_common(5))
