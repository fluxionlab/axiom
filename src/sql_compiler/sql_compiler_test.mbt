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
