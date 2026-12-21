#!/usr/bin/env bash
# Acceptor's second variant (cycle 46 lane B second batch, targeted sweep after the C2-21 line-374 finding):
# is the asserted error of the locked first-batch unit C2-22 (taboo cell state_machine_ambiguous_runtime_transition)
# really raised by the deleted-write replacement TestWriter::update_fact, and not by the ctrl.setup() that precedes
# it in the same try? Variant: TestWriter::update_fact replaces every error with ActionFailed("variant","masked").
# The variant is not run unless exactly one call site was replaced. AXIOM_TABOO_SEEDS=2 keeps the matrix small.
# Usage (repo root of a clone): bash own-variant-2.sh <scratch> <ref>
set -euo pipefail
S="$1"; REF="$2"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_TABOO_SEEDS=2
echo "# tree: $(git rev-parse --short "$REF"); AXIOM_TABOO_SEEDS=$AXIOM_TABOO_SEEDS"
for variant in control tw-mask-update-error; do
  T="$S/$variant"; rm -rf "$T"; mkdir -p "$T"
  git archive "$REF" | tar -x -C "$T" --exclude='docs/*' --exclude='prompt/*'
  if [ "$variant" = tw-mask-update-error ]; then
    python3 -I - "$T/src/runtime/test_writer.mbt" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = 'lift_runtime_error("update_fact", err),'
n = s.count(old)
if n != 1:
    sys.exit(f"expected 1 site, found {n}")
s = s.replace(old, '{ ignore(lift_runtime_error("update_fact", err)); RuntimeError::ActionFailed(interaction="variant", message="masked") },')
open(p, 'w').write(s)
print("edit applied: 1 site")
PY
  fi
  echo "## variant $variant / C2-22 (src/declaration_taboo_fuzz_test.mbt, block 0)"
  (cd "$T" && moon test --target native src/declaration_taboo_fuzz_test.mbt -i 0 2>&1 | grep -E 'Total tests|FAILED|failed:|state_machine_ambiguous' | sed -E "s#$S/[^/]+/##" | cut -c1-400 | head -6) || true
  echo
done
