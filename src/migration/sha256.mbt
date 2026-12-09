///|
/// Delegates FIPS 180-4 SHA-256 hex digest calculation to `@core.sha256_hex`.
fn sha256_hex(input : String) -> String {
  @core.sha256_hex(input)
}

///|
/// Delegates canonical compact JSON serialization to `@core.canonical_json_stringify`.
fn canonical_json_stringify(value : Json) -> String {
  @core.canonical_json_stringify(value)
}

///|
/// Computes deterministic SHA-256 hex digest of a `Json` value via `@core.sha256_hex`
/// and `@core.canonical_json_stringify`.
fn sha256_canonical_json(value : Json) -> String {
  sha256_hex(canonical_json_stringify(value))
}
