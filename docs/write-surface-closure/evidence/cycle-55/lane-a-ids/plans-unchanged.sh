#!/usr/bin/env bash
# In a clone: print every plan that the tests of src/core, src/ and src/storage
# compile, before and after the change, and compare the two sets.
# Usage: plans-unchanged.sh <before> <patch> <scratch directory>
set -uo pipefail
before=$1 patch=$2 out=$3
one() {
  rm -f src/core/plan_node_identity_test.mbt   # its schemas are the ones that change
  python3 - <<'P'
p='src/core/compile.mbt'; s=open(p).read()
a='  { ..cached_draft, plan: compiled_plan, non_wildcard_interaction_subscribers, }\n'
assert s.count(a)==1
s=s.replace(a,'  println("PLAN " + compiled_plan.explain().replace_all(old="\\n", new="|") + Debug::to_repr(non_wildcard_interaction_subscribers).to_string().replace_all(old="\\n", new="|"))\n'+a)
open(p,'w').write(s)
P
  for p in src/core src/storage src; do moon test --target native $p 2>&1; done | grep -aoE '^PLAN .*|Total tests.*|^Error.*' > "$out/$1"
  grep -aE "^Total|^Error" "$out/$1"
  grep -a '^PLAN' "$out/$1" | sort > "$out/$1.sorted"
  echo "$1: plans $(wc -l < "$out/$1.sorted"), distinct $(sort -u "$out/$1.sorted" | wc -l)"
  git checkout -q -- .
}
git checkout -q "$before"; one before
git apply "$patch"; one after
cmp "$out/before.sorted" "$out/after.sorted" && echo "the two are the same"
