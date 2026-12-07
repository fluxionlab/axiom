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

echo "==> [5/6] Running MoonBit Native test suites (moon test --target native)..."
moon test --target native

echo "==> [6/6] Running MoonBit JS test suites (moon test --target js)..."
NODE_PATH="$ROOT_DIR/node_modules" moon test --target js

echo "==> All axiom CI gates passed."
