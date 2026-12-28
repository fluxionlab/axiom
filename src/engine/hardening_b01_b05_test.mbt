///|
/// PG 18.7 Red-First & Regression Suite for `M-01 / S1.2` (`B-01..B-05`):
/// - `B-01`: `pure_add` zero dropped writes across Mode C (`MatchUpFk` / `MatchConst` /
///   `MatchByColEq`, with `O(1)` SQL and 5k `EXPLAIN 0 Seq Scan`), Mode B (`MixedFoldSet`),
///   and Mode A (`CrossTableWarSiblingCte`), plus nullable column preservation.
/// - `B-02`: Mode B `s0` snapshot loads cross-entity and cross-row `EntityCol` referenced
///   by `fold_decls` (body + `ArgOrder`), plus safe fallback on lock-order inversion.
/// - `B-03`: Mode D eliminates empty-string `TargetPk` / `CausePk` static evaluation in
///   `EntityCol`, low-rank IVM host pre-lock, and `_GroupAnchor_` pre-locking.
/// - `B-04`: Mode D evaluator matches PG 18 SQL for `Decimal` vs `Int64` numeric promotion
///   (`Eq`/`Neq`/`Lt`/`Lte`/`Gt`/`Gte`/`Min`/`Max`/`Mod`/`AddVal`), SQL 3VL `And`/`Or`,
///   and scoped `GroupAggregate(Sum(Int64) -> Decimal)` scale normalization.
/// - `B-05`: Mode C Rule-6 `cause_pk` provenance across `MatchUpFk`, `MatchConst`,
///   `MatchByColEq(Const|Param)`, and multi-cause non-injective `reached_state`.

///|
priv struct B01SqlCaptureDriver {
  inner : &@driver.DatabaseDriver
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
priv struct B01SqlCaptureTx {
  inner : &@driver.TransactionConn
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
fn B01SqlCaptureDriver::new(
  inner : &@driver.DatabaseDriver,
) -> B01SqlCaptureDriver {
  { inner, captured: [], }
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn query(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn execute(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for B01SqlCaptureTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let wrapped : B01SqlCaptureTx = { inner: tx, captured: self.captured, }
  let dyn_tx : &@driver.TransactionConn = wrapped
  dyn_tx
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for B01SqlCaptureDriver with fn close(self) {
  self.inner.close()
}

///|
fn b01_dec_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(sv) =>
      match sv.as_decimal_unscaled() {
        Some((u, sc)) => {
          let neg = u < @bigint.BigInt::from_int(0)
          let abs_u = if neg { -u } else { u }
          let s = abs_u.to_string()
          if sc <= 0 {
            if neg {
              "-\{s}"
            } else {
              s
            }
          } else {
            let mut padded = s
            while padded.length() <= sc {
              padded = "0" + padded
            }
            let split = padded.length() - sc
            let int_part = padded.clamped_view(start=0, end=split).to_owned()
            let frac_part = padded
              .clamped_view(start=split, end=padded.length())
              .to_owned()
            if neg {
              "-\{int_part}.\{frac_part}"
            } else {
              "\{int_part}.\{frac_part}"
            }
          }
        }
        None => "non-dec"
      }
    None => "missing"
  }
}

///|
priv enum B01Parent {
  W
}

///|
priv enum B01Child {
  W
}

///|
priv enum B01Acc {
  W
}

///|
priv enum B01WarA {
  W
}

///|
priv enum B01WarB {
  W
}

///|
async test "hardening_b01_pg: pure_add zero dropped writes in Mode C (MatchUpFk/MatchConst/MatchByColEq + O(1) SQL + 5k EXPLAIN 0 Seq Scan), Mode B, and Mode A" {
  @driver.with_isolated_pg_db("hardening_b01", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg

    // --- Part 1: Mode C MatchUpFk multi-cause pure_add (nullable col + Decimal + O(1) SQL + 5k EXPLAIN 0 Seq Scan) ---
    {
      let (p_auth, p_ent, (p_bal, p_amt, p_untouched)) = @ontology.define_entity(
        B01Parent::W,
        "b01_parent",
        fn(m) {
          (
            m.registered_int("bal", nullable=true),
            m.registered_decimal("amt", precision=12, scale=2, nullable=true),
            m.registered_int("untouched", nullable=true),
          )
        },
      )
      let (c_auth, c_ent, (c_pid, c_grp, c_st)) = @ontology.define_entity(
        B01Child::W,
        "b01_child",
        fn(m) {
          (
            m.fact_ref(p_ent, "parent_id"),
            m.fact_string("grp"),
            m.state_col("state", states=["open", "done"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let tr_close_child = c_auth.export_transition(
        "tr_close_child",
        from_states=Some(["open"]),
        body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "done")]),
      )
      let tr_add_parent = p_auth.export_transition(
        "tr_add_parent",
        body=@ontology.patch_stmt([
          @ontology.patch_add(p_auth, p_bal, @ontology.Expr::LitInt(5L)),
          @ontology.patch_add(
            p_auth,
            p_amt,
            @ontology.Expr::LitDecimal(unscaled="150", scale=2),
          ),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b01_mode_c_upfk",
          entities=[p_auth.build_spec(), c_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new(
              "close_grp",
              params=[
                (
                  {
                    name: "grp",
                    value_type: @ontology.ColumnValueType::Text,
                    required: true,
                  } : @ontology.ParamDecl),
              ],
              actions=[
                @ontology.bind_action(
                  "a_close",
                  tr_close_child,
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
              "r_add_parent_upfk",
              c_ent,
              cause_state="done",
              tr_add_parent,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="parent_id",
                parent_ref_col="id",
              ),
            ),
          ],
        ),
      ])

      let cd = @driver.CountingDriver::new(db)
      let cd_ref : &@driver.DatabaseDriver = cd
      let eng = @engine.Engine::open(cd_ref, plan)

      // Seed 5,000 filler parent rows + target parents p1 (starting NULL!) and p2 (starting 10 / 2.00)
      let _ = db.execute(
        "INSERT INTO \"b01_parent\" (\"id\", \"bal\", \"amt\", \"untouched\") VALUES ('p1', NULL, NULL, NULL), ('p2', 10, 2.00, NULL)",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_parent\" (\"id\", \"bal\", \"amt\", \"untouched\") SELECT 'pf_' || g, 0, 0.00, NULL FROM generate_series(1, 5000) AS g",
        [],
      )
      // M=1 on p1 ('g1'), M=20 split 15 on p1 + 5 on p2 ('g20'), M=1000 on p1 ('g1000')
      let _ = db.execute(
        "INSERT INTO \"b01_child\" (\"id\", \"parent_id\", \"grp\", \"state\") VALUES ('c1_1', 'p1', 'g1', 'open')",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_child\" (\"id\", \"parent_id\", \"grp\", \"state\") SELECT 'c20_a_' || g, 'p1', 'g20', 'open' FROM generate_series(1, 15) AS g",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_child\" (\"id\", \"parent_id\", \"grp\", \"state\") SELECT 'c20_b_' || g, 'p2', 'g20', 'open' FROM generate_series(1, 5) AS g",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_child\" (\"id\", \"parent_id\", \"grp\", \"state\") SELECT 'c1000_' || g, 'p1', 'g1000', 'open' FROM generate_series(1, 1000) AS g",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_child\" (\"id\", \"parent_id\", \"grp\", \"state\") SELECT 'cf_' || g, 'pf_' || g, 'gfiller', 'open' FROM generate_series(1, 5000) AS g",
        [],
      )
      let _ = db.execute("ANALYZE \"b01_parent\"", [])
      let _ = db.execute("ANALYZE \"b01_child\"", [])

      // M = 1
      cd.reset()
      eng.reset_executed_op_tags()
      let _ = eng.dispatch(
        "close_grp",
        input=@engine.DispatchInput::new(
          params=Map([("grp", @driver.SqlValue::Text("g1"))]),
        ),
      )
      let sql_m1 = cd.sql_count()
      let r1 = db.query(
        "SELECT \"bal\", \"amt\", \"untouched\" FROM \"b01_parent\" WHERE \"id\" = 'p1'",
        [],
      )
      assert_eq(r1[0].get_at(0), Some(@driver.SqlValue::Int(5L)))
      assert_eq(b01_dec_str(r1[0].get_at(1)), "1.50")
      assert_eq(r1[0].get_at(2), Some(@driver.SqlValue::Null))

      // M = 20 (15 -> p1, 5 -> p2) via SqlCaptureDriver to check EXPLAIN 0 Seq Scan
      let cap = B01SqlCaptureDriver::new(db)
      let cap_cd = @driver.CountingDriver::new(cap)
      let cap_eng = @engine.Engine::open(cap_cd, plan)
      cap_cd.reset()
      cap.captured.clear()
      let _ = cap_eng.dispatch(
        "close_grp",
        input=@engine.DispatchInput::new(
          params=Map([("grp", @driver.SqlValue::Text("g20"))]),
        ),
      )
      let sql_m20 = cap_cd.sql_count()
      assert_eq(sql_m20, sql_m1)
      let r20 = db.query(
        "SELECT \"id\", \"bal\", \"amt\" FROM \"b01_parent\" WHERE \"id\" IN ('p1', 'p2') ORDER BY \"id\" ASC",
        [],
      )
      assert_eq(r20[0].get_at(1), Some(@driver.SqlValue::Int(80L))) // 5 + 15*5
      assert_eq(b01_dec_str(r20[0].get_at(2)), "24.00") // 1.50 + 15*1.50
      assert_eq(r20[1].get_at(1), Some(@driver.SqlValue::Int(35L))) // 10 + 5*5
      assert_eq(b01_dec_str(r20[1].get_at(2)), "9.50") // 2.00 + 5*1.50

      // Verify 5k EXPLAIN on captured `UPDATE "b01_parent"` statement has 0 Seq Scan
      let mut found_parent_upd = false
      for pair in cap.captured {
        if pair.0.contains("UPDATE \"b01_parent\"") {
          found_parent_upd = true
          let tx = db.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          let erows = tx.query("EXPLAIN (COSTS OFF) " + pair.0, pair.1)
          let plan_buf = StringBuilder()
          for er in erows {
            match er.get_at(0) {
              Some(@driver.SqlValue::Text(line)) => {
                plan_buf.write_string(line)
                plan_buf.write_char('\n')
              }
              _ => ()
            }
          }
          db.rollback(tx)
          let plan_txt = plan_buf.to_string()
          assert_false(plan_txt.contains("Seq Scan"))
        }
      }
      assert_true(found_parent_upd)

      // M = 1000 on p1 -> constant O(1) sql_count & exact 5000 added!
      cd.reset()
      let _ = eng.dispatch(
        "close_grp",
        input=@engine.DispatchInput::new(
          params=Map([("grp", @driver.SqlValue::Text("g1000"))]),
        ),
      )
      let sql_m1000 = cd.sql_count()
      assert_eq(sql_m1000, sql_m1)
      let r1000 = db.query(
        "SELECT \"bal\", \"amt\" FROM \"b01_parent\" WHERE \"id\" = 'p1'",
        [],
      )
      assert_eq(r1000[0].get_at(0), Some(@driver.SqlValue::Int(5080L))) // 80 + 1000*5
      assert_eq(b01_dec_str(r1000[0].get_at(1)), "1524.00") // 24.00 + 1000*1.50
      ignore(c_pid)
      ignore(c_grp)
      ignore(p_untouched)
    }

    // --- Part 2: Mode C MatchConst + MatchByColEq(Param) multi-cause & multi-rule pure_add ---
    {
      let _ = db.execute("DROP SCHEMA public CASCADE", [])
      let _ = db.execute("CREATE SCHEMA public", [])
      let (p_auth, _p_ent, (p_bal, p_tag)) = @ontology.define_entity(
        B01Parent::W,
        "b01_mc_parent",
        fn(m) { (m.registered_int("bal"), m.fact_string("tag")) },
      )
      let (c_auth, c_ent, (c_grp, c_st)) = @ontology.define_entity(
        B01Child::W,
        "b01_mc_child",
        fn(m) {
          (
            m.fact_string("grp"),
            m.state_col("state", states=["open", "done"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let tr_c = c_auth.export_transition(
        "tr_c",
        from_states=Some(["open"]),
        body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "done")]),
      )
      let tr_add3 = p_auth.export_transition(
        "tr_add3",
        body=@ontology.patch_stmt([
          @ontology.patch_add(p_auth, p_bal, @ontology.Expr::LitInt(3L)),
        ]),
      )
      let tr_add7 = p_auth.export_transition(
        "tr_add7",
        body=@ontology.patch_stmt([
          @ontology.patch_add(p_auth, p_bal, @ontology.Expr::LitInt(7L)),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b01_mc_mod",
          entities=[p_auth.build_spec(), c_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new(
              "fire_mc",
              params=[
                (
                  {
                    name: "ptag",
                    value_type: @ontology.ColumnValueType::Text,
                    required: true,
                  } : @ontology.ParamDecl),
              ],
              actions=[
                @ontology.bind_action(
                  "a_c",
                  tr_c,
                  match_spec=@ontology.MatchSpec::MatchByColEq(
                    target_col="grp",
                    scalar=@ontology.ScalarRef::ConstScalar("g5"),
                    extra_filter=None,
                  ),
                ),
              ],
            ),
          ],
          cascade_rules=[
            @ontology.bind_transition_on_enter(
              "r_const",
              c_ent,
              cause_state="done",
              tr_add3,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
              binding_ordinal=1,
            ),
            @ontology.bind_transition_on_enter(
              "r_by_tag",
              c_ent,
              cause_state="done",
              tr_add7,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("ptag"),
                extra_filter=None,
              ),
              binding_ordinal=2,
            ),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"b01_mc_parent\" (\"id\", \"bal\", \"tag\") VALUES ('p1', 100, 'vip')",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b01_mc_child\" (\"id\", \"grp\", \"state\") SELECT 'mc_' || g, 'g5', 'open' FROM generate_series(1, 5) AS g",
        [],
      )
      let _ = eng.dispatch(
        "fire_mc",
        input=@engine.DispatchInput::new(
          params=Map([("ptag", @driver.SqlValue::Text("vip"))]),
        ),
      )
      let r = db.query(
        "SELECT \"bal\" FROM \"b01_mc_parent\" WHERE \"id\" = 'p1'",
        [],
      )
      assert_eq(r[0].get_at(0), Some(@driver.SqlValue::Int(150L))) // 100 + 5*3 + 5*7
      ignore(p_tag)
      ignore(c_grp)
    }

    // --- Part 3: Mode B (MixedFoldSetSinglePublish) multi-pure_add set_decls ---
    {
      let _ = db.execute("DROP SCHEMA public CASCADE", [])
      let _ = db.execute("CREATE SCHEMA public", [])
      let (a_auth, _a_ent, (a_fx, a_ay)) = @ontology.define_entity(
        B01Acc::W,
        "b01_acc",
        fn(m) { (m.registered_int("fx"), m.registered_int("ay")) },
      )
      let tr_fx1 = a_auth.export_transition(
        "tr_fx1",
        body=@ontology.patch_stmt([
          @ontology.patch_set(a_auth, a_fx, @ontology.Expr::LitInt(11L)),
        ]),
      )
      let tr_fx2 = a_auth.export_transition(
        "tr_fx2",
        body=@ontology.patch_stmt([
          @ontology.patch_set(a_auth, a_fx, @ontology.Expr::LitInt(22L)),
        ]),
      )
      let tr_ay1 = a_auth.export_transition(
        "tr_ay1",
        body=@ontology.patch_stmt([
          @ontology.patch_add(a_auth, a_ay, @ontology.Expr::LitInt(10L)),
        ]),
      )
      let tr_ay2 = a_auth.export_transition(
        "tr_ay2",
        body=@ontology.patch_stmt([
          @ontology.patch_add(a_auth, a_ay, @ontology.Expr::LitInt(25L)),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b01_mode_b_mod",
          entities=[a_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("go_mode_b", actions=[
              @ontology.bind_action(
                "a_fx1",
                tr_fx1,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_fx2",
                tr_fx2,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
              @ontology.bind_action(
                "a_ay1",
                tr_ay1,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
                binding_ordinal=3,
              ),
              @ontology.bind_action(
                "a_ay2",
                tr_ay2,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
                binding_ordinal=4,
              ),
            ]),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"b01_acc\" (\"id\", \"fx\", \"ay\") VALUES ('r1', 0, 5)",
        [],
      )
      eng.reset_executed_op_tags()
      let _ = eng.dispatch("go_mode_b")
      let tags = eng.executed_op_tags()
      let mut used_mode_b = false
      for t in tags {
        if t == @sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag {
          used_mode_b = true
        }
      }
      assert_true(used_mode_b)
      let r = db.query(
        "SELECT \"fx\", \"ay\" FROM \"b01_acc\" WHERE \"id\" = 'r1'",
        [],
      )
      assert_eq(r[0].get_at(0), Some(@driver.SqlValue::Int(22L)))
      assert_eq(r[0].get_at(1), Some(@driver.SqlValue::Int(40L))) // 5 + 10 + 25
    }

    // --- Part 4: Mode A (CrossTableWarSiblingCte) multi-pure_add ---
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (wa_auth, _wa_ent, (wa_v, wa_sum)) = @ontology.define_entity(
      B01WarA::W,
      "b01_wara",
      fn(m) { (m.registered_int("v"), m.registered_int("add_sum")) },
    )
    let (wb_auth, _wb_ent, wb_v) = @ontology.define_entity(
      B01WarB::W,
      "b01_warb",
      fn(m) { m.registered_int("v") },
    )
    let tr_a_swap = wa_auth.export_transition(
      "tr_a_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          wa_auth,
          wa_v,
          @ontology.Expr::EntityCol(
            entity="b01_warb",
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
            entity="b01_wara",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="v",
          ),
        ),
      ]),
    )
    let tr_a_add1 = wa_auth.export_transition(
      "tr_a_add1",
      body=@ontology.patch_stmt([
        @ontology.patch_add(wa_auth, wa_sum, @ontology.Expr::LitInt(4L)),
      ]),
    )
    let tr_a_add2 = wa_auth.export_transition(
      "tr_a_add2",
      body=@ontology.patch_stmt([
        @ontology.patch_add(wa_auth, wa_sum, @ontology.Expr::LitInt(9L)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b01_mode_a_mod",
        entities=[wa_auth.build_spec(), wb_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go_mode_a", actions=[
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
              tr_a_add1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
              binding_ordinal=3,
            ),
            @ontology.bind_action(
              "a_add2",
              tr_a_add2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
              binding_ordinal=4,
            ),
          ]),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"b01_wara\" (\"id\", \"v\", \"add_sum\") VALUES ('a1', 10, 1)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"b01_warb\" (\"id\", \"v\") VALUES ('b1', 20)",
      [],
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("go_mode_a")
    let tags = eng.executed_op_tags()
    let mut used_mode_a = false
    for t in tags {
      if t == @sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag {
        used_mode_a = true
      }
    }
    assert_true(used_mode_a)
    let ra = db.query(
      "SELECT \"v\", \"add_sum\" FROM \"b01_wara\" WHERE \"id\" = 'a1'",
      [],
    )
    let rb = db.query("SELECT \"v\" FROM \"b01_warb\" WHERE \"id\" = 'b1'", [])
    assert_eq(ra[0].get_at(0), Some(@driver.SqlValue::Int(20L)))
    assert_eq(rb[0].get_at(0), Some(@driver.SqlValue::Int(10L)))
    assert_eq(ra[0].get_at(1), Some(@driver.SqlValue::Int(14L))) // 1 + 4 + 9
  })
}

///|
priv enum B02Cfg {
  W
}

///|
priv enum B02Item {
  W
}

///|
async test "hardening_b02_pg: Mode B s0 snapshot loads cross-entity and cross-row EntityCol for fold_decls" {
  @driver.with_isolated_pg_db("hardening_b02", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    // Entity names chosen so `b02_a_cfg` < `b02_z_item` in lexical G_tbl rank (exercises Mode B directly)
    let (cfg_auth, _cfg_ent, cfg_bonus) = @ontology.define_entity(
      B02Cfg::W,
      "b02_a_cfg",
      fn(m) { m.registered_int("bonus") },
    )
    let (it_auth, _it_ent, (it_fx, it_flag)) = @ontology.define_entity(
      B02Item::W,
      "b02_z_item",
      fn(m) {
        (m.registered_int("fx", nullable=true), m.registered_int("flag"))
      },
    )
    // Fold action 1 reads cross-entity `b02_a_cfg('cfg1').bonus`
    let tr_f1 = it_auth.export_transition(
      "tr_f1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          it_auth,
          it_fx,
          @ontology.Expr::EntityCol(
            entity="b02_a_cfg",
            row_id_expr=@ontology.Expr::LitString("cfg1"),
            col="bonus",
          ),
        ),
      ]),
    )
    // Fold action 2 adds same-entity peer row `b02_z_item('peer').fx` onto `t.fx`
    let tr_f2 = it_auth.export_transition(
      "tr_f2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          it_auth,
          it_fx,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(it_fx),
            @ontology.Expr::EntityCol(
              entity="b02_z_item",
              row_id_expr=@ontology.Expr::LitString("peer"),
              col="fx",
            ),
          ),
        ),
      ]),
    )
    let tr_set = it_auth.export_transition(
      "tr_set",
      body=@ontology.patch_stmt([
        @ontology.patch_set(it_auth, it_flag, @ontology.Expr::LitInt(9L)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b02_mod",
        entities=[cfg_auth.build_spec(), it_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go_b02", actions=[
            @ontology.bind_action(
              "a_f1",
              tr_f1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              tr_f2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_set",
              tr_set,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i2"),
              binding_ordinal=3,
            ),
          ]),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"b02_a_cfg\" (\"id\", \"bonus\") VALUES ('cfg1', 100)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"b02_z_item\" (\"id\", \"fx\", \"flag\") VALUES ('i1', 0, 0), ('peer', 50, 0), ('i2', 0, 0)",
      [],
    )
    let _ = eng.dispatch("go_b02")
    let r = db.query(
      "SELECT \"id\", \"fx\", \"flag\" FROM \"b02_z_item\" WHERE \"id\" IN ('i1', 'i2') ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(r[0].get_at(1), Some(@driver.SqlValue::Int(150L))) // 100 + 50, NOT NULL!
    assert_eq(r[1].get_at(2), Some(@driver.SqlValue::Int(9L)))
    ignore(cfg_bonus)

    // --- Part 2: Mode B cross-entity higher-rank fallback (`b02_z_cfg` > `b02_a_item`) & ArgOrder EntityCol ---
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (zcfg_auth, _zcfg_ent, zcfg_bonus) = @ontology.define_entity(
      B02Cfg::W,
      "b02_z_cfg",
      fn(m) { m.registered_int("bonus") },
    )
    let (ait_auth, _ait_ent, (ait_fx, ait_flag)) = @ontology.define_entity(
      B02Item::W,
      "b02_a_item",
      fn(m) {
        (m.registered_int("fx", nullable=true), m.registered_int("flag"))
      },
    )
    let tr_af1 = ait_auth.export_transition(
      "tr_af1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          ait_auth,
          ait_fx,
          @ontology.Expr::EntityCol(
            entity="b02_z_cfg",
            row_id_expr=@ontology.Expr::LitString("c1"),
            col="bonus",
          ),
        ),
      ]),
    )
    let tr_af2 = ait_auth.export_transition(
      "tr_af2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          ait_auth,
          ait_fx,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ait_fx),
            @ontology.Expr::LitInt(7L),
          ),
        ),
      ]),
    )
    let tr_aset = ait_auth.export_transition(
      "tr_aset",
      body=@ontology.patch_stmt([
        @ontology.patch_set(ait_auth, ait_flag, @ontology.Expr::LitInt(3L)),
      ]),
    )
    let plan2 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b02_mod2",
        entities=[zcfg_auth.build_spec(), ait_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go_b02_fallback", actions=[
            @ontology.bind_action(
              "a_af1",
              tr_af1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::EntityCol(
                    entity="b02_z_cfg",
                    row_id_expr=@ontology.Expr::LitString("c_ord1"),
                    col="bonus",
                  ),
                ),
              ),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_af2",
              tr_af2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::EntityCol(
                    entity="b02_z_cfg",
                    row_id_expr=@ontology.Expr::LitString("c_ord2"),
                    col="bonus",
                  ),
                ),
              ),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_aset",
              tr_aset,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="i2"),
              binding_ordinal=3,
            ),
          ]),
        ],
      ),
    ])
    let eng2 = @engine.Engine::open(db, plan2)
    let _ = db.execute(
      "INSERT INTO \"b02_z_cfg\" (\"id\", \"bonus\") VALUES ('c1', 200), ('c_ord1', 1), ('c_ord2', 2)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"b02_a_item\" (\"id\", \"fx\", \"flag\") VALUES ('i1', 0, 0), ('i2', 0, 0)",
      [],
    )
    let _ = eng2.dispatch("go_b02_fallback")
    let r2 = db.query(
      "SELECT \"id\", \"fx\", \"flag\" FROM \"b02_a_item\" WHERE \"id\" IN ('i1', 'i2') ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(r2[0].get_at(1), Some(@driver.SqlValue::Int(207L)))
    assert_eq(r2[1].get_at(2), Some(@driver.SqlValue::Int(3L)))
    ignore(zcfg_bonus)
  })
}

///|
priv enum B03Prof {
  W
}

///|
priv enum B03Work {
  W
}

///|
priv enum B03Host {
  W
}

///|
priv enum B03Src {
  W
}

///|
async test "hardening_b03_pg: Mode D eliminates empty-string TargetPk/CausePk static evaluation" {
  @driver.with_isolated_pg_db("hardening_b03", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    // Part 1: Mode D fold action reads `EntityCol("b03_prof", Expr::TargetPk, "score")`
    {
      let (pr_auth, _pr_ent, pr_score) = @ontology.define_entity(
        B03Prof::W,
        "b03_prof",
        fn(m) { m.registered_int("score") },
      )
      let (wk_auth, _wk_ent, wk_val) = @ontology.define_entity(
        B03Work::W,
        "b03_work",
        fn(m) { m.registered_int("val", nullable=true) },
      )
      // Two colliding ordered actions force Mode D on `b03_work`
      let tr_copy = wk_auth.export_transition(
        "tr_copy",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            wk_auth,
            wk_val,
            @ontology.Expr::EntityCol(
              entity="b03_prof",
              row_id_expr=@ontology.Expr::TargetPk,
              col="score",
            ),
          ),
        ]),
      )
      let tr_bump = wk_auth.export_transition(
        "tr_bump",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            wk_auth,
            wk_val,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(wk_val),
              @ontology.Expr::LitInt(3L),
            ),
          ),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b03_part1",
          entities=[pr_auth.build_spec(), wk_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("go_b03", actions=[
              @ontology.bind_action(
                "a_copy",
                tr_copy,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="w1"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_bump",
                tr_bump,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="w1"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ]),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"b03_prof\" (\"id\", \"score\") VALUES ('w1', 77)",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b03_work\" (\"id\", \"val\") VALUES ('w1', NULL)",
        [],
      )
      let _ = eng.dispatch("go_b03")
      let r = db.query("SELECT \"val\" FROM \"b03_work\" WHERE \"id\" = 'w1'", [])
      assert_eq(r[0].get_at(0), Some(@driver.SqlValue::Int(80L))) // 77 + 3, NOT NULL!
      ignore(pr_score)
    }

    // Part 2: Mode D birth setting natural key to `TargetPk` pre-locks correct `_GroupAnchor_` (no empty-string anchor)
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (h_auth, _h_ent, (h_nk, h_cnt)) = @ontology.define_entity(
      B03Host::W,
      "b03_host",
      fn(m) { (m.fact_string("nk"), m.derived_int("cnt")) },
    )
    let (s_auth, _s_ent, s_nk) = @ontology.define_entity(B03Src::W, "b03_src", fn(
      m,
    ) {
      m.fact_string("nk")
    })
    let b_src = s_auth.export_birth(
      "b_src",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_nk, @ontology.Expr::TargetPk),
      ]),
    )
    let b_src2 = s_auth.export_birth(
      "b_src2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          s_auth,
          s_nk,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString("k_"),
            @ontology.Expr::TargetPk,
          ),
        ),
      ]),
    )
    // Force Mode D by combining a Refusing guard or reading host derived count
    let tr_check = h_auth.export_transition(
      "tr_check",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(h_cnt),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Skip,
        else_branch=@ontology.TransitionStmt::Refuse(
          code="NEG",
          branch_ordinal=0,
        ),
      ),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b03_part2",
        entities=[
          h_auth.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_b03_host_nk",
                cols=ReadOnlyArray::from_array(["nk"]),
              ),
            ],
            derived=[
              h_auth.define_derived(
                h_cnt,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="b03_src",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("nk", parent_ref_col="nk"),
                  ]),
                  agg=@ontology.AggOp::Count,
                  filter=None,
                ),
              ),
            ],
          ),
          s_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("go_b03_anchor", actions=[
            @ontology.bind_birth_action(
              "a_born",
              b_src,
              id_expr=@ontology.Expr::LitString("row_alpha"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_chk",
              tr_check,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"b03_host\" (\"id\", \"nk\", \"cnt\") VALUES ('h1', 'row_alpha', 0)",
      [],
    )
    let _ = eng.dispatch("go_b03_anchor")
    let anchors = db.query(
      "SELECT \"agg_id\", \"group_key_hash\" FROM \"_GroupAnchor_\" WHERE \"agg_id\" = 'b03_host.cnt'",
      [],
    )
    // Must have anchored ONLY the real key ('row_alpha'), NOT an extra bogus empty-string '' anchor!
    assert_eq(anchors.length(), 1)
    let hrows = db.query(
      "SELECT \"cnt\" FROM \"b03_host\" WHERE \"id\" = 'h1'",
      [],
    )
    assert_eq(hrows[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    ignore(h_nk)
    ignore(b_src2)
  })
}

///|
priv enum B04Eval {
  W
}

///|
priv enum B04Host {
  W
}

///|
priv enum B04Line {
  W
}

///|
async test "hardening_b04_pg: Mode D evaluator matches PG 18 SQL for Decimal/Int64 promotion, Mod, AddVal, 3VL And/Or, and scoped Decimal Sum" {
  @driver.with_isolated_pg_db("hardening_b04", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg

    // --- Part 1: Decimal vs Int64 Eq/Gt/Lt/Min/Max/Mod/AddVal & SQL 3VL And/Or in Mode D ---
    {
      let (
        e_auth,
        _e_ent,
        (e_dec, e_i, e_b_eq, e_b_gt, e_b_and, e_b_or, e_min, e_max, e_mod),
      ) = @ontology.define_entity(B04Eval::W, "b04_eval", fn(m) {
        (
          m.registered_decimal("dec_v", precision=12, scale=2),
          m.registered_int("int_v"),
          m.registered_bool("b_eq", nullable=true),
          m.registered_bool("b_gt", nullable=true),
          m.registered_bool("b_and", nullable=true),
          m.registered_bool("b_or", nullable=true),
          m.registered_decimal("d_min", precision=12, scale=2, nullable=true),
          m.registered_decimal("d_max", precision=12, scale=2, nullable=true),
          m.registered_decimal("d_mod", precision=12, scale=2, nullable=true),
        )
      })
      // Two colliding ordered actions force Mode D on `b04_eval`
      let tr_eval = e_auth.export_transition(
        "tr_eval",
        body=@ontology.patch_stmt([
          // Decimal(10.00) == Int64(10) -> true
          @ontology.patch_set(
            e_auth,
            e_b_eq,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::LitDecimal(unscaled="1000", scale=2),
              @ontology.field_expr(e_i),
            ),
          ),
          // Decimal(10.50) > Int64(10) -> true
          @ontology.patch_set(
            e_auth,
            e_b_gt,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Gt,
              @ontology.field_expr(e_dec),
              @ontology.field_expr(e_i),
            ),
          ),
          // SQL 3VL: NULL AND FALSE -> FALSE
          @ontology.patch_set(
            e_auth,
            e_b_and,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::LitNull,
              @ontology.Expr::LitBool(false),
            ),
          ),
          // SQL 3VL: NULL OR TRUE -> TRUE
          @ontology.patch_set(
            e_auth,
            e_b_or,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Or,
              @ontology.Expr::LitNull,
              @ontology.Expr::LitBool(true),
            ),
          ),
          // Also verify NULL AND TRUE -> NULL, NULL OR FALSE -> NULL, Int64 < Decimal via IfElse -> Mod
          // Min(Decimal(10.50), Int64(10)) -> 10.00
          @ontology.patch_set(
            e_auth,
            e_min,
            @ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::Unary(
                  @ontology.UnaryOp::IsNull,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::And,
                    @ontology.Expr::LitNull,
                    @ontology.Expr::LitBool(true),
                  ),
                ),
                @ontology.Expr::Unary(
                  @ontology.UnaryOp::IsNull,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Or,
                    @ontology.Expr::LitNull,
                    @ontology.Expr::LitBool(false),
                  ),
                ),
              ),
              then_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Min,
                @ontology.field_expr(e_dec),
                @ontology.field_expr(e_i),
              ),
              else_expr=@ontology.Expr::LitDecimal(unscaled="99900", scale=2),
            ),
          ),
          // Max(Decimal(10.50), Int64(10)) guarded by Int64(10) < Decimal(10.50) -> 10.50
          @ontology.patch_set(
            e_auth,
            e_max,
            @ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::Lt,
                @ontology.field_expr(e_i),
                @ontology.field_expr(e_dec),
              ),
              then_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Max,
                @ontology.field_expr(e_dec),
                @ontology.field_expr(e_i),
              ),
              else_expr=@ontology.Expr::LitDecimal(unscaled="99900", scale=2),
            ),
          ),
          // Mod(Decimal(10.50), Int64(4)) -> 2.50
          @ontology.patch_set(
            e_auth,
            e_mod,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Mod,
              @ontology.field_expr(e_dec),
              @ontology.Expr::LitInt(4L),
            ),
          ),
          // Also write `dec_v` (same value) to guarantee W-W collision with `tr_add_int_to_dec` -> Mode D!
          @ontology.patch_set(e_auth, e_dec, @ontology.field_expr(e_dec)),
        ]),
      )
      // Second colliding action on `dec_v` using AddDelta with Int64(5) -> 10.50 + 5 = 15.50
      let tr_add_int_to_dec = e_auth.export_transition(
        "tr_add_int_to_dec",
        body=@ontology.patch_stmt([
          @ontology.patch_add(e_auth, e_dec, @ontology.Expr::LitInt(5L)),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b04_part1",
          entities=[e_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("go_b04_eval", actions=[
              @ontology.bind_action(
                "a_eval",
                tr_eval,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_add",
                tr_add_int_to_dec,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ]),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"b04_eval\" (\"id\", \"dec_v\", \"int_v\") VALUES ('e1', 10.50, 10)",
        [],
      )
      eng.reset_executed_op_tags()
      let _ = eng.dispatch("go_b04_eval")
      let mut used_mode_d = false
      for t in eng.executed_op_tags() {
        if t == @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag {
          used_mode_d = true
        }
      }
      assert_true(used_mode_d)
      let r = db.query(
        "SELECT \"dec_v\", \"b_eq\", \"b_gt\", \"b_and\", \"b_or\", \"d_min\", \"d_max\", \"d_mod\" FROM \"b04_eval\" WHERE \"id\" = 'e1'",
        [],
      )
      assert_eq(b01_dec_str(r[0].get_at(0)), "15.50")
      assert_eq(r[0].get_at(1), Some(@driver.SqlValue::Bool(true)))
      assert_eq(r[0].get_at(2), Some(@driver.SqlValue::Bool(true)))
      assert_eq(r[0].get_at(3), Some(@driver.SqlValue::Bool(false)))
      assert_eq(r[0].get_at(4), Some(@driver.SqlValue::Bool(true)))
      assert_eq(b01_dec_str(r[0].get_at(5)), "10.00")
      assert_eq(b01_dec_str(r[0].get_at(6)), "10.50")
      assert_eq(b01_dec_str(r[0].get_at(7)), "2.50")
    }

    // --- Part 2: Mode D scoped GroupAggregate(Sum(Int64) -> Decimal(12, 2)) read by subsequent FoldOp ---
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (h_auth, h_ent, h_total) = @ontology.define_entity(
      B04Host::W,
      "b04_host",
      fn(m) { m.derived_decimal("total_dec", precision=12, scale=2) },
    )
    let (l_auth, _l_ent, (l_hid, l_qty, l_seen)) = @ontology.define_entity(
      B04Line::W,
      "b04_line",
      fn(m) {
        (
          m.fact_ref(h_ent, "host_id"),
          m.registered_int("qty"),
          m.registered_decimal("seen_dec", precision=12, scale=2, nullable=true),
        )
      },
    )
    let b_line1 = l_auth.export_birth(
      "b_line1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(l_auth, l_hid, @ontology.Expr::LitString("h1")),
        @ontology.birth_set(l_auth, l_qty, @ontology.Expr::LitInt(5L)),
      ]),
    )
    // Second birth in the SAME fold component (derived clash on `b04_host.total_dec`)
    // reads live scoped `GroupAggregate(Sum(Int64) -> Decimal)` after `l2`!
    let b_line2 = l_auth.export_birth(
      "b_line2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(l_auth, l_hid, @ontology.Expr::LitString("h1")),
        @ontology.birth_set(l_auth, l_qty, @ontology.Expr::LitInt(3L)),
        @ontology.birth_set(
          l_auth,
          l_seen,
          @ontology.Expr::EntityCol(
            entity="b04_host",
            row_id_expr=@ontology.Expr::LitString("h1"),
            col="total_dec",
          ),
        ),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b04_part2",
        entities=[
          h_auth.build_spec(derived=[
            h_auth.define_derived(
              h_total,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b04_line",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("host_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(l_qty)),
                filter=None,
              ),
            ),
          ]),
          l_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("go_b04_scoped_sum", actions=[
            @ontology.bind_birth_action(
              "a_born1",
              b_line1,
              id_expr=@ontology.Expr::LitString("l2"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_born2",
              b_line2,
              id_expr=@ontology.Expr::LitString("l3"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"b04_host\" (\"id\", \"total_dec\", \"_acc_sum_total_dec\") VALUES ('h1', 10.00, 10.00)",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"b04_line\" (\"id\", \"host_id\", \"qty\", \"seen_dec\") VALUES ('l1', 'h1', 10, NULL)",
      [],
    )
    let _ = eng.dispatch("go_b04_scoped_sum")
    let rh = db.query(
      "SELECT \"total_dec\" FROM \"b04_host\" WHERE \"id\" = 'h1'",
      [],
    )
    let rl = db.query(
      "SELECT \"seen_dec\" FROM \"b04_line\" WHERE \"id\" = 'l3'",
      [],
    )
    assert_eq(b01_dec_str(rh[0].get_at(0)), "18.00") // 10 + 5 + 3
    assert_eq(b01_dec_str(rl[0].get_at(0)), "15.00") // Must see l1(10)+l2(5)=15.00, NOT stale 10.00!
  })
}

///|
priv enum B05Parent {
  W
}

///|
priv enum B05Child {
  W
}

///|
async test "hardening_b05_pg: Mode C preserves real cause_pk in _Change_ and reached_causes across MatchUpFk, MatchConst, MatchByColEq, and multi-cause reached_state" {
  @driver.with_isolated_pg_db("hardening_b05", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg

    // --- Part 1: Single-cause Mode C MatchUpFk / MatchConst / MatchByColEq(Const) / MatchByColEq(Param) ---
    {
      let (p_auth, p_ent, (p_tag, p_st)) = @ontology.define_entity(
        B05Parent::W,
        "b05_parent",
        fn(m) {
          (
            m.fact_string("tag"),
            m.state_col("state", states=["open", "done"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let (c_auth, c_ent, (c_pid, c_st)) = @ontology.define_entity(
        B05Child::W,
        "b05_child",
        fn(m) {
          (
            m.fact_ref(p_ent, "parent_id"),
            m.state_col(
              "state",
              states=["init", "s_upfk", "s_const", "s_eq_c", "s_eq_p"],
              initial_states=["init"],
            ),
          )
        },
      )
      let tr_c_upfk = c_auth.export_transition(
        "tr_c_upfk",
        from_states=Some(["init"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(c_auth, c_st, "s_upfk"),
        ]),
      )
      let tr_c_const = c_auth.export_transition(
        "tr_c_const",
        from_states=Some(["init"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(c_auth, c_st, "s_const"),
        ]),
      )
      let tr_c_eq_c = c_auth.export_transition(
        "tr_c_eq_c",
        from_states=Some(["init"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(c_auth, c_st, "s_eq_c"),
        ]),
      )
      let tr_c_eq_p = c_auth.export_transition(
        "tr_c_eq_p",
        from_states=Some(["init"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(c_auth, c_st, "s_eq_p"),
        ]),
      )
      let tr_p_done = p_auth.export_shared_transition(
        "tr_p_done",
        from_states=Some(["open"]),
        transition_tag=Some("b05_p_done"),
        reached_state=Some("done"),
        body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "done")]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "b05_part1",
          entities=[p_auth.build_spec(), c_auth.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("go_upfk", actions=[
              @ontology.bind_action(
                "a1",
                tr_c_upfk,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="c_upfk"),
              ),
            ]),
            @ontology.InteractionDecl::new("go_const", actions=[
              @ontology.bind_action(
                "a2",
                tr_c_const,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="c_const"),
              ),
            ]),
            @ontology.InteractionDecl::new("go_eq_c", actions=[
              @ontology.bind_action(
                "a3",
                tr_c_eq_c,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="c_eq_c"),
              ),
            ]),
            @ontology.InteractionDecl::new(
              "go_eq_p",
              params=[
                (
                  {
                    name: "ptag",
                    value_type: @ontology.ColumnValueType::Text,
                    required: true,
                  } : @ontology.ParamDecl),
              ],
              actions=[
                @ontology.bind_action(
                  "a4",
                  tr_c_eq_p,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="c_eq_p"),
                ),
              ],
            ),
          ],
          cascade_rules=[
            @ontology.bind_shared_transition_on_enter(
              "r_upfk",
              c_ent,
              cause_state="s_upfk",
              tr_p_done,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="parent_id",
                parent_ref_col="id",
              ),
              binding_ordinal=1,
            ),
            @ontology.bind_shared_transition_on_enter(
              "r_const",
              c_ent,
              cause_state="s_const",
              tr_p_done,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="p_const"),
              binding_ordinal=2,
            ),
            @ontology.bind_shared_transition_on_enter(
              "r_eq_c",
              c_ent,
              cause_state="s_eq_c",
              tr_p_done,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ConstScalar("t_const"),
                extra_filter=None,
              ),
              binding_ordinal=3,
            ),
            @ontology.bind_shared_transition_on_enter(
              "r_eq_p",
              c_ent,
              cause_state="s_eq_p",
              tr_p_done,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("ptag"),
                extra_filter=None,
              ),
              binding_ordinal=4,
            ),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"b05_parent\" (\"id\", \"tag\", \"state\") VALUES ('p_upfk', 't0', 'open'), ('p_const', 't1', 'open'), ('p_eq_c', 't_const', 'open'), ('p_eq_p', 't_param', 'open')",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"b05_child\" (\"id\", \"parent_id\", \"state\") VALUES ('c_upfk', 'p_upfk', 'init'), ('c_const', 'p_const', 'init'), ('c_eq_c', 'p_eq_c', 'init'), ('c_eq_p', 'p_eq_p', 'init')",
        [],
      )

      // 1. MatchUpFk
      let r1 = eng.dispatch("go_upfk")
      assert_eq(r1.reached_causes.length(), 1)
      assert_eq(r1.reached_causes[0].cause_pk, "c_upfk")
      let chg1 = db.query(
        "SELECT \"cause_pk\" FROM \"_Change_\" WHERE \"col_name\" = '_reached_cause' AND \"row_id\" = 'p_upfk'",
        [],
      )
      assert_eq(chg1.length(), 1)
      assert_eq(chg1[0].get_at(0), Some(@driver.SqlValue::Text("c_upfk")))

      // 2. MatchConst
      let r2 = eng.dispatch("go_const")
      assert_eq(r2.reached_causes.length(), 1)
      assert_eq(r2.reached_causes[0].cause_pk, "c_const")
      let chg2 = db.query(
        "SELECT \"cause_pk\" FROM \"_Change_\" WHERE \"col_name\" = '_reached_cause' AND \"row_id\" = 'p_const'",
        [],
      )
      assert_eq(chg2.length(), 1)
      assert_eq(chg2[0].get_at(0), Some(@driver.SqlValue::Text("c_const")))

      // 3. MatchByColEq(ConstScalar)
      let r3 = eng.dispatch("go_eq_c")
      assert_eq(r3.reached_causes.length(), 1)
      assert_eq(r3.reached_causes[0].cause_pk, "c_eq_c")
      let chg3 = db.query(
        "SELECT \"cause_pk\" FROM \"_Change_\" WHERE \"col_name\" = '_reached_cause' AND \"row_id\" = 'p_eq_c'",
        [],
      )
      assert_eq(chg3.length(), 1)
      assert_eq(chg3[0].get_at(0), Some(@driver.SqlValue::Text("c_eq_c")))

      // 4. MatchByColEq(ParamScalar)
      let r4 = eng.dispatch(
        "go_eq_p",
        input=@engine.DispatchInput::new(
          params=Map([("ptag", @driver.SqlValue::Text("t_param"))]),
        ),
      )
      assert_eq(r4.reached_causes.length(), 1)
      assert_eq(r4.reached_causes[0].cause_pk, "c_eq_p")
      let chg4 = db.query(
        "SELECT \"cause_pk\" FROM \"_Change_\" WHERE \"col_name\" = '_reached_cause' AND \"row_id\" = 'p_eq_p'",
        [],
      )
      assert_eq(chg4.length(), 1)
      assert_eq(chg4[0].get_at(0), Some(@driver.SqlValue::Text("c_eq_p")))
      ignore(p_tag)
      ignore(c_pid)
    }

    // --- Part 2: Multi-cause non-injective MatchUpFk reached_state preserves ALL causes ---
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (p_auth, p_ent, p_st) = @ontology.define_entity(
      B05Parent::W,
      "b05_mp",
      fn(m) {
        m.state_col("state", states=["open", "done"], initial_states=["open"])
      },
    )
    let (c_auth, c_ent, (c_pid, c_grp, c_st)) = @ontology.define_entity(
      B05Child::W,
      "b05_mc",
      fn(m) {
        (
          m.fact_ref(p_ent, "parent_id"),
          m.fact_string("grp"),
          m.state_col("state", states=["init", "fired"], initial_states=["init"]),
        )
      },
    )
    let tr_fire = c_auth.export_transition(
      "tr_fire",
      from_states=Some(["init"]),
      body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "fired")]),
    )
    let tr_done = p_auth.export_shared_transition(
      "tr_done",
      from_states=Some(["open"]),
      transition_tag=Some("b05_multi_done"),
      reached_state=Some("done"),
      body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "done")]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "b05_part2",
        entities=[p_auth.build_spec(), c_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go_multi", actions=[
            @ontology.bind_action(
              "a_fire",
              tr_fire,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ConstScalar("g_both"),
                extra_filter=None,
              ),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_shared_transition_on_enter(
            "r_multi_upfk",
            c_ent,
            cause_state="fired",
            tr_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="parent_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"b05_mp\" (\"id\", \"state\") VALUES ('p1', 'open')",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"b05_mc\" (\"id\", \"parent_id\", \"grp\", \"state\") VALUES ('c1', 'p1', 'g_both', 'init'), ('c2', 'p1', 'g_both', 'init')",
      [],
    )
    let res = eng.dispatch("go_multi")
    let got_cpks : Array[String] = []
    for rc in res.reached_causes {
      got_cpks.push(rc.cause_pk)
    }
    got_cpks.sort_by(String::lexical_compare)
    assert_eq(got_cpks, ["c1", "c2"])
    let chgs = db.query(
      "SELECT \"cause_pk\" FROM \"_Change_\" WHERE \"col_name\" = '_reached_cause' AND \"row_id\" = 'p1' ORDER BY \"cause_pk\" ASC",
      [],
    )
    assert_eq(chgs.length(), 2)
    assert_eq(chgs[0].get_at(0), Some(@driver.SqlValue::Text("c1")))
    assert_eq(chgs[1].get_at(0), Some(@driver.SqlValue::Text("c2")))
    ignore(c_pid)
    ignore(c_grp)
  })
}

///|
priv enum C2Ptr {
  W
}

///|
priv enum C2Val {
  W
}

///|
priv enum C2Item {
  W
}

///|
priv enum C2IdSrc {
  W
}

///|
priv enum C2Born {
  W
}

///|
async test "hardening_def_c2_01_pg: nested EntityCol in Mode B/D and MatchBorn id_expr EntityCol load inner entities into s0" {
  @driver.with_isolated_pg_db("hardening_def_c2_01", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg

    // --- Part 1: Mode B nested cross-entity & same-entity `EntityCol` ---
    // Ranks: `c2_a_ptr` < `c2_b_val` < `c2_z_item` -> stays in Mode B (`MixedFoldSetSinglePublishTag`).
    {
      let (p_auth, _p_ent, p_tid) = @ontology.define_entity(
        C2Ptr::W,
        "c2_a_ptr",
        fn(m) { m.registered_string("target_id") },
      )
      let (v_auth, _v_ent, v_val) = @ontology.define_entity(
        C2Val::W,
        "c2_b_val",
        fn(m) { m.registered_int("val") },
      )
      let (it_auth, _it_ent, (it_fx, it_next, it_flag)) = @ontology.define_entity(
        C2Item::W,
        "c2_z_item",
        fn(m) {
          (
            m.registered_int("fx", nullable=true),
            m.registered_string("next_id", nullable=true),
            m.registered_int("flag"),
          )
        },
      )
      // Nested cross-entity `EntityCol("c2_b_val", EntityCol("c2_a_ptr", "a1", "target_id"), "val") + 1`
      let tr_f1 = it_auth.export_transition(
        "tr_f1",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            it_auth,
            it_fx,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::EntityCol(
                entity="c2_b_val",
                row_id_expr=@ontology.Expr::EntityCol(
                  entity="c2_a_ptr",
                  row_id_expr=@ontology.Expr::LitString("a1"),
                  col="target_id",
                ),
                col="val",
              ),
              @ontology.Expr::LitInt(1L),
            ),
          ),
        ]),
      )
      // Nested same-entity `EntityCol("c2_z_item", EntityCol("c2_z_item", "ptr_row", "next_id"), "fx")`
      let tr_f2 = it_auth.export_transition(
        "tr_f2",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            it_auth,
            it_fx,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(it_fx),
              @ontology.Expr::EntityCol(
                entity="c2_z_item",
                row_id_expr=@ontology.Expr::EntityCol(
                  entity="c2_z_item",
                  row_id_expr=@ontology.Expr::LitString("ptr_row"),
                  col="next_id",
                ),
                col="fx",
              ),
            ),
          ),
        ]),
      )
      let tr_set = it_auth.export_transition(
        "tr_set",
        body=@ontology.patch_stmt([
          @ontology.patch_set(it_auth, it_flag, @ontology.Expr::LitInt(9L)),
        ]),
      )
      let plan = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "def_c2_01_part1",
          entities=[
            p_auth.build_spec(),
            v_auth.build_spec(),
            it_auth.build_spec(),
          ],
          interactions=[
            @ontology.InteractionDecl::new("go_c2_nested", actions=[
              @ontology.bind_action(
                "a_f1",
                tr_f1,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_f2",
                tr_f2,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
              @ontology.bind_action(
                "a_set",
                tr_set,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i2"),
                binding_ordinal=3,
              ),
            ]),
          ],
        ),
      ])
      let eng = @engine.Engine::open(db, plan)
      let _ = db.execute(
        "INSERT INTO \"c2_a_ptr\" (\"id\", \"target_id\") VALUES ('a1', 'v_ok')",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"c2_b_val\" (\"id\", \"val\") VALUES ('v_ok', 41)",
        [],
      )
      let _ = db.execute(
        "INSERT INTO \"c2_z_item\" (\"id\", \"fx\", \"next_id\", \"flag\") VALUES ('i1', 0, NULL, 0), ('ptr_row', 0, 'leaf_row', 0), ('leaf_row', 100, NULL, 0), ('i2', 0, NULL, 0)",
        [],
      )
      eng.reset_executed_op_tags()
      let _ = eng.dispatch("go_c2_nested")
      let mut used_mode_b = false
      for t in eng.executed_op_tags() {
        if t == @sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag {
          used_mode_b = true
        }
      }
      assert_true(used_mode_b)
      let r = db.query(
        "SELECT \"id\", \"fx\", \"flag\" FROM \"c2_z_item\" WHERE \"id\" IN ('i1', 'i2') ORDER BY \"id\" ASC",
        [],
      )
      assert_eq(r[0].get_at(1), Some(@driver.SqlValue::Int(142L))) // (41 + 1) + 100, NOT NULL!
      assert_eq(r[1].get_at(2), Some(@driver.SqlValue::Int(9L)))
      ignore(p_tid)
      ignore(v_val)
      ignore(it_next)
    }

    // --- Part 2: Mode D `MatchBorn(id_expr=EntityCol(...))` loads inner entity into s0 ---
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    let (s_auth, _s_ent, s_next_pk) = @ontology.define_entity(
      C2IdSrc::W,
      "c2_id_src",
      fn(m) { m.registered_string("next_pk") },
    )
    let (b_auth, _b_ent, b_tag) = @ontology.define_entity(
      C2Born::W,
      "c2_born",
      fn(m) { m.registered_string("tag") },
    )
    let birth_from_src = b_auth.export_birth(
      "birth_from_src",
      body=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_tag, @ontology.Expr::LitString("ok_born")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c2_01_part2",
        entities=[s_auth.build_spec(), b_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go_c2_born_id_ec", actions=[
            @ontology.bind_birth_action(
              "a_born_ec",
              birth_from_src,
              id_expr=@ontology.Expr::EntityCol(
                entity="c2_id_src",
                row_id_expr=@ontology.Expr::LitString("seed1"),
                col="next_pk",
              ),
            ),
          ]),
        ],
      ),
    ])
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"c2_id_src\" (\"id\", \"next_pk\") VALUES ('seed1', 'born_from_seed')",
      [],
    )
    let _ = eng.dispatch("go_c2_born_id_ec")
    let rb = db.query(
      "SELECT \"id\", \"tag\" FROM \"c2_born\" WHERE \"id\" = 'born_from_seed'",
      [],
    )
    assert_eq(rb.length(), 1)
    assert_eq(rb[0].get_at(1), Some(@driver.SqlValue::Text("ok_born")))
    ignore(s_next_pk)
  })
}
