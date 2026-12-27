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

AXIOM_PF_STATES_MAX="${AXIOM_PF_STATES_MAX:-10000}"
if [[ ! "$AXIOM_PF_STATES_MAX" =~ ^[1-9][0-9]{4,8}$ ]]; then
  echo "error: AXIOM_PF_STATES_MAX is '$AXIOM_PF_STATES_MAX', not a whole number from 10000 up." >&2
  exit 1
fi

if [[ ! "${AXIOM_CI_IN_PARTS:-1}" =~ ^[01]$ ]]; then
  echo "error: AXIOM_CI_IN_PARTS is '$AXIOM_CI_IN_PARTS', neither 0 nor 1." >&2
  exit 1
fi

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
  src/internal/calendar src/internal/order; do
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
# Every kind of mistake a declaration can bring with it has an example, which a test sees to. That is one for
# every place that writes a mistake down only where no two places share a kind.
KINDS="$(awk '/^pub\(all\) enum MistakeKind \{/ { on = 1; next } /^}/ { on = 0 } on { print $1 }' \
  src/internal/plan/pkg.generated.mbti)"
[[ -n "$KINDS" ]] || { echo "error: no MistakeKind in src/internal/plan/pkg.generated.mbti" >&2; exit 1; }
for kind in $KINDS; do
  places="$(find src/model -name '*.mbt' ! -name '*test.mbt' -exec grep -hvE '^ *//' {} + | grep -cw "$kind" || true)"
  if [[ "$places" -ne 1 ]]; then
    echo "error: MistakeKind $kind is written in $places places of src/model: give each place a kind of its own" >&2
    exit 1
  fi
done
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
# three parts that each fit, and each part waits until 8500 states are free.
#
# The limit can be raised until the next start of the machine, and only root can read it:
#   echo 'set limit states 100000' | sudo pfctl -m -O -f -
#   sudo pfctl -s memory
# Whoever has seen it raised says so with AXIOM_PF_STATES_MAX=100000. Without it, 10000 is assumed.
PF_STATES_ALLOWED=$((AXIOM_PF_STATES_MAX - 8500))
pf_states() { zprint pfstatepl 2>/dev/null | awk '$1 == "pfstatepl" { print $(NF-2) }'; }

wait_for_pf_states() {
  local states waited=0
  while states=$(pf_states) && [[ -n "$states" && "$states" -gt "$PF_STATES_ALLOWED" ]]; do
    if [[ $waited -ge 300 ]]; then
      echo "error: $states connection states are in use after $waited s, more than $PF_STATES_ALLOWED; another program opens connections." >&2
      exit 1
    fi
    sleep 5
    waited=$((waited + 5))
  done
}

OTHER_PKGS=()
ALL_PKGS=()
while IFS= read -r d; do
  ALL_PKGS+=("./$d")
  case "$d" in
    src | src/migration) ;;
    *) OTHER_PKGS+=("$d") ;;
  esac
done < <(find src -name moon.pkg -exec dirname {} \; | sort)

# Why the suites cannot run at once: that needs some 50000 states and some hundreds of connections.
why_in_turn() {
  local connections
  if [[ "${AXIOM_CI_IN_PARTS:-1}" == 0 ]]; then
    echo "AXIOM_CI_IN_PARTS is 0"
  elif [[ "$AXIOM_PF_STATES_MAX" -lt 70000 ]]; then
    echo "AXIOM_PF_STATES_MAX is $AXIOM_PF_STATES_MAX, less than 70000"
  else
    connections=$(psql "$AXIOM_PG_URL" -tAc 'SHOW max_connections' 2>/dev/null) || connections=
    if [[ ! "$connections" =~ ^[0-9]+$ ]]; then
      echo "PostgreSQL does not say how many connections it takes"
    elif [[ "$connections" -lt 800 ]]; then
      echo "PostgreSQL takes $connections connections, less than 800"
    fi
  fi
}

# shellcheck source=scripts/test-in-parts.sh
source scripts/test-in-parts.sh
IN_TURN=$(why_in_turn)
echo "==> Building the MoonBit Native and JS test suites, and listing their tests..."
prepare_suites

if [[ -z "$IN_TURN" ]]; then
  echo "==> [5/6, 6/6] Running the MoonBit Native and JS test suites at once, in parts..."
  PF_STATES_ALLOWED=$((AXIOM_PF_STATES_MAX - 60000))
  wait_for_pf_states
  run_suites_at_once
else
  echo "==> The suites run one after the other: $IN_TURN."
  echo "==> [5/6] Running MoonBit Native test suites (moon test --target native)..."
  run_suites_in_turn native

  echo "==> [6/6] Running MoonBit JS test suites (moon test --target js)..."
  run_suites_in_turn js
fi

echo "==> All axiom CI gates passed."
