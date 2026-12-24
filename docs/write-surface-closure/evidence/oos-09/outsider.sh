#!/bin/bash
# An outsider module in a scratch workspace beside the axiom tree of a commit: what an application wrote to
# change a compiled schema, one way at a time.
# usage (repository root): bash outsider.sh <rev> <scratch dir> [native|js]
R=$1; T=${3:-native}; W=$2/ws-$R-$T
rm -rf "$W"; mkdir -p "$W/outsider/src/attack" "$W/axiom"
git archive "$R" | tar -x -C "$W/axiom"
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > "$W/moon.work"
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > "$W/outsider/moon.mod"
printf 'import {\n  "fluxionlab/axiom/runtime",\n  "fluxionlab/axiom/core",\n  "fluxionlab/axiom/async_computations",\n}\n\nsupported_targets = "native+js"\n' > "$W/outsider/src/attack/moon.pkg"
echo "# rev $(git rev-parse --short "$R"), target $T"
run() {
  printf '///|\npub fn go(%s) -> Unit {\n  %s\n}\n' "$2" "$3" > "$W/outsider/src/attack/main.mbt"
  out=$(moon -C "$W/outsider" check --target "$T" 2>&1); code=$?
  echo "=== $1: moon check exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E '╰──' | grep -v 'Warning' | sed -E 's/^ *[│╭─\[╰]* *//' | head -2 | sed 's/^/    | /'
}
S='s : @core.Schema'; D='d : @async_computations.AsyncComputationDef'
run "a binding, by the context of a computation" 'ctx : @runtime.ComputationContext' 'let s = ctx.schema()
  s.computation_bindings[0] = s.computation_bindings[1]'
run "a binding, by the resolved ones" "$S" 's.resolved_bindings()[0] = s.resolved_bindings()[1]'
run "a binding put in" "$S" 's.computation_bindings.push(s.computation_bindings[0])'
run "the names of entities" "$S" 's.entities[0] = { ..s.entities[0], name: "Other" }'
run "the default of a column" "$S" 'let p = s.entities[0].properties
  p[0] = { ..p[0], default_value: Some(NowMs) }'
run "a retention" "$S" 's.entities[0] = { ..s.entities[0], retention: None }'
run "the policies" "$S" 's.policy_bindings.clear()'
run "the side effects" "$S" 's.side_effects.clear()'
run "the plan of an interaction" "$S" 'let p = s.plan.interaction_plans
  p[0] = { ..p[0], persist_interaction_event: false }'
run "the list of a condition" 'op : @core.MatchOp' 'if op is In(values) { values.push(values[0]) }'
# The payload was the JSON itself; since the fix it is a JsonLiteral, whose field an application would have to name.
J='Array(items)'; [ -f "$W/axiom/src/core/json_literal.mbt" ] && J='{ value: Array(items) }'
run "the JSON of a default" 'v : @core.DefaultValueSpec' "if v is Literal($J) { items.clear() }"
run "the columns of a target" 't : @runtime.ComputationTarget' 'if t is Properties(properties~, ..) { properties.push("note") }'
run "the sources of an asynchronous definition" "$D" 'd.data_dep_sources.clear()'
run "the watched properties of one" "$D" 'd.watched_properties["Note"] = ["other"]'
run "instead: a copy" "$S" 'let own = [..s.policy_bindings]
  own.clear()'
