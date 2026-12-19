#!/usr/bin/env bash
# Red-first / escape proof: run the current working tree's tests of one package
# against an older commit and report whether they are red or green there.
#
# Usage:
#   bash scripts/escape-proof.sh [--target native|js|wasm-gc] <pkg> <pre-fix-ref> [test-filter]
#
#   <pkg>          package directory (src/storage, storage, src or root for the facade package)
#   <pre-fix-ref>  any git revision; it is checked out detached in a temporary worktree
#   [test-filter]  optional `moon test -f` glob on test names
#
# The target defaults to native; override with --target or ESCAPE_PROOF_TARGET.
#
# Every *_test.mbt / *_wbtest.mbt directly under <pkg> in the working tree
# (uncommitted files included) replaces that package's test files in the
# temporary checkout. Nothing else is overlaid: if the tests need new
# test-only imports in moon.pkg, the pre-fix build fails to compile.
#
# Output (last line):
#   ESCAPE-PROOF: green                    tests compiled and passed
#   ESCAPE-PROOF: red [test-failure]       tests compiled and at least one failed
#   ESCAPE-PROOF: red [compile-failure]    tests did not compile; this does NOT show
#                                          that the tests can see the defect
# Exit status is 0 for all three verdicts; non-zero only when the script itself
# fails (bad arguments, no tests matched, dependency setup failed, ...).
#
# PostgreSQL: only the isolated test instance on 127.0.0.1:55439 is used. Tests
# allocate their own axiom_test_<hash>_* databases, where <hash> is derived from
# the temporary checkout's path; any such database left behind by an
# interrupted run is dropped on exit.

set -euo pipefail

usage() {
  sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

die() {
  echo "escape-proof: error: $*" >&2
  exit 2
}

TARGET="${ESCAPE_PROOF_TARGET:-native}"
POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || usage
      TARGET="$2"
      shift 2
      ;;
    --target=*)
      TARGET="${1#--target=}"
      shift
      ;;
    -h | --help) usage ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        POSITIONAL+=("$1")
        shift
      done
      ;;
    -*) die "unknown option: $1" ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done
[[ ${#POSITIONAL[@]} -ge 2 && ${#POSITIONAL[@]} -le 3 ]] || usage
PKG_ARG="${POSITIONAL[0]}"
REF_ARG="${POSITIONAL[1]}"
FILTER="${POSITIONAL[2]:-}"

case "$TARGET" in
  native | js | wasm-gc) ;;
  *) die "unsupported target '$TARGET' (expected native, js or wasm-gc)" ;;
esac

# Toolchain: moon from its default install location, libpq tools from Homebrew
# when present; everything else comes from the caller's PATH.
for dir in "$HOME/.moon/bin" /opt/homebrew/opt/libpq/bin /opt/homebrew/bin; do
  if [[ -d "$dir" ]]; then
    PATH="$dir:$PATH"
  fi
done
export PATH
command -v moon >/dev/null 2>&1 || die "moon not found in PATH"
command -v git >/dev/null 2>&1 || die "git not found in PATH"
if [[ "$TARGET" == "js" ]]; then
  command -v node >/dev/null 2>&1 || die "node not found in PATH (needed for --target js)"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)"

# Normalize <pkg> to a directory relative to the repository root.
pkg="${PKG_ARG#./}"
pkg="${pkg%/}"
case "$pkg" in
  "" | . | root | src | facade) PKG_DIR="src" ;;
  src/*) PKG_DIR="$pkg" ;;
  *) PKG_DIR="src/$pkg" ;;
esac
[[ -f "$REPO_ROOT/$PKG_DIR/moon.pkg" ]] || die "'$PKG_ARG' is not a package (no $PKG_DIR/moon.pkg)"

PRE_FIX_SHA="$(git -C "$REPO_ROOT" rev-parse --verify --quiet "${REF_ARG}^{commit}")" ||
  die "cannot resolve '$REF_ARG' to a commit"

# PostgreSQL: pin the isolated axiom test instance; refuse anything else.
export AXIOM_PG_HOST="${AXIOM_PG_HOST:-127.0.0.1}"
export AXIOM_PG_PORT="${AXIOM_PG_PORT:-55439}"
export AXIOM_PG_USER="${AXIOM_PG_USER:-axiom}"
export AXIOM_PG_PASSWORD="${AXIOM_PG_PASSWORD:-axiom}"
export AXIOM_PG_DB="${AXIOM_PG_DB:-axiom_default}"
export AXIOM_PG_URL="${AXIOM_PG_URL:-postgresql://${AXIOM_PG_USER}:${AXIOM_PG_PASSWORD}@${AXIOM_PG_HOST}:${AXIOM_PG_PORT}/${AXIOM_PG_DB}}"
[[ "$AXIOM_PG_PORT" == "55439" ]] || die "AXIOM_PG_PORT must be 55439 (got $AXIOM_PG_PORT)"
case "$AXIOM_PG_URL" in
  *@127.0.0.1:55439/* | *@localhost:55439/*) ;;
  *) die "AXIOM_PG_URL must point at the isolated test instance on 127.0.0.1:55439" ;;
esac

TMP_ROOT=""
TMP_WT=""
CHILD=""

# FNV-1a 32-bit over UTF-8 bytes, lowercase hex: same as @driver.test_pg_wt_hash.
fnv1a32_hex() {
  local h=2166136261 b
  for b in $(printf '%s' "$1" | od -An -v -tu1); do
    h=$(((h ^ b) * 16777619 & 0xFFFFFFFF))
  done
  printf '%08x' "$h"
}

# Drop isolated databases carrying the hash of the temporary checkout (moon runs
# the tests with the checkout root as cwd, on native and js alike). The path is
# unique to this run, so these are exactly the databases this run's tests
# created and did not drop (normally none; an interrupted run may leave some).
drop_leftover_pg_dbs() {
  command -v psql >/dev/null 2>&1 || return 0
  local hash names name
  hash="$(fnv1a32_hex "$TMP_WT")"
  names="$(psql "$AXIOM_PG_URL" -X -tA -c \
    "SELECT datname FROM pg_database WHERE datname LIKE 'axiom\\_test\\_${hash}\\_%'" 2>/dev/null)" || return 0
  for name in $names; do
    [[ "$name" =~ ^axiom_test_${hash}_[a-z0-9_]+$ ]] || continue
    echo "escape-proof: dropping leftover database $name" >&2
    psql "$AXIOM_PG_URL" -X -q -c "DROP DATABASE IF EXISTS \"$name\" WITH (FORCE)" >/dev/null 2>&1 || true
  done
}

kill_child() {
  if [[ -n "$CHILD" ]] && kill -0 "$CHILD" 2>/dev/null; then
    # The child runs in its own process group (set -m below); stop the whole group.
    kill -TERM -- "-$CHILD" 2>/dev/null || kill -TERM "$CHILD" 2>/dev/null || true
    wait "$CHILD" 2>/dev/null || true
  fi
  CHILD=""
}

cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  kill_child
  if [[ -n "$TMP_WT" ]]; then
    drop_leftover_pg_dbs
    git -C "$REPO_ROOT" worktree remove --force "$TMP_WT" >/dev/null 2>&1 || true
  fi
  if [[ -n "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
  fi
  if [[ -n "$TMP_WT" ]]; then
    # Drop only this run's administrative entry if `worktree remove` failed.
    if git -C "$REPO_ROOT" worktree list --porcelain | grep -qxF "worktree $TMP_WT"; then
      git -C "$REPO_ROOT" worktree prune >/dev/null 2>&1 || true
    fi
  fi
  exit "$rc"
}
on_signal() {
  echo "escape-proof: interrupted" >&2
  exit 130
}
trap cleanup EXIT
trap on_signal INT TERM

# Run a command in the background in its own process group and wait for it,
# so INT/TERM reach the trap immediately and can stop the whole subtree.
run_logged() {
  local log="$1"
  shift
  local rc
  set -m
  "$@" </dev/null >"$log" 2>&1 &
  CHILD=$!
  set +m
  set +e
  wait "$CHILD"
  rc=$?
  set -e
  CHILD=""
  return "$rc"
}

TMP_ROOT="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/axiom-escape-proof.XXXXXX")" && pwd -P)"
TMP_WT="$TMP_ROOT/wt"

echo "escape-proof: package $PKG_DIR, target $TARGET, pre-fix ref $REF_ARG ($(git -C "$REPO_ROOT" rev-parse --short "$PRE_FIX_SHA"))${FILTER:+, filter '$FILTER'}"
git -C "$REPO_ROOT" worktree add --quiet --detach "$TMP_WT" "$PRE_FIX_SHA" >/dev/null
[[ -f "$TMP_WT/$PKG_DIR/moon.pkg" ]] || die "package $PKG_DIR does not exist at $REF_ARG"

# Overlay: mirror the working tree's test files of this package (top level only;
# subdirectories are other packages).
find "$TMP_WT/$PKG_DIR" -maxdepth 1 -type f \( -name '*_test.mbt' -o -name '*_wbtest.mbt' \) -delete
overlaid=0
while IFS= read -r -d '' f; do
  cp "$f" "$TMP_WT/$PKG_DIR/"
  overlaid=$((overlaid + 1))
done < <(find "$REPO_ROOT/$PKG_DIR" -maxdepth 1 -type f \( -name '*_test.mbt' -o -name '*_wbtest.mbt' \) -print0)
[[ "$overlaid" -gt 0 ]] || die "no *_test.mbt / *_wbtest.mbt files under $PKG_DIR"
echo "escape-proof: overlaid $overlaid test file(s) from the working tree"

# Dependencies: Node pg modules for js, and the isolated PostgreSQL instance.
bash "$REPO_ROOT/scripts/ensure-deps.sh" "$TMP_WT" || die "dependency setup failed"
if [[ "$TARGET" == "js" ]]; then
  export NODE_PATH="$TMP_WT/node_modules"
fi

cd "$TMP_WT"
BUILD_LOG="$TMP_ROOT/build.log"
TEST_LOG="$TMP_ROOT/test.log"

echo "escape-proof: building tests..."
if ! run_logged "$BUILD_LOG" moon test --build-only --target "$TARGET" "$PKG_DIR"; then
  tail -n 60 "$BUILD_LOG"
  echo "escape-proof: the tests do not compile at $REF_ARG; a compile failure does not show that the tests can see the defect"
  echo "ESCAPE-PROOF: red [compile-failure]"
  exit 0
fi

echo "escape-proof: running tests..."
TEST_ARGS=(test --target "$TARGET" "$PKG_DIR")
if [[ -n "$FILTER" ]]; then
  TEST_ARGS+=(-f "$FILTER")
fi
test_rc=0
run_logged "$TEST_LOG" moon "${TEST_ARGS[@]}" || test_rc=$?

summary="$(grep -E 'Total tests: [0-9]+' "$TEST_LOG" | tail -n 1 || true)"
total="$(printf '%s' "$summary" | sed -nE 's/.*Total tests: ([0-9]+).*/\1/p')"
if [[ -z "$total" ]]; then
  tail -n 60 "$TEST_LOG"
  die "could not read the test summary (moon exit status $test_rc)"
fi
if [[ "$total" -eq 0 ]]; then
  die "no tests matched${FILTER:+ filter '$FILTER'} in $PKG_DIR"
fi

if [[ "$test_rc" -eq 0 ]]; then
  echo "$summary"
  echo "ESCAPE-PROOF: green"
else
  grep -vE '^(\[[^]]*\] )?test .* ok$' "$TEST_LOG" | tail -n 80
  echo "ESCAPE-PROOF: red [test-failure]"
fi
exit 0
