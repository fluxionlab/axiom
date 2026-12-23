#!/usr/bin/env bash
# Acceptor's probes, native, SQLite, in a copy of 3292a25a: probe.txt.
# usage (repository root): probe.sh <scratch dir>
# Part 1: a package of the same module that imports the internal kernel package, so it can mint a capability, and still cannot call or read what
# the step says is private. An application outside the module has less than this package. The two controls must compile.
# Part 2: tests of the repository that the sentences rest on.
set -uo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
T=$1/probe-m4; rm -rf "$T"; mkdir -p "$T"; git archive 3292a25a | tar -x -C "$T"; cd "$T" || exit 2
P=src/probe_other_package; mkdir -p "$P"
printf 'import {\n  "fluxionlab/axiom/driver",\n  "fluxionlab/axiom/storage",\n  "fluxionlab/axiom/internal/kernel",\n  "fluxionlab/axiom/runtime",\n  "moonbitlang/core/async",\n}\n\nsupported_targets = "native+js"\n' > "$P/moon.pkg"
ARGS='s : @runtime.Scheduler, st : @storage.ERStorage, tx : &@driver.TransactionConn, hs : Array[&@runtime.RuntimeHook]'
try() {
  printf '///|\npub async fn probe(%s) -> Unit {\n  %s\n}\n' "$ARGS" "$2" > "$P/main.mbt"
  echo "## $1"; moon check --target native "$P" > out.txt 2>&1; echo "exit $?"
  grep -oE 'Type .* has no method .*|The type .* has no field .*' out.txt
}
CAP='@kernel.Cap::mint()'
try 'control: propagate with a capability' "s.propagate($CAP, st, tx, 0L, [], hs)"
try 'control: initialize_all with a capability' "s.initialize_all($CAP, st, tx, 0L, hs)"
try 'propagate_with_async_hooks, called as a method' "s.propagate_with_async_hooks(st, tx, 0L, [], hs, [])"
try 'propagate_with_async_hooks, named only' 'let _ = @runtime.Scheduler::propagate_with_async_hooks'
try 'initialize_all_with_async_hooks, called as a method' "s.initialize_all_with_async_hooks(st, tx, 0L, hs, [])"
try 'initialize_all_with_async_hooks, named only' 'let _ = @runtime.Scheduler::initialize_all_with_async_hooks'
try 'the field source_map' 'let _ = s.source_map'
rm -rf "$P"
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|rror'; }
A=src/async_computations/engine_schema_mismatch_test.mbt
run $A 'engine schema: engines attached to two controllers*'
run $A 'engine schema: an engine registered on two controllers*'
run $A 'engine schema: an engine that was never attached*'
run $A "engine schema: a computation's timer*"
run src/write_takes_effect_whole_test.mbt 'a timer:*'
run src/computation_timer_test.mbt 'the timer engine takes a request only from the computation it is for'
run src/computation_state_scope_test.mbt 'a computation sets and cancels no timer of another, and none on a host of another'
run src/kernel_graph_changed_by_the_application_test.mbt '*'
