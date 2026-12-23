#!/usr/bin/env bash
# usage: survey.sh <repository> <before> <after> <empty directory to use>
# Runs the two probes on both commits with the test files of <after>, and sums their lines up.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 before=$2 after=$3 dir=$4
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$dir"
for c in before after; do
  git clone -q --shared "$repo" "$dir/$c"; cd "$dir/$c"; git checkout -q "${!c}"; ln -s "$repo/node_modules" node_modules
  git -C "$repo" show "$after:src/write_takes_effect_whole_test.mbt" > src/write_takes_effect_whole_test.mbt
  # Later it reads a private field that <before> has not.
  git -C "$repo" show f61c84dd:src/runtime/computation_write_whole_wbtest.mbt > src/runtime/computation_write_whole_wbtest.mbt
  cp "$here/survey_test.mbt.txt" src/zz_survey_test.mbt; cp "$here/survey_wbtest.mbt.txt" src/runtime/zz_survey_wbtest.mbt
  for t in native js; do for f in src/zz_survey_test.mbt src/runtime/zz_survey_wbtest.mbt; do
    while [ "$(zprint pfstatepl | awk 'END{print $7}')" -gt 5000 ]; do sleep 5; done
    moon test --target $t $f 2>&1 | { grep -a '^SURVEY\|^Total\|^Error' || true; } | sed "s/^SURVEY/$c|$t/"
  done; done
done | tee "$dir/raw.txt" | python3 -I "$here/survey.py"
