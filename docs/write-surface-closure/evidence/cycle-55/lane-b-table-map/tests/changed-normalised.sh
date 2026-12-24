#!/usr/bin/env bash
# The declarations that differ after the rules of cycle-29/carry.py have taken the capability and the accessors out:
# what is left is changed in more than how it asks for the mapping.
# usage (repository root): bash changed-normalised.sh <commit> <commit> <empty scratch dir>
set -euo pipefail
X=docs/write-surface-closure/evidence W=$(mkdir -p "$3" && cd "$3" && pwd) here=$PWD
git init -q "$W/r"; cd "$W/r"; git config user.name x; git config user.email x@localhost
for c in "$1" "$2"; do
  (cd "$here" && python3 -B - "$c" "$W" <<P
import importlib.util, sys
s = importlib.util.spec_from_file_location('carry', '$X/cycle-29/carry.py'); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
print(m.materialise('.', sys.argv[1], sys.argv[2], 'full', [])[2].root)
P
) > "$W/root"
  rm -rf src docs; cp -R "$(cat "$W/root")/src" .; mkdir -p docs; cp -R "$here/docs/write-surface-closure" docs/ 2>/dev/null || true
  git add -A src docs/write-surface-closure/*.md; git commit -qm "$c" --allow-empty; git tag "t$c"
done
python3 -I "$here/$X/cycle-55/lane-b-half-write/tests/changed_declarations.py" "t$1" "t$2"
