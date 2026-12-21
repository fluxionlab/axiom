#!/bin/bash
# Contract 1 A (3) supplement for M-03 step 3 (design D-08): an outsider module in a scratch workspace with
# the axiom tree of a given commit. Usage (repository root): bash 04-outsider.sh <rev> [native|js]
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$1; T=${2:-native}
S=/private/tmp/claude-501/s/189661908435/scratchpad/c28a-outsider; W=$S/ws-$R-$T
rm -rf $W; mkdir -p $W/outsider/src/attack $W/axiom
git archive $R | tar -x -C $W/axiom
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > $W/moon.work
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > $W/outsider/moon.mod
I='  "fluxionlab/axiom/storage",
  "fluxionlab/axiom/driver",
  "fluxionlab/axiom/runtime",
  "fluxionlab/axiom/core",
  "fluxionlab/axiom",'
HOOK='///|
priv struct H {
  uri : String
}

///|
impl @runtime.SetupAcceptanceHook for H with fn before_setup(_self, _schema, _storage, _driver, _mode) {
  @runtime.SetupAction::Proceed
}
'
echo "# rev $(git rev-parse --short $R), target $T"
run() {
  printf 'import {\n%s\n}\n\nsupported_targets = "native+js"\n' "$I" > $W/outsider/src/attack/moon.pkg
  printf '%s\n' "$2" > $W/outsider/src/attack/main.mbt
  out=$(cd $W && moon -C outsider check --target $T 2>&1); code=$?
  echo "=== $1 (expect $3): moon check exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Error: \[|Error 1|Finished|main.mbt:[0-9]+|Expr Type|has type|expected' | head -8 | sed 's/^/    | /'
}
run A1-controller-blob-store-delete "///|
pub async fn go(c : @runtime.Controller, uri : String) -> Bool raise {
  match c.blob_store() {
    Some(store) => store.delete(uri)
    None => false
  }
}" "rejected in outsider code"
run A2-hook-storage-blob-store-delete "$HOOK
///|
impl @runtime.SetupAcceptanceHook for H with fn after_setup(self, _schema, storage, _driver, _mode) {
  match storage.blob_store() {
    Some(store) => {
      let _ = store.delete(self.uri) catch { _ => false }
    }
    None => ()
  }
}" "rejected in outsider code"
run A3-hook-storage-ensure-blob-store-delete "$HOOK
///|
impl @runtime.SetupAcceptanceHook for H with fn after_setup(self, _schema, storage, _driver, _mode) {
  let _ = storage.ensure_blob_store().delete(self.uri) catch { _ => false }
}" "rejected in outsider code"
run A4-rebind-through-controller "///|
pub fn go(c : @runtime.Controller) -> Unit {
  c.set_blob_store(None)
}" "rejected in outsider code (method removed)"
run A5-rebind-through-storage "$HOOK
///|
impl @runtime.SetupAcceptanceHook for H with fn after_setup(_self, _schema, storage, _driver, _mode) {
  storage.set_blob_store(None)
}" "rejected in outsider code (method removed)"
run P1-read-through-read-only-entry "$HOOK
///|
impl @runtime.SetupAcceptanceHook for H with fn after_setup(self, _schema, storage, _driver, _mode) {
  let desc = @storage.ExternalBlobDescriptor::new(uri=self.uri, sha256=\"\", byte_length=0)
  let _ = storage.read_external_blob(desc) catch {
    @axiom.ExternalBlobReadError::NotFound(uri=_) => b\"\"
    @axiom.ExternalBlobReadError::Store(_) => b\"\"
  }
}

///|
pub async fn go(c : @runtime.Controller, d : @axiom.ExternalBlobDescriptor) -> Bytes raise @axiom.ExternalBlobReadError {
  c.read_external_blob(d)
}" "compiles"
