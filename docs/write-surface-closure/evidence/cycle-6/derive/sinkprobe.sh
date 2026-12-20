#!/usr/bin/env bash
# One-off compiler probe for the population derivation of docs/write-surface-closure (M-02 step 1).
# Not a gate and not maintained. Run from the repository root:
#   bash <this file> <commit> <targets.tsv> > out.tsv
# targets.tsv: one line per declaration to probe: <path>\t<declaration line>\t<label>
# It clones the repository at <commit> into a fresh temporary directory (never touches the
# working tree), inserts `#deprecated("SINKPROBE <label>")` directly above each declaration line,
# runs `moon check --output-json` for native and js, and prints every resulting use site:
#   <target>\t<label>\t<path>:<line>:<col>
# The compiler resolves each use by type, so the output lists exactly the references to the probed
# declarations (calls and function values), in test and non-test files alike.
set -euo pipefail
commit="$1"; targets="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
work="$(mktemp -d "${TMPDIR:-/tmp}/sinkprobe.XXXXXX")"
git clone -q . "$work/repo"
git -C "$work/repo" checkout -q "$commit"
python3 - "$work/repo" "$targets" <<'PY'
import sys, collections, os
root, targets = sys.argv[1], sys.argv[2]
per = collections.defaultdict(list)
for line in open(targets, encoding='utf-8'):
    line = line.rstrip('\n')
    if not line or line.startswith('#'):
        continue
    path, ln, label = line.split('\t')
    per[path].append((int(ln), label))
for path, items in per.items():
    p = os.path.join(root, path)
    lines = open(p, encoding='utf-8').read().split('\n')
    for ln, label in sorted(items, reverse=True):
        lines.insert(ln - 1, f'#deprecated("SINKPROBE {label}")')
    open(p, 'w', encoding='utf-8').write('\n'.join(lines))
PY
for t in native js; do
  (cd "$work/repo" && moon check --target "$t" --output-json 2>&1 || true) | python3 -c '
import sys, json, os, collections, bisect
t = sys.argv[1]; root = os.path.realpath(sys.argv[2]) + "/"
ins = collections.defaultdict(list)
for line in open(sys.argv[3], encoding="utf-8"):
    line = line.rstrip("\n")
    if not line or line.startswith("#"): continue
    pth, ln, _ = line.split("\t")
    ins[pth].append(int(ln))
for k in ins: ins[k].sort()
def orig(pth, ln):
    # inserted lines sit at patched positions orig_decl + (number of earlier insertions)
    xs = ins.get(pth, [])
    shift = 0
    for i, d in enumerate(xs):
        if d + i < ln: shift = i + 1
    return ln - shift
for line in sys.stdin:
    line = line.strip()
    if not line.startswith("{"): continue
    try: d = json.loads(line)
    except Exception: continue
    msg = d.get("message", "")
    if d.get("$message_type") != "diagnostic": continue
    if "SINKPROBE " in msg:
        label = msg.split("SINKPROBE ", 1)[1]
        path = os.path.realpath(d["path"]).replace(root, "")
        ln, col = d["loc"].split("-")[0].split(":")
        print(f"{t}\t{label}\t{path}:{orig(path, int(ln))}:{col}")
    elif d.get("level") == "error":
        p = d.get("path", ""); lc = d.get("loc", "")
        print(t + "\tERROR\t" + p + ":" + lc + "\t" + msg[:120])
' "$t" "$work/repo" "$targets"
done | sort -u
rm -rf "$work"
