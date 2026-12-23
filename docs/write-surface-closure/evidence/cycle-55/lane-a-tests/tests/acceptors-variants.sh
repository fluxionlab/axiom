#!/usr/bin/env bash
# Runs the variants the two acceptors of cycle 55 wrote, in a clone, against the changed test files, native and js.
# usage: acceptors-variants.sh <repository> <commit> <empty directory to use> [name...]     (under the lock of the variants)
# a:<name> is one of lane-a-loan-acceptor/variants/my-variants.sh, b:<name> one of lane-b-savepoint-acceptor/variants/own.py.txt (its first word).
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3; shift 3
E=docs/write-surface-closure/evidence/cycle-55
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
python3 -I - > .git/a.py <<PY
import re
s = open('$E/lane-a-loan-acceptor/variants/my-variants.sh').read()
print(re.search(r"<<'PY'\n(.*?)\nPY\n", s, re.S).group(1))
PY
cp "$E/lane-b-savepoint-acceptor/variants/own.py.txt" .git/b.py
R=src/runtime/business_transaction
BT="${R}_cancelled_test.mbt ${R}_running_dispatch_test.mbt ${R}_running_read_test.mbt ${R}_savepoint_scope_test.mbt ${R}_scope_kept_test.mbt ${R}_scope_lifecycle_test.mbt ${R}_known_secrets_test.mbt"
[ $# -gt 0 ] || set -- $(python3 -I .git/a.py list | grep '^[ACD]' | sed 's/^/a:/') $(python3 -I .git/b.py list | sed 's/^/b:/')
for v in "$@"; do
  git checkout -q -- src
  case $v in
    a:*) python3 -I .git/a.py "${v#a:}" || exit 8 ;;
    b:*) python3 -I .git/b.py "$(python3 -I .git/b.py list | grep -E "^${v#b:}(-|$)")" || exit 8 ;;
  esac
  case $v in
    a:A*) files=src/computation_context_kept_test.mbt ;;
    a:C*) files="src/async_cleanup_admits_every_definition_test.mbt src/async_definition_registered_meanwhile_test.mbt" ;;
    a:D*) files="src/async_task_table_record_name_test.mbt src/async_task_table_name_of_a_dictionary_or_base_test.mbt" ;;
    b:A*) files=$BT ;;
    b:B*) files="src/driver/commit_answered_by_rollback_test.mbt src/driver/commit_answered_with_the_conflict_test.mbt" ;;
  esac
  for t in native js; do
    perl -e 'alarm 600; exec @ARGV' moon test --target $t $files > .git/out 2>&1
    echo "== $v $t: $(grep -aE '^Total|^Error|^Failed' .git/out | head -1)"
    grep -a '^\[fluxionlab.* failed' .git/out | sed -E 's/.*\("(.*)"\) failed.*/     ("\1") failed/' | sort | cut -c1-200
  done
done
