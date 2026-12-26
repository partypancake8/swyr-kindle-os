"""Every run of 1 to 5 words in a folder of texts, in the form a lookup has. usage: python -I book_phrases.py 'folder with book texts' out.txt
A run never crosses a sentence mark. Lines: key <tab> 1 seen with a capital inside a sentence, 2 seen in small letters, 3 both, 0 neither."""
import sys, os, glob, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import clean, plain
cap = {}
for f in glob.glob(sys.argv[1] + '/*.txt'):
    for line in open(f, encoding='utf8'):
        for part in re.split(r'[.!?;:,()\[\]"\u201c\u201d\u2026]+(?=\s|$)|[()\[\]"\u201c\u201d\u2026]|\u2014', line):
            w = plain(part).split(' ')
            for i in range(len(w)):
                for n in range(1, 6):
                    if i + n > len(w): break
                    s = ' '.join(w[i:i + n]); k = clean(s)
                    if len(k) < 2: continue
                    c = i > 0 and s[:1].isupper() and w[i + n - 1][:1].isupper()
                    cap[k] = cap.get(k, 0) | (1 if c else 0) | (2 if s[:1].islower() else 0)
with open(sys.argv[2], 'w') as o:
    for k, c in cap.items(): o.write(f'{k}\t{int(c)}\n')
print(len(cap))
