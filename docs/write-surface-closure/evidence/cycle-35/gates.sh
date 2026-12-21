#!/usr/bin/env bash
# M-04 step (1) gates on the step commit (cycle 35). Run from the repository root on a clean working tree whose HEAD
# is (a descendant of) the step commit with the same src/ and README.mbt.md. Each command is echoed with its exit.
# Temporary files go under <scratch-dir> (TMPDIR is pointed there, so the mktemp of the reused scripts lands there too).
# usage: bash docs/write-surface-closure/evidence/cycle-35/gates.sh <step-commit> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; S=$2; E=docs/write-surface-closure/evidence
mkdir -p "$S/tmp"; export TMPDIR="$S/tmp"
run() { echo "\$ $1"; bash -c "$1"; echo "[exit $?]"; echo; }
echo "## commit"
run "git rev-parse --short HEAD; git rev-parse --short $R; git diff --stat $R HEAD -- src README.mbt.md; echo src-and-readme-diff-vs-step-done"
run "git diff --stat 777da16 $R -- src README.mbt.md | tail -1"
echo "## interface hygiene: moon info && moon fmt leave the tree unchanged"
run "moon info >/dev/null 2>&1 && moon fmt >/dev/null 2>&1; echo moon-exit=\$?; git status --short -- src README.mbt.md; echo status-done"
echo "## the twelve symbols of this step: every signature line in the nine non-internal .mbti carries @kernel.Cap (contract 1 B (3))"
run "grep -hnE '^pub (async )?fn(\\[[^]]*\\])? (Controller::(run_in_retryable_framework_transaction|propagate_mutations_in_tx|propagate_mutations_with_phase1_in_tx|notify_before_commit_in_tx|claim_idempotency_in_tx|finish_idempotency_in_tx)|Scheduler::(new|new_with_schema|initialize_all_with_async_hooks|initialize_all|propagate_with_async_hooks|propagate))\\(' src/pkg.generated.mbti src/*/pkg.generated.mbti | tee $S/twelve.txt; echo lines=\$(wc -l < $S/twelve.txt); echo without-cap=\$(grep -vc '@kernel\\.Cap' $S/twelve.txt)"
run "git diff 777da16 $R -- 'src/*pkg.generated.mbti' 'src/pkg.generated.mbti' | grep -E '^[-+][^-+]' | sed -E 's/\\(.*//' | sort | uniq -c"
echo "## progress measure ungated-plumbing (5 expected; trial run with M03_EXCLUDE=none: the Type::name M-03 symbols print gated)"
run "bash $E/cycle-34/acceptor/m04-initial.sh"
run "M03_EXCLUDE=none bash $E/cycle-34/acceptor/m04-initial.sh | grep -cE ': gated\$'; M03_EXCLUDE=none bash $E/cycle-34/acceptor/m04-initial.sh | tail -1"
echo "## .mbti: Controller::atomic_*, BusinessTransactionScope::atomic_*, set_blob_store (0 expected)"
run "grep -nE 'Controller::atomic_|BusinessTransactionScope::atomic_|set_blob_store' src/pkg.generated.mbti src/*/pkg.generated.mbti | wc -l"
echo "## src/internal/kernel public face (only Cap and Cap::mint)"
run "cat src/internal/kernel/pkg.generated.mbti"
echo "## D-02 leak forms and Cap shapes (contract 1 B (4))"
run "bash $E/cycle-27/acceptance/mbti_checks.sh \$PWD $R"
run "bash $E/cycle-25/gate/02-mbti-leak-checks.sh"
echo "## M-03 progress measure: ungated storage symbols (0 expected)"
run "bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R"
echo "## D-20 (i): the read-only entry and its error type"
run "grep -nE 'read_external_blob|suberror ExternalBlobReadError|type ExternalBlobReadError' src/pkg.generated.mbti src/*/pkg.generated.mbti"
echo "## contract 1 B (5): every pub line added since e225a67 has a population row"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -cE ' MISSING\$'; bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | sed -n '1,4p'"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -E '^(Scheduler::|Controller::(run_in_retryable|[a-z0-9_]*_in_tx))'; echo rows=\$(bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -cE '^(Scheduler::|Controller::(run_in_retryable|[a-z0-9_]*_in_tx))')"
echo "## contract 1 B (7), third clause: kernel.Cap in non-test, non-internal source is a parameter declaration or a call argument"
cat > $S/capforms.sh <<'EOF'
F=$(git ls-files 'src/*.mbt' | grep -vE '_(wb)?test\.mbt$' | grep -v '^src/internal/')
grep -nE 'kernel\.Cap' $F > "$1"
echo "total: $(wc -l < "$1")"
echo "parameter declarations '_cap : @kernel.Cap,' : $(grep -cE ':[[:space:]]*_cap : @kernel\.Cap,$' "$1")"
echo "call arguments '@kernel.Cap::mint()' : $(grep -cE '@kernel\.Cap::mint\(\)' "$1")"
echo "neither (must be 0): $(grep -vE ':[[:space:]]*_cap : @kernel\.Cap,$' "$1" | grep -vcE '@kernel\.Cap::mint\(\)')"
echo "mint not directly a call argument (must be 0): $(grep -E '@kernel\.Cap::mint\(\)' "$1" | grep -vcE '(\(|, |:[[:space:]]+)@kernel\.Cap::mint\(\)(,|\))')"
echo "mint sites by package:"; grep -E '@kernel\.Cap::mint\(\)' "$1" | cut -d: -f1 | sed -E 's#^src/([^/]+)/.*#\1#; s#^src/[^/]+\.mbt$#root#' | sort | uniq -c
EOF
run "bash $S/capforms.sh $S/cap-lines.txt"
run "git stash list >/dev/null; git show 777da16:src/runtime/scheduler.mbt >/dev/null && echo base-readable"
echo "## contract 3 class B: reverse compare of the tests and executable documents changed since e225a67"
run "bash $E/cycle-27/gate/05-reverse-compare.sh $R $S/rev > $S/rev.txt 2>&1; echo script-exit=\$?; grep -E '^(# rev|occurrences|files changed|moon fmt|identical|DIFFERS|NEW|same|DIFFERENT)' $S/rev.txt"
run "diff <(sed 's/[0-9a-f]\\{7\\}/REV/g' $S/rev.txt) <(sed 's/[0-9a-f]\\{7\\}/REV/g' $E/cycle-28/lane-a/05-reverse-compare.txt); echo whole-output-compared-with-cycle-28-lane-a-a23bfa2"
run "git diff --name-only 777da16 $R -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'"
echo "## population.md only through the generator (unchanged by this step)"
run "git diff --stat 777da16 HEAD -- docs/write-surface-closure/population.md docs/write-surface-closure/population-additions.md docs/write-surface-closure/evidence/cycle-6; echo population-diff-done"
run "bash $E/cycle-30/regen.sh $R $S/regen; cat $S/regen/check.txt | head -4"
echo "## contract 1 B (2)(3)(3a) on the rows landed at M-03 (b23.py over a fresh carry run against the step commit)"
run "rm -rf $S/cb; python3 -I $E/cycle-29/carry.py --pop $R:docs/write-surface-closure/population.md --base 0a81e35 --bases $E/cycle-34/bases.tsv --target $R --work $S/cb/work --out $S/cb/out > /dev/null; grep -E '^(target:|rows 416:)' $S/cb/out/summary.txt"
run "python3 -B $E/cycle-34/b23.py $S/cb/out/rows.tsv > $S/b23.txt; echo b23-exit=\$?; grep -cE '	OK\$' $S/b23.txt; grep -E 'FAIL' $S/b23.txt | head; tail -12 $S/b23.txt"
