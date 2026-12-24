#!/usr/bin/env bash
# Whether the form for PostgreSQL alone compiles, and five rounds of the two files on SQLite.
# usage (under the lock of the variants): rounds.sh <repository> <directory to make its clone in>
set -u; L=$1; C=$2/more; E=$L/docs/write-surface-closure/evidence/cycle-55/lane-a-tests-r2/tests
git clone -q --shared $L $C; cd $C; ln -s $L/node_modules node_modules
# the functions of the script, without what it runs
apply() { git checkout -q -- src; python3 -I - $E/verify.py $1 <<'P'
import sys
src=open(sys.argv[1]).read(); db=sys.argv[2]; sys.argv=['v','.','HEAD','x','sqlite']
g={}; exec(src[:src.index('def calm(')],g); g['only'](db)
P
}
apply PostgreSQL; git diff --stat -- src
for t in native js; do echo "PostgreSQL only, $t:"; moon check --deny-warn --target $t src/runtime 2>&1 | tail -4; done
apply SQLite
for i in 1 2 3 4 5; do for t in native js; do for f in read dispatch; do
  echo "round $i $t running_$f: $(moon test --target $t src/runtime/business_transaction_running_${f}_test.mbt 2>&1 | grep ^Total)"; done; done; done
cd /; rm -rf $C
