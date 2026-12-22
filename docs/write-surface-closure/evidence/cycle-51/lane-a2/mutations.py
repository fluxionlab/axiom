#!/usr/bin/env python3
"""Variants of the authorization of computation writes, second part of M-04 step (6a): A* one condition of the rule, B* one write method
without the rule, C* one request not copied, D* the pinned target, E* the application of an output, F* accepts_manual_value,
G* the three blocks the acceptance of cycle 50 asked for (events of migration outputs, a callback's old record).
usage: python3 -I mutations.py <repo> <commit, or "worktree" for the files as they are> <scratch dir> [variant ...]
A replacement that does not match exactly once stops the run. Native; the new tests only. EQUIVALENT names the variants that no
input can tell from the step, with the reason; every other one must be caught. Builds run side by side, each in its own tree; the
file that uses PostgreSQL runs one at a time."""
import os, queue, re, shutil, subprocess, sys, threading
REPO, REV, SCR = sys.argv[1:4]; ONLY = sys.argv[4:]
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"],
           AXIOM_PG_URL="postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")
A, P, S, C, M, T = ("src/runtime/write_authorization.mbt", "src/runtime/protocol.mbt", "src/runtime/scheduler.mbt", "src/core/schema.mbt",
                    "src/migration/recompute_executor.mbt", "src/computations/trace_and_callbacks.mbt")
WORKERS = 5; tree = SCR + "/mut51a2/0"; shutil.rmtree(SCR + "/mut51a2", ignore_errors=True); os.makedirs(tree)
source = f"cd {REPO} && git ls-files -co --exclude-standard -z | tar --null -T - -c" if REV == "worktree" else f"git -C {REPO} archive {REV}"
subprocess.run(f"{source} | tar -x -C {tree}", shell=True, check=True)
text = {p: open(f"{tree}/{p}", encoding="utf-8").read() for p in (A, P, S, C)}
WINDOW = "  emitted_out.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))\n"
V = {
 "A1  rows: a foreign key is a column like any other": [(A, "if mapping.is_foreign_key || owned_by_other(entity, column) {\n              refuse", "if owned_by_other(entity, column) {\n              refuse")],
 "A2  rows: a column another declaration owns is allowed": [(A, "if mapping.is_foreign_key || owned_by_other(entity, column) {\n              refuse", "if mapping.is_foreign_key {\n              refuse")],
 "A3  rows: an unknown column is allowed": [(A, "          None => unknown(entity, column)\n", "          None => ()\n")],
 "A4  rows: of any entity": [(A, "Some(ComputationTarget::Entity(owned))) if entity ==\n      owned =>", "Some(ComputationTarget::Entity(_))) =>")],
 "A5  links: a column another declaration owns is allowed": [(A, "        if owned_by_other(relation, column) {\n          refuse(relation, column)\n        }\n", "")],
 "A6  links: an unknown column is allowed": [(A, "        if !relation_has(relation, column) {\n          unknown(relation, column)\n        }\n", "")],
 "A7  links: of any relation": [(A, "Some(ComputationTarget::Relation(owned)),\n    ) if relation == owned =>", "Some(ComputationTarget::Relation(_)),\n    ) =>")],
 "A8  columns: any column": [(A, "        if !owned.contains(column) {\n          refuse(record, column)\n        }\n", "        ignore(owned.contains(column))\n")],
 "A9  columns: a write of no column is allowed": [(A, '      if columns.is_empty() {\n        refuse(record, "*")\n      }\n', "")],
 "A10 columns: a Property of another record": [(A, "Some(ComputationTarget::Property(entity~, property~)) if entity ==\n          record => [property]", "Some(ComputationTarget::Property(property~, ..)) => [property]")],
 "A11 columns: Properties of another record": [(A, "Some(ComputationTarget::Properties(record=owned_record, properties~)) if owned_record ==\n          record => properties", "Some(ComputationTarget::Properties(properties~, ..)) => properties")],
 "A12 host: on any entity": [(A, "Some(ComputationTarget::Property(entity=owned, ..) as target),\n    ) if entity == owned =>", "Some(ComputationTarget::Property(..) as target),\n    ) =>")],
 "A13 host: without auto_create_host": [(A, "if binding.auto_create_host && binding.target", "if binding.target")],
 "A14 host: the binding of another target": [(A, "binding.auto_create_host && binding.target.canonical_key() == key", 'binding.auto_create_host && key != ""')],
 "A15 host: the join key of Min is not read": [(A, "            Min(spec) => spec.join_key\n", "")],
 "A16 host: the join key of Max is not read": [(A, "            Max(spec) => spec.join_key\n", "")],
 "A17 host: the join key of LatestBy is not read": [(A, "            LatestBy(spec) => spec.join_key\n", "")],
 "A18 host: the join key of the binding is not read": [(A, "          } else {\n            binding.join_key\n          }", "          } else {\n            None\n          }")],
 "A19 host: no declared column": [(A, '      if host_columns.is_empty() {\n        refuse(entity, "*")\n      }\n', "")],
 "A20 host: columns the declaration does not name": [(A, "          if !host_columns.contains(column) {\n            refuse(entity, column)\n          }\n", "          ignore(column)\n")],
 "A21 host: a declared column left out": [(A, "          if !given.contains(column) {\n            refuse(entity, column)\n          }\n", "          ignore(column)\n")],
 "A22 host: only the key is compared": [(A, "for given in [key_columns, columns] {", "for given in [key_columns] {")],
 "A23 host: only the fields are compared": [(A, "for given in [key_columns, columns] {", "for given in [columns] {")],
 "A24 host: a column another declaration owns": [(A, "if relation_owned_by_other || owned_by_other(entity, column) {", "if relation_owned_by_other {")],
 "A25 host: the foreign key of a relation another declaration owns": [(A, "if relation_owned_by_other || owned_by_other(entity, column) {", "ignore(relation_owned_by_other)\n        if owned_by_other(entity, column) {")],
 "A26 host: no foreign key at all": [(A, "relation_owned_by_other = schema.find_relation(name) is None ||\n                schema.is_derived_relation(name)", 'relation_owned_by_other = name != ""')],
 "A27 host: the relation of another record with the same property": [(A, "              host_entity == entity_table(entity) &&\n", '              host_entity != "" &&\n')],
 "A28 global: any key": [(A, "Some(ComputationTarget::Global(owned))) if key == owned =>", "Some(ComputationTarget::Global(_))) if key != \"\" =>")],
 "A29 fence: on any entity": [(A, "spec.host_entity == entity &&\n            columns", 'entity != "" &&\n            columns')],
 "A30 fence: any column": [(A, "spec.host_entity == entity &&\n            columns == [spec.attempt_fence_property]", "spec.host_entity == entity &&\n            !columns.is_empty()")],
 "A31 fence: an undeclared process": [(A, "      let mut declared = false\n", "      let mut declared = true\n")],
 "A32 fence: for a computation": [(A, "    (ProcessFence(process~, entity~, columns~), None) => {", "    (ProcessFence(process~, entity~, columns~), _) => {"), (A, '    (ProcessFence(process~, ..), _) => refuse(process, "attempt_fence")\n', "")],
 "A33 rows and hosts of any other owner": [(A, '    (EntityRows(entity~, ..), _) | (GroupHost(entity~, ..), _) =>\n      refuse(entity, "*")\n', "    (EntityRows(..), _) | (GroupHost(..), _) => ()\n")],
 "A34 links of any other owner": [(A, '    (RelationLinks(relation~, ..), _) => refuse(relation, "*")\n', "    (RelationLinks(..), _) => ()\n")],
 "A35 dictionary entries of any other owner": [(A, "    (GlobalValue(key~), _) => refuse(real_dictionary_table_name, key)\n", "    (GlobalValue(..), _) => ()\n")],
 "A36 fences of any other owner": [(A, '    (ProcessFence(process~, ..), _) => refuse(process, "attempt_fence")\n', "    (ProcessFence(..), _) => ()\n")],
 "A37 a manual sequence value is refused": [(A, "    schema.is_derived_field(record, column) &&\n    !schema.accepts_manual_value(record, column)", "    schema.is_derived_field(record, column)")],
 "A38 an input of a merged entity has the columns of the others": [(A, "      Some(input) if !input.writable_properties.contains(column) => None\n", "")],
 "A39 a merged entity's table is not looked up": [(A, "      Some(input) => input.physical_base_name\n", "      Some(_) => entity\n")],
 "A40 a merged relation's columns are not looked up": [(A, "      Some(input) => input.writable_properties.contains(column)\n", "      Some(_) => false\n")],
 "D1  a factory's handle is kept with the columns it reports": [(P, "    Some(declared)\n  } else {\n    state_machine_target", "    Some(reported)\n  } else {\n    state_machine_target")],
 "D2  a state machine is kept with the columns as reported": [(P, "Some(ComputationTarget::Properties(record~, properties=columns))", "Some(ComputationTarget::Properties(record~, properties~))")],
 "D3  a state machine on another record": [(P, "  if record == declared_record &&\n    columns.all", '  if record != "" && declared_record != "" &&\n    columns.all')],
 "D4  a state machine with any column": [(P, "columns.all(fn(p) { declared_properties.contains(p) || owned.contains(p) })", 'columns.all(fn(p) { declared_properties.contains(p) || owned.contains(p) || p != "" })')],
 "D5  an offered handle is kept with the columns it reports": [(P, "    out.push(PinnedHandle::{ inner: h, pinned, pinned_id: reported_id, })", "    ignore(pinned)\n    out.push(PinnedHandle::{ inner: h, pinned: h.target().owned_copy(), pinned_id: reported_id })")],
 "D6  the owner of a new context is shared": [(P, "    now_ms,\n    insert_clock_ms: now_ms,\n    hooks,\n    full_old_record_entities: None,\n    active_owner: active_owner.map(fn(t) { t.owned_copy() }),", "    now_ms,\n    insert_clock_ms: now_ms,\n    hooks,\n    full_old_record_entities: None,\n    active_owner,")],
 "E1  the output of columns is not authorized": [(S, "  authorize_output_write(\n    ctx,\n    computation,\n    RecordColumns(record=record_name, columns=keys),\n  )\n", "  ignore(computation)\n")],
 "E2  the output of a dictionary entry is not authorized": [(S, "          authorize_output_write(ctx, handle.id(), GlobalValue(key~))\n", "")],
 "E3  a refused output is raised as a forbidden write": [(S, "  ctx.authorize_write(request) catch {\n    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>\n", '  ctx.authorize_write(request) catch {\n    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) if computation == "" =>\n')],
 "E4  a refused output does not name the computation": [(S, "        computation~,\n        message=\"output attempted", "        computation=\"\",\n        message=\"output attempted")],
 "F1  no column takes a manual value": [(C, "        if accepts_manual_value {\n          manual[key] = true\n        }\n", "        ignore(accepts_manual_value)\n")],
 "F2  every sequence takes a manual value": [(C, "ScopedSequence(sequence) => sequence.allow_manual_value", "ScopedSequence(_) => true")],
 "F3  a second owner does not count": [(C, "      } else if !accepts_manual_value {\n        manual.remove(key)\n      }", "      }")],
 "G1  migration drops the events recorded before a value": [(M, WINDOW, "  let win = comp_ctx.take_recorded_events(@kernel.Cap::mint())\n  if !(output is @runtime.ComputationOutput::Value(_)) { emitted_out.append(win) }\n")],
 "G2  migration drops the events recorded before a record patch": [(M, WINDOW, "  let win = comp_ctx.take_recorded_events(@kernel.Cap::mint())\n  if !(output is @runtime.ComputationOutput::RecordPatch(_)) { emitted_out.append(win) }\n")],
 "G3  migration puts them after the framework's own writes": [(M, WINDOW, "  defer emitted_out.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))\n")],
 "G4  a callback shares the old record of its event": [(T, "old_record=event.old_record.map(fn(r) { r.clone() })", "old_record=event.old_record")],
 "F4  a computation on the property itself does not count": [(C, "Some(spec) => add_owned(e.name, p.name, accepts_manual_value(spec))", "Some(_) => add(e.name, p.name)")],
}
# The columns of a returned patch taken again after the row was read, instead of the ones that were authorized: links, entities.
i = text[S].index("async fn apply_record_patch_in_tx("); patch = text[S][i:text[S].index("\n}\n", i)]; loop = "for k in keys {"
assert patch.count(loop) == 2
for n, (label, at) in enumerate((("a link", patch.index(loop)), ("an entity", patch.rindex(loop)))):
    V[f"E{5 + n}  output: the columns of {label} are taken again after the read"] = [
        (S, patch, patch[:at] + "for k in given_columns(patch) {" + patch[at + len(loop):])]
# One write method at a time without its call of the rule, and without its copy of the request.
for m in re.finditer(r"pub async fn ComputationContext::(\w+)\(", text[P]):
    end = text[P].find("\n}\n", m.start()); body = text[P][m.start():end]
    call = re.search(r"  self\.authorize_write\((?:[^\n]*\)\n|\n.*?\n  \)\n|\w+\([^\n]*\n.*?\n  (?:  )?\]?\)\)\n|\w+\(.*?\n    \]\),\n  \)\n)", body, re.S)
    if "self.authorize_write(" in body:
        i = body.index("  self.authorize_write("); depth = 0; j = i
        while True:
            depth += {"(": 1, ")": -1}.get(body[j], 0); j += 1
            if depth == 0 and body[j - 1] == ")": break
        V[f"B  {m.group(1)} does not ask the rule"] = [(P, body, body[:i] + body[j + 1:])]
    for line in re.findall(r"  let (\w+) = \1\.copy\(\)\n", body):
        V[f"C  {m.group(1)}: {line} is not copied"] = [(P, body, body.replace(f"  let {line} = {line}.copy()\n", ""))]
EQUIVALENT = {
 "E2": "the owner of the context and the target of the handle are the same pinned value, so the rule never refuses here",
 "C  atomic_delta_owned:": "storage collects the columns it writes from the request before its first statement (atomic_delta_in_tx, ordered_delta_cols)",
 "B  advance_external_process_fence": "the method refuses every owner and every undeclared process itself and takes the host and the column from the declaration, so its request is one the rule allows",
}
FILES = {"scenarios": "src/computation_write_authorization_test.mbt", "rule": "src/runtime/write_authorization_wbtest.mbt",
         "pinning": "src/runtime/computation_declared_target_pinning_test.mbt", "core": "src/core/accepts_manual_value_test.mbt"}
WINDOW_FILES = {"migration window": "src/migration/computation_output_window_migration_wbtest.mbt",
                "old record": "src/computation_callback_old_record_test.mbt"}
def moon(root, *a):
    p = subprocess.run(["moon", "test", "--target", "native", *a], cwd=root, env=ENV, capture_output=True, text=True); return p.stdout + p.stderr
def run(root, name, edits):
    saved = {}
    for path, old, new in edits:
        f = f"{root}/{path}"; s = open(f, encoding="utf-8").read(); saved.setdefault(f, s)
        if s.count(old) != 1: return f"{s.count(old)} matches in {path}: {old[:90]!r}", []
        open(f, "w", encoding="utf-8").write(s.replace(old, new))
    by, note = [], ""
    for label, t in (WINDOW_FILES if name.startswith("G") else FILES if edits else FILES | WINDOW_FILES).items():
        if label in ("scenarios", *WINDOW_FILES):
            moon(root, "--build-only", t)
            with POSTGRES: o = moon(root, t)
        else: o = moon(root, t)
        total = [l for l in o.splitlines() if l.startswith("Total tests")]
        if not total: note = "DOES NOT BUILD: " + " ".join(l.strip() for l in o.splitlines() if "Error" in l or "╰" in l)[:200]; break
        n = int(total[-1].rstrip(".").split("failed: ")[1])
        if n: by.append(f"{label} {n}")
    for f, s in saved.items(): open(f, "w", encoding="utf-8").write(s)
    return note, by
POSTGRES = threading.Lock(); jobs = queue.Queue(); done = {}
todo = [("none (the step itself)", [])] + [(n, e) for n, e in V.items() if not ONLY or any(n.startswith(o) for o in ONLY)]
for j in todo: jobs.put(j)
for w in range(1, WORKERS): shutil.copytree(tree, f"{SCR}/mut51a2/{w}")
def worker(w):
    while True:
        try: name, edits = jobs.get_nowait()
        except queue.Empty: return
        note, by = run(f"{SCR}/mut51a2/{w}", name, edits)
        why = next((w for k, w in EQUIVALENT.items() if name.startswith(k + " ")), None); ok = bool(by) == (bool(edits) and not why) and not note
        done[name] = ok, f"{'caught' if by else 'passes'}{'' if ok else '  <-- NOT AS EXPECTED'}  {name}: {note or ', '.join(by) or 'none'}{'  (equivalent: ' + why + ')' if why else ''}"
        print(done[name][1], file=sys.stderr, flush=True)
ts = [threading.Thread(target=worker, args=(w,)) for w in range(WORKERS)]
for t in ts: t.start()
for t in ts: t.join()
print(f"# variants on {REV}, native: failing tests of each new test file")
for name, _ in todo: print(done[name][1])
print("variants:", len(todo) - 1, "not as expected:", sum(not done[n][0] for n, _ in todo))
