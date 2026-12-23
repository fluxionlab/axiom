#!/usr/bin/env bash
# What the rows changed by N-180 and by the deletion of declared_computation_id say, on a revision.
# usage (repository root, bash): n180.sh [rev]
R=${1:-HEAD}; echo "# $(git log -1 --format='%h %s' "$R")"
MB=$(git ls-tree -r --name-only "$R" -- src | grep -E '(^|/)pkg\.generated\.mbti$' | grep -v '^src/internal/')
echo "(1) in the $(echo "$MB" | wc -l | tr -d ' ') interface files that are not internal: lines, and the lines"
for p in 'notify_pii_erasure_hooks_in_tx' 'notify_pii_erasure_hooks_with_context_in_tx' 'fn declared_computation_id' 'ActionWriteContext::schedule_erase_subject' 'ComputationBinding::computation_id'; do
  echo "  $(git grep -h "$p" "$R" -- $MB | wc -l | tr -d ' ')  $p"; git grep -n "$p" "$R" -- $MB | sed 's/^/     /'
done
echo "(2) every line of src/ that names them, tests included"
git grep -n -E 'notify_pii_erasure_hooks|declared_computation_id' "$R" -- src | sed 's/^/  /'
echo "(3) the calls of on_erase_subject_with_context and on_erase_subject outside tests"
git grep -n -E '\.on_erase_subject(_with_context)?\(' "$R" -- 'src/*.mbt' ':!*test.mbt' | sed 's/^/  /'
echo "(4) calls of Cap::mint() outside tests, in how many files; the commits after fb0990e that change the number"
c() { git grep -n -E 'Cap::mint\(\)' "$1" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' '; }
echo "  fb0990e $(c fb0990e); $(git rev-parse --short "$R") $(c "$R") in $(git grep -l -E 'Cap::mint\(\)' "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l | tr -d ' ') files"
git log --reverse --no-merges --format=%h "fb0990e..$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | while read -r x; do
  a=$(c "$x^"); b=$(c "$x"); [ "$a" = "$b" ] || echo "  $x $a -> $b  $(git log -1 --format=%s "$x")"
done
