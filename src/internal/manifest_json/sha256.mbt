///|
/// Delegates FIPS 180-4 SHA-256 hex digest calculation to `@core.sha256_hex`.
pub fn sha256_hex(input : String) -> String {
  @core.sha256_hex(input)
}

///|
/// Delegates canonical compact JSON serialization to `@core.canonical_json_stringify`.
pub fn canonical_json_stringify(value : Json) -> String {
  @core.canonical_json_stringify(value)
}

///|
/// Computes deterministic SHA-256 hex digest of a `Json` value via `@core.sha256_hex`
/// and `@core.canonical_json_stringify`, of `value` as it is signed (`as_signed`).
pub fn sha256_canonical_json(value : Json) -> String {
  sha256_hex(signed_text(value))
}

///|
/// The text by which parts of a manifest are put in order. What is signed has
/// them in this order, so it does not depend on how a condition is written.
pub fn signed_text(value : Json) -> String {
  canonical_json_stringify(as_signed(value))
}

///|
/// Whether two parts of manifests stand for the same value: what is signed for them has one text
/// for a number, however it is written, and the keys of an object in one order. `Json` compares its
/// numbers as floats, to which 9007199254740992 and 9007199254740993 are one. No part is `null`.
pub fn is_same_json(a : Json?, b : Json?) -> Bool {
  signed_text(opt_json_to_json(a)) == signed_text(opt_json_to_json(b))
}
