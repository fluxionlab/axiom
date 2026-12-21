// `DefaultValueSpec::NowMs` on every row-insert path of the runtime.
//
// A column declaring `DefaultValueSpec::NowMs` that the inserting caller leaves
// out receives the clock value of the write: inside an interaction dispatch the
// dispatch's `now_ms`, on the other entry points the `Controller` clock as read
// when the transaction starts. Every row of one dispatch, one write call and
// one business or storage transaction receives the same value. An explicitly
// supplied value, explicit `Null` included, is kept as given. The value is
// resolved before `RecordStateMachine` `initial_state_rules` are evaluated and
// before `CheckConstraint`s are checked.
//
// Every test starts with a row whose clock column was left out, so that a path
// on which the default is not resolved fails the test.

///|
fn nmd_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn nmd_int(i : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(i)
}

///|
fn nmd_cell(v : @driver.SqlValue?) -> String {
  match v {
    None | Some(@driver.SqlValue::Null) => "NULL"
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    Some(other) => @debug.to_string(other)
  }
}

///|
/// A nullable integer column defaulting to the clock.
fn nmd_stamp(
  name~ : String = "stamped_at",
  nullable~ : Bool = true,
) -> @core.Property {
  @core.Property::int(
    name,
    nullable~,
    default_value=Some(@core.DefaultValueSpec::NowMs),
  )
}

///|
fn nmd_string_item(name : String) -> @core.PayloadItem {
  @core.PayloadItem::new(
    name,
    @core.PayloadItemType::Scalar(@core.ScalarType::String),
    required=true,
  )
}

///|
/// Lexicographic order on UTF-16 code units (`String`'s own order compares the
/// length first).
fn nmd_lex(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let c = a[i].to_int().compare(b[i].to_int())
    if c != 0 {
      return c
    }
  }
  a.length().compare(b.length())
}

///|
/// Renders the stored rows of `record` whose `label_property` starts with
/// `prefix` as `<label>=<stamped_at>`, sorted and joined by `;`.
async fn nmd_rows(
  ctrl : @runtime.Controller,
  record : String,
  prefix~ : String = "",
  label_property~ : String = "label",
  stamp_property~ : String = "stamped_at",
  relation~ : Bool = false,
) -> String {
  let recs = if relation {
    ctrl.find_relations(record) catch {
      err =>
        fail("find_relations(" + record + ") raised: " + @debug.to_string(err))
    }
  } else {
    ctrl.find_records(record) catch {
      err =>
        fail("find_records(" + record + ") raised: " + @debug.to_string(err))
    }
  }
  let parts : Array[String] = []
  for r in recs {
    let label = nmd_cell(r.get(label_property))
    if label.has_prefix(prefix) {
      parts.push(label + "=" + nmd_cell(r.get(stamp_property)))
    }
  }
  parts.sort_by(nmd_lex)
  parts.join(";")
}

///|
/// The fields of a row labelled `label` whose clock column follows `mode`:
/// `default` leaves it out, `explicit` supplies 42, `null` supplies `Null`.
fn nmd_fields(label : String, mode : String) -> Map[String, @driver.SqlValue] {
  let fields : Map[String, @driver.SqlValue] = Map([("label", nmd_text(label))])
  match mode {
    "explicit" => fields.set("stamped_at", nmd_int(42L))
    "null" => fields.set("stamped_at", @driver.SqlValue::Null)
    _ => ()
  }
  fields
}

///|
fn nmd_payload_text(ev : @storage.RecordMutationEvent, key : String) -> String {
  let rec = match ev.record {
    Some(r) => r
    None => return ""
  }
  let raw = match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return ""
  }
  let j = @json.parse(raw) catch { _ => return "" }
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
async fn nmd_dispatch(
  ctrl : @runtime.Controller,
  interaction : String,
  payload : Map[String, @driver.SqlValue],
) -> @runtime.DispatchResult {
  let res = ctrl.dispatch(
    interaction,
    @runtime.InteractionContext::new(user_id=Some("u1"), payload~),
  ) catch {
    err =>
      fail("dispatch(" + interaction + ") raised: " + @debug.to_string(err))
  }
  assert_true(res.error is None)
  res
}

///|
async fn nmd_on_sqlite(body : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body(drv)
  drv.close()
}

///|
async fn nmd_on_pg(
  label : String,
  body : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(label, max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    body(drv)
  })
}

// ---------------------------------------------------------------------------
// Write APIs: action handler, `Controller`, business transaction, storage
// transaction and transactional audit context.
// ---------------------------------------------------------------------------

///|
fn nmd_write_api_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("NmdItem", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let peer = @core.Entity::new("NmdPeer", properties=[
    @core.Property::string("label"),
  ])
  // Many-to-many with properties: stored as a join table.
  let link = @core.Relation::new(
    name=Some("NmdLink"),
    source="NmdItem",
    source_property="peers",
    target="NmdPeer",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label"), nmd_stamp()],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_write_api_mod",
      entities=[item, peer],
      relations=[link],
      interactions=[
        @core.Interaction::public(
          name="NmdHandlerWrite",
          action=@core.Action::new(
            "nmdHandlerWrite",
            kind=@core.ActionKind::Create,
          ),
        ),
        @core.Interaction::public(
          name="NmdAudited",
          action=@core.Action::new(
            "nmdAudited",
            kind=@core.ActionKind::Custom("nmdAudited"),
          ),
          persistence=@core.EventPersistence::TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=None,
          ),
        ),
      ],
    ),
  ])
}

///|
async fn nmd_write_api_controller(
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let schema = nmd_write_api_schema()
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.register_action("NmdHandlerWrite", async fn(wctx, _ictx) {
    let peer_ids : Array[String] = []
    for i in 0..<3 {
      let p = wctx.create_fact(
        "NmdPeer",
        Map([("label", nmd_text("h-peer-" + i.to_string()))]),
      )
      peer_ids.push(p.id().unwrap())
    }
    // The clock moves on while the handler runs; every row of the dispatch
    // still receives the dispatch's `now_ms`.
    clock.advance(100L)
    let item = wctx.create_fact("NmdItem", nmd_fields("h-default", "default"))
    let _ = wctx.create_fact("NmdItem", nmd_fields("h-explicit", "explicit"))
    let _ = wctx.create_fact("NmdItem", nmd_fields("h-null", "null"))
    clock.advance(100L)
    let _ = wctx.create_facts_batch("NmdItem", [
      nmd_fields("h-batch-1", "default"),
      nmd_fields("h-batch-2", "default"),
      nmd_fields("h-batch-explicit", "explicit"),
    ])
    let item_id = item.id().unwrap()
    let modes = ["default", "explicit", "null"]
    for i in 0..<3 {
      let fields = nmd_fields("h-link-" + modes[i], modes[i])
      let _ = wctx.create_relation(
        "NmdLink",
        item_id,
        peer_ids[i],
        properties=fields,
      )
    }
  })
  ctrl.register_action("NmdAudited", async fn(wctx, _ictx) {
    let _ = wctx.create_fact("NmdPeer", Map([("label", nmd_text("a-peer"))]))
  })
  ctrl.register_transactional_audit_callback(
    async fn(actx) {
      if actx.interaction_name == "NmdAudited" {
        clock.advance(100L)
        let _ = actx.create_fact("NmdItem", nmd_fields("a-default", "default"))
        let _ = actx.create_fact(
          "NmdItem",
          nmd_fields("a-explicit", "explicit"),
        )
        let _ = actx.create_fact("NmdItem", nmd_fields("a-null", "null"))
        let _ = actx.create_facts_batch("NmdItem", [
          nmd_fields("a-batch-1", "default"),
          nmd_fields("a-batch-2", "default"),
        ])
      }
    },
    name="nmd_audit",
  )
  ctrl.setup()
  ctrl
}

///|
async fn nmd_handler_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=5_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  let _ = nmd_dispatch(ctrl, "NmdHandlerWrite", Map([]))
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="h-"),
    "h-batch-1=5000;h-batch-2=5000;h-batch-explicit=42;h-default=5000;h-explicit=42;h-null=NULL",
  )
  assert_eq(
    nmd_rows(ctrl, "NmdLink", prefix="h-", relation=true),
    "h-link-default=5000;h-link-explicit=42;h-link-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: action handler create_fact, batch and relation (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_handler_run(drv) })
}

///|
async test "NowMs default on insert paths: action handler create_fact, batch and relation (pg)" {
  nmd_on_pg("nmd_handler", async fn(drv) { nmd_handler_run(drv) })
}

///|
async fn nmd_controller_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=6_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  let item = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdItem", nmd_fields("c-default", "default"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdItem", nmd_fields("c-explicit", "explicit"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdItem", nmd_fields("c-null", "null"))
  // Each write call is its own transaction and reads the clock when it starts;
  // the rows of one batch share the reading.
  clock.advance(100L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("NmdItem", [
      nmd_fields("c-batch-1", "default"),
      nmd_fields("c-batch-2", "default"),
      nmd_fields("c-batch-null", "null"),
    ])
  clock.advance(100L)
  let item_id = item.id().unwrap()
  for mode in ["default", "explicit", "null"] {
    let peer_id = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("NmdPeer", Map([("label", nmd_text("c-peer-" + mode))]))
      .id()
      .unwrap()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "NmdLink",
        item_id,
        peer_id,
        properties=nmd_fields("c-link-" + mode, mode),
      )
  }
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="c-"),
    "c-batch-1=6100;c-batch-2=6100;c-batch-null=NULL;c-default=6000;c-explicit=42;c-null=NULL",
  )
  assert_eq(
    nmd_rows(ctrl, "NmdLink", prefix="c-", relation=true),
    "c-link-default=6200;c-link-explicit=42;c-link-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: Controller create_fact, batch and relation (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_controller_run(drv) })
}

///|
async test "NowMs default on insert paths: Controller create_fact, batch and relation (pg)" {
  nmd_on_pg("nmd_ctrl", async fn(drv) { nmd_controller_run(drv) })
}

///|
async fn nmd_business_tx_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=7_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="nmd_btx"),
    async fn(scope) {
      // The clock moves on inside the transaction; every row of the
      // transaction receives the reading taken when it started.
      clock.advance(100L)
      let item = scope.create_fact(
        "NmdItem",
        nmd_fields("b-default", "default"),
      )
      let _ = scope.create_fact("NmdItem", nmd_fields("b-explicit", "explicit"))
      let _ = scope.create_fact("NmdItem", nmd_fields("b-null", "null"))
      clock.advance(100L)
      let _ = scope.create_facts_batch("NmdItem", [
        nmd_fields("b-batch-1", "default"),
        nmd_fields("b-batch-2", "default"),
        nmd_fields("b-batch-explicit", "explicit"),
      ])
      clock.advance(100L)
      for mode in ["default", "explicit", "null"] {
        let peer = scope.create_fact(
          "NmdPeer",
          Map([("label", nmd_text("b-peer-" + mode))]),
        )
        let _ = scope.create_relation(
          "NmdLink",
          item.id().unwrap(),
          peer.id().unwrap(),
          properties=nmd_fields("b-link-" + mode, mode),
        )
      }
    },
  )
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="b-"),
    "b-batch-1=7000;b-batch-2=7000;b-batch-explicit=42;b-default=7000;b-explicit=42;b-null=NULL",
  )
  assert_eq(
    nmd_rows(ctrl, "NmdLink", prefix="b-", relation=true),
    "b-link-default=7000;b-link-explicit=42;b-link-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: business transaction create_fact, batch and relation (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_business_tx_run(drv) })
}

///|
async test "NowMs default on insert paths: business transaction create_fact, batch and relation (pg)" {
  nmd_on_pg("nmd_btx", async fn(drv) { nmd_business_tx_run(drv) })
}

///|
async fn nmd_storage_tx_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=8_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  ctrl.run_in_storage_transaction(async fn(scope) {
    clock.advance(100L)
    let _ = scope.create_fact("NmdItem", nmd_fields("s-default", "default"))
    let _ = scope.create_fact("NmdItem", nmd_fields("s-explicit", "explicit"))
    let _ = scope.create_fact("NmdItem", nmd_fields("s-null", "null"))
    clock.advance(100L)
    let _ = scope.create_facts_batch("NmdItem", [
      nmd_fields("s-batch-1", "default"),
      nmd_fields("s-batch-2", "default"),
      nmd_fields("s-batch-null", "null"),
    ])
  })
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="s-"),
    "s-batch-1=8000;s-batch-2=8000;s-batch-null=NULL;s-default=8000;s-explicit=42;s-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: storage transaction create_fact and batch (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_storage_tx_run(drv) })
}

///|
async test "NowMs default on insert paths: storage transaction create_fact and batch (pg)" {
  nmd_on_pg("nmd_stx", async fn(drv) { nmd_storage_tx_run(drv) })
}

///|
async fn nmd_audit_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=9_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  let _ = nmd_dispatch(ctrl, "NmdAudited", Map([]))
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="a-"),
    "a-batch-1=9000;a-batch-2=9000;a-default=9000;a-explicit=42;a-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: transactional audit create_fact and batch (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_audit_run(drv) })
}

///|
async test "NowMs default on insert paths: transactional audit create_fact and batch (pg)" {
  nmd_on_pg("nmd_audit", async fn(drv) { nmd_audit_run(drv) })
}

// ---------------------------------------------------------------------------
// `Controller::dispatch_event_source`.
// ---------------------------------------------------------------------------

///|
async fn nmd_event_source_run(drv : &@driver.DatabaseDriver) -> Unit {
  let ticket = @core.Entity::new("NmdTicket", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("nmd_event_source_mod", entities=[ticket], event_sources=[
      @core.EventSource::new("NmdOpenTicket", "NmdTicket"),
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=10_000L)
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.setup()
  let open = async fn(label : String, mode : String) {
    let res = ctrl.dispatch_event_source(
      "NmdOpenTicket",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=nmd_fields(label, mode),
      ),
    ) catch {
      err =>
        fail(
          "dispatch_event_source(" +
          label +
          ") raised: " +
          @debug.to_string(err),
        )
    }
    assert_true(res.error is None)
    clock.advance(100L)
  }
  open("e-default", "default")
  open("e-explicit", "explicit")
  open("e-null", "null")
  open("e-later", "default")
  assert_eq(
    nmd_rows(ctrl, "NmdTicket"),
    "e-default=10000;e-explicit=42;e-later=10300;e-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: dispatch_event_source row (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_event_source_run(drv) })
}

///|
async test "NowMs default on insert paths: dispatch_event_source row (pg)" {
  nmd_on_pg("nmd_es", async fn(drv) { nmd_event_source_run(drv) })
}

// ---------------------------------------------------------------------------
// EventTrack `Transform` rows of a computation-owned entity.
// ---------------------------------------------------------------------------

///|
async fn nmd_transform_run(drv : &@driver.DatabaseDriver) -> Unit {
  let folded = @core.Entity::new("NmdFolded", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_transform_mod",
      entities=[folded],
      interactions=[
        @core.Interaction::public(
          name="NmdFold",
          action=@core.Action::new("nmdFold", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              nmd_string_item("label"),
              nmd_string_item("mode"),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nmd_folded_transform"),
          target=@core.BindingTarget::Entity("NmdFolded"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_fold", ["NmdFold"]),
              ]),
              callback_name="nmd_fold_rows",
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("nmd_fold_rows", fn(_ctx, ev) {
    let label = nmd_payload_text(ev, "label")
    let mode = nmd_payload_text(ev, "mode")
    if mode == "pair" {
      [
        @computations.TransformRowOutput::entity(
          nmd_fields(label + "-1", "default"),
        ),
        @computations.TransformRowOutput::entity(
          nmd_fields(label + "-2", "default"),
        ),
      ]
    } else {
      [@computations.TransformRowOutput::entity(nmd_fields(label, mode))]
    }
  })
  let clock = @runtime.ManualClock::new(initial_ms=11_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let fold = async fn(label : String, mode : String) {
    let _ = nmd_dispatch(
      ctrl,
      "NmdFold",
      Map([("label", nmd_text(label)), ("mode", nmd_text(mode))]),
    )
    clock.advance(100L)
  }
  fold("f-default", "default")
  fold("f-explicit", "explicit")
  fold("f-null", "null")
  fold("f-pair", "pair")
  assert_eq(
    nmd_rows(ctrl, "NmdFolded"),
    "f-default=11000;f-explicit=42;f-null=NULL;f-pair-1=11300;f-pair-2=11300",
  )
}

///|
async test "NowMs default on insert paths: EventTrack Transform rows (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_transform_run(drv) })
}

///|
async test "NowMs default on insert paths: EventTrack Transform rows (pg)" {
  nmd_on_pg("nmd_tf", async fn(drv) { nmd_transform_run(drv) })
}

// ---------------------------------------------------------------------------
// `KeyedProjection` rows (natural-key upsert of a computation-owned entity).
// ---------------------------------------------------------------------------

///|
async fn nmd_keyed_controller(
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let source = @core.Entity::new("NmdSource", properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
    @core.Property::string("mode"),
  ])
  let projected = @core.Entity::new("NmdProjected", properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("nmd_keyed_mod", entities=[source, projected], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("nmd_projection"),
        target=@core.BindingTarget::Entity("NmdProjected"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="NmdSource",
            key_properties=["code"],
            callback_name="nmd_project_rows",
            attribute_query=["code", "label", "mode"],
          ),
        ),
      ),
    ]),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("nmd_project_rows", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let fields = nmd_fields(
      nmd_cell(rec.get("label")),
      nmd_cell(rec.get("mode")),
    )
    fields.set("code", rec.get("code").unwrap_or(@driver.SqlValue::Null))
    [@computations.TransformRowOutput::entity(fields)]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  ctrl
}

///|
fn nmd_source_fields(
  code : String,
  label : String,
  mode : String,
) -> Map[String, @driver.SqlValue] {
  Map([
    ("code", nmd_text(code)),
    ("label", nmd_text(label)),
    ("mode", nmd_text(mode)),
  ])
}

///|
async fn nmd_keyed_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=12_000L)
  let ctrl = nmd_keyed_controller(drv, clock)
  let source_ids : Map[String, String] = Map([])
  for mode in ["default", "explicit", "null"] {
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "NmdSource",
        Map([
          ("code", nmd_text(mode)),
          ("label", nmd_text("p-" + mode)),
          ("mode", nmd_text(mode)),
        ]),
      )
    source_ids.set(mode, rec.id().unwrap())
    clock.advance(100L)
  }
  assert_eq(
    nmd_rows(ctrl, "NmdProjected"),
    "p-default=12000;p-explicit=42;p-null=NULL",
  )
  // Re-projecting an existing key updates the projected columns only; the clock
  // column of the existing row is kept.
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "NmdSource",
      @storage.MatchExp::Eq("id", nmd_text(source_ids.get("default").unwrap())),
      Map([("label", nmd_text("p-default-renamed"))]),
    )
  assert_eq(
    nmd_rows(ctrl, "NmdProjected"),
    "p-default-renamed=12000;p-explicit=42;p-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: KeyedProjection rows (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_keyed_run(drv) })
}

///|
async test "NowMs default on insert paths: KeyedProjection rows (pg)" {
  nmd_on_pg("nmd_kp", async fn(drv) { nmd_keyed_run(drv) })
}

// ---------------------------------------------------------------------------
// Rows inserted by computations that a business transaction's or a storage
// transaction's own writes trigger, and rows the transactional audit callback
// inserts when a business transaction commits: one value per transaction, the
// reading taken when the transaction started.
// ---------------------------------------------------------------------------

///|
async fn nmd_tx_computation_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=18_000L)
  let ctrl = nmd_keyed_controller(drv, clock)
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="nmd_btx_computation"),
    async fn(scope) {
      for mode in ["default", "explicit", "null"] {
        clock.advance(100L)
        let _ = scope.create_fact(
          "NmdSource",
          nmd_source_fields("b-" + mode, "pb-" + mode, mode),
        )
      }
      clock.advance(100L)
      let _ = scope.create_facts_batch("NmdSource", [
        nmd_source_fields("b-batch-1", "pb-batch-1", "default"),
        nmd_source_fields("b-batch-2", "pb-batch-2", "default"),
      ])
      clock.advance(100L)
      // Moving a source to a new key projects a row under that key.
      let _ = scope.update_fact(
        "NmdSource",
        @storage.MatchExp::Eq("code", nmd_text("b-batch-2")),
        Map([("code", nmd_text("b-moved")), ("label", nmd_text("pb-moved"))]),
      )
    },
  )
  assert_eq(
    nmd_rows(ctrl, "NmdProjected", prefix="pb-"),
    "pb-batch-1=18000;pb-default=18000;pb-explicit=42;pb-moved=18000;pb-null=NULL",
  )
  clock.set(19_000L)
  ctrl.run_in_storage_transaction(async fn(scope) {
    for mode in ["default", "explicit", "null"] {
      clock.advance(100L)
      let _ = scope.create_fact(
        "NmdSource",
        nmd_source_fields("s-" + mode, "ps-" + mode, mode),
      )
    }
    clock.advance(100L)
    let _ = scope.create_facts_batch("NmdSource", [
      nmd_source_fields("s-batch-1", "ps-batch-1", "default"),
    ])
  })
  assert_eq(
    nmd_rows(ctrl, "NmdProjected", prefix="ps-"),
    "ps-batch-1=19000;ps-default=19000;ps-explicit=42;ps-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: computation rows inside business and storage transactions (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_tx_computation_run(drv) })
}

///|
async test "NowMs default on insert paths: computation rows inside business and storage transactions (pg)" {
  nmd_on_pg("nmd_txc", async fn(drv) { nmd_tx_computation_run(drv) })
}

///|
async fn nmd_tx_audit_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=20_000L)
  let ctrl = nmd_write_api_controller(drv, clock)
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="nmd_btx_audit"),
    async fn(scope) {
      clock.advance(100L)
      let res = scope.dispatch(
        "NmdAudited",
        @runtime.InteractionContext::new(user_id=Some("u1"), payload=Map([])),
      )
      assert_true(res.error is None)
      clock.advance(100L)
      // A dispatch inside the transaction takes its own `now_ms`.
      let res = scope.dispatch(
        "NmdHandlerWrite",
        @runtime.InteractionContext::new(user_id=Some("u1"), payload=Map([])),
      )
      assert_true(res.error is None)
      clock.advance(100L)
    },
  )
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="a-"),
    "a-batch-1=20000;a-batch-2=20000;a-default=20000;a-explicit=42;a-null=NULL",
  )
  assert_eq(
    nmd_rows(ctrl, "NmdItem", prefix="h-"),
    "h-batch-1=20200;h-batch-2=20200;h-batch-explicit=42;h-default=20200;h-explicit=42;h-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: dispatch rows and commit-time audit rows of a business transaction (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_tx_audit_run(drv) })
}

///|
async test "NowMs default on insert paths: dispatch rows and commit-time audit rows of a business transaction (pg)" {
  nmd_on_pg("nmd_txa", async fn(drv) { nmd_tx_audit_run(drv) })
}

// ---------------------------------------------------------------------------
// Commit-time phase 1 wave of a business transaction: the rows computations
// insert while propagating the events a `RuntimeHook` returns from
// `after_propagation_before_finalize` get the transaction-start reading.
// ---------------------------------------------------------------------------

///|
/// Returns, once, an interaction event for `NmdFold` when it sees a `Create`
/// of `NmdPlain`.
struct NmdPhase1Hook {
  fired : Ref[Bool]
}

///|
impl @runtime.RuntimeHook for NmdPhase1Hook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for NmdPhase1Hook with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for NmdPhase1Hook with fn after_commit(
  _self,
  _id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for NmdPhase1Hook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _record_id,
  _payload,
) {
  ()
}

///|
impl @runtime.RuntimeHook for NmdPhase1Hook with fn after_propagation_before_finalize(
  self,
  _ctx,
  events,
) {
  if self.fired.val {
    return []
  }
  for ev in events {
    if ev.record_name == "NmdPlain" &&
      ev.kind == @core.MutationEventKind::Create {
      self.fired.val = true
      let fields : Map[String, @driver.SqlValue] = Map([
        ("id", nmd_text("nmd-phase1-event")),
        ("interaction_name", nmd_text("NmdFold")),
        (
          "payload_json",
          nmd_text("{\"label\":\"ph-default\",\"mode\":\"default\"}"),
        ),
      ])
      return [
        @storage.RecordMutationEvent::new(
          kind=@core.MutationEventKind::Create,
          record_name=@core.interaction_event_entity_name,
          record_id="nmd-phase1-event",
          record=Some(@storage.Record::new(fields~)),
        ),
      ]
    }
  }
  []
}

///|
async fn nmd_phase1_run(drv : &@driver.DatabaseDriver) -> Unit {
  let plain = @core.Entity::new("NmdPlain", properties=[
    @core.Property::string("label"),
  ])
  let folded = @core.Entity::new("NmdFolded", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_phase1_mod",
      entities=[plain, folded],
      interactions=[
        @core.Interaction::public(
          name="NmdFold",
          action=@core.Action::new("nmdFold", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              nmd_string_item("label"),
              nmd_string_item("mode"),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nmd_phase1_transform"),
          target=@core.BindingTarget::Entity("NmdFolded"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_fold", ["NmdFold"]),
              ]),
              callback_name="nmd_phase1_rows",
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("nmd_phase1_rows", fn(_ctx, ev) {
    [
      @computations.TransformRowOutput::entity(
        nmd_fields(nmd_payload_text(ev, "label"), nmd_payload_text(ev, "mode")),
      ),
    ]
  })
  let clock = @runtime.ManualClock::new(initial_ms=22_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_hook(NmdPhase1Hook::{ fired: Ref(false), })
  ctrl.setup()
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="nmd_btx_phase1"),
    async fn(scope) {
      clock.advance(100L)
      let _ = scope.create_fact("NmdPlain", Map([("label", nmd_text("plain"))]))
      clock.advance(100L)
    },
  )
  assert_eq(nmd_rows(ctrl, "NmdFolded"), "ph-default=22000")
}

///|
async test "NowMs default on insert paths: commit-time phase 1 wave of a business transaction (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_phase1_run(drv) })
}

///|
async test "NowMs default on insert paths: commit-time phase 1 wave of a business transaction (pg)" {
  nmd_on_pg("nmd_phase1", async fn(drv) { nmd_phase1_run(drv) })
}

// ---------------------------------------------------------------------------
// Applying an async return: the rows the `async_return` callback inserts and the
// rows downstream computations insert while its mutations propagate get one
// value, the reading the return's transaction took.
// ---------------------------------------------------------------------------

///|
async fn nmd_async_return_run(drv : &@driver.DatabaseDriver) -> Unit {
  let folded = @core.Entity::new("NmdAsyncDoc", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let copied = @core.Entity::new("NmdAsyncCopy", properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
    nmd_stamp(),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_async_mod",
      entities=[folded, copied],
      interactions=[
        @core.Interaction::public(
          name="NmdAsyncFold",
          action=@core.Action::new(
            "nmdAsyncFold",
            kind=@core.ActionKind::Create,
          ),
          payload=Some(@core.Payload::new([nmd_string_item("label")])),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nmd_async_fold"),
          target=@core.BindingTarget::Entity("NmdAsyncDoc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_fold", ["NmdAsyncFold"]),
              ]),
              callback_name="nmd_async_rows",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("nmd_async_copy"),
          target=@core.BindingTarget::Entity("NmdAsyncCopy"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="NmdAsyncDoc",
              key_properties=["label"],
              callback_name="nmd_async_copy_rows",
              attribute_query=["label"],
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("nmd_async_rows", fn(_ctx, _ev) { [] })
  cbs.register_keyed_projection("nmd_async_copy_rows", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let label = nmd_cell(rec.get("label"))
    let fields = nmd_fields("copy-" + label, "default")
    fields.set("code", nmd_text(label))
    [@computations.TransformRowOutput::entity(fields)]
  })
  let clock = @runtime.ManualClock::new(initial_ms=23_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "nmd_async_fold",
      @runtime.ComputationTarget::Entity("NmdAsyncDoc"),
      data_dep_sources=[@core.interaction_event_entity_name],
      compute=fn(_ctx, _host_id) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=async fn(rctx, result, _args) {
        let label = match result {
          Some(Object(m)) =>
            match m.get("label") {
              Some(String(l)) => l
              _ => "<none>"
            }
          _ => "<none>"
        }
        // The clock moves on while the callback runs.
        clock.advance(100L)
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = rctx.comp_ctx.create_owned_entity(
          "NmdAsyncDoc",
          nmd_fields(label, "default"),
          emitted,
        )
        @async_computations.AsyncReturnApplyResult::Mutations(emitted)
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let _ = nmd_dispatch(
    ctrl,
    "NmdAsyncFold",
    Map([("label", nmd_text("as-default"))]),
  )
  let tasks = engine.list_tasks(drv, "nmd_async_fold")
  let task_id = tasks[tasks.length() - 1].id
  clock.advance(100L)
  let _ = engine.complete_task_as_worker(
    drv,
    "nmd_async_fold",
    task_id,
    Json::object(Map([("label", Json::string("as-default"))])),
  )
  assert_eq(
    engine.handle_async_return(ctrl, "nmd_async_fold", task_id),
    @async_computations.AsyncReturnOutcome::Applied,
  )
  assert_eq(nmd_rows(ctrl, "NmdAsyncDoc"), "as-default=23100")
  assert_eq(nmd_rows(ctrl, "NmdAsyncCopy"), "copy-as-default=23100")
}

///|
async test "NowMs default on insert paths: async return and its propagation (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_async_return_run(drv) })
}

///|
async test "NowMs default on insert paths: async return and its propagation (pg)" {
  nmd_on_pg("nmd_async", async fn(drv) { nmd_async_return_run(drv) })
}

// ---------------------------------------------------------------------------
// Group hosts created by `auto_create_host` (natural-key ensure). The host row
// is built from the join key only, so its clock column is always left out.
// ---------------------------------------------------------------------------

///|
async fn nmd_host_run(drv : &@driver.DatabaseDriver) -> Unit {
  let grouped = @core.Entity::new("NmdMember", properties=[
    @core.Property::string("code"),
  ])
  let group = @core.Entity::new(
    "NmdGroup",
    properties=[
      @core.Property::string("code"),
      @core.Property::int("cnt", nullable=true),
      nmd_stamp(),
    ],
    identity=Some(@core.EntityIdentity::new("uk_nmd_group_code", ["code"])),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("nmd_host_mod", entities=[grouped, group], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("nmd_group_count"),
        target=@core.BindingTarget::Property(record="NmdGroup", property="cnt"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="NmdMember"),
        ),
        join_key=Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="code",
              source_property="code",
            ),
          ]),
        ),
        auto_create_host=true,
      ),
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=13_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdMember", Map([("code", nmd_text("x"))]))
  clock.advance(500L)
  // A second member of an existing group leaves the host's clock column alone.
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdMember", Map([("code", nmd_text("x"))]))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdMember", Map([("code", nmd_text("y"))]))
  assert_eq(
    nmd_rows(ctrl, "NmdGroup", label_property="code"),
    "x=13000;y=13500",
  )
}

///|
async test "NowMs default on insert paths: auto-created group host (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_host_run(drv) })
}

///|
async test "NowMs default on insert paths: auto-created group host (pg)" {
  nmd_on_pg("nmd_host", async fn(drv) { nmd_host_run(drv) })
}

// ---------------------------------------------------------------------------
// Links with properties inserted by an EventTrack `Transform` into a
// computation-owned relation.
// ---------------------------------------------------------------------------

///|
async fn nmd_relation_transform_run(drv : &@driver.DatabaseDriver) -> Unit {
  let doc = @core.Entity::new("NmdDoc", properties=[
    @core.Property::string("label"),
  ])
  let tag = @core.Entity::new("NmdTag", properties=[
    @core.Property::string("label"),
  ])
  let doc_tag = @core.Relation::new(
    name=Some("NmdDocTag"),
    source="NmdDoc",
    source_property="tags",
    target="NmdTag",
    target_property="docs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label"), nmd_stamp()],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_relation_mod",
      entities=[doc, tag],
      relations=[doc_tag],
      interactions=[
        @core.Interaction::public(
          name="NmdTagDoc",
          action=@core.Action::new("nmdTagDoc", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              nmd_string_item("doc_id"),
              nmd_string_item("tag_id"),
              nmd_string_item("label"),
              nmd_string_item("mode"),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nmd_doc_tag_transform"),
          target=@core.BindingTarget::Relation("NmdDocTag"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_tag", ["NmdTagDoc"]),
              ]),
              callback_name="nmd_doc_tag_links",
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("nmd_doc_tag_links", fn(_ctx, ev) {
    [
      @computations.TransformRowOutput::relation(
        source_id=nmd_payload_text(ev, "doc_id"),
        target_id=nmd_payload_text(ev, "tag_id"),
        properties=nmd_fields(
          nmd_payload_text(ev, "label"),
          nmd_payload_text(ev, "mode"),
        ),
      ),
    ]
  })
  let clock = @runtime.ManualClock::new(initial_ms=14_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let doc_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdDoc", Map([("label", nmd_text("doc"))]))
    .id()
    .unwrap()
  for mode in ["default", "explicit", "null"] {
    let tag_id = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("NmdTag", Map([("label", nmd_text(mode))]))
      .id()
      .unwrap()
    let _ = nmd_dispatch(
      ctrl,
      "NmdTagDoc",
      Map([
        ("doc_id", nmd_text(doc_id)),
        ("tag_id", nmd_text(tag_id)),
        ("label", nmd_text("r-" + mode)),
        ("mode", nmd_text(mode)),
      ]),
    )
    clock.advance(100L)
  }
  assert_eq(
    nmd_rows(ctrl, "NmdDocTag", relation=true),
    "r-default=14000;r-explicit=42;r-null=NULL",
  )
}

///|
async test "NowMs default on insert paths: relation link inserted by a Transform (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_relation_transform_run(drv) })
}

///|
async test "NowMs default on insert paths: relation link inserted by a Transform (pg)" {
  nmd_on_pg("nmd_rel", async fn(drv) { nmd_relation_transform_run(drv) })
}

// ---------------------------------------------------------------------------
// The interaction event row of a dedicated event entity. The runtime builds
// the row itself, so its clock column is always left out.
// ---------------------------------------------------------------------------

///|
async fn nmd_event_row_run(drv : &@driver.DatabaseDriver) -> Unit {
  let event = @core.Entity::new("NmdPingEvent", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
    nmd_stamp(name="received_at", nullable=false),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_event_row_mod",
      entities=[event],
      dictionaries=[
        @core.RealDictionary::new("nmd_ping_count", @core.ScalarType::Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="NmdPing",
          action=@core.Action::new("nmdPing", kind=@core.ActionKind::Create),
          payload=Some(@core.Payload::new([nmd_string_item("label")])),
          event_entity_name="NmdPingEvent",
        ),
      ],
      computation_bindings=[
        // A consumer of the event entity, so the event row is persisted.
        @core.ComputationBinding::new(
          id=Some("nmd_ping_count"),
          target=@core.BindingTarget::Global("nmd_ping_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="NmdPingEvent"),
          ),
        ),
      ],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=15_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let _ = nmd_dispatch(ctrl, "NmdPing", Map([("label", nmd_text("one"))]))
  clock.advance(100L)
  let _ = nmd_dispatch(ctrl, "NmdPing", Map([("label", nmd_text("two"))]))
  let recs = ctrl.find_records("NmdPingEvent")
  let parts : Array[String] = []
  for r in recs {
    parts.push(
      nmd_cell(r.get("received_at")) + "/" + nmd_cell(r.get("created_at")),
    )
  }
  parts.sort_by(nmd_lex)
  // The clock column holds the dispatch's `now_ms`, the value the runtime also
  // writes to `created_at`.
  assert_eq(parts.join(";"), "15000/15000;15100/15100")
}

///|
async test "NowMs default on insert paths: interaction event row of a dedicated event entity (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_event_row_run(drv) })
}

///|
async test "NowMs default on insert paths: interaction event row of a dedicated event entity (pg)" {
  nmd_on_pg("nmd_evrow", async fn(drv) { nmd_event_row_run(drv) })
}

// ---------------------------------------------------------------------------
// Resolution order: `initial_state_rules` and `CheckConstraint`s see the clock
// value.
// ---------------------------------------------------------------------------

///|
fn nmd_ordering_schema() -> @core.Schema raise @core.SchemaError {
  let ruled = @core.Entity::new("NmdRuled", properties=[
    @core.Property::string("label"),
    nmd_stamp(),
    @core.Property::string("status"),
    @core.Property::int("version"),
  ])
  let checked = @core.Entity::new(
    "NmdChecked",
    properties=[@core.Property::string("label"), nmd_stamp()],
    check_constraints=[
      @core.CheckConstraint::new(
        "chk_nmd_stamp_before_1000",
        @core.ScalarExpr::lt(
          @core.ScalarExpr::col("stamped_at"),
          @core.ScalarExpr::int(1000L),
        ),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "nmd_ordering_mod",
      entities=[ruled, checked],
      interactions=[
        @core.Interaction::public(
          name="NmdCloseRuled",
          action=@core.Action::new(
            "nmdCloseRuled",
            kind=@core.ActionKind::Custom("nmdCloseRuled"),
          ),
          payload=Some(@core.Payload::new([nmd_string_item("record_id")])),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nmd_ruled_rsm"),
          target=@core.BindingTarget::Properties(record="NmdRuled", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("version"),
              states=[
                @core.StateNodeSpec::new("open"),
                @core.StateNodeSpec::new("stamped"),
                @core.StateNodeSpec::new("closed"),
              ],
              initial_state="open",
              initial_state_rules=[
                (
                  @core.BoolExp::atom("stamped_at", @core.MatchOp::IsNotNull),
                  "stamped",
                ),
              ],
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="stamped",
                  next="closed",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.record_id",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::Eq(Json::string("NmdCloseRuled")),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn nmd_ordering_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = nmd_ordering_schema()
  let clock = @runtime.ManualClock::new(initial_ms=16_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  // `initial_state_rules` read the clock value of the row being inserted.
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdRuled", nmd_fields("o-default", "default"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdRuled", nmd_fields("o-null", "null"))
  let ruled = ctrl.find_records("NmdRuled")
  let ruled_parts : Array[String] = []
  for r in ruled {
    ruled_parts.push(
      nmd_cell(r.get("label")) +
      "=" +
      nmd_cell(r.get("stamped_at")) +
      ":" +
      nmd_cell(r.get("status")),
    )
  }
  ruled_parts.sort_by(nmd_lex)
  assert_eq(ruled_parts.join(";"), "o-default=16000:stamped;o-null=NULL:open")
  // The same holds for the rows of a batch.
  clock.advance(100L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("NmdRuled", [
      nmd_fields("o-batch", "default"),
      nmd_fields("o-batch-null", "null"),
    ])
  let batch_parts : Array[String] = []
  for r in ctrl.find_records("NmdRuled") {
    let label = nmd_cell(r.get("label"))
    if label.has_prefix("o-batch") {
      batch_parts.push(
        label +
        "=" +
        nmd_cell(r.get("stamped_at")) +
        ":" +
        nmd_cell(r.get("status")),
      )
    }
  }
  batch_parts.sort_by(nmd_lex)
  assert_eq(
    batch_parts.join(";"),
    "o-batch-null=NULL:open;o-batch=16100:stamped",
  )
  // A `CheckConstraint` is evaluated against the clock value.
  let rejected = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("NmdChecked", nmd_fields("k-default", "default"))
    "inserted"
  } catch {
    err => @debug.to_string(err)
  }
  assert_true(rejected.contains("chk_nmd_stamp_before_1000"))
  assert_eq(nmd_rows(ctrl, "NmdChecked"), "")
  let batch_rejected = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_facts_batch("NmdChecked", [nmd_fields("k-batch", "default")])
    "inserted"
  } catch {
    err => @debug.to_string(err)
  }
  assert_true(batch_rejected.contains("chk_nmd_stamp_before_1000"))
  assert_eq(nmd_rows(ctrl, "NmdChecked"), "")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "NmdChecked",
      Map([("label", nmd_text("k-explicit")), ("stamped_at", nmd_int(500L))]),
    )
  assert_eq(nmd_rows(ctrl, "NmdChecked"), "k-explicit=500")
}

///|
async test "NowMs default on insert paths: initial_state_rules and CheckConstraint see the clock value (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_ordering_run(drv) })
}

///|
async test "NowMs default on insert paths: initial_state_rules and CheckConstraint see the clock value (pg)" {
  nmd_on_pg("nmd_order", async fn(drv) { nmd_ordering_run(drv) })
}

// ---------------------------------------------------------------------------
// A concrete input of a `MergedEntity` or `MergedRelation` receives the clock
// default declared in the merged record's `common_properties`, as it receives a
// `Literal` default; an input that declares the property itself without a
// default still receives it.
// ---------------------------------------------------------------------------

///|
async fn nmd_merged_run(drv : &@driver.DatabaseDriver) -> Unit {
  let person = @core.Entity::new("NmdPerson", properties=[
    @core.Property::string("label"),
  ])
  let bot = @core.Entity::new("NmdBot", properties=[
    @core.Property::string("label"),
    @core.Property::int("stamped_at", nullable=true),
  ])
  let actor = @core.Entity::merged(
    "NmdActor",
    input_entities=["NmdPerson", "NmdBot"],
    common_properties=[
      nmd_stamp(),
      @core.Property::int(
        "score",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(7.0))),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("nmd_merged_mod", entities=[person, bot, actor]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=17_000L)
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdPerson", nmd_fields("m-person", "default"))
  clock.advance(100L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdBot", nmd_fields("m-bot", "default"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NmdBot", nmd_fields("m-bot-explicit", "explicit"))
  assert_eq(nmd_rows(ctrl, "NmdPerson"), "m-person=17000")
  assert_eq(nmd_rows(ctrl, "NmdBot"), "m-bot-explicit=42;m-bot=17100")
  // The `Literal` default of the same declaration reaches the input too.
  assert_eq(nmd_rows(ctrl, "NmdPerson", stamp_property="score"), "m-person=7")
}

///|
async fn nmd_merged_relation_run(drv : &@driver.DatabaseDriver) -> Unit {
  let node = @core.Entity::new("NmdNode", properties=[
    @core.Property::string("label"),
  ])
  let near = @core.Relation::new(
    name=Some("NmdNear"),
    source="NmdNode",
    source_property="nearOut",
    target="NmdNode",
    target_property="nearIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label")],
  )
  let far = @core.Relation::new(
    name=Some("NmdFar"),
    source="NmdNode",
    source_property="farOut",
    target="NmdNode",
    target_property="farIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("label")],
  )
  let all_links = @core.Relation::merged(
    name="NmdAllLinks",
    source="NmdNode",
    source_property="allOut",
    target="NmdNode",
    target_property="allIn",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["NmdNear", "NmdFar"],
    common_properties=[nmd_stamp()],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("nmd_merged_rel_mod", entities=[node], relations=[
      near, far, all_links,
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=21_000L)
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.setup()
  let ids : Array[String] = []
  for i in 0..<4 {
    ids.push(
      ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("NmdNode", Map([("label", nmd_text("n-" + i.to_string()))]))
      .id()
      .unwrap(),
    )
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "NmdNear",
      ids[0],
      ids[1],
      properties=nmd_fields("r-near", "default"),
    )
  clock.advance(100L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "NmdFar",
      ids[0],
      ids[2],
      properties=nmd_fields("r-far", "default"),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "NmdFar",
      ids[0],
      ids[3],
      properties=nmd_fields("r-far-explicit", "explicit"),
    )
  assert_eq(nmd_rows(ctrl, "NmdNear", relation=true), "r-near=21000")
  assert_eq(
    nmd_rows(ctrl, "NmdFar", relation=true),
    "r-far-explicit=42;r-far=21100",
  )
}

///|
async test "NowMs default on insert paths: concrete input of a merged relation (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_merged_relation_run(drv) })
}

///|
async test "NowMs default on insert paths: concrete input of a merged relation (pg)" {
  nmd_on_pg("nmd_merged_rel", async fn(drv) { nmd_merged_relation_run(drv) })
}

///|
async test "NowMs default on insert paths: concrete input of a merged entity (sqlite)" {
  nmd_on_sqlite(async fn(drv) { nmd_merged_run(drv) })
}

///|
async test "NowMs default on insert paths: concrete input of a merged entity (pg)" {
  nmd_on_pg("nmd_merged", async fn(drv) { nmd_merged_run(drv) })
}
