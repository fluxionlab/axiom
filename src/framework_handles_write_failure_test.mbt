// Where the framework itself handles the failure of a statement inside a transaction: what is
// committed then is whole, or nothing is. The driver is that of `write_takes_effect_whole_test.mbt`,
// on SQLite and on PostgreSQL.
//
// The retries of a keyed projection are in `src/computations/v2_keyed_projection_contract_test.mbt`.

///|
/// A job gets a number of a sequence, and is handed to an external process, whose end sets what the
/// job has cost; `spent` adds that up.
fn fhw_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "fhw",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("kind"),
          @core.Property::string(
            "state",
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::string("queued")),
            ),
          ),
          @core.Property::int("fence", nullable=true),
          @core.Property::int("cost", nullable=true),
          @core.Property::int("no", nullable=true),
          @core.Property::string(
            "pin",
            nullable=true,
            sensitivity=@core.FieldSensitivity::Secret,
          ),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("spent", @core.ScalarType::Float)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("job_no"),
          target=@core.BindingTarget::Property(record="Job", property="no"),
          spec=@core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="job_no", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="kind",
                scalar_type=@core.ScalarType::String,
                path="kind",
              ),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("spent"),
          target=@core.BindingTarget::Global("spent"),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(record_name="Job", value_field="cost"),
          ),
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Start",
          action=@core.Action::new("Start", kind=@core.ActionKind::Create),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="run_job",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="job.run",
          state_property=Some("state"),
          trigger_state=Some("queued"),
          on_completed=[
            @core.FieldPatchSpec::new(
              property="state",
              expr=@core.FieldPatchExpr::literal(Json::string("done")),
            ),
            @core.FieldPatchSpec::new(
              property="cost",
              expr=@core.FieldPatchExpr::literal(Json::number(7.0)),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// Everything a transaction here can change.
async fn fhw_state(
  rt : @axiom.ManagedRuntime,
  db : &@driver.DatabaseDriver,
) -> String {
  let job = rt.controller.find_records("Job")
  let spent = @debug.to_string(rt.controller.get_global_value("spent"))
  let entries = rt.outbox.unwrap().list_entries(db)
  let dictionary = db.query(
    "SELECT * FROM \"_RealDictionary_\" ORDER BY \"key\"",
    [],
  )
  "\{@debug.to_string(job)} \{spent} \{@debug.to_string(entries)} \{@debug.to_string(dictionary)}"
}

///|
/// Runs `body` with one job started, on both databases.
async fn fhw_on_both(
  name : String,
  body : async (String, @axiom.ManagedRuntime, &@driver.DatabaseDriver, WtwStop) -> Unit,
) -> Unit {
  wtw_on_both(name, async fn(inner, on) {
    let stop = WtwStop::new()
    let db : &@driver.DatabaseDriver = WtwDriver::{ inner, stop, }
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let rt = @axiom.new_managed_controller(fhw_schema(), db, clock~)
    rt.controller.register_action("Start", async fn(w, _ctx) {
      let job = Map([
        ("id", wtw_text("a")),
        ("kind", wtw_text("k")),
        ("pin", wtw_text("the-pin-of-a")),
      ])
      ignore(w.create_fact("Job", job))
    })
    rt.setup()
    body(on, rt, db, stop)
  })
}

///|
/// Another transaction has made the counter meanwhile, and this one does not see it.
async test "the failure of a write that a sequence handles: the dispatch is run again" {
  fhw_on_both("fhw_sequence", async fn(on, rt, _db, stop) {
    let seed = "DO NOTHING RETURNING \"key\""
    let next = "UPDATE \"_RealDictionary_\""
    stop.finds_nothing.append([seed, next])
    let options = @runtime.DispatchOptions::new(retry_backoff_ms=[0])
    let none = @runtime.InteractionContext::new()
    let attempts = rt.controller.dispatch("Start", none, options~).attempts
    let numbers = rt.controller.find_records("Job").map(r => r.get("no"))
    assert_eq(
      (on, attempts, stop.finds_nothing.length(), numbers),
      (on, 2, 0, [Some(wtw_int(1L))]),
    )
  })
}

///|
async test "the failure of a write that the settling of an external process handles: nothing is left" {
  fhw_on_both("fhw_settle", async fn(on, rt, db, stop) {
    ignore(rt.dispatch("Start", @runtime.InteractionContext::new()))
    let before = fhw_state(rt, db)
    let completed = @async_computations.ExternalProcessOutcome::Completed(
      Map([]),
    )
    let mut at = 0
    let mut running = true
    while running {
      at += 1
      stop.set(at, FailsAfter)
      let settled = try {
        ignore(rt.settle_external_process("run_job", "a", 1L, completed))
        true
      } catch {
        _ => false
      }
      running = stop.seen >= at
      stop.set(0, Refused)
      if running {
        assert_eq((on, at, settled), (on, at, false))
        assert_eq((on, at, fhw_state(rt, db)), (on, at, before))
      }
    }
    // More than reading and writing the job: what is derived of it, too.
    assert_true(at > 5, msg="\{on}: \{at}")
    assert_eq(
      (on, rt.controller.get_global_value("spent")),
      (on, Some(@driver.SqlValue::Float(7.0))),
    )
  })
}

///|
/// The report of a failed message needs nothing but the entry: whichever statement of it fails, it
/// is not made, and never made without what that statement was for.
async test "the failure of a statement of the report of a failed message: the report is not made" {
  let handled : Array[String] = []
  let not_made : Map[String, Int32] = Map([])
  for at in 1..<8 {
    fhw_on_both("fhw_report", async fn(on, rt, db, stop) {
      ignore(rt.dispatch("Start", @runtime.InteractionContext::new()))
      let outbox = rt.outbox.unwrap()
      let entry = outbox.claim_outbox_batch(db, "worker")[0]
      let before = fhw_state(rt, db)
      stop.set(at, FailsAfter)
      let reported = try {
        let outcome = outbox.fail_outbox(
          db,
          entry.id,
          "worker",
          Failure::Failure("no answer"),
        )
        outcome is @async_computations.OutboxFailOutcome::ScheduledRetry(..)
      } catch {
        _ => false
      }
      let stopped = stop.seen >= at
      stop.set(0, Refused)
      let after = outbox.list_entries(db)[0]
      if reported {
        if stopped {
          handled.push(on)
        }
        assert_eq(
          (
            on,
            at,
            after.attempts,
            after.lease_owner,
            after.last_error is Some(_),
          ),
          (on, at, 1, None, true),
        )
      } else {
        assert_eq((on, at, fhw_state(rt, db)), (on, at, before))
        not_made[on] = not_made.get(on).unwrap_or(0) + 1
      }
    })
  }
  assert_eq(handled, [])
  // The entry is read and written: a statement was stopped on both databases.
  assert_true(not_made.get("SQLite").unwrap_or(0) >= 2)
  assert_true(not_made.get("PostgreSQL").unwrap_or(0) >= 2)
}
