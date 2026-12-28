///|
// Authoritative Stratified Folding Scenarios 76..112 on real PostgreSQL 18 (native + js),
// plus real concurrent 40001 serialization_failure bounded retry verification.
enum S3Order {
  Witness
}

///|
enum S3Receipt {
  Witness
}

///|
enum S3Refund {
  Witness
}

///|
enum S3Slot {
  Witness
}

///|
enum S3Booking {
  Witness
}

///|
enum S3Batch {
  Witness
}

///|
enum S3Parent {
  Witness
}

///|
enum S3Child {
  Witness
}

///|
enum S3User {
  Witness
}

///|
enum S3Deal {
  Witness
}

///|
enum S3Wallet {
  Witness
}

///|
enum S3Escrow {
  Witness
}

///|
enum S3Group {
  Witness
}

///|
enum S3Item {
  Witness
}

///|
enum S3Node {
  Witness
}

///|
enum S3Emp {
  Witness
}

///|
enum S3Invoice {
  Witness
}

///|
enum S3Box {
  Witness
}

///|
enum S3Cart {
  Witness
}

///|
enum S3Line {
  Witness
}

///|
enum S3Pay {
  Witness
}

///|
enum S3Audit {
  Witness
}

///|
async test "stratified_112: scenarios 76..112 on real PG 18 (native + js)" {
  @driver.with_isolated_pg_db("s112_76_112", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // 76: 76_permuted_receipts_ordered_by_cause_col_order_invariant (+ ArgOrder check)
    {
      let (ao, eo, (ost, oref)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.state_col("state", states=["paid", "refunding"], initial_states=[
              "paid",
            ]),
            m.derived_int("refunded_sum"),
          )
        },
      )
      let (ar, er, (_ro, rst, _rseq, _ramt)) = @ontology.define_entity(
        S3Receipt::Witness,
        "receipt",
        fn(m) {
          (
            m.fact_ref(eo, "order_id"),
            m.state_col("state", states=["settled", "refund_queued"], initial_states=[
              "settled",
            ]),
            m.fact_int("paid_seq"),
            m.fact_int("paid_amt"),
          )
        },
      )
      let (arf, _erf, (rfo, rfa)) = @ontology.define_entity(
        S3Refund::Witness,
        "refund",
        fn(m) { (m.fact_ref(eo, "order_id"), m.fact_int("amt")) },
      )
      let d_ref = ao.define_derived(
        oref,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="refund",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("order_id"),
          ]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(rfa)),
          filter=None,
        ),
      )
      let rem_expr = @ontology.Expr::Binary(
        @ontology.BinaryOp::Sub,
        @ontology.Expr::LitInt(100L),
        @ontology.Expr::EntityCol(
          entity="order",
          row_id_expr=@ontology.Expr::CauseCol(entity="receipt", col="order_id"),
          col="refunded_sum",
        ),
      )
      let b_alloc = arf.export_birth(
        "alloc_by_cause",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            rem_expr,
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(
              arf,
              rfo,
              @ontology.Expr::CauseCol(entity="receipt", col="order_id"),
            ),
            @ontology.birth_set(
              arf,
              rfa,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Min,
                @ontology.Expr::CauseCol(entity="receipt", col="paid_amt"),
                rem_expr,
              ),
            ),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod76 = @ontology.SchemaModule::new(
        "m76",
        entities=[
          ao.build_spec(derived=[d_ref]),
          ar.build_spec(),
          arf.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "start_refund",
              ao.export_transition(
                "sr",
                from_states=Some(["paid"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(ao, ost, "refunding"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "queue_receipts",
            eo,
            cause_state="refunding",
            ar.export_transition(
              "qr",
              from_states=Some(["settled"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ar, rst, "refund_queued"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="order_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_birth_on_enter(
            "alloc_by_cause_paid_seq",
            er,
            cause_state="refund_queued",
            b_alloc,
            id_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::LitString("rf_"),
              @ontology.Expr::CausePk,
            ),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="paid_seq")),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "76_permuted_receipts_ordered_by_cause_col_order_invariant",
        [mod76],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("paid")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "receipt", [
            [
              ("id", @driver.SqlValue::Text("a_last")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("settled")),
              ("paid_seq", @driver.SqlValue::Int(3L)),
              ("paid_amt", @driver.SqlValue::Int(60L)),
            ],
            [
              ("id", @driver.SqlValue::Text("m_second")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("settled")),
              ("paid_seq", @driver.SqlValue::Int(2L)),
              ("paid_amt", @driver.SqlValue::Int(60L)),
            ],
            [
              ("id", @driver.SqlValue::Text("z_first")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("settled")),
              ("paid_seq", @driver.SqlValue::Int(1L)),
              ("paid_amt", @driver.SqlValue::Int(60L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let rfm = s112_row_map(eng.read_table("refund"))
          assert_eq(rfm.length(), 2)
          assert_eq(s112_get_int(rfm, "rf_z_first", "amt"), 60L)
          assert_eq(s112_get_int(rfm, "rf_m_second", "amt"), 40L)
        },
      )

      // Boundary assertion 7: ArgOrder sorts shuffled batch items by `prio` independent of input order!
      let b_arg = arf.export_birth(
        "alloc_arg",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Sub,
              @ontology.Expr::LitInt(100L),
              @ontology.Expr::EntityCol(
                entity="order",
                row_id_expr=@ontology.Expr::LitString("o1"),
                col="refunded_sum",
              ),
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(arf, rfo, @ontology.Expr::LitString("o1")),
            @ontology.birth_set(
              arf,
              rfa,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Min,
                @ontology.Expr::ArgField("amt"),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Sub,
                  @ontology.Expr::LitInt(100L),
                  @ontology.Expr::EntityCol(
                    entity="order",
                    row_id_expr=@ontology.Expr::LitString("o1"),
                    col="refunded_sum",
                  ),
                ),
              ),
            ),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod76_arg = @ontology.SchemaModule::new(
        "m76_arg",
        entities=[ao.build_spec(derived=[d_ref]), arf.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "alloc_arg",
              b_arg,
              id_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.Expr::LitString("r_"),
                @ontology.Expr::ArgField("id"),
              ),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::ArgField("prio"),
                ),
              ),
              is_batch=true,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "76_boundary_arg_order",
        [mod76_arg],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("paid")),
            ],
          ])
        },
        fn(seed) {
          @engine.DispatchInput::new(
            batch_items=Map([
              (
                "alloc_arg",
                [
                  Map([
                    ("id", @driver.SqlValue::Text("c")),
                    ("prio", @driver.SqlValue::Int(30L)),
                    ("amt", @driver.SqlValue::Int(60L)),
                  ]),
                  Map([
                    ("id", @driver.SqlValue::Text("b")),
                    ("prio", @driver.SqlValue::Int(20L)),
                    ("amt", @driver.SqlValue::Int(60L)),
                  ]),
                  Map([
                    ("id", @driver.SqlValue::Text("a")),
                    ("prio", @driver.SqlValue::Int(10L)),
                    ("amt", @driver.SqlValue::Int(60L)),
                  ]),
                ],
              ),
            ]),
            shuffle_seed=Some(seed),
          )
        },
        async fn(eng, _res) {
          let rfm = s112_row_map(eng.read_table("refund"))
          assert_eq(rfm.length(), 2)
          assert_eq(s112_get_int(rfm, "r_a", "amt"), 60L)
          assert_eq(s112_get_int(rfm, "r_b", "amt"), 40L)
        },
        shuffles=3,
      )
    }

    // 77: 77_concurrent_unordered_refusals_select_deterministic_schema_precedence
    {
      let (as_, es, sst) = @ontology.define_entity(S3Slot::Witness, "slot", fn(
        m,
      ) {
        m.state_col("state", states=["open", "closing"], initial_states=["open"])
      })
      let (ab, _eb, (_bsl, bst)) = @ontology.define_entity(
        S3Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot_id"),
            m.state_col("state", states=["held", "late", "cancelled"], initial_states=[
              "held",
            ]),
          )
        },
      )
      let t_cb = ab.export_transition(
        "close_bk",
        valid_from_states=Some(["held", "late"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bst),
            @ontology.Expr::LitString("held"),
          ),
          then_branch=@ontology.TransitionStmt::Refuse(
            code="CODE_HELD",
            branch_ordinal=0,
          ),
          else_branch=@ontology.TransitionStmt::Branch(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(bst),
              @ontology.Expr::LitString("late"),
            ),
            then_branch=@ontology.TransitionStmt::Refuse(
              code="CODE_LATE",
              branch_ordinal=1,
            ),
            else_branch=@ontology.patch_stmt([
              @ontology.patch_state(ab, bst, "cancelled"),
            ]),
          ),
        ),
      )
      let mod77 = @ontology.SchemaModule::new(
        "m77",
        entities=[as_.build_spec(), ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "try_close",
              as_.export_transition(
                "tc",
                from_states=Some(["open"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(as_, sst, "closing"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "check_close",
            es,
            cause_state="closing",
            t_cb,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="slot_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      )
      s112_assert_pg_refused(
        pg,
        "77_concurrent_unordered_refusals_select_deterministic_schema_precedence",
        [mod77],
        "run",
        "CODE_HELD",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "booking", [
            [
              ("id", @driver.SqlValue::Text("a_row")),
              ("slot_id", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("late")),
            ],
            [
              ("id", @driver.SqlValue::Text("z_row")),
              ("slot_id", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      )
    }

    // 78: 78_many_cause_single_up_fk_collision_statically_rejected
    {
      let (ab, eb, bst) = @ontology.define_entity(S3Batch::Witness, "batch", fn(
        m,
      ) {
        m.state_col("state", states=["idle", "go"], initial_states=["idle"])
      })
      let (ap, ep, plast) = @ontology.define_entity(
        S3Parent::Witness,
        "parent",
        fn(m) { m.registered_string("last_child") },
      )
      let (ac, ec, (_cb, _cp, cst)) = @ontology.define_entity(
        S3Child::Witness,
        "child",
        fn(m) {
          (
            m.fact_ref(eb, "batch_id"),
            m.fact_ref(ep, "parent_id"),
            m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
          )
        },
      )
      s112_assert_compile_needs_order(
        "78_many_cause_single_up_fk_collision_statically_rejected",
        [
          @ontology.SchemaModule::new(
            "m78",
            entities=[ab.build_spec(), ap.build_spec(), ac.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "go",
                  ab.export_transition(
                    "g",
                    from_states=Some(["idle"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(ab, bst, "go"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "fan",
                eb,
                cause_state="go",
                ac.export_transition(
                  "f",
                  from_states=Some(["s0"]),
                  body=@ontology.patch_stmt([
                    @ontology.patch_state(ac, cst, "s1"),
                  ]),
                ),
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="batch_id",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
              @ontology.bind_transition_on_enter(
                "stamp",
                ec,
                cause_state="s1",
                ap.export_transition(
                  "st",
                  body=@ontology.patch_stmt([
                    @ontology.patch_set(ap, plast, @ontology.Expr::CausePk),
                  ]),
                ),
                match_spec=@ontology.MatchSpec::MatchUpFk(
                  fk_col="parent_id",
                  parent_ref_col="id",
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 79: 79_nullable_columns_on_neq_check_cannot_disambiguate_rejected
    {
      let (au, eu, ust) = @ontology.define_entity(S3User::Witness, "user", fn(
        m,
      ) {
        m.state_col("state", states=["ok", "closing"], initial_states=["ok"])
      })
      let (ad, _ed, (_db, _ds, dst, dwho)) = @ontology.define_entity(
        S3Deal::Witness,
        "deal",
        fn(m) {
          (
            m.fact_string("buyer", nullable=true),
            m.fact_string("seller", nullable=true),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open",
            ]),
            m.registered_string("who"),
          )
        },
      )
      s112_assert_compile_needs_order(
        "79_nullable_columns_on_neq_check_cannot_disambiguate_rejected",
        [
          @ontology.SchemaModule::new(
            "m79",
            entities=[
              au.build_spec(),
              ad.build_spec(checks=[
                @ontology.CheckConstraint::NeqCols(
                  name="chk_null_neq",
                  col_a="buyer",
                  col_b="seller",
                ),
              ]),
            ],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "close",
                  au.export_transition(
                    "cu",
                    from_states=Some(["ok"]),
                    body=@ontology.patch_stmt([
                      @ontology.patch_state(au, ust, "closing"),
                    ]),
                  ),
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="u1"),
                ),
              ]),
            ],
            cascade_rules=[
              @ontology.bind_transition_on_enter(
                "nb",
                eu,
                cause_state="closing",
                ad.export_transition(
                  "b",
                  from_states=Some(["open"]),
                  body=@ontology.patch_stmt([
                    @ontology.patch_state(ad, dst, "closed"),
                    @ontology.patch_set(
                      ad,
                      dwho,
                      @ontology.Expr::LitString("b"),
                    ),
                  ]),
                ),
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="buyer",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
              @ontology.bind_transition_on_enter(
                "ns",
                eu,
                cause_state="closing",
                ad.export_transition(
                  "s",
                  from_states=Some(["open"]),
                  body=@ontology.patch_stmt([
                    @ontology.patch_state(ad, dst, "closed"),
                    @ontology.patch_set(
                      ad,
                      dwho,
                      @ontology.Expr::LitString("s"),
                    ),
                  ]),
                ),
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="seller",
                  scalar=@ontology.ScalarRef::CausePkScalar,
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      )
    }

    // 80: 80_noop_self_state_write_does_not_forge_genuine_reached_entry
    {
      let (ao, _eo, ost) = @ontology.define_entity(S3Order::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["pending", "cancelled"], initial_states=[
          "pending",
        ])
      })
      let t_touch = ao.export_transition(
        "touch",
        valid_from_states=Some(["pending", "cancelled"]),
        transition_tag=Some("cancel"),
        reached_state=Some("cancelled"),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "cancelled")]),
      )
      let t_strict = ao.export_transition(
        "strict",
        valid_from_states=Some(["pending", "cancelled"]),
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
          ]),
          else_branch=@ontology.TransitionStmt::Refuse(
            code="ALREADY_CANCELLED_BEFORE_TX",
            branch_ordinal=0,
          ),
        ),
      )
      let mod80 = @ontology.SchemaModule::new(
        "m80",
        entities=[ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "touch",
              t_touch,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "strict",
              t_strict,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_assert_pg_refused(
        pg,
        "80_noop_self_state_write_does_not_forge_genuine_reached_entry",
        [mod80],
        "run",
        "ALREADY_CANCELLED_BEFORE_TX",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("cancelled")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      )
    }

    // 81: 81_rogue_cross_entity_write_blocked_by_target_ownership
    {
      let (ao, _eo, _onote) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) { m.registered_string("note") },
      )
      let (aw, _ew, wbal) = @ontology.define_entity(
        S3Wallet::Witness,
        "wallet",
        fn(m) { m.registered_int("bal") },
      )
      let rogue_t = ao.export_transition(
        "rogue_touch_wallet",
        body=@ontology.patch_stmt([
          @ontology.patch_set(aw, wbal, @ontology.Expr::LitInt(0L)),
        ]),
      )
      let mut caught_ownership = false
      let sc81_id = "81_rogue_cross_entity_write_blocked_by_target_ownership"
      try {
        let _ = @plan.compile_modules([
          @ontology.SchemaModule::new(
            "m81",
            entities=[ao.build_spec(), aw.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "rogue",
                  rogue_t,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
                ),
              ]),
            ],
          ),
        ])
      } catch {
        @plan.PlanError::TargetOwnershipViolation(..) => caught_ownership = true
        _ => fail("\{sc81_id}: expected TargetOwnershipViolation")
      }
      assert_true(caught_ownership)
    }

    // 82: 82_undeclared_derived_or_rule_read_blocked_by_checked_view
    {
      let (as_, _es, (sseen, sbad)) = @ontology.define_entity(
        S3Slot::Witness,
        "slot",
        fn(m) { (m.registered_int("seen"), m.derived_int("bad_taken")) },
      )
      let (ab, _eb, _bst) = @ontology.define_entity(
        S3Booking::Witness,
        "booking",
        fn(m) { m.registered_string("state") },
      )
      let sc82_id = "82_undeclared_derived_or_rule_read_blocked_by_checked_view"
      // (a) Rule reading undeclared column `"missing_col"` fails statically at compile time!
      let bad_t = as_.export_transition(
        "read_undeclared",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            as_,
            sseen,
            @ontology.Expr::EntityCol(
              entity="booking",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="missing_col",
            ),
          ),
        ]),
      )
      let mut caught_undeclared = false
      try {
        let _ = @plan.compile_modules([
          @ontology.SchemaModule::new(
            "m82",
            entities=[as_.build_spec(), ab.build_spec()],
            interactions=[
              @ontology.InteractionDecl::new("run", actions=[
                @ontology.bind_action(
                  "bad",
                  bad_t,
                  match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
                ),
              ]),
            ],
          ),
        ])
      } catch {
        @plan.PlanError::UnknownColumn(..) => caught_undeclared = true
        _ => fail("\{sc82_id}: expected UnknownColumn")
      }
      assert_true(caught_undeclared)
      // (b) SameRowScalar derived reading cross-row EntityCol also fails closed!
      let bad_d = as_.define_derived(
        sbad,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::EntityCol(
            entity="booking",
            row_id_expr=@ontology.Expr::LitString("b1"),
            col="state",
          ),
        ),
      )
      let mut caught_derived_cross = false
      try {
        let _ = @plan.compile_modules([
          @ontology.SchemaModule::new("m82b", entities=[
            as_.build_spec(derived=[bad_d]),
            ab.build_spec(),
          ]),
        ])
      } catch {
        @plan.PlanError::SameRowScalarViolation(..) =>
          caught_derived_cross = true
        _ => fail("\{sc82_id}: expected SameRowScalarViolation")
      }
      assert_true(caught_derived_cross)
    }

    // 83: 83_rule6_witness_coexists_with_disjoint_from_states_and_pure_add
    {
      let (ao, eo, (ost, ocnt)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.state_col("state", states=["open", "closing", "archived"], initial_states=[
              "open",
            ]),
            m.registered_int("cnt"),
          )
        },
      )
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S3Escrow::Witness,
        "escrow",
        fn(m) {
          (
            m.fact_ref(eo, "order_id"),
            m.state_col("state", states=["held", "releasing"], initial_states=[
              "held",
            ]),
          )
        },
      )
      let t_close = ao.export_shared_transition(
        "close_83",
        from_states=Some(["open"]),
        transition_tag=Some("close"),
        reached_state=Some("closing"),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "closing")]),
      )
      let t_arch = ao.export_shared_transition(
        "arch_83",
        from_states=Some(["closing"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "archived")]),
      )
      let t_add = ao.export_transition(
        "add_open",
        from_states=Some(["open"]),
        transition_tag=Some("close"),
        reached_state=Some("closing"),
        body=@ontology.patch_stmt([
          @ontology.patch_add(ao, ocnt, @ontology.Expr::LitInt(1L)),
        ]),
      )
      let mod83 = @ontology.SchemaModule::new(
        "m83",
        entities=[ao.build_spec(), ae.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "close",
              t_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "ord_fan_esc",
            eo,
            cause_state="closing",
            ae.export_transition(
              "rel",
              from_states=Some(["held"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ae, est, "releasing"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="order_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "esc_close_ord",
            ee,
            cause_state="releasing",
            t_close,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "esc_archive_ord",
            ee,
            cause_state="releasing",
            t_arch,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "esc_add_open_only",
            ee,
            cause_state="releasing",
            t_add,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "esc_add_open_only_2",
            ee,
            cause_state="releasing",
            t_add,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "83_rule6_witness_coexists_with_disjoint_from_states_and_pure_add",
        [mod83],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
              ("cnt", @driver.SqlValue::Int(0L)),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "escrow", [
            [
              ("id", @driver.SqlValue::Text("e1")),
              ("order_id", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, res) {
          let om = s112_row_map(eng.read_table("order"))
          assert_eq(s112_get_str(om, "o1", "state"), "archived")
          assert_eq(s112_get_int(om, "o1", "cnt"), 0L)
          assert_eq(
            s112_reached_cause_names(res, "close", "order", "o1", "closing"),
            [
              "close", "esc_add_open_only", "esc_add_open_only_2", "esc_close_ord",
            ],
          )
        },
      )
    }

    // 84: 84_newly_born_companion_row_visible_in_same_fold_component (short-circuit guard!)
    {
      let (as_, es, (_scap, staken)) = @ontology.define_entity(
        S3Slot::Witness,
        "slot",
        fn(m) { (m.fact_int("cap"), m.derived_int("taken")) },
      )
      let (ab, _eb, (bsl, bst)) = @ontology.define_entity(
        S3Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot"),
            m.state_col("state", states=["held", "declined"], initial_states=[
              "held", "declined",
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
      let b1 = ab.export_birth(
        "book_primary",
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
            @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("s1")),
            @ontology.birth_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("s1")),
            @ontology.birth_state(ab, bst, "declined"),
          ]),
        ),
      )
      let b2 = ab.export_birth(
        "book_companion",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="booking",
                row_id_expr=@ontology.Expr::LitString("b1"),
                col="state",
              ),
              @ontology.Expr::LitString("held"),
            ),
            @ontology.Expr::Binary(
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
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("s1")),
            @ontology.birth_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("s1")),
            @ontology.birth_state(ab, bst, "declined"),
          ]),
        ),
      )
      let mod84 = @ontology.SchemaModule::new(
        "m84",
        entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "book_primary",
              b1,
              id_expr=@ontology.Expr::LitString("b1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "book_companion",
              b2,
              id_expr=@ontology.Expr::LitString("b2"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "84_newly_born_companion_row_visible_in_same_fold_component",
        [mod84],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("s1")),
              ("cap", @driver.SqlValue::Int(2L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let bm = s112_row_map(eng.read_table("booking"))
          let sm = s112_row_map(eng.read_table("slot"))
          assert_eq(s112_get_str(bm, "b1", "state"), "held")
          assert_eq(s112_get_str(bm, "b2", "state"), "held")
          assert_eq(s112_get_int(sm, "s1", "taken"), 2L)
        },
      )
    }

    // 85: 85_cancelled_row_and_derived_count_untorn_in_same_fold_component
    {
      let (as_, es, (_scap, staken)) = @ontology.define_entity(
        S3Slot::Witness,
        "slot",
        fn(m) { (m.fact_int("cap"), m.derived_int("taken")) },
      )
      let (ab, _eb, (_bsl, bst)) = @ontology.define_entity(
        S3Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot"),
            m.state_col("state", states=["held", "waitlisted", "cancelled"], initial_states=[
              "held",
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
      let t_c = ab.export_transition(
        "cancel_b1",
        from_states=Some(["held"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ab, bst, "cancelled")]),
      )
      let t_p = ab.export_transition(
        "promote_b2",
        from_states=Some(["waitlisted"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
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
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="booking",
                row_id_expr=@ontology.Expr::LitString("b1"),
                col="state",
              ),
              @ontology.Expr::LitString("cancelled"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ab, bst, "held"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod85 = @ontology.SchemaModule::new(
        "m85",
        entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "cancel_b1",
              t_c,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "promote_b2",
              t_p,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "85_cancelled_row_and_derived_count_untorn_in_same_fold_component",
        [mod85],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("s1")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "booking", [
            [
              ("id", @driver.SqlValue::Text("b1")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("held")),
            ],
            [
              ("id", @driver.SqlValue::Text("b2")),
              ("slot", @driver.SqlValue::Text("s1")),
              ("state", @driver.SqlValue::Text("waitlisted")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let bm = s112_row_map(eng.read_table("booking"))
          let sm = s112_row_map(eng.read_table("slot"))
          assert_eq(s112_get_str(bm, "b1", "state"), "cancelled")
          assert_eq(s112_get_str(bm, "b2", "state"), "held")
          assert_eq(s112_get_int(sm, "s1", "taken"), 1L)
        },
      )
    }

    // 86: 86_same_row_scalar_derived_cell_isolation_preserves_s0
    {
      let (ao, _eo, (_og, opar, ost, oopen)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_string("grp"),
            m.fact_string("parent", nullable=true),
            m.state_col("state", states=["open", "closed", "flagged"], initial_states=[
              "open",
            ]),
            m.derived_bool("is_open"),
          )
        },
      )
      let d_open = ao.define_derived(
        oopen,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(ost),
            @ontology.Expr::LitString("open"),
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
          cond=@ontology.field_expr(oopen),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "flagged"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod86 = @ontology.SchemaModule::new(
        "m86",
        entities=[ao.build_spec(derived=[d_open])],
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
        "86_same_row_scalar_derived_cell_isolation_preserves_s0",
        [mod86],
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

    // 87: 87_two_hop_grouped_scalar_derived_cell_isolation_preserves_s0
    {
      let (ag, eg, (gn, gany)) = @ontology.define_entity(
        S3Group::Witness,
        "group",
        fn(m) { (m.derived_int("n_open"), m.derived_bool("any_open")) },
      )
      let (ao, _eo, (_og, opar, ost)) = @ontology.define_entity(
        S3Order::Witness,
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
      let d_any = ag.define_derived(
        gany,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.field_expr(gn),
            @ontology.Expr::LitInt(0L),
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
          cond=@ontology.Expr::EntityCol(
            entity="group",
            row_id_expr=@ontology.Expr::LitString("G2"),
            col="any_open",
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "flagged"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod87 = @ontology.SchemaModule::new(
        "m87",
        entities=[ag.build_spec(derived=[d_n, d_any]), ao.build_spec()],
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
        "87_two_hop_grouped_scalar_derived_cell_isolation_preserves_s0",
        [mod87],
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

    // 88: 88_state_write_without_to_states_statically_rejected (dynamic state write blocked!)
    {
      let (ai, _ei, ist) = @ontology.define_entity(S3Item::Witness, "item", fn(
        m,
      ) {
        m.state_col("state", states=["idle", "review"], initial_states=["idle"])
      })
      let bad_dyn = ai.export_transition(
        "dyn_state",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ai, ist, @ontology.Expr::Param("s")),
        ]),
      )
      s112_assert_compile_rejected(
        "88_state_write_without_to_states_statically_rejected",
        [
          @ontology.SchemaModule::new("m88", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_action(
                "dyn",
                bad_dyn,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              ),
            ]),
          ]),
        ],
      )
    }

    // 89: 89_self_referential_grouped_count_folds_on_parent_key
    {
      let (an, _en, (_npar, nst, _nseq, nkids)) = @ontology.define_entity(
        S3Node::Witness,
        "node",
        fn(m) {
          (
            m.fact_string("parent_id", nullable=true),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open",
            ]),
            m.fact_int("seq"),
            m.derived_int("open_kids"),
          )
        },
      )
      let d_kids = an.define_derived(
        nkids,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="node",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(nst),
              @ontology.Expr::LitString("open"),
            ),
          ),
        ),
      )
      let t_ck = an.export_transition(
        "close_kids",
        from_states=Some(["open"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::EntityCol(
              entity="node",
              row_id_expr=@ontology.Expr::LitString("p1"),
              col="open_kids",
            ),
            @ontology.Expr::LitInt(1L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(an, nst, "closed"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod89 = @ontology.SchemaModule::new(
        "m89",
        entities=[an.build_spec(derived=[d_kids])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_kids",
              t_ck,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="parent_id",
                scalar=@ontology.ScalarRef::ConstScalar("p1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::TargetColOrder(col="seq")),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "89_self_referential_grouped_count_folds_on_parent_key",
        [mod89],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "node", [
            [
              ("id", @driver.SqlValue::Text("p1")),
              ("parent_id", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
              ("seq", @driver.SqlValue::Int(0L)),
            ],
            [
              ("id", @driver.SqlValue::Text("c1")),
              ("parent_id", @driver.SqlValue::Text("p1")),
              ("state", @driver.SqlValue::Text("open")),
              ("seq", @driver.SqlValue::Int(1L)),
            ],
            [
              ("id", @driver.SqlValue::Text("c2")),
              ("parent_id", @driver.SqlValue::Text("p1")),
              ("state", @driver.SqlValue::Text("open")),
              ("seq", @driver.SqlValue::Int(2L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let nm = s112_row_map(eng.read_table("node"))
          assert_eq(s112_get_str(nm, "c1", "state"), "closed")
          assert_eq(s112_get_str(nm, "c2", "state"), "open")
          assert_eq(s112_get_int(nm, "p1", "open_kids"), 1L)
        },
      )
    }

    // 90: 90_self_referential_cross_row_lookup_folds_after_manager_update
    {
      let (ae, _ee, (_emgr, ename, eseen, emname)) = @ontology.define_entity(
        S3Emp::Witness,
        "emp",
        fn(m) {
          (
            m.registered_self_ref("mgr_id", nullable=true),
            m.registered_string("name"),
            m.registered_string("seen", nullable=true),
            m.derived_string("mgr_name", nullable=true),
          )
        },
      )
      let d_mname = ae.define_derived(
        emname,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("mgr_id"),
          target_entity="emp",
          target_col="name",
        ),
      )
      let t_ren = ae.export_transition(
        "ren",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.Expr::LitString("Alice_V2")),
        ]),
      )
      let t_sync = ae.export_transition(
        "sync",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.Expr::LitString("Bob_V2")),
          @ontology.patch_set(ae, eseen, @ontology.field_expr(emname)),
        ]),
      )
      let mod90 = @ontology.SchemaModule::new(
        "m90",
        entities=[ae.build_spec(derived=[d_mname])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "rename_mgr",
              t_ren,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="mgr1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "sync_sub",
              t_sync,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="sub1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "90_self_referential_cross_row_lookup_folds_after_manager_update",
        [mod90],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "emp", [
            [
              ("id", @driver.SqlValue::Text("mgr1")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("Alice_V1")),
            ],
            [
              ("id", @driver.SqlValue::Text("sub1")),
              ("mgr_id", @driver.SqlValue::Text("mgr1")),
              ("name", @driver.SqlValue::Text("Bob_V1")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("emp")), "sub1", "seen"),
            "Alice_V2",
          )
        },
      )
    }

    // 91: 91_alternate_unique_parent_ref_col_resolves_physical_parent_pk_in_fold
    {
      let (ap, ep, (_pcode, _pcap, ptot)) = @ontology.define_entity(
        S3Parent::Witness,
        "parent",
        fn(m) {
          (m.fact_string("code"), m.fact_int("cap"), m.derived_int("total"))
        },
      )
      let (ac, _ec, (_cp, camt)) = @ontology.define_entity(
        S3Child::Witness,
        "child",
        fn(m) {
          (
            m.fact_ref(ep, "parent_code", parent_ref_col="code"),
            m.registered_int("amt"),
          )
        },
      )
      let d_tot = ap.define_derived(
        ptot,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_code", parent_ref_col="code"),
          ]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(camt)),
          filter=None,
        ),
      )
      let t_r1 = ac.export_transition(
        "r1",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ac, camt, @ontology.Expr::LitInt(70L)),
        ]),
      )
      let t_r2 = ac.export_transition(
        "r2",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            ac,
            camt,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(camt),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Max,
                @ontology.Expr::LitInt(0L),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Sub,
                  @ontology.Expr::EntityCol(
                    entity="parent",
                    row_id_expr=@ontology.Expr::LitString("p1"),
                    col="cap",
                  ),
                  @ontology.Expr::EntityCol(
                    entity="parent",
                    row_id_expr=@ontology.Expr::LitString("p1"),
                    col="total",
                  ),
                ),
              ),
            ),
          ),
        ]),
      )
      let mod91 = @ontology.SchemaModule::new(
        "m91",
        entities=[
          ap.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_p_code",
                cols=ReadOnlyArray::from_array(["code"]),
              ),
            ],
            derived=[d_tot],
          ),
          ac.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "raise_c1",
              t_r1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "cap_c2",
              t_r2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="c2"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "91_alternate_unique_parent_ref_col_resolves_physical_parent_pk_in_fold",
        [mod91],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "parent", [
            [
              ("id", @driver.SqlValue::Text("p1")),
              ("code", @driver.SqlValue::Text("VIP")),
              ("cap", @driver.SqlValue::Int(110L)),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "child", [
            [
              ("id", @driver.SqlValue::Text("c1")),
              ("parent_code", @driver.SqlValue::Text("VIP")),
              ("amt", @driver.SqlValue::Int(30L)),
            ],
            [
              ("id", @driver.SqlValue::Text("c2")),
              ("parent_code", @driver.SqlValue::Text("VIP")),
              ("amt", @driver.SqlValue::Int(30L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let cm = s112_row_map(eng.read_table("child"))
          assert_eq(s112_get_int(cm, "c1", "amt"), 70L)
          assert_eq(s112_get_int(cm, "c2", "amt"), 40L)
        },
      )
    }

    // 92: 92_colliding_fold_moves_out_of_reached_state_before_rule6_witness
    {
      let (ao, eo, ost) = @ontology.define_entity(S3Order::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["open", "closing", "archived"], initial_states=[
          "open",
        ])
      })
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S3Escrow::Witness,
        "escrow",
        fn(m) {
          (
            m.fact_ref(eo, "order_id"),
            m.state_col("state", states=["held", "releasing"], initial_states=[
              "held",
            ]),
          )
        },
      )
      let t_close = ao.export_transition(
        "close",
        from_states=Some(["open"]),
        transition_tag=Some("close"),
        reached_state=Some("closing"),
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "closing")]),
      )
      let t_arch = ao.export_transition(
        "arch",
        valid_from_states=Some(["closing"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(ost),
            @ontology.Expr::LitString("closing"),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "archived"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod92 = @ontology.SchemaModule::new(
        "m92",
        entities=[ao.build_spec(), ae.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "root_close",
              t_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "fan_esc",
            eo,
            cause_state="closing",
            ae.export_transition(
              "rel",
              from_states=Some(["held"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ae, est, "releasing"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="order_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "esc_archive_first",
            ee,
            cause_state="releasing",
            t_arch,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
          @ontology.bind_transition_on_enter(
            "esc_close_ord_second",
            ee,
            cause_state="releasing",
            t_close,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order_id",
              parent_ref_col="id",
            ),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "92_colliding_fold_moves_out_of_reached_state_before_rule6_witness",
        [mod92],
        "run",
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
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("order")), "o1", "state"),
            "archived",
          )
          assert_eq(
            s112_reached_cause_names(res, "close", "order", "o1", "closing"),
            ["root_close"],
          )
        },
      )
    }

    // 93: 93_tied_order_duplicate_pure_births_deterministically_refuse (+ boundary assertion 10!)
    {
      let (ai, _ei, iamt) = @ontology.define_entity(
        S3Invoice::Witness,
        "invoice",
        fn(m) { m.fact_int("amt") },
      )
      let ba = ai.export_birth(
        "mk_a",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ai, iamt, @ontology.Expr::LitInt(10L)),
        ]),
      )
      let bb = ai.export_birth(
        "mk_b",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ai, iamt, @ontology.Expr::LitInt(20L)),
        ]),
      )
      let mod93 = @ontology.SchemaModule::new(
        "m93",
        entities=[ai.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "mk_a",
              ba,
              id_expr=@ontology.Expr::LitString("inv_1"),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "mk_b",
              bb,
              id_expr=@ontology.Expr::LitString("inv_1"),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              binding_ordinal=0,
            ),
          ]),
        ],
      )
      s112_assert_pg_refused(
        pg,
        "93_tied_order_duplicate_pure_births_deterministically_refuse",
        [mod93],
        "run",
        "DUPLICATE_PRIMARY_KEY:invoice",
        fn(_eng) { () },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      )
    }

    // 94: 94_match_born_in_disjoint_group_g2_does_not_corrupt_g1_s0
    {
      let (ag, eg, gn) = @ontology.define_entity(S3Group::Witness, "group", fn(
        m,
      ) {
        m.derived_int("n_open")
      })
      let (ao, _eo, (og, opar, ost)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(eg, "grp"),
            m.fact_string("parent", nullable=true),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open", "closed",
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
        valid_from_states=Some(["open", "closed"]),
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
      let b_g2 = ao.export_birth(
        "born_g2",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.Expr::LitString("G2"),
              col="n_open",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(ao, og, @ontology.Expr::LitString("G2")),
            @ontology.birth_set(ao, opar, @ontology.Expr::LitNull),
            @ontology.birth_state(ao, ost, "open"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.birth_set(ao, og, @ontology.Expr::LitString("G2")),
            @ontology.birth_set(ao, opar, @ontology.Expr::LitNull),
            @ontology.birth_state(ao, ost, "closed"),
          ]),
        ),
      )
      let mod94 = @ontology.SchemaModule::new(
        "m94",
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
            @ontology.bind_birth_action(
              "born_g2",
              b_g2,
              id_expr=@ontology.Expr::LitString("o_g2_new"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "94_match_born_in_disjoint_group_g2_does_not_corrupt_g1_s0",
        [mod94],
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
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let om = s112_row_map(eng.read_table("order"))
          assert_eq(s112_get_str(om, "o1", "state"), "closed")
          assert_eq(s112_get_str(om, "o2", "state"), "closed")
          assert_eq(s112_get_str(om, "o_g2_new", "state"), "open")
        },
      )
    }

    // 95: 95_null_fk_root_node_pushes_zero_parent_cells_preserving_s0
    {
      let (an, _en, (_npar, nlnk, nst, nkids)) = @ontology.define_entity(
        S3Node::Witness,
        "node",
        fn(m) {
          (
            m.fact_string("parent_id", nullable=true),
            m.fact_string("link", nullable=true),
            m.state_col("state", states=["open", "closed", "flagged"], initial_states=[
              "open",
            ]),
            m.derived_int("open_kids"),
          )
        },
      )
      let d_kids = an.define_derived(
        nkids,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="node",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(nst),
              @ontology.Expr::LitString("open"),
            ),
          ),
        ),
      )
      let t_c = an.export_transition(
        "close_p1",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.field_expr(nlnk),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="node",
                row_id_expr=@ontology.field_expr(nlnk),
                col="state",
              ),
              @ontology.Expr::LitString("open"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(an, nst, "closed"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let t_f = an.export_transition(
        "flag_r999",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(nkids),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(an, nst, "flagged"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(an, nst, "closed"),
          ]),
        ),
      )
      let mod95 = @ontology.SchemaModule::new(
        "m95",
        entities=[an.build_spec(derived=[d_kids])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_p1",
              t_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="parent_id",
                scalar=@ontology.ScalarRef::ConstScalar("p1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "flag_r999",
              t_f,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="root999"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "95_null_fk_root_node_pushes_zero_parent_cells_preserving_s0",
        [mod95],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "node", [
            [
              ("id", @driver.SqlValue::Text("p1")),
              ("parent_id", @driver.SqlValue::Null),
              ("link", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("c1")),
              ("parent_id", @driver.SqlValue::Text("p1")),
              ("link", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("c2")),
              ("parent_id", @driver.SqlValue::Text("p1")),
              ("link", @driver.SqlValue::Text("c1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("root999")),
              ("parent_id", @driver.SqlValue::Null),
              ("link", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let nm = s112_row_map(eng.read_table("node"))
          assert_eq(s112_get_str(nm, "c1", "state"), "closed")
          assert_eq(s112_get_str(nm, "c2", "state"), "closed")
          assert_eq(s112_get_str(nm, "root999", "state"), "flagged")
        },
      )
    }

    // 96: 96_lookup_exact_s0_preimage_does_not_merge_unrelated_teams
    {
      let (ae, _ee, (_emgr, epeer, ename, emname)) = @ontology.define_entity(
        S3Emp::Witness,
        "emp",
        fn(m) {
          (
            m.registered_self_ref("mgr_id", nullable=true),
            m.fact_string("peer", nullable=true),
            m.registered_string("name"),
            m.derived_string("mgr_name", nullable=true),
          )
        },
      )
      let d_mn = ae.define_derived(
        emname,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("mgr_id"),
          target_entity="emp",
          target_col="name",
        ),
      )
      let t_done = ae.export_transition(
        "done_a",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.field_expr(epeer),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="emp",
                row_id_expr=@ontology.field_expr(epeer),
                col="name",
              ),
              @ontology.Expr::LitString("E1_OLD"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_set(ae, ename, @ontology.Expr::LitString("DONE")),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let t_999 = ae.export_transition(
        "t999",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.field_expr(emname)),
        ]),
      )
      let mod96 = @ontology.SchemaModule::new(
        "m96",
        entities=[ae.build_spec(derived=[d_mn])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "done_a",
              t_done,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="mgr_id",
                scalar=@ontology.ScalarRef::ConstScalar("mgrA"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "t999",
              t_999,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e999"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "96_lookup_exact_s0_preimage_does_not_merge_unrelated_teams",
        [mod96],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "emp", [
            [
              ("id", @driver.SqlValue::Text("mgrA")),
              ("mgr_id", @driver.SqlValue::Null),
              ("peer", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("MGR_A")),
            ],
            [
              ("id", @driver.SqlValue::Text("e1")),
              ("mgr_id", @driver.SqlValue::Text("mgrA")),
              ("peer", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("E1_OLD")),
            ],
            [
              ("id", @driver.SqlValue::Text("e2")),
              ("mgr_id", @driver.SqlValue::Text("mgrA")),
              ("peer", @driver.SqlValue::Text("e1")),
              ("name", @driver.SqlValue::Text("E2_OLD")),
            ],
            [
              ("id", @driver.SqlValue::Text("mgr999")),
              ("mgr_id", @driver.SqlValue::Null),
              ("peer", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("MGR_999")),
            ],
            [
              ("id", @driver.SqlValue::Text("e999")),
              ("mgr_id", @driver.SqlValue::Text("mgr999")),
              ("peer", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("E999_OLD")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let em = s112_row_map(eng.read_table("emp"))
          assert_eq(s112_get_str(em, "e1", "name"), "DONE")
          assert_eq(s112_get_str(em, "e2", "name"), "DONE")
          assert_eq(s112_get_str(em, "e999", "name"), "MGR_999")
        },
      )
    }

    // 97: 97_inactive_fk_mutation_rule_preserves_active_group_partition_s0
    {
      let (ag, _eg, gn) = @ontology.define_entity(S3Group::Witness, "group", fn(
        m,
      ) {
        m.derived_int("n_open")
      })
      let (ao, eo, (og, opar, ost)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.registered_string("grp"),
            m.fact_string("parent", nullable=true),
            m.state_col(
              "state",
              states=["open", "closed", "flagged", "migrating"],
              initial_states=["open"],
            ),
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
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Gt,
              @ontology.Expr::EntityCol(
                entity="group",
                row_id_expr=@ontology.Expr::LitString("G2"),
                col="n_open",
              ),
              @ontology.Expr::LitInt(0L),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="order",
                row_id_expr=@ontology.Expr::LitString("o1"),
                col="state",
              ),
              @ontology.Expr::LitString("open"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "flagged"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "closed"),
          ]),
        ),
      )
      let mod97 = @ontology.SchemaModule::new(
        "m97",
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
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "inactive_rebal",
            eo,
            cause_state="migrating",
            ao.export_transition(
              "reb",
              body=@ontology.patch_stmt([
                @ontology.patch_set(ao, og, @ontology.Expr::LitString("G1")),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchSelf,
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "97_inactive_fk_mutation_rule_preserves_active_group_partition_s0",
        [mod97],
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

    // 98: 98_unrelated_parent_birth_preserves_alt_ref_col_partition_s0
    {
      let (ag, eg, (gcode, gn)) = @ontology.define_entity(
        S3Group::Witness,
        "group",
        fn(m) { (m.fact_string("code"), m.derived_int("n_open")) },
      )
      let (ao, _eo, (_ogc, opar, ost)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(eg, "grp_code", parent_ref_col="code"),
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
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("grp_code", parent_ref_col="code"),
          ]),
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
      let b_g3 = ag.export_birth(
        "born_g3",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ag, gcode, @ontology.Expr::LitString("G3")),
        ]),
      )
      let t_f = ao.export_transition(
        "flag_999",
        valid_from_states=Some(["open", "closed", "flagged"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Gt,
              @ontology.Expr::EntityCol(
                entity="group",
                row_id_expr=@ontology.Expr::LitString("g2"),
                col="n_open",
              ),
              @ontology.Expr::LitInt(0L),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="order",
                row_id_expr=@ontology.Expr::LitString("o1"),
                col="state",
              ),
              @ontology.Expr::LitString("open"),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "flagged"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(ao, ost, "closed"),
          ]),
        ),
      )
      let mod98 = @ontology.SchemaModule::new(
        "m98",
        entities=[
          ag.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_g_code",
                cols=ReadOnlyArray::from_array(["code"]),
              ),
            ],
            derived=[d_n],
          ),
          ao.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_g1",
              t_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp_code",
                scalar=@ontology.ScalarRef::ConstScalar("G1"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "born_g3",
              b_g3,
              id_expr=@ontology.Expr::LitString("g3"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "flag_999",
              t_f,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o999"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "98_unrelated_parent_birth_preserves_alt_ref_col_partition_s0",
        [mod98],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "group", [
            [
              ("id", @driver.SqlValue::Text("g1")),
              ("code", @driver.SqlValue::Text("G1")),
            ],
            [
              ("id", @driver.SqlValue::Text("g2")),
              ("code", @driver.SqlValue::Text("G2")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("grp_code", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o2")),
              ("grp_code", @driver.SqlValue::Text("G1")),
              ("parent", @driver.SqlValue::Text("o1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o999")),
              ("grp_code", @driver.SqlValue::Text("G2")),
              ("parent", @driver.SqlValue::Null),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let om = s112_row_map(eng.read_table("order"))
          let gm = s112_row_map(eng.read_table("group"))
          assert_eq(s112_get_str(om, "o1", "state"), "closed")
          assert_eq(s112_get_str(om, "o2", "state"), "closed")
          assert_eq(s112_get_str(om, "o999", "state"), "flagged")
          assert_eq(s112_get_str(gm, "g3", "code"), "G3")
        },
      )
    }

    // 99, 100, 109, 110: SharedTransition external override rejections
    {
      let (ai, _ei, (ist, in_)) = @ontology.define_entity(
        S3Item::Witness,
        "item",
        fn(m) {
          (
            m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
            m.registered_int("n"),
          )
        },
      )
      let st_inc = ai.export_shared_transition(
        "inc_99",
        from_states=Some(["s0", "s1"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ai, ist, "s1"),
          @ontology.patch_set(
            ai,
            in_,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(in_),
              @ontology.Expr::LitInt(1L),
            ),
          ),
        ]),
      )
      // 99: from_states override
      s112_assert_compile_rejected(
        "99_shared_transition_from_states_override_statically_rejected",
        [
          @ontology.SchemaModule::new("m99", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_shared_action(
                "b1",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                shared_claims=Some({
                  from_states: Some(ReadOnlyArray::from_array(["s0"])),
                  valid_from_states: None,
                  transition_tag: None,
                  reached_state: None,
                  claimed_pure_add: None,
                  has_custom_override_body: false,
                }),
              ),
            ]),
          ]),
        ],
      )
      // 100: asymmetric reached tag
      s112_assert_compile_rejected(
        "100_shared_transition_asymmetric_reached_tag_statically_rejected",
        [
          @ontology.SchemaModule::new("m100", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_shared_action(
                "b1",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                shared_claims=Some({
                  from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
                  valid_from_states: None,
                  transition_tag: Some("t1"),
                  reached_state: Some("s1"),
                  claimed_pure_add: None,
                  has_custom_override_body: false,
                }),
              ),
              @ontology.bind_shared_action(
                "b2",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
              ),
            ]),
          ]),
        ],
      )
      // 109: pure_add override
      s112_assert_compile_rejected(
        "109_shared_transition_pure_add_override_statically_rejected",
        [
          @ontology.SchemaModule::new("m109", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_shared_action(
                "b1",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                shared_claims=Some({
                  from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
                  valid_from_states: None,
                  transition_tag: None,
                  reached_state: None,
                  claimed_pure_add: Some(true),
                  has_custom_override_body: false,
                }),
              ),
            ]),
          ]),
        ],
      )
      // 110: symmetric invented tag
      s112_assert_compile_rejected(
        "110_shared_transition_symmetric_invented_tag_statically_rejected",
        [
          @ontology.SchemaModule::new("m110", entities=[ai.build_spec()], interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_shared_action(
                "f1",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                shared_claims=Some({
                  from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
                  valid_from_states: None,
                  transition_tag: Some("fake"),
                  reached_state: Some("s1"),
                  claimed_pure_add: None,
                  has_custom_override_body: false,
                }),
              ),
              @ontology.bind_shared_action(
                "f2",
                st_inc,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
                shared_claims=Some({
                  from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
                  valid_from_states: None,
                  transition_tag: Some("fake"),
                  reached_state: Some("s1"),
                  claimed_pure_add: None,
                  has_custom_override_body: false,
                }),
              ),
            ]),
          ]),
        ],
      )
    }

    // 101: 101_shared_transition_canonical_order_deterministic_refusal_precedence
    {
      let (ab, _eb, bn) = @ontology.define_entity(S3Box::Witness, "box", fn(m) {
        m.registered_int("n")
      })
      let t_cap = ab.export_shared_transition(
        "bump_cap1",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.field_expr(bn),
            @ontology.Expr::LitInt(1L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_set(
              ab,
              bn,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(bn),
                @ontology.Expr::LitInt(1L),
              ),
            ),
          ]),
          else_branch=@ontology.TransitionStmt::Refuse(
            code="CAP_EXCEEDED",
            branch_ordinal=0,
          ),
        ),
      )
      let t_mid = ab.export_transition(
        "mid_ref",
        body=@ontology.TransitionStmt::Refuse(code="MID_ERR", branch_ordinal=0),
      )
      let mod101 = @ontology.SchemaModule::new(
        "m101",
        entities=[ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "a0_first_shared",
              t_cap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
              decl_ordinal=0,
            ),
            @ontology.bind_action(
              "a1_mid_refusal",
              t_mid,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
              decl_ordinal=1,
            ),
            @ontology.bind_shared_action(
              "a2_second_shared",
              t_cap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
              decl_ordinal=2,
            ),
          ]),
        ],
      )
      s112_assert_pg_refused(
        pg,
        "101_shared_transition_canonical_order_deterministic_refusal_precedence",
        [mod101],
        "run",
        "MID_ERR",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "box", [
            [
              ("id", @driver.SqlValue::Text("b1")),
              ("n", @driver.SqlValue::Int(0L)),
            ],
            [
              ("id", @driver.SqlValue::Text("b2")),
              ("n", @driver.SqlValue::Int(0L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      )
    }

    // 102: 102_dynamic_two_slot_match_born_prevents_overbooking
    {
      let (as_, es, (_scap, staken)) = @ontology.define_entity(
        S3Slot::Witness,
        "slot",
        fn(m) { (m.fact_int("cap"), m.derived_int("taken")) },
      )
      let (ab, _eb, (bsl, bst)) = @ontology.define_entity(
        S3Booking::Witness,
        "booking",
        fn(m) {
          (
            m.fact_ref(es, "slot"),
            m.state_col("state", states=["held", "declined"], initial_states=[
              "held", "declined",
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
      let a_free = @ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("A"),
          col="taken",
        ),
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("A"),
          col="cap",
        ),
      )
      let b_free = @ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("B"),
          col="taken",
        ),
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("B"),
          col="cap",
        ),
      )
      let b_book = ab.export_birth(
        "book_batch",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::ArgField("pref"),
            @ontology.Expr::LitString("A"),
          ),
          then_branch=@ontology.TransitionStmt::Branch(
            cond=a_free,
            then_branch=@ontology.patch_stmt([
              @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("A")),
              @ontology.birth_state(ab, bst, "held"),
            ]),
            else_branch=@ontology.patch_stmt([
              @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("A")),
              @ontology.birth_state(ab, bst, "declined"),
            ]),
          ),
          else_branch=@ontology.TransitionStmt::Branch(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::ArgField("pref"),
              @ontology.Expr::LitString("ANY"),
            ),
            then_branch=@ontology.TransitionStmt::Branch(
              cond=a_free,
              then_branch=@ontology.patch_stmt([
                @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("A")),
                @ontology.birth_state(ab, bst, "held"),
              ]),
              else_branch=@ontology.TransitionStmt::Branch(
                cond=b_free,
                then_branch=@ontology.patch_stmt([
                  @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("B")),
                  @ontology.birth_state(ab, bst, "held"),
                ]),
                else_branch=@ontology.patch_stmt([
                  @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("B")),
                  @ontology.birth_state(ab, bst, "declined"),
                ]),
              ),
            ),
            else_branch=@ontology.TransitionStmt::Branch(
              cond=b_free,
              then_branch=@ontology.patch_stmt([
                @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("B")),
                @ontology.birth_state(ab, bst, "held"),
              ]),
              else_branch=@ontology.patch_stmt([
                @ontology.birth_set(ab, bsl, @ontology.Expr::LitString("B")),
                @ontology.birth_state(ab, bst, "declined"),
              ]),
            ),
          ),
        ),
      )
      let mod102 = @ontology.SchemaModule::new(
        "m102",
        entities=[as_.build_spec(derived=[d_taken]), ab.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "book_batch",
              b_book,
              id_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.Expr::LitString("bk_"),
                @ontology.Expr::ArgField("u"),
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(0L)),
              is_batch=true,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "102_dynamic_two_slot_match_born_prevents_overbooking",
        [mod102],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "slot", [
            [
              ("id", @driver.SqlValue::Text("A")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
            [
              ("id", @driver.SqlValue::Text("B")),
              ("cap", @driver.SqlValue::Int(1L)),
            ],
          ])
        },
        fn(seed) {
          @engine.DispatchInput::new(
            batch_items=Map([
              (
                "book_batch",
                [
                  Map([
                    ("u", @driver.SqlValue::Text("u1")),
                    ("pref", @driver.SqlValue::Text("A")),
                  ]),
                  Map([
                    ("u", @driver.SqlValue::Text("u2")),
                    ("pref", @driver.SqlValue::Text("ANY")),
                  ]),
                  Map([
                    ("u", @driver.SqlValue::Text("u3")),
                    ("pref", @driver.SqlValue::Text("B")),
                  ]),
                ],
              ),
            ]),
            shuffle_seed=Some(seed),
          )
        },
        async fn(eng, _res) {
          let bm = s112_row_map(eng.read_table("booking"))
          let sm = s112_row_map(eng.read_table("slot"))
          assert_eq(s112_get_str(bm, "bk_u1", "slot"), "A")
          assert_eq(s112_get_str(bm, "bk_u1", "state"), "held")
          assert_eq(s112_get_str(bm, "bk_u2", "slot"), "B")
          assert_eq(s112_get_str(bm, "bk_u2", "state"), "held")
          assert_eq(s112_get_str(bm, "bk_u3", "slot"), "B")
          assert_eq(s112_get_str(bm, "bk_u3", "state"), "declined")
          assert_eq(s112_get_int(sm, "B", "taken"), 1L)
        },
      )
    }

    // 103: 103_dynamic_derived_read_key_observes_prior_fold_push
    {
      let (ag, eg, gn) = @ontology.define_entity(S3Group::Witness, "group", fn(
        m,
      ) {
        m.derived_int("n_open")
      })
      let (ao, _eo, (_og, otg, ost, oseen)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(eg, "grp"),
            m.registered_string("target_g"),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open",
            ]),
            m.registered_int("seen"),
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
      let t1 = ao.export_transition(
        "flip",
        body=@ontology.patch_stmt([
          @ontology.patch_state(ao, ost, "open"),
          @ontology.patch_set(ao, otg, @ontology.Expr::LitString("G2")),
        ]),
      )
      let t2 = ao.export_transition(
        "close2",
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "closed")]),
      )
      let t3 = ao.export_transition(
        "read_dyn",
        body=@ontology.patch_stmt([
          @ontology.patch_state(ao, ost, "closed"),
          @ontology.patch_set(
            ao,
            oseen,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.field_expr(otg),
              col="n_open",
            ),
          ),
        ]),
      )
      let mod103 = @ontology.SchemaModule::new(
        "m103",
        entities=[ag.build_spec(derived=[d_n]), ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "flip_ctrl",
              t1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="ctrl"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "close_o2",
              t2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "read_dyn_g",
              t3,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="ctrl"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "103_dynamic_derived_read_key_observes_prior_fold_push",
        [mod103],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "group", [
            [("id", @driver.SqlValue::Text("G1"))],
            [("id", @driver.SqlValue::Text("G2"))],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("ctrl")),
              ("grp", @driver.SqlValue::Text("G1")),
              ("target_g", @driver.SqlValue::Text("G1")),
              ("state", @driver.SqlValue::Text("open")),
              ("seen", @driver.SqlValue::Int(99L)),
            ],
            [
              ("id", @driver.SqlValue::Text("o2")),
              ("grp", @driver.SqlValue::Text("G2")),
              ("target_g", @driver.SqlValue::Text("G2")),
              ("state", @driver.SqlValue::Text("open")),
              ("seen", @driver.SqlValue::Int(99L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("order")), "ctrl", "seen"),
            0L,
          )
        },
      )
    }

    // 104: 104_dynamic_match_born_parent_alt_ref_col_in_fold
    {
      let (ag, _eg, (gcode, gn)) = @ontology.define_entity(
        S3Group::Witness,
        "group",
        fn(m) { (m.fact_string("code"), m.derived_int("n_open")) },
      )
      let (ao, _eo, (ogc, ost)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_string("grp_code"),
            m.state_col("state", states=["open", "closed"], initial_states=[
              "open", "closed",
            ]),
          )
        },
      )
      let d_n = ag.define_derived(
        gn,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="order",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("grp_code", parent_ref_col="code"),
          ]),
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
        "close",
        body=@ontology.patch_stmt([@ontology.patch_state(ao, ost, "closed")]),
      )
      let b_g = ag.export_birth(
        "born_g_dyn",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.Expr::LitString("g1"),
              col="n_open",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(ag, gcode, @ontology.Expr::LitString("G2")),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.birth_set(
              ag,
              gcode,
              @ontology.Expr::LitString("G_UNUSED"),
            ),
          ]),
        ),
      )
      let b_obs = ao.export_birth(
        "obs_g_new",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.Expr::LitString("g_new"),
              col="n_open",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(ao, ogc, @ontology.Expr::LitString("G2")),
            @ontology.birth_state(ao, ost, "closed"),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.birth_set(ao, ogc, @ontology.Expr::LitString("G2")),
            @ontology.birth_state(ao, ost, "open"),
          ]),
        ),
      )
      let mod104 = @ontology.SchemaModule::new(
        "m104",
        entities=[
          ag.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_g_code",
                cols=ReadOnlyArray::from_array(["code"]),
              ),
            ],
            derived=[d_n],
          ),
          ao.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_o1",
              t_c,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "born_g_dyn",
              b_g,
              id_expr=@ontology.Expr::LitString("g_new"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "close_o2",
              t_c,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
            @ontology.bind_birth_action(
              "obs_g_new",
              b_obs,
              id_expr=@ontology.Expr::LitString("o_obs"),
              order=Some(@ontology.OrderSpec::ConstOrder(4L)),
              binding_ordinal=4,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "104_dynamic_match_born_parent_alt_ref_col_in_fold",
        [mod104],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "group", [
            [
              ("id", @driver.SqlValue::Text("g1")),
              ("code", @driver.SqlValue::Text("G1")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("o1")),
              ("grp_code", @driver.SqlValue::Text("G1")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("o2")),
              ("grp_code", @driver.SqlValue::Text("G2")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("group")), "g_new", "code"),
            "G2",
          )
          assert_eq(
            s112_get_str(
              s112_row_map(eng.read_table("order")),
              "o_obs",
              "state",
            ),
            "closed",
          )
        },
      )
    }

    // 105: 105_skipped_mid_birth_and_push_push_without_read_preserve_s0
    {
      let (ag, eg, gn) = @ontology.define_entity(S3Group::Witness, "group", fn(
        m,
      ) {
        m.derived_int("n_open")
      })
      let (ao, _eo, (og, opar, ost)) = @ontology.define_entity(
        S3Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(eg, "grp"),
            m.fact_string("parent", nullable=true),
            m.state_col("state", states=["open", "closed"], initial_states=[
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
      let t1 = ao.export_transition(
        "c_o1",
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
            @ontology.patch_state(ao, ost, "closed"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let b2 = ao.export_birth(
        "skip_g2",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="group",
              row_id_expr=@ontology.Expr::LitString("G2"),
              col="n_open",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.birth_set(ao, og, @ontology.Expr::LitString("G2")),
            @ontology.birth_state(ao, ost, "open"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let t3 = ao.export_transition(
        "c_o2",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Gt,
              @ontology.Expr::EntityCol(
                entity="group",
                row_id_expr=@ontology.Expr::LitString("G2"),
                col="n_open",
              ),
              @ontology.Expr::LitInt(0L),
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
      let mod105 = @ontology.SchemaModule::new(
        "m105",
        entities=[ag.build_spec(derived=[d_n]), ao.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "close_o1",
              t1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "skip_g2",
              b2,
              id_expr=@ontology.Expr::LitString("o_g2_skip"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "close_o2",
              t3,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "105_skipped_mid_birth_and_push_push_without_read_preserve_s0",
        [mod105],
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
              ("id", @driver.SqlValue::Text("o_g2")),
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
        },
      )
    }

    // 106: 106_lookup_null_to_nonnull_ptr_and_2hop_scalar_in_both_orders
    {
      let (ae, _ee, (emgr, ename, eout, emname, emtag)) = @ontology.define_entity(
        S3Emp::Witness,
        "emp",
        fn(m) {
          (
            m.registered_self_ref("mgr_id", nullable=true),
            m.registered_string("name"),
            m.registered_string("out", nullable=true),
            m.derived_string("mgr_name", nullable=true),
            m.derived_string("mgr_tag", nullable=true),
          )
        },
      )
      let d_mn = ae.define_derived(
        emname,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("mgr_id"),
          target_entity="emp",
          target_col="name",
        ),
      )
      let d_mt = ae.define_derived(
        emtag,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::IfElse(
            cond=@ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.field_expr(emname),
            ),
            then_expr=@ontology.Expr::LitNull,
            else_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::LitString("TAG:"),
              @ontology.field_expr(emname),
            ),
          ),
        ),
      )
      let t_ptr = ae.export_transition(
        "set_ptr",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, emgr, @ontology.Expr::LitString("mgrA")),
        ]),
      )
      let t_ren = ae.export_transition(
        "ren_mgr",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.Expr::LitString("MGR_NEW")),
        ]),
      )
      let t_cp = ae.export_transition(
        "copy_tag",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.Expr::LitString("DONE")),
          @ontology.patch_set(
            ae,
            eout,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(emname),
                @ontology.Expr::LitString("|"),
              ),
              @ontology.field_expr(emtag),
            ),
          ),
        ]),
      )
      let mod106 = @ontology.SchemaModule::new(
        "m106",
        entities=[ae.build_spec(derived=[d_mn, d_mt])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "set_ptr_e1",
              t_ptr,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "ren_mgr",
              t_ren,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="mgrA"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "set_ptr_e2",
              t_ptr,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e2"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
            @ontology.bind_action(
              "copy_e1",
              t_cp,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
              order=Some(@ontology.OrderSpec::ConstOrder(4L)),
              binding_ordinal=4,
            ),
            @ontology.bind_action(
              "copy_e2",
              t_cp,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e2"),
              order=Some(@ontology.OrderSpec::ConstOrder(5L)),
              binding_ordinal=5,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "106_lookup_null_to_nonnull_ptr_and_2hop_scalar_in_both_orders",
        [mod106],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "emp", [
            [
              ("id", @driver.SqlValue::Text("mgrA")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("MGR_OLD")),
            ],
            [
              ("id", @driver.SqlValue::Text("e1")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("E1")),
            ],
            [
              ("id", @driver.SqlValue::Text("e2")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("E2")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let em = s112_row_map(eng.read_table("emp"))
          assert_eq(s112_get_str(em, "e1", "out"), "MGR_NEW|TAG:MGR_NEW")
          assert_eq(s112_get_str(em, "e2", "out"), "MGR_NEW|TAG:MGR_NEW")
        },
      )
    }

    // 107: 107_lookup_newly_born_host_sees_same_layer_target_update
    {
      let (ae, _ee, (emgr, ename, emname)) = @ontology.define_entity(
        S3Emp::Witness,
        "emp",
        fn(m) {
          (
            m.registered_self_ref("mgr_id", nullable=true),
            m.registered_string("name"),
            m.derived_string("mgr_name", nullable=true),
          )
        },
      )
      let d_mn = ae.define_derived(
        emname,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("mgr_id"),
          target_entity="emp",
          target_col="name",
        ),
      )
      let b_e1 = ae.export_birth(
        "born_e1",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ae, emgr, @ontology.Expr::LitString("mgrA")),
          @ontology.birth_set(ae, ename, @ontology.Expr::LitString("E1")),
        ]),
      )
      let t_ren = ae.export_transition(
        "ren_mgr",
        body=@ontology.patch_stmt([
          @ontology.patch_set(ae, ename, @ontology.Expr::LitString("MGR_NEW")),
        ]),
      )
      let t_cp = ae.export_transition(
        "copy_e2",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            ae,
            ename,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::LitString("copy:"),
              @ontology.Expr::EntityCol(
                entity="emp",
                row_id_expr=@ontology.Expr::LitString("e1"),
                col="mgr_name",
              ),
            ),
          ),
        ]),
      )
      let mod107 = @ontology.SchemaModule::new(
        "m107",
        entities=[ae.build_spec(derived=[d_mn])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_birth_action(
              "born_e1",
              b_e1,
              id_expr=@ontology.Expr::LitString("e1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "ren_mgr",
              t_ren,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="mgrA"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "copy_e2",
              t_cp,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="e2"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "107_lookup_newly_born_host_sees_same_layer_target_update",
        [mod107],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "emp", [
            [
              ("id", @driver.SqlValue::Text("mgrA")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("MGR_OLD")),
            ],
            [
              ("id", @driver.SqlValue::Text("e2")),
              ("mgr_id", @driver.SqlValue::Null),
              ("name", @driver.SqlValue::Text("E2_OLD")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("emp")), "e2", "name"),
            "copy:MGR_NEW",
          )
        },
      )
    }

    // 108: 108_grouped_aggregate_over_scalar_derived_column_in_fold
    {
      let (ac, ec, ctot) = @ontology.define_entity(S3Cart::Witness, "cart", fn(
        m,
      ) {
        m.derived_int("total")
      })
      let (al, _el, (_lc, lu, lp, lamt)) = @ontology.define_entity(
        S3Line::Witness,
        "line",
        fn(m) {
          (
            m.fact_ref(ec, "cart_id"),
            m.registered_int("units"),
            m.fact_int("price"),
            m.derived_int("amount"),
          )
        },
      )
      let d_amt = al.define_derived(
        lamt,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(lu),
            @ontology.field_expr(lp),
          ),
        ),
      )
      let d_tot = ac.define_derived(
        ctot,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="line",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("cart_id"),
          ]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(lamt)),
          filter=None,
        ),
      )
      let t_bump = al.export_transition(
        "bump",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.Expr::EntityCol(
              entity="cart",
              row_id_expr=@ontology.Expr::LitString("c1"),
              col="total",
            ),
            @ontology.Expr::LitInt(30L),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_set(
              al,
              lu,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(lu),
                @ontology.Expr::LitInt(1L),
              ),
            ),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod108 = @ontology.SchemaModule::new(
        "m108",
        entities=[
          ac.build_spec(derived=[d_tot]),
          al.build_spec(derived=[d_amt]),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "bump_l1",
              t_bump,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="l1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "bump_l2",
              t_bump,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="l2"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "108_grouped_aggregate_over_scalar_derived_column_in_fold",
        [mod108],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "cart", [
            [("id", @driver.SqlValue::Text("c1"))],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "line", [
            [
              ("id", @driver.SqlValue::Text("l1")),
              ("cart_id", @driver.SqlValue::Text("c1")),
              ("units", @driver.SqlValue::Int(1L)),
              ("price", @driver.SqlValue::Int(10L)),
            ],
            [
              ("id", @driver.SqlValue::Text("l2")),
              ("cart_id", @driver.SqlValue::Text("c1")),
              ("units", @driver.SqlValue::Int(1L)),
              ("price", @driver.SqlValue::Int(10L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let lm = s112_row_map(eng.read_table("line"))
          let cm = s112_row_map(eng.read_table("cart"))
          assert_eq(s112_get_int(lm, "l1", "units"), 2L)
          assert_eq(s112_get_int(lm, "l2", "units"), 1L)
          assert_eq(s112_get_int(cm, "c1", "total"), 30L)
        },
      )
    }

    // 111: 111_match_up_fk_alt_parent_ref_col_ignores_decoy_pk
    {
      let (ap, ep, (_pcode, pst)) = @ontology.define_entity(
        S3Parent::Witness,
        "parent",
        fn(m) {
          (
            m.fact_string("code"),
            m.state_col("state", states=["unpaid", "paid"], initial_states=[
              "unpaid",
            ]),
          )
        },
      )
      let (apy, epy, (_pyp, pyst)) = @ontology.define_entity(
        S3Pay::Witness,
        "pay",
        fn(m) {
          (
            m.fact_ref(ep, "parent_code", parent_ref_col="code"),
            m.state_col("state", states=["open", "paid"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let mod111 = @ontology.SchemaModule::new(
        "m111",
        entities=[
          ap.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_p_code111",
              cols=ReadOnlyArray::from_array(["code"]),
            ),
          ]),
          apy.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "settle_pay",
              apy.export_transition(
                "sp",
                from_states=Some(["open"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(apy, pyst, "paid"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="pay1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "pay_marks_parent",
            epy,
            cause_state="paid",
            ap.export_transition(
              "mp",
              from_states=Some(["unpaid"]),
              body=@ontology.patch_stmt([@ontology.patch_state(ap, pst, "paid")]),
            ),
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="parent_code",
              parent_ref_col="code",
            ),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "111_match_up_fk_alt_parent_ref_col_ignores_decoy_pk",
        [mod111],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "parent", [
            [
              ("id", @driver.SqlValue::Text("p1")),
              ("code", @driver.SqlValue::Text("VIP")),
              ("state", @driver.SqlValue::Text("unpaid")),
            ],
            [
              ("id", @driver.SqlValue::Text("VIP")),
              ("code", @driver.SqlValue::Text("decoy")),
              ("state", @driver.SqlValue::Text("unpaid")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "pay", [
            [
              ("id", @driver.SqlValue::Text("pay1")),
              ("parent_code", @driver.SqlValue::Text("VIP")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let pm = s112_row_map(eng.read_table("parent"))
          assert_eq(s112_get_str(pm, "p1", "state"), "paid")
          assert_eq(s112_get_str(pm, "VIP", "state"), "unpaid")
        },
      )
    }

    // 112: 112_match_key_or_born_creates_once_then_updates_registered_cols
    let (aw, ew, (wcur, wbal)) = @ontology.define_entity(
      S3Wallet::Witness,
      "wallet",
      fn(m) { (m.fact_string("currency"), m.registered_int("bal")) },
    )
    let (aa, _ea, awid) = @ontology.define_entity(S3Audit::Witness, "audit", fn(
      m,
    ) {
      m.fact_ref(ew, "wallet_id")
    })
    let b_c1 = aw.export_birth(
      "contrib_1",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(aw, wcur, @ontology.Expr::LitString("JPY")),
          @ontology.birth_set(aw, wbal, @ontology.Expr::LitInt(30L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_set(
            aw,
            wbal,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(wbal),
              @ontology.Expr::LitInt(30L),
            ),
          ),
        ]),
      ),
    )
    let b_c2 = aw.export_birth(
      "contrib_2",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(aw, wcur, @ontology.Expr::LitString("USD")),
          @ontology.birth_set(aw, wbal, @ontology.Expr::LitInt(50L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_set(
            aw,
            wbal,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(wbal),
              @ontology.Expr::LitInt(50L),
            ),
          ),
        ]),
      ),
    )
    let b_aud = aa.export_birth(
      "aud",
      body=@ontology.patch_stmt([
        @ontology.birth_set(aa, awid, @ontology.Expr::CausePk),
      ]),
    )
    let mod112 = @ontology.SchemaModule::new(
      "m112",
      entities=[aw.build_spec(), aa.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("run", actions=[
          @ontology.bind_birth_action(
            "contrib_1",
            b_c1,
            id_expr=@ontology.Expr::LitString("w1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
          @ontology.bind_birth_action(
            "contrib_2",
            b_c2,
            id_expr=@ontology.Expr::LitString("w1"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_birth_on_born(
          "on_wallet_born",
          ew,
          b_aud,
          id_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString("aud_"),
            @ontology.Expr::CausePk,
          ),
        ),
      ],
    )
    s112_run_pg_shuffles(
      pg,
      "112_match_key_or_born_creates_once_then_updates_registered_cols",
      [mod112],
      "run",
      fn(_eng) { () },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let wm = s112_row_map(eng.read_table("wallet"))
        let am = s112_row_map(eng.read_table("audit"))
        assert_eq(s112_get_str(wm, "w1", "currency"), "JPY")
        assert_eq(s112_get_int(wm, "w1", "bal"), 80L)
        assert_eq(am.length(), 1)
        assert_eq(s112_get_str(am, "aud_w1", "wallet_id"), "w1")
      },
    )
  })
}

///|
async test "engine_core: real PostgreSQL 18 concurrent 40001 serialization_failure bounded retry" {
  @driver.with_isolated_pg_db("eng_ssi_40001", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (ab, _eb, (_btag, bval)) = @ontology.define_entity(
      S3Box::Witness,
      "ssi_box",
      fn(m) { (m.registered_string("tag"), m.registered_int("val")) },
    )
    let t_add = ab.export_transition(
      "bump_by_tag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          ab,
          bval,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(bval),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let mod_ssi = @ontology.SchemaModule::new(
      "m_ssi",
      entities=[ab.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("bump_all", actions=[
          @ontology.bind_action(
            "a_bump",
            t_add,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="tag",
              scalar=@ontology.ScalarRef::ConstScalar("HOT"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
    )
    let plan = @plan.compile_modules([mod_ssi])
    // Predicate update MUST be statically compiled as Serializable (D-04.1)
    assert_eq(
      plan.interaction("bump_all").unwrap().isolation,
      @plan.IsolationLevel::Serializable,
    )
    let eng = @engine.Engine::open(pg, plan, max_retries=10)
    eng.seed_rows(@kernel.Cap::mint(), "ssi_box", [
      [
        ("id", @driver.SqlValue::Text("r1")),
        ("tag", @driver.SqlValue::Text("HOT")),
        ("val", @driver.SqlValue::Int(0L)),
      ],
    ])

    // Run 4 concurrent Serializable dispatches hitting the same row — PG 18 triggers real 40001
    // serialization failures and Engine::dispatch deterministically retries to exact sum = 4!
    let results : Array[@engine.DispatchResult] = []
    @async.with_task_group(group => {
      for _i = 0; _i < 4; _i = _i + 1 {
        group.spawn_bg(async fn() {
          let r = eng.dispatch("bump_all")
          results.push(r)
        })
      }
    })
    assert_eq(results.length(), 4)
    let rows = eng.read_table("ssi_box")
    assert_eq(rows[0].get("val"), Some(@driver.SqlValue::Int(4L)))
  })
}
