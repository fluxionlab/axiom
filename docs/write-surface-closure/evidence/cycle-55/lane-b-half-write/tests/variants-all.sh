#!/usr/bin/env bash
# usage: variants-all.sh <repository> <commit> <empty directory to use> <output>     Four clones, under one lock.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo=$1 commit=$2 dir=$3 out=$4; mkdir -p "$dir"
names=($(cd "$repo" && python3 -B "$here/variant.py" list nRM)); [ $# -gt 4 ] && names=("${@:5}")
for i in 0 1 2 3; do
  mine=(); for j in "${!names[@]}"; do [ $((j % 4)) = $i ] && mine+=("${names[$j]}"); done
  [ ${#mine[@]} = 0 ] || bash "$here/variants.sh" "$repo" "$commit" "$dir/$i" "${mine[@]}" > "$dir/$i.txt" 2>&1 &
done
wait
{ echo "# variants-all.sh on $(git -C "$repo" rev-parse --short "$commit")"; cat "$dir"/[0-3].txt; } > "$out"
