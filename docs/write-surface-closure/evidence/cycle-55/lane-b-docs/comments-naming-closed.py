"""Doc comments (///) and plain comments outside tests that name a symbol interface-diff.tsv has as
removed, or as taking the capability now. Run in the root of the repository.

    python3 comments-naming-closed.py

A name of two parts (`Controller::create_fact`) is looked for as it is and by
its last part alone; last parts that are common words are looked for only in
backticks. Prints file:line, D for a doc comment of a public declaration, d for
another doc comment, c for a plain comment, the names, and the line.
"""
import csv, glob, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
names = {}
for r in csv.reader(open(os.path.join(HERE, "interface-diff.tsv"), encoding="utf-8"), delimiter="\t"):
    if r[2] in ("removed", "capability added", "added, capability"):
        names.setdefault(re.split(r"::|\.| ", r[1])[-1], []).append(r[1])
COMMON = {"new", "update", "delete", "create", "count", "driver", "storage", "dispatch", "aggregate",
          "isolation", "lend", "propagate", "is_active", "AsyncComputationEngine"}

for f in sorted(glob.glob("src/*.mbt") + glob.glob("src/*/*.mbt")):
    if "test" in f or "write_model_prototype" in f:
        continue
    lines = open(f, encoding="utf-8").read().split("\n")
    for i, line in enumerate(lines):
        s = line.strip()
        at = s.find("//")
        if at < 0 or s.startswith("///|") or (at > 0 and s[:at].count('"') % 2):
            continue
        text = s[at:]
        hit = sorted(n for n in names if re.search(
            (r"`(?:[@\w:.]*(?:::|\.))?" + n + r"(?:\(.*?\))?`") if n in COMMON
            else r"(?<!\w)" + re.escape(n) + r"(?!\w)", text))
        if not hit:
            continue
        kind = "c"
        if text.startswith("///"):
            j = i
            while j < len(lines) and lines[j].strip().startswith(("///", "#")):
                j += 1
            kind = "D" if j < len(lines) and (lines[j].startswith("pub") or lines[j].startswith("  ")) else "d"
        print(f"{f}:{i + 1}\t{kind}\t{','.join(hit)}\t{text}")
