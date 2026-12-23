#!/usr/bin/env python3
"""usage: python3 -I make_variants.py <repo root> > variants.json — the acceptor's own variants for M-06 step (5)"""
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
BT, CT, PC = ("src/runtime/" + f for f in ("business_transaction.mbt", "controller.mbt", "post_commit.mbt"))
SECRET = ["src/runtime/business_transaction_known_secrets_test.mbt", "src/runtime/v21_secret_pii_runtime_test.mbt"]
V = []
def v(name, file, old, new, killers=()):
    assert (root / file).read_text().count(old) == 1, (name, (root / file).read_text().count(old))
    V.append(dict(name=name, edits=[dict(file=file, old=old, new=new)], killers=list(killers)))
v("AV1 an aborted dispatch hands the body its error unredacted", BT,
  "          self.aborted = true\n          raise lifted\n",
  "          self.aborted = true\n          raise lift_runtime_error(interaction_name, err)\n", SECRET)
v("AV2 only a dispatch that ends well reports its secret values", BT,
  "  defer self.known_secret_values.append(secret_values)\n",
  "  let mut ended_well = false\n  defer {\n    if ended_well {\n      self.known_secret_values.append(secret_values)\n    }\n  }\n", SECRET)
V[-1]["edits"].append(dict(file=BT, old="    let redacted_events = self.controller.redact_mutation_events(final_events)\n",
  new="    ended_well = true\n    let redacted_events = self.controller.redact_mutation_events(final_events)\n"))
v("AV3 a failed savepoint leaves its audit events", BT,
  "      truncate_array(self.audit_events, saved_audit_events_len)\n", "      ignore(saved_audit_events_len)\n",
  ["src/runtime/v21_transactional_audit_test.mbt"])
v("AV4 the rows an admission snapshot locks are not reported", CT,
  "  collect_secret_values_from_snapshot(\n    self.schema.plan(),\n    self.storage.table_map,\n    snapshot,\n    secret_values,\n  )\n", "", SECRET)
v("AV5 a failed handler does not report what only its events hold", CT,
  "        action_fn(write_ctx, ctx) catch {\n          err => {\n            collect_secret_values_from_events(\n              self.schema.plan(),\n              self.storage.table_map,\n              events,\n              secret_values,\n            )\n",
  "        action_fn(write_ctx, ctx) catch {\n          err => {\n", SECRET)
v("AV6 a side effect handler's error is not redacted", PC,
  "              let msg = @storage.sanitize_secret_text(\n                err.to_string(),\n                secret_values,\n              )\n",
  "              let msg = err.to_string()\n", SECRET)
v("AV7 what a post_commit handler returns is redacted by names only", PC,
  "            Some(j) => Some(redact_json_secrets(j, secret_keys, secret_values))\n",
  "            Some(j) => Some(redact_json_secrets(j, secret_keys, []))\n", SECRET)
v("AV8 the values are forgotten once the transaction commits", BT,
  "      let drained_secrets = bt.known_secret_values.copy()\n", "      let drained_secrets : Array[String] = []\n", SECRET)
v("AV9 hooks are not told before a dispatch in a transaction is released", CT,
  "  self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)\n  let outcome = match participation {",
  "  let outcome = match participation {", ["src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt"])
v("AV10 the phase 1 wave is propagated without the async hooks", CT,
  "      phase1_wave,\n      self.hooks,\n      self.async_hooks,\n", "      phase1_wave,\n      self.hooks,\n      [],\n")
json.dump(dict(files=["src/runtime/business_transaction_known_secrets_test.mbt", "src/runtime/business_transaction_scope_lifecycle_test.mbt", "src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt"], variants=V), sys.stdout, indent=1)
