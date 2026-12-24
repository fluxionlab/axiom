#!/usr/bin/env python3
"""Cycle 50 lane A acceptor's variants on the step, derived from the design's (I1)-(I5), not from the worker's list.
usage: python3 -I mut50.py <repo> <rev> <workdir> [name prefixes separated by |]   (run nothing else on PostgreSQL meanwhile)
Each variant changes src/ in one place. Stage 1 runs the eight new test files (native); a variant none of them fails
is run on the whole native suite (stage 2)."""
import re, subprocess, sys, os
from pathlib import Path
repo, rev, W = sys.argv[1], sys.argv[2], Path(sys.argv[3])
ENV = dict(os.environ, PATH=os.path.expanduser("~/.moon/bin") + ":/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + os.environ["PATH"])
T = W / "tree"
def sh(c, **k): return subprocess.run(c, shell=True, capture_output=True, text=True, env=ENV, **k)
sh(f"rm -rf {T}; mkdir -p {W}; git clone -q --no-hardlinks {repo} {T}; git -C {T} checkout -q {rev}; cd {T} && bash scripts/ensure-deps.sh")
P, S, E, H, M, C = ("src/runtime/protocol.mbt", "src/runtime/scheduler.mbt", "src/async_computations/engine.mbt", "src/async_computations/handle.mbt",
              "src/migration/recompute_executor.mbt", "src/computations/trace_and_callbacks.mbt")
src = {p: (T / p).read_text() for p in (P, S, E, H, M, C)}
V = []
def rep(name, p, old, new, n=1):
    assert src[p].count(old) == n, (name, src[p].count(old))
    V.append((name, p, src[p].replace(old, new)))
# (I1) one write method at a time hands its events to the caller but does not record them
D = "  defer self.report_write(written, emitted)\n"
for m in re.finditer(r"pub async fn ComputationContext::(\w+)\(", src[P]):
    end = src[P].find("\n///|", m.start()); body = src[P][m.start():end]
    if D in body:
        assert body.count(D) == 1
        V.append((f"A {m.group(1)} does not record", P, src[P][:m.start()] + body.replace(D, "  defer written.each(fn(e) { emitted.push(e) })\n") + src[P][end:]))
assert len(V) == 12, len(V)
# (I5) the window is dropped for one output variant only
take = "  emitted_out.append(ctx.take_recorded_events(@kernel.Cap::mint()))\n  match output {"
for v in ("Skip", "Value(_)", "RecordPatch(_)", "AsyncScheduled(_)", "FullRecomputeFallback(_)", "Mutations"):
    rep(f"B scheduler drops the window of {v}", S, take, f"  let win = ctx.take_recorded_events(@kernel.Cap::mint())\n  if !(output is ComputationOutput::{v}) {{ emitted_out.append(win) }}\n  match output {{")
mt = "  emitted_out.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))\n"
for v in ("Skip", "Value(_)", "RecordPatch(_)", "Mutations"):
    rep(f"B migration drops the window of {v}", M, mt, f"  let win = comp_ctx.take_recorded_events(@kernel.Cap::mint())\n  if !(output is @runtime.ComputationOutput::{v}) {{ emitted_out.append(win) }}\n")
# (I4)/(I1) order and double counting
rep("C migration: window after the framework's writes", M, mt, "  defer emitted_out.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))\n")
rep("C async_return: global event before the window", E, "        emitted.push(ev)\n      }\n      controller.propagate", "        emitted.insert(0, ev)\n      }\n      controller.propagate")
rep("C async_return: the global event is lost", E, "        emitted.push(ev)\n      }\n      controller.propagate", "        ignore(ev)\n      }\n      controller.propagate")
rep("C a processed batch notifies nobody", S, "            if processed {\n              for ahook", "            if false {\n              for ahook")
rep("C own events lose the relation keys", S, "          extra_source_keys=extra_keys,\n", "          extra_source_keys=[],\n")
rep("C resolver window after the automatically created hosts", S, """        for em in handle_ctx.take_recorded_events(@kernel.Cap::mint()) {
          propagate_own_event(em)
        }
        let newly""", "        let newly")
# (I3) partial sharing
for part, a, b in (("record", "record=event.record.map(fn(r) { r.clone() })", "record=event.record"),
                   ("old_record", "old_record=event.old_record.map(fn(r) { r.clone() })", "old_record=event.old_record"),
                   ("changed_keys", "changed_keys=event.changed_keys.copy()", "changed_keys=event.changed_keys")):
    for lab, p in (("detached_event", P), ("event_for_callback", C)):
        pre = "    " if part != "record" else "    "
        rep(f"D {lab} shares {part}", p, pre + a, pre + b)
rep("D auto-created host event not copied", P, "          buf.push(detached_event(ev))", "          buf.push(ev)")
FILES = [f"src/{f}" for f in ("computation_write_events_test.mbt", "computation_write_events_batch_test.mbt", "computation_batch_notification_test.mbt",
  "computation_input_event_handle_test.mbt", "computation_write_order_test.mbt", "computation_callback_event_copy_test.mbt",
  "migration/computation_write_events_migration_wbtest.mbt", "runtime/computation_recorded_events_wbtest.mbt")]
LAST = [""]
def run(files):
    bad, total, broken = [], 0, ""; LAST[0] = ""
    for f in files:
        r = sh(f"cd {T} && moon test --target native {f}"); o = r.stdout + r.stderr; LAST[0] += o
        t = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", o)
        if not t: broken = re.sub(r"\x1b\[[0-9;]*m", "", o)[-600:]; break
        total += int(t[-1][0])
        bad += re.findall(r'^\[[^\]]+\] test (.*?) failed', re.sub(r"\x1b\[[0-9;]*m", "", o), re.M)
        if int(t[-1][2]) and not bad: bad.append(f"{t[-1][2]} in {f}")
    return bad, total, broken
def one(name, p=None, text=None):
    sh(f"git -C {T} checkout -q -- src")
    if p: (T / p).write_text(text)
    bad, total, broken = run(FILES)
    st = "new tests"
    if not broken and not bad and p: bad, total, broken = run([""]); st = "whole native suite"
    if "too many clients" in LAST[0]: st += "; POSTGRES CONNECTIONS EXHAUSTED, result not usable"
    print(("BROKEN " if broken else "caught " if bad else "PASSES ") + f"{name}: {len(bad)} failing of {total} ({st})", flush=True)
    for b in bad[:3]: print("          " + b[:170], flush=True)
    if broken: print(broken, flush=True)
print(f"# mut50.py on {rev}", flush=True)
one("none")
only = sys.argv[4].split("|") if len(sys.argv) > 4 else [""]
for v in V:
    if any(v[0].startswith(o) for o in only): one(*v)
