#!/usr/bin/env bash
# The older key this step looks for against what the key functions before it gave: every shape of every kind.
# usage (repository root): TMPDIR=<dir outside the repository> bash older_keys.sh <commit before> <step commit>
set -uo pipefail
P=$(cd "$(dirname "$0")" && pwd); ROOT=$(git rev-parse --show-toplevel); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
keys() { moon test --target native "$1" 2>&1 | sed -n 's/^KEY //p'; }
git clone -q --no-hardlinks "$ROOT" "$W/a" && git clone -q --no-hardlinks "$ROOT" "$W/b" || exit 2
cd "$W/a" && git checkout -q "$1" || exit 2
cp "$P/older_keys_computations_wbtest.mbt.txt" src/computations/zz_wbtest.mbt; cp "$P/older_keys_migration_wbtest.mbt.txt" src/migration/zz_wbtest.mbt
{ keys src/computations/zz_wbtest.mbt; keys src/migration/zz_wbtest.mbt; } > "$W/before"
cd "$W/b" && git checkout -q "$2" || exit 2
cp "$P/older_keys_storage_wbtest.mbt.txt" src/storage/zz_wbtest.mbt; keys src/storage/zz_wbtest.mbt > "$W/step"
echo "# keys of $1 (left) and the older keys $2 looks for (right): $(wc -l < "$W/before" | tr -d ' ') and $(wc -l < "$W/step" | tr -d ' ')"
paste -d'|' "$W/before" "$W/step"; cmp "$W/before" "$W/step" && echo "same"
