#!/usr/bin/env python3
"""One-off: turns V and FILES of an existing mut*.py into a manifest for variants.py.
usage: python3 -I tomanifest.py <mutXX.py> <repo> <rev> <workdir> <out.json> [earlier output of the script ...]
killers come from the earlier outputs (later files win); a killer that is not in the tree is dropped."""
import json, re, sys, os
from pathlib import Path
script, repo, rev, W, out, *logs = sys.argv[1:]
text = open(script).read(); g = {"__name__": "m"}; sys.argv = [script, repo, rev, W]
exec(compile(text[:text.index("LAST = [")], script, "exec"), g); T = g["T"]
kill = {}
for l in logs:
    name = None
    for line in open(l):
        h = re.match(r"(caught|PASSES|BROKEN) (.*): \d+ failing of", line)
        if h: name = h[2]; kill[name] = []
        elif name and (k := re.match(r"\s+(\S+\.mbt):\d+ ", line)):
            f = "src/" + k[1]
            if (T / f).is_file() and f not in kill[name]: kill[name].append(f)
def edit(old, new):
    a = 0
    while a < min(len(old), len(new)) and old[a] == new[a]: a += 1
    b = 0
    while b < min(len(old), len(new)) - a and old[-1 - b] == new[-1 - b]: b += 1
    lo, hi = a, len(old) - b
    while True:
        lo = old.rfind("\n", 0, max(lo - 1, 0)) + 1 if lo else 0; e = old.find("\n", hi); hi = len(old) if e < 0 else e + 1
        if old.count(old[lo:hi]) == 1: return old[lo:hi], new[lo:len(new) - (len(old) - hi)]
vs = []
for name, p, new in g["V"]:
    old = g["src"][p]; o, n = edit(old, new); assert old.replace(o, n) == new, name
    vs.append(dict(name=name, file=p, old=o, new=n, killers=kill.get(name, [])))
json.dump(dict(files=g["FILES"], variants=vs), open(out, "w"), ensure_ascii=False, indent=1)
print(len(vs), "variants,", sum(bool(v["killers"]) for v in vs), "with killers")
