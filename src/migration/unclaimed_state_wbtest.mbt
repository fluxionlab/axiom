// The state in the database under the id of a computation the previous version
// of the schema does not declare may be an application's: a migration neither
// deletes it nor gives it to the computation without an operator's decision.

///|
async test "state under the id of a computation declared for the first time stops the migration before it begins" {
  let targets : Array[(String, @core.BindingTarget, @core.ComputationSpec)] = [
    ("entry", Global("g1"), crp_own()),
    ("column", Property(record="H1", property="a"), crp_own()),
    ("columns", Properties(record="H1", properties=["a", "b"]), crp_own()),
    ("machine", Property(record="H1", property="stage"), crp_machine()),
    ("entity", Entity("E1"), crp_own()),
    ("links", Relation("L1"), crp_own()),
    ("rows", Entity("E1"), crp_rows_of_src()),
  ]
  for case in targets {
    let (what, target, spec) = case
    iskm_on_both("unclaimed_state", async fn(driver) {
      let engine = MigrationEngine::new()
      let _ = engine.setup(
        crp_controller(driver, []),
        options=SetupMigrationOptions::install(),
      )
      for slot in crp_kinds {
        let _ = iskm_plant(driver, "t", slot)
      }
      let planted = crp_planted_keys(driver)
      let ctrl = crp_controller(driver, [crp_bind("t", target, spec)])
      for decision in [ComputationDecisionKind::StateOnly, Changed] {
        for batch_size in rwa_batch_sizes {
          let outcome = crp_migrate(
            engine,
            ctrl,
            batch_size?,
            decided=Map([("t", decision)]),
          )
          assert_eq(
            (what, crp_planted_keys(driver).length(), outcome == "ok"),
            (what, planted.length(), false),
          )
          // Some targets cannot be approved as state only for another reason.
          if decision is Changed {
            assert_true(outcome.contains("unclaimed-computation-state:t"))
          }
        }
      }
      assert_true(load_latest_migration_run(driver) is None)
    })
  }
}

///|
async test "a computation that is removed takes its state with it, and starts anew when it comes back" {
  let target = @core.BindingTarget::Global("g1")
  for batch_size in rwa_batch_sizes {
    iskm_on_both("removed_state", async fn(driver) {
      let engine = MigrationEngine::new()
      let with_it = () => {
        crp_controller(driver, [crp_bind("t", target, crp_own())])
      }
      let _ = engine.setup(with_it(), options=SetupMigrationOptions::install())
      let kept = [iskm_plant(driver, "other", Application(name="n"))]
      for slot in crp_kinds {
        let key = iskm_plant(driver, "t", slot)
        // The counters of a sequence are kept under its name.
        if slot is SequenceCounter(..) {
          kept.push(key)
        }
      }
      kept.sort()
      assert_eq(
        crp_migrate(engine, crp_controller(driver, []), batch_size?),
        "ok",
      )
      assert_eq(crp_planted_keys(driver), kept)
      assert_eq(crp_migrate(engine, with_it(), batch_size?), "ok")
      assert_eq(crp_planted_keys(driver), kept)
    })
  }
}

///|
/// `t` makes the rows of `E1` by `spec` from two sources, a version comes that
/// does not declare it, and the state it kept is still there, as where the
/// earlier version had it registered and not declared.
async fn ucs_made_undeclared(
  driver : &@driver.DatabaseDriver,
  spec : @core.ComputationSpec,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let e1 = @core.BindingTarget::Entity("E1")
  let rows = crp_row(e1, false, false)
  let made = crp_controller(driver, [crp_bind("t", e1, spec)], rows~)
  let _ = engine.setup(made, options=SetupMigrationOptions::install())
  crp_add_sources(made)
  let kept = driver.query(
    "SELECT \"key\", \"value_text\" FROM \"_RealDictionary_\" WHERE \"value_text\" IS NOT NULL",
    [],
  )
  assert_eq(crp_migrate(engine, crp_controller(driver, [])), "ok")
  assert_eq(iskm_state_keys(driver), [])
  for row in kept {
    iskm_store_row(
      driver,
      row.get("key").bind(@driver.SqlValue::as_text).unwrap(),
      "value_text",
      row.get("value_text").unwrap(),
    )
  }
  assert_true(kept.length() >= 3)
}

///|
/// Declares `t` again by `spec`, the rows of `E1` staying if `stay`.
async fn ucs_declare(
  ctrl : @runtime.Controller,
  unclaimed : UnclaimedStateDecision,
  stay : Bool,
  batch_size? : Int32,
) -> String {
  let engine = MigrationEngine::new()
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let decisions = exec_test_build_decisions(
        diff,
        comp_overrides=Map([("t", if stay { StateOnly } else { Changed })]),
        unclaimed~,
      )
      .filter(d => !(stay && d is DestructiveScope(..)))
      .map(d => {
        match d {
          ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
            ..
          ) if stay =>
            MigrationDecision::ComputationTakeover(
              data_context~,
              computation_id~,
              target_type~,
              old_data_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
              expected_existing_count~,
              expected_host_count~,
              destructive_scope_ref~,
              reason~,
            )
          _ => d
        }
      })
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff, decisions)),
        batch_size~,
      ),
    )
    "ok"
  } catch {
    e => @debug.to_string(e)
  }
}

///|
async test "a projection goes on with rows that stay only together with the state that says whose they are" {
  let e1 = @core.BindingTarget::Entity("E1")
  for batch_size in rwa_batch_sizes {
    iskm_on_both("ucs_projection", async fn(driver) {
      ucs_made_undeclared(driver, crp_keyed(e1))
      let ctrl = crp_controller(
        driver,
        [crp_bind("t", e1, crp_keyed(e1))],
        rows=crp_row(e1, false, false),
      )
      let state = iskm_state_keys(driver)
      let refused = ucs_declare(ctrl, Discard, true, batch_size?)
      assert_eq(
        (refused.contains("without the state of the projection"), refused),
        (true, refused),
      )
      assert_eq(iskm_state_keys(driver), state)
      assert_eq(ucs_declare(ctrl, Keep, true, batch_size?), "ok")
      assert_eq(crp_contents(driver, ctrl, e1), ["s1", "s2"])
      assert_eq(iskm_state_keys(driver), state)
      crp_add_source(ctrl, "s3")
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact("Src", @storage.MatchExp::Eq("id", Text("s1")))
      assert_eq(crp_contents(driver, ctrl, e1), ["s2", "s3"])
    })
  }
}

///|
async test "a Transform does not take state that was there for the account of its rows" {
  let e1 = @core.BindingTarget::Entity("E1")
  let e2 = @core.BindingTarget::Entity("E2")
  for batch_size in rwa_batch_sizes {
    // On the record the rows are in, and on one that has none.
    for target in [e1, e2] {
      iskm_on_both("ucs_transform", async fn(driver) {
        ucs_made_undeclared(driver, crp_rows_of_src())
        let ctrl = crp_controller(
          driver,
          [crp_bind("t", target, crp_rows_of_src())],
          rows=crp_row(target, true, false),
        )
        let state = iskm_state_keys(driver)
        let refused = ucs_declare(ctrl, Keep, false, batch_size?)
        assert_eq(
          (refused.contains("the account of the rows it made"), refused),
          (true, refused),
        )
        assert_eq(iskm_state_keys(driver), state)
        assert_eq(ucs_declare(ctrl, Discard, false, batch_size?), "ok")
        assert_eq(crp_contents(driver, ctrl, target), ["s1", "s2"])
      })
    }
  }
}
