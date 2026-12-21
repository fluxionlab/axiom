#!/usr/bin/env bash
# Review c32 trial, run from a tree whose src/ is 0a81e35 and whose docs/ is the commit under review.
# For each type: (1) every .mbti line naming it outside its own method/impl/struct lines (hand-out positions);
# (2) every public method of the type and the population row (section 3 or population-additions.md) whose symbol is that method.
set -u
P=docs/write-surface-closure/population.md; A=docs/write-surface-closure/population-additions.md
for T in "$@"; do
  echo "## $T"
  echo "### (1) .mbti lines naming $T, other than its own methods, impls and declaration"
  grep -nE "(^|[^A-Za-z0-9_])$T([^A-Za-z0-9_]|$)" src/pkg.generated.mbti src/*/pkg.generated.mbti \
    | grep -vE ":(pub (async )?fn $T::|pub (\([a-z]+\) )?struct $T |pub impl .* for $T\$)" || true
  echo "### (2) public methods of $T and their population rows"
  grep -hoE "^pub (async )?fn $T::[A-Za-z0-9_]+" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/^pub (async )?fn //' | sort -u | while read m; do
    r=$(grep -hE "^\| [A-Z]{2}-[0-9]+ \| [^|]+ \| \`$m\` \|" $P $A | awk -F'|' '{print $2"|"$7}' | sed -E 's/  +/ /g' | paste -sd';' -)
    echo "$m -> ${r:-NO ROW}"
  done
done
