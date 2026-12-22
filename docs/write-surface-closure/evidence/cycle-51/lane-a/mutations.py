#!/usr/bin/env python3
"""Variants of card 4: each undoes one place of the fix (K*), or derives the task table name or the freshness key from
the columns as written again (R*, cycle 48's variants of the same names). The new tests must catch every one.
usage: python3 -I mutations.py <repo> <commit, or "worktree" for the tracked and untracked files as they are> <scratch dir> [variant ...]
A replacement that does not match exactly once stops the run. Native; SQLite and PostgreSQL inside the tests."""
import os, shutil, subprocess, sys
REPO, REV, SCR = sys.argv[1:4]; ONLY = sys.argv[4:]
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"],
           AXIOM_PG_URL="postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")
C, P = "src/core/open_schema.mbt", "src/runtime/protocol.mbt"
D, G = "src/async_computations/ddl.mbt", "src/async_computations/engine.mbt"
BS = '  .replace_all(old="\\\\", new="\\\\\\\\")\n'
DOT = '  .replace_all(old=".", new="\\\\.")\n'
COMMA = '  .replace_all(old=",", new="\\\\,")\n'
COLS = "canonical_target_properties(properties).map(target_key_part).join(\",\")"
OWN = """  match self {
    Global(name) => "global:" + name
    Entity(name) => "entity:" + name
    Relation(name) => "relation:" + name
    Property(entity~, property~) => "property:" + entity + "." + property
    Properties(record~, properties~) =>
      "properties:" + record + ".[" + @core.canonical_target_properties(properties).join(",") + "]"
  }
}

///|
pub fn ComputationTarget::unused_binding_target(self : ComputationTarget) -> String {
  self.binding_target().canonical_key()
}
"""
RAW = """
///|
fn raw_name(target : @runtime.ComputationTarget, config : @core.AsyncConfig) -> String {
  match target {
    Properties(record~, properties~) if config.task_record_name.length() == 0 =>
      "_AsyncTask_" + record + "_" + properties.join("_")
    _ => resolve_task_table_name(target, config)
  }
}
"""
NAME = ("@core.canonical_target_properties(properties).join(\"_\")", "properties.join(\"_\")")
FRESH = ("@core.canonical_target_properties(properties).join(\",\")", "properties.join(\",\")")
V = {
 "K1  no escape at all": [(C, BS, ""), (C, DOT, ""), (C, COMMA, ""), (C, '    return "\\\\e"\n', '    return ""\n')],
 "K2  the escape character is not escaped": [(C, BS, "")],
 "K3  '.' is not escaped": [(C, DOT, "")],
 "K4  ',' is not escaped": [(C, COMMA, "")],
 "K5  the empty name is written as nothing": [(C, '    return "\\\\e"\n', '    return ""\n')],
 "K6  the escape character is escaped last": [(C, BS, ""), (C, COMMA, COMMA + BS)],
 "K7  Property: the record is not escaped": [(C, '"property:" + target_key_part(record)', '"property:" + record')],
 "K8  Property: the property is not escaped": [(C, '"." + target_key_part(property)', '"." + property')],
 "K9  Properties: the record is not escaped": [(C, '      target_key_part(record) +\n      ".["', '      record +\n      ".["')],
 "K10 Properties: the columns are not escaped": [(C, COLS, 'canonical_target_properties(properties).join(",")')],
 "K11 Properties: the columns are not canonical": [(C, COLS, 'properties.map(target_key_part).join(",")')],
 "K12 Properties: sorted, repeated columns kept": [(C, COLS, '{ let s = properties.copy(); s.sort_by(fn(a, b) { a.lexical_compare(b) }); s.map(target_key_part).join(",") }')],
 "K13 source_key joins the names itself again": [(P, "  self.binding_target().canonical_key()\n}\n", OWN)],
 "K14 an entity's key is a relation's": [(P, "    Entity(name) => @core.BindingTarget::Entity(name)", "    Entity(name) => @core.BindingTarget::Relation(name)")],
 "R1  name and freshness key from the columns as written": [(D, *NAME), (D, *FRESH)],
 "R2  only the task table name from the columns as written": [(D, *NAME)],
 "R3  only the freshness key from the columns as written": [(D, *FRESH)],
 "R7  the binding's name from the columns as written": [(G, "resolve_task_table_name(declared_target(binding.target), config)", "raw_name(declared_target(binding.target), config)"), (G, None, RAW)],
}
FILES = {"every target": "src/async_computations/async_target_key_identity_wbtest.mbt", "end to end": "src/async_task_table_target_key_test.mbt",
         "migration": "src/migration/async_task_table_target_key_migration_wbtest.mbt", "reported target": "src/runtime/computation_target_key_test.mbt",
         "key": "src/core/binding_target_key_test.mbt"}
tree = SCR + "/mut51"; shutil.rmtree(tree, ignore_errors=True); os.makedirs(tree)
source = f"cd {REPO} && git ls-files -co --exclude-standard -z | tar --null -T - -c" if REV == "worktree" else f"git -C {REPO} archive {REV}"
subprocess.run(f"{source} | tar -x -C {tree}", shell=True, check=True)
print(f"# variants on {REV}, native: failing tests of each new test file"); wrong = 0
for name, edits in [("none (the step itself)", [])] + list(V.items()):
    if ONLY and name.split()[0] not in ONLY: continue
    saved = {}
    for path, old, new in edits:
        f = f"{tree}/{path}"; s = open(f, encoding="utf-8").read(); saved.setdefault(f, s)
        if old is None: s += new
        elif s.count(old) != 1: raise SystemExit(f"{name}: {s.count(old)} matches in {path}: {old[:70]!r}")
        else: s = s.replace(old, new)
        open(f, "w", encoding="utf-8").write(s)
    by, note = [], ""
    for label, t in FILES.items():
        p = subprocess.run(["moon", "test", "--target", "native", t], cwd=tree, env=ENV, capture_output=True, text=True)
        o = p.stdout + p.stderr
        total = [l for l in o.splitlines() if l.startswith("Total tests")]
        if not total: note = " DOES NOT BUILD: " + " ".join(l.strip() for l in o.splitlines() if "Error" in l or "╰" in l)[:200]; break
        n = int(total[-1].rstrip(".").split("failed: ")[1])
        if n: by.append(f"{label} {n}")
    for f, s in saved.items(): open(f, "w", encoding="utf-8").write(s)
    ok = bool(by) == bool(edits) and not note; wrong += not ok
    print(f"{'caught' if by else 'passes'}{'' if ok else '  <-- NOT AS EXPECTED'}  {name}{note}: {', '.join(by) or 'none'}", flush=True)
print("not as expected:", wrong)
