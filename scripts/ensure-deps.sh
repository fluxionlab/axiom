#!/usr/bin/env bash
set -euo pipefail

TARGET_ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1. Link read-only Node `pg` driver packages into local gitignored node_modules/ for `--target js` PostgreSQL tests.
INTERAQT_NM="${INTERAQT_NODE_MODULES:-/Users/camus/Work/interqat/interaqt/node_modules}"
if [[ ! -d "$TARGET_ROOT/node_modules/pg" ]]; then
  if [[ -d "$INTERAQT_NM/pg" ]]; then
    mkdir -p "$TARGET_ROOT/node_modules"
    for pkg in \
      pg pg-cloudflare pg-connection-string pg-int8 pg-pool pg-protocol pg-types pgpass \
      postgres-array postgres-bytea postgres-date postgres-interval split2 xtend \
      obuf packet-reader buffer-writer; do
      if [[ -d "$INTERAQT_NM/$pkg" ]]; then
        ln -sfn "$INTERAQT_NM/$pkg" "$TARGET_ROOT/node_modules/$pkg"
      fi
    done
  fi
fi

# 2. Ensure dedicated isolated PostgreSQL test container (127.0.0.1:55439) is running without touching host 5432.
bash "$SCRIPT_DIR/ensure-pg.sh"
