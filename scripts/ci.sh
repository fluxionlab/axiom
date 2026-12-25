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
for d in src/core src/sql; do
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

# At once the parts need some 50000 states and some hundreds of connections. Where either is not known
# to be there, and with AXIOM_CI_IN_PARTS=0, the suites run one after the other.
pg_max_connections() {
  psql "$AXIOM_PG_URL" -tAc 'SHOW max_connections' 2>/dev/null | grep -E '^[0-9]+$' || echo 0
}

if [[ "${AXIOM_CI_IN_PARTS:-1}" != 0 && "$AXIOM_PF_STATES_MAX" -ge 70000 && "$(pg_max_connections)" -ge 800 ]]; then
  echo "==> [5/6, 6/6] Running the MoonBit Native and JS test suites at once, in parts..."
  PF_STATES_ALLOWED=$((AXIOM_PF_STATES_MAX - 60000))
  wait_for_pf_states
  # shellcheck source=scripts/test-in-parts.sh
  source scripts/test-in-parts.sh
  run_suites_in_parts
else
  echo "==> [5/6] Running MoonBit Native test suites (moon test --target native)..."
  run_suites native

  echo "==> [6/6] Running MoonBit JS test suites (moon test --target js)..."
  NODE_PATH="$ROOT_DIR/node_modules" run_suites js
fi

echo "==> All axiom CI gates passed."
