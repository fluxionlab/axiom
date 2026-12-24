#!/usr/bin/env bash
# Acceptor's own variant (cycle 46 lane B second batch): does a "(c) computation error reaches the caller"
# group depend on TestWriter passing the error through? Variant: TestWriter::create_fact replaces every error
# with ActionFailed("variant","masked"). The variant is not run unless exactly one call site was replaced.
# Usage (repo root of a clone): bash own-variant.sh <scratch> <ref>
set -euo pipefail
S="$1"; REF="$2"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
echo "# tree: $(git rev-parse --short "$REF")"
for variant in control tw-mask-create-error; do
  T="$S/$variant"; rm -rf "$T"; mkdir -p "$T"
  git archive "$REF" | tar -x -C "$T" --exclude='docs/*' --exclude='prompt/*'
  if [ "$variant" = tw-mask-create-error ]; then
    python3 -I - "$T/src/runtime/test_writer.mbt" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = 'lift_runtime_error("create_fact", err),'
n = s.count(old)
if n != 1:
    sys.exit(f"expected 1 site, found {n}")
s = s.replace(old, '{ ignore(lift_runtime_error("create_fact", err)); RuntimeError::ActionFailed(interaction="variant", message="masked") },')
open(p, 'w').write(s)
print("edit applied: 1 site")
PY
  fi
  for b in "C2-16 src/computations/transform_contract_test.mbt 0" "C2-18 src/computations/v21_mealy_rsm_and_atomic_init_test.mbt 0" "C2-21 src/computations/v2_keyed_projection_contract_test.mbt 0"; do
    set -- $b
    echo "## variant $variant / $1 ($2, block $3)"
    (cd "$T" && moon test --target native "$2" -i "$3" 2>&1 | grep -E 'Total tests|FAILED|failed:' | sed -E "s#$S/[^/]+/##" | head -4) || true
    echo
  done
done
