#!/usr/bin/env bash
# One-off: contract 3 class B rule 5 (ManagedRuntime receivers) at M-05 step (1a) -- file list, preconditions,
# a trial of the rewritten forms on every M-05 call site, one positive control and three negative controls.
# usage (repository root): bash rule5-controls.sh <rev> <m05-sites.tsv at rev> <scratch-dir>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; SITES=$2; S=$3; E=$PWD/docs/write-surface-closure/evidence/cycle-38/lane-a
M='create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation'
echo "# rev $(git rev-parse --short $R); baseline e225a67"
echo "## rule 5 file list: files with a ManagedRuntime receiver among the compiler-reported M-05 call sites"
awk -F'\t' '$4=="ManagedRuntime"{print $1}' "$SITES" | sed 's#^src/README.mbt.md$#README.mbt.md#' | sort | uniq -c
awk -F'\t' '$4=="ManagedRuntime"{print $1}' "$SITES" | sed 's#^src/README.mbt.md$#README.mbt.md#' | sort -u > "$S/mr-files.txt"
python3 -I -c "
import re,sys; sys.path.insert(0,'$E')
src=open('$E/reverse.py').read(); m=re.search(r'MR_FILES = \{(.*?)\}', src, re.S)
print('\n'.join(sorted(re.findall(r\"'([^']+)'\", m.group(1)))))" > "$S/mr-const.txt"
diff "$S/mr-files.txt" "$S/mr-const.txt" && echo "MR_FILES in reverse.py equals the list: yes"
echo "## precondition 1: baseline test files containing .controller.<direct write>( (must not meet MR_FILES)"
git grep -lE "\.controller\.($M)\(" e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | sed 's/^e225a67://' | tee "$S/ctl-files.txt"
echo "intersection with MR_FILES: $(comm -12 "$S/mr-files.txt" <(sort "$S/ctl-files.txt") | wc -l | tr -d ' ')"
echo "## precondition 2: occurrences of the rewritten forms in the baseline tests and executable documents (0 expected)"
echo ".controller.test_writer( : $(git grep -c -F '.controller.test_writer(' e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | awk -F: '{n+=$NF} END{print n+0}')"
echo ".test_writer( : $(git grep -c -F '.test_writer(' e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | awk -F: '{n+=$NF} END{print n+0}')"
echo "test_support : $(git grep -c -F 'test_support' e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | awk -F: '{n+=$NF} END{print n+0}')"

echo "## trial: every M-05 call site outside README.mbt.md rewritten to the step (1b) forms (scratch export of $R)"
rm -rf "$S/trial" "$S/ref"; mkdir -p "$S/trial" "$S/ref"
git archive "$R" | tar -x -C "$S/trial"; git archive "$R" | tar -x -C "$S/ref"
python3 -I "$E/trial_rewrite.py" "$S/trial" "$SITES"
(cd "$S/trial" && moon fmt >/dev/null 2>&1; echo "moon fmt exit=$?")
for t in native js; do (cd "$S/trial" && moon check --deny-warn --target $t 2>&1 | tail -1; echo "moon check $t exit=${PIPESTATUS[0]}"); done
(cd "$S/trial" && python3 -I -c "
import glob, re
fs = [f for f in glob.glob('src/**/*.mbt', recursive=True) if f.endswith(('_test.mbt', '_wbtest.mbt'))]
t = ''.join(open(f).read() for f in fs)
a = len(re.findall(r'\.\s*test_writer\(\s*@test_support\.TestCap::mint\(\),?\s*\)', t))
b = len(re.findall(r'\.\s*controller\s*\.\s*test_writer\(\s*@test_support\.TestCap::mint\(\),?\s*\)', t))
print(f'occurrences of the rewritten forms in the trial tree (tests): all {a}, of which the ManagedRuntime form {b}')")
(cd "$S/trial" && git -c core.hooksPath=/dev/null init -q && git add -A && git -c user.email=x@x -c user.name=x commit -qm trial)
L=$(cd "$S/trial" && git ls-files '*_test.mbt' '*_wbtest.mbt' | while read f; do cmp -s "$f" "$S/ref/$f" || echo "$f"; done)
echo "test files changed by the trial rewrite and moon fmt: $(echo "$L" | grep -c .)"
echo "$L" > "$S/trial-files.txt"

compare() {  # $1 label, $2 reverse flag ('' for normal), $3 tree
  local T=$S/cmp-$1; rm -rf "$T"; cp -R "$3" "$T"
  (cd "$T" && python3 -I "$E/reverse.py" $2 $L && moon fmt >/dev/null 2>&1)
  # reference: the same files at $R reversed by rules 1-3 only (no TestWriter form there)
  local same=0 differ=0
  for f in $L; do
    if cmp -s "$T/$f" "$S/refrev/$f"; then same=$((same+1)); else differ=$((differ+1)); echo "  DIFFERS $f"; fi
  done
  echo "  [$1] identical to the reference: $same; differ: $differ"
}
rm -rf "$S/refrev"; cp -R "$S/ref" "$S/refrev"
(cd "$S/refrev" && python3 -I "$E/reverse.py" $L && moon fmt >/dev/null 2>&1)
echo "## reference: the same files at $R reversed by rules 1-3, and how they compare with the baseline"
b_same=0; b_diff=0; b_new=0
for f in $L; do
  if ! git cat-file -e e225a67:"$f" 2>/dev/null; then b_new=$((b_new+1)); echo "  NEW $f"; continue; fi
  if git show e225a67:"$f" | cmp -s - "$S/refrev/$f"; then b_same=$((b_same+1)); else b_diff=$((b_diff+1)); echo "  DIFFERS-FROM-BASELINE $f"; fi
done
echo "  reference vs e225a67: identical $b_same, differ $b_diff, new $b_new"
echo "## positive control: trial tree reversed by rules 1-5 (rule 5 only in MR_FILES)"
compare positive "" "$S/trial"
echo "## negative control 1: rule 5 left out (rule 4 alone is not injective on ManagedRuntime receivers)"
compare no-rule5 "--no-rule5" "$S/trial"
echo "## negative control 2: rule 5 applied in every file (the four baseline .controller.<M>( files break)"
compare rule5-everywhere "--rule5-everywhere" "$S/trial"
echo "## negative control 3: one changed argument in a ManagedRuntime call of the trial tree is detected"
rm -rf "$S/trial-mut"; cp -R "$S/trial" "$S/trial-mut"
F=src/v21_erase_subject_rsm_ep_test.mbt
python3 -I - "$S/trial-mut/$F" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
m = re.search(r'\.controller\s*\.test_writer\(@test_support\.TestCap::mint\(\)\)\s*\.\s*create_fact\(\s*"', s)
assert m, 'no ManagedRuntime-form create_fact call found'
k = m.end()
s = s[:k] + 'Mutated' + s[k:]
open(p, 'w').write(s)
print('  mutated: entity name of the first ManagedRuntime-form create_fact in', p.split('/trial-mut/')[1], 'prefixed with "Mutated"')
PY
compare mutated "" "$S/trial-mut"
