#!/usr/bin/env bash
# The blocks of the rework before the fix (product code of 81d5163e) and with it, each database by itself in the first
# file: a block stops at its first failure, which is on SQLite where both run. The other two run both.     usage: rework-red.sh <repository> <commit of the fix> <empty directory to use>
export LC_ALL=C
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 fix=$2 dir=$3; mkdir -p "$dir"
files="src/write_takes_effect_whole_test.mbt src/framework_handles_write_failure_test.mbt src/runtime/computation_write_whole_wbtest.mbt"
for ref in 81d5163e "$fix"; do for db in SQLite PostgreSQL; do
  at=$dir/${ref:0:8}-$db
  git clone -q --shared "$repo" "$at" && cd "$at" && git checkout -q "$ref" && git checkout -q "$fix" -- $files && ln -s "$repo/node_modules" node_modules
  python3 -I - "$db" src/write_takes_effect_whole_test.mbt <<'P'
import sys
s = open(sys.argv[2]).read()
one, other = '  f(db, "SQLite")\n', '  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })\n'
out = other if sys.argv[1] == 'SQLite' else one
assert s.count(out) == 1
open(sys.argv[2], 'w').write(s.replace(out, '  ignore(name)\n' if out == other else ''))
P
  mine=$files; [ $db = SQLite ] || mine=${files%% *}
  one=$(cat ${files%% *}); for t in native js; do for f in $mine; do
    printf "%s\n" "$one" > ${files%% *}
    [ $f = ${files%% *} ] || git checkout -q "$fix" -- ${files%% *}   # with both again
    echo "== product code $ref, $db, $t, $(basename $f)"
    perl -e 'alarm 240; exec @ARGV' moon test --target $t $f 2>&1 | grep -aoE '\("[^"]*"\) failed|^Total.*|Error: \[[0-9]+\]' | sort -u
  done; done
done; done
