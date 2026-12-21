#!/usr/bin/env bash
# M-04 step (2a0): the population derivation chain, derived layer by layer from one tree. One-off evidence tool, not a
# gate, not maintained.
#
# usage (from the repository root): bash chain.sh <src-rev> <out-dir> [<docs-rev>|WORKTREE]
#   <src-rev>   the tree to derive (every table below is taken from its src/)
#   <docs-rev>  where docs/write-surface-closure/ is taken from (the archived judgements, row-ids.tsv, the generator's
#               fixed modules, the design that disposition.py reads, and these scripts); default HEAD
# Set TMPDIR to a scratch directory first: the tree, the 0a81e35 tree and every compiler probe are built under it.
#
# The archived chain (evidence/cycle-6/01-rerun.sh) recomputes each table and diffs it against evidence/cycle-6/derive/,
# feeding every layer the archived table of the layer below; on a tree other than 0a81e35 the archived seeds put the
# compiler probe on 0a81e35 line numbers (review c36, report two section 2 item 9). Here every layer reads only the
# tables this run derived (out-dir/tables), in the order of population.md section 1:
#   storage sites -> storage seeds -> storage closures -> targets of S1/S2 -> S1/S2 sites (compiler probe), S3, S4
#   -> sink-encl -> trait seeds -> all-seeds -> all-edges2 (closure) -> S5 sites, seeds, closure -> hand-out tables
#   -> rebinding sites, seeds, closure, dispatch -> write-set seeds, closure -> population view (and, on 0a81e35, the
#   whole population.md) -> stale_check gate -> D-19 P1.
# Inputs that are not derived from the tree: the judgement columns (S4, S5, storage sites of appendix A.2, rebinding
# reasons), carried from 0a81e35 by identity (poslib.py; a site without one is UNLABELED and kept as a sink); the names
# of the five S2 helpers and the four write-set seeds; row-ids.tsv and storage-consumers.tsv; the generator's
# classification modules. Copies changed for this chain: gen_population.py (position constants carried, NEWTREE mode),
# handle_types.py (reads the derived tables), handout.py (verbatim, so that it imports that handle_types.py).
# Output: out-dir/tables/*.tsv, out-dir/log.txt (every command with its exit status and diagnostics), out-dir/view.md,
# out-dir/population.md (0a81e35 only), out-dir/p1-output.txt, out-dir/stale-check.txt, out-dir/control.txt (0a81e35:
# each table against the archive, byte for byte).
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
LANE=$(git rev-parse --show-toplevel)
SRC_REV=$(git -C "$LANE" rev-parse --short "$1")
mkdir -p "$2"; OUT=$(cd "$2" && pwd)
DOCS_REV=${3:-HEAD}
W=$(mktemp -d "${TMPDIR:-/tmp}/chain.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/tree" "$W/old" "$OUT/tables"
git -C "$LANE" archive "$SRC_REV" | tar -x -C "$W/tree"
rm -rf "$W/tree/docs/write-surface-closure"
if [ "$DOCS_REV" = WORKTREE ]; then
  mkdir -p "$W/tree/docs" && cp -R "$LANE/docs/write-surface-closure" "$W/tree/docs/"
else
  git -C "$LANE" archive "$DOCS_REV" docs/write-surface-closure | tar -x -C "$W/tree"
fi
git -C "$LANE" archive 0a81e35 src | tar -x -C "$W/old"
cd "$W/tree"
git init -q .
# the repository's objects are visible (alternates), so that the segments of 01-rerun.sh that read earlier commits run
echo "$(git -C "$LANE" rev-parse --path-format=absolute --git-common-dir)/objects" > .git/objects/info/alternates
git add -A && git -c user.name=chain -c user.email=chain@localhost commit -qm "chain $SRC_REV"
A=docs/write-surface-closure/evidence/cycle-6/derive
C=docs/write-surface-closure/evidence/cycle-38/lane-b/chain
O=$OUT/tables
export ARCH_DERIVE=$A OLD_ROOT=$W/old POP=docs/write-surface-closure/population.md DERIVE_DIR=$O
LOG=$OUT/log.txt
: > "$LOG"
echo "# chain: src $SRC_REV, docs $DOCS_REV; \$O = out-dir/tables" >> "$LOG"
run() {  # run "<command>" : the command, its standard error and its exit status go to the log; failure stops the chain
  echo "\$ $1" | sed "s#$O#\$O#g; s#$OUT#\$OUT#g" >> "$LOG"
  local t0=$SECONDS
  if bash -o pipefail -c "$1" > "$W/out" 2> "$W/err"; then st=0; else st=$?; fi
  sed "s#$O#\$O#g; s#$W#\$W#g" "$W/out" "$W/err" >> "$LOG"
  echo "exit=$st ($((SECONDS - t0)) s)" >> "$LOG"
  [ "$st" = 0 ] || { echo "chain stopped: exit $st" >> "$LOG"; exit "$st"; }
}
ENC="python3 -B $A/wsc_pop.py enclose ."
# (vi) storage package: sites with the judgements of appendix A.2, seeds, closures
run "python3 -B $C/derive_sites.py storage-sites > $O/storage-sites.tsv"
run "awk -F'\t' '\$3 ~ /DML|UNLABELED/ {print \$1}' $O/storage-sites.tsv | $ENC | awk -F'\t' '{split(\$1,a,\":\"); print a[1]\"\t\"\$5\"\t\"\$2}' | sort -u > $O/storage-seeds.tsv"
run "awk -F'\t' '\$3 ~ /DDL|会话/ {print \$1}' $O/storage-sites.tsv | $ENC | awk -F'\t' '{split(\$1,a,\":\"); print a[1]\"\t\"\$5\"\t\"\$2}' | sort -u > $O/storage-nondml-seeds.tsv"
run "python3 -B $A/closure.py HEAD $O/storage-seeds.tsv all src/storage/ > $O/storage-edges.tsv"
run "python3 -B $A/closure.py HEAD $O/storage-nondml-seeds.tsv all src/storage/ > $O/storage-nondml-edges.tsv"
# (i) sink sites outside storage: S1/S2 by the compiler probe on the derived targets, S3, S4
run "python3 -B $C/derive_sites.py targets $O > $O/targets-s1s2.tsv"
run "bash $A/sinkprobe.sh HEAD $O/targets-s1s2.tsv > $O/probe-s12.out; grep -c ERROR $O/probe-s12.out || true; diff <(awk -F'\t' '\$1==\"native\"{print \$2\"\t\"\$3}' $O/probe-s12.out) <(awk -F'\t' '\$1==\"js\"{print \$2\"\t\"\$3}' $O/probe-s12.out) > /dev/null && echo native-js-identical"
run "awk -F'\t' '\$1==\"native\" && \$3 !~ /_(wb)?test\\.mbt|\\.mbt\\.md/ && \$3 !~ /^src\\/storage\\//{split(\$3,a,\":\"); print a[1]\":\"a[2]\"\tS1S2:\"\$2}' $O/probe-s12.out > $O/sites-s12.tsv"
run "python3 -B $C/derive_sites.py s3 > $O/sites-s3.tsv"
run "python3 -B $C/derive_sites.py s4 > $O/sites-s4.tsv"
run "cat $O/sites-s12.tsv $O/sites-s3.tsv $O/sites-s4.tsv | awk -F'\t' '\$2!=\"S4:query-read\"{print \$1}' | $ENC | awk -F'\t' '{split(\$1,a,\":\"); print a[1]\"\t\"\$5\"\t\"\$2\"\t\"\$3\"\t\"\$4}' | sort -u > $O/sink-encl.tsv"
# (i)-6 trait dispatch seeds, the union and the 3.1 closure
run "python3 -B $A/trait_seeds.py raw > $O/trait-seeds-raw.tsv"
run "python3 -B $A/trait_seeds.py seeds > $O/trait-seeds.tsv"
run "cat <(cut -f1-3 $O/sink-encl.tsv) $O/trait-seeds.tsv | sort -u -t\$'\t' -k1,1 -k2,2n > $O/all-seeds.tsv"
run "python3 -B $A/closure.py HEAD $O/all-seeds.tsv all src/ > $O/all-edges2.tsv"
run "python3 -B $A/trait_seeds.py check $O/all-edges2.tsv"
# (ix) blob-store sinks S5
run "python3 -B $C/derive_sites.py s5 > $O/sites-s5.tsv"
run "awk -F'\t' '\$2 ~ /^S5:(put|delete|UNLABELED)\$/ {print \$1}' $O/sites-s5.tsv | $ENC | awk -F'\t' '{split(\$1,a,\":\"); print a[1]\"\t\"\$5\"\t\"\$2}' | sort -u > $O/s5-seeds.tsv"
run "python3 -B $A/closure.py HEAD $O/s5-seeds.tsv all src/ > $O/s5-edges.tsv"
run "python3 -B $A/trait_seeds.py check $O/s5-edges.tsv"
# (ii)(x) hand-out tables (handle_types.py --derived reads the closures above from DERIVE_DIR)
run "python3 -B $C/handout.py > $O/handout.tsv"
run "python3 -B $C/handout.py --derived > $O/handout-derived.tsv"
# (xii) rebinding
run "python3 -B $C/derive_sites.py rebind > $O/rebind-sites.tsv"
run "awk -F'\t' '\$2 ~ /^REBIND:/ {print \$1}' $O/rebind-sites.tsv | $ENC | awk -F'\t' '{split(\$1,a,\":\"); print a[1]\"\t\"\$5\"\t\"\$2}' | sort -u > $O/rebind-seeds.tsv"
run "python3 -B $A/closure.py HEAD $O/rebind-seeds.tsv all src/ > $O/rebind-edges.tsv"
run "python3 -B $A/trait_seeds.py check $O/rebind-edges.tsv"
run "git grep -n -E '\\.on_setup\\(|::on_setup\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | $ENC > $O/rebind-dispatch.tsv"
# (xiii) write-set seeds and closure
run "python3 -B $C/derive_sites.py writeset-seeds > $O/writeset-seeds.tsv"
run "python3 -B $A/closure.py HEAD $O/writeset-seeds.tsv all src/storage/ > $O/writeset-edges.tsv"
# inputs that are not derived from the tree
run "cp $A/row-ids.tsv $A/storage-consumers.tsv $O/"
# population: the view everywhere; the whole file only on the population tree (its classifications are keyed to it)
if [ "$SRC_REV" = "$(git -C "$LANE" rev-parse --short 0a81e35)" ]; then
  run "python3 -B $C/gen_population.py $O > $OUT/population.md"
  run "python3 -B $C/gen_population.py $O --view > $OUT/view.md"
  run "cmp $OUT/population.md $POP && echo population-identical-to-docs-rev"
  run "python3 -B $A/gen_population.py $A --view | cmp - $OUT/view.md && echo view-identical-to-archive-generator"
else
  run "NEWTREE=1 python3 -B $C/gen_population.py $O --view > $OUT/view.md"
fi
# D-19 P1: the stale_check gate on its two input tables, then P1 (entry groups all, the five owner checks)
G=docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py
run "{ for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do set -- \$a; echo \"## stale_check.py --at \$1 \$2.tsv HEAD\"; python3 -B $G --at \$1 $O/\$2.tsv HEAD; echo \"exit=\$?\"; done; } > $OUT/stale-check.txt 2>&1; cat $OUT/stale-check.txt; ! grep -q '^exit=[1-9]' $OUT/stale-check.txt"
run "python3 -I docs/write-surface-closure/evidence/cycle-22/p1.py $O all require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned > $OUT/p1-output.txt"
# positive control on the population tree: every derived table against the archive, byte for byte
if [ "$SRC_REV" = "$(git -C "$LANE" rev-parse --short 0a81e35)" ]; then
  : > "$OUT/control.txt"
  for f in "$A"/*.tsv; do
    b=$(basename "$f")
    if cmp -s "$f" "$O/$b"; then echo "identical $b" >> "$OUT/control.txt"
    elif [ -f "$O/$b" ] && cmp -s <(sort "$f") <(sort "$O/$b"); then echo "DIFFERS-ORDER-ONLY $b" >> "$OUT/control.txt"
    else echo "DIFFERS $b" >> "$OUT/control.txt"; fi
  done
  run "cmp $OUT/p1-output.txt docs/write-surface-closure/evidence/cycle-22/p1-output.txt && echo p1-output-identical-to-cycle-22"
  run "cat $OUT/control.txt; ! grep -q DIFFERS $OUT/control.txt"
fi
# every segment of evidence/cycle-6/01-rerun.sh, fed by this run's tables: a copy of the script in which the archived
# derivation directory is replaced by one holding this run's tables, the archived scripts and this chain's three
# changed copies (rerun.log; the directory is written as $D). On the population tree the archived script is run on the
# same tree too (rerun-archive.log) and the two logs are compared. A segment that fails is logged with its exit status
# and the script goes on (01-rerun.sh's own convention); the comparison, not the exit statuses, is the control.
DD=$W/D; mkdir -p "$DD"
find "$A" -maxdepth 1 -type f -exec cp {} "$DD/" \;
cp "$O"/*.tsv "$DD/"; cp "$C/gen_population.py" "$C/handle_types.py" "$C/handout.py" "$C/poslib.py" "$DD/"
# the one segment that reads the derivation directory of an earlier commit (git archive 299e127) keeps the archived path
LIT=docs/write-surface-closure/evidence/cycle-6/derive
sed "s#$LIT#$DD#g; s#git archive 299e127 \\\$D#git archive 299e127 $LIT#; s#\\\$T/v/\\\$D#\\\$T/v/$LIT#g" docs/write-surface-closure/evidence/cycle-6/01-rerun.sh > "$W/rerun.sh"
diff docs/write-surface-closure/evidence/cycle-6/01-rerun.sh "$W/rerun.sh" | sed "s#$DD#\$D(this run)#g" > "$OUT/rerun-script.diff" || true
NORM="s#$DD#\$D#g; s#$A#\$D#g; s#${TMPDIR:-/tmp}/tmp\.[A-Za-z0-9]*#\$T#g; s#/var/folders/[^ ]*/tmp\.[A-Za-z0-9]*#\$T#g"
if [ "$SRC_REV" = "$(git -C "$LANE" rev-parse --short 0a81e35)" ]; then
  bash "$W/rerun.sh" 2>&1 | sed "$NORM" > "$OUT/rerun.log" || true
  bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh 2>&1 | sed "$NORM" > "$OUT/rerun-archive.log" || true
  run "grep -c '^exit=' $OUT/rerun.log; cmp $OUT/rerun.log $OUT/rerun-archive.log && echo rerun-log-identical-to-archive-tables-log"
else
  NEWTREE=1 bash "$W/rerun.sh" 2>&1 | sed "$NORM" > "$OUT/rerun.log" || true
  run "grep -c '^exit=' $OUT/rerun.log; grep '^exit=' $OUT/rerun.log | sort | uniq -c"
fi
echo "chain completed" >> "$LOG"
