"""The dictionary keys of KOReader's settings.  usage: reader_settings.py OLD NEW   (used by put-on-kindle.sh)"""
import sys, re
s = open(sys.argv[1], encoding='utf8').read(); D = '/mnt/us/koreader/data/dict/'
assert s.rstrip().endswith('}'), 'not a whole settings file'
def put(s, key, val):
    s = re.sub(r'(?m)^    \["%s"\] = (?:\{\},|\{\n(?:        .*\n)*    \},|[^{\n]*,)\n' % key, '', s)
    assert '\n    ["%s"]' % key not in s
    # the keys stand in alphabetical order in this file
    at = next((m.start() for m in re.finditer(r'(?m)^    \["(\w+)"\] = ', s) if m.group(1) > key), None)
    if at is None: at = s.rindex('}')
    return s[:at] + '    ["%s"] = %s,\n' % (key, val) + s[at:]
order = ['1-money/money.ifo', '2-dictionary/dictionary.ifo', '3-books/books.ifo', '4-encyclopedia/encyclopedia.ifo']
s = put(s, 'dicts_order', '{\n' + ''.join('        ["%s%s"] = %d,\n' % (D, f, i + 1) for i, f in enumerate(order)) + '    }')
s = put(s, 'dicts_disabled', '{\n        ["%sen-wiktionary/English-English Wiktionary dictionary.ifo"] = true,\n    }' % D)
s = put(s, 'disable_fuzzy_search', 'true')
open(sys.argv[2], 'w', encoding='utf8').write(s)
