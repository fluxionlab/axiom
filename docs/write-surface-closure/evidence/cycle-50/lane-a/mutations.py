#!/usr/bin/env python3
"""Variants of the step: each undoes one part of it; the step's tests must catch every one.
usage: python3 -I mutations.py <repo> <step commit> <scratch dir> [variant ...]
A replacement that does not match exactly once stops the run. Native; SQLite and PostgreSQL inside the tests."""
import os, re, shutil, subprocess, sys
REPO, REV, SCR = sys.argv[1:4]; ONLY = sys.argv[4:]
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"],
           AXIOM_PG_URL="postgresql://axiom:axiom@127.0.0.1:55439/axiom_default")
S, P, R = "src/runtime/scheduler.mbt", "src/runtime/protocol.mbt", "src/migration/recompute_executor.mbt"
G, C = "src/async_computations/engine.mbt", "src/computations/trace_and_callbacks.mbt"
T = "take_recorded_events(@kernel.Cap::mint())"
OUT = f"  emitted_out.append(ctx.{T})\n  match output {{"
HOOK = f"      emitted_out.append(ctx.{T})\n      for ahook"
V = {
 "W1  no window at the output point (scheduler)": [(S, OUT, "  match output {")],
 "W2  no window after on_async_scheduled of an output": [(S, HOOK, "      for ahook")],
 "W3  no window after resolving hosts (data-based)": [(S, f"        for em in handle_ctx.{T} {{\n          propagate_own_event(em)\n        }}\n        let newly", "        let newly")],
 "W4  the batch window is dropped when the batch answers false": [(S, "            propagate_own_event(em)\n          }\n          if processed {", "            if processed { propagate_own_event(em) }\n          }\n          if processed {")],
 "W5  batch notifications also when it answers false": [(S, "            if processed {\n              for ahook", "            if true {\n              for ahook")],
 "W6  no window after on_async_scheduled of a plan": [(S, f"                  emitted.append(\n                    handle_ctx.{T},\n                  )\n", "")],
 "W7  no window after resolving hosts (event-based)": [(S, f"            emitted.append(handle_ctx.{T})\n            for host_id in hosts", "            for host_id in hosts")],
 "W8  async_return's own writes are dropped": [(G, "      let global_event = apply_return_result_in_tx(", f"      let _ = comp_ctx.{T}\n      let global_event = apply_return_result_in_tx(")],
 "W9  no window in the migration": [(R, f"  emitted_out.append(comp_ctx.{T})\n", "")],
 "W10 the record is not a copy": [(P, "        recorded.push(detached_event(ev))", "        recorded.push(ev)")],
 "W11 the computation gets the kernel's event (one by one)": [(S, "        let ev = detached_event(recorded)", "        let ev = recorded")],
 "W12 the computation gets the kernel's events (batch)": [(S, "          batch_events.push(detached_event(item.0))", "          batch_events.push(item.0)")],
 "W13 the record's copy shares the relations": [(P, "    record=event.record.map(fn(r) { r.clone() }),\n    old", "    record=event.record.map(fn(r) { { fields: r.fields.copy(), relations: r.relations } }),\n    old")],
 "W15 a scoped context records on its own": [(P, "    recorded_events: self.recorded_events,", "    recorded_events: Some([]),")],
 "W16 a runtime hook's context records": [(P, "    recorded_events: None,", "    recorded_events: Some([]),")],
 "W17 taking does not empty the record": [(P, "      recorded.clear()\n      taken", "      taken")],
 "W18 a failing write reports nothing": [(P, "  let written : Array[@storage.RecordMutationEvent] = []\n  defer self.report_write(written, emitted)\n  self.storage.update_in_tx(\n    @kernel.Cap::mint(),\n    self.tx,\n    entity_name,\n    match_exp,\n    patch,\n    written,\n    old_record_policy=self.effective_old_record_policy(old_record_policy),\n  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }", "  let written : Array[@storage.RecordMutationEvent] = []\n  let recs = self.storage.update_in_tx(\n    @kernel.Cap::mint(),\n    self.tx,\n    entity_name,\n    match_exp,\n    patch,\n    written,\n    old_record_policy=self.effective_old_record_policy(old_record_policy),\n  ) catch {\n    err => raise RuntimeError::Storage(err)\n  }\n  self.report_write(written, emitted)\n  recs")],
 "W19 a write reports its events twice": [(P, "        recorded.push(detached_event(ev))", "        recorded.push(detached_event(ev))\n        recorded.push(detached_event(ev))")],
 "W20 the window comes after the scheduler's own write": [(S, OUT, "  defer emitted_out.append(ctx." + T + ")\n  match output {")],
}
# W14: each place that hands an application callback its copy of the event, on its own: (file, how many places, places
# after which nothing reads the event any more, so that no test can tell them: global or whole-entity target, last call)
SITES = [("custom", 6, []), ("real_dictionary", 3, [3]), ("state_machine", 3, [3]), ("record_state_machine", 3, []), ("transform", 4, [2, 3])]
UNSEEN = set()
def sites(tree):
    for f, count, last in SITES:
        path = f"src/computations/{f}.mbt"; s = open(f"{tree}/{path}", encoding="utf-8").read()
        found = list(re.finditer(r"event_for_callback\(event\)|event\.map\(event_for_callback\)", s))
        if len(found) != count: raise SystemExit(f"{path}: {len(found)} places, expected {count}")
        for n, m in enumerate(found, 1):
            name = f"W14 {f}.mbt:{s.count(chr(10), 0, m.start()) + 1} the callback gets the handle's event"
            if n in last: UNSEEN.add(name)
            yield name, [(path, None, s[:m.start()] + "event" + s[m.end():])]
FILES = ["src/computation_write_events_test.mbt", "src/computation_write_events_batch_test.mbt", "src/computation_batch_notification_test.mbt",
         "src/computation_input_event_handle_test.mbt", "src/computation_write_order_test.mbt", "src/computation_callback_event_copy_test.mbt",
         "src/migration/computation_write_events_migration_wbtest.mbt", "src/runtime/computation_recorded_events_wbtest.mbt"]
tree = SCR + "/mut50"; shutil.rmtree(tree, ignore_errors=True); os.makedirs(tree)
subprocess.run(f"git -C {REPO} archive {REV} | tar -x -C {tree}", shell=True, check=True)
print(f"# variants on {REV}, native, the eight new test files")
missed = 0
for name, edits in [("none (the step itself)", [])] + list(V.items()) + list(sites(tree)):
    if ONLY and name.split()[0] not in ONLY: continue
    saved = {}
    for path, old, new in edits:
        f = f"{tree}/{path}"; s = open(f, encoding="utf-8").read(); saved.setdefault(f, s)
        if old is None: open(f, "w", encoding="utf-8").write(new); continue
        if s.count(old) != 1: raise SystemExit(f"{name}: {s.count(old)} matches in {path}: {old[:70]!r}")
        open(f, "w", encoding="utf-8").write(s.replace(old, new))
    failed, note = [], ""
    for t in (FILES if not name.startswith("W14") else sorted(FILES, key=lambda f: "callback" not in f)):
        if failed and name.startswith("W14"): break
        p = subprocess.run(["moon", "test", "--target", "native", t], cwd=tree, env=ENV, capture_output=True, text=True)
        o = p.stdout + p.stderr
        if "Total tests" not in o: note = " (does not build: " + next((l for l in o.splitlines() if "rror" in l), "?")[:120] + ")"; break
        failed += [l.split('("', 1)[1].split('")', 1)[0] for l in o.splitlines() if " failed" in l and '("' in l]
    for f, s in saved.items(): open(f, "w", encoding="utf-8").write(s)
    failed = sorted(set(failed)); ok = bool(failed) == (bool(edits) and name not in UNSEEN) and not note; missed += not ok
    print(f"{'caught' if failed else 'passes'}{'' if ok else '  <-- NOT AS EXPECTED'}{' (nothing reads the event afterwards)' if name in UNSEEN else ''}  {name}{note}: {len(failed)} failing" + "".join(f"\n          {x}" for x in failed[:4]), flush=True)
print("not as expected:", missed)
