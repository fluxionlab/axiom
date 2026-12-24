#!/usr/bin/env bash
# One-off: M-03 progress measure ungated-storage-symbols(down) on HEAD's .mbti files.
# Members (design section 6, M-03 row): the 44 write methods of population.md (vi)-4 (SW-001..SW-044),
# plus Controller.storage (to become private), Controller::driver, Controller::read_replica_driver,
# @driver.with_transaction (to be gated) and the three blob-store accessors of D-16 (HX-116, HX-118, HX-119).
# Usage: bash 07-ungated-storage-symbols.sh [rev]   (default HEAD)
# A member counts as ungated while its .mbti line exists without @kernel.Cap.
R=${1:-HEAD}
echo "# rev $(git rev-parse --short $R)"
n=0
while read _ s _; do
  l=$(git show $R:src/storage/pkg.generated.mbti | grep -E "^pub (async )?fn ${s}\(")
  [ -z "$l" ] && { echo "absent $s"; continue; }
  echo "$l" | grep -q '@kernel\.Cap' || { echo "ungated $s"; n=$((n+1)); }
done < docs/write-surface-closure/evidence/cycle-25/gate/sw44-names.txt
echo "storage write methods ungated: $n of $(wc -l < docs/write-surface-closure/evidence/cycle-25/gate/sw44-names.txt)"
m=0
chk() { # file, pattern, label
  l=$(git show $R:"$1" | grep -E "$2")
  if [ -z "$l" ]; then echo "absent $3"; elif echo "$l" | grep -q '@kernel\.Cap'; then echo "gated $3"; else echo "ungated $3: $l"; m=$((m+1)); fi; }
chk src/runtime/pkg.generated.mbti '^  storage : @storage\.ERStorage$' 'Controller.storage (public field of Controller)'
chk src/runtime/pkg.generated.mbti '^pub fn Controller::driver\(' 'Controller::driver'
chk src/runtime/pkg.generated.mbti '^pub fn Controller::read_replica_driver\(' 'Controller::read_replica_driver'
chk src/driver/pkg.generated.mbti '^pub async fn(\[[^]]*\])? with_transaction\(' '@driver.with_transaction'
chk src/runtime/pkg.generated.mbti '^pub fn Controller::blob_store\(' 'Controller::blob_store'
chk src/storage/pkg.generated.mbti '^pub fn ERStorage::blob_store\(' 'ERStorage::blob_store'
chk src/storage/pkg.generated.mbti '^pub fn ERStorage::ensure_blob_store\(' 'ERStorage::ensure_blob_store'
echo "other storage-side symbols ungated: $m"
echo "ungated-storage-symbols: $((n+m))"
