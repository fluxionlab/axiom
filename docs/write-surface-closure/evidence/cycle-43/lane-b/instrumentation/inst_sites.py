import sys
root = sys.argv[1]
def patch(rel, old, new, count=1):
    p = root + "/" + rel
    s = open(p).read()
    n = s.count(old)
    assert n == count, (rel, n, old[:80])
    s = s.replace(old, new)
    open(p, "w").write(s)

# 1. scheduler: ComputationOutput::Mutations
patch("src/runtime/scheduler.mbt",
"""    ComputationOutput::Mutations(muts) => {
      for ahook in async_hooks {
        ahook.on_sync_output_produced(ctx.tx, handle.id(), target, host_id)
      }
      for m in muts {""",
"""    ComputationOutput::Mutations(muts) => {
      ctx.wsc_verify_reported_events("sched", handle.id(), muts)
      for ahook in async_hooks {
        ahook.on_sync_output_produced(ctx.tx, handle.id(), target, host_id)
      }
      for m in muts {""")
# 2. scheduler: compute_batch_incremental
patch("src/runtime/scheduler.mbt",
"""            Some(batch_emitted) => {
              for em in batch_emitted {""",
"""            Some(batch_emitted) => {
              handle_ctx.wsc_verify_reported_events(
                "batch",
                handle.id(),
                batch_emitted,
              )
              for em in batch_emitted {""")
# 3. controller: phase-1 hook outputs (observe only)
patch("src/runtime/controller.mbt",
"""        let extra = hook.after_propagation_before_finalize(
          phase1_ctx, wave_input,
        )
""",
"""        let extra = hook.after_propagation_before_finalize(
          phase1_ctx, wave_input,
        )
        phase1_ctx.wsc_verify_reported_events(
          "hook", "phase1", extra, enforce=false,
        )
""")
patch("src/runtime/controller.mbt",
"""    let extra = hook.after_propagation_before_finalize(
      phase1_ctx, snapshot_events,
    )
""",
"""    let extra = hook.after_propagation_before_finalize(
      phase1_ctx, snapshot_events,
    )
    phase1_ctx.wsc_verify_reported_events(
      "hook", "phase1", extra, enforce=false,
    )
""")
# 4. async: AsyncReturnApplyResult::Mutations on the handle_async_return path
patch("src/async_computations/handle.mbt",
"""    AsyncReturnApplyResult::Mutations(muts) =>
      for m in muts {
        emitted.push(m)
      }""",
"""    AsyncReturnApplyResult::Mutations(muts) => {
      ctx.wsc_verify_reported_events("ov017h", "async_return", muts)
      for m in muts {
        emitted.push(m)
      }
    }""")
# 5. migration recompute
patch("src/migration/recompute_executor.mbt",
"""  skip_as_null : Bool,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  match output {""",
"""  skip_as_null : Bool,
  emitted_out : Array[@storage.RecordMutationEvent],
  wsc_ctx? : @runtime.ComputationContext? = None,
) -> Unit raise MigrationError {
  match output {""")
patch("src/migration/recompute_executor.mbt",
"""    @runtime.ComputationOutput::Mutations(muts) =>
      for m in muts {
        emitted_out.push(m)
      }""",
"""    @runtime.ComputationOutput::Mutations(muts) => {
      match wsc_ctx {
        Some(c) =>
          c.wsc_verify_reported_events("migration", comp_id, muts) catch {
            err => raise MigrationError::Runtime(err)
          }
        None =>
          if muts.length() > 0 {
            println("W43|migration-unchecked|\\{comp_id}|n=\\{muts.length()}")
          }
      }
      for m in muts {
        emitted_out.push(m)
      }
    }""")
print("ok")
