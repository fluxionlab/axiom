#!/usr/bin/env bash
# The acceptance record's gate: sections (i)-(v) of the test-support boundary in this step's gates.txt are the same as in
# the cycle-38 lane-A acceptor's gates-own.txt (section (vi), the forwarding bodies, is compared too). Scratch paths are
# masked on both sides. Also: the locked division in test-changes.md is not touched by this lane (no removed line).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-39/lane-a/gates-vs-c38.sh
E=docs/write-surface-closure/evidence
sect() { awk '/^### \(i\) /{f=1} /^## D-02 /{f=0} f' "$1" | sed -E 's#/private/tmp/[^ ]*/(imports\.py)#<scratch>/\1#g; s#<scratch>/gates/imports\.py#<scratch>/imports.py#g'; }
diff <(sect $E/cycle-38/lane-a/acceptor/gates-own.txt) <(sect $E/cycle-39/lane-a/gates.txt); echo "diff exit=$?"
echo "## removed lines in test-changes.md since the dispatch commit d2fef42 (0 expected)"
git diff d2fef42 HEAD -- docs/write-surface-closure/test-changes.md | grep -c '^-[^-]'
echo "## table rows of test-changes.md that start with '| C1-' / '| C2-' at d2fef42 and at HEAD"
for r in d2fef42 HEAD; do echo "$r C1 $(git show $r:docs/write-surface-closure/test-changes.md | grep -c '^| C1-') C2 $(git show $r:docs/write-surface-closure/test-changes.md | grep -c '^| C2-')"; done
echo "working tree C1 $(grep -c '^| C1-' docs/write-surface-closure/test-changes.md) C2 $(grep -c '^| C2-' docs/write-surface-closure/test-changes.md) screening rows $(grep -c '^| 筛 C2-' docs/write-surface-closure/test-changes.md)"
