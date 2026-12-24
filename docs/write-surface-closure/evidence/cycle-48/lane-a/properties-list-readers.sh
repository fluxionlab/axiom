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
echo "## (1) patterns and constructions that bind the column list of a Properties target (the text from \`Properties(\` to its closing parenthesis may span lines; the ones written \`Properties(..)\` or binding only the record are left out)"
python3 -I - "$REV" <<'PY'
import re, subprocess, sys
rev = sys.argv[1]
files = subprocess.run(["git", "grep", "-lE", r"Properties\(", rev, "--", "src/*.mbt", ":!*_test.mbt", ":!*_wbtest.mbt"],
                       capture_output=True, text=True).stdout.split()
head = re.compile(r"^(pub )?(async )?fn |^(pub )?impl .* with |^(pub\(all\) |pub |priv )?(enum|struct) ")
n = 0
for spec in sorted(files):
    path = spec.split(":", 1)[1]
    text = subprocess.run(["git", "show", spec], capture_output=True, text=True).stdout
    lines = text.split("\n")
    starts = [0]
    for l in lines:
        starts.append(starts[-1] + len(l) + 1)
    for m in re.finditer(r"(?<![A-Za-z_])Properties\(", text):
        depth, i = 0, m.end() - 1
        while i < len(text):
            if text[i] == "(":
                depth += 1
            elif text[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        inner = text[m.end():i]
        if inner.strip() == ".." or not re.search(r"\bproperties\b", inner):
            continue
        line = text.count("\n", 0, m.start()) + 1
        enclosing = ""
        for k in range(line - 1, -1, -1):
            if head.search(lines[k]):
                enclosing = "%d:%s" % (k + 1, lines[k][:100])
                break
        n += 1
        print("%s:%d [%s] Properties(%s)" % (path, line, enclosing, " ".join(inner.split())[:80]))
print("lines: %d" % n)
PY
echo
echo "## (2) every .join( on a value named properties / props / sorted / sorted_props / uniq / dedup (non-test files; joins of SQL column lists named cols / columns are not listed)"
git grep -nE '(properties|props|sorted|sorted_props|uniq|dedup)\)?\.join\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (3) callers of the one normalization and of the two derivations that use it"
git grep -nE 'canonical_target_properties\(|resolve_task_table_name\(|resolve_freshness_key\(|decode_async_schedule_envelope\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (4) the manifest's own ordering of a Properties target's columns"
git grep -nE 'sorted_strings\(properties\)|fn sorted_strings|fn manifest_data_context_for_target|fn normalize_binding_target_identity|manifest_data_context_for_target\(|normalize_binding_target_identity\(' "$REV" -- 'src/migration/*.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (5) by output literal: every non-test line that writes the prefix of a task table default name, of a properties key, or the bracket of a column list"
git grep -nE '"_AsyncTask_|"properties:|"\.\["|\.\[\\\{' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (6) where a column list leaves section (1) under another name: every non-test use of those names (ps is used inside the matching arm only and is not listed)"
echo "# declared_properties as a variable (runtime/protocol.mbt), governed_props (migration/recompute_executor.mbt)"
git grep -nE 'declared_properties[^(]|governed_props' "$REV" -- src/runtime/protocol.mbt src/migration/recompute_executor.mbt | sed "s/^$REV://" | cut -c1-170
echo "# the list returned by rsm_extract_target_info (computations/record_state_machine.mbt)"
git grep -nE 'rsm_extract_target_info\(|allowed_properties' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo "# the column list parsed back out of a manifest data_context (migration/recompute_executor.mbt)"
git grep -nE 'split_properties_data_context\(' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo "# the columns the manifest recorded (target_properties), every non-test use"
git grep -nE 'target_properties' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://" | cut -c1-170
echo
echo "## (7) the traits the two target enums derive, and impls written for them"
git grep -nE -A12 '^pub\(all\) enum (BindingTarget|ComputationTarget) ' "$REV" -- src/core/open_schema.mbt src/runtime/protocol.mbt | grep -E 'enum |derive' | sed "s/^$REV://"
git grep -nE '^#derive|^\} derive' "$REV" -- src/core/open_schema.mbt src/runtime/protocol.mbt | sed "s/^$REV://" | head -40
git grep -nE 'impl [A-Za-z@._]+ for (BindingTarget|ComputationTarget|@core\.BindingTarget|@runtime\.ComputationTarget)' "$REV" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$REV://"
