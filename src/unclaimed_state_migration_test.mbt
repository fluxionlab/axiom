// State that is in the database under the id of a computation when a version of
// the schema first declares it: the operator says whether the computation goes
// on from it. An application may have kept it there under a name it chose.

///|
/// `Row` has three rows once installed. The computation `t`, if there is one,
/// counts how often it was asked for a value, in state of its own, and answers
/// with the count. While it is `broken` it fails.
fn ucs_controller(
  driver : &@driver.DatabaseDriver,
  target : @core.BindingTarget?,
  broken~ : Ref[Bool] = Ref(false),
) -> @runtime.Controller raise Error {
  let properties = [@core.Property::int("v", nullable=true)]
  if target is Some(Property(..)) {
    properties.push(@core.Property::int("n", nullable=true))
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ucs",
      entities=[
        @core.Entity::new("Row", properties~),
        @core.Entity::new("Made", properties=[
          @core.Property::string("name", nullable=true),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      computation_bindings=match target {
        None => []
        Some(target) =>
          [
            @core.ComputationBinding::new(
              id=Some("t"),
              target~,
              spec=Custom(
                @core.CustomComputationSpec::new(name="count", data_deps=[
                  @core.DataDepSpec::new(
                    "rows",
                    RecordDep(
                      record_name="Row",
                      attribute_query=["v"],
                      match_exp=None,
                    ),
                  ),
                ]),
              ),
            ),
          ]
      },
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "count",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((ctx, _host, _deps) => {
        if broken.val {
          raise ComputationFailed(computation="t", message="broken")
        }
        let count = ctx.atomic_increment_internal_state(
          Application(name="n"),
          css_int(1L),
        )
        if target is Some(Entity(_)) {
          Skip
        } else {
          Value(count)
        }
      }),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
/// Installs the version without `t`, where an application has counted to 2
/// under the name `t` and waits for a timer.
async fn ucs_installed(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let ctrl = ucs_controller(driver, None)
  @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl)
  let _ = @migration.MigrationEngine::new().setup(
    ctrl,
    options=@migration.SetupMigrationOptions::install(),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["r1", "r2", "r3"] {
    let _ = writer.create_fact("Row", Map([("id", css_text(id))]))
  }
  let _ = writer.create_fact("Made", Map([("id", css_text("m1"))]))
  let d = driver.dialect()
  let _ = driver.execute(
    "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"value_int\") VALUES (\{d.placeholder(1)}, 'int', 2)",
    [Text(@storage.internal_state_key("t", Application(name="n")))],
  )
  let timer = @storage.ComputationTimer::{
    computation_id: "t",
    name: None,
    host_id: Some("r1"),
  }
  let _ = driver.execute(
    "INSERT INTO \"_ScheduledTrigger_\" (\"trigger_key\", \"trigger_kind\", \"spec_name\", \"host_entity\", \"record_id\", \"generation_fence\", \"due_at_ms\", \"payload_json\", \"status\", \"attempts\", \"created_at_ms\", \"updated_at_ms\") VALUES (\{d.placeholder(1)}, 'realtime', 't', 'Row', 'r1', 0, 1000, '{}', 'pending', 0, 1, 1)",
    [Text(timer.key())],
  )
}

///|
/// The count that is kept, and how many timers wait.
async fn ucs_left(
  driver : &@driver.DatabaseDriver,
) -> (@driver.SqlValue?, Int32) raise Error {
  let d = driver.dialect()
  let rows = driver.query(
    "SELECT \"value_int\" FROM \"_RealDictionary_\" WHERE \"key\" = \{d.placeholder(1)}",
    [Text(@storage.internal_state_key("t", Application(name="n")))],
  )
  (
    if rows.is_empty() {
      None
    } else {
      rows[0].get("value_int")
    },
    ctm_waiting(driver).length(),
  )
}

///|
/// The difference to `ctrl`, approved with `state` for the state found under
/// the id of `t`, and `computation` for `t`; what there is of rows stays.
async fn ucs_approved(
  ctrl : @runtime.Controller,
  state : @migration.UnclaimedStateDecision,
  computation : @migration.ComputationDecisionKind,
) -> @migration.MigrationDiff raise Error {
  let diff = @migration.MigrationEngine::new().generate_migration_diff(ctrl)
  let asked = []
  let decisions : Array[@migration.MigrationDecision] = []
  for requirement in diff.required_decisions {
    match requirement {
      Computation(id~, data_context~, reason~, ..) =>
        decisions.push(
          Computation(id~, data_context~, decision=computation, reason~),
        )
      UnclaimedComputationState(
        computation_id~,
        data_context~,
        entries~,
        reason~,
      ) => {
        asked.push((computation_id, entries))
        decisions.push(
          UnclaimedComputationState(
            computation_id~,
            data_context~,
            decision=state,
            reason~,
          ),
        )
      }
      ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
        ..
      ) =>
        decisions.push(
          ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy="takeover-preserve-existing",
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
          ),
        )
      DestructiveScope(..) => ()
      other => fail(@debug.to_string(other))
    }
  }
  // The count and the timer.
  assert_eq(asked, [("t", 2)])
  @migration.approve_migration_diff(diff, decisions)
}

///|
/// The values `t` has given the rows, in order.
async fn ucs_values(
  ctrl : @runtime.Controller,
) -> Array[@driver.SqlValue?] raise Error {
  let values = ctrl.find_records("Row").map(row => row.get("n"))
  values.sort_by((a, b) => @debug.to_string(a).compare(@debug.to_string(b)))
  values
}

///|
async test "a computation goes on from the state found under its id, or starts without, as is decided" {
  for batch_size in ctm_batch_sizes {
    for keep in [true, false] {
      let state : @migration.UnclaimedStateDecision = if keep {
        Keep
      } else {
        Discard
      }
      let before = if keep { 2L } else { 0L }
      let timers = if keep { 1 } else { 0 }
      // Rebuilt: a value for each row, or the one of the entry.
      for
        case in (
          [(Property(record="Row", property="n"), 3L), (Global("total"), 1L)] :
          Array[(@core.BindingTarget, Int64)]) {
        let (target, asked) = case
        css_on_both("ucs_rebuilt", async fn(driver) {
          ucs_installed(driver)
          let ctrl = ucs_controller(driver, Some(target))
          let _ = @migration.MigrationEngine::new().migrate(
            ctrl,
            options=@migration.MigrationOptions::new(
              approved_diff=Some(ucs_approved(ctrl, state, Changed)),
              batch_size~,
            ),
          )
          assert_eq(ucs_left(driver), (Some(css_int(before + asked)), timers))
          if target is Property(..) {
            assert_eq(ucs_values(ctrl), [
              Some(css_int(before + 1L)),
              Some(css_int(before + 2L)),
              Some(css_int(before + 3L)),
            ])
          }
        })
      }
      // Declared for rows that are there and stay, with nothing rebuilt.
      css_on_both("ucs_rows", async fn(driver) {
        ucs_installed(driver)
        let ctrl = ucs_controller(driver, Some(Entity("Made")))
        let _ = @migration.MigrationEngine::new().migrate(
          ctrl,
          options=@migration.MigrationOptions::new(
            approved_diff=Some(ucs_approved(ctrl, state, StateOnly)),
            batch_size~,
          ),
        )
        assert_eq(
          (ucs_left(driver), ctrl.find_records("Made").map(row => row.id())),
          ((if keep { Some(css_int(2L)) } else { None }, timers), [Some("m1")]),
        )
      })
    }
  }
}

///|
async test "a migration interrupted after it dealt with state found under an id goes on with the decision it had" {
  // Before anything is counted, and after some was.
  for before_any in [true, false] {
    for keep in [true, false] {
      css_on_both("ucs_resumed", async fn(driver) {
        ucs_installed(driver)
        let broken = Ref(before_any)
        let ctrl = ucs_controller(
          driver,
          Some(Property(record="Row", property="n")),
          broken~,
        )
        let approved = ucs_approved(
          ctrl,
          if keep {
            Keep
          } else {
            Discard
          },
          Changed,
        )
        let migrate = async fn(
          fault_injector : @migration.MigrationFaultInjector?,
        ) -> String {
          css_outcome(() => {
            let _ = @migration.MigrationEngine::new().migrate(
              ctrl,
              options=@migration.MigrationOptions::new(
                approved_diff=Some(approved),
                batch_size=Some(1),
                fault_injector~,
              ),
            )
          })
        }
        assert_true(
          migrate(
            Some(
              @migration.MigrationFaultInjector::at_recompute_batch(
                batch_index=1,
              ),
            ),
          ) !=
          "accepted",
        )
        assert_eq(
          ucs_left(driver).0,
          match (before_any, keep) {
            (true, true) => Some(css_int(2L))
            (true, false) => None
            (false, true) => Some(css_int(3L))
            (false, false) => Some(css_int(1L))
          },
        )
        broken.val = false
        assert_eq(migrate(None), "accepted")
        let before = if keep { 2L } else { 0L }
        assert_eq(ucs_values(ctrl), [
          Some(css_int(before + 1L)),
          Some(css_int(before + 2L)),
          Some(css_int(before + 3L)),
        ])
        assert_eq(
          ucs_left(driver),
          (Some(css_int(before + 3L)), if keep { 1 } else { 0 }),
        )
      })
    }
  }
}
