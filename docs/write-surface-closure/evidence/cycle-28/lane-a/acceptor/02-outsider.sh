#!/bin/bash
# Acceptor's own outsider module (cycle 28 lane A). Usage: outsider.sh <repo> <rev> <target>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REPO=$1; R=$2; T=$3
W=/private/tmp/claude-501/s/189661908435/scratchpad/c28a/acc/ws-$R-$T
rm -rf $W; mkdir -p $W/outsider/src/x $W/axiom
git -C $REPO archive $R | tar -x -C $W/axiom
printf 'members = [\n  "./axiom",\n  "./outsider",\n]\n' > $W/moon.work
printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > $W/outsider/moon.mod
echo "# rev $(git -C $REPO rev-parse --short $R) target $T"
run() { # name imports code expect
  printf 'import {\n%s\n}\n\nsupported_targets = "native+js"\n' "$2" > $W/outsider/src/x/moon.pkg
  printf '%s\n' "$3" > $W/outsider/src/x/main.mbt
  out=$(cd $W && moon -C outsider check --target $T 2>&1); code=$?
  echo "=== $1 (expect: $4) exit=$code"
  printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E '^Error|Error: \[|main\.mbt:[0-9]+:[0-9]+|internal|Finished|cannot|not' | grep -v '^\s*$' | head -6 | sed 's/^/    | /'
}
BASE='  "fluxionlab/axiom/storage",
  "fluxionlab/axiom/runtime",
  "fluxionlab/axiom/driver",
  "fluxionlab/axiom/core",
  "fluxionlab/axiom",'
WITHK="$BASE
  \"fluxionlab/axiom/internal/kernel\","
HOOKHEAD='///|
priv struct K {
  uri : String
}

///|
impl @runtime.SetupAcceptanceHook for K with fn before_setup(_s, _a, _b, _c, _d) {
  @runtime.SetupAction::Proceed
}'
run X1-ctrl-blob_store-put "$BASE" '///|
pub async fn x1(c : @runtime.Controller) -> Unit raise {
  match c.blob_store() {
    Some(s) => ignore(s.put(b"x"))
    None => ()
  }
}' "compile error in main.mbt"
run X2-ctrl-blob_store-minted "$WITHK" '///|
pub async fn x2(c : @runtime.Controller, u : String) -> Bool raise {
  match c.blob_store(@kernel.Cap::mint()) {
    Some(s) => s.delete(u)
    None => false
  }
}' "rejected: internal import"
run X3-hook-storage-blob_store-put "$BASE" "$HOOKHEAD
///|
impl @runtime.SetupAcceptanceHook for K with fn after_setup(_s, _a, st, _c, _d) {
  match st.blob_store() {
    Some(s) => ignore(s.put(b\"x\") catch { _ => panic() })
    None => ()
  }
}" "compile error in main.mbt"
run X4-hook-storage-ensure_blob_store-minted "$WITHK" "$HOOKHEAD
///|
impl @runtime.SetupAcceptanceHook for K with fn after_setup(self, _a, st, _c, _d) {
  ignore(st.ensure_blob_store(@kernel.Cap::mint()).delete(self.uri) catch { _ => false })
}" "rejected: internal import"
run X5-erstorage-new-then-ensure_blob_store "$BASE" '///|
pub fn x5(schema : @core.Schema) -> Unit {
  let st = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  ignore(st.ensure_blob_store())
}' "compile error in main.mbt"
run X6-set_blob_store-both "$BASE" '///|
pub fn x6(c : @runtime.Controller, st : @storage.ERStorage) -> Unit {
  c.set_blob_store(None)
  st.set_blob_store(None)
}' "compile error in main.mbt"
run X7-facade-names "$BASE" '///|
pub fn x7(c : @axiom.Controller) -> Unit {
  ignore(c.blob_store())
}' "compile error in main.mbt"
run OK1-read-entry-ctrl-and-hook "$BASE" "$HOOKHEAD
///|
impl @runtime.SetupAcceptanceHook for K with fn after_setup(self, _a, st, _c, _d) {
  let d = @storage.ExternalBlobDescriptor::new(uri=self.uri, sha256=\"\", byte_length=0)
  let _b : Bytes = st.read_external_blob(d) catch {
    @storage.ExternalBlobReadError::NotFound(uri=_) => b\"\"
    @storage.ExternalBlobReadError::Store(_) => b\"\"
  }
}

///|
pub async fn ok1(c : @axiom.Controller, d : @axiom.ExternalBlobDescriptor) -> Bytes {
  c.read_external_blob(d) catch {
    @axiom.ExternalBlobReadError::NotFound(uri~) => @storage.utf8_encode_string(uri)
    @axiom.ExternalBlobReadError::Store(_) => b\"\"
  }
}" "compiles"
