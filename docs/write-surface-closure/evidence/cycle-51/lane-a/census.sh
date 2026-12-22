#!/usr/bin/env bash
# Every place outside tests that takes a target's key or writes or parses a target-like key by hand, at a commit.
# usage (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-51/lane-a/census.sh <commit> > .../census.txt
set -uo pipefail
R=$1; NT=("src/*.mbt" ":!*_test.mbt" ":!*_wbtest.mbt")
echo "# $R"
echo; echo "== 1. calls of canonical_key / source_key (comments left out)"
git grep -nE '\.(canonical_key|source_key)\(\)' $R -- "${NT[@]}" | grep -vE ':[0-9]+:\s*///' | sed "s/^$R://"
echo; echo "== 2. key prefixes written or read by hand"
git grep -nE '"(property|properties|entity|relation|global|dict):' $R -- "${NT[@]}" | sed "s/^$R://" | cut -c1-150
echo; echo "== 3. callers of the functions that parse such a string"
git grep -nE '(extract_dep_record_and_prop|extract_dep_source_record_name|dep_matches_producer|agg_is_self_target_key|binding_owned_target_keys|split_properties_data_context|manifest_data_context_for_target|default_handle_id_for_target|schema_declares_async_computation_on|computation_target_from_manifest)\(' $R -- "${NT[@]}" | sed "s/^$R://" | cut -c1-150
echo; echo "== 4. derived traits of the two target enums (what else could compare targets)"
git grep -nE -B1 -A9 'enum (BindingTarget|ComputationTarget) ' $R -- "${NT[@]}" | sed "s/^$R://" | cut -c1-150
echo; echo "== 5. comparisons of ComputationTarget values that do not go through a key: the errors of the native build without its Eq"
echo "#    (and without the derived Eq of ComputationNode and ComputationSourceMap, which hold it)"
T="${TMPDIR:?}/census-eq"; rm -rf "$T"; mkdir -p "$T"; git archive "$R" | tar -x -C "$T"
cd "$T"
perl -0pi -e 's/#derive\(Eq, Debug\)\npub\(all\) enum ComputationTarget/#derive(Debug)\npub(all) enum ComputationTarget/' src/runtime/protocol.mbt
perl -0pi -e 's/#derive\(Eq, Debug\)\npub\(all\) struct (ComputationNode|ComputationSourceMap)/#derive(Debug)\npub(all) struct $1/g' src/runtime/scheduler.mbt
moon check --target native 2>&1 | grep -A1 -E '^Error' | grep -oE 'src/[^ ]*' | sort -u
echo "#    with those two assertions taken out, the whole module (all packages and their tests):"
perl -0pi -e 's/  assert_eq\(\n    captured\.target,\n.*?\n  \)\n//s' src/computations/realtime_dict_custom_contract_test.mbt
perl -0pi -e 's/  assert_eq\(\n    handles\[0\]\.target\(\),\n    \@runtime\.ComputationTarget::Entity\("KpCatalogSlot"\),\n  \)\n//s' src/computations/v2_keyed_projection_contract_test.mbt
moon check --target native 2>&1 | grep -E '^Error|^Finished|^Failed|errors'
