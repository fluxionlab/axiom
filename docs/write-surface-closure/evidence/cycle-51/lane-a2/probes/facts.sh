#!/usr/bin/env bash
# What Schema::compile accepts of the declarations the allowed set is derived from: runs compile_facts_test.mbt (native).
# usage (lane worktree root): bash docs/write-surface-closure/evidence/cycle-51/lane-a2/probes/facts.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
E=docs/write-surface-closure/evidence/cycle-51/lane-a2/probes
T=src/zz_compile_facts_test.mbt
trap 'rm -f "$T"' EXIT
cp "$E/compile_facts_test.mbt" "$T"
moon test --target native "$T" >"${TMPDIR:-.}/facts.log" 2>&1
{ echo "# $(git rev-parse --short HEAD)$(git diff --quiet -- src || echo ' + uncommitted changes in src')"
  grep -E ' => |Total tests' "${TMPDIR:-.}/facts.log"; } | tee "$E/compile_facts.txt"
grep -A12 '^Error' "${TMPDIR:-.}/facts.log" | head -40 || true
