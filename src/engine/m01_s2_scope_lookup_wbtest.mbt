///|
/// `M-01-S2` (`REQ-06`, `D-05` + `N-03`) Whitebox Test:
/// Verifies `compute_fold_entity_scopes` merges statically evaluable `MatchBorn` / `MatchKeyOrBorn`
/// root-anchor PKs into `scope_anchor_pks` and feeds them into the `DerivedDef::Lookup` reverse-
/// backfill branch (`set_pushdown.mbt:7023`), preventing unguarded reverse `Lookup` from falling
/// back to unscoped full-table lock under `ReadCommitted + Shared`.

///|
priv enum S2WbRoot {
  Witness
}

///|
priv enum S2WbChild {
  Witness
}

///|
async test "m01_s2_engine_wb_req06_n03: compute_fold_entity_scopes scopes reverse DerivedDef::Lookup via MatchBorn scope_anchor_pks" {
  @driver.with_isolated_pg_db("s2_wb_lkp_scope", max_connections=2, fn(
    pg_raw,
  ) raise {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, ent_r, r_label) = @ontology.define_entity(
      S2WbRoot::Witness,
      "s2wb_root",
      fn(m) { m.fact_string("label") },
    )
    let (auth_c, _ent_c, (_c_rid, c_rlbl)) = @ontology.define_entity(
      S2WbChild::Witness,
      "s2wb_child",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.derived_string("root_label", nullable=true),
        )
      },
    )
    let d_lkp = auth_c.define_derived(
      c_rlbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk={ child_fk_col: "root_id", parent_ref_col: "id", },
        target_entity="s2wb_root",
        target_col="label",
      ),
    )
    let b_root = auth_r.export_birth(
      "b_s2wb_root",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_label, @ontology.Expr::Param("label")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2wb_lkp",
        entities=[
          auth_r.build_spec(),
          // No physical FK -> reverse Lookup backfill active on root birth
          auth_c.build_spec(derived=[d_lkp]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_wb_root",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "label",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab_r",
                b_root,
                id_expr=@ontology.Expr::Param("rid"),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng = Engine::new(pg, plan)
    let inter_decl = plan.interaction_decl("born_wb_root").unwrap()
    let (root_decls, _rule_decls) = eng.build_runtime_decls_for_interaction(
      inter_decl,
    )
    let active_decls : Array[ActiveLayerDecl] = []
    for rd in root_decls {
      active_decls.push({ decl: rd, cause_pks: [], })
    }
    let needed_ents = compute_needed_fold_entities(eng, active_decls)
    assert_true(needed_ents.contains("s2wb_child"))
    let input = DispatchInput::new(
      params=Map([
        ("rid", @driver.SqlValue::Text("r_new_42")),
        ("label", @driver.SqlValue::Text("hello")),
      ]),
      now_ms=1000L,
    )
    let param_types : Map[String, @ontology.ColumnValueType] = Map([
      ("rid", @ontology.ColumnValueType::Text),
      ("label", @ontology.ColumnValueType::Text),
    ])
    // Empty `prelocked_pks_by_ent` (`Some(Map([]))`) simulating `ReadCommitted + Shared` pure root `MatchBorn`
    let scopes = compute_fold_entity_scopes(
      eng,
      active_decls,
      needed_ents,
      input,
      param_types,
      prelocked_pks_by_ent=Some(Map([])),
    )
    match scopes.get("s2wb_child") {
      None =>
        fail(
          "N-03: s2wb_child MUST be indexed-scoped via MatchBorn scope_anchor_pks, not full-table loaded",
        )
      Some((where_sql, params)) => {
        assert_true(
          where_sql.contains("\"root_id\" = ANY("),
          msg="expected \"root_id\" = ANY(...) in s2wb_child scope WHERE, got: \{where_sql}",
        )
        assert_true(params.length() >= 2)
        assert_eq(
          params[1],
          @driver.SqlValue::Text(encode_pg_text_array(["r_new_42"])),
        )
      }
    }
  })
}
