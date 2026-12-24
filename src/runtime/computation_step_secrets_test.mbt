///|
/// A computation that writes a secret value and fails in the same step of the propagation, or
/// whose step fails after it: the value is redacted from the error of the dispatch and from
/// the later errors of its business transaction, as one written in an earlier step is. The
/// value comes from the computation itself, so nothing but the event of its write holds it.

///|
/// What fails after the computation has written the value for its first row.
#derive(Eq)
priv enum StepFails {
  /// The computation, for its next row
  NextRow
  /// The computation, after a write through its context
  AfterOwnWrite
  /// The hook told that the computation has ended, for one row
  OutputHook
  /// The same hook, when the computation took all its events at once
  OutputHookOfBatch
  /// The computation, for the row the next event names
  NextEvent
}

///|
fn StepFails::text(self : StepFails) -> String {
  match self {
    NextRow => "the computation, for its next row"
    AfterOwnWrite => "the computation, after its own write"
    OutputHook => "the output hook"
    OutputHookOfBatch => "the output hook of a batch"
    NextEvent => "the computation, for the next event"
  }
}

///|
priv struct Sealing {
  columns : Array[String]
  mut fails : StepFails
  mut wrote : String
}

///|
fn Sealing::leak(self : Sealing) -> @runtime.RuntimeError {
  @runtime.RuntimeError::ActionFailed(
    interaction="sealing",
    message="leaked " + self.wrote,
  )
}

///|
async fn Sealing::write_through(
  self : Sealing,
  ctx : @runtime.ComputationContext,
  row_id : String,
) -> Unit raise @runtime.RuntimeError {
  ctx.update_owned_property(
    "SealBox",
    row_id,
    "sealed",
    @driver.SqlValue::Text("sealed-5511aa"),
    [],
  )
  self.wrote = "sealed-5511aa"
}

///|
impl @runtime.ComputationHandle for Sealing with fn id(_self) {
  "sealing"
}

///|
impl @runtime.ComputationHandle for Sealing with fn target(self) {
  if self.columns.length() == 1 {
    @runtime.ComputationTarget::Property(
      entity="SealBox",
      property=self.columns[0],
    )
  } else {
    @runtime.ComputationTarget::Properties(
      record="SealBox",
      properties=ReadOnlyArray::from_array(self.columns),
    )
  }
}

///|
impl @runtime.ComputationHandle for Sealing with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for Sealing with fn data_dep_sources(_self) {
  ["SealPing"]
}

///|
impl @runtime.ComputationHandle for Sealing with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for Sealing with fn plan_incremental(_self, _ev) {
  @runtime.IncrementalPlan::FullRecompute("sealing")
}

///|
impl @runtime.ComputationHandle for Sealing with fn resolve_target_ids(
  self,
  _ctx,
  ev,
) {
  if self.fails == NextEvent {
    [ev.record_id]
  } else {
    ["b1", "b2"]
  }
}

///|
impl @runtime.ComputationHandle for Sealing with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let row_id = host_id.unwrap()
  match self.fails {
    NextRow | NextEvent => {
      if self.wrote != "" {
        raise self.leak()
      }
      self.wrote = "sealed-5511aa"
      @runtime.ComputationOutput::RecordPatch(
        Map([("sealed", @driver.SqlValue::Text(self.wrote))]),
      )
    }
    AfterOwnWrite => {
      self.write_through(ctx, row_id)
      raise self.leak()
    }
    OutputHook | OutputHookOfBatch => {
      self.write_through(ctx, row_id)
      @runtime.ComputationOutput::Mutations
    }
  }
}

///|
impl @runtime.ComputationHandle for Sealing with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last_val,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for Sealing with fn compute_batch_incremental(
  self,
  ctx,
  _events,
  _skip,
) {
  if self.fails != OutputHookOfBatch {
    return false
  }
  self.write_through(ctx, "b1")
  true
}

///|
impl @runtime.ComputationHandle for Sealing with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.AsyncTaskLifecycleHook for Sealing with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for Sealing with fn should_skip_setup_init(
  _self,
  _comp_id,
  _target,
) {
  true
}

///|
impl @runtime.AsyncTaskLifecycleHook for Sealing with fn on_sync_output_produced(
  self,
  _tx,
  _comp_id,
  _target,
  _host_id,
) {
  if self.fails is (OutputHook | OutputHookOfBatch) {
    raise self.leak()
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for Sealing with fn on_async_scheduled(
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
impl @runtime.AsyncTaskLifecycleHook for Sealing with fn on_mutations_propagated(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
fn sealing_schema() -> @core.Schema raise @core.SchemaError {
  let write = fn(name : String) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      visibility=@core.InteractionVisibility::Public,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "sealing_mod",
      entities=[
        @core.Entity::new("SealBox", properties=[
          @core.Property::string(
            "sealed",
            nullable=true,
            sensitivity=@core.FieldSensitivity::Secret,
          ),
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::new("SealPing", properties=[
          @core.Property::string("note", nullable=true),
        ]),
      ],
      interactions=[write("SealPing"), write("SealBox")],
    ),
  ])
}

///|
/// Every way the step can fail, for a row that is there and for one the dispatch creates, with
/// a computation on one column and one on two. Gives back the cells that leak.
async fn leaking_steps(
  open : async () -> &@driver.DatabaseDriver,
) -> Array[String] {
  let leaks : Array[String] = []
  let mut cells = 0
  for columns in [["sealed"], ["sealed", "note"]] {
    let ctrl = @runtime.Controller::new(
      sealing_schema(),
      open(),
      @kernel.Cap::mint(),
    )
    let sealing : Sealing = { columns, fails: NextRow, wrote: "", }
    // Each interaction creates two rows of the entity of its name
    for name in ["SealPing", "SealBox"] {
      ctrl.register_action(name, async fn(wctx, _ictx) {
        for n in ["1", "2"] {
          let id = if name == "SealPing" { "b" + n } else { "new" + n }
          let _ = wctx.create_fact(
            name,
            Map([("id", @driver.SqlValue::Text(id))]),
          )
        }
      })
    }
    ctrl.setup()
    let seed = ctrl.test_writer(@test_support.TestCap::mint())
    for id in ["b1", "b2"] {
      let _ = seed.create_fact(
        "SealBox",
        Map([("id", @driver.SqlValue::Text(id))]),
      )
    }
    ctrl.register_computation(@kernel.Cap::mint(), sealing)
    ctrl.register_async_hook(sealing)
    for name in ["SealPing", "SealBox"] {
      for
        fails in [
          NextRow,
          AfterOwnWrite,
          OutputHook,
          OutputHookOfBatch,
          NextEvent,
        ] {
        if name == "SealBox" && fails is (OutputHookOfBatch | NextEvent) {
          // New rows are taken one by one, whatever the events
          continue
        }
        let check = fn(place : String, message : String) {
          cells = cells + 1
          if message != "leaked [REDACTED]" {
            leaks.push(
              "\{columns.length()} columns | \{name} | \{fails.text()} | \{place} | \{message}",
            )
          }
        }
        let start = fn() {
          sealing.fails = fails
          sealing.wrote = ""
        }
        start()
        let alone = try {
          let _ = ctrl.dispatch(name, @runtime.InteractionContext::new())
          "no error"
        } catch {
          @runtime.RuntimeError::ActionFailed(message~, ..) => message
          err => raise err
        }
        assert_eq(sealing.wrote, "sealed-5511aa")
        check("the dispatch alone", alone)
        start()
        try {
          let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(
              name="sealing",
              on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
            ),
            async fn(bt) {
              let res = bt.dispatch(name, @runtime.InteractionContext::new())
              assert_true(res.error is Some(_))
              raise sealing.leak()
            },
          )
          fail("the transaction was expected to fail")
        } catch {
          @runtime.RuntimeError::ActionFailed(message~, ..) =>
            check("the transaction body", message)
          err => raise err
        }
      }
    }
  }
  // Two computations, 5 failures for rows that are there and 3 for new ones, 2 errors each
  assert_eq(cells, 32)
  leaks
}

///|
async test "known secret values: what a computation wrote in the step that failed (SQLite)" {
  let opened : Array[&@driver.DatabaseDriver] = []
  let leaks = leaking_steps(() => {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    opened.push(db)
    db
  })
  assert_eq(leaks, [])
  for db in opened {
    db.close()
  }
}

///|
async test "known secret values: what a computation wrote in the step that failed (PostgreSQL)" {
  @driver.with_isolated_pg_db("computation_step_secrets_a", async fn(pg_a) {
    @driver.with_isolated_pg_db("computation_step_secrets_b", async fn(pg_b) {
      let free : Array[&@driver.DatabaseDriver] = [pg_a, pg_b]
      assert_eq(leaking_steps(() => free.remove(0)), [])
    })
  })
}

///|
/// A computation whose resolution of its hosts creates the host of a group and then fails.
/// The built-in aggregates create theirs as the last step of the resolution, so the failure
/// is staged by a handle that has the capability of the kernel. The key of the host is
/// secret and does not come from the row of the event: only the event of the host holds it.
priv struct HostMaking {
  mut created : Bool
}

///|
impl @runtime.ComputationHandle for HostMaking with fn id(_self) {
  "host_making"
}

///|
impl @runtime.ComputationHandle for HostMaking with fn target(_self) {
  @runtime.ComputationTarget::Property(entity="MadeGroup", property="size")
}

///|
impl @runtime.ComputationHandle for HostMaking with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for HostMaking with fn data_dep_sources(_self) {
  ["MadeItem"]
}

///|
impl @runtime.ComputationHandle for HostMaking with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for HostMaking with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::FullRecompute("host_making")
}

///|
impl @runtime.ComputationHandle for HostMaking with fn resolve_target_ids(
  self,
  ctx,
  _ev,
) {
  let (_, created) = ctx.ensure_group_host_by_key(
    @kernel.Cap::mint(),
    "MadeGroup",
    ["code"],
    Map([("code", @driver.SqlValue::Text("group-c41d08"))]),
  )
  self.created = created
  raise @runtime.RuntimeError::ActionFailed(
    interaction="host_making",
    message="leaked group-c41d08",
  )
}

///|
impl @runtime.ComputationHandle for HostMaking with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for HostMaking with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for HostMaking with fn compute_batch_incremental(
  _self,
  _ctx,
  _events,
  _skip,
) {
  false
}

///|
impl @runtime.ComputationHandle for HostMaking with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn host_making_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "host_making_mod",
      entities=[
        @core.Entity::new("MadeItem", properties=[
          @core.Property::string("code"),
        ]),
        @core.Entity::new(
          "MadeGroup",
          properties=[
            @core.Property::string(
              "code",
              sensitivity=@core.FieldSensitivity::Secret,
            ),
            @core.Property::int("size", nullable=true),
          ],
          identity=Some(@core.EntityIdentity::new("uk_made_group", ["code"])),
        ),
      ],
      // The declaration that lets the handle create the host
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("host_making"),
          target=@core.BindingTarget::Property(
            record="MadeGroup",
            property="size",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="MadeItem"),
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
      ],
      interactions=[
        @core.Interaction::new(
          name="AddItem",
          action=@core.Action::new("AddItem", kind=@core.ActionKind::Create),
          visibility=@core.InteractionVisibility::Public,
        ),
      ],
    ),
  ])
}

///|
async fn run_host_making(driver : &@driver.DatabaseDriver) -> Unit {
  let ctrl = @runtime.Controller::new(
    host_making_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  ctrl.register_action("AddItem", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "MadeItem",
      Map([("code", @driver.SqlValue::Text("plain"))]),
    )
  })
  let making : HostMaking = { created: false, }
  ctrl.register_computation(@kernel.Cap::mint(), making)
  ctrl.setup()
  let ictx = @runtime.InteractionContext::new()
  let messages : Array[String] = []
  let told = fn(err : @runtime.RuntimeError) raise {
    match err {
      @runtime.RuntimeError::ActionFailed(message~, ..) =>
        messages.push(message)
      err => raise err
    }
  }
  try {
    let _ = ctrl.dispatch("AddItem", ictx)
    fail("the dispatch was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(..) as err => told(err)
    err => raise err
  }
  // Without a host created there would be no event, and nothing to redact
  assert_true(making.created)
  making.created = false
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="host_making",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      ),
      async fn(bt) {
        assert_true(bt.dispatch("AddItem", ictx).error is Some(_))
        raise @runtime.RuntimeError::ActionFailed(
          interaction="host_making",
          message="leaked group-c41d08",
        )
      },
    )
    fail("the transaction was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(..) as err => told(err)
    err => raise err
  }
  assert_true(making.created)
  assert_eq(messages, ["leaked [REDACTED]", "leaked [REDACTED]"])
}

///|
async test "known secret values: the host created for a group in the step that failed (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_host_making(db)
  db.close()
}

///|
async test "known secret values: the host created for a group in the step that failed (PostgreSQL)" {
  @driver.with_isolated_pg_db("host_making", async fn(pg) {
    run_host_making(pg)
  })
}
