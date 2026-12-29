///|
/// Phase 4 M-01 / S1.2 PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for
/// `R3-B-04`: `MatchKeyOrBorn` `23505` auto-retry granularity when the same interaction also
/// executes `MatchBorn` on the same entity (both cross-layer Layer 0 `MatchBorn(Item)` ->
/// Layer 1 `MatchKeyOrBorn(Item)`, AND same-layer mixed `MatchBorn(Item)` + `MatchKeyOrBorn(Item)`).

///|
priv enum P4B04Item {
  Witness
}

///|
priv enum P4B04Trigger {
  Witness
}

///|
fn p4b04_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "r3_b04_pg: MatchBorn + MatchKeyOrBorn same-entity cross-layer & same-layer 23505 retry granularity" {
  @driver.with_isolated_pg_db("p4b04_kob_retry", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_i, _ent_i, (i_kind, i_hits)) = @ontology.define_entity(
      P4B04Item::Witness,
      "p4b04_item",
      fn(m) { (m.fact_string("kind"), m.registered_int("hits")) },
    )
    let (auth_t, ent_t, t_kob_id) = @ontology.define_entity(
      P4B04Trigger::Witness,
      "p4b04_trig",
      fn(m) { m.fact_string("kob_id") },
    )

    // Cross-layer: Layer 0 `MatchBorn(Item, birth_id)` + `MatchBorn(Trigger, trig_id)`
    // -> Layer 1 `on_born(Trigger)` runs `MatchKeyOrBorn(Item, cause.kob_id)`
    let b_cross_l0 = auth_i.export_birth(
      "b_cross_l0",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_i,
          i_kind,
          @ontology.Expr::LitString("l0_born"),
        ),
        @ontology.birth_set(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let b_trig_l0 = auth_t.export_birth(
      "b_trig_l0",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_kob_id, @ontology.Expr::Param("kob_id")),
      ]),
    )
    let kob_cross_l1 = auth_i.export_birth(
      "kob_cross_l1",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_i, i_kind, @ontology.Expr::LitString("kob")),
          @ontology.birth_set(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_add(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    )
    let rule_l1_kob = @ontology.bind_birth_on_born(
      "r_l1_kob",
      ent_t,
      kob_cross_l1,
      id_expr=@ontology.cause_field_expr(t_kob_id),
    )

    // Same-layer mixed: Layer 0 simultaneously runs `MatchBorn(Item, birth_id)` AND `MatchKeyOrBorn(Item, kob_id)`
    let b_same_l0 = auth_i.export_birth(
      "b_same_l0",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_i,
          i_kind,
          @ontology.Expr::LitString("same_born"),
        ),
        @ontology.birth_set(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let kob_same_l0 = auth_i.export_birth(
      "kob_same_l0",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(
            auth_i,
            i_kind,
            @ontology.Expr::LitString("same_kob"),
          ),
          @ontology.birth_set(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_add(auth_i, i_hits, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p4b04_mod",
        entities=[auth_i.build_spec(), auth_t.build_spec()],
        cascade_rules=[rule_l1_kob],
        interactions=[
          @ontology.InteractionDecl::new(
            "cross_layer_born_then_kob",
            params=[
              p4b04_param("birth_id", @ontology.ColumnValueType::Text),
              p4b04_param("trig_id", @ontology.ColumnValueType::Text),
              p4b04_param("kob_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_cross_l0",
                b_cross_l0,
                id_expr=@ontology.Expr::Param("birth_id"),
              ),
              @ontology.bind_birth_action(
                "ac_trig_l0",
                b_trig_l0,
                id_expr=@ontology.Expr::Param("trig_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "same_layer_born_and_kob",
            params=[
              p4b04_param("birth_id", @ontology.ColumnValueType::Text),
              p4b04_param("kob_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_same_b",
                b_same_l0,
                id_expr=@ontology.Expr::Param("birth_id"),
                order=Some(@ontology.OrderSpec::ConstOrder(1)),
              ),
              @ontology.bind_birth_action(
                "ac_same_k",
                kob_same_l0,
                id_expr=@ontology.Expr::Param("kob_id"),
                order=Some(@ontology.OrderSpec::ConstOrder(2)),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=16)

    // Helper: deterministically forces a real PostgreSQL 18 `23505` PK collision on `race_kob_id`
    // by inserting `race_kob_id` inside an open transaction `tx_blk`, waiting until the concurrent
    // `dispatch` blocks on `tx_blk`'s XID (`wait_event = 'transactionid'`), then committing `tx_blk`.
    async fn run_deterministic_23505_race(
      race_kob_id : String,
      dispatch_fn : async () -> @engine.DispatchResult,
    ) -> @engine.DispatchResult {
      let tx_blk = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let _ = tx_blk.execute(
        "INSERT INTO \"p4b04_item\" (\"id\", \"kind\", \"hits\") VALUES ($1::text, 'pre_racer', 10)",
        [@driver.SqlValue::Text(race_kob_id)],
      )
      let res_ref : Ref[@engine.DispatchResult?] = { val: None, }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() { res_ref.val = Some(dispatch_fn()) })
        group.spawn_bg(async fn() {
          // Wait until the engine transaction blocks on `tx_blk`'s XID during `INSERT`
          for _iter = 0; _iter < 200; _iter = _iter + 1 {
            let wrows = pg.query(
              "SELECT COUNT(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event = 'transactionid'",
              [],
            )
            match wrows[0].get_at(0) {
              Some(@driver.SqlValue::Int(c)) if c > 0L => break
              _ => ()
            }
          }
          pg.commit(tx_blk)
        })
      })
      match res_ref.val {
        Some(r) => r
        None => fail("dispatch did not produce result")
      }
    }

    // 1. Cross-layer deterministic `23505` race: Layer 0 `MatchBorn(Item, cb_det)` -> Layer 1 `MatchKeyOrBorn(Item, cross_kob_det)`
    let res_cross = run_deterministic_23505_race("cross_kob_det", async fn() {
      eng.dispatch(
        "cross_layer_born_then_kob",
        input=@engine.DispatchInput::new(
          params=Map([
            ("birth_id", @driver.SqlValue::Text("cb_det")),
            ("trig_id", @driver.SqlValue::Text("tr_det")),
            ("kob_id", @driver.SqlValue::Text("cross_kob_det")),
          ]),
        ),
      )
    })
    assert_true(res_cross.attempts >= 2)
    let cross_row = pg.query(
      "SELECT \"hits\" FROM \"p4b04_item\" WHERE \"id\" = 'cross_kob_det'",
      [],
    )
    assert_eq(cross_row.length(), 1)
    assert_eq(cross_row[0].get_at(0), Some(@driver.SqlValue::Int(11L)))

    // 2. Same-layer mixed `MatchBorn(Item, sb_det)` + `MatchKeyOrBorn(Item, same_kob_det)` deterministic `23505` race
    let res_same = run_deterministic_23505_race("same_kob_det", async fn() {
      eng.dispatch(
        "same_layer_born_and_kob",
        input=@engine.DispatchInput::new(
          params=Map([
            ("birth_id", @driver.SqlValue::Text("sb_det")),
            ("kob_id", @driver.SqlValue::Text("same_kob_det")),
          ]),
        ),
      )
    })
    assert_true(res_same.attempts >= 2)
    let same_row = pg.query(
      "SELECT \"hits\" FROM \"p4b04_item\" WHERE \"id\" = 'same_kob_det'",
      [],
    )
    assert_eq(same_row.length(), 1)
    assert_eq(same_row[0].get_at(0), Some(@driver.SqlValue::Int(11L)))

    // 3. Colliding the `MatchBorn` row (`birth_id = "sb_det"` already exists) MUST STILL immediately refuse
    //    with `DUPLICATE_PRIMARY_KEY:p4b04_item` (must NOT spuriously retry pure `MatchBorn`!).
    let mut saw_dup_pk = false
    try {
      let _ = eng.dispatch(
        "same_layer_born_and_kob",
        input=@engine.DispatchInput::new(
          params=Map([
            ("birth_id", @driver.SqlValue::Text("sb_det")),
            ("kob_id", @driver.SqlValue::Text("same_kob_fresh_after_dup")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="DUPLICATE_PRIMARY_KEY:p4b04_item") =>
        saw_dup_pk = true
      other => fail("expected DUPLICATE_PRIMARY_KEY:p4b04_item, got \{other}")
    }
    assert_true(saw_dup_pk)
  })
}
