#!/usr/bin/env bash
# ungated-storage-symbols: SW-001..044 + with_transaction, Controller::{driver,read_replica_driver} + public field Controller.storage + D-16 accessors
cd /private/tmp/claude-501/s/189661908435/scratchpad/c27acc/clone
sw=$(git show b536eba:docs/write-surface-closure/population.md | grep -E '^\| SW-0[0-9]{2} \|' | awk -F'|' '{print $4}' | grep -oE '`[^`]+`' | tr -d '`' | sort -u)
for rev in 808fc15 b536eba; do
  echo "== $rev"; n=0
  M=$(git show "$rev:src/storage/pkg.generated.mbti"; git show "$rev:src/runtime/pkg.generated.mbti")
  echo "SW names: $(wc -l <<<"$sw")"
  for s in $sw Controller::driver Controller::read_replica_driver Controller::blob_store ERStorage::blob_store ERStorage::ensure_blob_store; do
    line=$(grep -E "fn (\[[^]]*\] )?${s}\(" <<<"$M" | head -1)
    if [ -z "$line" ]; then echo "  ABSENT $s"; continue; fi
    grep -q '@kernel.Cap' <<<"$line" || { echo "  UNGATED $s"; n=$((n+1)); }
  done
  git show "$rev:src/driver/pkg.generated.mbti" | grep -E 'fn\[T\] with_transaction\(' | grep -q kernel.Cap || { echo "  UNGATED with_transaction"; n=$((n+1)); }
  git show "$rev:src/pkg.generated.mbti" | grep -q 'with_transaction' && echo "  (root facade still re-exports with_transaction)"
  fld=$(grep -cE '^  storage : @storage.ERStorage' <<<"$M"); [ "$fld" -gt 0 ] && { echo "  PUBLIC FIELD Controller.storage"; n=$((n+1)); }
  echo "  ungated-storage-symbols=$n"
done
