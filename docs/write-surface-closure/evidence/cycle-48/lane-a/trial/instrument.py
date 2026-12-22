#!/usr/bin/env python3
"""Cycle 48 lane A: one-off instrumentation for the trial run of M-04 step (5a),
fourth submission. Not part of src/.

Makes a copy of the tree of <rev> with `git archive` in <tree> and instruments
src/async_computations/engine.mbt there: before each of the engine's 20
statements on a task table (and before the task table is created in
`on_setup`), one line is printed that compares the task table name the
statement uses with
  (i)  the name derived from the asynchronous binding the schema of that
       database declares on the definition's target (every name such a binding
       gives; the declarations are those the statement was admitted against:
       the controller's, the bound controller's for a hook, every attached
       controller's for a driver-only method), and
  (ii) the task table name the `_MigrationManifest_` of that database records
       for the asynchronous computation on that target, read from the database
       through the statement's own connection, when the database has one.

Line format:
  TRIAL48 site=<function#n> target=<source_key> used=<name> binding=<r> manifest=<r>
binding:  same | MISMATCH(<names>) | no-binding | no-declarations
manifest: same | MISMATCH(<names>) | not-recorded | no-manifest | UNREADABLE | ERROR

The unified diff of the instrumentation is written to <diff-out>. An anchor
that is not found exactly as often as expected aborts.

usage (repository root): python3 -I instrument.py <rev> <tree> <diff-out>
"""
import difflib
import os
import re
import shutil
import subprocess
import sys

REV, TREE, DIFF_OUT = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3]
E = "src/async_computations/engine.mbt"

if os.path.exists(TREE):
    shutil.rmtree(TREE)
os.makedirs(TREE)
archive = subprocess.run(["git", "archive", REV], check=True, capture_output=True).stdout
subprocess.run(["tar", "-x", "-C", TREE], input=archive, check=True)

path = os.path.join(TREE, E)
original = open(path).read()
text = original


def rep(old, new, count=1):
    global text
    found = text.count(old)
    if found != count:
        sys.exit(f"anchor found {found} times, expected {count}: {old!r}")
    text = text.replace(old, new)


# --- what the schema's bindings derive, kept with the declarations ----------
rep("  task_tables : Map[String, Array[String]]\n}\n",
    "  task_tables : Map[String, Array[String]]\n  binding_names : Map[String, Array[String]]\n}\n")
rep("  let task_tables : Map[String, Array[String]] = Map([])\n",
    "  let task_tables : Map[String, Array[String]] = Map([])\n"
    "  let binding_names : Map[String, Array[String]] = Map([])\n")
rep("        let target_key = binding.target.canonical_key()\n",
    "        let target_key = binding.target.canonical_key()\n"
    "        let trial_name = resolve_task_table_name(\n"
    "          declared_target(binding.target),\n"
    "          config,\n"
    "        )\n"
    "        match binding_names.get(target_key) {\n"
    "          Some(names) => names.push(trial_name)\n"
    "          None => binding_names.set(target_key, [trial_name])\n"
    "        }\n")
rep("    async_configs,\n    task_tables,\n  }\n",
    "    async_configs,\n    task_tables,\n    binding_names,\n  }\n")

# --- the declarations reach the statement functions that get only an entry --
for fn in ["invalidate_unapplied_in_tx", "insert_pending_task_in_tx", "detach_host_tasks_on_delete_in_tx"]:
    rep(f"async fn {fn}(\n  tx : &@driver.TransactionConn,\n  entry : AsyncComputationEntry,\n",
        f"async fn {fn}(\n  tx : &@driver.TransactionConn,\n  entry : AsyncComputationEntry,\n"
        "  trial : Array[DeclaredTables],\n")
rep("      let _ = invalidate_unapplied_in_tx(tx, entry, scope)\n",
    "      let _ = invalidate_unapplied_in_tx(tx, entry, [hook.declared], scope)\n")
rep("      invalidate_unapplied_in_tx(tx, entry, scope)\n",
    "      invalidate_unapplied_in_tx(\n        tx,\n        entry,\n        [controller_tables(controller)],\n        scope,\n      )\n")
rep("      let _ = insert_pending_task_in_tx(tx, entry, host_id, args, freshness_key)\n",
    "      let _ = insert_pending_task_in_tx(\n        tx,\n        entry,\n        [hook.declared],\n        host_id,\n        args,\n        freshness_key,\n      )\n")
rep("          detach_host_tasks_on_delete_in_tx(tx, self.entries[idx], ev.record_id)\n",
    "          detach_host_tasks_on_delete_in_tx(\n            tx,\n            self.entries[idx],\n            [hook.declared],\n            ev.record_id,\n          )\n")
rep("async fn mark_task_status_in_tx(\n  tx : &@driver.TransactionConn,\n  task_table_name : String,\n",
    "async fn mark_task_status_in_tx(\n  tx : &@driver.TransactionConn,\n  task_table_name : String,\n"
    "  trial_target : @runtime.ComputationTarget,\n  trial : Array[DeclaredTables],\n")
text, n = re.subn(
    r"( *)mark_task_status_in_tx\(\n( *)tx,\n( *)entry\.task_table_name,\n",
    lambda m: (f"{m.group(1)}mark_task_status_in_tx(\n{m.group(2)}tx,\n{m.group(3)}entry.task_table_name,\n"
               f"{m.group(3)}entry.def.target,\n{m.group(3)}[controller_tables(controller)],\n"),
    text)
if n != 4:
    sys.exit(f"mark_task_status_in_tx call sites: {n}, expected 4")

# --- the task table is created -----------------------------------------------
rep("  for entry in self.entries {\n    setup_async_task_table(\n",
    "  for entry in self.entries {\n"
    "    trial48(\n      Trial48Conn::Db(driver),\n      \"on_setup#create\",\n      entry.task_table_name,\n"
    "      entry.def.target,\n      [hook.declared],\n    )\n"
    "    setup_async_task_table(\n")

# --- one line before each statement ------------------------------------------
SITE = {
    "invalidate_unapplied_in_tx": ("Tx(tx)", "entry.task_table_name", "entry.def.target", "trial"),
    "insert_pending_task_in_tx": ("Tx(tx)", "entry.task_table_name", "entry.def.target", "trial"),
    "detach_host_tasks_on_delete_in_tx": ("Tx(tx)", "entry.task_table_name", "entry.def.target", "trial"),
    "AsyncComputationEngine::list_tasks": ("Db(driver)", "entry.task_table_name", "entry.def.target", "self.bound"),
    "AsyncComputationEngine::find_task": ("Db(driver)", "entry.task_table_name", "entry.def.target", "self.bound"),
    "AsyncComputationEngine::complete_task_as_worker": ("Db(driver)", "entry.task_table_name", "entry.def.target", "self.bound"),
    "mark_task_status_in_tx": ("Tx(tx)", "task_table_name", "trial_target", "trial"),
    "AsyncComputationEngine::handle_async_return": ("Tx(tx)", "entry.task_table_name", "entry.def.target", "[controller_tables(controller)]"),
    "cleanup_single_task_table_in_tx": ("Tx(tx)", "entry.task_table_name", "entry.def.target", "[controller_tables(controller)]"),
}
lines = text.split("\n")
out = []
current = None
counts = {}
sites = 0
for line in lines:
    m = re.match(r"(?:pub )?(?:async )?fn ([A-Za-z0-9_:]+)\(", line)
    if m:
        current = m.group(1)
    elif re.match(r"(?:pub )?impl ", line):
        current = None
    if re.search(r"\.(execute|query)\(", line):
        if current not in SITE:
            sys.exit(f"statement outside the listed functions: {current}: {line}")
        if not re.match(r" *let [^=]+ = (tx|driver)\.(execute|query)\(", line):
            sys.exit(f"statement line is not a `let`: {line}")
        conn, used, target, declared = SITE[current]
        counts[current] = counts.get(current, 0) + 1
        sites += 1
        indent = re.match(r" *", line).group(0)
        label = current.replace("AsyncComputationEngine::", "") + "#" + str(counts[current])
        out.append(f"{indent}trial48(Trial48Conn::{conn}, \"{label}\", {used}, {target}, {declared})")
    out.append(line)
if sites != 20:
    sys.exit(f"statement sites: {sites}, expected 20 ({counts})")
text = "\n".join(out)

text += r'''
///|
/// TRIAL48: the connection a statement of the engine uses.
priv enum Trial48Conn {
  Tx(&@driver.TransactionConn)
  Db(&@driver.DatabaseDriver)
}

///|
async fn Trial48Conn::rows(
  self : Trial48Conn,
  sql : String,
) -> Array[@driver.SqlRow] raise @driver.DriverError {
  match self {
    Tx(tx) => tx.query(sql, [])
    Db(driver) => driver.query(sql, [])
  }
}

///|
fn Trial48Conn::dialect(self : Trial48Conn) -> @driver.Dialect {
  match self {
    Tx(tx) => tx.dialect()
    Db(driver) => driver.dialect()
  }
}

///|
/// TRIAL48: the task table names the manifest `text` records for the
/// asynchronous computations whose target has the canonical key `target_key`
/// (the target is rebuilt from the recorded kind, record and properties as the
/// migration engine's `computation_target_from_manifest` does). `None` when
/// the manifest cannot be read.
fn trial48_manifest_names(text : String, target_key : String) -> Array[String]? {
  let json = @json.parse(text) catch { _ => return None }
  let names : Array[String] = []
  let computations = match json {
    Object(top) =>
      match top.get("computations") {
        Some(Array(cs)) => cs
        _ => return None
      }
    _ => return None
  }
  for c in computations {
    match c {
      Object(o) => {
        let str = fn(key : String) -> String {
          match o.get(key) {
            Some(String(s)) => s
            _ => ""
          }
        }
        let properties : Array[String] = []
        match o.get("target_properties") {
          Some(Array(ps)) =>
            for p in ps {
              match p {
                String(s) => properties.push(s)
                _ => ()
              }
            }
          _ => ()
        }
        let record = str("target_record")
        let target = match str("target_kind") {
          "entity" => @runtime.ComputationTarget::Entity(record)
          "relation" => @runtime.ComputationTarget::Relation(record)
          "property" =>
            @runtime.ComputationTarget::Property(
              entity=record,
              property=str("target_property"),
            )
          "properties" =>
            @runtime.ComputationTarget::Properties(record~, properties~)
          _ => @runtime.ComputationTarget::Global(record)
        }
        if target.source_key() == target_key {
          match o.get("spec") {
            Some(Object(spec)) =>
              match spec.get("args") {
                Some(Object(args)) =>
                  match args.get("async_config") {
                    Some(Object(ac)) =>
                      match ac.get("task_table_name") {
                        Some(String(t)) => names.push(t)
                        _ => ()
                      }
                    _ => ()
                  }
                _ => ()
              }
            _ => ()
          }
        }
      }
      _ => ()
    }
  }
  Some(names)
}

///|
/// TRIAL48: prints the comparison for one statement on the task table `used`
/// of the definition on `target`.
async fn trial48(
  conn : Trial48Conn,
  site : String,
  used : String,
  target : @runtime.ComputationTarget,
  declared : Array[DeclaredTables],
) -> Unit noraise {
  let target_key = target.source_key()
  let mut binding = if declared.length() == 0 { "no-declarations" } else { "same" }
  for d in declared {
    match d.binding_names.get(target_key) {
      Some(names) =>
        for n in names {
          if n != used {
            binding = "MISMATCH(" + names.join("|") + ")"
          }
        }
      None => if binding == "same" { binding = "no-binding" }
    }
  }
  let exists_sql = match conn.dialect() {
    @driver.Dialect::Postgres =>
      "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_name = '_MigrationManifest_'"
    @driver.Dialect::Sqlite =>
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = '_MigrationManifest_'"
  }
  let manifest = try {
    if conn.rows(exists_sql).length() == 0 {
      "no-manifest"
    } else {
      let rows = conn.rows(
        "SELECT \"manifest_json\" FROM \"_MigrationManifest_\" WHERE \"key\" = 'current'",
      )
      if rows.length() == 0 {
        "no-manifest"
      } else {
        match rows[0].get("manifest_json") {
          Some(@driver.SqlValue::Text(text)) =>
            match trial48_manifest_names(text, target_key) {
              None => "UNREADABLE"
              Some(names) =>
                if names.length() == 0 {
                  "not-recorded"
                } else {
                  let mut r = "same"
                  for n in names {
                    if n != used {
                      r = "MISMATCH(" + names.join("|") + ")"
                    }
                  }
                  r
                }
            }
          _ => "UNREADABLE"
        }
      }
    }
  } catch {
    _ => "ERROR"
  }
  println(
    "TRIAL48 site=" + site + " target=" + target_key + " used=" + used +
    " binding=" + binding + " manifest=" + manifest,
  )
}
'''
open(path, "w").write(text)
diff = difflib.unified_diff(original.splitlines(keepends=True), text.splitlines(keepends=True), "a/" + E, "b/" + E)
open(DIFF_OUT, "w").write("".join(diff))
print(f"instrumented {E} of {REV} in {TREE}: {sites} statement sites + on_setup; diff in {DIFF_OUT}")
