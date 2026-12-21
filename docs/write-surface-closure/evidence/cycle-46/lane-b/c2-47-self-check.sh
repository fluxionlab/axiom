#!/usr/bin/env bash
# One-off self-check for M-05 step (6) first batch (cycle 46, lane B), unit C2-47
# `run_merged_ep_member_rsm_version_guard_case` (src/runtime/external_process_coownership_guard_test.mbt).
# In a scratch copy of the working tree (never in the repository), the `DerivedFieldGuard::check_write`
# call at the top of `TestWriter::update_fact` is removed; the test file is run on native.
# Expected: the unit fails on its last assertion (`caught_bare`), while the guard checks reached through
# interaction dispatch in the same unit still pass. The unmodified copy passes.
#
# Usage (repository root): bash <this> <scratch-dir> > <output>
set -u
S="$1"
ROOT="$(pwd)"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
echo "# working tree of $(git rev-parse --short HEAD)"
F=src/runtime/external_process_coownership_guard_test.mbt
for name in none TW-update-no-guard; do
  T="$S/$name"
  rm -rf "$T"; mkdir -p "$T"
  git ls-files -z --cached --others --exclude-standard | grep -zv '^docs/' | grep -zv '^prompt/' \
    | rsync -a --from0 --files-from=- "$ROOT/" "$T/"
  if [ "$name" = TW-update-no-guard ]; then
    python3 -I - "$T/src/runtime/test_writer.mbt" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "  self.derived_guard.check_write(entity_name, patch)\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ""))
PY
  fi
  echo "## variant: $name"
  (cd "$T" && moon test --target native "$F" 2>&1 \
     | grep -E 'failed:|Total tests|FAILED' | sed -E "s#$S/[^/]+/##" | head -12)
  echo
done
