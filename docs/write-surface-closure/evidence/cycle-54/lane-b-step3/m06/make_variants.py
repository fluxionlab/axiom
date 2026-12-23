#!/usr/bin/env python3
"""Writes the two manifests of M-06 step (3).

variants.json  S1-S11: a rule the rewritten groups state, broken; each is to be caught by the unit it is for.
methods.json   D..: the body of a direct method (create_fact, update_fact, update_relation) loses one of its rules. Run on the end of
               the step and, for those nothing catches there, on its start: caught at the start only is a rule that lost its test.
usage: python3 -I make_variants.py <repo>"""
import json, re, sys
from pathlib import Path

repo, here = Path(sys.argv[1]), Path(__file__).resolve().parent
W2 = json.loads((repo / "docs/write-surface-closure/evidence/cycle-54/lane-b/m06/variants.json").read_text())["variants"]
P2 = json.loads((repo / "docs/write-surface-closure/evidence/cycle-54/lane-b-acceptor/variants/own.json").read_text())["variants"]
CTRL, BT, ER = "src/runtime/controller.mbt", "src/runtime/business_transaction.mbt", "src/storage/er_storage.mbt"
bt = (repo / BT).read_text()


def v(name, *edits):
    return {"name": name, "edits": [{"file": f, "old": o, "new": n} for f, o, n in edits]}


def renamed(name, pool, prefix):
    found = [x for x in pool if x["name"].startswith(prefix + " ")]
    assert len(found) == 1, prefix
    return {"name": name + " " + found[0]["name"], "edits": found[0]["edits"]}


def method(name, m, *pairs):
    """An edit inside one method: the whole body is the old text, so it occurs once."""
    old = re.search(r"pub async fn BusinessTransactionScope::%s\(\n.*?\n}\n" % m, bt, re.S)[0]
    new = old
    for o, n in pairs:
        assert new.count(o) == 1, (name, new.count(o))
        new = new.replace(o, n)
    return v(name, (BT, old, new))


S = [
    v("S1 the writes of a dispatch that ends well are rolled back",
      (BT, "        self.tx.release_savepoint(sp_name) catch {\n          err => raise RuntimeError::Driver(err)\n        }\n        final_ev_id",
       "        self.tx.rollback_to_savepoint(sp_name) catch {\n          err => raise RuntimeError::Driver(err)\n        }\n        final_ev_id")),
    renamed("S2", P2, "P6"),
    renamed("S3", W2, "W7"),
    method("S4 lock_records of a business transaction locks nothing", "lock_records",
           ("    lock_mode,\n", "    {\n      ignore(lock_mode)\n      @storage.RowLockMode::None\n    },\n")),
    method("S5 find_one of a business transaction locks nothing", "find_one",
           ("    for_update~,\n    lock_mode~,\n", "    for_update=for_update && false,\n    lock_mode~,\n")),
    v("S6 a dispatch in a business transaction always reads the whole old record",
      (CTRL, "  let need_audit_full_snapshot = !self.transactional_audit_callbacks.is_empty() &&\n    (is_tx_audit || force_audit_full_snapshot)\n",
       "  let need_audit_full_snapshot = defer_transactional_audit ||\n    (!self.transactional_audit_callbacks.is_empty() &&\n    (is_tx_audit || force_audit_full_snapshot))\n")),
    renamed("S7", W2, "W5"),
    v("S8 a second row with the same identity is a conflict",
      (ER, '        ") ON CONFLICT (" +\n        qident_cols.join(", ") +\n        ") DO NOTHING"\n      let exec_res',
       '        ")"\n      ignore(qident_cols)\n      let exec_res')),
    renamed("S9", W2, "W10"),
    v("S11 a Public interaction dispatched in a business transaction counts as Protected",
      (CTRL, "          interaction_visibility: interaction.visibility,\n",
       "          interaction_visibility: if defer_transactional_audit { @core.InteractionVisibility::Protected } else { interaction.visibility },\n")),
    v("S10 what an aborted business transaction wrote is committed",
      (BT, "    let res = f(bt)\n",
       "    let res = f(bt) catch {\n      err => {\n        self.driver.commit(tx) catch {\n          _ => ()\n        }\n        raise err\n      }\n    }\n")),
]
D = []
for m, k in (("create_fact", "DC"), ("update_fact", "DU"), ("update_relation", "DR")):
    guard = re.search(r"  self\.controller\.derived_guard\.check_\w+\([^)]*\)\n", re.search(r"BusinessTransactionScope::%s\(\n.*?\n}\n" % m, bt, re.S)[0])[0]
    D += [
        method(f"{k}1 {m} may write a computed column", m, (guard, "")),
        method(f"{k}2 {m} is not propagated", m, ("      now_ms,\n      events,\n", "      now_ms,\n      [],\n")),
        method(f"{k}3 {m} is not told to the phase 1 hooks nor after the commit", m, ("    self.direct_events.push(ev)\n", "")),
        method(f"{k}4 {m} is not told to the audit", m, ("    self.audit_events.push(ev)\n", "")),
        method(f"{k}5 {m} forgets its secrets", m, ("    self.direct_secret_values.push(sv)\n", "    ignore(sv)\n")),
        method(f"{k}6 {m} raises with its secrets", m,
               (f'      raise sanitize_runtime_error(\n        lift_runtime_error("{m}", err),\n        field_secrets,\n      )\n',
                f'      raise lift_runtime_error("{m}", err)\n')),
    ]
D += [
    method("DU7 update_fact always reads the whole old record", "update_fact",
           ("  let policy = if has_tx", "  let policy = if true || has_tx")),
    method("DU8 update_fact does not take the old values of an atomic write before it", "update_fact",
           ("    merge_tx_baseline_snapshots_into_events(\n      self.controller.storage,\n      self.tx_baseline_snapshots,\n      events,\n      0,\n    )\n", "")),
]
UNITS = [
    "src/filtered_views_cascade_test.mbt",
    "src/pg_full_stack_transactions_e2e_test.mbt",
    "src/runtime/external_process_coownership_guard_test.mbt",
    "src/runtime/v21_row_lock_and_lock_records_test.mbt",
    "src/runtime/v2_update_policy_pushdown_test.mbt",
    "src/v21_record_reader_and_policy_test.mbt",
    "src/v21_related_record_lock_test.mbt",
]
CALLERS = [  # the units that still call a direct method
    "src/async_computations/async_freshness_and_orphan_test.mbt",
    "src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt",
    "src/computations/agg_differential_oracle_test.mbt",
    "src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt",
    "src/computations/v21_mealy_rsm_and_atomic_init_test.mbt",
    "src/merged_and_downstream_freeze_test.mbt",
    "src/v21_batch_create_and_facade_test.mbt",
]
for name, files, vs in (("variants.json", UNITS, S), ("methods.json", UNITS + CALLERS, D)):
    for x in vs:
        for e in x["edits"]:
            n = (repo / e["file"]).read_text().count(e["old"])
            if n != 1: print(x["name"], e["file"], "occurs", n, "times")
    (here / name).write_text(json.dumps({"files": files, "variants": vs}, indent=1, ensure_ascii=False) + "\n")
    print(name, len(vs))
