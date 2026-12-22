#!/usr/bin/env python3
"""Cycle 46 lane A worker: variant N8 of the cycle-42 acceptor's mutations.py on the step commit.

usage: python3 -I cycle42-n8-on-da4a842.py <scratch copy of the step commit>

That script's anchor for N8 (`  let target_key = entry.def.target.source_key()\n`)
occurs three times in engine.mbt at da4a842 (also in collision_refusal and
pin_refusal), so the script stops at N8. This applies the same replacement to
the one occurrence in handle_async_return (the one followed by the D-12 check)
and runs the same two test files.
"""
import pathlib
import subprocess
import sys

WT = pathlib.Path(sys.argv[1])
fp = WT / "src/async_computations/engine.mbt"
old = "  let target_key = entry.def.target.source_key()\n  if !@runtime.schema_declares_async_computation_on("
new = "  let target_key = \"entity:Shadow\"\n  if !@runtime.schema_declares_async_computation_on("
orig = fp.read_text()
assert orig.count(old) == 1, orig.count(old)
fp.write_text(orig.replace(old, new))
try:
    print("## N8 handle_async_return checks the schema but scopes the write under a constant declared key")
    for pkg, f in [("fluxionlab/axiom/async_computations", "async_declared_target_test.mbt"),
                   ("fluxionlab/axiom/runtime", "computation_handle_id_pinning_test.mbt")]:
        p = subprocess.run(["moon", "test", "--target", "native", "-p", pkg, "--file", f],
                           cwd=WT, capture_output=True, text=True)
        out = p.stdout + p.stderr
        total = [l for l in out.splitlines() if l.startswith("Total tests")]
        print("   %s: %s" % (f, total[-1] if total else "NO TOTAL (rc=%d)" % p.returncode))
        for l in out.splitlines():
            if " failed: " in l and "(\"" in l:
                print("      failed: " + l.split("(\"", 1)[1].split("\")", 1)[0])
finally:
    fp.write_text(orig)
