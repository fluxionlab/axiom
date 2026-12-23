#!/usr/bin/env python3
"""Writes the two manifests of M-06 step (4).

variants.json, variants-split.json  U1-U7: a rule the rewritten groups state, broken; each is to be caught by the units it is for.
methods.json   the body of each of the seven direct methods of BusinessTransactionScope loses one of its rules. "files" are all the test
               files that hold a call of one of the seven (compiler census: evidence/cycle-53/lane-b-m06/m06/units-0ce7c06 before M-06,
               population.txt here for the end of the step), so nothing outside them can catch a change of a body. Run by run_methods.py.
usage: python3 -I make_variants.py <repo>"""
import json, re, sys
from pathlib import Path

repo, here = Path(sys.argv[1]), Path(__file__).resolve().parent
EV = repo / "docs/write-surface-closure/evidence/cycle-54"
P2 = json.loads((EV / "lane-b-acceptor/variants/own.json").read_text())["variants"]
S3 = json.loads((EV / "lane-b-step3/m06/variants.json").read_text())["variants"]
CTRL, BT = "src/runtime/controller.mbt", "src/runtime/business_transaction.mbt"
bt = (repo / BT).read_text()


def v(name, *edits):
    return {"name": name, "edits": [{"file": f, "old": o, "new": n} for f, o, n in edits]}


def renamed(name, pool, prefix):
    found = [x for x in pool if x["name"].startswith(prefix + " ")]
    assert len(found) == 1, prefix
    return {"name": name + " " + found[0]["name"], "edits": found[0]["edits"]}


def body(m):
    return re.search(r"pub async fn BusinessTransactionScope::%s\(\n.*?\n}\n" % m, bt, re.S)[0]


def method(name, m, *pairs):
    """An edit inside one method: the whole body is the old text, so it occurs once."""
    old = new = body(m)
    for o, n in pairs:
        assert new.count(o) == 1, (name, new.count(o))
        new = new.replace(o, n)
    return v(name, (BT, old, new))


PHASE1 = "  // Phase 1 hook (non-reentrant): runs after propagation converges and BEFORE\n"
U = [
    renamed("U1", S3, "S10"),
    renamed("U2", P2, "P6"),
    renamed("U3", S3, "S1"),
    method("U4 find_one of a business transaction reads outside it", "find_one",
           ("self.controller.storage.find_one_in_tx(\n    self.tx,\n    entity_name,\n    match_exp,\n    query~,\n    for_update~,\n    lock_mode~,\n  )",
            "self.controller.storage.find_one(\n    self.controller.driver,\n    entity_name,\n    match_exp,\n    query~,\n  )"),
           ("  self.assert_usable()\n", "  self.assert_usable()\n  ignore(for_update)\n  ignore(lock_mode)\n")),
    v("U5 a handler may write a computed column of a relation",
      (CTRL, "  self.derived_guard.check_relation_write(relation_name, properties)\n  self.storage.update_relation_by_id_in_tx(",
       "  self.storage.update_relation_by_id_in_tx(")),
    v("U6 a dispatch in a business transaction is propagated twice",
      (CTRL, PHASE1,
       "  if defer_transactional_audit {\n    sched.propagate_with_async_hooks(\n      @kernel.Cap::mint(),\n      self.storage,\n      tx,\n      now_ms,\n"
       "      events,\n      self.hooks,\n      self.async_hooks,\n      full_old_record_entities=Some(dyn_full),\n    )\n  }\n" + PHASE1)),
    renamed("U7", P2, "P3"),
]

METHODS = [("create_fact", "DC"), ("create_facts_batch", "DB"), ("update_fact", "DU"), ("delete_fact", "DD"),
           ("create_relation", "DK"), ("update_relation", "DR"), ("delete_relation", "DX")]
D = []
for m, k in METHODS:
    b = body(m)
    guard = re.search(r" +self\.controller\.derived_guard\.check_\w+\([^)]*\)\n", b)[0]
    prop = re.search(r"( +)now_ms,\n\1events,\n(?=\1self\.controller\.hooks)", b)
    sanitize = re.search(r"raise sanitize_runtime_error\(\n\s+(lift_runtime_error\(\"%s\", err\)),\n\s+\w+,\n\s+\)" % m, b)
    D += [
        method(f"{k}0 {m} is accepted by a transaction that is aborted or closed", m, ("  self.assert_usable()\n", "")),
        method(f"{k}1 {m} asks no guard", m, (guard, "")),
        method(f"{k}2 {m} is not propagated", m, (prop[0], f"{prop[1]}now_ms,\n{prop[1]}[],\n")),
        method(f"{k}3 {m} is not told to the phase 1 hooks nor after the commit", m, ("    self.direct_events.push(ev)\n", "")),
        method(f"{k}4 {m} is not told to the audit", m, ("    self.audit_events.push(ev)\n", "")),
        method(f"{k}6 {m} raises with its secrets", m, (sanitize[0], "raise " + sanitize[1])),
        method(f"{k}7 {m} keeps no whole old record for the audit", m,
               ("force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty()", "force_full_old_record=false")),
    ]
    if "self.direct_secret_values.push(sv)" in b:
        D.append(method(f"{k}5 {m} forgets its secrets", m, ("    self.direct_secret_values.push(sv)\n", "    ignore(sv)\n")))
D += [
    method("DU8 update_fact always reads the whole old record", "update_fact", ("  let policy = if has_tx", "  let policy = if true || has_tx")),
    method("DU9 update_fact does not take the old values of an atomic write before it", "update_fact",
           ("    merge_tx_baseline_snapshots_into_events(\n      self.controller.storage,\n      self.tx_baseline_snapshots,\n      events,\n      0,\n    )\n", "")),
    method("DD9 delete_fact does not drop the old values of an atomic write before it", "delete_fact",
           ("    clear_tx_baselines_for_deleted_events(\n      self.controller.storage,\n      self.tx_baseline_snapshots,\n      events,\n      0,\n    )\n", "")),
    method("DC8 a row create_fact makes gets neither its initial state nor its defaults of the runtime", "create_fact",
           ("    let r = insert_entity_row_in_tx(\n      self.controller.storage,\n      self.tx,\n      entity_name,\n      data,\n      events,\n      self.tx_started_at_ms,\n    )\n",
            "    let r = self.controller.storage.create_in_tx(\n      @kernel.Cap::mint(),\n      self.tx,\n      entity_name,\n      data,\n      events,\n    ) catch {\n      err => raise RuntimeError::Storage(err)\n    }\n")),
    method("DB8 rows create_facts_batch makes get neither their initial state nor their defaults of the runtime", "create_facts_batch",
           ("    let created = insert_entity_rows_in_tx(\n      self.controller.storage,\n      self.tx,\n      entity_name,\n      rows,\n      events,\n      self.tx_started_at_ms,\n    )\n",
            "    let created = self.controller.storage.create_batch_in_tx(\n      @kernel.Cap::mint(),\n      self.tx,\n      entity_name,\n      rows,\n      events,\n    ) catch {\n      err => raise RuntimeError::Storage(err)\n    }\n")),
    method("DK8 a link create_relation makes gets neither its initial state nor its defaults of the runtime", "create_relation",
           ("    let r = insert_relation_link_in_tx(\n      self.controller.storage,\n      self.tx,\n      relation_name,\n      source_id,\n      target_id,\n      properties,\n      events,\n      self.tx_started_at_ms,\n    )\n",
            "    let r = self.controller.storage.create_relation_in_tx(\n      @kernel.Cap::mint(),\n      self.tx,\n      relation_name,\n      source_id,\n      target_id,\n      events,\n      properties~,\n    ) catch {\n      err => raise RuntimeError::Storage(err)\n    }\n")),
]
UNITS = [
    "src/async_computations/async_freshness_and_orphan_test.mbt",
    "src/computations/agg_differential_oracle_test.mbt",
    "src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt",
    "src/computations/v21_mealy_rsm_and_atomic_init_test.mbt",
    "src/merged_and_downstream_freeze_test.mbt",
]
# U3 and U4 abort the test process of src/computations (an unwrap on a row that is not there), which hides every result: once more, file by file. Only two of the units read through find_one.
SPLIT = [{**x, "name": x["name"][:2] + "abcde"[i] + x["name"][2:] + " (" + f.split("/")[-1] + " alone)", "killers": [f]}
         for x in U for i, f in enumerate(UNITS) if x["name"][:2] == "U3" or x["name"][:2] == "U4" and i in (0, 3)]
table = (repo / "docs/write-surface-closure/test-changes.md").read_text()
CALLERS = sorted(set(re.findall(r"(?m)^\| M6-\d+ \| `([^`]+)` \| `[^|]+ \| \d+–\d+ \| \d+–\d+ \| [1-9]\d* / ", table)))
for name, files, vs in (("variants.json", UNITS, U), ("variants-split.json", UNITS, SPLIT), ("methods.json", CALLERS, D)):
    for x in vs:
        for e in x["edits"]:
            n = (repo / e["file"]).read_text().count(e["old"])
            if n != 1: sys.exit(f"{x['name']}: occurs {n} times in {e['file']}")
    (here / name).write_text(json.dumps({"files": files, "variants": vs}, indent=1, ensure_ascii=False) + "\n")
    print(name, len(vs), "variants,", len(files), "files")
