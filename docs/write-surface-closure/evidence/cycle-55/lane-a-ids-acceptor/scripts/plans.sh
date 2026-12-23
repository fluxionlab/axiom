#!/bin/bash
# The whole plan as data (not its explanation), of every schema the tests of all packages compile, before and after the second fix.
. /private/tmp/claude-501/s/189661908435/scratchpad/c55h-acceptor/env.sh
cd $R/plans
one() {
  python3 - <<'P'
p='src/core/compile.mbt'; s=open(p).read()
a='  { ..cached_draft, plan: compiled_plan, non_wildcard_interaction_subscribers, }\n'
assert s.count(a)==1
s=s.replace(a,'  println("PLAN " + Debug::to_repr((compiled_plan, non_wildcard_interaction_subscribers)).to_string().replace_all(old="\\n", new="|"))\n'+a)
open(p,'w').write(s)
P
  for p in src/core src/storage src/runtime src/computations src/async_computations src/migration src; do echo "TESTS $p"; NODE_PATH=$R/plans/node_modules moon test --target native $p 2>&1; done > $R/log/plans-$1.raw
  grep -aE '^TESTS|^Total|^Error|\) failed' $R/log/plans-$1.raw | cut -c1-250
  grep -aoE 'PLAN .*' $R/log/plans-$1.raw | shasum -a 256 -b >/dev/null
  grep -aoE 'PLAN .*' $R/log/plans-$1.raw | sort > $R/log/plans-$1.sorted; rm $R/log/plans-$1.raw
  echo "$1: plans $(wc -l < $R/log/plans-$1.sorted), distinct $(uniq $R/log/plans-$1.sorted | wc -l)"
  git checkout -q -- .
}
one before; git apply $R/fix2.patch; one after
uniq $R/log/plans-before.sorted > $R/log/pb; uniq $R/log/plans-after.sorted > $R/log/pa
cmp $R/log/plans-before.sorted $R/log/plans-after.sorted && echo "the two are the same, one by one"
echo "distinct only before: $(comm -23 $R/log/pb $R/log/pa | wc -l)  only after: $(comm -13 $R/log/pb $R/log/pa | wc -l)"
