#!/usr/bin/env bash
# Sequential escape-proof runs for the d1 slice; one log per run plus a TSV summary.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
CLONE=/private/tmp/claude-501/s/316207987156/scratchpad/exp-d1
LOGS=/private/tmp/claude-501/s/316207987156/scratchpad/logs
SUMMARY="$LOGS/escape-proof-summary.tsv"
mkdir -p "$LOGS"
[[ -f "$SUMMARY" ]] || printf 'run\ttarget\tfilter\tverdict\tseconds\n' >"$SUMMARY"
cd "$CLONE"

run() {
  local name="$1" target="$2" filter="$3"
  local log="$LOGS/ep-$name.log"
  local s e verdict
  s=$(date +%s)
  bash "$CLONE/scripts/escape-proof.sh" --target "$target" src 7a476fd "$filter" >"$log" 2>&1
  local rc=$?
  e=$(date +%s)
  verdict=$(grep -E '^ESCAPE-PROOF:' "$log" | tail -n 1)
  [[ -n "$verdict" ]] || verdict="(no verdict; script exit $rc)"
  echo "WALL_SECONDS=$((e - s)) START=$s END=$e SCRIPT_EXIT=$rc" >>"$log"
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$target" "$filter" "$verdict" "$((e - s))" >>"$SUMMARY"
}

phase="${1:-main}"
if [[ "$phase" == "main" ]]; then
  for m in 1 2 3 4 5; do run "m${m}-sqlite-native" native "d1red_m${m}_sqlite*"; done
  for m in 1 2 3 4 5; do run "m${m}-sqlite-js" js "d1red_m${m}_sqlite*"; done
  for m in 1 2 3 4 5; do run "m${m}-pg-native" native "d1red_m${m}_pg*"; done
  run "control-a-green-native" native "vertical spine smoke*"
elif [[ "$phase" == "control-b" ]]; then
  run "control-b-compile-native" native "d1red_m1_sqlite*"
fi
