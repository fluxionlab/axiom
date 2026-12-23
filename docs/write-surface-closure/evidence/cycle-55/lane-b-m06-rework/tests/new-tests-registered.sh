#!/usr/bin/env bash
# Every test file under src/ that is in $1 (default HEAD) and not in the baseline of the task must have a row under 「新增测试文件」 of
# test-changes.md, and exactly one. usage (repository root): new-tests-registered.sh [commit]
set -uo pipefail
F=docs/write-surface-closure/test-changes.md; bad=0; n=0
section=$(sed -n '/^## 新增测试文件$/,$p' "$F")
for f in $(git diff --name-only --no-renames --diff-filter=A e225a67 "${1:-HEAD}" -- 'src/*test.mbt'); do
  n=$((n + 1)); rows=$(grep -cF "| \`$f\` |" <<<"$section")
  [ "$rows" = 1 ] || { echo "$f: $rows rows"; bad=$((bad + 1)); }
done
echo "test files added since e225a67: $n, without exactly one row: $bad"
exit $((bad > 0))
