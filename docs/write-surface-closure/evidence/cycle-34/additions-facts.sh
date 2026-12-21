#!/usr/bin/env bash
# Facts cited by the population-additions.md rows rewritten or added in M-03 step (4) batch B (cycle 34):
# HX-128-HX-130 (non-members, design contract 1 B (5) 「只因 B (5) 成行的行」) and HX-131 (N-48). One-off, not a gate.
# Run from the repository root on the step commit; section (0) runs the handle-base-set derivation on a scratch tree
# whose src/ is 0a81e35 (the tree its tables describe).
# usage: bash docs/write-surface-closure/evidence/cycle-34/additions-facts.sh > docs/write-surface-closure/evidence/cycle-34/additions-facts.txt
set -uo pipefail
run() { echo "\$ $*"; bash -c "$*"; echo "[exit $?]"; echo; }
NT="':!*_test.mbt' ':!*_wbtest.mbt'"
MBTI="src/pkg.generated.mbti src/*/pkg.generated.mbti"
D=docs/write-surface-closure/evidence/cycle-6/derive

echo "## commit"
run "git rev-parse --short HEAD; git diff --stat 49bba66 HEAD -- src README.mbt.md | tail -1; echo src-diff-vs-49bba66-done"

echo "## (0) handle base set on 0a81e35: the types in the three signatures"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git archive 0a81e35 src | tar -x -C "$tmp"; mkdir -p "$tmp/$D"; cp -R $D/. "$tmp/$D/"
( cd "$tmp" && git init -q . && git add -A && git -c user.name=p -c user.email=p@localhost commit -qm p )
run "cd $tmp && python3 -B $D/handle_types.py --derived | grep -nxE 'ExternalBlobReadError|ExternalBlobDescriptor|StorageError|Bytes|String|Controller|ERStorage' || echo none"

echo "## (1) HX-128-HX-130: the .mbti lines naming the three symbols"
run "grep -nE 'ExternalBlobReadError|read_external_blob' $MBTI"
run "awk '/^pub\(all\) suberror ExternalBlobReadError \{/,/^}/' src/storage/pkg.generated.mbti"

echo "## (2) HX-129, HX-130: method bodies, and every call in them that could write or mint"
run "awk '/^pub async fn ERStorage::read_external_blob\(/,/^}/{print FNR\": \"\$0}' src/storage/blob_store.mbt"
run "awk '/^pub async fn Controller::read_external_blob\(/,/^}/{print FNR\": \"\$0}' src/runtime/controller.mbt"
run "{ awk '/^pub async fn ERStorage::read_external_blob\(/,/^}/' src/storage/blob_store.mbt; awk '/^pub async fn Controller::read_external_blob\(/,/^}/' src/runtime/controller.mbt; } | grep -nE '\.put\(|\.delete\(|\.execute\(|\.query\(|_in_tx\(|Cap::mint|Scheduler|active_owner|ComputationHandle|ComputationOutput' || echo none"
run "git grep -n -E 'read_external_blob\(' HEAD -- 'src/*.mbt' $NT"

echo "## (3) HX-131: ManagedRuntime::settle_external_process"
run "grep -nE 'ManagedRuntime::settle_external_process|^pub async fn settle_external_process' src/pkg.generated.mbti"
run "awk '/^pub async fn ManagedRuntime::settle_external_process\(/,/^}/{print FNR\": \"\$0}' src/facade.mbt"
run "grep -nE '^using|^pub using|settle_external_process' src/facade.mbt | sed -n '1,20p'"
run "grep -E '^\| TR-019 \|' docs/write-surface-closure/population.md | cut -d'|' -f2-6"
run "grep -E '^\| \`TR-019\` \|' docs/write-surface-closure/population.md"
run "grep -cE 'ManagedRuntime::settle_external_process' $D/all-edges2.tsv $D/s5-edges.tsv; echo grep-count-done"
run "grep -nE '1017|one population member missing' docs/write-surface-closure/evidence/cycle-33/review-c32/03-using-call-census.txt"

echo "## (4) contract 1 B (5) name lookup (the name part of evidence/cycle-28/lane-a/06-new-pub-lines.sh) on the four names"
run "P=docs/write-surface-closure/population.md; A=docs/write-surface-closure/population-additions.md; for n in ExternalBlobReadError ERStorage::read_external_blob Controller::read_external_blob ManagedRuntime::settle_external_process; do r=\$(cat \$P \$A | grep -E '^\| [A-Z]{2}-[0-9]+ ' | awk -F'|' '{print \$2\"|\"\$4}' | grep -F \"\\\`\$n\\\`\" | cut -d' ' -f2 | paste -sd, -); echo \"\$n \${r:-MISSING}\"; done"
