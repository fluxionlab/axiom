#!/usr/bin/env bash
# The cycle-42 lane-B probe F (evidence/cycle-42/lane-b/probes/probes.mbt.txt) with one change: c42b_schema() also
# declares the asynchronous Custom binding `ah_score` on Property(AH, score) that the probe's async definition reports,
# because since 1b09462 an async definition without such a binding is refused at setup. Everything else is unchanged.
# Runs only the F test, on the src/ of <rev> (copy of the tree in <scratch-dir>, --target native, SQLite and PostgreSQL).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-44/lane-b/acceptor/run-c42f.sh <rev> <scratch-dir>
# Output: 09-c42f-declared-output.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
A=docs/write-surface-closure/evidence/cycle-44/lane-b/acceptor
SRC=docs/write-surface-closure/evidence/cycle-42/lane-b/probes/probes.mbt.txt
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
python3 -I - "$SRC" "$SC/tree/src/wsc_c44b_c42f_test.mbt" <<'PY'
import sys
s = open(sys.argv[1], encoding='utf-8').read()
old = "      computation_bindings=[app],\n"
assert s.count(old) == 1
new = """      computation_bindings=[app, @axiom.ComputationBinding::new(
        id=Some("ah_score"),
        target=@axiom.BindingTarget::Property(record="AH", property="score"),
        spec=@axiom.ComputationSpec::Custom(
          @axiom.CustomComputationSpec::new(name="ah_score", async_config=Some(@axiom.AsyncConfig::new())),
        ),
      )],
"""
open(sys.argv[2], 'w', encoding='utf-8').write(s.replace(old, new))
PY
OUT=$A/09-c42f-declared-output.txt
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1)); probe: $SRC + the ah_score binding"
  echo "\$ moon test --target native src/wsc_c44b_c42f_test.mbt -f 'c42b probe F1-F3*'"
  (cd "$SC/tree" && moon test --target native src/wsc_c44b_c42f_test.mbt -f 'c42b probe F1-F3*' 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$OUT"
cat "$OUT"
