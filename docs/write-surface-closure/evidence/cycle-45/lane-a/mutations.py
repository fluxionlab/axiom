#!/usr/bin/env python3
"""Cycle 45 lane A: discrimination of the card 1 rework (one admission rule).

Each variant undoes or weakens one part of the fix in a copy of src/ taken
from <rev> with `git archive`, runs the new late-registration tests (root package)
and the cycle 43 collision tests (async_computations package), native, and reports how many failed. A variant is caught when at
least one test fails. The working tree is not touched.

usage (repository root): python3 -I <this file> <rev> <scratch-dir>
"""
import os
import re
import shutil
import subprocess
import sys

REV, SCRATCH = sys.argv[1], os.path.abspath(sys.argv[2])
ENV = dict(os.environ)
ENV["PATH"] = ":".join([
    os.path.expanduser("~/.moon/bin"),
    "/Users/camus/.nvm/versions/node/v26.11.1/bin",
    "/opt/homebrew/opt/libpq/bin",
    "/opt/homebrew/bin",
    ENV.get("PATH", ""),
])

LATE = ("fluxionlab/axiom", "async task table late registration*")
ASYNC = ("fluxionlab/axiom/async_computations", "async task table collision*")
E = "src/async_computations/engine.mbt"

# (name, file, old, new, [(package, filter)])
VARIANTS = [
    ("B-a admission ignores collisions", E,
     "    Some(other) => Some(subject + \" is also the physical name of \" + other)",
     "    Some(_) => {\n      entry.admitted_generation = generation\n      None\n    }",
     [LATE, ASYNC]),
    ("B-b an engine serving no schema admits", E,
     "  if generation == 0 {\n    return Some(",
     "  if false {\n    return Some(",
     [LATE]),
    ("B-c an admitted entry is never checked again", E,
     "  if generation > 0 && entry.admitted_generation == generation {",
     "  if generation > 0 && entry.admitted_generation > 0 {",
     [LATE]),
    ("B-d on_mutations_propagated does not admit", E,
     "        for idx in entry_indices {\n          self.admit_for_hook(self.entries[idx])\n        }\n",
     "",
     [LATE]),
    ("B-e on_sync_output_produced does not admit", E,
     "      self.admit_for_hook(entry)\n      let scope = match entry.def.target {",
     "      let scope = match entry.def.target {",
     [LATE]),
    ("B-f on_async_scheduled does not admit", E,
     "      self.admit_for_hook(entry)\n      let (args, freshness_key) = decode_async_schedule_envelope(",
     "      let (args, freshness_key) = decode_async_schedule_envelope(",
     [LATE]),
    ("B-g list_tasks does not admit", E,
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n  let entry = self.admitted_entry(computation_id)",
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n  let entry = self.require_entry(computation_id)",
     [LATE]),
    ("B-h find_task does not admit", E,
     ") -> AsyncTaskRecord? raise AsyncError {\n  let entry = self.admitted_entry(computation_id)",
     ") -> AsyncTaskRecord? raise AsyncError {\n  let entry = self.require_entry(computation_id)",
     [LATE]),
    ("B-i complete_task_as_worker does not admit", E,
     "  result : Json,\n) -> Int64 raise AsyncError {\n  let entry = self.admitted_entry(computation_id)",
     "  result : Json,\n) -> Int64 raise AsyncError {\n  let entry = self.require_entry(computation_id)",
     [LATE]),
    ("B-j on_setup does not serve the schema", E,
     "  self.serve(storage.table_map)\n",
     "",
     [LATE]),
    ("B-k attach does not serve or admit", E,
     "  self.serve(controller_table_map(controller))\n  self.admit_all()\n  controller.register_async_hook(self)",
     "  controller.register_async_hook(self)",
     [ASYNC]),
    ("B-l on_setup does not admit", E,
     "  for entry in self.entries {\n    self.admit_for_hook(entry)\n  }\n",
     "",
     [ASYNC]),
    ("B-m invalidate_unapplied_tasks does not serve", E,
     "  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),\n) -> Int64 raise AsyncError {\n  self.serve(controller_table_map(controller))\n",
     "  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),\n) -> Int64 raise AsyncError {\n",
     [LATE]),
    ("B-n handle_async_return does not serve", E,
     ") -> AsyncReturnOutcome raise AsyncError {\n  self.serve(controller_table_map(controller))\n",
     ") -> AsyncReturnOutcome raise AsyncError {\n",
     [LATE]),
    ("B-o cleanup_async_tasks does not serve", E,
     "  self.serve(controller_table_map(controller))\n  self.admit_all()\n  let use_for_update",
     "  self.admit_all()\n  let use_for_update",
     [LATE]),
]


def fresh_tree(path):
    if os.path.exists(path):
        shutil.rmtree(path)
    os.makedirs(path)
    archive = subprocess.run(["git", "archive", REV], check=True, capture_output=True).stdout
    subprocess.run(["tar", "-x", "-C", path], input=archive, check=True)


def run_tests(tree, pkg, flt):
    p = subprocess.run(
        ["moon", "test", "--target", "native", "-p", pkg, "-f", flt],
        cwd=tree, env=ENV, capture_output=True, text=True,
    )
    out = p.stdout + p.stderr
    m = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)\.", out)
    if m:
        t, ok, bad = m[-1]
        return f"total={t} passed={ok} failed={bad}", int(bad) > 0
    tail = [l for l in out.splitlines() if "rror" in l][:2]
    return "no test summary (exit %d): %s" % (p.returncode, " | ".join(tail)), None


print(f"# rev {subprocess.run(['git', 'rev-parse', '--short', REV], capture_output=True, text=True).stdout.strip()}")
tree = os.path.join(SCRATCH, "tree")
fresh_tree(tree)
for pkg, flt in [LATE, ASYNC]:
    summary, _ = run_tests(tree, pkg, flt)
    print(f"unmutated {pkg} -f '{flt}': {summary}")
caught_all = True
for name, rel, old, new, targets in VARIANTS:
    fresh_tree(tree)
    path = os.path.join(tree, rel)
    text = open(path).read()
    n = text.count(old)
    if n != 1:
        print(f"{name}: anchor found {n} times in {rel}; variant not applied")
        caught_all = False
        continue
    open(path, "w").write(text.replace(old, new))
    for pkg, flt in targets:
        summary, caught = run_tests(tree, pkg, flt)
        verdict = {True: "caught", False: "NOT caught", None: "did not run"}[caught]
        if caught is not True:
            caught_all = False
        print(f"{name}: {pkg} -f '{flt}': {summary} -> {verdict}")
print("all variants caught" if caught_all else "SOME VARIANT NOT CAUGHT OR NOT RUN")
