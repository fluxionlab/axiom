# One-off: group the 44 P1 write declarations by the multiset of sink kinds they call directly.
import sys, collections, re
D = sys.argv[1]; p1 = sys.argv[2]
encl = collections.defaultdict(list)  # file -> [(line, name)]
for l in open(f"{D}/sink-encl.tsv"):
    f, ln, name, *_ = l.rstrip("\n").split("\t"); encl[f].append((int(ln), name))
for f in encl: encl[f].sort()
def owner(f, ln):
    best = None
    for s, n in encl.get(f, []):
        if s <= ln: best = (s, n)
    return best
calls = collections.defaultdict(collections.Counter)
for t in ("s12", "s3", "s4", "s5"):
    for l in open(f"{D}/sites-{t}.tsv"):
        loc, kind = l.rstrip("\n").split("\t")[:2]
        if "not-sink" in kind or "query-read" in kind: continue
        f, ln = loc.rsplit(":", 1)
        o = owner(f, int(ln))
        if o: calls[(f, o[0])][kind] += 1
decls = []
seg = False
for l in open(p1):
    if l.startswith("== union"): seg = True; continue
    if seg and (l.startswith("GUARDED") or l.startswith("REPORT")):
        tag, loc, name = l.rstrip("\n").split("\t")[:3]
        f, ln = loc.rsplit(":", 1); decls.append((tag, f, int(ln), name))
shapes = collections.defaultdict(list)
for tag, f, ln, name in decls:
    c = calls.get((f, ln), {})
    key = (tag, f.split("/")[1], tuple(sorted(k.replace("S1S2:ERStorage::", "") for k in c)))
    shapes[key].append(name)
for k, v in sorted(shapes.items()):
    print(len(v), k[0], k[1], ",".join(k[2]) or "(no direct sink: via callee)", "|", "; ".join(v))
print("decls", len(decls), "shapes", len(shapes))
