#!/bin/bash
# Acceptor cycle 27 spot check (not the contract 1 A (3) deliverable): an outsider module in a workspace with the axiom tree of HEAD.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/bin:$PATH"
S=/private/tmp/claude-501/s/189661908435/scratchpad/c27acc; W=$S/ws
rm -rf $W; mkdir -p $W/outsider/src/attack $W/axiom
git -C $S/clone archive b536eba | tar -x -C $W/axiom
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > $W/moon.work
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > $W/outsider/moon.mod
I='  "fluxionlab/axiom/storage",
  "fluxionlab/axiom/driver",
  "fluxionlab/axiom/runtime",
  "fluxionlab/axiom",'
run() {
  printf 'import {\n%s\n}\n\nsupported_targets = "native+js"\n' "$2" > $W/outsider/src/attack/moon.pkg
  printf '%s\n' "$3" > $W/outsider/src/attack/main.mbt
  out=$(cd $W && moon -C outsider check --target native 2>&1); code=$?
  echo "=== $1 (expect $4): moon check exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Error: \[|Cannot import|Finished|main.mbt:[0-9]+' | head -8 | sed 's/^/    | /'
}
run Y0-read-through-controller "$I" '///|
pub async fn go(c : @runtime.Controller) -> Int raise {
  c.find_records("Item").length()
}' "compiles"
run Y1-field-read "$I" '///|
pub fn go(c : @runtime.Controller) -> @storage.ERStorage {
  c.storage
}' "rejected in outsider code"
run Y2-accessor-without-cap "$I" '///|
pub fn go(c : @runtime.Controller) -> @storage.ERStorage {
  c.storage()
}' "rejected in outsider code"
run Y3-driver "$I" '///|
pub fn go(c : @runtime.Controller) -> &@driver.DatabaseDriver {
  c.driver()
}' "rejected in outsider code"
run Y4-read-replica-driver "$I" '///|
pub fn go(c : @runtime.Controller) -> &@driver.DatabaseDriver? {
  c.read_replica_driver()
}' "rejected in outsider code"
run Y5-with-transaction-driver-pkg "$I" '///|
pub async fn go(d : &@driver.DatabaseDriver) -> Unit raise {
  @driver.with_transaction(d, async fn(tx) { tx.execute("DELETE FROM t", []) |> ignore })
}' "rejected in outsider code"
run Y6-with-transaction-facade "$I" '///|
pub async fn go(d : &@driver.DatabaseDriver) -> Unit raise {
  @axiom.with_transaction(d, async fn(tx) { tx.execute("DELETE FROM t", []) |> ignore })
}' "rejected: not re-exported"
run Y7-import-kernel "$I
  \"fluxionlab/axiom/internal/kernel\"," '///|
pub fn go(c : @runtime.Controller) -> @storage.ERStorage {
  c.storage(@kernel.Cap::mint())
}' "rejected: internal package"
