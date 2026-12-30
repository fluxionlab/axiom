///|
/// Whitebox unit tests for full-jitter exponential retry backoff (`D-03`, `REQ-03`).
priv enum BackoffStubPgDriver {
  Instance
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn dialect(_self) {
  @driver.Dialect::Postgres
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn capabilities(_self) {
  @driver.DriverCapability::postgres()
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn query(
  _self,
  _sql,
  _params,
) {
  []
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn execute(
  _self,
  _sql,
  _params,
) {
  @driver.ExecResult::new(rows_affected=0L, last_insert_rowid=None)
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn begin_transaction(
  _self,
  _isolation,
) {
  raise @driver.DriverError::ConnectionFailed("stub")
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn commit(_self, _tx) {
  ()
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn rollback(_self, _tx) {
  ()
}

///|
impl @driver.DatabaseDriver for BackoffStubPgDriver with fn close(_self) {
  ()
}

///|
priv enum BackoffTestEnt {
  Witness
}

///|
test "m01_s1_retry_backoff_wbtest: bounds, zero-base skip, overflow safety, and non-colliding seeds" {
  // 1. Base == 0 skips sleep deterministically
  let rng0 = DetRng::new(12345L)
  for attempt = 1; attempt <= 10; attempt = attempt + 1 {
    assert_eq(compute_retry_backoff_delay_ms(0, 100, rng0, attempt), 0)
    assert_eq(compute_retry_backoff_delay_ms(-5, 100, rng0, attempt), 0)
  }

  // 2. Exponential cap and full-jitter spread across attempts 1..8 and huge attempt=100
  let rng = DetRng::new(987654321L)
  let expected_caps : Array[(Int32, Int32)] = [
    (1, 5),
    (2, 10),
    (3, 20),
    (4, 40),
    (5, 80),
    (6, 100),
    (7, 100),
    (100, 100),
  ]
  for pair in expected_caps {
    let (att, cap) = pair
    let seen : Map[Int32, Bool] = Map([])
    for _i = 0; _i < 64; _i = _i + 1 {
      let d = compute_retry_backoff_delay_ms(5, 100, rng, att)
      assert_true(d >= 0 && d <= cap)
      seen[d] = true
    }
    assert_true(seen.length() >= 3)
  }

  // 3. Consecutive calls on the same Engine and across distinct Engines get non-colliding seeds
  let (auth_e, _ent_e, _col_v) = @ontology.define_entity(
    BackoffTestEnt::Witness,
    "bo_ent",
    fn(m) { m.registered_int("v") },
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_bo", entities=[auth_e.build_spec()]),
  ])
  let drv1 : &@driver.DatabaseDriver = BackoffStubPgDriver::Instance
  let drv2 : &@driver.DatabaseDriver = BackoffStubPgDriver::Instance
  let eng1 = Engine::new(drv1, plan)
  let eng2 = Engine::new(
    drv2,
    plan,
    retry_base_delay_ms=0,
    retry_max_delay_ms=0,
  )
  assert_eq(eng1.retry_base_delay_ms, 120)
  assert_eq(eng1.retry_max_delay_ms, 4000)
  assert_eq(eng2.retry_base_delay_ms, 0)
  assert_eq(eng2.retry_max_delay_ms, 0)

  let r1a = eng1.new_retry_rng()
  let r1b = eng1.new_retry_rng()
  let r2a = eng2.new_retry_rng()
  let v1a = r1a.next_u64()
  let v1b = r1b.next_u64()
  let v2a = r2a.next_u64()
  assert_true(v1a != v1b)
  assert_true(v1a != v2a)
  assert_true(v1b != v2a)
}
