#!/usr/bin/env bash
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-34/acceptor/m04-initial.sh
# M-04 progress measure ungated-plumbing(down) on the current tree: distinct symbols of the appendix H rows with
# disposition 加闸 that do not land in M-03 (M-03 set: SW-001..SW-044, HX-043, HX-053/HX-127, HX-054, HX-055, HX-116,
# HX-118, HX-119), each looked up in the nine .mbti files; a symbol counts while any of its signature lines lacks @kernel.Cap.
# Only symbols written `Type::name` are looked up; a field (`Controller.storage`) or a free function (`with_transaction`) prints
# `absent`. All 17 symbols of the M-04 set are `Type::name`. M03_EXCLUDE=none lifts the exclusion (trial run on the already
# gated M-03 symbols: the `Type::name` ones must print `gated`).
T=$(mktemp); trap 'rm -f "$T"' EXIT
P=docs/write-surface-closure/population.md
M03='^(SW-0([0-3][0-9]|4[0-4])|HX-043|HX-053|HX-054|HX-055|HX-116|HX-118|HX-119)$'
[ "${M03_EXCLUDE:-}" = none ] && M03='^$'
grep -E '^\| `[A-Z]{2}-[0-9]+` \|' $P | awk -F' \\| ' '$3=="加闸"{gsub(/[|` ]/,"",$1); print $1}' | grep -vE "$M03" | while read id; do
  sym=$(grep -E "^\| $id \|" $P | awk -F' \\| ' '{print $3}' | tr -d '`' | sed -E 's/^定属主位置（(.*)）$/\1/')
  echo "$id	$sym"
done > "$T"
n=0; total=0
for sym in $(cut -f2 "$T" | sort -u); do
  typ=${sym%%::*}; name=${sym##*::}
  lines=$(grep -hnE "^pub (async )?fn(\[[^]]*\])? ${typ}::${name}\(" src/pkg.generated.mbti src/*/pkg.generated.mbti)
  ids=$(awk -F'\t' -v s="$sym" '$2==s{print $1}' "$T" | paste -sd, -)
  if [ -z "$lines" ]; then st="absent"; elif echo "$lines" | grep -qv '@kernel\.Cap'; then st="ungated"; n=$((n+1)); else st="gated"; fi
  total=$((total+1)); echo "$sym ($ids): $st"
done
echo "distinct symbols $total; ungated $n"
