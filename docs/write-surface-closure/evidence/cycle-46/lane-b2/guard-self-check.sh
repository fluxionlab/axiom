#!/usr/bin/env bash
# One-off self-check for M-05 step (6) second batch (cycle 46, lane B): do the
# DerivedFieldGuard assertions of the batch's units depend on the guard calls inside
# the test-support entry TestWriter? Each variant works on a scratch copy exported from
# <ref> (never on the repository) and runs one SQLite test block on native.
#
#   control      the copy unchanged
#   tw-no-guard  the seven `self.derived_guard.check_*` lines of src/runtime/test_writer.mbt
#                removed; the variant is not run unless exactly seven lines were removed
#
# Usage (repository root): bash <this> <scratch-dir> <ref> > <output>
set -u
S="$1"; REF="$2"
ROOT="$(pwd)"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
TW=src/runtime/test_writer.mbt
echo "# tree: $(git rev-parse --short "$REF")"

# unit -> file and test-block index (0-based) of its SQLite test block
BLOCKS=(
  "C2-15 src/computations/scoped_sequence_host_boundary_test.mbt 0"
  "C2-27 src/merged_and_downstream_freeze_test.mbt 0"
  "C2-29 src/merged_and_downstream_freeze_test.mbt 4"
  "C2-30 src/merged_and_downstream_freeze_test.mbt 6"
  "C2-31 src/mesh_reference_archetype_test.mbt 0"
  "C2-66 src/vertical_spine_e2e_test.mbt 2"
)

prepare() {
  local name="$1" T="$S/$1"
  rm -rf "$T"; mkdir -p "$T"
  git archive "$REF" | tar -x -C "$T" --exclude='docs/*' --exclude='prompt/*'
  rsync -a "$ROOT/node_modules" "$T/" 2>/dev/null || true
  if [ "$name" = tw-no-guard ]; then
    python3 -I - "$T/$TW" <<'PY' || return 1
import re, sys
p = sys.argv[1]
lines = open(p).read().split('\n')
keep = [l for l in lines if not re.match(r'^\s*self\.derived_guard\.check_\w+\(', l)]
removed = len(lines) - len(keep)
if removed != 7:
    sys.exit(f"{p}: expected to remove 7 guard lines, removed {removed}")
open(p, 'w').write('\n'.join(keep))
PY
  fi
  return 0
}

for variant in control tw-no-guard; do
  if ! prepare "$variant"; then
    echo "## variant $variant: edit not applied, not run"; echo; continue
  fi
  for b in "${BLOCKS[@]}"; do
    set -- $b
    unit="$1"; file="$2"; idx="$3"
    echo "## variant $variant / $unit ($file, block $idx)"
    (cd "$S/$variant" && moon test --target native "$file" -i "$idx" 2>&1 \
       | grep -E 'Total tests|FAILED|failed|Error|DerivedFieldGuard|blocked|err[0-9]' \
       | sed -E "s#$S/[^/]+/##" | head -6)
    echo
  done
done
