///|
enum ScSlot {
  Witness
}

///|
enum ScBooking {
  Witness
}

///|
enum ScLine {
  Witness
}

///|
enum ScCart {
  Witness
}

///|
enum ScParent {
  Witness
}

///|
enum ScChild {
  Witness
}

///|
test "sql_plan_op: 1-to-1 bijection between samples and PlanOpTag" {
  let samples = @sql_compiler.all_sql_plan_op_variants_sample()
  let all_tags = @sql_compiler.all_plan_op_tags()
  assert_eq(samples.length(), all_tags.length())
  let seen : Map[@sql_compiler.PlanOpTag, Bool] = Map([])
  for op in samples {
    let tag = op.op_tag()
    assert_false(seen.contains(tag))
    seen[tag] = true
  }
  for tag in all_tags {
    assert_true(seen.contains(tag))
  }
}

///|
test "ddl: PG 18 NUMERIC, DEFERRABLE FK with parent_ref_col, UNIQUE, CHECK, _Change_, _DispatchReached_, _FoldStage_" {
  let (auth_parent, ent_parent, (p_code, p_total)) = @ontology.define_entity(
    ScParent::Witness,
    "parent",
    fn(m) {
      let code = m.fact_string("code")
      let total = m.derived_decimal("total", precision=18, scale=2)
      (code, total)
    },
  )
  let (auth_child, _ent_child, (c_pcode, c_amt, c_tag)) = @ontology.define_entity(
    ScChild::Witness,
    "child",
    fn(m) {
      let pcode = m.fact_ref(ent_parent, "parent_code", parent_ref_col="code")
      let amt = m.registered_decimal("amt", precision=18, scale=2)
      let tag = m.registered_string("tag")
      (pcode, amt, tag)
    },
  )

  let parent_total_def = auth_parent.define_derived(
    p_total,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="child",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("parent_code", parent_ref_col="code"),
      ]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(c_amt)),
      filter=None,
    ),
  )

  let parent_spec = auth_parent.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_parent_code",
        cols=ReadOnlyArray::from_array([p_code.col_name()]),
      ),
    ],
    derived=[parent_total_def],
  )
  let child_spec = auth_child.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_child_tag_mutable",
        cols=ReadOnlyArray::from_array([c_tag.col_name()]),
      ),
    ],
    foreign_keys=[
      {
        name: "fk_child_parent_code",
        child_fk_col: c_pcode.col_name(),
        target_entity: "parent",
        parent_ref_col: "code",
      },
    ],
  )

  let t_upd = auth_child.export_transition(
    "set_amt",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_child,
        c_amt,
        @ontology.Expr::LitDecimal(unscaled="1250", scale=2),
      ),
    ]),
  )
  let inter = @ontology.InteractionDecl::new("update_child", actions=[
    @ontology.bind_action(
      "act_set_amt",
      t_upd,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
    ),
  ])
  let mod = @ontology.SchemaModule::new(
    "m_ddl",
    entities=[parent_spec, child_spec],
    interactions=[inter],
  )
  let plan = @plan.compile_modules([mod])
  let bundle = @sql_compiler.compile_plan(plan)

  assert_true(bundle.has_deferred_constraints)
  let joined_buf = StringBuilder()
  for stmt in bundle.ddl_statements {
    joined_buf.write_string(stmt)
    joined_buf.write_string("\n---\n")
  }
  let joined = joined_buf.to_string()
  assert_true(joined.contains("CREATE TABLE IF NOT EXISTS \"_Change_\""))
  assert_true(
    joined.contains("CREATE TABLE IF NOT EXISTS \"_DispatchReached_\""),
  )
  assert_true(joined.contains("NUMERIC(18, 2)"))
  assert_true(
    joined.contains("CONSTRAINT \"uq_parent_code\" UNIQUE (\"code\")"),
  )
  assert_true(
    joined.contains(
      "CONSTRAINT \"uq_child_tag_mutable\" UNIQUE (\"tag\") DEFERRABLE INITIALLY DEFERRED",
    ),
  )
  assert_true(
    joined.contains(
      "CONSTRAINT \"fk_child_parent_code\" FOREIGN KEY (\"parent_code\") REFERENCES \"parent\"(\"code\") DEFERRABLE INITIALLY DEFERRED",
    ),
  )

  // Verify Count/Sum IVM op preserves parent_ref_col = "code"
  let mut found_ivm = false
  for op in bundle.ivm_ops {
    match op {
      @sql_compiler.SqlPlanOp::IvmCountSumDelta(
        host_entity="parent",
        derived_col="total",
        source_entity="child",
        child_fk_col="parent_code",
        parent_ref_col="code",
        sql~,
      ) => {
        found_ivm = true
        assert_true(sql.contains("h.\"code\" = d.ref_k"))
        assert_true(sql.contains("h.\"code\" = ANY($1::text[])"))
      }
      _ => ()
    }
  }
  assert_true(found_ivm)

  // Verify fold stage DDL contains explicit has_<col> / val_<col>
  let stage_ddl = @sql_compiler.compile_fold_stage_ddl(child_spec)
  assert_true(stage_ddl.contains("\"_FoldStage_child\""))
  assert_true(stage_ddl.contains("\"has_amt\" BOOLEAN NOT NULL DEFAULT FALSE"))
  assert_true(stage_ddl.contains("\"val_amt\" NUMERIC(18, 2)"))
}

///|
test "same_row_scalar: topological symbol substitution and div-by-zero protection" {
  let (auth_cart, ent_cart, c_total) = @ontology.define_entity(
    ScCart::Witness,
    "cart",
    fn(m) { m.derived_int("total") },
  )
  let (auth_line, _ent_line, (_l_cart, l_units, l_price, l_amount, l_unit_avg)) = @ontology.define_entity(
    ScLine::Witness,
    "line",
    fn(m) {
      let cart = m.fact_ref(ent_cart, "cart_id")
      let units = m.registered_int("units")
      let price = m.registered_int("price")
      let amount = m.derived_int("amount")
      let unit_avg = m.derived_int("unit_avg", nullable=true)
      (cart, units, price, amount, unit_avg)
    },
  )
  let d_amount = auth_line.define_derived(
    l_amount,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(l_units),
        @ontology.field_expr(l_price),
      ),
    ),
  )
  let d_avg = auth_line.define_derived(
    l_unit_avg,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Div,
        @ontology.field_expr(l_amount),
        @ontology.field_expr(l_units),
      ),
    ),
  )
  let d_total = auth_cart.define_derived(
    c_total,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="line",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("cart_id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(l_amount)),
      filter=None,
    ),
  )
  let mod = @ontology.SchemaModule::new("m_scalar", entities=[
    auth_cart.build_spec(derived=[d_total]),
    auth_line.build_spec(derived=[d_amount, d_avg]),
  ])
  let plan = @plan.compile_modules([mod])
  let refresh = @sql_compiler.compile_same_row_scalar_refresh_op(plan, "line")
  match refresh {
    Some(
      @sql_compiler.SqlPlanOp::IvmSameRowScalarRefresh(derived_cols~, sql~, ..),
    ) => {
      assert_eq(derived_cols.length(), 2)
      assert_eq(derived_cols[0], "amount")
      assert_eq(derived_cols[1], "unit_avg")
      assert_true(sql.contains("NULLIF((t.\"units\"), 0)"))
      // `unit_avg` uses topological substitution of `amount`, never raw stale `t."amount"`!
      assert_false(sql.contains("t.\"amount\""))
    }
    _ => fail("expected SameRowScalarRefresh op")
  }
}

///|
test "mixed_fold_set and gate: IS NOT TRUE and full non-derived _Change_ projection" {
  let (auth_slot, _ent_slot, (s_state, s_cap, s_a, s_b)) = @ontology.define_entity(
    ScSlot::Witness,
    "slot",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let cap = m.fact_int("cap")
      let a = m.registered_int("a")
      let b = m.registered_int("b")
      (st, cap, a, b)
    },
  )
  let gate = auth_slot.define_gate(
    "check_cap",
    entered_state="closed",
    refusal_code="CAP_INVALID",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Gte,
      @ontology.field_expr(s_cap),
      @ontology.Expr::LitInt(0L),
    ),
  )
  let spec = auth_slot.build_spec(gates=[gate])
  let (auth_bk, _ent_bk, _bk_id) = @ontology.define_entity(
    ScBooking::Witness,
    "bk",
    fn(m) { m.fact_string("tag") },
  )
  let _ = auth_bk
  let pub_op = @sql_compiler.compile_mixed_fold_set_single_publish_op(
    spec,
    ReadOnlyArray::from_array([
      {
        predicate_sql: "t.\"state\" = 'open'",
        col_assignments: ReadOnlyArray::from_array([("b", "(t.\"b\" + 1)")]),
      },
    ]),
  )
  match pub_op {
    @sql_compiler.SqlPlanOp::MixedFoldSetSinglePublish(sql~, ..) => {
      assert_true(sql.contains("\"_FoldStage_slot\""))
      assert_true(
        sql.contains(
          "WHERE t.\"id\" = ANY($2::text[]) OR (t.\"state\" = 'open')",
        ),
      )
      assert_true(
        sql.contains("OLD IS DISTINCT FROM NEW") ||
        sql.contains("c.old_val IS DISTINCT FROM c.new_val"),
      )
      assert_true(
        sql.contains(
          "DELETE FROM \"_FoldStage_slot\" WHERE \"tx_id\" = $1::bigint",
        ),
      )
      // All 4 non-derived columns appear in _Change_ projection
      assert_true(sql.contains("'state'"))
      assert_true(sql.contains("'cap'"))
      assert_true(sql.contains("'a'"))
      assert_true(sql.contains("'b'"))
    }
    _ => fail("expected MixedFoldSetSinglePublish")
  }
  let gate_op = @sql_compiler.compile_layer_end_gate_op(
    gate,
    Map([
      (@ontology.ColRef::new("slot", "cap"), @ontology.ColumnValueType::Int64),
    ]),
    Map([]),
  )
  match gate_op {
    @sql_compiler.SqlPlanOp::LayerEndGateCheck(sql~, ..) =>
      assert_true(sql.contains("IS NOT TRUE"))
    _ => fail("expected LayerEndGateCheck")
  }
  let _ = s_state
  let _ = s_a
  let _ = s_b
}

///|
fn count_substring(haystack : String, needle : String) -> Int32 {
  if needle.length() == 0 {
    return 0
  }
  let mut count : Int32 = 0
  let mut i = 0
  while i + needle.length() <= haystack.length() {
    let slice = haystack
      .clamped_view(start=i, end=i + needle.length())
      .to_owned()
    if slice == needle {
      count = count + 1
      i = i + needle.length()
    } else {
      i = i + 1
    }
  }
  count
}

///|
test "def_c20_01: merged multi-aggregate IVM emits strictly one UPDATE CTE per business host table in WITH" {
  let (auth_deal, _ent_deal, (_buyer, _seller, d_code, d_st, d_amt)) = @ontology.define_entity(
    ScBooking::Witness,
    "deal",
    fn(m) {
      let buyer = m.fact_string("buyer_id")
      let seller = m.fact_string("seller_id")
      let code = m.fact_string("host_code")
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let amt = m.fact_int("amt")
      (buyer, seller, code, st, amt)
    },
  )
  let _ = d_code
  let deal_spec = auth_deal.build_spec()
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([
    (@ontology.ColRef::new("deal", "buyer_id"), @ontology.ColumnValueType::Text),
    (
      @ontology.ColRef::new("deal", "seller_id"),
      @ontology.ColumnValueType::Text,
    ),
    (
      @ontology.ColRef::new("deal", "host_code"),
      @ontology.ColumnValueType::Text,
    ),
    (@ontology.ColRef::new("deal", "state"), @ontology.ColumnValueType::Text),
    (@ontology.ColRef::new("deal", "amt"), @ontology.ColumnValueType::Int64),
  ])
  let open_filter = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(d_st),
      @ontology.Expr::LitString("open"),
    ),
  )

  // 1. Same-FK + Dual-FK targeting same host `acct` on `parent_ref_col = "id"`
  let merged_same_pref = @sql_compiler.compile_merged_host_ivm_delta_cte(
    0,
    false,
    deal_spec,
    "acct",
    ReadOnlyArray::from_array([
      {
        derived_col: "buy_cnt",
        child_fk_col: "buyer_id",
        parent_ref_col: "id",
        agg: @ontology.AggOp::Count,
        filter: open_filter,
        is_decimal: false,
      },
      {
        derived_col: "buy_sum",
        child_fk_col: "buyer_id",
        parent_ref_col: "id",
        agg: @ontology.AggOp::Sum(@ontology.field_expr(d_amt)),
        filter: open_filter,
        is_decimal: false,
      },
      {
        derived_col: "sell_cnt",
        child_fk_col: "seller_id",
        parent_ref_col: "id",
        agg: @ontology.AggOp::Count,
        filter: open_filter,
        is_decimal: false,
      },
    ]),
    col_types,
  )
  match merged_same_pref {
    Some(cte_sql) => {
      let upd_op = @sql_compiler.compile_set_update_with_change_op(
        deal_spec,
        ReadOnlyArray::from_array([
          {
            predicate_sql: "t.\"state\" = 'open'",
            col_assignments: ReadOnlyArray::from_array([("state", "'closed'")]),
          },
        ]),
        ivm_ctes=ReadOnlyArray::from_array([cte_sql]),
      )
      match upd_op {
        @sql_compiler.SqlPlanOp::SetUpdateWithChange(sql~, ..) => {
          // Strictly 1 UPDATE per business table in the top-level WITH!
          assert_eq(count_substring(sql, "UPDATE \"deal\""), 1)
          assert_eq(count_substring(sql, "UPDATE \"acct\""), 1)
          assert_true(
            sql.contains("\"buy_cnt\" = COALESCE(h.\"buy_cnt\", 0) + _d.td0"),
          )
          assert_true(
            sql.contains("\"buy_sum\" = COALESCE(h.\"buy_sum\", 0) + _d.td1"),
          )
          assert_true(
            sql.contains("\"sell_cnt\" = COALESCE(h.\"sell_cnt\", 0) + _d.td2"),
          )
        }
        _ => fail("expected SetUpdateWithChange")
      }
    }
    None => fail("expected Some merged IVM CTE")
  }

  // 2. Mixed `parent_ref_col` (`id` + `code`) targeting the SAME host `acct` on SetBirthWithChange
  let merged_mixed_pref = @sql_compiler.compile_merged_host_ivm_delta_cte(
    0,
    true,
    deal_spec,
    "acct",
    ReadOnlyArray::from_array([
      {
        derived_col: "buy_cnt",
        child_fk_col: "buyer_id",
        parent_ref_col: "id",
        agg: @ontology.AggOp::Count,
        filter: open_filter,
        is_decimal: false,
      },
      {
        derived_col: "code_cnt",
        child_fk_col: "host_code",
        parent_ref_col: "code",
        agg: @ontology.AggOp::Count,
        filter: open_filter,
        is_decimal: false,
      },
    ]),
    col_types,
  )
  match merged_mixed_pref {
    Some(cte_sql) => {
      let birth_op = @sql_compiler.compile_set_birth_with_change_op(
        deal_spec,
        ivm_ctes=ReadOnlyArray::from_array([cte_sql]),
      )
      match birth_op {
        @sql_compiler.SqlPlanOp::SetBirthWithChange(sql~, ..) => {
          assert_eq(count_substring(sql, "UPDATE \"acct\""), 1)
          assert_true(sql.contains("WHERE h.\"id\" = _d.ref_k"))
          assert_true(sql.contains("JOIN \"acct\" AS _h ON _h.\"code\""))
        }
        _ => fail("expected SetBirthWithChange")
      }
    }
    None => fail("expected Some merged mixed-pref IVM CTE")
  }
}

///|
enum ScNatHost {
  Witness
}

///|
enum ScNatItem {
  Witness
}

///|
test "s21: DDL emits _GroupAnchor_, hidden NUMERIC(38, s_in) wide accumulators, boolean counters, and composite indexes" {
  let (
    auth_h,
    _ent_h,
    (_ht, _hr, h_cnt, h_sum, h_avg, h_wsum, h_any, h_every, h_lat, h_ear),
  ) = @ontology.define_entity(ScNatHost::Witness, "nat_host", fn(m) {
    let t = m.fact_string("tenant_id")
    let r = m.fact_string("region")
    let cnt = m.derived_int("cnt")
    let sum = m.derived_decimal("sum_amt", precision=18, scale=2)
    let avg = m.derived_decimal(
      "avg_amt",
      precision=18,
      scale=17,
      nullable=true,
    )
    let wsum = m.derived_decimal("wsum_amt", precision=18, scale=2)
    let any_ok = m.derived_bool("any_ok")
    let all_ok = m.derived_bool("all_ok")
    let lat = m.derived_int("latest_val", nullable=true)
    let ear = m.derived_int("earliest_val", nullable=true)
    (t, r, cnt, sum, avg, wsum, any_ok, all_ok, lat, ear)
  })
  let (auth_i, _ent_i, (_it, _ir, i_amt, i_hp, i_wt, i_ok, i_ts, i_val)) = @ontology.define_entity(
    ScNatItem::Witness,
    "nat_item",
    fn(m) {
      let t = m.registered_string("tenant_id")
      let r = m.registered_string("region")
      let amt = m.registered_decimal("amt", precision=18, scale=2)
      let hp = m.registered_decimal("hp", precision=18, scale=17)
      let wt = m.registered_int("wt")
      let ok = m.registered_bool("ok")
      let ts = m.registered_int("ts", nullable=true)
      let val = m.registered_int("val")
      (t, r, amt, hp, wt, ok, ts, val)
    },
  )
  let fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
    @ontology.FkPair::new("region", parent_ref_col="region"),
  ])
  let h_spec = auth_h.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_nat_host_tr",
        cols=ReadOnlyArray::from_array(["tenant_id", "region"]),
      ),
    ],
    derived=[
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(i_amt)),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(i_hp),
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=17,
          ),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_wsum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::WeightedSum(
            value=@ontology.field_expr(i_amt),
            weight=@ontology.field_expr(i_wt),
          ),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_any,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Any(@ontology.field_expr(i_ok)),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_every,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="nat_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Every(@ontology.field_expr(i_ok)),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="nat_item",
          group_by_fks=fks,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_ear,
        @ontology.DerivedDef::Extremum(
          source_entity="nat_item",
          group_by_fks=fks,
          kind=@ontology.ExtremumKind::Earliest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
    ],
  )
  let _ = i_ts
  let _ = i_val
  let mod = @ontology.SchemaModule::new("m_s21_ddl", entities=[
    h_spec,
    auth_i.build_spec(),
  ])
  let plan = @plan.compile_modules([mod])
  let bundle = @sql_compiler.compile_plan(plan)

  let joined_buf = StringBuilder()
  for stmt in bundle.ddl_statements {
    joined_buf.write_string(stmt)
    joined_buf.write_string("\n---\n")
  }
  let joined = joined_buf.to_string()
  assert_true(joined.contains("CREATE TABLE IF NOT EXISTS \"_GroupAnchor_\""))
  assert_true(
    joined.contains("\"_acc_sum_sum_amt\" NUMERIC(38, 2) NOT NULL DEFAULT 0"),
  )
  assert_true(
    joined.contains("\"_acc_sum_avg_amt\" NUMERIC(38, 17) NOT NULL DEFAULT 0"),
  )
  assert_true(joined.contains("\"_acc_cnt_avg_amt\" BIGINT NOT NULL DEFAULT 0"))
  assert_true(
    joined.contains("\"_acc_sum_wsum_amt\" NUMERIC(38, 2) NOT NULL DEFAULT 0"),
  )
  assert_true(joined.contains("\"_acc_true_any_ok\" BIGINT NOT NULL DEFAULT 0"))
  assert_true(
    joined.contains("\"_acc_false_all_ok\" BIGINT NOT NULL DEFAULT 0"),
  )
  // Synthesized host + extremum composite indexes with explicit NULLS ordering
  assert_true(joined.contains("\"idx_nat_host_hgrp_"))
  assert_true(
    joined.contains("\"ts\" DESC NULLS LAST, \"id\" COLLATE \"C\" ASC"),
  )
  assert_true(
    joined.contains("\"ts\" ASC NULLS FIRST, \"id\" COLLATE \"C\" ASC"),
  )

  // Verify ivm_ops includes GroupAnchorUpsert, IvmCountSumDelta (multi-col), and IvmExtremumRefresh
  let mut has_anchor = false
  let mut has_ext_latest = false
  let mut has_ext_earliest = false
  for op in bundle.ivm_ops {
    match op {
      @sql_compiler.SqlPlanOp::GroupAnchorUpsert(sql~) => {
        has_anchor = true
        assert_true(
          sql.contains(
            "GROUP BY u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\"",
          ),
        )
        assert_true(
          sql.contains(
            "ORDER BY u.agg_id COLLATE \"C\" ASC, u.group_key_hash COLLATE \"C\" ASC",
          ),
        )
      }
      @sql_compiler.SqlPlanOp::IvmExtremumRefresh(
        kind=@ontology.ExtremumKind::Latest,
        sql~,
        ..
      ) => {
        has_ext_latest = true
        assert_true(
          sql.contains("DESC NULLS LAST, s.\"id\" COLLATE \"C\" ASC LIMIT 1"),
        )
        assert_true(
          sql.contains(
            "RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver",
          ),
        )
      }
      @sql_compiler.SqlPlanOp::IvmExtremumRefresh(
        kind=@ontology.ExtremumKind::Earliest,
        sql~,
        ..
      ) => {
        has_ext_earliest = true
        assert_true(
          sql.contains("ASC NULLS FIRST, s.\"id\" COLLATE \"C\" ASC LIMIT 1"),
        )
        assert_true(
          sql.contains(
            "RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver",
          ),
        )
      }
      _ => ()
    }
  }
  assert_true(has_anchor)
  assert_true(has_ext_latest)
  assert_true(has_ext_earliest)
}

///|
test "s21: compile_decimal_round_div_sql uses * '1e-<s_out>'::numeric (zero / 10^s_out) for all 5 modes" {
  let modes = [
    @ontology.RoundingMode::HalfUp,
    @ontology.RoundingMode::HalfEven,
    @ontology.RoundingMode::Floor,
    @ontology.RoundingMode::Ceil,
    @ontology.RoundingMode::Truncate,
  ]
  for mode in modes {
    let sql = @sql_compiler.compile_decimal_round_div_sql(
      "h.\"_acc_sum_x\"", "h.\"_acc_cnt_x\"", 17, 18, 17, mode,
    )
    assert_true(sql.contains("* '1e-17'::numeric"))
    assert_true(sql.contains("DIV(ABS(_nd._n), _nd._d)"))
    assert_true(sql.contains("MOD(ABS(_nd._n), _nd._d)"))
    assert_true(sql.contains("THEN NULL::NUMERIC(18, 17)"))
    // Strictly forbid `/ (10::numeric ^ ...)` which triggers PG select_div_scale=16 truncation!
    assert_false(sql.contains("/ (10"))
    assert_false(sql.contains("^"))
  }
}

///|
test "s21 N-13: merged multi-key IVM CTE emits at most ONE UPDATE per host table across all 6 AggOps" {
  let (auth_h, _eh, (_ht, _hy, h_cnt, h_sum, h_avg, h_wsum, h_any, h_every)) = @ontology.define_entity(
    ScNatHost::Witness,
    "n13_host",
    fn(m) {
      (
        m.fact_string("tenant_id"),
        m.fact_int("year"),
        m.derived_int("cnt"),
        m.derived_decimal("sum_v", precision=18, scale=2),
        m.derived_decimal("avg_v", precision=18, scale=2, nullable=true),
        m.derived_decimal("wsum_v", precision=18, scale=2),
        m.derived_bool("any_ok"),
        m.derived_bool("all_ok"),
      )
    },
  )
  let (auth_i, _ei, (_it, _iy, i_v, i_w, i_ok)) = @ontology.define_entity(
    ScNatItem::Witness,
    "n13_item",
    fn(m) {
      (
        m.registered_string("tenant_id"),
        m.registered_int("year"),
        m.registered_decimal("v", precision=18, scale=2),
        m.registered_int("w"),
        m.registered_bool("ok"),
      )
    },
  )
  let fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
    @ontology.FkPair::new("year", parent_ref_col="year"),
  ])
  let h_spec = auth_h.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_n13_ty",
        cols=ReadOnlyArray::from_array(["tenant_id", "year"]),
      ),
    ],
    derived=[
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(i_v)),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(i_v),
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=2,
          ),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_wsum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::WeightedSum(
            value=@ontology.field_expr(i_v),
            weight=@ontology.field_expr(i_w),
          ),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_any,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Any(@ontology.field_expr(i_ok)),
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_every,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="n13_item",
          group_by_fks=fks,
          agg=@ontology.AggOp::Every(@ontology.field_expr(i_ok)),
          filter=None,
        ),
      ),
    ],
  )
  let i_spec = auth_i.build_spec()
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_s21_n13", entities=[h_spec, i_spec]),
  ])
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  for e in plan.entities() {
    for c in e.columns() {
      col_types[@ontology.ColRef::new(e.name(), c.name)] = c.value_type
    }
  }
  let aggs : Array[@sql_compiler.HostMultiKeyAggSpec] = []
  for dd in h_spec.derived() {
    match dd.def() {
      @ontology.DerivedDef::GroupAggregate(group_by_fks~, agg~, filter~, ..) => {
        let h_ty = col_types
          .get(@ontology.ColRef::new("n13_host", dd.col()))
          .unwrap_or(@ontology.ColumnValueType::Int64)
        aggs.push({
          derived_col: dd.col(),
          group_by_fks,
          agg,
          filter,
          host_col_type: h_ty,
        })
      }
      _ => ()
    }
  }
  let cte_sql = match
    @sql_compiler.compile_merged_host_multi_ivm_delta_cte(
      0,
      true,
      i_spec,
      "n13_host",
      ReadOnlyArray::from_array(aggs),
      col_types,
      plan_opt=Some(plan),
    ) {
    Some(s) => s
    None => fail("expected merged multi-key IVM CTE")
  }
  // N-13 invariant: at most ONE `UPDATE "n13_host"` inside the merged CTE!
  let mut upd_count = 0
  let needle = "UPDATE \"n13_host\""
  let nlen = needle.length()
  let slen = cte_sql.length()
  for idx = 0; idx + nlen <= slen; idx = idx + 1 {
    if cte_sql.clamped_view(start=idx, end=idx + nlen).to_owned() == needle {
      upd_count = upd_count + 1
    }
  }
  assert_eq(upd_count, 1)
  assert_true(cte_sql.contains("\"_version\" = h.\"_version\" + 1"))
  assert_true(
    cte_sql.contains(
      "RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver",
    ),
  )
}

///|
test "def_c25_01..03 compiler contracts: SameRowScalar 0-ULP Div & CAST(NUMERIC), Extremum natural-key anchor, typed OrderedLateralLock" {
  // DEF-C25-01: Decimal(18,17) SameRowScalar Div emits DIV/MOD + * '1e-17'::numeric + CAST(... AS NUMERIC(18, 17))
  let (ad, _ed, (d_n, d_d, d_q17, d_sub)) = @ontology.define_entity(
    ScNatHost::Witness,
    "sc_c25_div",
    fn(m) {
      (
        m.registered_decimal("num", precision=18, scale=0),
        m.registered_decimal("den", precision=18, scale=0),
        m.derived_decimal("q17", precision=18, scale=17, nullable=true),
        m.derived_decimal("sub", precision=18, scale=2),
      )
    },
  )
  let d_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_c25_div", entities=[
      ad.build_spec(derived=[
        ad.define_derived(
          d_q17,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Div,
              @ontology.field_expr(d_n),
              @ontology.field_expr(d_d),
            ),
          ),
        ),
        ad.define_derived(
          d_sub,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Mul,
              @ontology.field_expr(d_n),
              @ontology.field_expr(d_d),
            ),
          ),
        ),
      ]),
    ]),
  ])
  let subst = @sql_compiler.build_same_row_scalar_subst_map(
    d_plan, "sc_c25_div",
  )
  let q17_sql = subst["q17"]
  assert_true(q17_sql.contains("DIV(_nd._n, _nd._d)"))
  assert_true(q17_sql.contains("* '1e-17'::numeric"))
  assert_true(q17_sql.contains("AS NUMERIC(18, 17)"))
  assert_false(q17_sql.contains("/ NULLIF"))
  assert_false(q17_sql.contains("NUMERIC(64, 0)"))
  assert_true(subst["sub"].contains("AS NUMERIC(18, 2)"))

  // DEF-C25-02: 1-col non-FK parent_ref_col="id" Extremum triggers is_natural_key_grouping=true & GroupAnchorUpsert
  let (ah, _eh, (_hl, h_lat)) = @ontology.define_entity(
    ScNatHost::Witness,
    "sc_c25_eh",
    fn(m) { (m.fact_string("lbl"), m.derived_int("lat", nullable=true)) },
  )
  let (ai, _ei, (_ihk, _its, _iv)) = @ontology.define_entity(
    ScNatItem::Witness,
    "sc_c25_ei",
    fn(m) {
      (
        m.registered_string("hk"),
        m.registered_int("ts"),
        m.registered_int("val"),
      )
    },
  )
  let id_fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("hk", parent_ref_col="id"),
  ])
  let e_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_c25_ext", entities=[
      ah.build_spec(derived=[
        ah.define_derived(
          h_lat,
          @ontology.DerivedDef::Extremum(
            source_entity="sc_c25_ei",
            group_by_fks=id_fks,
            kind=@ontology.ExtremumKind::Latest,
            order_col="ts",
            value_col="val",
            filter=None,
          ),
        ),
      ]),
      ai.build_spec(),
    ]),
  ])
  assert_true(
    @sql_compiler.is_natural_key_grouping(
      e_plan, "sc_c25_eh", "sc_c25_ei", id_fks,
    ),
  )
  let e_bundle = @sql_compiler.compile_plan(e_plan)
  let mut has_ga = false
  for op in e_bundle.ivm_ops {
    match op {
      @sql_compiler.SqlPlanOp::GroupAnchorUpsert(..) => has_ga = true
      _ => ()
    }
  }
  assert_true(has_ga)

  // DEF-C25-03: Typed OrderedLateralLock for Int64 / Decimal / Bool omits COLLATE "C" on u.k
  match
    @sql_compiler.compile_ordered_lateral_lock_op(
      "items",
      ref_col="year",
      ref_col_type=@ontology.ColumnValueType::Int64,
    ) {
    @sql_compiler.SqlPlanOp::OrderedLateralLock(sql~, ..) => {
      assert_true(sql.contains("UNNEST($1::bigint[])"))
      assert_false(sql.contains("u.k COLLATE \"C\""))
    }
    _ => fail("expected OrderedLateralLock")
  }
  match
    @sql_compiler.compile_ordered_lateral_lock_op(
      "items",
      ref_col="price",
      ref_col_type=@ontology.ColumnValueType::Decimal(precision=18, scale=2),
    ) {
    @sql_compiler.SqlPlanOp::OrderedLateralLock(sql~, ..) => {
      assert_true(sql.contains("UNNEST($1::numeric[])"))
      assert_false(sql.contains("u.k COLLATE \"C\""))
    }
    _ => fail("expected OrderedLateralLock")
  }
  match
    @sql_compiler.compile_ordered_lateral_lock_op(
      "items",
      ref_col="flag",
      ref_col_type=@ontology.ColumnValueType::Bool,
    ) {
    @sql_compiler.SqlPlanOp::OrderedLateralLock(sql~, ..) => {
      assert_true(sql.contains("UNNEST($1::boolean[])"))
      assert_false(sql.contains("u.k COLLATE \"C\""))
    }
    _ => fail("expected OrderedLateralLock")
  }
}

///|
test "def_c26_01 compiler contract: Param/ArgField Decimal Div uses exact fractional DIV/MOD (zero NUMERIC(64,0) truncation) while Int64/Int64 stays integer div" {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([
    (
      @ontology.ColRef::new("e", "x"),
      @ontology.ColumnValueType::Decimal(precision=18, scale=2),
    ),
    (@ontology.ColRef::new("e", "ia"), @ontology.ColumnValueType::Int64),
  ])
  let pslots : Map[String, String] = Map([
    ("p_dec", "($3::numeric)"),
    ("p_dec2", "($4::NUMERIC(18, 2))"),
    ("p_int", "($5::bigint)"),
    ("arg:a_dec", "($6::numeric)"),
    ("arg:b_dec", "($7::numeric)"),
  ])
  // 1. TargetCol(Decimal) / Param(Decimal) with target_div_scale=Some(4): fractional DIV/MOD, ZERO NUMERIC(64,0)!
  let s1 = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Div,
      @ontology.Expr::TargetCol(entity="e", col="x"),
      @ontology.Expr::Param("p_dec"),
    ),
    col_types~,
    param_slots=pslots,
    target_div_scale=Some(4),
  )
  assert_true(s1.contains("DIV(_nd._n, _nd._d)"))
  assert_true(s1.contains("* '1e-4'::numeric"))
  assert_false(s1.contains("NUMERIC(64, 0)"))
  assert_false(s1.contains("/ NULLIF"))

  // 2. Param(Decimal) / Param(Decimal) with target_div_scale=Some(17): hits exact DIV/MOD (NOT bare `/`!)
  let s2 = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Div,
      @ontology.Expr::Param("p_dec"),
      @ontology.Expr::Param("p_dec2"),
    ),
    col_types~,
    param_slots=pslots,
    target_div_scale=Some(17),
  )
  assert_true(s2.contains("DIV(_nd._n, _nd._d)"))
  assert_true(s2.contains("* '1e-17'::numeric"))
  assert_false(s2.contains("/ NULLIF"))

  // 3. ArgField(Decimal) / ArgField(Decimal) with target_div_scale=None: dynamic GREATEST(scale, 24)!
  let s3 = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Div,
      @ontology.Expr::ArgField("a_dec"),
      @ontology.Expr::ArgField("b_dec"),
    ),
    col_types~,
    param_slots=pslots,
    target_div_scale=None,
  )
  assert_true(
    s3.contains(
      "GREATEST(COALESCE(scale(_base._num), 0), COALESCE(scale(_base._den), 0), 24)",
    ),
  )
  assert_true(s3.contains("DIV(_nd._n, _nd._d)"))
  assert_false(s3.contains("/ NULLIF"))

  // 4. Pure Int64 / Int64 (`TargetCol(Int64) / Param(Int64)`): stays integer division!
  let s4 = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Div,
      @ontology.Expr::TargetCol(entity="e", col="ia"),
      @ontology.Expr::Param("p_int"),
    ),
    col_types~,
    param_slots=pslots,
  )
  assert_true(s4.contains("/ NULLIF"))
  assert_false(s4.contains("DIV("))
}

///|
test "m02_s22 compiler contracts: KeyedProjection DDL/merge/delete-zero/Mode-C CTE, Lookup target anchor + reverse refresh, SCC gate ASC, and 28-variant bijection" {
  // 1. Verify SqlPlanOp 1-to-1 bijection across all compiled variants
  let samples = @sql_compiler.all_sql_plan_op_variants_sample()
  let tags = @sql_compiler.all_plan_op_tags()
  assert_eq(samples.length(), tags.length())
  assert_true(samples.length() >= 28)

  // 2. Verify TableGateLock explicitly deduplicates & sorts ASC by (kind_rank, gate_id)
  match
    @sql_compiler.compile_table_gate_lock_op(
      ReadOnlyArray::from_array([
        @sql_compiler.scc_gate_table_name(10002L),
        @sql_compiler.erasure_gate_table_name(2L),
        @sql_compiler.scc_gate_table_name(10001L),
        @sql_compiler.erasure_gate_table_name(1L),
        @sql_compiler.scc_gate_table_name(10001L),
      ]),
      exclusive=true,
    ) {
    @sql_compiler.SqlPlanOp::TableGateLock(gate_tables~, exclusive~, sql~) => {
      assert_eq(exclusive, true)
      assert_eq(
        gate_tables,
        ReadOnlyArray::from_array([
          "_Gate_Erasure_1", "_Gate_Erasure_2", "_Gate_Scc_10001", "_Gate_Scc_10002",
        ]),
      )
      assert_eq(
        sql, "LOCK TABLE \"_Gate_Erasure_1\", \"_Gate_Erasure_2\", \"_Gate_Scc_10001\", \"_Gate_Scc_10002\" IN EXCLUSIVE MODE",
      )
    }
    _ => fail("expected TableGateLock")
  }
  match
    @sql_compiler.compile_table_gate_lock_op(
      ReadOnlyArray::from_array([@sql_compiler.erasure_gate_table_name(3L)]),
      exclusive=false,
    ) {
    @sql_compiler.SqlPlanOp::TableGateLock(exclusive~, sql~, ..) => {
      assert_eq(exclusive, false)
      assert_eq(sql, "LOCK TABLE \"_Gate_Erasure_3\" IN SHARE MODE")
    }
    _ => fail("expected TableGateLock SHARE")
  }

  // 3. Verify Lookup Target Write Version-Bump Anchor & Reverse Refresh SQL with parent_ref_col != "id"
  match
    @sql_compiler.compile_lookup_target_anchor_op(
      "lkp_host", "tgt_code", "lkp_tgt", "code",
    ) {
    @sql_compiler.SqlPlanOp::IvmLookupTargetAnchor(sql~, ..) => {
      assert_true(
        sql.contains("t.\"code\" = ANY(ARRAY(SELECT _ref FROM ptr_vals))"),
      )
      assert_true(
        sql.contains(
          "ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF t",
        ),
      )
      assert_true(sql.contains("\"_version\" = t.\"_version\" + 1"))
      assert_true(
        sql.contains(
          "RETURNING t.\"id\" AS _row_id, t.\"_version\" AS _new_ver",
        ),
      )
    }
    _ => fail("expected IvmLookupTargetAnchor")
  }
  match
    @sql_compiler.compile_lookup_reverse_refresh_op(
      "lkp_host", "mat_lbl", "lkp_tgt", "tgt_code", "code", "label",
    ) {
    @sql_compiler.SqlPlanOp::IvmLookupReverseRefresh(sql~, ..) => {
      assert_true(sql.contains("t.\"code\" AS _ref"))
      assert_true(
        sql.contains("h.\"tgt_code\" = ANY(ARRAY(SELECT _ref FROM t_rows))"),
      )
      assert_true(
        sql.contains(
          "ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h",
        ),
      )
      assert_true(sql.contains("\"_version\" = host.\"_version\" + 1"))
      assert_true(
        sql.contains(
          "RETURNING host.\"id\" AS _row_id, host.\"_version\" AS _new_ver",
        ),
      )
    }
    _ => fail("expected IvmLookupReverseRefresh")
  }

  // 4. Verify KeyedProjection DDL (`_kp_multiplicity`, `_acc_sum_*`, `_kp_nat_key_*`) & Mode C/D SQL
  let (sa, _, (_sa_k0, _sa_k1, sa_amt, sa_st)) = @ontology.define_entity(
    ScNatItem::Witness,
    "sc_kp_src",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("bucket"),
        m.registered_decimal("amt", precision=18, scale=2),
        m.state_col("state", states=["active", "inactive"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let (pa, _, (_pa_k0, _pa_k1, pa_cnt, pa_sum)) = @ontology.define_entity(
    ScNatHost::Witness,
    "sc_kp_proj",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("bucket"),
        m.derived_int("cnt"),
        m.derived_decimal("total_amt", precision=18, scale=2),
      )
    },
  )
  let active_flt = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(sa_st),
    @ontology.Expr::LitString("active"),
  )
  let kp_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_kp", entities=[
      sa.build_spec(),
      pa.build_spec(derived=[
        pa.define_derived(
          pa_cnt,
          @ontology.DerivedDef::keyed_projection(
            source_entity="sc_kp_src",
            key_cols=ReadOnlyArray::from_array(["tenant", "bucket"]),
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(@ontology.ProjectionReducer::Count),
            filter=Some(active_flt),
          ),
        ),
        pa.define_derived(
          pa_sum,
          @ontology.DerivedDef::keyed_projection(
            source_entity="sc_kp_src",
            key_cols=ReadOnlyArray::from_array(["tenant", "bucket"]),
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(sa_amt)),
            ),
            filter=Some(active_flt),
          ),
        ),
      ]),
    ]),
  ])
  let bundle = @sql_compiler.compile_plan(kp_plan)
  let mut found_kp_ddl = false
  for stmt in bundle.ddl_statements {
    if stmt.contains("CREATE TABLE IF NOT EXISTS \"sc_kp_proj\"") {
      found_kp_ddl = true
      assert_true(
        stmt.contains("\"_kp_multiplicity\" BIGINT NOT NULL DEFAULT 0"),
      )
      assert_true(
        stmt.contains(
          "\"_acc_sum_total_amt\" NUMERIC(38, 2) NOT NULL DEFAULT 0",
        ),
      )
      assert_true(
        stmt.contains(
          "CONSTRAINT \"_kp_nat_key_sc_kp_proj\" UNIQUE (\"tenant\", \"bucket\")",
        ),
      )
    }
  }
  assert_true(found_kp_ddl)
  let mut has_kp_merge = false
  let mut has_kp_del = false
  for op in bundle.ivm_ops {
    match op {
      @sql_compiler.SqlPlanOp::IvmKeyedProjectionMerge(sql~, ..) => {
        has_kp_merge = true
        assert_true(sql.contains("$3::bigint[]"))
        assert_false(sql.contains("u.k1 COLLATE \"C\""))
        assert_true(
          sql.contains("ON CONFLICT (\"tenant\", \"bucket\") DO UPDATE"),
        )
      }
      @sql_compiler.SqlPlanOp::IvmKeyedProjectionDeleteZero(sql~, ..) => {
        has_kp_del = true
        assert_true(sql.contains("\"_kp_multiplicity\" <= 0"))
      }
      _ => ()
    }
  }
  assert_true(has_kp_merge)
  assert_true(has_kp_del)
}

///|
enum ScC29SameSrc {
  Witness
}

///|
enum ScC29SameProj {
  Witness
}

///|
test "def_c29_03_04: compile_set_kp_delta_cte merges same-source streams without duplicate columns and nullify SQL uses typed array" {
  let (sa, _es, (_s_sku, s_fa, s_fb, s_va, s_vb)) = @ontology.define_entity(
    ScC29SameSrc::Witness,
    "sc_c29_src",
    fn(m) {
      (
        m.fact_string("sku"),
        m.registered_bool("fa"),
        m.registered_bool("fb"),
        m.registered_int("va"),
        m.registered_int("vb"),
      )
    },
  )
  let (pa, _ep, (_p_sku, p_cnt, p_sum)) = @ontology.define_entity(
    ScC29SameProj::Witness,
    "sc_c29_proj",
    fn(m) {
      (m.fact_string("sku"), m.derived_int("cnt"), m.derived_int("tot_sum"))
    },
  )
  let src_spec = sa.build_spec()
  let proj_spec = pa.build_spec(derived=[
    pa.define_derived(
      p_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="sc_c29_src",
        key_cols=ReadOnlyArray::from_array(["sku"]),
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=Some(@ontology.field_expr(s_fa)),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="sc_c29_src",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.Expr::LitInt(1L),
            reducer=Some(@ontology.ProjectionReducer::Count),
            filter=Some(@ontology.field_expr(s_fb)),
          ),
        ]),
      ),
    ),
    pa.define_derived(
      p_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="sc_c29_src",
        key_cols=ReadOnlyArray::from_array(["sku"]),
        value_expr=@ontology.field_expr(s_va),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_va)),
        ),
        filter=Some(@ontology.field_expr(s_fa)),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="sc_c29_src",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.field_expr(s_vb),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_vb)),
            ),
            filter=Some(@ontology.field_expr(s_fb)),
          ),
        ]),
      ),
    ),
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_c29_03", entities=[src_spec, proj_spec]),
  ])
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  for ent in plan.entities() {
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
    }
  }
  let cte = @sql_compiler.compile_set_kp_delta_cte(
    0, true, src_spec, proj_spec, col_types, plan,
  ).unwrap()
  assert_true(
    cte.contains(
      "INSERT INTO \"sc_c29_proj\" (\"id\", \"sku\", \"_kp_multiplicity\", \"cnt\", \"tot_sum\")",
    ),
  )
  assert_false(cte.contains("\"cnt\", \"cnt\""))
  assert_false(cte.contains("\"tot_sum\", \"tot_sum\""))

  // Verify `compile_lookup_multi_reverse_nullify_sql` uses typed non-Text `bigint[]` array + ordered lock
  let null_col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([
    (@ontology.ColRef::new("kp_t", "knum"), @ontology.ColumnValueType::Int64),
  ])
  let null_sql = @sql_compiler.compile_lookup_multi_reverse_nullify_sql(
    "card_h",
    "k_ptr",
    "kp_t",
    "knum",
    ReadOnlyArray::from_array(["mat_a", "mat_b"]),
    null_col_types,
  )
  assert_true(null_sql.contains("UNNEST($1::bigint[])"))
  assert_true(
    null_sql.contains(
      "ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h",
    ),
  )
  assert_true(
    null_sql.contains(
      "SET \"_version\" = host.\"_version\" + 1, \"mat_a\" = NULL, \"mat_b\" = NULL",
    ),
  )
  assert_true(
    null_sql.contains(
      "RETURNING host.\"id\" AS _row_id, host.\"_version\" AS _new_ver",
    ),
  )
}

///|
enum ScS23Order {
  Witness
}

///|
enum ScS23Cust {
  Witness
}

///|
enum ScS23Reg {
  Witness
}

///|
test "m02_s23 sql_compiler: single-SQL read queries, 3VL LEFT JOIN witness, WITH _seek UNION ALL branches, GROUP BY 0-ULP AVG, and dual-mode Nearest DDL" {
  let (auth_reg, ent_reg, (r_tier, _r_blk)) = @ontology.define_entity(
    ScS23Reg::Witness,
    "s23_reg",
    fn(m) {
      let tier = m.registered_string("tier", nullable=true)
      let blk = m.registered_bool("blocked", nullable=true)
      (tier, blk)
    },
  )
  let (auth_cust, ent_cust, (_c_reg, _c_name)) = @ontology.define_entity(
    ScS23Cust::Witness,
    "s23_cust",
    fn(m) {
      let reg = m.registered_ref(ent_reg, "reg_id", nullable=true)
      let nm = m.registered_string("name", nullable=true)
      (reg, nm)
    },
  )
  let (auth_ord, _, (o_cust, o_cat, o_score, _o_amt, o_pii, _o_emb)) = @ontology.define_entity(
    ScS23Order::Witness,
    "s23_ord",
    fn(m) {
      let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
      let cat = m.registered_string("cat", nullable=true)
      let score = m.registered_int("score", nullable=true)
      let amt = m.registered_decimal(
        "amt",
        precision=18,
        scale=17,
        nullable=true,
      )
      let pii = m.registered_personal_string(
        "contact",
        subject_entity="s23_ord",
        subject_path=["id"],
      )
      let emb = m.registered_vector("emb", dims=8, nullable=true)
      (cust, cat, score, amt, pii, emb)
    },
  )

  let q_3vl = @ontology.QuerySpec::new(
    name="q_3vl",
    entity="s23_ord",
    joins=[
      @ontology.QueryJoinHop::new(
        join_alias="c",
        from_fk_col="cust_id",
        target_entity="s23_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="s23_reg",
      ),
    ],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::JoinCol(join_alias="r", col="blocked"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
    projections=[
      @ontology.project_field(o_cust),
      @ontology.project_field(o_cat),
    ],
    join_projections=[("r", "tier", "reg_tier")],
  )
  let q_seek = @ontology.QuerySpec::new(
    name="q_seek",
    entity="s23_ord",
    projections=[
      @ontology.project_field(o_cat),
      @ontology.project_field(o_score),
    ],
    order_by=[
      ("cat", @ontology.SortDir::AscNullsFirst),
      ("score", @ontology.SortDir::DescNullsLast),
    ],
    limit=Some(10),
  )
  let q_pii_seek = @ontology.QuerySpec::new(
    name="q_pii_seek",
    entity="s23_ord",
    projections=[@ontology.project_field(o_pii)],
    order_by=[("contact", @ontology.SortDir::AscNullsFirst)],
    limit=Some(10),
  )
  let q_grp = @ontology.QuerySpec::new(
    name="q_grp",
    entity="s23_ord",
    group_by=["cat"],
    aggregates=[
      @ontology.QueryAggCol::new(
        output_name="cnt",
        op=@ontology.QueryAggOp::CountAll,
      ),
      @ontology.QueryAggCol::new(
        output_name="avg_hu",
        op=@ontology.QueryAggOp::Avg(
          col="amt",
          rounding=@ontology.RoundingMode::HalfUp,
          out_precision=18,
          out_scale=17,
        ),
      ),
    ],
  )
  let q_near_hnsw = @ontology.QuerySpec::new(
    name="q_near_hnsw",
    entity="s23_ord",
    projections=[@ontology.project_field(o_cat)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::L2,
        limit=10,
        ann_k=20,
      ),
    ),
  )
  let q_near_exact = @ontology.QuerySpec::new(
    name="q_near_exact",
    entity="s23_ord",
    projections=[@ontology.project_field(o_cat)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::Cosine,
        limit=10,
        ann_k=20,
        force_exact=true,
      ),
    ),
  )
  let _ = r_tier

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "sc_s23",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
      ],
      queries=[q_3vl, q_seek, q_pii_seek, q_grp, q_near_hnsw, q_near_exact],
    ),
  ])

  let bundle = @sql_compiler.compile_plan(plan)
  // 1. Vector extension DDL emitted first
  assert_eq(bundle.ddl_statements[0], "CREATE EXTENSION IF NOT EXISTS vector")
  assert_eq(bundle.query_ops.length(), 6)

  // 2. 3VL LEFT JOIN witness protection in NOT (...)
  let c_3vl = @sql_compiler.compile_read_query(
    plan,
    q_3vl,
    plan.compiled_query("q_3vl").unwrap(),
  )
  assert_eq(c_3vl.op.op_tag(), @sql_compiler.PlanOpTag::ReadQuerySelectTag)
  assert_true(
    c_3vl.sql.contains("\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"),
  )
  assert_true(c_3vl.sql.contains("LEFT JOIN \"s23_cust\" AS \"c\""))
  assert_true(c_3vl.sql.contains("LEFT JOIN \"s23_reg\" AS \"r\""))

  // 3. WITH "_seek" AS (... UNION ALL ...) branch counts across null masks
  let c_seek_00 = @sql_compiler.compile_read_query(
    plan,
    q_seek,
    plan.compiled_query("q_seek").unwrap(),
    cursor_null_mask=Some(ReadOnlyArray::from_array([false, false])),
  )
  assert_eq(
    c_seek_00.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQuerySeekCursorTag,
  )
  assert_true(c_seek_00.sql.has_prefix("WITH \"_seek\" AS ("))
  assert_false(c_seek_00.sql.contains("IS NOT DISTINCT FROM"))
  assert_false(c_seek_00.sql.contains(" OR "))
  // 4 branches for (ASC non-null: 1, DESC non-null: 2, id: 1) => 3 UNION ALL separators
  assert_eq(c_seek_00.sql.split(" UNION ALL ").collect().length(), 4)

  let c_seek_01 = @sql_compiler.compile_read_query(
    plan,
    q_seek,
    plan.compiled_query("q_seek").unwrap(),
    cursor_null_mask=Some(ReadOnlyArray::from_array([false, true])),
  )
  // 2 branches for (ASC non-null: 1, DESC null: 0, id: 1)
  assert_eq(c_seek_01.sql.split(" UNION ALL ").collect().length(), 2)

  // 4. Erasable Personal sort fallback -> anchor_only single branch
  let c_pii = @sql_compiler.compile_read_query(
    plan,
    q_pii_seek,
    plan.compiled_query("q_pii_seek").unwrap(),
    cursor_null_mask=Some(ReadOnlyArray::from_array([])),
  )
  assert_true(c_pii.anchor_only)
  assert_eq(c_pii.sql.split(" UNION ALL ").collect().length(), 1)
  assert_true(c_pii.sql.contains("t.\"id\" COLLATE \"C\" > "))

  // 5. GROUP BY 0-ULP AVG (`* '1e-17'::numeric`)
  let c_grp = @sql_compiler.compile_read_query(
    plan,
    q_grp,
    plan.compiled_query("q_grp").unwrap(),
  )
  assert_eq(c_grp.op.op_tag(), @sql_compiler.PlanOpTag::ReadQueryGroupByTag)
  assert_true(c_grp.sql.has_prefix("WITH \"_grp\" AS ("))
  assert_true(c_grp.sql.contains("DIV(ABS(_nd._n), _nd._d)"))
  assert_true(c_grp.sql.contains("* '1e-17'::numeric"))

  // 6. Dual-mode Nearest (L2 HNSW Mode B `<->` + `vector_l2_ops` vs Cosine Exact Mode A `<=>`)
  let c_hnsw = @sql_compiler.compile_read_query(
    plan,
    q_near_hnsw,
    plan.compiled_query("q_near_hnsw").unwrap(),
  )
  assert_eq(
    c_hnsw.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
  )
  assert_true(c_hnsw.sql.has_prefix("WITH \"_ann\" AS ("))
  assert_true(c_hnsw.sql.contains("<->"))
  let mut has_l2_ops = false
  for s in bundle.ddl_statements {
    if s.contains("USING hnsw") && s.contains("vector_l2_ops") {
      has_l2_ops = true
    }
  }
  assert_true(has_l2_ops)

  let c_exact = @sql_compiler.compile_read_query(
    plan,
    q_near_exact,
    plan.compiled_query("q_near_exact").unwrap(),
  )
  assert_eq(
    c_exact.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestExactTag,
  )
  assert_true(c_exact.sql.has_prefix("WITH \"auth_rows\" AS MATERIALIZED ("))
  assert_true(c_exact.sql.contains("<=>"))
}

///|
test "def_c31_04 sql_compiler: multi-hop IsNull(JoinCol(col != id)) & IfElse attach path witnesses while JoinCol(id) IS NULL stays explicit" {
  let (auth_reg, ent_reg, _r_tier) = @ontology.define_entity(
    ScS23Reg::Witness,
    "sc_c31_reg",
    fn(m) { m.registered_string("tier", nullable=true) },
  )
  let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
    ScS23Cust::Witness,
    "sc_c31_cust",
    fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
  )
  let (auth_ord, _, o_cust) = @ontology.define_entity(
    ScS23Order::Witness,
    "sc_c31_ord",
    fn(m) { m.registered_ref(ent_cust, "cust_id", nullable=true) },
  )
  let joins = [
    @ontology.QueryJoinHop::new(
      join_alias="c",
      from_fk_col="cust_id",
      target_entity="sc_c31_cust",
    ),
    @ontology.QueryJoinHop::new(
      join_alias="r",
      from_alias="c",
      from_fk_col="reg_id",
      target_entity="sc_c31_reg",
    ),
  ]
  let q_attr = @ontology.QuerySpec::new(
    name="q_attr_null",
    entity="sc_c31_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::IsNull,
          @ontology.Expr::JoinCol(join_alias="r", col="tier"),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_cust)],
  )
  let q_hop_id = @ontology.QuerySpec::new(
    name="q_hop_id_null",
    entity="sc_c31_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::IsNull,
          @ontology.Expr::JoinCol(join_alias="r", col="id"),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_cust)],
  )
  let q_if = @ontology.QuerySpec::new(
    name="q_ifelse",
    entity="sc_c31_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::IfElse(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            @ontology.Expr::LitString("gold"),
          ),
          then_expr=@ontology.Expr::LitBool(false),
          else_expr=@ontology.Expr::LitBool(true),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_cust)],
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "sc_c31_04",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
      ],
      queries=[q_attr, q_hop_id, q_if],
    ),
  ])

  let c_attr = @sql_compiler.compile_read_query(
    plan,
    q_attr,
    plan.compiled_query("q_attr_null").unwrap(),
  )
  assert_true(
    c_attr.sql.contains("\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"),
  )
  assert_true(c_attr.sql.contains("\"r\".\"tier\") IS NULL"))

  let c_hop_id = @sql_compiler.compile_read_query(
    plan,
    q_hop_id,
    plan.compiled_query("q_hop_id_null").unwrap(),
  )
  assert_false(c_hop_id.sql.contains("\"r\".\"id\" IS NOT NULL"))
  assert_true(c_hop_id.sql.contains("\"r\".\"id\") IS NULL"))

  let c_if = @sql_compiler.compile_read_query(
    plan,
    q_if,
    plan.compiled_query("q_ifelse").unwrap(),
  )
  assert_true(
    c_if.sql.contains("\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"),
  )
  assert_true(c_if.sql.contains("CASE WHEN"))
}

///|
enum ScS31Host {
  Witness
}

///|
test "m03_s31 sql_compiler: 50-variant SqlPlanOp bijection, _Outbox_ & per-timer _timer_gen DDL, partial indexes, and async SQL ops" {
  // 1. Verify 56-variant 1-to-1 bijection between SqlPlanOp and PlanOpTag
  let samples = @sql_compiler.all_sql_plan_op_variants_sample()
  let tags = @sql_compiler.all_plan_op_tags()
  assert_eq(samples.length(), 56)
  assert_eq(tags.length(), 56)
  let seen : Map[@sql_compiler.PlanOpTag, Bool] = Map([])
  for op in samples {
    let tg = op.op_tag()
    assert_false(seen.contains(tg))
    seen[tg] = true
  }
  for tg in tags {
    assert_true(seen.contains(tg))
  }

  // 2. Compile schema with 1 Outbox + 2 independent Timers on same host
  let (auth_h, ent_h, (h_st, h_amt, h_src, h_due1, h_due2)) = @ontology.define_entity(
    ScS31Host::Witness,
    "sc_s31_host",
    fn(m) {
      let st = m.state_col("state", states=["pending", "reminded", "expired"], initial_states=[
        "pending",
      ])
      let amt = m.fact_int("amount")
      let src = m.registered_timestamp("appt_at_ms", nullable=true)
      let d1 = m.registered_timestamp("remind_due_ms", nullable=true)
      let d2 = m.registered_timestamp("expire_due_ms", nullable=true)
      (st, amt, src, d1, d2)
    },
  )
  let _ = (h_src, h_due1, h_due2)
  let tr_rem = auth_h.export_transition(
    "mark_reminded",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "reminded")]),
  )
  let tr_exp = auth_h.export_transition(
    "mark_expired",
    from_states=Some(["pending", "reminded"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "expired")]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_sc_s31",
      entities=[auth_h.build_spec()],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_exp",
          topic="orders.expired",
          source_entity="sc_s31_host",
          trigger_state=Some("expired"),
          payload_cols=[@ontology.project_field(h_amt)],
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="remind_t",
          host=ent_h,
          due_at_col="remind_due_ms",
          transition=tr_rem,
          active_states=["pending"],
          schedule=@ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col="appt_at_ms",
            fixed_timezone=Some("Asia/Tokyo"),
            timezone_col=None,
            day_offset=1L,
            cutover_minute=0L,
          ),
        ),
        @ontology.TimerDecl::on_transition(
          name="expire_t",
          host=ent_h,
          due_at_col="expire_due_ms",
          transition=tr_exp,
          active_states=["pending", "reminded"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="appt_at_ms",
            delay_ms=60000L,
          ),
        ),
      ],
    ),
  ])
  let bundle = @sql_compiler.compile_plan(plan)

  // Verify DDL contains _outbox_id_seq, _Outbox_, per-timer _timer_gen columns, and partial indexes
  let mut has_ob_seq = false
  let mut has_ob_tbl = false
  let mut has_host_gens = false
  let mut has_ob_claim_idx = false
  let mut has_t1_idx = false
  let mut has_t2_idx = false
  for ddl in bundle.ddl_statements {
    if ddl.contains("CREATE SEQUENCE IF NOT EXISTS \"_outbox_id_seq\"") {
      has_ob_seq = true
    }
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"_Outbox_\"") {
      has_ob_tbl = true
    }
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"sc_s31_host\"") &&
      ddl.contains("\"_timer_gen_remind_t\" BIGINT NOT NULL DEFAULT 0") &&
      ddl.contains("\"_timer_gen_expire_t\" BIGINT NOT NULL DEFAULT 0") {
      has_host_gens = true
    }
    if ddl.contains("idx__Outbox__pending_claim") &&
      ddl.contains("WHERE \"status\" = 'pending'") &&
      ddl.contains("\"topic\" COLLATE \"C\"") {
      has_ob_claim_idx = true
    }
    if ddl.contains("idx_sc_s31_host_timer_remind_t_due") &&
      ddl.contains("WHERE \"remind_due_ms\" IS NOT NULL") {
      has_t1_idx = true
    }
    if ddl.contains("idx_sc_s31_host_timer_expire_t_due") &&
      ddl.contains("WHERE \"expire_due_ms\" IS NOT NULL") {
      has_t2_idx = true
    }
  }
  assert_true(has_ob_seq)
  assert_true(has_ob_tbl)
  assert_true(has_host_gens)
  assert_true(has_ob_claim_idx)
  assert_true(has_t1_idx)
  assert_true(has_t2_idx)

  // Verify compiled outbox_ops (5) and timer_ops (2 * 3 = 6)
  assert_eq(bundle.outbox_ops.length(), 5)
  assert_eq(bundle.timer_ops.length(), 6)
  assert_eq(
    bundle.outbox_ops[0].op_tag(),
    @sql_compiler.PlanOpTag::OutboxEnqueueBatchTag,
  )
  assert_eq(
    bundle.outbox_ops[1].op_tag(),
    @sql_compiler.PlanOpTag::OutboxClaimBatchTag,
  )
  assert_eq(
    bundle.outbox_ops[2].op_tag(),
    @sql_compiler.PlanOpTag::OutboxAckBatchTag,
  )
  assert_eq(
    bundle.outbox_ops[3].op_tag(),
    @sql_compiler.PlanOpTag::OutboxFailBatchTag,
  )
  assert_eq(
    bundle.outbox_ops[4].op_tag(),
    @sql_compiler.PlanOpTag::OutboxReclaimExpiredLeasesTag,
  )
  assert_eq(
    bundle.timer_ops[0].op_tag(),
    @sql_compiler.PlanOpTag::TimerRearmBatchTag,
  )
  assert_eq(
    bundle.timer_ops[1].op_tag(),
    @sql_compiler.PlanOpTag::TimerScanDueTag,
  )
  assert_eq(
    bundle.timer_ops[2].op_tag(),
    @sql_compiler.PlanOpTag::TimerFenceLockCheckTag,
  )
}

///|
enum ScS32Order {
  Witness
}

///|
enum ScS32Child {
  Witness
}

///|
test "m03_s32 sql_compiler: _CausalRoot_, _ExternalReceipt_, _ExternalProcessAttempt_ DDL, host _ep_fence_, and 14 new async SqlPlanOps" {
  let (auth_o, ent_o, (o_st, o_amt, o_due)) = @ontology.define_entity(
    ScS32Order::Witness,
    "sc_s32_ord",
    fn(m) {
      let st = m.state_col("state", states=["paying", "paid", "cancelled"], initial_states=[
        "paying",
      ])
      let amt = m.fact_int("amount")
      let due = m.registered_timestamp("due_ms", nullable=true)
      (st, amt, due)
    },
  )
  let (auth_c, ent_c, (c_st, c_ord, c_due)) = @ontology.define_entity(
    ScS32Child::Witness,
    "sc_s32_child",
    fn(m) {
      let st = m.state_col("state", states=["open", "expired"], initial_states=[
        "open",
      ])
      let ord = m.fact_string("order_id")
      let due = m.registered_timestamp("child_due_ms", nullable=true)
      (st, ord, due)
    },
  )
  let _ = (o_due, c_ord, c_due)
  let tr_can = auth_o.export_transition(
    "cancel_ord",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "cancelled")]),
  )
  let tr_cexp = auth_c.export_transition(
    "expire_child",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "expired")]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_sc_s32",
      entities=[auth_o.build_spec(), auth_c.build_spec()],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="ord_timeout",
          host=ent_o,
          due_at_col="due_ms",
          transition=tr_can,
          active_states=["paying"],
          causal_root_col=Some("id"),
        ),
        @ontology.TimerDecl::on_transition(
          name="child_timeout",
          host=ent_c,
          due_at_col="child_due_ms",
          transition=tr_cexp,
          active_states=["open"],
          causal_root_entity=Some("sc_s32_ord"),
          causal_root_col=Some("order_id"),
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="pay_charge",
          host_entity="sc_s32_ord",
          trigger_on_born=true,
          input_cols=[@ontology.project_field(o_amt)],
          idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
          late_success_host_states=["cancelled"],
          compensation_kind=Some("auto_refund"),
        ),
      ],
    ),
  ])
  let bundle = @sql_compiler.compile_plan(plan)

  // Verify permanent DDL tables, host _ep_fence_ column, and synthesized partial indexes
  let mut has_cr_tbl = false
  let mut has_rcpt_tbl = false
  let mut has_epa_tbl = false
  let mut has_host_fence = false
  let mut has_child_root_idx = false
  let mut has_ep_token_idx = false
  for ddl in bundle.ddl_statements {
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"_CausalRoot_\"") &&
      ddl.contains("\"causal_root_key\" TEXT COLLATE \"C\" PRIMARY KEY") {
      has_cr_tbl = true
    }
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"_ExternalReceipt_\"") &&
      ddl.contains("\"unattributed_personal_fields\"") &&
      ddl.contains("\"subject_entity\"") &&
      ddl.contains("\"subject_id\"") {
      has_rcpt_tbl = true
    }
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"_ExternalProcessAttempt_\"") &&
      ddl.contains("UNIQUE (\"op_idempotency_key\")") &&
      ddl.contains("\"dispatch_started_at_ms\"") &&
      ddl.contains("\"claim_lease_token\"") {
      has_epa_tbl = true
    }
    if ddl.contains("CREATE TABLE IF NOT EXISTS \"sc_s32_ord\"") &&
      ddl.contains("\"_ep_fence_pay_charge\" BIGINT NOT NULL DEFAULT 0") {
      has_host_fence = true
    }
    if ddl.contains("idx_sc_s32_child_timer_child_timeout_root_due") &&
      ddl.contains("\"order_id\" COLLATE \"C\"") {
      has_child_root_idx = true
    }
    if ddl.contains("idx__ExternalProcessAttempt__claim_token") &&
      ddl.contains("WHERE \"claim_lease_token\" IS NOT NULL") {
      has_ep_token_idx = true
    }
  }
  assert_true(has_cr_tbl)
  assert_true(has_rcpt_tbl)
  assert_true(has_epa_tbl)
  assert_true(has_host_fence)
  assert_true(has_child_root_idx)
  assert_true(has_ep_token_idx)

  // Verify standalone CausalRootAnchorUpsert (no WITH CTE)
  match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => {
      assert_true(sql.contains("INSERT INTO \"_CausalRoot_\""))
      assert_true(sql.contains("ON CONFLICT (\"causal_root_key\") DO UPDATE"))
      assert_false(sql.contains("WITH "))
    }
    _ => fail("expected CausalRootAnchorUpsert")
  }

  // Verify cross-entity 5-tuple UNION ALL earliest due timer SQL
  match
    @sql_compiler.compile_causal_root_earliest_due_timer_op(
      "sc_s32_ord",
      plan.timers(),
    ) {
    @sql_compiler.SqlPlanOp::CausalRootEarliestDueTimer(sql~, ..) => {
      assert_true(sql.contains("\"sc_s32_ord\""))
      assert_true(sql.contains("\"sc_s32_child\""))
      assert_true(sql.contains("UNION ALL"))
      assert_true(
        sql.contains(
          "ORDER BY \"due_at_ms\" ASC NULLS FIRST, \"host_entity\" COLLATE \"C\" ASC, \"host_id\" COLLATE \"C\" ASC, \"timer_name\" COLLATE \"C\" ASC LIMIT 1",
        ),
      )
    }
    _ => fail("expected CausalRootEarliestDueTimer")
  }

  // Verify Fault Domain B non-idempotent routing to awaiting_reconciliation in SQL
  match @sql_compiler.compile_external_process_reclaim_expired_leases_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessReclaimExpiredLeases(sql~) => {
      assert_true(sql.contains("'non_idempotent'"))
      assert_true(sql.contains("\"dispatch_started_at_ms\" IS NOT NULL"))
      assert_true(sql.contains("'awaiting_reconciliation'"))
    }
    _ => fail("expected ExternalProcessReclaimExpiredLeases")
  }

  // Verify bundle carries causal_receipt_ops and external_process_ops
  assert_eq(bundle.causal_receipt_ops.length(), 6)
  assert_eq(bundle.external_process_ops.length(), 8)
}

///|
enum ScS41User {
  Witness
}

///|
enum ScS41Note {
  Witness
}

///|
test "m04_s41 sql_compiler: policy-aware VisibleOr (non-COALESCE), real IsLive EXISTS _erased=FALSE, Secret excluded from _Change_, _erased/_Idempotency_ DDL, and 6-table erasure SQL" {
  let (auth_u, ent_u, (u_st, u_email, _u_sec)) = @ontology.define_entity(
    ScS41User::Witness,
    "sc_s41_user",
    fn(m) {
      let st = m.state_col("state", states=["active", "inactive"], initial_states=[
        "active",
      ])
      let em = m.registered_personal_string(
        "email",
        subject_entity="sc_s41_user",
        subject_path=["id"],
      )
      let sec = m.registered_secret_string("api_secret")
      (st, em, sec)
    },
  )
  let (auth_n, _, (n_owner, n_title, n_priv)) = @ontology.define_entity(
    ScS41Note::Witness,
    "sc_s41_note",
    fn(m) {
      let own = m.fact_ref(ent_u, "owner_id")
      let t = m.registered_string("title")
      let p = m.registered_personal_string(
        "body",
        subject_entity="sc_s41_user",
        subject_path=["owner_id"],
      )
      (own, t, p)
    },
  )
  let _ = (u_st, u_email, n_owner, n_priv)
  let spec_u = auth_u.build_spec()
  let spec_n = auth_n.build_spec(foreign_keys=[
    {
      name: "fk_n_u",
      child_fk_col: "owner_id",
      target_entity: "sc_s41_user",
      parent_ref_col: "id",
    },
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_sc_s41",
      entities=[spec_u, spec_n],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_n_owner",
          entity="sc_s41_note",
          shows_cols=["owner_id", "title", "body"],
          predicate=@ontology.PolicyExpr::And(
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="sc_s41_note", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
            @ontology.policy_is_live_entity(
              subject_entity="sc_s41_user",
              subject_expr=@ontology.Expr::TargetCol(
                entity="sc_s41_note",
                col="owner_id",
              ),
              live_col=Some("state"),
              live_states=["active"],
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_n_pub",
          entity="sc_s41_note",
          shows_cols=["owner_id", "title"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_vis_live",
          entity="sc_s41_note",
          projections=[@ontology.project_field(n_title)],
          computed_projections=[
            (
              "safe_body",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="sc_s41_note",
                  col="body",
                ),
                fallback=@ontology.Expr::LitString("[HIDDEN]"),
              ),
            ),
          ],
        ),
      ],
    ),
  ])

  // 1. Business DDL includes `_erased` and all DDL includes `_Idempotency_`
  let ddls = @sql_compiler.compile_all_ddl(plan)
  let mut has_erased_col = false
  let mut has_idemp_tbl = false
  for d in ddls {
    if d.contains("\"sc_s41_user\"") &&
      d.contains("\"_erased\" BOOLEAN NOT NULL DEFAULT FALSE") {
      has_erased_col = true
    }
    if d.contains("CREATE TABLE IF NOT EXISTS \"_Idempotency_\"") {
      has_idemp_tbl = true
    }
  }
  assert_true(has_erased_col)
  assert_true(has_idemp_tbl)

  // 2. Policy-aware `VisibleOr` uses CASE WHEN (...) IS TRUE (NOT COALESCE) + real IsLive EXISTS `_erased` = FALSE
  let cq = @sql_compiler.compile_read_query(
    plan,
    plan.query_spec("q_vis_live").unwrap(),
    plan.compiled_query("q_vis_live").unwrap(),
  )
  assert_true(cq.sql.contains("CASE WHEN"))
  assert_true(
    cq.sql.contains("IS TRUE THEN (t.\"body\") ELSE ('[HIDDEN]') END"),
  )
  assert_false(cq.sql.contains("COALESCE((t.\"body\")"))
  assert_true(
    cq.sql.contains(
      "EXISTS (SELECT 1 FROM \"sc_s41_user\" AS _lv WHERE _lv.\"id\" = (t.\"owner_id\") AND _lv.\"_erased\" = FALSE AND _lv.\"state\" IN ('active'))",
    ),
  )

  // 3. O5: Secret column `api_secret` NEVER written into `_Change_` in DML ops
  match @sql_compiler.compile_set_birth_with_change_op(spec_u) {
    @sql_compiler.SqlPlanOp::SetBirthWithChange(sql~, ..) => {
      assert_true(sql.contains("'email'"))
      assert_false(sql.contains("'api_secret'"))
    }
    _ => fail("expected SetBirthWithChange")
  }
  match @sql_compiler.compile_fold_writeback_op(spec_u) {
    @sql_compiler.SqlPlanOp::FoldWriteBackWithChange(sql~, ..) => {
      assert_true(sql.contains("'email'"))
      assert_false(sql.contains("'api_secret'"))
    }
    _ => fail("expected FoldWriteBackWithChange")
  }

  // 4. Subject erasure SQL for all 6 internal tables uses single `$1::text` param
  let ep = plan.erasure_plan("sc_s41_user").unwrap()
  let ops : Array[@sql_compiler.SqlPlanOp] = [
    @sql_compiler.compile_subject_erase_change_table_op(ep),
    @sql_compiler.compile_subject_erase_outbox_table_op(ep),
    @sql_compiler.compile_subject_erase_idempotency_table_op(ep),
    @sql_compiler.compile_subject_erase_receipt_table_op(ep),
    @sql_compiler.compile_subject_erase_causal_root_table_op(ep),
    @sql_compiler.compile_subject_erase_ep_attempt_table_op(ep),
  ]
  for op in ops {
    match op {
      @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => {
        assert_true(sql.contains("$1::text"))
        assert_false(sql.contains("$2"))
      }
      _ => fail("expected SubjectEraseTable")
    }
  }
}

///|
test "def_c43_01 sql_compiler: idx__Idempotency__subject_refs partial GIN index declares WITH (fastupdate = off)" {
  let (auth_u, _, _) = @ontology.define_entity(ScS41User::Witness, "sc_c43_u", fn(
    m,
  ) {
    m.registered_string("label")
  })
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_c43", entities=[auth_u.build_spec()]),
  ])
  let mut found = false
  for stmt in @sql_compiler.compile_all_ddl(plan) {
    if stmt.contains("idx__Idempotency__subject_refs") {
      assert_true(stmt.contains("USING GIN (\"subject_refs\")"))
      assert_true(stmt.contains("WITH (fastupdate = off)"))
      assert_true(stmt.contains("WHERE cardinality(\"subject_refs\") > 0"))
      found = true
    }
  }
  assert_true(found)
}

///|
priv enum ScC202A {
  Witness
}

///|
priv enum ScC202B {
  Witness
}

///|
test "hardening_def_c2_02 sql_compiler: compile_plan emits additive sum SQL for multi-pure_add in Mode A, Mode B, and Mode C" {
  // 1. Mode C: two pure_add actions targeting same (entity, col)
  {
    let (a_auth, _, a_bal) = @ontology.define_entity(
      ScC202A::Witness,
      "sc_c202_c",
      fn(m) { m.registered_int("bal", nullable=true) },
    )
    let t1 = a_auth.export_transition(
      "t1",
      body=@ontology.patch_stmt([
        @ontology.patch_add(a_auth, a_bal, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let t2 = a_auth.export_transition(
      "t2",
      body=@ontology.patch_stmt([
        @ontology.patch_add(a_auth, a_bal, @ontology.Expr::LitInt(25L)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c202_c", entities=[a_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go_c", actions=[
          @ontology.bind_action(
            "a1",
            t1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "a2",
            t2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            binding_ordinal=2,
          ),
        ]),
      ]),
    ])
    let bundle = @sql_compiler.compile_plan(plan)
    let mut found_c = false
    for pair in bundle.interaction_ops {
      if pair.0 == "go_c" {
        for op in pair.1 {
          match op {
            @sql_compiler.SqlPlanOp::SetUpdateWithChange(sql~, ..) => {
              found_c = true
              // Must emit additive sum with `+ (CASE WHEN ...)` rather than exclusive `WHEN ... THEN (COALESCE(...)) WHEN ...`
              assert_true(sql.contains("COALESCE(t.\"bal\", 0) + (CASE WHEN"))
              assert_eq(
                sql.split("COALESCE(t.\"bal\", 0)").collect().length(),
                2,
              )
            }
            _ => ()
          }
        }
      }
    }
    assert_true(found_c)
  }

  // 2. Mode B: MixedFoldSetSinglePublish with two pure_add set_decls on same column
  {
    let (a_auth, _, (a_fx, a_ay)) = @ontology.define_entity(
      ScC202A::Witness,
      "sc_c202_b",
      fn(m) { (m.registered_int("fx"), m.registered_int("ay")) },
    )
    let fx1 = a_auth.export_transition(
      "fx1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(a_auth, a_fx, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let fx2 = a_auth.export_transition(
      "fx2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(a_auth, a_fx, @ontology.Expr::LitInt(2L)),
      ]),
    )
    let ay1 = a_auth.export_transition(
      "ay1",
      body=@ontology.patch_stmt([
        @ontology.patch_add(a_auth, a_ay, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let ay2 = a_auth.export_transition(
      "ay2",
      body=@ontology.patch_stmt([
        @ontology.patch_add(a_auth, a_ay, @ontology.Expr::LitInt(25L)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c202_b", entities=[a_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go_b", actions=[
          @ontology.bind_action(
            "a_fx1",
            fx1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "a_fx2",
            fx2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
          ),
          @ontology.bind_action(
            "a_ay1",
            ay1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            binding_ordinal=3,
          ),
          @ontology.bind_action(
            "a_ay2",
            ay2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
            binding_ordinal=4,
          ),
        ]),
      ]),
    ])
    let bundle = @sql_compiler.compile_plan(plan)
    let mut found_b = false
    for pair in bundle.interaction_ops {
      if pair.0 == "go_b" {
        for op in pair.1 {
          match op {
            @sql_compiler.SqlPlanOp::MixedFoldSetSinglePublish(sql~, ..) => {
              found_b = true
              assert_true(sql.contains("COALESCE(t.\"ay\", 0) + (CASE WHEN"))
              assert_eq(
                sql.split("COALESCE(t.\"ay\", 0)").collect().length(),
                2,
              )
            }
            _ => ()
          }
        }
      }
    }
    assert_true(found_b)
  }

  // 3. Mode A: CrossTableWarSiblingCte with two pure_add actions on same (entity, col)
  let (wa_auth, _, (wa_v, wa_sum)) = @ontology.define_entity(
    ScC202A::Witness,
    "sc_c202_wa",
    fn(m) { (m.registered_int("v"), m.registered_int("add_sum")) },
  )
  let (wb_auth, _, wb_v) = @ontology.define_entity(
    ScC202B::Witness,
    "sc_c202_wb",
    fn(m) { m.registered_int("v") },
  )
  let tr_a_swap = wa_auth.export_transition(
    "tr_a_swap",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        wa_auth,
        wa_v,
        @ontology.Expr::EntityCol(
          entity="sc_c202_wb",
          row_id_expr=@ontology.Expr::LitString("b1"),
          col="v",
        ),
      ),
    ]),
  )
  let tr_b_swap = wb_auth.export_transition(
    "tr_b_swap",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        wb_auth,
        wb_v,
        @ontology.Expr::EntityCol(
          entity="sc_c202_wa",
          row_id_expr=@ontology.Expr::LitString("a1"),
          col="v",
        ),
      ),
    ]),
  )
  let tr_add1 = wa_auth.export_transition(
    "tr_add1",
    body=@ontology.patch_stmt([
      @ontology.patch_add(wa_auth, wa_sum, @ontology.Expr::LitInt(4L)),
    ]),
  )
  let tr_add2 = wa_auth.export_transition(
    "tr_add2",
    body=@ontology.patch_stmt([
      @ontology.patch_add(wa_auth, wa_sum, @ontology.Expr::LitInt(9L)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c202_a",
      entities=[wa_auth.build_spec(), wb_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("go_a", actions=[
          @ontology.bind_action(
            "a_swap",
            tr_a_swap,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "b_swap",
            tr_b_swap,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            binding_ordinal=2,
          ),
          @ontology.bind_action(
            "a_add1",
            tr_add1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            binding_ordinal=3,
          ),
          @ontology.bind_action(
            "a_add2",
            tr_add2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            binding_ordinal=4,
          ),
        ]),
      ],
    ),
  ])
  let bundle = @sql_compiler.compile_plan(plan)
  let mut found_a = false
  for pair in bundle.interaction_ops {
    if pair.0 == "go_a" {
      for op in pair.1 {
        match op {
          @sql_compiler.SqlPlanOp::CrossTableWarSiblingCte(sql~, ..) => {
            found_a = true
            assert_true(sql.contains("COALESCE(t.\"add_sum\", 0) + (CASE WHEN"))
            assert_eq(
              sql.split("COALESCE(t.\"add_sum\", 0)").collect().length(),
              2,
            )
          }
          _ => ()
        }
      }
    }
  }
  assert_true(found_a)
}

///|
test "phase3_r2_b07_expr_is_text_param_slots: Param/ArgField ::text uses || while ::text[] and ::bigint stay +" {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  // Scalar ::text param -> ||
  let slots_txt : Map[String, String] = Map([
    ("p1", "($1::text)"),
    ("p2", "$2::text"),
    ("arg:a1", "($3::text)"),
    ("arr", "$4::text[]"),
    ("num", "($5::bigint)"),
  ])
  let s_pp = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::Param("p1"),
      @ontology.Expr::Param("p2"),
    ),
    col_types~,
    param_slots=slots_txt,
  )
  assert_true(s_pp.contains("||"))
  let s_arg = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::ArgField("a1"),
      @ontology.Expr::LitInt(1L),
    ),
    col_types~,
    param_slots=slots_txt,
  )
  assert_true(s_arg.contains("||"))
  // ::text[] MUST NOT trigger text concatenation
  let s_arr = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::Param("arr"),
      @ontology.Expr::LitInt(1L),
    ),
    col_types~,
    param_slots=slots_txt,
  )
  assert_false(s_arr.contains("||"))
  // ::bigint stays numeric +
  let s_num = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::Param("num"),
      @ontology.Expr::LitInt(5L),
    ),
    col_types~,
    param_slots=slots_txt,
  )
  assert_false(s_num.contains("||"))
  assert_true(s_num.contains(" + "))
}

///|
priv enum GateDdlSubj {
  Witness
}

///|
priv enum GateDdlA {
  Witness
}

///|
priv enum GateDdlB {
  Witness
}

///|
test "m01_s1_table_gate_ddl_and_ops: zero-column erasure & SCC gate tables and SHARE/EXCLUSIVE TableGateLock" {
  let (auth_u, ent_u, _u_email) = @ontology.define_entity(
    GateDdlSubj::Witness,
    "gate_ddl_user",
    fn(m) {
      m.registered_personal_string("email", subject_entity="gate_ddl_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_a, ent_a, (a_uid, a_lbl, a_b, a_blbl)) = @ontology.define_entity(
    GateDdlA::Witness,
    "gate_ddl_a",
    fn(m) {
      (
        m.fact_ref(ent_u, "user_id"),
        m.registered_string("lbl"),
        m.registered_string("b_id", nullable=true),
        m.derived_string("b_lbl", nullable=true),
      )
    },
  )
  let (auth_b, _ent_b, (b_lbl, b_a, b_albl)) = @ontology.define_entity(
    GateDdlB::Witness,
    "gate_ddl_b",
    fn(m) {
      (
        m.registered_string("lbl"),
        m.registered_ref(ent_a, "a_id", nullable=true),
        m.derived_string("a_lbl", nullable=true),
      )
    },
  )
  let _ = a_uid
  let _ = a_b
  let _ = b_lbl
  let _ = b_a
  let tr_upd_a = auth_a.export_transition(
    "upd_gate_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_a, a_lbl, @ontology.Expr::Param("lbl")),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_gate_ddl",
      entities=[
        auth_u.build_spec(),
        auth_a.build_spec(
          foreign_keys=[
            {
              name: "fk_gate_a_u",
              child_fk_col: "user_id",
              target_entity: "gate_ddl_user",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_a.define_derived(
              a_blbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("b_id"),
                target_entity="gate_ddl_b",
                target_col="lbl",
              ),
            ),
          ],
        ),
        auth_b.build_spec(derived=[
          auth_b.define_derived(
            b_albl,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("a_id"),
              target_entity="gate_ddl_a",
              target_col="lbl",
            ),
          ),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "rename_gate_a",
          params=[
            {
              name: "id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "lbl",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_a",
              tr_upd_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  let bundle = @sql_compiler.compile_plan(plan)
  let mut has_erasure_tbl = false
  let mut has_scc_tbl = false
  for ddl in bundle.ddl_statements {
    if ddl == "CREATE TABLE IF NOT EXISTS \"_Gate_Erasure_1\" ()" {
      has_erasure_tbl = true
    }
    if ddl == "CREATE TABLE IF NOT EXISTS \"_Gate_Scc_10001\" ()" {
      has_scc_tbl = true
    }
  }
  assert_true(has_erasure_tbl)
  assert_true(has_scc_tbl)
  let mut saw_share = false
  let mut saw_excl = false
  for entry in bundle.interaction_ops {
    if entry.0 == "rename_gate_a" {
      for op in entry.1 {
        match op {
          @sql_compiler.SqlPlanOp::TableGateLock(
            gate_tables~,
            exclusive=false,
            sql~,
          ) => {
            assert_eq(
              gate_tables,
              ReadOnlyArray::from_array(["_Gate_Erasure_1"]),
            )
            assert_eq(sql, "LOCK TABLE \"_Gate_Erasure_1\" IN SHARE MODE")
            saw_share = true
          }
          @sql_compiler.SqlPlanOp::TableGateLock(
            gate_tables~,
            exclusive=true,
            sql~,
          ) => {
            assert_eq(
              gate_tables,
              ReadOnlyArray::from_array(["_Gate_Scc_10001"]),
            )
            assert_eq(sql, "LOCK TABLE \"_Gate_Scc_10001\" IN EXCLUSIVE MODE")
            saw_excl = true
          }
          _ => ()
        }
      }
    }
  }
  assert_true(saw_share)
  assert_true(saw_excl)
}

///|
test "m02_s3: compile_entity_policies_sql isolates CountOnly on row queries and effective_where_policies prevents unused slots" {
  let pol_owner = @ontology.PolicySpec::new(
    name="pol_owner",
    entity="doc",
    mode=@ontology.PolicyMode::Allow,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="doc", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_count_only = @ontology.PolicySpec::new(
    name="pol_count_only",
    entity="doc",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_excl = @ontology.PolicySpec::new(
    name="pol_excl",
    entity="doc",
    mode=@ontology.PolicyMode::OnlyToExclude,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="doc", col="title"),
        @ontology.Expr::LitString("hidden"),
      ),
    ),
  )
  let pols = ReadOnlyArray::from_array([pol_owner, pol_count_only, pol_excl])
  let slots = Map([("__caller_id", "$1::text")])

  // Row query (`is_count_query=false`): CountOnly MUST NOT bypass Allow; only Allow + OnlyToExclude emitted
  let row_eff = @sql_compiler.effective_where_policies(
    pols,
    is_count_query=false,
  )
  assert_eq(row_eff.length(), 2)
  assert_eq(row_eff[0].name, "pol_owner")
  assert_eq(row_eff[1].name, "pol_excl")
  let row_sql = @sql_compiler.compile_entity_policies_sql(
    pols,
    param_slots=slots,
    is_count_query=false,
  )
  match row_sql {
    Some(s) => {
      assert_true(s.contains("$1::text"))
      assert_true(s.contains("NOT COALESCE"))
    }
    None => fail("expected row policy SQL to enforce pol_owner + pol_excl")
  }

  // Scalar CountAll query (`is_count_query=true`): CountOnly(AllowAll) grants unconditional allow,
  // so effective_where_policies omits pol_owner (preventing PG `08P01` unused `$1`) and keeps OnlyToExclude!
  let cnt_eff = @sql_compiler.effective_where_policies(
    pols,
    is_count_query=true,
  )
  assert_eq(cnt_eff.length(), 1)
  assert_eq(cnt_eff[0].name, "pol_excl")
  let cnt_sql = @sql_compiler.compile_entity_policies_sql(
    pols,
    param_slots=slots,
    is_count_query=true,
  )
  match cnt_sql {
    Some(s) => {
      assert_false(s.contains("$1::text"))
      assert_true(s.contains("NOT COALESCE"))
    }
    None => fail("expected count query SQL to retain OnlyToExclude")
  }

  // Pure CountOnly entity on row query (`is_count_query=false`) MUST fail closed to `FALSE`
  let co_only = ReadOnlyArray::from_array([pol_count_only])
  assert_eq(
    @sql_compiler.compile_entity_policies_sql(co_only, is_count_query=false),
    Some("FALSE"),
  )
}
