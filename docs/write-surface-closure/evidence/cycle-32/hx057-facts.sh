#!/usr/bin/env bash
# Facts about HX-057 `Controller::register_post_commit`, held out of M-03 step (4) batch A (main agent's answer in
# cycle 32), kept for the next review. Facts only: this file states no class for HX-057.
# usage (repo root, on de04ad1 or any commit whose src/ is that of 49bba66):
#   bash docs/write-surface-closure/evidence/cycle-32/hx057-facts.sh > docs/write-surface-closure/evidence/cycle-32/hx057-facts.txt
set -uo pipefail
run() { echo "\$ $*"; bash -c "$*"; echo "[exit $?]"; echo; }
NT="':!*_test.mbt' ':!*_wbtest.mbt'"
echo "## commit"
run "git rev-parse --short HEAD"
echo "## (1) the hand-out position: signature and body (stores the callback under the interaction name)"
run "sed -n '423p' src/runtime/pkg.generated.mbti"
run "sed -n '601,613p' src/runtime/post_commit.mbt"
echo "## (2) the handed object: PostCommitContext fields (public / private) and its public methods"
run "awk 'NR>=626 && NR<=646' src/runtime/pkg.generated.mbti"
run "sed -n '233,244p' src/runtime/post_commit.mbt"
echo "## (3) construction point (non-test) and where the callbacks run (after the outer transaction commits)"
run "git grep -nE ': PostCommitContext = \{' HEAD -- 'src/*.mbt' $NT"
run "sed -n '683,692p' src/runtime/post_commit.mbt"
run "git grep -nE 'run_post_commit_handlers\(|run_post_commit_phase\(' HEAD -- 'src/*.mbt' $NT"
echo "## (4) the three PostCommitContext methods that reach a write, and the path each takes"
run "awk 'NR>=370 && NR<=394 && /depth|self\.controller\./ {print FILENAME\":\"NR\": \"\$0}' src/runtime/post_commit.mbt"
run "awk 'NR>=400 && NR<=424 && /depth|self\.controller\./ {print FILENAME\":\"NR\": \"\$0}' src/runtime/post_commit.mbt"
run "awk 'NR>=429 && NR<=447 && /depth|self\.controller\./ {print FILENAME\":\"NR\": \"\$0}' src/runtime/post_commit.mbt"
run "git grep -nE 'dispatch_with_post_commit_depth\(|dispatch_event_source_with_post_commit_depth\(' HEAD -- 'src/*.mbt' $NT"
echo "## (5) the population rows of those three methods and of the paths they reach (population.md section 3: id, source, symbol, position on 0a81e35)"
run "grep -E '^\| (TR-142|TR-143|TR-144|TR-131|TR-132|TR-112|HX-057) \|' docs/write-surface-closure/population.md | cut -d'|' -f2-5"
echo "## (6) every use of the private driver and storage fields in the PostCommitContext methods (post_commit.mbt lines 233-600)"
run "grep -nE 'self\.(driver|storage)\b' src/runtime/post_commit.mbt | awk -F: '\$1>=233 && \$1<=600'"
