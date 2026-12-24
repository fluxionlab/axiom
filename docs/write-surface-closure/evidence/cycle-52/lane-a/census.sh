#!/usr/bin/env bash
# Who builds a key of computation state, who reaches the dictionary table, and where the older format is still named.
# At a commit; tests left out of sections 1-5.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-52/lane-a/census.sh <commit> > .../census.txt
set -uo pipefail
R=$1; NT=("src/*.mbt" ":!*_test.mbt" ":!*_wbtest.mbt")
find_in() { git grep -nE "$1" "$R" -- "${@:2}" | sed "s/^$R://" | grep -vE ':[0-9]+:\s*///' | cut -c1-170; }
echo "# $R"
echo; echo "== 1. every caller of the encoder"
find_in 'internal_state_key\(|internal_state_namespace\(|internal_state_key_sql\(|clear_internal_state_in_tx\(' "${NT[@]}"
echo; echo "== 2. every text that begins like an internal key (expected: no older family)"
find_in '"__axiom_' "${NT[@]}"
echo; echo "== 3. the dictionary table in SQL: every place that names it"
find_in '_RealDictionary_|real_dictionary_table_name' "${NT[@]}"
echo; echo "== 4. inside src/storage: who builds a statement on it, and who classifies the key first"
find_in 'older_format_key\(|select_global_row\(|upsert_global_row\(|build_(select|upsert|ensure)_global[a-z_]*\(|no_older_row_sql\(' "${NT[@]}"
echo; echo "== 5. every keyed access outside src/storage"
find_in '(get|set|lock)_global_(value|key)(_in_tx)?\(|(lock|set|atomic_compare_and_set|atomic_increment)_internal_state|atomic_(increment|compare_and_set)_global|GlobalKey\(' "${NT[@]}" ":!src/storage/*"
echo; echo "== 6. tests that still name an older key"
git grep -nE '"[^"]*__axiom_(agg_item|sum|avg|bool|ext|sm|rt|kp_key|kp_src|tf|tf_idx|seq)__' "$R" -- 'src/*_test.mbt' 'src/*_wbtest.mbt' | sed "s/^$R://" | cut -c1-150
