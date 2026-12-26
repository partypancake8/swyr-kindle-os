#!/bin/bash
# Builds the whole set from the downloads named in SOURCES.txt.  usage: build.sh
#   needs  $W/dl-wiktionary/en.jsonl  $W/dl-wikipedia-all/wikipedia_en_all_mini_2026-09.zim  $W/dl-views/pageviews-*.bz2
#          $W/dl-glossary/{sec,cftc}.html, os_*.html  and any texts for the phrase list as $T/text/*.txt
#   makes  $W/set/{1-money,2-dictionary,3-books,4-encyclopedia}
# then: python3 lookup_test.py mac $W/set mac.tsv ; put-on-kindle.sh $W/set   (first on pretend-kindle.sh)
set -eu
D=$(cd "$(dirname "$0")" && pwd); W=/Users/owner/kindle-build/dict; T=/Users/owner/kindle-tmp/kindle-dict
PY="/Users/owner/kindle-cache/kindle-dict/venv/bin/python -I"
cd $W
[ -s views.tsv ] || $PY $D/views.py views.tsv dl-views/pageviews-20261202.bz2 dl-views/pageviews-20260520.bz2
$PY $D/book_phrases.py $T/text book-phrases.txt
$PY $D/fetch_sec.py dl-glossary/sec.html dl-glossary/sec
$PY $D/build_glossary.py dl-glossary .
$PY $D/build_wiktionary.py dl-wiktionary/en.jsonl glossary.json book-phrases.txt .
$PY $D/build_encyclopedia.py dl-wikipedia-all/wikipedia_en_all_mini_2026-09.zim views.tsv book-phrases.txt . 345
