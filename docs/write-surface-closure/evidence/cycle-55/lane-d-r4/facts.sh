#!/usr/bin/env bash
# Writes the command output the rows of this step cite: owner-sites.txt, move-compare.txt, writer-facts.txt. One-off. usage (repository root): facts.sh
set -uo pipefail
C=docs/write-surface-closure/evidence; D=$C/cycle-55/lane-d-r4; N=87702f60; NT=(':!*_test.mbt' ':!*_wbtest.mbt')
{
echo "# owner sites of src/ of $N: section C of evidence/cycle-42/lane-a/f15_lists.sh, then the calls and the definition of Controller::rebuild_context, which sets the owner it is given (controller.mbt:1633), and of ComputationContext::lend, which keeps it"
bash $C/cycle-42/lane-a/f15_lists.sh $N 2>/dev/null | sed -n '/^## C\. /,/^count: /p'
git grep -nE '\.rebuild_context\(|fn Controller::rebuild_context|\] ComputationContext::lend\(' $N -- 'src/*.mbt' "${NT[@]}"
echo "# values made from another one by naming some fields (..x), all of non-test src/runtime; a computation's context is made so at protocol.mbt:275, :306, :632 and, from a call of new, at controller.mbt:1628 and scheduler.mbt:1696"
git grep -nE '\.\.[a-zA-Z_@]' $N -- 'src/runtime/*.mbt' "${NT[@]}" | grep -v '//'
echo "# protocol.mbt:632 and what it names"; git show $N:src/runtime/protocol.mbt | sed -n '631,637p'
echo "# how the owner given at these places is made"
git grep -nE 'ComputationOwner::(of_handle|of_sequence|\{)|owner_of_declared_sequence\(' $N -- 'src/*.mbt' "${NT[@]}"
git grep -nE '^ +(active_owner|owner)(~|=)' $N -- src/async_computations/engine.mbt src/computations/scoped_sequence.mbt src/migration/keyset_batch.mbt src/migration/recompute_executor.mbt
} > $D/owner-sites.txt
python3 -I $C/cycle-40/lane-a/move_compare.py 652d219 $N > $D/move-compare.txt 2>&1
{ echo; echo '# the changed lines of all seven, each kind counted'; grep -E '^[-+][^-+]' $D/move-compare.txt | sed -E 's/^([-+]) +/\1 /; s/::[a-z_]+\($/::<M>(/' | sort | uniq -c; } > $D/kinds; cat $D/kinds >> $D/move-compare.txt; rm $D/kinds
M=$(git ls-tree -r --name-only $N src | grep 'pkg.generated.mbti$' | grep -v '^src/internal/')
{
echo "# the test-support boundary on $N (evidence/cycle-38/lane-a/gates.txt, the section of that name)"
echo "## (i) src/internal/test_support/pkg.generated.mbti"; git show $N:src/internal/test_support/pkg.generated.mbti | grep -vE '^(//|$)'
echo "## (ii) TestWriter in src/runtime/pkg.generated.mbti"; git show $N:src/runtime/pkg.generated.mbti | grep -nE 'TestCap|TestWriter'
echo "## (iii) packages whose main import block names internal/test_support"
for p in $(git ls-tree -r --name-only $N src | grep 'moon.pkg$'); do git show "$N:$p" | awk -v p="$p" '/^import \{/{f=1; h=0} f&&/internal\/test_support"/{h=1} f&&/^\}/{if (h) print p, ($0 ~ /for "/ ? $0 : "main"); f=0}'; done
echo "## (iv) the non-internal .mbti ($(echo "$M" | wc -l | tr -d ' ')) that name TestCap or TestWriter"; for f in $M; do git show "$N:$f" | grep -cE 'TestCap|TestWriter' | sed "s|^|$f |"; done
echo "returns TestWriter:"; for f in $M; do git show "$N:$f" | grep -nE -- '-> *(@runtime\.)?TestWriter([^[:alnum:]_]|$)' | sed "s|^|$f:|"; done
echo "returns TestCap, or has a field of either type, or takes either inside a function type:"
for f in $M; do git show "$N:$f" | grep -nE -- '-> *(@test_support\.)?TestCap|^ +(mut )?[a-z_]+ *: .*(TestCap|TestWriter)|\([^()]*(TestCap|TestWriter)[^()]*\) *->.*->' | sed "s|^|$f:|"; done
echo "## (v) the seven signatures against those of Controller on 652d219, the receiver type dropped"
diff <(git show 652d219:src/runtime/pkg.generated.mbti | grep -E '^pub async fn Controller::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(' | sed 's/Controller:://' | sort) <(git show $N:src/runtime/pkg.generated.mbti | grep -E '^pub async fn TestWriter::' | sed 's/TestWriter:://' | sort) && echo identical
echo "## the storage of a controller is a private field (HX-127)"; git show $N:src/runtime/controller.mbt | sed -n '1157,1159p;1605,1610p'
echo "## callers of notify_before_commit_in_tx, and calls of before_commit"; git grep -nE 'notify_before_commit_in_tx\(|\.before_commit\(' $N -- 'src/*.mbt' "${NT[@]}"
} > $D/writer-facts.txt
