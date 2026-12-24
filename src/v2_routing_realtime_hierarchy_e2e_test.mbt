///|
/// End-to-end SQL query count verification for `RealTimeHandle` targeted `_ClockTick_`
/// wake-up via `ScheduledTriggerEngine::drain_due_triggers` on a large (>= 500 rows)
/// host table across SQLite and PostgreSQL (`native` + `js`).

///|
priv struct RootSqlSpyTx {
  inner : &@axiom.TransactionConn
  sqls : Array[String]
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn execute(self, sql, params) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @axiom.TransactionConn for RootSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct RootSqlSpyDriver {
  inner : &@axiom.DatabaseDriver
  sqls : Array[String]
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let wrapped : RootSqlSpyTx = { inner: tx, sqls: self.sqls, }
  (wrapped : &@axiom.TransactionConn)
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @axiom.DatabaseDriver for RootSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
async test "realtime_targeted_wakeup_no_full_scan" {
  let lease = @axiom.Entity::new("LargeLease", properties=[
    @axiom.Property::int("expires_at"),
    @axiom.Property::boolean(
      "expired",
      computation=Some(
        @axiom.ComputationSpec::RealTime(
          @axiom.RealTimeSpec::new(
            callback_name="large_lease_expired",
            next_recompute_name=Some("large_lease_next"),
            attribute_query=["expires_at"],
          ),
        ),
      ),
    ),
  ])
  let sibling = @axiom.Entity::new("OtherTimedRow", properties=[
    @axiom.Property::int("expires_at"),
    @axiom.Property::boolean(
      "expired",
      computation=Some(
        @axiom.ComputationSpec::RealTime(
          @axiom.RealTimeSpec::new(
            callback_name="large_lease_expired",
            next_recompute_name=Some("large_lease_next"),
            attribute_query=["expires_at"],
          ),
        ),
      ),
    ),
  ])
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new("large_rt_mod", entities=[lease, sibling]),
  ])

  let run_on = async fn(
    base_drv : &@axiom.DatabaseDriver,
    label : String,
  ) -> Unit raise Error {
    let spy : RootSqlSpyDriver = { inner: base_drv, sqls: [], }
    let spy_drv : &@axiom.DatabaseDriver = (spy : &@axiom.DatabaseDriver)
    let clock = @axiom.ManualClock::new(initial_ms=1_000_000L)
    let callbacks = @axiom.ComputationCallbacks::new()
    callbacks.register_realtime_value("large_lease_expired", fn(
      _ctx,
      now_ms,
      deps,
    ) {
      let exp = match deps.host_record() {
        Some(h) =>
          match h.get("expires_at") {
            Some(@axiom.SqlValue::Int(v)) => v
            _ => 0L
          }
        None => 0L
      }
      @axiom.SqlValue::Bool(now_ms >= exp)
    })
    callbacks.register_realtime_next("large_lease_next", fn(
      _ctx,
      now_ms,
      deps,
    ) {
      let exp = match deps.host_record() {
        Some(h) =>
          match h.get("expires_at") {
            Some(@axiom.SqlValue::Int(v)) => v
            _ => 0L
          }
        None => 0L
      }
      if now_ms < exp {
        Some(exp)
      } else {
        None
      }
    })
    let reg = @axiom.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    )
    let trig_engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
    let ctrl = @axiom.Controller::new(
      schema,
      spy_drv,
      registry=reg,
      clock=(clock : &@axiom.Clock),
    )
    trig_engine.attach(ctrl)
    ctrl.setup()

    // Seed 500+ rows in LargeLease: 495 bulk-inserted rows + 5 future armed rows + 1 target due row (`lease_target_250`)
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), spy_drv, async fn(
      tx,
    ) {
      let evs : Array[@axiom.RecordMutationEvent] = []
      for i = 0; i < 495; i = i + 1 {
        let _ = ctrl
          .storage(@kernel.Cap::mint())
          .create_in_tx(
            @kernel.Cap::mint(),
            tx,
            "LargeLease",
            Map([
              ("id", @axiom.SqlValue::Text("lease_bulk_" + i.to_string())),
              ("expires_at", @axiom.SqlValue::Int(9_000_000L)),
              ("expired", @axiom.SqlValue::Bool(false)),
            ]),
            evs,
          )
      }
    })
    for i = 0; i < 5; i = i + 1 {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "LargeLease",
          Map([
            ("id", @axiom.SqlValue::Text("lease_future_" + i.to_string())),
            (
              "expires_at",
              @axiom.SqlValue::Int(8_000_000L + i.to_int64() * 1000L),
            ),
          ]),
        )
    }
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "OtherTimedRow",
        Map([
          ("id", @axiom.SqlValue::Text("other_row_1")),
          ("expires_at", @axiom.SqlValue::Int(8_500_000L)),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LargeLease",
        Map([
          ("id", @axiom.SqlValue::Text("lease_target_250")),
          ("expires_at", @axiom.SqlValue::Int(1_000_500L)),
        ]),
      )
    assert_eq(ctrl.count("LargeLease"), 501L)

    // Advance clock so ONLY `lease_target_250` is due, then drain via ScheduledTriggerEngine
    clock.set(1_001_000L)
    spy.sqls.clear()
    let outcomes = trig_engine.drain_due_triggers(
      ctrl,
      lease_owner="worker_rt_perf",
      now_ms=Some(1_001_000L),
    )
    assert_eq(outcomes.length(), 1, msg=label + ": exactly 1 due trigger fired")
    match outcomes[0] {
      @axiom.DrainTriggerOutcome::Fired(
        host_entity="LargeLease",
        record_id="lease_target_250",
        mutation_count~,
        ..
      ) => assert_true(mutation_count >= 1)
      _ => fail(label + ": unexpected drain outcome for lease_target_250")
    }

    // Verify ZERO full-table scans on LargeLease or OtherTimedRow and O(1) total SQL queries!
    let mut lease_selects = 0
    let mut lease_unfiltered_scans = 0
    let mut other_row_queries = 0
    let mut dict_queries = 0
    for sql in spy.sqls {
      let upper = sql.to_upper()
      if sql.contains("LargeLease") && upper.has_prefix("SELECT") {
        lease_selects = lease_selects + 1
        // A full table scan via find_all_host_ids emits `WHERE 1 = 1` without an `"id" =` predicate
        if !sql.contains("\"id\" =") {
          lease_unfiltered_scans = lease_unfiltered_scans + 1
        }
      }
      if sql.contains("OtherTimedRow") {
        other_row_queries = other_row_queries + 1
      }
      if sql.contains("_RealDictionary_") {
        dict_queries = dict_queries + 1
      }
    }
    assert_eq(
      lease_unfiltered_scans,
      0,
      msg=label +
        ": targeted _ClockTick_ wakeup must perform 0 full-table scans on LargeLease",
    )
    assert_eq(
      other_row_queries,
      0,
      msg=label +
        ": targeted _ClockTick_ for LargeLease must touch OtherTimedRow 0 times",
    )
    assert_true(
      lease_selects <= 4,
      msg=label +
        ": expected O(1) SELECTs on LargeLease (<= 4), got " +
        lease_selects.to_string(),
    )
    assert_true(
      dict_queries <= 12,
      msg=label +
        ": expected O(1) _RealDictionary_ queries (<= 12), got " +
        dict_queries.to_string(),
    )

    // Verify target row transitioned to expired=true while sibling & future rows stayed false
    let target_row = ctrl
      .find_one(
        "LargeLease",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("lease_target_250")),
      )
      .unwrap()
    assert_eq(target_row.get("expired"), Some(@axiom.SqlValue::Bool(true)))
    let future_row = ctrl
      .find_one(
        "LargeLease",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("lease_future_0")),
      )
      .unwrap()
    assert_eq(future_row.get("expired"), Some(@axiom.SqlValue::Bool(false)))
    let bulk_row = ctrl
      .find_one(
        "LargeLease",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("lease_bulk_0")),
      )
      .unwrap()
    assert_eq(bulk_row.get("expired"), Some(@axiom.SqlValue::Bool(false)))
  }

  let sq = @axiom.SqliteDriver::open(":memory:")
  run_on((sq : &@axiom.DatabaseDriver), "SQLite")
  @axiom.close_driver((sq : &@axiom.DatabaseDriver))

  let _ : Unit = @axiom.with_isolated_pg_db("rt_targeted_500", async fn(pg) {
    run_on((pg : &@axiom.DatabaseDriver), "PostgreSQL")
  })
}
