#!/usr/bin/env bash
# acceptor's own B (7) variant: build the tree of <rev> from the clean clone, append variant.mbt.txt to
# src/runtime/controller.mbt, moon check native, commit, run the lane's trace.py unchanged.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
S=$S
REPO=$S/clone; REV=$1; OUT=$S/b7own/out-$2
W=$S/b7own/tree-$2; rm -rf "$W" "$OUT"; mkdir -p "$W" "$OUT"
git -C "$REPO" archive "$REV" | tar -x -C "$W"
cd "$W"
if [ "$2" != plain ]; then cat $S/b7own/${3:-variant.mbt.txt} >> src/runtime/controller.mbt; fi
moon check --target native > "$OUT/moon-check.txt" 2>&1 && echo "moon check exit=0" >> "$OUT/moon-check.txt" || { echo "moon check failed" >> "$OUT/moon-check.txt"; exit 1; }
git init -q . && git add -A && git -c user.name=acc -c user.email=acc@localhost commit -qm "acc $REV $2"
ARCH_DERIVE=docs/write-surface-closure/evidence/cycle-6/derive python3 -B docs/write-surface-closure/evidence/cycle-38/lane-b/b7/trace.py "$OUT" > "$OUT/run.txt"
