///|
/// Whitebox regression tests directly targeting `fold.mbt:1604-1643` (`unordered_dup_born_pairs`):
/// 1. Explicit `lexical_compare` tie-breaking (`"aa" < "m" < "z"` under UTF-8/C lexical order,
///    NOT MoonBit shortlex where `"z" < "aa"`).
/// 2. `s0`-existing PK guard: when `target_pk` ALREADY exists in `s0`, two unordered `MatchBorn`
///    invocations (`ord=1`, `ord=3`) must NOT be collapsed into only `inv_hi` (`ord=3`), so
///    `ord=1` `DUPLICATE_PRIMARY_KEY` still beats `ord=2` `Refuse("ERR_MID")`.

///|
priv enum SpWbLexT {
  W
}

///|
async test "m01_s2_f04_wb_fold_unordered_dup_born" {
  @driver.with_isolated_pg_db("m01_s2_f04_wb", max_connections=1, async fn(
    driver,
  ) {
    let (auth_t, _ent_t, t_v) = @ontology.define_entity(
      SpWbLexT::W,
      "sp_wb_t",
      fn(m) { m.registered_int("v") },
    )
    let spec_t = auth_t.build_spec()
    let b_t = auth_t.export_birth(
      "b_sp_wb_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let mod_wb = @ontology.SchemaModule::new(
      "sp_wb_fold_lex",
      entities=[spec_t],
      interactions=[
        @ontology.InteractionDecl::new(
          "noop_birth",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_noop_b",
              b_t,
              id_expr=@ontology.Expr::LitString("k0"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
      ],
    )
    let plan = @plan.compile_modules([mod_wb])
    let eng = Engine::open(driver, plan)

    let dc_col = @ontology.ColRef::new("sp_wb_t", "v")
    let f_cols_map : Map[@ontology.ColRef, Bool] = Map([(dc_col, true)])
    let r_cols_map : Map[@ontology.ColRef, Bool] = Map([(dc_col, true)])
    let w_cols_map : Map[@ontology.ColRef, Bool] = Map([(dc_col, true)])

    let mk_born_decl = fn(name : String, decl_ordinal : Int32) -> RuntimeDecl {
      {
        name,
        cause_ent: "root",
        cause_state: "",
        cause_on_born: false,
        target_ent: "sp_wb_t",
        match_spec: @ontology.MatchSpec::MatchBorn(
          id_expr=@ontology.Expr::LitString("dup"),
        ),
        from_states: None,
        from_state_col: "state",
        valid_from_states: None,
        valid_from_state_col: "state",
        to_states: ReadOnlyArray::from_array([]),
        transition_tag: None,
        reached_state: None,
        reached_state_col: "state",
        shared_handle_id: None,
        w_cols: w_cols_map,
        fact_init_cols: Map([]),
        all_w_cols: w_cols_map,
        f_cols: f_cols_map,
        r_cols: r_cols_map,
        pure_add: false,
        deletes_row: false,
        pure_born: true,
        key_or_born: false,
        order: None,
        binding_ordinal: 0,
        decl_ordinal,
        is_batch: false,
        on_zero_match_refuse: None,
        body: @ontology.patch_stmt([
          @ontology.birth_set(auth_t, t_v, @ontology.Expr::LitInt(1L)),
        ]),
      }
    }
    let mk_ref_decl = fn(
      name : String,
      decl_ordinal : Int32,
      code : String,
    ) -> RuntimeDecl {
      {
        name,
        cause_ent: "root",
        cause_state: "",
        cause_on_born: false,
        target_ent: "sp_wb_t",
        match_spec: @ontology.MatchSpec::MatchConst(const_pk="r1"),
        from_states: None,
        from_state_col: "state",
        valid_from_states: None,
        valid_from_state_col: "state",
        to_states: ReadOnlyArray::from_array([]),
        transition_tag: None,
        reached_state: None,
        reached_state_col: "state",
        shared_handle_id: None,
        w_cols: Map([]),
        fact_init_cols: Map([]),
        all_w_cols: Map([]),
        f_cols: Map([]),
        r_cols: Map([]),
        pure_add: false,
        deletes_row: false,
        pure_born: false,
        key_or_born: false,
        order: None,
        binding_ordinal: 0,
        decl_ordinal,
        is_batch: false,
        on_zero_match_refuse: None,
        body: @ontology.TransitionStmt::Refuse(code~, branch_ordinal=1),
      }
    }

    // --- Sub-case 1: `fold.mbt:1639` lexical_compare ---
    // Fresh PK "dup_new" (absent from s0). Existing row "r1".
    // Same decl_ordinal=1: "aa" < "m" < "z" lexically, whereas shortlex has "z" < "aa".
    let s0_1 = MemState::new()
    let r1_row = s0_1.ensure_row("sp_wb_t", "r1")
    r1_row["v"] = @driver.SqlValue::Int(10L)
    let invs_1 : Array[Invocation] = [
      {
        decl: mk_born_decl("z", 1),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "dup_new",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
      {
        decl: mk_born_decl("aa", 1),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "dup_new",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
      {
        decl: mk_ref_decl("m", 1, "ERR_WB_LEX_M"),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "r1",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
    ]
    let res_1 = execute_layer_fold(
      eng,
      s0_1,
      Map([]),
      invs_1,
      DispatchInput::new(),
      0,
      defer_refusals=true,
    )
    let refs_1 = res_1.refusals
    refs_1.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
    assert_true(refs_1.length() >= 2, msg="expected >= 2 deferred refusals")
    assert_eq(
      refs_1[0].1,
      "ERR_WB_LEX_M",
      msg="lexical_compare must pick inv_hi='z' so 'm' beats 'z' (got \{refs_1[0].1})",
    )

    // --- Sub-case 2: `fold.mbt:1604` s0-existing PK guard ---
    // PK "r1" ALREADY exists in s0. Two unordered MatchBorn("r1") at ord=1 and ord=3
    // compete with Refuse("r1") at ord=2: ord=1 MUST produce DUPLICATE_PRIMARY_KEY:sp_wb_t!
    let s0_2 = MemState::new()
    let r1_row2 = s0_2.ensure_row("sp_wb_t", "r1")
    r1_row2["v"] = @driver.SqlValue::Int(10L)
    let invs_2 : Array[Invocation] = [
      {
        decl: mk_born_decl("b_ord1", 1),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "r1",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
      {
        decl: mk_ref_decl("r_ord2", 2, "ERR_WB_MID"),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "r1",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
      {
        decl: mk_born_decl("b_ord3", 3),
        cause_ent: "root",
        cause_pk: "",
        target_pk: "r1",
        payload_index: 0,
        priority: None,
        arg_fields: Map([]),
      },
    ]
    let res_2 = execute_layer_fold(
      eng,
      s0_2,
      Map([]),
      invs_2,
      DispatchInput::new(),
      0,
      defer_refusals=true,
    )
    let refs_2 = res_2.refusals
    refs_2.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
    assert_true(refs_2.length() >= 2, msg="expected >= 2 deferred refusals")
    assert_eq(
      refs_2[0].1,
      "DUPLICATE_PRIMARY_KEY:sp_wb_t",
      msg="s0-existing ord=1 MatchBorn must beat ord=2 ERR_WB_MID (got \{refs_2[0].1})",
    )
  })
}
