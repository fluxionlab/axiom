#!/bin/bash
# Acceptor cycle 25 spot check (not contract 1 A): an outsider module in a workspace with the axiom tree of HEAD.
S=/private/tmp/claude-501/s/189661908435/scratchpad/acc25; W=$S/ws
rm -rf $W; mkdir -p $W/outsider/src/attack $W/axiom
git -C $S/head archive HEAD | tar -x -C $W/axiom
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > $W/moon.work
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > $W/outsider/moon.mod
I='  "fluxionlab/axiom/storage",
  "fluxionlab/axiom/driver",'
run() {
  printf 'import {\n%s\n}\n\nsupported_targets = "native+js"\n' "$2" > $W/outsider/src/attack/moon.pkg
  printf '%s\n' "$3" > $W/outsider/src/attack/main.mbt
  out=$(cd $W && moon -C outsider check --target native 2>&1); code=$?
  echo "=== $1 (expect $4): moon check exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Error: \[|Cannot import|Finished|^ *[0-9]+ │' | head -8 | sed 's/^/    | /'
}
run X0-read-with-handle "$I" '///|
pub async fn go(s : @storage.ERStorage, d : &@driver.DatabaseDriver) -> Int64 raise {
  s.count(d, "Item")
}' "compiles"
run X1-write-without-cap "$I" '///|
pub async fn go(s : @storage.ERStorage, d : &@driver.DatabaseDriver) -> Unit raise {
  ignore(s.create(d, "Item", {}, []))
  s.set_global_value(d, "k", @driver.SqlValue::Int(1))
}' "rejected in outsider code"
run X2-import-kernel "$I
  \"fluxionlab/axiom/internal/kernel\"," '///|
pub async fn go(s : @storage.ERStorage, d : &@driver.DatabaseDriver) -> Unit raise {
  ignore(s.create(@kernel.Cap::mint(), d, "Item", {}, []))
}' "rejected: internal package"
