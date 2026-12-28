#!/usr/bin/env bash
# Negative compilation and internal-package import-boundary verifier.
# Every line under scripts/must-not-compile/src ending in `//! <codes>` must be
# rejected by the MoonBit compiler with those exact error codes, and no other
# line may produce a compiler error. Also verifies external modules cannot
# import fluxionlab/axiom/internal/{kernel,text,digest,calendar}.
set -euo pipefail

export PATH="$HOME/.moon/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

cd "$SCRIPT_DIR/must-not-compile"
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
        path = path.resolve().relative_to(pathlib.Path.cwd().resolve())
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

cd "$SCRIPT_DIR/must-not-import"
out=$(moon check --target wasm-gc 2>&1 || true)
for package in kernel text digest calendar; do
  if [[ "$out" != *"Cannot import internal package fluxionlab/axiom/internal/$package@"* ]]; then
    echo "error: external module was not blocked from importing fluxionlab/axiom/internal/$package" >&2
    printf '%s\n' "$out" >&2
    exit 1
  fi
done
echo "all 4 internal packages (kernel, text, digest, calendar) are blocked from external module import"
