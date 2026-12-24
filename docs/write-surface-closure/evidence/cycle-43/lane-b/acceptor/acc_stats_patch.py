#!/usr/bin/env python3
# Acceptor (cycle 43 lane B) add-on to the worker's C1 tree: per-invocation window statistics
# ("ledger entries recorded since the previous output point" vs "events the computation handed back"),
# printed as W43S lines, for every output (not only non-empty Mutations).
# Closure lines: W43R (entries recorded by one write-method call, with the context's owner), W43D (entries
# dropped by wsc_settle after an output point), so that sum(W43R.k) = sum(W43S.W) + sum(W43D.n) + entries that
# never reached an output point.
# usage: python3 -I acc_stats_patch.py <c1-tree>
import sys, pathlib, re

root = pathlib.Path(sys.argv[1])

def sub(path, old, new, count=1):
    p = root / path
    s = p.read_text()
    n = s.count(old)
    if n != count:
        raise SystemExit(f"{path}: expected {count} occurrence(s), found {n}: {old[:60]!r}")
    p.write_text(s.replace(old, new))

# 1. ledger gets a window mark; window statistics function.
sub("src/runtime/wsc_r10_trial.mbt",
    "priv struct WscEventLedger {\n  entries : Array[@storage.RecordMutationEvent]\n  used : Array[Bool]\n}",
    "priv struct WscEventLedger {\n  entries : Array[@storage.RecordMutationEvent]\n  used : Array[Bool]\n  mut mark : Int\n}")
sub("src/runtime/wsc_r10_trial.mbt",
    "  { entries: [], used: [] }",
    "  { entries: [], used: [], mark: 0 }")

STATS = r'''

///|
fn wsc_ev_key(e : @storage.RecordMutationEvent) -> String {
  wsc_kind_text(e.kind) + " " + e.record_name
}

///|
/// Acceptor add-on: compares the ledger window [mark, len) (writes made through this context since the
/// previous output point) with `returned` (events handed back at this output point, empty for outputs
/// that are not event lists). Prints `W43S|<channel>|<computation>|out=<variant>|W=|R=|m=|cat=|ord=`
/// when either side is non-empty, plus `unret=` (window entries not handed back) and `extra=` (handed
/// back events not in the window), as kind+record-name lists. Then moves the mark to the end.
/// cat: 1 same multiset and same order; 2 same multiset, other order; 3f every returned event is in the
/// window but some window entries were not returned (including returned-empty); 3m some returned event is
/// not in the window.
pub fn ComputationContext::wsc_window(
  self : ComputationContext,
  channel : String,
  computation : String,
  out : String,
  returned : Array[@storage.RecordMutationEvent],
) -> Unit {
  let led = self.event_ledger
  let from = led.mark
  let to = led.entries.length()
  led.mark = to
  let w = to - from
  let r = returned.length()
  if w == 0 && r == 0 {
    return
  }
  let taken : Array[Bool] = Array::make(w, false)
  let mut matched = 0
  let mut last = -1
  let mut in_order = true
  let extra : Array[String] = []
  for ev in returned {
    let mut hit = false
    for i = 0; i < w; i = i + 1 {
      if !taken[i] && wsc_event_value_eq(led.entries[from + i], ev) {
        taken[i] = true
        hit = true
        matched += 1
        if i < last {
          in_order = false
        }
        last = i
        break
      }
    }
    if !hit {
      let k = wsc_ev_key(ev)
      if !extra.contains(k) {
        extra.push(k)
      }
    }
  }
  let unret : Array[String] = []
  for i = 0; i < w; i = i + 1 {
    if !taken[i] {
      let k = wsc_ev_key(led.entries[from + i])
      if !unret.contains(k) {
        unret.push(k)
      }
    }
  }
  let cat = if matched == r && matched == w {
    if in_order { "1" } else { "2" }
  } else if matched == r {
    "3f"
  } else {
    "3m"
  }
  println(
    "W43S|\{channel}|\{computation}|out=\{out}|W=\{w}|R=\{r}|m=\{matched}|cat=\{cat}|own=" +
    self.wsc_owner_text() +
    "|ord=" +
    (if in_order { "inc" } else { "noninc" }) +
    "|unret=" +
    unret.join(",") +
    "|extra=" +
    extra.join(","),
  )
}

///|
/// Acceptor add-on: moves the window mark to the end without printing (framework writes after an output point).
pub fn ComputationContext::wsc_settle(
  self : ComputationContext,
  label~ : String = "sched-framework",
) -> Unit {
  let n = self.event_ledger.entries.length() - self.event_ledger.mark
  if n > 0 {
    println("W43D|\{label}|own=" + self.wsc_owner_text() + "|n=\{n}")
  }
  self.event_ledger.mark = self.event_ledger.entries.length()
}

///|
fn ComputationContext::wsc_owner_text(self : ComputationContext) -> String {
  match self.active_owner {
    Some(ComputationTarget::Entity(n)) => "Entity:" + n
    Some(ComputationTarget::Relation(n)) => "Relation:" + n
    Some(ComputationTarget::Property(entity~, property~)) => "Property:" + entity + "." + property
    Some(ComputationTarget::Properties(record~, ..)) => "Properties:" + record
    Some(ComputationTarget::Global(k)) => "Global:" + k
    None => "none"
  }
}
'''
p = root / "src/runtime/wsc_r10_trial.mbt"
p.write_text(p.read_text() + STATS)

sub("src/runtime/wsc_r10_trial.mbt",
    """    self.event_ledger.used.push(false)
  }
}""",
    """    self.event_ledger.used.push(false)
  }
  if emitted.length() > from {
    println("W43R|own=" + self.wsc_owner_text() + "|k=\\{emitted.length() - from}")
  }
}""")

# 2. scheduler: wrap apply_computation_output.
sub("src/runtime/scheduler.mbt",
    "///|\nasync fn apply_computation_output(\n",
    '''///|
async fn apply_computation_output(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  host_id : String?,
  output : ComputationOutput,
  hooks : Array[&RuntimeHook],
  async_hooks : Array[&AsyncTaskLifecycleHook],
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  let (wsc_out, wsc_ret) = match output {
    ComputationOutput::Skip => ("Skip", [])
    ComputationOutput::FullRecomputeFallback(_) => ("Fallback", [])
    ComputationOutput::AsyncScheduled(_) => ("AsyncScheduled", [])
    ComputationOutput::Mutations(m) => ("Mutations", m)
    ComputationOutput::RecordPatch(_) => ("RecordPatch", [])
    ComputationOutput::Value(_) => ("Value", [])
  }
  ctx.wsc_window("sched", handle.id(), wsc_out, wsc_ret)
  apply_computation_output_wsc_inner(
    handle, ctx, host_id, output, hooks, async_hooks, emitted_out,
  )
  ctx.wsc_settle()
}

///|
async fn apply_computation_output_wsc_inner(
''')

# 3. scheduler: batch Some / None.
sub("src/runtime/scheduler.mbt",
    '''            Some(batch_emitted) => {
              handle_ctx.wsc_verify_reported_events(''',
    '''            Some(batch_emitted) => {
              handle_ctx.wsc_window("batch", handle.id(), "Some", batch_emitted)
              handle_ctx.wsc_verify_reported_events(''')
sub("src/runtime/scheduler.mbt",
    '''              continue
            }
            None => ()
          }''',
    '''              continue
            }
            None => handle_ctx.wsc_window("batch", handle.id(), "None", [])
          }''')

# 4. engine: handle_async_return path, before applying the callback's result.
sub("src/async_computations/engine.mbt",
    "      apply_return_result_in_tx(\n        comp_ctx,\n",
    '''      comp_ctx.wsc_window(
        "ov017h",
        entry.def.id,
        match apply_res {
          AsyncReturnApplyResult::NoOp => "NoOp"
          AsyncReturnApplyResult::Mutations(_) => "Mutations"
          AsyncReturnApplyResult::EntityRecords(_) => "EntityRecords"
          AsyncReturnApplyResult::RelationLinks(_) => "RelationLinks"
          AsyncReturnApplyResult::Value(_) => "Value"
        },
        match apply_res {
          AsyncReturnApplyResult::Mutations(m) => m
          _ => []
        },
      )
      apply_return_result_in_tx(
        comp_ctx,
''')
# 4b. engine: framework writes of apply_return_result_in_tx (Value / EntityRecords / RelationLinks) after the
#     window are dropped with a W43D line labelled ov017h-framework.
sub("src/async_computations/engine.mbt",
    "        apply_res,\n        emitted,\n      )\n",
    "        apply_res,\n        emitted,\n      )\n      comp_ctx.wsc_settle(label=\"ov017h-framework\")\n")

# 5. migration: every output of apply_migration_computation_output_in_tx with a context.
sub("src/migration/recompute_executor.mbt",
    "  wsc_ctx? : @runtime.ComputationContext? = None,\n) -> Unit raise MigrationError {\n  match output {\n",
    '''  wsc_ctx? : @runtime.ComputationContext? = None,
) -> Unit raise MigrationError {
  match wsc_ctx {
    Some(c) =>
      c.wsc_window(
        "migration",
        comp_id,
        match output {
          @runtime.ComputationOutput::Skip => "Skip"
          @runtime.ComputationOutput::FullRecomputeFallback(_) => "Fallback"
          @runtime.ComputationOutput::AsyncScheduled(_) => "AsyncScheduled"
          @runtime.ComputationOutput::Mutations(_) => "Mutations"
          @runtime.ComputationOutput::RecordPatch(_) => "RecordPatch"
          @runtime.ComputationOutput::Value(_) => "Value"
        },
        match output {
          @runtime.ComputationOutput::Mutations(m) => m
          _ => []
        },
      )
    None => ()
  }
  match output {
''')

# 6. hooks: after each hook's after_propagation_before_finalize.
sub("src/runtime/controller.mbt",
    '''        phase1_ctx.wsc_verify_reported_events(
          "hook", "phase1", extra, enforce=false,
        )''',
    '''        phase1_ctx.wsc_window("hook", "phase1", "hook", extra)
        phase1_ctx.wsc_verify_reported_events(
          "hook", "phase1", extra, enforce=false,
        )''')
sub("src/runtime/controller.mbt",
    '''    phase1_ctx.wsc_verify_reported_events(
      "hook", "phase1", extra, enforce=false,
    )''',
    '''    phase1_ctx.wsc_window("hook", "phase1", "hook", extra)
    phase1_ctx.wsc_verify_reported_events(
      "hook", "phase1", extra, enforce=false,
    )''')
print("patched")
