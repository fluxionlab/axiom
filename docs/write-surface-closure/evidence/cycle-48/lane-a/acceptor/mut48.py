#!/usr/bin/env python3
# Cycle 48 lane A acceptor (derived from cycle 46's mut46.py): cycle 46's variants on 7b1c270 (P9's anchor follows the deleted
# comment) plus this step's variants of the derivation (R*). Each variant is applied to a fresh copy of the
# tree (git archive); a replacement that does not match exactly once aborts that variant (it is NOT run).
# The A1 test files of the three packages are then run with --target native; "caught" = some test failed.
# usage: python3 -I mut46.py <repo> <rev> <scratch> [variant ...]
import subprocess, sys, os, shutil, re

REPO, REV, SCR = sys.argv[1], sys.argv[2], sys.argv[3]
ONLY = sys.argv[4:]
ENV = dict(os.environ)
ENV["PATH"] = os.path.expanduser("~/.moon/bin") + ":/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + ENV["PATH"]
ENV.update(AXIOM_PG_HOST="127.0.0.1", AXIOM_PG_PORT="55439", AXIOM_PG_USER="axiom", AXIOM_PG_PASSWORD="axiom",
           AXIOM_PG_DB="axiom_default", AXIOM_PG_URL="postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")

ENG = "src/async_computations/engine.mbt"
DDL = "src/async_computations/ddl.mbt"
MIG = "src/migration/ddl_executor.mbt"
CORE = "src/core/open_schema.mbt"
MAN = "src/migration/manifest.mbt"
RAW = """
///|
fn RAWFN(target : @runtime.ComputationTarget, config : @core.AsyncConfig) -> String {
  match target {
    @runtime.ComputationTarget::Properties(record~, properties~) if config.task_record_name.length() == 0 =>
      "_AsyncTask_" + record + "_" + properties.join("_")
    _ => @async_computations.resolve_task_table_name(target, config)
  }
}
"""
HELP = {"acc_raw_name(": (ENG, RAW.replace("RAWFN", "acc_raw_name").replace("@async_computations.", "")), "acc_raw_name_mig(": (MIG, RAW.replace("RAWFN", "acc_raw_name_mig")), "acc_raw_name_man(": (MAN, RAW.replace("RAWFN", "acc_raw_name_man"))}

NOPIN_HELPERS = """
///|
fn acc_admit_nopin(entry : AsyncComputationEntry, declared : DeclaredTables) -> Unit raise @runtime.RuntimeError {
  match collision_refusal(entry, declared) {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => ()
  }
}

///|
fn acc_entry_nopin(eng : AsyncComputationEngine, computation_id : String, declared : DeclaredTables) -> AsyncComputationEntry raise AsyncError {
  let entry = eng.require_entry(computation_id)
  match collision_refusal(entry, declared) {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => ()
  }
  entry
}
"""

def hook_site(after, n_context):
    """replace admit_for_hook at the site whose preceding text is `after`"""
    return (ENG, after + "admit_for_hook(", after + "acc_admit_nopin(")

V = {
  # --- comparison key ---
  "K1 key = ASCII lower case only (no truncation)": [
    (DDL, "    if bytes + width > 63 {\n      break\n    }\n", "")],
  "K2 key = truncation only (no case fold)": [
    (DDL, "    if c >= 'A' && c <= 'Z' {\n      buf.write_char((cp + 32).unsafe_to_char())\n    } else {\n      buf.write_char(c)\n    }",
          "    buf.write_char(c)")],
  "K3 key truncates at 64 bytes": [(DDL, "if bytes + width > 63 {", "if bytes + width > 64 {")],
  "K4 key counts UTF-16 units, not UTF-8 bytes": [(DDL, "    let width : Int32 = if cp <= 0x7f {\n      1\n    } else if cp <= 0x7ff {\n      2\n    } else if cp <= 0xffff {\n      3\n    } else {\n      4\n    }",
          "    let width : Int32 = if cp <= 0xffff { 1 } else { 2 }")],
  "K5 engine occupancy by raw name": [(ENG, "let task_table_key = table_name_key(task_table_name)", "let task_table_key = task_table_name")],
  # --- task table against task table ---
  "T1 engine: no check against other targets' declared task tables": [
    (ENG, "  match declared.task_tables.get(table_name_key(entry.task_table_name)) {", "  match (None : Array[String]?) {")],
  "T2 migration: no between check (both places)": [
    (MIG, "    match declared_by_key.get(key) {\n      Some(other_target) =>", "    match (None : String?) {\n      Some(other_target) =>"),
    (MIG, "    match declared_by_key.get(@async_computations.table_name_key(task_table)) {", "    match (None : String?) {")],
  "T3 migration: no between check for previous-manifest names": [
    (MIG, "            computation_target_from_manifest(c).source_key(),", "            \"\",")],
  "T4 migration: collect dedups by task table name again": [
    (MIG, "            let target_key = target.source_key()\n            if !seen.contains(target_key) {\n              seen.set(target_key, true)",
          "            let target_key = @async_computations.resolve_task_table_name(target, ac)\n            if !seen.contains(target_key) {\n              seen.set(target_key, true)")],
  # --- pin ---
  "P0 pin removed everywhere": [(ENG, "    None => pin_refusal(entry, declared)", "    None => None")],
  "P1 pin compares task_record_name only": [
    (ENG, "      if configs.contains(entry.def.config) {", "      if configs.iter().any(fn(c) { c.task_record_name == entry.def.config.task_record_name }) {")],
  "P2 pin compares target only": [(ENG, "      if configs.contains(entry.def.config) {", "      if true {")],
  "P3 pin removed on on_setup": [(ENG, "  for entry in self.entries {\n    admit_for_hook(entry, hook.declared)\n  }\n  for entry in self.entries {\n    setup_async_task_table(",
                                  "  for entry in self.entries {\n    acc_admit_nopin(entry, hook.declared)\n  }\n  for entry in self.entries {\n    setup_async_task_table(")],
  "P4 pin removed on on_sync_output_produced": [(ENG, "      admit_for_hook(entry, hook.declared)\n      let scope =", "      acc_admit_nopin(entry, hook.declared)\n      let scope =")],
  "P5 pin removed on on_async_scheduled": [(ENG, "      admit_for_hook(entry, hook.declared)\n      let (args, freshness_key)", "      acc_admit_nopin(entry, hook.declared)\n      let (args, freshness_key)")],
  "P6 pin removed on on_mutations_propagated": [(ENG, "          admit_for_hook(self.entries[idx], hook.declared)", "          acc_admit_nopin(self.entries[idx], hook.declared)")],
  "P7 pin removed on the driver-only methods": [(ENG, "  for declared in self.bound {\n    match admission_refusal(entry, declared) {", "  for declared in self.bound {\n    match collision_refusal(entry, declared) {")],
  "P8 pin removed on invalidate_unapplied_tasks": [
    (ENG, "  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n  let (removed,", "  let entry = acc_entry_nopin(self, computation_id, controller_tables(controller))\n  let (removed,")],
  "P9 pin removed on handle_async_return": [
    (ENG, "  let entry = self.admitted_entry(computation_id, controller_tables(controller))\n  let use_for_update", "  let entry = acc_entry_nopin(self, computation_id, controller_tables(controller))\n  let use_for_update")],
  "C1 pin checked before the collision": [
    (ENG, "  match collision_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => pin_refusal(entry, declared)\n  }",
          "  match pin_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => collision_refusal(entry, declared)\n  }")],
  "C2 collision check removed from admission (pin only)": [
    (ENG, "  match collision_refusal(entry, declared) {\n    Some(message) => Some(message)\n    None => pin_refusal(entry, declared)\n  }",
          "  pin_refusal(entry, declared)")],
  "P10 pin removed on cleanup_async_tasks": [
    (ENG, "  self.admit_all(controller_tables(controller))", "  let acc_d = controller_tables(controller)\n  for e in self.entries { let _ = acc_entry_nopin(self, e.def.id, acc_d) }")],
  # --- cycle 48: quantities derived from a Properties target ---
  "R1 name and freshness key from the columns as written": [
    (DDL, "@core.canonical_target_properties(properties).join(\"_\")", "properties.join(\"_\")"),
    (DDL, "@core.canonical_target_properties(properties).join(\",\")", "properties.join(\",\")")],
  "R2 only the task table name from the columns as written": [
    (DDL, "@core.canonical_target_properties(properties).join(\"_\")", "properties.join(\"_\")")],
  "R3 only the freshness key from the columns as written": [
    (DDL, "@core.canonical_target_properties(properties).join(\",\")", "properties.join(\",\")")],
  "R4 canonical list keeps duplicates": [
    (CORE, "    if !seen.contains(p) {\n      seen.set(p, true)\n      uniq.push(p)\n    }", "    uniq.push(p)")],
  "R5 canonical list not sorted": [
    (CORE, "  uniq.sort_by(fn(a, b) { a.lexical_compare(b) })\n", "")],
  "R6 engine: definition's name from the columns as written (second derivation)": [
    (ENG, "  let task_table_name = resolve_task_table_name(def.target, def.config)", "  let task_table_name = acc_raw_name(def.target, def.config)")],
  "R7 engine: binding's name from the columns as written (DeclaredTables)": [
    (ENG, "          resolve_task_table_name(declared_target(binding.target), config),", "          acc_raw_name(declared_target(binding.target), config),")],
  "R8 migration: tables built from the binding's columns as written": [
    (MIG, "                  @async_computations.resolve_task_table_name(target, ac),", "                  acc_raw_name_mig(target, ac),")],
  "R9 manifest records the name from its (shortlex) column list as written": [
    (MAN, "        Json::string(@async_computations.resolve_task_table_name(target, cfg)),", "        Json::string(acc_raw_name_man(target, cfg)),")],
}

TESTS = ["src/async_task_table_name_key_test.mbt", "src/async_task_table_pin_test.mbt",
         "src/async_task_table_declared_late_registration_test.mbt", "src/async_task_table_late_registration_test.mbt",
         "src/async_computations/async_task_table_collision_test.mbt", "src/async_computations/async_declared_target_test.mbt",
         "src/migration/async_task_table_between_migration_wbtest.mbt", "src/migration/async_task_table_collision_migration_wbtest.mbt",
         "src/migration/async_task_table_retired_name_migration_wbtest.mbt", "src/migration/async_task_table_migration_names_wbtest.mbt",
         "src/async_task_table_target_identity_test.mbt", "src/migration/async_task_table_target_identity_migration_wbtest.mbt"]

def fresh(tree):
    if os.path.exists(tree): shutil.rmtree(tree)
    os.makedirs(tree)
    subprocess.run(f"git -C {REPO} archive {REV} | tar -x -C {tree}", shell=True, check=True)

def run_tests(tree):
    p = subprocess.run(["moon", "test", "--target", "native"] + TESTS, cwd=tree, env=ENV, capture_output=True, text=True)
    out = p.stdout + p.stderr
    m = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", out)
    fails = sorted(set(re.findall(r"test (\S+\.mbt):\d+", out)))
    if m:
        return {"all": m[-1], "files": fails}
    return {"all": ("compile-or-run-error", out[-800:]), "files": []}

ORIG = {}
def prepare(tree):
    if not os.path.exists(tree):
        fresh(tree)
    for f in (ENG, DDL, MIG, CORE, MAN):
        if f not in ORIG:
            ORIG[f] = subprocess.run(["git", "-C", REPO, "show", f"{REV}:{f}"], capture_output=True, text=True, check=True).stdout
        open(os.path.join(tree, f), "w").write(ORIG[f])

def main():
    names = ["(none: unmutated)"] + list(V) if not ONLY else [n for n in V if any(n.startswith(o + " ") for o in ONLY)]
    for name in names:
        tree = os.path.join(SCR, "mut-tree")
        prepare(tree)
        ok = True
        if name in V:
            need_helpers = any("acc_admit_nopin" in r[2] or "acc_entry_nopin" in r[2] for r in V[name])
            for (f, old, new) in V[name]:
                path = os.path.join(tree, f)
                s = open(path).read()
                n = s.count(old)
                if n != 1:
                    print(f"{name}: PATCH-NOT-APPLIED ({n} matches in {f}); variant not run", flush=True)
                    ok = False
                    break
                s = s.replace(old, new)
                if need_helpers and f == ENG and "acc_admit_nopin(entry : " not in s:
                    s += NOPIN_HELPERS
                for k, (hf, body) in HELP.items():
                    if k in new and hf == f and ("fn " + k) not in s:
                        s += body
                open(path, "w").write(s)
        if not ok:
            continue
        res = run_tests(tree)
        r = res["all"]
        if r[0] == "compile-or-run-error":
            print(f"{name}: ERROR (not a catch)\n{r[1]}", flush=True)
        elif int(r[2]) > 0:
            print(f"{name}: caught, {r[2]} of {r[0]} tests fail, in {[os.path.basename(f) for f in res['files']]}", flush=True)
        else:
            print(f"{name}: NOT CAUGHT (all {r[0]} tests pass)", flush=True)

main()
