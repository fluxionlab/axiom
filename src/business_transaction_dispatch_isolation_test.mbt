// Isolation of interactions dispatched inside a business transaction
// (`BusinessTransactionScope::dispatch` and `dispatch_internal`). The transaction is open
// before the dispatch, so the dispatch can not have an isolation of its own: it runs at that
// of the transaction when this is at least the one `Controller::dispatch` runs the
// interaction at, and is refused otherwise, with nothing run and nothing written.
//
// Cells: interaction (how its isolation comes about) x isolation of the transaction x place
// (body, savepoint) x what the transaction does with a failed dispatch.

///|
/// How `Controller::dispatch` comes to the isolation of each interaction:
/// - `RecordLedger`: the static plan; its `data` is observed by a serializable binding.
/// - `RecordNoteAndLedger`: the plan is `ReadCommitted`, raised because it has a handler.
/// - `CloseLedger`: as `RecordLedger`, with visibility `Internal`.
/// - `PlainNote`: `ReadCommitted`, no handler.
/// - `ListNotes`: a `Get` nothing listens to, a read-only query outside any transaction.
/// - `ListAudited`: a `Get` that is recorded, `ReadCommitted`.
/// - `ListHeard`: a `Get` whose event a serializable binding makes a row of. The binding takes the
///   events of this interaction only. One that takes all event rows, as a `Count` of them with a
///   condition does, would have every interaction here need `Serializable`.
let btdi_required : Array[(String, @driver.IsolationLevel)] = [
  ("RecordLedger", Serializable),
  ("RecordNoteAndLedger", Serializable),
  ("CloseLedger", Serializable),
  ("PlainNote", ReadCommitted),
  ("ListNotes", ReadCommitted),
  ("ListAudited", ReadCommitted),
  ("ListHeard", Serializable),
]

///|
fn btdi_schema() -> @core.Schema raise @core.SchemaError {
  let write = fn(
    name : String,
    record : String,
    visibility : @core.InteractionVisibility,
  ) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      data=Some(@core.Data::new(record)),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "key",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      idempotency=Some(@core.IdempotencySpec::new("payload.key")),
      visibility~,
    )
  }
  let list = fn(name : String, persistence : @core.EventPersistence) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("BtdiNote")),
      visibility=@core.InteractionVisibility::Public,
      persistence~,
    )
  }
  let count_of = fn(record : String, key : String) {
    @core.ComputationBinding::new(
      id=Some(key),
      target=@core.BindingTarget::Global(key),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name=record),
      ),
      requires_serializable=true,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "btdi_mod",
      entities=[
        @core.Entity::new("BtdiLedger", properties=[
          @core.Property::int("amount"),
        ]),
        @core.Entity::new("BtdiNote", properties=[
          @core.Property::string("body"),
        ]),
        @core.Entity::new("BtdiHeard", properties=[@core.Property::int("times")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("btdi_ledgers", @core.ScalarType::Int),
      ],
      interactions=[
        write("RecordLedger", "BtdiLedger", Public),
        write("RecordNoteAndLedger", "BtdiNote", Public),
        write("CloseLedger", "BtdiLedger", Internal),
        write("PlainNote", "BtdiNote", Public),
        list("ListNotes", Auto),
        list(
          "ListAudited",
          TransactionalAudit(capture_result_ids=true, retention_ttl_ms=None),
        ),
        list("ListHeard", Auto),
      ],
      computation_bindings=[
        count_of("BtdiLedger", "btdi_ledgers"),
        @core.ComputationBinding::new(
          id=Some("btdi_heard"),
          target=Entity("BtdiHeard"),
          spec=Transform(
            @core.TransformSpec::new(
              track=EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("heard", ["ListHeard"]),
              ]),
              callback_name="btdi_heard",
            ),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
}

///|
priv struct BtdiHarness {
  driver : &@driver.DatabaseDriver
  ctrl : @runtime.Controller
  handler_runs : Ref[Int32]
  mut next_key : Int32
}

///|
async fn btdi_harness(driver : &@driver.DatabaseDriver) -> BtdiHarness {
  let schema = btdi_schema()
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_event("btdi_heard", (_ctx, _event) => {
    [@computations.TransformRowOutput::entity(Map([("times", Int(1L))]))]
  })
  let ctrl = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  let handler_runs : Ref[Int32] = Ref(0)
  for name in ["RecordLedger", "RecordNoteAndLedger", "CloseLedger"] {
    ctrl.register_action(name, async fn(wctx, _ictx) {
      handler_runs.val = handler_runs.val + 1
      let _ = wctx.create_fact(
        "BtdiLedger",
        Map([("amount", @driver.SqlValue::Int(1L))]),
      )
    })
  }
  ctrl.setup()
  { driver, ctrl, handler_runs, next_key: 0, }
}

///|
/// A context with an idempotency key not used before.
fn BtdiHarness::context(self : BtdiHarness) -> @runtime.InteractionContext {
  self.next_key = self.next_key + 1
  @runtime.InteractionContext::new(
    payload=Map([("key", @driver.SqlValue::Text("k\{self.next_key}"))]),
  )
}

///|
/// How often a handler ran, and how many rows there are of all that a dispatch can write.
async fn BtdiHarness::written(self : BtdiHarness) -> Array[Int32] {
  let counts = [self.handler_runs.val]
  for table in ["BtdiLedger", "_InteractionEvent_", "_DispatchIdempotency_"] {
    counts.push(
      self.driver.query("SELECT * FROM \"" + table + "\"", []).length(),
    )
  }
  counts
}

///|
/// Whether the error is the one of a dispatch refused for the isolation of its transaction.
/// Read from its text, so that this file also compiles where there is no such error.
fn btdi_is_refusal(err : @runtime.RuntimeError, interaction : String) -> Bool {
  let text = @debug.to_string(err)
  text.has_prefix("InsufficientIsolation(") &&
  text.contains("interaction=\"" + interaction + "\"") &&
  text.contains("required=Serializable") &&
  text.contains("actual=ReadCommitted") &&
  text.contains("business_transaction_name=\"btdi\"")
}

///|
async fn btdi_dispatch(
  h : BtdiHarness,
  bt : @runtime.BusinessTransactionScope,
  name : String,
) -> @runtime.DispatchResult raise @runtime.RuntimeError {
  if name == "CloseLedger" {
    bt.dispatch_internal(name, h.context())
  } else {
    bt.dispatch(name, h.context())
  }
}

///|
/// Dispatches `name` in a business transaction. Gives back what is wrong, if anything.
async fn btdi_cell(
  h : BtdiHarness,
  name : String,
  required : @driver.IsolationLevel,
  isolation : @driver.IsolationLevel,
  in_savepoint : Bool,
  on_dispatch_error : @runtime.BusinessTransactionOnDispatchError,
) -> String? {
  let refused = required == Serializable && isolation == ReadCommitted
  let before = h.written()
  let result : Ref[@runtime.DispatchResult?] = Ref(None)
  let raised : Ref[@runtime.RuntimeError?] = Ref(None)
  let aborts = on_dispatch_error == Abort
  try {
    let _ = h.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="btdi",
        isolation~,
        on_dispatch_error~,
      ),
      async fn(bt) {
        if in_savepoint {
          bt.with_savepoint(async fn(sp) {
            result.val = Some(btdi_dispatch(h, sp, name))
          })
        } else {
          result.val = Some(btdi_dispatch(h, bt, name))
        }
        if refused && !aborts {
          // The transaction goes on, and what it does next is committed
          let next = bt.dispatch("PlainNote", h.context())
          assert_true(next.error is None)
        }
      },
    )
  } catch {
    err => raised.val = Some(err)
  }
  let after = h.written()
  if !refused {
    return match (raised.val, result.val) {
      (None, Some(res)) if res.error is None && res.isolation == isolation =>
        None
      _ => Some("was not run at the isolation of the transaction")
    }
  }
  let error = if aborts {
    raised.val
  } else {
    result.val.bind(fn(res) { res.error })
  }
  // Under `Continue` the note that follows leaves its event and its idempotency entry
  let expected = if aborts {
    before
  } else {
    [before[0], before[1], before[2] + 1, before[3] + 1]
  }
  if !(error is Some(err) && btdi_is_refusal(err, name)) {
    Some("was not refused: " + @debug.to_string(error))
  } else if after != expected {
    Some("was refused and wrote: \{@debug.to_string((before, after))}")
  } else {
    None
  }
}

///|
async fn btdi_run(driver : &@driver.DatabaseDriver) -> Unit {
  let h = btdi_harness(driver)
  let wrong : Array[String] = []
  for entry in btdi_required {
    let (name, required) = entry
    // The table says what `Controller::dispatch` does
    let alone = if name == "CloseLedger" {
      h.ctrl.dispatch_internal(name, h.context())
    } else {
      h.ctrl.dispatch(name, h.context())
    }
    assert_eq(alone.isolation, required)
    assert_eq(alone.read_only, name == "ListNotes")
    for isolation in [@driver.IsolationLevel::ReadCommitted, Serializable] {
      for in_savepoint in [false, true] {
        for
          on_error in [
            @runtime.BusinessTransactionOnDispatchError::Abort,
            Continue,
          ] {
          let cell = btdi_cell(
            h, name, required, isolation, in_savepoint, on_error,
          )
          if cell is Some(what) {
            wrong.push(
              "\{name} in \{@debug.to_string(isolation)}, savepoint=\{in_savepoint}, \{@debug.to_string(on_error)}: \{what}",
            )
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "business transaction dispatch below the required isolation is refused and writes nothing (SQLite)" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  btdi_run(driver)
  driver.close()
}

///|
async test "business transaction dispatch below the required isolation is refused and writes nothing (PostgreSQL)" {
  @driver.with_isolated_pg_db("btdi", async fn(pg) { btdi_run(pg) })
}

///|
/// Under `Abort` the refusal ends the transaction even when the body catches it and ends well:
/// a later dispatch is not run, the transaction does not commit, and what the body wrote
/// before is undone.
async fn btdi_refusal_caught(driver : &@driver.DatabaseDriver) -> Unit {
  let h = btdi_harness(driver)
  let before = h.written()
  let caught : Ref[@runtime.RuntimeError?] = Ref(None)
  let raised : Ref[@runtime.RuntimeError?] = Ref(None)
  let mut before_refusal = false
  let later : Ref[@runtime.RuntimeError?] = Ref(None)
  try {
    let _ = h.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="btdi",
        isolation=ReadCommitted,
        on_dispatch_error=Abort,
      ),
      async fn(bt) {
        let _ = bt.dispatch("PlainNote", h.context())
        before_refusal = true
        try {
          let _ = bt.dispatch("RecordLedger", h.context())
        } catch {
          err => caught.val = Some(err)
        }
        try {
          let _ = bt.dispatch("PlainNote", h.context())
        } catch {
          err => later.val = Some(err)
        }
      },
    )
  } catch {
    err => raised.val = Some(err)
  }
  assert_true(before_refusal)
  assert_true(caught.val is Some(err) && btdi_is_refusal(err, "RecordLedger"))
  for error in [later.val, raised.val] {
    assert_true(
      error
      is Some(
        @runtime.RuntimeError::BusinessTransactionBoundary(code=Aborted, ..),
      ),
    )
  }
  assert_eq(h.written(), before)
}

///|
async test "business transaction dispatch below the required isolation ends the transaction though the body catches it (SQLite)" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  btdi_refusal_caught(driver)
  driver.close()
}

///|
async test "business transaction dispatch below the required isolation ends the transaction though the body catches it (PostgreSQL)" {
  @driver.with_isolated_pg_db("btdi_caught", async fn(pg) {
    btdi_refusal_caught(pg)
  })
}
