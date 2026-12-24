#!/bin/bash
# src/admission_list_changed_later_test.mbt on the tree before the fix. The case of a condition took the array itself then
# (`In(values)`); that is the one function that differs, and is put in here.
# usage (repository root): bash admission-list.sh <scratch dir> <native|js>
W=$1/admission-$2; rm -rf "$W"; git clone -q --shared . "$W"; git -C "$W" checkout -q aa95d24a
sed -E 's/@core\.MatchOp::in_\(values\)/@core.MatchOp::In(values)/; s/@core\.MatchOp::not_in\(values\)/@core.MatchOp::NotIn(values)/' src/admission_list_changed_later_test.mbt > "$W/src/admission_list_changed_later_test.mbt"
diff src/admission_list_changed_later_test.mbt "$W/src/admission_list_changed_later_test.mbt"
cd "$W" && git add -A && git -c user.name=x -c user.email=x@example.com commit -qm x
bash scripts/escape-proof.sh --target "$2" src 79a9b9ce 'an admission list*' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E '^  "|FAILED|Total|ESCAPE-PROOF|rror: '
cd - > /dev/null; rm -rf "$W"
