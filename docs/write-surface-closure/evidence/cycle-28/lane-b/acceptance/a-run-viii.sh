#!/usr/bin/env bash
# run every command quoted in the (viii)-N paragraphs on one checkout; one output file per command
set -u
T=$1; OUT=$2; TSV=$3; mkdir -p "$OUT"
cd "$T"; export D=docs/write-surface-closure/evidence/cycle-6/derive
while IFS=$'\t' read -r sec i cmd; do
  f="$OUT/${sec//[()]/}-$i.txt"
  perl -e 'alarm 120; exec @ARGV' bash -c "$cmd" > "$f" 2>&1; echo "exit=$?" >> "$f"
done < "$TSV"
