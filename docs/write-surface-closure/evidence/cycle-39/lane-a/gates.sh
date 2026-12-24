#!/usr/bin/env bash
# M-05 step (1b) gates (cycle 39, lane A): evidence/cycle-38/lane-a/gates.sh with the dispatch commit as the base,
# the class-B reverse compare replaced by rev_compare.py (rules 1-5) and the outsider checks added. Run from the repository
# root on a clean working tree whose HEAD has the same src/ and README.mbt.md as the step commit. Each command is
# echoed with its exit. Temporary files go under <scratch-dir> (TMPDIR is pointed there for the reused scripts).
# usage: bash docs/write-surface-closure/evidence/cycle-39/lane-a/gates.sh <step-commit> <scratch-dir>
# (<scratch-dir> must be an absolute path: the outsider copy below builds its workspace under it)
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; S=$2; E=docs/write-surface-closure/evidence; B=d2fef42
mkdir -p "$S/tmp"; export TMPDIR="$S/tmp"
run() { echo "\$ $1"; bash -c "$1"; echo "[exit $?]"; echo; }
M='$(ls src/pkg.generated.mbti src/*/pkg.generated.mbti)'
echo "## commit"
run "git rev-parse --short HEAD; git rev-parse --short $R; git diff --stat $R HEAD -- src README.mbt.md; echo src-and-readme-diff-vs-step-done"
run "git diff --stat $B $R -- src README.mbt.md"
echo "## interface hygiene: moon info && moon fmt leave the tree unchanged"
run "moon info >/dev/null 2>&1 && moon fmt >/dev/null 2>&1; echo moon-exit=\$?; git status --short -- src README.mbt.md; echo status-done"
echo "## .mbti lines changed since the dispatch commit $B"
run "git diff $B $R -- 'src/*pkg.generated.mbti' 'src/pkg.generated.mbti' 'src/*/*/pkg.generated.mbti' | grep -E '^([-+][^-+]|\\+\\+\\+ )'"
echo "## test-support boundary (contract 1 B (5) rows of the test-support entry; D-07)"
echo "### (i) the capability package is under internal/ and exposes only the abstract TestCap and TestCap::mint (R-01)"
run "git ls-files src/internal/test_support; cat src/internal/test_support/pkg.generated.mbti | grep -vE '^(//|\$)'"
echo "### (ii) the acquiring signature carries @test_support.TestCap (B (3)); TestWriter is abstract"
run "grep -nE 'test_writer|^type TestWriter|^pub.*TestWriter' src/runtime/pkg.generated.mbti"
run "echo acquirer-lines-without-TestCap=\$(grep -nE 'Controller::test_writer' src/runtime/pkg.generated.mbti | grep -vc '@test_support\\.TestCap')"
echo "### (iii) imports of internal/test_support: only runtime in its main import block (B (6)); other packages only in for \"test\" / \"wbtest\""
cat > $S/imports.py <<'EOF'
import glob, re
for p in sorted(glob.glob('src/**/moon.pkg', recursive=True)):
    s = open(p).read()
    for m in re.finditer(r'import \{\n((?:[^}\n]*\n)*?)\}( for "(\w+)")?', s):
        if 'internal/test_support' in m.group(1):
            print(p, 'block:', m.group(3) or 'main')
EOF
run "python3 -I $S/imports.py; echo main-blocks-outside-runtime=\$(python3 -I $S/imports.py | grep 'block: main' | grep -vc '^src/runtime/moon.pkg')"
run "grep -l 'internal/test_support' $M"
echo "### (iv) B (4) leak forms for TestCap and TestWriter in the non-internal .mbti (each 0, except the one acquirer returning TestWriter)"
run "echo returns-TestCap=\$(grep -cE -- '-> *(@test_support\\.)?TestCap([^[:alnum:]_]|\$)' $M | awk -F: '{n+=\$NF} END{print n+0}')"
run "echo field-typed=\$(grep -hE '^[[:space:]]+(mut )?[[:alnum:]_]+ *: .*(TestCap|TestWriter)' $M | wc -l | tr -d ' ')"
run "echo inside-function-type=\$(grep -hE 'TestCap|TestWriter' $M | sed -E 's/^pub (async )?fn [^(]+\\(//' | grep -cE '\\([^()]*(TestCap|TestWriter)[^()]*\\) *(async )?->|async \\([^()]*(TestCap|TestWriter)')"
run "echo in-open-trait=\$(awk '/^pub\\(open\\) trait/{f=1} f&&/^}/{f=0} f&&/TestCap|TestWriter/{print}' $M | wc -l | tr -d ' ')"
run "echo using-or-reexport=\$(grep -hE 'using' $M | grep -cE 'test_support|TestCap|TestWriter')"
run "echo returns-TestWriter=\$(grep -hE -- '-> *(@runtime\\.)?TestWriter([^[:alnum:]_]|\$)' $M | wc -l | tr -d ' '); grep -nE -- '-> *(@runtime\\.)?TestWriter([^[:alnum:]_]|\$)' $M"
run "echo other-mentions-outside-runtime=\$(grep -lE 'TestCap|TestWriter' $M | grep -vc '^src/runtime/')"
echo "### (v) every TestWriter method has the same name and parameters as the Controller direct write (lines equal after dropping the receiver type)"
run "diff <(grep -E '^pub async fn Controller::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\\(' src/runtime/pkg.generated.mbti | sed 's/Controller:://' | sort) <(grep -E '^pub async fn TestWriter::' src/runtime/pkg.generated.mbti | sed 's/TestWriter:://' | sort) && echo identical-7"
echo "### (vi) method bodies only forward: the non-blank, non-comment body lines of the eight functions"
run "awk '/^pub (async )?fn /{f=1; n=\$0} f&&/^\\) .*\\{\$|^\\) -> .*\\{\$/{b=1; next} b&&/^\\}/{b=0; f=0} b{print FILENAME\":\"FNR\": \"\$0}' src/runtime/test_writer.mbt"
echo "## D-02 leak forms and Cap shapes for @kernel.Cap (unchanged by this step)"
run "bash $E/cycle-27/acceptance/mbti_checks.sh \$PWD $R"
run "bash $E/cycle-25/gate/02-mbti-leak-checks.sh"
echo "## contract 1 B (5): every pub line added since e225a67 has a population row"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -cE ' MISSING\$'; bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | sed -n '1,4p'"
run "bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R | grep -E '^(Controller::test_writer|TestWriter::)'"
echo "## contract 3 class B with rules 1-5 and the screening table: see rev_compare.py / rev-compare.txt (run separately)"
echo "## ungated storage symbols (contract 1 B (2)(3), M-03) and outsider attacks (contract 1 A (1)-(3), test-support boundary)"
run "bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R | tail -1"
# evidence/cycle-34/outsider.py hard-codes its workspace under the cycle-34 role's scratch subdirectory; it is run from
# a copy whose only change is that path, pointed under <scratch-dir>.
sed "s#/private/tmp/claude-501/s/189661908435/scratchpad/c34-outsider/#$S/c34-outsider/#" $E/cycle-34/outsider.py > "$S/outsider-c34.py"
run "diff $E/cycle-34/outsider.py $S/outsider-c34.py | grep -c '^[<>]'"
for t in native js; do
  run "python3 -B $S/outsider-c34.py $R $t 2>&1 | tail -2"
  run "python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py \$PWD $R $t $S/outsider-ts-$t 2>&1 | tail -6"
done
echo "## population.md unchanged by this lane"
run "git diff --stat $B HEAD -- docs/write-surface-closure/population.md; echo population-diff-done"
