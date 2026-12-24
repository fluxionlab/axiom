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
