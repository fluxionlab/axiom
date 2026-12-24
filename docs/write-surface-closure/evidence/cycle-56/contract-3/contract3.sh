#!/bin/bash
# Contract 3, classes B and C and the number of tests, on one revision (default HEAD). A few seconds; no database.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-56/contract-3/contract3.sh <scratch-dir> [<rev>]
# Leaves 0 only if everything is as expected. <scratch-dir>/{base,tree,round,control} are removed at the end unless KEEP=1.
set -u
export PATH="$HOME/.moon/bin:$PATH"
[ $# -ge 1 ] || { echo "usage: $0 <scratch-dir> [<rev>]" >&2; exit 2; }
mkdir -p "$1"
python3 -I "$(dirname "$0")/contract3.py" "$@"
code=$?
[ -n "${KEEP:-}" ] || rm -rf "$1/base" "$1/tree" "$1/round" "$1/control"
exit $code
