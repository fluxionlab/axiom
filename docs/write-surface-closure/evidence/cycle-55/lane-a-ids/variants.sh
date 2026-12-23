#!/usr/bin/env bash
# In a clone of the commit under test: apply each change, run the two test
# files, undo it. Prints the failing tests and the totals.
set -uo pipefail
C=src/core/compile.mbt O=src/core/open_schema.mbt
T1=src/core/computation_id_owner_test.mbt T2=src/computation_id_shared_test.mbt
run() {
  for t in native js; do for f in $T1 $T2; do
    echo "-- $t $f"
    moon test --target $t $f 2>&1 | grep -oE '\("[^"]*"\) failed|Total tests.*|Error: .*'
  done; done
  git checkout -q -- src
}
echo "== none"; run
echo "== the check of the computation ids removed"
python3 - "$C" <<'P'
import sys; p=sys.argv[1]; s=open(p).read(); a='if computation_ids.get(id) is Some(first) {'
assert s.count(a)==1; open(p,'w').write(s.replace(a,'if computation_ids.get(id) is Some(first) && false {'))
P
run
echo "== the check of the ids as written removed"
python3 - "$C" <<'P'
import sys; p=sys.argv[1]; s=open(p).read(); a='if seen_binding_ids.contains(b.id) {'
assert s.count(a)==1; open(p,'w').write(s.replace(a,'if seen_binding_ids.contains(b.id) && false {'))
P
run
echo "== the default id of a column spelt Record#column in the one place it is derived; the tests ask for that id and change in nothing else"
python3 - "$O" <<'P'
import sys; p=sys.argv[1]; s=open(p).read(); a='record + "." + property\n'
assert s.count(a)==1; open(p,'w').write(s.replace(a,'record + "#" + property\n'))
P
sed -i '' 's/"Acct\.name"/"Acct#name"/g; s/"Made\.p"/"Made#p"/g' $T1 $T2
run
