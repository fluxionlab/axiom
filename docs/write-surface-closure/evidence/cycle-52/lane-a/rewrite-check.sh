#!/usr/bin/env bash
# rewrite.py applied to the red commit against the step commit, over the existing test files.
# usage: TMPDIR=<dir outside the repository> bash rewrite-check.sh <red-commit> <step-commit>
set -uo pipefail
RED=$1; STEP=$2; HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(git rev-parse --show-toplevel)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
git clone -q --no-hardlinks "$ROOT" "$W/t" && cd "$W/t" && git checkout -q "$RED" || exit 2
python3 -I "$HERE/rewrite.py" && moon fmt >/dev/null 2>&1
echo "rewrite.py on $RED against $STEP"
for f in $(git diff --name-only --diff-filter=M "$RED" "$STEP" -- '*_test.mbt' '*_wbtest.mbt'); do
  if git show "$STEP:$f" | cmp -s - "$f"; then echo "same: $f"; else echo "DIFFERS: $f"; git show "$STEP:$f" | diff "$f" - | head -60; fi
done
