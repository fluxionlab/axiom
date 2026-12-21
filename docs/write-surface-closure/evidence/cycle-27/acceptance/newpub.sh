#!/usr/bin/env bash
# B(5): every added `pub` line in the nine non-internal .mbti (vs e225a67) maps to a row in population.md or population-additions.md
set -u
REPO="$1"; H="$2"; B=e225a67
cd "$REPO"
P1=docs/write-surface-closure/population.md; P2=docs/write-surface-closure/population-additions.md
git diff "$B" "$H" -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti ':!src/internal/**' | grep -E '^\+pub' | sed 's/^+//' | while IFS= read -r l; do
  n=$(perl -ne 'if (/^pub(?:\([a-z]+\))? (?:async )?fn(?:\[[^\]]*\])? ([A-Za-z_0-9]+(?:::[A-Za-z_0-9]+)?)\s*(?:\[[^\]]*\])?\(/) {print $1} elsif (/^pub(?:\([a-z]+\))? (?:struct|enum|type|trait|suberror|let|const) ([A-Za-z_0-9]+)/) {print $1}' <<<"$l")
  if [ -z "$n" ]; then echo "NONAME | $l"; continue; fi
  rows=$( (git show "$H:$P1"; git show "$H:$P2") | grep -E "^\| (HX|TR|SW|SC|SN|[A-Z]+)-[0-9]+ \|" | awk -F'|' -v s="\`$n\`" 'index($4,s)>0 {gsub(/ /,"",$2); print $2}' | paste -sd, -)
  if [ -z "$rows" ]; then echo "MISSING | $n | $l"; else echo "OK | $n | $rows"; fi
done
