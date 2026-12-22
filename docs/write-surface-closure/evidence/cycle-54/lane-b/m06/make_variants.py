#!/usr/bin/env python3
"""Writes variants.json for M-06 step (2): O1-O5 and A7 of step (1), and W1-W15 of this step.
usage: python3 -I make_variants.py <repo>"""
import json, sys
from pathlib import Path

repo = Path(sys.argv[1]); here = Path(__file__).resolve().parent
E = repo / "docs/write-surface-closure/evidence/cycle-53"
own = json.loads((E / "lane-b-m06-acceptor/variants/own-m06.json").read_text())["variants"]
a7 = [v for v in json.loads((E / "lane-b-m06/m06/variants.json").read_text())["variants"] if v["name"].startswith("A7")]
CTRL, BT, SCHED, ROW = ("src/runtime/" + f for f in ("controller.mbt", "business_transaction.mbt", "scheduler.mbt", "row_insert.mbt"))


def v(name, *edits):
    return {"name": name, "edits": [{"file": f, "old": o, "new": n} for f, o, n in edits]}


ACW_REL = "    target_id,\n    properties,\n    self.events,\n    self.current_ms,\n"
SKIP = "  let should_skip_propagation = skip_scheduler &&\n    events.length() == 0 &&\n"
W = [
    v("W1 rows computations insert take a clock of their own",
      (SCHED, "    auto_created_host_events=Some(auto_created_events),\n    insert_clock_ms~,\n",
       "    auto_created_host_events=Some(auto_created_events),\n    insert_clock_ms=Some(insert_clock_ms.unwrap_or(now_ms) + 1L),\n")),
    v("W2 a link a handler inserts takes another clock",
      (CTRL, ACW_REL, ACW_REL.replace("self.current_ms", "self.current_ms + 1L"))),
    v("W3 a link gets neither its initial state nor its defaults",
      (ROW, "    events,\n    properties=resolved,\n  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }\n}\n\n///|\n/// Upserts",
       "    events,\n    properties={\n      ignore(resolved)\n      properties\n    },\n  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }\n}\n\n///|\n/// Upserts")),
    v("W4 the async hooks are told nothing when there is no handle",
      (SCHED, "  for ahook in async_hooks {\n    ahook.on_mutations_propagated(tx, events)\n",
       "  for ahook in async_hooks {\n    if n == 0 {\n      continue\n    }\n    ahook.on_mutations_propagated(tx, events)\n")),
    v("W5 a handler may update a computed column",
      (CTRL, "  self.derived_guard.check_action_update(\n    entity_name,\n    match_exp,\n    patch,\n    self.interaction_visibility,\n  )\n", "")),
    v("W6 a Get in a business transaction reads outside it",
      (BT, "            ReadExecutor::Tx(self.tx),\n", "            ReadExecutor::Driver(self.controller.driver),\n")),
    v("W7 the writes of a failed dispatch stay in the business transaction",
      (BT, "          let mut sp_rollback_ok = true\n          self.tx.rollback_to_savepoint(sp_name) catch {\n            _ => sp_rollback_ok = false\n          }\n",
       "          let sp_rollback_ok = true\n")),
    v("W8 the events of the phase 1 hooks are not propagated",
      (CTRL, "  if phase1_wave.length() > 0 {\n", "  if phase1_wave.length() > 0 && self.hooks.length() == 0 {\n")),
    v("W9 a dispatch in a business transaction returns no mutation",
      (BT, "      interaction_name,\n      mutations: redacted_events,\n      data: final_data,\n",
       "      interaction_name,\n      mutations: [],\n      data: final_data,\n")),
    v("W10 a failed dispatch leaves its stage P behind",
      (BT, "        BusinessTransactionOnDispatchError::Continue =>\n          {\n",
       "        BusinessTransactionOnDispatchError::Continue => {\n          self.deferred.push({\n            interaction_name,\n            ctx,\n            event_id: \"\",\n            mutations: [],\n            data: [],\n            after_dispatch_context: Map([]),\n            outcome: None,\n            attempts: 1,\n            isolation: self.isolation,\n            secret_keys,\n            secret_values: [],\n          })\n          {\n"),
      (BT, "            after_dispatch_context: Map([]),\n            error: Some(lifted),\n          }\n",
       "            after_dispatch_context: Map([]),\n            error: Some(lifted),\n          }\n        }\n")),
    v("W11 a savepoint that ends well is rolled back",
      (BT, "    let value = f(self)\n    self.tx.release_savepoint(sp_name) catch {\n",
       "    let value = f(self)\n    self.tx.rollback_to_savepoint(sp_name) catch {\n")),
    v("W12 the scope's own create_fact reads the clock at the write",
      (BT, "      entity_name,\n      data,\n      events,\n      self.tx_started_at_ms,\n    )\n    sched.propagate_with_insert_clock(\n",
       "      entity_name,\n      data,\n      events,\n      now_ms,\n    )\n    sched.propagate_with_insert_clock(\n")),
    v("W13 the phase 1 wave at the commit of the scope's own writes reads the clock then",
      (BT, "        insert_clock_ms=Some(bt.tx_started_at_ms),\n", "")),
    v("W14 the async hooks are not told of a dispatch of its own when there is no handle",
      (CTRL, SKIP, "  let should_skip_propagation = (!defer_transactional_audit &&\n    self.registry.registered_handles().length() == 0) || skip_scheduler &&\n    events.length() == 0 &&\n")),
    v("W15 the async hooks are not told of a dispatch in a business transaction when there is no handle",
      (CTRL, SKIP, "  let should_skip_propagation = (defer_transactional_audit &&\n    self.registry.registered_handles().length() == 0) || skip_scheduler &&\n    events.length() == 0 &&\n")),
]
files = [
    "src/facade_test.mbt",
    "src/insert_time_rsm_initial_state_write_api_test.mbt",
    "src/now_ms_default_insert_paths_test.mbt",
    "src/runtime/async_hook_test.mbt",
    "src/runtime/pg_business_tx_and_post_commit_test.mbt",
    "src/runtime/v21_transactional_audit_test.mbt",
    "src/runtime/v2_properties_and_routing_test.mbt",
]
out = {"files": files, "variants": own + a7 + W}
for x in out["variants"]:
    for e in x["edits"]:
        n = (repo / e["file"]).read_text().count(e["old"])
        if n != 1:
            print(x["name"], e["file"], "occurs", n, "times")
(here / "variants.json").write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
print(len(out["variants"]), "variants")
