#!/usr/bin/env bash
# The conditions of M-06 (design, section 7: the milestone row, and "量反映不了的完成条件"), one command each, on a revision.
# The red and green of H-3 need a build: h3-red-green.txt, from scripts/escape-proof.sh.
# usage (repository root, bash): completion.sh [rev]
R=${1:-HEAD}; D=docs/write-surface-closure; E=$D/evidence/cycle-55/lane-b-m06
echo "# $(git log -1 --format='%h %s' "$R")"
MB=$(git ls-tree -r --name-only "$R" -- src | grep -E '(^|/)pkg\.generated\.mbti$' | grep -v '^src/internal/')
n() { git grep -h -E "$1" "$R" -- $MB | wc -l | tr -d ' '; }
echo "(1) contract 1 B (2): lines in the $(echo "$MB" | wc -l | tr -d ' ') interface files that are not internal; beside it the same on e225a67"
for p in 'BusinessTransactionScope::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation|atomic_increment|atomic_compare_and_set)\(' \
         'StorageTransactionScope' 'run_in_storage_transaction' 'TransactionalAuditContext::(create_fact|create_facts_batch)\('; do
  printf '  %s\t%s\n' "$(n "$p") (e225a67: $(git grep -h -E "$p" e225a67 -- $(git ls-tree -r --name-only e225a67 -- src | grep -E '(^|/)pkg\.generated\.mbti$' | grep -v '^src/internal/') | wc -l | tr -d ' '))" "$p"
done
echo "(2) contract 3 C: class2-units-open, the rows of the table whose last column does not begin with 第"
git show "$R":$D/test-changes.md | awk -F'|' '/^### /{t=/M-06 的单元/} t && $2 ~ /^ M6-/ {a++; if ($(NF-1) !~ /^ 第/) o++;} END {print "  units "a", open "o+0}'
echo "  units with a decision written in the section of a step:"
git show "$R":$D/test-changes.md | awk -F'|' '/^### /{t=/M-06 第 \([0-9]\) 步/} t && match($2, /M6-[0-9][0-9]/) {u[substr($2, RSTART, RLENGTH)]=1} END {for (i in u) c++; print "  "c+0}'
echo "  lines of src/, tests included, that name the storage transaction scope:"
git grep -n -E 'run_in_storage_transaction|StorageTransactionScope' "$R" -- 'src/*.mbt' | wc -l | tr -d ' ' | sed 's/^/  /'
echo "(3) D-14: state without a writer, its comments and test names, in src/"
for p in tx_baseline_snapshots direct_events insert_clock_ms propagate_with_insert_clock tx_started_at_ms 'direct writes?'; do
  printf '  %s\t%s\n' "$(git grep -n -E "$p" "$R" -- src/runtime/business_transaction.mbt src/runtime/audit.mbt src/runtime/scheduler.mbt src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt | wc -l | tr -d ' ')" "$p"
done
git grep -n -E 'tx_baseline_snapshots|direct_events|insert_clock_ms|propagate_with_insert_clock|tx_started_at_ms' "$R" -- src | sed 's/^/  elsewhere or here: /'
echo "(4) the rows with step M-06 末: the three of STEP_OVERRIDE, and the three locked ones that had a premise"
python3 -B - <<'PY'
import re, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as d
want = sorted(k for k, v in d.STEP_OVERRIDE.items() if (v[0] if isinstance(v, tuple) else v) == 'M-06 末')
rows = {}
for l in open('docs/write-surface-closure/population.md', encoding='utf-8'):
    m = re.match(r'\| ([A-Z]{2}-\d+) \| \(', l)
    if m: rows[m.group(1)] = l.split(' | ')
want = sorted(set(want) | {'HX-058', 'HX-085', 'HX-086'})
for i in want: print('  %s\tclass written: %s\tstill with 前提: %s' % (i, '未归类' not in rows[i][5], '前提：' in rows[i][5]))
PY
echo "(5) contract 1 B (5): lines pub added since e225a67 without a row"
bash $D/evidence/cycle-28/lane-a/06-new-pub-lines.sh "$R" > /dev/stdout 2>&1 | grep -E 'added pub lines|MISSING|^# rev'
echo "  the script above takes no name from a line 'pub let'; the rows of those names:"
diff <(for f in $MB; do git show e225a67:"$f" 2>/dev/null; done | grep '^pub let' | sort) <(for f in $MB; do git show "$R":"$f"; done | grep '^pub let' | sort) | sed -n 's/^> pub let \([a-z_0-9]*\) .*/\1/p' | while read -r x; do
  printf '  %s\t%s\n' "$x" "$(grep -E '^\| [A-Z]{2}-[0-9]+ ' $D/population.md $D/population-additions.md | grep -F "| \`$x\` |" | grep -oE '[A-Z]{2}-[0-9]+' | head -1)"
done
