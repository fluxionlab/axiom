///|
/// Regression & SQL-count verification tests for exact interaction event routing
/// (`EventDepSpec::for_interactions` preserving zero-write `Auto Get`) and
/// `RealTimeHandle` broadcast vs targeted `_ClockTick_` wake-up semantics across
/// SQLite and PostgreSQL.

///|
async test "event_dep_exact_interaction_preserves_auto_get_readonly" {
  let doc = @core.Entity::new("ExactDoc", properties=[
    @core.Property::string("title"),
  ])
  let pub_audit = @core.Entity::new("ExactPubAudit", properties=[
    @core.Property::string("doc_title"),
  ])
  let arch_audit = @core.Entity::new("ExactArchAudit", properties=[
    @core.Property::string("note"),
  ])
  let get_docs = @core.Interaction::public(
    name="GetExactDocs",
    action=@core.Action::new("getExactDocs", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("ExactDoc")),
  )
  let publish_doc = @core.Interaction::public(
    name="PublishExactDoc",
    action=@core.Action::new("publishExactDoc", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("ExactDoc")),
  )
  let archive_doc = @core.Interaction::public(
    name="ArchiveExactDoc",
    action=@core.Action::new("archiveExactDoc", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("ExactDoc")),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "exact_event_dep_mod",
      entities=[doc, pub_audit, arch_audit],
      interactions=[get_docs, publish_doc, archive_doc],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("tf_exact_publish"),
          target=@core.BindingTarget::Entity("ExactPubAudit"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("pub_ev", [
                  "PublishExactDoc",
                ]),
              ]),
              callback_name="emit_exact_pub_audit",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("custom_exact_archive"),
          target=@core.BindingTarget::Entity("ExactArchAudit"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="emit_exact_arch_audit", event_deps=[
              @core.EventDepSpec::for_interactions("arch_ev", [
                "ArchiveExactDoc",
              ]),
            ]),
          ),
        ),
      ],
    ),
  ])

  let plan = schema.plan()
  assert_eq(plan.wildcard_interaction_listeners(), [])
  assert_true(plan.explain().contains("wildcard_interaction_listeners: []"))
  let get_plan = plan.find_interaction_plan("GetExactDocs").unwrap()
  assert_eq(get_plan.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_false(get_plan.persist_interaction_event)
  assert_true(get_plan.skip_scheduler_wakeup)

  let run_on = async fn(
    base_drv : &@driver.DatabaseDriver,
    label : String,
  ) -> Unit raise Error {
    let spy = CompSqlSpyDriver::new(base_drv)
    let spy_drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

    let pub_fires = Ref(0)
    let arch_fires = Ref(0)
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_transform_event("emit_exact_pub_audit", fn(_ctx, ev) {
      pub_fires.val = pub_fires.val + 1
      let title = match ev.record {
        Some(r) =>
          match r.get("interaction_name") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "unknown"
          }
        None => "unknown"
      }
      [
        @computations.TransformRowOutput::entity(
          Map([("doc_title", @driver.SqlValue::Text(title))]),
        ),
      ]
    })
    callbacks.register_custom_handlers(
      "emit_exact_arch_audit",
      @computations.CustomComputationHandlers::new(
        apply_event=Some(async fn(
          ctx,
          ev,
          _host_id,
          _last,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          arch_fires.val = arch_fires.val + 1
          let iname = match ev.record {
            Some(r) =>
              r
              .get("interaction_name")
              .bind(@driver.SqlValue::as_text)
              .unwrap_or("unknown")
            None => "unknown"
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          let _ = ctx.create_owned_entity(
            "ExactArchAudit",
            Map([("note", @driver.SqlValue::Text("archived:" + iname))]),
            emitted,
          )
          @runtime.ComputationOutput::Mutations
        }),
      ),
    )

    let reg = @computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    )
    let ctrl = @runtime.Controller::new(schema, spy_drv, registry=reg)
    ctrl.register_action("PublishExactDoc", async fn(wctx, ictx) {
      let title = ictx.payload
        .get("title")
        .unwrap_or(@driver.SqlValue::Text("Untitled"))
      let _ = wctx.create_fact("ExactDoc", Map([("title", title)]))
    })
    ctrl.register_action("ArchiveExactDoc", async fn(wctx, ictx) {
      let title = ictx.payload
        .get("title")
        .unwrap_or(@driver.SqlValue::Text("Archived"))
      let _ = wctx.create_fact("ExactDoc", Map([("title", title)]))
    })
    ctrl.setup()

    // Verify O(1) four-dimensional routing table has ZERO wildcard interaction subscribers
    let handles = ctrl.resolved_handles(strict=true)
    let smap = @runtime.ComputationSourceMap::build(handles)
    assert_eq(
      smap.wildcard_interaction_subscribers.length(),
      0,
      msg=label +
        ": exact EventDepSpec handles must not register as wildcard subscribers",
    )
    let get_probe = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name=@core.interaction_event_entity_name,
      record_id="probe_get",
      record=Some(
        @storage.Record::new(
          fields=Map([
            ("interaction_name", @driver.SqlValue::Text("GetExactDocs")),
          ]),
        ),
      ),
    )
    assert_eq(
      smap.route_candidates_for_event(get_probe).length(),
      0,
      msg=label + ": unrelated GetExactDocs must route to 0 candidates",
    )

    // 1. Dispatch PublishExactDoc -> fires Transform ONLY (not Custom)
    let _ = ctrl.dispatch(
      "PublishExactDoc",
      @runtime.InteractionContext::new(
        payload=Map([("title", @driver.SqlValue::Text("Spec V2"))]),
      ),
    )
    assert_eq(
      pub_fires.val,
      1,
      msg=label + ": PublishExactDoc fires Transform once",
    )
    assert_eq(
      arch_fires.val,
      0,
      msg=label + ": PublishExactDoc does not fire Custom",
    )
    assert_eq(ctrl.count("ExactPubAudit"), 1L)
    assert_eq(ctrl.count("ExactArchAudit"), 0L)

    // 2. Dispatch ArchiveExactDoc -> fires Custom ONLY (not Transform)
    let _ = ctrl.dispatch(
      "ArchiveExactDoc",
      @runtime.InteractionContext::new(
        payload=Map([("title", @driver.SqlValue::Text("Old Doc"))]),
      ),
    )
    assert_eq(
      pub_fires.val,
      1,
      msg=label + ": ArchiveExactDoc does not fire Transform",
    )
    assert_eq(
      arch_fires.val,
      1,
      msg=label + ": ArchiveExactDoc fires Custom once",
    )
    assert_eq(ctrl.count("ExactPubAudit"), 1L)
    assert_eq(ctrl.count("ExactArchAudit"), 1L)

    // 3. Dispatch unrelated Auto GetExactDocs -> ReadOnlyQuery with ZERO write SQL and ZERO _InteractionEvent_ rows
    let ev_count_before = ctrl.count(@core.interaction_event_entity_name)
    spy.reset()
    let get_res = ctrl.dispatch(
      "GetExactDocs",
      @runtime.InteractionContext::new(),
    )
    assert_true(
      get_res.read_only,
      msg=label + ": GetExactDocs must execute ReadOnlyQuery",
    )
    assert_eq(get_res.data.length(), 2)
    let mut write_sqls = 0
    for e in spy.entries {
      let upper = e.sql.to_upper()
      if upper.has_prefix("INSERT") ||
        upper.has_prefix("UPDATE") ||
        upper.has_prefix("DELETE") ||
        e.in_tx {
        write_sqls = write_sqls + 1
      }
    }
    assert_eq(
      write_sqls,
      0,
      msg=label +
        ": unrelated Auto Get must perform 0 write SQL statements and 0 transactions",
    )
    assert_eq(
      ctrl.count(@core.interaction_event_entity_name),
      ev_count_before,
      msg=label + ": unrelated Auto Get must persist 0 _InteractionEvent_ rows",
    )
    assert_eq(pub_fires.val, 1)
    assert_eq(arch_fires.val, 1)
  }

  let sq = @driver.SqliteDriver::open(":memory:")
  run_on((sq : &@driver.DatabaseDriver), "SQLite")
  @driver.DatabaseDriver::close(sq)

  let _ : Unit = @driver.with_isolated_pg_db("exact_evdep_rt", async fn(pg) {
    run_on((pg : &@driver.DatabaseDriver), "PostgreSQL")
  })
}

///|
async test "realtime_broadcast_recompute_scans_due_hosts" {
  let lease = @core.Entity::new("BroadcastLease", properties=[
    @core.Property::int("expires_at"),
    @core.Property::boolean(
      "is_expired",
      computation=Some(
        @core.ComputationSpec::RealTime(
          @core.RealTimeSpec::new(
            callback_name="broadcast_lease_expired",
            next_recompute_name=Some("broadcast_lease_next"),
            attribute_query=["expires_at"],
          ),
        ),
      ),
    ),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("broadcast_rt_mod", entities=[lease]),
  ])

  let run_on = async fn(
    base_drv : &@driver.DatabaseDriver,
    label : String,
  ) -> Unit raise Error {
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let callbacks = @computations.ComputationCallbacks::new()
    callbacks.register_realtime_value("broadcast_lease_expired", fn(
      _ctx,
      now_ms,
      deps,
    ) {
      let exp = match deps.host_record() {
        Some(h) =>
          match h.get("expires_at") {
            Some(@driver.SqlValue::Int(v)) => v
            _ => 0L
          }
        None => 0L
      }
      @driver.SqlValue::Bool(now_ms >= exp)
    })
    callbacks.register_realtime_next("broadcast_lease_next", fn(
      _ctx,
      now_ms,
      deps,
    ) {
      let exp = match deps.host_record() {
        Some(h) =>
          match h.get("expires_at") {
            Some(@driver.SqlValue::Int(v)) => v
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
    let reg = @computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      base_drv,
      registry=reg,
      clock=(clock : &@runtime.Clock),
    )
    ctrl.register_hook(PolledTimers::{ })
    ctrl.setup()

    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "BroadcastLease",
        Map([
          ("id", @driver.SqlValue::Text("lease_due_1")),
          ("expires_at", @driver.SqlValue::Int(1500L)),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "BroadcastLease",
        Map([
          ("id", @driver.SqlValue::Text("lease_due_2")),
          ("expires_at", @driver.SqlValue::Int(1800L)),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "BroadcastLease",
        Map([
          ("id", @driver.SqlValue::Text("lease_future")),
          ("expires_at", @driver.SqlValue::Int(9000L)),
        ]),
      )

    // Advance clock past 1500 and 1800, trigger global broadcast recompute_time_dependent()
    clock.set(2000L)
    let events = ctrl.recompute_time_dependent()
    assert_eq(
      events.length(),
      2,
      msg=label + ": broadcast recompute must update exactly the 2 due hosts",
    )

    let r1 = ctrl
      .find_one(
        "BroadcastLease",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("lease_due_1")),
      )
      .unwrap()
    let r2 = ctrl
      .find_one(
        "BroadcastLease",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("lease_due_2")),
      )
      .unwrap()
    let r3 = ctrl
      .find_one(
        "BroadcastLease",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("lease_future")),
      )
      .unwrap()
    assert_eq(r1.get("is_expired"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(r2.get("is_expired"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(r3.get("is_expired"), Some(@driver.SqlValue::Bool(false)))

    // Repeating broadcast at same timestamp must be a no-op
    let events_again = ctrl.recompute_time_dependent()
    assert_eq(events_again.length(), 0)
  }

  let sq = @driver.SqliteDriver::open(":memory:")
  run_on((sq : &@driver.DatabaseDriver), "SQLite")
  @driver.DatabaseDriver::close(sq)

  let _ : Unit = @driver.with_isolated_pg_db("rt_broadcast", async fn(pg) {
    run_on((pg : &@driver.DatabaseDriver), "PostgreSQL")
  })
}
