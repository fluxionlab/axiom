#!/usr/bin/env python3
"""Writes own.json (for evidence/process-review-3/variants.py) and methods-own.json (for lane-b-step4/m06/run_methods.py).
usage: python3 -I make.py <repo at 8fa73fa>"""
import json, re, sys
from pathlib import Path
repo, here = Path(sys.argv[1]), Path(__file__).resolve().parent
EV = repo / "docs/write-surface-closure/evidence/cycle-54"
BT, TW = "src/runtime/business_transaction.mbt", "src/runtime/test_writer.mbt"
load = lambda p: json.loads((EV / p).read_text())
prev = {x["name"].split()[0]: x for x in load("lane-b-step3-acceptor/variants/own.json")["variants"]}
F1 = load("lane-b-step3-acceptor/variants/h3.json")["variants"][0]
D = {x["name"].split()[0]: x for x in load("lane-b-step4/m06/methods.json")["variants"]}
FO = "src/async_computations/async_freshness_and_orphan_test.mbt"
OR = "src/computations/agg_differential_oracle_test.mbt"
AH = "src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt"
ME = "src/computations/v21_mealy_rsm_and_atomic_init_test.mbt"
MF = "src/merged_and_downstream_freeze_test.mbt"
LEFT = ["src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt", "src/v21_batch_create_and_facade_test.mbt"]
tw, bt = (repo / TW).read_text(), (repo / BT).read_text()
def body(text, owner, m): return re.search(r"pub async fn %s::%s\(\n.*?\n}\n" % (owner, m), text, re.S)[0]
def edit(name, f, old, new, killers): return {"name": name, "edits": [{"file": f, "old": old, "new": new}], "killers": killers}
def tw_method(name, m, o, n, killers):
    b = body(tw, "TestWriter", m); assert b.count(o) == 1, (name, b.count(o)); return edit(name, TW, b, b.replace(o, n), killers)
own = [{**prev["T1"], "killers": [ME]}, {**prev["T2"], "killers": [ME]}, {**prev["T6"], "killers": [MF]},
  tw_method("A1 the test writer's delete_fact tells the async hooks nothing", "delete_fact", "      self.async_hooks,\n", "      [],\n", [FO]),
  tw_method("A2 the test writer's delete_relation tells the async hooks nothing", "delete_relation", "      self.async_hooks,\n", "      [],\n", [FO]),
  tw_method("C1 the test writer's create_fact loses the kind of the error", "create_fact", 'lift_runtime_error("create_fact", err)',
            'RuntimeError::ActionFailed(interaction="create_fact", message=err.to_string())', [AH]),
  edit("O1 op 14 of the sweep leaves the link out", OR, '              ("DiffSetLinkWeight", lid, new_w),\n', "", [OR]),
  edit("O2 op 14 of the sweep leaves the tag out", OR, '              ("DiffSetTagPrice", tid, new_p),\n', "", [OR]),
  edit("O3 op 14 of the sweep leaves the customer out", OR, '              ("DiffSetCustActive", cid, @driver.SqlValue::Bool(next_act)),\n', "", [OR])]
own += [{**D[k], "killers": LEFT} for k in ("DR1", "DU2", "DB8")]
own.append({**F1, "killers": [FO, OR, AH, ME, MF]})
(here / "own.json").write_text(json.dumps({"files": [], "variants": own}, indent=1, ensure_ascii=False) + "\n")
V = []
for m, k in (("create_fact", "C"), ("create_facts_batch", "B"), ("update_fact", "U"), ("delete_fact", "D"), ("create_relation", "K"), ("update_relation", "R"), ("delete_relation", "X")):
    b = body(bt, "BusinessTransactionScope", m)
    def var(code, what, o, n):
        assert b.count(o) == 1, (m, code, b.count(o)); V.append({"name": f"{k}{code} {m} {what}", "edits": [{"file": BT, "old": b, "new": b.replace(o, n)}]})
    var("h", "passes no hooks to the propagation", "self.controller.hooks,\n" + re.search(r"self\.controller\.hooks,\n(\s+)self\.controller\.async_hooks", b)[1] + "self.controller.async_hooks", "[],\n self.controller.async_hooks")
    var("a", "passes no async hooks to the propagation", "self.controller.async_hooks", "[]")
    var("f", "does not tell the propagation which records need the whole old row", "full_old_record_entities=Some(dyn_full)", "full_old_record_entities=None")
    var("k", "gives the rows its computations insert the time of the write", "insert_clock_ms=Some(self.tx_started_at_ms)", "insert_clock_ms=Some(now_ms)")
    var("n", "propagates at time 0", re.search(r"\n +now_ms,\n +events,\n(?= +self\.controller\.hooks)", b)[0], "\n 0L,\n events,\n")
    var("l", "names another operation in its error", f'lift_runtime_error("{m}", err)', 'lift_runtime_error("other", err)')
    r = {"create_facts_batch": "recs", "update_fact": "updated", "delete_fact": "deleted", "delete_relation": "deleted"}.get(m)
    if r: var("r", "returns no rows", f"\n  {r}\n}}\n", f"\n  let _ = {r}\n  []\n}}\n")
    else: var("r", "returns an empty record", "\n  rec\n}\n", "\n  let _ = rec\n  @storage.Record::new()\n}\n")
(here / "methods-own.json").write_text(json.dumps({"files": load("lane-b-step4/m06/methods.json")["files"], "variants": V}, indent=1, ensure_ascii=False) + "\n")
print(len(own), len(V))
