#!/usr/bin/env bash
# One-off: contract 1 B (5) for this step. Every '+' line of the non-internal .mbti diff against the
# baseline e225a67 that contains 'pub', with the population row(s) naming that symbol. Run from the repository root.
echo "# HEAD $(git rev-parse --short HEAD) (working tree)"
git diff e225a67 -- src/pkg.generated.mbti $(ls src/*/pkg.generated.mbti | grep -v '^src/internal/') \
 | grep -E '^\+' | grep -vE '^\+\+\+' > /tmp/wsc-plus.$$
echo "added lines: $(wc -l < /tmp/wsc-plus.$$); of which contain 'pub': $(grep -c pub /tmp/wsc-plus.$$)"
echo "## added lines without 'pub'"; grep -v pub /tmp/wsc-plus.$$
echo "## added pub lines -> population rows"
grep pub /tmp/wsc-plus.$$ | sed -E 's/^\+pub (async )?fn ([[:alnum:]_]+::[[:alnum:]_]+)\(.*/\2/' | while read n; do
  r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -)
  echo "$n ${r:-MISSING}"; done
rm -f /tmp/wsc-plus.$$
