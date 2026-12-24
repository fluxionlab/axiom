#!/usr/bin/env bash
# One-off: contract 1 B (5). Every added '+pub' line of the non-internal .mbti files (rev vs e225a67) -> population
# row(s), searching population.md and population-additions.md. Name extraction is the one of
# evidence/cycle-26/review-c25/newpub.sh: methods (T::m), free functions and generic functions (fn[T] name).
# Usage (repository root): bash 03-new-pub-lines.sh [rev]   (default HEAD)
R=${1:-HEAD}
P=docs/write-surface-closure/population.md; A=docs/write-surface-closure/population-additions.md
echo "# rev $(git rev-parse --short $R)"
M=$(git ls-tree -r --name-only $R -- src | grep -E '(^|/)pkg\.generated\.mbti$' | grep -v '^src/internal/')
echo "non-internal .mbti files: $(echo "$M" | wc -l | tr -d ' ')"
T=$(mktemp)
for f in $M; do
  diff <(git show e225a67:"$f" 2>/dev/null) <(git show $R:"$f") | grep '^> ' | sed 's/^> //'
done > "$T"
echo "added lines: $(wc -l < "$T" | tr -d ' ')"
echo "## added lines that are not 'pub' (printed for inspection)"; grep -vE '^pub ' "$T"
grep -E '^pub ' "$T" > "$T.pub"
echo "## added pub lines: $(wc -l < "$T.pub" | tr -d ' ')"
sed -E 's/^pub (async )?fn(\[[^]]*\])? ([[:alnum:]_]+(::[[:alnum:]_]+)?)\(.*/\3/' "$T.pub" | while read n; do
  r=$(cat "$P" "$A" | grep -E '^\| [A-Z]{2}-[0-9]+ ' | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -)
  echo "$n ${r:-MISSING}"
done
rm -f "$T" "$T.pub"
