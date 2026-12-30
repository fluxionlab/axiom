///|
/// Phase 3 M-03 / S3.1 PostgreSQL 18.7 end-to-end dual-target (`native` + `js`) test suite
/// for `F-01`, `F-05`, and `F-09`:
/// - `F-01` (`D-05.1`): `UniqueConstraint::PartialUnique` enforces `23505` on matching rows,
///   permits duplicate keys on non-matching rows, enforces `23505` on state transition into
///   the partial index predicate, and anonymizes non-null `Personal` columns uniquely during
///   `erase_subject` with zero `23505` and full `pg_catalog` canary `== 0`.
/// - `F-05` (`D-05.3`): `Expr::RoundDiv` verifies all 5 rounding modes (`HalfUp`, `HalfEven`,
///   `Floor`, `Ceil`, `Truncate`) across signed/negative half-ties, `Int64`/`Decimal` mixed
///   operands, `out_scale = 0, 2, 18` (defeating PG `select_div_scale = 16`), div-by-zero &
///   NULL safety, Mode C vs Mode D bit-for-bit parity, `SameRowScalar`, and read projections.
/// - `F-09` (`D-05.4`): `Expr::JsonObject` verifies same-transaction `s0` pre-image snapshot
///   construction with empty/nested objects, existing `JSONB` columns, `Json` params, escaped
///   and JSON-looking strings, `NULL`s, `Decimal`/`Int64` numbers, Mode C vs Mode D exact
///   equivalence, `MatchBorn` with `TargetPk`, and `QuerySpec` `LEFT JOIN` 3VL projections.

///|
priv enum PgF01User {
  Witness
}

///|
priv enum PgF01Acc {
  Witness
}

///|
priv enum PgF05Calc {
  Witness
}

///|
priv enum PgF09Inv {
  Witness
}

///|
priv enum PgF09Ref {
  Witness
}

///|
fn p3s31_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p3s31_dec(unscaled : Int64, scale : Int32) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(
    @bigint.BigInt::from_int64(unscaled),
    scale~,
  )
}

///|
fn p3s31_row_get(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue? {
  for kv in row {
    if kv.0 == col {
      return Some(kv.1)
    }
  }
  None
}

///|
async test "phase3_f01_pg: PartialUnique 23505 enforcement, non-matching coexistence, and erase_subject zero-collision canary=0" {
  @driver.with_isolated_pg_db("p3_f01_pg", async fn(pg) {
    let (auth_u, ent_u, u_name) = @ontology.define_entity(
      PgF01User::Witness,
      "f01pg_u",
      fn(m) {
        m.registered_personal_string(
          "name",
          subject_entity="f01pg_u",
          subject_path=["id"],
          nullable=false,
        )
      },
    )
    let (auth_a, _, (a_u, a_code, a_email, a_status)) = @ontology.define_entity(
      PgF01Acc::Witness,
      "f01pg_acc",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let cd = m.fact_string("code")
        let em = m.registered_personal_string(
          "email",
          subject_entity="f01pg_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let st = m.state_col("status", states=["active", "archived"], initial_states=[
          "active", "archived",
        ])
        (uf, cd, em, st)
      },
    )
    let spec_u = auth_u.build_spec()
    let spec_a = auth_a.build_spec(uniques=[
      @ontology.UniqueConstraint::partial_unique(
        name="uq_f01_active_code",
        cols=["code"],
        where_expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="f01pg_acc", col="status"),
          @ontology.Expr::LitString("active"),
        ),
      ),
      @ontology.UniqueConstraint::partial_unique(
        name="uq_f01_active_email",
        cols=["email"],
        where_expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="f01pg_acc", col="status"),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ])

    let b_u = auth_u.export_birth(
      "born_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
      ]),
    )
    let b_a_active = auth_a.export_birth(
      "born_a_active",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_a, a_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_a, a_email, @ontology.Expr::Param("email")),
        @ontology.birth_state(auth_a, a_status, "active"),
      ]),
    )
    let b_a_archived = auth_a.export_birth(
      "born_a_archived",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_a, a_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_a, a_email, @ontology.Expr::Param("email")),
        @ontology.birth_state(auth_a, a_status, "archived"),
      ]),
    )
    let t_activate = auth_a.export_transition(
      "activate_a",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "active"),
      ]),
      from_states=Some(["archived"]),
    )
    let t_archive = auth_a.export_transition(
      "archive_a",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "archived"),
      ]),
      from_states=Some(["active"]),
    )

    let plan = @plan.compile_modules([
      {
        name: "f01_pg_mod",
        entities: ReadOnlyArray::from_array([spec_u, spec_a]),
        interactions: ReadOnlyArray::from_array([
          @ontology.InteractionDecl::new(
            "create_user",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("name", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "born_u",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_active_acc",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("uid", @ontology.ColumnValueType::Text),
              p3s31_param("code", @ontology.ColumnValueType::Text),
              p3s31_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "born_a_active",
                b_a_active,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_archived_acc",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("uid", @ontology.ColumnValueType::Text),
              p3s31_param("code", @ontology.ColumnValueType::Text),
              p3s31_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "born_a_archived",
                b_a_archived,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "activate_acc",
            params=[p3s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "activate_a",
                t_activate,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "archive_acc",
            params=[p3s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "archive_a",
                t_archive,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])

    let drv : &@driver.DatabaseDriver = pg
    let eng = @engine.Engine::new(drv, plan)
    eng.install_schema()

    let canary_u1 = "CANARY_F01_U1_9981"
    let canary_u2 = "CANARY_F01_U2_7742"
    let canary_u3 = "CANARY_F01_U3_5519"

    for
      entry in [
        ("u1", "name_\{canary_u1}"),
        ("u2", "name_\{canary_u2}"),
        ("u3", "name_\{canary_u3}"),
      ] {
      let _ = eng.dispatch(
        "create_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(entry.0)),
            ("name", @driver.SqlValue::Text(entry.1)),
          ]),
        ),
      )
    }

    // 1. Insert active account `a1`
    let _ = eng.dispatch(
      "create_active_acc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a1")),
          ("uid", @driver.SqlValue::Text("u1")),
          ("code", @driver.SqlValue::Text("CODE-DUP")),
          ("email", @driver.SqlValue::Text("a1_\{canary_u1}@ex.test")),
        ]),
      ),
    )

    // 2. Duplicate active `code` MUST fail with ConstraintRefused(23505, uq_f01_active_code)
    let mut dup_code_refused = false
    try {
      let _ = eng.dispatch(
        "create_active_acc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a_dup")),
            ("uid", @driver.SqlValue::Text("u1")),
            ("code", @driver.SqlValue::Text("CODE-DUP")),
            ("email", @driver.SqlValue::Text("other@ex.test")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, constraint~, ..) => {
        assert_eq(sqlstate, Some("23505"))
        assert_eq(constraint, Some("uq_f01_active_code"))
        dup_code_refused = true
      }
      e => fail("unexpected error on duplicate active code: \{e}")
    }
    assert_true(dup_code_refused)

    // 3. Multiple archived rows with the SAME `code` and SAME `email` coexist cleanly
    for aid in ["a_arch_1", "a_arch_2"] {
      let _ = eng.dispatch(
        "create_archived_acc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(aid)),
            ("uid", @driver.SqlValue::Text("u1")),
            ("code", @driver.SqlValue::Text("CODE-DUP")),
            ("email", @driver.SqlValue::Text("a1_\{canary_u1}@ex.test")),
          ]),
        ),
      )
    }

    // 4. Activating `a_arch_1` while `a1` is still active MUST fail with 23505 and roll back
    let mut act_refused = false
    try {
      let _ = eng.dispatch(
        "activate_acc",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("a_arch_1"))]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, ..) => {
        assert_eq(sqlstate, Some("23505"))
        act_refused = true
      }
      e => fail("unexpected error activating conflicting archived row: \{e}")
    }
    assert_true(act_refused)
    let st_check = drv.query(
      "SELECT \"status\" FROM \"f01pg_acc\" WHERE \"id\" = 'a_arch_1'",
      [],
    )
    assert_eq(st_check[0].get_at(0), Some(@driver.SqlValue::Text("archived")))

    // 5. Archiving `a1` then activating `a_arch_1` succeeds
    let _ = eng.dispatch(
      "archive_acc",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("a1"))]),
      ),
    )
    let _ = eng.dispatch(
      "activate_acc",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("a_arch_1"))]),
      ),
    )

    // 6. Add another active row for `u1`, two active rows for `u2`, and one active row for `u3`
    let _ = eng.dispatch(
      "create_active_acc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_u1_b")),
          ("uid", @driver.SqlValue::Text("u1")),
          ("code", @driver.SqlValue::Text("CODE-U1-B")),
          ("email", @driver.SqlValue::Text("b_\{canary_u1}@ex.test")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_active_acc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_u2_a")),
          ("uid", @driver.SqlValue::Text("u2")),
          ("code", @driver.SqlValue::Text("CODE-U2-A")),
          ("email", @driver.SqlValue::Text("a_\{canary_u2}@ex.test")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_active_acc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_u2_b")),
          ("uid", @driver.SqlValue::Text("u2")),
          ("code", @driver.SqlValue::Text("CODE-U2-B")),
          ("email", @driver.SqlValue::Text("b_\{canary_u2}@ex.test")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_active_acc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_u3_a")),
          ("uid", @driver.SqlValue::Text("u3")),
          ("code", @driver.SqlValue::Text("CODE-U3-A")),
          ("email", @driver.SqlValue::Text("a_\{canary_u3}@ex.test")),
        ]),
      ),
    )

    // 7. Erase `u1` AND `u2` while all their rows remain `status = 'active'` inside `uq_f01_active_email`:
    //    MUST succeed with ZERO 23505 and dynamic `pg_catalog` canary hits == 0!
    let _ = eng.erase_subject(subject_entity="f01pg_u", subject_id="u1")
    let _ = eng.erase_subject(subject_entity="f01pg_u", subject_id="u2")

    assert_eq(eng.scan_canary_across_public_schema(canary_u1).total_hits, 0)
    assert_eq(eng.scan_canary_across_public_schema(canary_u2).total_hits, 0)
    // `u3` remains untouched
    assert_true(eng.scan_canary_across_public_schema(canary_u3).total_hits >= 2)
  })
}

///|
async test "phase3_f05_pg: Expr::RoundDiv 5 modes signed half-ties, scale 0/2/18, Int/Decimal mix, div0/NULL — Mode C vs Mode D parity + query" {
  @driver.with_isolated_pg_db("p3_f05_pg", async fn(pg) {
    let (
      auth_c,
      _,
      (
        f_a,
        f_b,
        f_ia,
        f_ib,
        f_hu0,
        f_he0,
        f_fl0,
        f_ce0,
        f_tr0,
        f_hu2,
        f_he2,
        f_fl2,
        f_ce2,
        f_tr2,
        f_ce18,
        f_fl18,
        f_mix1,
        f_mix2,
        f_drv_ce2,
        f_seq,
      ),
    ) = @ontology.define_entity(PgF05Calc::Witness, "f05pg_calc", fn(m) {
      let a = m.registered_decimal("a", precision=18, scale=4, nullable=true)
      let b = m.registered_decimal("b", precision=18, scale=4, nullable=true)
      let ia = m.registered_int("ia", nullable=true)
      let ib = m.registered_int("ib", nullable=true)
      let hu0 = m.registered_decimal(
        "hu0",
        precision=18,
        scale=0,
        nullable=true,
      )
      let he0 = m.registered_decimal(
        "he0",
        precision=18,
        scale=0,
        nullable=true,
      )
      let fl0 = m.registered_decimal(
        "fl0",
        precision=18,
        scale=0,
        nullable=true,
      )
      let ce0 = m.registered_decimal(
        "ce0",
        precision=18,
        scale=0,
        nullable=true,
      )
      let tr0 = m.registered_decimal(
        "tr0",
        precision=18,
        scale=0,
        nullable=true,
      )
      let hu2 = m.registered_decimal(
        "hu2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let he2 = m.registered_decimal(
        "he2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let fl2 = m.registered_decimal(
        "fl2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let ce2 = m.registered_decimal(
        "ce2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let tr2 = m.registered_decimal(
        "tr2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let ce18 = m.registered_decimal(
        "ce18",
        precision=20,
        scale=18,
        nullable=true,
      )
      let fl18 = m.registered_decimal(
        "fl18",
        precision=20,
        scale=18,
        nullable=true,
      )
      let mix1 = m.registered_decimal(
        "mix1",
        precision=18,
        scale=2,
        nullable=true,
      )
      let mix2 = m.registered_decimal(
        "mix2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let drv_ce2 = m.derived_decimal(
        "drv_ce2",
        precision=18,
        scale=2,
        nullable=true,
      )
      let seq = m.registered_int("seq")
      (
        a, b, ia, ib, hu0, he0, fl0, ce0, tr0, hu2, he2, fl2, ce2, tr2, ce18, fl18,
        mix1, mix2, drv_ce2, seq,
      )
    })

    let ca = @ontology.Expr::TargetCol(entity="f05pg_calc", col="a")
    let cb = @ontology.Expr::TargetCol(entity="f05pg_calc", col="b")
    let cia = @ontology.Expr::TargetCol(entity="f05pg_calc", col="ia")
    let cib = @ontology.Expr::TargetCol(entity="f05pg_calc", col="ib")

    let spec_c = auth_c.build_spec(derived=[
      auth_c.define_derived(
        f_drv_ce2,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::RoundDiv(
            lhs=ca,
            rhs=cb,
            rounding=@ontology.RoundingMode::Ceil,
            out_scale=2,
          ),
        ),
      ),
    ])

    let b_seed = auth_c.export_birth(
      "seed_calc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, f_a, @ontology.Expr::Param("a")),
        @ontology.birth_set(auth_c, f_b, @ontology.Expr::Param("b")),
        @ontology.birth_set(auth_c, f_ia, @ontology.Expr::Param("ia")),
        @ontology.birth_set(auth_c, f_ib, @ontology.Expr::Param("ib")),
        @ontology.birth_set(auth_c, f_seq, @ontology.Expr::LitInt(0L)),
      ]),
    )

    let compute_patches : Array[@ontology.FieldPatch] = [
      @ontology.patch_set(
        auth_c,
        f_hu0,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::HalfUp,
          out_scale=0,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_he0,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::HalfEven,
          out_scale=0,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_fl0,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Floor,
          out_scale=0,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_ce0,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Ceil,
          out_scale=0,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_tr0,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Truncate,
          out_scale=0,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_hu2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::HalfUp,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_he2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::HalfEven,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_fl2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Floor,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_ce2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Ceil,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_tr2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Truncate,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_ce18,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Ceil,
          out_scale=18,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_fl18,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cb,
          rounding=@ontology.RoundingMode::Floor,
          out_scale=18,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_mix1,
        @ontology.Expr::RoundDiv(
          lhs=cia,
          rhs=cb,
          rounding=@ontology.RoundingMode::HalfEven,
          out_scale=2,
        ),
      ),
      @ontology.patch_set(
        auth_c,
        f_mix2,
        @ontology.Expr::RoundDiv(
          lhs=ca,
          rhs=cib,
          rounding=@ontology.RoundingMode::Ceil,
          out_scale=2,
        ),
      ),
    ]

    let t_mode_c = auth_c.export_transition(
      "calc_mode_c",
      body=@ontology.patch_stmt(compute_patches),
    )
    let t_mode_d_1 = auth_c.export_transition(
      "calc_mode_d_1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_c, f_seq, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let t_mode_d_2 = auth_c.export_transition(
      "calc_mode_d_2",
      body=@ontology.patch_stmt(
        [
          @ontology.patch_set(auth_c, f_seq, @ontology.Expr::LitInt(2L)),
          ..compute_patches,
        ],
      ),
    )

    let q_calc = @ontology.QuerySpec::new(
      name="q_f05_calc",
      entity="f05pg_calc",
      projections=[
        @ontology.project_field(f_hu0),
        @ontology.project_field(f_drv_ce2),
      ],
      computed_projections=[
        (
          "q_ce18",
          @ontology.Expr::RoundDiv(
            lhs=ca,
            rhs=cb,
            rounding=@ontology.RoundingMode::Ceil,
            out_scale=18,
          ),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      {
        name: "f05_pg_mod",
        entities: ReadOnlyArray::from_array([spec_c]),
        interactions: ReadOnlyArray::from_array([
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param(
                "a",
                @ontology.ColumnValueType::Decimal(precision=18, scale=4),
                required=false,
              ),
              p3s31_param(
                "b",
                @ontology.ColumnValueType::Decimal(precision=18, scale=4),
                required=false,
              ),
              p3s31_param(
                "ia",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
              p3s31_param(
                "ib",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "seed_calc",
                b_seed,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_mode_c",
            params=[p3s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "calc_mode_c",
                t_mode_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_mode_d",
            params=[p3s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "calc_mode_d_1",
                t_mode_d_1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                decl_ordinal=0,
              ),
              @ontology.bind_action(
                "calc_mode_d_2",
                t_mode_d_2,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                decl_ordinal=1,
              ),
            ],
          ),
        ]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([q_calc]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])

    let drv : &@driver.DatabaseDriver = pg
    let eng = @engine.Engine::new(drv, plan)
    eng.install_schema()

    let cases : Array[
      (
        String,
        @driver.SqlValue,
        @driver.SqlValue,
        @driver.SqlValue,
        @driver.SqlValue,
        Array[String?],
        Array[String?],
        String?,
        String?,
        String?,
        String?,
      ),
    ] = [
      (
        "pos_5_2",
        p3s31_dec(50000L, 4),
        p3s31_dec(20000L, 4),
        @driver.SqlValue::Int(5L),
        @driver.SqlValue::Int(2L),
        [Some("3"), Some("2"), Some("2"), Some("3"), Some("2")],
        [Some("2.50"), Some("2.50"), Some("2.50"), Some("2.50"), Some("2.50")],
        Some("2.500000000000000000"),
        Some("2.500000000000000000"),
        Some("2.50"),
        Some("2.50"),
      ),
      (
        "neg_5_2",
        p3s31_dec(-50000L, 4),
        p3s31_dec(20000L, 4),
        @driver.SqlValue::Int(-5L),
        @driver.SqlValue::Int(2L),
        [Some("-3"), Some("-2"), Some("-3"), Some("-2"), Some("-2")],
        [
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
        ],
        Some("-2.500000000000000000"),
        Some("-2.500000000000000000"),
        Some("-2.50"),
        Some("-2.50"),
      ),
      (
        "pos_5_neg_2",
        p3s31_dec(50000L, 4),
        p3s31_dec(-20000L, 4),
        @driver.SqlValue::Int(5L),
        @driver.SqlValue::Int(-2L),
        [Some("-3"), Some("-2"), Some("-3"), Some("-2"), Some("-2")],
        [
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
          Some("-2.50"),
        ],
        Some("-2.500000000000000000"),
        Some("-2.500000000000000000"),
        Some("-2.50"),
        Some("-2.50"),
      ),
      (
        "neg_5_neg_2",
        p3s31_dec(-50000L, 4),
        p3s31_dec(-20000L, 4),
        @driver.SqlValue::Int(-5L),
        @driver.SqlValue::Int(-2L),
        [Some("3"), Some("2"), Some("2"), Some("3"), Some("2")],
        [Some("2.50"), Some("2.50"), Some("2.50"), Some("2.50"), Some("2.50")],
        Some("2.500000000000000000"),
        Some("2.500000000000000000"),
        Some("2.50"),
        Some("2.50"),
      ),
      (
        "pos_3_2",
        p3s31_dec(30000L, 4),
        p3s31_dec(20000L, 4),
        @driver.SqlValue::Int(3L),
        @driver.SqlValue::Int(2L),
        [Some("2"), Some("2"), Some("1"), Some("2"), Some("1")],
        [Some("1.50"), Some("1.50"), Some("1.50"), Some("1.50"), Some("1.50")],
        Some("1.500000000000000000"),
        Some("1.500000000000000000"),
        Some("1.50"),
        Some("1.50"),
      ),
      (
        "neg_3_2",
        p3s31_dec(-30000L, 4),
        p3s31_dec(20000L, 4),
        @driver.SqlValue::Int(-3L),
        @driver.SqlValue::Int(2L),
        [Some("-2"), Some("-2"), Some("-2"), Some("-1"), Some("-1")],
        [
          Some("-1.50"),
          Some("-1.50"),
          Some("-1.50"),
          Some("-1.50"),
          Some("-1.50"),
        ],
        Some("-1.500000000000000000"),
        Some("-1.500000000000000000"),
        Some("-1.50"),
        Some("-1.50"),
      ),
      (
        "frac_125_04",
        p3s31_dec(12500L, 4),
        p3s31_dec(4000L, 4),
        @driver.SqlValue::Int(1L),
        @driver.SqlValue::Int(3L),
        [Some("3"), Some("3"), Some("3"), Some("4"), Some("3")],
        [Some("3.13"), Some("3.12"), Some("3.12"), Some("3.13"), Some("3.12")],
        Some("3.125000000000000000"),
        Some("3.125000000000000000"),
        Some("2.50"),
        Some("0.42"),
      ),
      (
        "frac_neg125_04",
        p3s31_dec(-12500L, 4),
        p3s31_dec(4000L, 4),
        @driver.SqlValue::Int(-1L),
        @driver.SqlValue::Int(3L),
        [Some("-3"), Some("-3"), Some("-4"), Some("-3"), Some("-3")],
        [
          Some("-3.13"),
          Some("-3.12"),
          Some("-3.13"),
          Some("-3.12"),
          Some("-3.12"),
        ],
        Some("-3.125000000000000000"),
        Some("-3.125000000000000000"),
        Some("-2.50"),
        Some("-0.41"),
      ),
      (
        "one_third_18",
        p3s31_dec(10000L, 4),
        p3s31_dec(30000L, 4),
        @driver.SqlValue::Int(1L),
        @driver.SqlValue::Int(3L),
        [Some("0"), Some("0"), Some("0"), Some("1"), Some("0")],
        [Some("0.33"), Some("0.33"), Some("0.33"), Some("0.34"), Some("0.33")],
        Some("0.333333333333333334"),
        Some("0.333333333333333333"),
        Some("0.33"),
        Some("0.34"),
      ),
      (
        "neg_one_third_18",
        p3s31_dec(-10000L, 4),
        p3s31_dec(30000L, 4),
        @driver.SqlValue::Int(-1L),
        @driver.SqlValue::Int(3L),
        [Some("0"), Some("0"), Some("-1"), Some("0"), Some("0")],
        [
          Some("-0.33"),
          Some("-0.33"),
          Some("-0.34"),
          Some("-0.33"),
          Some("-0.33"),
        ],
        Some("-0.333333333333333333"),
        Some("-0.333333333333333334"),
        Some("-0.33"),
        Some("-0.33"),
      ),
      (
        "div_zero",
        p3s31_dec(50000L, 4),
        p3s31_dec(0L, 4),
        @driver.SqlValue::Int(5L),
        @driver.SqlValue::Int(0L),
        [None, None, None, None, None],
        [None, None, None, None, None],
        None,
        None,
        None,
        None,
      ),
      (
        "null_lhs",
        @driver.SqlValue::Null,
        p3s31_dec(20000L, 4),
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(2L),
        [None, None, None, None, None],
        [None, None, None, None, None],
        None,
        None,
        None,
        None,
      ),
    ]

    let mut saw_mode_c_tag = false
    let mut saw_mode_d_tag = false

    for c in cases {
      let (
        cid,
        va,
        vb,
        via,
        vib,
        exp0,
        exp2,
        exp_ce18,
        exp_fl18,
        exp_mix1,
        exp_mix2,
      ) = c
      let id_c = "\{cid}_c"
      let id_d = "\{cid}_d"
      for rid in [id_c, id_d] {
        let _ = eng.dispatch(
          "seed",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text(rid)),
              ("a", va),
              ("b", vb),
              ("ia", via),
              ("ib", vib),
            ]),
          ),
        )
      }

      eng.reset_executed_op_tags()
      let _ = eng.dispatch(
        "run_mode_c",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(id_c))]),
        ),
      )
      for tag in eng.executed_op_tags() {
        if tag == @sql_compiler.PlanOpTag::SetUpdateWithChangeTag {
          saw_mode_c_tag = true
        }
      }

      eng.reset_executed_op_tags()
      let _ = eng.dispatch(
        "run_mode_d",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(id_d))]),
        ),
      )
      for tag in eng.executed_op_tags() {
        if tag == @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag {
          saw_mode_d_tag = true
        }
      }

      let cols_sql = "\"hu0\"::text, \"he0\"::text, \"fl0\"::text, \"ce0\"::text, \"tr0\"::text, \"hu2\"::text, \"he2\"::text, \"fl2\"::text, \"ce2\"::text, \"tr2\"::text, \"ce18\"::text, \"fl18\"::text, \"mix1\"::text, \"mix2\"::text, \"drv_ce2\"::text"
      let row_c = drv.query(
          "SELECT \{cols_sql} FROM \"f05pg_calc\" WHERE \"id\" = $1::text",
          [@driver.SqlValue::Text(id_c)],
        )[0]
      let row_d = drv.query(
          "SELECT \{cols_sql} FROM \"f05pg_calc\" WHERE \"id\" = $1::text",
          [@driver.SqlValue::Text(id_d)],
        )[0]

      let expected : Array[String?] = [
        exp0[0],
        exp0[1],
        exp0[2],
        exp0[3],
        exp0[4],
        exp2[0],
        exp2[1],
        exp2[2],
        exp2[3],
        exp2[4],
        exp_ce18,
        exp_fl18,
        exp_mix1,
        exp_mix2,
        exp2[3],
      ]
      for idx = 0; idx < expected.length(); idx = idx + 1 {
        let exp_val = match expected[idx] {
          Some(s) => Some(@driver.SqlValue::Text(s))
          None => Some(@driver.SqlValue::Null)
        }
        assert_eq(row_c.get_at(idx), exp_val)
        assert_eq(row_d.get_at(idx), exp_val)
      }
    }

    assert_true(saw_mode_c_tag)
    assert_true(saw_mode_d_tag)

    // Verify Read Query computed_projections `q_ce18` matches `one_third_18_c`
    let qres = eng.query("q_f05_calc", input=@engine.QueryInput::new())
    let mut checked_q_one_third = false
    for row in qres.rows {
      if p3s31_row_get(row, "id") ==
        Some(@driver.SqlValue::Text("one_third_18_c")) {
        checked_q_one_third = true
        assert_eq(
          p3s31_row_get(row, "q_ce18"),
          Some(p3s31_dec(333333333333333334L, 18)),
        )
      }
    }
    assert_true(checked_q_one_third)
  })
}

///|
async test "phase3_f09_pg: Expr::JsonObject same-tx s0 pre-image snapshot, nested/empty/NULL/escaped/Decimal/Int64, Mode C==D, MatchBorn, and 3VL read query" {
  @driver.with_isolated_pg_db("p3_f09_pg", async fn(pg) {
    let (auth_r, ent_r, r_label) = @ontology.define_entity(
      PgF09Ref::Witness,
      "f09pg_ref",
      fn(m) { m.registered_string("label") },
    )
    let (
      auth_i,
      _,
      (f_ref, f_status, f_amt, f_qty, f_flag, f_note, f_meta, f_snap, f_seq),
    ) = @ontology.define_entity(PgF09Inv::Witness, "f09pg_inv", fn(m) {
      let rf = m.fact_ref(ent_r, "ref_id", nullable=true)
      let st = m.state_col("status", states=["draft", "settled"], initial_states=[
        "draft",
      ])
      let am = m.registered_decimal("amount", precision=18, scale=2)
      let qt = m.registered_int("qty")
      let fl = m.registered_bool("flag")
      let nt = m.registered_string("note")
      let mt = m.registered_json("meta")
      let sn = m.registered_json("snapshot", nullable=true)
      let sq = m.registered_int("seq")
      (rf, st, am, qt, fl, nt, mt, sn, sq)
    })

    let snap_expr = @ontology.expr_json_object([
      (
        "prev_status",
        @ontology.Expr::TargetCol(entity="f09pg_inv", col="status"),
      ),
      (
        "prev_amount",
        @ontology.Expr::TargetCol(entity="f09pg_inv", col="amount"),
      ),
      ("prev_qty", @ontology.Expr::TargetCol(entity="f09pg_inv", col="qty")),
      ("prev_flag", @ontology.Expr::TargetCol(entity="f09pg_inv", col="flag")),
      ("prev_note", @ontology.Expr::TargetCol(entity="f09pg_inv", col="note")),
      ("prev_meta", @ontology.Expr::TargetCol(entity="f09pg_inv", col="meta")),
      ("param_meta", @ontology.Expr::Param("extra_json")),
      ("reason", @ontology.Expr::Param("reason")),
      ("opt_null", @ontology.Expr::Param("opt_null")),
      ("lit_null", @ontology.Expr::LitNull),
      ("empty", @ontology.expr_json_object([])),
      (
        "nested",
        @ontology.expr_json_object([
          ("a'b", @ontology.Expr::LitString("quote\"slash\\nl\njp日本語")),
          ("self_id", @ontology.Expr::TargetPk),
        ]),
      ),
    ])

    let settle_patches : Array[@ontology.FieldPatch] = [
      @ontology.patch_state(auth_i, f_status, "settled"),
      @ontology.patch_set(
        auth_i,
        f_amt,
        @ontology.Expr::LitDecimal(unscaled="99999", scale=2),
      ),
      @ontology.patch_set(auth_i, f_qty, @ontology.Expr::LitInt(99L)),
      @ontology.patch_set(auth_i, f_flag, @ontology.Expr::LitBool(false)),
      @ontology.patch_set(
        auth_i,
        f_note,
        @ontology.Expr::LitString("post-update-note"),
      ),
      @ontology.patch_set(auth_i, f_snap, snap_expr),
    ]

    let b_ref = auth_r.export_birth(
      "born_ref",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_label, @ontology.Expr::Param("label")),
      ]),
    )
    let b_inv = auth_i.export_birth(
      "born_inv",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, f_ref, @ontology.Expr::Param("ref_id")),
        @ontology.birth_state(auth_i, f_status, "draft"),
        @ontology.birth_set(auth_i, f_amt, @ontology.Expr::Param("amount")),
        @ontology.birth_set(auth_i, f_qty, @ontology.Expr::Param("qty")),
        @ontology.birth_set(auth_i, f_flag, @ontology.Expr::Param("flag")),
        @ontology.birth_set(auth_i, f_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_i, f_meta, @ontology.Expr::Param("meta")),
        @ontology.birth_set(
          auth_i,
          f_snap,
          @ontology.expr_json_object([("born_id", @ontology.Expr::TargetPk)]),
        ),
        @ontology.birth_set(auth_i, f_seq, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_settle_c = auth_i.export_transition(
      "settle_c",
      body=@ontology.patch_stmt(settle_patches),
      from_states=Some(["draft"]),
    )
    let t_settle_d1 = auth_i.export_transition(
      "settle_d1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, f_seq, @ontology.Expr::LitInt(1L)),
      ]),
      from_states=Some(["draft"]),
    )
    let t_settle_d2 = auth_i.export_transition(
      "settle_d2",
      body=@ontology.patch_stmt(
        [
          @ontology.patch_set(auth_i, f_seq, @ontology.Expr::LitInt(2L)),
          ..settle_patches,
        ],
      ),
      from_states=Some(["draft"]),
    )

    let q_inv = @ontology.QuerySpec::new(
      name="q_f09_inv",
      entity="f09pg_inv",
      projections=[@ontology.project_field(f_snap)],
      joins=[
        {
          from_alias: "t",
          from_fk_col: "ref_id",
          target_entity: "f09pg_ref",
          target_ref_col: "id",
          join_alias: "jr",
        },
      ],
      computed_projections=[
        (
          "live_card",
          @ontology.expr_json_object([
            (
              "status",
              @ontology.Expr::TargetCol(entity="f09pg_inv", col="status"),
            ),
            ("ref_label", @ontology.Expr::JoinCol(join_alias="jr", col="label")),
            ("empty", @ontology.expr_json_object([])),
          ]),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      {
        name: "f09_pg_mod",
        entities: ReadOnlyArray::from_array([
          auth_r.build_spec(),
          auth_i.build_spec(),
        ]),
        interactions: ReadOnlyArray::from_array([
          @ontology.InteractionDecl::new(
            "create_ref",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("label", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "born_ref",
                b_ref,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_inv",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param(
                "ref_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
              p3s31_param(
                "amount",
                @ontology.ColumnValueType::Decimal(precision=18, scale=2),
              ),
              p3s31_param("qty", @ontology.ColumnValueType::Int64),
              p3s31_param("flag", @ontology.ColumnValueType::Bool),
              p3s31_param("note", @ontology.ColumnValueType::Text),
              p3s31_param("meta", @ontology.ColumnValueType::Json),
            ],
            actions=[
              @ontology.bind_birth_action(
                "born_inv",
                b_inv,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "settle_mode_c",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("extra_json", @ontology.ColumnValueType::Json),
              p3s31_param("reason", @ontology.ColumnValueType::Text),
              p3s31_param(
                "opt_null",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_action(
                "settle_c",
                t_settle_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "settle_mode_d",
            params=[
              p3s31_param("id", @ontology.ColumnValueType::Text),
              p3s31_param("extra_json", @ontology.ColumnValueType::Json),
              p3s31_param("reason", @ontology.ColumnValueType::Text),
              p3s31_param(
                "opt_null",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_action(
                "settle_d1",
                t_settle_d1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                decl_ordinal=0,
              ),
              @ontology.bind_action(
                "settle_d2",
                t_settle_d2,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                decl_ordinal=1,
              ),
            ],
          ),
        ]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([q_inv]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])

    let drv : &@driver.DatabaseDriver = pg
    let eng = @engine.Engine::new(drv, plan)
    eng.install_schema()

    let _ = eng.dispatch(
      "create_ref",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ref1")),
          ("label", @driver.SqlValue::Text("VIP")),
        ]),
      ),
    )

    let orig_amt = p3s31_dec(12345L, 2)
    let raw_json_like_note = "{\"raw_text_not_parsed\": true, \"q\": \"a'b\"}"
    let orig_meta = "{\"tier\":\"gold\",\"v\":2}"

    for pair in [("inv_c", Some("ref1")), ("inv_d", None)] {
      let ref_v = match pair.1 {
        Some(r) => @driver.SqlValue::Text(r)
        None => @driver.SqlValue::Null
      }
      let _ = eng.dispatch(
        "create_inv",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("ref_id", ref_v),
            ("amount", orig_amt),
            ("qty", @driver.SqlValue::Int(42L)),
            ("flag", @driver.SqlValue::Bool(true)),
            ("note", @driver.SqlValue::Text(raw_json_like_note)),
            ("meta", @driver.SqlValue::Text(orig_meta)),
          ]),
        ),
      )
    }

    // Verify MatchBorn `JsonObject` captured `TargetPk`
    let born_snap = drv.query(
      "SELECT \"snapshot\"::text FROM \"f09pg_inv\" WHERE \"id\" = 'inv_c'",
      [],
    )
    match born_snap[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => {
        let j = @text.parse_json_strict(s)
        assert_eq(
          @text.json_text(@text.json_with_sorted_keys(j)),
          "{\"born_id\":\"inv_c\"}",
        )
      }
      _ => fail("expected non-null born snapshot")
    }

    let extra_json_param = "{\"approved\":true,\"depth\":{\"n\":7}}"
    let reason_str = "manual \"audit\" 'ok' \\ done"

    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "settle_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("inv_c")),
          ("extra_json", @driver.SqlValue::Text(extra_json_param)),
          ("reason", @driver.SqlValue::Text(reason_str)),
          ("opt_null", @driver.SqlValue::Null),
        ]),
      ),
    )
    let mut saw_c = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::SetUpdateWithChangeTag {
        saw_c = true
      }
    }
    assert_true(saw_c)

    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "settle_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("inv_d")),
          ("extra_json", @driver.SqlValue::Text(extra_json_param)),
          ("reason", @driver.SqlValue::Text(reason_str)),
          ("opt_null", @driver.SqlValue::Null),
        ]),
      ),
    )
    let mut saw_d = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag {
        saw_d = true
      }
    }
    assert_true(saw_d)

    // Read both stored JSONB snapshots from PG
    let snap_c_raw = match
      drv.query(
        "SELECT \"snapshot\"::text FROM \"f09pg_inv\" WHERE \"id\" = 'inv_c'",
        [],
      )[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("missing snap_c")
    }
    let snap_d_raw = match
      drv.query(
        "SELECT \"snapshot\"::text FROM \"f09pg_inv\" WHERE \"id\" = 'inv_d'",
        [],
      )[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("missing snap_d")
    }

    let jc = @text.parse_json_strict(snap_c_raw)
    let jd = @text.parse_json_strict(snap_d_raw)

    // Compare Mode C vs Mode D canonical JSON (substituting only `self_id`: inv_c vs inv_d)
    let canon_c = @text.json_text(@text.json_with_sorted_keys(jc))
    let canon_d = @text.json_text(@text.json_with_sorted_keys(jd))
    assert_eq(
      canon_c.replace(old="inv_c", new="INV_X"),
      canon_d.replace(old="inv_d", new="INV_X"),
    )

    // Verify exact `s0` pre-image values & types (nested object NOT double-stringified; raw text NOT parsed)
    match jc {
      @json.Json::Object(m) => {
        assert_eq(m.get("prev_status"), Some(@json.Json::string("draft")))
        assert_eq(m.get("prev_flag"), Some(@json.Json::boolean(true)))
        assert_eq(
          m.get("prev_note"),
          Some(@json.Json::string(raw_json_like_note)),
        )
        assert_eq(m.get("reason"), Some(@json.Json::string(reason_str)))
        assert_eq(m.get("opt_null"), Some(@json.Json::null()))
        assert_eq(m.get("lit_null"), Some(@json.Json::null()))
        assert_eq(m.get("empty"), Some(@json.Json::object(Map([]))))
        match m.get("prev_amount") {
          Some(@json.Json::Number(n, ..)) =>
            assert_true(n > 123.44 && n < 123.46)
          _ => fail("expected prev_amount JSON number")
        }
        match m.get("prev_qty") {
          Some(@json.Json::Number(n, ..)) => assert_eq(n, 42.0)
          _ => fail("expected prev_qty JSON number")
        }
        match m.get("prev_meta") {
          Some(@json.Json::Object(mm)) =>
            assert_eq(mm.get("tier"), Some(@json.Json::string("gold")))
          _ => fail("expected prev_meta nested object")
        }
        match m.get("param_meta") {
          Some(@json.Json::Object(pm)) =>
            assert_eq(pm.get("approved"), Some(@json.Json::boolean(true)))
          _ => fail("expected param_meta nested object")
        }
        match m.get("nested") {
          Some(@json.Json::Object(nm)) => {
            assert_eq(
              nm.get("a'b"),
              Some(@json.Json::string("quote\"slash\\nl\njp日本語")),
            )
            assert_eq(nm.get("self_id"), Some(@json.Json::string("inv_c")))
          }
          _ => fail("expected nested object")
        }
      }
      _ => fail("expected JSON object")
    }

    // Verify Read Query `computed_projections` with `LEFT JOIN` `JoinCol`
    let qres = eng.query("q_f09_inv", input=@engine.QueryInput::new())
    assert_eq(qres.rows.length(), 2)
    for row in qres.rows {
      let rid = match p3s31_row_get(row, "id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing id in query row")
      }
      if rid == "inv_c" {
        let card_raw = match p3s31_row_get(row, "live_card") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => fail("expected live_card text for inv_c")
        }
        let cj = @text.parse_json_strict(card_raw)
        let canon = @text.json_text(@text.json_with_sorted_keys(cj))
        assert_eq(
          canon, "{\"empty\":{},\"status\":\"settled\",\"ref_label\":\"VIP\"}",
        )
      } else if rid == "inv_d" {
        // Under 3VL join witness (`#64`), `JsonObject` referencing an absent `LEFT JOIN` hop
        // evaluates to SQL `NULL` (3VL `UNKNOWN`) instead of a non-NULL `{"ref_label": null}` object.
        assert_eq(p3s31_row_get(row, "live_card"), Some(@driver.SqlValue::Null))
      } else {
        fail("unexpected row id \{rid}")
      }
    }
  })
}
