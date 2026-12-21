#!/usr/bin/env bash
# Return-value and public-field positions in the nine non-internal .mbti that yield ERStorage, a driver or a transaction connection, without @kernel.Cap.
# Open-trait method parameters (contract 1 (c) class, F-7) are not covered by this command.
cd "$1"; H="$2"
for f in $(git ls-tree -r --name-only "$H" -- src | grep 'pkg.generated.mbti$' | grep -v '/internal/'); do
  git show "$H:$f" | grep -nE -- '-> *&?@?(driver\.|storage\.)?(DatabaseDriver|TransactionConn|ERStorage)\b|^  [a-z_0-9]+ : &?@?(driver\.|storage\.)?(DatabaseDriver|TransactionConn|ERStorage)\b' | grep -v '@kernel.Cap' | sed "s|^|$f:|"
done
