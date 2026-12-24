///|
/// A dispatch that fails, at whatever stage, has the secret values of its mutation events
/// redacted from its own error and from the later errors of its business transaction. The
/// values here are in the events only: no payload carries them, no read returns them, and no
/// write is given them. Two dimensions: how a value comes to be in the events, and the stage
/// at which the dispatch fails.

///|
/// How a secret value comes to be in the events of a dispatch.
#derive(Eq)
priv enum InEvents {
  UpdatedRow
  DeletedRow
  ReplacedValue
  ReturnedByHook
  ErasedRow
}

///|
fn InEvents::text(self : InEvents) -> String {
  match self {
    UpdatedRow => "the row an update returned"
    DeletedRow => "the row a delete returned"
    ReplacedValue => "the value an update replaced"
    ReturnedByHook => "an event a phase 1 hook returned"
    ErasedRow => "the row the erasure at the tail deleted"
  }
}

///|
/// The stages of a dispatch, in the order they run.
#derive(Eq, Compare)
priv enum FailsAt {
  Handler
  Propagation
  Phase1
  /// The hook that runs after another one has returned its event
  Phase1Second
  Phase1Propagation
  NoSubject
  ErasurePropagation
  ErasurePhase1
  ErasureHook
  AfterDispatch
  AuditCallback
  BeforeCommit
  /// The dispatch ends well
  Nowhere
}

///|
fn FailsAt::text(self : FailsAt) -> String {
  match self {
    Handler => "handler"
    Propagation => "propagation"
    Phase1 => "phase 1 hook"
    Phase1Second => "phase 1 hook after another"
    Phase1Propagation => "propagation of what a phase 1 hook returned"
    NoSubject => "no subject to erase"
    ErasurePropagation => "propagation of the erasure"
    ErasurePhase1 => "phase 1 hook of the erasure"
    ErasureHook => "erasure hook"
    AfterDispatch => "after_dispatch"
    AuditCallback => "audit callback"
    BeforeCommit => "before_commit"
    Nowhere => "nowhere"
  }
}

///|
let every_stage : Array[FailsAt] = [
  Handler,
  Propagation,
  Phase1,
  Phase1Second,
  Phase1Propagation,
  NoSubject,
  ErasurePropagation,
  ErasurePhase1,
  ErasureHook,
  AfterDispatch,
  AuditCallback,
  BeforeCommit,
  Nowhere,
]

///|
/// The first stage at which the application has seen the value.
fn InEvents::seen_from(self : InEvents) -> FailsAt {
  match self {
    UpdatedRow | DeletedRow => Handler
    ReplacedValue => Propagation
    ReturnedByHook => Phase1Second
    ErasedRow => ErasurePropagation
  }
}

///|
priv struct Staged {
  mut origin : InEvents
  mut fails_at : FailsAt
  /// The secret value the application has seen.
  mut seen : String
  mut failed : Bool
}

///|
/// Fails with the value seen if this is the stage at which the dispatch is to fail.
fn Staged::pass(
  self : Staged,
  stage : FailsAt,
) -> Unit raise @runtime.RuntimeError {
  if self.fails_at == stage {
    self.failed = true
    raise @runtime.RuntimeError::ActionFailed(
      interaction="staged",
      message="leaked " + self.seen,
    )
  }
}

///|
/// Takes the value from the events as a hook is given them.
fn Staged::look(
  self : Staged,
  events : Array[@storage.RecordMutationEvent],
) -> Unit {
  let wanted = if self.origin == ErasedRow {
    "StagedPerson"
  } else {
    "StagedBox"
  }
  for ev in events {
    if ev.record_name == wanted {
      for side in [ev.record, ev.old_record] {
        if side is Some(rec) &&
          rec.get("token") is Some(@driver.SqlValue::Text(token)) {
          self.seen = token
        }
      }
    }
  }
}

///|
/// Which of the runs of a stage this is: that of the dispatch, that of what the phase 1 hook
/// returned, or that of the erasure.
fn[T] of_run(
  events : Array[@storage.RecordMutationEvent],
  dispatch~ : T,
  returned~ : T,
  erasure~ : T,
) -> T {
  if events.iter().any(fn(ev) { ev.record_name == "StagedPerson" }) {
    erasure
  } else if events.iter().any(fn(ev) { ev.record_id == "made-up" }) {
    returned
  } else {
    dispatch
  }
}

///|
/// Two of these are registered: the first returns the event, both can fail.
priv struct StagedHook {
  staged : Staged
  first : Bool
}

///|
impl @runtime.RuntimeHook for StagedHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for StagedHook with fn after_propagation_before_finalize(
  self,
  _ctx,
  events,
) {
  let staged = self.staged
  staged.look(events)
  let erasing = of_run(events, dispatch=false, returned=false, erasure=true)
  if !self.first {
    staged.pass(if erasing { ErasurePhase1 } else { Phase1Second })
    return []
  }
  if erasing {
    return []
  }
  staged.pass(Phase1)
  if staged.origin != ReturnedByHook {
    return []
  }
  staged.seen = "hook-61b0e4"
  let fields = Map([
    ("id", @driver.SqlValue::Text("made-up")),
    ("token", @driver.SqlValue::Text(staged.seen)),
  ])
  [
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="StagedBox",
      record_id="made-up",
      record=Some(@storage.Record::new(fields~)),
      changed_keys=["token"],
    ),
  ]
}

///|
impl @runtime.RuntimeHook for StagedHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  if self.first {
    self.staged.pass(BeforeCommit)
  }
}

///|
impl @runtime.RuntimeHook for StagedHook with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for StagedHook with fn on_async_scheduled(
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
impl @runtime.AsyncTaskLifecycleHook for StagedHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for StagedHook with fn should_skip_setup_init(
  _self,
  _comp_id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for StagedHook with fn on_sync_output_produced(
  _self,
  _tx,
  _comp_id,
  _target,
  _host_id,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for StagedHook with fn on_async_scheduled(
  _self,
  _tx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for StagedHook with fn on_mutations_propagated(
  self,
  _tx,
  events,
) {
  self.staged.look(events)
  self.staged.pass(
    of_run(
      events,
      dispatch=Propagation,
      returned=Phase1Propagation,
      erasure=ErasurePropagation,
    ),
  )
}

///|
impl @runtime.PiiErasureHook for StagedHook with fn on_erase_subject(
  self,
  _tx,
  _kind,
  _id,
  _mode,
) {
  self.staged.pass(ErasureHook)
  0
}

///|
fn staged_schema() -> @core.Schema raise @core.SchemaError {
  let staged_box = @core.Entity::new("StagedBox", properties=[
    @core.Property::string("label", nullable=true),
    @core.Property::string(
      "token",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let person = @core.Entity::new("StagedPerson", properties=[
    @core.Property::string(
      "token",
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Person",
        subject_key_path="id",
      ),
    ),
  ])
  let act = fn(
    name : String,
    auto_erase_subject : @core.AutoEraseSubjectSpec?,
  ) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Update),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=false,
        retention_ttl_ms=None,
      ),
      auto_erase_subject~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "staged_mod",
      entities=[staged_box, person],
      interactions=[
        act("Staged", None),
        act(
          "StagedWithoutSubject",
          Some(
            @core.AutoEraseSubjectSpec::new(
              subject_kind="Person",
              subject_id_path="user_id",
              mode=@core.AutoEraseMode::Erase,
            ),
          ),
        ),
      ],
      event_sources=[@core.EventSource::new("StagedSource", "StagedBox")],
    ),
  ])
}

///|
async fn open_staged(
  driver : &@driver.DatabaseDriver,
) -> (@runtime.Controller, Staged) {
  let ctrl = @runtime.Controller::new(
    staged_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  let staged : Staged = {
    origin: UpdatedRow,
    fails_at: Nowhere,
    seen: "",
    failed: false,
  }
  for first in [true, false] {
    ctrl.register_hook(StagedHook::{ staged, first, })
  }
  ctrl.register_async_hook(StagedHook::{ staged, first: true, })
  ctrl.register_pii_erasure_hook(StagedHook::{ staged, first: true, })
  let b1 = @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b1"))
  for name in ["Staged", "StagedWithoutSubject"] {
    ctrl.register_action(name, async fn(wctx, _ictx) {
      match staged.origin {
        UpdatedRow =>
          staged.seen = secret_text(
            wctx.update_fact(
              "StagedBox",
              b1,
              Map([("label", @driver.SqlValue::Text("touched"))]),
            )[0],
            "token",
          )
        DeletedRow =>
          staged.seen = secret_text(
            wctx.delete_fact("StagedBox", b1)[0],
            "token",
          )
        ReplacedValue => {
          let _ = wctx.update_fact(
            "StagedBox",
            b1,
            Map([("token", @driver.SqlValue::Null)]),
          )
        }
        ReturnedByHook | ErasedRow => ()
      }
      staged.pass(Handler)
      wctx.schedule_erase_subject(
        "Person",
        "p1",
        @runtime.PiiErasureMode::Erase,
      )
    })
  }
  for name in ["Staged", "StagedSource"] {
    ctrl.register_after_dispatch(name, _actx => {
      staged.pass(AfterDispatch)
      Map([])
    })
  }
  ctrl.register_transactional_audit_callback(
    _actx => staged.pass(AuditCallback),
    name="staged_audit",
  )
  ctrl.setup()
  let seed = ctrl.test_writer(@test_support.TestCap::mint())
  for
    row in [
      ("StagedBox", "b1", "box-90d2c7"),
      ("StagedPerson", "p1", "person-3fa85e"),
    ] {
    let (entity, id, token) = row
    let _ = seed.create_fact(
      entity,
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("token", @driver.SqlValue::Text(token)),
      ]),
    )
  }
  (ctrl, staged)
}

///|
/// The message of the error a dispatch failed with.
fn staged_message(staged : Staged, err : @runtime.RuntimeError) -> String raise {
  match err {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    // The only stage that does not fail by the application's own hand
    @runtime.RuntimeError::InvalidPayload(..) if staged.fails_at == NoSubject => {
      staged.failed = true
      "leaked [REDACTED]"
    }
    err => raise err
  }
}

///|
/// Every way into the events against every stage from which the application has seen the value:
/// the error of the dispatch alone, that of the dispatch in a business transaction, and that
/// of the transaction body, which holds the value. Gives back the cells that leak.
async fn leaking_stages(
  ctrl : @runtime.Controller,
  staged : Staged,
) -> Array[String] {
  let leaks : Array[String] = []
  let mut cells = 0
  for
    origin in [
      InEvents::UpdatedRow,
      DeletedRow,
      ReplacedValue,
      ReturnedByHook,
      ErasedRow,
    ] {
    for stage in every_stage {
      if stage < origin.seen_from() ||
        (stage == Phase1Propagation && origin != ReturnedByHook) {
        continue
      }
      let check = fn(place : String, message : String) {
        cells = cells + 1
        if message != "leaked [REDACTED]" {
          leaks.push(
            origin.text() +
            " | " +
            stage.text() +
            " | " +
            place +
            " | " +
            message,
          )
        }
      }
      let start = fn() {
        staged.origin = origin
        staged.fails_at = stage
        staged.seen = ""
        staged.failed = false
      }
      let name = if stage == NoSubject {
        "StagedWithoutSubject"
      } else {
        "Staged"
      }
      let ictx = @runtime.InteractionContext::new()
      if stage != Nowhere {
        start()
        let alone = try {
          let _ = ctrl.dispatch(name, ictx)
          "no error"
        } catch {
          @runtime.RuntimeError::ActionFailed(..) as err =>
            staged_message(staged, err)
          @runtime.RuntimeError::InvalidPayload(..) as err =>
            staged_message(staged, err)
          err => raise err
        }
        check("the dispatch alone", alone)
        assert_true(staged.failed)
        assert_true(staged.seen.length() > 0)
      }
      if stage == AuditCallback {
        // In a business transaction the callbacks run after the body
        continue
      }
      start()
      let own : Ref[String] = Ref("")
      try {
        let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(
            name="staged",
            on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
          ),
          async fn(bt) {
            match bt.dispatch(name, ictx).error {
              Some(err) => own.val = staged_message(staged, err)
              None => ()
            }
            raise_told(Some(staged.seen))
          },
        )
        fail("the transaction was expected to fail")
      } catch {
        @runtime.RuntimeError::ActionFailed(message~, ..) =>
          check("the transaction body", message)
        err => raise err
      }
      assert_true(staged.seen.length() > 0)
      assert_eq(staged.failed, stage != Nowhere)
      if stage != Nowhere {
        check("the dispatch in a transaction", own.val)
      }
    }
  }
  // An event source has no handler and no erasure: what its events hold comes from the hooks
  for stage in [Phase1Second, Phase1Propagation, AfterDispatch, BeforeCommit] {
    staged.origin = ReturnedByHook
    staged.fails_at = stage
    staged.seen = ""
    staged.failed = false
    cells = cells + 1
    try {
      let _ = ctrl.dispatch_event_source(
        "StagedSource",
        @runtime.InteractionContext::new(),
      )
      fail("the event source was expected to fail")
    } catch {
      @runtime.RuntimeError::ActionFailed(message~, ..) =>
        if message != "leaked [REDACTED]" {
          leaks.push("event source | " + stage.text() + " | " + message)
        }
      err => raise err
    }
    assert_true(staged.failed)
  }
  // 32 for each of the two rows a write returned, 29, 26 and 17 for the others, 4 event sources
  assert_eq(cells, 140)
  leaks
}

///|
async fn run_staged_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let (ctrl, staged) = open_staged(driver)
  assert_eq(leaking_stages(ctrl, staged), [])
}

///|
async test "known secret values: a failed dispatch redacts what only its events hold (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_staged_suite(db)
  db.close()
}

///|
async test "known secret values: a failed dispatch redacts what only its events hold (PostgreSQL)" {
  @driver.with_isolated_pg_db("dispatch_event_secrets", async fn(pg) {
    run_staged_suite(pg)
  })
}
