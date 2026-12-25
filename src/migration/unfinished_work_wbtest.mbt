// Entries of the outbox, timers and attempts of external processes that are not finished
// when the database goes over to a version without their declaration. On SQLite and on
// PostgreSQL.

///|
/// The declarations a version has: `mail` is an outbox with its topic, `remind` a trigger
/// with its fence property, `pay` a process with its topic and its fence property.
priv struct UnwVersion {
  mail : (String, String)?
  remind : (String, String?)?
  pay : (String, String, String)?
  pays_in_time : Bool
}

///|
let unw_before : UnwVersion = {
  mail: Some(("old_mail", "mail_old")),
  remind: Some(("old_remind", None)),
  pay: Some(("old_pay", "pay_old", "fence")),
  pays_in_time: true,
}

///|
let unw_nothing : UnwVersion = {
  mail: None,
  remind: None,
  pay: None,
  pays_in_time: true,
}

///|
let unw_renamed : UnwVersion = {
  mail: Some(("new_mail", "mail_new")),
  remind: Some(("new_remind", None)),
  pay: Some(("new_pay", "pay_new", "fence")),
  pays_in_time: true,
}

///|
fn unw_controller(
  driver : &@driver.DatabaseDriver,
  version : UnwVersion,
) -> @runtime.Controller raise Error {
  let to = (property, state) => {
    [
      @core.FieldPatchSpec::new(
        property~,
        expr=Literal(@core.JsonLiteral::new(Json::string(state))),
      ),
    ]
  }
  let internal = name => {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
    )
  }
  let number = name => {
    @core.Property::int(
      name,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "unw",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::string("reminded", nullable=true),
          @core.Property::int("due", nullable=true),
          number("fence"),
          number("other_fence"),
        ]),
      ],
      interactions=[internal("Create"), internal("Queue"), internal("Later")],
      outboxes=match version.mail {
        Some((name, topic)) =>
          [@core.OutboxSpec::new(name~, topic~, source_record="Job")]
        None => []
      },
      scheduled_triggers=match version.remind {
        Some((name, fence_property)) =>
          [
            @core.ScheduledTriggerSpec::new(
              name~,
              host_entity="Job",
              due_at_property="due",
              fence_property~,
              on_due_patches=to("reminded", "yes"),
            ),
          ]
        None => []
      },
      external_processes=match version.pay {
        Some((name, topic, fence)) =>
          [
            @core.ExternalProcessSpec::new(
              name~,
              host_entity="Job",
              attempt_fence_property=fence,
              outbox_topic=topic,
              state_property=Some("status"),
              trigger_state=Some("queued"),
              co_owned_properties=["status"],
              timeout_ms=if version.pays_in_time { Some(5000L) } else { None },
              on_started=to("status", "running"),
              on_completed=to("status", "paid"),
              on_expired=to("status", "expired"),
            ),
          ]
        None => []
      },
    ),
  ])
  let ctrl = @computations.new_controller(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  @async_computations.ExternalProcessEngine::new(schema).attach(ctrl)
  let id = (ctx : @runtime.InteractionContext) => {
    ctx.payload.get("id").unwrap_or(@driver.SqlValue::Null)
  }
  ctrl.register_action("Create", async fn(w, ctx) {
    let _ = w.create_fact(
      "Job",
      Map([("id", id(ctx)), ("due", @driver.SqlValue::Int(2000L))]),
    )
  })
  ctrl.register_action("Queue", async fn(w, ctx) {
    let _ = w.update_fact(
      "Job",
      // Beside the process only for the attempt that is known.
      And(Eq("id", id(ctx)), Eq("fence", Int(0L))),
      Map([("status", @driver.SqlValue::Text("queued"))]),
    )
  })
  ctrl.register_action("Later", async fn(w, ctx) {
    let _ = w.update_fact(
      "Job",
      Eq("id", id(ctx)),
      Map([("due", @driver.SqlValue::Int(9000L))]),
    )
  })
  ctrl
}

///|
async fn unw_do(
  ctrl : @runtime.Controller,
  what : String,
  id : String,
) -> Unit raise Error {
  let _ = ctrl.dispatch_internal(
    what,
    @runtime.InteractionContext::new(payload=Map([("id", Text(id))])),
  )
}

///|
/// An empty database with `version`, and its controller.
async fn unw_installed(
  driver : &@driver.DatabaseDriver,
  version : UnwVersion,
) -> @runtime.Controller raise Error {
  if driver.dialect() is Postgres {
    rrk_empty(driver)
  } else {
    for table in introspect_database_catalog(driver).tables.keys() {
      let _ = driver.execute("DROP TABLE \"\{table}\"", [])
    }
  }
  let ctrl = unw_controller(driver, version)
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  ctrl
}

///|
/// Two entries of the outbox, two timers, and one attempt of the process with its timeout.
async fn unw_with_work(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let ctrl = unw_installed(driver, unw_before)
  unw_do(ctrl, "Create", "a")
  unw_do(ctrl, "Create", "b")
  unw_do(ctrl, "Queue", "a")
  ctrl
}

///|
/// Writes a timer as it is, of the row `a`.
async fn unw_timer(
  driver : &@driver.DatabaseDriver,
  key : String,
  kind : String,
  name : String,
  host : String,
  status : String,
) -> Unit raise Error {
  let _ = driver.execute(
    "INSERT INTO \"_ScheduledTrigger_\" (\"trigger_key\", \"trigger_kind\", \"spec_name\", \"host_entity\", \"record_id\", \"generation_fence\", \"due_at_ms\", \"payload_json\", \"status\", \"attempts\", \"created_at_ms\", \"updated_at_ms\") VALUES ('\{key}', '\{kind}', '\{name}', '\{host}', 'a', 0, 1000, '{}', '\{status}', 0, 1, 1)",
    [],
  )
}

///|
/// Every row of the outbox and of the timers, by the names it goes by.
async fn unw_rows(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let text = (row : @driver.SqlRow) => {
    ["a", "b", "c", "d"]
    .map(column => {
      row.get(column).bind(@driver.SqlValue::as_text).unwrap_or("-")
    })
    .join(" ")
  }
  [
    ..driver
    .query(
      "SELECT \"spec_name\" AS \"a\", \"topic\" AS \"b\", \"record_id\" AS \"c\", \"status\" AS \"d\" FROM \"_Outbox_\" ORDER BY \"id\"",
      [],
    )
    .map(text),
    ..driver
    .query(
      "SELECT \"spec_name\" AS \"a\", \"trigger_key\" AS \"b\", \"record_id\" AS \"c\", \"status\" AS \"d\" FROM \"_ScheduledTrigger_\" ORDER BY \"id\"",
      [],
    )
    .map(text),
  ]
}

///|
/// `diff` approved with what `decide` makes of each kind of unfinished work.
fn unw_approve(
  diff : MigrationDiff,
  decide : (UnfinishedWorkKind) -> UnfinishedWorkDecision?,
) -> MigrationDiff {
  let decisions = exec_test_build_decisions(diff)
  for requirement in diff.required_decisions {
    if requirement is UnfinishedWork(kind~, name~, host_record~, reason~, ..) &&
      decide(kind) is Some(decision) {
      decisions.push(
        UnfinishedWork(kind~, name~, host_record~, decision~, reason~),
      )
    }
  }
  approve_migration_diff(diff, decisions)
}

///|
fn unw_told(err : Error) -> String {
  match err {
    MigrationError::UnfinishedWork(found~, ..) =>
      "unfinished: " +
      found
      .map(w => {
        "\{w.kind.as_str()} \{w.name} \{w.host_record} [\{w.topics.join(", ")}] \{w.entries}"
      })
      .join("; ")
    @runtime.RuntimeError::UnfinishedWork(found~, ..) =>
      "unfinished: " + found.join("; ")
    MigrationError::InvalidApprovedDiff(message~) => "invalid: \{message}"
    MigrationError::FaultInjected(..) => "stopped"
    err => @debug.to_string(err)
  }
}

///|
async fn unw_outcome(f : async () -> Unit) -> String {
  try {
    f()
    "ok"
  } catch {
    err => unw_told(err)
  }
}

///|
async fn unw_migrate(
  ctrl : @runtime.Controller,
  diff : MigrationDiff,
  batch_size? : Int32,
  fault? : MigrationFaultInjector,
  done~ : Array[SettledUnfinishedWork] = [],
) -> String {
  unw_outcome(() => {
    let plan = MigrationEngine::new().migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(diff),
        batch_size~,
        fault_injector=fault,
      ),
    )
    done.append(plan.unfinished_work)
  })
}

///|
let unw_all_of_it = "unfinished: outbox old_mail Job [mail_old] 2; timer old_remind Job [] 2; external-process old_pay Job [pay_old] 2"

///|
async test "a version without the declarations is refused while their work is not finished" {
  iskm_on_both("unw_refused", async fn(driver) {
    let _ = unw_with_work(driver)
    let rows = unw_rows(driver)
    let next = unw_controller(driver, unw_nothing)
    let diff = MigrationEngine::new().generate_migration_diff(next)
    for batch_size in ([None, Some(1)] : Array[Int32?]) {
      assert_eq(
        unw_migrate(next, unw_approve(diff, _ => None), batch_size?),
        unw_all_of_it,
      )
    }
    // Nothing has begun: the version before goes on.
    assert_eq(unw_rows(driver), rows)
    assert_true(load_unfinished_migration_run(driver) is None)
    let before = unw_controller(driver, unw_before)
    let _ = MigrationEngine::new().setup(before)
    let fired = @async_computations.drain_due_triggers(
      before,
      now_ms=Some(2500L),
    )
    assert_eq(fired.length(), 2)
    // One decision is not enough, and one on what the next version has is none.
    let diff = MigrationEngine::new().generate_migration_diff(next)
    assert_eq(
      unw_migrate(
        next,
        unw_approve(diff, kind => {
          if kind is Outbox {
            Some(Discard)
          } else {
            None
          }
        }),
      ),
      "unfinished: external-process old_pay Job [pay_old] 2",
    )
    assert_true(
      unw_migrate(next, unw_approve(diff, _ => Some(HandOver(to="new_mail")))).contains(
        "declares no",
      ),
    )
  })
}

///|
async test "what is discarded is counted, written down, and not taken up again" {
  iskm_on_both("unw_discarded", async fn(driver) {
    for batch_size in ([None, Some(1)] : Array[Int32?]) {
      let _ = unw_with_work(driver)
      let next = unw_controller(driver, unw_nothing)
      let engine = MigrationEngine::new()
      let done : Array[SettledUnfinishedWork] = []
      assert_eq(
        unw_migrate(
          next,
          unw_approve(engine.generate_migration_diff(next), _ => Some(Discard)),
          batch_size?,
          done~,
        ),
        "ok",
      )
      done.sort_by((a, b) => a.name.compare(b.name))
      assert_eq(done.map(w => "\{w.kind.as_str()} \{w.name} \{w.entries}"), [
        "external-process old_pay 2", "outbox old_mail 2", "timer old_remind 2",
      ])
      assert_eq(unw_rows(driver), [
        "old_mail mail_old a dead_letter", "old_mail mail_old b dead_letter", "external_process:old_pay pay_old a dead_letter",
        "old_remind spec:old_remind:a a cancelled", "old_remind spec:old_remind:b b cancelled",
        "old_pay extproc:old_pay:a:1 a cancelled",
      ])
      let log = driver
        .query(
          "SELECT \"op_key\" AS \"k\" FROM \"_MigrationOpLog_\" WHERE \"op_key\" LIKE 'unfinished-work:%' ORDER BY \"op_key\"",
          [],
        )
        .map(row => row.get("k").bind(@driver.SqlValue::as_text).unwrap_or(""))
      assert_eq(log, [
        "unfinished-work:external-process:old_pay:Job:discarded:2", "unfinished-work:outbox:old_mail:Job:discarded:2",
        "unfinished-work:timer:old_remind:Job:discarded:2",
      ])
      let _ = engine.setup(unw_controller(driver, unw_nothing))
    }
  })
}

///|
async test "what is handed over is finished by the declaration that takes the place" {
  iskm_on_both("unw_handed_over", async fn(driver) {
    for batch_size in ([None, Some(1)] : Array[Int32?]) {
      let _ = unw_with_work(driver)
      let next = unw_controller(driver, unw_renamed)
      let engine = MigrationEngine::new()
      assert_eq(
        unw_migrate(
          next,
          unw_approve(engine.generate_migration_diff(next), kind => {
            Some(
              HandOver(
                to=match kind {
                  Outbox => "new_mail"
                  Timer => "new_remind"
                  ExternalProcess => "new_pay"
                },
              ),
            )
          }),
          batch_size?,
        ),
        "ok",
      )
      let next = unw_controller(driver, unw_renamed)
      let _ = engine.setup(next)
      assert_eq(unw_rows(driver), [
        "new_mail mail_new a pending", "new_mail mail_new b pending", "external_process:new_pay pay_new a pending",
        "new_remind spec:new_remind:a a pending", "new_remind spec:new_remind:b b pending",
        "new_pay extproc:new_pay:a:1 a pending",
      ])
      // A new date is for the timer there is.
      unw_do(next, "Later", "b")
      let _ = @async_computations.drain_due_triggers(next, now_ms=Some(3000L))
      let outbox = @async_computations.OutboxEngine::new(next.schema)
      let claimed = outbox.claim_outbox_batch(
        driver,
        "w",
        topics=Some(["mail_new", "pay_new"]),
        now_ms=Some(3000L),
      )
      assert_eq(claimed.length(), 3)
      for entry in claimed {
        if entry.topic == "pay_new" {
          let command = @async_computations.ExternalProcessCommand::from_outbox_entry(
            entry,
          )
          assert_eq(command.process_name, "new_pay")
          let _ = @async_computations.settle_external_process(
            next,
            command.process_name,
            command.record_id,
            command.attempt_fence,
            Started,
            now_ms=Some(3000L),
          )
        }
      }
      // The outcome does not come in time.
      let _ = @async_computations.drain_due_triggers(next, now_ms=Some(8000L))
      let jobs = next
        .find_records("Job")
        .map(job => {
          ["id", "status", "reminded"]
          .map(name => {
            job.get(name).bind(@driver.SqlValue::as_text).unwrap_or("-")
          })
          .join(" ")
        })
      jobs.sort()
      assert_eq(jobs, ["b - -", "a expired yes"])
      let timers = unw_rows(driver)[3:].to_owned()
      assert_eq(timers, [
        "new_remind spec:new_remind:a a fired", "new_remind spec:new_remind:b b pending",
        "new_pay extproc:new_pay:a:1 a fired",
      ])
    }
  })
}

///|
async test "an attempt a worker has taken is not finished before its outcome is told" {
  iskm_on_both("unw_taken", async fn(driver) {
    let without_timeout = {
      ..unw_before,
      mail: None,
      remind: None,
      pays_in_time: false,
    }
    // Whether the worker has told that it has started, and whether the entry is there.
    for how in [(false, false), (true, false), (false, true), (true, true)] {
      let (started, cleaned) = how
      let ctrl = unw_installed(driver, without_timeout)
      unw_do(ctrl, "Create", "a")
      unw_do(ctrl, "Queue", "a")
      let outbox = @async_computations.OutboxEngine::new(ctrl.schema)
      let claimed = outbox.claim_outbox_batch(driver, "w", now_ms=Some(3000L))
      guard claimed is [entry] else { fail("claimed \{claimed.length()}") }
      if started {
        let _ = @async_computations.settle_external_process(
          ctrl,
          "old_pay",
          "a",
          1L,
          Started,
        )
      }
      assert_true(outbox.ack_outbox(driver, entry.id, "w", now_ms=Some(3001L)))
      if cleaned {
        let _ = driver.execute("DELETE FROM \"_Outbox_\"", [])
      }
      let next = unw_controller(driver, unw_nothing)
      let engine = MigrationEngine::new()
      let diff = engine.generate_migration_diff(next)
      assert_eq(
        (how, unw_migrate(next, unw_approve(diff, _ => None))),
        (how, "unfinished: external-process old_pay Job [] 1"),
      )
      // The process under another name takes the outcome, by the same marker.
      let renamed = { ..without_timeout, pay: unw_renamed.pay, }
      let other = unw_controller(driver, renamed)
      let diff = engine.generate_migration_diff(other)
      assert_eq(
        (
          how,
          unw_migrate(
            other,
            unw_approve(diff, _ => Some(HandOver(to="new_pay"))),
          ),
        ),
        (how, "ok"),
      )
      let told = @async_computations.settle_external_process(
        other,
        "new_pay",
        "a",
        1L,
        Completed(Map([])),
      )
      assert_true(told is Applied(..), msg=@debug.to_string(told))
      // Now it is finished, and the version without it may come.
      let next = unw_controller(driver, unw_nothing)
      let diff = engine.generate_migration_diff(next)
      assert_eq(
        (how, unw_migrate(next, unw_approve(diff, _ => None))),
        (how, "ok"),
      )
    }
  })
}

///|
async test "work that comes after the approval is not lost" {
  iskm_on_both("unw_later", async fn(driver) {
    for batch_size in ([None, Some(1)] : Array[Int32?]) {
      let before = unw_installed(driver, unw_before)
      let next = unw_controller(driver, unw_nothing)
      let engine = MigrationEngine::new()
      let diff = unw_approve(engine.generate_migration_diff(next), _ => None)
      assert_eq(
        unw_migrate(
          next,
          diff,
          batch_size?,
          fault=MigrationFaultInjector::at_point(AfterSchemaApplied),
        ),
        "stopped",
      )
      unw_do(before, "Create", "a")
      // The run goes on with the questions it was approved with; the last transaction
      // looks again.
      let left = "unfinished: outbox old_mail Job [mail_old] 1; timer old_remind Job [] 1"
      let model = load_migration_manifest(driver).map(m => m.model_hash)
      assert_eq(unw_migrate(next, diff, batch_size?), left)
      assert_eq(load_migration_manifest(driver).map(m => m.model_hash), model)
      assert_eq(unw_rows(driver), [
        "old_mail mail_old a pending", "old_remind spec:old_remind:a a pending",
      ])
      // The run has changed nothing that the version before reads: that one gets in
      // and finishes some of it, as the refusal says.
      let before = unw_controller(driver, unw_before)
      before.setup()
      let _ = @async_computations.drain_due_triggers(before, now_ms=Some(2500L))
      let diff = engine.generate_migration_diff(next)
      assert_eq(
        unw_migrate(next, unw_approve(diff, _ => None), batch_size?),
        "unfinished: outbox old_mail Job [mail_old] 1",
      )
      // The run goes on with a diff that decides on it.
      let diff = engine.generate_migration_diff(next)
      assert_eq(
        unw_migrate(next, unw_approve(diff, _ => Some(Discard)), batch_size?),
        "ok",
      )
    }
  })
}

///|
async test "a decision holds where the work has been finished in the meantime" {
  iskm_on_both("unw_drained", async fn(driver) {
    let before = unw_installed(driver, { ..unw_before, mail: None, pay: None, })
    unw_do(before, "Create", "a")
    let next = unw_controller(driver, unw_nothing)
    let diff = MigrationEngine::new().generate_migration_diff(next)
    let approved = unw_approve(diff, _ => Some(Discard))
    let _ = @async_computations.drain_due_triggers(before, now_ms=Some(2500L))
    assert_eq(unw_migrate(next, approved), "ok")
    assert_eq(unw_rows(driver), ["old_remind spec:old_remind:a a fired"])
  })
}

///|
async test "a declaration that would not know the work for its own does not get it" {
  iskm_on_both("unw_not_its_own", async fn(driver) {
    let _ = unw_with_work(driver)
    let engine = MigrationEngine::new()
    // The same names, and another property says which attempt and which date it is.
    let next = unw_controller(driver, {
      ..unw_before,
      remind: Some(("old_remind", Some("other_fence"))),
      pay: Some(("old_pay", "pay_old", "other_fence")),
    })
    let diff = engine.generate_migration_diff(next)
    assert_eq(
      unw_migrate(next, unw_approve(diff, _ => None)),
      "unfinished: timer old_remind Job [] 2; external-process old_pay Job [pay_old] 2",
    )
    let to_itself = unw_migrate(
      next,
      unw_approve(diff, kind => {
        if kind is Timer {
          Some(Discard)
        } else {
          Some(HandOver(to="old_pay"))
        }
      }),
    )
    assert_true(to_itself.contains("attempt fence property"), msg=to_itself)
    // Another topic under the same name is the same process.
    let next = unw_controller(driver, {
      ..unw_before,
      mail: Some(("old_mail", "mail_new")),
      pay: Some(("old_pay", "pay_new", "fence")),
    })
    let diff = engine.generate_migration_diff(next)
    assert_eq(
      unw_migrate(next, unw_approve(diff, _ => None)),
      "unfinished: outbox old_mail Job [mail_old] 2; external-process old_pay Job [pay_old] 1",
    )
    assert_eq(
      unw_migrate(
        next,
        unw_approve(diff, kind => {
          Some(HandOver(to=if kind is Outbox { "old_mail" } else { "old_pay" }))
        }),
      ),
      "ok",
    )
    assert_eq(unw_rows(driver)[:3].to_owned(), [
      "old_mail mail_new a pending", "old_mail mail_new b pending", "external_process:old_pay pay_new a pending",
    ])
  })
}

///|
async test "a setup is refused beside work without a declaration, and a migration to the same model decides on it" {
  iskm_on_both("unw_setup", async fn(driver) {
    let _ = unw_installed(driver, unw_nothing)
    // Left by a version before it.
    unw_timer(driver, "spec:gone:a", "spec", "gone", "Job", "pending")
    let engine = MigrationEngine::new()
    let left = "unfinished: timer gone Job [] 1"
    let ctrl = unw_controller(driver, unw_nothing)
    assert_eq(
      unw_outcome(() => {
        let _ = engine.setup(ctrl)
      }),
      left,
    )
    let hook = engine.as_setup_hook()
    ctrl.register_setup_hook(hook)
    assert_true(unw_outcome(() => ctrl.setup()) != "ok")
    assert_eq(hook.last_error().map(err => unw_told(err)), Some(left))
    let alone = unw_controller(driver, unw_nothing)
    assert_eq(
      unw_outcome(() => alone.setup()),
      "unfinished: 1 of the scheduled trigger 'gone' on 'Job'",
    )
    let ctrl = unw_controller(driver, unw_nothing)
    let diff = engine.generate_migration_diff(ctrl)
    assert_eq(unw_migrate(ctrl, unw_approve(diff, _ => Some(Discard))), "ok")
    let _ = engine.setup(unw_controller(driver, unw_nothing))
    unw_controller(driver, unw_nothing).setup()
  })
}

///|
async test "work of a transaction that ends while the migration waits is not lost (PostgreSQL)" {
  let _ : Unit = @driver.with_isolated_pg_db("unw_beside", async fn(pg) {
    let pg : &@driver.DatabaseDriver = pg
    for batch_size in ([None, Some(1)] : Array[Int32?]) {
      let _ = unw_installed(pg, unw_before)
      let next = unw_controller(pg, unw_nothing)
      let diff = unw_approve(
        MigrationEngine::new().generate_migration_diff(next),
        _ => None,
      )
      let outcome = Ref("")
      @async.with_task_group(async fn(group) -> Unit {
        @driver.with_transaction(
          @kernel.Cap::mint(),
          pg,
          isolation=ReadCommitted,
          async fn(tx) {
            let _ = tx.execute(
              "INSERT INTO \"_ScheduledTrigger_\" (\"trigger_key\", \"trigger_kind\", \"spec_name\", \"host_entity\", \"record_id\", \"generation_fence\", \"due_at_ms\", \"payload_json\", \"status\", \"attempts\", \"created_at_ms\", \"updated_at_ms\") VALUES ('spec:old_remind:a', 'spec', 'old_remind', 'Job', 'a', 0, 1000, '{}', 'pending', 0, 1, 1)",
              [],
            )
            group.spawn_bg(() => {
              outcome.val = unw_migrate(next, diff, batch_size?)
            })
            // Until the migration waits for this transaction, or has not.
            while true {
              let waits = pg.query(
                "SELECT 1 FROM pg_locks WHERE NOT granted AND relation = '\"_ScheduledTrigger_\"'::regclass",
                [],
              )
              if !waits.is_empty() || outcome.val != "" {
                break
              }
              @async.sleep(20)
            }
          },
        )
      })
      assert_eq(outcome.val, "unfinished: timer old_remind Job [] 1")
    }
  })
}

///|
async test "what is handed over is the declaration's own, and takes no key from another row" {
  iskm_on_both("unw_its_own", async fn(driver) {
    let engine = MigrationEngine::new()
    let old = { ..unw_nothing, remind: unw_before.remind, }
    let renamed = { ..unw_nothing, remind: unw_renamed.remind, }
    let to_new = _ => Some(UnfinishedWorkDecision::HandOver(to="new_remind"))
    unw_do(unw_installed(driver, old), "Create", "b")
    // A trigger of the same name was on another entity once, and has fired.
    unw_timer(
      driver, "spec:old_remind:a", "spec", "old_remind", "Gone", "fired",
    )
    // A computation may have a timer with any key.
    unw_timer(
      driver, "spec:old_remind:x", "realtime", "old_remind", "Job", "fired",
    )
    let next = unw_controller(driver, renamed)
    let diff = engine.generate_migration_diff(next)
    assert_eq(unw_migrate(next, unw_approve(diff, to_new)), "ok")
    assert_eq(unw_rows(driver), [
      "new_remind spec:new_remind:b b pending", "old_remind spec:old_remind:a a fired",
      "old_remind spec:old_remind:x a fired",
    ])
    // The key the timer would get is that of another row.
    unw_do(unw_installed(driver, old), "Create", "a")
    unw_timer(driver, "spec:new_remind:a", "spec", "new_remind", "Job", "fired")
    let rows = unw_rows(driver)
    let next = unw_controller(driver, renamed)
    let diff = engine.generate_migration_diff(next)
    let told = unw_migrate(next, unw_approve(diff, to_new))
    assert_true(
      told.has_prefix("invalid: ") && told.contains("'spec:old_remind:a'"),
      msg=told,
    )
    assert_eq(unw_rows(driver), rows)
    let diff = engine.generate_migration_diff(next)
    assert_eq(unw_migrate(next, unw_approve(diff, _ => Some(Discard))), "ok")
  })
}

///|
/// The outcome of an attempt is kept under the name of the process and the record. Another
/// application in the database may have a process of that name, on another entity.
async test "the outcomes of another application's process stay under its name" {
  iskm_on_both("unw_outcomes", async fn(driver) {
    let prefix = @storage.external_process_settlement_prefix
    let ctrl = unw_with_work(driver)
    let outcome = async fn(key : String) {
      let _ = driver.execute(
        "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"value_text\") VALUES ('\{prefix}\{key}', 'text', '1:completed')",
        [],
      )
    }
    let _ = @async_computations.settle_external_process(
      ctrl,
      "old_pay",
      "a",
      1L,
      Completed(Map([])),
      now_ms=Some(3000L),
    )
    outcome("old_pay:ship-1")
    outcome("old_pay:b:1")
    let next = unw_controller(driver, unw_renamed)
    let diff = MigrationEngine::new().generate_migration_diff(next)
    assert_eq(
      unw_migrate(
        next,
        unw_approve(diff, kind => {
          Some(
            if kind is ExternalProcess {
              HandOver(to="new_pay")
            } else {
              Discard
            },
          )
        }),
      ),
      "ok",
    )
    let keys = driver
      .query(
        "SELECT \"key\" AS \"k\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '%pay:%'",
        [],
      )
      .map(row => row.get("k").bind(@driver.SqlValue::as_text).unwrap_or(""))
    keys.sort()
    assert_eq(keys, [
      prefix + "new_pay:a",
      prefix + "old_pay:b:1",
      prefix + "old_pay:ship-1",
    ])
  })
}

///|
async test "a database without a manifest gets one, and then a migration that decides on the work" {
  iskm_on_both("unw_no_manifest", async fn(driver) {
    let _ = unw_installed(driver, unw_nothing)
    unw_timer(driver, "spec:gone:a", "spec", "gone", "Job", "pending")
    let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
    let ctrl = unw_controller(driver, unw_nothing)
    let told = try {
      ctrl.setup()
      "ok"
    } catch {
      @runtime.RuntimeError::UnfinishedWork(message~, ..) => message
      err => @debug.to_string(err)
    }
    assert_true(told.contains("create_migration_baseline"), msg=told)
    let engine = MigrationEngine::new()
    let _ = engine.create_migration_baseline(ctrl)
    let diff = engine.generate_migration_diff(ctrl)
    assert_eq(unw_migrate(ctrl, unw_approve(diff, _ => Some(Discard))), "ok")
    unw_controller(driver, unw_nothing).setup()
  })
}

///|
/// An application that sends what is shipped, and has nothing to do with the others here.
fn unw_beside(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "beside",
      entities=[
        @core.Entity::new("Ship", properties=[
          @core.Property::string("port", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Sail",
          action=@core.Action::new("Sail", kind=Custom("Sail")),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="sails", topic="sails", source_record="Ship"),
      ],
    ),
  ])
  let ctrl = @computations.new_controller(schema, driver)
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  ctrl.register_action("Sail", async fn(w, _) {
    let _ = w.create_fact("Ship", Map([("port", Text("p"))]))
  })
  ctrl
}

///|
async test "work of another application in the same database is left alone" {
  iskm_on_both("unw_other", async fn(driver) {
    let waiting = async fn() {
      driver
      .query("SELECT \"status\" FROM \"_Outbox_\" WHERE \"topic\" = 'sails'", [])
      .map(row => row.get("status"))
    }
    let mine = () => unw_controller(driver, unw_nothing)
    ucl_empty(driver)
    // Neither has a manifest, and the other has an entry that waits.
    let other = unw_beside(driver)
    other.setup()
    unw_do(other, "Sail", "s")
    mine().setup()
    unw_beside(driver).setup()
    // Nor is it asked about once this one has a manifest, and goes over to another version.
    let engine = MigrationEngine::new()
    let _ = engine.create_migration_baseline(mine())
    mine().setup()
    let next = unw_controller(driver, unw_renamed)
    let diff = engine.generate_migration_diff(next)
    assert_eq(unw_migrate(next, unw_approve(diff, _ => None)), "ok")
    let _ = engine.setup(unw_controller(driver, unw_renamed))
    assert_eq(waiting(), [Some(Text("pending"))])
    // On a record of a name that both have it cannot be told, and the first thing said is
    // that it may be another's.
    unw_timer(driver, "spec:gone:a", "spec", "gone", "Job", "pending")
    let told = async fn(work : async () -> Unit raise Error) {
      let message = try {
        work()
        "ok"
      } catch {
        MigrationError::_ as err => err.message()
        @runtime.RuntimeError::UnfinishedWork(message~, ..) => message
        err => @debug.to_string(err)
      }
      guard message.find("another application") is Some(first) &&
        message.find("up for good") is Some(last) &&
        first < last else {
        fail(message)
      }
    }
    let again = unw_controller(driver, unw_renamed)
    told(() => {
      let _ = engine.setup(again)
    })
    told(() => again.setup())
    let diff = engine.generate_migration_diff(again)
    told(() => {
      let _ = engine.migrate(
        again,
        options=MigrationOptions::new(
          approved_diff=Some(unw_approve(diff, _ => None)),
        ),
      )
    })
    guard diff.required_decisions is [UnfinishedWork(reason~, ..)] else {
      fail("not asked for")
    }
    guard reason.find("another application") is Some(first) &&
      reason.find("up for good") is Some(last) else {
      fail(reason)
    }
    assert_true(first < last, msg=reason)
  })
}
