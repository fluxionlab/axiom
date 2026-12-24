#!/usr/bin/env python3
"""Cycle 48 lane A: discrimination of M-04 step (5a), fourth submission (the
quantities derived from a Properties target depend on its column set only),
followed by the variants of the third submission (cycle 46: the comparison key,
task table against task table, the pin, the structure of the admission), which
are this file's K-, T-, P-, O- and S- variants unchanged.

Each variant undoes or weakens one part of the fix in a copy of the tree taken
from <rev> with `git archive`, runs the tests named for it (native) and reports
how many failed. A variant is caught when at least one test fails. The copy is
made once; after each variant the mutated file is restored from <rev>. The
working tree is not touched. A variant is one replacement, or a list of
replacements in one file (its `old` is then a list of (old, new) pairs and its
`new` is None).

usage (repository root): python3 -I <this file> <rev> <scratch-dir> [<name prefix>,...]
With the third argument only the variants whose name starts with one of the
prefixes run (the unmutated run is skipped).
"""
import os
import re
import shutil
import subprocess
import sys

REV, SCRATCH = sys.argv[1], os.path.abspath(sys.argv[2])
ONLY = sys.argv[3].split(",") if len(sys.argv) > 3 else None
ENV = dict(os.environ)
ENV["PATH"] = ":".join([
    os.path.expanduser("~/.moon/bin"),
    "/Users/camus/.nvm/versions/node/v26.11.1/bin",
    "/opt/homebrew/opt/libpq/bin",
    "/opt/homebrew/bin",
    ENV.get("PATH", ""),
])
ENV.setdefault("AXIOM_PG_URL", "postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")

ROOT = "fluxionlab/axiom"
KEY = (ROOT, "async task table name key*")
PIN = (ROOT, "async task table pin*")
LATE = (ROOT, "async task table late registration*")
DLR = (ROOT, "async task table declared late registration*")
ASYNC = ("fluxionlab/axiom/async_computations", "async task table collision*")
MIG = ("fluxionlab/axiom/migration", "async task table*")
TID = (ROOT, "async task table target identity*")
TIDM = ("fluxionlab/axiom/migration", "async task table target identity*")
CORE = "src/core/open_schema.mbt"
RT = "src/runtime/protocol.mbt"

NAME_CANON = '      @core.canonical_target_properties(properties).join("_")\n'
NAME_RAW = '      properties.join("_")\n'
FRESH_CANON = '      @core.canonical_target_properties(properties).join(",") +\n      "]"\n    @runtime.ComputationTarget::Global(name) => name\n'
FRESH_RAW = '      properties.join(",") +\n      "]"\n    @runtime.ComputationTarget::Global(name) => name\n'
E = "src/async_computations/engine.mbt"
DDL = "src/async_computations/ddl.mbt"
M = "src/migration/ddl_executor.mbt"

# What a path does when it checks the collision but not the pin: the pin is
# given the definition's own configuration as the schema's declaration.
def unpinned(declared):
    return ("{ .." + declared + ", async_configs: Map([(entry.def.target.source_key(), [entry.def.config])]) }")

COLLISION_ONLY_BOUND = (
    "  let entry = self.require_entry(computation_id)\n"
    "  if self.bound.length() == 0 {\n"
    "    raise AsyncError::InvalidConfiguration(\"async task table '\" + entry.task_table_name + \"' is not used: never attached\")\n"
    "  }\n"
    "  for declared in self.bound {\n"
    "    match collision_refusal(entry, declared) {\n"
    "      Some(message) => raise AsyncError::InvalidConfiguration(message)\n"
    "      None => ()\n"
    "    }\n"
    "  }\n"
)
COLLISION_ONLY_CONTROLLER = (
    "  let entry = self.require_entry(computation_id)\n"
    "  match collision_refusal(entry, controller_tables(controller)) {\n"
    "    Some(message) => raise AsyncError::InvalidConfiguration(message)\n"
    "    None => ()\n"
    "  }\n"
)

# (name, file, old, new, [(package, filter)])
VARIANTS = [
    # --- the derived quantities of a Properties target (fourth submission) ---
    ("I-1 the task table name and the freshness key are built from the columns as written", DDL,
     [(NAME_CANON, NAME_RAW), (FRESH_CANON, FRESH_RAW)], None,
     [TID, TIDM]),
    ("I-2 only the task table name is built from the columns as written", DDL,
     NAME_CANON, NAME_RAW,
     [TID, TIDM]),
    ("I-3 only the freshness key is built from the columns as written", DDL,
     FRESH_CANON, FRESH_RAW,
     [TID]),
    ("I-4 the canonical column list keeps a column listed twice", CORE,
     "    if !seen.contains(p) {\n      seen.set(p, true)\n      uniq.push(p)\n    }\n",
     "    seen.set(p, true)\n    uniq.push(p)\n",
     [TID, TIDM]),
    ("I-5 the canonical column list is not sorted", CORE,
     "  uniq.sort_by(fn(a, b) { a.lexical_compare(b) })\n  uniq\n",
     "  uniq\n",
     [TID, TIDM]),
    ("I-6 the canonical column list is sorted by length first (String's compare, as the manifest sorts)", CORE,
     "  uniq.sort_by(fn(a, b) { a.lexical_compare(b) })\n  uniq\n",
     "  uniq.sort()\n  uniq\n",
     [TIDM]),
    ("I-7 the task table name sorts the columns by length first instead of taking the canonical list", DDL,
     NAME_CANON,
     '      (fn() { let c = properties.copy(); c.sort(); c })().join("_")\n',
     [TIDM]),
    ("I-8 source_key is built from the columns as written", RT,
     '      @core.canonical_target_properties(properties).join(",") +\n',
     '      properties.join(",") +\n',
     [TID, TIDM]),
    # --- the comparison key -------------------------------------------------
    ("K-1 the key is only the case-folded string (no truncation to 63 bytes)", DDL,
     "    if bytes + width > 63 {\n      break\n    }\n",
     "",
     [KEY, MIG]),
    ("K-2 the key keeps the case", DDL,
     "    if c >= 'A' && c <= 'Z' {\n      buf.write_char((cp + 32).unsafe_to_char())\n    } else {\n      buf.write_char(c)\n    }\n",
     "    buf.write_char(c)\n",
     [KEY, ASYNC, MIG]),
    ("K-3 the key counts characters, not bytes", DDL,
     "    let width : Int32 = if cp <= 0x7f {\n      1\n    } else if cp <= 0x7ff {\n      2\n    } else if cp <= 0xffff {\n      3\n    } else {\n      4\n    }\n",
     "    let width : Int32 = if cp >= 0 { 1 } else { 1 }\n",
     [KEY]),
    ("K-4 the admission compares the task table by its case-folded string", DDL,
     "  let key = table_name_key(task_table)\n  match names.get(key) {",
     "  let key = task_table.to_lower()\n  match names.get(key) {",
     [KEY, MIG]),
    ("K-5 the engine's claimed-table check compares the raw name", E,
     "  let task_table_key = table_name_key(task_table_name)\n",
     "  let task_table_key = task_table_name\n",
     [KEY]),
    ("K-6 the engine compares declared task tables of other targets by the raw name", E,
     "  match declared.task_tables.get(table_name_key(entry.task_table_name)) {",
     "  match declared.task_tables.get(entry.task_table_name) {",
     [KEY]),
    ("K-7 the migration compares the declared task tables by the raw name", M,
     "    let key = @async_computations.table_name_key(task_table)\n    match declared_by_key.get(key) {",
     "    let key = task_table\n    match declared_by_key.get(key) {",
     [MIG]),
    ("K-8 the migration compares a previous task table with the declared ones by the raw name", M,
     "    match declared_by_key.get(@async_computations.table_name_key(task_table)) {",
     "    match declared_by_key.get(task_table) {",
     [MIG]),
    # --- task table against task table -------------------------------------
    ("T-1 the engine does not compare with the task tables the schema declares for other targets", E,
     "        if other_target != target_key {\n          return Some(",
     "        if false && other_target != target_key {\n          return Some(",
     [KEY]),
    ("T-2 the engine's claimed-table check is removed", E,
     "  match self.table_owners.get(task_table_key) {\n    Some(existing_id) =>",
     "  match (None : String?) {\n    Some(existing_id) =>",
     [KEY]),
    # Two declared targets with one key are refused twice over: when the second
    # one is listed, and again in the loop that compares every task table with
    # the declared ones of other targets. T-3 removes both for declared task
    # tables and keeps the loop's comparison for the previous manifest's.
    ("T-3 the migration does not refuse two targets declaring one task table", M,
     [("    match declared_by_key.get(key) {\n      Some(other_target) =>\n        raise MigrationError::Runtime(",
       "    match (None : String?) {\n      Some(other_target) =>\n        raise MigrationError::Runtime("),
      ("      Some(other_target) if other_target != target_key =>",
       "      Some(other_target) if other_target != target_key && subject.contains(\"recorded in the previous\") =>")],
     None,
     [MIG]),
    ("T-3a only the refusal when the second target is listed is removed (the loop still refuses: expected not caught)", M,
     "    match declared_by_key.get(key) {\n      Some(other_target) =>\n        raise MigrationError::Runtime(",
     "    match (None : String?) {\n      Some(other_target) =>\n        raise MigrationError::Runtime(",
     [MIG]),
    ("T-4 the migration lists a task table once (the second target with the same name is dropped)", M,
     "            let target_key = target.source_key()\n            if !seen.contains(target_key) {\n              seen.set(target_key, true)",
     "            let target_key = @async_computations.resolve_task_table_name(target, ac)\n            if !seen.contains(target_key) {\n              seen.set(target_key, true)",
     [MIG]),
    ("T-5 the migration does not compare a previous task table with the declared ones of other targets", M,
     "      Some(other_target) if other_target != target_key =>",
     "      Some(other_target) if other_target != target_key && false =>",
     [MIG]),
    # --- the pin ------------------------------------------------------------
    ("P-0 the admission does not pin", E,
     "    None => pin_refusal(entry, declared)\n",
     "    None => None\n",
     [PIN, LATE]),
    ("P-1 on_setup does not pin", E,
     "  for entry in self.entries {\n    admit_for_hook(entry, hook.declared)\n  }\n",
     "  for entry in self.entries {\n    admit_for_hook(entry, " + unpinned("hook.declared") + ")\n  }\n",
     [PIN]),
    ("P-2 on_sync_output_produced does not pin", E,
     "      admit_for_hook(entry, hook.declared)\n      let scope = match entry.def.target {",
     "      admit_for_hook(entry, " + unpinned("hook.declared") + ")\n      let scope = match entry.def.target {",
     [PIN, LATE]),
    ("P-3 on_async_scheduled does not pin", E,
     "      admit_for_hook(entry, hook.declared)\n      let (args, freshness_key) = decode_async_schedule_envelope(",
     "      admit_for_hook(entry, " + unpinned("hook.declared") + ")\n      let (args, freshness_key) = decode_async_schedule_envelope(",
     [PIN, LATE]),
    ("P-4 on_mutations_propagated does not pin", E,
     "        for idx in entry_indices {\n          admit_for_hook(self.entries[idx], hook.declared)\n        }\n",
     "        for idx in entry_indices {\n          let entry = self.entries[idx]\n          admit_for_hook(entry, " + unpinned("hook.declared") + ")\n        }\n",
     [PIN, LATE]),
    ("P-5 invalidate_unapplied_tasks does not pin", E,
     ") -> Int64 raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> Int64 raise AsyncError {\n" + COLLISION_ONLY_CONTROLLER,
     [PIN]),
    ("P-6 handle_async_return does not pin", E,
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> AsyncReturnOutcome raise AsyncError {\n" + COLLISION_ONLY_CONTROLLER,
     [PIN]),
    ("P-7 cleanup_async_tasks does not pin", E,
     "  self.admit_all(controller_tables(controller))\n",
     "  for entry in self.entries {\n    match collision_refusal(entry, controller_tables(controller)) {\n      Some(message) => raise AsyncError::InvalidConfiguration(message)\n      None => ()\n    }\n  }\n",
     [PIN]),
    ("P-8 list_tasks does not pin", E,
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n" + COLLISION_ONLY_BOUND,
     [PIN]),
    ("P-9 find_task does not pin", E,
     ") -> AsyncTaskRecord? raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     ") -> AsyncTaskRecord? raise AsyncError {\n" + COLLISION_ONLY_BOUND,
     [PIN]),
    ("P-10 complete_task_as_worker does not pin", E,
     "  result : Json,\n) -> Int64 raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     "  result : Json,\n) -> Int64 raise AsyncError {\n" + COLLISION_ONLY_BOUND,
     [PIN]),
    ("P-11 the pin admits a target without a binding", E,
     "    None =>\n      Some(\n        subject +\n        \"the schema declares no asynchronous computation binding on its target '\" +\n        target_key +\n        \"'\",\n      )\n",
     "    None => None\n",
     [PIN, LATE]),
    ("P-12 the pin compares only the task table name", E,
     "      if configs.contains(entry.def.config) {\n",
     "      if configs.iter().any(fn(c) { c.task_record_name == entry.def.config.task_record_name }) {\n",
     [PIN]),
    ("P-13 the pin ignores the task table name", E,
     "      if configs.contains(entry.def.config) {\n",
     "      if configs.iter().any(fn(c) { { ..c, task_record_name: entry.def.config.task_record_name } == entry.def.config }) {\n",
     [PIN, LATE]),
    ("P-14 the driver-only methods pin against the first attached controller only", E,
     "  for declared in self.bound {\n    match admission_refusal(entry, declared) {\n      Some(message) => return Some(message)\n      None => ()\n    }\n  }\n",
     "  for declared in self.bound {\n    match collision_refusal(entry, declared) {\n      Some(message) => return Some(message)\n      None => ()\n    }\n  }\n  match pin_refusal(entry, self.bound[0]) {\n    Some(message) => return Some(message)\n    None => ()\n  }\n",
     [PIN]),
    # --- order --------------------------------------------------------------
    ("O-1 the admission reports the pin before the collision", E,
     "  match collision_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => pin_refusal(entry, declared)\n  }\n",
     "  match pin_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => collision_refusal(entry, declared)\n  }\n",
     [LATE, ASYNC, KEY]),
    ("O-2 the admission does not check collisions", E,
     "  match collision_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => pin_refusal(entry, declared)\n  }\n",
     "  pin_refusal(entry, declared)\n",
     [LATE, DLR, ASYNC, KEY]),
    # --- the admission structure of cycle 45, on this step's names ----------
    # (evidence/cycle-45/lane-a/mutations.py B-b ... B-o, M-a, M-b, whose anchors
    # no longer match; B-a is O-2 above.)
    ("S-1 an engine never attached admits the driver-only methods", E,
     "  if self.bound.length() == 0 {\n    return Some(",
     "  if false {\n    return Some(",
     [LATE, PIN]),
    ("S-2 hooks check against the first attached controller's declarations, not their own controller's", E,
     "  controller.register_async_hook(ControllerBoundHook::{\n    engine: self,\n    declared,\n  })",
     "  controller.register_async_hook(ControllerBoundHook::{\n    engine: self,\n    declared: if self.bound.length() > 0 { self.bound[0] } else { declared },\n  })",
     [LATE, DLR]),
    ("S-3 on_mutations_propagated does not admit", E,
     "        for idx in entry_indices {\n          admit_for_hook(self.entries[idx], hook.declared)\n        }\n",
     "",
     [LATE, PIN]),
    ("S-4 on_sync_output_produced does not admit", E,
     "      admit_for_hook(entry, hook.declared)\n      let scope = match entry.def.target {",
     "      let scope = match entry.def.target {",
     [LATE, PIN]),
    ("S-5 on_async_scheduled does not admit", E,
     "      admit_for_hook(entry, hook.declared)\n      let (args, freshness_key) = decode_async_schedule_envelope(",
     "      let (args, freshness_key) = decode_async_schedule_envelope(",
     [LATE, PIN]),
    ("S-6 on_setup does not admit", E,
     "  for entry in self.entries {\n    admit_for_hook(entry, hook.declared)\n  }\n",
     "",
     [ASYNC, PIN]),
    ("S-7 list_tasks does not admit", E,
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     ") -> Array[AsyncTaskRecord] raise AsyncError {\n  let entry = self.require_entry(computation_id)\n",
     [LATE, PIN]),
    ("S-8 find_task does not admit", E,
     ") -> AsyncTaskRecord? raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     ") -> AsyncTaskRecord? raise AsyncError {\n  let entry = self.require_entry(computation_id)\n",
     [LATE, PIN]),
    ("S-9 complete_task_as_worker does not admit", E,
     "  result : Json,\n) -> Int64 raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     "  result : Json,\n) -> Int64 raise AsyncError {\n  let entry = self.require_entry(computation_id)\n",
     [LATE, PIN]),
    ("S-10 attach does not record the controller's declarations for the driver-only methods", E,
     "  self.bound.push(declared)\n",
     "",
     [LATE, PIN]),
    ("S-11 attach does not check collisions", E,
     "  for entry in self.entries {\n    match collision_refusal(entry, declared) {\n      Some(message) => raise AsyncError::InvalidConfiguration(message)\n      None => ()\n    }\n  }\n  controller.register_async_hook(",
     "  controller.register_async_hook(",
     [ASYNC, KEY]),
    ("S-12 invalidate_unapplied_tasks checks against the attached controllers' declarations, not the given controller's", E,
     ") -> Int64 raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> Int64 raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     [LATE]),
    ("S-13 handle_async_return checks against the attached controllers' declarations, not the given controller's", E,
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.bound_entry(computation_id)\n",
     [LATE]),
    ("S-14 cleanup_async_tasks checks against the attached controllers' declarations, not the given controller's", E,
     "  self.admit_all(controller_tables(controller))\n",
     "  for entry in self.entries {\n    match self.bound_refusal(entry) {\n      Some(message) => raise AsyncError::InvalidConfiguration(message)\n      None => ()\n    }\n  }\n",
     [LATE]),
    ("S-15 invalidate_unapplied_tasks does not admit", E,
     ") -> Int64 raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> Int64 raise AsyncError {\n  let entry = self.require_entry(computation_id)\n",
     [ASYNC, PIN]),
    ("S-16 handle_async_return does not admit", E,
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n",
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.require_entry(computation_id)\n",
     [ASYNC, PIN]),
    ("S-17 cleanup_async_tasks does not admit", E,
     "  self.admit_all(controller_tables(controller))\n",
     "",
     [ASYNC, PIN]),
    ("S-18 the migration does not check the previous manifest's task tables", M,
     "  if previous is Some(manifest) {",
     "  if (None : MigrationManifest?) is Some(manifest) {",
     [MIG]),
    ("S-19 plan_migration_schema does not check", "src/migration/diff.mbt",
     "  require_distinct_async_task_tables(\n    next_storage.schema,\n    previous=previous_manifest,\n  )\n",
     "",
     [MIG]),
]


def git_show(rel):
    return subprocess.run(["git", "show", f"{REV}:{rel}"], check=True, capture_output=True, text=True).stdout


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


print(f"# rev {subprocess.run(['git', 'rev-parse', '--short', REV], capture_output=True, text=True).stdout.strip()}", flush=True)
tree = os.path.join(SCRATCH, "tree")
fresh_tree(tree)
if ONLY is None:
    for pkg, flt in [TID, TIDM, KEY, PIN, LATE, DLR, ASYNC, MIG]:
        summary, _ = run_tests(tree, pkg, flt)
        print(f"unmutated {pkg} -f '{flt}': {summary}", flush=True)
caught_all = True
for name, rel, old, new, targets in VARIANTS:
    if ONLY is not None and not any(name.startswith(prefix) for prefix in ONLY):
        continue
    text = git_show(rel)
    path = os.path.join(tree, rel)
    edits = old if new is None else [(old, new)]
    counts = [text.count(o) for o, _ in edits]
    if any(n != 1 for n in counts):
        print(f"{name}: anchor found {counts} times in {rel}; variant not applied", flush=True)
        caught_all = False
        continue
    mutated = text
    for o, n in edits:
        mutated = mutated.replace(o, n)
    open(path, "w").write(mutated)
    try:
        caught_any = False
        for pkg, flt in targets:
            summary, caught = run_tests(tree, pkg, flt)
            verdict = {True: "caught", False: "not caught by this group", None: "did not run"}[caught]
            if caught is None:
                caught_all = False
            caught_any = caught_any or bool(caught)
            print(f"{name}: {pkg} -f '{flt}': {summary} -> {verdict}", flush=True)
        if not caught_any and "expected not caught" in name:
            print(f"{name}: not caught, as expected (the behaviour is unchanged)", flush=True)
        elif not caught_any:
            caught_all = False
            print(f"{name}: NOT CAUGHT", flush=True)
        elif "expected not caught" in name:
            caught_all = False
            print(f"{name}: CAUGHT, though expected to change no behaviour", flush=True)
    finally:
        open(path, "w").write(text)
print("all variants caught (those marked expected not caught excepted)" if caught_all else "SOME VARIANT NOT CAUGHT OR NOT RUN", flush=True)
