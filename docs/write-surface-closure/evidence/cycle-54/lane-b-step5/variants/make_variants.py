#!/usr/bin/env python3
"""Writes own.json (this step's variants) and again.json (the earlier ones inside declarations this step changed).
usage: make_variants.py <repo> <prior.json>   # prior.json: [[list, name, unique at HEAD, edits, killers, declaration], ..]"""
import json, re, subprocess, sys
from pathlib import Path
R = Path(sys.argv[1]); D = Path(__file__).parent
BT, CT, PR, SC = ("src/runtime/" + f for f in ("business_transaction.mbt", "controller.mbt", "protocol.mbt", "scheduler.mbt"))
KS = ["src/runtime/business_transaction_known_secrets_test.mbt"]
LC = ["src/runtime/business_transaction_scope_lifecycle_test.mbt"]
V = []
def body(f, head):
    """(start, end) of the declaration whose block contains `head`"""
    s = (R / f).read_text(); i = s.index(head); j = s.find("\n///|", i)
    return s, i, len(s) if j < 0 else j
def v(name, f, head, old, new, nth=0, killers=()):
    """One edit inside one declaration; the replaced text is widened to whole lines until it is unique in the file."""
    s, i, j = body(f, head)
    k = i - 1
    for _ in range(nth + 1):
        k = s.find(old, k + 1, j)
        if k < 0: sys.exit(f"{name}: not found")
    a, b = k, k + len(old)
    while s.count(s[a:b]) != 1:
        a = s.rfind("\n", 0, a - 1) + 1 if a > 0 else 0
        b = s.find("\n", b + 1) if s.find("\n", b + 1) > 0 else len(s)
    V.append(dict(name=name, edits=[dict(file=f, old=s[a:b], new=s[a:k] + new + s[k + len(old):b])], killers=list(killers)))
RUN = "] Controller::run_in_business_transaction("
SP = "] BusinessTransactionScope::with_savepoint("
DI = "fn BusinessTransactionScope::dispatch("
# K: the secret values known in the transaction
v("K1 a dispatch does not report its secret values", BT, DI, "  defer self.known_secret_values.append(secret_values)\n", "", killers=KS)
v("K2 rolling back a savepoint forgets the secret values", BT, SP, "      truncate_array(self.deferred, saved_deferred_len)\n", "      truncate_array(self.deferred, saved_deferred_len)\n      defer self.known_secret_values.clear()\n", killers=KS)
v("K3 a savepoint's error is not redacted", BT, SP, "        self.known_secret_values,\n", "        [],\n", killers=KS)
v("K4 a dispatch's error is redacted by its own values only", BT, DI, "[..self.known_secret_values, ..secret_values]", "secret_values", killers=KS)
v("K5 a dispatch's error is not redacted by its own values", BT, DI, "[..self.known_secret_values, ..secret_values]", "self.known_secret_values", killers=KS)
v("K6 the transaction's error is not redacted", BT, RUN, "          err_secrets.append(bt.known_secret_values)\n", "", killers=KS)
v("K7 the audit callbacks' errors are redacted by the events only", BT, RUN, "        bt.known_secret_values,\n", "        [],\n", killers=KS)
v("K8 stage P does not know the transaction's secret values", BT, RUN, "secret_values=known_secret_values", "secret_values=[]", killers=KS)
v("K9 the retention run's error is not redacted", BT, RUN, "sanitize_runtime_error(err, known_secret_values)", "sanitize_runtime_error(err, [])", killers=KS)
v("K10 the read-only Get keeps the secret values it read to itself", CT, "fn Controller::execute_readonly_get_dispatch(", "  let interaction_name = interaction.name\n", "  let interaction_name = interaction.name\n  let secret_values = secret_values.copy()\n", killers=KS)
v("K10b a Get's error is not redacted", CT, "fn Controller::execute_readonly_get_dispatch(", "      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)", "      raise err")
v("K10c a Get does not collect what its conditions read", CT, "fn Controller::execute_readonly_get_dispatch(", "touched_secret_values: secret_values", "touched_secret_values: []", killers=KS)
v("K11 top-level: the read-only Get gets an empty list", CT, "fn Controller::dispatch_with_post_commit_depth(", "          @driver.IsolationLevel::ReadCommitted,\n          secret_keys,\n          secret_values,\n", "          @driver.IsolationLevel::ReadCommitted,\n          secret_keys,\n          [],\n", killers=KS)
v("K12 top-level: the read-only Get gets no secret keys", CT, "fn Controller::dispatch_with_post_commit_depth(", "          @driver.IsolationLevel::ReadCommitted,\n          secret_keys,\n", "          @driver.IsolationLevel::ReadCommitted,\n          Map([]),\n", killers=KS)
v("K13 in a transaction the read-only Get gets no secret keys", BT, DI, "            self.isolation,\n            secret_keys,\n", "            self.isolation,\n            Map([]),\n", killers=KS)
for m in ("find_records", "find_one", "find_relations", "find_page"):
    v(f"K-{m} does not report secret values", BT, f"fn BusinessTransactionScope::{m}(", "self.known_secret_values", "[]", killers=KS)
v("K-lock_records does not report secret values", BT, "fn BusinessTransactionScope::lock_records(", "Some(self.known_secret_values)", "None", killers=KS)
v("K14 errors ignore the schema's secret keys (transaction)", BT, RUN, "collect_all_schema_secret_keys(self.schema)", "Map([])", killers=LC)
v("K15 errors ignore the schema's secret keys (savepoint)", BT, SP, "collect_all_schema_secret_keys(self.controller.schema)", "Map([])", killers=LC)
# T: the transaction
v("T1 an aborted transaction commits", BT, RUN, "    if bt.aborted {", "    if false {")
v("T2 the audit callbacks do not run", BT, RUN, "    if !bt.audit_entries.is_empty() &&", "    if false && !bt.audit_entries.is_empty() &&")
v("T3 the scope stays usable after a rollback", BT, RUN, "          bt.active = false\n          bt.aborted = true\n", "", killers=LC)
v("T4 the scope stays active after the commit", BT, RUN, "      bt.active = false\n      let drained", "      let drained", killers=LC)
v("T5 no stage P after the commit", BT, RUN, "      let drained = bt.deferred.copy()\n", "      let drained : Array[DeferredPostCommitItem] = []\n")
v("T6 no telemetry after the commit", BT, RUN, "      let drained_tel = bt.deferred_telemetry.copy()\n", "      let drained_tel : Array[TelemetryEvent] = []\n")
v("T7 no blob is reclaimed after the commit", BT, RUN, "      let drained_blobs = bt.pending_blobs_to_delete.copy()\n", "      let drained_blobs : Array[@storage.ExternalBlobDescriptor] = []\n")
v("T8 a failed retention run fails the transaction", BT, RUN, "        EntityRetentionHookOutcome::Failed(\n          error=sanitized,\n          message=generic.to_string(),\n        )\n", "        ignore(generic)\n        raise sanitized\n", killers=KS)
v("T9 stage P gets another operation id", BT, RUN, "      item.event_id,\n", "      options.name,\n")
# S: the savepoint
v("S-1 the writes of a failed savepoint stay", BT, SP, "      self.tx.rollback_to_savepoint(sp_name) catch {\n        _ => sp_rb_ok = false\n      }\n", "      if self.name == \"\\u{0}\" {\n        sp_rb_ok = false\n      }\n")
for n, a, l in (("stage P", "deferred", "deferred"), ("telemetry", "deferred_telemetry", "telemetry"), ("blobs", "pending_blobs_to_delete", "blobs"), ("audit entries", "audit_entries", "audit_entries")):
    v(f"S-2 a failed savepoint leaves its {n}", BT, SP, f"      truncate_array(self.{a}, saved_{l}_len)\n", f"      ignore(saved_{l}_len)\n", killers=LC if n == "telemetry" else ())
v("S-3 hooks are not told of a failed savepoint", BT, SP, "      self.controller.notify_rollback(self.tx.tx_id())\n", "", killers=LC)
v("S-4 a savepoint opens in a closed scope", BT, SP, "  self.assert_usable()\n", "", killers=LC)
# D: the dispatch
v("D2 hooks are not told of a failed dispatch", BT, DI, "          self.controller.notify_rollback(self.tx.tx_id())\n          let lifted", "          let lifted")
v("D3 hooks are not told of a failed Get", BT, DI, "            self.controller.notify_rollback(self.tx.tx_id())\n            raise lift", "            raise lift", killers=LC)
v("D4 a failed dispatch does not abort the transaction", BT, DI, "          self.aborted = true\n", "")
# H: the phase 1 hooks; P: the propagation; C: the clock of the rows a computation creates
P1 = "fn Controller::run_phase1_hooks_and_propagate_once("
v("H1 the events the phase 1 hooks return are not recorded", CT, P1, "      events.push(phase1_wave[i])\n", "      ()\n", 0)
v("H2 what the phase 1 wave writes is not recorded", CT, P1, "      events.push(phase1_wave[i])\n", "      ()\n", 1, killers=["src/now_ms_default_insert_paths_test.mbt"])
v("H3 the phase 1 wave keeps no full old records", CT, P1, "      full_old_record_entities=Some(dyn_full),\n", "")
v("H4 the phase 1 hooks' context keeps no full old records", CT, P1, "    full_old_record_entities=Some(dyn_full),\n  )\n  let phase1_wave", "    full_old_record_entities=None,\n  )\n  let phase1_wave")
PA = "fn Scheduler::propagate_with_async_hooks("
v("P1 the propagation starts at rank 0", SC, PA, "if start_rank < 0 { 0 } else { start_rank }", "{\n    ignore(start_rank)\n    0\n  }")
for f in ("create_owned_entity", "upsert_owned_entity_by_key", "create_owned_relation", "ensure_group_host_by_key"):
    v(f"C-{f} stamps new rows with time zero", PR, f"fn ComputationContext::{f}(", "    self.now_ms,\n", "    0L,\n")
v("C-with_owner_scope loses the clock", PR, "fn ComputationContext::with_owner_scope(", "now_ms: self.now_ms", "now_ms: 0L")
FILES = subprocess.run(["rg", "-l", "run_in_business_transaction", "src", "-g", "*test.mbt"], cwd=R, capture_output=True, text=True).stdout.split()
FILES = sorted(set(FILES) | {"src/now_ms_default_insert_paths_test.mbt"})
(D / "own.json").write_text(json.dumps(dict(files=FILES, variants=V), ensure_ascii=False, indent=1))
A = []
for l, n, ok, es, ks, decl in json.loads(Path(sys.argv[2]).read_text()):
    if not ok: sys.exit(f"{l} {n}: not unique")
    es = [{k: e[k] for k in ("file", "old", "new")} for e in es]
    # Two of them name fields this step removed; the same rule is broken without them
    for e in es:
        e["new"] = e["new"].replace("self.tx_started_at_ms", "0L").replace("            secret_values: [],\n", "")
    A.append(dict(name=f"{n} [{l}]", edits=es, killers=[k for k in ks or [] if (R / k).is_file()]))
(D / "again.json").write_text(json.dumps(dict(files=FILES, variants=A), ensure_ascii=False, indent=1))
print(len(V), "own,", len(A), "again,", len(FILES), "files")
