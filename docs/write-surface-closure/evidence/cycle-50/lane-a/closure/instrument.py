#!/usr/bin/env python3
"""Instruments a checkout of the step so that every event the storage layer reports for a write made through a
computation context can be followed to where it went. One-off, for (I4)'s closure; never applied to the lane's tree.

usage: python3 -I instrument.py <checkout>

Printed lines (W50 prefix, `|`-separated):
  rec|<ledger>|<kind of context>|<tx>|<owner>|<mode>|<n>   n events recorded by one write method call.
        kind: propagate (scheduler wave), setup, async_return, migration, sequence, direct (a context a test builds)
        mode: computation, or framework while apply_return_result_in_tx writes rows / links / values through the context
  hook|<tx>|<n>                  n events of a write through a phase-1 hook's context (not recorded)
  host|<tx>|<n>                  n events of an automatically created host (buffer, not recorded)
  take|<ledger>|<site>|<n>       n events taken out of the ledger at one of the take sites
  end|<commit or rollback>|<tx>  the transaction ended
"""
import re, sys
from pathlib import Path
root = Path(sys.argv[1])

def sub(path, old, new, n=1):
    p = root / path; s = p.read_text(encoding="utf-8")
    if s.count(old) != n: raise SystemExit(f"{path}: expected {n}, found {s.count(old)}: {old[:80]!r}")
    p.write_text(s.replace(old, new), encoding="utf-8")

P = "src/runtime/protocol.mbt"
sub(P, "  priv recorded_events : Array[@storage.RecordMutationEvent]?\n}",
       "  priv recorded_events : Array[@storage.RecordMutationEvent]?\n  priv wsc : WscLedger\n}")
sub(P, "    recorded_events: Some([]),\n", "    recorded_events: Some([]),\n    wsc: wsc_ledger_new(),\n", 2)
sub(P, "    recorded_events: None,\n", "    recorded_events: None,\n    wsc: { id: 0, kind: \"hook\", mode: \"\" },\n")
sub(P, "    recorded_events: self.recorded_events,\n", "    recorded_events: self.recorded_events,\n    wsc: self.wsc,\n")
sub(P, "        recorded.push(detached_event(ev))\n      }\n    None => ()\n",
       "        recorded.push(detached_event(ev))\n      } wsc_after\n    None => ()\n")
s = (root / P).read_text(encoding="utf-8")
s = s.replace("""    Some(recorded) =>
      for ev in written {
        recorded.push(detached_event(ev))
      } wsc_after
    None => ()
""", """    Some(recorded) => {
      for ev in written {
        recorded.push(detached_event(ev))
      }
      if written.length() > 0 {
        println("W50|rec|\\{self.wsc.id}|\\{self.wsc.kind}|\\{self.tx.tx_id()}|" + self.wsc_owner() + "|\\{self.wsc.mode}|\\{written.length()}")
      }
    }
    None => if written.length() > 0 { println("W50|hook|\\{self.tx.tx_id()}|\\{written.length()}") }
""")
assert "wsc_after" not in s
s += r'''

///|
priv struct WscLedger {
  id : Int
  kind : String
  mut mode : String
}

///|
let wsc_next_id : Ref[Int] = Ref::new(0)

///|
/// The kind of the next context built; the construction sites set it.
pub let wsc_next_kind : Ref[String] = Ref::new("direct")

///|
fn wsc_ledger_new() -> WscLedger {
  wsc_next_id.val += 1
  let kind = wsc_next_kind.val
  wsc_next_kind.val = "direct"
  { id: wsc_next_id.val, kind, mode: "computation" }
}

///|
pub fn ComputationContext::wsc_mode(self : ComputationContext, mode : String) -> Unit {
  self.wsc.mode = mode
}

///|
pub fn ComputationContext::wsc_take(
  self : ComputationContext,
  site : String,
) -> Array[@storage.RecordMutationEvent] {
  let taken = self.take_recorded_events(@kernel.Cap::mint())
  if taken.length() > 0 {
    println("W50|take|\{self.wsc.id}|\{site}|\{taken.length()}")
  }
  taken
}

///|
fn ComputationContext::wsc_owner(self : ComputationContext) -> String {
  match self.active_owner {
    Some(t) => t.source_key()
    None => "none"
  }
}
'''
# the buffer of automatically created hosts
old = "detached_event(ev)"
m = list(re.finditer(r"\n( *)(\w+)\.push\(detached_event\(ev\)\)", s))
hosts = [x for x in m if x.group(2) != "recorded"]
assert len(hosts) == 1, [x.group(0) for x in m]
x = hosts[0]
s = s[:x.end()] + "\n" + x.group(1) + "println(\"W50|host|\\{self.tx.tx_id()}|1\")" + s[x.end():]
(root / P).write_text(s, encoding="utf-8")

def kind(path, needle, k, n=1):
    sub(path, needle, "@@" + needle, n)
    p = root / path; s = p.read_text(encoding="utf-8")
    pre = "" if path.startswith("src/runtime/") else "@runtime."
    s = re.sub(r"\n( *)@@", lambda m: f"\n{m.group(1)}{pre}wsc_next_kind.val = \"{k}\"\n{m.group(1)}", s)
    assert "@@" not in s
    p.write_text(s, encoding="utf-8")

S = "src/runtime/scheduler.mbt"
kind(S, "let ctx = ComputationContext::new(", "setup")
kind(S, "let ctx = ComputationContext::with_full_old_record_entities(", "propagate")
kind("src/async_computations/engine.mbt", "let comp_ctx = @runtime.ComputationContext::new(", "async_return")
kind("src/migration/recompute_executor.mbt", "let comp_ctx = @runtime.ComputationContext::new(", "migration")
kind("src/migration/keyset_batch.mbt", "let comp_ctx = @runtime.ComputationContext::new(", "migration", 2)
kind("src/computations/scoped_sequence.mbt", "let ctx = @runtime.ComputationContext::new(", "sequence", 2)

T = "take_recorded_events(@kernel.Cap::mint())"
def takes(path, labels):
    p = root / path; s = p.read_text(encoding="utf-8")
    assert s.count(T) == len(labels), (path, s.count(T))
    for l in labels: s = s.replace(T, f'wsc_take("{l}")', 1)
    p.write_text(s, encoding="utf-8")
takes(S, ["output", "async_hook(output)", "resolve_hosts(DataBased)", "batch", "async_hook(plan)", "resolve_hosts(EventBased)"])
takes("src/async_computations/engine.mbt", ["async_return"])
takes("src/migration/recompute_executor.mbt", ["migration_output"])

H = "src/async_computations/handle.mbt"
p = root / H; s = p.read_text(encoding="utf-8")
body = "async fn apply_return_result_in_tx(\n"
assert s.count(body) == 1
s = s.replace(body, '''async fn apply_return_result_in_tx(
  ctx : @runtime.ComputationContext,
  target : @runtime.ComputationTarget,
  host_id : String?,
  result : AsyncReturnApplyResult,
) -> @storage.RecordMutationEvent? raise @runtime.RuntimeError {
  ctx.wsc_mode("framework")
  defer ctx.wsc_mode("computation")
  apply_return_result_in_tx_inner(ctx, target, host_id, result)
}

///|
async fn apply_return_result_in_tx_inner(
''')
p.write_text(s, encoding="utf-8")

for f, db in (("sqlite_native", "Sqlite"), ("sqlite_js", "Sqlite"), ("pg_native", "Postgres"), ("pg_js", "Postgres")):
    for op in ("commit", "rollback"):
        head = f"pub impl DatabaseDriver for {db}Driver with fn {op}(self, tx) {{\n"
        # printed on the way out: a refused call (transaction already ended) prints a second end line, which finds
        # nothing open
        sub(f"src/driver/{f}.mbt", head, head + f'  println("W50|end|{op}|\\{{tx.tx_id()}}")\n')
print("instrumented")
