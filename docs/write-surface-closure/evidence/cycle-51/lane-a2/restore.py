#!/usr/bin/env python3
"""Contract 3 class B for the two symbols gated in the second part of M-04 step (6a): in every test file <step> changed since
<base>, take the capability argument out of the calls of ensure_group_host_by_key and advance_external_process_fence, run
`moon fmt`, and compare with <base> byte for byte. A file that still differs has another change than that argument.
One-off evidence tool. usage (repository root): python3 -I restore.py <base> <step> <scratch dir>"""
import os, re, shutil, subprocess, sys
base, step, scr = sys.argv[1:4]
git = lambda *a: subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout
files = git("diff", "--name-only", "--diff-filter=M", base, step, "--", "*_test.mbt", "*_wbtest.mbt", "*.mbt.md", ":!docs/**").split()
tree = os.path.join(scr, "restore-tree"); shutil.rmtree(tree, ignore_errors=True); os.makedirs(tree)
subprocess.run(f"git archive {step} | tar -x -C '{tree}'", shell=True, check=True)
call = re.compile(r"((?:ensure_group_host_by_key|advance_external_process_fence)\(\s*)@kernel\.Cap::mint\(\),\s*")
n = {}
for f in files:
    p = os.path.join(tree, f); s = open(p, encoding="utf-8").read()
    s, n[f] = call.subn(r"\1", s); open(p, "w", encoding="utf-8").write(s)
subprocess.run(["moon", "fmt"], cwd=tree, capture_output=True, check=True)
print(f"# test files {step} changed since {base}, without the capability argument of the two calls, against {base}")
bad = 0
for f in files:
    same = open(os.path.join(tree, f), encoding="utf-8").read() == git("show", f"{base}:{f}"); bad += not same
    print(f"{'identical' if same else 'DIFFERS'}  {f}  (calls: {n[f]})")
print("files:", len(files), "differing:", bad)
