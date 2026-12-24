// What a function of the application raises that is no answer of its own, but a failure of a
// database or of the kernel, is told as what it is, wherever the function was called from: it is
// not taken for a refusal, and it is not lost.

///|
/// An error that a function of the application may come upon.
priv struct HftFault {
  raises : () -> Unit raise
  /// What it is told as by whoever raises.
  whole : @runtime.RuntimeError
  /// What it is told as where only a text is left: its name, as its words may repeat a value.
  name : String
}

///|
/// The function at `at` comes upon `fault`.
priv struct HftFailing {
  mut at : String
  fault : HftFault
}

///|
fn HftFailing::here(self : HftFailing, place : String) -> Unit raise {
  if self.at == place {
    (self.fault.raises)()
  }
}

///|
/// For a function that can raise nothing but an error of the kernel.
fn HftFailing::wrapped_here(
  self : HftFailing,
  place : String,
) -> Unit raise @runtime.RuntimeError {
  if self.at == place {
    raise self.fault.whole
  }
}

///|
impl @runtime.RuntimeHook for HftFailing with fn on_setup(_self, _s, _d) {

}

///|
impl @runtime.RuntimeHook for HftFailing with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.wrapped_here("hook")
}

///|
impl @runtime.RuntimeHook for HftFailing with fn after_commit(
  _self,
  _op,
  _events,
) {

}

///|
impl @runtime.RuntimeHook for HftFailing with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {

}

///|
/// `Put` is admitted by a condition handler and `PutBy` by a policy, `Look` only reads, and `Fire`
/// is what the trigger of a due `Job` dispatches. A `Job` that is queued has an external process
/// started, a `Note` goes to the outbox and has a side effect.
async fn hft_app(
  db : &@driver.DatabaseDriver,
  failing : HftFailing,
) -> (@axiom.ManagedRuntime, @axiom.ManagedWorker) raise Error {
  let admitted = (name, kind : @core.ActionKind, by) => {
    @core.Interaction::new(
      name~,
      visibility=Public,
      action=@core.Action::new(name, kind~),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "pin",
            Scalar(String),
            sensitivity=Secret,
            required=false,
          ),
        ]),
      ),
      persistence?=if kind is Get {
        None
      } else {
        Some(TransactionalAudit(capture_result_ids=true, retention_ttl_ms=None))
      },
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(
            by,
            handler_name=Some(by),
            violation_code=Some("NO"),
          ),
        ),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "hft",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::int("due_at", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Made", properties=[@core.Property::string("text")]),
      ],
      interactions=[
        admitted("Put", Custom("Put"), "condition"),
        admitted("PutBy", Custom("PutBy"), "policy"),
        admitted("Look", Get, "condition"),
        admitted("Fire", Custom("Fire"), "condition"),
        @core.Interaction::internal(
          name="Queue",
          action=@core.Action::new("Queue", kind=Custom("Queue")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target=Entity("Made"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="made", data_deps=[
              @core.DataDepSpec::new(
                "notes",
                RecordDep(
                  record_name="Note",
                  attribute_query=["text"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="note",
          record_name="Note",
          mutation_types=[Create],
          handler_name="note",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          target_interaction=Some("Fire"),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="pay",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="pay",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=Literal(@core.JsonLiteral::new(Json::string("paid"))),
            ),
          ],
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="notes", topic="notes", source_record="Note"),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "made",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => {
        failing.wrapped_here("computation")
        Skip
      }),
    ),
  )
  let managed = @axiom.new_managed_controller(
    schema,
    db,
    callbacks=Some(callbacks),
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  let ctrl = managed.controller
  ctrl.register_condition("condition", _ctx => {
    failing.here("condition")
    true
  })
  ctrl.register_policy_condition("policy", _ctx => {
    failing.here("policy")
    Allow
  })
  for name in ["Put", "PutBy", "Fire"] {
    ctrl.register_action(name, async fn(writer, _ctx) {
      failing.here("action")
      let _ = writer.create_fact("Note", Map([("text", css_text("n"))]))
    })
    ctrl.register_after_dispatch(name, _ctx => {
      failing.here("after dispatch")
      Map([])
    })
    ctrl.register_post_commit(name, _ctx => {
      failing.here("post commit")
      None
    })
  }
  ctrl.register_action("Queue", async fn(writer, _ctx) {
    let job = writer.create_fact("Job", Map([]))
    let _ = writer.update_fact(
      "Job",
      And(Eq("id", css_text(job.id().unwrap())), Eq("fence", css_int(0L))),
      Map([("status", css_text("queued"))]),
    )
  })
  ctrl.register_side_effect_handler("note", (_ctx, _event) => {
    failing.here("side effect")
    None
  })
  ctrl.register_transactional_audit_callback(_ctx => failing.here("audit"))
  ctrl.register_hook(failing)
  managed.setup()
  let worker = managed.new_worker(
    config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
  )
  worker.register_outbox_handler("notes", _entry => failing.here("outbox"))
  worker.register_external_process_handler("pay", _command => {
    failing.here("external process")
    Completed(Map([]))
  })
  (managed, worker)
}

///|
/// The secret that every dispatch has in its payload.
const HFT_PIN = "7319"

///|
async fn hft_told(run : async () -> String) -> String {
  run() catch {
    err => "raised " + @debug.to_string(err)
  }
}

///|
/// What is told of a failure at each of the places that `asked` picks by the function that fails, by
/// the place, and how many notes it leaves behind.
async fn hft_everywhere(
  db : &@driver.DatabaseDriver,
  fault : HftFault,
  asked : (String) -> Bool,
) -> Array[(String, String)] raise Error {
  let failing : HftFailing = { at: "", fault, }
  let (managed, worker) = hft_app(db, failing)
  let ctrl = managed.controller
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let ctx = @runtime.InteractionContext::new(
    payload=Map([("pin", css_text(HFT_PIN))]),
  )
  let nothing : async () -> Unit = () => ()
  let dispatch = name => {
    async fn() {
      let res = ctrl.dispatch(name, ctx)
      "committed: " +
      res.post_commit_phase.failures.map(one => one.message).join(", ")
    }
  }
  let business = (body : async (@runtime.BusinessTransactionScope) -> Unit) => {
    async fn() {
      let _ = ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::new(),
        body,
      )
      "committed"
    }
  }
  let due = async fn() {
    let _ = writer.delete_fact("Job", All)
    let _ = writer.create_fact("Job", Map([("due_at", css_int(500L))]))
  }
  let fire = async fn() {
    guard managed.drain_due_triggers() is [FailedRetry(attempts~, error~, ..)] else {
      return "not failed"
    }
    let error = match (@json.parse(error) catch { _ => Json::null() }) {
      { "message": String(message), .. } => message
      _ => error
    }
    "\{attempts} failed: \{error}"
  }
  let deliver = async fn() {
    let report = worker.poll_outbox_once()
    "\{report.outbox_failed} failed: " + report.outbox_errors.join(", ")
  }
  // Nothing but the entry that the handler is to fail on.
  let queue = name => {
    async fn() {
      ignore(worker.poll_outbox_once())
      ignore(managed.dispatch_internal(name, ctx))
    }
  }
  let places : Array[(String, String, async () -> Unit, async () -> String)] = [
    ("condition", "a dispatch", nothing, dispatch("Put")),
    ("condition", "a read", nothing, dispatch("Look")),
    (
      "condition",
      "a business transaction",
      nothing,
      business(bt => ignore(bt.dispatch("Put", ctx))),
    ),
    ("condition", "a trigger", due, fire),
    ("policy", "a dispatch", nothing, dispatch("PutBy")),
    ("action", "a dispatch", nothing, dispatch("Put")),
    (
      "action",
      "a business transaction",
      nothing,
      business(bt => ignore(bt.dispatch("Put", ctx))),
    ),
    ("action", "a trigger", due, fire),
    ("after dispatch", "a dispatch", nothing, dispatch("Put")),
    ("audit", "a dispatch", nothing, dispatch("Put")),
    ("computation", "a dispatch", nothing, dispatch("Put")),
    ("hook", "a dispatch", nothing, dispatch("Put")),
    (
      "body",
      "a business transaction",
      nothing,
      business(_bt => failing.here("body")),
    ),
    (
      "body",
      "a savepoint",
      nothing,
      business(bt => bt.with_savepoint(_bt => failing.here("body"))),
    ),
    ("post commit", "a dispatch", nothing, dispatch("Put")),
    ("side effect", "a dispatch", nothing, dispatch("Put")),
    ("outbox", "a worker", queue("Put"), deliver),
    ("external process", "a worker", queue("Queue"), deliver),
  ]
  let told = []
  for place in places {
    let (at, from, before, run) = place
    if !asked(at) {
      continue
    }
    before()
    let notes = ctrl.count("Note")
    failing.at = at
    let what = hft_told(run)
    failing.at = ""
    told.push(
      ("\{at}, \{from}", "\{what}; notes \{ctrl.count("Note") - notes}"),
    )
  }
  told
}

///|
/// What is told of a failure of a function of an asynchronous computation, and of what is called
/// as its tasks are cleaned up.
async fn hft_of_a_task(
  db : &@driver.DatabaseDriver,
  fault : HftFault,
) -> Array[(String, String)] raise Error {
  let failing : HftFailing = { at: "", fault, }
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "hfa",
      entities=[
        @core.Entity::new("Acct", properties=[
          @core.Property::string("how", nullable=true),
          @core.Property::string("name", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("name"),
          target=Properties(record="Acct", properties=["name"]),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="name",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, db)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "name",
      Properties(record="Acct", properties=["name"]),
      config~,
      data_dep_sources=["Acct.how"],
      watched_properties=Map([("Acct", ["how"])]),
      resolve_target_ids=Some((_ctx, event) => {
        failing.here("resolve_target_ids")
        [event.record_id]
      }),
      compute=(_ctx, _host_id) => {
        failing.here("compute")
        Async(args=Json::null(), freshness_key=None)
      },
      async_return=(_ctx, _result, _args) => {
        failing.here("async_return")
        NoOp
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let nothing : async () -> Unit = () => ()
  let make = async fn() {
    let _ = writer.create_fact("Acct", Map([("how", css_text("so"))]))
    "made"
  }
  let deliver = async fn() {
    for task in engine.list_tasks(db, "name") {
      if task.status is Success {
        ignore(engine.handle_async_return(ctrl, "name", task.id))
      }
    }
    "delivered"
  }
  let done = async fn() {
    for task in engine.list_tasks(db, "name") {
      if task.status is Pending {
        ignore(
          engine.complete_task_as_worker(db, "name", task.id, Json::null()),
        )
      }
    }
  }
  let places : Array[(String, async () -> Unit, async () -> String)] = [
    ("resolve_target_ids", nothing, make),
    ("compute", nothing, make),
    (
      "async_return",
      async fn() {
        ignore(make())
        done()
      },
      deliver,
    ),
    (
      "on_tasks_deleted",
      async fn() { ignore(deliver()) },
      async fn() {
        ignore(
          engine.cleanup_async_tasks(
            ctrl,
            on_tasks_deleted=Some(_ctx => failing.here("on_tasks_deleted")),
          ),
        )
        "cleaned up"
      },
    ),
  ]
  let told = []
  for place in places {
    let (at, before, run) = place
    before()
    let accounts = ctrl.count("Acct")
    failing.at = at
    let what = hft_told(run)
    failing.at = ""
    told.push((at, "\{what}; accounts \{ctrl.count("Acct") - accounts}"))
  }
  told
}

///|
fn hft_bare_faults() -> Array[HftFault] {
  [
    {
      raises: () => raise @driver.DriverError::ConnectionFailed("gone"),
      whole: Driver(ConnectionFailed("gone")),
      name: "fluxionlab/axiom/driver.DriverError.ConnectionFailed",
    },
    {
      raises: () => {
        raise @driver.DriverError::QueryFailed(
          sqlstate=Some("42P01"),
          message="no",
        )
      },
      whole: Driver(QueryFailed(sqlstate=Some("42P01"), message="no")),
      name: "fluxionlab/axiom/driver.DriverError.QueryFailed",
    },
    {
      raises: () => raise @driver.DriverError::Closed,
      whole: Driver(Closed),
      name: "fluxionlab/axiom/driver.DriverError.Closed",
    },
    {
      raises: () => raise @storage.StorageError::InvalidQuery("q"),
      whole: Storage(InvalidQuery("q")),
      name: "fluxionlab/axiom/storage.StorageError.InvalidQuery",
    },
    {
      raises: () => {
        raise @storage.ExternalBlobReadError::Store(InvalidQuery("q"))
      },
      whole: Storage(InvalidQuery("q")),
      name: "fluxionlab/axiom/storage.ExternalBlobReadError.Store",
    },
    // From what an engine was asked in the function.
    {
      raises: () => raise @axiom.AsyncError::Driver(ConnectionFailed("gone")),
      whole: Driver(ConnectionFailed("gone")),
      name: "fluxionlab/axiom/async_computations.AsyncError.Driver",
    },
    {
      raises: () => raise @axiom.AsyncError::Storage(InvalidQuery("q")),
      whole: Storage(InvalidQuery("q")),
      name: "fluxionlab/axiom/async_computations.AsyncError.Storage",
    },
    {
      raises: () => {
        raise @axiom.AsyncError::Runtime(
          InvalidPayload(interaction="i", detail="d"),
        )
      },
      whole: InvalidPayload(interaction="i", detail="d"),
      name: "fluxionlab/axiom/async_computations.AsyncError.Runtime",
    },
  ]
}

///|
/// Errors of the kernel that come upon a function through what it calls.
fn hft_kernel_faults() -> Array[HftFault] {
  [
    {
      raises: () => {
        raise @runtime.RuntimeError::InvalidPayload(interaction="i", detail="d")
      },
      whole: InvalidPayload(interaction="i", detail="d"),
      name: "fluxionlab/axiom/runtime.RuntimeError.InvalidPayload",
    },
    {
      raises: () => {
        raise @runtime.RuntimeError::ConcurrencyConflict(
          kind=VersionConflict,
          entity="e",
          record_id="r",
          detail="d",
        )
      },
      whole: ConcurrencyConflict(
        kind=VersionConflict,
        entity="e",
        record_id="r",
        detail="d",
      ),
      name: "fluxionlab/axiom/runtime.RuntimeError.ConcurrencyConflict",
    },
    {
      raises: () => {
        raise @runtime.RuntimeError::ActionFailed(interaction="i", message="m")
      },
      whole: ActionFailed(interaction="i", message="m"),
      name: "fluxionlab/axiom/runtime.RuntimeError.ActionFailed",
    },
  ]
}

///|
/// Whether a dispatch is admitted is not known then, and nobody has said no: it is not refused, and
/// not with the code of the condition.
async test "handler failure: one of a condition or a policy is told as it is, and is no refusal" {
  css_on_both("hft_admission", async fn(db) {
    for fault in [..hft_bare_faults(), ..hft_kernel_faults()] {
      let raised = "raised \{@debug.to_string(fault.whole)}; notes 0"
      let told = hft_everywhere(db, fault, at => at is ("condition" | "policy"))
      assert_eq(told, [
        ("condition, a dispatch", raised),
        ("condition, a read", raised),
        ("condition, a business transaction", raised),
        (
          "condition, a trigger",
          "1 failed: Runtime(\{@debug.to_string(fault.whole)}); notes 0",
        ),
        ("policy, a dispatch", raised),
      ])
    }
  })
}

///|
/// An error of an application.
priv suberror HftOwn {
  Gone
}

///|
/// The kernel does not know what an error of the application means, and that is not no: whoever
/// refuses says so. The error names the condition that nothing was found out about.
async test "handler failure: an error of the application in a condition or a policy is no refusal" {
  css_on_both("hft_own", async fn(db) {
    let errors : Array[Error] = [
      HftOwn::Gone,
      @core.DecimalError::DivisionByZero,
      @axiom.AsyncError::UnknownComputation("c"),
      @storage.ExternalBlobReadError::ContentMismatch(
        descriptor=hft_blob(),
        actual_sha256="",
        actual_byte_length=0,
      ),
    ]
    for err in errors {
      let own = err.to_string()
      let told = hft_everywhere(
        db,
        { raises: () => raise err, whole: Unsupported(""), name: own, },
        at => at is ("condition" | "policy"),
      )
      let failed = (interaction, condition) => {
        @debug.to_string(
          @runtime.RuntimeError::ActionFailed(
            interaction~,
            message="condition '\{condition}': \{own}",
          ),
        )
      }
      assert_eq(told, [
        (
          "condition, a dispatch",
          "raised \{failed("Put", "condition")}; notes 0",
        ),
        ("condition, a read", "raised \{failed("Look", "condition")}; notes 0"),
        (
          "condition, a business transaction",
          "raised \{failed("Put", "condition")}; notes 0",
        ),
        (
          "condition, a trigger",
          "1 failed: Runtime(\{failed("Fire", "condition")}); notes 0",
        ),
        ("policy, a dispatch", "raised \{failed("PutBy", "policy")}; notes 0"),
      ])
    }
  })
}

///|
fn hft_blob() -> @storage.ExternalBlobDescriptor {
  { uri: "u", sha256: "", byte_length: 1, }
}

///|
/// That there is no such content says no, as a record guard does of a row that is not there.
async test "handler failure: content that a condition or a policy does not find is a refusal" {
  css_on_both("hft_not_found", async fn(db) {
    let err : Error = @storage.ExternalBlobReadError::NotFound(uri="u")
    let told = hft_everywhere(
      db,
      { raises: () => raise err, whole: Unsupported(""), name: "", },
      at => at is ("condition" | "policy"),
    )
    let denied = (interaction, condition) => {
      @debug.to_string(
        @runtime.RuntimeError::AdmissionDenied(
          interaction~,
          condition~,
          reason=err.to_string(),
          code=Some("NO"),
          status_hint=None,
          params=None,
        ),
      )
    }
    assert_eq(told, [
      ("condition, a dispatch", "raised \{denied("Put", "condition")}; notes 0"),
      ("condition, a read", "raised \{denied("Look", "condition")}; notes 0"),
      (
        "condition, a business transaction",
        "raised \{denied("Put", "condition")}; notes 0",
      ),
      (
        "condition, a trigger",
        "1 failed: Runtime(\{denied("Fire", "condition")}); notes 0",
      ),
      ("policy, a dispatch", "raised \{denied("PutBy", "policy")}; notes 0"),
    ])
  })
}

///|
/// The words of the failure are told now, and a secret of the payload may be among them.
async test "handler failure: one of a condition or a policy does not tell a secret" {
  css_on_both("hft_secret", async fn(db) {
    let told = hft_everywhere(
      db,
      {
        raises: () => {
          raise @driver.DriverError::QueryFailed(
            sqlstate=None,
            message="not \{HFT_PIN}",
          )
        },
        whole: Driver(QueryFailed(sqlstate=None, message="")),
        name: "",
      },
      at => at is ("condition" | "policy"),
    ).filter(one => !one.0.has_suffix("a trigger"))
    assert_eq(told.length(), 4)
    for one in told {
      let (place, what) = one
      assert_true(what.contains("QueryFailed"), msg="\{place}: \{what}")
      assert_false(what.contains(HFT_PIN), msg="\{place}: \{what}")
    }
  })
}

///|
/// The statement was not run, which says nothing about the trigger: whichever function came upon it,
/// it is no attempt.
async test "handler failure: a busy connection is no attempt of a trigger" {
  css_on_both("hft_busy", async fn(db) {
    let errors : Array[Error] = [
      @driver.DriverError::ConnectionBusy("busy"),
      @axiom.AsyncError::Driver(ConnectionBusy("busy")),
    ]
    for err in errors {
      let told = hft_everywhere(
        db,
        {
          raises: () => raise err,
          whole: Driver(ConnectionBusy("busy")),
          name: "",
        },
        at => at is ("condition" | "action"),
      )
      let busy = "0 failed: Runtime(Driver(ConnectionBusy(\"busy\"))); notes 0"
      assert_eq(told.filter(one => one.0.has_suffix("a trigger")), [
        ("condition, a trigger", busy),
        ("action, a trigger", busy),
      ])
    }
  })
}

///|
/// Before the commit the whole is undone and the error is raised. After it, what is done is done:
/// the error is in the report, and the entry of the outbox comes again.
async test "handler failure: one of any other function is told as it is" {
  css_on_both("hft_others", async fn(db) {
    for fault in hft_bare_faults() {
      let raised = "raised \{@debug.to_string(fault.whole)}; notes 0"
      let committed = "committed: \{fault.name}; notes 1"
      let failed = "1 failed: \{fault.name}; notes 0"
      let told = hft_everywhere(db, fault, at => {
        !(at is ("condition" | "policy"))
      })
      assert_eq(told, [
        ("action, a dispatch", raised),
        ("action, a business transaction", raised),
        (
          "action, a trigger",
          "1 failed: Runtime(\{@debug.to_string(fault.whole)}); notes 0",
        ),
        ("after dispatch, a dispatch", raised),
        ("audit, a dispatch", raised),
        ("computation, a dispatch", raised),
        ("hook, a dispatch", raised),
        ("body, a business transaction", raised),
        ("body, a savepoint", raised),
        ("post commit, a dispatch", committed),
        ("side effect, a dispatch", committed),
        ("outbox, a worker", failed),
        ("external process, a worker", failed),
      ])
    }
  })
}

///|
async fn hft_of_tasks(
  db : &@driver.DatabaseDriver,
  faults : Array[HftFault],
) -> Unit raise Error {
  for fault in faults {
    let whole = @debug.to_string(fault.whole)
    let told = hft_of_a_task(db, fault)
    let of_result = @debug.to_string(@axiom.AsyncError::Runtime(fault.whole))
    assert_eq(told[:3].to_owned(), [
      ("resolve_target_ids", "raised \{whole}; accounts 0"),
      ("compute", "raised \{whole}; accounts 0"),
      ("async_return", "raised \{of_result}; accounts 0"),
    ])
    // The report of a clean-up has a text of its own for each error.
    assert_true(told[3].1.has_prefix("raised MaintenanceFailed("))
    assert_false(told[3].1.contains("ComputationFailed"), msg=told[3].1)
  }
}

///|
async test "handler failure: one of an asynchronous computation is told as it is" {
  css_on_both("hft_tasks", db => hft_of_tasks(db, hft_bare_faults()))
}

///|
async test "handler failure: an error of the kernel in an asynchronous computation is told as it is" {
  css_on_both("hft_tasks_kernel", db => hft_of_tasks(db, hft_kernel_faults()))
}
