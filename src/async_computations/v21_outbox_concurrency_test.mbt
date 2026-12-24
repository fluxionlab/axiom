///|
async test "end-to-end PG READ COMMITTED with attached _Outbox_: concurrent claim and delete have zero Lost Update" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_ob_conc", max_connections=8, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let task_ent = @core.Entity::new("OutboxConcJob", properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::string("owner", nullable=false),
    ])
    let claim_inter = @core.Interaction::new(
      name="ClaimOutboxJob",
      action=@core.Action::new("claim_job", kind=@core.ActionKind::Update),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "owner",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "hold_ms",
            @core.PayloadItemType::Scalar(@core.ScalarType::Int),
            required=false,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    )
    let delete_pending_inter = @core.Interaction::new(
      name="DeletePendingJob",
      action=@core.Action::new("delete_job", kind=@core.ActionKind::Delete),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    )
    let ob_update = @core.OutboxSpec::new(
      name="ob_job_updated",
      topic="jobs.claimed",
      source_record="OutboxConcJob",
      mutation_types=[@core.MutationEventKind::Update],
    )
    let ob_delete = @core.OutboxSpec::new(
      name="ob_job_deleted",
      topic="jobs.deleted",
      source_record="OutboxConcJob",
      mutation_types=[@core.MutationEventKind::Delete],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "v21_ob_conc_mod",
        entities=[task_ent],
        interactions=[claim_inter, delete_pending_inter],
        outboxes=[ob_update, ob_delete],
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
    let outbox = @async_computations.OutboxEngine::new(schema, clock~)
    let ctrl = @runtime.Controller::new(
      schema,
      pg_drv,
      @kernel.Cap::mint(),
      clock~,
    )
    outbox.attach(ctrl)

    let claimed_by : Array[String] = []
    let deleted_counts : Array[Int32] = []
    // Deterministic handshake flags ensuring worker 1 holds PG row lock BEFORE worker 2 starts,
    // and worker 2 has entered its transaction BEFORE worker 1 commits.
    let mut holder_locked = false
    let mut contender_entered = false
    ctrl.register_action("ClaimOutboxJob", async fn(wctx, ictx) {
      let jid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
      let owner = ictx.payload.get("owner").unwrap().as_text().unwrap()
      let hold_ms = match ictx.payload.get("hold_ms") {
        Some(@driver.SqlValue::Int(ms)) => ms.to_int()
        _ => 0
      }
      if hold_ms == 0 {
        contender_entered = true
      }
      let updated = wctx.update_fact(
        "OutboxConcJob",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
          @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
        ),
        Map([
          ("status", @driver.SqlValue::Text("claimed")),
          ("owner", @driver.SqlValue::Text(owner)),
        ]),
      )
      if updated.length() > 0 {
        claimed_by.push(owner)
      }
      if hold_ms > 0 {
        holder_locked = true
        let mut waited_ms = 0
        while !contender_entered && waited_ms < 10_000 {
          @async.sleep(5)
          waited_ms = waited_ms + 5
        }
        assert_true(contender_entered)
        @async.sleep(30)
      }
    })
    ctrl.register_action("DeletePendingJob", async fn(wctx, ictx) {
      contender_entered = true
      let jid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
      let deleted = wctx.delete_fact(
        "OutboxConcJob",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
          @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
        ),
      )
      deleted_counts.push(deleted.length())
    })

    ctrl.setup()
    // Verify attached OutboxEngine keeps OutboxConcJob on non-blind update path (requires old_record)
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "OutboxConcJob",
        Map([
          ("id", @driver.SqlValue::Text("j_claim")),
          ("status", @driver.SqlValue::Text("pending")),
          ("owner", @driver.SqlValue::Text("none")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "OutboxConcJob",
        Map([
          ("id", @driver.SqlValue::Text("j_del")),
          ("status", @driver.SqlValue::Text("pending")),
          ("owner", @driver.SqlValue::Text("none")),
        ]),
      )

    // 1. Two concurrent PG READ COMMITTED workers race to claim j_claim -> strictly 1 wins, 1 outbox entry
    let rc_opts = @runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
    )
    holder_locked = false
    contender_entered = false
    @async.with_task_group(async fn(group) {
      let w1 = group.spawn(async fn() {
        let r = ctrl.dispatch(
          "ClaimOutboxJob",
          @runtime.InteractionContext::new(
            payload=Map([
              ("job_id", @driver.SqlValue::Text("j_claim")),
              ("owner", @driver.SqlValue::Text("worker_A")),
              ("hold_ms", @driver.SqlValue::Int(1L)),
            ]),
          ),
          options=rc_opts,
        )
        assert_true(r.error is None)
      })
      let w2 = group.spawn(async fn() {
        let mut waited_ms = 0
        while !holder_locked && waited_ms < 10_000 {
          @async.sleep(5)
          waited_ms = waited_ms + 5
        }
        assert_true(holder_locked)
        let r = ctrl.dispatch(
          "ClaimOutboxJob",
          @runtime.InteractionContext::new(
            payload=Map([
              ("job_id", @driver.SqlValue::Text("j_claim")),
              ("owner", @driver.SqlValue::Text("worker_B")),
              ("hold_ms", @driver.SqlValue::Int(0L)),
            ]),
          ),
          options=rc_opts,
        )
        assert_true(r.error is None)
      })
      w1.wait()
      w2.wait()
    })
    assert_eq(claimed_by, ["worker_A"])
    let final_claim = ctrl
      .storage(@kernel.Cap::mint())
      .find_one(
        pg_drv,
        "OutboxConcJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_claim")),
      )
      .unwrap()
    assert_eq(
      final_claim.get("owner"),
      Some(@driver.SqlValue::Text("worker_A")),
    )
    let claim_entries = outbox.list_entries(pg_drv, topic=Some("jobs.claimed"))
    assert_eq(claim_entries.length(), 1)

    // 2. Claim j_del (holds tx open via deterministic handshake) while concurrent DeletePendingJob tries to delete j_del
    //    -> DeletePendingJob must wait, see status='claimed', delete 0 rows, emit 0 delete outbox entries!
    claimed_by.clear()
    holder_locked = false
    contender_entered = false
    @async.with_task_group(async fn(group) {
      let claimer = group.spawn(async fn() {
        let r = ctrl.dispatch(
          "ClaimOutboxJob",
          @runtime.InteractionContext::new(
            payload=Map([
              ("job_id", @driver.SqlValue::Text("j_del")),
              ("owner", @driver.SqlValue::Text("worker_C")),
              ("hold_ms", @driver.SqlValue::Int(1L)),
            ]),
          ),
          options=rc_opts,
        )
        assert_true(r.error is None)
      })
      let deleter = group.spawn(async fn() {
        let mut waited_ms = 0
        while !holder_locked && waited_ms < 10_000 {
          @async.sleep(5)
          waited_ms = waited_ms + 5
        }
        assert_true(holder_locked)
        let r = ctrl.dispatch(
          "DeletePendingJob",
          @runtime.InteractionContext::new(
            payload=Map([("job_id", @driver.SqlValue::Text("j_del"))]),
          ),
          options=rc_opts,
        )
        assert_true(r.error is None)
      })
      claimer.wait()
      deleter.wait()
    })
    assert_eq(claimed_by, ["worker_C"])
    assert_eq(deleted_counts, [0])
    let survived = ctrl
      .storage(@kernel.Cap::mint())
      .find_one(
        pg_drv,
        "OutboxConcJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_del")),
      )
    assert_true(survived is Some(_))
    assert_eq(
      survived.unwrap().get("owner"),
      Some(@driver.SqlValue::Text("worker_C")),
    )
    let del_entries = outbox.list_entries(pg_drv, topic=Some("jobs.deleted"))
    assert_eq(del_entries.length(), 0)
  })
}
