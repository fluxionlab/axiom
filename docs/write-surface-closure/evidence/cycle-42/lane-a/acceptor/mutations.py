#!/usr/bin/env python3
"""Acceptor's mutation run for cycle 42 lane A (M-04 step (4)).

usage: python3 -I mutations.py <worktree at the step commit> <out file> [target]

Each mutation replaces exactly one snippet (asserted to occur once), runs the
tests of the two new test files, records pass/fail counts and the failing
test names, and restores the file.
"""
import pathlib
import subprocess
import sys

WT = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2])
TARGET = sys.argv[3] if len(sys.argv) > 3 else "native"

P = "src/runtime/protocol.mbt"
E = "src/async_computations/engine.mbt"

MUTATIONS = [
    ("N0", "none (baseline)", None, None, None),
    ("N1", "resolve_schema_handles: declared handle not checked against schema", P,
     "    if !schema_declares_async_computation_on(schema, key) {\n      raise RuntimeError::Unsupported(\n        \"asynchronous computation '\"",
     "    if false {\n      raise RuntimeError::Unsupported(\n        \"asynchronous computation '\""),
    ("N2", "handle_async_return: no schema check", E,
     "  if !@runtime.schema_declares_async_computation_on(\n      controller.schema,\n      target_key,\n    ) {",
     "  if false && !@runtime.schema_declares_async_computation_on(\n      controller.schema,\n      target_key,\n    ) {"),
    ("N3", "engine register keeps the caller's target value (no owned_copy)", E,
     "  let def = { ..def, target: def.target.owned_copy(), }",
     "  let def = { ..def, target: def.target, }"),
    ("N4", "PinnedHandle::id forwards to the wrapped handle", P,
     "impl ComputationHandle for PinnedHandle with fn id(self) {\n  self.pinned_id\n}",
     "impl ComputationHandle for PinnedHandle with fn id(self) {\n  self.inner.id()\n}"),
    ("N5", "declared handle pushed unwrapped (checked but not pinned)", P,
     "    out.push(PinnedHandle::{\n      inner: h,\n      pinned: reported,\n      pinned_id: reported_id,\n    })\n    covered_targets.set(key, true)",
     "    out.push(h)\n    covered_targets.set(key, true)"),
    ("N6", "declared handle pinned on its live target (no copy)", P,
     "    let reported = h.target().owned_copy()\n    let reported_id = h.id()\n    let key = reported.source_key()\n    if !schema_declares",
     "    let reported = h.target()\n    let reported_id = h.id()\n    let key = reported.source_key()\n    if !schema_declares"),
    ("N7", "schema_declares_async_computation_on ignores the async marker", P,
     "    if binding.target.canonical_key() == target_key &&\n      binding.spec.async_config() is Some(_) {",
     "    if binding.target.canonical_key() == target_key {"),
    ("N8", "handle_async_return checks the schema but scopes the write under a caller-independent wrong key (key replaced by a constant declared key)", E,
     "  let target_key = entry.def.target.source_key()\n",
     "  let target_key = \"entity:Shadow\"\n"),
]

FILTERS = [
    ("src/async_computations", "async_declared_target_test.mbt"),
    ("src/runtime", "computation_handle_id_pinning_test.mbt"),
]


def run_tests():
    res = []
    for pkg, f in FILTERS:
        p = subprocess.run(
            ["moon", "test", "--target", TARGET, "-p", pkg.replace("src/", "fluxionlab/axiom/"), "--file", f],
            cwd=WT, capture_output=True, text=True)
        out = p.stdout + p.stderr
        total = [l for l in out.splitlines() if l.startswith("Total tests")]
        failed = [l.split("(\"", 1)[1].split("\")", 1)[0] for l in out.splitlines()
                  if " failed: " in l and "(\"" in l]
        errs = [l for l in out.splitlines() if l.startswith("Error") or "error" in l.lower()[:20]]
        res.append((f, total[-1] if total else "NO TOTAL (rc=%d) %s" % (p.returncode, " | ".join(errs[:3])), failed))
    return res


with OUT.open("w") as o:
    o.write("# mutations on %s, target %s\n" % (WT, TARGET))
    for mid, desc, path, old, new in MUTATIONS:
        orig = None
        if path:
            fp = WT / path
            orig = fp.read_text()
            assert orig.count(old) == 1, (mid, orig.count(old))
            fp.write_text(orig.replace(old, new))
        try:
            res = run_tests()
        finally:
            if path:
                (WT / path).write_text(orig)
        o.write("## %s %s\n" % (mid, desc))
        for f, total, failed in res:
            o.write("   %s: %s\n" % (f, total))
            for name in failed:
                o.write("      failed: %s\n" % name)
        o.flush()
