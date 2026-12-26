#!/usr/bin/env bash
# Writes down how many statements each of the things in src/internal/examples/counted takes now. The tests
# there say that it is the same for one row as for a hundred and fifty; how many it is, they do not say.
#
#   bash scripts/statement-counts.sh      # needs the test database of ensure-pg.sh, or AXIOM_PG_URL
set -euo pipefail
cd "$(dirname "$0")/.."
export AXIOM_PG_URL="${AXIOM_PG_URL:-postgresql://axiom:axiom@127.0.0.1:55439/axiom_default}" AXIOM_COUNTS=1
said=$(mktemp)
trap 'rm -f "$said"' EXIT
moon test --target native src/internal/examples/counted > "$said" || { tail -40 "$said"; exit 1; }
python3 - "$said" > src/internal/examples/counted/COUNTS.md <<'PY'
import sys

rows, order = {}, []
for line in open(sys.argv[1]):
    if line.startswith("COUNT|"):
        _, what, on, total, kinds, begun, more = line.rstrip("\n").split("|")
        if what not in rows:
            rows[what] = {}
            order.append(what)
        rows[what][on] = f"{total} ({kinds.replace(' ', '/')}" + (f"; {begun} transactions)" if int(begun) > 1 else ")") + (f", every further thousand {more}" if int(more) else "")
print("# How many statements it takes\n")
print("Written by `scripts/statement-counts.sh`; nothing is compared with it. In brackets: beginning and end of a")
print("transaction, ids drawn, locks, reads, writes, the record of what was done. The same for 1, 20 and 150 rows.\n")
print("| What is done | PostgreSQL | SQLite |\n|---|---|---|")
for what in sorted(order):
    print(f"| {what} | {rows[what].get('PostgreSQL', '')} | {rows[what].get('SQLite', '')} |")
PY
echo "written: src/internal/examples/counted/COUNTS.md"
