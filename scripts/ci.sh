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

echo "==> [1/6] Checking formatting (moon fmt --check ./src)..."
moon fmt --check ./src

echo "==> [2/6] Updating & verifying package interfaces (.mbti)..."
moon info ./src
if ! git diff --exit-code -- 'src/*.mbti' 'src/**/*.mbti'; then
  echo "error: .mbti interface files under src/ are out of date. Run 'moon info ./src && moon fmt ./src' and commit the updated .mbti files." >&2
  exit 1
fi

echo "==> [3/6] Typechecking across native & js targets (moon check --deny-warn)..."
moon check --deny-warn --target native ./src
moon check --deny-warn --target js ./src

echo "==> [4/6] Checking & testing FFI-free pure packages on wasm-gc (when present)..."
PURE_PKGS=()
for d in src/core src/sql; do
  if [[ -f "$d/moon.pkg" ]]; then
    PURE_PKGS+=("./$d")
  fi
done
if [[ ${#PURE_PKGS[@]} -gt 0 ]]; then
  moon check --deny-warn --target wasm-gc "${PURE_PKGS[@]}"
  moon test --target wasm-gc "${PURE_PKGS[@]}"
else
  echo "  (no pure FFI-free src/core or src/sql subpackage yet; verifying root package on wasm-gc if FFI-free)"
  if [[ ! -d "src/driver" ]]; then
    moon check --deny-warn --target wasm-gc ./src
    moon test --target wasm-gc ./src
  fi
fi

echo "==> [5/6] Running MoonBit Native test suites (moon test --target native ./src)..."
moon test --target native ./src

echo "==> [6/6] Running MoonBit JS test suites (moon test --target js ./src)..."
NODE_PATH="$ROOT_DIR/node_modules" moon test --target js ./src

echo "==> All axiom CI gates passed."
