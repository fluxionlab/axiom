///|
/// M-02 / S2.1 Real PostgreSQL 18.7 (`native` + `js`) comprehensive verification suite:
/// 1. Multi-column natural key deduplicated standalone pre-statement `_GroupAnchor_` aggregation
///    (insert, update, key-change, late host birth, PG concurrent race).
/// 2. Deferred FK `(child_fk_col, parent_ref_col)` child-then-parent same-tx exact-once reverse
///    index backfill (covering `id` and non-PK unique `code` with decoy PK zero-touch).
/// 3. `NUMERIC(38, s_in)` persistent wide accumulator materialized `Sum / Average` with
///    `* '<10^-s_out>'::numeric` `0-ULP` five-mode exact rounding (positive/negative,
///    `NUMERIC(18, 17)`, `20 * 9e17`, empty->NULL, `eval.mbt` parity).
/// 4. Complete same-row scalar & aggregate operators (`WeightedSum`, `Any`, `Every`, `substring`,
///    topological substitution, div-by-zero `NULL`).
/// 5. Full-child-write host-locking `Latest / Earliest` (`ASC NULLS FIRST` / `DESC NULLS LAST`,
///    `"id" COLLATE "C" ASC` tie-break, non-record-breaking lock & `_version` bump + `DEF-C23-01`
///    zero-extra-SELECT `_new_ver` propagation, multi-host `CROSS JOIN LATERAL ... LIMIT 1`
///    degrade/filter-exit/migration/late-birth fallback, PG concurrent anti-drift race).
/// 6. `O(1)` SQL / `total_bound_params` / `normalized_sql_templates` invariance across
///    `M in {1, 20, 1000}` and high-cardinality `EXPLAIN (COSTS OFF)` `0 Seq Scan`.

///|
enum S21NatHost {
  Witness
}

///|
enum S21NatItem {
  Witness
}

///|
enum S21DefParent {
  Witness
}

///|
enum S21DefChild {
  Witness
}

///|
enum S21DefIdParent {
  Witness
}

///|
enum S21DefIdChild {
  Witness
}

///|
enum S21AvgHost {
  Witness
}

///|
enum S21AvgEntry {
  Witness
}

///|
enum S21OpsHost {
  Witness
}

///|
enum S21OpsLine {
  Witness
}

///|
enum S21ExtHost {
  Witness
}

///|
enum S21ExtEvent {
  Witness
}

///|
enum S21FoldHost {
  Witness
}

///|
enum S21FoldItem {
  Witness
}

///|
async fn s21_reset_public_schema(drv : &@driver.DatabaseDriver) -> Unit {
  let _ = drv.execute("DROP SCHEMA public CASCADE", [])
  let _ = drv.execute("CREATE SCHEMA public", [])
}

///|
fn s21_row_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(n)) => n.to_string()
    Some(@driver.SqlValue::Bool(b)) => if b { "true" } else { "false" }
    Some(@driver.SqlValue::Null) => "<NULL>"
    Some(v) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) => s21_fmt_dec(u, sc)
        None => "<OTHER>"
      }
    None => "<MISSING>"
  }
}

///|
fn s21_fmt_dec(u : @bigint.BigInt, scale : Int32) -> String {
  if scale <= 0 {
    return u.to_string()
  }
  let raw = u.to_string()
  let neg = raw.has_prefix("-")
  let digits = if neg { raw.clamped_view(start=1).to_owned() } else { raw }
  let buf = StringBuilder()
  if neg {
    buf.write_char('-')
  }
  let s = scale.to_int()
  if digits.length() <= s {
    buf.write_string("0.")
    for _i = 0; _i < s - digits.length(); _i = _i + 1 {
      buf.write_char('0')
    }
    buf.write_string(digits)
  } else {
    let split = digits.length() - s
    buf.write_string(digits.clamped_view(end=split).to_owned())
    buf.write_char('.')
    buf.write_string(digits.clamped_view(start=split).to_owned())
  }
  buf.to_string()
}

///|
fn s21_row_int(row : @driver.SqlRow, col : String) -> Int64 {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => n
    Some(@driver.SqlValue::Text(s)) => {
      let mut neg = false
      let mut acc : Int64 = 0L
      let mut i = 0
      for ch in s {
        if i == 0 && ch == '-' {
          neg = true
        } else if ch >= '0' && ch <= '9' {
          acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
        }
        i = i + 1
      }
      if neg {
        -acc
      } else {
        acc
      }
    }
    _ => -999999L
  }
}

///|
fn s21_row_bool(row : @driver.SqlRow, col : String) -> Bool {
  match row.get(col) {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Text(s)) => s == "true" || s == "t"
    _ => false
  }
}

///|
fn s21_find_row(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if s21_row_str(r, "id") == id {
      return r
    }
  }
  abort("row not found: \{id}")
}

///|
async fn s21_assert_no_seq_scan(
  drv : &@driver.DatabaseDriver,
  label : String,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit {
  if sql.has_prefix("LOCK TABLE ") {
    return
  }
  let tx = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let explain_rows = tx.query("EXPLAIN (COSTS OFF) \{sql}", params)
  let buf = StringBuilder()
  for r in explain_rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(line)) => {
        buf.write_string(line)
        buf.write_char('\n')
      }
      _ => ()
    }
  }
  drv.rollback(tx)
  let plan_text = buf.to_string()
  if plan_text.contains("Seq Scan") {
    abort(
      "EXPLAIN Seq Scan detected on [\{label}]:\nSQL: \{sql}\nPLAN:\n\{plan_text}",
    )
  }
}

///|
fn build_s21_natkey_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_h, _ent_h, (h_tenant, h_year, h_cnt, h_sum)) = @ontology.define_entity(
    S21NatHost::Witness,
    "nat_summary",
    fn(m) {
      let tenant = m.fact_string("tenant_id")
      let year = m.fact_int("year")
      let cnt = m.derived_int("cnt")
      let sum = m.derived_int("total_amt")
      (tenant, year, cnt, sum)
    },
  )
  let (auth_i, _ent_i, (i_tenant, i_year, i_batch, i_amt)) = @ontology.define_entity(
    S21NatItem::Witness,
    "nat_entry",
    fn(m) {
      let tenant = m.registered_string("tenant_id")
      let year = m.registered_int("year")
      let batch = m.fact_string("batch_tag")
      let amt = m.registered_int("amt")
      (tenant, year, batch, amt)
    },
  )
  let fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
    @ontology.FkPair::new("year", parent_ref_col="year"),
  ])
  let h_spec = auth_h.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_nat_summary_ty",
        cols=ReadOnlyArray::from_array(["tenant_id", "year"]),
      ),
    ],
    derived=[
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_entry",
          group_by_fks=fks,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_entry",
          group_by_fks=fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(i_amt)),
          filter=None,
        ),
      ),
    ],
  )
  let i_spec = auth_i.build_spec()

  let b_host = auth_h.export_birth(
    "birth_host",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_tenant, @ontology.Expr::Param("tenant_id")),
      @ontology.birth_set(auth_h, h_year, @ontology.Expr::Param("year")),
    ]),
  )
  let b_item_batch = auth_i.export_birth(
    "birth_entry_batch",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_i,
        i_tenant,
        @ontology.Expr::ArgField("tenant_id"),
      ),
      @ontology.birth_set(auth_i, i_year, @ontology.Expr::ArgField("year")),
      @ontology.birth_set(auth_i, i_batch, @ontology.Expr::ArgField("batch")),
      @ontology.birth_set(auth_i, i_amt, @ontology.Expr::ArgField("amt")),
    ]),
  )
  let t_upd_amt = auth_i.export_transition(
    "upd_amt",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("new_amt")),
    ]),
  )
  let t_rekey = auth_i.export_transition(
    "rekey_entry",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_i, i_tenant, @ontology.Expr::Param("new_tenant")),
      @ontology.patch_set(auth_i, i_year, @ontology.Expr::Param("new_year")),
    ]),
  )

  let inter_born_host = @ontology.InteractionDecl::new(
    "create_summary",
    params=[
      {
        name: "hid",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "tenant_id",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "year",
        value_type: @ontology.ColumnValueType::Int64,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_birth_action(
        "act_born_host",
        b_host,
        id_expr=@ontology.Expr::Param("hid"),
      ),
    ],
    outcome=@ontology.OutcomeSpec::CreatedIds(entity="nat_summary"),
  )
  let inter_add_entries = @ontology.InteractionDecl::new(
    "add_entries",
    actions=[
      @ontology.bind_birth_action(
        "act_add_entries",
        b_item_batch,
        id_expr=@ontology.Expr::ArgField("id"),
        is_batch=true,
      ),
    ],
    outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="nat_summary"),
  )
  let inter_upd_batch = @ontology.InteractionDecl::new(
    "update_entries_amt",
    params=[
      {
        name: "batch",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "new_amt",
        value_type: @ontology.ColumnValueType::Int64,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "act_upd_amt",
        t_upd_amt,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="batch_tag",
          scalar=@ontology.ScalarRef::ParamScalar("batch"),
          extra_filter=None,
        ),
      ),
    ],
    outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="nat_summary"),
  )
  let inter_rekey_batch = @ontology.InteractionDecl::new(
    "rekey_entries_batch",
    params=[
      {
        name: "batch",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "new_tenant",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "new_year",
        value_type: @ontology.ColumnValueType::Int64,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "act_rekey",
        t_rekey,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="batch_tag",
          scalar=@ontology.ScalarRef::ParamScalar("batch"),
          extra_filter=None,
        ),
      ),
    ],
    outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="nat_summary"),
  )
  let _ = i_batch
  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_natkey", entities=[h_spec, i_spec], interactions=[
      inter_born_host, inter_add_entries, inter_upd_batch, inter_rekey_batch,
    ]),
  ])
}

///|
fn build_s21_deferred_fk_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_p, ent_p, (p_code, p_cnt, p_sum, p_avg, p_lat)) = @ontology.define_entity(
    S21DefParent::Witness,
    "def_parent",
    fn(m) {
      let code = m.fact_string("code")
      let cnt = m.derived_int("cnt")
      let sum = m.derived_decimal("sum_amt", precision=18, scale=2)
      let avg = m.derived_decimal(
        "avg_amt",
        precision=18,
        scale=2,
        nullable=true,
      )
      let lat = m.derived_int("latest_val", nullable=true)
      (code, cnt, sum, avg, lat)
    },
  )
  let (auth_c, _ent_c, (c_pcode, c_amt, c_ts, c_val)) = @ontology.define_entity(
    S21DefChild::Witness,
    "def_child",
    fn(m) {
      let pcode = m.fact_ref(ent_p, "parent_code", parent_ref_col="code")
      let amt = m.fact_decimal("amt", precision=18, scale=2)
      let ts = m.fact_int("ts")
      let val = m.fact_int("val")
      (pcode, amt, ts, val)
    },
  )
  let fk = ReadOnlyArray::from_array([
    @ontology.FkPair::new("parent_code", parent_ref_col="code"),
  ])
  let p_spec = auth_p.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_def_parent_code",
        cols=ReadOnlyArray::from_array(["code"]),
      ),
    ],
    derived=[
      auth_p.define_derived(
        p_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="def_child",
          group_by_fks=fk,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="def_child",
          group_by_fks=fk,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(c_amt)),
          filter=None,
        ),
      ),
      auth_p.define_derived(
        p_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="def_child",
          group_by_fks=fk,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(c_amt),
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=2,
          ),
          filter=None,
        ),
      ),
      auth_p.define_derived(
        p_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="def_child",
          group_by_fks=fk,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
    ],
  )
  let c_spec = auth_c.build_spec()
  let _ = c_ts
  let _ = c_val

  let b_child = auth_c.export_birth(
    "birth_child",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_pcode, @ontology.Expr::ArgField("pcode")),
      @ontology.birth_set(auth_c, c_amt, @ontology.Expr::ArgField("amt")),
      @ontology.birth_set(auth_c, c_ts, @ontology.Expr::ArgField("ts")),
      @ontology.birth_set(auth_c, c_val, @ontology.Expr::ArgField("val")),
    ]),
  )
  let b_parent = auth_p.export_birth(
    "birth_parent",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_p, p_code, @ontology.Expr::Param("new_code")),
    ]),
  )
  let inter_child_then_parent = @ontology.InteractionDecl::new(
    "child_then_parent_same_layer",
    params=[
      {
        name: "new_pid",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "new_code",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_birth_action(
        "act_children",
        b_child,
        id_expr=@ontology.Expr::ArgField("id"),
        is_batch=true,
      ),
      @ontology.bind_birth_action(
        "act_parent",
        b_parent,
        id_expr=@ontology.Expr::Param("new_pid"),
      ),
    ],
    outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="def_parent"),
  )
  let inter_orphan = @ontology.InteractionDecl::new("insert_orphan_child", actions=[
    @ontology.bind_birth_action(
      "act_orphan",
      b_child,
      id_expr=@ontology.Expr::ArgField("id"),
      is_batch=true,
    ),
  ])
  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_def_fk", entities=[p_spec, c_spec], interactions=[
      inter_child_then_parent, inter_orphan,
    ]),
  ])
}

///|
fn build_s21_decimal_5mode_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (
    auth_h,
    ent_h,
    (_h_name, h_hu, h_he, h_fl, h_cl, h_tr, h_hp17, h_big_avg, h_big_sum),
  ) = @ontology.define_entity(S21AvgHost::Witness, "avg_host", fn(m) {
    let name = m.fact_string("name")
    let hu = m.derived_decimal("avg_hu", precision=18, scale=0, nullable=true)
    let he = m.derived_decimal("avg_he", precision=18, scale=0, nullable=true)
    let fl = m.derived_decimal("avg_fl", precision=18, scale=0, nullable=true)
    let cl = m.derived_decimal("avg_cl", precision=18, scale=0, nullable=true)
    let tr = m.derived_decimal("avg_tr", precision=18, scale=0, nullable=true)
    let hp17 = m.derived_decimal(
      "avg_hp17",
      precision=18,
      scale=17,
      nullable=true,
    )
    let big_avg = m.derived_decimal(
      "big_avg",
      precision=18,
      scale=0,
      nullable=true,
    )
    let big_sum = m.derived_decimal("big_sum", precision=22, scale=0)
    (name, hu, he, fl, cl, tr, hp17, big_avg, big_sum)
  })
  let (auth_e, _ent_e, (e_hid, e_active, e_v, e_hp17, e_big)) = @ontology.define_entity(
    S21AvgEntry::Witness,
    "avg_entry",
    fn(m) {
      let hid = m.registered_ref(ent_h, "host_id")
      let active = m.registered_bool("active")
      let v = m.registered_decimal("v", precision=18, scale=2, nullable=true)
      let hp17 = m.registered_decimal(
        "hp17",
        precision=18,
        scale=17,
        nullable=true,
      )
      let big = m.registered_decimal(
        "big",
        precision=18,
        scale=0,
        nullable=true,
      )
      (hid, active, v, hp17, big)
    },
  )
  let fk = ReadOnlyArray::from_array([@ontology.FkPair::new("host_id")])
  let flt = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(e_active),
      @ontology.Expr::LitBool(true),
    ),
  )
  let h_spec = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_hu,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_v),
          rounding=@ontology.RoundingMode::HalfUp,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_he,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_v),
          rounding=@ontology.RoundingMode::HalfEven,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_fl,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_v),
          rounding=@ontology.RoundingMode::Floor,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_cl,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_v),
          rounding=@ontology.RoundingMode::Ceil,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_tr,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_v),
          rounding=@ontology.RoundingMode::Truncate,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_hp17,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_hp17),
          rounding=@ontology.RoundingMode::HalfUp,
          out_precision=18,
          out_scale=17,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_big_avg,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Average(
          expr=@ontology.field_expr(e_big),
          rounding=@ontology.RoundingMode::HalfEven,
          out_precision=18,
          out_scale=0,
        ),
        filter=flt,
      ),
    ),
    auth_h.define_derived(
      h_big_sum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="avg_entry",
        group_by_fks=fk,
        agg=@ontology.AggOp::Sum(@ontology.field_expr(e_big)),
        filter=flt,
      ),
    ),
  ])
  let e_spec = auth_e.build_spec()

  let b_host = auth_h.export_birth(
    "birth_avg_host",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, _h_name, @ontology.Expr::Param("name")),
    ]),
  )
  let b_entry = auth_e.export_birth(
    "birth_avg_entry",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_e, e_hid, @ontology.Expr::ArgField("host_id")),
      @ontology.birth_set(auth_e, e_active, @ontology.Expr::ArgField("active")),
      @ontology.birth_set(auth_e, e_v, @ontology.Expr::ArgField("v")),
      @ontology.birth_set(auth_e, e_hp17, @ontology.Expr::ArgField("hp17")),
      @ontology.birth_set(auth_e, e_big, @ontology.Expr::ArgField("big")),
    ]),
  )
  let t_deactivate = auth_e.export_transition(
    "deactivate_entry",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_active, @ontology.Expr::LitBool(false)),
    ]),
  )
  let t_move_host = auth_e.export_transition(
    "move_entry_host",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_hid, @ontology.Expr::Param("new_hid")),
    ]),
  )
  let t_set_big = auth_e.export_transition(
    "set_entry_big",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_big, @ontology.Expr::Param("new_big")),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_dec5", entities=[h_spec, e_spec], interactions=[
      @ontology.InteractionDecl::new(
        "create_avg_host",
        params=[
          {
            name: "hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "name",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "act_bh",
            b_host,
            id_expr=@ontology.Expr::Param("hid"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "add_avg_entries",
        actions=[
          @ontology.bind_birth_action(
            "act_be",
            b_entry,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="avg_host"),
      ),
      @ontology.InteractionDecl::new(
        "deactivate_for_host",
        params=[
          {
            name: "hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_deact",
            t_deactivate,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="host_id",
              scalar=@ontology.ScalarRef::ParamScalar("hid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "move_entry",
        params=[
          {
            name: "eid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_move",
            t_move_host,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("eid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "set_big_val",
        params=[
          {
            name: "eid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_big",
            value_type: @ontology.ColumnValueType::Decimal(
              precision=18,
              scale=0,
            ),
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_set_big",
            t_set_big,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("eid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
}

///|
fn build_s21_ops_scalar_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_h, ent_h, (h_code, h_denom, h_wsum, h_any, h_every, h_tag, h_ratio)) = @ontology.define_entity(
    S21OpsHost::Witness,
    "ops_host",
    fn(m) {
      let code = m.fact_string("code")
      let denom = m.registered_int("denom")
      let wsum = m.derived_decimal("wsum", precision=22, scale=2)
      let any_ok = m.derived_bool("any_ok")
      let all_ok = m.derived_bool("all_ok")
      let tag = m.derived_string("short_tag")
      let ratio = m.derived_decimal(
        "ratio",
        precision=18,
        scale=2,
        nullable=true,
      )
      (code, denom, wsum, any_ok, all_ok, tag, ratio)
    },
  )
  let (
    auth_l,
    _ent_l,
    (l_hid, l_price, l_qty, l_ok, l_label, l_prefix, l_sub_tag),
  ) = @ontology.define_entity(S21OpsLine::Witness, "ops_line", fn(m) {
    let hid = m.registered_ref(ent_h, "host_id")
    let price = m.registered_decimal("price", precision=18, scale=2)
    let qty = m.registered_int("qty")
    let ok = m.registered_bool("ok", nullable=true)
    let label = m.registered_string("label")
    let prefix = m.derived_string("prefix")
    let sub_tag = m.derived_string("sub_tag")
    (hid, price, qty, ok, label, prefix, sub_tag)
  })
  let fk = ReadOnlyArray::from_array([@ontology.FkPair::new("host_id")])
  let h_spec = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_wsum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="ops_line",
        group_by_fks=fk,
        agg=@ontology.AggOp::WeightedSum(
          value=@ontology.field_expr(l_price),
          weight=@ontology.field_expr(l_qty),
        ),
        filter=None,
      ),
    ),
    auth_h.define_derived(
      h_any,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="ops_line",
        group_by_fks=fk,
        agg=@ontology.AggOp::Any(@ontology.field_expr(l_ok)),
        filter=None,
      ),
    ),
    auth_h.define_derived(
      h_every,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="ops_line",
        group_by_fks=fk,
        agg=@ontology.AggOp::Every(@ontology.field_expr(l_ok)),
        filter=None,
      ),
    ),
    auth_h.define_derived(
      h_tag,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Substring(start=0, length=3),
            @ontology.field_expr(h_code),
          ),
          @ontology.Expr::LitString("-OK"),
        ),
      ),
    ),
    auth_h.define_derived(
      h_ratio,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Div,
          @ontology.field_expr(h_wsum),
          @ontology.field_expr(h_denom),
        ),
      ),
    ),
  ])
  let l_spec = auth_l.build_spec(derived=[
    auth_l.define_derived(
      l_prefix,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::Substring(start=0, length=3),
          @ontology.field_expr(l_label),
        ),
      ),
    ),
    auth_l.define_derived(
      l_sub_tag,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(l_prefix),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString(":"),
            @ontology.Expr::Unary(
              @ontology.UnaryOp::Substring(start=3, length=2),
              @ontology.field_expr(l_label),
            ),
          ),
        ),
      ),
    ),
  ])

  let b_host = auth_h.export_birth(
    "birth_ops_host",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_code, @ontology.Expr::Param("code")),
      @ontology.birth_set(auth_h, h_denom, @ontology.Expr::Param("denom")),
    ]),
  )
  let b_line = auth_l.export_birth(
    "birth_ops_line",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_l, l_hid, @ontology.Expr::ArgField("host_id")),
      @ontology.birth_set(auth_l, l_price, @ontology.Expr::ArgField("price")),
      @ontology.birth_set(auth_l, l_qty, @ontology.Expr::ArgField("qty")),
      @ontology.birth_set(auth_l, l_ok, @ontology.Expr::ArgField("ok")),
      @ontology.birth_set(auth_l, l_label, @ontology.Expr::ArgField("label")),
    ]),
  )
  let t_upd_line = auth_l.export_transition(
    "upd_ops_line",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_l, l_ok, @ontology.Expr::Param("new_ok")),
      @ontology.patch_set(auth_l, l_hid, @ontology.Expr::Param("new_hid")),
      @ontology.patch_set(auth_l, l_label, @ontology.Expr::Param("new_label")),
    ]),
  )
  let t_set_denom = auth_h.export_transition(
    "set_denom",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_denom, @ontology.Expr::Param("denom")),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_ops", entities=[h_spec, l_spec], interactions=[
      @ontology.InteractionDecl::new(
        "create_ops_host",
        params=[
          {
            name: "hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "code",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "denom",
            value_type: @ontology.ColumnValueType::Int64,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "act_bh",
            b_host,
            id_expr=@ontology.Expr::Param("hid"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new("add_ops_lines", actions=[
        @ontology.bind_birth_action(
          "act_bl",
          b_line,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
        ),
      ]),
      @ontology.InteractionDecl::new(
        "update_ops_line",
        params=[
          {
            name: "lid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_ok",
            value_type: @ontology.ColumnValueType::Bool,
            required: false,
          },
          {
            name: "new_hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_label",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_ul",
            t_upd_line,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("lid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "update_denom",
        params=[
          {
            name: "hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "denom",
            value_type: @ontology.ColumnValueType::Int64,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_ud",
            t_set_denom,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("hid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
}

///|
fn build_s21_extremum_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_h, ent_h, (h_code, h_lat, h_ear, h_cnt)) = @ontology.define_entity(
    S21ExtHost::Witness,
    "ext_host",
    fn(m) {
      let code = m.fact_string("code")
      let lat = m.derived_int("latest_val", nullable=true)
      let ear = m.derived_int("earliest_val", nullable=true)
      let cnt = m.derived_int("active_cnt")
      (code, lat, ear, cnt)
    },
  )
  let (auth_e, _ent_e, (e_hcode, e_batch, e_active, e_ts, e_val)) = @ontology.define_entity(
    S21ExtEvent::Witness,
    "ext_event",
    fn(m) {
      let hcode = m.registered_ref(ent_h, "host_code", parent_ref_col="code")
      let batch = m.fact_string("batch_tag")
      let active = m.registered_bool("active")
      let ts = m.registered_int("ts", nullable=true)
      let val = m.registered_int("val")
      (hcode, batch, active, ts, val)
    },
  )
  let fk = ReadOnlyArray::from_array([
    @ontology.FkPair::new("host_code", parent_ref_col="code"),
  ])
  let flt = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(e_active),
      @ontology.Expr::LitBool(true),
    ),
  )
  let h_spec = auth_h.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_ext_host_code",
        cols=ReadOnlyArray::from_array(["code"]),
      ),
    ],
    derived=[
      auth_h.define_derived(
        h_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="ext_event",
          group_by_fks=fk,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=flt,
        ),
      ),
      auth_h.define_derived(
        h_ear,
        @ontology.DerivedDef::Extremum(
          source_entity="ext_event",
          group_by_fks=fk,
          kind=@ontology.ExtremumKind::Earliest,
          order_col="ts",
          value_col="val",
          filter=flt,
        ),
      ),
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="ext_event",
          group_by_fks=fk,
          agg=@ontology.AggOp::Count,
          filter=flt,
        ),
      ),
    ],
  )
  let e_spec = auth_e.build_spec()
  let _ = e_batch

  let b_host = auth_h.export_birth(
    "birth_ext_host",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_code, @ontology.Expr::Param("code")),
    ]),
  )
  let b_evt = auth_e.export_birth(
    "birth_ext_event",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_e, e_hcode, @ontology.Expr::ArgField("hcode")),
      @ontology.birth_set(auth_e, e_batch, @ontology.Expr::ArgField("batch")),
      @ontology.birth_set(auth_e, e_active, @ontology.Expr::ArgField("active")),
      @ontology.birth_set(auth_e, e_ts, @ontology.Expr::ArgField("ts")),
      @ontology.birth_set(auth_e, e_val, @ontology.Expr::ArgField("val")),
    ]),
  )
  let t_upd_evt = auth_e.export_transition(
    "upd_ext_event",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_hcode, @ontology.Expr::Param("new_hcode")),
      @ontology.patch_set(auth_e, e_active, @ontology.Expr::Param("new_active")),
      @ontology.patch_set(auth_e, e_ts, @ontology.Expr::Param("new_ts")),
      @ontology.patch_set(auth_e, e_val, @ontology.Expr::Param("new_val")),
    ]),
  )
  let t_deact_batch = auth_e.export_transition(
    "deact_ext_batch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_active, @ontology.Expr::LitBool(false)),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_ext", entities=[h_spec, e_spec], interactions=[
      @ontology.InteractionDecl::new(
        "create_ext_host",
        params=[
          {
            name: "hid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "code",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "act_bh",
            b_host,
            id_expr=@ontology.Expr::Param("hid"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "add_ext_events",
        actions=[
          @ontology.bind_birth_action(
            "act_be",
            b_evt,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="ext_host"),
      ),
      @ontology.InteractionDecl::new(
        "update_ext_event",
        params=[
          {
            name: "eid",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_hcode",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "new_active",
            value_type: @ontology.ColumnValueType::Bool,
            required: true,
          },
          {
            name: "new_ts",
            value_type: @ontology.ColumnValueType::Int64,
            required: false,
          },
          {
            name: "new_val",
            value_type: @ontology.ColumnValueType::Int64,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_ue",
            t_upd_evt,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("eid"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="ext_host"),
      ),
      @ontology.InteractionDecl::new(
        "deactivate_ext_batch",
        params=[
          {
            name: "batch",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "act_db",
            t_deact_batch,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="batch_tag",
              scalar=@ontology.ScalarRef::ParamScalar("batch"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="ext_host"),
      ),
    ]),
  ])
}

///|
/// Reuses 1 isolated PostgreSQL 18.7 database across all M-02 / S2.1 tests (fast & 0 residual DBs).
async test "m02_s21_all: natural-key _GroupAnchor_, deferred-FK backfill, NUMERIC(38,s) 5-mode 0-ULP, WeightedSum/Any/Every/substring, Latest/Earliest, O(1) SQL & 0 Seq Scan" {
  @driver.with_isolated_pg_db("s21_suite", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap = @kernel.Cap::mint()

    // =========================================================================
    // [S2.1-01] Multi-column natural key `_GroupAnchor_` dedup, insert/update/rekey,
    //           late host birth, and real PG 18 concurrent race (D-05.1)
    // =========================================================================
    s21_reset_public_schema(pg)
    let nat_plan = build_s21_natkey_plan()
    let nat_counter = @driver.CountingDriver::new(pg)
    let nat_counter_drv : &@driver.DatabaseDriver = nat_counter
    let nat_eng = @engine.Engine::open(nat_counter_drv, nat_plan)

    // 1a. Create host (t1, 2026) and (t2, 2026)
    let _ = nat_eng.dispatch(
      "create_summary",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("s_t1_2026")),
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("year", @driver.SqlValue::Int(2026L)),
        ]),
      ),
    )
    let _ = nat_eng.dispatch(
      "create_summary",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("s_t2_2026")),
          ("tenant_id", @driver.SqlValue::Text("t2")),
          ("year", @driver.SqlValue::Int(2026L)),
        ]),
      ),
    )

    // 1b. Batch insert multiple duplicate-key entries (t1, 2026) + entries for NOT-YET-BORN host (t3, 2026)
    nat_counter.reset()
    let add_res = nat_eng.dispatch(
      "add_entries",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_add_entries",
            [
              Map([
                ("id", @driver.SqlValue::Text("e1")),
                ("tenant_id", @driver.SqlValue::Text("t1")),
                ("year", @driver.SqlValue::Int(2026L)),
                ("batch", @driver.SqlValue::Text("b1")),
                ("amt", @driver.SqlValue::Int(10L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("e2")),
                ("tenant_id", @driver.SqlValue::Text("t1")),
                ("year", @driver.SqlValue::Int(2026L)),
                ("batch", @driver.SqlValue::Text("b1")),
                ("amt", @driver.SqlValue::Int(25L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("e3")),
                ("tenant_id", @driver.SqlValue::Text("t3")),
                ("year", @driver.SqlValue::Int(2026L)),
                ("batch", @driver.SqlValue::Text("b_late")),
                ("amt", @driver.SqlValue::Int(40L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("e4")),
                ("tenant_id", @driver.SqlValue::Text("t3")),
                ("year", @driver.SqlValue::Int(2026L)),
                ("batch", @driver.SqlValue::Text("b_late")),
                ("amt", @driver.SqlValue::Int(60L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let m_add = nat_counter.snapshot()
    assert_eq(m_add.tx_attempts, 1)
    assert_eq(m_add.committed_tx, 1)
    // Verify standalone deduplicated `_GroupAnchor_` pre-statement ran FIRST with GROUP BY & ORDER BY COLLATE "C"!
    assert_true(m_add.normalized_sql_templates.length() >= 2)
    assert_true(m_add.normalized_sql_templates[0].contains("\"_GroupAnchor_\""))
    assert_true(m_add.normalized_sql_templates[0].contains("GROUP BY"))
    assert_true(m_add.normalized_sql_templates[0].contains("COLLATE \"C\" ASC"))
    let sum_rows_1 = nat_eng.read_table("nat_summary")
    let r_t1 = s21_find_row(sum_rows_1, "s_t1_2026")
    assert_eq(s21_row_int(r_t1, "cnt"), 2L)
    assert_eq(s21_row_int(r_t1, "total_amt"), 35L)
    assert_eq(s21_row_int(r_t1, "_version"), 2L)
    assert_eq(
      add_res.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="nat_summary", version=2L),
    )

    // 1c. Late host birth for (t3, 2026) -> standalone `_GroupAnchor_` + single indexed recompute (100, NOT 0/200)
    nat_counter.reset()
    let _ = nat_eng.dispatch(
      "create_summary",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("s_t3_2026")),
          ("tenant_id", @driver.SqlValue::Text("t3")),
          ("year", @driver.SqlValue::Int(2026L)),
        ]),
      ),
    )
    let m_late = nat_counter.snapshot()
    assert_true(
      m_late.normalized_sql_templates[0].contains("\"_GroupAnchor_\""),
    )
    let r_t3 = s21_find_row(nat_eng.read_table("nat_summary"), "s_t3_2026")
    assert_eq(s21_row_int(r_t3, "cnt"), 2L)
    assert_eq(s21_row_int(r_t3, "total_amt"), 100L)

    // 1d. Value update + multi-column natural key change (`(t1, 2026) -> (t2, 2026)`)
    let _ = nat_eng.dispatch(
      "update_entries_amt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("batch", @driver.SqlValue::Text("b1")),
          ("new_amt", @driver.SqlValue::Int(50L)),
        ]),
      ),
    )
    let r_t1_upd = s21_find_row(nat_eng.read_table("nat_summary"), "s_t1_2026")
    assert_eq(s21_row_int(r_t1_upd, "total_amt"), 100L)

    nat_counter.reset()
    let rekey_res = nat_eng.dispatch(
      "rekey_entries_batch",
      input=@engine.DispatchInput::new(
        params=Map([
          ("batch", @driver.SqlValue::Text("b1")),
          ("new_tenant", @driver.SqlValue::Text("t2")),
          ("new_year", @driver.SqlValue::Int(2026L)),
        ]),
      ),
    )
    let m_rekey = nat_counter.snapshot()
    assert_true(
      m_rekey.normalized_sql_templates[0].contains("\"_GroupAnchor_\""),
    )
    let sum_rows_rekey = nat_eng.read_table("nat_summary")
    let r_t1_rk = s21_find_row(sum_rows_rekey, "s_t1_2026")
    let r_t2_rk = s21_find_row(sum_rows_rekey, "s_t2_2026")
    assert_eq(s21_row_int(r_t1_rk, "cnt"), 0L)
    assert_eq(s21_row_int(r_t1_rk, "total_amt"), 0L)
    assert_eq(s21_row_int(r_t2_rk, "cnt"), 2L)
    assert_eq(s21_row_int(r_t2_rk, "total_amt"), 100L)
    assert_eq(
      rekey_res.outcome,
      @engine.DispatchOutcome::UpdatedVersion(
        entity="nat_summary",
        version=s21_row_int(r_t1_rk, "_version"),
      ),
    )

    // 1e. Real PG 18 concurrent `@async.with_task_group`: late host birth vs concurrent detail inserts
    let nat_eng_direct = @engine.Engine::new(pg, nat_plan, max_retries=16)
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = nat_eng_direct.dispatch(
          "create_summary",
          input=@engine.DispatchInput::new(
            params=Map([
              ("hid", @driver.SqlValue::Text("s_race_2027")),
              ("tenant_id", @driver.SqlValue::Text("race")),
              ("year", @driver.SqlValue::Int(2027L)),
            ]),
          ),
        )
      })
      for w = 0; w < 3; w = w + 1 {
        let wi = w
        group.spawn_bg(async fn() {
          let _ = nat_eng_direct.dispatch(
            "add_entries",
            input=@engine.DispatchInput::new(
              batch_items=Map([
                (
                  "act_add_entries",
                  [
                    Map([
                      ("id", @driver.SqlValue::Text("race_e_\{wi}_a")),
                      ("tenant_id", @driver.SqlValue::Text("race")),
                      ("year", @driver.SqlValue::Int(2027L)),
                      ("batch", @driver.SqlValue::Text("race_b")),
                      ("amt", @driver.SqlValue::Int(10L)),
                    ]),
                    Map([
                      ("id", @driver.SqlValue::Text("race_e_\{wi}_b")),
                      ("tenant_id", @driver.SqlValue::Text("race")),
                      ("year", @driver.SqlValue::Int(2027L)),
                      ("batch", @driver.SqlValue::Text("race_b")),
                      ("amt", @driver.SqlValue::Int(15L)),
                    ]),
                  ],
                ),
              ]),
            ),
          )
        })
      }
    })
    let r_race = s21_find_row(
      nat_eng_direct.read_table("nat_summary"),
      "s_race_2027",
    )
    assert_eq(s21_row_int(r_race, "cnt"), 6L)
    assert_eq(s21_row_int(r_race, "total_amt"), 75L)

    // 1f. Adversarial delimiter chars (`|` and `\`) in multi-col natural key:
    //     proves PG `pg_escaped_tuple_expr` and MoonBit `encode_escaped_tuple` produce identical `_GroupAnchor_` hashes!
    let _ = nat_eng.dispatch(
      "create_summary",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("s_delim")),
          ("tenant_id", @driver.SqlValue::Text("t|pipe\\slash")),
          ("year", @driver.SqlValue::Int(2029L)),
        ]),
      ),
    )
    let _ = nat_eng.dispatch(
      "add_entries",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_add_entries",
            [
              Map([
                ("id", @driver.SqlValue::Text("e_delim_1")),
                ("tenant_id", @driver.SqlValue::Text("t|pipe\\slash")),
                ("year", @driver.SqlValue::Int(2029L)),
                ("batch", @driver.SqlValue::Text("b_delim")),
                ("amt", @driver.SqlValue::Int(11L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let _ = nat_eng.dispatch(
      "update_entries_amt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("batch", @driver.SqlValue::Text("b_delim")),
          ("new_amt", @driver.SqlValue::Int(33L)),
        ]),
      ),
    )
    let r_delim = s21_find_row(nat_eng.read_table("nat_summary"), "s_delim")
    assert_eq(s21_row_int(r_delim, "cnt"), 1L)
    assert_eq(s21_row_int(r_delim, "total_amt"), 33L)
    // All 3 operations (host birth, detail birth, detail update) MUST hit the exact same single `_GroupAnchor_` row!
    let ga_rows = pg.query(
      "SELECT COUNT(*), MAX(\"_version\") FROM \"_GroupAnchor_\" WHERE \"agg_id\" = 'nat_summary.cnt'",
      [],
    )
    // Distinct `(tenant_id, year)` groups touched for nat_summary.cnt: (t1,2026),(t2,2026),(t3,2026),(race,2027),(t|pipe\slash,2029) = 5!
    assert_eq(ga_rows[0].get_at(0), Some(@driver.SqlValue::Int(5L)))

    // =========================================================================
    // [S2.1-02] Deferred FK `(child_fk_col, parent_ref_col)` child-then-parent
    //           same-tx exact-once reverse index backfill + decoy PK immunity
    // =========================================================================
    s21_reset_public_schema(pg)
    let def_plan = build_s21_deferred_fk_plan()
    let def_eng = @engine.Engine::open(pg, def_plan)

    // Seed existing real parent (`OLD`) AND decoy parent with `id = 'VIP'` (`code = 'DECOY'`)!
    def_eng.seed_rows(cap, "def_parent", [
      [
        ("id", @driver.SqlValue::Text("VIP")),
        ("code", @driver.SqlValue::Text("DECOY")),
      ],
      [
        ("id", @driver.SqlValue::Text("p_old")),
        ("code", @driver.SqlValue::Text("OLD")),
      ],
    ])
    def_eng.seed_rows(cap, "def_child", [
      [
        ("id", @driver.SqlValue::Text("c_init_old")),
        ("parent_code", @driver.SqlValue::Text("OLD")),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(1000),
            scale=2,
          ),
        ),
        ("ts", @driver.SqlValue::Int(10L)),
        ("val", @driver.SqlValue::Int(10L)),
      ],
    ])
    let p_pre = def_eng.read_table("def_parent")
    assert_eq(s21_row_int(s21_find_row(p_pre, "VIP"), "_version"), 1L)
    assert_eq(s21_row_int(s21_find_row(p_pre, "p_old"), "cnt"), 1L)

    // Same-tx child-then-parent: inserts children for BOTH existing 'OLD' and brand-new 'VIP' + births p_new(code='VIP')
    let ctp_res = def_eng.dispatch(
      "child_then_parent_same_layer",
      input=@engine.DispatchInput::new(
        params=Map([
          ("new_pid", @driver.SqlValue::Text("p_new")),
          ("new_code", @driver.SqlValue::Text("VIP")),
        ]),
        batch_items=Map([
          (
            "act_children",
            [
              Map([
                ("id", @driver.SqlValue::Text("c_vip_1")),
                ("pcode", @driver.SqlValue::Text("VIP")),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3000),
                    scale=2,
                  ),
                ),
                ("ts", @driver.SqlValue::Int(100L)),
                ("val", @driver.SqlValue::Int(30L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("c_vip_2")),
                ("pcode", @driver.SqlValue::Text("VIP")),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(5000),
                    scale=2,
                  ),
                ),
                ("ts", @driver.SqlValue::Int(200L)),
                ("val", @driver.SqlValue::Int(50L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("c_old_2")),
                ("pcode", @driver.SqlValue::Text("OLD")),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(2000),
                    scale=2,
                  ),
                ),
                ("ts", @driver.SqlValue::Int(300L)),
                ("val", @driver.SqlValue::Int(20L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let p_post = def_eng.read_table("def_parent")
    // 1) Decoy row `id='VIP', code='DECOY'` has ZERO lock/mutation!
    let r_decoy = s21_find_row(p_post, "VIP")
    assert_eq(s21_row_int(r_decoy, "_version"), 1L)
    assert_eq(s21_row_int(r_decoy, "cnt"), 0L)
    assert_eq(s21_row_str(r_decoy, "sum_amt"), "0.00")
    assert_eq(s21_row_str(r_decoy, "avg_amt"), "<NULL>")
    assert_eq(s21_row_str(r_decoy, "latest_val"), "<NULL>")
    // 2) Existing parent `p_old` received exact delta (+1 cnt, +20.00 sum, avg 15.00, latest 20)!
    let r_old = s21_find_row(p_post, "p_old")
    assert_eq(s21_row_int(r_old, "cnt"), 2L)
    assert_eq(s21_row_str(r_old, "sum_amt"), "30.00")
    assert_eq(s21_row_str(r_old, "avg_amt"), "15.00")
    assert_eq(s21_row_int(r_old, "latest_val"), 20L)
    assert_eq(
      ctp_res.outcome,
      @engine.DispatchOutcome::UpdatedVersion(
        entity="def_parent",
        version=s21_row_int(r_old, "_version"),
      ),
    )
    // 3) Newly born parent `p_new` (`code='VIP'`) received exact-once reverse index backfill (NOT 0, NOT 160)!
    let r_new = s21_find_row(p_post, "p_new")
    assert_eq(s21_row_int(r_new, "_version"), 1L)
    assert_eq(s21_row_int(r_new, "cnt"), 2L)
    assert_eq(s21_row_str(r_new, "sum_amt"), "80.00")
    assert_eq(s21_row_str(r_new, "avg_amt"), "40.00")
    assert_eq(s21_row_int(r_new, "latest_val"), 50L)

    // 4) Orphan child (missing parent at SET CONSTRAINTS ALL IMMEDIATE) rejected with 23503!
    let mut got_fk_refused = false
    let _ = def_eng.dispatch(
      "insert_orphan_child",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_orphan",
            [
              Map([
                ("id", @driver.SqlValue::Text("c_orphan")),
                ("pcode", @driver.SqlValue::Text("MISSING_CODE")),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(100),
                    scale=2,
                  ),
                ),
                ("ts", @driver.SqlValue::Int(1L)),
                ("val", @driver.SqlValue::Int(1L)),
              ]),
            ],
          ),
        ]),
      ),
    ) catch {
      @engine.EngineError::ConstraintRefused(sqlstate=Some("23503"), ..) => {
        got_fk_refused = true
        {
          tx_id: 0L,
          attempts: 0,
          layers_executed: 0,
          outcome: @engine.DispatchOutcome::Unit,
          reached_causes: ReadOnlyArray::from_array([]),
          deleted_blob_refs: ReadOnlyArray::from_array([]),
        }
      }
      err => fail("unexpected error on orphan FK: \{err}")
    }
    assert_true(got_fk_refused)

    // =========================================================================
    // [S2.1-02b] Deferred FK `parent_ref_col = "id"` child-then-parent same-tx
    //   exact-once reverse index backfill (existing parent delta + new parent recompute)
    // =========================================================================
    s21_reset_public_schema(pg)
    let (auth_idp, ent_idp, (idp_name, idp_cnt, idp_sum, idp_lat)) = @ontology.define_entity(
      S21DefIdParent::Witness,
      "def_id_parent",
      fn(m) {
        (
          m.fact_string("name"),
          m.derived_int("cnt"),
          m.derived_decimal("sum_amt", precision=22, scale=0),
          m.derived_int("latest_val", nullable=true),
        )
      },
    )
    let (auth_idc, _ent_idc, (idc_pid, idc_amt, idc_ts, idc_val)) = @ontology.define_entity(
      S21DefIdChild::Witness,
      "def_id_child",
      fn(m) {
        (
          m.fact_ref(ent_idp, "parent_id"),
          m.fact_decimal("amt", precision=18, scale=0),
          m.fact_int("ts"),
          m.fact_int("val"),
        )
      },
    )
    let id_fk = ReadOnlyArray::from_array([@ontology.FkPair::new("parent_id")])
    let idp_spec = auth_idp.build_spec(derived=[
      auth_idp.define_derived(
        idp_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="def_id_child",
          group_by_fks=id_fk,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_idp.define_derived(
        idp_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="def_id_child",
          group_by_fks=id_fk,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(idc_amt)),
          filter=None,
        ),
      ),
      auth_idp.define_derived(
        idp_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="def_id_child",
          group_by_fks=id_fk,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
    ])
    let _ = idc_ts
    let _ = idc_val
    let b_idc = auth_idc.export_birth(
      "birth_id_child",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_idc, idc_pid, @ontology.Expr::ArgField("pid")),
        @ontology.birth_set(auth_idc, idc_amt, @ontology.Expr::ArgField("amt")),
        @ontology.birth_set(auth_idc, idc_ts, @ontology.Expr::ArgField("ts")),
        @ontology.birth_set(auth_idc, idc_val, @ontology.Expr::ArgField("val")),
      ]),
    )
    let b_idp = auth_idp.export_birth(
      "birth_id_parent",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_idp, idp_name, @ontology.Expr::Param("pname")),
      ]),
    )
    let def_id_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s21_def_id_fk",
        entities=[idp_spec, auth_idc.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "id_child_then_parent",
            params=[
              {
                name: "new_pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pname",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_id_children",
                b_idc,
                id_expr=@ontology.Expr::ArgField("id"),
                is_batch=true,
              ),
              @ontology.bind_birth_action(
                "act_id_parent",
                b_idp,
                id_expr=@ontology.Expr::Param("new_pid"),
              ),
            ],
          ),
        ],
      ),
    ])
    let def_id_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let def_id_cap_drv : &@driver.DatabaseDriver = def_id_cap
    let def_id_eng = @engine.Engine::open(def_id_cap_drv, def_id_plan)
    def_id_eng.seed_rows(cap, "def_id_parent", [
      [
        ("id", @driver.SqlValue::Text("pid_old")),
        ("name", @driver.SqlValue::Text("Old")),
      ],
    ])
    // Also prove 20 * 9e17 late parent birth exact-once backfill under deferred FK `parent_ref_col = "id"`!
    let nine_e17_id = @bigint.BigInt::from_int64(900000000000000000L)
    let id_children : Array[Map[String, @driver.SqlValue]] = [
      Map([
        ("id", @driver.SqlValue::Text("cid_old_1")),
        ("pid", @driver.SqlValue::Text("pid_old")),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(50),
            scale=0,
          ),
        ),
        ("ts", @driver.SqlValue::Int(10L)),
        ("val", @driver.SqlValue::Int(77L)),
      ]),
    ]
    for bi = 0; bi < 20; bi = bi + 1 {
      id_children.push(
        Map([
          ("id", @driver.SqlValue::Text("cid_new_\{bi}")),
          ("pid", @driver.SqlValue::Text("pid_new")),
          ("amt", @driver.SqlValue::decimal_from_unscaled(nine_e17_id, scale=0)),
          ("ts", @driver.SqlValue::Int((100 + bi).to_int64())),
          ("val", @driver.SqlValue::Int((200 + bi).to_int64())),
        ]),
      )
    }
    def_id_cap.captured.clear()
    let _ = def_id_eng.dispatch(
      "id_child_then_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("new_pid", @driver.SqlValue::Text("pid_new")),
          ("pname", @driver.SqlValue::Text("NewBorn")),
        ]),
        batch_items=Map([("act_id_children", id_children)]),
      ),
    )
    // Verify child INSERT genuinely ran BEFORE parent INSERT in PostgreSQL 18 (proving DEFERRABLE FK!)
    let mut child_ins_idx = -1
    let mut parent_ins_idx = -1
    for ci = 0; ci < def_id_cap.captured.length(); ci = ci + 1 {
      let s = def_id_cap.captured[ci].0
      if child_ins_idx < 0 && s.contains("INSERT INTO \"def_id_child\"") {
        child_ins_idx = ci
      }
      if parent_ins_idx < 0 && s.contains("INSERT INTO \"def_id_parent\"") {
        parent_ins_idx = ci
      }
    }
    assert_true(child_ins_idx >= 0 && parent_ins_idx > child_ins_idx)
    let idp_rows = def_id_eng.read_table("def_id_parent")
    let r_id_old = s21_find_row(idp_rows, "pid_old")
    assert_eq(s21_row_int(r_id_old, "cnt"), 1L)
    assert_eq(s21_row_str(r_id_old, "sum_amt"), "50")
    assert_eq(s21_row_int(r_id_old, "latest_val"), 77L)
    let r_id_new = s21_find_row(idp_rows, "pid_new")
    assert_eq(s21_row_int(r_id_new, "cnt"), 20L)
    assert_eq(s21_row_str(r_id_new, "sum_amt"), "18000000000000000000")
    assert_eq(s21_row_int(r_id_new, "latest_val"), 219L)

    // =========================================================================
    // [S2.1-03 & S2.1-04] NUMERIC(38, s_in) wide accumulator Sum/Average:
    //   all 5 rounding modes (pos & neg halves), NUMERIC(18, 17) 0-ULP,
    //   empty->NULL, and 20 * 9e17 insert/update/key-change/late-birth backfill
    // =========================================================================
    s21_reset_public_schema(pg)
    let dec_plan = build_s21_decimal_5mode_plan()
    let dec_eng = @engine.Engine::open(pg, dec_plan)

    for
      hid in [
        "h_pos_25", "h_neg_25", "h_pos_35", "h_neg_35", "h_hp17", "h_big1", "h_big2",
      ] {
      let _ = dec_eng.dispatch(
        "create_avg_host",
        input=@engine.DispatchInput::new(
          params=Map([
            ("hid", @driver.SqlValue::Text(hid)),
            ("name", @driver.SqlValue::Text(hid)),
          ]),
        ),
      )
    }
    // Empty group -> Average MUST be NULL
    let r_empty = s21_find_row(dec_eng.read_table("avg_host"), "h_pos_25")
    assert_eq(s21_row_str(r_empty, "avg_hu"), "<NULL>")
    assert_eq(s21_row_str(r_empty, "avg_hp17"), "<NULL>")

    // Test +2.5 (5/2), -2.5 (-5/2), +3.5 (7/2), -3.5 (-7/2), and NUMERIC(18, 17) `1.23456789012345678`!
    let hp17_u = @bigint.BigInt::from_int64(123456789012345678L)
    let _ = dec_eng.dispatch(
      "add_avg_entries",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_be",
            [
              // h_pos_25: 2.00 + 3.00 -> avg = +2.5
              Map([
                ("id", @driver.SqlValue::Text("p25_1")),
                ("host_id", @driver.SqlValue::Text("h_pos_25")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(200),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("p25_2")),
                ("host_id", @driver.SqlValue::Text("h_pos_25")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(300),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              // h_neg_25: -2.00 + -3.00 -> avg = -2.5
              Map([
                ("id", @driver.SqlValue::Text("n25_1")),
                ("host_id", @driver.SqlValue::Text("h_neg_25")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(-200),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("n25_2")),
                ("host_id", @driver.SqlValue::Text("h_neg_25")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(-300),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              // h_pos_35: 3.00 + 4.00 -> avg = +3.5 (HalfEven rounds to 4!)
              Map([
                ("id", @driver.SqlValue::Text("p35_1")),
                ("host_id", @driver.SqlValue::Text("h_pos_35")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(300),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("p35_2")),
                ("host_id", @driver.SqlValue::Text("h_pos_35")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(400),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              // h_neg_35: -3.00 + -4.00 -> avg = -3.5 (HalfEven rounds to -4!)
              Map([
                ("id", @driver.SqlValue::Text("n35_1")),
                ("host_id", @driver.SqlValue::Text("h_neg_35")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(-300),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("n35_2")),
                ("host_id", @driver.SqlValue::Text("h_neg_35")),
                ("active", @driver.SqlValue::Bool(true)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(-400),
                    scale=2,
                  ),
                ),
                ("hp17", @driver.SqlValue::Null),
                ("big", @driver.SqlValue::Null),
              ]),
              // h_hp17: 3 rows of 1.23456789012345678 -> 0-ULP exact 1.23456789012345678!
              Map([
                ("id", @driver.SqlValue::Text("hp_1")),
                ("host_id", @driver.SqlValue::Text("h_hp17")),
                ("active", @driver.SqlValue::Bool(true)),
                ("v", @driver.SqlValue::Null),
                (
                  "hp17",
                  @driver.SqlValue::decimal_from_unscaled(hp17_u, scale=17),
                ),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("hp_2")),
                ("host_id", @driver.SqlValue::Text("h_hp17")),
                ("active", @driver.SqlValue::Bool(true)),
                ("v", @driver.SqlValue::Null),
                (
                  "hp17",
                  @driver.SqlValue::decimal_from_unscaled(hp17_u, scale=17),
                ),
                ("big", @driver.SqlValue::Null),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("hp_3")),
                ("host_id", @driver.SqlValue::Text("h_hp17")),
                ("active", @driver.SqlValue::Bool(true)),
                ("v", @driver.SqlValue::Null),
                (
                  "hp17",
                  @driver.SqlValue::decimal_from_unscaled(hp17_u, scale=17),
                ),
                ("big", @driver.SqlValue::Null),
              ]),
            ],
          ),
        ]),
      ),
    )

    let ah_rows = dec_eng.read_table("avg_host")
    // +2.5: HalfUp=3, HalfEven=2, Floor=2, Ceil=3, Truncate=2
    let rp25 = s21_find_row(ah_rows, "h_pos_25")
    assert_eq(s21_row_str(rp25, "avg_hu"), "3")
    assert_eq(s21_row_str(rp25, "avg_he"), "2")
    assert_eq(s21_row_str(rp25, "avg_fl"), "2")
    assert_eq(s21_row_str(rp25, "avg_cl"), "3")
    assert_eq(s21_row_str(rp25, "avg_tr"), "2")
    // -2.5: HalfUp=-3, HalfEven=-2, Floor=-3, Ceil=-2, Truncate=-2
    let rn25 = s21_find_row(ah_rows, "h_neg_25")
    assert_eq(s21_row_str(rn25, "avg_hu"), "-3")
    assert_eq(s21_row_str(rn25, "avg_he"), "-2")
    assert_eq(s21_row_str(rn25, "avg_fl"), "-3")
    assert_eq(s21_row_str(rn25, "avg_cl"), "-2")
    assert_eq(s21_row_str(rn25, "avg_tr"), "-2")
    // +3.5: HalfUp=4, HalfEven=4, Floor=3, Ceil=4, Truncate=3
    let rp35 = s21_find_row(ah_rows, "h_pos_35")
    assert_eq(s21_row_str(rp35, "avg_hu"), "4")
    assert_eq(s21_row_str(rp35, "avg_he"), "4")
    assert_eq(s21_row_str(rp35, "avg_fl"), "3")
    assert_eq(s21_row_str(rp35, "avg_cl"), "4")
    assert_eq(s21_row_str(rp35, "avg_tr"), "3")
    // -3.5: HalfUp=-4, HalfEven=-4, Floor=-4, Ceil=-3, Truncate=-3
    let rn35 = s21_find_row(ah_rows, "h_neg_35")
    assert_eq(s21_row_str(rn35, "avg_hu"), "-4")
    assert_eq(s21_row_str(rn35, "avg_he"), "-4")
    assert_eq(s21_row_str(rn35, "avg_fl"), "-4")
    assert_eq(s21_row_str(rn35, "avg_cl"), "-3")
    assert_eq(s21_row_str(rn35, "avg_tr"), "-3")
    // NUMERIC(18, 17): 0-ULP exact `1.23456789012345678` (no select_div_scale=16 truncation!)
    let rhp = s21_find_row(ah_rows, "h_hp17")
    assert_eq(s21_row_str(rhp, "avg_hp17"), "1.23456789012345678")

    // Deactivating all entries of `h_pos_25` returns Average to NULL!
    let _ = dec_eng.dispatch(
      "deactivate_for_host",
      input=@engine.DispatchInput::new(
        params=Map([("hid", @driver.SqlValue::Text("h_pos_25"))]),
      ),
    )
    let rp25_gone = s21_find_row(dec_eng.read_table("avg_host"), "h_pos_25")
    assert_eq(s21_row_str(rp25_gone, "avg_hu"), "<NULL>")
    assert_eq(s21_row_int(rp25_gone, "_acc_cnt_avg_hu"), 0L)

    // 20 * 9e17 wide accumulator test (1.8e19 > Int64::MAX and > NUMERIC(18, 0)!)
    let nine_e17 = @bigint.BigInt::from_int64(900000000000000000L)
    let big_items : Array[Map[String, @driver.SqlValue]] = []
    for bi = 0; bi < 20; bi = bi + 1 {
      big_items.push(
        Map([
          ("id", @driver.SqlValue::Text("big_\{bi}")),
          ("host_id", @driver.SqlValue::Text("h_big1")),
          ("active", @driver.SqlValue::Bool(true)),
          ("v", @driver.SqlValue::Null),
          ("hp17", @driver.SqlValue::Null),
          ("big", @driver.SqlValue::decimal_from_unscaled(nine_e17, scale=0)),
        ]),
      )
    }
    let _ = dec_eng.dispatch(
      "add_avg_entries",
      input=@engine.DispatchInput::new(batch_items=Map([("act_be", big_items)])),
    )
    let rb1 = s21_find_row(dec_eng.read_table("avg_host"), "h_big1")
    assert_eq(s21_row_str(rb1, "_acc_sum_big_avg"), "18000000000000000000")
    assert_eq(s21_row_int(rb1, "_acc_cnt_big_avg"), 20L)
    assert_eq(s21_row_str(rb1, "big_avg"), "900000000000000000")
    assert_eq(s21_row_str(rb1, "big_sum"), "18000000000000000000")

    // Update 1 row (`9e17 -> 0`, verifying avg drops to 19*9e17/20 = 855000000000000000) and move 1 row (`h_big1 -> h_big2`)
    let _ = dec_eng.dispatch(
      "set_big_val",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("big_0")),
          (
            "new_big",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(0),
              scale=0,
            ),
          ),
        ]),
      ),
    )
    let rb1_u = s21_find_row(dec_eng.read_table("avg_host"), "h_big1")
    assert_eq(s21_row_str(rb1_u, "big_avg"), "855000000000000000")
    let _ = dec_eng.dispatch(
      "move_entry",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("big_1")),
          ("new_hid", @driver.SqlValue::Text("h_big2")),
        ]),
      ),
    )
    let rb_after_mv = dec_eng.read_table("avg_host")
    assert_eq(
      s21_row_str(s21_find_row(rb_after_mv, "h_big1"), "big_sum"),
      "16200000000000000000",
    )
    assert_eq(
      s21_row_str(s21_find_row(rb_after_mv, "h_big2"), "big_avg"),
      "900000000000000000",
    )

    // =========================================================================
    // [S2.1-05] WeightedSum, Any, Every, and SameRowScalar substring + div-by-zero
    // =========================================================================
    s21_reset_public_schema(pg)
    let ops_plan = build_s21_ops_scalar_plan()
    let ops_eng = @engine.Engine::open(pg, ops_plan)

    let _ = ops_eng.dispatch(
      "create_ops_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("oh1")),
          ("code", @driver.SqlValue::Text("ABCDEF")),
          ("denom", @driver.SqlValue::Int(4L)),
        ]),
      ),
    )
    let _ = ops_eng.dispatch(
      "create_ops_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("oh2")),
          ("code", @driver.SqlValue::Text("XYZ999")),
          ("denom", @driver.SqlValue::Int(0L)),
        ]),
      ),
    )
    // Empty host: Any=false, Every=true, short_tag="ABC-OK", ratio=0.00 (oh1) and NULL (oh2 denom=0)
    let oh_init = ops_eng.read_table("ops_host")
    let r_oh1 = s21_find_row(oh_init, "oh1")
    let r_oh2 = s21_find_row(oh_init, "oh2")
    assert_eq(s21_row_bool(r_oh1, "any_ok"), false)
    assert_eq(s21_row_bool(r_oh1, "all_ok"), true)
    assert_eq(s21_row_str(r_oh1, "short_tag"), "ABC-OK")
    assert_eq(s21_row_str(r_oh2, "ratio"), "<NULL>")

    // Add lines: l1 (ok=true, 12.50 * 2 = 25.00), l2 (ok=false, 5.00 * 3 = 15.00) -> wsum=40.00, ratio=10.00, any=true, every=false
    let _ = ops_eng.dispatch(
      "add_ops_lines",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_bl",
            [
              Map([
                ("id", @driver.SqlValue::Text("l1")),
                ("host_id", @driver.SqlValue::Text("oh1")),
                (
                  "price",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1250),
                    scale=2,
                  ),
                ),
                ("qty", @driver.SqlValue::Int(2L)),
                ("ok", @driver.SqlValue::Bool(true)),
                ("label", @driver.SqlValue::Text("HELLO")),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("l2")),
                ("host_id", @driver.SqlValue::Text("oh1")),
                (
                  "price",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(500),
                    scale=2,
                  ),
                ),
                ("qty", @driver.SqlValue::Int(3L)),
                ("ok", @driver.SqlValue::Bool(false)),
                ("label", @driver.SqlValue::Text("WORLD")),
              ]),
            ],
          ),
        ]),
      ),
    )
    let r_oh1_a = s21_find_row(ops_eng.read_table("ops_host"), "oh1")
    assert_eq(s21_row_str(r_oh1_a, "wsum"), "40.00")
    assert_eq(s21_row_str(r_oh1_a, "ratio"), "10.00")
    assert_eq(s21_row_bool(r_oh1_a, "any_ok"), true)
    assert_eq(s21_row_bool(r_oh1_a, "all_ok"), false)
    let r_l1 = s21_find_row(ops_eng.read_table("ops_line"), "l1")
    assert_eq(s21_row_str(r_l1, "prefix"), "HEL")
    assert_eq(s21_row_str(r_l1, "sub_tag"), "HEL:LO")

    // Move counterexample `l2` to `oh2` (key change!) -> oh1 becomes all_ok=true (wsum=25.00), oh2 has any_ok=false, all_ok=false (NULL ok Fail-Closed!)
    let _ = ops_eng.dispatch(
      "update_ops_line",
      input=@engine.DispatchInput::new(
        params=Map([
          ("lid", @driver.SqlValue::Text("l2")),
          ("new_ok", @driver.SqlValue::Null),
          ("new_hid", @driver.SqlValue::Text("oh2")),
          ("new_label", @driver.SqlValue::Text("AXIOM")),
        ]),
      ),
    )
    let oh_mv = ops_eng.read_table("ops_host")
    assert_eq(s21_row_str(s21_find_row(oh_mv, "oh1"), "wsum"), "25.00")
    assert_eq(s21_row_bool(s21_find_row(oh_mv, "oh1"), "all_ok"), true)
    assert_eq(s21_row_str(s21_find_row(oh_mv, "oh2"), "wsum"), "15.00")
    assert_eq(s21_row_bool(s21_find_row(oh_mv, "oh2"), "any_ok"), false)
    assert_eq(s21_row_bool(s21_find_row(oh_mv, "oh2"), "all_ok"), false)
    let r_l2 = s21_find_row(ops_eng.read_table("ops_line"), "l2")
    assert_eq(s21_row_str(r_l2, "sub_tag"), "AXI:OM")
    // Set oh1 denom=0 -> div-by-zero NULL protection!
    let _ = ops_eng.dispatch(
      "update_denom",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("oh1")),
          ("denom", @driver.SqlValue::Int(0L)),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(ops_eng.read_table("ops_host"), "oh1"), "ratio"),
      "<NULL>",
    )

    // =========================================================================
    // [S2.1-06] Latest / Earliest full lifecycle: NULLS ordering, id tie-break,
    //   non-record-breaking host lock + _version bump (`DEF-C23-01`),
    //   degrade/filter-exit/cross-host migration, decoy PK immunity & PG concurrency
    // =========================================================================
    s21_reset_public_schema(pg)
    let ext_plan = build_s21_extremum_plan()
    let ext_counter = @driver.CountingDriver::new(pg)
    let ext_counter_drv : &@driver.DatabaseDriver = ext_counter
    let ext_eng = @engine.Engine::open(ext_counter_drv, ext_plan)

    // Create real hosts H1 (code='H1'), H2 (code='H2') AND decoy host (id='H1', code='DECOY')!
    let _ = ext_eng.dispatch(
      "create_ext_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("H1")),
          ("code", @driver.SqlValue::Text("DECOY")),
        ]),
      ),
    )
    let _ = ext_eng.dispatch(
      "create_ext_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("host_1")),
          ("code", @driver.SqlValue::Text("H1")),
        ]),
      ),
    )
    let _ = ext_eng.dispatch(
      "create_ext_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("host_2")),
          ("code", @driver.SqlValue::Text("H2")),
        ]),
      ),
    )

    // Insert initial events: e_b(ts=100, val=200), e_a(ts=100, val=100 -> tie-break wins over e_b!), e_null(ts=NULL, val=9 -> Earliest wins!)
    ext_counter.reset()
    let r_add_ext = ext_eng.dispatch(
      "add_ext_events",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_be",
            [
              Map([
                ("id", @driver.SqlValue::Text("e_b")),
                ("hcode", @driver.SqlValue::Text("H1")),
                ("batch", @driver.SqlValue::Text("eb")),
                ("active", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Int(100L)),
                ("val", @driver.SqlValue::Int(200L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("e_a")),
                ("hcode", @driver.SqlValue::Text("H1")),
                ("batch", @driver.SqlValue::Text("eb")),
                ("active", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Int(100L)),
                ("val", @driver.SqlValue::Int(100L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("e_null")),
                ("hcode", @driver.SqlValue::Text("H1")),
                ("batch", @driver.SqlValue::Text("eb")),
                ("active", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Null),
                ("val", @driver.SqlValue::Int(9L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let eh1 = ext_eng.read_table("ext_host")
    // Decoy untouched!
    assert_eq(s21_row_int(s21_find_row(eh1, "H1"), "_version"), 1L)
    assert_eq(s21_row_str(s21_find_row(eh1, "H1"), "latest_val"), "<NULL>")
    // Real host_1: Latest (DESC NULLS LAST, id ASC) picks e_a(100); Earliest (ASC NULLS FIRST, id ASC) picks e_null(9)!
    let rh1 = s21_find_row(eh1, "host_1")
    assert_eq(s21_row_int(rh1, "latest_val"), 100L)
    assert_eq(s21_row_int(rh1, "earliest_val"), 9L)
    let ver_before_nonrec = s21_row_int(rh1, "_version")
    assert_eq(
      r_add_ext.outcome,
      @engine.DispatchOutcome::UpdatedVersion(
        entity="ext_host",
        version=ver_before_nonrec,
      ),
    )
    // Verify ZERO extra `SELECT COALESCE(MAX("_version"), 0)` fallback!
    for tmpl in ext_counter.snapshot().normalized_sql_templates {
      assert_false(tmpl.contains("MAX(\"_version\")"))
    }

    // Non-record-breaking insert (`ts=50, val=50`): STILL locks & bumps `host_1._version` AND returns exact UpdatedVersion!
    ext_counter.reset()
    let r_nonrec = ext_eng.dispatch(
      "add_ext_events",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_be",
            [
              Map([
                ("id", @driver.SqlValue::Text("e_mid")),
                ("hcode", @driver.SqlValue::Text("H1")),
                ("batch", @driver.SqlValue::Text("eb_mid")),
                ("active", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Int(50L)),
                ("val", @driver.SqlValue::Int(50L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let rh1_nr = s21_find_row(ext_eng.read_table("ext_host"), "host_1")
    assert_eq(s21_row_int(rh1_nr, "latest_val"), 100L)
    assert_eq(s21_row_int(rh1_nr, "earliest_val"), 9L)
    assert_true(s21_row_int(rh1_nr, "_version") > ver_before_nonrec)
    assert_eq(
      r_nonrec.outcome,
      @engine.DispatchOutcome::UpdatedVersion(
        entity="ext_host",
        version=s21_row_int(rh1_nr, "_version"),
      ),
    )
    for tmpl in ext_counter.snapshot().normalized_sql_templates {
      assert_false(tmpl.contains("MAX(\"_version\")"))
    }

    // Cross-host migration of winner `e_a` (`H1 -> H2`) + degrade `e_null` (`active -> false`):
    // H1 falls back via LIMIT 1 to e_b(val=200) for Latest and e_mid(val=50) for Earliest; H2 gets 100/100!
    let _ = ext_eng.dispatch(
      "update_ext_event",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("e_a")),
          ("new_hcode", @driver.SqlValue::Text("H2")),
          ("new_active", @driver.SqlValue::Bool(true)),
          ("new_ts", @driver.SqlValue::Int(100L)),
          ("new_val", @driver.SqlValue::Int(100L)),
        ]),
      ),
    )
    let _ = ext_eng.dispatch(
      "update_ext_event",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("e_null")),
          ("new_hcode", @driver.SqlValue::Text("H1")),
          ("new_active", @driver.SqlValue::Bool(false)),
          ("new_ts", @driver.SqlValue::Null),
          ("new_val", @driver.SqlValue::Int(9L)),
        ]),
      ),
    )
    let eh_mig = ext_eng.read_table("ext_host")
    assert_eq(s21_row_int(s21_find_row(eh_mig, "host_1"), "latest_val"), 200L)
    assert_eq(s21_row_int(s21_find_row(eh_mig, "host_1"), "earliest_val"), 50L)
    assert_eq(s21_row_int(s21_find_row(eh_mig, "host_2"), "latest_val"), 100L)
    assert_eq(s21_row_int(s21_find_row(eh_mig, "host_2"), "earliest_val"), 100L)

    // Real PG 18 concurrent anti-drift race: non-record-breaking insert (`ts=75`) vs winner deactivation (`e_b`)
    let ext_direct = @engine.Engine::new(pg, ext_plan, max_retries=16)
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = ext_direct.dispatch(
          "add_ext_events",
          input=@engine.DispatchInput::new(
            batch_items=Map([
              (
                "act_be",
                [
                  Map([
                    ("id", @driver.SqlValue::Text("e_race_75")),
                    ("hcode", @driver.SqlValue::Text("H1")),
                    ("batch", @driver.SqlValue::Text("eb_race")),
                    ("active", @driver.SqlValue::Bool(true)),
                    ("ts", @driver.SqlValue::Int(75L)),
                    ("val", @driver.SqlValue::Int(75L)),
                  ]),
                ],
              ),
            ]),
          ),
        )
      })
      group.spawn_bg(async fn() {
        let _ = ext_direct.dispatch(
          "update_ext_event",
          input=@engine.DispatchInput::new(
            params=Map([
              ("eid", @driver.SqlValue::Text("e_b")),
              ("new_hcode", @driver.SqlValue::Text("H1")),
              ("new_active", @driver.SqlValue::Bool(false)),
              ("new_ts", @driver.SqlValue::Int(100L)),
              ("new_val", @driver.SqlValue::Int(200L)),
            ]),
          ),
        )
      })
    })
    let rh1_race = s21_find_row(ext_direct.read_table("ext_host"), "host_1")
    // Must converge to 75 (NEVER stale 200 or drifted 50/NULL)!
    assert_eq(s21_row_int(rh1_race, "latest_val"), 75L)
    assert_eq(s21_row_int(rh1_race, "earliest_val"), 50L)

    // =========================================================================
    // [S2.1-07] Mode D `FoldOp` + `eval.mbt` parity across Average (5-mode),
    //   WeightedSum, Any, Every, and Latest/Earliest
    // =========================================================================
    s21_reset_public_schema(pg)
    let (
      auth_fh,
      ent_fh,
      (fh_cap, fh_avg, fh_wsum, fh_any, fh_every, fh_lat, fh_ear),
    ) = @ontology.define_entity(S21FoldHost::Witness, "fold_host", fn(m) {
      let cap = m.fact_int("cap")
      let avg = m.derived_decimal("avg_v", precision=18, scale=0, nullable=true)
      let wsum = m.derived_decimal("wsum_v", precision=22, scale=0)
      let any_ok = m.derived_bool("any_ok")
      let all_ok = m.derived_bool("all_ok")
      let lat = m.derived_int("lat_v", nullable=true)
      let ear = m.derived_int("ear_v", nullable=true)
      (cap, avg, wsum, any_ok, all_ok, lat, ear)
    })
    let (auth_fi, _ent_fi, (fi_hid, fi_v, fi_wt, fi_ok, fi_ts, fi_obs)) = @ontology.define_entity(
      S21FoldItem::Witness,
      "fold_item",
      fn(m) {
        let hid = m.fact_ref(ent_fh, "host_id")
        let v = m.registered_decimal("v", precision=18, scale=2)
        let wt = m.registered_int("wt")
        let ok = m.registered_bool("ok")
        let ts = m.registered_int("ts")
        let obs = m.registered_decimal(
          "obs_avg",
          precision=18,
          scale=0,
          nullable=true,
        )
        (hid, v, wt, ok, ts, obs)
      },
    )
    let ffk = ReadOnlyArray::from_array([@ontology.FkPair::new("host_id")])
    let fh_spec = auth_fh.build_spec(derived=[
      auth_fh.define_derived(
        fh_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="fold_item",
          group_by_fks=ffk,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(fi_v),
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=0,
          ),
          filter=None,
        ),
      ),
      auth_fh.define_derived(
        fh_wsum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="fold_item",
          group_by_fks=ffk,
          agg=@ontology.AggOp::WeightedSum(
            value=@ontology.field_expr(fi_v),
            weight=@ontology.field_expr(fi_wt),
          ),
          filter=None,
        ),
      ),
      auth_fh.define_derived(
        fh_any,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="fold_item",
          group_by_fks=ffk,
          agg=@ontology.AggOp::Any(@ontology.field_expr(fi_ok)),
          filter=None,
        ),
      ),
      auth_fh.define_derived(
        fh_every,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="fold_item",
          group_by_fks=ffk,
          agg=@ontology.AggOp::Every(@ontology.field_expr(fi_ok)),
          filter=None,
        ),
      ),
      auth_fh.define_derived(
        fh_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="fold_item",
          group_by_fks=ffk,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="wt",
          filter=None,
        ),
      ),
      auth_fh.define_derived(
        fh_ear,
        @ontology.DerivedDef::Extremum(
          source_entity="fold_item",
          group_by_fks=ffk,
          kind=@ontology.ExtremumKind::Earliest,
          order_col="ts",
          value_col="wt",
          filter=None,
        ),
      ),
    ])
    // Batch birth that reads `fh_avg` in its body -> forces colliding Mode D `FoldOp` reading `eval.mbt`!
    let b_fi = auth_fi.export_birth(
      "birth_fold_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_fi, fi_hid, @ontology.Expr::Param("hid")),
        @ontology.birth_set(auth_fi, fi_v, @ontology.Expr::ArgField("v")),
        @ontology.birth_set(auth_fi, fi_wt, @ontology.Expr::ArgField("wt")),
        @ontology.birth_set(auth_fi, fi_ok, @ontology.Expr::ArgField("ok")),
        @ontology.birth_set(auth_fi, fi_ts, @ontology.Expr::ArgField("ts")),
        @ontology.birth_set(
          auth_fi,
          fi_obs,
          @ontology.row_field_expr(fh_avg, @ontology.Expr::Param("hid")),
        ),
      ]),
    )
    let _ = fh_cap
    let fold_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s21_fold",
        entities=[fh_spec, auth_fi.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "fold_add_items",
            params=[
              {
                name: "hid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_fi",
                b_fi,
                id_expr=@ontology.Expr::ArgField("id"),
                order=Some(
                  @ontology.OrderSpec::ArgOrder(
                    expr=@ontology.Expr::ArgField("ord"),
                  ),
                ),
                is_batch=true,
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="fold_host"),
          ),
        ],
      ),
    ])
    let fold_eng = @engine.Engine::open(pg, fold_plan)
    fold_eng.seed_rows(cap, "fold_host", [
      [
        ("id", @driver.SqlValue::Text("fh1")),
        ("cap", @driver.SqlValue::Int(100L)),
      ],
    ])
    // Step 1: fi1(v=2.00, wt=2, ok=true, ts=10) -> sees NULL avg
    // Step 2: fi2(v=3.00, wt=4, ok=false, ts=20) -> sees avg(2.00)=2
    // Step 3: fi3(v=4.00, wt=6, ok=true, ts=5) -> sees HalfEven(2.5)=2 (exact eval.mbt parity!)
    let fold_res = fold_eng.dispatch(
      "fold_add_items",
      input=@engine.DispatchInput::new(
        params=Map([("hid", @driver.SqlValue::Text("fh1"))]),
        batch_items=Map([
          (
            "act_fi",
            [
              Map([
                ("id", @driver.SqlValue::Text("fi1")),
                ("ord", @driver.SqlValue::Int(1L)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(200),
                    scale=2,
                  ),
                ),
                ("wt", @driver.SqlValue::Int(2L)),
                ("ok", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Int(10L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("fi2")),
                ("ord", @driver.SqlValue::Int(2L)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(300),
                    scale=2,
                  ),
                ),
                ("wt", @driver.SqlValue::Int(4L)),
                ("ok", @driver.SqlValue::Bool(false)),
                ("ts", @driver.SqlValue::Int(20L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("fi3")),
                ("ord", @driver.SqlValue::Int(3L)),
                (
                  "v",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(400),
                    scale=2,
                  ),
                ),
                ("wt", @driver.SqlValue::Int(6L)),
                ("ok", @driver.SqlValue::Bool(true)),
                ("ts", @driver.SqlValue::Int(5L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let fi_rows = fold_eng.read_table("fold_item")
    assert_eq(s21_row_str(s21_find_row(fi_rows, "fi1"), "obs_avg"), "<NULL>")
    assert_eq(s21_row_str(s21_find_row(fi_rows, "fi2"), "obs_avg"), "2")
    assert_eq(s21_row_str(s21_find_row(fi_rows, "fi3"), "obs_avg"), "2")
    let fh_row = s21_find_row(fold_eng.read_table("fold_host"), "fh1")
    // Final PG values: avg(2,3,4)=3, wsum=2*2+3*4+4*6=40, any=true, every=false, lat=4(ts=20), ear=6(ts=5)
    assert_eq(s21_row_str(fh_row, "avg_v"), "3")
    assert_eq(s21_row_str(fh_row, "wsum_v"), "40")
    assert_eq(s21_row_bool(fh_row, "any_ok"), true)
    assert_eq(s21_row_bool(fh_row, "all_ok"), false)
    assert_eq(s21_row_int(fh_row, "lat_v"), 4L)
    assert_eq(s21_row_int(fh_row, "ear_v"), 6L)
    assert_eq(
      fold_res.outcome,
      @engine.DispatchOutcome::UpdatedVersion(
        entity="fold_host",
        version=s21_row_int(fh_row, "_version"),
      ),
    )

    // =========================================================================
    // [S2.1-08 & S2.1-09] O(1) SQL / total_bound_params / normalized_sql_templates
    //   across M in {1, 20, 1000} AND high-cardinality (5,000+ rows) EXPLAIN 0 Seq Scan
    // =========================================================================

    // (A) Multi-column natural key `_GroupAnchor_` + insert + key-change + late host birth
    s21_reset_public_schema(pg)
    let nat_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let nat_cap_drv : &@driver.DatabaseDriver = nat_cap
    let nat_cnt = @driver.CountingDriver::new(nat_cap_drv)
    let nat_cnt_drv : &@driver.DatabaseDriver = nat_cnt
    let nat_scale_eng = @engine.Engine::open(nat_cnt_drv, nat_plan)
    // Seed 2,000 background hosts + 5,000 background entries so PG planner prefers indexes
    let bg_hosts : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2000; i = i + 1 {
      bg_hosts.push([
        ("id", @driver.SqlValue::Text("bgh_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i}")),
        ("year", @driver.SqlValue::Int(2020L)),
      ])
    }
    nat_scale_eng.seed_rows(cap, "nat_summary", bg_hosts)
    let bg_entries : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_entries.push([
        ("id", @driver.SqlValue::Text("bge_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i % 2000}")),
        ("year", @driver.SqlValue::Int(2020L)),
        ("batch_tag", @driver.SqlValue::Text("bg_tag_\{i % 500}")),
        ("amt", @driver.SqlValue::Int(1L)),
      ])
    }
    nat_scale_eng.seed_rows(cap, "nat_entry", bg_entries)
    let _ = pg.execute("ANALYZE", [])

    let mut nat_birth_ref : @driver.SqlCountSnapshot? = None
    let mut nat_rekey_ref : @driver.SqlCountSnapshot? = None
    for m_size in [1, 20, 1000] {
      let _ = nat_scale_eng.dispatch(
        "create_summary",
        input=@engine.DispatchInput::new(
          params=Map([
            ("hid", @driver.SqlValue::Text("sh_src_\{m_size}")),
            ("tenant_id", @driver.SqlValue::Text("t_src_\{m_size}")),
            ("year", @driver.SqlValue::Int(2026L)),
          ]),
        ),
      )
      let _ = nat_scale_eng.dispatch(
        "create_summary",
        input=@engine.DispatchInput::new(
          params=Map([
            ("hid", @driver.SqlValue::Text("sh_dst_\{m_size}")),
            ("tenant_id", @driver.SqlValue::Text("t_dst_\{m_size}")),
            ("year", @driver.SqlValue::Int(2026L)),
          ]),
        ),
      )
      let items : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        items.push(
          Map([
            ("id", @driver.SqlValue::Text("ne_\{m_size}_\{j}")),
            ("tenant_id", @driver.SqlValue::Text("t_src_\{m_size}")),
            ("year", @driver.SqlValue::Int(2026L)),
            ("batch", @driver.SqlValue::Text("nb_\{m_size}")),
            ("amt", @driver.SqlValue::Int(3L)),
          ]),
        )
      }
      nat_cap.captured.clear()
      nat_cnt.reset()
      let _ = nat_scale_eng.dispatch(
        "add_entries",
        input=@engine.DispatchInput::new(
          batch_items=Map([("act_add_entries", items)]),
        ),
      )
      let bm = nat_cnt.snapshot()
      assert_eq(bm.tx_attempts, 1)
      assert_eq(bm.committed_tx, 1)
      match nat_birth_ref {
        None => nat_birth_ref = Some(bm)
        Some(prev) => {
          assert_eq(bm.sql_count, prev.sql_count)
          assert_eq(bm.total_bound_params, prev.total_bound_params)
          assert_eq(bm.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < nat_cap.captured.length(); k = k + 1 {
          let (stmt_sql, stmt_params) = nat_cap.captured[k]
          if !stmt_sql.has_prefix("SET ") && !stmt_sql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "nat_birth_\{k}", stmt_sql, stmt_params)
          }
        }
      }

      nat_cap.captured.clear()
      nat_cnt.reset()
      let _ = nat_scale_eng.dispatch(
        "rekey_entries_batch",
        input=@engine.DispatchInput::new(
          params=Map([
            ("batch", @driver.SqlValue::Text("nb_\{m_size}")),
            ("new_tenant", @driver.SqlValue::Text("t_dst_\{m_size}")),
            ("new_year", @driver.SqlValue::Int(2026L)),
          ]),
        ),
      )
      let rm = nat_cnt.snapshot()
      assert_eq(rm.tx_attempts, 1)
      assert_eq(rm.committed_tx, 1)
      match nat_rekey_ref {
        None => nat_rekey_ref = Some(rm)
        Some(prev) => {
          assert_eq(rm.sql_count, prev.sql_count)
          assert_eq(rm.total_bound_params, prev.total_bound_params)
          assert_eq(rm.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < nat_cap.captured.length(); k = k + 1 {
          let (stmt_sql, stmt_params) = nat_cap.captured[k]
          if !stmt_sql.has_prefix("SET ") && !stmt_sql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "nat_rekey_\{k}", stmt_sql, stmt_params)
          }
        }
      }
    }
    // Also EXPLAIN late host birth recompute on high-cardinality natural-key table!
    let _ = nat_scale_eng.dispatch(
      "add_entries",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_add_entries",
            [
              Map([
                ("id", @driver.SqlValue::Text("ne_late_hc_1")),
                ("tenant_id", @driver.SqlValue::Text("t_late_hc")),
                ("year", @driver.SqlValue::Int(2028L)),
                ("batch", @driver.SqlValue::Text("nb_late_hc")),
                ("amt", @driver.SqlValue::Int(77L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    nat_cap.captured.clear()
    let _ = nat_scale_eng.dispatch(
      "create_summary",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("sh_late_hc")),
          ("tenant_id", @driver.SqlValue::Text("t_late_hc")),
          ("year", @driver.SqlValue::Int(2028L)),
        ]),
      ),
    )
    for k = 0; k < nat_cap.captured.length(); k = k + 1 {
      let (stmt_sql, stmt_params) = nat_cap.captured[k]
      if !stmt_sql.has_prefix("SET ") {
        s21_assert_no_seq_scan(pg, "nat_late_birth_\{k}", stmt_sql, stmt_params)
      }
    }

    // (B) Deferred FK child-then-parent backfill O(1) SQL across M in {1, 20, 1000} & 0 Seq Scan
    s21_reset_public_schema(pg)
    let def_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let def_cap_drv : &@driver.DatabaseDriver = def_cap
    let def_cnt = @driver.CountingDriver::new(def_cap_drv)
    let def_cnt_drv : &@driver.DatabaseDriver = def_cnt
    let def_scale_eng = @engine.Engine::open(def_cnt_drv, def_plan)
    let bg_dp : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2000; i = i + 1 {
      bg_dp.push([
        ("id", @driver.SqlValue::Text("bgdp_\{i}")),
        ("code", @driver.SqlValue::Text("BGDP_\{i}")),
      ])
    }
    def_scale_eng.seed_rows(cap, "def_parent", bg_dp)
    let bg_dc : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_dc.push([
        ("id", @driver.SqlValue::Text("bgdc_\{i}")),
        ("parent_code", @driver.SqlValue::Text("BGDP_\{i % 2000}")),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(100),
            scale=2,
          ),
        ),
        ("ts", @driver.SqlValue::Int(i.to_int64())),
        ("val", @driver.SqlValue::Int(1L)),
      ])
    }
    def_scale_eng.seed_rows(cap, "def_child", bg_dc)
    let _ = pg.execute("ANALYZE", [])

    let mut def_ctp_ref : @driver.SqlCountSnapshot? = None
    for m_size in [1, 20, 1000] {
      let c_items : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        c_items.push(
          Map([
            ("id", @driver.SqlValue::Text("dc_\{m_size}_\{j}")),
            ("pcode", @driver.SqlValue::Text("NEW_CODE_\{m_size}")),
            (
              "amt",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(250),
                scale=2,
              ),
            ),
            ("ts", @driver.SqlValue::Int((j + 1).to_int64())),
            ("val", @driver.SqlValue::Int((j + 10).to_int64())),
          ]),
        )
      }
      def_cap.captured.clear()
      def_cnt.reset()
      let _ = def_scale_eng.dispatch(
        "child_then_parent_same_layer",
        input=@engine.DispatchInput::new(
          params=Map([
            ("new_pid", @driver.SqlValue::Text("dp_new_\{m_size}")),
            ("new_code", @driver.SqlValue::Text("NEW_CODE_\{m_size}")),
          ]),
          batch_items=Map([("act_children", c_items)]),
        ),
      )
      let dm = def_cnt.snapshot()
      assert_eq(dm.tx_attempts, 1)
      assert_eq(dm.committed_tx, 1)
      match def_ctp_ref {
        None => def_ctp_ref = Some(dm)
        Some(prev) => {
          assert_eq(dm.sql_count, prev.sql_count)
          assert_eq(dm.total_bound_params, prev.total_bound_params)
          assert_eq(dm.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < def_cap.captured.length(); k = k + 1 {
          let (stmt_sql, stmt_params) = def_cap.captured[k]
          if !stmt_sql.has_prefix("SET ") && !stmt_sql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "def_ctp_\{k}", stmt_sql, stmt_params)
          }
        }
      }
    }

    // (C) Multi-host `Latest / Earliest` O(1) SQL across M in {1, 20, 1000} & 0 Seq Scan
    s21_reset_public_schema(pg)
    let ext_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let ext_cap_drv : &@driver.DatabaseDriver = ext_cap
    let ext_cnt = @driver.CountingDriver::new(ext_cap_drv)
    let ext_cnt_drv : &@driver.DatabaseDriver = ext_cnt
    let ext_scale_eng = @engine.Engine::open(ext_cnt_drv, ext_plan)
    let bg_eh : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2000; i = i + 1 {
      bg_eh.push([
        ("id", @driver.SqlValue::Text("bgeh_\{i}")),
        ("code", @driver.SqlValue::Text("EH_\{i}")),
      ])
    }
    ext_scale_eng.seed_rows(cap, "ext_host", bg_eh)
    let bg_ee : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_ee.push([
        ("id", @driver.SqlValue::Text("bgee_\{i}")),
        ("host_code", @driver.SqlValue::Text("EH_\{i % 2000}")),
        ("batch_tag", @driver.SqlValue::Text("bg_eb_\{i % 500}")),
        ("active", @driver.SqlValue::Bool(true)),
        ("ts", @driver.SqlValue::Int((i % 100).to_int64())),
        ("val", @driver.SqlValue::Int(i.to_int64())),
      ])
    }
    ext_scale_eng.seed_rows(cap, "ext_event", bg_ee)
    let _ = pg.execute("ANALYZE", [])

    let mut ext_birth_ref : @driver.SqlCountSnapshot? = None
    let mut ext_deact_ref : @driver.SqlCountSnapshot? = None
    for m_size in [1, 20, 1000] {
      let evts : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        evts.push(
          Map([
            ("id", @driver.SqlValue::Text("ee_\{m_size}_\{j}")),
            ("hcode", @driver.SqlValue::Text("EH_\{j % 10}")),
            ("batch", @driver.SqlValue::Text("eb_\{m_size}")),
            ("active", @driver.SqlValue::Bool(true)),
            ("ts", @driver.SqlValue::Int((1000 + j).to_int64())),
            ("val", @driver.SqlValue::Int((5000 + j).to_int64())),
          ]),
        )
      }
      ext_cap.captured.clear()
      ext_cnt.reset()
      let _ = ext_scale_eng.dispatch(
        "add_ext_events",
        input=@engine.DispatchInput::new(batch_items=Map([("act_be", evts)])),
      )
      let em = ext_cnt.snapshot()
      assert_eq(em.tx_attempts, 1)
      assert_eq(em.committed_tx, 1)
      match ext_birth_ref {
        None => ext_birth_ref = Some(em)
        Some(prev) => {
          assert_eq(em.sql_count, prev.sql_count)
          assert_eq(em.total_bound_params, prev.total_bound_params)
          assert_eq(em.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < ext_cap.captured.length(); k = k + 1 {
          let (stmt_sql, stmt_params) = ext_cap.captured[k]
          if !stmt_sql.has_prefix("SET ") && !stmt_sql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "ext_birth_\{k}", stmt_sql, stmt_params)
          }
        }
      }

      ext_cap.captured.clear()
      ext_cnt.reset()
      let _ = ext_scale_eng.dispatch(
        "deactivate_ext_batch",
        input=@engine.DispatchInput::new(
          params=Map([("batch", @driver.SqlValue::Text("eb_\{m_size}"))]),
        ),
      )
      let dm = ext_cnt.snapshot()
      assert_eq(dm.tx_attempts, 1)
      assert_eq(dm.committed_tx, 1)
      match ext_deact_ref {
        None => ext_deact_ref = Some(dm)
        Some(prev) => {
          assert_eq(dm.sql_count, prev.sql_count)
          assert_eq(dm.total_bound_params, prev.total_bound_params)
          assert_eq(dm.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < ext_cap.captured.length(); k = k + 1 {
          let (stmt_sql, stmt_params) = ext_cap.captured[k]
          if !stmt_sql.has_prefix("SET ") && !stmt_sql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "ext_deact_\{k}", stmt_sql, stmt_params)
          }
        }
      }
    }
  })
}
