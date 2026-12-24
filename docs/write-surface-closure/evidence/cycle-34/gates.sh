#!/usr/bin/env bash
# M-03 end gates on the step commit (cycle 34, M-03 step (4) batch B). Run from the repository root on a clean working
# tree whose HEAD is the step commit (src/ and README.mbt.md identical to 49bba66). Each command is echoed with its exit.
# usage: bash docs/write-surface-closure/evidence/cycle-34/gates.sh <step-commit> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; S=$2; E=docs/write-surface-closure/evidence
mkdir -p "$S"
run() { echo "\$ $1"; bash -c "$1"; echo "[exit $?]"; echo; }
echo "## commit"
run "git rev-parse --short HEAD; git rev-parse --short $R; git diff --stat 49bba66 $R -- src README.mbt.md; echo src-and-readme-diff-vs-49bba66-done"
echo "## interface hygiene: moon info && moon fmt leave the tree unchanged"
run "moon info >/dev/null 2>&1 && moon fmt >/dev/null 2>&1; echo moon-exit=\$?; git status --short -- src README.mbt.md; echo status-done"
echo "## .mbti: Controller::atomic_*, BusinessTransactionScope::atomic_*, set_blob_store (0 expected)"
run "grep -nE 'Controller::atomic_|BusinessTransactionScope::atomic_|set_blob_store' src/pkg.generated.mbti src/*/pkg.generated.mbti | wc -l"
echo "## src/internal/kernel public face (only Cap and Cap::mint) and its package file"
run "cat src/internal/kernel/pkg.generated.mbti; cat src/internal/kernel/moon.pkg"
echo "## D-02 leak forms and Cap shapes (contract 1 B (4)); gating lines of D-03 / D-15"
run "bash $E/cycle-27/acceptance/mbti_checks.sh \$PWD $R"
run "bash $E/cycle-25/gate/02-mbti-leak-checks.sh"
echo "## progress measure of M-03 steps (1)-(3): ungated storage symbols (0 expected)"
run "bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R"
echo "## D-20 (i): the read-only entry and its error type"
run "grep -nE 'read_external_blob|suberror ExternalBlobReadError|type ExternalBlobReadError' src/pkg.generated.mbti src/*/pkg.generated.mbti"
echo "## contract 1 B (5): every pub line added since e225a67 has a population row"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -cE ' MISSING\$'; bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | sed -n '1,4p'"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -E '^[^#].* (HX-1(2[0-9]|3[01])|MISSING)'"
echo "## contract 3 class B: reverse compare of the tests and executable documents changed since e225a67"
run "bash $E/cycle-27/gate/05-reverse-compare.sh $R $S/rev > $S/rev.txt 2>&1; echo script-exit=\$?; grep -E '^(# rev|occurrences|files changed|moon fmt|identical|DIFFERS|NEW|same|DIFFERENT)' $S/rev.txt"
run "diff <(sed 's/[0-9a-f]\\{7\\}/REV/g' $S/rev.txt) <(sed 's/[0-9a-f]\\{7\\}/REV/g' $E/cycle-28/lane-a/05-reverse-compare.txt); echo whole-output-compared-with-cycle-28-lane-a-a23bfa2"

