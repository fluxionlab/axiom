#!/usr/bin/env bash
# Cycle 48 lane A: where the column list of a `Properties` target is read
# (non-test files of src/), with the enclosing top-level function, and every
# place a list is joined into a string. The ledger's section on derived
# quantities classifies each line of section (1) as "derives a quantity" or
# "works column by column".
# usage (repository root): bash properties-list-readers.sh [rev]   (default HEAD)
set -uo pipefail
REV=${1:-HEAD}
echo "# on $(git rev-parse --short "$REV")"
enclosing() { # file line
  git show "$REV:$1" | head -n "$2" | grep -nE '^(pub )?(async )?fn |^(pub )?impl .* with fn |^(pub\(all\) |priv )?(enum|struct) ' | tail -1 | cut -c1-110
}
echo "## (1) patterns and constructions that bind the column list of a Properties target (the ones written \`Properties(..)\` or binding only the record are left out)"
git grep -nE 'Properties\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' |
  sed "s/^$REV://" | grep -vE 'Properties\(\.\.\)|RecordProperties' | grep -E 'propert(y|ies)( *[~=]|~)|properties=' |
  while IFS= read -r line; do
    f=${line%%:*}; rest=${line#*:}; l=${rest%%:*}
    echo "$f:$l [$(enclosing "$f" "$l")] $(echo "${rest#*:}" | sed 's/^ *//' | cut -c1-90)"
  done
echo
echo "## (2) every .join( on a value named properties / props / sorted / sorted_props / uniq / dedup (non-test files; joins of SQL column lists named cols / columns are not listed)"
git grep -nE '(properties|props|sorted|sorted_props|uniq|dedup)\)?\.join\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (3) callers of the one normalization and of the two derivations that use it"
git grep -nE 'canonical_target_properties\(|resolve_task_table_name\(|resolve_freshness_key\(|decode_async_schedule_envelope\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (4) the manifest's own ordering of a Properties target's columns"
git grep -nE 'sorted_strings\(properties\)|fn sorted_strings|fn manifest_data_context_for_target|fn normalize_binding_target_identity|manifest_data_context_for_target\(|normalize_binding_target_identity\(' "$REV" -- 'src/migration/*.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
