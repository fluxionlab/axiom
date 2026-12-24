#!/usr/bin/env bash
# Contract 1 B (5) trial: every '+pub' line of the non-internal .mbti diff (tree vs e225a67) -> population row(s),
# searching population.md and population-additions.md. Name extraction handles methods (T::m), free functions and
# generic functions (fn[T] name). usage: newpub.sh <tree> <e225-dir> <population.md> <population-additions.md>
T=$1; B=$2; P=$3; A=$4
cd "$T"
for f in src/pkg.generated.mbti $(ls src/*/pkg.generated.mbti | grep -v '^src/internal/'); do diff "$B/$f" "$f" | grep '^> ' | sed 's/^> //'; done | grep -E '^pub ' > /tmp/newpub.$$
echo "added pub lines: $(wc -l < /tmp/newpub.$$)"
sed -E 's/^pub (async )?fn(\[[^]]*\])? ([[:alnum:]_]+(::[[:alnum:]_]+)?)\(.*/\3/' /tmp/newpub.$$ | while read n; do
  r=$(cat "$P" "$A" 2>/dev/null | grep -E '^\| [A-Z]{2}-[0-9]+ ' | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -)
  echo "$n ${r:-MISSING}"; done
rm -f /tmp/newpub.$$
