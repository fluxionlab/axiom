#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT_DIR"

export AXIOM_PG_HOST="${AXIOM_PG_HOST:-127.0.0.1}"
export AXIOM_PG_PORT="${AXIOM_PG_PORT:-55439}"
export AXIOM_PG_USER="${AXIOM_PG_USER:-axiom}"
export AXIOM_PG_PASSWORD="${AXIOM_PG_PASSWORD:-axiom}"
export AXIOM_PG_DB="${AXIOM_PG_DB:-axiom_default}"
export AXIOM_PG_URL="${AXIOM_PG_URL:-postgresql://${AXIOM_PG_USER}:${AXIOM_PG_PASSWORD}@${AXIOM_PG_HOST}:${AXIOM_PG_PORT}/${AXIOM_PG_DB}}"

echo "==> [0/6] Ensuring Node pg modules & isolated PostgreSQL test instance (${AXIOM_PG_HOST}:${AXIOM_PG_PORT})..."
bash scripts/ensure-deps.sh "$ROOT_DIR"

echo "==> [1/6] Checking formatting (moon fmt --check)..."
moon fmt --check

echo "==> [2/6] Updating & verifying package interfaces (.mbti)..."
moon info
MBTI_STATUS=$(git status --porcelain -- 'src/*.mbti' 'src/**/*.mbti')
if [[ -n "$MBTI_STATUS" ]]; then
  echo "error: .mbti interface files under src/ are untracked or out of date:" >&2
  echo "$MBTI_STATUS" >&2
  echo "Run 'moon info && moon fmt' and commit the updated .mbti files." >&2
  exit 1
fi
JS_INFO_OUT=$(moon info --target js 2>&1)
if printf '%s\n' "$JS_INFO_OUT" | grep -Eq 'has (diverging|requested) interfaces|^\+\+\+ |^--- '; then
  echo "error: native vs js .mbti interface divergence detected:" >&2
  printf '%s\n' "$JS_INFO_OUT" >&2
  exit 1
fi
MBTI_POST_JS_STATUS=$(git status --porcelain -- 'src/*.mbti' 'src/**/*.mbti')
if [[ -n "$MBTI_POST_JS_STATUS" ]]; then
  echo "error: moon info --target js modified .mbti interface files:" >&2
  echo "$MBTI_POST_JS_STATUS" >&2
  exit 1
fi

echo "==> [3/6] Typechecking across native & js targets (moon check --deny-warn)..."
moon check --deny-warn --target native
moon check --deny-warn --target js

echo "==> [4/6] Checking & testing FFI-free pure packages on wasm-gc (when present)..."
PURE_PKGS=()
for d in src/core src/sql src/model src/internal/kernel src/internal/plan src/internal/text \
  src/internal/check src/internal/listing src/internal/words src/internal/locks \
  src/internal/eval src/internal/code src/internal/derive src/internal/land/names src/internal/digest \
  src/internal/calendar; do
  if [[ -f "$d/moon.pkg" ]]; then
    PURE_PKGS+=("./$d")
  fi
done
if [[ ${#PURE_PKGS[@]} -gt 0 ]]; then
  for p in "${PURE_PKGS[@]}"; do
    moon check --deny-warn --target wasm-gc "$p"
    moon test --target wasm-gc "$p"
  done
else
  echo "  (no pure FFI-free src/core or src/sql subpackage yet; verifying root package on wasm-gc if FFI-free)"
  if [[ ! -d "src/driver" ]]; then
    moon check --deny-warn --target wasm-gc ./src
    moon test --target wasm-gc ./src
  fi
fi
# JSON text is read and written by @text alone: @json.parse ends the process on half of a surrogate
# pair, and Json::stringify writes some numbers as others.
if grep -nE '@json\.parse|Json::stringify|\.stringify\(' src/{app,model,trial}/*.mbt \
  src/internal/{plan,check,listing,words,examples,examples/writes,digest,locks,eval,code,derive,run,hold,land,land/names,read,engine,outside,trial}/*.mbt | grep -vE '^[^:]+:[0-9]+: *//'; then
  echo "error: read and write JSON with @text.parse_json and @text.json_text" >&2
  exit 1
fi
# trial puts rows there without a dispatch, and internal/trial can leave a lock out: only tests
# import either.
if find src -name moon.pkg -exec awk '
  /^import/ { trial = 0 }
  /axiom\/(internal\/)?trial"/ { trial = 1 }
  /^}/ { if (trial && $0 !~ /for "(test|wbtest)"/) print FILENAME; trial = 0 }' {} + | grep .; then
  echo "error: import trial and internal/trial only for \"test\" or \"wbtest\"" >&2
  exit 1
fi
bash scripts/must-not-compile.sh
python3 scripts/every-bound-is-needed.py

# macOS keeps a state for each TCP connection, for some 90 s after it is closed, and at most 10000 of
# them; beyond that a new connection times out. The whole suite opens more than fit. So it runs in
# three parts that each fit, and each part waits until the states of what ran before are gone.
pf_states() { zprint pfstatepl 2>/dev/null | awk '$1 == "pfstatepl" { print $(NF-2) }'; }

wait_for_pf_states() {
  local states waited=0
  while states=$(pf_states) && [[ -n "$states" && "$states" -gt 1500 ]]; do
    if [[ $waited -ge 300 ]]; then
      echo "error: $states connection states are in use after $waited s; another program opens connections." >&2
      exit 1
    fi
    sleep 5
    waited=$((waited + 5))
  done
}

OTHER_PKGS=()
while IFS= read -r d; do
  case "$d" in
    src | src/migration) ;;
    *) OTHER_PKGS+=("./$d") ;;
  esac
done < <(find src -name moon.pkg -exec dirname {} \; | sort)

run_suites() {
  wait_for_pf_states
  moon test --target "$1" ./src
  wait_for_pf_states
  moon test --target "$1" ./src/migration
  wait_for_pf_states
  moon test --target "$1" "${OTHER_PKGS[@]}"
}

echo "==> [5/6] Running MoonBit Native test suites (moon test --target native)..."
run_suites native

echo "==> [6/6] Running MoonBit JS test suites (moon test --target js)..."
NODE_PATH="$ROOT_DIR/node_modules" run_suites js

echo "==> All axiom CI gates passed."
