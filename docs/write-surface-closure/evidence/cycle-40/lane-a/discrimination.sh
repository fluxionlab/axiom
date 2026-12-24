#!/usr/bin/env bash
# M-05 step (5) (cycle 40, lane A): rerun of the three discriminating variants of src/runtime/test_writer_test.mbt
# (evidence/cycle-38/lane-a/discrimination.txt) after the method bodies were moved into TestWriter. Each variant is
# applied to the moved body in src/runtime/test_writer.mbt, the test is run on native and js, and the file is
# restored from git. Run from the repository root on a clean working tree.
# usage: bash docs/write-surface-closure/evidence/cycle-40/lane-a/discrimination.sh
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
F=src/runtime/test_writer.mbt
run() {
  for t in native js; do
    NODE_PATH="$PWD/node_modules" moon test --target $t src/runtime/test_writer_test.mbt 2>&1 \
      | grep -E 'failed:|Total tests' | sed "s#^#[$t] #; s#$PWD/##g"
  done
}
variant() { # $1 title, $2 python replacement (old, new) applied once to the TestWriter method named in $3
  echo "## mutation: $1"
  python3 -I - "$F" "$3" "$2" <<'EOF'
import sys, ast
path, name, pair = sys.argv[1], sys.argv[2], ast.literal_eval(sys.argv[3])
s = open(path).read()
d = s.index(f'pub async fn TestWriter::{name}(\n'); e = s.index('\n}\n', d)
body = s[d:e]
assert body.count(pair[0]) == 1, (name, pair[0])
open(path, 'w').write(s[:d] + body.replace(pair[0], pair[1]) + s[e:])
EOF
  git diff --stat -- "$F" | tail -1
  run
  git checkout -- "$F"
}
variant "update_fact writes an empty patch" "('      patch,\n      events,', '      Map([]),\n      events,')" update_fact
variant "delete_relation swaps source and target" "('      source_id,\n      target_id,\n      events,', '      target_id,\n      source_id,\n      events,')" delete_relation
variant "create_relation drops the properties" "('        properties,\n        events,', '        Map([]),\n        events,')" create_relation
echo "## restored"
git status --short -- "$F"
run
