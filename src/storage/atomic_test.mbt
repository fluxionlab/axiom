///|
priv suberror AtomicTestRollback {
  IntentionalRollback
}

///|
fn build_atomic_test_schema() -> @core.Schema raise @core.SchemaError {
  let wallet = @core.Entity::new(
    "Wallet",
    identity=Some(@core.EntityIdentity::new("by_code", ["code"])),
    properties=[
      @core.Property::string("code"),
      @core.Property::int("balance", nullable=true),
      @core.Property::float("score", nullable=true),
      @core.Property::string("owner", nullable=true),
      @core.Property::boolean("locked", nullable=true),
      @core.Property::json("meta", nullable=true),
    ],
  )
  let with_default = (name : String, type_ : @core.ScalarType, value : Json) => {
    @core.RealDictionary::new(
      name,
      type_,
      default_value=Some(@core.DefaultValueSpec::literal(value)),
    )
  }
  @core.Schema::new(
    entities=[wallet],
    dictionaries=[
      with_default("counter_from_100", Int, 100),
      ..Array::makei(6, round => {
        with_default("race_declared_\{round}", String, "init")
      }),
    ],
  )
}

///|
async fn assert_real_dictionary_only(driver : &@driver.DatabaseDriver) -> Unit {
  match driver.dialect() {
    @driver.Dialect::Sqlite => {
      let dict_rows = driver.query(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [@driver.SqlValue::Text(@storage.real_dictionary_table_name)],
      )
      assert_eq(dict_rows.length(), 1)
      let rogue_rows = driver.query(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [@driver.SqlValue::Text("_ComputationState_")],
      )
      assert_eq(rogue_rows.length(), 0)
    }
    @driver.Dialect::Postgres => {
      let dict_rows = driver.query(
        "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename = $1",
        [@driver.SqlValue::Text(@storage.real_dictionary_table_name)],
      )
      assert_eq(dict_rows.length(), 1)
      let rogue_rows = driver.query(
        "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tablename = $1",
        [@driver.SqlValue::Text("_ComputationState_")],
      )
      assert_eq(rogue_rows.length(), 0)
    }
  }
}

///|
async fn run_atomic_parity_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_atomic_test_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  assert_real_dictionary_only(driver)

  let events : Array[@storage.RecordMutationEvent] = []
  let w = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Wallet",
    Map([
      ("code", @driver.SqlValue::Text("W1")),
      ("meta", @driver.SqlValue::Text("{\"b\": 2, \"a\": 1}")),
    ]),
    events,
  )
  let wid = w.id().unwrap()

  // 1. RecordField atomic_increment: NULL -> +5 -> +7 -> -2
  let bal_target = @storage.AtomicTarget::RecordField(
    entity="Wallet",
    record_id=wid,
    property="balance",
  )
  assert_eq(
    storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      bal_target,
      @driver.SqlValue::Int(5L),
    ),
    @driver.SqlValue::Int(5L),
  )
  assert_eq(
    storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      bal_target,
      @driver.SqlValue::Int(7L),
    ),
    @driver.SqlValue::Int(12L),
  )
  assert_eq(
    storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      bal_target,
      @driver.SqlValue::Int(-2L),
    ),
    @driver.SqlValue::Int(10L),
  )

  // Float RecordField atomic_increment
  let score_target = @storage.AtomicTarget::RecordField(
    entity="Wallet",
    record_id=wid,
    property="score",
  )
  assert_eq(
    storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      score_target,
      @driver.SqlValue::Float(1.5),
    ),
    @driver.SqlValue::Float(1.5),
  )
  assert_eq(
    storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      score_target,
      @driver.SqlValue::Float(2.25),
    ),
    @driver.SqlValue::Float(3.75),
  )

  // Missing record raises RecordNotFound
  let mut saw_not_found = false
  try {
    let _ = storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      @storage.AtomicTarget::RecordField(
        entity="Wallet",
        record_id="missing_id",
        property="balance",
      ),
      @driver.SqlValue::Int(1L),
    )
  } catch {
    @storage.StorageError::RecordNotFound(entity="Wallet", id="missing_id") =>
      saw_not_found = true
    _ => ()
  }
  assert_true(saw_not_found)

  // Immutable identity property rejects atomic mutation
  let mut saw_ident_err = false
  try {
    let _ = storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      @storage.AtomicTarget::RecordField(
        entity="Wallet",
        record_id=wid,
        property="code",
      ),
      @driver.SqlValue::Text("W1"),
      @driver.SqlValue::Text("W2"),
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_ident_err = true
    _ => ()
  }
  assert_true(saw_ident_err)

  // 2. RecordField scalar atomic_compare_and_set (existing, mismatch, NULL + default_value, Bool)
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      bal_target,
      @driver.SqlValue::Int(99L),
      @driver.SqlValue::Int(100L),
    ),
    false,
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      bal_target,
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Int(25L),
    ),
    true,
  )
  let reloaded = storage
    .find_one(
      driver,
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wid)),
    )
    .unwrap()
  assert_eq(reloaded.get("balance"), Some(@driver.SqlValue::Int(25L)))

  // NULL column with default_value fallback
  let owner_target = @storage.AtomicTarget::RecordField(
    entity="Wallet",
    record_id=wid,
    property="owner",
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      owner_target,
      @driver.SqlValue::Text("wrong"),
      @driver.SqlValue::Text("alice"),
      default_value=Some(@driver.SqlValue::Text("unassigned")),
    ),
    false,
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      owner_target,
      @driver.SqlValue::Text("unassigned"),
      @driver.SqlValue::Text("alice"),
      default_value=Some(@driver.SqlValue::Text("unassigned")),
    ),
    true,
  )

  // Bool column starting from NULL (expected = Null) -> true -> false
  let locked_target = @storage.AtomicTarget::RecordField(
    entity="Wallet",
    record_id=wid,
    property="locked",
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      locked_target,
      @driver.SqlValue::Null,
      @driver.SqlValue::Bool(true),
    ),
    true,
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      locked_target,
      @driver.SqlValue::Bool(false),
      @driver.SqlValue::Bool(true),
    ),
    false,
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      locked_target,
      @driver.SqlValue::Bool(true),
      @driver.SqlValue::Bool(false),
    ),
    true,
  )

  // 3. RecordField JSON canonical atomic_compare_and_set (key-order & whitespace insensitive)
  let meta_target = @storage.AtomicTarget::RecordField(
    entity="Wallet",
    record_id=wid,
    property="meta",
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      meta_target,
      @driver.SqlValue::Text("{\"a\":1,\"b\":999}"),
      @driver.SqlValue::Text("{\"a\":2,\"b\":2}"),
    ),
    false,
  )
  assert_eq(
    storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      meta_target,
      @driver.SqlValue::Text("{\"a\":1,\"b\":2}"),
      @driver.SqlValue::Text("{\"v\":2,\"ok\":true}"),
    ),
    true,
  )

  // 4. GlobalKey (_RealDictionary_) atomic_increment (Int & Float) & get_global_value
  assert_eq(
    storage.atomic_increment_global(
      @kernel.Cap::mint(),
      driver,
      "seq_orders",
      @driver.SqlValue::Int(1L),
    ),
    @driver.SqlValue::Int(1L),
  )
  assert_eq(
    storage.atomic_increment_global(
      @kernel.Cap::mint(),
      driver,
      "seq_orders",
      @driver.SqlValue::Int(5L),
    ),
    @driver.SqlValue::Int(6L),
  )
  assert_eq(
    storage.get_global_value(driver, "seq_orders"),
    Some(@driver.SqlValue::Int(6L)),
  )
  assert_eq(
    storage.atomic_increment_global(
      @kernel.Cap::mint(),
      driver,
      "rate_acc",
      @driver.SqlValue::Float(0.5),
    ),
    @driver.SqlValue::Float(0.5),
  )
  assert_eq(
    storage.atomic_increment_global(
      @kernel.Cap::mint(),
      driver,
      "rate_acc",
      @driver.SqlValue::Float(1.25),
    ),
    @driver.SqlValue::Float(1.75),
  )

  // 5. GlobalKey atomic_compare_and_set: absent key first-write, existing key CAS, JSON key CAS
  assert_eq(
    storage.atomic_compare_and_set_global(
      @kernel.Cap::mint(),
      driver,
      "lease_owner",
      @driver.SqlValue::Text("wrong_default"),
      @driver.SqlValue::Text("worker_1"),
      default_value=Some(@driver.SqlValue::Text("none")),
    ),
    false,
  )
  assert_eq(storage.get_global_value(driver, "lease_owner"), None)
  assert_eq(
    storage.atomic_compare_and_set_global(
      @kernel.Cap::mint(),
      driver,
      "lease_owner",
      @driver.SqlValue::Text("none"),
      @driver.SqlValue::Text("worker_1"),
      default_value=Some(@driver.SqlValue::Text("none")),
    ),
    true,
  )
  assert_eq(
    storage.get_global_value(driver, "lease_owner"),
    Some(@driver.SqlValue::Text("worker_1")),
  )
  assert_eq(
    storage.atomic_compare_and_set_global(
      @kernel.Cap::mint(),
      driver,
      "lease_owner",
      @driver.SqlValue::Text("worker_1"),
      @driver.SqlValue::Text("worker_2"),
    ),
    true,
  )
  assert_eq(
    storage.get_global_value(driver, "lease_owner"),
    Some(@driver.SqlValue::Text("worker_2")),
  )

  // Global JSON canonical CAS
  storage.set_global_value(
    @kernel.Cap::mint(),
    driver,
    "cfg_json",
    @driver.SqlValue::Text("{\"z\": 9, \"a\": 1}"),
  )
  assert_eq(
    storage.atomic_compare_and_set_global(
      @kernel.Cap::mint(),
      driver,
      "cfg_json",
      @driver.SqlValue::Text("{\"a\":1,\"z\":9}"),
      @driver.SqlValue::Text("{\"a\":2,\"z\":9}"),
    ),
    true,
  )

  // 6. Transaction reuse: *_in_tx rolls back cleanly when enclosing transaction fails
  let mut rolled_back = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let _ = storage.atomic_increment_global_in_tx(
        @kernel.Cap::mint(),
        tx,
        "seq_orders",
        @driver.SqlValue::Int(100L),
      )
      assert_eq(
        storage.get_global_value_in_tx(tx, "seq_orders"),
        Some(@driver.SqlValue::Int(106L)),
      )
      raise AtomicTestRollback::IntentionalRollback
    })
  } catch {
    AtomicTestRollback::IntentionalRollback => rolled_back = true
    _ => ()
  }
  assert_true(rolled_back)
  assert_eq(
    storage.get_global_value(driver, "seq_orders"),
    Some(@driver.SqlValue::Int(6L)),
  )
}

///|
async test "storage.atomic (compare_and_set & increment for record & global state, including real PG multi-connection contention)" {
  // 1. SQLite parity
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_atomic_parity_suite(sqlite)
  sqlite.close()

  // 2. Real PostgreSQL parity + multi-connection contention (>= 5 rounds per race)
  let _ : Unit = @driver.with_isolated_pg_db("c2_s6", max_connections=12, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_atomic_parity_suite(pg_drv)

    let schema = build_atomic_test_schema()
    let storage = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    let events : Array[@storage.RecordMutationEvent] = []
    let hot = storage.create(
      @kernel.Cap::mint(),
      pg_drv,
      "Wallet",
      Map([
        ("code", @driver.SqlValue::Text("HOT")),
        ("balance", @driver.SqlValue::Int(0L)),
        ("meta", @driver.SqlValue::Text("{\"rev\":0}")),
      ]),
      events,
    )
    let hot_id = hot.id().unwrap()

    let pg2 = @driver.PostgresDriver::open(pg.url(), max_connections=8)
    errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
      @driver.DatabaseDriver::close(pg2) catch {
        _ => ()
      }
    })
    let pg2_drv : &@driver.DatabaseDriver = pg2
    let storage2 = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)

    let rounds = 6
    let workers = 6

    // Race A: Concurrent RecordField atomic_increment across two PG pools (6 rounds x 6 workers = 36)
    let rec_target = @storage.AtomicTarget::RecordField(
      entity="Wallet",
      record_id=hot_id,
      property="balance",
    )
    for round = 0; round < rounds; round = round + 1 {
      let returned : Array[Int64] = []
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < workers; w = w + 1 {
          let idx = w
          tasks.push(
            group.spawn(async fn() {
              let v = if idx % 2 == 0 {
                storage.atomic_increment(
                  @kernel.Cap::mint(),
                  pg_drv,
                  rec_target,
                  @driver.SqlValue::Int(1L),
                )
              } else {
                storage2.atomic_increment(
                  @kernel.Cap::mint(),
                  pg2_drv,
                  rec_target,
                  @driver.SqlValue::Int(1L),
                )
              }
              v.as_int().unwrap()
            }),
          )
        }
        for t in tasks {
          returned.push(t.wait())
        }
      })
      returned.sort()
      let base = (round * workers).to_int64()
      for i = 0; i < workers; i = i + 1 {
        assert_eq(returned[i], base + (i + 1).to_int64())
      }
    }
    let hot_after = storage
      .find_one(
        pg_drv,
        "Wallet",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hot_id)),
      )
      .unwrap()
    assert_eq(
      hot_after.get("balance"),
      Some(@driver.SqlValue::Int((rounds * workers).to_int64())),
    )

    // Race B: Concurrent GlobalKey atomic_increment starting from absent key (6 rounds x 6 workers = 36), which starts
    // at zero or at the default that its dictionary declares
    for one in [("hot_global_counter", 0L), ("counter_from_100", 100L)] {
      let (key, start) = one
      for round = 0; round < rounds; round = round + 1 {
        let returned : Array[Int64] = []
        @async.with_task_group(async fn(group) {
          let tasks = []
          for w = 0; w < workers; w = w + 1 {
            let idx = w
            tasks.push(
              group.spawn(async fn() {
                let v = if idx % 2 == 0 {
                  storage.atomic_increment_global(
                    @kernel.Cap::mint(),
                    pg_drv,
                    key,
                    @driver.SqlValue::Int(1L),
                  )
                } else {
                  storage2.atomic_increment_global(
                    @kernel.Cap::mint(),
                    pg2_drv,
                    key,
                    @driver.SqlValue::Int(1L),
                  )
                }
                v.as_int().unwrap()
              }),
            )
          }
          for t in tasks {
            returned.push(t.wait())
          }
        })
        returned.sort()
        let base = start + (round * workers).to_int64()
        for i = 0; i < workers; i = i + 1 {
          assert_eq(returned[i], base + (i + 1).to_int64())
        }
      }
      assert_eq(
        storage.get_global_value(pg_drv, key),
        Some(@driver.SqlValue::Int(start + (rounds * workers).to_int64())),
      )
    }

    // Race C: Concurrent RecordField scalar CAS (6 rounds x 6 contenders -> strictly 1 winner per round)
    let cas_rec = storage.create(
      @kernel.Cap::mint(),
      pg_drv,
      "Wallet",
      Map([
        ("code", @driver.SqlValue::Text("CAS_REC")),
        ("balance", @driver.SqlValue::Int(0L)),
        ("meta", @driver.SqlValue::Text("{\"rev\":0}")),
      ]),
      events,
    )
    let cas_rec_id = cas_rec.id().unwrap()
    let cas_bal_target = @storage.AtomicTarget::RecordField(
      entity="Wallet",
      record_id=cas_rec_id,
      property="balance",
    )
    let cas_meta_target = @storage.AtomicTarget::RecordField(
      entity="Wallet",
      record_id=cas_rec_id,
      property="meta",
    )
    for round = 0; round < rounds; round = round + 1 {
      let expected_v = @driver.SqlValue::Int(round.to_int64())
      let next_v = @driver.SqlValue::Int((round + 1).to_int64())
      let mut winners = 0
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < workers; w = w + 1 {
          let idx = w
          tasks.push(
            group.spawn(async fn() {
              if idx % 2 == 0 {
                storage.atomic_compare_and_set(
                  @kernel.Cap::mint(),
                  pg_drv,
                  cas_bal_target,
                  expected_v,
                  next_v,
                )
              } else {
                storage2.atomic_compare_and_set(
                  @kernel.Cap::mint(),
                  pg2_drv,
                  cas_bal_target,
                  expected_v,
                  next_v,
                )
              }
            }),
          )
        }
        for t in tasks {
          if t.wait() {
            winners = winners + 1
          }
        }
      })
      assert_eq(winners, 1)
    }

    // Race D: Concurrent RecordField JSON CAS with overlapping tx hold (verifies FOR UPDATE serialization)
    for round = 0; round < rounds; round = round + 1 {
      let expected_json = @driver.SqlValue::Text(
        "{\"rev\": " + round.to_string() + "}",
      )
      let next_json = @driver.SqlValue::Text(
        "{\"rev\":" + (round + 1).to_string() + "}",
      )
      let mut winners = 0
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < 4; w = w + 1 {
          tasks.push(
            group.spawn(async fn() {
              @driver.with_transaction(@kernel.Cap::mint(), pg_drv, async fn(
                tx,
              ) {
                let ok = storage.atomic_compare_and_set_in_tx(
                  @kernel.Cap::mint(),
                  tx,
                  cas_meta_target,
                  expected_json,
                  next_json,
                  [],
                  supports_for_update=Some(
                    pg_drv.capabilities().supports_for_update,
                  ),
                )
                if ok {
                  @async.sleep(10)
                }
                ok
              })
            }),
          )
        }
        for t in tasks {
          if t.wait() {
            winners = winners + 1
          }
        }
      })
      assert_eq(winners, 1)
    }

    // Race E: Concurrent GlobalKey absent-key atomic first-write CAS (6 rounds x 6 contenders -> strictly 1 winner): what counts for
    // no row is what the caller says, or the default that the dictionary declares
    for
      one in [
        ("race_init_", Some(@driver.SqlValue::Text("init"))),
        ("race_declared_", None),
      ] {
      let (name, default_value) = one
      for round = 0; round < rounds; round = round + 1 {
        let key = name + round.to_string()
        let mut winners = 0
        let mut winner_tag = ""
        @async.with_task_group(async fn(group) {
          let tasks = []
          for w = 0; w < workers; w = w + 1 {
            let tag = "w_" + w.to_string()
            let idx = w
            tasks.push(
              group.spawn(async fn() {
                let ok = if idx % 2 == 0 {
                  storage.atomic_compare_and_set_global(
                    @kernel.Cap::mint(),
                    pg_drv,
                    key,
                    @driver.SqlValue::Text("init"),
                    @driver.SqlValue::Text(tag),
                    default_value~,
                  )
                } else {
                  storage2.atomic_compare_and_set_global(
                    @kernel.Cap::mint(),
                    pg2_drv,
                    key,
                    @driver.SqlValue::Text("init"),
                    @driver.SqlValue::Text(tag),
                    default_value~,
                  )
                }
                (ok, tag)
              }),
            )
          }
          for t in tasks {
            let (ok, tag) = t.wait()
            if ok {
              winners = winners + 1
              winner_tag = tag
            }
          }
        })
        assert_eq(winners, 1)
        assert_eq(
          storage.get_global_value(pg_drv, key),
          Some(@driver.SqlValue::Text(winner_tag)),
        )
      }
    }

    // Race F: Concurrent GlobalKey existing-row FOR UPDATE CAS with explicit tx overlap (6 rounds x 4 contenders -> strictly 1 winner)
    storage.set_global_value(
      @kernel.Cap::mint(),
      pg_drv,
      "race_existing",
      @driver.SqlValue::Int(0L),
    )
    for round = 0; round < rounds; round = round + 1 {
      let expected_v = @driver.SqlValue::Int(round.to_int64())
      let next_v = @driver.SqlValue::Int((round + 1).to_int64())
      let mut winners = 0
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < 4; w = w + 1 {
          tasks.push(
            group.spawn(async fn() {
              @driver.with_transaction(@kernel.Cap::mint(), pg_drv, async fn(
                tx,
              ) {
                let ok = storage.atomic_compare_and_set_global_in_tx(
                  @kernel.Cap::mint(),
                  tx,
                  "race_existing",
                  expected_v,
                  next_v,
                  supports_for_update=Some(
                    pg_drv.capabilities().supports_for_update,
                  ),
                )
                if ok {
                  @async.sleep(10)
                }
                ok
              })
            }),
          )
        }
        for t in tasks {
          if t.wait() {
            winners = winners + 1
          }
        }
      })
      assert_eq(winners, 1)
      assert_eq(storage.get_global_value(pg_drv, "race_existing"), Some(next_v))
    }

    @driver.DatabaseDriver::close(pg2)
  })
}
