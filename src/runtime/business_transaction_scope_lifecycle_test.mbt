///|
/// What a business transaction scope lets go of: a rolled-back savepoint announces nothing of
/// what was done inside it and tells the hooks, a closed scope refuses further work, and an
/// error that leaves a savepoint or the transaction carries no parameter named as a secret.

///|
priv struct RollbackSpy {
  mut rollbacks : Int32
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn on_rollback(self, _tx_id) {
  self.rollbacks = self.rollbacks + 1
}

///|
impl @runtime.RuntimeHook for RollbackSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn scope_lifecycle_schema() -> @core.Schema raise @core.SchemaError {
  let note = @core.Entity::new("ScopeNote", properties=[
    @core.Property::string("text"),
    @core.Property::string(
      "pin",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let add_note = @core.Interaction::new(
    name="AddScopeNote",
    action=@core.Action::new("add_scope_note", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "text",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
    persistence=@core.EventPersistence::TelemetryStream,
  )
  let list_notes = @core.Interaction::new(
    name="ListScopeNotes",
    action=@core.Action::new("list_scope_notes", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("ScopeNote")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("never", handler_name=Some("never")),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
  @core.Schema::compile([
    @core.SchemaModule::new("scope_lifecycle_mod", entities=[note], interactions=[
      add_note, list_notes,
    ]),
  ])
}

///|
fn scope_note_ctx(text : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    payload=Map([("text", @driver.SqlValue::Text(text))]),
  )
}

///|
/// An error whose parameters hold a value under the name of a secret column. Nothing has read
/// the value, so only the name tells.
fn denied_with_pin() -> @runtime.RuntimeError {
  @runtime.RuntimeError::admission_denied(
    interaction="told",
    condition="told",
    reason="told",
    params=Some(
      Map([("pin", Json::string("1234")), ("step", Json::string("2"))]),
    ),
  )
}

///|
fn denied_params(err : @runtime.RuntimeError) -> Map[String, Json]? {
  match err {
    @runtime.RuntimeError::AdmissionDenied(params~, ..) => params
    _ => None
  }
}

///|
async fn assert_scope_closed(bt : @runtime.BusinessTransactionScope) -> Unit {
  let refused = async fn(op : async () -> Unit) -> Bool {
    try {
      op()
      false
    } catch {
      @runtime.RuntimeError::BusinessTransactionBoundary(
        code=@runtime.BusinessTransactionBoundaryCode::Aborted,
        ..
      ) => true
      err => raise err
    }
  }
  assert_false(bt.is_active())
  assert_true(
    refused(async fn() {
      let _ = bt.dispatch("AddScopeNote", scope_note_ctx("late"))
    }),
  )
  assert_true(refused(async fn() { bt.with_savepoint(_sp => ()) }))
  assert_true(refused(async fn() { let _ = bt.find_records("ScopeNote") }))
}

///|
async fn run_scope_lifecycle_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let sink = @runtime.InMemoryTelemetrySink::new()
  let ctrl = @runtime.Controller::new(
    scope_lifecycle_schema(),
    driver,
    @kernel.Cap::mint(),
    telemetry_sink=Some(sink),
  )
  let spy : RollbackSpy = { rollbacks: 0, }
  ctrl.register_hook(spy)
  ctrl.register_action("AddScopeNote", async fn(wctx, ictx) {
    let _ = wctx.create_fact("ScopeNote", ictx.payload.to_map())
    if ictx.payload.get("text") == Some(@driver.SqlValue::Text("unwanted")) {
      wctx.reject(code="unwanted", message="written, then refused")
    }
  })
  ctrl.register_condition("never", _cctx => false)
  ctrl.setup()

  // 1. A rolled-back savepoint: no telemetry of its dispatch, and the hooks are told
  let kept : Ref[@runtime.BusinessTransactionScope?] = Ref(None)
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="scope_commits",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      kept.val = Some(bt)
      let _ = bt.dispatch("AddScopeNote", scope_note_ctx("before"))
      assert_eq(spy.rollbacks, 0)
      let left_savepoint : @runtime.RuntimeError? = try {
        let _ : Unit = bt.with_savepoint(async fn(sp) {
          let _ = sp.dispatch("AddScopeNote", scope_note_ctx("taken back"))
          raise denied_with_pin()
        })
        None
      } catch {
        err => Some(err)
      }
      assert_eq(
        denied_params(left_savepoint.unwrap()),
        Some(Map([("step", Json::string("2"))])),
      )
      assert_eq(spy.rollbacks, 1)

      // So does a dispatch that fails, and a read-only Get that is refused
      assert_true(
        bt.dispatch("AddScopeNote", scope_note_ctx("unwanted")).error is Some(_),
      )
      assert_true(spy.rollbacks > 1)
      let told = spy.rollbacks
      assert_true(
        bt.dispatch("ListScopeNotes", @runtime.InteractionContext::new()).error
        is Some(_),
      )
      assert_eq(spy.rollbacks, told + 1)
      let _ = bt.dispatch("AddScopeNote", scope_note_ctx("after"))
      assert_eq(sink.events().length(), 0)
    },
  )
  assert_eq(sink.events().length(), 2)
  assert_true(sink.events()[0].payload_json.contains("before"))
  assert_true(sink.events()[1].payload_json.contains("after"))
  assert_eq(ctrl.count("ScopeNote"), 2L)
  assert_scope_closed(kept.val.unwrap())
  assert_false(kept.val.unwrap().is_aborted())

  // 2. A transaction that fails: its scope is closed too
  let left_transaction : @runtime.RuntimeError? = try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="scope_fails"),
      bt => {
        kept.val = Some(bt)
        raise denied_with_pin()
      },
    )
    None
  } catch {
    err => Some(err)
  }
  assert_eq(
    denied_params(left_transaction.unwrap()),
    Some(Map([("step", Json::string("2"))])),
  )
  assert_scope_closed(kept.val.unwrap())
  assert_true(kept.val.unwrap().is_aborted())
  assert_eq(ctrl.count("ScopeNote"), 2L)
}

///|
async test "business transaction scope: what a rollback takes back and what a closed scope refuses (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_scope_lifecycle_suite(db)
  db.close()
}

///|
async test "business transaction scope: what a rollback takes back and what a closed scope refuses (PostgreSQL)" {
  @driver.with_isolated_pg_db("bt_scope_lifecycle", async fn(pg) {
    run_scope_lifecycle_suite(pg)
  })
}
