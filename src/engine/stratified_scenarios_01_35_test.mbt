///|
// Authoritative Stratified Folding Scenarios 01..35 on real PostgreSQL 18 (native + js).
// 1-to-1 faithful mirror of `docs/target-owned-sql-engine/reference/stratified_semantics_oracle.py`.
enum S1Slot {
  Witness
}

///|
enum S1Booking {
  Witness
}

///|
enum S1Demand {
  Witness
}

///|
enum S1App {
  Witness
}

///|
enum S1Order {
  Witness
}

///|
enum S1Refund {
  Witness
}

///|
enum S1Acct {
  Witness
}

///|
enum S1Entry {
  Witness
}

///|
enum S1User {
  Witness
}

///|
enum S1Service {
  Witness
}

///|
enum S1Member {
  Witness
}

///|
enum S1Unit {
  Witness
}

///|
enum S1WarP {
  Witness
}

///|
enum S1WarN {
  Witness
}

///|
enum S1Pay {
  Witness
}

///|
enum S1Mid {
  Witness
}

///|
enum S1EntA {
  Witness
}

///|
enum S1EntB {
  Witness
}

///|
enum S1Escrow {
  Witness
}

///|
enum S1Org {
  Witness
}

///|
enum S1Student {
  Witness
}

///|
enum S1Class {
  Witness
}

///|
enum S1Enroll {
  Witness
}

///|
fn build_seat_module(ordered : Bool) -> @ontology.SchemaModule {
  let (auth_slot, ent_slot, (s_cap, s_taken)) = @ontology.define_entity(
    S1Slot::Witness,
    "slot",
    fn(m) {
      let cap = m.fact_int("cap")
      let taken = m.derived_int("taken")
      (cap, taken)
    },
  )
  let (auth_bk, _ent_bk, (b_slot, b_state)) = @ontology.define_entity(
    S1Booking::Witness,
    "booking",
    fn(m) {
      let sl = m.fact_ref(ent_slot, "slot")
      let st = m.state_col("state", states=["held", "declined"], initial_states=[
        "held", "declined",
      ])
      (sl, st)
    },
  )
  let d_taken = auth_slot.define_derived(
    s_taken,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="booking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_state),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let b_book = auth_bk.export_birth(
    "book_batch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("s"),
          col="taken",
        ),
        @ontology.Expr::EntityCol(
          entity="slot",
          row_id_expr=@ontology.Expr::LitString("s"),
          col="cap",
        ),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::LitString("s")),
        @ontology.birth_state(auth_bk, b_state, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::LitString("s")),
        @ontology.birth_state(auth_bk, b_state, "declined"),
      ]),
    ),
  )
  let _ = s_cap
  @ontology.SchemaModule::new(
    "m_seat",
    entities=[auth_slot.build_spec(derived=[d_taken]), auth_bk.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_birth_action(
          "book_batch",
          b_book,
          id_expr=@ontology.Expr::ArgField("u"),
          order=if ordered {
            Some(@ontology.OrderSpec::ConstOrder(0L))
          } else {
            None
          },
          is_batch=true,
        ),
      ]),
    ],
  )
}

///|
fn build_refund_alloc_module(ordered : Bool) -> @ontology.SchemaModule {
  let (auth_ord, ent_ord, o_refunding) = @ontology.define_entity(
    S1Order::Witness,
    "order",
    fn(m) { m.derived_int("refunding") },
  )
  let (auth_ref, _ent_ref, (r_ord, r_amt)) = @ontology.define_entity(
    S1Refund::Witness,
    "refund",
    fn(m) {
      let o = m.fact_ref(ent_ord, "order")
      let a = m.fact_int("amount")
      (o, a)
    },
  )
  let d_ref = auth_ord.define_derived(
    o_refunding,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="refund",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("order")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(r_amt)),
      filter=None,
    ),
  )
  let left_expr = @ontology.Expr::Binary(
    @ontology.BinaryOp::Sub,
    @ontology.Expr::LitInt(100L),
    @ontology.Expr::EntityCol(
      entity="order",
      row_id_expr=@ontology.Expr::LitString("o"),
      col="refunding",
    ),
  )
  let take_expr = @ontology.Expr::Binary(
    @ontology.BinaryOp::Min,
    @ontology.Expr::ArgField("amt"),
    left_expr,
  )
  let b_alloc = auth_ref.export_birth(
    "alloc_batch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        take_expr,
        @ontology.Expr::LitInt(0L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_ref, r_ord, @ontology.Expr::LitString("o")),
        @ontology.birth_set(auth_ref, r_amt, take_expr),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  @ontology.SchemaModule::new(
    "m_alloc",
    entities=[auth_ord.build_spec(derived=[d_ref]), auth_ref.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_birth_action(
          "alloc_batch",
          b_alloc,
          id_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString("r"),
            @ontology.Expr::ArgField("k"),
          ),
          order=if ordered {
            Some(@ontology.OrderSpec::ConstOrder(0L))
          } else {
            None
          },
          is_batch=true,
        ),
      ]),
    ],
  )
}

///|
fn build_wallet_module(
  ordered : Bool,
  with_after : Bool,
) -> @ontology.SchemaModule {
  let (auth_acct, ent_acct, a_bal) = @ontology.define_entity(
    S1Acct::Witness,
    "acct",
    fn(m) { m.derived_int("bal") },
  )
  let (auth_ent, _ent_ent, (e_acct, e_delta, e_after)) = @ontology.define_entity(
    S1Entry::Witness,
    "entry",
    fn(m) {
      let ac = m.fact_ref(ent_acct, "acct")
      let d = m.fact_int("delta")
      let af = m.fact_int("after", nullable=true)
      (ac, d, af)
    },
  )
  let d_bal = auth_acct.define_derived(
    a_bal,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="entry",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("acct")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(e_delta)),
      filter=None,
    ),
  )
  let patches : Array[@ontology.FieldPatch] = [
    @ontology.birth_set(auth_ent, e_acct, @ontology.Expr::LitString("w")),
    @ontology.birth_set(auth_ent, e_delta, @ontology.Expr::ArgField("d")),
  ]
  if with_after {
    patches.push(
      @ontology.birth_set(
        auth_ent,
        e_after,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::EntityCol(
            entity="acct",
            row_id_expr=@ontology.Expr::LitString("w"),
            col="bal",
          ),
          @ontology.Expr::ArgField("d"),
        ),
      ),
    )
  }
  let b_credit = auth_ent.export_birth(
    "credit_batch",
    body=@ontology.patch_stmt(patches),
  )
  @ontology.SchemaModule::new(
    "m_wallet",
    entities=[auth_acct.build_spec(derived=[d_bal]), auth_ent.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_birth_action(
          "credit_batch",
          b_credit,
          id_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString("e"),
            @ontology.Expr::ArgField("k"),
          ),
          order=if ordered {
            Some(@ontology.OrderSpec::ConstOrder(0L))
          } else {
            None
          },
          is_batch=true,
        ),
      ]),
    ],
  )
}

///|
fn build_ban_diamond_module(ordered : Bool) -> @ontology.SchemaModule {
  let (auth_u, ent_u, u_st) = @ontology.define_entity(S1User::Witness, "user", fn(
    m,
  ) {
    m.state_col("state", states=["ok", "banned"], initial_states=["ok"])
  })
  let (auth_s, ent_s, s_st) = @ontology.define_entity(
    S1Service::Witness,
    "service",
    fn(m) {
      m.state_col("state", states=["on", "suspended"], initial_states=["on"])
    },
  )
  let (auth_m, ent_m, m_st) = @ontology.define_entity(
    S1Member::Witness,
    "member",
    fn(m) {
      m.state_col("state", states=["in", "removed"], initial_states=["in"])
    },
  )
  let (auth_o, _ent_o, (o_st, o_rsn)) = @ontology.define_entity(
    S1Order::Witness,
    "order",
    fn(m) {
      let st = m.state_col("state", states=["pending", "cancelled"], initial_states=[
        "pending",
      ])
      let rsn = m.registered_string("reason", nullable=true)
      (st, rsn)
    },
  )
  let t_ban = auth_u.export_transition(
    "ban_u",
    valid_from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "banned")]),
  )
  let t_susp = auth_s.export_transition(
    "suspend_svc",
    valid_from_states=Some(["on"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "suspended")]),
  )
  let t_rem = auth_m.export_transition(
    "remove_mem",
    valid_from_states=Some(["in"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_m, m_st, "removed")]),
  )
  fn cancel_t(rsn : String) -> @ontology.NamedTransition[S1Order, Unit] {
    auth_o.export_transition(
      "cancel_\{rsn}",
      valid_from_states=Some(["pending"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(o_st),
          @ontology.Expr::LitString("pending"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_o, o_st, "cancelled"),
          @ontology.patch_set(auth_o, o_rsn, @ontology.Expr::LitString(rsn)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
  }
  let t_c_svc = cancel_t("service_suspended")
  let t_c_mem = cancel_t("member_removed")
  @ontology.SchemaModule::new(
    "m_ban",
    entities=[
      auth_u.build_spec(),
      auth_s.build_spec(),
      auth_m.build_spec(),
      auth_o.build_spec(),
    ],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "ban_u",
          t_ban,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "suspend_svc",
        ent_u,
        cause_state="banned",
        t_susp,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="s"),
      ),
      @ontology.bind_transition_on_enter(
        "remove_mem",
        ent_u,
        cause_state="banned",
        t_rem,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="m"),
      ),
      @ontology.bind_transition_on_enter(
        "Order.cancel:service_suspended",
        ent_s,
        cause_state="suspended",
        t_c_svc,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(0L))
        } else {
          None
        },
        binding_ordinal=0,
      ),
      @ontology.bind_transition_on_enter(
        "Order.cancel:member_removed",
        ent_m,
        cause_state="removed",
        t_c_mem,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(1L))
        } else {
          None
        },
        binding_ordinal=1,
      ),
    ],
  )
}

///|
fn build_close_user_module(
  ordered : Bool,
  has_neq_check : Bool,
) -> @ontology.SchemaModule {
  let (auth_u, ent_u, u_st) = @ontology.define_entity(S1User::Witness, "user", fn(
    m,
  ) {
    m.state_col("state", states=["ok", "closing"], initial_states=["ok"])
  })
  let (auth_b, _ent_b, (_b_buy, _b_sel, b_st, b_rsn)) = @ontology.define_entity(
    S1Booking::Witness,
    "booking",
    fn(m) {
      let buy = m.fact_string("buyer")
      let sel = m.fact_string("seller")
      let st = m.state_col("state", states=["asked", "rejected"], initial_states=[
        "asked",
      ])
      let rsn = m.registered_string("reason", nullable=true)
      (buy, sel, st, rsn)
    },
  )
  let t_close = auth_u.export_transition(
    "close_u",
    valid_from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "closing")]),
  )
  fn rej_t(rsn : String) -> @ontology.NamedTransition[S1Booking, Unit] {
    auth_b.export_transition(
      "rej_\{rsn}",
      valid_from_states=Some(["asked"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_st),
          @ontology.Expr::LitString("asked"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_b, b_st, "rejected"),
          @ontology.patch_set(auth_b, b_rsn, @ontology.Expr::LitString(rsn)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
  }
  let checks : Array[@ontology.CheckConstraint] = if has_neq_check {
    [
      @ontology.CheckConstraint::NeqCols(
        name="chk_buyer_neq_seller",
        col_a="buyer",
        col_b="seller",
      ),
    ]
  } else {
    []
  }
  @ontology.SchemaModule::new(
    "m_close_user",
    entities=[auth_u.build_spec(), auth_b.build_spec(checks~)],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "close_u",
          t_close,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "rule_buyer",
        ent_u,
        cause_state="closing",
        rej_t("user_deactivated"),
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(0L))
        } else {
          None
        },
        binding_ordinal=0,
      ),
      @ontology.bind_transition_on_enter(
        "rule_seller",
        ent_u,
        cause_state="closing",
        rej_t("counterparty_deactivated"),
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="seller",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(1L))
        } else {
          None
        },
        binding_ordinal=1,
      ),
    ],
  )
}

///|
fn build_bank_module(ledger : Bool, ordered : Bool) -> @ontology.SchemaModule {
  if ledger {
    let (auth_a, ent_a, a_bal) = @ontology.define_entity(
      S1Acct::Witness,
      "acct",
      fn(m) { m.derived_int("bal") },
    )
    let (auth_e, _ent_e, (e_acct, e_delta)) = @ontology.define_entity(
      S1Entry::Witness,
      "entry",
      fn(m) { (m.fact_ref(ent_a, "acct"), m.fact_int("delta")) },
    )
    let d_bal = auth_a.define_derived(
      a_bal,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="entry",
        group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("acct")]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(e_delta)),
        filter=None,
      ),
    )
    let b_in = auth_e.export_birth(
      "in",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_e, e_acct, @ontology.Expr::LitString("w")),
        @ontology.birth_set(auth_e, e_delta, @ontology.Expr::LitInt(50L)),
      ]),
    )
    let b_out = auth_e.export_birth(
      "out",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::EntityCol(
            entity="acct",
            row_id_expr=@ontology.Expr::LitString("w"),
            col="bal",
          ),
          @ontology.Expr::LitInt(120L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.birth_set(auth_e, e_acct, @ontology.Expr::LitString("w")),
          @ontology.birth_set(auth_e, e_delta, @ontology.Expr::LitInt(-120L)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    @ontology.SchemaModule::new(
      "m_bank_ledger",
      entities=[auth_a.build_spec(derived=[d_bal]), auth_e.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("run", actions=[
          @ontology.bind_birth_action(
            "in",
            b_in,
            id_expr=@ontology.Expr::LitString("in"),
            order=if ordered {
              Some(@ontology.OrderSpec::ConstOrder(0L))
            } else {
              None
            },
            binding_ordinal=0,
          ),
          @ontology.bind_birth_action(
            "out",
            b_out,
            id_expr=@ontology.Expr::LitString("out"),
            order=if ordered {
              Some(@ontology.OrderSpec::ConstOrder(1L))
            } else {
              None
            },
            binding_ordinal=1,
          ),
        ]),
      ],
    )
  } else {
    let (auth_a, _ent_a, a_bal) = @ontology.define_entity(
      S1Acct::Witness,
      "acct",
      fn(m) { m.registered_int("bal") },
    )
    let t_in = auth_a.export_transition(
      "in",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_bal, @ontology.Expr::LitInt(50L)),
      ]),
    )
    let t_out = auth_a.export_transition(
      "out",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(a_bal),
          @ontology.Expr::LitInt(120L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_a, a_bal, @ontology.Expr::LitInt(-120L)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    @ontology.SchemaModule::new("m_bank_reg", entities=[auth_a.build_spec()], interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "in",
          t_in,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="w"),
          order=if ordered {
            Some(@ontology.OrderSpec::ConstOrder(0L))
          } else {
            None
          },
          binding_ordinal=0,
        ),
        @ontology.bind_action(
          "out",
          t_out,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="w"),
          order=if ordered {
            Some(@ontology.OrderSpec::ConstOrder(1L))
          } else {
            None
          },
          binding_ordinal=1,
        ),
      ]),
    ])
  }
}

///|
fn build_uneven_diamond_module(kind : String) -> @ontology.SchemaModule {
  let (auth_u, ent_u, u_st) = @ontology.define_entity(S1User::Witness, "user", fn(
    m,
  ) {
    m.state_col("state", states=["ok", "banned"], initial_states=["ok"])
  })
  let (auth_s, ent_s, s_st) = @ontology.define_entity(
    S1Service::Witness,
    "service",
    fn(m) {
      m.state_col("state", states=["on", "suspended"], initial_states=["on"])
    },
  )
  let (auth_m, ent_m, m_st) = @ontology.define_entity(S1Mid::Witness, "mid", fn(
    m,
  ) {
    m.state_col("state", states=["off", "on"], initial_states=["off"])
  })
  let (auth_o, ent_o, (o_st, o_rsn)) = @ontology.define_entity(
    S1Order::Witness,
    "order",
    fn(m) {
      let st = m.state_col(
        "state",
        states=["pending", "cancelled", "archived"],
        initial_states=["pending"],
      )
      let rsn = m.registered_string("reason", nullable=true)
      (st, rsn)
    },
  )
  let t_ban = auth_u.export_transition(
    "ban",
    valid_from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "banned")]),
  )
  let t_s = auth_s.export_transition(
    "s",
    valid_from_states=Some(["on"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "suspended")]),
  )
  let t_mid = auth_m.export_transition(
    "x",
    valid_from_states=Some(["off"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_m, m_st, "on")]),
  )
  let t_arch = auth_o.export_transition(
    "archive",
    from_states=Some(["cancelled"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "archived")]),
  )
  fn cancel_strict(why : String) -> @ontology.NamedTransition[S1Order, Unit] {
    auth_o.export_transition(
      "cancel_\{why}",
      valid_from_states=Some(["pending"]),
      transition_tag=Some("cancel"),
      reached_state=Some("cancelled"),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(o_st),
          @ontology.Expr::LitString("pending"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_o, o_st, "cancelled"),
          @ontology.patch_set(auth_o, o_rsn, @ontology.Expr::LitString(why)),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="guard_failed",
          branch_ordinal=0,
        ),
      ),
    )
  }
  let rules : Array[@ontology.CascadeRuleDecl] = [
    @ontology.bind_transition_on_enter(
      "s",
      ent_u,
      cause_state="banned",
      t_s,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="s"),
    ),
    @ontology.bind_transition_on_enter(
      "user_banned",
      ent_u,
      cause_state="banned",
      cancel_strict("user_banned"),
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
      order=Some(@ontology.OrderSpec::ConstOrder(0L)),
      binding_ordinal=0,
    ),
  ]
  if kind != "left" {
    rules.push(
      @ontology.bind_transition_on_enter(
        "service_suspended",
        ent_s,
        cause_state="suspended",
        cancel_strict("service_suspended"),
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
    )
  } else {
    rules.push(
      @ontology.bind_transition_on_enter(
        "x",
        ent_s,
        cause_state="suspended",
        t_mid,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="m"),
      ),
    )
    rules.push(
      @ontology.bind_transition_on_enter(
        "archive",
        ent_o,
        cause_state="cancelled",
        t_arch,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
      ),
    )
    rules.push(
      @ontology.bind_transition_on_enter(
        "service_suspended",
        ent_m,
        cause_state="on",
        cancel_strict("service_suspended"),
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
    )
  }
  @ontology.SchemaModule::new(
    "m_uneven",
    entities=[
      auth_u.build_spec(),
      auth_s.build_spec(),
      auth_m.build_spec(),
      auth_o.build_spec(),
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
    cascade_rules=rules,
  )
}

///|
fn build_multi_user_close_module(ordered : Bool) -> @ontology.SchemaModule {
  let (auth_org, ent_org, org_st) = @ontology.define_entity(
    S1Org::Witness,
    "org",
    fn(m) {
      m.state_col("state", states=["active", "dissolved"], initial_states=[
        "active",
      ])
    },
  )
  let (auth_u, ent_u, (_u_org, u_st)) = @ontology.define_entity(
    S1User::Witness,
    "user",
    fn(m) {
      (
        m.fact_ref(ent_org, "org_id"),
        m.state_col("state", states=["ok", "closing"], initial_states=["ok"]),
      )
    },
  )
  let (auth_b, _ent_b, (_b_buy, _b_sel, b_st, b_rsn)) = @ontology.define_entity(
    S1Booking::Witness,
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
  let t_dis = auth_org.export_transition(
    "dissolve",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_org, org_st, "dissolved"),
    ]),
  )
  let t_uc = auth_u.export_transition(
    "org_close_users",
    from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "closing")]),
  )
  fn mk_rej(rsn : String) -> @ontology.NamedTransition[S1Booking, Unit] {
    auth_b.export_transition(
      "multi_rej_\{rsn}",
      valid_from_states=Some(["asked"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_st),
          @ontology.Expr::LitString("asked"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_b, b_st, "rejected"),
          @ontology.patch_set(auth_b, b_rsn, @ontology.Expr::LitString(rsn)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
  }
  @ontology.SchemaModule::new(
    "m_multi_u",
    entities=[
      auth_org.build_spec(),
      auth_u.build_spec(),
      auth_b.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="chk_multi_buyer_neq_seller",
          col_a="buyer",
          col_b="seller",
        ),
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new("run", actions=[
        @ontology.bind_action(
          "dissolve",
          t_dis,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="org1"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "org_close_users",
        ent_org,
        cause_state="dissolved",
        t_uc,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="org_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "multi_rule_buyer",
        ent_u,
        cause_state="closing",
        mk_rej("user_deactivated"),
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(0L))
        } else {
          None
        },
        binding_ordinal=0,
      ),
      @ontology.bind_transition_on_enter(
        "multi_rule_seller",
        ent_u,
        cause_state="closing",
        mk_rej("counterparty_deactivated"),
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="seller",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=if ordered {
          Some(@ontology.OrderSpec::ConstOrder(1L))
        } else {
          None
        },
        binding_ordinal=1,
      ),
    ],
  )
}

///|
async test "stratified_112: scenarios 01..35 on real PG 18 (native + js)" {
  @driver.with_isolated_pg_db("s112_01_35", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // 01: 01_batch_quota_unordered
    s112_assert_compile_needs_order("01_batch_quota_unordered", [
      build_seat_module(false),
    ])

    // 02: 02_batch_quota_ordered
    s112_run_pg_shuffles(
      pg,
      "02_batch_quota_ordered",
      [build_seat_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "slot", [
          [
            ("id", @driver.SqlValue::Text("s")),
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
                Map([("u", @driver.SqlValue::Text("u1"))]),
                Map([("u", @driver.SqlValue::Text("u2"))]),
              ],
            ),
          ]),
          shuffle_seed=Some(seed),
        )
      },
      async fn(eng, _res) {
        let m = s112_row_map(eng.read_table("booking"))
        assert_eq(s112_get_str(m, "u1", "state"), "held")
        assert_eq(s112_get_str(m, "u2", "state"), "declined")
      },
    )

    // 03: 03_demand_fill_and_close_rest_isolated_per_demand
    let (auth_d3, ent_d3, (d3_st, d3_rsn, d3_taken)) = @ontology.define_entity(
      S1Demand::Witness,
      "demand",
      fn(m) {
        (
          m.state_col("state", states=["open", "ended"], initial_states=["open"]),
          m.registered_string("reason", nullable=true),
          m.derived_int("taken"),
        )
      },
    )
    let (auth_a3, ent_a3, (_a3_dem, a3_st)) = @ontology.define_entity(
      S1App::Witness,
      "app",
      fn(m) {
        (
          m.fact_ref(ent_d3, "demand"),
          m.state_col("state", states=["pending", "selected", "not_selected"], initial_states=[
            "pending",
          ]),
        )
      },
    )
    let d3_taken_def = auth_d3.define_derived(
      d3_taken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="app",
        group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("demand")]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(a3_st),
            @ontology.Expr::LitString("selected"),
          ),
        ),
      ),
    )
    let t_fill3 = auth_d3.export_shared_transition(
      "fill_demand_cert",
      valid_from_states=Some(["open"]),
      transition_tag=Some("end"),
      reached_state=Some("ended"),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(d3_st),
            @ontology.Expr::LitString("open"),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.field_expr(d3_taken),
            @ontology.Expr::LitInt(2L),
          ),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_d3, d3_st, "ended"),
          @ontology.patch_set(
            auth_d3,
            d3_rsn,
            @ontology.Expr::LitString("filled"),
          ),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let t_sel3 = auth_a3.export_transition(
      "sel",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a3, a3_st, "selected"),
      ]),
    )
    let t_close_app3 = auth_a3.export_transition(
      "close_rest_apps",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a3, a3_st, "not_selected"),
      ]),
    )
    let mod3 = @ontology.SchemaModule::new(
      "m_03",
      entities=[
        auth_d3.build_spec(derived=[d3_taken_def]),
        auth_a3.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("run", actions=[
          @ontology.bind_action(
            "sel_x",
            t_sel3,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x"),
          ),
          @ontology.bind_action(
            "sel_y",
            t_sel3,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="y"),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_shared_transition_on_enter(
          "fill_demand",
          ent_a3,
          cause_state="selected",
          t_fill3,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="demand",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "close_rest_apps",
          ent_d3,
          cause_state="ended",
          t_close_app3,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="demand",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )
    s112_run_pg_shuffles(
      pg,
      "03_demand_fill_and_close_rest_isolated_per_demand",
      [mod3],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "demand", [
          [
            ("id", @driver.SqlValue::Text("d")),
            ("state", @driver.SqlValue::Text("open")),
          ],
          [
            ("id", @driver.SqlValue::Text("d_other")),
            ("state", @driver.SqlValue::Text("open")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "app", [
          [
            ("id", @driver.SqlValue::Text("x")),
            ("demand", @driver.SqlValue::Text("d")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
          [
            ("id", @driver.SqlValue::Text("y")),
            ("demand", @driver.SqlValue::Text("d")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
          [
            ("id", @driver.SqlValue::Text("z")),
            ("demand", @driver.SqlValue::Text("d")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
          [
            ("id", @driver.SqlValue::Text("other_pending")),
            ("demand", @driver.SqlValue::Text("d_other")),
            ("state", @driver.SqlValue::Text("pending")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let dm = s112_row_map(eng.read_table("demand"))
        let am = s112_row_map(eng.read_table("app"))
        assert_eq(s112_get_str(dm, "d", "state"), "ended")
        assert_eq(s112_get_str(dm, "d", "reason"), "filled")
        assert_eq(s112_get_str(am, "other_pending", "state"), "pending")
        assert_eq(s112_get_str(am, "x", "state"), "selected")
        assert_eq(s112_get_str(am, "y", "state"), "selected")
        assert_eq(s112_get_str(am, "z", "state"), "not_selected")
      },
    )

    // 04-05: refund allocation
    s112_assert_compile_needs_order("04_refund_alloc_unordered", [
      build_refund_alloc_module(false),
    ])
    s112_run_pg_shuffles(
      pg,
      "05_refund_alloc_ordered",
      [build_refund_alloc_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [("id", @driver.SqlValue::Text("o"))],
        ])
      },
      fn(seed) {
        @engine.DispatchInput::new(
          batch_items=Map([
            (
              "alloc_batch",
              [
                Map([
                  ("k", @driver.SqlValue::Text("1")),
                  ("amt", @driver.SqlValue::Int(60L)),
                ]),
                Map([
                  ("k", @driver.SqlValue::Text("2")),
                  ("amt", @driver.SqlValue::Int(60L)),
                ]),
                Map([
                  ("k", @driver.SqlValue::Text("3")),
                  ("amt", @driver.SqlValue::Int(60L)),
                ]),
              ],
            ),
          ]),
          shuffle_seed=Some(seed),
        )
      },
      async fn(eng, _res) {
        let rm = s112_row_map(eng.read_table("refund"))
        assert_eq(rm.length(), 2)
        assert_eq(s112_get_int(rm, "r1", "amount"), 60L)
        assert_eq(s112_get_int(rm, "r2", "amount"), 40L)
      },
    )

    // 06-08: wallet ledger
    s112_assert_compile_needs_order("06_wallet_balance_after_unordered", [
      build_wallet_module(false, true),
    ])
    s112_run_pg_shuffles(
      pg,
      "07_wallet_balance_after_ordered",
      [build_wallet_module(true, true)],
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
      fn(seed) {
        @engine.DispatchInput::new(
          batch_items=Map([
            (
              "credit_batch",
              [
                Map([
                  ("k", @driver.SqlValue::Text("1")),
                  ("d", @driver.SqlValue::Int(30L)),
                ]),
                Map([
                  ("k", @driver.SqlValue::Text("2")),
                  ("d", @driver.SqlValue::Int(50L)),
                ]),
              ],
            ),
          ]),
          shuffle_seed=Some(seed),
        )
      },
      async fn(eng, _res) {
        let am = s112_row_map(eng.read_table("acct"))
        let em = s112_row_map(eng.read_table("entry"))
        assert_eq(s112_get_int(am, "w", "bal"), 180L)
        assert_eq(s112_get_int(em, "e1", "after"), 130L)
        assert_eq(s112_get_int(em, "e2", "after"), 180L)
      },
    )
    s112_run_pg_shuffles(
      pg,
      "08_wallet_delta_only_unordered",
      [build_wallet_module(false, false)],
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
      fn(seed) {
        @engine.DispatchInput::new(
          batch_items=Map([
            (
              "credit_batch",
              [
                Map([
                  ("k", @driver.SqlValue::Text("1")),
                  ("d", @driver.SqlValue::Int(30L)),
                ]),
                Map([
                  ("k", @driver.SqlValue::Text("2")),
                  ("d", @driver.SqlValue::Int(50L)),
                ]),
              ],
            ),
          ]),
          shuffle_seed=Some(seed),
        )
      },
      async fn(eng, _res) {
        let am = s112_row_map(eng.read_table("acct"))
        let em = s112_row_map(eng.read_table("entry"))
        assert_eq(s112_get_int(am, "w", "bal"), 180L)
        assert_eq(em["e1"].get("after"), Some(@driver.SqlValue::Null))
        assert_eq(em["e2"].get("after"), Some(@driver.SqlValue::Null))
      },
    )

    // 09-10: equal-depth diamond
    s112_assert_compile_needs_order("09_equal_diamond_unordered", [
      build_ban_diamond_module(false),
    ])
    s112_run_pg_shuffles(
      pg,
      "10_equal_diamond_ordered",
      [build_ban_diamond_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "service", [
          [
            ("id", @driver.SqlValue::Text("s")),
            ("state", @driver.SqlValue::Text("on")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "member", [
          [
            ("id", @driver.SqlValue::Text("m")),
            ("state", @driver.SqlValue::Text("in")),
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
      async fn(eng, _res) {
        let om = s112_row_map(eng.read_table("order"))
        assert_eq(s112_get_str(om, "o", "state"), "cancelled")
        assert_eq(s112_get_str(om, "o", "reason"), "service_suspended")
      },
    )

    // 11: 11_same_sig_increment_twice
    {
      let (au, _eu, un) = @ontology.define_entity(S1Unit::Witness, "u", fn(m) {
        m.registered_int("n")
      })
      let st = au.export_shared_transition(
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
      let mod11 = @ontology.SchemaModule::new(
        "m11",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "r_a",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_shared_action(
              "r_b",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "11_same_sig_increment_twice",
        [mod11],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("n", @driver.SqlValue::Int(0L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("u")), "u", "n"),
            2L,
          )
        },
      )
    }

    // 12: 12_same_sig_capped_at_3
    {
      let (au, _eu, un) = @ontology.define_entity(S1Unit::Witness, "u", fn(m) {
        m.registered_int("n")
      })
      let st = au.export_shared_transition(
        "cap3",
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.field_expr(un),
            @ontology.Expr::LitInt(3L),
          ),
          then_branch=@ontology.patch_stmt([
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
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod12 = @ontology.SchemaModule::new(
        "m12",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "r_a",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_shared_action(
              "r_b",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "12_same_sig_capped_at_3",
        [mod12],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("n", @driver.SqlValue::Int(2L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("u")), "u", "n"),
            3L,
          )
        },
      )
    }

    // 13: 13_same_sig_swap_two_cols_twice
    {
      let (au, _eu, (ua, ub)) = @ontology.define_entity(S1Unit::Witness, "u", fn(
        m,
      ) {
        (m.registered_int("a"), m.registered_int("b"))
      })
      let st = au.export_shared_transition(
        "swap",
        body=@ontology.patch_stmt([
          @ontology.patch_set(au, ua, @ontology.field_expr(ub)),
          @ontology.patch_set(au, ub, @ontology.field_expr(ua)),
        ]),
      )
      let mod13 = @ontology.SchemaModule::new(
        "m13",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "r_a",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_shared_action(
              "r_b",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "13_same_sig_swap_two_cols_twice",
        [mod13],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("a", @driver.SqlValue::Int(1L)),
              ("b", @driver.SqlValue::Int(2L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let m = s112_row_map(eng.read_table("u"))
          assert_eq(s112_get_int(m, "u", "a"), 1L)
          assert_eq(s112_get_int(m, "u", "b"), 2L)
        },
      )
    }

    // 14: 14_same_sig_toggle_twice
    {
      let (au, _eu, uon) = @ontology.define_entity(S1Unit::Witness, "u", fn(m) {
        m.registered_bool("on")
      })
      let st = au.export_shared_transition(
        "toggle",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            au,
            uon,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::Not,
              @ontology.field_expr(uon),
            ),
          ),
        ]),
      )
      let mod14 = @ontology.SchemaModule::new(
        "m14",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "r_a",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_shared_action(
              "r_b",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "14_same_sig_toggle_twice",
        [mod14],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("on", @driver.SqlValue::Bool(false)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_bool(s112_row_map(eng.read_table("u")), "u", "on"),
            false,
          )
        },
      )
    }

    // 15: 15_same_sig_step_A_B_C
    {
      let (au, _eu, ustep) = @ontology.define_entity(S1Unit::Witness, "u", fn(
        m,
      ) {
        m.registered_string("step")
      })
      let st = au.export_shared_transition(
        "step_abc",
        body=@ontology.patch_stmt([
          @ontology.patch_set(
            au,
            ustep,
            @ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(ustep),
                @ontology.Expr::LitString("A"),
              ),
              then_expr=@ontology.Expr::LitString("B"),
              else_expr=@ontology.Expr::LitString("C"),
            ),
          ),
        ]),
      )
      let mod15 = @ontology.SchemaModule::new(
        "m15",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "r_a",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_shared_action(
              "r_b",
              st,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "15_same_sig_step_A_B_C",
        [mod15],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("step", @driver.SqlValue::Text("A")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("u")), "u", "step"),
            "C",
          )
        },
      )
    }

    // 16: 16_pure_add_unobserved
    {
      let (au, _eu, un) = @ontology.define_entity(S1Unit::Witness, "u", fn(m) {
        m.registered_int("n")
      })
      let t3 = au.export_transition(
        "add_3",
        body=@ontology.patch_stmt([
          @ontology.patch_add(au, un, @ontology.Expr::LitInt(3L)),
        ]),
      )
      let t4 = au.export_transition(
        "add_4",
        body=@ontology.patch_stmt([
          @ontology.patch_add(au, un, @ontology.Expr::LitInt(4L)),
        ]),
      )
      let mod16 = @ontology.SchemaModule::new(
        "m16",
        entities=[au.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "add_3",
              t3,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
            @ontology.bind_action(
              "add_4",
              t4,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "16_pure_add_unobserved",
        [mod16],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "u", [
            [
              ("id", @driver.SqlValue::Text("u")),
              ("n", @driver.SqlValue::Int(0L)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          assert_eq(
            s112_get_int(s112_row_map(eng.read_table("u")), "u", "n"),
            7L,
          )
        },
      )
    }

    // 17: 17_cross_col_mutual_read
    {
      let (ap, _ep, pst) = @ontology.define_entity(S1WarP::Witness, "p", fn(m) {
        m.state_col("state", states=["refused", "checking"], initial_states=[
          "refused",
        ])
      })
      let (an, _en, (nhand, nwas)) = @ontology.define_entity(
        S1WarN::Witness,
        "n",
        fn(m) {
          (m.registered_bool("hand"), m.registered_string("was", nullable=true))
        },
      )
      let ta = ap.export_transition(
        "A",
        valid_from_states=Some(["refused"]),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::EntityCol(
            entity="n",
            row_id_expr=@ontology.Expr::LitString("n"),
            col="hand",
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ap, pst, "checking"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let tb = an.export_transition(
        "B",
        body=@ontology.patch_stmt([
          @ontology.patch_set(an, nhand, @ontology.Expr::LitBool(false)),
          @ontology.patch_set(
            an,
            nwas,
            @ontology.Expr::EntityCol(
              entity="p",
              row_id_expr=@ontology.Expr::LitString("p"),
              col="state",
            ),
          ),
        ]),
      )
      let mod17 = @ontology.SchemaModule::new(
        "m17",
        entities=[ap.build_spec(), an.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "A",
              ta,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="p"),
            ),
            @ontology.bind_action(
              "B",
              tb,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="n"),
            ),
          ]),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "17_cross_col_mutual_read",
        [mod17],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "p", [
            [
              ("id", @driver.SqlValue::Text("p")),
              ("state", @driver.SqlValue::Text("refused")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "n", [
            [
              ("id", @driver.SqlValue::Text("n")),
              ("hand", @driver.SqlValue::Bool(true)),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let pm = s112_row_map(eng.read_table("p"))
          let nm = s112_row_map(eng.read_table("n"))
          assert_eq(s112_get_str(pm, "p", "state"), "checking")
          assert_eq(s112_get_bool(nm, "n", "hand"), false)
          assert_eq(s112_get_str(nm, "n", "was"), "refused")
        },
      )
    }

    // 18: 18_two_rules_read_push_same_sum
    {
      let (aa, ea, abal) = @ontology.define_entity(S1Acct::Witness, "acct", fn(
        m,
      ) {
        m.derived_int("bal")
      })
      let (ae, _ee, (eac, ed, eaf)) = @ontology.define_entity(
        S1Entry::Witness,
        "entry",
        fn(m) {
          (m.fact_ref(ea, "acct"), m.fact_int("delta"), m.fact_int("after"))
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
      let b_cr = ae.export_birth(
        "credit",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ae, eac, @ontology.Expr::LitString("w")),
          @ontology.birth_set(ae, ed, @ontology.Expr::LitInt(30L)),
          @ontology.birth_set(
            ae,
            eaf,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::EntityCol(
                entity="acct",
                row_id_expr=@ontology.Expr::LitString("w"),
                col="bal",
              ),
              @ontology.Expr::LitInt(30L),
            ),
          ),
        ]),
      )
      let b_hd = ae.export_birth(
        "hold",
        body=@ontology.patch_stmt([
          @ontology.birth_set(ae, eac, @ontology.Expr::LitString("w")),
          @ontology.birth_set(ae, ed, @ontology.Expr::LitInt(-10L)),
          @ontology.birth_set(
            ae,
            eaf,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::EntityCol(
                entity="acct",
                row_id_expr=@ontology.Expr::LitString("w"),
                col="bal",
              ),
              @ontology.Expr::LitInt(-10L),
            ),
          ),
        ]),
      )
      s112_assert_compile_needs_order("18_two_rules_read_push_same_sum", [
        @ontology.SchemaModule::new(
          "m18",
          entities=[aa.build_spec(derived=[d_bal]), ae.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_birth_action(
                "credit",
                b_cr,
                id_expr=@ontology.Expr::LitString("credit"),
                binding_ordinal=0,
              ),
              @ontology.bind_birth_action(
                "hold",
                b_hd,
                id_expr=@ontology.Expr::LitString("hold"),
                binding_ordinal=1,
              ),
            ]),
          ],
        ),
      ])
    }

    // 19: 19_seven_state_cascade_with_unrelated_demand_intact
    {
      let (ad, ed, (dst, dtaken)) = @ontology.define_entity(
        S1Demand::Witness,
        "demand",
        fn(m) {
          (
            m.state_col("state", states=["open", "ended"], initial_states=[
              "open",
            ]),
            m.derived_int("taken"),
          )
        },
      )
      let (aa, ea, (_adem, ast)) = @ontology.define_entity(
        S1App::Witness,
        "app",
        fn(m) {
          (
            m.fact_ref(ed, "demand"),
            m.state_col(
              "state",
              states=["pending", "selected", "not_selected"],
              initial_states=["pending"],
            ),
          )
        },
      )
      let (ao, eo, (_oapp, ost)) = @ontology.define_entity(
        S1Order::Witness,
        "order",
        fn(m) {
          (
            m.fact_ref(ea, "app"),
            m.state_col("state", states=["pending", "service", "cancelled"], initial_states=[
              "pending",
            ]),
          )
        },
      )
      let (ap, ep, (_pord, pst)) = @ontology.define_entity(
        S1Pay::Witness,
        "pay",
        fn(m) {
          (
            m.fact_ref(eo, "order"),
            m.state_col("state", states=["open", "paid", "expired"], initial_states=[
              "open",
            ]),
          )
        },
      )
      let d_taken = ad.define_derived(
        dtaken,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="app",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("demand"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(ast),
              @ontology.Expr::LitString("selected"),
            ),
          ),
        ),
      )
      let t_fill19 = ad.export_shared_transition(
        "fill_demand_19",
        valid_from_states=Some(["open"]),
        transition_tag=Some("end"),
        reached_state=Some("ended"),
        body=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(dst),
              @ontology.Expr::LitString("open"),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Gte,
              @ontology.field_expr(dtaken),
              @ontology.Expr::LitInt(1L),
            ),
          ),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(ad, dst, "ended"),
          ]),
          else_branch=@ontology.TransitionStmt::Skip,
        ),
      )
      let mod19 = @ontology.SchemaModule::new(
        "m19",
        entities=[
          ad.build_spec(derived=[d_taken]),
          aa.build_spec(),
          ao.build_spec(),
          ap.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_action(
              "notice",
              ap.export_transition(
                "notice",
                from_states=Some(["open"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(ap, pst, "paid"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="pA"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "pay_to_order",
            ep,
            cause_state="paid",
            ao.export_transition(
              "o_svc",
              from_states=Some(["pending"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ao, ost, "service"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="order",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "order_to_app",
            eo,
            cause_state="service",
            aa.export_transition(
              "a_sel",
              from_states=Some(["pending"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(aa, ast, "selected"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="app",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "app_to_demand",
            ea,
            cause_state="selected",
            t_fill19,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="demand",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "demand_close_apps",
            ed,
            cause_state="ended",
            aa.export_transition(
              "a_nsel",
              from_states=Some(["pending"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(aa, ast, "not_selected"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="demand",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "app_drop_orders",
            ea,
            cause_state="not_selected",
            ao.export_transition(
              "o_can",
              from_states=Some(["pending"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ao, ost, "cancelled"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="app",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "order_expire_pays",
            eo,
            cause_state="cancelled",
            ap.export_transition(
              "p_exp",
              from_states=Some(["open"]),
              body=@ontology.patch_stmt([
                @ontology.patch_state(ap, pst, "expired"),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="order",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      )
      s112_run_pg_shuffles(
        pg,
        "19_seven_state_cascade_with_unrelated_demand_intact",
        [mod19],
        "run",
        async fn(eng) {
          eng.seed_rows(@kernel.Cap::mint(), "demand", [
            [
              ("id", @driver.SqlValue::Text("d")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("d2")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "app", [
            [
              ("id", @driver.SqlValue::Text("A")),
              ("demand", @driver.SqlValue::Text("d")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("B")),
              ("demand", @driver.SqlValue::Text("d")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("C")),
              ("demand", @driver.SqlValue::Text("d")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("X")),
              ("demand", @driver.SqlValue::Text("d2")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "order", [
            [
              ("id", @driver.SqlValue::Text("oA")),
              ("app", @driver.SqlValue::Text("A")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("oB")),
              ("app", @driver.SqlValue::Text("B")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("oC")),
              ("app", @driver.SqlValue::Text("C")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
            [
              ("id", @driver.SqlValue::Text("oX")),
              ("app", @driver.SqlValue::Text("X")),
              ("state", @driver.SqlValue::Text("pending")),
            ],
          ])
          eng.seed_rows(@kernel.Cap::mint(), "pay", [
            [
              ("id", @driver.SqlValue::Text("pA")),
              ("order", @driver.SqlValue::Text("oA")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("pB")),
              ("order", @driver.SqlValue::Text("oB")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("pC")),
              ("order", @driver.SqlValue::Text("oC")),
              ("state", @driver.SqlValue::Text("open")),
            ],
            [
              ("id", @driver.SqlValue::Text("pX")),
              ("order", @driver.SqlValue::Text("oX")),
              ("state", @driver.SqlValue::Text("open")),
            ],
          ])
        },
        fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
        async fn(eng, _res) {
          let pm = s112_row_map(eng.read_table("pay"))
          let om = s112_row_map(eng.read_table("order"))
          let am = s112_row_map(eng.read_table("app"))
          let dm = s112_row_map(eng.read_table("demand"))
          assert_eq(s112_get_str(pm, "pA", "state"), "paid")
          assert_eq(s112_get_str(pm, "pB", "state"), "expired")
          assert_eq(s112_get_str(pm, "pC", "state"), "expired")
          assert_eq(s112_get_str(pm, "pX", "state"), "open")
          assert_eq(s112_get_str(om, "oA", "state"), "service")
          assert_eq(s112_get_str(om, "oB", "state"), "cancelled")
          assert_eq(s112_get_str(om, "oC", "state"), "cancelled")
          assert_eq(s112_get_str(om, "oX", "state"), "pending")
          assert_eq(s112_get_str(am, "A", "state"), "selected")
          assert_eq(s112_get_str(am, "B", "state"), "not_selected")
          assert_eq(s112_get_str(am, "C", "state"), "not_selected")
          assert_eq(s112_get_str(am, "X", "state"), "pending")
          assert_eq(s112_get_str(dm, "d", "state"), "ended")
          assert_eq(s112_get_str(dm, "d2", "state"), "open")
        },
      )
    }

    // 20-22: user deactivation buyer/seller
    s112_run_pg_shuffles(
      pg,
      "20_deactivation_distinct_parties",
      [build_close_user_module(false, true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "booking", [
          [
            ("id", @driver.SqlValue::Text("b1")),
            ("buyer", @driver.SqlValue::Text("u")),
            ("seller", @driver.SqlValue::Text("v")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
          [
            ("id", @driver.SqlValue::Text("b2")),
            ("buyer", @driver.SqlValue::Text("w")),
            ("seller", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let bm = s112_row_map(eng.read_table("booking"))
        assert_eq(s112_get_str(bm, "b1", "reason"), "user_deactivated")
        assert_eq(s112_get_str(bm, "b2", "reason"), "counterparty_deactivated")
      },
    )
    s112_assert_compile_needs_order("21_deactivation_same_party_unordered", [
      build_close_user_module(false, false),
    ])
    s112_run_pg_shuffles(
      pg,
      "22_deactivation_same_party_ordered",
      [build_close_user_module(true, false)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "booking", [
          [
            ("id", @driver.SqlValue::Text("b1")),
            ("buyer", @driver.SqlValue::Text("u")),
            ("seller", @driver.SqlValue::Text("v")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
          [
            ("id", @driver.SqlValue::Text("b2")),
            ("buyer", @driver.SqlValue::Text("w")),
            ("seller", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
          [
            ("id", @driver.SqlValue::Text("b3")),
            ("buyer", @driver.SqlValue::Text("u")),
            ("seller", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let bm = s112_row_map(eng.read_table("booking"))
        assert_eq(s112_get_str(bm, "b1", "reason"), "user_deactivated")
        assert_eq(s112_get_str(bm, "b2", "reason"), "counterparty_deactivated")
        assert_eq(s112_get_str(bm, "b3", "reason"), "user_deactivated")
      },
    )

    // 23-26: bank blind deposit + guarded withdraw
    s112_assert_compile_needs_order(
      "23_bank_ledger_blind_plus_guarded_unordered",
      [build_bank_module(true, false)],
    )
    s112_run_pg_shuffles(
      pg,
      "24_bank_ledger_blind_plus_guarded_ordered",
      [build_bank_module(true, true)],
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
        assert_eq(
          s112_get_int(s112_row_map(eng.read_table("acct")), "w", "bal"),
          30L,
        )
      },
    )
    s112_assert_compile_needs_order(
      "25_bank_registered_blind_plus_guarded_unordered",
      [build_bank_module(false, false)],
    )
    s112_run_pg_shuffles(
      pg,
      "26_bank_registered_blind_plus_guarded_ordered",
      [build_bank_module(false, true)],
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

    // 27-29: unequal-depth diamond & Rule 6
    s112_run_pg_shuffles(
      pg,
      "27_unequal_diamond_still_in_state",
      [build_uneven_diamond_module("same")],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "service", [
          [
            ("id", @driver.SqlValue::Text("s")),
            ("state", @driver.SqlValue::Text("on")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "mid", [
          [
            ("id", @driver.SqlValue::Text("m")),
            ("state", @driver.SqlValue::Text("off")),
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
        assert_eq(s112_get_str(om, "o", "reason"), "user_banned")
        assert_eq(
          s112_reached_cause_names(res, "cancel", "order", "o", "cancelled"),
          ["service_suspended", "user_banned"],
        )
      },
    )
    s112_assert_pg_refused(
      pg,
      "28_unequal_diamond_preexisting_state_refused",
      [build_uneven_diamond_module("old")],
      "run",
      "guard_failed",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "service", [
          [
            ("id", @driver.SqlValue::Text("s")),
            ("state", @driver.SqlValue::Text("on")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "mid", [
          [
            ("id", @driver.SqlValue::Text("m")),
            ("state", @driver.SqlValue::Text("off")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "order", [
          [
            ("id", @driver.SqlValue::Text("o")),
            ("state", @driver.SqlValue::Text("cancelled")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
    )
    s112_assert_pg_refused(
      pg,
      "29_unequal_diamond_entered_then_left_refused",
      [build_uneven_diamond_module("left")],
      "run",
      "guard_failed",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "service", [
          [
            ("id", @driver.SqlValue::Text("s")),
            ("state", @driver.SqlValue::Text("on")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "mid", [
          [
            ("id", @driver.SqlValue::Text("m")),
            ("state", @driver.SqlValue::Text("off")),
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

    // 30: 30_bipartite_two_fk_cycle_rejected
    {
      let (aa, ea, (ast, _ab)) = @ontology.define_entity(S1EntA::Witness, "A", fn(
        m,
      ) {
        (
          m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
          m.fact_string("b_id"),
        )
      })
      let (ab, eb, (bst, _ba)) = @ontology.define_entity(S1EntB::Witness, "B", fn(
        m,
      ) {
        (
          m.state_col("state", states=["t0", "t1"], initial_states=["t0"]),
          m.fact_string("next_a_id"),
        )
      })
      let ta = aa.export_transition(
        "to_s1",
        from_states=Some(["s0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(aa, ast, "s1")]),
      )
      let tb = ab.export_transition(
        "to_t1",
        from_states=Some(["t0"]),
        body=@ontology.patch_stmt([@ontology.patch_state(ab, bst, "t1")]),
      )
      s112_assert_compile_rejected("30_bipartite_two_fk_cycle_rejected", [
        @ontology.SchemaModule::new(
          "m30",
          entities=[aa.build_spec(), ab.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_action(
                "go",
                ta,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
              ),
            ]),
          ],
          cascade_rules=[
            @ontology.bind_transition_on_enter(
              "a_to_b",
              ea,
              cause_state="s1",
              tb,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="b_id",
                parent_ref_col="id",
              ),
            ),
            @ontology.bind_transition_on_enter(
              "b_to_a",
              eb,
              cause_state="t1",
              ta,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="next_a_id",
                parent_ref_col="id",
              ),
            ),
          ],
        ),
      ])
    }

    // 31: 31_fiber_closed_parent_child_cycle_accepted
    {
      let (ao, eo, ost) = @ontology.define_entity(S1Order::Witness, "order", fn(
        m,
      ) {
        m.state_col("state", states=["open", "closing"], initial_states=["open"])
      })
      let (ae, ee, (_eo, est)) = @ontology.define_entity(
        S1Escrow::Witness,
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
      let mod31 = @ontology.SchemaModule::new(
        "m31",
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
        "31_fiber_closed_parent_child_cycle_accepted",
        [mod31],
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
            "closing",
          )
          assert_eq(
            s112_get_str(s112_row_map(eng.read_table("escrow")), "e1", "state"),
            "settling",
          )
          assert_eq(
            s112_reached_cause_names(res, "close", "order", "o1", "closing"),
            ["close", "esc_close_ord"],
          )
        },
      )
    }

    // 32-33: multi-cause check disjoint
    s112_assert_compile_needs_order(
      "32_multi_cause_check_disjoint_unordered_rejected",
      [build_multi_user_close_module(false)],
    )
    s112_run_pg_shuffles(
      pg,
      "33_multi_cause_check_disjoint_ordered_converges",
      [build_multi_user_close_module(true)],
      "run",
      async fn(eng) {
        eng.seed_rows(@kernel.Cap::mint(), "org", [
          [
            ("id", @driver.SqlValue::Text("org1")),
            ("state", @driver.SqlValue::Text("active")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "user", [
          [
            ("id", @driver.SqlValue::Text("u1")),
            ("org_id", @driver.SqlValue::Text("org1")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
          [
            ("id", @driver.SqlValue::Text("u2")),
            ("org_id", @driver.SqlValue::Text("org1")),
            ("state", @driver.SqlValue::Text("ok")),
          ],
        ])
        eng.seed_rows(@kernel.Cap::mint(), "booking", [
          [
            ("id", @driver.SqlValue::Text("b12")),
            ("buyer", @driver.SqlValue::Text("u1")),
            ("seller", @driver.SqlValue::Text("u2")),
            ("state", @driver.SqlValue::Text("asked")),
          ],
        ])
      },
      fn(seed) { @engine.DispatchInput::new(shuffle_seed=Some(seed)) },
      async fn(eng, _res) {
        let bm = s112_row_map(eng.read_table("booking"))
        assert_eq(s112_get_str(bm, "b12", "state"), "rejected")
        assert_eq(s112_get_str(bm, "b12", "reason"), "user_deactivated")
      },
    )

    // 34: 34_mn_join_table_4node_cycle_rejected
    {
      let (as_, es, sst) = @ontology.define_entity(
        S1Student::Witness,
        "student",
        fn(m) {
          m.state_col("state", states=["ok", "quarantined"], initial_states=[
            "ok",
          ])
        },
      )
      let (ac, ec, cst) = @ontology.define_entity(S1Class::Witness, "class", fn(
        m,
      ) {
        m.state_col("state", states=["ok", "quarantined"], initial_states=["ok"])
      })
      let (ae, ee, (_es, _ec, est)) = @ontology.define_entity(
        S1Enroll::Witness,
        "enrollment",
        fn(m) {
          (
            m.fact_ref(es, "student_id"),
            m.fact_ref(ec, "class_id"),
            m.state_col(
              "state",
              states=["ok", "flagged_by_s", "flagged_by_c"],
              initial_states=["ok"],
            ),
          )
        },
      )
      let t_qs = as_.export_shared_transition(
        "q_stu",
        from_states=Some(["ok"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(as_, sst, "quarantined"),
        ]),
      )
      let t_qc = ac.export_shared_transition(
        "q_cls",
        from_states=Some(["ok"]),
        body=@ontology.patch_stmt([
          @ontology.patch_state(ac, cst, "quarantined"),
        ]),
      )
      s112_assert_compile_rejected("34_mn_join_table_4node_cycle_rejected", [
        @ontology.SchemaModule::new(
          "m34",
          entities=[as_.build_spec(), ac.build_spec(), ae.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("run", actions=[
              @ontology.bind_shared_action(
                "q",
                t_qs,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
              ),
            ]),
          ],
          cascade_rules=[
            @ontology.bind_transition_on_enter(
              "s_to_enr",
              es,
              cause_state="quarantined",
              ae.export_transition(
                "fs",
                from_states=Some(["ok"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(ae, est, "flagged_by_s"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="student_id",
                scalar=@ontology.ScalarRef::CausePkScalar,
                extra_filter=None,
              ),
            ),
            @ontology.bind_shared_transition_on_enter(
              "enr_to_cls",
              ee,
              cause_state="flagged_by_s",
              t_qc,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="class_id",
                parent_ref_col="id",
              ),
            ),
            @ontology.bind_transition_on_enter(
              "cls_to_enr",
              ec,
              cause_state="quarantined",
              ae.export_transition(
                "fc",
                from_states=Some(["ok", "flagged_by_s"]),
                body=@ontology.patch_stmt([
                  @ontology.patch_state(ae, est, "flagged_by_c"),
                ]),
              ),
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="class_id",
                scalar=@ontology.ScalarRef::CausePkScalar,
                extra_filter=None,
              ),
            ),
            @ontology.bind_shared_transition_on_enter(
              "enr_to_stu",
              ee,
              cause_state="flagged_by_c",
              t_qs,
              match_spec=@ontology.MatchSpec::MatchUpFk(
                fk_col="student_id",
                parent_ref_col="id",
              ),
            ),
          ],
        ),
      ])
    }

    // 35: 35_figure_eight_3node_mn_scc_rejected
    let (as_, es, sst) = @ontology.define_entity(
      S1Student::Witness,
      "student",
      fn(m) {
        m.state_col("state", states=["ok", "quarantined"], initial_states=["ok"])
      },
    )
    let (ac, ec, cst) = @ontology.define_entity(S1Class::Witness, "class", fn(
      m,
    ) {
      m.state_col("state", states=["ok", "quarantined"], initial_states=["ok"])
    })
    let (ae, ee, (_es, _ec, est)) = @ontology.define_entity(
      S1Enroll::Witness,
      "enrollment",
      fn(m) {
        (
          m.fact_ref(es, "student_id"),
          m.fact_ref(ec, "class_id"),
          m.state_col("state", states=["ok", "flagged"], initial_states=["ok"]),
        )
      },
    )
    let t_qs = as_.export_shared_transition(
      "q_s",
      from_states=Some(["ok"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_, sst, "quarantined")]),
    )
    let t_qc = ac.export_shared_transition(
      "q_c",
      from_states=Some(["ok"]),
      body=@ontology.patch_stmt([@ontology.patch_state(ac, cst, "quarantined")]),
    )
    let t_fe = ae.export_shared_transition(
      "f_e",
      from_states=Some(["ok"]),
      body=@ontology.patch_stmt([@ontology.patch_state(ae, est, "flagged")]),
    )
    s112_assert_compile_rejected("35_figure_eight_3node_mn_scc_rejected", [
      @ontology.SchemaModule::new(
        "m35",
        entities=[as_.build_spec(), ac.build_spec(), ae.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[
            @ontology.bind_shared_action(
              "q",
              t_qs,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_shared_transition_on_enter(
            "s_to_e",
            es,
            cause_state="quarantined",
            t_fe,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="student_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "e_to_s",
            ee,
            cause_state="flagged",
            t_qs,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="student_id",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "c_to_e",
            ec,
            cause_state="quarantined",
            t_fe,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="class_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "e_to_c",
            ee,
            cause_state="flagged",
            t_qc,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="class_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ])
  })
}
