///|
test "sanitize_secret_text handles overlapping secrets, self-overlaps, placeholder collisions, and empty strings safely" {
  assert_eq(@storage.sanitize_secret_text("", ["abc"]), "")
  assert_eq(@storage.sanitize_secret_text("plain", []), "plain")
  assert_eq(@storage.sanitize_secret_text("plain", ["", ""]), "plain")
  assert_eq(
    @storage.sanitize_secret_text("tok=ab_cd", ["ab_", "_cd"]),
    "tok=[REDACTED]",
  )
  assert_eq(
    @storage.sanitize_secret_text("x=ababa y=ok", ["aba"]),
    "x=[REDACTED] y=ok",
  )
  assert_eq(
    @storage.sanitize_secret_text("tok=sk-999 flag=ED bracket=[", [
      "sk-999", "ED", "RED", "[",
    ]),
    "tok=[REDACTED] flag=[REDACTED] bracket=[REDACTED]",
  )
  assert_eq(
    @storage.sanitize_secret_text("a=secret1 b=secret", [
      "", "secret", "secret1",
    ]),
    "a=[REDACTED] b=[REDACTED]",
  )
  assert_eq(
    @storage.sanitize_secret_text("xy=ab", ["a", "b"]),
    "xy=[REDACTED][REDACTED]",
  )
}

///|
async fn run_secret_pii_storage_error_test(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let secret_ssn = "SSN-999-88-7777"
  let customer = @core.Entity::new(
    "Customer",
    properties=[
      @core.Property::string(
        "ssn",
        sensitivity=@core.FieldSensitivity::SecretPii(
          subject_kind="Customer",
          subject_key_path="id",
        ),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("uq_customer_ssn", ["ssn"])],
  )
  let schema = @core.Schema::compile(
    [@core.SchemaModule::new("m_storage_spii", entities=[customer])],
    options=@core.CompileOptions::strict(),
  )
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Customer",
    Map([
      ("id", @driver.SqlValue::Text("c1")),
      ("ssn", @driver.SqlValue::Text(secret_ssn)),
    ]),
    evs,
  )
  let mut caught_msg : String? = None
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Customer",
      Map([
        ("id", @driver.SqlValue::Text("c2")),
        ("ssn", @driver.SqlValue::Text(secret_ssn)),
      ]),
      evs,
    )
  } catch {
    err => caught_msg = Some(Debug::to_repr(err).to_string())
  }
  let msg = caught_msg.unwrap()
  assert_false(msg.contains(secret_ssn))
}

///|
async test "storage: SecretPii unique violation error scrubs plaintext on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_secret_pii_storage_error_test(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_spii_storage_err", async fn(pg) {
    run_secret_pii_storage_error_test(pg)
  })
}
