///|
/// Regression & adversarial tests for DEF-C20-01, DEF-C20-02, and DEF-C20-03.
enum C20Slot {
  Witness
}

///|
enum C20Book {
  Witness
}

///|
enum C20User {
  Witness
}

///|
enum C20Deal {
  Witness
}

///|
enum C20Summary {
  Witness
}

///|
enum C20Mix {
  Witness
}

///|
async test "def_c20_01: Mode C multi-GroupAggregate same host (same-FK Count+Sum and dual-FK buyer/seller) on SetBirthWithChange & SetUpdateWithChange, M in {1,20,1000} constant SQL & 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c20_01", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // Part A: Same-FK Count + Sum on `c20_slot` (birth & cascade update across M in {1, 20, 1000})
    let (as_, es, (sstate, staken, sfee)) = @ontology.define_entity(
      C20Slot::Witness,
      "c20_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("taken"),
          m.derived_int("total_fee"),
        )
      },
    )
    let (ab, _eb, (bsl, bst, bfee)) = @ontology.define_entity(
      C20Book::Witness,
      "c20_book",
      fn(m) {
        (
          m.fact_ref(es, "slot_id"),
          m.state_col("state", states=["held", "cancelled"], initial_states=[
            "held",
          ]),
          m.fact_int("fee"),
        )
      },
    )
    let d_taken = as_.define_derived(
      staken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c20_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bst),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )
    let d_fee = as_.define_derived(
      sfee,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c20_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(bfee)),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bst),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )

    let b_add_bk = ab.export_birth(
      "add_bk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(ab, bsl, @ontology.Expr::Param("sid")),
        @ontology.birth_state(ab, bst, "held"),
        @ontology.birth_set(ab, bfee, @ontology.Expr::Param("fee")),
      ]),
    )
    let t_close_slot = as_.export_transition(
      "close_s",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_, sstate, "closed")]),
    )
    let t_cancel_bk = ab.export_transition(
      "cancel_bk",
      from_states=Some(["held"]),
      body=@ontology.patch_stmt([@ontology.patch_state(ab, bst, "cancelled")]),
    )

    let mod_a = @ontology.SchemaModule::new(
      "m_c20_01_a",
      entities=[as_.build_spec(derived=[d_taken, d_fee]), ab.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_booking",
          params=[
            {
              name: "bid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "fee",
              value_type: @ontology.ColumnValueType::Int64,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_born",
              b_add_bk,
              id_expr=@ontology.Expr::Param("bid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_slot",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_close",
              t_close_slot,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cancel",
          es,
          cause_state="closed",
          t_cancel_bk,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )

    let plan_a = @plan.compile_modules([mod_a]) catch {
      _ => fail("m_c20_01_a compile failed")
    }
    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng_a = @engine.Engine::open(cd_drv, plan_a)

    // Seed 5,000 background slots + test slots so PG planner uses Index Scan on BOTH c20_slot & c20_book
    let _ = pg.execute(
      "INSERT INTO \"c20_slot\" (\"id\", \"state\", \"taken\", \"total_fee\") SELECT 's_pad_' || g, 'open', 0, 0 FROM generate_series(1, 5000) AS g UNION ALL VALUES ('s_bg', 'open', 5000, 500000), ('s_birth', 'open', 0, 0), ('s1', 'open', 1, 100), ('s2', 'open', 20, 2000), ('s3', 'open', 1000, 100000)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"c20_book\" (\"id\", \"slot_id\", \"state\", \"fee\") SELECT 'bg_' || g, 's_bg', 'held', 100 FROM generate_series(1, 5000) AS g UNION ALL SELECT 'b1_' || g, 's1', 'held', 100 FROM generate_series(1, 1) AS g UNION ALL SELECT 'b2_' || g, 's2', 'held', 100 FROM generate_series(1, 20) AS g UNION ALL SELECT 'b3_' || g, 's3', 'held', 100 FROM generate_series(1, 1000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"c20_slot\", \"c20_book\"", [])

    // 1. SetBirthWithChange MUST update BOTH `taken` (0->1) AND `total_fee` (0->500)!
    cd.reset()
    let _ = eng_a.dispatch(
      "add_booking",
      input=@engine.DispatchInput::new(
        params=Map([
          ("bid", @driver.SqlValue::Text("b_new_1")),
          ("sid", @driver.SqlValue::Text("s_birth")),
          ("fee", @driver.SqlValue::Int(500L)),
        ]),
      ),
    )
    let sb = pg.query(
      "SELECT \"taken\", \"total_fee\" FROM \"c20_slot\" WHERE \"id\" = 's_birth'",
      [],
    )
    assert_eq(sb[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(sb[0].get_at(1), Some(@driver.SqlValue::Int(500L)))

    // 2. SetUpdateWithChange cascade across M in {1, 20, 1000} MUST update BOTH `taken=0` AND `total_fee=0`
    //    with strictly constant `sql_count`, `total_bound_params`, and `normalized_sql_templates`!
    let mut base_sql = -1
    let mut base_params = -1
    let mut base_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for sid in ["s1", "s2", "s3"] {
      cd.reset()
      let _ = eng_a.dispatch(
        "close_slot",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text(sid))]),
        ),
      )
      let snap = cd.snapshot()
      if base_sql < 0 {
        base_sql = snap.sql_count
        base_params = snap.total_bound_params
        base_tmpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, base_sql)
        assert_eq(snap.total_bound_params, base_params)
        assert_eq(snap.normalized_sql_templates, base_tmpls)
      }
      let sr = pg.query(
        "SELECT \"taken\", \"total_fee\" FROM \"c20_slot\" WHERE \"id\" = $1",
        [@driver.SqlValue::Text(sid)],
      )
      assert_eq(sr[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
      assert_eq(sr[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
    }
    // EXPLAIN (COSTS OFF) on the merged multi-aggregate SetUpdateWithChange over 6,021 rows MUST have 0 Seq Scan!
    let ex_m = pg.query(
      "EXPLAIN (COSTS OFF) WITH upd AS (UPDATE \"c20_book\" AS t SET \"_version\" = t.\"_version\" + 1, \"state\" = 'cancelled' WHERE t.\"slot_id\" = ANY($1::text[]) AND t.\"state\" IN ('held') RETURNING OLD.\"id\" AS _row_id, OLD.\"slot_id\" AS _old_0, NEW.\"slot_id\" AS _new_0, OLD.\"state\" AS _old_1, NEW.\"state\" AS _new_1, OLD.\"fee\" AS _old_2, NEW.\"fee\" AS _new_2), ivm_d_0 AS (SELECT _raw.ref_k, COALESCE(SUM(_raw.d0), 0)::bigint AS td0, COALESCE(SUM(_raw.d1), 0)::bigint AS td1 FROM (SELECT u._old_0::text AS ref_k, (-1)::bigint AS d0, 0::bigint AS d1 FROM upd AS u WHERE u._old_0 IS NOT NULL AND u._old_1 = 'held' UNION ALL SELECT u._old_0::text AS ref_k, 0::bigint AS d0, (-(u._old_2))::bigint AS d1 FROM upd AS u WHERE u._old_0 IS NOT NULL AND u._old_1 = 'held') AS _raw GROUP BY _raw.ref_k HAVING COALESCE(SUM(_raw.d0), 0) <> 0 OR COALESCE(SUM(_raw.d1), 0) <> 0), ivm_u_0 AS (UPDATE \"c20_slot\" AS h SET \"taken\" = COALESCE(h.\"taken\", 0) + _d.td0, \"total_fee\" = COALESCE(h.\"total_fee\", 0) + _d.td1 FROM ivm_d_0 AS _d WHERE h.\"id\" = _d.ref_k) SELECT _row_id FROM upd",
      [@driver.SqlValue::Text("{\"s1\"}")],
    )
    let ex_m_buf = StringBuilder()
    for er in ex_m {
      match er.get_at(0) {
        Some(@driver.SqlValue::Text(line)) => ex_m_buf.write_string(line + "\n")
        _ => ()
      }
    }
    assert_true(!ex_m_buf.to_string().contains("Seq Scan"))

    // Part B: Dual-FK (`buyer_id` & `seller_id`) pointing to SAME host `c20_user` (Count + Sum + Count)
    let (au, eu, (ubuy_cnt, usell_cnt, ubuy_amt)) = @ontology.define_entity(
      C20User::Witness,
      "c20_user",
      fn(m) {
        (
          m.derived_int("buy_cnt"),
          m.derived_int("sell_cnt"),
          m.derived_int("buy_amt"),
        )
      },
    )
    let (ad, _ed, (dbuy, dsell, dst, damt)) = @ontology.define_entity(
      C20Deal::Witness,
      "c20_deal",
      fn(m) {
        (
          m.fact_ref(eu, "buyer_id"),
          m.fact_ref(eu, "seller_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_int("amt"),
        )
      },
    )
    let d_bc = au.define_derived(
      ubuy_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c20_deal",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("buyer_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(dst),
            @ontology.Expr::LitString("open"),
          ),
        ),
      ),
    )
    let d_sc = au.define_derived(
      usell_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c20_deal",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("seller_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(dst),
            @ontology.Expr::LitString("open"),
          ),
        ),
      ),
    )
    let d_ba = au.define_derived(
      ubuy_amt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c20_deal",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("buyer_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(damt)),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(dst),
            @ontology.Expr::LitString("open"),
          ),
        ),
      ),
    )
    let b_deal = ad.export_birth(
      "create_deal",
      body=@ontology.patch_stmt([
        @ontology.birth_set(ad, dbuy, @ontology.Expr::Param("buyer")),
        @ontology.birth_set(ad, dsell, @ontology.Expr::Param("seller")),
        @ontology.birth_state(ad, dst, "open"),
        @ontology.birth_set(ad, damt, @ontology.Expr::Param("amt")),
      ]),
    )
    let t_close_deal = ad.export_transition(
      "close_deal",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(ad, dst, "closed")]),
    )
    let mod_b = @ontology.SchemaModule::new(
      "m_c20_01_b",
      entities=[au.build_spec(derived=[d_bc, d_sc, d_ba]), ad.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "born_deal",
          params=[
            {
              name: "did",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "buyer",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "seller",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "amt",
              value_type: @ontology.ColumnValueType::Int64,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bd",
              b_deal,
              id_expr=@ontology.Expr::Param("did"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_deals_by_buyer",
          params=[
            {
              name: "buyer",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_cd",
              t_close_deal,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="buyer_id",
                scalar=@ontology.ScalarRef::ParamScalar("buyer"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    )
    let plan_b = @plan.compile_modules([mod_b]) catch {
      _ => fail("m_c20_01_b compile failed")
    }
    let eng_b = @engine.Engine::open(pg, plan_b)
    eng_b.seed_rows(@kernel.Cap::mint(), "c20_user", [
      [("id", @driver.SqlValue::Text("u1"))],
      [("id", @driver.SqlValue::Text("u2"))],
    ])
    // Birth deal 1 (u1 -> u2, 250) and self-deal 2 (u1 -> u1, 100)
    let _ = eng_b.dispatch(
      "born_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("did", @driver.SqlValue::Text("d1")),
          ("buyer", @driver.SqlValue::Text("u1")),
          ("seller", @driver.SqlValue::Text("u2")),
          ("amt", @driver.SqlValue::Int(250L)),
        ]),
      ),
    )
    let _ = eng_b.dispatch(
      "born_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("did", @driver.SqlValue::Text("d2")),
          ("buyer", @driver.SqlValue::Text("u1")),
          ("seller", @driver.SqlValue::Text("u1")),
          ("amt", @driver.SqlValue::Int(100L)),
        ]),
      ),
    )
    let u1_after_born = pg.query(
      "SELECT \"buy_cnt\", \"sell_cnt\", \"buy_amt\" FROM \"c20_user\" WHERE \"id\" = 'u1'",
      [],
    )
    let u2_after_born = pg.query(
      "SELECT \"buy_cnt\", \"sell_cnt\", \"buy_amt\" FROM \"c20_user\" WHERE \"id\" = 'u2'",
      [],
    )
    assert_eq(u1_after_born[0].get_at(0), Some(@driver.SqlValue::Int(2L)))
    assert_eq(u1_after_born[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(u1_after_born[0].get_at(2), Some(@driver.SqlValue::Int(350L)))
    assert_eq(u2_after_born[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u2_after_born[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(u2_after_born[0].get_at(2), Some(@driver.SqlValue::Int(0L)))

    // Close all u1 buyer deals -> u1 & u2 all return to 0!
    let _ = eng_b.dispatch(
      "close_deals_by_buyer",
      input=@engine.DispatchInput::new(
        params=Map([("buyer", @driver.SqlValue::Text("u1"))]),
      ),
    )
    let u1_after_close = pg.query(
      "SELECT \"buy_cnt\", \"sell_cnt\", \"buy_amt\" FROM \"c20_user\" WHERE \"id\" = 'u1'",
      [],
    )
    let u2_after_close = pg.query(
      "SELECT \"buy_cnt\", \"sell_cnt\", \"buy_amt\" FROM \"c20_user\" WHERE \"id\" = 'u2'",
      [],
    )
    assert_eq(u1_after_close[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u1_after_close[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u1_after_close[0].get_at(2), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u2_after_close[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u2_after_close[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
    assert_eq(u2_after_close[0].get_at(2), Some(@driver.SqlValue::Int(0L)))
  })
}

///|
async test "def_c20_02: Expr::CausePk in Mode C Patch, Branch, and extra_filter (single-cause and multi-cause, CausePkScalar and MatchConst) with zero 42P01" {
  @driver.with_isolated_pg_db("def_c20_02", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (as_, es, (sgroup, sstate)) = @ontology.define_entity(
      C20Slot::Witness,
      "c20_c_slot",
      fn(m) {
        (
          m.fact_string("grp"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (ab, _eb, (_bsl, bst, bby, btag)) = @ontology.define_entity(
      C20Book::Witness,
      "c20_c_book",
      fn(m) {
        (
          m.fact_ref(es, "slot_id"),
          m.state_col("state", states=["held", "cancelled"], initial_states=[
            "held",
          ]),
          m.registered_string("cancelled_by"),
          m.registered_string("branch_tag"),
        )
      },
    )
    let (asum, _esum, sum_last) = @ontology.define_entity(
      C20Summary::Witness,
      "c20_c_sum",
      fn(m) { m.registered_string("last_slot") },
    )

    let t_close_one = as_.export_transition(
      "close_one",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_, sstate, "closed")]),
    )
    // Uses Expr::CausePk in BOTH Patch AND Branch, AND extra_filter!
    let t_cancel_with_cause = ab.export_transition(
      "cancel_with_cause",
      from_states=Some(["held"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::CausePk,
          @ontology.Expr::LitString("s1"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(ab, bst, "cancelled"),
          @ontology.patch_set(ab, bby, @ontology.Expr::CausePk),
          @ontology.patch_set(ab, btag, @ontology.Expr::LitString("FROM_S1")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(ab, bst, "cancelled"),
          @ontology.patch_set(ab, bby, @ontology.Expr::CausePk),
          @ontology.patch_set(ab, btag, @ontology.Expr::LitString("FROM_OTHER")),
        ]),
      ),
    )
    let t_mark_sum = asum.export_transition(
      "mark_sum",
      body=@ontology.patch_stmt([
        @ontology.patch_set(asum, sum_last, @ontology.Expr::CausePk),
      ]),
    )

    let mod_c = @ontology.SchemaModule::new(
      "m_c20_02",
      entities=[as_.build_spec(), ab.build_spec(), asum.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "close_single_slot",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_cs1",
              t_close_one,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_group_slots",
          params=[
            {
              name: "grp",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_csg",
              t_close_one,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ParamScalar("grp"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cancel_cause",
          es,
          cause_state="closed",
          t_cancel_with_cause,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Neq,
                @ontology.Expr::CausePk,
                @ontology.Expr::LitString("s_skip"),
              ),
            ),
          ),
        ),
        // Non-CausePkScalar (MatchConst) rule using CausePk (ordered so multi-cause is valid!)
        @ontology.bind_transition_on_enter(
          "r_mark_sum",
          es,
          cause_state="closed",
          t_mark_sum,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="sum1"),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        ),
      ],
    )
    let _ = sgroup

    let plan_c = @plan.compile_modules([mod_c]) catch {
      _ => fail("m_c20_02 compile failed")
    }
    let eng = @engine.Engine::open(pg, plan_c)
    eng.seed_rows(@kernel.Cap::mint(), "c20_c_slot", [
      [
        ("id", @driver.SqlValue::Text("s0")),
        ("grp", @driver.SqlValue::Text("g_single")),
        ("state", @driver.SqlValue::Text("open")),
      ],
      [
        ("id", @driver.SqlValue::Text("s1")),
        ("grp", @driver.SqlValue::Text("g_multi")),
        ("state", @driver.SqlValue::Text("open")),
      ],
      [
        ("id", @driver.SqlValue::Text("s2")),
        ("grp", @driver.SqlValue::Text("g_multi")),
        ("state", @driver.SqlValue::Text("open")),
      ],
      [
        ("id", @driver.SqlValue::Text("s_skip")),
        ("grp", @driver.SqlValue::Text("g_multi")),
        ("state", @driver.SqlValue::Text("open")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "c20_c_book", [
      [
        ("id", @driver.SqlValue::Text("b0")),
        ("slot_id", @driver.SqlValue::Text("s0")),
        ("state", @driver.SqlValue::Text("held")),
        ("cancelled_by", @driver.SqlValue::Text("")),
        ("branch_tag", @driver.SqlValue::Text("")),
      ],
      [
        ("id", @driver.SqlValue::Text("b1")),
        ("slot_id", @driver.SqlValue::Text("s1")),
        ("state", @driver.SqlValue::Text("held")),
        ("cancelled_by", @driver.SqlValue::Text("")),
        ("branch_tag", @driver.SqlValue::Text("")),
      ],
      [
        ("id", @driver.SqlValue::Text("b2")),
        ("slot_id", @driver.SqlValue::Text("s2")),
        ("state", @driver.SqlValue::Text("held")),
        ("cancelled_by", @driver.SqlValue::Text("")),
        ("branch_tag", @driver.SqlValue::Text("")),
      ],
      [
        ("id", @driver.SqlValue::Text("b_skip")),
        ("slot_id", @driver.SqlValue::Text("s_skip")),
        ("state", @driver.SqlValue::Text("held")),
        ("cancelled_by", @driver.SqlValue::Text("")),
        ("branch_tag", @driver.SqlValue::Text("")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "c20_c_sum", [
      [
        ("id", @driver.SqlValue::Text("sum1")),
        ("last_slot", @driver.SqlValue::Text("")),
      ],
    ])

    // 1. Single-cause dispatch
    let _ = eng.dispatch(
      "close_single_slot",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s0"))]),
      ),
    )
    let r_b0 = pg.query(
      "SELECT \"state\", \"cancelled_by\", \"branch_tag\" FROM \"c20_c_book\" WHERE \"id\" = 'b0'",
      [],
    )
    assert_eq(r_b0[0].get_at(0), Some(@driver.SqlValue::Text("cancelled")))
    assert_eq(r_b0[0].get_at(1), Some(@driver.SqlValue::Text("s0")))
    assert_eq(r_b0[0].get_at(2), Some(@driver.SqlValue::Text("FROM_OTHER")))
    let r_sum0 = pg.query(
      "SELECT \"last_slot\" FROM \"c20_c_sum\" WHERE \"id\" = 'sum1'",
      [],
    )
    assert_eq(r_sum0[0].get_at(0), Some(@driver.SqlValue::Text("s0")))

    // 2. Multi-cause dispatch closing s1, s2, AND s_skip simultaneously!
    let _ = eng.dispatch(
      "close_group_slots",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("g_multi"))]),
      ),
    )
    let r_b1 = pg.query(
      "SELECT \"state\", \"cancelled_by\", \"branch_tag\" FROM \"c20_c_book\" WHERE \"id\" = 'b1'",
      [],
    )
    let r_b2 = pg.query(
      "SELECT \"state\", \"cancelled_by\", \"branch_tag\" FROM \"c20_c_book\" WHERE \"id\" = 'b2'",
      [],
    )
    let r_bskip = pg.query(
      "SELECT \"state\", \"cancelled_by\" FROM \"c20_c_book\" WHERE \"id\" = 'b_skip'",
      [],
    )
    assert_eq(r_b1[0].get_at(0), Some(@driver.SqlValue::Text("cancelled")))
    assert_eq(r_b1[0].get_at(1), Some(@driver.SqlValue::Text("s1")))
    assert_eq(r_b1[0].get_at(2), Some(@driver.SqlValue::Text("FROM_S1")))
    assert_eq(r_b2[0].get_at(0), Some(@driver.SqlValue::Text("cancelled")))
    assert_eq(r_b2[0].get_at(1), Some(@driver.SqlValue::Text("s2")))
    assert_eq(r_b2[0].get_at(2), Some(@driver.SqlValue::Text("FROM_OTHER")))
    // extra_filter (`CausePk <> 's_skip'`) kept `b_skip` untouched!
    assert_eq(r_bskip[0].get_at(0), Some(@driver.SqlValue::Text("held")))
    assert_eq(r_bskip[0].get_at(1), Some(@driver.SqlValue::Text("")))
    // Non-CausePkScalar `r_mark_sum` received deterministic last cause_pk `"s_skip"` (sorted ["s1", "s2", "s_skip"])
    let r_sum1 = pg.query(
      "SELECT \"last_slot\" FROM \"c20_c_sum\" WHERE \"id\" = 'sum1'",
      [],
    )
    assert_eq(r_sum1[0].get_at(0), Some(@driver.SqlValue::Text("s_skip")))

    // 3. `c22` engineering note regression: pure `MatchByColEq(..., CausePkScalar)` + `Expr::CausePk`
    //    must yield strictly identical `sql_count`, `total_bound_params`, and `normalized_sql_templates`
    //    across M=1 vs M=20 cause rows!
    let mod_c22_note = @ontology.SchemaModule::new(
      "m_c22_cause_pk_const",
      entities=[as_.build_spec(), ab.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "close_grp_only",
          params=[
            {
              name: "grp",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_close_grp_only",
              t_close_one,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ParamScalar("grp"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cancel_only",
          es,
          cause_state="closed",
          t_cancel_with_cause,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Neq,
                @ontology.Expr::CausePk,
                @ontology.Expr::LitString("s_never"),
              ),
            ),
          ),
        ),
      ],
    )
    let _ = pg.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg.execute("CREATE SCHEMA public", [])
    let plan_c22 = @plan.compile_modules([mod_c22_note]) catch {
      _ => fail("m_c22_cause_pk_const compile failed")
    }
    let cd_c22 = @driver.CountingDriver::new(pg)
    let cd_c22_drv : &@driver.DatabaseDriver = cd_c22
    let eng_c22 = @engine.Engine::open(cd_c22_drv, plan_c22)
    let _ = pg.execute(
      "INSERT INTO \"c20_c_slot\" (\"id\", \"grp\", \"state\") VALUES ('cs_1_1', 'g_1', 'open') UNION ALL SELECT 'cs_20_' || g, 'g_20', 'open' FROM generate_series(1, 20) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"c20_c_book\" (\"id\", \"slot_id\", \"state\", \"cancelled_by\", \"branch_tag\") VALUES ('cb_1_1', 'cs_1_1', 'held', '', '') UNION ALL SELECT 'cb_20_' || g, 'cs_20_' || g, 'held', '', '' FROM generate_series(1, 20) AS g",
      [],
    )
    cd_c22.reset()
    let _ = eng_c22.dispatch(
      "close_grp_only",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("g_1"))]),
      ),
    )
    let snap_1 = cd_c22.snapshot()
    cd_c22.reset()
    let _ = eng_c22.dispatch(
      "close_grp_only",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("g_20"))]),
      ),
    )
    let snap_20 = cd_c22.snapshot()
    assert_eq(snap_1.sql_count, snap_20.sql_count)
    assert_eq(snap_1.total_bound_params, snap_20.total_bound_params)
    assert_eq(snap_1.normalized_sql_templates, snap_20.normalized_sql_templates)
  })
}

///|
async test "def_c20_03: Mode B (_FoldStage_<Entity>) + OutcomeSpec::UpdatedVersion keeps sql_count & bound_param_count strictly constant across M in {0,1,20,1000} with zero extra SELECT" {
  @driver.with_isolated_pg_db("def_c20_03", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (am, _em, (mst, ma, mb, mtag)) = @ontology.define_entity(
      C20Mix::Witness,
      "c20_mix",
      fn(m) {
        (
          m.state_col("state", states=["s0", "s1", "s2"], initial_states=[
            "s0", "s1",
          ]),
          m.registered_int("a"),
          m.registered_int("b"),
          m.registered_string("tag"),
        )
      },
    )
    let t_f1 = am.export_transition(
      "f1",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          am,
          ma,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let t_f2 = am.export_transition(
      "f2",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(am, mst, "s1"),
        @ontology.patch_set(
          am,
          ma,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
        @ontology.patch_set(
          am,
          mb,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let t_set = am.export_transition(
      "set_s1",
      from_states=Some(["s1"]),
      body=@ontology.patch_stmt([@ontology.patch_state(am, mst, "s2")]),
    )
    let mod_m = @ontology.SchemaModule::new(
      "m_c20_03",
      entities=[
        am.build_spec(checks=[
          @ontology.CheckConstraint::Predicate(
            name="ck_c20_mix_ab",
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(ma),
              @ontology.field_expr(mb),
            ),
          ),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "run_mix_ver",
          params=[
            {
              name: "fold_tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "set_tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_f1",
              t_f1,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("fold_tag"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              t_f2,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("fold_tag"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_set",
              t_set,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("set_tag"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c20_mix"),
        ),
      ],
    )
    let _ = mtag
    let plan_m = @plan.compile_modules([mod_m]) catch {
      _ => fail("m_c20_03 compile failed")
    }
    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng = @engine.Engine::open(cd_drv, plan_m)

    // Seed background high-version row `_version = 99` plus M=1, M=20, M=1000 batches
    let _ = pg.execute(
      "INSERT INTO \"c20_mix\" (\"id\", \"_version\", \"state\", \"a\", \"b\", \"tag\") VALUES ('bg_hi', 99, 's0', 1, 1, 'BG_UNTOUCHED')",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"c20_mix\" (\"id\", \"_version\", \"state\", \"a\", \"b\", \"tag\") SELECT 'm1_' || g, 1, 's0', 5, 5, 'F_1' FROM generate_series(1, 1) AS g UNION ALL SELECT 'm20_' || g, 1, 's0', 5, 5, 'F_20' FROM generate_series(1, 20) AS g UNION ALL SELECT 'm1000_' || g, 1, 's0', 5, 5, 'F_1000' FROM generate_series(1, 1000) AS g",
      [],
    )

    let mut base_sql = -1
    let mut base_params = -1
    let mut base_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for pair in [("F_ZERO", 0L), ("F_1", 2L), ("F_20", 2L), ("F_1000", 2L)] {
      let ftag = pair.0
      let expected_ver = pair.1
      cd.reset()
      let res = eng.dispatch(
        "run_mix_ver",
        input=@engine.DispatchInput::new(
          params=Map([
            ("fold_tag", @driver.SqlValue::Text(ftag)),
            ("set_tag", @driver.SqlValue::Text("S_NONE")),
          ]),
        ),
      )
      let snap = cd.snapshot()
      match res.outcome {
        @engine.DispatchOutcome::UpdatedVersion(entity~, version~) => {
          assert_eq(entity, "c20_mix")
          assert_eq(version, expected_ver)
        }
        _ => fail("expected UpdatedVersion outcome")
      }
      for tmpl in snap.normalized_sql_templates {
        assert_true(!tmpl.contains("COALESCE(MAX"))
      }
      if base_sql < 0 {
        base_sql = snap.sql_count
        base_params = snap.total_bound_params
        base_tmpls = snap.normalized_sql_templates
        assert_eq(base_sql, 3)
      } else {
        assert_eq(snap.sql_count, base_sql)
        assert_eq(snap.total_bound_params, base_params)
        assert_eq(snap.normalized_sql_templates, base_tmpls)
      }
    }
  })
}
