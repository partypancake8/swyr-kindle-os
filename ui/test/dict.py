"""A small dictionary for the test: every word, and every pair of neighbours, of one of the books."""
import re, struct, sys, zipfile, html, pathlib
text = ""
with zipfile.ZipFile(sys.argv[1]) as z:
    for n in z.namelist():
        if n.endswith(("html", "htm")): text += " " + html.unescape(re.sub(r"(?s)<[^>]+>", " ", z.read(n).decode("utf8", "replace")))
w = re.findall(r"[A-Za-z']+", text.replace("\u2019", "'"))
words = {x.lower() for x in w} | {f"{a} {b}".lower() for a, b in zip(w, w[1:])} | {"company"}
idx, dic = b"", b""
for x in sorted(words, key=lambda s: s.encode()):
    d = f"test meaning of {x}".encode()
    idx += x.encode() + b"\0" + struct.pack(">II", len(dic), len(d)); dic += d
out = pathlib.Path(sys.argv[2]); out.mkdir(exist_ok=True)
(out / "test.idx").write_bytes(idx); (out / "test.dict").write_bytes(dic)
(out / "test.ifo").write_text(f"StarDict's dict ifo file\nversion=2.4.2\nwordcount={len(words)}\nidxfilesize={len(idx)}\nbookname=test\nsametypesequence=m\n")
