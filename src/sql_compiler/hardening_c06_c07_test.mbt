///|
/// SQL compiler unit tests for `M-02 / S2.2` (`C-06`, `C-07`, `N-02`, `N-03`):
/// - All 8 `ColumnValueType`s anonymization SQL (nullable `NULL`, non-null `Vector(dims)` zero
///   vector, per-`(t."id", col_name)` unique anonymization for `UniqueCols`/`SymmetricUnique`/
///   `_kp_nat_key`/`NeqCols`);
/// - Hidden accumulator reset (`_acc_sum_*`, `_acc_cnt_*`, `_acc_true_*`, `_acc_false_*`) for
///   derived `Personal` columns while NEVER zeroing `_kp_multiplicity` (`N-02`);
/// - Ascending PK `FOR UPDATE` locking in `SubjectEraseTable` for business tables and all 6
///   internal tables (`N-03`) with strictly 1 bound param `$1::text`.

///|
priv enum ScC0607Subj {
  Witness
}

///|
priv enum ScC0607Item {
  Witness
}

///|
priv enum ScC0607Kp {
  Witness
}

///|
test "hardening_c06_c07 sql_compiler: 8 ColumnValueTypes unique anon, hidden _acc_* reset without _kp_multiplicity, and ASC FOR UPDATE lock order" {
  let (
    auth_u,
    ent_u,
    (
      u_txt,
      u_i64,
      u_bool,
      u_dec,
      u_bytes,
      u_ts,
      u_json,
      u_vec,
      u_opt,
      u_sum,
      u_avg,
      u_wsum,
      u_any,
      u_all,
    ),
  ) = @ontology.define_entity(ScC0607Subj::Witness, "sc_c0607_u", fn(m) {
    let t = m.registered_personal_string(
      "p_txt",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let i = m.registered_personal_int(
      "p_i64",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let b = m.registered_personal_bool(
      "p_bool",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let d = m.registered_personal_decimal(
      "p_dec",
      precision=10,
      scale=2,
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let by = m.registered_personal_bytes(
      "p_bytes",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let ts = m.registered_personal_timestamp(
      "p_ts",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let js = m.registered_personal_json(
      "p_json",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let vc = m.registered_personal_vector(
      "p_vec",
      dims=4,
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let opt = m.registered_personal_string(
      "p_opt",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=true,
    )
    let d_sum = m.derived_personal_decimal(
      "d_sum",
      precision=12,
      scale=2,
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let d_avg = m.derived_personal_decimal(
      "d_avg",
      precision=12,
      scale=2,
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=true,
    )
    let d_wsum = m.derived_personal_decimal(
      "d_wsum",
      precision=12,
      scale=2,
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let d_any = m.derived_personal_bool(
      "d_any",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    let d_all = m.derived_personal_bool(
      "d_all",
      subject_entity="sc_c0607_u",
      subject_path=["id"],
      nullable=false,
    )
    (t, i, b, d, by, ts, js, vc, opt, d_sum, d_avg, d_wsum, d_any, d_all)
  })
  let _ = (u_txt, u_i64, u_bool, u_dec, u_bytes, u_ts, u_json, u_vec, u_opt)
  let (auth_it, _, (_it_u, it_amt, it_w, it_ok, _it_k)) = @ontology.define_entity(
    ScC0607Item::Witness,
    "sc_c0607_it",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let amt = m.registered_personal_decimal(
        "amt",
        precision=10,
        scale=2,
        subject_entity="sc_c0607_u",
        subject_path=["user_id"],
        nullable=false,
      )
      let w = m.registered_int("w")
      let ok = m.registered_personal_bool(
        "ok",
        subject_entity="sc_c0607_u",
        subject_path=["user_id"],
        nullable=false,
      )
      let k = m.fact_personal_string(
        "kp_key",
        subject_entity="sc_c0607_u",
        subject_path=["user_id"],
        nullable=false,
      )
      (uf, amt, w, ok, k)
    },
  )
  let (auth_kp, _, (_kp_u, _kp_k, kp_sum)) = @ontology.define_entity(
    ScC0607Kp::Witness,
    "sc_c0607_kp",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let k = m.fact_personal_string(
        "kp_key",
        subject_entity="sc_c0607_u",
        subject_path=["user_id"],
        nullable=false,
      )
      let s = m.derived_personal_decimal(
        "kp_sum",
        precision=12,
        scale=2,
        subject_entity="sc_c0607_u",
        subject_path=["user_id"],
        nullable=false,
      )
      (uf, k, s)
    },
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_c0607", entities=[
      auth_u.build_spec(
        uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_txt",
            cols=ReadOnlyArray::from_array(["p_txt"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_i64",
            cols=ReadOnlyArray::from_array(["p_i64"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_dec",
            cols=ReadOnlyArray::from_array(["p_dec"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_bytes",
            cols=ReadOnlyArray::from_array(["p_bytes"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_ts",
            cols=ReadOnlyArray::from_array(["p_ts"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_sc_json",
            cols=ReadOnlyArray::from_array(["p_json"]),
          ),
        ],
        derived=[
          auth_u.define_derived(
            u_sum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="sc_c0607_it",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(it_amt)),
              filter=None,
            ),
          ),
          auth_u.define_derived(
            u_avg,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="sc_c0607_it",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::Average(
                expr=@ontology.field_expr(it_amt),
                out_precision=12,
                out_scale=2,
                rounding=@ontology.RoundingMode::HalfUp,
              ),
              filter=None,
            ),
          ),
          auth_u.define_derived(
            u_wsum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="sc_c0607_it",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::WeightedSum(
                value=@ontology.field_expr(it_amt),
                weight=@ontology.field_expr(it_w),
              ),
              filter=None,
            ),
          ),
          auth_u.define_derived(
            u_any,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="sc_c0607_it",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::Any(@ontology.field_expr(it_ok)),
              filter=None,
            ),
          ),
          auth_u.define_derived(
            u_all,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="sc_c0607_it",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::Every(@ontology.field_expr(it_ok)),
              filter=None,
            ),
          ),
        ],
      ),
      auth_it.build_spec(foreign_keys=[
        {
          name: "fk_sc_it_u",
          child_fk_col: "user_id",
          target_entity: "sc_c0607_u",
          parent_ref_col: "id",
        },
      ]),
      auth_kp.build_spec(
        foreign_keys=[
          {
            name: "fk_sc_kp_u",
            child_fk_col: "user_id",
            target_entity: "sc_c0607_u",
            parent_ref_col: "id",
          },
        ],
        derived=[
          auth_kp.define_derived(
            kp_sum,
            @ontology.DerivedDef::keyed_projection(
              source_entity="sc_c0607_it",
              key_cols=["user_id", "kp_key"],
              value_expr=@ontology.field_expr(it_amt),
              reducer=Some(
                @ontology.ProjectionReducer::Sum(@ontology.field_expr(it_amt)),
              ),
            ),
          ),
        ],
      ),
    ]),
  ])

  let ep = plan.erasure_plan("sc_c0607_u").unwrap()
  let spec_u = plan.entity("sc_c0607_u").unwrap()
  let spec_kp = plan.entity("sc_c0607_kp").unwrap()

  // Find target for `sc_c0607_u` and `sc_c0607_kp`
  for tgt in ep.targets {
    if tgt.entity == "sc_c0607_u" {
      match @sql_compiler.compile_subject_erase_business_table_op(spec_u, tgt) {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => {
          // Ascending FOR UPDATE CTE
          assert_true(
            sql.contains(
              "ORDER BY _e.\"id\" COLLATE \"C\" ASC FOR UPDATE OF _e",
            ),
          )
          assert_true(sql.contains("$1::text"))
          assert_false(sql.contains("$2"))
          // Unique per-(id, col) expressions for Text, Int64, Decimal, Bytes, TimestampMs, Json
          assert_true(sql.contains("md5(t.\"id\"::text || ':p_txt')"))
          assert_true(sql.contains("md5(t.\"id\"::text || ':p_i64')"))
          assert_true(sql.contains("md5(t.\"id\"::text || ':p_dec')"))
          assert_true(
            sql.contains("decode(md5(t.\"id\"::text || ':p_bytes'), 'hex')"),
          )
          assert_true(sql.contains("md5(t.\"id\"::text || ':p_ts')"))
          assert_true(
            sql.contains(
              "jsonb_build_object('_erased', md5(t.\"id\"::text || ':p_json'))",
            ),
          )
          // Non-null non-unique Vector(4) -> zero vector, nullable -> NULL
          assert_true(sql.contains("'[0,0,0,0]'::vector"))
          assert_true(sql.contains("\"p_opt\" = NULL"))
          // C-06 hidden accumulators reset
          assert_true(sql.contains("\"_acc_sum_d_sum\" = 0"))
          assert_true(sql.contains("\"_acc_sum_d_avg\" = 0"))
          assert_true(sql.contains("\"_acc_cnt_d_avg\" = 0"))
          assert_true(sql.contains("\"_acc_sum_d_wsum\" = 0"))
          assert_true(sql.contains("\"_acc_true_d_any\" = 0"))
          assert_true(sql.contains("\"_acc_false_d_all\" = 0"))
        }
        _ => fail("expected SubjectEraseTable")
      }
    } else if tgt.entity == "sc_c0607_kp" {
      match
        @sql_compiler.compile_subject_erase_business_table_op(spec_kp, tgt) {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => {
          // `_kp_nat_key` column `kp_key` gets unique anonymization
          assert_true(sql.contains("md5(t.\"id\"::text || ':kp_key')"))
          // Derived Personal KP Sum(Decimal) resets `_acc_sum_kp_sum`
          assert_true(sql.contains("\"_acc_sum_kp_sum\" = 0"))
          // N-02: MUST NEVER zero `_kp_multiplicity`!
          assert_false(sql.contains("\"_kp_multiplicity\""))
        }
        _ => fail("expected SubjectEraseTable")
      }
    }
  }

  // All 6 internal erasure ops lock in ascending PK order with single `$1::text`
  let int_ops : Array[@sql_compiler.SqlPlanOp] = [
    @sql_compiler.compile_subject_erase_change_table_op(ep),
    @sql_compiler.compile_subject_erase_outbox_table_op(ep),
    @sql_compiler.compile_subject_erase_idempotency_table_op(ep),
    @sql_compiler.compile_subject_erase_receipt_table_op(ep),
    @sql_compiler.compile_subject_erase_causal_root_table_op(ep),
    @sql_compiler.compile_subject_erase_ep_attempt_table_op(ep),
  ]
  for op in int_ops {
    match op {
      @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => {
        assert_true(sql.contains("ORDER BY"))
        assert_true(sql.contains("FOR UPDATE"))
        assert_true(sql.contains("$1::text"))
        assert_false(sql.contains("$2"))
      }
      _ => fail("expected SubjectEraseTable")
    }
  }
}
