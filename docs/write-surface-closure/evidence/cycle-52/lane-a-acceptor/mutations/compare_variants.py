"""Compare each variant's verdict on this commit with the older records, by name.
A variant whose only failing tests are the wall-clock benchmark counts as not caught.
Usage: compare_variants.py <new-run.txt> <old.txt>..."""
import re, sys
WALL = "260-row single-transaction IVM benchmark"
def parse(path, new):
    out, cur = {}, None
    for line in open(path, encoding="utf-8", errors="replace"):
        line = line.rstrip("\n")
        if new:
            m = re.match(r"\s*[\d.]+\s+(caught|PASSES|BROKEN) (.*?): (\d+) failing", line)
            if m: cur = m.group(2); out[cur] = [m.group(1), []]; continue
        else:
            m = re.match(r"(caught|PASSES|BROKEN) (.*?): (\d+) failing", line)
            if m:
                cur = m.group(2)
                if cur in out and out[cur][0] == "caught": cur = None
                else: out[cur] = [m.group(1), []]
                continue
            m = re.match(r"(.*?): (NOT CAUGHT|caught)\b", line)
            if m and not line.startswith(" "):
                cur = m.group(1); out[cur] = ["caught" if m.group(2) == "caught" else "PASSES", []]; continue
        if cur and "mbt" in line and line.startswith("  "): out[cur][1].append(line.strip())
    for v in out.values():
        if v[0] == "caught" and v[1] and all(WALL in t for t in v[1]): v[0] = "PASSES (wall clock only)"
    return out
new = parse(sys.argv[1], True)
old = {}
for p in sys.argv[2:]:
    for k, v in parse(p, False).items():
        if k not in old or v[0] == "caught": old[k] = v
same = 0
for k, v in new.items():
    o = old.get(k, ["(no record)"])[0]
    if o == v[0] == "caught": same += 1
    else: print(f"{k}\n    before: {o}; now: {v[0]}" + (f" by {v[1][0][:150]}" if v[0]=="caught" and v[1] else ""))
print(f"caught before and now: {same} of {len(new)}")
miss = [k for k in old if k not in new]
if miss: print("only in the old records:", miss)
