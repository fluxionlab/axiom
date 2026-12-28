///|
/// External modules cannot obtain `@kernel.Cap` or invoke `@driver.with_transaction`
/// / `@driver.with_connection_held` without the internal capability token.
async fn cannot_call_with_transaction_without_cap(
  drv : &@driver.DatabaseDriver,
) -> Unit raise {
  @driver.with_transaction(0, drv, async fn(_tx) { () }) //! 4014
}

///|
async fn cannot_call_with_connection_held_without_cap(
  drv : &@driver.DatabaseDriver,
) -> Unit raise {
  @driver.with_connection_held(0, drv, async fn(_d) { () }) //! 4014
}

///|
/// External modules cannot construct CountingDriver directly (fields are private).
fn cannot_construct_counting_driver_literal(
  drv : &@driver.DatabaseDriver,
) -> @driver.CountingDriver {
  @driver.CountingDriver::{ inner: drv } //! 4033 4036
}

///|
/// External modules cannot omit required labelled `scale~` on `decimal_from_unscaled`.
fn cannot_omit_scale_on_decimal_helper(v : @bigint.BigInt) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(v) //! 4086
}

///|
/// External modules cannot pass Int64 where `@bigint.BigInt` is required.
fn cannot_pass_int64_to_decimal_helper(v : Int64) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(v, scale=2) //! 4014
}
