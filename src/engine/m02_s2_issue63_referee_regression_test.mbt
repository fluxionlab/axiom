///|
/// Dedicated regression & red-first proof suite for `M-02-S2` (`REQ-05` + `REQ-08` + `N-02`):
/// 1. Issue #63 Mode D `FoldSortKey` / `NormOrderKey` declaration-order-first tie-breaking,
///    `Some` before `None` (`NULLS LAST`), and `N-02` non-null `Text` `CauseColOrder` ordering
///    against both real PostgreSQL 18 and `RefOracleDb`.
/// 2. Same-layer multi-declaration simultaneous `Refuse` arbitration (engine `RefusalKey`
///    `(decl_ordinal, decl_name, branch_ordinal, payload_index, code)` parity with `RefOracleDb`,
///    including non-short-circuiting `on_zero_match_refuse` competition and lexicographical `decl_name`).
/// 3. Referee tightening:
///    - `SameRowScalar` change does not mark `ivm_refreshed` (exact `_version` check preserved),
///    - `D-10` multi-layer direct-write `_version` lower bound `>= pv + max(dir_layers, 1L)` fault injection,
///    - `RefOracleDb::query` `is_count_query` requires all aggregates to be `CountAll` (matches `query_is_scalar_count_all`),
///    - Unbound `InParam` evaluates to `SqlValue::Null` (so `NotInParam` also propagates `Null`).

///|
priv enum I63Src {
  W
}

///|
priv enum I63Tgt {
  W
}

///|
priv enum I63TgtTxt {
  W
}

///|
priv enum I63Kv {
  W
}

///|
priv enum I63ScalarItem {
  W
}

///|
priv enum I63CntRow {
  W
}

///|
fn i63_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn i63_read_reached_cause_seq(
  eng : @engine.Engine,
  tx_id : Int64,
) -> Array[(String, String)] {
  let rows = eng.read_changes(tx_id)
  let out : Array[(String, String)] = []
  for r in rows {
    if r.get("col_name") == Some(@driver.SqlValue::Text("_reached_cause")) {
      let cname = match r.get("cause_name") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let cpk = match r.get("cause_pk") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      out.push((cname, cpk))
    }
  }
  out
}

///|
async test "m02_s2_issue63_01_fold_sort_key_tied_shared_transition_and_order_spec_pg" {
  @driver.with_isolated_pg_db("m02_s2_i63_sort", max_connections=2, async fn(
    driver,
  ) {
    let (auth_s, ent_s, (s_st, s_tid, s_tag)) = @ontology.define_entity(
      I63Src::W,
      "i63_src",
      fn(m) {
        let st = m.state_col(
          "state",
          states=[
            "idle", "fire_a", "fire_b", "fire_name_a", "fire_name_b", "fire_opt_some",
            "fire_opt_none", "fire_txt",
          ],
          initial_states=["idle"],
        )
        let tid = m.fact_string("target_id")
        let tag = m.registered_string("tag")
        (st, tid, tag)
      },
    )
    let (auth_t, _ent_t, (t_st, t_winner, t_hits)) = @ontology.define_entity(
      I63Tgt::W,
      "i63_tgt",
      fn(m) {
        let st = m.state_col("state", states=["open", "done"], initial_states=[
          "open",
        ])
        let winner = m.registered_string("winner", nullable=true)
        let hits = m.registered_int("hits")
        (st, winner, hits)
      },
    )
    let (auth_t_txt, _ent_t_txt, (tt_winner, tt_hits)) = @ontology.define_entity(
      I63TgtTxt::W,
      "i63_tgt_txt",
      fn(m) {
        let winner = m.registered_string("winner", nullable=true)
        let hits = m.registered_int("hits")
        (winner, hits)
      },
    )

    let b_s = auth_s.export_birth(
      "b_i63_src",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_s, s_st, "idle"),
        @ontology.birth_set(auth_s, s_tid, @ontology.Expr::Param("target_id")),
        @ontology.birth_set(auth_s, s_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let b_t = auth_t.export_birth(
      "b_i63_tgt",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_t, t_st, "open"),
        @ontology.birth_set(auth_t, t_winner, @ontology.Expr::LitNull),
        @ontology.birth_set(auth_t, t_hits, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_t_txt = auth_t_txt.export_birth(
      "b_i63_tgt_txt",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t_txt, tt_winner, @ontology.Expr::LitNull),
        @ontology.birth_set(auth_t_txt, tt_hits, @ontology.Expr::LitInt(0L)),
      ]),
    )

    // Layer-0 triggers for two sources simultaneously
    let tr_s_fire_a = auth_s.export_transition(
      "tr_s_fire_a",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "fire_a")]),
    )
    let tr_s_fire_b = auth_s.export_transition(
      "tr_s_fire_b",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "fire_b")]),
    )
    let tr_s_fire_name_a = auth_s.export_transition(
      "tr_s_fire_name_a",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "fire_name_a"),
      ]),
    )
    let tr_s_fire_name_b = auth_s.export_transition(
      "tr_s_fire_name_b",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "fire_name_b"),
      ]),
    )
    let tr_s_fire_opt_some = auth_s.export_transition(
      "tr_s_fire_opt_some",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "fire_opt_some"),
      ]),
    )
    let tr_s_fire_opt_none = auth_s.export_transition(
      "tr_s_fire_opt_none",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "fire_opt_none"),
      ]),
    )
    let tr_s_fire_txt = auth_s.export_transition(
      "tr_s_fire_txt",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "fire_txt"),
      ]),
    )

    // SharedTransition for tied cascade convergence (causal winner observable via reached_causes[0])
    let sh_t_done = auth_t.export_shared_transition(
      "sh_i63_t_done",
      from_states=Some(["open"]),
      transition_tag=Some("tr_i63_done"),
      reached_state=Some("done"),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_t, t_st, "done"),
        @ontology.patch_add(auth_t, t_hits, @ontology.Expr::LitInt(1L)),
      ]),
    )

    // Non-shared cascade using Text CauseColOrder(col="tag"): last writer sets `winner = CauseCol(tag)`
    // Targets dedicated `i63_tgt_txt` entity so Numeric (`i63_tgt`) and Text (`i63_tgt_txt`) OrderSpec families stay homogeneous (`F-05`).
    let tr_t_set_winner = auth_t_txt.export_transition(
      "tr_i63_t_set_winner",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_t_txt,
          tt_winner,
          @ontology.cause_field_expr(s_tag),
        ),
      ]),
    )

    let mod = @ontology.SchemaModule::new(
      "m02_s2_i63_sort_mod",
      entities=[
        auth_s.build_spec(),
        auth_t.build_spec(),
        auth_t_txt.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_tgt",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_b_t",
              b_t,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i63_tgt"),
        ),
        @ontology.InteractionDecl::new(
          "seed_tgt_txt",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_b_t_txt",
              b_t_txt,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i63_tgt_txt"),
        ),
        @ontology.InteractionDecl::new(
          "seed_src",
          params=[
            i63_param("id", @ontology.ColumnValueType::Text),
            i63_param("target_id", @ontology.ColumnValueType::Text),
            i63_param("tag", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_b_s",
              b_s,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i63_src"),
        ),
        // Case A: decl_ordinal=1 (triggered by src_z) vs decl_ordinal=2 (triggered by src_a)
        @ontology.InteractionDecl::new(
          "trigger_decl_ord_tie",
          params=[
            i63_param("id_a", @ontology.ColumnValueType::Text),
            i63_param("id_b", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_fa",
              tr_s_fire_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_a"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_fb",
              tr_s_fire_b,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_b"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i63_tgt"),
        ),
        // Case B: equal decl_ordinal=1, decl_name="c_alpha_long_tie" (src_z) vs "c_zeta" (src_a)
        @ontology.InteractionDecl::new(
          "trigger_decl_name_tie",
          params=[
            i63_param("id_a", @ontology.ColumnValueType::Text),
            i63_param("id_b", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_fna",
              tr_s_fire_name_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_a"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_fnb",
              tr_s_fire_name_b,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_b"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i63_tgt"),
        ),
        // Case C: OrderSpec Some(ConstOrder(10L)) (src_z, decl_ordinal=2) vs None (src_a, decl_ordinal=1)
        @ontology.InteractionDecl::new(
          "trigger_some_before_none",
          params=[
            i63_param("id_some", @ontology.ColumnValueType::Text),
            i63_param("id_none", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_f_some",
              tr_s_fire_opt_some,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_some"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f_none",
              tr_s_fire_opt_none,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_none"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i63_tgt"),
        ),
        // Case D (N-02): Text CauseColOrder(col="tag") where src_1 has tag="z_late" and src_2 has tag="a_early"
        @ontology.InteractionDecl::new(
          "trigger_text_cause_col_order",
          params=[
            i63_param("id1", @ontology.ColumnValueType::Text),
            i63_param("id2", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_ft1",
              tr_s_fire_txt,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_ft2",
              tr_s_fire_txt,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id2"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i63_tgt_txt"),
        ),
      ],
      cascade_rules=[
        // Case A: decl_ordinal=1 vs 2, tied order=None, tied binding_ordinal=1
        @ontology.bind_shared_transition_on_enter(
          "c_tie_first",
          ent_s,
          cause_state="fire_a",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        @ontology.bind_shared_transition_on_enter(
          "c_tie_second",
          ent_s,
          cause_state="fire_b",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          binding_ordinal=1,
          decl_ordinal=2,
        ),
        // Case B: equal decl_ordinal=1, lexicographical decl_name tie-break ("c_alpha_long_tie" < "c_zeta")
        @ontology.bind_shared_transition_on_enter(
          "c_alpha_long_tie",
          ent_s,
          cause_state="fire_name_a",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        @ontology.bind_shared_transition_on_enter(
          "c_zeta",
          ent_s,
          cause_state="fire_name_b",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        // Case C: Some(ConstOrder(10L)) MUST run BEFORE None even when None has smaller decl_ordinal & cause_pk!
        @ontology.bind_shared_transition_on_enter(
          "c_opt_some_10",
          ent_s,
          cause_state="fire_opt_some",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(10L)),
          binding_ordinal=1,
          decl_ordinal=2,
        ),
        @ontology.bind_shared_transition_on_enter(
          "c_opt_none",
          ent_s,
          cause_state="fire_opt_none",
          sh_t_done,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          order=None,
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        // Case D (N-02): Text CauseColOrder(col="tag") -> "a_early" runs first, "z_late" runs second (final winner = "z_late")
        @ontology.bind_transition_on_enter(
          "c_txt_order",
          ent_s,
          cause_state="fire_txt",
          tr_t_set_winner,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          order=Some(@ontology.OrderSpec::CauseColOrder(col="tag")),
          binding_ordinal=3,
          decl_ordinal=3,
        ),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_s",
          entity="i63_src",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_t",
          entity="i63_tgt",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_t_txt",
          entity="i63_tgt_txt",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    // --- Case A: decl_ordinal=1 (src_z) MUST beat decl_ordinal=2 (src_a) despite "src_a" < "src_z" ---
    ref_run_and_verify_step(
      1,
      1,
      eng,
      oracle,
      "seed_tgt",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("t_a"))]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      2,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_z")),
          ("target_id", @driver.SqlValue::Text("t_a")),
          ("tag", @driver.SqlValue::Text("z")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      3,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_a")),
          ("target_id", @driver.SqlValue::Text("t_a")),
          ("tag", @driver.SqlValue::Text("a")),
        ]),
      ),
      [],
    )
    let res_a = eng.dispatch(
      "trigger_decl_ord_tie",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_a", @driver.SqlValue::Text("src_z")),
          ("id_b", @driver.SqlValue::Text("src_a")),
        ]),
      ),
    )
    let _ = oracle.dispatch(
      "trigger_decl_ord_tie",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_a", @driver.SqlValue::Text("src_z")),
          ("id_b", @driver.SqlValue::Text("src_a")),
        ]),
      ),
    )
    let seq_a = i63_read_reached_cause_seq(eng, res_a.tx_id)
    assert_eq(seq_a, [("c_tie_first", "src_z"), ("c_tie_second", "src_a")])

    // --- Case B: equal decl_ordinal=1, lexicographical decl_name ("c_alpha_long_tie" < "c_zeta") beats cause_pk ---
    ref_run_and_verify_step(
      1,
      4,
      eng,
      oracle,
      "seed_tgt",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("t_b"))]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      5,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_b_z")),
          ("target_id", @driver.SqlValue::Text("t_b")),
          ("tag", @driver.SqlValue::Text("z")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      6,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_b_a")),
          ("target_id", @driver.SqlValue::Text("t_b")),
          ("tag", @driver.SqlValue::Text("a")),
        ]),
      ),
      [],
    )
    let res_b = eng.dispatch(
      "trigger_decl_name_tie",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_a", @driver.SqlValue::Text("src_b_z")),
          ("id_b", @driver.SqlValue::Text("src_b_a")),
        ]),
      ),
    )
    let _ = oracle.dispatch(
      "trigger_decl_name_tie",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_a", @driver.SqlValue::Text("src_b_z")),
          ("id_b", @driver.SqlValue::Text("src_b_a")),
        ]),
      ),
    )
    let seq_b = i63_read_reached_cause_seq(eng, res_b.tx_id)
    assert_eq(seq_b, [("c_alpha_long_tie", "src_b_z"), ("c_zeta", "src_b_a")])

    // --- Case C: Some(ConstOrder(10L)) MUST beat None (NULLS LAST) ---
    ref_run_and_verify_step(
      1,
      7,
      eng,
      oracle,
      "seed_tgt",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("t_c"))]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      8,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_c_z")),
          ("target_id", @driver.SqlValue::Text("t_c")),
          ("tag", @driver.SqlValue::Text("z")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      9,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_c_a")),
          ("target_id", @driver.SqlValue::Text("t_c")),
          ("tag", @driver.SqlValue::Text("a")),
        ]),
      ),
      [],
    )
    let res_c = eng.dispatch(
      "trigger_some_before_none",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_some", @driver.SqlValue::Text("src_c_z")),
          ("id_none", @driver.SqlValue::Text("src_c_a")),
        ]),
      ),
    )
    let _ = oracle.dispatch(
      "trigger_some_before_none",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id_some", @driver.SqlValue::Text("src_c_z")),
          ("id_none", @driver.SqlValue::Text("src_c_a")),
        ]),
      ),
    )
    let seq_c = i63_read_reached_cause_seq(eng, res_c.tx_id)
    assert_eq(seq_c, [("c_opt_some_10", "src_c_z"), ("c_opt_none", "src_c_a")])

    // --- Case D (N-02): Text CauseColOrder(col="tag") sorts lexicographically, NOT collapsed to 0L/None ---
    // src_d_1 has tag="z_late" and src_d_2 has tag="a_early".
    // Under Text ordering: "a_early" runs first, "z_late" runs second -> final winner MUST be "z_late"!
    // (Old fold.mbt collapsed both to Some(0L) and fell back to cause_pk "src_d_1" < "src_d_2" -> winner="a_early"!)
    ref_run_and_verify_step(
      1,
      10,
      eng,
      oracle,
      "seed_tgt_txt",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("t_d"))]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      11,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_d_1")),
          ("target_id", @driver.SqlValue::Text("t_d")),
          ("tag", @driver.SqlValue::Text("z_late")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      12,
      eng,
      oracle,
      "seed_src",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("src_d_2")),
          ("target_id", @driver.SqlValue::Text("t_d")),
          ("tag", @driver.SqlValue::Text("a_early")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      13,
      eng,
      oracle,
      "trigger_text_cause_col_order",
      @engine.DispatchInput::new(
        params=Map([
          ("id1", @driver.SqlValue::Text("src_d_1")),
          ("id2", @driver.SqlValue::Text("src_d_2")),
        ]),
      ),
      [],
    )
    assert_eq(
      oracle.tables["i63_tgt_txt"]["t_d"].cols["winner"],
      @driver.SqlValue::Text("z_late"),
    )
  })
}

///|
async test "m02_s2_issue63_02_same_layer_multi_refuse_and_zero_match_arbitration_pg" {
  @driver.with_isolated_pg_db("m02_s2_i63_refuse", max_connections=2, async fn(
    driver,
  ) {
    let (auth_kv, _ent_kv, kv_v) = @ontology.define_entity(I63Kv::W, "i63_kv", fn(
      m,
    ) {
      m.registered_int("v")
    })
    let b_kv = auth_kv.export_birth(
      "b_i63_kv",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_kv, kv_v, @ontology.Expr::Param("v")),
      ]),
    )
    let tr_ref_b5 = auth_kv.export_transition(
      "tr_ref_b5",
      body=@ontology.TransitionStmt::Refuse(code="ERR_D1_B5", branch_ordinal=5),
    )
    let tr_ref_b1 = auth_kv.export_transition(
      "tr_ref_b1",
      body=@ontology.TransitionStmt::Refuse(code="ERR_D2_B1", branch_ordinal=1),
    )
    let tr_ref_name_alpha = auth_kv.export_transition(
      "tr_ref_name_alpha",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_ALPHA_LONG",
        branch_ordinal=3,
      ),
    )
    let tr_ref_name_zeta = auth_kv.export_transition(
      "tr_ref_name_zeta",
      body=@ontology.TransitionStmt::Refuse(code="ERR_ZETA", branch_ordinal=1),
    )
    let tr_noop = auth_kv.export_transition(
      "tr_noop",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_kv, kv_v, @ontology.Expr::LitInt(1L)),
      ]),
    )

    let mod = @ontology.SchemaModule::new(
      "m02_s2_i63_refuse_mod",
      entities=[auth_kv.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_kv",
          params=[
            i63_param("id", @ontology.ColumnValueType::Text),
            i63_param("v", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_b_kv",
              b_kv,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i63_kv"),
        ),
        // Case 1: Action 1 (decl_ordinal=1, Refuse branch_ordinal=5) vs Action 2 (decl_ordinal=2, on_zero_match_refuse)
        // Engine & RefOracleDb MUST BOTH return ERR_D1_B5 (no premature raise on on_zero_match_refuse!)
        @ontology.InteractionDecl::new(
          "compete_branch_vs_late_zero",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_early_b5",
              tr_ref_b5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_late_zero",
              tr_noop,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="no_such_row"),
              on_zero_match_refuse=Some("ERR_LATE_ZERO"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 2: Action 1 (decl_ordinal=1, on_zero_match_refuse) vs Action 2 (decl_ordinal=2, Refuse branch_ordinal=1)
        // Engine & RefOracleDb MUST BOTH return ERR_EARLY_ZERO
        @ontology.InteractionDecl::new(
          "compete_early_zero_vs_late_branch",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_early_zero",
              tr_noop,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="no_such_row"),
              on_zero_match_refuse=Some("ERR_EARLY_ZERO"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_late_b1",
              tr_ref_b1,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 3: Action 1 (decl_ordinal=1, branch_ordinal=5) vs Action 2 (decl_ordinal=2, branch_ordinal=1)
        // RefusalKey puts decl_ordinal BEFORE branch_ordinal -> MUST return ERR_D1_B5
        @ontology.InteractionDecl::new(
          "compete_decl_ord_before_branch_ord",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_d1_b5",
              tr_ref_b5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_d2_b1",
              tr_ref_b1,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 4: Equal decl_ordinal=1, lexicographical decl_name ("a_alpha_long_name" < "a_zeta")
        @ontology.InteractionDecl::new(
          "compete_decl_name_lex",
          params=[i63_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_zeta",
              tr_ref_name_zeta,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_alpha_long_name",
              tr_ref_name_alpha,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_kv",
          entity="i63_kv",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    ref_run_and_verify_step(
      2,
      1,
      eng,
      oracle,
      "seed_kv",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("kv1")),
          ("v", @driver.SqlValue::Int(10L)),
        ]),
      ),
      [],
    )
    let in_kv = @engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text("kv1"))]),
    )
    // Verify 4-way differential parity AND exact refusal codes
    ref_run_and_verify_step(
      2,
      2,
      eng,
      oracle,
      "compete_branch_vs_late_zero",
      in_kv,
      [],
    )
    assert_true(
      oracle.dispatch("compete_branch_vs_late_zero", input=in_kv).status ==
      RefOutcomeStatus::Refused("ERR_D1_B5"),
    )
    ref_run_and_verify_step(
      2,
      3,
      eng,
      oracle,
      "compete_early_zero_vs_late_branch",
      in_kv,
      [],
    )
    assert_true(
      oracle.dispatch("compete_early_zero_vs_late_branch", input=in_kv).status ==
      RefOutcomeStatus::Refused("ERR_EARLY_ZERO"),
    )
    ref_run_and_verify_step(
      2,
      4,
      eng,
      oracle,
      "compete_decl_ord_before_branch_ord",
      in_kv,
      [],
    )
    assert_true(
      oracle.dispatch("compete_decl_ord_before_branch_ord", input=in_kv).status ==
      RefOutcomeStatus::Refused("ERR_D1_B5"),
    )
    ref_run_and_verify_step(2, 5, eng, oracle, "compete_decl_name_lex", in_kv, [])
    assert_true(
      oracle.dispatch("compete_decl_name_lex", input=in_kv).status ==
      RefOutcomeStatus::Refused("ERR_ALPHA_LONG"),
    )
  })
}

///|
async test "m02_s2_issue63_03_referee_tightening_samerow_d10_countall_inparam_pg" {
  @driver.with_isolated_pg_db("m02_s2_i63_ref_tight", max_connections=2, async fn(
    driver,
  ) {
    let (auth_sc, _ent_sc, (sc_base, sc_doubled)) = @ontology.define_entity(
      I63ScalarItem::W,
      "i63_scalar_item",
      fn(m) {
        let base = m.registered_int("base_val")
        let doubled = m.derived_int("doubled")
        (base, doubled)
      },
    )
    let (auth_c, _ent_c, (c_tag, c_amt)) = @ontology.define_entity(
      I63CntRow::W,
      "i63_cnt_row",
      fn(m) { (m.registered_string("tag"), m.registered_int("amt")) },
    )
    let b_sc = auth_sc.export_birth(
      "b_i63_sc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sc, sc_base, @ontology.Expr::Param("base_val")),
      ]),
    )
    let tr_sc_upd = auth_sc.export_transition(
      "tr_i63_sc_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sc, sc_base, @ontology.Expr::Param("base_val")),
      ]),
    )
    let b_c = auth_c.export_birth(
      "b_i63_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_tag, @ontology.Expr::Param("tag")),
        @ontology.birth_set(auth_c, c_amt, @ontology.Expr::Param("amt")),
      ]),
    )

    let mod = @ontology.SchemaModule::new(
      "m02_s2_i63_ref_tight_mod",
      entities=[
        auth_sc.build_spec(derived=[
          auth_sc.define_derived(
            sc_doubled,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Mul,
                @ontology.field_expr(sc_base),
                @ontology.Expr::LitInt(2L),
              ),
            ),
          ),
        ]),
        auth_c.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_sc",
          params=[
            i63_param("id", @ontology.ColumnValueType::Text),
            i63_param("base_val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_b_sc",
              b_sc,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(
            entity="i63_scalar_item",
          ),
        ),
        @ontology.InteractionDecl::new(
          "upd_sc",
          params=[
            i63_param("id", @ontology.ColumnValueType::Text),
            i63_param("base_val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "a_u_sc",
              tr_sc_upd,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(
            entity="i63_scalar_item",
          ),
        ),
        @ontology.InteractionDecl::new(
          "seed_c",
          params=[
            i63_param("id", @ontology.ColumnValueType::Text),
            i63_param("tag", @ontology.ColumnValueType::Text),
            i63_param("amt", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_b_c",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i63_cnt_row"),
        ),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_sc",
          entity="i63_scalar_item",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        // CountOnly only: scalar CountAll is allowed, but scalar Sum / CountCol MUST NOT be allowed!
        @ontology.PolicySpec::new(
          name="pol_c_deny",
          entity="i63_cnt_row",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::DenyAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_c_count_only",
          entity="i63_cnt_row",
          mode=@ontology.PolicyMode::CountOnly,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(name="q_c_count_all", entity="i63_cnt_row", aggregates=[
          @ontology.QueryAggCol::new(
            output_name="n",
            op=@ontology.QueryAggOp::CountAll,
          ),
        ]),
        @ontology.QuerySpec::new(name="q_c_sum_amt", entity="i63_cnt_row", aggregates=[
          @ontology.QueryAggCol::new(
            output_name="s",
            op=@ontology.QueryAggOp::Sum(
              col="amt",
              out_precision=None,
              out_scale=None,
            ),
          ),
        ]),
        @ontology.QuerySpec::new(
          name="q_sc_opt_in",
          entity="i63_scalar_item",
          params=[
            i63_param(
              "ids",
              @ontology.ColumnValueType::TextArray,
              required=false,
            ),
          ],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::InParam(
                expr=@ontology.Expr::TargetPk,
                param="ids",
              ),
            ),
          ),
          projections=[@ontology.project_field(sc_base)],
        ),
        @ontology.QuerySpec::new(
          name="q_sc_opt_not_in",
          entity="i63_scalar_item",
          params=[
            i63_param(
              "ids",
              @ontology.ColumnValueType::TextArray,
              required=false,
            ),
          ],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::NotInParam(
                expr=@ontology.Expr::TargetPk,
                param="ids",
              ),
            ),
          ),
          projections=[@ontology.project_field(sc_base)],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    // (a) SameRowScalar value change MUST NOT mark ivm_refreshed
    ref_run_and_verify_step(
      3,
      1,
      eng,
      oracle,
      "seed_sc",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("base_val", @driver.SqlValue::Int(5L)),
        ]),
      ),
      [],
    )
    let d_upd = oracle.dispatch(
      "upd_sc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("base_val", @driver.SqlValue::Int(9L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "upd_sc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("base_val", @driver.SqlValue::Int(9L)),
        ]),
      ),
    )
    assert_false(
      d_upd.ivm_refreshed.contains(("i63_scalar_item", "s1")),
      msg="SameRowScalar change MUST NOT set ivm_refreshed",
    )

    // (b) D-10 multi-layer direct-write `_version` lower bound fault injection (`>= pv + max(dir_layers, 1L)`)
    let synth_multi_layer_res : RefDispatchResult = {
      status: d_upd.status,
      changes: [],
      prev_versions: Map([(("i63_scalar_item", "s1"), 1L)]),
      direct_write_layers: Map([(("i63_scalar_item", "s1"), 2L)]),
      host_ivm_refresh_ops: Map([(("i63_scalar_item", "s1"), 1L)]),
      lookup_anchor_hits: Map([]),
      ivm_mutated: Map([(("i63_scalar_item", "s1"), true)]),
      extremum_refreshed: Map([]),
      ivm_refreshed: Map([(("i63_scalar_item", "s1"), true)]),
      surviving_touched_by_ent: Map([("i63_scalar_item", ["s1"])]),
    }
    // Inject version=2L when pv=1L and dir_layers=2L (missing one direct-write layer bump; lower bound is 3L!)
    let bad_tables = ref_clone_tables(oracle.tables)
    bad_tables["i63_scalar_item"]["s1"].version = 2L
    let bad_snap : ObservedStepSnapshot = {
      status: RefOutcomeStatus::Ok(
        @engine.DispatchOutcome::UpdatedVersion(
          entity="i63_scalar_item",
          version=2L,
        ),
      ),
      tables: bad_tables,
      changes: [],
      query_results: [],
    }
    match
      ref_compare_four_way(3, 2, oracle, synth_multi_layer_res, [], bad_snap) {
      Err(msg) =>
        assert_true(
          msg.contains("TABLE_ROWS_AND_VERSION"),
          msg="expected TABLE_ROWS_AND_VERSION rejection for missing multi-layer direct-write version bump, got: \{msg}",
        )
      Ok(_) =>
        fail(
          "D-10 tightened lower bound MUST reject version=2 when pv=1 and dir_layers=2",
        )
    }
    // Positive control: version=3L (== pv + dir_layers) MUST pass!
    let ok_tables = ref_clone_tables(oracle.tables)
    ok_tables["i63_scalar_item"]["s1"].version = 3L
    let ok_snap : ObservedStepSnapshot = {
      status: RefOutcomeStatus::Ok(
        @engine.DispatchOutcome::UpdatedVersion(
          entity="i63_scalar_item",
          version=3L,
        ),
      ),
      tables: ok_tables,
      changes: [],
      query_results: [],
    }
    assert_eq(
      ref_compare_four_way(3, 2, oracle, synth_multi_layer_res, [], ok_snap),
      Ok(()),
    )

    // (c) CountAll vs Sum under PolicyMode::CountOnly (must match PG 18 engine!)
    ref_run_and_verify_step(
      3,
      3,
      eng,
      oracle,
      "seed_c",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("tag", @driver.SqlValue::Text("t")),
          ("amt", @driver.SqlValue::Int(42L)),
        ]),
      ),
      [
        ("q_c_count_all", @engine.QueryInput::new()),
        ("q_c_sum_amt", @engine.QueryInput::new()),
        // (d) Unbound optional TextArray param in InParam and NotInParam -> both NULL -> 0 rows!
        ("q_sc_opt_in", @engine.QueryInput::new()),
        ("q_sc_opt_not_in", @engine.QueryInput::new()),
      ],
    )
    let sum_rows = oracle.query("q_c_sum_amt", input=@engine.QueryInput::new())
    assert_eq(sum_rows.length(), 1)
    assert_eq(sum_rows[0][0].1, @driver.SqlValue::Null)
    let not_in_rows = oracle.query(
      "q_sc_opt_not_in",
      input=@engine.QueryInput::new(),
    )
    assert_eq(
      not_in_rows.length(),
      0,
      msg="unbound NotInParam must evaluate to NULL (0 rows), not TRUE",
    )
  })
}
