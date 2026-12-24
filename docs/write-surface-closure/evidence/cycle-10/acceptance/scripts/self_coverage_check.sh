# One-off: run the population-side Self coverage command (population.md 1 (ii)-2) against a given population.md. Usage: bash <this> <population.md> from the repo root.
PP=$1
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py | paste -sd'|' -)
grep -nE "^pub (async )?fn(\[[^]]*\])? ($T)::[[:alnum:]_]+\(" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/::([[:alnum:]_]+)\(Self([,)])/::\1(<receiver>\2/' | grep -E '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' $PP | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done
