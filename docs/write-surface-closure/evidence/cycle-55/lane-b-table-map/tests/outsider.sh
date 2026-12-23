#!/bin/bash
# Contract 1 A (3): an outsider module in a scratch workspace beside the axiom tree of a commit. What an application
# wrote to reach the mapping, the graph and the hooks of the kernel does not compile; what it writes instead does.
# usage (repository root): bash outsider.sh <rev> <scratch dir> [native|js]
R=$1; T=${3:-native}; W=$2/ws-$R-$T
rm -rf "$W"; mkdir -p "$W/outsider/src/attack" "$W/axiom"
git archive "$R" | tar -x -C "$W/axiom"
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > "$W/moon.work"
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > "$W/outsider/moon.mod"
echo "# rev $(git rev-parse --short "$R"), target $T"
run() {
  printf 'import {\n  "fluxionlab/axiom/storage",\n  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/core",\n  "fluxionlab/axiom/async_computations",\n%s}\n\nsupported_targets = "native+js"\n' "$3" > "$W/outsider/src/attack/moon.pkg"
  printf '///|\n%s\n' "$2" > "$W/outsider/src/attack/main.mbt"
  out=$(moon -C "$W/outsider" check --target "$T" 2>&1); code=$?
  echo "=== $1: moon check exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Error: |main.mbt:[0-9]+|╰──|internal' | grep -v 'Warning' | sed -E 's/^ *[│╭─\[]* *//; s#.*/outsider/src/attack/##' | head -4 | sed 's/^/    | /'
}
K='  "fluxionlab/axiom/internal/kernel",
'
run "map 1, by the context of a computation" 'pub fn go(ctx : @runtime.ComputationContext) -> Unit {
  ctx.table_map().views.clear()
}'
run "map 2, by the storage a hook is given" 'pub fn go(storage : @storage.ERStorage) -> Unit {
  storage.table_map.views.clear()
}'
run "map 3, by the accessor of the storage" 'pub fn go(storage : @storage.ERStorage) -> Unit {
  storage.table_map().views.clear()
}'
run "map 4, by a pattern on the storage" 'pub fn go(storage : @storage.ERStorage) -> Unit {
  let { table_map, .. } = storage
  table_map.views.clear()
}'
run "map 5, by the hook of a cleanup" 'pub fn go(ctx : @async_computations.AsyncCleanupHookContext) -> Unit {
  ctx.storage.table_map.views.clear()
}'
run "map 6, with a capability of its own" 'pub fn go(ctx : @runtime.ComputationContext) -> Unit {
  ctx.table_map(@kernel.Cap::mint()).views.clear()
}' "$K"
run "graph 1, by the scheduler" 'pub fn go(sched : @runtime.Scheduler) -> Unit {
  sched.source_map.topo_order.clear()
}'
run "hook 1, registered as one of the kernel" 'pub fn go(ctrl : @runtime.Controller, hook : &@runtime.RuntimeHook) -> Unit {
  ctrl.register_engine_hook(hook)
}'
run "hook 2, the same with a capability of its own" 'pub fn go(ctrl : @runtime.Controller, hook : &@runtime.RuntimeHook) -> Unit {
  ctrl.register_engine_hook(@kernel.Cap::mint(), hook)
}' "$K"
run "instead: a mapping of its own, a graph of its own, a hook of its own" 'pub fn go(ctx : @runtime.ComputationContext, storage : @storage.ERStorage) -> Unit {
  @storage.EntityToTableMap::from_schema(ctx.schema()).views.clear()
  @storage.EntityToTableMap::from_schema(storage.schema).views.clear()
}

///|
pub fn hook(ctrl : @runtime.Controller, hook : &@runtime.RuntimeHook) -> Unit {
  ctrl.register_hook(hook)
}

///|
pub fn graph(ctrl : @runtime.Controller) -> Int raise {
  ctrl.build_source_map().node_count()
}'
