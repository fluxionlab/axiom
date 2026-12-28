///|
// Authoritative Stratified Folding Scenarios 36..75 on real PostgreSQL 18 (native + js).
enum S2Ord {
  Witness
}

///|
enum S2Esc {
  Witness
}

///|
enum S2Sub {
  Witness
}

///|
enum S2Acct {
  Witness
}

///|
enum S2Entry {
  Witness
}

///|
enum S2Unit {
  Witness
}

///|
enum S2Pay {
  Witness
}

///|
enum S2Hub {
  Witness
}

///|
enum S2Leaf {
  Witness
}

///|
enum S2Slot {
  Witness
}

///|
enum S2Booking {
  Witness
}

///|
enum S2User {
  Witness
}

///|
enum S2Item {
  Witness
}

///|
enum S2Ticket {
  Witness
}

///|
enum S2Profile {
  Witness
}

///|
enum S2Batch {
  Witness
}

///|
enum S2Deal {
  Witness
}

///|
enum S2Relay {
  Witness
}

///|
enum S2Group {
  Witness
}

///|
enum S2Invoice {
  Witness
}

///|
enum S2Audit {
  Witness
}

///|
enum S2ChainNode {
  Witness
}

///|
enum S2Ledger {
  Witness
}

///|
fn build_s37_tree_scc_module(for_s46 : Bool) -> @ontology.SchemaModule {
  let (ao, eo, ost) = @ontology.define_entity(S2Ord::Witness, "ord", fn(m) {
    m.state_col("state", states=["u0", "u1"], initial_states=["u0"])
  })
  let (ae, ee, (_eo, est)) = @ontology.define_entity(S2Esc::Witness, "esc", fn(
    m,
  ) {
    (
      m.fact_ref(eo, "ord_id"),
      m.state_col("state", states=["t0", "t1", "t2"], initial_states=["t0"]),
    )
  })
  let (asub, esub, (_se, sst)) = @ontology.define_entity(
    S2Sub::Witness,
    "sub",
    fn(m) {
      (
        m.fact_ref(ee, "esc_id"),
        m.state_col("state", states=["s0", "s1", "s2"], initial_states=["s0"]),
      )
    },
  )
  let t_et1 = ae.export_shared_transition(
    "esc_t1",
    from_states=Some(["t0"]),
    transition_tag=Some("et1"),
    reached_state=Some("t1"),
    body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "t1")]),
  )
  let t_et2 = ae.export_shared_transition(
    "esc_t2",
    from_states=Some(["t1"]),
    transition_tag=Some("et2"),
    reached_state=Some("t2"),
    body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "t2")]),
  )
  let t_ou1 = ao.export_shared_transition(
    "ord_u1",
    from_states=Some(["u0"]),
    transition_tag=Some("ou1"),
    reached_state=Some("u1"),
    body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "u1")]),
  )
  let t_ss1 = asub.export_transition(
    "ss1",
    from_states=Some(["s0"]),
    transition_tag=Some("ss1"),
    reached_state=Some("s1"),
    body=@ontology.patch_stmt([@ontology.patch_state(asub, sst, "s1")]),
  )
  let t_ss2 = asub.export_transition(
    "ss2",
    from_states=Some(["s1"]),
    transition_tag=Some("ss2"),
    reached_state=Some("s2"),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="esc",
          row_id_expr=@ontology.Expr::TargetCol(entity="sub", col="esc_id"),
          col="state",
        ),
        @ontology.Expr::LitString("t1"),
      ),
      then_branch=@ontology.patch_stmt([@ontology.patch_state(asub, sst, "s2")]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let actions : Array[@ontology.ActionDecl] = if !for_s46 {
    [
      @ontology.bind_action(
        "start",
        t_ss1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="sub1a"),
      ),
    ]
  } else {
    [
      @ontology.bind_action(
        "in_sub1a",
        t_ss1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="sub1a"),
      ),
      @ontology.bind_shared_action(
        "in_e2",
        t_et1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="e2"),
      ),
    ]
  }
  @ontology.SchemaModule::new(
    "m37",
    entities=[ao.build_spec(), ae.build_spec(), asub.build_spec()],
    interactions=[@ontology.InteractionDecl::new("run", actions~)],
    cascade_rules=[
      @ontology.bind_shared_transition_on_enter(
        "sub_to_esc_t1",
        esub,
        cause_state="s1",
        t_et1,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="esc_id",
          parent_ref_col="id",
        ),
      ),
      @ontology.bind_transition_on_enter(
        "sub_s1_to_s2",
        esub,
        cause_state="s1",
        t_ss2,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
      @ontology.bind_transition_on_enter(
        "esc_fan_sub",
        ee,
        cause_state="t1",
        t_ss1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="esc_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_shared_transition_on_enter(
        "sub_to_esc_t2",
        esub,
        cause_state="s2",
        t_et2,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="esc_id",
          parent_ref_col="id",
        ),
      ),
      @ontology.bind_shared_transition_on_enter(
        "esc_to_ord_u1",
        ee,
        cause_state="t2",
        t_ou1,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="ord_id",
          parent_ref_col="id",
        ),
      ),
      @ontology.bind_shared_transition_on_enter(
        "ord_fan_esc",
        eo,
        cause_state="u1",
        t_et1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="ord_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
  )
}

///|
fn build_gate_module(with_topup : Bool) -> @ontology.SchemaModule {
  let (ao, eo, (ost, oprice, opaid)) = @ontology.define_entity(
    S2Ord::Witness,
    "order",
    fn(m) {
      (
        m.state_col("state", states=["open", "settled"], initial_states=["open"]),
        m.registered_int("price", nullable=true),
        m.derived_int("paid_sum"),
      )
    },
  )
  let (ap, _ep, (po, pamt)) = @ontology.define_entity(S2Pay::Witness, "pay", fn(
    m,
  ) {
    (m.fact_ref(eo, "order"), m.fact_int("amt"))
  })
  let d_paid = ao.define_derived(
    opaid,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="pay",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("order")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(pamt)),
      filter=None,
    ),
  )
  let gate = ao.define_gate(
    "funded_gate",
    entered_state="settled",
    refusal_code="UNDERFUNDED_OR_UNKNOWN_PRICE",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Gte,
      @ontology.field_expr(opaid),
      @ontology.field_expr(oprice),
    ),
  )
  let t_settle = ao.export_transition(
    "settle",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "settled")]),
  )
  let b_topup = ap.export_birth(
    "topup",
    body=@ontology.patch_stmt([
      @ontology.birth_set(ap, po, @ontology.Expr::LitString("o1")),
      @ontology.birth_set(ap, pamt, @ontology.Expr::LitInt(50L)),
    ]),
  )
  let acts : Array[@ontology.ActionDecl] = []
  if with_topup {
    acts.push(
      @ontology.bind_birth_action(
        "topup",
        b_topup,
        id_expr=@ontology.Expr::LitString("p2"),
      ),
    )
  }
  acts.push(
    @ontology.bind_action(
      "settle",
      t_settle,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
    ),
  )
  @ontology.SchemaModule::new(
    "m_gate",
    entities=[ao.build_spec(derived=[d_paid], gates=[gate]), ap.build_spec()],
    interactions=[@ontology.InteractionDecl::new("run", actions=acts)],
  )
}

///|
fn build_waitlist_promote_module(ordered : Bool) -> @ontology.SchemaModule {
  let (as_, es, (sst, _scap, staken)) = @ontology.define_entity(
    S2Slot::Witness,
    "slot",
    fn(m) {
      (
        m.state_col("state", states=["full", "released"], initial_states=[
          "full",
        ]),
        m.fact_int("cap"),
        m.derived_int("taken"),
      )
    },
  )
  let (ab, _eb, (_bsl, bst, _bseq)) = @ontology.define_entity(
    S2Booking::Witness,
    "booking",
    fn(m) {
      (
        m.fact_ref(es, "slot"),
        m.state_col("state", states=["waitlisted", "held"], initial_states=[
          "waitlisted",
        ]),
        m.fact_int("seq"),
      )
    },
  )
  let d_taken = as_.define_derived(
    staken,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="booking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot")]),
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
  let t_rel = as_.export_transition(
    "release_s1",
    from_states=Some(["full"]),
    body=@ontology.patch_stmt([@ontology.patch_state(as_, sst, "released")]),
  )
  let t_prom = ab.export_transition(
    "promote_waitlist",
    from_states=Some(["waitlisted"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::CausePk,
          col="taken",
        ),
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::CausePk,
          col="cap",
        ),
      ),
      then_branch=@ontology.patch_stmt([@ontology.patch_state(ab, bst, "held")]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  @ontology.SchemaModule::new(
    "m_waitlist",
    entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "release_s1",
          t_rel,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "promote_waitlist",
        es,
        cause_state="released",
        t_prom,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="slot",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=if ordered {
          Some(@ontology.OrderSpec::TargetColOrder(col="seq"))
        } else {
          None
        },
      ),
    ],
  )
}

///|
fn build_s51_52_module(archive_in_between : Bool) -> @ontology.SchemaModule {
  let (au, eu, ust) = @ontology.define_entity(S2User::Witness, "user", fn(m) {
    m.state_col("state", states=["ok", "banned"], initial_states=["ok"])
  })
  let (ao, _eo, (ost, orsn)) = @ontology.define_entity(
    S2Ord::Witness,
    "order",
    fn(m) {
      (
        m.state_col("state", states=["pending", "cancelled", "archived"], initial_states=[
          "pending",
        ]),
        m.registered_string("reason", nullable=true),
      )
    },
  )
  let t_ban = au.export_transition(
    "ban",
    from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(au, ust, "banned")]),
  )
  fn strict_cancel(rsn : String) -> @ontology.NamedTransition[S2Ord, Unit] {
    ao.export_transition(
      "cancel_\{rsn}",
      valid_from_states=Some(["pending"]),
      transition_tag=Some("cancel"),
      reached_state=Some("cancelled"),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(ost),
          @ontology.Expr::LitString("pending"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(ao, ost, "cancelled"),
          @ontology.patch_set(ao, orsn, @ontology.Expr::LitString(rsn)),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="not_pending",
          branch_ordinal=0,
        ),
      ),
    )
  }
  let t_mid = ao.export_transition(
    "mid_archive",
    valid_from_states=Some(["cancelled"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(ost),
        @ontology.Expr::LitString("cancelled"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(ao, ost, "archived"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let rules : Array[@ontology.CascadeRuleDecl] = [
    @ontology.bind_transition_on_enter(
      "first_cancel",
      eu,
      cause_state="banned",
      strict_cancel("c1"),
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
      order=Some(@ontology.OrderSpec::ConstOrder(0L)),
      binding_ordinal=0,
    ),
  ]
  if archive_in_between {
    rules.push(
      @ontology.bind_transition_on_enter(
        "mid_archive",
        eu,
        cause_state="banned",
        t_mid,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
    )
  }
  rules.push(
    @ontology.bind_transition_on_enter(
      "second_cancel",
      eu,
      cause_state="banned",
      strict_cancel("c2"),
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
      order=Some(@ontology.OrderSpec::ConstOrder(2L)),
      binding_ordinal=2,
    ),
  )
  @ontology.SchemaModule::new(
    "m51_52",
    entities=[au.build_spec(), ao.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "ban",
          t_ban,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
        ),
      ]),
    ],
    cascade_rules=rules,
  )
}

///|
async test "stratified_112: scenarios 36..75 on real PG 18 (native + js)" {
  @driver.with_isolated_pg_db("s112_36_75", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // 36: 36_child_triggered_sibling_cascade_3layers (and reused for 75!)
    {
      let (ao, eo, ost) = @ontology.define_entity(S2Ord::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["open", "closing"], initial_states=["open"])
      })
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S2Esc::Witness,
        "escrow",
        fn(m) {
          (
            m.fact_ref(eo, "order_id"),
            m.state_col("state", states=["held", "settling"], initial_states=[
              "held",
            ]),
          )
        },
      )
      let t_close = ao.export_shared_transition(
        "close_ord",
        from_states=Some(["open"]),
        transition_tag=Some("close"),
        reached_state=Some("closing"),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "closing")]),
      )
      let t_settle = ae.export_shared_transition(
        "settle_esc",
        from_states=Some(["held"]),
        transition_tag=Some("settle"),
        reached_state=Some("settling"),
        body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "settling")]),
      )
      let mod36 = @ontology.SchemaModule::new(
        "m36",
        entities=[ao.build_spec(), ae.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run36", actions=[
            @ontology.bind_shared_action(
              "settle_e1",
              t_settle,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
            ),
          ]),
          @ontology.InteractionDecl::new("run75", actions=[
            @ontology.bind_shared_action(
              "close",
              t_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_shared_transition_on_enter(
            "ord_settle_escrows",
            eo,
            cause_state="closing",
            t_settle,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="order_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "esc_close_ord",
            ee,
            cause_state="settling",
            t_close,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "36_child_triggered_sibling_cascade_3layers",
        [mod36],
        "run36",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "escrow", [
            [
              ("id", @driver.SqlValue::Text("e1")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
            [
              ("id", @driver.SqlValue::Text("e2")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("order")), "o1", "state"),
            "closing",
          )
          let em = s112_row_map(eng.read_table("escrow"))
          assert_eq(s112_get_str(em, "e1", "state"), "settling")
          assert_eq(s112_get_str(em, "e2", "state"), "settling")
        },
      )
      // 75: 75_parent_child_scc_records_all_secondary_reached_causes (with occurrence-level tuples!)
      s112_run_pg_shuffles(
        pg,
        "75_parent_child_scc_records_all_secondary_reached_causes",
        [mod36],
        "run75",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "escrow", [
            [
              ("id", @driver.SqlValue::Text("e1")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
            [
              ("id", @driver.SqlValue::Text("e2")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("order")), "o1", "state"),
            "closing",
          )
          assert_eq(
            s112_reached_cause_names(res, "close", "order", "o1", "closing"),
            ["close", "esc_close_ord", "esc_close_ord"],
          )
          // Verify occurrence-level provenance tuples distinguish e1 vs e2!
          let pks : Array[String] = []
          for rc in res.reached_causes {
            if rc.transition_name == "close" && rc.row_id == "o1" {
              pks.push(
                "\{rc.cause_name}:\{rc.cause_ent}:\{rc.cause_pk}:\{rc.payload_index}",
              )
            }
          }
          pks.sort_by(String::lexical_compare)
          assert_eq(pks, [
            "close:root::0", "esc_close_ord:escrow:e1:0", "esc_close_ord:escrow:e2:0",
          ])
        },
      )
    }

    // 37: 37_depth2_multi_state_tree_scc_10layers_within_B0_17
    s112_run_pg_shuffles(
      pg,
      "37_depth2_multi_state_tree_scc_10layers_within_B0_17",
      [build_s37_tree_scc_module(false)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "ord", [
          [
            ("id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("u0")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "esc", [
          [
            ("id", @driver.SqlValue::Text("e1")),
            ("ord_id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("t0")),
          ],
          [
            ("id", @driver.SqlValue::Text("e2")),
            ("ord_id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("t0")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "sub", [
          [
            ("id", @driver.SqlValue::Text("sub1a")),
            ("esc_id", @driver.SqlValue::Text("e1")),
            ("state", @driver.SqlValue::Text("s0")),
          ],
          [
            ("id", @driver.SqlValue::Text("sub1b")),
            ("esc_id", @driver.SqlValue::Text("e1")),
            ("state", @driver.SqlValue::Text("s0")),
          ],
          [
            ("id", @driver.SqlValue::Text("sub2a")),
            ("esc_id", @driver.SqlValue::Text("e2")),
            ("state", @driver.SqlValue::Text("s0")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        assert_eq(
          s112_get_str(s112_row_map(eng.read_table("ord")), "o1", "state"),
          "u1",
        )
        let em = s112_row_map(eng.read_table("esc"))
        let sm = s112_row_map(eng.read_table("sub"))
        assert_eq(s112_get_str(em, "e1", "state"), "t2")
        assert_eq(s112_get_str(em, "e2", "state"), "t2")
        assert_eq(s112_get_str(sm, "sub1b", "state"), "s2")
        assert_eq(s112_get_str(sm, "sub2a", "state"), "s2")
      },
    )

    // 38: 38_ordered_deposit_then_strict_refusing_withdraw
    {
      let (aa, _ea, abal) = @ontology.define_entity(S2Acct::Witness, "acct", fn(
        m,
      ) {
        m.registered_int("bal")
      })
      let t_dep = aa.export_transition(
        "deposit",
        body=@ontology.patch_stmt([
          @ontology.patch_add(aa, abal, @ontology.Expr::LitInt(50L)),
        ]),
      )
      let t_wd = aa.export_transition(
        "withdraw",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.field_expr(abal),
            @ontology.Expr::LitInt(120L),
          ),
          then_branch=@ontology.TransitionStmt::Refuse(
            code="insufficient_funds",
            branch_ordinal=0,
          ),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_set(
              aa,
              abal,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Sub,
                @ontology.field_expr(abal),
                @ontology.Expr::LitInt(120L),
              ),
            ),
          ]),
        ),
      )
      let mod38 = @ontology.SchemaModule::new(
        "m38",
        entities=[aa.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "deposit",
              t_dep,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="w"),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              binding_ordinal=0,
            ),
            @ontology.bind_action(
              "withdraw",
              t_wd,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="w"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "38_ordered_deposit_then_strict_refusing_withdraw",
        [mod38],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "acct", [
            [
              ("id", @driver.SqlValue::Text("w")),
              ("bal", @driver.SqlValue::Int(100L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("acct")), "w", "bal"),
            30L,
          )
        },
      )
    }

    // 39: 39_two_hop_transitive_derived_fold_live
    {
      let (aa, ea, (abal, aavail)) = @ontology.define_entity(
        S2Acct::Witness,
        "acct",
        fn(m) { (m.derived_int("bal"), m.derived_int("avail")) },
      )
      let (ae, _ee, (eac, ed, eseen)) = @ontology.define_entity(
        S2Entry::Witness,
        "entry",
        fn(m) {
          (
            m.fact_ref(ea, "acct"),
            m.fact_int("delta"),
            m.fact_int("seen_avail", nullable=true),
          )
        },
      )
      let d_bal = aa.define_derived(
        abal,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="entry",
          group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("acct")]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(ed)),
          filter=None,
        ),
      )
      let d_avail = aa.define_derived(
        aavail,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Sub,
            @ontology.field_expr(abal),
            @ontology.Expr::LitInt(10L),
          ),
        ),
      )
      let b_c = ae.export_birth(
        "c",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ae, eac, @ontology.Expr::LitString("w")),
          @ontology.birth_set(ae, ed, @ontology.Expr::LitInt(20L)),
          @ontology.birth_set(
            ae,
            eseen,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::EntityCol(
                entity="acct",
                row_id_expr=@ontology.Expr::LitString("w"),
                col="avail",
              ),
              @ontology.Expr::LitInt(20L),
            ),
          ),
        ]),
      )
      let mod39 = @ontology.SchemaModule::new(
        "m39",
        entities=[aa.build_spec(derived=[d_bal, d_avail]), ae.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "c1",
              b_c,
              id_expr=@ontology.Expr::LitString("e1"),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "c2",
              b_c,
              id_expr=@ontology.Expr::LitString("e2"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "39_two_hop_transitive_derived_fold_live",
        [mod39],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "acct", [
            [("id", @driver.SqlValue::Text("w"))],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "entry", [
            [
              ("id", @driver.SqlValue::Text("e0")),
              ("acct", @driver.SqlValue::Text("w")),
              ("delta", @driver.SqlValue::Int(100L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let em = s112_row_map(eng.read_table("entry"))
          assert_eq(s112_get_int(em, "e1", "seen_avail"), 110L)
          assert_eq(s112_get_int(em, "e2", "seen_avail"), 130L)
        },
      )
    }

    // 40: 40_inactive_branch_cap0_still_needs_order
    s112_assert_compile_needs_order(
      "40_inactive_branch_cap0_still_needs_order",
      [build_seat_module(false)],
    )

    // 41: 41_same_cause_tied_priority_without_binding_ordinal_rejected
    {
      let (au, _eu, un) = @ontology.define_entity(S2Unit::Witness, "u", fn(m) {
        m.registered_int("n")
      })
      let t_inc = au.export_transition(
        "inc",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            au,
            un,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(un),
              @ontology.Expr::LitInt(1L),
            ),
          ),
        ]),
      )
      let t_dbl = au.export_transition(
        "dbl",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            au,
            un,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Mul,
              @ontology.field_expr(un),
              @ontology.Expr::LitInt(2L),
            ),
          ),
        ]),
      )
      s112_assert_compile_needs_order(
        "41_same_cause_tied_priority_without_binding_ordinal_rejected",
        [
          @ontology.SchemaModule::new("m41", entities=[au.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_action(
                "inc",
                t_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
              @ontology.bind_action(
                "dbl",
                t_dbl,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
            ]),
          ]),
        ],
      )
    }

    // 42: 42_layer_end_gate_blocks_underfunded_settlement
    s112_assert_pg_refused(
      pg,
      "42_layer_end_gate_blocks_underfunded_settlement",
      [build_gate_module(false)],
      "run",
      "UNDERFUNDED_OR_UNKNOWN_PRICE",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("open")),
            ("price", @driver.SqlValue::Int(100L)),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "pay", [
          [
            ("id", @driver.SqlValue::Text("p1")),
            ("order", @driver.SqlValue::Text("o1")),
            ("amt", @driver.SqlValue::Int(60L)),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
    )

    // 43: 43_wide_depth1_70_leaves_dag_accepted (real 70-leaf DAG on PG 18!)
    {
      let (ah, eh, hst) = @ontology.define_entity(S2Hub::Witness, "hub", fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      })
      let ents : Array[@ontology.EntitySpec] = [ah.build_spec()]
      let rules : Array[@ontology.CascadeRuleDecl] = []
      for k = 0; k < 70; k = k + 1 {
        let lname = "leaf_\{k}"
        let (al, _el, lst) = @ontology.define_entity(S2Leaf::Witness, lname, fn(
          m,
        ) {
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ])
        })
        ents.push(al.build_spec())
        let tl = al.export_transition(
          "close_\{lname}",
          from_states=Some(["open"]),
          body=@ontology.patch_stmt([@ontology.patch_state(al, lst, "closed")]),
        )
        rules.push(
          @ontology.bind_transition_on_enter(
            "rule_\{lname}",
            eh,
            cause_state="closed",
            tl,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="l_\{k}"),
          ),
        )
      }
      let th = ah.export_transition(
        "close_hub",
        from_states=Some(["open"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ah, hst, "closed")]),
      )
      let mod43 = @ontology.SchemaModule::new(
        "m43",
        entities=ents,
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_hub",
              th,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
            ),
          ]),
        ],
        cascade_rules=rules,
      )
      s112_run_pg_shuffles(
        pg,
        "43_wide_depth1_70_leaves_dag_accepted",
        [mod43],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "hub", [
            [
              ("id", @driver.SqlValue::Text("h1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
          for k = 0; k < 70; k = k + 1 {
            eng.seed_rows(@kernel.Cap::mint(), "leaf_\{k}", [
              [
                ("id", @driver.SqlValue::Text("l_\{k}")),
                ("state", @driver.SqlValue::Text("open")),
              ],
            ])
          }
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let mut closed_cnt = 0
          for k = 0; k < 70; k = k + 1 {
            let lm = s112_row_map(eng.read_table("leaf_\{k}"))
            if s112_get_str(lm, "l_\{k}", "state") == "closed" {
              closed_cnt = closed_cnt + 1
            }
          }
          assert_eq(closed_cnt, 70)
        },
        shuffles=2,
      )
    }

    // 44-45: Empty/disjoint table rows STILL statically rejected
    s112_assert_compile_needs_order(
      "44_scenario21_empty_table_still_needs_order",
      [build_close_user_module(false, false)],
    )
    s112_assert_compile_needs_order(
      "45_scenario32_disjoint_rows_still_needs_order",
      [build_multi_user_close_module(false)],
    )

    // 46: 46_s37_simultaneous_disjoint_from_states_converges
    s112_run_pg_shuffles(
      pg,
      "46_s37_simultaneous_disjoint_from_states_converges",
      [build_s37_tree_scc_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "ord", [
          [
            ("id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("u0")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "esc", [
          [
            ("id", @driver.SqlValue::Text("e1")),
            ("ord_id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("t1")),
          ],
          [
            ("id", @driver.SqlValue::Text("e2")),
            ("ord_id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("t0")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "sub", [
          [
            ("id", @driver.SqlValue::Text("sub1a")),
            ("esc_id", @driver.SqlValue::Text("e1")),
            ("state", @driver.SqlValue::Text("s0")),
          ],
          [
            ("id", @driver.SqlValue::Text("sub2a")),
            ("esc_id", @driver.SqlValue::Text("e2")),
            ("state", @driver.SqlValue::Text("s0")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        assert_eq(
          s112_get_str(s112_row_map(eng.read_table("ord")), "o1", "state"),
          "u1",
        )
        let em = s112_row_map(eng.read_table("esc"))
        let sm = s112_row_map(eng.read_table("sub"))
        assert_eq(s112_get_str(em, "e1", "state"), "t2")
        assert_eq(s112_get_str(em, "e2", "state"), "t2")
        assert_eq(s112_get_str(sm, "sub1a", "state"), "s2")
        assert_eq(s112_get_str(sm, "sub2a", "state"), "s2")
      },
    )

    // 47: 47_cross_cause_diamond_tied_order_and_ordinal_statically_rejected
    {
      let (au, eu, ust) = @ontology.define_entity(S2User::Witness, "user", fn(
        m,
      ) {
        m.state_col("state", states=["ok", "banned"], initial_states=["ok"])
      })
      let (as_, es, sst) = @ontology.define_entity(S2Slot::Witness, "service", fn(
        m,
      ) {
        m.state_col("state", states=["on", "suspended"], initial_states=["on"])
      })
      let (am, em, mst) = @ontology.define_entity(S2Item::Witness, "member", fn(
        m,
      ) {
        m.state_col("state", states=["in", "removed"], initial_states=["in"])
      })
      let (ao, _eo, (ost, orsn)) = @ontology.define_entity(
        S2Ord::Witness,
        "order",
        fn(m) {
          (
            m.state_col("state", states=["pending", "cancelled"], initial_states=[
              "pending",
            ]),
            m.registered_string("reason", nullable=true),
          )
        },
      )
      let t_ban = au.export_transition(
        "ban",
        valid_from_states=Some(["ok"]),
        body=@ontology.patch_stmt([@ontology.patch_state(au, ust, "banned")]),
      )
      let t_s = as_.export_transition(
        "s",
        valid_from_states=Some(["on"]),
        body=@ontology.patch_stmt([@ontology.patch_state(as_, sst, "suspended")]),
      )
      let t_m = am.export_transition(
        "m",
        valid_from_states=Some(["in"]),
        body=@ontology.patch_stmt([@ontology.patch_state(am, mst, "removed")]),
      )
      let t_cs = ao.export_transition(
        "cs",
        valid_from_states=Some(["pending"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ao, ost, "cancelled"),
          @ontology.patch_set(ao, orsn, @ontology.Expr::LitString("svc")),
        ]),
      )
      let t_cm = ao.export_transition(
        "cm",
        valid_from_states=Some(["pending"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ao, ost, "cancelled"),
          @ontology.patch_set(ao, orsn, @ontology.Expr::LitString("mem")),
        ]),
      )
      s112_assert_compile_needs_order(
        "47_cross_cause_diamond_tied_order_and_ordinal_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m47",
            entities=[
              au.build_spec(),
              as_.build_spec(),
              am.build_spec(),
              ao.build_spec(),
            ],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "ban",
                  t_ban,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "s",
                eu,
                cause_state="banned",
                t_s,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="s"),
              ),
              @ontology.bind_transition_on_enter(
                "m",
                eu,
                cause_state="banned",
                t_m,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="m"),
              ),
              @ontology.bind_transition_on_enter(
                "c_svc",
                es,
                cause_state="suspended",
                t_cs,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
              @ontology.bind_transition_on_enter(
                "c_mem",
                em,
                cause_state="removed",
                t_cm,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
            ],
          ),
        ],
      )
    }

    // 48-49: single cause multi-target promote
    s112_assert_compile_needs_order(
      "48_single_cause_multi_target_derived_clash_empty_rejected",
      [build_waitlist_promote_module(false)],
    )
    s112_run_pg_shuffles(
      pg,
      "49_single_cause_multi_target_derived_clash_ordered_converges",
      [build_waitlist_promote_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "slot", [
          [
            ("id", @driver.SqlValue::Text("s1")),
            ("state", @driver.SqlValue::Text("full")),
            ("cap", @driver.SqlValue::Int(1L)),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "booking", [
          [
            ("id", @driver.SqlValue::Text("b1")),
            ("slot", @driver.SqlValue::Text("s1")),
            ("state", @driver.SqlValue::Text("waitlisted")),
            ("seq", @driver.SqlValue::Int(2L)),
          ],
          [
            ("id", @driver.SqlValue::Text("b2")),
            ("slot", @driver.SqlValue::Text("s1")),
            ("state", @driver.SqlValue::Text("waitlisted")),
            ("seq", @driver.SqlValue::Int(1L)),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let bm = s112_row_map(eng.read_table("booking"))
        assert_eq(s112_get_str(bm, "b1", "state"), "waitlisted")
        assert_eq(s112_get_str(bm, "b2", "state"), "held")
      },
    )

    // 50: 50_distinct_root_params_on_neq_check_statically_rejected
    {
      let (ab, _eb, (_buy, _sel, bst, brsn)) = @ontology.define_entity(
        S2Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_string("buyer"),
            m.fact_string("seller"),
            m.state_col("state", states=["asked", "rejected"], initial_states=[
              "asked",
            ]),
            m.registered_string("reason", nullable=true),
          )
        },
      )
      let tb = ab.export_transition(
        "by_b",
        valid_from_states=Some(["asked"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ab, bst, "rejected"),
          @ontology.patch_set(ab, brsn, @ontology.Expr::LitString("buyer")),
        ]),
      )
      let ts = ab.export_transition(
        "by_s",
        valid_from_states=Some(["asked"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ab, bst, "rejected"),
          @ontology.patch_set(ab, brsn, @ontology.Expr::LitString("seller")),
        ]),
      )
      s112_assert_compile_needs_order(
        "50_distinct_root_params_on_neq_check_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m50",
            entities=[
              ab.build_spec(checks=[
                @ontology.CheckConstraint::NeqCols(
                  name="chk_neq",
                  col_a="buyer",
                  col_b="seller",
                ),
              ]),
            ],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "by_buyer",
                  tb,
                  match_spec=@ontology.MatchSpec::MatchByColEq(
                    target_col="buyer",
                    scalar=@ontology.ScalarRef::ParamScalar("u"),
                    extra_filter=None,
                  ),
                ),
                @ontology.bind_action(
                  "by_seller",
                  ts,
                  match_spec=@ontology.MatchSpec::MatchByColEq(
                    target_col="seller",
                    scalar=@ontology.ScalarRef::ParamScalar("v"),
                    extra_filter=None,
                  ),
                ),
              ]),
            ],
          ),
        ],
      )
    }

    // 51-52: ordered fold leave-and-reenter refused vs still-in-state records both causes
    s112_assert_pg_refused(
      pg,
      "51_ordered_fold_leave_and_reenter_refused_at_fold_position",
      [build_s51_52_module(true)],
      "run",
      "not_pending",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
    )
    s112_run_pg_shuffles(
      pg,
      "52_ordered_fold_same_layer_still_in_state_records_both_causes",
      [build_s51_52_module(false)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, res) {
        let om = s112_row_map(eng.read_table("order"))
        assert_eq(s112_get_str(om, "o", "state"), "cancelled")
        assert_eq(s112_get_str(om, "o", "reason"), "c1")
        assert_eq(
          s112_reached_cause_names(res, "cancel", "order", "o", "cancelled"),
          ["first_cancel", "second_cancel"],
        )
      },
    )

    // 53-54: gate threshold crossing & nullable UNKNOWN fail-closed
    s112_run_pg_shuffles(
      pg,
      "53_same_layer_payment_lifts_derived_sum_across_gate_threshold",
      [build_gate_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("open")),
            ("price", @driver.SqlValue::Int(100L)),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "pay", [
          [
            ("id", @driver.SqlValue::Text("p1")),
            ("order", @driver.SqlValue::Text("o1")),
            ("amt", @driver.SqlValue::Int(60L)),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        assert_eq(
          s112_get_str(s112_row_map(eng.read_table("order")), "o1", "state"),
          "settled",
        )
      },
    )
    s112_assert_pg_refused(
      pg,
      "54_nullable_unknown_layer_end_gate_fails_closed",
      [build_gate_module(false)],
      "run",
      "UNDERFUNDED_OR_UNKNOWN_PRICE",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o1")),
            ("state", @driver.SqlValue::Text("open")),
            ("price", @driver.SqlValue::Null),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "pay", [
          [
            ("id", @driver.SqlValue::Text("p1")),
            ("order", @driver.SqlValue::Text("o1")),
            ("amt", @driver.SqlValue::Int(60L)),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
    )

    // 55: 55_tied_order_and_ordinal_on_disjoint_runtime_rows_statically_rejected
    {
      let (ai, _ei, (_tag, ist, iby)) = @ontology.define_entity(
        S2Item::Witness,
        "item",
        fn(m) {
          (
            m.fact_string("tag"),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open",
            ]),
            m.registered_string("by", nullable=true),
          )
        },
      )
      let ta = ai.export_transition(
        "cA",
        valid_from_states=Some(["open"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ai, ist, "closed"),
          @ontology.patch_set(ai, iby, @ontology.Expr::LitString("A")),
        ]),
      )
      let tb = ai.export_transition(
        "cB",
        valid_from_states=Some(["open"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ai, ist, "closed"),
          @ontology.patch_set(ai, iby, @ontology.Expr::LitString("B")),
        ]),
      )
      s112_assert_compile_needs_order(
        "55_tied_order_and_ordinal_on_disjoint_runtime_rows_statically_rejected",
        [
          @ontology.SchemaModule::new("m55", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_action(
                "close_tag_A",
                ta,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="tag",
                  scalar=@ontology.ScalarRef::ConstScalar("A"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
              @ontology.bind_action(
                "close_tag_B",
                tb,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="tag",
                  scalar=@ontology.ScalarRef::ConstScalar("B"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(0L)),
                binding_ordinal=0,
              ),
            ]),
          ]),
        ],
      )
    }

    // 56: 56_derived_column_cycle_statically_rejected
    {
      let (aa, _ea, (da, db)) = @ontology.define_entity(
        S2Acct::Witness,
        "acct",
        fn(m) { (m.derived_int("a"), m.derived_int("b")) },
      )
      let def_a = aa.define_derived(
        da,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(db),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      )
      let def_b = aa.define_derived(
        db,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(da),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      )
      s112_assert_compile_rejected(
        "56_derived_column_cycle_statically_rejected",
        [
          @ontology.SchemaModule::new("m56", entities=[
            aa.build_spec(derived=[def_a, def_b]),
          ]),
        ],
      )
    }

    // 57: 57_born_in_cascade_cycle_statically_rejected
    {
      let (at, et, tst) = @ontology.define_entity(S2Ticket::Witness, "ticket", fn(
        m,
      ) {
        m.state_col("state", states=["open"], initial_states=["open"])
      })
      let bt = at.export_birth(
        "spawn",
        body=@ontology.patch_stmt([@ontology.birth_state(at, tst, "open")]),
      )
      s112_assert_compile_rejected(
        "57_born_in_cascade_cycle_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m57",
            entities=[at.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_birth_action(
                  "seed",
                  bt,
                  id_expr=@ontology.Expr::LitString("t0"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_birth_on_enter(
                "spawn_next",
                et,
                cause_state="open",
                bt,
                id_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::CausePk,
                  @ontology.Expr::LitString("_c"),
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 58: 58_reentrant_state_in_cascade_scc_statically_rejected
    {
      let (ao, eo, ost) = @ontology.define_entity(S2Ord::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["idle", "review", "hold"], initial_states=[
          "idle",
        ])
      })
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S2Esc::Witness,
        "escrow",
        fn(m) {
          (
            m.fact_ref(eo, "order"),
            m.state_col("state", states=["idle", "checking"], initial_states=[
              "idle",
            ]),
          )
        },
      )
      let t_park = ao.export_transition(
        "park",
        from_states=Some(["review"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "hold")]),
      )
      let t_rev = ao.export_transition(
        "to_rev",
        from_states=Some(["idle", "hold"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "review")]),
      )
      let t_chk = ae.export_transition(
        "to_chk",
        from_states=Some(["idle"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "checking")]),
      )
      s112_assert_compile_rejected(
        "58_reentrant_state_in_cascade_scc_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m58",
            entities=[ao.build_spec(), ae.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "park",
                  t_park,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "o_to_e",
                eo,
                cause_state="review",
                t_chk,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="order",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
              @ontology.bind_transition_on_enter(
                "e_to_o",
                ee,
                cause_state="checking",
                t_rev,
                match_spec=@ontology.MatchSpec::MatchUpFk(
                  fk_col="order",
                  parent_ref_col="id",
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 59: 59_unequal_depth_reentry_into_nontrivial_scc_collision_rejected
    {
      let (ao, eo, ost) = @ontology.define_entity(S2Ord::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
      })
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S2Esc::Witness,
        "escrow",
        fn(m) {
          (
            m.fact_ref(eo, "ord_id"),
            m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
          )
        },
      )
      let (al, _el, lwho) = @ontology.define_entity(
        S2Ledger::Witness,
        "ledger",
        fn(m) { m.registered_string("who") },
      )
      let t_os1 = ao.export_shared_transition(
        "ord_s1",
        from_states=Some(["s0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "s1")]),
      )
      let t_es1 = ae.export_shared_transition(
        "esc_s1",
        from_states=Some(["s0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "s1")]),
      )
      let ents59 : Array[@ontology.EntitySpec] = [
        ao.build_spec(),
        ae.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_esc_ord",
            cols=ReadOnlyArray::from_array(["ord_id"]),
          ),
        ]),
        al.build_spec(),
      ]
      let rules59 : Array[@ontology.CascadeRuleDecl] = [
        @ontology.bind_shared_transition_on_enter(
          "ord_to_esc",
          eo,
          cause_state="s1",
          t_es1,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="ord_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
        @ontology.bind_shared_transition_on_enter(
          "esc_to_ord",
          ee,
          cause_state="s1",
          t_os1,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="ord_id",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "esc_write_ledger",
          ee,
          cause_state="s1",
          al.export_transition(
            "w_esc",
            body=@ontology.patch_stmt([
              @ontology.patch_set(al, lwho, @ontology.Expr::LitString("esc")),
            ]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="L1"),
        ),
      ]
      let (ad1, ed1, d1st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "d1",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ad2, ed2, d2st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "d2",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ad3, ed3, d3st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "d3",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ad4, ed4, d4st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "d4",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ax1, ex1, x1st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "x1",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ax2, ex2, x2st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "x2",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ax3, ex3, x3st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "x3",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ax4, ex4, x4st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "x4",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      let (ax5, ex5, x5st) = @ontology.define_entity(
        S2ChainNode::Witness,
        "x5",
        fn(m) {
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
        },
      )
      for
        sp in [
          ad1.build_spec(),
          ad2.build_spec(),
          ad3.build_spec(),
          ad4.build_spec(),
          ax1.build_spec(),
          ax2.build_spec(),
          ax3.build_spec(),
          ax4.build_spec(),
          ax5.build_spec(),
        ] {
        ents59.push(sp)
      }
      rules59.push(
        @ontology.bind_transition_on_enter(
          "d1_d2",
          ed1,
          cause_state="s1",
          ad2.export_transition(
            "d2s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ad2, d2st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="d2"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "d2_d3",
          ed2,
          cause_state="s1",
          ad3.export_transition(
            "d3s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ad3, d3st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="d3"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "d3_d4",
          ed3,
          cause_state="s1",
          ad4.export_transition(
            "d4s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ad4, d4st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="d4"),
        ),
      )
      rules59.push(
        @ontology.bind_shared_transition_on_enter(
          "d4_reenter_ord",
          ed4,
          cause_state="s1",
          t_os1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "x1_x2",
          ex1,
          cause_state="s1",
          ax2.export_transition(
            "x2s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ax2, x2st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="x2"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "x2_x3",
          ex2,
          cause_state="s1",
          ax3.export_transition(
            "x3s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ax3, x3st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="x3"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "x3_x4",
          ex3,
          cause_state="s1",
          ax4.export_transition(
            "x4s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ax4, x4st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="x4"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "x4_x5",
          ex4,
          cause_state="s1",
          ax5.export_transition(
            "x5s1",
            from_states=Some(["s0"]),
            body=@ontology.patch_stmt([@ontology.patch_state(ax5, x5st, "s1")]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="x5"),
        ),
      )
      rules59.push(
        @ontology.bind_transition_on_enter(
          "x5_write_ledger",
          ex5,
          cause_state="s1",
          al.export_transition(
            "w_x5",
            body=@ontology.patch_stmt([
              @ontology.patch_set(al, lwho, @ontology.Expr::LitString("x5")),
            ]),
          ),
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="L1"),
        ),
      )
      s112_assert_compile_needs_order(
        "59_unequal_depth_reentry_into_nontrivial_scc_collision_rejected",
        [
          @ontology.SchemaModule::new(
            "m59",
            entities=ents59,
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_shared_action(
                  "fast",
                  t_os1,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
                ),
                @ontology.bind_action(
                  "slow",
                  ad1.export_transition(
                    "d1s1",
                    from_states=Some(["s0"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(ad1, d1st, "s1"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
                ),
                @ontology.bind_action(
                  "par",
                  ax1.export_transition(
                    "x1s1",
                    from_states=Some(["s0"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(ax1, x1st, "s1"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
                ),
              ]),
            ],
            cascade_rules=rules59,
          ),
        ],
      )
    }

    // 60, 63, 64: 1:1 unique-FK SCC re-entered with many / cross-layer overlap / same-layer multi-node
    {
      let (ah, eh, hst) = @ontology.define_entity(S2Hub::Witness, "hub", fn(m) {
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
      })
      let (ab, eb, bst) = @ontology.define_entity(S2Batch::Witness, "batch", fn(
        m,
      ) {
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
      })
      let (ar, er, rst) = @ontology.define_entity(S2Relay::Witness, "relay", fn(
        m,
      ) {
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
      })
      let (ap, ep, (_ph, _pb, pst)) = @ontology.define_entity(
        S2Profile::Witness,
        "profile",
        fn(m) {
          (
            m.fact_ref(eh, "hub_id"),
            m.fact_string("batch_id"),
            m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
          )
        },
      )
      let (ad, _ed, (_db, _ds, dst, dside)) = @ontology.define_entity(
        S2Deal::Witness,
        "deal",
        fn(m) {
          (
            m.fact_string("buyer"),
            m.fact_string("seller"),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open",
            ]),
            m.registered_string("side"),
          )
        },
      )
      let t_h = ah.export_shared_transition(
        "hub_s1",
        from_states=Some(["s0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ah, hst, "s1")]),
      )
      let t_p = ap.export_shared_transition(
        "prof_s1",
        from_states=Some(["s0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ap, pst, "s1")]),
      )
      let t_db = ad.export_transition(
        "db",
        from_states=Some(["open"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ad, dst, "closed"),
          @ontology.patch_set(ad, dside, @ontology.Expr::LitString("buyer")),
        ]),
      )
      let t_ds = ad.export_transition(
        "ds",
        from_states=Some(["open"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ad, dst, "closed"),
          @ontology.patch_set(ad, dside, @ontology.Expr::LitString("seller")),
        ]),
      )
      let base_ents = [
        ah.build_spec(),
        ab.build_spec(),
        ar.build_spec(),
        ap.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_prof_hub",
            cols=ReadOnlyArray::from_array(["hub_id"]),
          ),
        ]),
        ad.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="chk_deal_neq",
            col_a="buyer",
            col_b="seller",
          ),
        ]),
      ]
      let base_rules = [
        @ontology.bind_shared_transition_on_enter(
          "hub_to_prof",
          eh,
          cause_state="s1",
          t_p,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="hub_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
        @ontology.bind_shared_transition_on_enter(
          "prof_to_hub",
          ep,
          cause_state="s1",
          t_h,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="hub_id",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "hub_buyer",
          eh,
          cause_state="s1",
          t_db,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="buyer",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
        @ontology.bind_transition_on_enter(
          "hub_seller",
          eh,
          cause_state="s1",
          t_ds,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="seller",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ]
      // 60
      let r60 = base_rules.copy()
      r60.push(
        @ontology.bind_shared_transition_on_enter(
          "batch_fan_profs",
          eb,
          cause_state="s1",
          t_p,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="batch_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      )
      s112_assert_compile_needs_order(
        "60_unique_fk_scc_many_reentry_breaks_single_scalar_check_rejected",
        [
          @ontology.SchemaModule::new(
            "m60",
            entities=base_ents,
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_shared_action(
                  "touch_one_hub",
                  t_h,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="h0"),
                ),
                @ontology.bind_action(
                  "fire_batch",
                  ab.export_transition(
                    "fb",
                    from_states=Some(["s0"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(ab, bst, "s1"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
                ),
              ]),
            ],
            cascade_rules=r60,
          ),
        ],
      )
      // 63
      let r63 = base_rules.copy()
      r63.push(
        @ontology.bind_shared_transition_on_enter(
          "relay_enter_hub",
          er,
          cause_state="s1",
          t_h,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="h2"),
        ),
      )
      s112_assert_compile_needs_order(
        "63_cross_layer_overlapping_entry_into_1to1_scc_upgrades_many_rejected",
        [
          @ontology.SchemaModule::new(
            "m63",
            entities=base_ents,
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_shared_action(
                  "enter_p1",
                  t_p,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
                ),
                @ontology.bind_action(
                  "start_relay",
                  ar.export_transition(
                    "sr",
                    from_states=Some(["s0"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(ar, rst, "s1"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
                ),
              ]),
            ],
            cascade_rules=r63,
          ),
        ],
      )
      // 64
      s112_assert_compile_needs_order(
        "64_same_layer_multi_node_entry_into_1to1_scc_upgrades_many_rejected",
        [
          @ontology.SchemaModule::new(
            "m64",
            entities=base_ents,
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_shared_action(
                  "act_hub_h1",
                  t_h,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
                ),
                @ontology.bind_shared_action(
                  "act_prof_p2",
                  t_p,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="p2"),
                ),
              ]),
            ],
            cascade_rules=base_rules,
          ),
        ],
      )
      // Boundary assertion 1: single-fiber entry into 1:1 SCC converges cleanly on PG 18!
      let mod64_single = @ontology.SchemaModule::new(
        "m64_single",
        entities=base_ents,
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "act_hub_h1",
              t_h,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
            ),
          ]),
        ],
        cascade_rules=base_rules,
      )
      s112_run_pg_shuffles(
        pg,
        "64_boundary_single_fiber_converges",
        [mod64_single],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "hub", [
            [
              ("id", @driver.SqlValue::Text("h1")),
              ("state", @driver.SqlValue::Text("s0")),
            ],
            [
              ("id", @driver.SqlValue::Text("h2")),
              ("state", @driver.SqlValue::Text("s0")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "profile", [
            [
              ("id", @driver.SqlValue::Text("p1")),
              ("hub_id", @driver.SqlValue::Text("h1")),
              ("batch_id", @driver.SqlValue::Text("x")),
              ("state", @driver.SqlValue::Text("s0")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "deal", [
            [
              ("id", @driver.SqlValue::Text("d1")),
              ("buyer", @driver.SqlValue::Text("h1")),
              ("seller", @driver.SqlValue::Text("h2")),
              ("state", @driver.SqlValue::Text("open")),
              ("side", @driver.SqlValue::Text("")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("deal")), "d1", "side"),
            "buyer",
          )
        },
        shuffles=2,
      )
    }

    // 61: 61_ordered_fold_rechecks_from_states_against_cur
    {
      let (ao, _eo, ost) = @ontology.define_entity(S2Ord::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["pending", "paid", "cancelled"], initial_states=[
          "pending",
        ])
      })
      let tp = ao.export_transition(
        "pay_ord",
        from_states=Some(["pending"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "paid")]),
      )
      let tc = ao.export_transition(
        "cancel_ord",
        from_states=Some(["pending"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "cancelled")]),
      )
      let mod61 = @ontology.SchemaModule::new(
        "m61",
        entities=[ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "pay_ord",
              tp,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "cancel_ord",
              tc,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "61_ordered_fold_rechecks_from_states_against_cur",
        [mod61],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("order")), "o1", "state"),
            "paid",
          )
        },
      )
    }

    // 62: 62_target_col_order_evaluates_derived_column_and_checked_extra_filter
    {
      let (as_, es, (sst, _scap, staken)) = @ontology.define_entity(
        S2Slot::Witness,
        "slot",
        fn(m) {
          (
            m.state_col("state", states=["full", "released"], initial_states=[
              "full",
            ]),
            m.fact_int("cap"),
            m.derived_int("taken"),
          )
        },
      )
      let (ab, _eb, (_bsl, bst, bbase, bvip, belig, beff)) = @ontology.define_entity(
        S2Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot"),
            m.state_col("state", states=["waitlisted", "held"], initial_states=[
              "waitlisted",
            ]),
            m.fact_int("base_seq"),
            m.fact_int("vip_discount"),
            m.fact_bool("eligible"),
            m.derived_int("eff_prio"),
          )
        },
      )
      let d_taken = as_.define_derived(
        staken,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="booking",
          group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot")]),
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
      let d_eff = ab.define_derived(
        beff,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Sub,
            @ontology.field_expr(bbase),
            @ontology.field_expr(bvip),
          ),
        ),
      )
      let t_rel = as_.export_transition(
        "rel",
        from_states=Some(["full"]),
        body=@ontology.patch_stmt([@ontology.patch_state(as_, sst, "released")]),
      )
      let t_prom = ab.export_transition(
        "prom",
        from_states=Some(["waitlisted"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.Expr::CausePk,
              col="taken",
            ),
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.Expr::CausePk,
              col="cap",
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod62 = @ontology.SchemaModule::new(
        "m62",
        entities=[
          as_.build_spec(derived=[d_taken]),
          ab.build_spec(derived=[d_eff]),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "release_slot",
              t_rel,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "promote_by_derived_prio",
            es,
            cause_state="released",
            t_prom,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="slot",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=Some(@ontology.field_expr(belig)),
            ),
            order=Some(@ontology.OrderSpec::TargetColOrder(col="eff_prio")),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "62_target_col_order_evaluates_derived_column_and_checked_extra_filter",
        [mod62],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("full")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "booking", [
            [
              ("id", @driver.SqlValue::Text("b1")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("waitlisted")),
              ("base_seq", @driver.SqlValue::Int(20L)),
              ("vip_discount", @driver.SqlValue::Int(0L)),
              ("eligible", @driver.SqlValue::Bool(true)),
            ],
            [
              ("id", @driver.SqlValue::Text("b2")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("waitlisted")),
              ("base_seq", @driver.SqlValue::Int(100L)),
              ("vip_discount", @driver.SqlValue::Int(95L)),
              ("eligible", @driver.SqlValue::Bool(true)),
            ],
            [
              ("id", @driver.SqlValue::Text("b3")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("waitlisted")),
              ("base_seq", @driver.SqlValue::Int(1L)),
              ("vip_discount", @driver.SqlValue::Int(0L)),
              ("eligible", @driver.SqlValue::Bool(false)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let bm = s112_row_map(eng.read_table("booking"))
          assert_eq(s112_get_str(bm, "b1", "state"), "waitlisted")
          assert_eq(s112_get_str(bm, "b2", "state"), "held")
          assert_eq(s112_get_str(bm, "b3", "state"), "waitlisted")
        },
      )
    }

    // 65: 65_same_sig_multi_target_with_derived_clash_statically_rejected
    {
      let (as_, es, (sst, _scap, staken)) = @ontology.define_entity(
        S2Slot::Witness,
        "slot",
        fn(m) {
          (
            m.state_col("state", states=["full", "released"], initial_states=[
              "full",
            ]),
            m.fact_int("cap"),
            m.derived_int("taken"),
          )
        },
      )
      let (ab, _eb, (bsl, bst)) = @ontology.define_entity(
        S2Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot"),
            m.state_col("state", states=["waitlisted", "held"], initial_states=[
              "waitlisted",
            ]),
          )
        },
      )
      let d_taken = as_.define_derived(
        staken,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="booking",
          group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot")]),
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
      let t_prom = ab.export_shared_transition(
        "promote_cert",
        from_states=Some(["waitlisted"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.field_expr(bsl),
              col="taken",
            ),
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.field_expr(bsl),
              col="cap",
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      s112_assert_compile_needs_order(
        "65_same_sig_multi_target_with_derived_clash_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m65",
            entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "release",
                  as_.export_transition(
                    "rel",
                    from_states=Some(["full"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(as_, sst, "released"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_shared_transition_on_enter(
                "promote_no_order",
                es,
                cause_state="released",
                t_prom,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="slot",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 66: 66_unrelated_row_fold_does_not_flip_non_colliding_row_s0_read
    {
      let (ao, _eo, (_ogrp, opar, ost)) = @ontology.define_entity(
        S2Ord::Witness,
        "order",
        fn(m) {
          (
            m.fact_string("grp"),
            m.fact_string("parent", nullable=true),
            m.state_col("state", states=["open", "closed", "flagged"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let t_close = ao.export_transition(
        "close_if_par",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.field_expr(opar),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="order",
                row_id_expr=@ontology.field_expr(opar),
                col="state",
              ),
              @ontology.Expr::LitString("open"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "closed"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let t_flag = ao.export_transition(
        "flag_o999",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "flagged")]),
      )
      let mod66 = @ontology.SchemaModule::new(
        "m66",
        entities=[ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_g1",
              t_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ConstScalar("G1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "flag_o999",
              t_flag,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o999"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "66_unrelated_row_fold_does_not_flip_non_colliding_row_s0_read",
        [mod66],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o2")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o999")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let om = s112_row_map(eng.read_table("order"))
          assert_eq(s112_get_str(om, "o1", "state"), "closed")
          assert_eq(s112_get_str(om, "o2", "state"), "closed")
          assert_eq(s112_get_str(om, "o999", "state"), "flagged")
        },
      )
    }

    // 67: 67_multi_dest_unrestricted_predecessor_reentrant_scc_rejected
    {
      let (ai, ei, ist) = @ontology.define_entity(S2Item::Witness, "item", fn(
        m,
      ) {
        m.state_col("state", states=["idle", "review", "hold"], initial_states=[
          "idle",
        ])
      })
      let t_rh = ai.export_transition(
        "to_rh",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(ist),
            @ontology.Expr::LitString("review"),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ai, ist, "hold"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(ai, ist, "review"),
          ]),
        ),
      )
      s112_assert_compile_rejected(
        "67_multi_dest_unrestricted_predecessor_reentrant_scc_rejected",
        [
          @ontology.SchemaModule::new(
            "m67",
            entities=[ai.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "enter_rev",
                  t_rh,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "rev_to_hold",
                ei,
                cause_state="review",
                t_rh,
                match_spec=@ontology.MatchSpec::MatchSelf,
              ),
              @ontology.bind_transition_on_enter(
                "hold_to_rev",
                ei,
                cause_state="hold",
                t_rh,
                match_spec=@ontology.MatchSpec::MatchSelf,
              ),
            ],
          ),
        ],
      )
    }

    // 68: 68_deferred_mutable_unique_intermediate_duplicate_needs_order
    {
      let (as_, es, (sst, _scap, staken)) = @ontology.define_entity(
        S2Slot::Witness,
        "slot",
        fn(m) {
          (
            m.state_col("state", states=["full", "released"], initial_states=[
              "full",
            ]),
            m.fact_int("cap"),
            m.derived_int("taken"),
          )
        },
      )
      let (ab, _eb, (buq, bst)) = @ontology.define_entity(
        S2Booking::Witness,
        "booking",
        fn(m) {
          (
            m.registered_string("slot_uq"),
            m.state_col("state", states=["waitlisted", "held"], initial_states=[
              "waitlisted",
            ]),
          )
        },
      )
      let d_taken = as_.define_derived(
        staken,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="booking",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("slot_uq"),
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
      s112_assert_compile_needs_order(
        "68_deferred_mutable_unique_intermediate_duplicate_needs_order",
        [
          @ontology.SchemaModule::new(
            "m68",
            entities=[
              as_.build_spec(derived=[d_taken]),
              ab.build_spec(uniques=[
                @ontology.UniqueConstraint::UniqueCols(
                  name="uq_slot_mut",
                  cols=ReadOnlyArray::from_array(["slot_uq"]),
                ),
              ]),
            ],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "move_b2",
                  ab.export_transition(
                    "mv",
                    body=@ontology.patch_stmt([
                      @ontology.patch_set(
                        ab,
                        buq,
                        @ontology.Expr::LitString("s1"),
                      ),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
                ),
                @ontology.bind_action(
                  "rel_s1",
                  as_.export_transition(
                    "rel",
                    from_states=Some(["full"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(as_, sst, "released"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "promote_def_uq",
                es,
                cause_state="released",
                ab.export_transition(
                  "pr",
                  from_states=Some(["waitlisted"]),
                  body=@ontology.TransitionStmt::Branch(
                    cond=@ontology.Expr::Binary(
                      @ontology.BinaryOp::Lt,
                      @ontology.Expr::EntityCol(
                        entity="slot",
                        row_id_expr=@ontology.Expr::CausePk,
                        col="taken",
                      ),
                      @ontology.Expr::EntityCol(
                        entity="slot",
                        row_id_expr=@ontology.Expr::CausePk,
                        col="cap",
                      ),
                    ),
                    then_branch=@ontology.patch_stmt([
                      @ontology.patch_state(ab, bst, "held"),
                    ]),
                    else_branch=@ontology.TransitionStmt::Skip,
                  ),
                ),
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="slot_uq",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 69: 69_same_row_batch_setter_sorts_by_payload_index_deterministically
    {
      let (au, _eu, uval) = @ontology.define_entity(S2Unit::Witness, "u", fn(
        m,
      ) {
        m.registered_int("val")
      })
      let t_set = au.export_transition(
        "set_val",
        body=@ontology.patch_stmt([
          @ontology.patch_set(au, uval, @ontology.Expr::ArgField("v")),
        ]),
      )
      let mod69 = @ontology.SchemaModule::new(
        "m69",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "set_val_batch",
              t_set,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              is_batch=true,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "69_same_row_batch_setter_sorts_by_payload_index_deterministically",
        [mod69],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("val", @driver.SqlValue::Int(0L)),
            ],
          ])
        },
        fn(seed) {
          @engine.DispatchInput::new(
            batch_items=Map([
              (
                "set_val_batch",
                [
                  Map([("v", @driver.SqlValue::Int(101L))]),
                  Map([("v", @driver.SqlValue::Int(102L))]),
                ],
              ),
            ]),
            shuffle_seed=Some(seed),
          )
        },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("u")), "u", "val"),
            102L,
          )
        },
      )
    }

    // 70: 70_derived_clash_disjoint_group_g2_does_not_corrupt_g1_s0
    {
      let (ag, eg, gn) = @ontology.define_entity(S2Group::Witness, "group", fn(
        m,
      ) {
        m.derived_int("n_open")
      })
      let (ao, _eo, (_og, opar, ost)) = @ontology.define_entity(
        S2Ord::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(eg, "grp"),
            m.fact_string("parent", nullable=true),
            m.state_col("state", states=["open", "closed", "flagged"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let d_n = ag.define_derived(
        gn,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="order",
          group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("grp")]),
          agg=@ontology.AggOp::Count,
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(ost),
              @ontology.Expr::LitString("open"),
            ),
          ),
        ),
      )
      let t_c = ao.export_transition(
        "close_g1",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.field_expr(opar),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="order",
                row_id_expr=@ontology.field_expr(opar),
                col="state",
              ),
              @ontology.Expr::LitString("open"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "closed"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let t_f = ao.export_transition(
        "flag_999",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.Expr::LitString("G2"),
              col="n_open",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "flagged"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod70 = @ontology.SchemaModule::new(
        "m70",
        entities=[ag.build_spec(derived=[d_n]), ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_g1",
              t_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ConstScalar("G1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "flag_999",
              t_f,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o999"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "70_derived_clash_disjoint_group_g2_does_not_corrupt_g1_s0",
        [mod70],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "group", [
            [("id", @driver.SqlValue::Text("G1"))],
            [("id", @driver.SqlValue::Text("G2"))],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o2")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o999")),
              ("grp", @driver.SqlValue::Text("G2")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let om = s112_row_map(eng.read_table("order"))
          assert_eq(s112_get_str(om, "o1", "state"), "closed")
          assert_eq(s112_get_str(om, "o2", "state"), "closed")
          assert_eq(s112_get_str(om, "o999", "state"), "flagged")
        },
      )
    }

    // 71: 71_checked_derived_dep_on_grouping_fk_prevents_overbooking
    {
      let (as_, _es, (_scap, staken)) = @ontology.define_entity(
        S2Slot::Witness,
        "slot",
        fn(m) { (m.fact_int("cap"), m.derived_int("taken")) },
      )
      let (ab, _eb, (bsl, bst)) = @ontology.define_entity(
        S2Booking::Witness,
        "booking",
        fn(m) {
          (
            m.registered_string("slot"),
            m.state_col("state", states=["waitlisted", "held"], initial_states=[
              "waitlisted",
            ]),
          )
        },
      )
      let d_taken = as_.define_derived(
        staken,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="booking",
          group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot")]),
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
      let t_mv = ab.export_transition(
        "mv",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ab, bsl, @ontology.Expr::LitString("s1")),
        ]),
      )
      let t_pr = ab.export_transition(
        "pr",
        from_states=Some(["waitlisted"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.Expr::LitString("s1"),
              col="taken",
            ),
            @ontology.Expr::EntityCol(
              entity="slot",
              row_id_expr=@ontology.Expr::LitString("s1"),
              col="cap",
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod71 = @ontology.SchemaModule::new(
        "m71",
        entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "move_held",
              t_mv,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_moved"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "promote_wait",
              t_pr,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_wait"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "71_checked_derived_dep_on_grouping_fk_prevents_overbooking",
        [mod71],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("s1")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
            [
              ("id", @driver.SqlValue::Text("s2")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "booking", [
            [
              ("id", @driver.SqlValue::Text("b_moved")),
              ("slot", @driver.SqlValue::Text("s2")),
              ("state", @driver.SqlValue::Text("held")),
            ],
            [
              ("id", @driver.SqlValue::Text("b_wait")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("waitlisted")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let sm = s112_row_map(eng.read_table("slot"))
          let bm = s112_row_map(eng.read_table("booking"))
          assert_eq(s112_get_int(sm, "s1", "taken"), 1L)
          assert_eq(s112_get_str(bm, "b_moved", "slot"), "s1")
          assert_eq(s112_get_str(bm, "b_wait", "state"), "waitlisted")
        },
      )
    }

    // 72: 72_batch_schema_flag_rejects_unordered_even_on_zero_items
    s112_assert_compile_needs_order(
      "72_batch_schema_flag_rejects_unordered_even_on_zero_items",
      [build_seat_module(false)],
    )

    // 73: 73_stateless_born_trigger_cascades_to_audit_note
    {
      let (ai, ei, icost) = @ontology.define_entity(
        S2Invoice::Witness,
        "invoice",
        fn(m) { m.fact_int("cost") },
      )
      let (aa, _ea, (ainv, aamt)) = @ontology.define_entity(
        S2Audit::Witness,
        "audit_note",
        fn(m) { (m.fact_ref(ei, "invoice_id"), m.fact_int("amount")) },
      )
      let b_inv = ai.export_birth(
        "create_inv",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ai, icost, @ontology.Expr::LitInt(250L)),
        ]),
      )
      let b_aud = aa.export_birth(
        "create_aud",
        body=@ontology.patch_stmt([
          @ontology.birth_set(aa, ainv, @ontology.Expr::CausePk),
          @ontology.birth_set(
            aa,
            aamt,
            @ontology.Expr::CauseCol(entity="invoice", col="cost"),
          ),
        ]),
      )
      let mod73 = @ontology.SchemaModule::new(
        "m73",
        entities=[ai.build_spec(), aa.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "create_inv",
              b_inv,
              id_expr=@ontology.Expr::LitString("inv_1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_birth_on_born(
            "on_inv_born",
            ei,
            b_aud,
            id_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::LitString("note_"),
              @ontology.Expr::CausePk,
            ),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "73_stateless_born_trigger_cascades_to_audit_note",
        [mod73],
        "run",
        fn(_eng) { () },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let am = s112_row_map(eng.read_table("audit_note"))
          assert_eq(s112_get_str(am, "note_inv_1", "invoice_id"), "inv_1")
          assert_eq(s112_get_int(am, "note_inv_1", "amount"), 250L)
        },
      )
    }

    // 74: 74_pure_birth_existing_pk_refused_without_overwriting_facts
    let (ai, _ei, icost) = @ontology.define_entity(
      S2Invoice::Witness,
      "invoice",
      fn(m) { m.fact_int("cost") },
    )
    let b_inv = ai.export_birth(
      "dup_create",
      body=@ontology.patch_stmt([
        @ontology.birth_set(ai, icost, @ontology.Expr::LitInt(25L)),
      ]),
    )
    let mod74 = @ontology.SchemaModule::new("m74", entities=[ai.build_spec()], interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_birth_action(
          "dup",
          b_inv,
          id_expr=@ontology.Expr::LitString("i1"),
        ),
      ]),
    ])
    s112_assert_pg_refused(
      pg,
      "74_pure_birth_existing_pk_refused_without_overwriting_facts",
      [mod74],
      "run",
      "DUPLICATE_PRIMARY_KEY:invoice",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "invoice", [
          [
            ("id", @driver.SqlValue::Text("i1")),
            ("cost", @driver.SqlValue::Int(50L)),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
    )
    // Verify immutable fact cost=50 was NOT overwritten in PostgreSQL!
    let rows74 = pg.query(
      "SELECT \"cost\" FROM \"invoice\" WHERE \"id\" = 'i1'",
      [],
    )
    assert_eq(rows74[0].get("cost"), Some(@driver.SqlValue::Int(50L)))
  })
}
