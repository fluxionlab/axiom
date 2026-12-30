///|
/// Phase 4 M-01 / S1.2 PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for:
/// - `R3-A-02`: `fold.mbt:build_runtime_decl` includes `(target_ent, "id")` in `all_w_cols`/`f_cols`
///   for `pure_born || key_or_born` so ordered `MatchBorn("x1") -> MatchKeyOrBorn("x1")` with
///   disjoint columns observes the born row and takes `on_existing`.
/// - `R3-B-02`: Mode D same-layer ordered `Delete -> MatchKeyOrBorn / MatchBorn` classifies the
///   recreated row as `net_deletes + net_births` (NOT `net_updates`), leaving zero stale columns,
///   preserving `created_ids_by_ent` & `touched_ids_by_ent`, refreshing `SameRowScalar`, firing
///   born outbox, scrubbing old `_Change_` PII, and terminating old active EP attempts.
/// - `R3-B-03`: `Expr::LitInt(Int64::min_value)` (`-9223372036854775808L`) compiles as `'...'::bigint`
///   without PG `22003` overflow in Mode C & Mode D.
/// - `R3-B-05`: Mode D `Expr::JsonObject` preserves trailing zeros in nested JSON numbers (`10.50`)
///   matching Mode C `jsonb_build_object`.

///|
priv enum P4A02Row {
  Witness
}

///|
priv enum P4B02Rec {
  Witness
}

///|
priv enum P4B03Num {
  Witness
}

///|
priv enum P4B05Doc {
  Witness
}

///|
fn p4s12_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "r3_a02_pg: ordered MatchBorn then MatchKeyOrBorn with disjoint cols takes on_existing" {
  @driver.with_isolated_pg_db("p4a02_born_kob", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth, _ent, (c_a, c_b)) = @ontology.define_entity(
      P4A02Row::Witness,
      "p4a02_row",
      fn(m) {
        (
          m.registered_string("col_a", nullable=true),
          m.registered_string("col_b", nullable=true),
        )
      },
    )
    let b_first = auth.export_birth(
      "b_first",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth, c_a, @ontology.Expr::LitString("born_a")),
      ]),
    )
    let kob_second = auth.export_birth(
      "kob_second",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(
            auth,
            c_b,
            @ontology.Expr::LitString("WRONG_ON_BORN"),
          ),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_set(
            auth,
            c_b,
            @ontology.Expr::LitString("OK_ON_EXISTING"),
          ),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p4a02_mod", entities=[auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "born_then_kob_disjoint",
          params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "ac_1",
              b_first,
              id_expr=@ontology.Expr::Param("id"),
              order=Some(@ontology.OrderSpec::ConstOrder(1)),
            ),
            @ontology.bind_birth_action(
              "ac_2",
              kob_second,
              id_expr=@ontology.Expr::Param("id"),
              order=Some(@ontology.OrderSpec::ConstOrder(2)),
            ),
          ],
        ),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "born_then_kob_disjoint",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("x1"))]),
      ),
    )
    let rows = pg.query(
      "SELECT \"col_a\", \"col_b\" FROM \"p4a02_row\" WHERE \"id\" = 'x1'",
      [],
    )
    assert_eq(rows.length(), 1)
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Text("born_a")))
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Text("OK_ON_EXISTING")))
  })
}

///|
async test "r3_b02_pg: Mode D same-layer Delete then MatchKeyOrBorn or MatchBorn emits net_deletes plus net_births" {
  @driver.with_isolated_pg_db("p4b02_del_reborn", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth, _ent, (c_st, c_fence, c_old, c_new, c_tag_derived)) = @ontology.define_entity(
      P4B02Rec::Witness,
      "p4b02_rec",
      fn(m) {
        let st = m.state_col("state", states=["active", "reborn"], initial_states=[
          "active", "reborn",
        ])
        let f = m.registered_int("attempt_fence")
        let old_c = m.registered_string("old_col", nullable=true)
        let new_c = m.registered_string("new_col", nullable=true)
        let der = m.derived_string("derived_tag", nullable=true)
        (st, f, old_c, new_c, der)
      },
    )
    let d_tag = auth.define_derived(
      c_tag_derived,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::LitString("tag:"),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(c_new),
            @ontology.Expr::LitString("none"),
          ),
        ),
      ),
    )

    let b_init = auth.export_birth(
      "b_init",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth, c_st, "active"),
        @ontology.birth_set(auth, c_fence, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth, c_old, @ontology.Expr::LitString("stale_val")),
        @ontology.birth_set(auth, c_new, @ontology.Expr::LitString("init_new")),
      ]),
    )
    let tr_del = auth.export_transition(
      "tr_del",
      body=@ontology.delete_stmt(auth),
    )
    let kob_recreate = auth.export_birth(
      "kob_recreate",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_state(auth, c_st, "reborn"),
          @ontology.birth_set(auth, c_fence, @ontology.Expr::LitInt(0L)),
          @ontology.birth_set(
            auth,
            c_new,
            @ontology.Expr::LitString("fresh_kob"),
          ),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_set(
            auth,
            c_new,
            @ontology.Expr::LitString("WRONG_EXISTING"),
          ),
        ]),
      ),
    )
    let born_recreate = auth.export_birth(
      "born_recreate",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth, c_st, "reborn"),
        @ontology.birth_set(auth, c_fence, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(
          auth,
          c_new,
          @ontology.Expr::LitString("fresh_born"),
        ),
      ]),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p4b02_mod",
        entities=[auth.build_spec(record_changes=true, derived=[d_tag])],
        interactions=[
          @ontology.InteractionDecl::new(
            "init_rec",
            params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ac_init",
                b_init,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "del_then_kob",
            params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ac_del",
                tr_del,
                match_spec=match_id,
                order=Some(@ontology.OrderSpec::ConstOrder(1)),
              ),
              @ontology.bind_birth_action(
                "ac_kob",
                kob_recreate,
                id_expr=@ontology.Expr::Param("id"),
                order=Some(@ontology.OrderSpec::ConstOrder(2)),
              ),
            ],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4b02_rec"),
          ),
          @ontology.InteractionDecl::new(
            "del_then_born",
            params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ac_del2",
                tr_del,
                match_spec=match_id,
                order=Some(@ontology.OrderSpec::ConstOrder(1)),
              ),
              @ontology.bind_birth_action(
                "ac_born2",
                born_recreate,
                id_expr=@ontology.Expr::Param("id"),
                order=Some(@ontology.OrderSpec::ConstOrder(2)),
              ),
            ],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4b02_rec"),
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_born",
            topic="rec.born",
            source_entity="p4b02_rec",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(c_new)],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_active",
            host_entity="p4b02_rec",
            trigger_on_born=true,
            trigger_state=Some("active"),
            input_cols=[@ontology.project_field(c_new)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            timeout_ms=10000L,
            max_attempts=3,
            active_states=["active"],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // Case 1: Delete -> MatchKeyOrBorn
    let _ = eng.dispatch(
      "init_rec",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r1"))]),
        now_ms=1000L,
      ),
    )
    let res_kob = eng.dispatch(
      "del_then_kob",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r1"))]),
        now_ms=2000L,
      ),
    )
    assert_eq(
      res_kob.outcome,
      @engine.DispatchOutcome::CreatedIds(
        entity="p4b02_rec",
        ids=ReadOnlyArray::from_array(["r1"]),
      ),
    )
    let r1 = pg.query(
      "SELECT \"state\", \"old_col\", \"new_col\", \"derived_tag\", \"_version\" FROM \"p4b02_rec\" WHERE \"id\" = 'r1'",
      [],
    )
    assert_eq(r1.length(), 1)
    assert_eq(r1[0].get_at(0), Some(@driver.SqlValue::Text("reborn")))
    // CRITICAL: `old_col` MUST be NULL (old row was deleted, NOT updated!)
    assert_eq(r1[0].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(r1[0].get_at(2), Some(@driver.SqlValue::Text("fresh_kob")))
    assert_eq(r1[0].get_at(3), Some(@driver.SqlValue::Text("tag:fresh_kob")))
    assert_eq(r1[0].get_at(4), Some(@driver.SqlValue::Int(1L)))

    // Old EP attempt on `r1` (fence 1) must be terminated as `host_deleted`, AND
    // reborn `r1` (`trigger_on_born=true`) must arm a fresh pending attempt at fence 2 (#71).
    let ep_r1 = pg.query(
      "SELECT \"attempt_fence\", \"status\", \"settled_outcome\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'p4b02_rec' AND \"host_id\" = 'r1' ORDER BY \"attempt_fence\" ASC",
      [],
    )
    assert_eq(ep_r1.length(), 2)
    assert_eq(ep_r1[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(ep_r1[0].get_at(1), Some(@driver.SqlValue::Text("settled")))
    assert_eq(ep_r1[0].get_at(2), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(ep_r1[1].get_at(0), Some(@driver.SqlValue::Int(2L)))
    assert_eq(ep_r1[1].get_at(1), Some(@driver.SqlValue::Text("pending")))
    assert_eq(ep_r1[1].get_at(2), Some(@driver.SqlValue::Null))

    // Outbox `ob_born` must have fired BOTH on initial birth AND on reborn birth (`count == 2`)
    let ob_r1 = pg.query(
      "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"source_entity\" = 'p4b02_rec' AND \"source_row_id\" = 'r1'",
      [],
    )
    assert_eq(ob_r1[0].get_at(0), Some(@driver.SqlValue::Int(2L)))

    // Case 2: Delete -> MatchBorn
    let _ = eng.dispatch(
      "init_rec",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r2"))]),
        now_ms=3000L,
      ),
    )
    let res_born = eng.dispatch(
      "del_then_born",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r2"))]),
        now_ms=4000L,
      ),
    )
    assert_eq(
      res_born.outcome,
      @engine.DispatchOutcome::CreatedIds(
        entity="p4b02_rec",
        ids=ReadOnlyArray::from_array(["r2"]),
      ),
    )
    let r2 = pg.query(
      "SELECT \"state\", \"old_col\", \"new_col\", \"derived_tag\", \"_version\" FROM \"p4b02_rec\" WHERE \"id\" = 'r2'",
      [],
    )
    assert_eq(r2.length(), 1)
    assert_eq(r2[0].get_at(0), Some(@driver.SqlValue::Text("reborn")))
    assert_eq(r2[0].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(r2[0].get_at(2), Some(@driver.SqlValue::Text("fresh_born")))
    assert_eq(r2[0].get_at(3), Some(@driver.SqlValue::Text("tag:fresh_born")))
    assert_eq(r2[0].get_at(4), Some(@driver.SqlValue::Int(1L)))
  })
}

///|
async test "r3_b03_pg: Expr::LitInt Int64::min_value works identically in Mode C and Mode D" {
  @driver.with_isolated_pg_db("p4b03_min_int64", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let min_i64 : Int64 = -9223372036854775808L
    let (auth, _ent, c_v) = @ontology.define_entity(
      P4B03Num::Witness,
      "p4b03_num",
      fn(m) { m.registered_int("v") },
    )
    let b_init = auth.export_birth(
      "b_init",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth, c_v, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let tr_set_min_c = auth.export_transition(
      "tr_set_min_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth, c_v, @ontology.Expr::LitInt(min_i64)),
      ]),
    )
    let tr_set_min_d = auth.export_transition(
      "tr_set_min_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("ok"),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth, c_v, @ontology.Expr::LitInt(min_i64)),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="NO",
          branch_ordinal=0,
        ),
      ),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p4b03_mod", entities=[auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "init",
          params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "ac_init",
              b_init,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "set_min_mode_c",
          params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("au_c", tr_set_min_c, match_spec=match_id),
          ],
        ),
        @ontology.InteractionDecl::new(
          "set_min_mode_d",
          params=[
            p4s12_param("id", @ontology.ColumnValueType::Text),
            p4s12_param("ok", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_action("au_d", tr_set_min_d, match_spec=match_id),
          ],
        ),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "init",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("mc"))]),
      ),
    )
    let _ = eng.dispatch(
      "init",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("md"))]),
      ),
    )
    let _ = eng.dispatch(
      "set_min_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("mc"))]),
      ),
    )
    let _ = eng.dispatch(
      "set_min_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("md")),
          ("ok", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let rows = pg.query(
      "SELECT \"id\", \"v\" FROM \"p4b03_num\" ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(rows.length(), 2)
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Int(min_i64)))
    assert_eq(rows[1].get_at(1), Some(@driver.SqlValue::Int(min_i64)))
  })
}

///|
async test "r3_b05_pg: Mode D JsonObject preserves nested JSON trailing zeros matching Mode C" {
  @driver.with_isolated_pg_db("p4b05_json_zeros", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth, _ent, (c_raw, c_wrapped)) = @ontology.define_entity(
      P4B05Doc::Witness,
      "p4b05_doc",
      fn(m) {
        (
          m.registered_json("raw_j"),
          m.registered_json("wrapped_j", nullable=true),
        )
      },
    )
    let b_init = auth.export_birth(
      "b_init",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth, c_raw, @ontology.Expr::Param("raw_j")),
      ]),
    )
    let tr_wrap_c = auth.export_transition(
      "tr_wrap_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_wrapped,
          @ontology.Expr::JsonObject(fields=[("a", @ontology.field_expr(c_raw))]),
        ),
      ]),
    )
    let tr_wrap_d = auth.export_transition(
      "tr_wrap_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("ok"),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth,
            c_wrapped,
            @ontology.Expr::JsonObject(fields=[
              ("a", @ontology.field_expr(c_raw)),
            ]),
          ),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="NO",
          branch_ordinal=0,
        ),
      ),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p4b05_mod", entities=[auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "init",
          params=[
            p4s12_param("id", @ontology.ColumnValueType::Text),
            p4s12_param("raw_j", @ontology.ColumnValueType::Json),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ac_init",
              b_init,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "wrap_mode_c",
          params=[p4s12_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("au_c", tr_wrap_c, match_spec=match_id),
          ],
        ),
        @ontology.InteractionDecl::new(
          "wrap_mode_d",
          params=[
            p4s12_param("id", @ontology.ColumnValueType::Text),
            p4s12_param("ok", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_action("au_d", tr_wrap_d, match_spec=match_id),
          ],
        ),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let input_json = "{\"d\": 10.50}"
    let _ = eng.dispatch(
      "init",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("mc")),
          ("raw_j", @driver.SqlValue::Text(input_json)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "init",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("md")),
          ("raw_j", @driver.SqlValue::Text(input_json)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "wrap_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("mc"))]),
      ),
    )
    let _ = eng.dispatch(
      "wrap_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("md")),
          ("ok", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let rows = pg.query(
      "SELECT \"id\", \"wrapped_j\"::text FROM \"p4b05_doc\" ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(rows.length(), 2)
    let mc_txt = match rows[0].get_at(1) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected text for mc")
    }
    let md_txt = match rows[1].get_at(1) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected text for md")
    }
    assert_eq(mc_txt, "{\"a\": {\"d\": 10.50}}")
    assert_eq(md_txt, mc_txt)
  })
}
