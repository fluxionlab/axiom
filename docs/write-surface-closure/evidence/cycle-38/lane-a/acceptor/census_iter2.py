#!/usr/bin/env python3
"""Acceptor's own compiler-driven census (cycle 38 lane A).
Run in a copy where the 7 Controller direct writes are renamed zzw_<m> and the
2 ManagedRuntime forwards renamed zzm_<m>. Each round: moon check, collect
[4015] "Type X has no method M" errors for the 7 names, rewrite exactly that
column to the renamed method, repeat until none. Prints sites as TSV.
usage: census_iter.py <repo> <target> <out.tsv>
"""
import os, re, subprocess, sys

repo, target, out = sys.argv[1], sys.argv[2], sys.argv[3]
NAMES = set(os.environ["NAMES"].split(",")) if os.environ.get("NAMES") else {"create_fact", "create_facts_batch", "update_fact", "delete_fact",
         "create_relation", "update_relation", "delete_relation"}
hdr = re.compile(r"Error: \[(\d+)\]\s*\n\s*╭─\[ (.+?):(\d+):(\d+) \]")
msg = re.compile(r"Type (\S+) has no method (\w+)\.")
sites, others = [], []
rnd = 0
while True:
    rnd += 1
    p = subprocess.run(["moon", "check", "--target", target], cwd=repo,
                       capture_output=True, text=True)
    txt = p.stdout + p.stderr
    blocks = re.split(r"(?=Error: \[\d+\])", txt)
    hits, other = [], []
    for b in blocks:
        h = hdr.search(b)
        if not h:
            continue
        code, f, ln, col = h.group(1), h.group(2), int(h.group(3)), int(h.group(4))
        m = msg.search(b)
        rel = os.path.relpath(os.path.realpath(f), os.path.realpath(repo))
        if code == "4015" and m and m.group(2) in NAMES:
            hits.append((rel, ln, col, m.group(1).split(".")[-1], m.group(2)))
        else:
            other.append((rnd, code, rel, ln, col))
    print(f"round {rnd}: {len(hits)} sites, {len(other)} other errors", file=sys.stderr)
    if not hits:
        others = other
        break
    # rewrite, right-to-left within a line so columns stay valid
    by_file = {}
    for s in hits:
        by_file.setdefault(s[0], []).append(s)
    for rel, ss in by_file.items():
        path = os.path.join(repo, rel)
        lines = open(path, encoding="utf-8").read().split("\n")
        for (_, ln, col, ty, name) in sorted(set(ss), key=lambda s: (s[1], -s[2])):
            line = lines[ln - 1]
            i = col - 1
            assert line[i:i + len(name)] == name, (rel, ln, col, name, line)
            pre = "zzm_" if ty == "ManagedRuntime" else "zzw_"
            lines[ln - 1] = line[:i] + pre + name + line[i + len(name):]
        open(path, "w", encoding="utf-8").write("\n".join(lines))
    for s in sorted(set(hits)):
        sites.append((rnd,) + s)
with open(out, "w") as fh:
    fh.write("round\tfile\tline\tcol\treceiver_type\tmethod\n")
    for s in sites:
        fh.write("\t".join(map(str, s)) + "\n")
    fh.write("# remaining other errors: %d\n" % len(others))
    for o in others:
        fh.write("# other\t" + "\t".join(map(str, o)) + "\n")
print(f"sites {len(sites)}", file=sys.stderr)
