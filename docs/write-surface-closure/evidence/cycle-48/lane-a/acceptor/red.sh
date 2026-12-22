#!/usr/bin/env bash
# Cycle 48 lane A acceptor: the step's two new test files of 85caee0 (= 7b1c270) run on da4a842 (red) via escape-proof, native and js.
set -uo pipefail
S=/private/tmp/claude-501/s/189661908435/scratchpad/c48a-acceptor
export TMPDIR=$S/tmp PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
cd $S/green-85caee0
P='async task table target identity*'
for t in native js; do
  bash scripts/escape-proof.sh --target $t src da4a842 "$P" > $S/out/red/engine.$t.txt 2>&1; echo "engine $t exit $? $(tail -1 $S/out/red/engine.$t.txt)"
  bash scripts/escape-proof.sh --target $t src/migration da4a842 "$P" > $S/out/red/migration.$t.txt 2>&1; echo "migration $t exit $? $(tail -1 $S/out/red/migration.$t.txt)"
done
