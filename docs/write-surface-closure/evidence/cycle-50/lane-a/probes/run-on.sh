#!/usr/bin/env bash
# Runs one test file on one revision without changing the lane's worktree:
#   TMPDIR=<scratch dir> bash run-on.sh <revision> <file with tests> <path in the checkout> [target]
# The revision is checked out in a temporary worktree, the file is copied to
# <path in the checkout> and only that file is run. <revision> may be WORK: the
# lane's HEAD plus its uncommitted changes to tracked files.
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
rev="$1"; file="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; dest="$3"; target="${4:-native}"
wt="$(mktemp -d "${TMPDIR:?}/run-on.XXXXXX")"
checkout="$rev"; [ "$rev" = WORK ] && checkout=HEAD
git worktree add -q --detach "$wt/wt" "$checkout"
trap 'git worktree remove --force "$wt/wt"; rmdir "$wt"' EXIT
if [ "$rev" = WORK ]; then git diff HEAD --binary | (cd "$wt/wt" && git apply --allow-empty); fi
cp "$file" "$wt/wt/$dest"
cd "$wt/wt"
bash scripts/ensure-deps.sh >/dev/null 2>&1
echo "== $(basename "$file") on $rev ($(git rev-parse --short HEAD)) $target"
moon test --target "$target" "$dest" 2>&1 | sed "s#$wt/wt/##g"
