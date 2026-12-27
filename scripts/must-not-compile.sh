#!/usr/bin/env bash
# Checks what an application must not be able to write. Every line under scripts/must-not-compile
# that ends in `//! <codes>` has to be refused by the compiler with exactly these error codes, and no
# other line may be refused. A line that compiles after all, one refused for another reason and one
# refused unexpectedly are all told.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/must-not-compile"

out=$(moon check --target native --output-json 2>&1 || true)
printf '%s\n' "$out" | python3 -c '
import collections, json, pathlib, re, sys

root = pathlib.Path("src")
expected = {}
for path in sorted(root.rglob("*.mbt")):
    for number, line in enumerate(path.read_text().splitlines(), 1):
        mark = re.search(r"//! ([0-9 ]+)$", line)
        if mark:
            expected[(str(path), number)] = sorted(mark.group(1).split())

found = collections.defaultdict(list)
for line in sys.stdin:
    try:
        said = json.loads(line)
    except ValueError:
        continue
    if said.get("level") != "error":
        continue
    path = pathlib.Path(said["path"])
    try:
        path = path.resolve().relative_to(pathlib.Path.cwd())
    except ValueError:
        pass
    found[(str(path), int(said["loc"].split(":")[0]))].append(str(said["error_code"]))

wrong = 0
for at in sorted(set(expected) | set(found)):
    want, got = expected.get(at, []), sorted(found.get(at, []))
    if want != got:
        wrong += 1
        print(f"{at[0]}:{at[1]}: expected {want or 0}, the compiler said {got or 0}")
if not expected:
    sys.exit("no line is marked: nothing was checked")
if wrong:
    sys.exit(f"{wrong} of the lines do not do what they are marked with")
print(f"{len(expected)} lines are refused as marked, and no other")
'

# An import that is refused stops the whole module, so the ones that have to be are in a module of their own.
cd ../must-not-import
out=$(moon check --target wasm-gc 2>&1 || true)
for package in kernel plan; do
  if [[ "$out" != *"Cannot import internal package fluxionlab/axiom/internal/$package@"* ]]; then
    echo "error: a package of another module can import fluxionlab/axiom/internal/$package" >&2
    exit 1
  fi
done
echo "the packages under internal/ cannot be imported from another module"
