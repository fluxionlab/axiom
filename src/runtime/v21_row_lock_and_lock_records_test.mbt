///|
fn build_row_locking_test_schema() -> @core.Schema raise @core.SchemaError {
  // Declare Child BEFORE Parent to prove `lock_records` uses FK topological order
  // (`ERStorage::entity_creation_order()`), NOT declaration order or alphabetical order!
  // Alphabetically: "ZParent" > "AChild", declaration: AChild before ZParent,
  // FK topology: ZParent (referenced parent) MUST precede AChild (referencing child)!
  let child_ent = @core.Entity::new("AChild", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("counter", nullable=false),
  ])
  let parent_ent = @core.Entity::new("ZParent", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("counter", nullable=false),
  ])
  let active_child_view = @core.Entity::filtered(
    "ActiveAChild",
    base_entity="AChild",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("active")),
    ),
  )
  let parent_children = @core.Relation::new(
    name=Some("ZParentChildren"),
    source="ZParent",
    source_property="children",
    target="AChild",
    target_property="parent",
    cardinality=@core.Cardinality::OneToMany,
  )
  let lock_action = @core.Interaction::new(
    name="LockAndBump",
    action=@core.Action::new(
      "lock_and_bump",
      kind=@core.ActionKind::Custom("lock_and_bump"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "reverse",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=false,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "row_locking_mod",
      entities=[child_ent, parent_ent, active_child_view],
      relations=[parent_children],
      interactions=[lock_action],
    ),
  ])
}

///|
async fn run_row_locking_parity_suite(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = build_row_locking_test_schema()
  let ctrl = @runtime.Controller::new(schema, drv)

  // Verify topological order puts ZParent before AChild despite alphabetical & declaration order
  let topo = ctrl.storage(@kernel.Cap::mint()).entity_creation_order()
  let mut idx_parent = -1
  let mut idx_child = -1
  for i = 0; i < topo.length(); i = i + 1 {
    if topo[i] == "ZParent" {
      idx_parent = i
    }
    if topo[i] == "AChild" {
      idx_child = i
    }
  }
  assert_true(idx_parent >= 0 && idx_child >= 0 && idx_parent < idx_child)

  let locked_ids_from_action : Array[String] = []
  ctrl.register_action("LockAndBump", async fn(wctx, ctx) {
    let reverse_order = match ctx.payload.get("reverse") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    let targets = if reverse_order {
      [
        @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
        @runtime.LockRecordTarget::new("ZParent", "p2"),
        @runtime.LockRecordTarget::new("AChild", "c1"),
        @runtime.LockRecordTarget::new("ZParent", "p1"),
        @runtime.LockRecordTarget::new("AChild", "c2"),
        @runtime.LockRecordTarget::new("ZParent", "p1"),
      ]
    } else {
      [
        @runtime.LockRecordTarget::new("ZParent", "p1"),
        @runtime.LockRecordTarget::new("AChild", "c1"),
        @runtime.LockRecordTarget::new("ZParent", "p2"),
        @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
      ]
    }
    let recs = wctx.lock_records(targets)
    locked_ids_from_action.clear()
    for r in recs {
      locked_ids_from_action.push(r.id().unwrap_or(""))
    }
    // Exercise ActionWriteContext::find_one / find_records with for_update & lock_mode
    let p1_opt = wctx.find_one(
      "ZParent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      for_update=true,
    )
    assert_eq(p1_opt.unwrap().id(), Some("p1"))
    let c_rows = wctx.find_records(
      "AChild",
      for_update=true,
      lock_mode=Some(@storage.RowLockMode::ForShare),
    )
    assert_eq(c_rows.length(), 2)
    // Bump counters on both ZParent and AChild
    for pid in ["p1", "p2"] {
      let p = wctx
        .find_one(
          "ZParent",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
          lock_mode=Some(@storage.RowLockMode::ForUpdate),
        )
        .unwrap()
      let cur = p.get("counter").unwrap().as_int().unwrap()
      let _ = wctx.update_fact(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
        Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
      )
    }
    for cid in ["c1", "c2"] {
      let c = wctx
        .find_one(
          "AChild",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
          for_update=true,
        )
        .unwrap()
      let cur = c.get("counter").unwrap().as_int().unwrap()
      let _ = wctx.update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
        Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
      )
    }
  })

  ctrl.setup()

  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::default(),
    async fn(bt) {
      let _ = bt.create_fact(
        "ZParent",
        Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("name", @driver.SqlValue::Text("parent1")),
          ("counter", @driver.SqlValue::Int(0L)),
        ]),
      )
      let _ = bt.create_fact(
        "ZParent",
        Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("name", @driver.SqlValue::Text("parent2")),
          ("counter", @driver.SqlValue::Int(0L)),
        ]),
      )
      let _ = bt.create_fact(
        "AChild",
        Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("status", @driver.SqlValue::Text("active")),
          ("counter", @driver.SqlValue::Int(0L)),
          ("parent", @driver.SqlValue::Text("p1")),
        ]),
      )
      let _ = bt.create_fact(
        "AChild",
        Map([
          ("id", @driver.SqlValue::Text("c2")),
          ("status", @driver.SqlValue::Text("active")),
          ("counter", @driver.SqlValue::Int(0L)),
          ("parent", @driver.SqlValue::Text("p2")),
        ]),
      )
      ()
    },
  )

  // 1. ActionWriteContext::lock_records returns deterministic topological + id-ascending order
  //    regardless of scrambled input, duplicates, or FilteredEntity view aliases
  let res1 = ctrl.dispatch(
    "LockAndBump",
    @runtime.InteractionContext::new(
      payload=Map([("reverse", @driver.SqlValue::Bool(true))]),
    ),
  )
  assert_true(res1.error is None)
  assert_eq(locked_ids_from_action, ["p1", "p2", "c1", "c2"])

  let res2 = ctrl.dispatch(
    "LockAndBump",
    @runtime.InteractionContext::new(
      payload=Map([("reverse", @driver.SqlValue::Bool(false))]),
    ),
  )
  assert_true(res2.error is None)
  assert_eq(locked_ids_from_action, ["p1", "p2", "c1", "c2"])

  // 2. BusinessTransactionScope::find_one / find_records / lock_records parity + unknown entity error
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::default(),
    async fn(bt) {
      let p_one = bt.find_one(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2")),
        for_update=true,
      )
      assert_eq(p_one.unwrap().id(), Some("p2"))
      let p_all = bt.find_records(
        "ZParent",
        for_update=true,
        lock_mode=Some(@storage.RowLockMode::None),
      )
      assert_eq(p_all.length(), 2)
      let locked = bt.lock_records(
        [
          @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
          @runtime.LockRecordTarget::new("ZParent", "p2"),
          @runtime.LockRecordTarget::new("ActiveAChild", "c1"),
          @runtime.LockRecordTarget::new("ZParent", "p1"),
        ],
        lock_mode=@storage.RowLockMode::ForShare,
      )
      locked.map(fn(r) { r.id().unwrap_or("") })
    },
  )
  assert_eq(bt_res.value, ["p1", "p2", "c1", "c2"])

  // Unknown entity target in lock_records fails with StorageError::UnknownEntity
  let mut saw_unknown = false
  try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::default(),
      async fn(bt) {
        let _ = bt.lock_records([
          @runtime.LockRecordTarget::new("DoesNotExist", "x1"),
        ])
        ()
      },
    )
  } catch {
    @runtime.RuntimeError::Storage(@storage.StorageError::UnknownEntity(_)) =>
      saw_unknown = true
    _ => fail("expected UnknownEntity from lock_records")
  }
  assert_true(saw_unknown)
}

///|
async test "sqlite + pg parity for find_one/find_records row locking and topological lock_records" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_row_locking_parity_suite(sq)
  sq.close()

  let _ : Unit = @driver.with_isolated_pg_db(
    "v21_lock_par",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_row_locking_parity_suite(pg_drv)
    },
  )
}

///|
async test "pg concurrent FOR UPDATE SKIP LOCKED and reverse-order lock_records zero AB-BA deadlock" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_lock_pg", max_connections=8, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let schema = build_row_locking_test_schema()
    let ctrl = @runtime.Controller::new(schema, pg_drv)

    ctrl.register_action("LockAndBump", async fn(wctx, ctx) {
      let reverse_order = match ctx.payload.get("reverse") {
        Some(@driver.SqlValue::Bool(b)) => b
        _ => false
      }
      let targets = if reverse_order {
        [
          @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
          @runtime.LockRecordTarget::new("AChild", "c1"),
          @runtime.LockRecordTarget::new("ZParent", "p2"),
          @runtime.LockRecordTarget::new("ZParent", "p1"),
        ]
      } else {
        [
          @runtime.LockRecordTarget::new("ZParent", "p1"),
          @runtime.LockRecordTarget::new("ZParent", "p2"),
          @runtime.LockRecordTarget::new("AChild", "c1"),
          @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
        ]
      }
      let locked = wctx.lock_records(targets)
      assert_eq(locked.length(), 4)
      @async.sleep(15)
      for pid in ["p1", "p2"] {
        let p = wctx
          .find_one(
            "ZParent",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
          )
          .unwrap()
        let cur = p.get("counter").unwrap().as_int().unwrap()
        let _ = wctx.update_fact(
          "ZParent",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
          Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
        )
      }
      for cid in ["c1", "c2"] {
        let c = wctx
          .find_one(
            "AChild",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
          )
          .unwrap()
        let cur = c.get("counter").unwrap().as_int().unwrap()
        let _ = wctx.update_fact(
          "AChild",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
          Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
        )
      }
    })

    ctrl.setup()

    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::default(),
      async fn(bt) {
        let _ = bt.create_fact(
          "ZParent",
          Map([
            ("id", @driver.SqlValue::Text("p1")),
            ("name", @driver.SqlValue::Text("parent1")),
            ("counter", @driver.SqlValue::Int(0L)),
          ]),
        )
        let _ = bt.create_fact(
          "ZParent",
          Map([
            ("id", @driver.SqlValue::Text("p2")),
            ("name", @driver.SqlValue::Text("parent2")),
            ("counter", @driver.SqlValue::Int(0L)),
          ]),
        )
        let _ = bt.create_fact(
          "AChild",
          Map([
            ("id", @driver.SqlValue::Text("c1")),
            ("status", @driver.SqlValue::Text("active")),
            ("counter", @driver.SqlValue::Int(0L)),
            ("parent", @driver.SqlValue::Text("p1")),
          ]),
        )
        let _ = bt.create_fact(
          "AChild",
          Map([
            ("id", @driver.SqlValue::Text("c2")),
            ("status", @driver.SqlValue::Text("active")),
            ("counter", @driver.SqlValue::Int(0L)),
            ("parent", @driver.SqlValue::Text("p2")),
          ]),
        )
        ()
      },
    )

    // 1. Verify BusinessTransactionScope::find_one(for_update=true) actually acquires PG FOR UPDATE
    //    and find_records(lock_mode=Some(ForUpdateSkipLocked)) skips the locked row!
    //    Use deterministic two-way lock/release handshake instead of bare sleep timing.
    let mut skipped_ids : Array[String] = []
    let mut t1_locked = false
    let mut t2_done = false
    let rc_opts = @runtime.BusinessTransactionOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
    )
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let _ = ctrl.run_in_business_transaction(rc_opts, async fn(bt) {
          let locked = bt.find_one(
            "ZParent",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
            for_update=true,
          )
          assert_eq(locked.unwrap().id(), Some("p1"))
          t1_locked = true
          let mut waited_ms = 0
          while !t2_done && waited_ms < 10_000 {
            @async.sleep(5)
            waited_ms = waited_ms + 5
          }
          assert_true(t2_done)
          ()
        })
      })
      let t2 = group.spawn(async fn() {
        let mut waited_ms = 0
        while !t1_locked && waited_ms < 10_000 {
          @async.sleep(5)
          waited_ms = waited_ms + 5
        }
        assert_true(t1_locked)
        defer {
          t2_done = true
        }
        let res = ctrl.run_in_business_transaction(rc_opts, async fn(bt) {
          let rows = bt.find_records(
            "ZParent",
            lock_mode=Some(@storage.RowLockMode::ForUpdateSkipLocked),
          )
          rows.map(fn(r) { r.id().unwrap_or("") })
        })
        res.value
      })
      skipped_ids = t2.wait()
      t1.wait()
    })
    assert_eq(skipped_ids, ["p2"])

    // 2. Concurrent opposite-order BusinessTransactionScope::lock_records stress (6 rounds x 2 concurrent workers)
    //    max_retries=0 proves ZERO AB-BA deadlocks (no 40P01 retries needed!) and exact counter sum.
    let no_retry_rc = @runtime.BusinessTransactionOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
      max_retries=0,
    )
    for _round = 0; _round < 6; _round = _round + 1 {
      @async.with_task_group(async fn(group) {
        let a = group.spawn(async fn() {
          let _ = ctrl.run_in_business_transaction(no_retry_rc, async fn(bt) {
            let locked = bt.lock_records([
              @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
              @runtime.LockRecordTarget::new("AChild", "c1"),
              @runtime.LockRecordTarget::new("ZParent", "p2"),
              @runtime.LockRecordTarget::new("ZParent", "p1"),
            ])
            assert_eq(locked.length(), 4)
            @async.sleep(10)
            for pid in ["p1", "p2"] {
              let p = bt
                .find_one(
                  "ZParent",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
                )
                .unwrap()
              let cur = p.get("counter").unwrap().as_int().unwrap()
              let _ = bt.update_fact(
                "ZParent",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
                Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
              )
            }
            for cid in ["c1", "c2"] {
              let c = bt
                .find_one(
                  "AChild",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
                )
                .unwrap()
              let cur = c.get("counter").unwrap().as_int().unwrap()
              let _ = bt.update_fact(
                "AChild",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
                Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
              )
            }
            ()
          })
        })
        let b = group.spawn(async fn() {
          let _ = ctrl.run_in_business_transaction(no_retry_rc, async fn(bt) {
            let locked = bt.lock_records([
              @runtime.LockRecordTarget::new("ZParent", "p1"),
              @runtime.LockRecordTarget::new("ZParent", "p2"),
              @runtime.LockRecordTarget::new("AChild", "c1"),
              @runtime.LockRecordTarget::new("ActiveAChild", "c2"),
            ])
            assert_eq(locked.length(), 4)
            @async.sleep(10)
            for pid in ["p1", "p2"] {
              let p = bt
                .find_one(
                  "ZParent",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
                )
                .unwrap()
              let cur = p.get("counter").unwrap().as_int().unwrap()
              let _ = bt.update_fact(
                "ZParent",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
                Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
              )
            }
            for cid in ["c1", "c2"] {
              let c = bt
                .find_one(
                  "AChild",
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
                )
                .unwrap()
              let cur = c.get("counter").unwrap().as_int().unwrap()
              let _ = bt.update_fact(
                "AChild",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
                Map([("counter", @driver.SqlValue::Int(cur + 1L))]),
              )
            }
            ()
          })
        })
        a.wait()
        b.wait()
      })
    }

    // 3. Concurrent opposite-order ActionWriteContext::lock_records via Controller::dispatch (4 rounds x 2 workers)
    let no_retry_disp = @runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
      max_retries=0,
    )
    for _round = 0; _round < 4; _round = _round + 1 {
      @async.with_task_group(async fn(group) {
        let a = group.spawn(async fn() {
          let r = ctrl.dispatch(
            "LockAndBump",
            @runtime.InteractionContext::new(
              payload=Map([("reverse", @driver.SqlValue::Bool(true))]),
            ),
            options=no_retry_disp,
          )
          assert_true(r.error is None)
        })
        let b = group.spawn(async fn() {
          let r = ctrl.dispatch(
            "LockAndBump",
            @runtime.InteractionContext::new(
              payload=Map([("reverse", @driver.SqlValue::Bool(false))]),
            ),
            options=no_retry_disp,
          )
          assert_true(r.error is None)
        })
        a.wait()
        b.wait()
      })
    }

    // Total increments: 6*2 + 4*2 = 20 on every parent and child row (0 lost updates, 0 deadlocks!)
    for pid in ["p1", "p2"] {
      let p = ctrl
        .storage(@kernel.Cap::mint())
        .find_one(
          pg_drv,
          "ZParent",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
        )
        .unwrap()
      assert_eq(p.get("counter"), Some(@driver.SqlValue::Int(20L)))
    }
    for cid in ["c1", "c2"] {
      let c = ctrl
        .storage(@kernel.Cap::mint())
        .find_one(
          pg_drv,
          "AChild",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
        )
        .unwrap()
      assert_eq(c.get("counter"), Some(@driver.SqlValue::Int(20L)))
    }
  })
}
