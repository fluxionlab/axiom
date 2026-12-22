"""Turn V of cycle-52/lane-a/mutations.py into a manifest for variants.py on another commit; prints the anchors that moved.
usage: python3 -I conv52a.py <mutations.py> <tree> <out.json>"""
import json, re, sys
from pathlib import Path
src = open(sys.argv[1], encoding="utf-8").read(); root = Path(sys.argv[2]); out = sys.argv[3]
a = src.index("K, D, A, C ="); b = src.index("V = {")
i = src.index("for path, name, old in (", b)  # the U variants no longer apply: callers give a slot, not a key
import os
g = dict(re=re, os=os, tree=str(root))
for l in src[a:b].split("\n"):
    if re.match(r"(K, D, A, C|B, R, SM) =", l): exec(l, g)
g["text"] = {p: (root / p).read_text(encoding="utf-8") for p in (g["K"], g["D"], g["A"])}
exec(src[b:i], g)
vs, moved = [], []
FIX = json.loads(Path(sys.argv[0]).with_name("m52a-moved.json").read_text()) if Path(sys.argv[0]).with_name("m52a-moved.json").exists() else {}
for name, edits in g["V"].items():
    edits = FIX.get(name.split()[0], edits)
    bad = [(f, o, (root / f).read_text(encoding="utf-8").count(o)) for f, o, n in edits if (root / f).read_text(encoding="utf-8").count(o) != 1]
    if bad: moved.append((name, bad))
    else: vs.append(dict(name="m52a " + name, edits=[dict(file=f, old=o, new=n) for f, o, n in edits]))
files = sys.argv[4:]
json.dump(dict(files=files, variants=vs), open(out, "w"), ensure_ascii=False, indent=1)
print(len(vs), "apply;", len(moved), "moved")
for n, b in moved: print("  ", n, [(f, c, o[-90:]) for f, o, c in b])
