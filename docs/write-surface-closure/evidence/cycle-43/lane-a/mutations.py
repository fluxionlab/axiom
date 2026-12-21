#!/usr/bin/env python3
"""Cycle 43 lane A: discrimination of the step's fixes.

Each variant undoes or weakens one part of the fix in a copy of src/ taken
from <rev> with `git archive`, runs the step's new tests of the package
concerned (native), and reports how many failed. A variant is caught when at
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

RUNTIME = ("fluxionlab/axiom/runtime", "record patch hard deletion*")
ASYNC = ("fluxionlab/axiom/async_computations", "async task table collision*")
MIGRATION = ("fluxionlab/axiom/migration", "async task table collision*")

# (name, file, old, new, [(package, filter)])
VARIANTS = [
    ("D13-a exemption restored for the hard-deletion key",
     "src/runtime/scheduler.mbt",
     "    if !allowed_properties.contains(k) {",
     "    if k != @core.hard_deletion_property_name && !allowed_properties.contains(k) {",
     [RUNTIME]),
    ("D13-b hard delete through a declared patch dropped",
     "src/runtime/scheduler.mbt",
     "      hard_delete_host_in_tx(ctx, record_name, rid, emitted_out)\n      return",
     "      return",
     [RUNTIME]),
    ("A1-a case-sensitive comparison",
     "src/async_computations/ddl.mbt",
     "  let key = task_table.to_lower()",
     "  let key = task_table",
     [ASYNC]),
    ("A1-b relation join tables not compared",
     "src/async_computations/ddl.mbt",
     "if table_name.to_lower() ==\n        key =>",
     "if false && table_name ==\n        key =>",
     [ASYNC]),
    ("A1-c framework tables not compared",
     "src/async_computations/ddl.mbt",
     "  for name in framework_table_names {",
     "  for name in ([] : Array[String]) {",
     [ASYNC]),
    ("A1-d migration table names left out of the framework list",
     "src/async_computations/ddl.mbt",
     '  "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_", "_MigrationRunState_",\n',
     "",
     [MIGRATION]),
    ("A1-m id sequence left out of the framework list",
     "src/async_computations/ddl.mbt",
     "  @storage.postgres_id_sequence_name, ",
     "  ",
     [ASYNC]),
    ("A1-n migration transient table prefix not checked",
     "src/async_computations/ddl.mbt",
     "  if key.has_prefix(migration_shadow_table_prefix.to_lower()) {",
     "  if false && key.has_prefix(migration_shadow_table_prefix.to_lower()) {",
     [ASYNC, MIGRATION]),
    ("A1-e attach does not check",
     "src/async_computations/engine.mbt",
     "  for entry in self.entries {\n    require_distinct_task_table(table_map, entry)\n  }\n  controller.register_async_hook(self)",
     "  ignore(table_map)\n  controller.register_async_hook(self)",
     [ASYNC]),
    ("A1-f setup hook does not check",
     "src/async_computations/engine.mbt",
     "      Some(message) => raise @runtime.RuntimeError::Unsupported(message)",
     "      Some(_) => ()",
     [ASYNC]),
    ("A1-g invalidate_unapplied_tasks does not check",
     "src/async_computations/engine.mbt",
     ") -> Int64 raise AsyncError {\n  let entry = self.require_entry_for(controller, computation_id)",
     ") -> Int64 raise AsyncError {\n  let entry = self.require_entry(computation_id)",
     [ASYNC]),
    ("A1-h handle_async_return does not check",
     "src/async_computations/engine.mbt",
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.require_entry_for(controller, computation_id)",
     ") -> AsyncReturnOutcome raise AsyncError {\n  let entry = self.require_entry(computation_id)",
     [ASYNC]),
    ("A1-i cleanup_async_tasks does not check",
     "src/async_computations/engine.mbt",
     "  let table_map = controller_table_map(controller)\n  for entry in self.entries {\n    require_distinct_task_table(table_map, entry)\n  }\n  let use_for_update",
     "  let use_for_update",
     [ASYNC]),
    ("A1-j migrate does not check",
     "src/migration/migrate.mbt",
     "  require_distinct_async_task_tables(controller.schema)\n  if options.dry_run {",
     "  if options.dry_run {",
     [MIGRATION]),
    ("A1-k setup (migration) does not check",
     "src/migration/setup_acceptance.mbt",
     "  let acceptance = resolve_setup_acceptance(options)\n  require_distinct_async_task_tables(controller.schema)",
     "  let acceptance = resolve_setup_acceptance(options)",
     [MIGRATION]),
    ("A1-l create_migration_baseline does not check",
     "src/migration/setup_acceptance.mbt",
     ") -> MigrationManifest raise MigrationError {\n  require_distinct_async_task_tables(controller.schema)",
     ") -> MigrationManifest raise MigrationError {",
     [MIGRATION]),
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
for pkg, flt in [RUNTIME, ASYNC, MIGRATION]:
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
