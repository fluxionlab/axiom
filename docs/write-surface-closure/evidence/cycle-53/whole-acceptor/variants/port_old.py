#!/usr/bin/env python3
"""Puts the variant sets of earlier steps on the code of 0ce7c06.

usage: python3 -I port_old.py <evidence dir> <out dir>

Writes old.json (to be run with the whole suite behind it) and old-registered.json (the variants already registered as not caught,
N-104 (6): run with the listed files only). An edit whose text moved is written again with the same meaning; what no longer has a
place in the code is dropped and named on stdout."""
import json, sys
from pathlib import Path
E, O = Path(sys.argv[1]), Path(sys.argv[2])
SETS = {
    "m48": E / "cycle-52/lane-a-acceptor/mutations/m48.json",
    "m51": E / "cycle-52/lane-a-acceptor/mutations/m51.json",
    "m50": E / "process-review-3/m50-killers.json",
}
P, S, G = "src/runtime/protocol.mbt", "src/runtime/scheduler.mbt", "src/async_computations/engine.mbt"
WA = "src/runtime/write_authorization.mbt"
WRITTEN = "  let written : Array[@storage.RecordMutationEvent] = []\n"
def auth(body): return {"file": P, "old": body, "new": ""}
MOVED = {   # first edit of the variant, written again
    "m48 R7 engine: binding's name from the columns as written (DeclaredTables)": {"file": G,
        "old": "          resolve_task_table_name(\n            @runtime.ComputationTarget::of_binding_target(binding.target),\n            config,\n          ),",
        "new": "          acc_raw_name(\n            @runtime.ComputationTarget::of_binding_target(binding.target),\n            config,\n          ),"},
    "M set_owned_global_value is not authorized": {"file": P,
        "old": "  self.authorize_write(GlobalValue(key~))\n  let change = self.storage.change_global_value_in_tx(",
        "new": "  let change = self.storage.change_global_value_in_tx("},
    "M update_owned_entity is not authorized": {"file": P,
        "old": "  self.authorize_write(\n    EntityRows(entity=entity_name, columns=given_columns(patch)),\n  )\n  let settled = self.take_settled_values(entity_name, patch)\n",
        "new": "  let settled = self.take_settled_values(entity_name, patch)\n"},
    "M upsert_owned_entity_by_key is not authorized": {"file": P,
        "old": "  self.authorize_write(\n    EntityRows(\n      entity=entity_name,\n      columns=key_properties + given_columns(fields),\n    ),\n  )\n  // A sequence column",
        "new": "  // A sequence column"},
    "M update_owned_relation_by_id is not authorized": {"file": P,
        "old": "  self.authorize_write(\n    RelationLinks(relation=relation_name, columns=given_columns(patch)),\n  )\n  let settled = self.take_settled_values(relation_name, patch)\n",
        "new": "  let settled = self.take_settled_values(relation_name, patch)\n"},
    "S2 a returned dictionary value is not authorized": {"file": S,
        "old": "          authorize_output_write(ctx, handle.id(), GlobalValue(key~))\n          let change = ctx.storage", "new": "          let change = ctx.storage"},
    "S3 a refusal of an output keeps the error of a method": {"file": WA,
        "old": "    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>\n", "new": "    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) if entity == \"\" =>\n"},
    "A update_owned_entity does not record": {"file": P,
        "old": WRITTEN + "  defer self.report_write(written, emitted)\n  let rows = self.storage.update_in_tx(",
        "new": WRITTEN + "  defer written.each(fn(e) { emitted.push(e) })\n  let rows = self.storage.update_in_tx("},
    "A upsert_owned_entity_by_key does not record": {"file": P,
        "old": WRITTEN + "  defer self.report_write(written, emitted)\n  let outcome = upsert_entity_row_by_key_in_tx(",
        "new": WRITTEN + "  defer written.each(fn(e) { emitted.push(e) })\n  let outcome = upsert_entity_row_by_key_in_tx("},
    # The engine writes the value through the method now; losing its event there is the same loss.
    "C async_return: the global event is lost": {"file": P,
        "old": "  if change is Some(event) {\n    self.report_write([event], [])\n  }", "new": "  ignore(change)"},
}
DROPPED = {
    "R20 host: a column owned by another declaration is allowed": "the check moved to Schema::compile (lane-a c10)",
    "R21 host: the foreign key of a derived relation is allowed": "the check moved to Schema::compile (lane-a c12)",
    "R22 host: every foreign key is refused": "the check moved to Schema::compile (lane-a c16)",
    "C async_return: global event before the window": "void, N-107: the value is written in the window",
}
REGISTERED = {
    "A advance_external_process_fence does not record", "B scheduler drops the window of FullRecomputeFallback(_)",
    "C own events lose the relation keys", "D auto-created host event not copied",
    "C atomic_delta_owned does not copy deltas", "M advance_external_process_fence is not authorized",
    "S2 a returned dictionary value is not authorized",
}
root = E.parents[2]
run, reg = [], []
for tag, f in SETS.items():
    m = json.loads(f.read_text())
    for v in m["variants"]:
        name = v["name"]
        if name in DROPPED: print("dropped", tag, name, "--", DROPPED[name]); continue
        edits = v.get("edits") or [{k: v[k] for k in ("file", "old", "new")}]
        if name in MOVED: edits = [MOVED[name]] + edits[1:]
        for e in edits:
            n = (root / e["file"]).read_text().count(e["old"])
            if n != 1: sys.exit(f"{name}: {n} places in {e['file']}")
        out = {"name": name if name.startswith(tag) else f"{tag} {name}", "edits": edits, "killers": v.get("killers") or m["files"]}
        (reg if name in REGISTERED else run).append(out)
O.mkdir(parents=True, exist_ok=True)
(O / "old.json").write_text(json.dumps({"files": [], "variants": run}, indent=1))
(O / "old-registered.json").write_text(json.dumps({"files": [], "variants": reg}, indent=1))
print(len(run), "to run,", len(reg), "registered")
