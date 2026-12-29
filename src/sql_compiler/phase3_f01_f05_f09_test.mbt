///|
/// Phase 3 M-03 / S3.1 SQL compiler tests for `F-01`, `F-05`, `F-09` (`wasm-gc` + `native` + `js`):
/// - `F-01`: `PartialUnique` emits standalone non-DEFERRABLE `CREATE UNIQUE INDEX ... WHERE (...)`
///   and feeds `erasure_sql.mbt` unique anonymization (`needs_unique`).
/// - `F-05`: `Expr::RoundDiv` emits exact 5-mode integer-scaled `DIV`/`MOD` + `* '1e-<s>'::numeric`
///   (zero `/ 10^s`) in both write expressions and 3VL read queries.
/// - `F-09`: `Expr::JsonObject` emits `'{}'::jsonb` / `jsonb_build_object(...)` with escaped keys,
///   typed `NULL::jsonb`, `::text` literals, nested objects, and 3VL read query join witnesses.

///|
priv enum S31User {
  Witness
}

///|
priv enum S31Acc {
  Witness
}

///|
test "phase3_f01_sql: PartialUnique emits standalone CREATE UNIQUE INDEX WHERE, sets has_deferred=false, and triggers erasure unique anonymization" {
  let (auth_u, ent_u, _) = @ontology.define_entity(S31User::Witness, "s31_u", fn(
    m,
  ) {
    m.registered_personal_string("name", subject_entity="s31_u", subject_path=[
      "id",
    ])
  })
  let (auth_a, _, _) = @ontology.define_entity(S31Acc::Witness, "s31_acc", fn(
    m,
  ) {
    let uf = m.fact_ref(ent_u, "user_id")
    let em = m.registered_personal_string(
      "email",
      subject_entity="s31_u",
      subject_path=["user_id"],
      nullable=false,
    )
    let st = m.state_col("status", states=["active", "archived"], initial_states=[
      "active",
    ])
    (uf, em, st)
  })
  let spec_u = auth_u.build_spec()
  let spec_a = auth_a.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_s31_active_email",
      cols=["email"],
      where_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="s31_acc", col="status"),
        @ontology.Expr::LitString("active"),
      ),
    ),
  ])
  let plan = @plan.compile_modules([
    {
      name: "s31_f01_sql",
      entities: ReadOnlyArray::from_array([spec_u, spec_a]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  let bundle = @sql_compiler.compile_plan(plan)

  // Standalone entity with ONLY PartialUnique (no FKs) must have has_deferred_constraints == false
  let (auth_solo, _, _) = @ontology.define_entity(S31Acc::Witness, "s31_solo", fn(
    m,
  ) {
    let c = m.fact_string("code")
    let st = m.state_col("status", states=["active", "archived"], initial_states=[
      "active",
    ])
    (c, st)
  })
  let solo_plan = @plan.compile_modules([
    {
      name: "s31_f01_solo",
      entities: ReadOnlyArray::from_array([
        auth_solo.build_spec(uniques=[
          @ontology.UniqueConstraint::partial_unique(
            name="uq_solo_code",
            cols=["code"],
            where_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="s31_solo", col="status"),
              @ontology.Expr::LitString("active"),
            ),
          ),
        ]),
      ]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  let solo_bundle = @sql_compiler.compile_plan(solo_plan)
  assert_false(solo_bundle.has_deferred_constraints)

  let mut found_table_ddl = false
  let mut found_partial_idx = false
  for ddl in solo_bundle.ddl_statements {
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"s31_solo\"") {
      assert_false(ddl.contains("uq_solo_code"))
      assert_false(ddl.contains("DEFERRABLE"))
    }
  }
  for ddl in bundle.ddl_statements {
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"s31_acc\"") {
      found_table_ddl = true
      assert_false(ddl.contains("uq_s31_active_email"))
    }
    if ddl.contains(
        "CREATE UNIQUE INDEX IF NOT EXISTS \"uq_s31_active_email\" ON \"s31_acc\" (\"email\") WHERE (((\"status\") = ('active')))",
      ) {
      found_partial_idx = true
    }
  }
  assert_true(found_table_ddl)
  assert_true(found_partial_idx)

  // Erasure SQL must generate per-row unique MD5 anonymization for `email` in `PartialUnique.cols`
  let erase_plan = plan.erasure_plans()[0]
  let mut found_acc_erase = false
  for tgt in erase_plan.targets {
    if tgt.entity == "s31_acc" {
      found_acc_erase = true
      let op = @sql_compiler.compile_subject_erase_business_table_op(
        spec_a, tgt,
      )
      match op {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => {
          assert_true(sql.contains("md5("))
          assert_true(sql.contains("[ERASED:"))
        }
        _ => fail("expected SubjectEraseTable")
      }
    }
  }
  assert_true(found_acc_erase)
}

///|
test "phase3_f05_sql: Expr::RoundDiv compiles all 5 modes with integer-scaled DIV/MOD and 1e-s without / 10^s" {
  let modes : Array[@ontology.RoundingMode] = [
    @ontology.RoundingMode::HalfUp,
    @ontology.RoundingMode::HalfEven,
    @ontology.RoundingMode::Floor,
    @ontology.RoundingMode::Ceil,
    @ontology.RoundingMode::Truncate,
  ]
  for mode in modes {
    let sql = @sql_compiler.compile_expr_sql(
      @ontology.Expr::RoundDiv(
        lhs=@ontology.Expr::LitInt(5L),
        rhs=@ontology.Expr::LitInt(2L),
        rounding=mode,
        out_scale=18,
      ),
    )
    assert_true(sql.contains("DIV(_nd._n, _nd._d)"))
    assert_true(sql.contains("MOD(_nd._n, _nd._d)"))
    assert_true(sql.contains("* '1e-18'::numeric"))
    assert_true(sql.contains("_raw._b = 0 THEN NULL::numeric"))
    assert_false(sql.contains("/ 1000000000000000000"))

    let sql0 = @sql_compiler.compile_expr_sql(
      @ontology.Expr::RoundDiv(
        lhs=@ontology.Expr::LitInt(5L),
        rhs=@ontology.Expr::LitInt(2L),
        rounding=mode,
        out_scale=0,
      ),
    )
    assert_false(sql0.contains("1e-0"))
  }
}

///|
test "phase3_f09_sql: Expr::JsonObject compiles empty and nested jsonb_build_object and 3VL read projections" {
  let empty_sql = @sql_compiler.compile_expr_sql(@ontology.expr_json_object([]))
  assert_eq(empty_sql, "'{}'::jsonb")

  let nested_sql = @sql_compiler.compile_expr_sql(
    @ontology.expr_json_object([
      ("a'b", @ontology.Expr::LitString("hello")),
      ("n", @ontology.Expr::LitNull),
      ("num", @ontology.Expr::LitInt(42L)),
      (
        "inner",
        @ontology.expr_json_object([("empty", @ontology.expr_json_object([]))]),
      ),
    ]),
  )
  assert_true(nested_sql.contains("jsonb_build_object("))
  assert_true(nested_sql.contains("'a''b'::text, ('hello')::text"))
  assert_true(nested_sql.contains("'n'::text, NULL::jsonb"))
  assert_true(nested_sql.contains("'num'::text, ('42'::bigint)"))
  assert_true(nested_sql.contains("'empty'::text, ('{}'::jsonb)"))

  // Read query 3VL witness test with RoundDiv and JsonObject over JoinCol
  let (auth_u, ent_u, _) = @ontology.define_entity(S31User::Witness, "s31q_u", fn(
    m,
  ) {
    m.registered_string("label")
  })
  let (auth_a, _, (_uf, f_amt)) = @ontology.define_entity(
    S31Acc::Witness,
    "s31q_acc",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let amt = m.registered_decimal("amt", precision=18, scale=2)
      (uf, amt)
    },
  )
  let q = @ontology.QuerySpec::new(
    name="q_s31_3vl",
    entity="s31q_acc",
    projections=[@ontology.project_field(f_amt)],
    joins=[
      {
        from_alias: "t",
        from_fk_col: "user_id",
        target_entity: "s31q_u",
        target_ref_col: "id",
        join_alias: "ju",
      },
    ],
    computed_projections=[
      (
        "snap",
        @ontology.expr_json_object([
          ("u_label", @ontology.Expr::JoinCol(join_alias="ju", col="label")),
          (
            "half_amt",
            @ontology.Expr::RoundDiv(
              lhs=@ontology.Expr::TargetCol(entity="s31q_acc", col="amt"),
              rhs=@ontology.Expr::LitInt(2L),
              rounding=@ontology.RoundingMode::HalfUp,
              out_scale=2,
            ),
          ),
        ]),
      ),
    ],
  )
  let plan = @plan.compile_modules([
    {
      name: "s31_q_3vl",
      entities: ReadOnlyArray::from_array([
        auth_u.build_spec(),
        auth_a.build_spec(),
      ]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  let qplan = plan.compiled_queries()[0]
  let compiled_q = @sql_compiler.compile_read_query(plan, q, qplan)
  match compiled_q.op {
    @sql_compiler.SqlPlanOp::ReadQuerySelect(sql~, ..) => {
      assert_true(sql.contains("jsonb_build_object("))
      assert_true(sql.contains("\"ju\".\"id\" IS NOT NULL"))
      assert_true(sql.contains("DIV(_nd._n, _nd._d)"))
    }
    _ => fail("expected ReadQuerySelect")
  }
}
