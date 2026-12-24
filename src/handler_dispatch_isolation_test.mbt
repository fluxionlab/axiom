// Isolation of interactions dispatched through `Controller::dispatch` that have a
// registered action handler. The handler's write set is invisible to the static
// isolation pass, so the dispatch must open its transaction at no less than the
// strictest isolation any computation binding in the schema requires, decided
// before BEGIN (no mid-transaction upgrade, no retry).
//
// Observables: `DispatchResult.isolation`, `ActionWriteContext::current_isolation()`
// inside the handler, and `DispatchResult.attempts`.

///|
priv enum HdiTrigger {
  /// No binding requires serializable execution.
  NoSerializableBinding
  /// A `Count` binding flagged `requires_serializable=true` over `B`.
  FlaggedCount
  /// A data-track `Transform` over `B` (always requires serializable execution).
  DataTrackTransform
}

///|
fn hdi_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn hdi_iso(level : @driver.IsolationLevel?) -> String {
  match level {
    Some(@driver.IsolationLevel::ReadCommitted) => "ReadCommitted"
    Some(@driver.IsolationLevel::Serializable) => "Serializable"
    None => "none"
  }
}

///|
/// Schema with records `A` and `B` and one binding chosen by `trigger`.
///
/// Interactions:
/// - `WriteBNoData`: `Create`, no `data`; the handler inserts `B`.
/// - `WriteBDataA`: `Create`, `data` = `A`; the handler inserts `B`.
/// - `WriteBUpdateDataB`: `Update`, `data` = `B`; the handler inserts `B`.
/// - `WriteAOnly`: `Create`, `data` = `A`; the handler inserts `A` only.
/// - `PlainNoHandler`: `Create`, `data` = `A`; no handler is registered.
/// - `ListB`: `Get`, `data` = `B`; a query interaction.
fn hdi_schema(trigger : HdiTrigger) -> @core.Schema raise @core.SchemaError {
  let a = @core.Entity::new("A", properties=[@core.Property::string("name")])
  let b = @core.Entity::new("B", properties=[@core.Property::string("name")])
  let b_copy = @core.Entity::new("BCopy", properties=[
    @core.Property::string("name"),
  ])
  let interaction = fn(
    name : String,
    kind : @core.ActionKind,
    data : @core.Data?,
  ) -> @core.Interaction {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind~),
      data~,
    )
  }
  let bindings : Array[@core.ComputationBinding] = match trigger {
    NoSerializableBinding =>
      [
        @core.ComputationBinding::new(
          id=Some("hdi_b_count"),
          target=@core.BindingTarget::Global("b_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="B"),
          ),
        ),
      ]
    FlaggedCount =>
      [
        @core.ComputationBinding::new(
          id=Some("hdi_b_count"),
          target=@core.BindingTarget::Global("b_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="B"),
          ),
          requires_serializable=true,
        ),
      ]
    DataTrackTransform =>
      [
        @core.ComputationBinding::new(
          id=Some("hdi_b_copy"),
          target=@core.BindingTarget::Entity("BCopy"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="B", attribute_query=[
                "name",
              ]),
              callback_name="hdi_copy_b",
            ),
          ),
        ),
      ]
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hdi_mod",
      entities=[a, b, b_copy],
      dictionaries=[@core.RealDictionary::new("b_count", @core.ScalarType::Int)],
      interactions=[
        interaction("WriteBNoData", @core.ActionKind::Create, None),
        interaction(
          "WriteBDataA",
          @core.ActionKind::Create,
          Some(@core.Data::new("A")),
        ),
        interaction(
          "WriteBUpdateDataB",
          @core.ActionKind::Update,
          Some(@core.Data::new("B")),
        ),
        interaction(
          "WriteAOnly",
          @core.ActionKind::Create,
          Some(@core.Data::new("A")),
        ),
        interaction(
          "PlainNoHandler",
          @core.ActionKind::Create,
          Some(@core.Data::new("A")),
        ),
        interaction("ListB", @core.ActionKind::Get, Some(@core.Data::new("B"))),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
priv struct HdiHarness {
  schema : @core.Schema
  ctrl : @runtime.Controller
  seen : Ref[@driver.IsolationLevel?]
}

///|
async fn hdi_harness(
  drv : &@driver.DatabaseDriver,
  trigger : HdiTrigger,
) -> HdiHarness {
  let schema = hdi_schema(trigger)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("hdi_copy_b", fn(_ctx, rec) {
    [
      @computations.TransformRowOutput::entity(
        Map([("name", rec.get("name").unwrap_or(@driver.SqlValue::Null))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let seen : Ref[@driver.IsolationLevel?] = Ref(None)
  for name in ["WriteBNoData", "WriteBDataA", "WriteBUpdateDataB"] {
    ctrl.register_action(name, async fn(wctx, _ictx) {
      seen.val = Some(wctx.current_isolation())
      let _ = wctx.create_fact("B", Map([("name", hdi_text("from-" + name))]))
    })
  }
  ctrl.register_action("WriteAOnly", async fn(wctx, _ictx) {
    seen.val = Some(wctx.current_isolation())
    let _ = wctx.create_fact("A", Map([("name", hdi_text("from-WriteAOnly"))]))
  })
  ctrl.setup()
  { schema, ctrl, seen, }
}

///|
/// Dispatches `name` and renders `name:result=<iso>,handler=<iso>,attempts=<n>`.
async fn hdi_observe(
  h : HdiHarness,
  name : String,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> String {
  h.seen.val = None
  let res = h.ctrl.dispatch(name, @runtime.InteractionContext::new(), options~)
  name +
  ":result=" +
  hdi_iso(Some(res.isolation)) +
  ",handler=" +
  hdi_iso(h.seen.val) +
  ",attempts=" +
  res.attempts.to_string()
}

///|
/// Handler-backed interactions in a schema whose bindings require serializable
/// execution: every one runs Serializable on the first attempt, whatever `data`
/// declares and whatever records the handler actually writes.
async fn hdi_run_handler_backed(
  drv : &@driver.DatabaseDriver,
  trigger : HdiTrigger,
) -> Unit {
  let h = hdi_harness(drv, trigger)
  let observed : Array[String] = []
  for name in ["WriteBNoData", "WriteBDataA", "WriteBUpdateDataB", "WriteAOnly"] {
    observed.push(hdi_observe(h, name))
  }
  assert_eq(
    observed.join(";"),
    [
      "WriteBNoData:result=Serializable,handler=Serializable,attempts=1", "WriteBDataA:result=Serializable,handler=Serializable,attempts=1",
      "WriteBUpdateDataB:result=Serializable,handler=Serializable,attempts=1", "WriteAOnly:result=Serializable,handler=Serializable,attempts=1",
    ].join(";"),
  )
  assert_eq(h.ctrl.count("B"), 3)
  assert_eq(h.ctrl.count("A"), 1)
}

///|
/// Interactions without a handler, query interactions, and handler-backed interactions in a
/// schema where no binding requires serializable execution run at what they are planned at; one
/// that asks for less than a computation it reaches needs is run again.
async fn hdi_run_unchanged(
  drv : &@driver.DatabaseDriver,
  plain_drv : &@driver.DatabaseDriver,
) -> Unit {
  let h = hdi_harness(drv, HdiTrigger::FlaggedCount)
  let observed : Array[String] = []
  observed.push(hdi_observe(h, "PlainNoHandler"))
  observed.push(
    hdi_observe(
      h,
      "WriteBNoData",
      options=@runtime.DispatchOptions::new(
        isolation=@driver.IsolationLevel::ReadCommitted,
      ),
    ),
  )
  let list_res = h.ctrl.dispatch("ListB", @runtime.InteractionContext::new())
  observed.push(
    "ListB:read_only=" +
    list_res.read_only.to_string() +
    ",result=" +
    hdi_iso(Some(list_res.isolation)),
  )
  // The per-interaction static plan is not changed by handler registration.
  observed.push(
    "plan(WriteBNoData)=" +
    @debug.to_string(
      h.schema
      .plan()
      .find_interaction_plan("WriteBNoData")
      .map(fn(p) { p.isolation }),
    ),
  )
  let plain = hdi_harness(plain_drv, HdiTrigger::NoSerializableBinding)
  for name in ["WriteBNoData", "WriteAOnly"] {
    observed.push("plain-schema " + hdi_observe(plain, name))
  }
  // What a caller asks for does not lower what a computation needs: PostgreSQL runs it again.
  // A transaction of SQLite is Serializable whatever it is begun with.
  let asked_for_less = if drv.dialect() is Postgres {
    "WriteBNoData:result=Serializable,handler=Serializable,attempts=2"
  } else {
    "WriteBNoData:result=ReadCommitted,handler=ReadCommitted,attempts=1"
  }
  assert_eq(
    observed.join(";"),
    [
      "PlainNoHandler:result=ReadCommitted,handler=none,attempts=1", asked_for_less,
      "ListB:read_only=true,result=ReadCommitted", "plan(WriteBNoData)=Some(ReadCommitted)",
      "plain-schema WriteBNoData:result=ReadCommitted,handler=ReadCommitted,attempts=1",
      "plain-schema WriteAOnly:result=ReadCommitted,handler=ReadCommitted,attempts=1",
    ].join(";"),
  )
}

///|
async test "handler-backed dispatch isolation: flagged binding raises to Serializable before BEGIN (SQLite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  hdi_run_handler_backed(drv, HdiTrigger::FlaggedCount)
  drv.close()
}

///|
async test "handler-backed dispatch isolation: flagged binding raises to Serializable before BEGIN (PostgreSQL)" {
  @driver.with_isolated_pg_db("hdi_flagged", max_connections=6, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    hdi_run_handler_backed(drv, HdiTrigger::FlaggedCount)
  })
}

///|
async test "handler-backed dispatch isolation: data-track transform raises to Serializable before BEGIN (SQLite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  hdi_run_handler_backed(drv, HdiTrigger::DataTrackTransform)
  drv.close()
}

///|
async test "handler-backed dispatch isolation: data-track transform raises to Serializable before BEGIN (PostgreSQL)" {
  @driver.with_isolated_pg_db("hdi_datatrack", max_connections=6, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    hdi_run_handler_backed(drv, HdiTrigger::DataTrackTransform)
  })
}

///|
async test "dispatch isolation unchanged: no handler, query, override, schema without serializable bindings (SQLite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let plain_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  hdi_run_unchanged(drv, plain_drv)
  drv.close()
  plain_drv.close()
}

///|
async test "dispatch isolation unchanged: no handler, query, override, schema without serializable bindings (PostgreSQL)" {
  @driver.with_isolated_pg_db("hdi_unchanged", max_connections=6, async fn(pg) {
    @driver.with_isolated_pg_db("hdi_unchanged_plain", max_connections=6, async fn(
      plain_pg,
    ) {
      let drv : &@driver.DatabaseDriver = pg
      let plain_drv : &@driver.DatabaseDriver = plain_pg
      hdi_run_unchanged(drv, plain_drv)
    })
  })
}
