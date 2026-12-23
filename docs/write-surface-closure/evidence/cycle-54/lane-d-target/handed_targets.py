#!/usr/bin/env python3
"""Lists every place where the framework hands a ComputationTarget to code of an application.

usage: python3 -I handed_targets.py <repo>
1. From the interface files: the methods of open traits, and the function types, that take a ComputationTarget.
2. From the sources without tests: every call of such a method, with its argument for the target. Exit 1 when a call hands over
   neither a copy (`owned_copy()`) nor is one of the calls named in SINGLE, whose callers ask only for targets without an array."""
import re, sys
from pathlib import Path

SINGLE = {"should_skip_setup_init"}
root = Path(sys.argv[1]) / "src"
methods = set()
print("open traits and function types that take a ComputationTarget")
for f in sorted(root.rglob("pkg.generated.mbti")):
    trait = None
    for line in f.read_text().splitlines():
        if m := re.match(r"pub\(open\) trait (\w+)", line): trait = m[1]
        elif line.startswith("}"): trait = None
        elif trait and (m := re.match(r"\s+(?:async )?fn (\w+)\((.*)\) ->", line)) and "ComputationTarget" in m[2]:
            methods.add(m[1]); print(f"  {f.parent.relative_to(root)}  {trait}::{m[1]}")
        elif not trait and re.search(r"\([^()]*ComputationTarget[^()]*\) -> &?\S*ComputationHandle", line) and "((" in line.replace("(String, ComputationTarget", "((String, ComputationTarget"):
            if m := re.match(r"pub fn (\S+?)\(.*, \(String, \S*ComputationTarget", line): print(f"  {f.parent.relative_to(root)}  callback of {m[1]}")
bad = 0
print("calls of the trait methods")
for f in sorted(root.rglob("*.mbt")):
    if re.search(r"_(wb)?test\.mbt$", f.name): continue
    s = f.read_text()
    for m in re.finditer(r"\.(%s)\(" % "|".join(sorted(methods)), s):
        i, d = m.end(), 1
        while d: d += {"(": 1, ")": -1}.get(s[i], 0); i += 1
        args = " ".join(s[m.end():i - 1].split())
        if "target" not in args: continue
        verdict = "copy" if "target.owned_copy()" in args else "single names only" if m[1] in SINGLE else "SHARED"
        bad += verdict == "SHARED"
        print(f"  {f.relative_to(root)}:{s.count(chr(10), 0, m.start()) + 1}  {m[1]}  {verdict}  ({args})")
print("handed over as they are:", bad)
sys.exit(bad > 0)
