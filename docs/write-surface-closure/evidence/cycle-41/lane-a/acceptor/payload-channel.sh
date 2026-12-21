#!/usr/bin/env bash
# Cycle 41 lane A acceptor, after the advisor: does the FuzzJob fixture rewrite (Create payload sends `secret_tag`
# instead of the secret itself) narrow what the unchanged fuzz assertions cover on the interaction-payload channel?
# Variant V1: `Controller::serialize_interaction_payload_json` no longer adds the schema's secret column names to the
# keys it strips from the stored interaction payload (src/runtime/controller.mbt). The interactions in the fixture
# declare no payload spec, so this is the only stripping the Create payload's `secret_token` key went through.
# Run once on a tree with the baseline fixture and once on a tree with the step's fixture; the redaction code is the
# same on both (git diff 85b5b54 ef32873 -- src/runtime/controller.mbt touches only register_computation).
# usage: bash payload-channel.sh <dir-of-mutate.py> <work tree with the 85b5b54 fixture> <work tree at ef32873>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
MU="python3 -I $1/mutate.py"
OLD='      if !explicit_public.contains(col) {
        secret_set.set(col, true)'
NEW='      if false && !explicit_public.contains(col) {
        secret_set.set(col, true)'
show() { grep -E "failed:|Total tests|secret|leak" | sed -E 's/\x1b\[[0-9;]*m//g' | cut -c1-400 | head -6; }
for w in "$2" "$3"; do
  cd "$w" || exit 1
  git checkout -q -- src
  echo "### tree $(git rev-parse --short HEAD) ($w): control"
  moon test --target native src/async_computations -f 'managed_effects_generative_fuzz (mulberry32*' 2>&1 | show
  $MU src/runtime/controller.mbt "$OLD" "$NEW" || { echo "V1 NOT APPLIED"; continue; }
  echo "### tree $(git rev-parse --short HEAD): V1 interaction payload keeps secret column keys"
  moon test --target native src/async_computations -f 'managed_effects_generative_fuzz (mulberry32*' 2>&1 | show
  git checkout -q -- src
done
