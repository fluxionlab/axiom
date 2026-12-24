///|
fn build_full_stack_tx_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new("Account", properties=[
    @core.Property::string("name"),
    @core.Property::int("balance"),
    @core.Property::int(
      "order_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="LedgerOrder",
            property_name=Some("orders"),
          ),
        ),
      ),
    ),
  ])
  let order = @core.Entity::new(
    "LedgerOrder",
    properties=[
      @core.Property::string("order_key"),
      @core.Property::int("amount"),
      @core.Property::timestamp("created_at"),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_order_key", ["order_key"])],
  )
  let observer = @core.Entity::new(
    "IdemObserver",
    properties=[@core.Property::string("external_ref")],
    identity=Some(@core.EntityIdentity::new("obs_ext_ref", ["external_ref"])),
  )
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::timestamp("created_at"),
  ])
  let order_account_rel = @core.Relation::new(
    name=Some("LedgerOrder_account_orders_Account"),
    source="LedgerOrder",
    source_property="account",
    target="Account",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let total_orders = @core.RealDictionary::new(
    "total_orders",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="LedgerOrder"),
      ),
    ),
  )
  let place_order = @core.Interaction::new(
    name="place_order",
    action=@core.Action::new("place_order", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "account_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "order_key",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "amount",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="Account",
          id_path="payload.account_id",
          attribute_query=["*"],
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "has_sufficient_balance",
          handler_name=Some("has_sufficient_balance"),
        ),
      ),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let observe_ref = @core.Interaction::new(
    name="observe_ref",
    action=@core.Action::new("observe_ref", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "external_ref",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let notify_order_created = @core.RecordMutationSideEffect::new(
    name="notify_order_created",
    record_name="LedgerOrder",
    handler_name="on_ledger_order_created",
    mutation_types=[@core.MutationEventKind::Create],
  )
  @core.Schema::new(
    entities=[account, order, observer, event_entity],
    relations=[order_account_rel],
    dictionaries=[total_orders],
    interactions=[place_order, observe_ref],
    side_effects=[notify_order_created],
  )
}

///|
async fn run_full_stack_tx_e2e(
  driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit {
  let schema = build_full_stack_tx_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl)

  let fail_after : Ref[Bool] = { val: false, }
  let fail_pc : Ref[Bool] = { val: false, }
  let fail_se : Ref[Bool] = { val: false, }
  let pc_log : Array[String] = []
  let se_log : Array[String] = []

  ctrl.register_condition("has_sufficient_balance", fn(check_ctx) {
    let acc_id = match check_ctx.interaction_ctx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return false
    }
    let amt = match check_ctx.interaction_ctx.payload.get("amount") {
      Some(@driver.SqlValue::Int(n)) => n
      _ => return false
    }
    match check_ctx.get_locked_record("Account", acc_id) {
      Some(acc) =>
        match acc.get("balance") {
          Some(@driver.SqlValue::Int(bal)) => bal >= amt
          _ => false
        }
      None => false
    }
  })

  ctrl.register_action("place_order", async fn(write_ctx, ictx) {
    let acc_id = match ictx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let order_key = match ictx.payload.get("order_key") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let amt = match ictx.payload.get("amount") {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
    let _ = write_ctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="Account",
        record_id=acc_id,
        property="balance",
      ),
      @driver.SqlValue::Int(-amt),
    )
    let row : Map[String, @driver.SqlValue] = Map([])
    row.set("order_key", @driver.SqlValue::Text(order_key))
    row.set("amount", @driver.SqlValue::Int(amt))
    row.set("created_at", @driver.SqlValue::Int(write_ctx.now_ms()))
    row.set("account", @driver.SqlValue::Text(acc_id))
    let _ = write_ctx.create_fact("LedgerOrder", row)
  })

  ctrl.register_action("observe_ref", async fn(write_ctx, ictx) {
    let _ = write_ctx.create_fact(
      "IdemObserver",
      Map([("external_ref", ictx.payload.get("external_ref").unwrap())]),
    )
  })

  ctrl.register_after_dispatch("place_order", async fn(after_ctx) {
    if fail_after.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="place_order",
        message="after_dispatch audit rejected",
      )
    }
    let total = match after_ctx.get_global_value("total_orders") {
      Some(@driver.SqlValue::Int(n)) => n.to_string()
      _ => "0"
    }
    let m : Map[String, Json] = Map([])
    m.set("orders_after_tx", Json::string(total))
    m
  })

  ctrl.register_post_commit(
    "place_order",
    fn(pc_ctx) raise {
      let key = match pc_ctx.interaction_ctx.payload.get("order_key") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "?"
      }
      pc_log.push(key)
      if fail_pc.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction="place_order",
          message="email gateway down",
        )
      }
      Some(Json::string("notified:" + key))
    },
    name="send_receipt",
  )

  ctrl.register_side_effect_handler("on_ledger_order_created", fn(
    _se_ctx,
    ev,
  ) raise {
    let key = match ev.record {
      Some(r) =>
        match r.get("order_key") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "?"
        }
      None => "?"
    }
    se_log.push(key)
    if fail_se.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="notify_order_created",
        message="webhook 503",
      )
    }
    Some(Json::string("webhook:" + key))
  })

  ctrl.setup()

  let acc_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("balance", @driver.SqlValue::Int(100L)),
      ]),
    )
  let acc_id = acc_rec.id().unwrap()

  // Scenario A: Dispatch with AdmissionSnapshot + Idempotency + builtin Count convergence
  let p1 : Map[String, @driver.SqlValue] = Map([
    ("account_id", @driver.SqlValue::Text(acc_id)),
    ("order_key", @driver.SqlValue::Text("ord-1")),
    ("amount", @driver.SqlValue::Int(30L)),
  ])
  let m1 : Map[String, @driver.SqlValue] = Map([
    ("idem_key", @driver.SqlValue::Text("req-ord-1")),
  ])
  let r1 = ctrl.dispatch(
    "place_order",
    @runtime.InteractionContext::new(payload=p1, metadata=m1),
  )
  assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_true(@runtime.is_post_commit_phase_complete(r1))
  assert_eq(
    r1.after_dispatch_context.get("orders_after_tx"),
    Some(Json::string("1")),
  )
  assert_eq(pc_log, ["ord-1"])
  assert_eq(se_log, ["ord-1"])

  // Replay skips action, after_dispatch, post_commit, and RecordMutationSideEffect
  let r1_dup = ctrl.dispatch(
    "place_order",
    @runtime.InteractionContext::new(payload=p1, metadata=m1),
  )
  assert_eq(r1_dup.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(
    r1_dup.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::NotRun,
  )
  assert_eq(pc_log, ["ord-1"])
  assert_eq(se_log, ["ord-1"])

  let acc_after_a = ctrl
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc_id)),
    )
    .unwrap()
  assert_eq(acc_after_a.get("balance"), Some(@driver.SqlValue::Int(70L)))
  assert_eq(acc_after_a.get("order_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    ctrl.get_global_value("total_orders"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Scenario B: after_dispatch failure rolls back order, balance, and derived Counts atomically
  fail_after.val = true
  let p_rb : Map[String, @driver.SqlValue] = Map([
    ("account_id", @driver.SqlValue::Text(acc_id)),
    ("order_key", @driver.SqlValue::Text("ord-rb")),
    ("amount", @driver.SqlValue::Int(20L)),
  ])
  let ad_status : String = try {
    let _ = ctrl.dispatch(
      "place_order",
      @runtime.InteractionContext::new(payload=p_rb),
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => "ROLLED_BACK"
    other => {
      let g : Error = other
      g.to_string()
    }
  }
  fail_after.val = false
  assert_eq(ad_status, "ROLLED_BACK")
  assert_eq(pc_log, ["ord-1"])
  assert_eq(se_log, ["ord-1"])
  let acc_after_b = ctrl
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc_id)),
    )
    .unwrap()
  assert_eq(acc_after_b.get("balance"), Some(@driver.SqlValue::Int(70L)))
  assert_eq(acc_after_b.get("order_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    ctrl.get_global_value("total_orders"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Scenario C: post_commit & side-effect failure preserves committed facts; explicit rerun recovers
  fail_pc.val = true
  fail_se.val = true
  let p2 : Map[String, @driver.SqlValue] = Map([
    ("account_id", @driver.SqlValue::Text(acc_id)),
    ("order_key", @driver.SqlValue::Text("ord-2")),
    ("amount", @driver.SqlValue::Int(20L)),
  ])
  let ctx2 = @runtime.InteractionContext::new(payload=p2)
  let r2 = ctrl.dispatch("place_order", ctx2)
  fail_pc.val = false
  fail_se.val = false
  assert_eq(r2.post_commit_phase.status, @runtime.PostCommitPhaseStatus::Failed)
  assert_eq(r2.post_commit_phase.failures.length(), 2)
  let ord2 = ctrl
    .find_one(
      "LedgerOrder",
      @storage.MatchExp::Eq("order_key", @driver.SqlValue::Text("ord-2")),
    )
    .unwrap()
  let ord2_id = ord2.id().unwrap()
  assert_eq(
    ctrl.get_global_value("total_orders"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let rerun_pc = ctrl.rerun_post_commit(
    "place_order",
    ctx2,
    event_id=r2.event_id,
    mutations=r2.mutations,
    after_dispatch_context=r2.after_dispatch_context,
  )
  assert_eq(
    rerun_pc.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Complete,
  )
  let rerun_se = ctrl.rerun_create_mutation_side_effects("LedgerOrder", ord2_id)
  assert_eq(
    rerun_se.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Complete,
  )
  assert_eq(pc_log, ["ord-1", "ord-2", "ord-2"])
  assert_eq(se_log, ["ord-1", "ord-2", "ord-2"])

  // Scenario D: run_in_business_transaction combining IdemObserver observe + Continue SAVEPOINT + deferred Stage P
  pc_log.clear()
  se_log.clear()
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="e2e_checkout_bt",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      for _ in 0..<2 {
        let r_obs = bt.dispatch(
          "observe_ref",
          @runtime.InteractionContext::new(
            payload=Map([("external_ref", @driver.SqlValue::Text("ext-bt-1"))]),
          ),
        )
        assert_eq(r_obs.error, None)
      }
      // Good dispatch: deducts 15 (balance 50 -> 35)
      let p_ok = Map([
        ("account_id", @driver.SqlValue::Text(acc_id)),
        ("order_key", @driver.SqlValue::Text("ord-bt-ok")),
        ("amount", @driver.SqlValue::Int(15L)),
      ])
      let r_ok = bt.dispatch(
        "place_order",
        @runtime.InteractionContext::new(payload=p_ok),
      )
      assert_eq(r_ok.error, None)
      assert_eq(
        r_ok.post_commit_phase.status,
        @runtime.PostCommitPhaseStatus::NotRun,
      )
      // Bad dispatch: duplicate order_key -> SAVEPOINT rolls back ONLY this attempt (balance stays 35!)
      let p_dup_key = Map([
        ("account_id", @driver.SqlValue::Text(acc_id)),
        ("order_key", @driver.SqlValue::Text("ord-bt-ok")),
        ("amount", @driver.SqlValue::Int(10L)),
      ])
      let r_bad = bt.dispatch(
        "place_order",
        @runtime.InteractionContext::new(payload=p_dup_key),
      )
      assert_true(r_bad.error is Some(_))
      // Bad dispatch #2: insufficient balance (100 > 35) -> AdmissionDenied, SAVEPOINT rolled back
      let p_over = Map([
        ("account_id", @driver.SqlValue::Text(acc_id)),
        ("order_key", @driver.SqlValue::Text("ord-bt-over")),
        ("amount", @driver.SqlValue::Int(100L)),
      ])
      let r_over = bt.dispatch(
        "place_order",
        @runtime.InteractionContext::new(payload=p_over),
      )
      assert_true(
        r_over.error is Some(@runtime.RuntimeError::AdmissionDenied(..)),
      )
      // Stage P must still be completely deferred!
      assert_eq(pc_log.length(), 0)
      assert_eq(se_log.length(), 0)
      "committed"
    },
  )
  assert_eq(bt_res.value, "committed")
  // The two of the observer and the good one.
  assert_eq(bt_res.dispatch_results.length(), 3)
  assert_true(
    @runtime.is_post_commit_phase_complete(bt_res.dispatch_results[2]),
  )
  assert_eq(pc_log, ["ord-bt-ok"])
  assert_eq(se_log, ["ord-bt-ok"])
  assert_eq(ctrl.find_records("IdemObserver").length(), 1)
  let acc_after_d = ctrl
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc_id)),
    )
    .unwrap()
  assert_eq(acc_after_d.get("balance"), Some(@driver.SqlValue::Int(35L)))
  assert_eq(acc_after_d.get("order_count"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(
    ctrl.get_global_value("total_orders"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Scenario E (PostgreSQL real multi-connection concurrency):
  // Balance is 35. Two concurrent dispatches each attempt to spend 25 using AdmissionSnapshot FOR UPDATE
  // under SERIALIZABLE isolation with auto-retry -> strictly 1 succeeds, 1 denied, balance == 10, count == 4!
  if is_pg {
    let ok_count : Ref[Int32] = { val: 0, }
    let denied_count : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      for idx in [1, 2] {
        group.spawn_bg(async fn() {
          let p = Map([
            ("account_id", @driver.SqlValue::Text(acc_id)),
            (
              "order_key",
              @driver.SqlValue::Text("ord-pg-race-" + idx.to_string()),
            ),
            ("amount", @driver.SqlValue::Int(25L)),
          ])
          let res : Result[@runtime.DispatchResult, @runtime.RuntimeError] = Ok(
            ctrl.dispatch(
              "place_order",
              @runtime.InteractionContext::new(payload=p),
              options=@runtime.DispatchOptions::new(
                isolation=@driver.IsolationLevel::Serializable,
                max_retries=8,
              ),
            ),
          ) catch {
            err => Err(err)
          }
          match res {
            Ok(dres) => {
              assert_true(@runtime.is_post_commit_phase_complete(dres))
              ok_count.val = ok_count.val + 1
            }
            Err(@runtime.RuntimeError::AdmissionDenied(..)) =>
              denied_count.val = denied_count.val + 1
            Err(other) => {
              let g : Error = other
              fail("unexpected PG concurrency error: " + g.to_string())
            }
          }
        })
      }
    })
    assert_eq(ok_count.val, 1)
    assert_eq(denied_count.val, 1)
    let acc_final = ctrl
      .find_one(
        "Account",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc_id)),
      )
      .unwrap()
    assert_eq(acc_final.get("balance"), Some(@driver.SqlValue::Int(10L)))
    assert_eq(acc_final.get("order_count"), Some(@driver.SqlValue::Int(4L)))
    assert_eq(
      ctrl.get_global_value("total_orders"),
      Some(@driver.SqlValue::Int(4L)),
    )
  }
}

///|
async test "Full-stack E2E: SQLite and PostgreSQL retryable dispatch, AdmissionSnapshot, idempotency, business transaction SAVEPOINT, post-commit isolation, rerun compensation, and builtin Count convergence" {
  let sqlite_db = @driver.SqliteDriver::open_memory()
  run_full_stack_tx_e2e(sqlite_db, false)
  @driver.DatabaseDriver::close(sqlite_db)

  @driver.with_isolated_pg_db("root_e2e_tx", async fn(pg_db) {
    run_full_stack_tx_e2e(pg_db, true)
  })
}
