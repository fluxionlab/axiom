#!/usr/bin/env python3
"""Cycle 51 lane A acceptor's variants, written from the design (D-19, D-12 A1, section 6 M-04 (6)) before the worker's list was read.
usage: python3 -I mut51.py <repo> <rev> <workdir> [name prefixes separated by |]   (run nothing else on PostgreSQL meanwhile)
Each variant changes src/ in one place. Stage 1 runs the step's new test files (native); a variant none of them fails is run on
the whole native suite (stage 2). A replacement that does not match the stated number of times aborts the script."""
import re, subprocess, sys, os
from pathlib import Path
repo, rev, W = sys.argv[1], sys.argv[2], Path(sys.argv[3])
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"])
T = W / "tree"
def sh(c, **k): return subprocess.run(c, shell=True, capture_output=True, text=True, env=ENV, **k)
sh(f"rm -rf {T}; mkdir -p {W}; git clone -q --no-hardlinks {repo} {T}; git -C {T} checkout -q {rev}; cd {T} && bash scripts/ensure-deps.sh")
P, S, A, O, G, X, D = ("src/runtime/protocol.mbt", "src/runtime/scheduler.mbt", "src/runtime/write_authorization.mbt", "src/core/open_schema.mbt",
                       "src/core/schema.mbt", "src/async_computations/ddl.mbt", "src/async_computations/engine.mbt")
src = {p: (T / p).read_text() for p in (P, S, A, O, G, X, D)}
V = []
def rep(name, p, *pairs, n=1):
    t = src[p]
    for old, new in pairs:
        assert t.count(old) == n, (name, t.count(old))
        t = t.replace(old, new)
    V.append((name, p, t))
# K: the encoding of the key
rep("K1 a part is not escaped at all", O, ('  if name.is_empty() {\n    return "\\\\e"\n  }\n  name\n  .replace_all(old="\\\\", new="\\\\\\\\")\n  .replace_all(old=".", new="\\\\.")\n  .replace_all(old=",", new="\\\\,")\n', "  name\n"))
rep("K2 the escape character is not escaped", O, ('  .replace_all(old="\\\\", new="\\\\\\\\")\n', ""))
rep("K3 the dot is not escaped", O, ('  .replace_all(old=".", new="\\\\.")\n', ""))
rep("K4 the comma is not escaped", O, ('  .replace_all(old=",", new="\\\\,")\n', ""))
rep("K5 the empty name has no mark", O, ('    return "\\\\e"\n', '    return ""\n'))
rep("K6 the record of Property is not escaped", O, ('"property:" + target_key_part(record) + "."', '"property:" + record + "."'))
rep("K7 the record of Properties is not escaped", O, ('      target_key_part(record) +\n      ".["', '      record +\n      ".["'))
rep("K8 the property of Property is not escaped", O, ('"." + target_key_part(property)', '"." + property'))
rep("K9 columns not made canonical in the key", O, ("canonical_target_properties(properties).map(target_key_part)", "properties.map(target_key_part)"))
rep("K10 source_key joins the columns itself", P, ("  self.binding_target().canonical_key()\n", '  match self {\n    ComputationTarget::Properties(record~, properties~) => "properties:" + record + ".[" + @core.canonical_target_properties(properties).join(",") + "]"\n    _ => self.binding_target().canonical_key()\n  }\n'))
rep("K11 task table name from the columns as written", X, ('@core.canonical_target_properties(properties).join("_")', 'properties.join("_")'))
rep("K12 freshness key from the columns as written", X, ('@core.canonical_target_properties(properties).join(",")', 'properties.join(",")'))
# R: the rule
rep("R1 rows: a foreign key is allowed", A, ("if mapping.is_foreign_key || owned_by_other(entity, column) {\n              refuse(entity, column)", "if owned_by_other(entity, column) {\n              refuse(entity, column)"))
rep("R2 rows: a column owned by another declaration is allowed", A, ("if mapping.is_foreign_key || owned_by_other(entity, column) {\n              refuse(entity, column)", "if mapping.is_foreign_key {\n              refuse(entity, column)"))
rep("R3 a sequence column that takes manual values is refused", A, ("    schema.is_derived_field(record, column) &&\n    !schema.accepts_manual_value(record, column)\n", "    schema.is_derived_field(record, column)\n"))
rep("R4 every sequence column takes manual values", G, ("ScopedSequence(sequence) => sequence.allow_manual_value\n", "ScopedSequence(_) => true\n"))
rep("R5 one declaration with manual values is enough", G, ("      } else if !accepts_manual_value {\n        manual.remove(key)\n      }\n", "      } else if accepts_manual_value {\n        manual[key] = true\n      }\n"))
rep("R6 links: a column owned by another declaration is allowed", A, ("        if owned_by_other(relation, column) {\n", "        if false {\n"))
rep("R7 links: an unknown column is not refused", A, ("        if !relation_has(relation, column) {\n", "        if false {\n"))
rep("R8 rows: an unknown column is not refused", A, ("          None => unknown(entity, column)\n", "          None => ()\n"))
rep("R9 columns: only the first is checked", A, ("      for column in columns {\n        if !owned.contains(column) {\n", "      for column in columns.iter().take(1) {\n        if !owned.contains(column) {\n"))
rep("R10 columns: none given is allowed", A, ("      if columns.is_empty() {\n        refuse(record, \"*\")\n      }\n", ""))
rep("R11 columns: the record is not compared for Properties", A, ("properties~)) if owned_record ==\n          record => properties", "properties~)) if owned_record !=\n          \"\" => properties"))
rep("R12 columns: the record is not compared for Property", A, ("property~)) if entity ==\n          record => [property]", "property~)) if entity !=\n          \"\" => [property]"))
rep("R13 host: auto_create_host is not required", A, ("binding.auto_create_host && binding.target", "binding.target"))
rep("R14 host: any binding's key serves", A, (" && binding.target.canonical_key() == key {", " {"))
rep("R15 host: the operator's own key is ignored", A, ("if spec_join_key is Some(_) {", "if false {"))
rep("R16 host: columns beyond the declared key are allowed", A, ("          if !host_columns.contains(column) {\n", "          if false {\n"))
rep("R17 host: a declared key column may be left out", A, ("          if !given.contains(column) {\n", "          if false {\n"))
rep("R18 host: only the key columns are compared", A, ("      for given in [key_columns, columns] {\n", "      for given in [key_columns] {\n"))
rep("R19 host: only the columns given are compared", A, ("      for given in [key_columns, columns] {\n", "      for given in [columns] {\n"))
rep("R20 host: a column owned by another declaration is allowed", A, ("        if relation_owned_by_other || owned_by_other(entity, column) {\n", "        if relation_owned_by_other {\n"))
rep("R21 host: the foreign key of a derived relation is allowed", A, ("        if relation_owned_by_other || owned_by_other(entity, column) {\n", "        if owned_by_other(entity, column) {\n"))
rep("R22 host: every foreign key is refused", A, ("          for name, relation in table_map.relations {\n", "          for name, relation in (Map([]) : Map[String, @storage.RelationMapping]) {\n"))
rep("R23 fence: a computation may write it", A, ("    (ProcessFence(process~, entity~, columns~), None) => {\n", "    (ProcessFence(process~, entity~, columns~), _) => {\n"))
rep("R24 fence: the entity is not compared", A, ("declared = spec.host_entity == entity &&\n            columns", "declared = columns"))
rep("R25 fence: the columns are not compared", A, ("declared = spec.host_entity == entity &&\n            columns == [spec.attempt_fence_property]\n", "declared = spec.host_entity == entity\n"))
rep("R26 global: any computation of a dictionary entry writes every entry", A, ("Some(ComputationTarget::Global(owned))) if key == owned =>\n", "Some(ComputationTarget::Global(owned))) if key == owned || key != \"\" =>\n"))
rep("R27 rows: any entity owner writes every entity", A, ("Some(ComputationTarget::Entity(owned))) if entity ==\n      owned =>\n", "Some(ComputationTarget::Entity(owned))) if entity == owned || entity !=\n      \"\" =>\n"))
rep("R28 links: any relation owner writes every relation", A, ("    ) if relation == owned =>\n", "    ) if relation == owned || relation != \"\" =>\n"))
rep("R29 the columns of an input of a merged record are those of the table", A, ("      Some(input) if !input.writable_properties.contains(column) => None\n", ""))
rep("R30 host: any owner of a column of the entity", A, ("Some(ComputationTarget::Property(entity=owned, ..) as target),\n    ) if entity == owned => {\n", "Some(ComputationTarget::Property(entity=owned, ..) as target),\n    ) if entity == owned || entity != \"\" => {\n"))
# M: one write method at a time makes no request; copies
for m in re.finditer(r"pub async fn ComputationContext::(\w+)\(", src[P]):
    end = src[P].find("\n///|", m.start()); body = src[P][m.start():end]
    if "  self.authorize_write(" in body:
        k = body.index("  self.authorize_write("); d, i = 0, k + len("  self.authorize_write")
        while True:
            d += body[i] == "("; d -= body[i] == ")"; i += 1
            if d == 0: break
        V.append((f"M {m.group(1)} is not authorized", P, src[P][:m.start()] + body[:k] + body[i + 1:] + src[P][end:]))
        for c in re.findall(r"  let (\w+) = \1\.copy\(\)\n", body):
            V.append((f"C {m.group(1)} does not copy {c}", P, src[P][:m.start()] + body.replace(f"  let {c} = {c}.copy()\n", "") + src[P][end:]))
assert len([v for v in V if v[0].startswith("M ")]) == 14, [v[0] for v in V if v[0][0] == "M"]
rep("N1 upsert: the key columns are not part of the request", P, ("columns=key_properties + given_columns(fields),", "columns=given_columns(fields),"))
rep("N2 create link: the properties are not part of the request", P, ("RelationLinks(relation=relation_name, columns=given_columns(properties))", "RelationLinks(relation=relation_name, columns=[])"))
rep("N3 host: the fields are not part of the request", P, ("      columns=given_columns(fields),\n    ),\n  )\n  let local_events", "      columns=key_properties,\n    ),\n  )\n  let local_events"))
# S: what the scheduler writes for a returned output
rep("S1 a returned patch is not authorized", S, ("  authorize_output_write(\n    ctx,\n    computation,\n    RecordColumns(record=record_name, columns=keys),\n  )\n", ""))
rep("S2 a returned dictionary value is not authorized", S, ("          authorize_output_write(ctx, handle.id(), GlobalValue(key~))\n", ""))
rep("S3 a refusal of an output keeps the error of a method", S, ("  ctx.authorize_write(request) catch {\n    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>\n", "  ctx.authorize_write(request) catch {\n    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) if entity == \"\" =>\n"))
# T: pinning, and the owner's copy
rep("T1 the handle's own spelling of the target is pinned", P, ("    Some(declared)\n  } else {\n    state_machine_target(", "    Some(reported)\n  } else {\n    state_machine_target("))
rep("T2 the constructor keeps the caller's owner value", P, ("    active_owner: active_owner.map(fn(t) { t.owned_copy() }),\n", "    active_owner,\n"))
FILES = ["src/core/accepts_manual_value_test.mbt", "src/core/binding_target_key_test.mbt", "src/runtime/write_authorization_wbtest.mbt",
  "src/runtime/computation_target_key_test.mbt", "src/runtime/computation_declared_target_pinning_test.mbt", "src/runtime/computation_owner_scope_wbtest.mbt",
  "src/async_computations/async_target_key_identity_wbtest.mbt", "src/computation_write_authorization_test.mbt", "src/async_task_table_target_key_test.mbt",
  "src/migration/async_task_table_target_key_migration_wbtest.mbt", "src/migration/computation_output_window_migration_wbtest.mbt",
  "src/computation_callback_old_record_test.mbt"]
LAST = [""]
def run(files):
    bad, total, broken = [], 0, ""; LAST[0] = ""
    for f in files:
        r = sh(f"cd {T} && moon test --target native {f}"); o = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr); LAST[0] += o
        t = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", o)
        if not t: broken = "\n".join(l for l in o.splitlines() if "rror" in l)[:600] or o[-600:]; break
        total += int(t[-1][0])
        bad += re.findall(r'^\[[^\]]+\] test (.*?) failed', o, re.M)
        if int(t[-1][2]) and not bad: bad.append(f"{t[-1][2]} in {f}")
    return bad, total, broken
def one(name, p=None, text=None):
    sh(f"git -C {T} checkout -q -- src")
    if p: (T / p).write_text(text)
    bad, total, broken = run(FILES)
    st = "new tests"
    if not broken and not bad and p: bad, total, broken = run([""]); st = "whole native suite"
    if "too many clients" in LAST[0]: st += "; POSTGRES CONNECTIONS EXHAUSTED, result not usable"
    print(("BROKEN " if broken else "caught " if bad else "PASSES ") + f"{name}: {len(bad)} failing of {total} ({st})", flush=True)
    for b in bad[:3]: print("          " + b[:190], flush=True)
    if broken: print(broken, flush=True)
print(f"# mut51.py on {rev}: {len(V)} variants", flush=True)
only = sys.argv[4].split("|") if len(sys.argv) > 4 else [""]
if only == [""]: one("none")
for v in V:
    if any(v[0].startswith(o) for o in only): one(*v)
sh(f"git -C {T} checkout -q -- src")
