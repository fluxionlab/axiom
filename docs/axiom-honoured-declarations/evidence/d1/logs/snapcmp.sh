#!/usr/bin/env bash
# Compare AXIOM_Q06_SNAPSHOT lines of two CI logs, per kind, in occurrence order (native, js).
# Exit 0 only if both kinds are present and byte-identical in both logs.
BASE="$1"; NEW="$2"; rc=0
for k in sqlite postgres; do
  b=$(grep -o "AXIOM_Q06_SNAPSHOT:$k=.*" "$BASE"); n=$(grep -o "AXIOM_Q06_SNAPSHOT:$k=.*" "$NEW")
  if [[ -n "$b" && "$b" == "$n" ]]; then echo "SNAPSHOT $k: identical ($(printf '%s\n' "$n" | wc -l | tr -d ' ') lines)"
  else echo "SNAPSHOT $k: DIFFERENT"; rc=1; fi
done
exit $rc
