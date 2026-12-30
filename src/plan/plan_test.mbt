///|
priv enum W1 {
  W1
}

///|
priv enum W2 {
  W2
}

///|
priv enum W3 {
  W3
}

///|
priv enum W4 {
  W4
}

///|
fn compile_err(mods : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "plan: duplicate entity declaration is rejected" {
  let (a1, _, _) = @ontology.define_entity(W1, "Order", fn(m) {
    m.fact_string("ext_id")
  })
  let (a2, _, _) = @ontology.define_entity(W2, "Order", fn(m) {
    m.fact_string("ext_id")
  })
  let m1 = @ontology.SchemaModule::new("m1", entities=[a1.build_spec()])
  let m2 = @ontology.SchemaModule::new("m2", entities=[a2.build_spec()])
  match compile_err([m1, m2]) {
    Some(@plan.PlanError::DuplicateEntityDeclaration(entity="Order")) => ()
    _ => fail("expected DuplicateEntityDeclaration(Order)")
  }
}

///|
test "plan: derived column cycle rejected (Scenario 56) & multi-hop transitive closure" {
  let (a_auth, _, (x_col, y_col)) = @ontology.define_entity(W1, "A", fn(m) {
    (m.derived_int("x"), m.derived_int("y"))
  })
  let d_x = a_auth.define_derived(
    x_col,
    @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(y_col)),
  )
  let d_y = a_auth.define_derived(
    y_col,
    @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(x_col)),
  )
  let cyc_mod = @ontology.SchemaModule::new("cyc", entities=[
    a_auth.build_spec(derived=[d_x, d_y]),
  ])
  match compile_err([cyc_mod]) {
    Some(@plan.PlanError::DerivedCycle(..)) => ()
    _ => fail("expected DerivedCycle")
  }

  // Valid 2-hop transitive closure: line.units -> line.amount -> cart.total
  let (cart_auth, cart_ent, (_cid, total_col)) = @ontology.define_entity(
    W1,
    "Cart",
    fn(m) { (m.fact_string("ext_id"), m.derived_int("total")) },
  )
  let (line_auth, _line_ent, (_lid, cart_fk, units_col, price_col, amount_col)) = @ontology.define_entity(
    W2,
    "Line",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_ref(cart_ent, "cart_id"),
        m.registered_int("units"),
        m.fact_int("price"),
        m.derived_int("amount"),
      )
    },
  )
  let d_amount = line_auth.define_derived(
    amount_col,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(units_col),
        @ontology.field_expr(price_col),
      ),
    ),
  )
  let d_total = cart_auth.define_derived(
    total_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Line",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("cart_id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(amount_col)),
      filter=None,
    ),
  )
  let ok_mod = @ontology.SchemaModule::new("ok", entities=[
    cart_auth.build_spec(derived=[d_total]),
    line_auth.build_spec(derived=[d_amount]),
  ])
  let plan = @plan.compile_modules([ok_mod])
  let dg = plan.derived_graph()
  assert_eq(dg.topo_order.length(), 2)
  assert_eq(dg.topo_order[0], @ontology.ColRef::new("Line", "amount"))
  assert_eq(dg.topo_order[1], @ontology.ColRef::new("Cart", "total"))
  let cl_units = dg.closure_of(@ontology.ColRef::new("Line", "units"))
  assert_eq(cl_units.length(), 2)
  let cl_fk = dg.closure_of(cart_fk.col_ref())
  assert_eq(cl_fk.length(), 1)
  assert_eq(cl_fk[0], @ontology.ColRef::new("Cart", "total"))
}

///|
test "plan: same_row_scalar rejects cross-row and cross-entity reads" {
  let (emp_auth, _, (_eid, mgr_col, name_col, bad_col)) = @ontology.define_entity(
    W1,
    "Emp",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.registered_self_ref("mgr_id"),
        m.registered_string("name"),
        m.derived_string("forged_mgr"),
      )
    },
  )
  let d_bad = emp_auth.define_derived(
    bad_col,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.row_field_expr(name_col, @ontology.field_expr(mgr_col)),
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("bad_sr", entities=[
        emp_auth.build_spec(derived=[d_bad]),
      ]),
    ]) {
    Some(@plan.PlanError::SameRowScalarViolation(..)) => ()
    _ => fail("expected SameRowScalarViolation")
  }
}

///|
test "plan: Born in cascade SCC rejected (Scenario 57 & direct Born->Born)" {
  let (inv_auth, inv_ent, (id_col, cost_col)) = @ontology.define_entity(
    W1,
    "Invoice",
    fn(m) { (m.fact_string("ext_id"), m.fact_int("cost")) },
  )
  let birth_inv = inv_auth.export_birth(
    "birth_inv",
    body=@ontology.patch_stmt([
      @ontology.birth_set(inv_auth, id_col, @ontology.Expr::TargetPk),
      @ontology.birth_set(inv_auth, cost_col, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let r_self_born = @ontology.bind_birth_on_born(
    "born_self",
    inv_ent,
    birth_inv,
    id_expr=@ontology.Expr::CausePk,
  )
  let m = @ontology.SchemaModule::new(
    "born_cyc",
    entities=[inv_auth.build_spec()],
    cascade_rules=[r_self_born],
  )
  match compile_err([m]) {
    Some(@plan.PlanError::BornInCascadeScc(entity="Invoice")) => ()
    _ => fail("expected BornInCascadeScc(Invoice)")
  }
}

///|
test "plan: reentrant state in SCC & multi-dest unrestricted predecessor rejected (Scenarios 58 & 67)" {
  let (doc_auth, doc_ent, st_col) = @ontology.define_entity(W1, "Doc", fn(m) {
    m.state_col("state", states=["draft", "review", "hold"], initial_states=[
      "draft",
    ])
  })
  let tr_multi = doc_auth.export_transition(
    "flip_review_or_hold",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(true),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(doc_auth, st_col, "review"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_state(doc_auth, st_col, "hold"),
      ]),
    ),
  )
  let r1 = @ontology.bind_transition_on_enter(
    "on_review_to_hold",
    doc_ent,
    cause_state="review",
    tr_multi,
    match_spec=@ontology.MatchSpec::MatchSelf,
  )
  let r2 = @ontology.bind_transition_on_enter(
    "on_hold_to_review",
    doc_ent,
    cause_state="hold",
    tr_multi,
    match_spec=@ontology.MatchSpec::MatchSelf,
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s67", entities=[doc_auth.build_spec()], cascade_rules=[
        r1, r2,
      ]),
    ]) {
    Some(@plan.PlanError::ReentrantStateInScc(entity="Doc", ..)) => ()
    _ => fail("expected ReentrantStateInScc(Doc)")
  }
}

///|
test "plan: state write without literal to_states rejected (Scenario 88 / M28)" {
  let (item_auth, _, st_col) = @ontology.define_entity(W1, "Item", fn(m) {
    m.state_col("state", states=["open", "closed"], initial_states=["open"])
  })
  let bad_tr = item_auth.export_param_transition(
    "",
    "dyn_state",
    body=@ontology.patch_stmt([
      @ontology.patch_set(item_auth, st_col, @ontology.Expr::Param("next_st")),
    ]),
  )
  let act = @ontology.bind_action(
    "go",
    bad_tr,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
  )
  let inter = @ontology.InteractionDecl::new("run", actions=[act])
  match
    compile_err([
      @ontology.SchemaModule::new("s88", entities=[item_auth.build_spec()], interactions=[
        inter,
      ]),
    ]) {
    Some(@plan.PlanError::InvalidDynamicStateWrite(entity="Item", decl="go")) =>
      ()
    _ => fail("expected InvalidDynamicStateWrite")
  }
}

///|
test "plan: bipartite 2-FK cycle & 4-node M:N join table cycle rejected (Scenarios 30 & 34)" {
  let (left_auth, left_ent, l_st) = @ontology.define_entity(W1, "Left", fn(m) {
    m.state_col("state", states=["a", "b"], initial_states=["a"])
  })
  let (right_auth, right_ent, r_st) = @ontology.define_entity(W2, "Right", fn(
    m,
  ) {
    m.state_col("state", states=["a", "b"], initial_states=["a"])
  })
  let (link_auth, link_ent, (_lfk, _rfk, lk_st)) = @ontology.define_entity(
    W3,
    "Link",
    fn(m) {
      (
        m.fact_ref(left_ent, "left_id"),
        m.fact_ref(right_ent, "right_id"),
        m.state_col("state", states=["x", "y"], initial_states=["x"]),
      )
    },
  )
  let tr_l = left_auth.export_transition(
    "l_b",
    from_states=Some(["a"]),
    body=@ontology.patch_stmt([@ontology.patch_state(left_auth, l_st, "b")]),
  )
  let tr_r = right_auth.export_transition(
    "r_b",
    from_states=Some(["a"]),
    body=@ontology.patch_stmt([@ontology.patch_state(right_auth, r_st, "b")]),
  )
  let tr_lk = link_auth.export_transition(
    "lk_y",
    from_states=Some(["x"]),
    body=@ontology.patch_stmt([@ontology.patch_state(link_auth, lk_st, "y")]),
  )
  let rules = [
    @ontology.bind_transition_on_enter(
      "l_to_lk",
      left_ent,
      cause_state="b",
      tr_lk,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="left_id",
        scalar=@ontology.ScalarRef::CausePkScalar,
        extra_filter=None,
      ),
    ),
    @ontology.bind_transition_on_enter(
      "lk_to_r",
      link_ent,
      cause_state="y",
      tr_r,
      match_spec=@ontology.MatchSpec::MatchUpFk(
        fk_col="right_id",
        parent_ref_col="id",
      ),
    ),
    @ontology.bind_transition_on_enter(
      "r_to_lk",
      right_ent,
      cause_state="b",
      tr_lk,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="right_id",
        scalar=@ontology.ScalarRef::CausePkScalar,
        extra_filter=None,
      ),
    ),
    @ontology.bind_transition_on_enter(
      "lk_to_l",
      link_ent,
      cause_state="y",
      tr_l,
      match_spec=@ontology.MatchSpec::MatchUpFk(
        fk_col="left_id",
        parent_ref_col="id",
      ),
    ),
  ]
  match
    compile_err([
      @ontology.SchemaModule::new(
        "mn_cyc",
        entities=[
          left_auth.build_spec(),
          right_auth.build_spec(),
          link_auth.build_spec(),
        ],
        cascade_rules=rules,
      ),
    ]) {
    Some(@plan.PlanError::MultiParentFkBranchInScc(entity="Link")) => ()
    _ => fail("expected MultiParentFkBranchInScc(Link)")
  }
}

///|
test "plan: fiber-closed parent-child SCC accepted with exact B_0=3 (Scenario 31 & 36)" {
  let (ord_auth, ord_ent, o_st) = @ontology.define_entity(W1, "Order", fn(m) {
    m.state_col("state", states=["open", "closing"], initial_states=["open"])
  })
  let (esc_auth, esc_ent, (_oid, e_st)) = @ontology.define_entity(
    W2,
    "Escrow",
    fn(m) {
      (
        m.fact_ref(ord_ent, "order_id"),
        m.state_col("state", states=["held", "releasing"], initial_states=[
          "held",
        ]),
      )
    },
  )
  let sh_close = ord_auth.export_shared_transition(
    "close_order",
    from_states=Some(["open"]),
    transition_tag=Some("close"),
    reached_state=Some("closing"),
    body=@ontology.patch_stmt([@ontology.patch_state(ord_auth, o_st, "closing")]),
  )
  let tr_rel = esc_auth.export_transition(
    "rel_escrow",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(esc_auth, e_st, "releasing"),
    ]),
  )
  let r1 = @ontology.bind_transition_on_enter(
    "ord_fan_esc",
    ord_ent,
    cause_state="closing",
    tr_rel,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="order_id",
      scalar=@ontology.ScalarRef::CausePkScalar,
      extra_filter=None,
    ),
  )
  let r2 = @ontology.bind_shared_transition_on_enter(
    "esc_close_ord",
    esc_ent,
    cause_state="releasing",
    sh_close,
    match_spec=@ontology.MatchSpec::MatchUpFk(
      fk_col="order_id",
      parent_ref_col="id",
    ),
  )
  let act = @ontology.bind_shared_action(
    "close_root",
    sh_close,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s31",
      entities=[ord_auth.build_spec(), esc_auth.build_spec()],
      cascade_rules=[r1, r2],
      interactions=[@ontology.InteractionDecl::new("close", actions=[act])],
    ),
  ])
  let cg = plan.cascade_graph()
  assert_eq(cg.max_layers, 3)
  let mut found_scc = false
  for scc in cg.sccs {
    if scc.is_nontrivial {
      found_scc = true
      assert_eq(scc.common_root, Some("Order"))
      assert_eq(scc.layer_bound, 3)
      assert_eq(scc.has_intra_down, true)
    }
  }
  assert_true(found_scc)
}

///|
test "plan: depth-65 sequential chain rejected & wide 1->70 fan-out accepted (Scenario 43)" {
  let ents : Array[@ontology.EntitySpec] = []
  let rules : Array[@ontology.CascadeRuleDecl] = []
  let mut prev_ent : @ontology.Entity[W1]? = None
  for k = 0; k < 66; k = k + 1 {
    let ename = "E\{k}"
    let (auth, ent, (_pid, st_col)) = @ontology.define_entity(W1, ename, fn(m) {
      (
        m.fact_string("p_id"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    })
    ents.push(auth.build_spec())
    match prev_ent {
      Some(pe) => {
        let tr = auth.export_transition(
          "tr_\{k}",
          from_states=Some(["s0"]),
          body=@ontology.patch_stmt([@ontology.patch_state(auth, st_col, "s1")]),
        )
        rules.push(
          @ontology.bind_transition_on_enter(
            "hop_\{k}",
            pe,
            cause_state="s1",
            tr,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="p_id",
              parent_ref_col="id",
            ),
          ),
        )
      }
      None => ()
    }
    prev_ent = Some(ent)
  }
  match
    compile_err([
      @ontology.SchemaModule::new("deep65", entities=ents, cascade_rules=rules),
    ]) {
    Some(@plan.PlanError::CascadeBoundExceedsLimit(..)) => ()
    _ => fail("expected CascadeBoundExceedsLimit")
  }

  let (root_auth, root_ent, root_st) = @ontology.define_entity(W1, "Root", fn(
    m,
  ) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let wide_ents : Array[@ontology.EntitySpec] = [root_auth.build_spec()]
  let wide_rules : Array[@ontology.CascadeRuleDecl] = []
  for k = 0; k < 70; k = k + 1 {
    let (la, _le, (_rfk, lst)) = @ontology.define_entity(W2, "Leaf\{k}", fn(m) {
      (
        m.fact_ref(root_ent, "root_id"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    })
    wide_ents.push(la.build_spec())
    let tr = la.export_transition(
      "leaf_go_\{k}",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([@ontology.patch_state(la, lst, "s1")]),
    )
    wide_rules.push(
      @ontology.bind_transition_on_enter(
        "r_leaf_\{k}",
        root_ent,
        cause_state="s1",
        tr,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="root_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    )
  }
  let root_tr = root_auth.export_transition(
    "root_go",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(root_auth, root_st, "s1")]),
  )
  let wide_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "wide70",
      entities=wide_ents,
      cascade_rules=wide_rules,
      interactions=[
        @ontology.InteractionDecl::new("go", actions=[
          @ontology.bind_action(
            "a0",
            root_tr,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r0"),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(wide_plan.cascade_graph().max_layers, 2)
}

///|
test "plan: DeferredMutable unique is Many (Scenario 68), rejected as FK target & KeyedProjection key" {
  let (a_auth, a_ent, (_id, _code_col, val_col)) = @ontology.define_entity(
    W1,
    "Account",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.registered_string("code"),
        m.registered_int("val"),
      )
    },
  )
  let a_spec = a_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let (g_auth, _, (_gid, tot_col)) = @ontology.define_entity(W2, "Summary", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.derived_int("tot"))
  })
  let d_tot = g_auth.define_derived(
    tot_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Account",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(val_col)),
      filter=None,
    ),
  )
  let tr_bump = a_auth.export_transition(
    "bump",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        a_auth,
        val_col,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.row_field_expr(tot_col, @ontology.Expr::LitString("s1")),
          @ontology.Expr::LitInt(1L),
        ),
      ),
    ]),
  )
  let act_def_uq = @ontology.bind_action(
    "by_mutable_code",
    tr_bump,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="code",
      scalar=@ontology.ScalarRef::ConstScalar("C1"),
      extra_filter=None,
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s68",
        entities=[a_spec, g_auth.build_spec(derived=[d_tot])],
        interactions=[
          @ontology.InteractionDecl::new("run", actions=[act_def_uq]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected CompileNeedsOrder for DeferredMutable unique")
  }

  let (c_auth, _, _) = @ontology.define_entity(W3, "Child", fn(m) {
    m.fact_ref(a_ent, "acct_code", parent_ref_col="code")
  })
  match
    compile_err([
      @ontology.SchemaModule::new("bad_fk", entities=[
        a_spec,
        c_auth.build_spec(),
      ]),
    ]) {
    Some(
      @plan.PlanError::MutableUniqueCannotBeFkTarget(
        entity="Account",
        col="code",
        ..
      ),
    ) => ()
    _ => fail("expected MutableUniqueCannotBeFkTarget")
  }

  let (p_auth, _, p_val) = @ontology.define_entity(W4, "Proj", fn(m) {
    m.derived_int("pv")
  })
  let d_kp = p_auth.define_derived(
    p_val,
    @ontology.DerivedDef::keyed_projection(
      source_entity="Account",
      key_cols=ReadOnlyArray::from_array(["code"]),
      value_expr=@ontology.field_expr(val_col),
      reducer=None,
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("bad_kp", entities=[
        a_spec,
        p_auth.build_spec(derived=[d_kp]),
      ]),
    ]) {
    Some(
      @plan.PlanError::MutableKeyInKeyedProjection(
        entity="Proj",
        col="pv",
        key_col="code",
      ),
    ) => ()
    _ => fail("expected MutableKeyInKeyedProjection")
  }
}

///|
test "plan: schema-level is_batch rejects unordered batch (Scenario 01 & 72) and tied ordinals (Scenario 41 & 47)" {
  let (slot_auth, slot_ent, (_sid, taken_col)) = @ontology.define_entity(
    W1,
    "Slot",
    fn(m) { (m.fact_string("ext_id"), m.derived_int("taken")) },
  )
  let (bk_auth, _, (bid, slot_fk, st_col)) = @ontology.define_entity(
    W2,
    "Booking",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_ref(slot_ent, "slot_id"),
        m.state_col("state", states=["held", "declined"], initial_states=[
          "held", "declined",
        ]),
      )
    },
  )
  let d_taken = slot_auth.define_derived(
    taken_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Booking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(st_col),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let birth_bk = bk_auth.export_birth(
    "hold_or_decline",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.row_field_expr(taken_col, @ontology.Expr::LitString("s1")),
        @ontology.Expr::LitInt(2L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(bk_auth, bid, @ontology.Expr::ArgField("id")),
        @ontology.birth_set(bk_auth, slot_fk, @ontology.Expr::LitString("s1")),
        @ontology.birth_state(bk_auth, st_col, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(bk_auth, bid, @ontology.Expr::ArgField("id")),
        @ontology.birth_set(bk_auth, slot_fk, @ontology.Expr::LitString("s1")),
        @ontology.birth_state(bk_auth, st_col, "declined"),
      ]),
    ),
  )

  let act_unord = @ontology.bind_birth_action(
    "batch_book",
    birth_bk,
    id_expr=@ontology.Expr::ArgField("id"),
    is_batch=true,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s72",
        entities=[slot_auth.build_spec(derived=[d_taken]), bk_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("book", actions=[act_unord]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected CompileNeedsOrder for unordered batch")
  }

  let act_ord = @ontology.bind_birth_action(
    "batch_book_ord",
    birth_bk,
    id_expr=@ontology.Expr::ArgField("id"),
    order=Some(
      @ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::ArgField("prio")),
    ),
    is_batch=true,
  )
  let plan_ord = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s02",
      entities=[slot_auth.build_spec(derived=[d_taken]), bk_auth.build_spec()],
      interactions=[@ontology.InteractionDecl::new("book", actions=[act_ord])],
    ),
  ])
  // D-07.2 / D-08 Layer 1: strict single-anchor tree {Slot, Booking} with 0 root births,
  // 0 Exclusive interactions, and 0 child reverse lookups -> ReadCommitted + NoGate + Slot prelock!
  let book_ip = plan_ord.interaction("book").unwrap()
  assert_eq(book_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(book_ip.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(book_ip.unified_prelocks.length(), 1)
  assert_eq(book_ip.unified_prelocks[0].entity, "Slot")
  assert_true(book_ip.requires_step2_runtime_protocol)

  let a_tie1 = @ontology.bind_birth_action(
    "b1",
    birth_bk,
    id_expr=@ontology.Expr::LitString("b1"),
    order=Some(@ontology.OrderSpec::ConstOrder(1L)),
    binding_ordinal=0,
  )
  let a_tie2 = @ontology.bind_birth_action(
    "b2",
    birth_bk,
    id_expr=@ontology.Expr::LitString("b2"),
    order=Some(@ontology.OrderSpec::ConstOrder(1L)),
    binding_ordinal=0,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s41",
        entities=[slot_auth.build_spec(derived=[d_taken]), bk_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("book_tie", actions=[a_tie1, a_tie2]),
        ],
      ),
    ]) {
    Some(
      @plan.PlanError::CompileNeedsOrder(
        reason="non_injective_static_order",
        ..
      ),
    ) => ()
    _ => fail("expected non_injective_static_order")
  }
}

///|
test "plan: Check(buyer != seller) disambiguation positive (S20) & negative (S50, S79)" {
  fn make_deal_check(
    nullable_parties : Bool,
    scalar_a : @ontology.ScalarRef,
    scalar_b : @ontology.ScalarRef,
  ) -> @plan.PlanError? {
    let (auth, _, (_id, _buyer, _seller, st_col)) = @ontology.define_entity(
      W1,
      "Deal",
      fn(m) {
        (
          m.fact_string("ext_id"),
          m.fact_string("buyer", nullable=nullable_parties),
          m.fact_string("seller", nullable=nullable_parties),
          m.state_col("state", states=["active", "cancelled"], initial_states=[
            "active",
          ]),
        )
      },
    )
    let spec = auth.build_spec(checks=[
      @ontology.CheckConstraint::NeqCols(
        name="chk_distinct_parties",
        col_a="buyer",
        col_b="seller",
      ),
    ])
    let tr_buyer = auth.export_transition(
      "cancel_by_buyer",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, st_col, "cancelled"),
      ]),
    )
    let tr_seller = auth.export_transition(
      "cancel_by_seller",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, st_col, "cancelled"),
      ]),
    )
    let a1 = @ontology.bind_action(
      "buyer_side",
      tr_buyer,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="buyer",
        scalar=scalar_a,
        extra_filter=None,
      ),
    )
    let a2 = @ontology.bind_action(
      "seller_side",
      tr_seller,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="seller",
        scalar=scalar_b,
        extra_filter=None,
      ),
    )
    compile_err([
      @ontology.SchemaModule::new("deal_chk", entities=[spec], interactions=[
        @ontology.InteractionDecl::new("deact", actions=[a1, a2]),
      ]),
    ])
  }

  match
    make_deal_check(
      false,
      @ontology.ScalarRef::ParamScalar("uid"),
      @ontology.ScalarRef::ParamScalar("uid"),
    ) {
    None => ()
    Some(_) => fail("expected S20 Check disambiguation to compile")
  }

  match
    make_deal_check(
      false,
      @ontology.ScalarRef::ParamScalar("u"),
      @ontology.ScalarRef::ParamScalar("v"),
    ) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S50 CompileNeedsOrder")
  }

  match
    make_deal_check(
      true,
      @ontology.ScalarRef::ParamScalar("uid"),
      @ontology.ScalarRef::ParamScalar("uid"),
    ) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S79 nullable Check CompileNeedsOrder")
  }
}

///|
test "plan: SharedTransition exemptions (S11), cross-row d_clash rejection (S65), and forgery rejections (S99, S109, S110)" {
  let (box_auth, _, (_id, n_col, st_col)) = @ontology.define_entity(W1, "Box", fn(
    m,
  ) {
    (
      m.fact_string("ext_id"),
      m.registered_int("n"),
      m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
    )
  })
  let sh_inc = box_auth.export_shared_transition(
    "inc_box",
    from_states=Some(["s0", "s1"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(box_auth, st_col, "s1"),
      @ontology.patch_set(
        box_auth,
        n_col,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(n_col),
          @ontology.Expr::LitInt(1L),
        ),
      ),
    ]),
  )

  let ok_a1 = @ontology.bind_shared_action(
    "a1",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
  )
  let ok_a2 = @ontology.bind_shared_action(
    "a2",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
  )
  let ok_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("s11", entities=[box_auth.build_spec()], interactions=[
      @ontology.InteractionDecl::new("go", actions=[ok_a1, ok_a2]),
    ]),
  ])
  assert_eq(
    ok_plan.interaction("go").unwrap().layers[0].collision_groups[0].exempt_shared_transition,
    true,
  )

  let bad_s99 = @ontology.bind_shared_action(
    "bad99",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
    shared_claims=Some({
      from_states: Some(ReadOnlyArray::from_array(["s0"])),
      valid_from_states: None,
      transition_tag: None,
      reached_state: None,
      claimed_pure_add: None,
      has_custom_override_body: false,
    }),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s99", entities=[box_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[bad_s99]),
      ]),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="shared_transition_from_states_mismatch",
        ..
      ),
    ) => ()
    _ => fail("expected S99 SharedTransitionViolation")
  }

  let bad_s109 = @ontology.bind_shared_action(
    "bad109",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
    shared_claims=Some({
      from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
      valid_from_states: None,
      transition_tag: None,
      reached_state: None,
      claimed_pure_add: Some(true),
      has_custom_override_body: false,
    }),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s109", entities=[box_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[bad_s109]),
      ]),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="shared_transition_pure_add_mismatch",
        ..
      ),
    ) => ()
    _ => fail("expected S109 SharedTransitionViolation")
  }

  let forged_claims : @ontology.SharedBindingClaims = {
    from_states: Some(ReadOnlyArray::from_array(["s0", "s1"])),
    valid_from_states: None,
    transition_tag: Some("fake"),
    reached_state: Some("s1"),
    claimed_pure_add: None,
    has_custom_override_body: false,
  }
  let f1 = @ontology.bind_shared_action(
    "f1",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
    shared_claims=Some(forged_claims),
  )
  let f2 = @ontology.bind_shared_action(
    "f2",
    sh_inc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
    shared_claims=Some(forged_claims),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s110", entities=[box_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[f1, f2]),
      ]),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="shared_transition_tag_mismatch",
        ..
      ),
    ) => ()
    _ => fail("expected S110 SharedTransitionViolation")
  }

  let (grp_auth, _, (_gid, tot_col)) = @ontology.define_entity(W2, "Grp", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.derived_int("tot"))
  })
  let d_tot = grp_auth.define_derived(
    tot_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Box",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(n_col)),
      filter=None,
    ),
  )
  let sh_read_tot = box_auth.export_shared_transition(
    "inc_if_tot",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.row_field_expr(tot_col, @ontology.Expr::LitString("g1")),
        @ontology.Expr::LitInt(10L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(
          box_auth,
          n_col,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(n_col),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let s65_a1 = @ontology.bind_shared_action(
    "row1",
    sh_read_tot,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
  )
  let s65_a2 = @ontology.bind_shared_action(
    "row2",
    sh_read_tot,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s65",
        entities=[box_auth.build_spec(), grp_auth.build_spec(derived=[d_tot])],
        interactions=[
          @ontology.InteractionDecl::new("go", actions=[s65_a1, s65_a2]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S65 CompileNeedsOrder")
  }
}

///|
test "plan: dual-window SCC saturation catches overlapping 1:1 SCC entry (Scenario 64)" {
  let (a_auth, a_ent, (a_st, _a_tag)) = @ontology.define_entity(W1, "NodeA", fn(
    m,
  ) {
    (
      m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      m.fact_string("ext_id"),
    )
  })
  let (b_auth, b_ent, (_afk, b_st)) = @ontology.define_entity(W2, "NodeB", fn(
    m,
  ) {
    (
      m.fact_ref(a_ent, "a_id"),
      m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
    )
  })
  let (d_auth, _, (_did, d_side)) = @ontology.define_entity(W3, "Deal", fn(m) {
    (m.fact_string("ext_id"), m.registered_string("side"))
  })
  let tr_a = a_auth.export_transition(
    "a_s1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(a_auth, a_st, "s1")]),
  )
  let tr_b = b_auth.export_transition(
    "b_s1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(b_auth, b_st, "s1")]),
  )
  let tr_d = d_auth.export_transition(
    "mark_deal",
    body=@ontology.patch_stmt([
      @ontology.patch_set(d_auth, d_side, @ontology.Expr::LitString("done")),
    ]),
  )
  let rules = [
    @ontology.bind_transition_on_enter(
      "a_to_b",
      a_ent,
      cause_state="s1",
      tr_b,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="a_id",
        scalar=@ontology.ScalarRef::CausePkScalar,
        extra_filter=None,
      ),
    ),
    @ontology.bind_transition_on_enter(
      "b_to_a",
      b_ent,
      cause_state="s1",
      tr_a,
      match_spec=@ontology.MatchSpec::MatchUpFk(
        fk_col="a_id",
        parent_ref_col="id",
      ),
    ),
    @ontology.bind_transition_on_enter(
      "a_marks_deal",
      a_ent,
      cause_state="s1",
      tr_d,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
    ),
  ]
  let b_spec = b_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_b_aid",
      cols=ReadOnlyArray::from_array(["a_id"]),
    ),
  ])
  let act1 = @ontology.bind_action(
    "enter_a",
    tr_a,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
  )
  let act2 = @ontology.bind_action(
    "enter_b",
    tr_b,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s64",
        entities=[a_auth.build_spec(), b_spec, d_auth.build_spec()],
        cascade_rules=rules,
        interactions=[
          @ontology.InteractionDecl::new("dual_enter", actions=[act1, act2]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S64 multi-entry 1:1 SCC CompileNeedsOrder")
  }

  let single_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s64_single",
      entities=[a_auth.build_spec(), b_spec, d_auth.build_spec()],
      cascade_rules=rules,
      interactions=[
        @ontology.InteractionDecl::new("single_enter", actions=[act1]),
      ],
    ),
  ])
  assert_true(single_plan.interaction("single_enter") is Some(_))
}

///|
test "plan: MatchKeyOrBorn unordered rejected, ordered accepted (S112), fact mutation rejected, SCC rejected" {
  let (w_auth, w_ent, (cur_col, bal_col)) = @ontology.define_entity(
    W1,
    "Wallet",
    fn(m) { (m.fact_string("currency"), m.registered_int("bal")) },
  )
  let kob_good = w_auth.export_birth(
    "credit_wallet",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(w_auth, cur_col, @ontology.Expr::LitString("JPY")),
        @ontology.patch_set(w_auth, bal_col, @ontology.Expr::LitInt(30L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_set(
          w_auth,
          bal_col,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(bal_col),
            @ontology.Expr::LitInt(30L),
          ),
        ),
      ]),
    ),
  )

  let k1 = @ontology.bind_birth_action(
    "k1",
    kob_good,
    id_expr=@ontology.Expr::LitString("w1"),
    binding_ordinal=1,
  )
  let k2 = @ontology.bind_birth_action(
    "k2",
    kob_good,
    id_expr=@ontology.Expr::LitString("w1"),
    binding_ordinal=2,
  )
  match
    compile_err([
      @ontology.SchemaModule::new("kob_unord", entities=[w_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[k1, k2]),
      ]),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected CompileNeedsOrder for unordered MatchKeyOrBorn")
  }

  let ko1 = @ontology.bind_birth_action(
    "k1",
    kob_good,
    id_expr=@ontology.Expr::LitString("w1"),
    order=Some(@ontology.OrderSpec::ConstOrder(1L)),
    binding_ordinal=1,
  )
  let ko2 = @ontology.bind_birth_action(
    "k2",
    kob_good,
    id_expr=@ontology.Expr::LitString("w1"),
    order=Some(@ontology.OrderSpec::ConstOrder(2L)),
    binding_ordinal=2,
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("kob_ord", entities=[w_auth.build_spec()], interactions=[
      @ontology.InteractionDecl::new("go", actions=[ko1, ko2]),
    ]),
  ])

  let kob_bad_fact = w_auth.export_birth(
    "bad_kob",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(w_auth, cur_col, @ontology.Expr::LitString("JPY")),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.birth_set(w_auth, cur_col, @ontology.Expr::LitString("USD")),
      ]),
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("kob_bf", entities=[w_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[
          @ontology.bind_birth_action(
            "bf",
            kob_bad_fact,
            id_expr=@ontology.Expr::LitString("w1"),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::FactColumnImmutable(entity="Wallet", col="currency", ..),
    ) => ()
    _ => fail("expected FactColumnImmutable on KeyOrBorn on_existing")
  }

  let r_kob_scc = @ontology.bind_birth_on_born(
    "kob_loop",
    w_ent,
    kob_good,
    id_expr=@ontology.Expr::CausePk,
  )
  match
    compile_err([
      @ontology.SchemaModule::new("kob_scc", entities=[w_auth.build_spec()], cascade_rules=[
        r_kob_scc,
      ]),
    ]) {
    Some(@plan.PlanError::BornInCascadeScc(entity="Wallet")) => ()
    _ => fail("expected BornInCascadeScc for MatchKeyOrBorn loop")
  }
}

///|
test "plan: MatchUpFk(parent_ref_col), CauseColOrder, pure blind add (S08/S16), & observed add (S23)" {
  let (p_auth, p_ent, (_pid, _code, p_st, p_bal)) = @ontology.define_entity(
    W1,
    "Parent",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_string("code"),
        m.state_col("state", states=["unpaid", "paid"], initial_states=[
          "unpaid",
        ]),
        m.registered_int("bal"),
      )
    },
  )
  let p_spec = p_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_parent_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let (pay_auth, pay_ent, (_pay_id, _pcode, _paid_seq, pay_st)) = @ontology.define_entity(
    W2,
    "Payment",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_ref(p_ent, "parent_code", parent_ref_col="code"),
        m.fact_int("paid_seq"),
        m.state_col("state", states=["open", "paid"], initial_states=["open"]),
      )
    },
  )
  let tr_p = p_auth.export_transition(
    "mark_paid",
    from_states=Some(["unpaid"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "paid")]),
  )
  let r_alt = @ontology.bind_transition_on_enter(
    "pay_marks_parent",
    pay_ent,
    cause_state="paid",
    tr_p,
    match_spec=@ontology.MatchSpec::MatchUpFk(
      fk_col="parent_code",
      parent_ref_col="code",
    ),
    order=Some(@ontology.OrderSpec::CauseColOrder(col="paid_seq")),
  )
  let tr_pay = pay_auth.export_transition(
    "settle",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(pay_auth, pay_st, "paid")]),
  )
  let act_pay = @ontology.bind_action(
    "settle_pay",
    tr_pay,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="pay1"),
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s111",
      entities=[p_spec, pay_auth.build_spec()],
      cascade_rules=[r_alt],
      interactions=[@ontology.InteractionDecl::new("settle", actions=[act_pay])],
    ),
  ])

  let bad_root = @ontology.bind_action(
    "bad_cause_ord",
    tr_pay,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="pay1"),
    order=Some(@ontology.OrderSpec::CauseColOrder(col="paid_seq")),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "bad_co",
        entities=[p_spec, pay_auth.build_spec()],
        interactions=[@ontology.InteractionDecl::new("bad", actions=[bad_root])],
      ),
    ]) {
    Some(
      @plan.PlanError::RootActionCannotUseCauseColOrder(decl="bad_cause_ord"),
    ) => ()
    _ => fail("expected RootActionCannotUseCauseColOrder")
  }

  let tr_add = p_auth.export_transition(
    "add_bal",
    body=@ontology.patch_stmt([
      @ontology.patch_add(p_auth, p_bal, @ontology.Expr::LitInt(10L)),
    ]),
  )
  let add1 = @ontology.bind_action(
    "add1",
    tr_add,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
  )
  let add2 = @ontology.bind_action(
    "add2",
    tr_add,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
  )
  let add_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("s16", entities=[p_spec], interactions=[
      @ontology.InteractionDecl::new("adds", actions=[add1, add2]),
    ]),
  ])
  assert_eq(
    add_plan.interaction("adds").unwrap().layers[0].collision_groups[0].exempt_pure_add,
    true,
  )

  let tr_guard = p_auth.export_transition(
    "guarded_withdraw",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.field_expr(p_bal),
        @ontology.Expr::LitInt(5L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(p_auth, p_bal, @ontology.Expr::LitInt(-5L)),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="INSUFFICIENT",
        branch_ordinal=0,
      ),
    ),
  )
  let g_act = @ontology.bind_action(
    "withdraw",
    tr_guard,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s23", entities=[p_spec], interactions=[
        @ontology.InteractionDecl::new("mix", actions=[add1, g_act]),
      ]),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S23 CompileNeedsOrder")
  }
}

///|
test "plan: isolation derivation, G_tbl SCC gates (multi-table + self-ref Lookup), WAR cycle, indexes & listing" {
  let (iso_auth, _, (_iid, hits_col)) = @ontology.define_entity(W1, "Counter", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.registered_int("hits"))
  })
  let tr_hit = iso_auth.export_transition(
    "inc_hits",
    body=@ontology.patch_stmt([
      @ontology.patch_add(iso_auth, hits_col, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let act_pk = @ontology.bind_action(
    "by_pk",
    tr_hit,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    ),
  )
  let act_pred = @ontology.bind_action(
    "by_hits_pred",
    tr_hit,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="hits",
      scalar=@ontology.ScalarRef::ConstScalar("10"),
      extra_filter=None,
    ),
  )
  let rc_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("rc_only", entities=[iso_auth.build_spec()], interactions=[
      @ontology.InteractionDecl::new("pk_hit", actions=[act_pk]),
    ]),
  ])
  assert_eq(
    rc_plan.interaction("pk_hit").unwrap().isolation,
    @plan.IsolationLevel::ReadCommitted,
  )

  let ser_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "ser_overlap",
      entities=[iso_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("pk_hit", actions=[act_pk]),
        @ontology.InteractionDecl::new("pred_hit", actions=[act_pred]),
      ],
    ),
  ])
  // D-07.2 / D-08.5: same conflict group with two-level group gate — point write `pk_hit` takes
  // Shared(gid) while uncovered non-PK scan `pred_hit` takes Exclusive(gid) (100% mutually exclusive).
  let pred_ip = ser_plan.interaction("pred_hit").unwrap()
  let pk_ip = ser_plan.interaction("pk_hit").unwrap()
  assert_eq(pred_ip.conflict_group_id, pk_ip.conflict_group_id)
  assert_eq(pred_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(pk_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  match (pred_ip.group_gate_mode, pk_ip.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ => fail("expected Exclusive(g) for pred_hit and Shared(g) for pk_hit")
  }
  assert_true(pred_ip.requires_step2_runtime_protocol)
  assert_true(pk_ip.requires_step2_runtime_protocol)

  let (emp_auth, _, (_eid, _mgr, name_col, mgr_name_col)) = @ontology.define_entity(
    W2,
    "Emp",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.registered_self_ref("mgr_id"),
        m.registered_string("name"),
        m.derived_string("mgr_name"),
      )
    },
  )
  let d_mgr = emp_auth.define_derived(
    mgr_name_col,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("mgr_id"),
      target_entity="Emp",
      target_col="name",
    ),
  )
  let tr_rename = emp_auth.export_transition(
    "rename",
    body=@ontology.patch_stmt([
      @ontology.patch_set(emp_auth, name_col, @ontology.Expr::Param("new_name")),
    ]),
  )
  let emp_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "self_lkp",
      entities=[emp_auth.build_spec(derived=[d_mgr])],
      interactions=[
        @ontology.InteractionDecl::new("rename_emp", actions=[
          @ontology.bind_action(
            "do_rename",
            tr_rename,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          ),
        ]),
      ],
    ),
  ])
  let rename_ip = emp_plan.interaction("rename_emp").unwrap()
  assert_eq(rename_ip.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(rename_ip.required_scc_gates.length(), 1)
  assert_true(emp_plan.indexes().length() >= 2)
  assert_true(emp_plan.listing().contains("CompiledPlan Listing"))

  let (ta_auth, _, (_ta_id, ta_v)) = @ontology.define_entity(W3, "TabA", fn(m) {
    (m.fact_string("ext_id"), m.registered_int("v"))
  })
  let (tb_auth, _, (_tb_id, tb_v)) = @ontology.define_entity(W4, "TabB", fn(m) {
    (m.fact_string("ext_id"), m.registered_int("v"))
  })
  let tr_ta = ta_auth.export_transition(
    "copy_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        ta_auth,
        ta_v,
        @ontology.row_field_expr(tb_v, @ontology.Expr::LitString("b1")),
      ),
    ]),
  )
  let tr_tb = tb_auth.export_transition(
    "copy_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        tb_auth,
        tb_v,
        @ontology.row_field_expr(ta_v, @ontology.Expr::LitString("a1")),
      ),
    ]),
  )
  let war_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s17_war",
      entities=[ta_auth.build_spec(), tb_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("swap_ab", actions=[
          @ontology.bind_action(
            "upd_a",
            tr_ta,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
          @ontology.bind_action(
            "upd_b",
            tr_tb,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(
    war_plan.interaction("swap_ab").unwrap().layers[0].has_cross_table_war_cycle,
    true,
  )
  assert_true(war_plan.listing().contains("war_cycle_sibling_cte"))
}

///|
test "plan: coprime (2,3,4,5) SCC polynomial static checks bound" {
  let ents : Array[@ontology.EntitySpec] = []
  let rules : Array[@ontology.CascadeRuleDecl] = []
  let acts : Array[@ontology.ActionDecl] = []
  let ks = [2, 3, 4, 5]
  for idx = 0; idx < ks.length(); idx = idx + 1 {
    let k = ks[idx]
    let p_ent_name = "P\{idx}"
    let c_ent_name = "C\{idx}"
    let (p_auth, p_ent, p_st) = @ontology.define_entity(W1, p_ent_name, fn(m) {
      m.state_col("state", states=["p0", "p1"], initial_states=["p0"])
    })
    let c_states : Array[String] = []
    for j = 0; j <= k; j = j + 1 {
      c_states.push("s\{j}")
    }
    let (c_auth, c_ent, (_pfk, c_st)) = @ontology.define_entity(
      W2,
      c_ent_name,
      fn(m) {
        (
          m.fact_ref(p_ent, "pid"),
          m.state_col("state", states=c_states, initial_states=["s0"]),
        )
      },
    )
    ents.push(p_auth.build_spec())
    ents.push(c_auth.build_spec())
    let t_up = p_auth.export_shared_transition(
      "up_\{idx}",
      from_states=Some(["p0"]),
      body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "p1")]),
    )
    let t_s1 = c_auth.export_transition(
      "c_to_s1_\{idx}",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "s1")]),
    )
    rules.push(
      @ontology.bind_transition_on_enter(
        "p_fan_\{idx}",
        p_ent,
        cause_state="p1",
        t_s1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="pid",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    )
    for j = 1; j < k; j = j + 1 {
      let cur_s = "s\{j}"
      let nxt_s = "s\{j + 1}"
      let t_step = c_auth.export_transition(
        "step_\{idx}_\{j}",
        from_states=Some([cur_s]),
        body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, nxt_s)]),
      )
      rules.push(
        @ontology.bind_transition_on_enter(
          "r_step_\{idx}_\{j}",
          c_ent,
          cause_state=cur_s,
          t_step,
          match_spec=@ontology.MatchSpec::MatchSelf,
        ),
      )
    }
    rules.push(
      @ontology.bind_shared_transition_on_enter(
        "c_up_\{idx}",
        c_ent,
        cause_state="s\{k}",
        t_up,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="pid",
          parent_ref_col="id",
        ),
      ),
    )
    acts.push(
      @ontology.bind_action(
        "start_\{idx}",
        t_s1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="c_\{idx}"),
      ),
    )
  }
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("coprime", entities=ents, cascade_rules=rules, interactions=[
      @ontology.InteractionDecl::new("go", actions=acts),
    ]),
  ])
  let cg = plan.cascade_graph()
  assert_true(cg.max_layers <= @plan.MAX_COMPILED_CASCADE_LAYERS)
  let ip = plan.interaction("go").unwrap()
  assert_true(ip.static_checks_visited <= cg.max_layers + 5)
}

///|
test "plan: depth-2 multi-state tree SCC exact B_0=17 (Scenario 37) & multi-cause Check rejected (Scenario 32)" {
  // Scenario 37: Order[1] <-> Escrow[2] <-> SubEscrow[2] => B_2=2, B_1=2+3*2=8, B_0=1+2*8=17!
  let (ord_auth, ord_ent, o_st) = @ontology.define_entity(W1, "Order", fn(m) {
    m.state_col("state", states=["open", "closing"], initial_states=["open"])
  })
  let (esc_auth, esc_ent, (_oid, e_st)) = @ontology.define_entity(
    W2,
    "Escrow",
    fn(m) {
      (
        m.fact_ref(ord_ent, "order_id"),
        m.state_col("state", states=["held", "releasing", "released"], initial_states=[
          "held",
        ]),
      )
    },
  )
  let (sub_auth, sub_ent, (_eid, s_st)) = @ontology.define_entity(
    W3,
    "SubEscrow",
    fn(m) {
      (
        m.fact_ref(esc_ent, "escrow_id"),
        m.state_col("state", states=["active", "draining", "drained"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let sh_ord = ord_auth.export_shared_transition(
    "o_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(ord_auth, o_st, "closing")]),
  )
  let tr_e_rel = esc_auth.export_transition(
    "e_rel",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(esc_auth, e_st, "releasing"),
    ]),
  )
  let tr_e_done = esc_auth.export_transition(
    "e_done",
    from_states=Some(["releasing"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(esc_auth, e_st, "released"),
    ]),
  )
  let tr_s_drain = sub_auth.export_transition(
    "s_drain",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(sub_auth, s_st, "draining"),
    ]),
  )
  let tr_s_done = sub_auth.export_transition(
    "s_done",
    from_states=Some(["draining"]),
    body=@ontology.patch_stmt([@ontology.patch_state(sub_auth, s_st, "drained")]),
  )
  let s37_rules = [
    @ontology.bind_transition_on_enter(
      "o_to_e",
      ord_ent,
      cause_state="closing",
      tr_e_rel,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="order_id",
        scalar=@ontology.ScalarRef::CausePkScalar,
        extra_filter=None,
      ),
    ),
    @ontology.bind_transition_on_enter(
      "e_to_s",
      esc_ent,
      cause_state="releasing",
      tr_s_drain,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="escrow_id",
        scalar=@ontology.ScalarRef::CausePkScalar,
        extra_filter=None,
      ),
    ),
    @ontology.bind_transition_on_enter(
      "s_self",
      sub_ent,
      cause_state="draining",
      tr_s_done,
      match_spec=@ontology.MatchSpec::MatchSelf,
    ),
    @ontology.bind_transition_on_enter(
      "s_up_e",
      sub_ent,
      cause_state="drained",
      tr_e_done,
      match_spec=@ontology.MatchSpec::MatchUpFk(
        fk_col="escrow_id",
        parent_ref_col="id",
      ),
      order=Some(@ontology.OrderSpec::ConstOrder(1L)),
      binding_ordinal=1,
    ),
    @ontology.bind_shared_transition_on_enter(
      "e_up_o",
      esc_ent,
      cause_state="released",
      sh_ord,
      match_spec=@ontology.MatchSpec::MatchUpFk(
        fk_col="order_id",
        parent_ref_col="id",
      ),
    ),
  ]
  let plan37 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "s37",
      entities=[
        ord_auth.build_spec(),
        esc_auth.build_spec(),
        sub_auth.build_spec(),
      ],
      cascade_rules=s37_rules,
      interactions=[
        @ontology.InteractionDecl::new("go", actions=[
          @ontology.bind_shared_action(
            "a0",
            sh_ord,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(plan37.cascade_graph().max_layers, 17)

  // Scenario 32: multi-cause (batch) user deactivation -> Check(buyer != seller) CANNOT disambiguate!
  let (u_auth, u_ent, u_st) = @ontology.define_entity(W1, "User", fn(m) {
    m.state_col("state", states=["active", "gone"], initial_states=["active"])
  })
  let (d_auth, _, (_did, _b, _s, d_st)) = @ontology.define_entity(W2, "Deal", fn(
    m,
  ) {
    (
      m.fact_string("ext_id"),
      m.fact_ref(u_ent, "buyer"),
      m.fact_ref(u_ent, "seller"),
      m.state_col("state", states=["open", "closed"], initial_states=["open"]),
    )
  })
  let d_spec = d_auth.build_spec(checks=[
    @ontology.CheckConstraint::NeqCols(
      name="chk_bs",
      col_a="buyer",
      col_b="seller",
    ),
  ])
  let tr_u = u_auth.export_transition(
    "deactivate",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(u_auth, u_st, "gone")]),
  )
  let tr_d = d_auth.export_transition(
    "close_deal",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "closed")]),
  )
  let r_b = @ontology.bind_transition_on_enter(
    "by_buyer",
    u_ent,
    cause_state="gone",
    tr_d,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="buyer",
      scalar=@ontology.ScalarRef::CausePkScalar,
      extra_filter=None,
    ),
  )
  let r_s = @ontology.bind_transition_on_enter(
    "by_seller",
    u_ent,
    cause_state="gone",
    tr_d,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="seller",
      scalar=@ontology.ScalarRef::CausePkScalar,
      extra_filter=None,
    ),
  )
  // Batch root action -> cause_mult == Many -> Check cannot disambiguate -> CompileNeedsOrder!
  let act_batch_u = @ontology.bind_action(
    "batch_deact",
    tr_u,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("uid"),
      extra_filter=None,
    ),
    is_batch=true,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s32",
        entities=[u_auth.build_spec(), d_spec],
        cascade_rules=[r_b, r_s],
        interactions=[
          @ontology.InteractionDecl::new("deact_many", actions=[act_batch_u]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S32 multi-cause Check CompileNeedsOrder")
  }
}

///|
test "plan: multi-table G_tbl cycle (bidirectional Lookup) & many-cause MatchUpFk collision (S78)" {
  let (a_auth, a_ent, (_aid, a_label, a_b_label)) = @ontology.define_entity(
    W1,
    "EntA",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.registered_string("label"),
        m.derived_string("b_label"),
      )
    },
  )
  let (b_auth, b_ent, (_bid, _a_ptr, b_label, b_a_label)) = @ontology.define_entity(
    W2,
    "EntB",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.registered_ref(a_ent, "a_id"),
        m.registered_string("label"),
        m.derived_string("a_label"),
      )
    },
  )
  let _ = a_b_label
  let d_ba = b_auth.define_derived(
    b_a_label,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("a_id"),
      target_entity="EntA",
      target_col="label",
    ),
  )
  let tr_a = a_auth.export_transition(
    "set_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(a_auth, a_label, @ontology.Expr::LitString("A2")),
    ]),
  )
  let tr_b = b_auth.export_transition(
    "set_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(b_auth, b_label, @ontology.Expr::LitString("B2")),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "gtbl_2",
      entities=[a_auth.build_spec(), b_auth.build_spec(derived=[d_ba])],
      interactions=[
        @ontology.InteractionDecl::new("upd_a", actions=[
          @ontology.bind_action(
            "a1",
            tr_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
        ]),
        @ontology.InteractionDecl::new("upd_b", actions=[
          @ontology.bind_action(
            "b1",
            tr_b,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          ),
        ]),
      ],
    ),
  ])
  let _ = b_ent
  // D-06.5: EntB.a_id has ZERO writers/birthers in this module, so Lookup only emits the active
  // reverse edge EntA -> EntB (acyclic) without forging a false EntB -> EntA cycle!
  assert_eq(plan.interaction("upd_a").unwrap().required_scc_gates.length(), 0)
  assert_eq(plan.interaction("upd_b").unwrap().required_scc_gates.length(), 0)

  // Scenario 78: many-cause MatchUpFk updating same parent column without order -> CompileNeedsOrder!
  let (p_auth, p_ent, (_pid, p_last)) = @ontology.define_entity(W3, "Parent", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.registered_string("last_child"))
  })
  let (c_auth, c_ent, (_cid, _pfk, c_st)) = @ontology.define_entity(
    W4,
    "Child",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_ref(p_ent, "parent_id"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    },
  )
  let tr_c = c_auth.export_transition(
    "c_go",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "s1")]),
  )
  let tr_p = p_auth.export_transition(
    "set_last",
    body=@ontology.patch_stmt([
      @ontology.patch_set(p_auth, p_last, @ontology.Expr::CausePk),
    ]),
  )
  let r78 = @ontology.bind_transition_on_enter(
    "child_marks_parent",
    c_ent,
    cause_state="s1",
    tr_p,
    match_spec=@ontology.MatchSpec::MatchUpFk(
      fk_col="parent_id",
      parent_ref_col="id",
    ),
  )
  let act78 = @ontology.bind_action(
    "batch_c",
    tr_c,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
    is_batch=true,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s78",
        entities=[p_auth.build_spec(), c_auth.build_spec()],
        cascade_rules=[r78],
        interactions=[@ontology.InteractionDecl::new("go", actions=[act78])],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S78 many-cause MatchUpFk CompileNeedsOrder")
  }
}

///|
test "plan: S35 figure-8 SCC, S48 single-cause multi-target, S63 cross-layer 1:1 SCC, SharedTransition guards, SymmetricUnique & Gate isolation" {
  // 1) SharedTransition rejecting external Param input, custom body override, and MatchBorn
  let (b_auth, _, (_bid, b_n)) = @ontology.define_entity(W1, "Box", fn(m) {
    (m.fact_string("ext_id"), m.registered_int("n"))
  })
  let sh_ext = b_auth.export_shared_transition(
    "bad_param_shared",
    body=@ontology.patch_stmt([
      @ontology.patch_set(b_auth, b_n, @ontology.Expr::Param("x")),
    ]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("sh_ext", entities=[b_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[
          @ontology.bind_shared_action(
            "a",
            sh_ext,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="shared_transition_body_uses_external_input",
        ..
      ),
    ) => ()
    _ => fail("expected shared_transition_body_uses_external_input")
  }

  let sh_ok = b_auth.export_shared_transition(
    "ok_inc",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        b_auth,
        b_n,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(b_n),
          @ontology.Expr::LitInt(1L),
        ),
      ),
    ]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("sh_born", entities=[b_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("go", actions=[
          @ontology.bind_shared_action(
            "a",
            sh_ok,
            match_spec=@ontology.MatchSpec::MatchBorn(
              id_expr=@ontology.Expr::LitString("b1"),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="born_or_key_or_born_cannot_claim_shared_transition",
        ..
      ),
    ) => ()
    _ => fail("expected born_or_key_or_born_cannot_claim_shared_transition")
  }

  match
    compile_err([
      @ontology.SchemaModule::new(
        "sh_override",
        entities=[b_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("go", actions=[
            @ontology.bind_shared_action(
              "a",
              sh_ok,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
              shared_claims=Some({
                from_states: None,
                valid_from_states: None,
                transition_tag: None,
                reached_state: None,
                claimed_pure_add: None,
                has_custom_override_body: true,
              }),
            ),
          ]),
        ],
      ),
    ]) {
    Some(
      @plan.PlanError::SharedTransitionViolation(
        reason="shared_transition_cannot_override_do",
        ..
      ),
    ) => ()
    _ => fail("expected shared_transition_cannot_override_do")
  }

  // 2) Scenario 48: single-cause multi-target MatchByColEq derived clash rejected
  let (g_auth, g_ent, (_gid, g_sum)) = @ontology.define_entity(W2, "Grp", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.derived_int("sum_v"))
  })
  let (m_auth, _, (_mid, _gfk, m_v)) = @ontology.define_entity(W3, "Mem", fn(
    m,
  ) {
    (
      m.fact_string("ext_id"),
      m.fact_ref(g_ent, "grp_id"),
      m.registered_int("v"),
    )
  })
  let d_sum = g_auth.define_derived(
    g_sum,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Mem",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("grp_id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(m_v)),
      filter=None,
    ),
  )
  let tr_m = m_auth.export_transition(
    "set_v_from_sum",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        m_auth,
        m_v,
        @ontology.row_field_expr(g_sum, @ontology.Expr::LitString("g1")),
      ),
    ]),
  )
  let act48 = @ontology.bind_action(
    "upd_all_in_grp",
    tr_m,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="grp_id",
      scalar=@ontology.ScalarRef::ConstScalar("g1"),
      extra_filter=None,
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s48",
        entities=[g_auth.build_spec(derived=[d_sum]), m_auth.build_spec()],
        interactions=[@ontology.InteractionDecl::new("go", actions=[act48])],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S48 single-cause multi-target CompileNeedsOrder")
  }

  // 3) SymmetricUnique classification + GateDecl upgrading ReadCommitted -> Serializable
  let (pair_auth, _, (_pid, _u1, _u2, p_bal, p_st)) = @ontology.define_entity(
    W4,
    "Pair",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_string("u1"),
        m.fact_string("u2"),
        m.registered_int("bal"),
        m.state_col("state", states=["open", "settled"], initial_states=["open"]),
      )
    },
  )
  let gate_bal = pair_auth.define_gate(
    "non_neg_bal",
    entered_state="settled",
    refusal_code="UNDERFUNDED",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Gte,
      @ontology.field_expr(p_bal),
      @ontology.Expr::LitInt(0L),
    ),
  )
  let p_spec = pair_auth.build_spec(
    uniques=[
      @ontology.UniqueConstraint::SymmetricUnique(
        name="uq_pair_sym",
        col_a="u1",
        col_b="u2",
      ),
    ],
    gates=[gate_bal],
  )
  let tr_bal = pair_auth.export_transition(
    "bump_bal",
    body=@ontology.patch_stmt([
      @ontology.patch_add(pair_auth, p_bal, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let _ = p_st
  let plan_sym = @plan.compile_modules([
    @ontology.SchemaModule::new("sym_gate", entities=[p_spec], interactions=[
      @ontology.InteractionDecl::new("bump", actions=[
        @ontology.bind_action(
          "a",
          tr_bal,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
        ),
      ]),
    ]),
  ])
  assert_eq(plan_sym.unique_constraints().length(), 1)
  assert_eq(plan_sym.unique_constraints()[0].is_symmetric, true)
  assert_eq(
    plan_sym.unique_constraints()[0].mode,
    @plan.UniqueMode::ImmediateImmutable,
  )
  // D-06.3: GateDecl on entered_state="settled" is attributed ONLY to interactions entering "settled";
  // `bump` never enters "settled", so it stays single-row ReadCommitted + NoGate!
  let bump_ip = plan_sym.interaction("bump").unwrap()
  assert_eq(bump_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(bump_ip.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_false(bump_ip.requires_step2_runtime_protocol)

  // 4) Scenario 35: figure-eight 3-node M:N SCC rejected (Link joins two parents via two FKs)
  let (f_a, f_a_ent, f_a_st) = @ontology.define_entity(W1, "FigA", fn(m) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let (f_b, f_b_ent, f_b_st) = @ontology.define_entity(W2, "FigB", fn(m) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let (f_j, f_j_ent, (_fa_fk, _fb_fk, f_j_st)) = @ontology.define_entity(
    W3,
    "FigJoin",
    fn(m) {
      (
        m.fact_ref(f_a_ent, "a_id"),
        m.fact_ref(f_b_ent, "b_id"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    },
  )
  let tr_fa = f_a.export_transition(
    "fa1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(f_a, f_a_st, "s1")]),
  )
  let tr_fb = f_b.export_transition(
    "fb1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(f_b, f_b_st, "s1")]),
  )
  let tr_fj = f_j.export_transition(
    "fj1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(f_j, f_j_st, "s1")]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s35_fig8",
        entities=[f_a.build_spec(), f_b.build_spec(), f_j.build_spec()],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "a_j",
            f_a_ent,
            cause_state="s1",
            tr_fj,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "j_a",
            f_j_ent,
            cause_state="s1",
            tr_fa,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="a_id",
              parent_ref_col="id",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "b_j",
            f_b_ent,
            cause_state="s1",
            tr_fj,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="b_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "j_b",
            f_j_ent,
            cause_state="s1",
            tr_fb,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="b_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ]) {
    Some(@plan.PlanError::MultiParentFkBranchInScc(entity="FigJoin")) => ()
    _ => fail("expected S35 MultiParentFkBranchInScc(FigJoin)")
  }

  // 5) Scenario 63: cross-layer overlapping entry into 1:1 SCC upgrades scc_many_rem -> CompileNeedsOrder
  let (c_a, c_a_ent, c_a_st) = @ontology.define_entity(W1, "CycA", fn(m) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let (c_b, c_b_ent, (_cafk, c_b_st)) = @ontology.define_entity(W2, "CycB", fn(
    m,
  ) {
    (
      m.fact_ref(c_a_ent, "a_id"),
      m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
    )
  })
  let (c_d, c_d_ent, c_d_st) = @ontology.define_entity(W3, "Delay", fn(m) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let (c_out, _, (_oid, c_out_v)) = @ontology.define_entity(W4, "Sink", fn(m) {
    (m.fact_string("ext_id"), m.registered_string("v"))
  })
  let tr_ca = c_a.export_transition(
    "ca1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_a, c_a_st, "s1")]),
  )
  let tr_cb = c_b.export_transition(
    "cb1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_b, c_b_st, "s1")]),
  )
  let tr_cd = c_d.export_transition(
    "cd1",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_d, c_d_st, "s1")]),
  )
  let tr_sink = c_out.export_transition(
    "mark_sink",
    body=@ontology.patch_stmt([
      @ontology.patch_set(c_out, c_out_v, @ontology.Expr::LitString("hit")),
    ]),
  )
  let cb_spec = c_b.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_cb_aid",
      cols=ReadOnlyArray::from_array(["a_id"]),
    ),
  ])
  match
    compile_err([
      @ontology.SchemaModule::new(
        "s63_overlap",
        entities=[
          c_a.build_spec(),
          cb_spec,
          c_d.build_spec(),
          c_out.build_spec(),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "ca_to_cb",
            c_a_ent,
            cause_state="s1",
            tr_cb,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "cb_to_ca",
            c_b_ent,
            cause_state="s1",
            tr_ca,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="a_id",
              parent_ref_col="id",
            ),
          ),
          // Delayed second wave enters CycA at layer 1 while layer-0 wave still has scc_one_rem > 0!
          @ontology.bind_transition_on_enter(
            "delay_to_ca",
            c_d_ent,
            cause_state="s1",
            tr_ca,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a2"),
          ),
          @ontology.bind_transition_on_enter(
            "ca_marks_sink",
            c_a_ent,
            cause_state="s1",
            tr_sink,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="sink1"),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new("cross_layer_overlap", actions=[
            @ontology.bind_action(
              "wave0_ca",
              tr_ca,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            ),
            @ontology.bind_action(
              "wave0_delay",
              tr_cd,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            ),
          ]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("expected S63 cross-layer overlapping 1:1 SCC CompileNeedsOrder")
  }
}

///|
test "plan: DEF-C17-01 MatchKeyOrBorn fact_init_cols clash & no pure_add exemption" {
  // DEF-C17-01a: unordered batch MatchKeyOrBorn writing ONLY FactRole slot_id in on_born, reading AdvSlot.taken
  let (slot_auth, slot_ent, (_sid, _cap, taken_col)) = @ontology.define_entity(
    W1,
    "AdvSlot",
    fn(m) {
      (m.fact_string("ext_id"), m.fact_int("cap"), m.derived_int("taken"))
    },
  )
  let (bk_auth, _, (_bid, slot_fk, qty_col)) = @ontology.define_entity(
    W2,
    "AdvBooking",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.fact_ref(slot_ent, "slot_id"),
        m.registered_int("qty"),
      )
    },
  )
  let d_taken = slot_auth.define_derived(
    taken_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="AdvBooking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot_id")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let kob_fact_only = bk_auth.export_birth(
    "kob_book",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.row_field_expr(taken_col, @ontology.Expr::LitString("s1")),
          @ontology.Expr::LitInt(2L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.birth_set(bk_auth, slot_fk, @ontology.Expr::LitString("s1")),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
      on_existing=@ontology.TransitionStmt::Skip,
    ),
  )
  let act_kob_batch = @ontology.bind_birth_action(
    "batch_kob",
    kob_fact_only,
    id_expr=@ontology.Expr::ArgField("id"),
    is_batch=true,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "def_c17_01a",
        entities=[slot_auth.build_spec(derived=[d_taken]), bk_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("book_kob", actions=[act_kob_batch]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "DEF-C17-01a: expected CompileNeedsOrder for MatchKeyOrBorn fact_init_cols",
      )
  }

  // DEF-C17-01b: MatchKeyOrBorn with on_born=Skip, on_existing=patch_add must NOT get pure_add exemption
  let kob_add = bk_auth.export_birth(
    "kob_add",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Skip,
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(bk_auth, qty_col, @ontology.Expr::LitInt(1L)),
      ]),
    ),
  )
  let k1 = @ontology.bind_birth_action(
    "k1",
    kob_add,
    id_expr=@ontology.Expr::LitString("b1"),
    binding_ordinal=1,
  )
  let k2 = @ontology.bind_birth_action(
    "k2",
    kob_add,
    id_expr=@ontology.Expr::LitString("b1"),
    binding_ordinal=2,
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "def_c17_01b",
        entities=[slot_auth.build_spec(), bk_auth.build_spec()],
        interactions=[@ontology.InteractionDecl::new("go", actions=[k1, k2])],
      ),
    ]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "DEF-C17-01b: expected CompileNeedsOrder (MatchKeyOrBorn cannot use pure_add exemption)",
      )
  }

  // DEF-C17-01c: non-birth transition using KeyOrBornBranch(on_born=birth_set(fact)) -> FactColumnImmutable
  let sneaky_non_birth = bk_auth.export_transition(
    "sneaky_kob",
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(bk_auth, slot_fk, @ontology.Expr::LitString("s1")),
      ]),
      on_existing=@ontology.TransitionStmt::Skip,
    ),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "def_c17_01c",
        entities=[slot_auth.build_spec(), bk_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("sneak", actions=[
            @ontology.bind_action(
              "do_sneak",
              sneaky_non_birth,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            ),
          ]),
        ],
      ),
    ]) {
    Some(
      @plan.PlanError::FactColumnImmutable(
        entity="AdvBooking",
        col="slot_id",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C17-01c: non-birth KeyOrBornBranch mutating FactRole must raise FactColumnImmutable",
      )
  }
}

///|
test "plan: DEF-C17-02 isolation upgrades on cascade reads, cross-table gate, cross-row param/id/policy & F(w) overlap" {
  // DEF-C17-02a: Serializable interaction reads AdvConfig.flag in Layer-1 cascade -> flip_config must be Serializable
  let (cfg_auth, _, (_cid, cfg_flag)) = @ontology.define_entity(
    W1,
    "AdvConfig",
    fn(m) { (m.fact_string("ext_id"), m.registered_bool("flag")) },
  )
  let (ord_auth, ord_ent, (_oid, ord_st)) = @ontology.define_entity(
    W2,
    "AdvOrder",
    fn(m) {
      (
        m.fact_string("ext_id"),
        m.state_col("state", states=["open", "paid", "closed"], initial_states=[
          "open",
        ]),
      )
    },
  )
  let (aud_auth, _, (_aid, aud_note)) = @ontology.define_entity(
    W3,
    "AdvAudit",
    fn(m) { (m.fact_string("ext_id"), m.registered_string("note")) },
  )
  let tr_pay = ord_auth.export_transition(
    "pay",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(ord_auth, ord_st, "paid")]),
  )
  let tr_aud = aud_auth.export_transition(
    "write_aud",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.row_field_expr(cfg_flag, @ontology.Expr::LitString("c1")),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(aud_auth, aud_note, @ontology.Expr::LitString("on")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_flip = cfg_auth.export_transition(
    "flip",
    body=@ontology.patch_stmt([
      @ontology.patch_set(cfg_auth, cfg_flag, @ontology.Expr::LitBool(true)),
    ]),
  )
  let r_aud = @ontology.bind_transition_on_enter(
    "on_paid_audit",
    ord_ent,
    cause_state="paid",
    tr_aud,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
  )
  let plan_02a = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_02a",
      entities=[
        cfg_auth.build_spec(),
        ord_auth.build_spec(),
        aud_auth.build_spec(),
      ],
      cascade_rules=[r_aud],
      interactions=[
        @ontology.InteractionDecl::new("pay_order", actions=[
          @ontology.bind_action(
            "do_pay",
            tr_pay,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
          ),
        ]),
        @ontology.InteractionDecl::new("flip_config", actions=[
          @ontology.bind_action(
            "do_flip",
            tr_flip,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
    ),
  ])
  // D-06 / D-07.2 / D-08 Layer 1: cascade read connects `pay_order` and `flip_config` into one
  // conflict group; `pay_order` takes Exclusive(gid) while `flip_config` takes Shared(gid).
  let ip_02a_pay = plan_02a.interaction("pay_order").unwrap()
  let ip_02a_flip = plan_02a.interaction("flip_config").unwrap()
  assert_eq(ip_02a_pay.conflict_group_id, ip_02a_flip.conflict_group_id)
  assert_eq(ip_02a_flip.isolation, @plan.IsolationLevel::ReadCommitted)
  match (ip_02a_pay.group_gate_mode, ip_02a_flip.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail("expected Exclusive(g) for pay_order and Shared(g) for flip_config")
  }

  // DEF-C17-02b: single-row PK interaction entering "closed" triggers cross-table gate reading AdvConfig.flag
  let gate_cross = ord_auth.define_gate(
    "require_cfg_flag",
    entered_state="closed",
    refusal_code="CFG_OFF",
    predicate=@ontology.row_field_expr(
      cfg_flag,
      @ontology.Expr::LitString("c1"),
    ),
  )
  let tr_close = ord_auth.export_transition(
    "close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(ord_auth, ord_st, "closed"),
    ]),
  )
  let plan_02b = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_02b",
      entities=[cfg_auth.build_spec(), ord_auth.build_spec(gates=[gate_cross])],
      interactions=[
        @ontology.InteractionDecl::new("close_ord", actions=[
          @ontology.bind_action(
            "do_close",
            tr_close,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
          ),
        ]),
      ],
    ),
  ])
  // D-07.4 / D-08 Layer 1: static cross-table GateDecl EntityCol("AdvConfig", "c1", "flag")
  // is prelocked exclusively in G_tbl order alongside AdvOrder("o1").
  let ip_02b = plan_02b.interaction("close_ord").unwrap()
  assert_eq(ip_02b.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02b.unified_prelocks.length(), 2)
  assert_true(ip_02b.requires_step2_runtime_protocol)

  // DEF-C17-02c: cross-row EntityCol inside param_expr -> Serializable
  let tr_copy = cfg_auth.export_param_transition(
    true,
    "copy_flag_tr",
    body=@ontology.patch_stmt([
      @ontology.patch_set(cfg_auth, cfg_flag, @ontology.Expr::Param("v")),
    ]),
  )
  let plan_02c = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_02c",
      entities=[cfg_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("copy_flag", actions=[
          @ontology.bind_action(
            "do_copy",
            tr_copy,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            param_expr=Some(
              @ontology.row_field_expr(
                cfg_flag,
                @ontology.Expr::LitString("c2"),
              ),
            ),
          ),
        ]),
      ],
    ),
  ])
  // D-07.4 / D-08 Layer 1: static cross-row EntityCol("AdvConfig", "c2", "flag") in param_expr
  // merges both "c1" and "c2" into AdvConfig's unified exclusive prelock (locked in COLLATE "C" ASC).
  let ip_02c = plan_02c.interaction("copy_flag").unwrap()
  assert_eq(ip_02c.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02c.unified_prelocks.length(), 1)
  assert_eq(ip_02c.unified_prelocks[0].entity, "AdvConfig")
  assert_eq(ip_02c.unified_prelocks[0].row_id_sources.length(), 2)
  assert_true(ip_02c.requires_step2_runtime_protocol)

  // DEF-C17-02d: SameRowScalar push closure F(w) overlap with Serializable reader -> Serializable
  let (it_auth, _, (_iid, it_v, it_dbl)) = @ontology.define_entity(
    W4,
    "AdvScalar",
    fn(m) {
      (m.fact_string("ext_id"), m.registered_int("v"), m.derived_int("doubled"))
    },
  )
  let d_dbl = it_auth.define_derived(
    it_dbl,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(it_v),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )
  let tr_set_v = it_auth.export_transition(
    "set_v",
    body=@ontology.patch_stmt([
      @ontology.patch_set(it_auth, it_v, @ontology.Expr::LitInt(5L)),
    ]),
  )
  let tr_read_dbl = it_auth.export_transition(
    "read_dbl_batch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.field_expr(it_dbl),
        @ontology.Expr::LitInt(0L),
      ),
      then_branch=@ontology.TransitionStmt::Skip,
      else_branch=@ontology.TransitionStmt::Refuse(
        code="ZERO",
        branch_ordinal=0,
      ),
    ),
  )
  let plan_02d = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_02d",
      entities=[it_auth.build_spec(derived=[d_dbl])],
      interactions=[
        @ontology.InteractionDecl::new("pk_write_v", actions=[
          @ontology.bind_action(
            "w_v",
            tr_set_v,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
          ),
        ]),
        @ontology.InteractionDecl::new("batch_check_dbl", actions=[
          @ontology.bind_action(
            "chk_dbl",
            tr_read_dbl,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
            is_batch=true,
          ),
        ]),
      ],
    ),
  ])
  // D-06 / D-07.4 / D-08 Layer 1: SameRowScalar push closure connects `pk_write_v` & `batch_check_dbl`
  // into the same single-anchor tree conflict group; `batch_check_dbl` prelocks AdvScalar("x1") exclusively.
  let ip_02d_w = plan_02d.interaction("pk_write_v").unwrap()
  let ip_02d_r = plan_02d.interaction("batch_check_dbl").unwrap()
  assert_eq(ip_02d_w.conflict_group_id, ip_02d_r.conflict_group_id)
  assert_eq(ip_02d_w.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02d_r.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02d_r.unified_prelocks.length(), 1)
  assert_true(ip_02d_r.requires_step2_runtime_protocol)

  // DEF-C17-02e: MatchBorn(id_expr~) cross-row EntityCol, caller_policy Has, & MatchBorn "id" overlap
  let born_cfg = cfg_auth.export_birth(
    "born_cfg",
    body=@ontology.TransitionStmt::Skip,
  )
  let tr_noop_cfg = cfg_auth.export_transition(
    "noop_cfg",
    body=@ontology.TransitionStmt::Skip,
  )
  let plan_02e = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_02e",
      entities=[cfg_auth.build_spec(), ord_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("born_cross_id", actions=[
          @ontology.bind_birth_action(
            "do_born_cross",
            born_cfg,
            id_expr=@ontology.row_field_expr(
              cfg_flag,
              @ontology.Expr::LitString("c0"),
            ),
          ),
        ]),
        @ontology.InteractionDecl::new(
          "policy_has_cross",
          caller_policy=Some(
            @ontology.PolicyExpr::Has(
              entity="AdvOrder",
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ),
          actions=[
            @ontology.bind_action(
              "do_pol",
              tr_flip,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("born_plain_cfg", actions=[
          @ontology.bind_birth_action(
            "do_born_plain",
            born_cfg,
            id_expr=@ontology.Expr::LitString("c9"),
          ),
        ]),
        @ontology.InteractionDecl::new("ser_reads_cfg_id", actions=[
          @ontology.bind_action(
            "do_read_id",
            tr_noop_cfg,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ConstScalar("c9"),
              extra_filter=None,
            ),
            is_batch=true,
          ),
        ]),
      ],
    ),
  ])
  // D-06 / D-07.2 / D-08.5: dynamic `id_expr` (`born_cross_id`) & uncovered `Has` (`policy_has_cross`)
  // take Exclusive(gid), while `born_plain_cfg` & `ser_reads_cfg_id` share the same conflict group with Shared(gid).
  let ip_02e_bc = plan_02e.interaction("born_cross_id").unwrap()
  let ip_02e_ph = plan_02e.interaction("policy_has_cross").unwrap()
  let ip_02e_bp = plan_02e.interaction("born_plain_cfg").unwrap()
  let ip_02e_sr = plan_02e.interaction("ser_reads_cfg_id").unwrap()
  assert_eq(ip_02e_bc.conflict_group_id, ip_02e_bp.conflict_group_id)
  assert_eq(ip_02e_ph.conflict_group_id, ip_02e_bp.conflict_group_id)
  assert_eq(ip_02e_sr.conflict_group_id, ip_02e_bp.conflict_group_id)
  assert_eq(ip_02e_bc.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02e_ph.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_02e_bp.isolation, @plan.IsolationLevel::ReadCommitted)
  match
    (
      ip_02e_bc.group_gate_mode,
      ip_02e_ph.group_gate_mode,
      ip_02e_bp.group_gate_mode,
      ip_02e_sr.group_gate_mode,
    ) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Exclusive(gate_id=g2),
      @plan.GroupGateMode::Shared(gate_id=g3),
      @plan.GroupGateMode::Shared(gate_id=g4),
    ) => {
      assert_eq(g1, g2)
      assert_eq(g2, g3)
      assert_eq(g3, g4)
    }
    _ =>
      fail(
        "expected Exclusive for born_cross_id/policy_has_cross and Shared for born_plain_cfg/ser_reads_cfg_id",
      )
  }
}

///|
test "plan: DEF-C17-03 G_tbl entity_lock_order respects acyclic topological order (PaymentOrder -> Account)" {
  let (po_auth, po_ent, po_st) = @ontology.define_entity(W1, "PaymentOrder", fn(
    m,
  ) {
    m.state_col("state", states=["open", "paid"], initial_states=["open"])
  })
  let (acc_auth, _, (_aid, acc_bal)) = @ontology.define_entity(W2, "Account", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.registered_int("bal"))
  })
  let tr_acc = acc_auth.export_transition(
    "credit",
    body=@ontology.patch_stmt([
      @ontology.patch_add(acc_auth, acc_bal, @ontology.Expr::LitInt(100L)),
    ]),
  )
  let r_po_acc = @ontology.bind_transition_on_enter(
    "on_paid_credit",
    po_ent,
    cause_state="paid",
    tr_acc,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
  )
  let _ = po_st
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "def_c17_03",
      entities=[po_auth.build_spec(), acc_auth.build_spec()],
      cascade_rules=[r_po_acc],
    ),
  ])
  let mut ord_po = -1
  let mut ord_acc = -1
  for pair in plan.table_write_graph().entity_lock_order {
    if pair.0 == "PaymentOrder" {
      ord_po = pair.1
    } else if pair.0 == "Account" {
      ord_acc = pair.1
    }
  }
  assert_true(ord_po >= 0 && ord_acc >= 0)
  assert_true(ord_po < ord_acc)

  // Also verify Booking -> Slot via GroupAggregate IVM (`Booking` len 7 > `Slot` len 4)
  let (slot_auth, slot_ent, (_sid, taken_col)) = @ontology.define_entity(
    W3,
    "Slot",
    fn(m) { (m.fact_string("ext_id"), m.derived_int("taken")) },
  )
  let (bk_auth, _, (_bid, _sfk)) = @ontology.define_entity(W4, "Booking", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.fact_ref(slot_ent, "slot_id"))
  })
  let d_taken = slot_auth.define_derived(
    taken_col,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="Booking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot_id")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let plan_bs = @plan.compile_modules([
    @ontology.SchemaModule::new("def_c17_03_bs", entities=[
      slot_auth.build_spec(derived=[d_taken]),
      bk_auth.build_spec(),
    ]),
  ])
  let mut ord_bk = -1
  let mut ord_slot = -1
  for pair in plan_bs.table_write_graph().entity_lock_order {
    if pair.0 == "Booking" {
      ord_bk = pair.1
    } else if pair.0 == "Slot" {
      ord_slot = pair.1
    }
  }
  assert_true(ord_bk >= 0 && ord_slot >= 0)
  assert_true(ord_bk < ord_slot)
}

///|
test "plan: DEF-C17-04 duplicate derived/col, DerivedRole FK in SCC, custom StateRole name, & NamedTransition MatchBorn" {
  // DEF-C17-04a1: duplicate DerivedColumnDecl on same column -> rejected
  let (i_auth, _, (_iid, v_col, d_col)) = @ontology.define_entity(
    W1,
    "AdvItem",
    fn(m) {
      (m.fact_string("ext_id"), m.registered_int("v"), m.derived_int("d"))
    },
  )
  let d1 = i_auth.define_derived(
    d_col,
    @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(v_col)),
  )
  let d2 = i_auth.define_derived(
    d_col,
    @ontology.DerivedDef::SameRowScalar(expr=@ontology.Expr::LitInt(1L)),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("def_04a1", entities=[
        i_auth.build_spec(derived=[d1, d2]),
      ]),
    ]) {
    Some(
      @plan.PlanError::DuplicateDerivedColumnDeclaration(
        entity="AdvItem",
        col="d",
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C17-04a1: duplicate DerivedColumnDecl must raise DuplicateDerivedColumnDeclaration",
      )
  }

  // DEF-C17-04a2: duplicate column name on same entity -> rejected
  let (dup_auth, _, _) = @ontology.define_entity(W2, "DupCol", fn(m) {
    let _ = m.fact_string("x")
    m.registered_int("x")
  })
  match
    compile_err([
      @ontology.SchemaModule::new("def_04a2", entities=[dup_auth.build_spec()]),
    ]) {
    Some(@plan.PlanError::DuplicateColumnDeclaration(entity="DupCol", col="x")) =>
      ()
    _ =>
      fail(
        "DEF-C17-04a2: duplicate column name must raise DuplicateColumnDeclaration",
      )
  }

  // DEF-C17-04a3: CheckConstraint::NeqCols referencing unknown column -> rejected
  let (chk_auth, _, _) = @ontology.define_entity(W3, "BadChk", fn(m) {
    m.fact_string("a")
  })
  match
    compile_err([
      @ontology.SchemaModule::new("def_04a3", entities=[
        chk_auth.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="bad_neq",
            col_a="a",
            col_b="missing_b",
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::UnknownColumn(entity="BadChk", col="missing_b", ..)) =>
      ()
    _ =>
      fail(
        "DEF-C17-04a3: unknown column in CheckConstraint::NeqCols must be rejected",
      )
  }

  // DEF-C17-04b: DerivedRole column used as FK hop in Graph 2 SCC -> MutableOrNullableFkInScc
  let (p_auth, p_ent, p_st) = @ontology.define_entity(W1, "AdvParent", fn(m) {
    m.state_col("state", states=["s0", "s1"], initial_states=["s0"])
  })
  let (c_auth, c_ent, (raw_fk, drv_fk, c_st)) = @ontology.define_entity(
    W2,
    "AdvChild",
    fn(m) {
      (
        m.registered_string("raw_fk"),
        m.derived_string("derived_fk", nullable=false),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    },
  )
  let d_fk = c_auth.define_derived(
    drv_fk,
    @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(raw_fk)),
  )
  let tr_p = p_auth.export_transition(
    "p_go",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "s1")]),
  )
  let tr_c = c_auth.export_transition(
    "c_go",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_st, "s1")]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new(
        "def_04b",
        entities=[p_auth.build_spec(), c_auth.build_spec(derived=[d_fk])],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "p_to_c",
            p_ent,
            cause_state="s1",
            tr_c,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="derived_fk",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "c_to_p",
            c_ent,
            cause_state="s1",
            tr_p,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="derived_fk",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ]) {
    Some(
      @plan.PlanError::MutableOrNullableFkInScc(
        entity="AdvChild",
        col="derived_fk",
      ),
    ) => ()
    _ => fail("DEF-C17-04b: DerivedRole FK in SCC must be rejected")
  }

  // DEF-C17-04c1 & c2: custom StateRole column name "status"
  let (st_auth, _, status_col) = @ontology.define_entity(
    W3,
    "CustomStatusEnt",
    fn(m) {
      m.state_col("status", states=["open", "closed"], initial_states=["open"])
    },
  )
  let tr_ok_status = st_auth.export_transition(
    "close_status",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(st_auth, status_col, "closed"),
    ]),
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("def_04c1", entities=[st_auth.build_spec()], interactions=[
      @ontology.InteractionDecl::new("do_close_status", actions=[
        @ontology.bind_action(
          "a_ok",
          tr_ok_status,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
        ),
      ]),
    ]),
  ])

  let tr_dyn_status = st_auth.export_param_transition(
    "",
    "dyn_status",
    body=@ontology.patch_stmt([
      @ontology.patch_set(st_auth, status_col, @ontology.Expr::Param("dyn")),
    ]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("def_04c2", entities=[st_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("do_dyn_status", actions=[
          @ontology.bind_action(
            "a_dyn",
            tr_dyn_status,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::InvalidDynamicStateWrite(
        entity="CustomStatusEnt",
        decl="a_dyn",
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C17-04c2: dynamic patch_set on custom StateRole col must fail with InvalidDynamicStateWrite",
      )
  }

  // DEF-C17-04d: non-birth NamedTransition bound with MatchBorn -> rejected
  let (nb_auth, _, (_nbid, nb_v)) = @ontology.define_entity(W4, "NonBirthEnt", fn(
    m,
  ) {
    (m.fact_string("ext_id"), m.registered_int("v"))
  })
  let tr_nb = nb_auth.export_transition(
    "upd_only",
    body=@ontology.patch_stmt([
      @ontology.patch_set(nb_auth, nb_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  match
    compile_err([
      @ontology.SchemaModule::new("def_04d", entities=[nb_auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new("forged_birth", actions=[
          @ontology.bind_action(
            "forge",
            tr_nb,
            match_spec=@ontology.MatchSpec::MatchBorn(
              id_expr=@ontology.Expr::LitString("n1"),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::NonBirthTransitionCannotMatchBorn(decl="forge")) => ()
    _ =>
      fail(
        "DEF-C17-04d: NamedTransition bound with MatchBorn must raise NonBirthTransitionCannotMatchBorn",
      )
  }

  // Same-class check: NamedTransition bound with MatchKeyOrBorn must also be rejected
  match
    compile_err([
      @ontology.SchemaModule::new(
        "def_04d_kob",
        entities=[nb_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("forged_kob", actions=[
            @ontology.bind_action(
              "forge_kob",
              tr_nb,
              match_spec=@ontology.MatchSpec::MatchKeyOrBorn(
                id_expr=@ontology.Expr::LitString("n1"),
              ),
            ),
          ]),
        ],
      ),
    ]) {
    Some(@plan.PlanError::NonBirthTransitionCannotMatchBorn(decl="forge_kob")) =>
      ()
    _ =>
      fail(
        "DEF-C17-04d: NamedTransition bound with MatchKeyOrBorn must raise NonBirthTransitionCannotMatchBorn",
      )
  }
}

///|
test "s21: multi-column natural key GroupAggregate & Extremum synthesize host composite indexes and reject mutable parent cols" {
  let (h_auth, _h_ent, (_ht, _hy, h_cnt, h_lat)) = @ontology.define_entity(
    W1,
    "NatHost",
    fn(m) {
      (
        m.fact_string("tenant_id"),
        m.fact_int("year"),
        m.derived_int("cnt"),
        m.derived_int("latest_val", nullable=true),
      )
    },
  )
  let (i_auth, _i_ent, (_it, _iy, _its, _iv)) = @ontology.define_entity(
    W2,
    "NatItem",
    fn(m) {
      (
        m.registered_string("tenant_id"),
        m.registered_int("year"),
        m.registered_int("ts"),
        m.registered_int("val"),
      )
    },
  )
  let fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
    @ontology.FkPair::new("year", parent_ref_col="year"),
  ])
  let ok_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("s21_nat_ok", entities=[
      h_auth.build_spec(
        uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_nh_ty",
            cols=ReadOnlyArray::from_array(["tenant_id", "year"]),
          ),
        ],
        derived=[
          h_auth.define_derived(
            h_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="NatItem",
              group_by_fks=fks,
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
          h_auth.define_derived(
            h_lat,
            @ontology.DerivedDef::Extremum(
              source_entity="NatItem",
              group_by_fks=fks,
              kind=@ontology.ExtremumKind::Latest,
              order_col="ts",
              value_col="val",
              filter=None,
            ),
          ),
        ],
      ),
      i_auth.build_spec(),
    ]),
  ])
  let mut has_host_grp_idx = false
  let mut has_src_ext_idx = false
  for idx in ok_plan.indexes() {
    if idx.entity == "NatHost" && idx.name.has_prefix("idx_NatHost_hgrp_") {
      has_host_grp_idx = true
    }
    if idx.entity == "NatItem" && idx.name.has_prefix("idx_NatItem_ext_") {
      has_src_ext_idx = true
    }
  }
  assert_true(has_host_grp_idx)
  assert_true(has_src_ext_idx)

  // Negative case: mutable (Registered) parent column in multi-column natural key must be rejected!
  let (bh_auth, _bh_ent, (_bht, _bhy, bh_cnt)) = @ontology.define_entity(
    W3,
    "BadNatHost",
    fn(m) {
      (
        m.registered_string("tenant_id"),
        m.fact_int("year"),
        m.derived_int("cnt"),
      )
    },
  )
  let (bi_auth, _bi_ent, (_bit, _biy)) = @ontology.define_entity(
    W4,
    "BadNatItem",
    fn(m) { (m.registered_string("tenant_id"), m.registered_int("year")) },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s21_nat_bad", entities=[
        bh_auth.build_spec(derived=[
          bh_auth.define_derived(
            bh_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="BadNatItem",
              group_by_fks=fks,
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
        ]),
        bi_auth.build_spec(),
      ]),
    ]) {
    Some(@plan.PlanError::MutableUniqueCannotBeFkTarget(..)) => ()
    _ =>
      fail(
        "s21: mutable parent column in multi-col group_by_fks must fail with MutableUniqueCannotBeFkTarget",
      )
  }
}

///|
test "plan s22: KeyedProjection compile-time validation (non-empty keys, immutable non-deferred FD, host alignment, multi-source)" {
  // 1. Negative: empty key_cols -> EmptyKeyInKeyedProjection
  let (s1_auth, _, (_s1_sku, _s1_qty)) = @ontology.define_entity(
    W1,
    "KpSrcEmpty",
    fn(m) { (m.fact_string("sku"), m.registered_int("qty")) },
  )
  let (p1_auth, _, p1_cnt) = @ontology.define_entity(W2, "KpProjEmpty", fn(m) {
    m.derived_int("cnt")
  })
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_empty", entities=[
        s1_auth.build_spec(),
        p1_auth.build_spec(derived=[
          p1_auth.define_derived(
            p1_cnt,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcEmpty",
              key_cols=ReadOnlyArray::from_array([]),
              value_expr=@ontology.Expr::LitInt(0L),
              reducer=Some(@ontology.ProjectionReducer::Count),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::EmptyKeyInKeyedProjection(entity="KpProjEmpty", ..)) =>
      ()
    _ => fail("expected EmptyKeyInKeyedProjection")
  }

  // 2. Negative: nullable Fact key_col (DeferredMutable unique) -> rejected as key & FD basis
  let (s2_auth, _, (_s2_code, s2_val)) = @ontology.define_entity(
    W1,
    "KpSrcNullKey",
    fn(m) { (m.fact_string("code", nullable=true), m.registered_int("val")) },
  )
  let s2_spec = s2_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_null_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let (p2_auth, _, (_p2_code, p2_val)) = @ontology.define_entity(
    W2,
    "KpProjNullKey",
    fn(m) { (m.fact_string("code"), m.derived_int("val")) },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_null", entities=[
        s2_spec,
        p2_auth.build_spec(derived=[
          p2_auth.define_derived(
            p2_val,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcNullKey",
              key_cols=ReadOnlyArray::from_array(["code"]),
              value_expr=@ontology.field_expr(s2_val),
              reducer=None,
            ),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::MutableKeyInKeyedProjection(
        entity="KpProjNullKey",
        key_col="code",
        ..
      ),
    ) => ()
    _ => fail("expected MutableKeyInKeyedProjection")
  }

  // 3. Negative: reducer=None with non-key value_expr on non-unique immutable key_cols (AND DeferredMutable composite unique cannot grant FD!)
  let (s3_auth, _, (_s3_sku, _s3_mut, s3_price)) = @ontology.define_entity(
    W1,
    "KpSrcNoFd",
    fn(m) {
      (
        m.fact_string("sku"),
        m.registered_string("mut_tag"),
        m.registered_int("price"),
      )
    },
  )
  let s3_spec = s3_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_deferred_mix",
      cols=ReadOnlyArray::from_array(["sku", "mut_tag"]),
    ),
  ])
  let (p3_auth, _, (_p3_sku, p3_price)) = @ontology.define_entity(
    W2,
    "KpProjNoFd",
    fn(m) { (m.fact_string("sku"), m.derived_int("price", nullable=true)) },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_nofd", entities=[
        s3_spec,
        p3_auth.build_spec(derived=[
          p3_auth.define_derived(
            p3_price,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcNoFd",
              key_cols=ReadOnlyArray::from_array(["sku"]),
              value_expr=@ontology.field_expr(s3_price),
              reducer=None,
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::KeyedProjectionFdViolation(entity="KpProjNoFd", ..)) =>
      ()
    _ => fail("expected KeyedProjectionFdViolation")
  }

  // 4. Negative: host key column alignment errors (missing key col, mutable host key col, type mismatch)
  let (s4_auth, _, (_s4_sku, _s4_bkt, s4_qty)) = @ontology.define_entity(
    W1,
    "KpSrcAlign",
    fn(m) {
      (m.fact_string("sku"), m.fact_int("bucket"), m.registered_int("qty"))
    },
  )
  let (p4_miss_auth, _, p4_miss_cnt) = @ontology.define_entity(
    W2,
    "KpProjMiss",
    fn(m) { m.derived_int("cnt") },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_miss", entities=[
        s4_auth.build_spec(),
        p4_miss_auth.build_spec(derived=[
          p4_miss_auth.define_derived(
            p4_miss_cnt,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcAlign",
              key_cols=ReadOnlyArray::from_array(["sku"]),
              value_expr=@ontology.Expr::LitInt(0L),
              reducer=Some(@ontology.ProjectionReducer::Count),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::KeyedProjectionKeyAlignmentError(
        entity="KpProjMiss",
        key_col="sku",
        ..
      ),
    ) => ()
    _ => fail("expected KeyedProjectionKeyAlignmentError (missing)")
  }

  let (p4_ty_auth, _, (_p4_sku, _p4_bkt_str, p4_ty_cnt)) = @ontology.define_entity(
    W3,
    "KpProjTyMis",
    fn(m) {
      (m.fact_string("sku"), m.fact_string("bucket"), m.derived_int("cnt"))
    },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_tymis", entities=[
        s4_auth.build_spec(),
        p4_ty_auth.build_spec(derived=[
          p4_ty_auth.define_derived(
            p4_ty_cnt,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcAlign",
              key_cols=ReadOnlyArray::from_array(["sku", "bucket"]),
              value_expr=@ontology.Expr::LitInt(0L),
              reducer=Some(@ontology.ProjectionReducer::Count),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::KeyedProjectionKeyAlignmentError(
        entity="KpProjTyMis",
        key_col="bucket",
        ..
      ),
    ) => ()
    _ => fail("expected KeyedProjectionKeyAlignmentError (type)")
  }

  let (p4_mut_auth, _, (_p4_mut_sku, p4_mut_cnt)) = @ontology.define_entity(
    W4,
    "KpProjMutHost",
    fn(m) { (m.registered_string("sku"), m.derived_int("cnt")) },
  )
  match
    compile_err([
      @ontology.SchemaModule::new("s22_kp_muth", entities=[
        s4_auth.build_spec(),
        p4_mut_auth.build_spec(derived=[
          p4_mut_auth.define_derived(
            p4_mut_cnt,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpSrcAlign",
              key_cols=ReadOnlyArray::from_array(["sku"]),
              value_expr=@ontology.Expr::LitInt(0L),
              reducer=Some(@ontology.ProjectionReducer::Count),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(
      @plan.PlanError::KeyedProjectionKeyAlignmentError(
        entity="KpProjMutHost",
        key_col="sku",
        ..
      ),
    ) => ()
    _ => fail("expected KeyedProjectionKeyAlignmentError (mutable host)")
  }

  // 5. Positive cases:
  // (a) ImmediateImmutable unique superkey FD (`reducer=None` reading non-key registered column)
  // (b) Trivial key-only FD (`reducer=None` reading `Substring(sku)` on non-unique source)
  // (c) Multi-source confluence with `Count` and `Sum` + PK `"id"` projection
  let (su_auth, _, (su_sku, su_label)) = @ontology.define_entity(
    W1,
    "KpProdUniq",
    fn(m) { (m.fact_string("sku"), m.registered_string("label")) },
  )
  let su_spec = su_auth.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_prod_sku",
      cols=ReadOnlyArray::from_array(["sku"]),
    ),
  ])
  let (pu_auth, _, (_pu_sku, pu_lbl, pu_pfx)) = @ontology.define_entity(
    W2,
    "KpProdView",
    fn(m) {
      (
        m.fact_string("sku"),
        m.derived_string("lbl", nullable=true),
        m.derived_string("pfx", nullable=true),
      )
    },
  )
  let (sb_auth, _, (_sb_sku, _sb_bkt, sb_qty)) = @ontology.define_entity(
    W3,
    "KpSrcB",
    fn(m) {
      (m.fact_string("sku"), m.fact_int("bucket"), m.registered_int("qty"))
    },
  )
  let (pm_auth, _, (_pm_sku, _pm_bkt, pm_cnt, pm_sum)) = @ontology.define_entity(
    W4,
    "KpMerged",
    fn(m) {
      (
        m.fact_string("sku"),
        m.fact_int("bucket"),
        m.derived_int("cnt"),
        m.derived_int("total_qty"),
      )
    },
  )
  let ok_plan = @plan.compile_modules([
    @ontology.SchemaModule::new("s22_kp_ok", entities=[
      su_spec,
      pu_auth.build_spec(derived=[
        pu_auth.define_derived(
          pu_lbl,
          @ontology.DerivedDef::keyed_projection(
            source_entity="KpProdUniq",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.field_expr(su_label),
            reducer=None,
          ),
        ),
        pu_auth.define_derived(
          pu_pfx,
          @ontology.DerivedDef::keyed_projection(
            source_entity="KpProdUniq",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.Expr::Unary(
              @ontology.UnaryOp::Substring(start=0, length=3),
              @ontology.field_expr(su_sku),
            ),
            reducer=None,
          ),
        ),
      ]),
      s4_auth.build_spec(),
      sb_auth.build_spec(),
      pm_auth.build_spec(derived=[
        pm_auth.define_derived(
          pm_cnt,
          @ontology.DerivedDef::keyed_projection(
            source_entity="KpSrcAlign",
            key_cols=ReadOnlyArray::from_array(["sku", "bucket"]),
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(@ontology.ProjectionReducer::Count),
            extra_sources=ReadOnlyArray::from_array([
              @ontology.KeyedProjectionSource::new(
                source_entity="KpSrcB",
                key_cols=ReadOnlyArray::from_array(["sku", "bucket"]),
                value_expr=@ontology.Expr::LitInt(0L),
                reducer=Some(@ontology.ProjectionReducer::Count),
              ),
            ]),
          ),
        ),
        pm_auth.define_derived(
          pm_sum,
          @ontology.DerivedDef::keyed_projection(
            source_entity="KpSrcAlign",
            key_cols=ReadOnlyArray::from_array(["sku", "bucket"]),
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(s4_qty)),
            ),
            extra_sources=ReadOnlyArray::from_array([
              @ontology.KeyedProjectionSource::new(
                source_entity="KpSrcB",
                key_cols=ReadOnlyArray::from_array(["sku", "bucket"]),
                value_expr=@ontology.Expr::LitInt(0L),
                reducer=Some(
                  @ontology.ProjectionReducer::Sum(@ontology.field_expr(sb_qty)),
                ),
              ),
            ]),
          ),
        ),
      ]),
    ]),
  ])
  // Verify synthesized indexes cover BOTH KpSrcAlign and extra_source KpSrcB!
  let mut has_idx_a = false
  let mut has_idx_b = false
  for idx in ok_plan.indexes() {
    if idx.entity == "KpSrcAlign" && idx.name.contains("_kp_") {
      has_idx_a = true
    }
    if idx.entity == "KpSrcB" && idx.name.contains("_kp0_") {
      has_idx_b = true
    }
  }
  assert_true(has_idx_a)
  assert_true(has_idx_b)

  // 6. Negative: multi-source `extra_sources` mismatched key_cols, mismatched reducer kind, and conflicting reducer=None value_expr
  let (mx_a, _, (mx_a_k, mx_a_v)) = @ontology.define_entity(W1, "KpMxA", fn(m) {
    (m.fact_string("k"), m.fact_string("v"))
  })
  let (mx_b, _, (_mx_b_k, _mx_b_k2, _mx_b_v)) = @ontology.define_entity(
    W2,
    "KpMxB",
    fn(m) { (m.fact_string("k"), m.fact_string("k2"), m.fact_string("v")) },
  )
  let (mx_p, _, (_mx_p_k, mx_p_out)) = @ontology.define_entity(W3, "KpMxP", fn(
    m,
  ) {
    (m.fact_string("k"), m.derived_string("out", nullable=true))
  })
  // 6a: mismatched key_cols in extra_source
  match
    compile_err([
      @ontology.SchemaModule::new("s22_mx_k", entities=[
        mx_a.build_spec(),
        mx_b.build_spec(),
        mx_p.build_spec(derived=[
          mx_p.define_derived(
            mx_p_out,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpMxA",
              key_cols=ReadOnlyArray::from_array(["k"]),
              value_expr=@ontology.field_expr(mx_a_k),
              reducer=None,
              extra_sources=ReadOnlyArray::from_array([
                @ontology.KeyedProjectionSource::new(
                  source_entity="KpMxB",
                  key_cols=ReadOnlyArray::from_array(["k2"]),
                  value_expr=@ontology.Expr::LitString("x"),
                  reducer=None,
                ),
              ]),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::KeyedProjectionKeyAlignmentError(..)) => ()
    _ => fail("expected KeyedProjectionKeyAlignmentError for extra_source keys")
  }
  // 6b: conflicting reducer=None value_expr across sources
  match
    compile_err([
      @ontology.SchemaModule::new("s22_mx_v", entities=[
        mx_a.build_spec(),
        mx_b.build_spec(),
        mx_p.build_spec(derived=[
          mx_p.define_derived(
            mx_p_out,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpMxA",
              key_cols=ReadOnlyArray::from_array(["k"]),
              value_expr=@ontology.Expr::LitString("A"),
              reducer=None,
              extra_sources=ReadOnlyArray::from_array([
                @ontology.KeyedProjectionSource::new(
                  source_entity="KpMxB",
                  key_cols=ReadOnlyArray::from_array(["k"]),
                  value_expr=@ontology.Expr::LitString("B"),
                  reducer=None,
                ),
              ]),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::KeyedProjectionFdViolation(..)) => ()
    _ =>
      fail(
        "expected KeyedProjectionFdViolation for conflicting multi-source reducer=None",
      )
  }
  // 6c: non-key value_expr with multi-source reducer=None even when source has unique key
  match
    compile_err([
      @ontology.SchemaModule::new("s22_mx_fd", entities=[
        mx_a.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_mxa_k",
            cols=ReadOnlyArray::from_array(["k"]),
          ),
        ]),
        mx_b.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_mxb_k",
            cols=ReadOnlyArray::from_array(["k"]),
          ),
        ]),
        mx_p.build_spec(derived=[
          mx_p.define_derived(
            mx_p_out,
            @ontology.DerivedDef::keyed_projection(
              source_entity="KpMxA",
              key_cols=ReadOnlyArray::from_array(["k"]),
              value_expr=@ontology.field_expr(mx_a_v),
              reducer=None,
              extra_sources=ReadOnlyArray::from_array([
                @ontology.KeyedProjectionSource::new(
                  source_entity="KpMxB",
                  key_cols=ReadOnlyArray::from_array(["k"]),
                  value_expr=@ontology.Expr::TargetCol(entity="KpMxB", col="v"),
                  reducer=None,
                ),
              ]),
            ),
          ),
        ]),
      ]),
    ]) {
    Some(@plan.PlanError::KeyedProjectionFdViolation(..)) => ()
    _ =>
      fail(
        "expected KeyedProjectionFdViolation for multi-source non-key value_expr",
      )
  }
}

///|
enum C29PlanSccA {
  Witness
}

///|
enum C29PlanSccE {
  Witness
}

///|
enum C29PlanSccG {
  Witness
}

///|
enum C29PlanSccH {
  Witness
}

///|
test "def_c29_02: multi-table SCC containing self-ref Lookup or self-ref GroupAggregate requires gate on single-table interaction" {
  // Case 1: 2-table SCC [c29p_a, c29p_e] where `c29p_e` has self-ref Lookup (`self_reverse_loop`)
  let (auth_a, ent_a, (a_st, _a_eref)) = @ontology.define_entity(
    C29PlanSccA::Witness,
    "c29p_a",
    fn(m) {
      (
        m.state_col("state", states=["open", "flagged", "closed"], initial_states=[
          "open",
        ]),
        m.fact_string("e_ref"),
      )
    },
  )
  let (auth_e, ent_e, (e_st, e_name, _e_mgr, e_mname, _e_aref)) = @ontology.define_entity(
    C29PlanSccE::Witness,
    "c29p_e",
    fn(m) {
      (
        m.state_col("state", states=["active", "paused", "archived"], initial_states=[
          "active",
        ]),
        m.registered_string("name"),
        m.registered_self_ref("mgr_id"),
        m.derived_string("mgr_name"),
        m.fact_string("a_ref"),
      )
    },
  )
  let t_rename = auth_e.export_transition(
    "t_rename",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_name, @ontology.Expr::Param("name")),
    ]),
  )
  let t_pause = auth_e.export_transition(
    "t_pause",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, e_st, "paused")]),
  )
  let t_flag_a = auth_a.export_transition(
    "t_flag_a",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "flagged")]),
  )
  let t_close_a = auth_a.export_transition(
    "t_close_a",
    from_states=Some(["flagged"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "closed")]),
  )
  let t_arch_e = auth_e.export_transition(
    "t_arch_e",
    from_states=Some(["paused"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, e_st, "archived")]),
  )
  let p1 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c29_02_lkp",
      entities=[
        auth_a.build_spec(),
        auth_e.build_spec(derived=[
          auth_e.define_derived(
            e_mname,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("mgr_id"),
              target_entity="c29p_e",
              target_col="name",
            ),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_ea",
          ent_e,
          cause_state="paused",
          t_flag_a,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="a_ref",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_ae",
          ent_a,
          cause_state="closed",
          t_arch_e,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="e_ref",
            parent_ref_col="id",
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new("rename_only", actions=[
          @ontology.bind_action(
            "act_r",
            t_rename,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("pause_e", actions=[
          @ontology.bind_action(
            "act_p",
            t_pause,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("close_a", actions=[
          @ontology.bind_action(
            "act_c",
            t_close_a,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(
    p1.interaction("rename_only").unwrap().required_scc_gates.length(),
    1,
  )

  // Case 2: 2-table SCC [c29p_g, c29p_h] where `c29p_g` has self-ref GroupAggregate (`self_reverse_loop`)
  let (auth_g, ent_g, (g_st, _g_parent, g_cnt, _g_href)) = @ontology.define_entity(
    C29PlanSccG::Witness,
    "c29p_g",
    fn(m) {
      (
        m.state_col("state", states=["active", "paused", "archived"], initial_states=[
          "active",
        ]),
        m.registered_self_ref("parent_id"),
        m.derived_int("child_cnt"),
        m.fact_string("h_ref"),
      )
    },
  )
  let (auth_h, ent_h, (h_st, _h_gref)) = @ontology.define_entity(
    C29PlanSccH::Witness,
    "c29p_h",
    fn(m) {
      (
        m.state_col("state", states=["open", "flagged", "closed"], initial_states=[
          "open",
        ]),
        m.fact_string("g_ref"),
      )
    },
  )
  let b_g = auth_g.export_birth(
    "b_g",
    body=@ontology.patch_stmt([@ontology.birth_state(auth_g, g_st, "active")]),
  )
  let t_h_flag = auth_h.export_transition(
    "t_h_flag",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "flagged")]),
  )
  let t_g_arch = auth_g.export_transition(
    "t_g_arch",
    from_states=Some(["paused"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_g, g_st, "archived")]),
  )
  let p2 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c29_02_agg",
      entities=[
        auth_g.build_spec(derived=[
          auth_g.define_derived(
            g_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="c29p_g",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
        ]),
        auth_h.build_spec(),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_gh",
          ent_g,
          cause_state="paused",
          t_h_flag,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="h_ref",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_hg",
          ent_h,
          cause_state="closed",
          t_g_arch,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="g_ref",
            parent_ref_col="id",
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new("add_g_only", actions=[
          @ontology.bind_birth_action(
            "act_bg",
            b_g,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(
    p2.interaction("add_g_only").unwrap().required_scc_gates.length(),
    1,
  )
}

///|
enum PlanS23Doc {
  Witness
}

///|
enum PlanS23Tenant {
  Witness
}

///|
test "m02_s23 plan: dual-mode Nearest Mode B (public & exclusive partial HNSW) vs Mode A fallbacks (policy, coexisting global+partial, parameterized, force_exact)" {
  // 1. Public table -> Mode B HnswApprox + global HNSW synthesized
  let (auth_pub, _, (f_title, _f_emb_pub)) = @ontology.define_entity(
    PlanS23Doc::Witness,
    "pub_doc",
    fn(m) {
      let title = m.registered_string("title")
      let emb = m.registered_vector("emb", dims=8)
      (title, emb)
    },
  )
  let plan_pub = @plan.compile_modules([
    @ontology.SchemaModule::new("pub_vec", entities=[auth_pub.build_spec()], queries=[
      @ontology.QuerySpec::new(
        name="q_pub_cos",
        entity="pub_doc",
        projections=[@ontology.project_field(f_title)],
        nearest=Some(
          @ontology.NearestSpec::new(
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            limit=10,
            ann_k=20,
          ),
        ),
      ),
    ]),
  ])
  match plan_pub.compiled_query("q_pub_cos").unwrap().nearest_mode {
    Some(@plan.NearestExecutionMode::HnswApprox(partition_where=None, ..)) => ()
    _ => fail("expected public Mode B HnswApprox")
  }
  let mut pub_hnsw_count = 0
  for idx in plan_pub.indexes() {
    if idx.entity == "pub_doc" && idx.vector_metric is Some(_) {
      pub_hnsw_count = pub_hnsw_count + 1
      assert_true(idx.partial_where is None)
    }
  }
  assert_eq(pub_hnsw_count, 1)

  // 2. Row-excluding policy without exclusive partial HNSW -> Mode A AuthorizedExact, ZERO HNSW, policy B-Tree synthesized
  let (auth_pol, _, (p_tenant, p_vis, _p_emb)) = @ontology.define_entity(
    PlanS23Doc::Witness,
    "pol_doc",
    fn(m) {
      let tenant = m.fact_string("tenant_id")
      let vis = m.registered_bool("visible")
      let emb = m.registered_vector("emb", dims=8)
      (tenant, vis, emb)
    },
  )
  let plan_pol = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "pol_vec",
      entities=[auth_pol.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="tenant_vis",
          entity="pol_doc",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="pol_doc", col="tenant_id"),
                @ontology.Expr::Param("tenant_id"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="pol_doc", col="visible"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_pol_near",
          entity="pol_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[
            @ontology.project_field(p_tenant),
            @ontology.project_field(p_vis),
          ],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=10,
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_pol.compiled_query("q_pol_near").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  let mut pol_hnsw = 0
  let mut pol_btree = 0
  for idx in plan_pol.indexes() {
    if idx.entity == "pol_doc" {
      if idx.vector_metric is Some(_) {
        pol_hnsw = pol_hnsw + 1
      } else {
        pol_btree = pol_btree + 1
      }
    }
  }
  assert_eq(pol_hnsw, 0)
  assert_true(pol_btree >= 1)

  // 3. Exclusive per-partition partial HNSW + static literal -> Mode B; parameterized $tenant_id -> Mode A; force_exact -> Mode A
  let (auth_part, _, (pt_tenant, _pt_emb)) = @ontology.define_entity(
    PlanS23Tenant::Witness,
    "part_doc",
    fn(m) {
      let tenant = m.fact_string("tenant_id")
      let emb = m.registered_vector("emb", dims=8)
      (tenant, emb)
    },
  )
  let plan_part = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "part_vec",
      entities=[
        auth_part.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_part_hnsw_t1",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("tenant_id", "t1")),
          ),
          @ontology.VectorIndexDecl::new(
            name="idx_part_hnsw_t2",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("tenant_id", "t2")),
          ),
        ]),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="part_tenant_pol",
          entity="part_doc",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="part_doc", col="tenant_id"),
              @ontology.Expr::Param("tenant_id"),
            ),
          ),
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_part_lit_t1",
          entity="part_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[@ontology.project_field(pt_tenant)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=10,
              ann_k=20,
              partition_literal=Some(("tenant_id", "t1")),
            ),
          ),
        ),
        @ontology.QuerySpec::new(
          name="q_part_param_only",
          entity="part_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[@ontology.project_field(pt_tenant)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=10,
              ann_k=20,
            ),
          ),
        ),
        @ontology.QuerySpec::new(
          name="q_part_force_exact",
          entity="part_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[@ontology.project_field(pt_tenant)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=10,
              ann_k=20,
              partition_literal=Some(("tenant_id", "t1")),
              force_exact=true,
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_part.compiled_query("q_part_lit_t1").unwrap().nearest_mode,
    Some(
      @plan.NearestExecutionMode::HnswApprox(
        index_name="idx_part_hnsw_t1",
        partition_where=Some("(\"tenant_id\" = 't1')"),
      ),
    ),
  )
  assert_eq(
    plan_part.compiled_query("q_part_param_only").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  assert_eq(
    plan_part.compiled_query("q_part_force_exact").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  // Verify NO global HNSW was synthesized on part_doc (only the 2 partial HNSW indexes)
  let mut part_global_hnsw = 0
  let mut part_partial_hnsw = 0
  for idx in plan_part.indexes() {
    if idx.entity == "part_doc" && idx.vector_metric is Some(_) {
      match idx.partial_where {
        None => part_global_hnsw = part_global_hnsw + 1
        Some(_) => part_partial_hnsw = part_partial_hnsw + 1
      }
    }
  }
  assert_eq(part_global_hnsw, 0)
  assert_eq(part_partial_hnsw, 2)

  // 4. Coexisting global + partial HNSW MUST force Mode A even when static partition_literal matches
  let (auth_coex, _, (cx_tenant, _cx_emb)) = @ontology.define_entity(
    PlanS23Tenant::Witness,
    "coex_doc",
    fn(m) {
      let tenant = m.fact_string("tenant_id")
      let emb = m.registered_vector("emb", dims=8)
      (tenant, emb)
    },
  )
  let plan_coex = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "coex_vec",
      entities=[
        auth_coex.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_coex_global",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=None,
          ),
          @ontology.VectorIndexDecl::new(
            name="idx_coex_t1",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("tenant_id", "t1")),
          ),
        ]),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_coex_t1",
          entity="coex_doc",
          projections=[@ontology.project_field(cx_tenant)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=10,
              ann_k=20,
              partition_literal=Some(("tenant_id", "t1")),
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_coex.compiled_query("q_coex_t1").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  assert_true(plan_coex.listing().contains("coexisting global + partial HNSW"))
}

///|
test "m02_s23 plan: query/outcome visibility, Secret filter rejection, CountOnly guard, and Personal sort cursor fallback" {
  let (auth_u, _, (u_pub, u_pii, _u_sec, u_priv)) = @ontology.define_entity(
    PlanS23Doc::Witness,
    "user_acct",
    fn(m) {
      let pub_name = m.registered_string("pub_name")
      let pii_email = m.registered_personal_string(
        "email",
        subject_entity="user_acct",
        subject_path=["id"],
      )
      let sec = m.registered_secret_string("api_secret")
      let priv_note = m.registered_string("priv_note")
      (pub_name, pii_email, sec, priv_note)
    },
  )
  let b_u = auth_u.export_birth(
    "create_u",
    body=@ontology.TransitionStmt::Patch(
      ReadOnlyArray::from_array([
        @ontology.patch_set(auth_u, u_pub, @ontology.Expr::LitString("a")),
        @ontology.patch_set(auth_u, u_priv, @ontology.Expr::LitString("p")),
      ]),
    ),
  )

  // 1. Personal sort column triggers cursor_fallback_to_immutable_anchor
  let p_ok = @plan.compile_modules([
    @ontology.SchemaModule::new("m_pii_sort", entities=[auth_u.build_spec()], queries=[
      @ontology.QuerySpec::new(
        name="q_pii_sort",
        entity="user_acct",
        projections=[
          @ontology.project_field(u_pub),
          @ontology.project_field(u_pii),
        ],
        order_by=[("email", @ontology.SortDir::AscNullsFirst)],
        limit=Some(10),
      ),
    ]),
  ])
  let cq = p_ok.compiled_query("q_pii_sort").unwrap()
  assert_true(cq.has_erasable_sort_col)
  assert_true(cq.cursor_fallback_to_immutable_anchor)
  assert_true(p_ok.listing().contains("cursor_immutable_anchor_fallback"))

  // 2. Secret column in query filter is statically rejected
  let secret_flt_res : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_sec_flt", entities=[auth_u.build_spec()], queries=[
        @ontology.QuerySpec::new(
          name="q_sec_flt",
          entity="user_acct",
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="user_acct", col="api_secret"),
                @ontology.Expr::LitString("x"),
              ),
            ),
          ),
          projections=[@ontology.project_field(u_pub)],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match secret_flt_res {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="api_secret", ..)) =>
      ()
    _ => fail("expected SecretColumnProjectionForbidden on filter")
  }

  // 3. OutcomeSpec::Projected referencing column outside policy shows_cols intersection is rejected
  let out_vis_res : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_out_vis",
        entities=[auth_u.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_a",
            entity="user_acct",
            shows_cols=["pub_name"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "make_u",
            actions=[
              @ontology.bind_birth_action(
                "act_b",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="user_acct",
              cols=ReadOnlyArray::from_array([@ontology.project_field(u_priv)]),
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match out_vis_res {
    Err(@plan.PlanError::OutcomeColumnNotVisible(col="priv_note", ..)) => ()
    _ => fail("expected OutcomeColumnNotVisible")
  }
}

///|
enum PlanC31Doc {
  Witness
}

///|
test "def_c31_01: NearestSpec hidden vector_col, secret/hidden partition_literal, and EntitySpec secret vector_index partition_pred rejected" {
  let (auth_d, _, (d_title, d_tenant, _d_sec, _d_emb)) = @ontology.define_entity(
    PlanC31Doc::Witness,
    "c31_doc",
    fn(m) {
      let title = m.registered_string("title")
      let tenant = m.fact_string("tenant_id")
      let sec = m.registered_secret_string("secret_tag")
      let emb = m.registered_vector("emb", dims=8)
      (title, tenant, sec, emb)
    },
  )
  let _ = d_tenant

  // 1a. Hidden vector_col ("emb" not in shows_cols=["title"]) -> QueryColumnNotVisible
  let r1a : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c31_1a",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="p_title_only",
            entity="c31_doc",
            shows_cols=["title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_hidden_emb",
            entity="c31_doc",
            projections=[@ontology.project_field(d_title)],
            nearest=Some(
              @ontology.NearestSpec::new(
                vector_col="emb",
                metric=@ontology.VectorMetric::Cosine,
                limit=5,
              ),
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r1a {
    Err(@plan.PlanError::QueryColumnNotVisible(col="emb", ..)) => ()
    _ => fail("DEF-C31-01(1a): expected QueryColumnNotVisible(col=emb)")
  }

  // 1b. Secret partition_literal ("secret_tag") -> SecretColumnProjectionForbidden
  let r1b : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c31_1b", entities=[auth_d.build_spec()], queries=[
        @ontology.QuerySpec::new(
          name="q_sec_part",
          entity="c31_doc",
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              partition_literal=Some(("secret_tag", "top")),
            ),
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r1b {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="secret_tag", ..)) =>
      ()
    _ =>
      fail(
        "DEF-C31-01(1b): expected SecretColumnProjectionForbidden(col=secret_tag)",
      )
  }

  // 1c. Hidden non-secret partition_literal ("tenant_id" not in shows_cols=["title","emb"]) -> QueryColumnNotVisible
  let r1c : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c31_1c",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="p_title_emb",
            entity="c31_doc",
            shows_cols=["title", "emb"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_hidden_part",
            entity="c31_doc",
            projections=[@ontology.project_field(d_title)],
            nearest=Some(
              @ontology.NearestSpec::new(
                vector_col="emb",
                metric=@ontology.VectorMetric::Cosine,
                limit=5,
                partition_literal=Some(("tenant_id", "t1")),
              ),
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r1c {
    Err(@plan.PlanError::QueryColumnNotVisible(col="tenant_id", ..)) => ()
    _ => fail("DEF-C31-01(1c): expected QueryColumnNotVisible(col=tenant_id)")
  }

  // 1d. Homologous check: EntitySpec.vector_indexes partition_pred referencing Secret column -> SecretColumnProjectionForbidden
  let r1d : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c31_1d", entities=[
        auth_d.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_bad_sec_part",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("secret_tag", "top")),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r1d {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="secret_tag", ..)) =>
      ()
    _ =>
      fail(
        "DEF-C31-01(1d): expected SecretColumnProjectionForbidden on vector_index partition_pred",
      )
  }
}

///|
test "def_c31_02_plan: PolicyMode::OnlyBy and disjunctive OR policies synthesize per-branch leading-column B-Tree indexes" {
  let (auth_d, _, (d_ten, d_tag, _d_emb)) = @ontology.define_entity(
    PlanC31Doc::Witness,
    "c31_idx_doc",
    fn(m) {
      let ten = m.fact_string("tenant_id")
      let tag = m.registered_string("tag")
      let emb = m.registered_vector("emb", dims=8)
      (ten, tag, emb)
    },
  )

  // 1. PolicyMode::OnlyBy(col="tenant_id") synthesizes B-Tree index led by "tenant_id"
  let p_onlyby = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c31_onlyby",
      entities=[auth_d.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_only_ten",
          entity="c31_idx_doc",
          mode=@ontology.PolicyMode::OnlyBy(col="tenant_id"),
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_only_sel",
          entity="c31_idx_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[@ontology.project_field(d_ten)],
        ),
      ],
    ),
  ])
  let mut has_onlyby_idx = false
  for idx in p_onlyby.indexes() {
    if idx.entity == "c31_idx_doc" &&
      idx.vector_metric is None &&
      idx.cols.length() > 0 &&
      idx.cols[0].0 == "tenant_id" {
      has_onlyby_idx = true
    }
  }
  assert_true(has_onlyby_idx)

  // 2. Disjunctive OR policies (`tenant_id = $tenant_id` OR `tag = 'public'`) synthesize separate leading indexes for BOTH "tenant_id" AND "tag"
  let p_or = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c31_or",
      entities=[auth_d.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_ten",
          entity="c31_idx_doc",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="c31_idx_doc", col="tenant_id"),
              @ontology.Expr::Param("tenant_id"),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_tag",
          entity="c31_idx_doc",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="c31_idx_doc", col="tag"),
              @ontology.Expr::LitString("public"),
            ),
          ),
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_or_near",
          entity="c31_idx_doc",
          params=[
            {
              name: "tenant_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          projections=[
            @ontology.project_field(d_ten),
            @ontology.project_field(d_tag),
          ],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
            ),
          ),
        ),
      ],
    ),
  ])
  let mut lead_ten = false
  let mut lead_tag = false
  for idx in p_or.indexes() {
    if idx.entity == "c31_idx_doc" &&
      idx.vector_metric is None &&
      idx.cols.length() > 0 {
      if idx.cols[0].0 == "tenant_id" {
        lead_ten = true
      }
      if idx.cols[0].0 == "tag" {
        lead_tag = true
      }
    }
  }
  assert_true(lead_ten)
  assert_true(lead_tag)
}

///|
enum PlanS31Order {
  Witness
}

///|
enum PlanS31ShadowOrder {
  Witness
}

///|
enum PlanS31Other {
  Witness
}

///|
test "m03_s31_plan: OutboxDecl & TimerDecl compile-time validation, Secret rejection, TZif zone check, and partial index synthesis" {
  let (
    auth_o,
    ent_o,
    (o_st, o_amt, o_cust, o_tz, o_created, o_appt, o_due1, o_due2, _o_sec),
  ) = @ontology.define_entity(PlanS31Order::Witness, "s31_order", fn(m) {
    let st = m.state_col(
      "state",
      states=["draft", "pending", "paid", "expired", "cancelled"],
      initial_states=["draft", "pending"],
    )
    let amt = m.fact_int("amount")
    let cust = m.fact_string("customer_id")
    let tz = m.registered_string("tz", nullable=true)
    let created = m.registered_timestamp("created_at_ms", nullable=true)
    let appt = m.registered_timestamp("appt_at_ms", nullable=true)
    let due1 = m.registered_timestamp("remind_due_ms", nullable=true)
    let due2 = m.registered_timestamp("expire_due_ms", nullable=true)
    let sec = m.registered_secret_string("api_secret", nullable=true)
    (st, amt, cust, tz, created, appt, due1, due2, sec)
  })
  let (auth_other, _ent_other, other_st) = @ontology.define_entity(
    PlanS31Other::Witness,
    "s31_other",
    fn(m) {
      m.state_col("state", states=["open", "closed"], initial_states=["open"])
    },
  )

  let tr_expire = auth_o.export_transition(
    "expire_order",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "expired")]),
  )
  let tr_remind = auth_o.export_transition(
    "mark_reminded",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "paid")]),
  )
  let tr_other_close = auth_other.export_transition(
    "close_other",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_other, other_st, "closed"),
    ]),
  )

  let inter_expire = @ontology.InteractionDecl::new(
    "expire_order_inter",
    params=[
      {
        name: "order_id",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "expire_order",
        tr_expire,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("order_id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_bad_param = @ontology.InteractionDecl::new(
    "expire_bad_param",
    params=[
      {
        name: "order_id",
        value_type: @ontology.ColumnValueType::Int64,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "expire_order",
        tr_expire,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("order_id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_extra_req = @ontology.InteractionDecl::new(
    "expire_extra_req",
    params=[
      {
        name: "order_id",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
      {
        name: "reason",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "expire_order",
        tr_expire,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("order_id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_other = @ontology.InteractionDecl::new(
    "other_inter",
    params=[
      {
        name: "id",
        value_type: @ontology.ColumnValueType::Text,
        required: true,
      },
    ],
    actions=[
      @ontology.bind_action(
        "close_other",
        tr_other_close,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )

  let _ = (o_tz, o_created, o_appt, o_due1, o_due2)

  // 1. Positive compilation with Outbox + 2 independent Timers on same host
  let valid_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s31_valid",
      entities=[auth_o.build_spec()],
      interactions=[inter_expire],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_order_paid",
          topic="billing.paid",
          source_entity="s31_order",
          trigger_state=Some("paid"),
          trigger_on_enter_only=true,
          payload_cols=[
            @ontology.project_field(o_amt),
            @ontology.project_field(o_cust),
          ],
          dedup_key_cols=["id"],
          subject_id_col=Some("customer_id"),
          max_attempts=4,
          base_backoff_ms=500L,
          max_backoff_ms=5000L,
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="remind_day",
          host=ent_o,
          due_at_col="remind_due_ms",
          transition=tr_remind,
          active_states=["pending"],
          schedule=@ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col="appt_at_ms",
            fixed_timezone=Some("America/New_York"),
            timezone_col=Some("tz"),
            day_offset=1L,
            cutover_minute=150L,
          ),
        ),
        @ontology.TimerDecl::new(
          name="pay_expire",
          host_entity="s31_order",
          due_at_col="expire_due_ms",
          active_states=["pending"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="created_at_ms",
            delay_ms=3600000L,
          ),
          target_transition_name="expire_order",
          target_interaction=Some("expire_order_inter"),
          host_id_param="order_id",
        ),
      ],
    ),
  ])
  assert_eq(valid_plan.outboxes().length(), 1)
  assert_eq(valid_plan.timers().length(), 2)
  assert_true(valid_plan.timer_interaction_plan("remind_day") is Some(_))
  assert_true(valid_plan.timer_interaction_plan("pay_expire") is Some(_))

  // Verify synthesized partial indexes for _Outbox_ and both host timers
  let mut has_ob_claim_idx = false
  let mut has_ob_lease_idx = false
  let mut has_ob_dedup_idx = false
  let mut has_ob_subj_idx = false
  let mut has_tm1_idx = false
  let mut has_tm2_idx = false
  for idx in valid_plan.indexes() {
    if idx.name == "idx__Outbox__pending_claim" &&
      idx.partial_where == Some("\"status\" = 'pending'") {
      has_ob_claim_idx = true
    }
    if idx.name == "idx__Outbox__processing_lease" &&
      idx.partial_where == Some("\"status\" = 'processing'") {
      has_ob_lease_idx = true
    }
    if idx.name == "idx__Outbox__topic_dedup" &&
      idx.unique &&
      idx.partial_where == Some("\"dedup_key\" IS NOT NULL") {
      has_ob_dedup_idx = true
    }
    if idx.name == "idx__Outbox__subject_id" &&
      idx.partial_where == Some("\"subject_id\" IS NOT NULL") {
      has_ob_subj_idx = true
    }
    if idx.name == "idx_s31_order_timer_remind_day_due" &&
      idx.partial_where == Some("\"remind_due_ms\" IS NOT NULL") {
      has_tm1_idx = true
    }
    if idx.name == "idx_s31_order_timer_pay_expire_due" &&
      idx.partial_where == Some("\"expire_due_ms\" IS NOT NULL") {
      has_tm2_idx = true
    }
  }
  assert_true(has_ob_claim_idx)
  assert_true(has_ob_lease_idx)
  assert_true(has_ob_dedup_idx)
  assert_true(has_ob_subj_idx)
  assert_true(has_tm1_idx)
  assert_true(has_tm2_idx)

  // 2. Negative: Outbox payload projecting a Secret column via shadow-entity ProjectedCol -> SecretColumnProjectionForbidden
  let (_auth_sh, _ent_sh, sh_sec) = @ontology.define_entity(
    PlanS31ShadowOrder::Witness,
    "s31_order",
    fn(m) { m.registered_string("api_secret", nullable=true) },
  )
  let r_ob_sec_payload : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_ob_sec", entities=[auth_o.build_spec()], outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_leak",
          topic="t",
          source_entity="s31_order",
          trigger_on_born=true,
          payload_cols=[@ontology.project_field(sh_sec)],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_ob_sec_payload {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="api_secret", ..)) =>
      ()
    _ => fail("expected SecretColumnProjectionForbidden on outbox payload_cols")
  }

  // 3. Negative: Outbox dedup_key_cols & subject_id_col referencing Secret -> SecretColumnProjectionForbidden
  let r_ob_sec_dedup : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_ob_sec_d",
        entities=[auth_o.build_spec()],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_leak_d",
            topic="t",
            source_entity="s31_order",
            trigger_on_born=true,
            dedup_key_cols=["api_secret"],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_ob_sec_dedup {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="api_secret", ..)) =>
      ()
    _ =>
      fail("expected SecretColumnProjectionForbidden on outbox dedup_key_cols")
  }

  let r_ob_sec_subj : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_ob_sec_s",
        entities=[auth_o.build_spec()],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_leak_s",
            topic="t",
            source_entity="s31_order",
            trigger_on_born=true,
            subject_id_col=Some("api_secret"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_ob_sec_subj {
    Err(@plan.PlanError::SecretColumnProjectionForbidden(col="api_secret", ..)) =>
      ()
    _ =>
      fail("expected SecretColumnProjectionForbidden on outbox subject_id_col")
  }

  // 4. Negative: Duplicate Outbox name
  let r_ob_dup : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_ob_dup", entities=[auth_o.build_spec()], outboxes=[
        @ontology.OutboxDecl::new(
          name="dup_ob",
          topic="t1",
          source_entity="s31_order",
          trigger_on_born=true,
        ),
        @ontology.OutboxDecl::new(
          name="dup_ob",
          topic="t2",
          source_entity="s31_order",
          trigger_on_born=true,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_ob_dup {
    Err(@plan.PlanError::DuplicateOutboxDeclaration(outbox="dup_ob")) => ()
    _ => fail("expected DuplicateOutboxDeclaration")
  }

  // 5. Negative: Invalid IANA timezone rejected at compile time via @calendar.is_valid_zone
  let r_tm_tz : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_tm_tz", entities=[auth_o.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="bad_tz_tm",
          host=ent_o,
          due_at_col="remind_due_ms",
          transition=tr_remind,
          schedule=@ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col="appt_at_ms",
            fixed_timezone=Some("Mars/Olympus_Mons"),
            timezone_col=None,
            day_offset=1L,
            cutover_minute=0L,
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_tz {
    Err(@plan.PlanError::InvalidTimerTimezone(timezone="Mars/Olympus_Mons", ..)) =>
      ()
    _ => fail("expected InvalidTimerTimezone")
  }

  // 6. Negative: Duplicate timer name & duplicate (host_entity, due_at_col)
  let r_tm_dup_name : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_tm_dup", entities=[auth_o.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="same_tm",
          host=ent_o,
          due_at_col="remind_due_ms",
          transition=tr_remind,
        ),
        @ontology.TimerDecl::on_transition(
          name="same_tm",
          host=ent_o,
          due_at_col="expire_due_ms",
          transition=tr_expire,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_dup_name {
    Err(@plan.PlanError::DuplicateTimerDeclaration(timer="same_tm")) => ()
    _ => fail("expected DuplicateTimerDeclaration")
  }

  let r_tm_dup_due : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_tm_dup_due",
        entities=[auth_o.build_spec()],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_a",
            host=ent_o,
            due_at_col="remind_due_ms",
            transition=tr_remind,
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_b",
            host=ent_o,
            due_at_col="remind_due_ms",
            transition=tr_expire,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_dup_due {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_b", ..)) => ()
    _ => fail("expected InvalidTimerSpec on shared due_at_col")
  }

  // 7. Negative: Foreign target interaction ownership & param type/required mismatch
  let r_tm_foreign : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_tm_foreign",
        entities=[auth_o.build_spec(), auth_other.build_spec()],
        interactions=[inter_other],
        timers=[
          @ontology.TimerDecl::new(
            name="foreign_tm",
            host_entity="s31_order",
            due_at_col="expire_due_ms",
            target_transition_name="close_other",
            target_interaction=Some("other_inter"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_foreign {
    Err(
      @plan.PlanError::TargetOwnershipViolation(
        expected_entity="s31_order",
        actual_entity="s31_other",
        ..
      ),
    ) => ()
    _ => fail("expected TargetOwnershipViolation for foreign timer target")
  }

  let r_tm_bad_param : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_tm_bp",
        entities=[auth_o.build_spec()],
        interactions=[inter_bad_param],
        timers=[
          @ontology.TimerDecl::new(
            name="bp_tm",
            host_entity="s31_order",
            due_at_col="expire_due_ms",
            target_transition_name="expire_order",
            target_interaction=Some("expire_bad_param"),
            host_id_param="order_id",
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_bad_param {
    Err(@plan.PlanError::InvalidTimerSpec(timer="bp_tm", ..)) => ()
    _ => fail("expected InvalidTimerSpec for non-Text host_id_param")
  }

  let r_tm_extra_req : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_tm_er",
        entities=[auth_o.build_spec()],
        interactions=[inter_extra_req],
        timers=[
          @ontology.TimerDecl::new(
            name="er_tm",
            host_entity="s31_order",
            due_at_col="expire_due_ms",
            target_transition_name="expire_order",
            target_interaction=Some("expire_extra_req"),
            host_id_param="order_id",
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_tm_extra_req {
    Err(@plan.PlanError::InvalidTimerSpec(timer="er_tm", ..)) => ()
    _ => fail("expected InvalidTimerSpec for extra required param")
  }
}

///|
enum PlanC33Host {
  Witness
}

///|
test "def_c33_03_plan: validate_timers rejects MatchBorn/non-id/MatchConst, caller_policy, undeclared Param, CallerId, and bare ArgField on both target_action and target_interaction" {
  let (auth_h, ent_h, (h_st, h_note, h_grp, h_due)) = @ontology.define_entity(
    PlanC33Host::Witness,
    "c33_tm_host",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let note = m.registered_string("note", nullable=true)
      let grp = m.fact_string("grp")
      let due = m.registered_timestamp("due_at_ms", nullable=true)
      (st, note, grp, due)
    },
  )
  let _ = (h_grp, h_due)
  let b_born = auth_h.export_birth(
    "born_host",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_h, h_st, "open"),
      @ontology.birth_set(auth_h, h_grp, @ontology.Expr::LitString("g1")),
    ]),
  )
  let t_close = auth_h.export_transition(
    "close_host",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "closed")]),
  )
  let t_undecl_param = auth_h.export_transition(
    "close_with_reason",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_h, h_st, "closed"),
      @ontology.patch_set(auth_h, h_note, @ontology.Expr::Param("reason")),
    ]),
  )
  let t_caller_id = auth_h.export_transition(
    "close_with_caller",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_h, h_st, "closed"),
      @ontology.patch_set(auth_h, h_note, @ontology.Expr::CallerId),
    ]),
  )
  let t_bare_arg = auth_h.export_transition(
    "close_with_arg",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_h, h_st, "closed"),
      @ontology.patch_set(auth_h, h_note, @ontology.Expr::ArgField("why")),
    ]),
  )

  let p_id : @ontology.ParamDecl = {
    name: "id",
    value_type: @ontology.ColumnValueType::Text,
    required: true,
  }

  // 1. target_interaction with MatchBorn -> InvalidTimerSpec
  let inter_born = @ontology.InteractionDecl::new("inter_born", params=[p_id], actions=[
    @ontology.bind_birth_action(
      "born_host",
      b_born,
      id_expr=@ontology.Expr::Param("id"),
    ),
  ])
  let r1 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c33_1",
        entities=[auth_h.build_spec()],
        interactions=[inter_born],
        timers=[
          @ontology.TimerDecl::new(
            name="tm_born",
            host_entity="c33_tm_host",
            due_at_col="due_at_ms",
            target_transition_name="born_host",
            target_interaction=Some("inter_born"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r1 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_born", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(1): expected InvalidTimerSpec for MatchBorn target_interaction",
      )
  }

  // 2. target_interaction matching non-"id" column -> InvalidTimerSpec
  let inter_non_id = @ontology.InteractionDecl::new(
    "inter_non_id",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "close_host",
        t_close,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="grp",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let r2 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c33_2",
        entities=[auth_h.build_spec()],
        interactions=[inter_non_id],
        timers=[
          @ontology.TimerDecl::new(
            name="tm_non_id",
            host_entity="c33_tm_host",
            due_at_col="due_at_ms",
            target_transition_name="close_host",
            target_interaction=Some("inter_non_id"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r2 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_non_id", ..)) => ()
    _ =>
      fail("DEF-C33-03(2): expected InvalidTimerSpec for non-id MatchByColEq")
  }

  // 3. target_interaction with MatchConst -> InvalidTimerSpec
  let inter_const = @ontology.InteractionDecl::new(
    "inter_const",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "close_host",
        t_close,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="fixed_1"),
      ),
    ],
  )
  let r3 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c33_3",
        entities=[auth_h.build_spec()],
        interactions=[inter_const],
        timers=[
          @ontology.TimerDecl::new(
            name="tm_const",
            host_entity="c33_tm_host",
            due_at_col="due_at_ms",
            target_transition_name="close_host",
            target_interaction=Some("inter_const"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r3 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_const", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(3): expected InvalidTimerSpec for MatchConst target_interaction",
      )
  }

  // 4. target_interaction with caller_policy = Some(...) -> InvalidTimerSpec
  let inter_pol = @ontology.InteractionDecl::new(
    "inter_pol",
    params=[p_id],
    caller_policy=Some(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::CallerId,
          @ontology.Expr::LitString("admin"),
        ),
      ),
    ),
    actions=[
      @ontology.bind_action(
        "close_host",
        t_close,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let r4 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c33_4",
        entities=[auth_h.build_spec()],
        interactions=[inter_pol],
        timers=[
          @ontology.TimerDecl::new(
            name="tm_pol",
            host_entity="c33_tm_host",
            due_at_col="due_at_ms",
            target_transition_name="close_host",
            target_interaction=Some("inter_pol"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r4 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_pol", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(4): expected InvalidTimerSpec for caller_policy target_interaction",
      )
  }

  // 5. TimerDecl::on_transition referencing undeclared Param("reason") -> InvalidTimerSpec
  let r5 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c33_5", entities=[auth_h.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_undecl_p",
          host=ent_h,
          due_at_col="due_at_ms",
          transition=t_undecl_param,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r5 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_undecl_p", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(5): expected InvalidTimerSpec for undeclared Param in target_action",
      )
  }

  // 6. TimerDecl::on_transition referencing Expr::CallerId -> InvalidTimerSpec
  let r6 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c33_6", entities=[auth_h.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_caller",
          host=ent_h,
          due_at_col="due_at_ms",
          transition=t_caller_id,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r6 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_caller", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(6): expected InvalidTimerSpec for Expr::CallerId in target_action",
      )
  }

  // 7. TimerDecl::on_transition referencing bare Expr::ArgField without param_expr -> InvalidTimerSpec
  let r7 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c33_7", entities=[auth_h.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_arg",
          host=ent_h,
          due_at_col="due_at_ms",
          transition=t_bare_arg,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  match r7 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_arg", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(7): expected InvalidTimerSpec for bare ArgField without param_expr",
      )
  }

  // 8. target_interaction body referencing undeclared Param("reason") -> InvalidTimerSpec
  let inter_undecl = @ontology.InteractionDecl::new(
    "inter_undecl",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "close_with_reason",
        t_undecl_param,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let r8 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c33_8",
        entities=[auth_h.build_spec()],
        interactions=[inter_undecl],
        timers=[
          @ontology.TimerDecl::new(
            name="tm_inter_undecl",
            host_entity="c33_tm_host",
            due_at_col="due_at_ms",
            target_transition_name="close_with_reason",
            target_interaction=Some("inter_undecl"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r8 {
    Err(@plan.PlanError::InvalidTimerSpec(timer="tm_inter_undecl", ..)) => ()
    _ =>
      fail(
        "DEF-C33-03(8): expected InvalidTimerSpec for undeclared Param in target_interaction",
      )
  }
}

///|
enum PlanS32Order {
  Witness
}

///|
enum PlanS32Child {
  Witness
}

///|
test "m03_s32 plan: ExternalProcessDecl & TimerDecl causal_root validations, Secret prohibition, settlement checks, and index synthesis" {
  let (auth_o, ent_o, (o_st, o_amt, o_cust, o_sec, o_due, o_int_bad)) = @ontology.define_entity(
    PlanS32Order::Witness,
    "s32_ord",
    fn(m) {
      let st = m.state_col(
        "state",
        states=["paying", "paid", "failed", "cancelled", "refunding"],
        initial_states=["paying"],
      )
      let amt = m.fact_int("amount")
      let cust = m.fact_string("customer_id")
      let sec = m.fact_secret_string("secret_card")
      let due = m.registered_timestamp("expire_due_ms", nullable=true)
      let ib = m.fact_int("bad_root_int")
      (st, amt, cust, sec, due, ib)
    },
  )
  let (auth_c, ent_c, (c_st, c_ord, c_due)) = @ontology.define_entity(
    PlanS32Child::Witness,
    "s32_child",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let ord = m.fact_string("order_id")
      let due = m.registered_timestamp("child_due_ms", nullable=true)
      (st, ord, due)
    },
  )
  let _ = (o_sec, o_due, o_int_bad, c_ord, c_due)

  let tr_paid = auth_o.export_transition(
    "mark_paid",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "paid")]),
  )
  let tr_fail = auth_o.export_transition(
    "mark_failed",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "failed")]),
  )
  let tr_cancel = auth_o.export_transition(
    "mark_cancelled",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "cancelled")]),
  )
  let tr_late_ref = auth_o.export_transition(
    "mark_refunding",
    from_states=Some(["cancelled"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "refunding")]),
  )
  let tr_child_close = auth_c.export_transition(
    "close_child",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "closed")]),
  )
  let tr_caller_leak = auth_o.export_transition(
    "bad_caller",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "paid"),
      @ontology.patch_set(auth_o, o_due, @ontology.Expr::CallerId),
    ]),
  )
  let p_id : @ontology.ParamDecl = {
    name: "id",
    value_type: @ontology.ColumnValueType::Text,
    required: true,
  }
  let inter_paid = @ontology.InteractionDecl::new("on_pay_ok", params=[p_id], actions=[
    @ontology.bind_action(
      "mark_paid",
      tr_paid,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="id",
        scalar=@ontology.ScalarRef::ParamScalar("id"),
        extra_filter=None,
      ),
    ),
  ])
  let inter_fail = @ontology.InteractionDecl::new(
    "on_pay_fail",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "mark_failed",
        tr_fail,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_late = @ontology.InteractionDecl::new(
    "on_pay_late",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "mark_refunding",
        tr_late_ref,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )

  // 1. Positive compilation with causal-root parent/child timers + primary & compensation ExternalProcesses
  let ok_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s32_ok",
      entities=[auth_o.build_spec(), auth_c.build_spec()],
      interactions=[inter_paid, inter_fail, inter_late],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="ord_exp",
          host=ent_o,
          due_at_col="expire_due_ms",
          transition=tr_cancel,
          active_states=["paying"],
          causal_root_col=Some("id"),
        ),
        @ontology.TimerDecl::on_transition(
          name="child_exp",
          host=ent_c,
          due_at_col="child_due_ms",
          transition=tr_child_close,
          active_states=["open"],
          causal_root_entity=Some("s32_ord"),
          causal_root_col=Some("order_id"),
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="charge_card",
          host_entity="s32_ord",
          trigger_on_born=true,
          trigger_state=Some("paying"),
          input_cols=[
            @ontology.project_field(o_amt),
            @ontology.project_field(o_cust),
          ],
          idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
          timeout_ms=15000L,
          causal_root_col=Some("id"),
          subject_id_col=Some("customer_id"),
          on_success_interaction=Some("on_pay_ok"),
          on_failure_interaction=Some("on_pay_fail"),
          active_states=["paying"],
          late_success_host_states=["cancelled"],
          compensation_kind=Some("auto_refund"),
          compensation_process_name=Some("refund_card"),
          on_late_success_interaction=Some("on_pay_late"),
        ),
        @ontology.ExternalProcessDecl::new(
          name="refund_card",
          host_entity="s32_ord",
          idempotency_contract=@ontology.AdapterIdempotencyContract::NonIdempotent,
          timeout_ms=20000L,
          subject_id_col=Some("customer_id"),
        ),
      ],
    ),
  ])
  assert_eq(ok_plan.external_processes().length(), 2)
  let mut has_child_root_idx = false
  let mut has_rcpt_root_idx = false
  let mut has_rcpt_prov_idx = false
  let mut has_ep_claim_idx = false
  let mut has_ep_token_idx = false
  let mut has_ep_fence_idx = false
  for idx in ok_plan.indexes() {
    if idx.name == "idx_s32_child_timer_child_exp_root_due" {
      has_child_root_idx = true
    }
    if idx.name == "idx__ExternalReceipt__root_status_recv" {
      has_rcpt_root_idx = true
    }
    if idx.name == "idx__ExternalReceipt__provider_dedup" {
      has_rcpt_prov_idx = true
    }
    if idx.name == "idx__ExternalProcessAttempt__pending_claim" {
      has_ep_claim_idx = true
    }
    if idx.name == "idx__ExternalProcessAttempt__claim_token" {
      has_ep_token_idx = true
    }
    if idx.name == "idx__ExternalProcessAttempt__host_fence" {
      has_ep_fence_idx = true
    }
  }
  assert_true(has_child_root_idx)
  assert_true(has_rcpt_root_idx)
  assert_true(has_rcpt_prov_idx)
  assert_true(has_ep_claim_idx)
  assert_true(has_ep_token_idx)
  assert_true(has_ep_fence_idx)

  // 2. Negative: Secret column in `ExternalProcessDecl.causal_root_col` -> SecretColumnProjectionForbidden
  let n_sec_root : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n1", entities=[auth_o.build_spec()], external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_sec_root",
          host_entity="s32_ord",
          trigger_on_born=true,
          causal_root_col=Some("secret_card"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    n_sec_root is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 3. Negative: Secret column in `TimerDecl.causal_root_col` -> SecretColumnProjectionForbidden
  let n_tm_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n2", entities=[auth_o.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="t_sec_root",
          host=ent_o,
          due_at_col="expire_due_ms",
          transition=tr_cancel,
          causal_root_col=Some("secret_card"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    n_tm_sec is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 4. Negative: Non-Text `TimerDecl.causal_root_col` -> InvalidTimerSpec
  let n_tm_int : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n3", entities=[auth_o.build_spec()], timers=[
        @ontology.TimerDecl::on_transition(
          name="t_int_root",
          host=ent_o,
          due_at_col="expire_due_ms",
          transition=tr_cancel,
          causal_root_col=Some("bad_root_int"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(n_tm_int is Err(@plan.PlanError::InvalidTimerSpec(..)))

  // 5. Negative: Duplicate ExternalProcessDecl name -> DuplicateExternalProcessDeclaration
  let n_dup : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n4", entities=[auth_o.build_spec()], external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="dup_ep",
          host_entity="s32_ord",
          trigger_on_born=true,
        ),
        @ontology.ExternalProcessDecl::new(
          name="dup_ep",
          host_entity="s32_ord",
          trigger_on_born=true,
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    n_dup is Err(@plan.PlanError::DuplicateExternalProcessDeclaration(..)),
  )

  // 6. Negative: Overlapping `active_states` and `late_success_host_states` -> InvalidExternalProcessSpec
  let n_overlap : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n5", entities=[auth_o.build_spec()], external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_overlap",
          host_entity="s32_ord",
          trigger_on_born=true,
          active_states=["paying"],
          late_success_host_states=["paying"],
          compensation_kind=Some("refund"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(n_overlap is Err(@plan.PlanError::InvalidExternalProcessSpec(..)))

  // 7. Negative: `late_success_host_states` without `compensation_kind` -> InvalidExternalProcessSpec
  let n_nocomp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_s32_n6", entities=[auth_o.build_spec()], external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_nocomp",
          host_entity="s32_ord",
          trigger_on_born=true,
          late_success_host_states=["cancelled"],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(n_nocomp is Err(@plan.PlanError::InvalidExternalProcessSpec(..)))

  // 8. Negative: settlement interaction referencing `Expr::CallerId` -> InvalidExternalProcessSpec
  let inter_bad_caller = @ontology.InteractionDecl::new(
    "inter_bad_caller",
    params=[p_id],
    actions=[
      @ontology.bind_action(
        "bad_caller",
        tr_caller_leak,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let n_caller : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s32_n7",
        entities=[auth_o.build_spec()],
        interactions=[inter_bad_caller],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_bad_caller",
            host_entity="s32_ord",
            trigger_on_born=true,
            on_success_interaction=Some("inter_bad_caller"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(n_caller is Err(@plan.PlanError::InvalidExternalProcessSpec(..)))
}

///|
enum M04PlanUser {
  Witness
}

///|
enum M04PlanDoc {
  Witness
}

///|
enum M04PlanComment {
  Witness
}

///|
enum M04PlanProj {
  Witness
}

///|
test "m04_s41 plan: Q1..Q13 query side-channel static guards (hidden _version, VisibleOr, const WHERE, Q4 RelExists/Count, Q5 IsLive dual-lock, Q6 OnlyBy, Q7 OnlyToExclude, Q8/Q9 CountOnly, Q13 aggs)" {
  let (auth_u, ent_u, (u_state, u_email, _u_secret, u_pub)) = @ontology.define_entity(
    M04PlanUser::Witness,
    "m04p_user",
    fn(m) {
      let st = m.state_col("state", states=["active", "suspended"], initial_states=[
        "active",
      ])
      let em = m.registered_personal_string(
        "email",
        subject_entity="m04p_user",
        subject_path=["id"],
      )
      let sec = m.registered_secret_string("api_key")
      let pub_c = m.registered_string("display_name")
      (st, em, sec, pub_c)
    },
  )
  let (auth_d, ent_d, (d_owner, d_title, d_note, d_flag, d_score, d_tok)) = @ontology.define_entity(
    M04PlanDoc::Witness,
    "m04p_doc",
    fn(m) {
      let own = m.fact_ref(ent_u, "owner_id")
      let title = m.registered_string("title")
      let note = m.registered_string("private_note", nullable=true)
      let flag = m.registered_bool("hidden_flag")
      let score = m.registered_int("hidden_score")
      let tok = m.fact_string("share_token")
      (own, title, note, flag, score, tok)
    },
  )
  let (auth_c, _, (c_doc, c_body, _c_hidden)) = @ontology.define_entity(
    M04PlanComment::Witness,
    "m04p_comment",
    fn(m) {
      let doc_fk = m.fact_ref(ent_d, "doc_id")
      let body = m.registered_string("body")
      let hid = m.registered_string("mod_flag")
      (doc_fk, body, hid)
    },
  )
  let _ = (
    u_state, u_email, d_owner, d_note, d_flag, d_score, d_tok, c_doc, c_body,
  )

  let spec_u = auth_u.build_spec()
  let spec_d = auth_d.build_spec(foreign_keys=[
    {
      name: "fk_d_u",
      child_fk_col: "owner_id",
      target_entity: "m04p_user",
      parent_ref_col: "id",
    },
  ])
  let spec_c = auth_c.build_spec(foreign_keys=[
    {
      name: "fk_c_d",
      child_fk_col: "doc_id",
      target_entity: "m04p_doc",
      parent_ref_col: "id",
    },
  ])

  // Q1: Hidden `_version` on joined entity rejected when `shows_cols` omits `_version`
  let r_q1_ver : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q1",
        entities=[spec_u, spec_d],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_u_pub",
            entity="m04p_user",
            shows_cols=["display_name"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_join_ver",
            entity="m04p_doc",
            joins=[
              @ontology.QueryJoinHop::new(
                join_alias="u",
                from_fk_col="owner_id",
                target_entity="m04p_user",
              ),
            ],
            projections=[@ontology.project_field(d_title)],
            join_projections=[("u", "_version", "u_ver")],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q1_ver is Err(@plan.PlanError::QueryColumnNotVisible(col="_version", ..)),
  )

  // Q2: Disjunctive OR policies where only one branch shows `private_note`:
  // direct projection rejected, `VisibleOr` accepted, `VisibleOr` on Secret rejected.
  let pol_owner = @ontology.PolicySpec::new(
    name="pol_owner",
    entity="m04p_doc",
    shows_cols=["title", "private_note"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="m04p_doc", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_pub = @ontology.PolicySpec::new(
    name="pol_pub",
    entity="m04p_doc",
    shows_cols=["title"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_q2_direct : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q2a",
        entities=[spec_u, spec_d],
        policies=[pol_owner, pol_pub],
        queries=[
          @ontology.QuerySpec::new(name="q_direct_note", entity="m04p_doc", projections=[
            @ontology.project_field(d_title),
            @ontology.project_field(d_note),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q2_direct
    is Err(@plan.PlanError::QueryColumnNotVisible(col="private_note", ..)),
  )

  // Q2 positive: `VisibleOr` in computed_projections succeeds
  let p_q2_ok = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_q2b",
      entities=[spec_u, spec_d],
      policies=[pol_owner, pol_pub],
      queries=[
        @ontology.QuerySpec::new(
          name="q_vis_or",
          entity="m04p_doc",
          projections=[@ontology.project_field(d_title)],
          computed_projections=[
            (
              "safe_note",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="m04p_doc",
                  col="private_note",
                ),
                fallback=@ontology.Expr::LitString("[REDACTED]"),
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(p_q2_ok.compiled_query("q_vis_or") is Some(_))

  // Q3: Hardcoded constant WHERE (`hidden_flag = true`), ORDER BY, and computed_projection on hidden col rejected
  let r_q3_const : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q3a",
        entities=[spec_u, spec_d],
        policies=[pol_pub],
        queries=[
          @ontology.QuerySpec::new(
            name="q_const_where",
            entity="m04p_doc",
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="m04p_doc",
                    col="hidden_flag",
                  ),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
            projections=[@ontology.project_field(d_title)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q3_const
    is Err(@plan.PlanError::QueryColumnNotVisible(col="hidden_flag", ..)),
  )

  let r_q3_comp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q3b",
        entities=[spec_u, spec_d],
        policies=[pol_pub],
        queries=[
          @ontology.QuerySpec::new(
            name="q_comp_hidden",
            entity="m04p_doc",
            projections=[@ontology.project_field(d_title)],
            computed_projections=[
              (
                "leaked_score",
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::TargetCol(
                    entity="m04p_doc",
                    col="hidden_score",
                  ),
                  @ontology.Expr::LitInt(1L),
                ),
              ),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q3_comp
    is Err(@plan.PlanError::QueryColumnNotVisible(col="hidden_score", ..)),
  )

  // Q4: Related-table `RelExists` and `RelCountCmp` filtering on hidden column on related table rejected
  let pol_c_pub = @ontology.PolicySpec::new(
    name="pol_c_pub",
    entity="m04p_comment",
    shows_cols=["doc_id", "body"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_q4_exists : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q4a",
        entities=[spec_u, spec_d, spec_c],
        policies=[pol_c_pub],
        queries=[
          @ontology.QuerySpec::new(
            name="q_rel_exists_hidden",
            entity="m04p_doc",
            rel_filters=[
              @ontology.QueryRelFilter::RelExists(
                target_entity="m04p_comment",
                target_fk_col="doc_id",
                root_ref_col="id",
                predicate=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="m04p_comment",
                      col="mod_flag",
                    ),
                    @ontology.Expr::LitString("flagged"),
                  ),
                ),
              ),
            ],
            projections=[@ontology.project_field(d_title)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q4_exists
    is Err(@plan.PlanError::QueryColumnNotVisible(col="mod_flag", ..)),
  )

  // Q5: `IsLive` / `IsLiveEntity` dual-layer lock:
  // (a) Caller-named param probe even with spoofed `is_caller_param_derived=false` -> CallerNamedSubjectLivenessForbidden
  let r_q5_param : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_q5a", entities=[spec_u, spec_d], policies=[
        @ontology.PolicySpec::new(
          name="pol_bad_islive_param",
          entity="m04p_doc",
          predicate=@ontology.PolicyExpr::IsLive(
            subject_expr=@ontology.Expr::Param("target_user_id"),
            is_caller_param_derived=false,
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q5_param is Err(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
  )

  // (b) Visible FK navigation, but target `state` liveness col hidden by policy -> UnauthorizedLivenessDependency
  let r_q5_dep : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_q5b", entities=[spec_u, spec_d], policies=[
        @ontology.PolicySpec::new(
          name="pol_u_hide_state",
          entity="m04p_user",
          shows_cols=["display_name"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_d_islive",
          entity="m04p_doc",
          shows_cols=["owner_id", "title"],
          predicate=@ontology.policy_is_live_entity(
            subject_entity="m04p_user",
            subject_expr=@ontology.Expr::TargetCol(
              entity="m04p_doc",
              col="owner_id",
            ),
            live_col=Some("state"),
            live_states=["active"],
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q5_dep
    is Err(@plan.PlanError::UnauthorizedLivenessDependency(col="state", ..)),
  )

  // Q6: `OnlyBy(col)` without required caller parameter binding -> OnlyByPredicateMissing
  let r_q6 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q6",
        entities=[spec_u, spec_d],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_onlyby_tok",
            entity="m04p_doc",
            mode=@ontology.PolicyMode::OnlyBy(col="share_token"),
            shows_cols=["title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_missing_tok", entity="m04p_doc", projections=[
            @ontology.project_field(d_title),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q6 is Err(@plan.PlanError::OnlyByPredicateMissing(col="share_token", ..)),
  )

  // Q7: `OnlyToExclude` alone cannot grant access; param probe inside OnlyToExclude forbidden
  let r_q7_alone : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_q7a", entities=[spec_u, spec_d], policies=[
        @ontology.PolicySpec::new(
          name="pol_excl_alone",
          entity="m04p_doc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::TargetCol(entity="m04p_doc", col="hidden_flag"),
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q7_alone is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  let r_q7_param : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_q7b", entities=[spec_u, spec_d], policies=[
        pol_pub,
        @ontology.PolicySpec::new(
          name="pol_excl_probe",
          entity="m04p_doc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="m04p_doc", col="owner_id"),
              @ontology.Expr::Param("probe_user"),
            ),
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q7_param
    is Err(
      @plan.PlanError::OnlyToExcludeParamProbeForbidden(param="probe_user", ..),
    ),
  )

  // Q8 & Q9: `CountOnly` forbids rows and forbids limit/cursor; scalar CountAll succeeds
  let pol_co = @ontology.PolicySpec::new(
    name="pol_co",
    entity="m04p_doc",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_q8 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q8",
        entities=[spec_u, spec_d],
        policies=[pol_co],
        queries=[
          @ontology.QuerySpec::new(name="q_co_rows", entity="m04p_doc", projections=[
            @ontology.project_field(d_title),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_q8 is Err(@plan.PlanError::CountOnlyViolation(..)))

  let r_q9 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q9",
        entities=[spec_u, spec_d],
        policies=[pol_co],
        queries=[
          @ontology.QuerySpec::new(
            name="q_co_cursor",
            entity="m04p_doc",
            aggregates=[
              @ontology.QueryAggCol::new(
                output_name="cnt",
                op=@ontology.QueryAggOp::CountAll,
              ),
            ],
            limit=Some(10),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_q9 is Err(@plan.PlanError::CountOnlyViolation(..)))

  // Q13: AVG / SUM / MIN / MAX / COUNT(col) on hidden column all rejected
  let bad_aggs : Array[@ontology.QueryAggOp] = [
    @ontology.QueryAggOp::CountCol(col="hidden_score"),
    @ontology.QueryAggOp::Sum(
      col="hidden_score",
      out_precision=None,
      out_scale=None,
    ),
    @ontology.QueryAggOp::Min(col="hidden_score"),
    @ontology.QueryAggOp::Max(col="hidden_score"),
    @ontology.QueryAggOp::Avg(
      col="hidden_score",
      rounding=@ontology.RoundingMode::HalfUp,
      out_precision=10,
      out_scale=2,
    ),
  ]
  for a_i = 0; a_i < bad_aggs.length(); a_i = a_i + 1 {
    let r_agg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q13_\{a_i}",
          entities=[spec_u, spec_d],
          policies=[pol_pub],
          queries=[
            @ontology.QuerySpec::new(
              name="q_bad_agg_\{a_i}",
              entity="m04p_doc",
              aggregates=[
                @ontology.QueryAggCol::new(output_name="val", op=bad_aggs[a_i]),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_agg
      is Err(@plan.PlanError::QueryColumnNotVisible(col="hidden_score", ..)),
    )
  }
  let _ = u_pub
}

///|
test "m04_s41 plan: Q11 L_pc non-interference lattice, O1 derived sensitivity inheritance, O2 refusal/gate leak, O4/O5 Outbox/ExternalProcess/_Change_ guards, and SubjectErasurePlan" {
  let (auth_u, ent_u, (u_email, u_sec, u_pub, u_st, u_leak_scalar)) = @ontology.define_entity(
    M04PlanUser::Witness,
    "m04f_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="m04f_user",
        subject_path=["id"],
      )
      let sec = m.registered_secret_string("secret_pin")
      let pub_c = m.registered_string("pub_flag")
      let st = m.state_col("state", states=["open", "verified"], initial_states=[
        "open",
      ])
      let d_leak = m.derived_string("leaked_copy")
      (em, sec, pub_c, st, d_leak)
    },
  )
  let (auth_p, _, (p_user, p_pub_copy)) = @ontology.define_entity(
    M04PlanProj::Witness,
    "m04f_profile",
    fn(m) {
      let ufk = m.fact_ref(ent_u, "user_id")
      let copy = m.derived_string("user_email_copy")
      (ufk, copy)
    },
  )

  // O1: SameRowScalar copying Secret into Public derived col -> DerivedSensitivityLeak
  let r_o1_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_o1_sec", entities=[
        auth_u.build_spec(derived=[
          auth_u.define_derived(
            u_leak_scalar,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.field_expr(u_sec),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_o1_sec
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(required_sensitivity="Secret", ..),
    ),
  )

  // O1: Lookup copying Personal email into Public derived col -> DerivedSensitivityLeak
  let r_o1_pii : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_o1_pii", entities=[
        auth_u.build_spec(),
        auth_p.build_spec(derived=[
          auth_p.define_derived(
            p_pub_copy,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("user_id"),
              target_entity="m04f_user",
              target_col="email",
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_o1_pii
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        required_sensitivity="Personal(m04f_user)",
        ..
      ),
    ),
  )
  let _ = p_user

  // Q11 + O2: Secret column controlling public Refuse(code) -> ImplicitConfidentialControlFlowLeak
  let tr_refuse_leak = auth_u.export_transition(
    "tr_refuse_leak",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(u_sec),
        @ontology.Expr::Param("guess"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_u, u_sec, @ontology.Expr::LitString("ok")),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="BAD_PIN",
        branch_ordinal=1,
      ),
    ),
  )
  let r_q11_refuse : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_q11_refuse",
        entities=[auth_u.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "guess_pin",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "guess",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_guess",
                tr_refuse_leak,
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
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q11_refuse
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Q11: Asymmetric `Branch(secret, Skip, Patch(secret))` leaks observable `_version` -> rejected
  let tr_ver_leak = auth_u.export_transition(
    "tr_ver_leak",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(u_sec),
        @ontology.Expr::LitString("magic"),
      ),
      then_branch=@ontology.TransitionStmt::Skip,
      else_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_u, u_sec, @ontology.Expr::LitString("other")),
      ]),
    ),
  )
  let r_q11_ver : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_q11_ver", entities=[auth_u.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "bump_if_not_magic",
          params=[
            {
              name: "id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_bump",
              tr_ver_leak,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="m04f_user"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_q11_ver is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Q11: Explicit declassification (`declassified_cols`) permits controlled pin verification
  let p_declass = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_q11_declass",
      entities=[auth_u.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "verify_pin_declassified",
          params=[
            {
              name: "id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "guess",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_guess_ok",
              tr_refuse_leak,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          declassified_cols=[@ontology.ColRef::new("m04f_user", "secret_pin")],
        ),
      ],
    ),
  ])
  assert_true(p_declass.interaction("verify_pin_declassified") is Some(_))

  // O2: GateDecl reading Secret column -> ImplicitConfidentialControlFlowLeak
  let tr_verify = auth_u.export_transition(
    "tr_verify",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "verified")]),
  )
  let r_o2_gate : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_o2_gate",
        entities=[
          auth_u.build_spec(gates=[
            auth_u.define_gate(
              "g_sec",
              entered_state="verified",
              refusal_code="PIN_NOT_READY",
              predicate=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(u_sec),
                @ontology.Expr::LitString("ready"),
              ),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "do_verify",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_ver",
                tr_verify,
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
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_o2_gate is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // O4: Outbox projecting Personal column without `subject_id_col` -> InvalidOutboxSpec
  let r_o4_nosubj : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_o4", entities=[auth_u.build_spec()], outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_pii_nosubj",
          topic="t_pii",
          source_entity="m04f_user",
          trigger_on_born=true,
          payload_cols=[@ontology.project_field(u_email)],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_o4_nosubj is Err(@plan.PlanError::InvalidOutboxSpec(..)))

  // O5: ExternalProcess projecting policy-hidden column -> ExternalProcessColumnNotVisible;
  // Direct query over `"_Change_"` -> InvalidQuerySpec
  let r_o5_ep : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_o5_ep",
        entities=[auth_u.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_u_only_state",
            entity="m04f_user",
            shows_cols=["state"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_hidden",
            host_entity="m04f_user",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(u_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_o5_ep
    is Err(@plan.PlanError::ExternalProcessColumnNotVisible(col="pub_flag", ..)),
  )

  let r_o5_chg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_o5_chg", entities=[auth_u.build_spec()], queries=[
        @ontology.QuerySpec::new(name="q_chg", entity="_Change_"),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_o5_chg is Err(@plan.PlanError::InvalidQuerySpec(..)))

  // SubjectErasurePlan compiled + listing marks Public opt-in columns
  let p_erasure = @plan.compile_modules([
    @ontology.SchemaModule::new("m_erasure", entities=[auth_u.build_spec()]),
  ])
  let ep = p_erasure.erasure_plan("m04f_user").unwrap()
  assert_eq(ep.subject_entity, "m04f_user")
  assert_eq(ep.targets.length(), 1)
  assert_true(p_erasure.listing().contains("sensitivity_unmarked"))
}

///|
test "def_c43_02 plan: zero-policy public root & LEFT JOIN VisibleOr allowed while Secret/CountOnly/OnlyToExclude stay rejected" {
  let (auth_pj, ent_pj, _) = @ontology.define_entity(
    M04PlanUser::Witness,
    "c43p_pub_join",
    fn(m) {
      let nm = m.registered_string("name")
      let sc = m.registered_secret_string("sec_note")
      (nm, sc)
    },
  )
  let (auth_pr, _, (pr_title, _, _)) = @ontology.define_entity(
    M04PlanProj::Witness,
    "c43p_pub_root",
    fn(m) {
      let tt = m.registered_string("title")
      let sc = m.registered_secret_string("sec_tok")
      let pid = m.fact_ref(ent_pj, "partner_id", nullable=true)
      (tt, sc, pid)
    },
  )

  // Zero-policy public root + zero-policy LEFT JOIN VisibleOr must compile cleanly
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c43p_ok",
      entities=[auth_pj.build_spec(), auth_pr.build_spec()],
      queries=[
        @ontology.QuerySpec::new(
          name="q_pub_vo",
          entity="c43p_pub_root",
          joins=[
            @ontology.QueryJoinHop::new(
              join_alias="jp",
              from_fk_col="partner_id",
              target_entity="c43p_pub_join",
            ),
          ],
          projections=[@ontology.project_field(pr_title)],
          computed_projections=[
            (
              "root_vo",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="c43p_pub_root",
                  col="title",
                ),
                fallback=@ontology.Expr::LitString("ROOT_FB"),
              ),
            ),
            (
              "join_vo",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::JoinCol(join_alias="jp", col="name"),
                fallback=@ontology.Expr::LitString("JOIN_FB"),
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(plan_ok.queries().length(), 1)

  // Secret on zero-policy entity still rejected inside VisibleOr
  let r_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c43p_sec",
        entities=[auth_pj.build_spec(), auth_pr.build_spec()],
        queries=[
          @ontology.QuerySpec::new(
            name="q_pub_sec_vo",
            entity="c43p_pub_root",
            joins=[
              @ontology.QueryJoinHop::new(
                join_alias="jp",
                from_fk_col="partner_id",
                target_entity="c43p_pub_join",
              ),
            ],
            computed_projections=[
              (
                "jsec",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::JoinCol(
                    join_alias="jp",
                    col="sec_note",
                  ),
                  fallback=@ontology.Expr::LitString("FB"),
                ),
              ),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_sec is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // CountOnly entity still rejected inside VisibleOr
  let r_co : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c43p_co",
        entities=[auth_pj.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_co",
            entity="c43p_pub_join",
            mode=@ontology.PolicyMode::CountOnly,
            shows_cols=[],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_co_vo", entity="c43p_pub_join", computed_projections=[
            (
              "co_vo",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="c43p_pub_join",
                  col="name",
                ),
                fallback=@ontology.Expr::LitString("FB"),
              ),
            ),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_co is Err(@plan.PlanError::CountOnlyViolation(..)))
}

///|
enum PlanC45Subj {
  Witness
}

///|
enum PlanC45H1 {
  Witness
}

///|
enum PlanC45H2 {
  Witness
}

///|
enum PlanC45H3 {
  Witness
}

///|
test "def_c45_01 plan: SubjectErasurePlan.guarded_descendant_paths enumerates 1-hop, 2-hop, 3-hop non-Personal, and non-PK parent_ref_col chains" {
  let (auth_s, ent_s, (_s_code, _s_email)) = @ontology.define_entity(
    PlanC45Subj::Witness,
    "p45_subj",
    fn(m) {
      (
        m.fact_string("ext_code"),
        m.registered_personal_string("email", subject_entity="p45_subj", subject_path=[
          "id",
        ]),
      )
    },
  )
  let (auth_h1, ent_h1, _h1_ref) = @ontology.define_entity(
    PlanC45H1::Witness,
    "p45_h1",
    fn(m) { m.fact_ref(ent_s, "subj_code", parent_ref_col="ext_code") },
  )
  let (auth_h2, ent_h2, _h2_ref) = @ontology.define_entity(
    PlanC45H2::Witness,
    "p45_h2",
    fn(m) { m.fact_ref(ent_h1, "h1_id") },
  )
  let (auth_h3, _ent_h3, _h3_ref) = @ontology.define_entity(
    PlanC45H3::Witness,
    "p45_h3",
    fn(m) { m.fact_ref(ent_h2, "h2_id") },
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p45_chain", entities=[
      auth_s.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_p45_subj_code",
          cols=ReadOnlyArray::from_array(["ext_code"]),
        ),
      ]),
      auth_h1.build_spec(),
      auth_h2.build_spec(),
      auth_h3.build_spec(),
    ]),
  ])
  match plan.erasure_plan("p45_subj") {
    Some(ep) => {
      assert_eq(ep.guarded_descendant_paths.length(), 3)
      let mut saw_h1 = false
      let mut saw_h2 = false
      let mut saw_h3 = false
      for p in ep.guarded_descendant_paths {
        if p.length() == 1 &&
          p[0].from_entity == "p45_h1" &&
          p[0].parent_ref_col == "ext_code" {
          saw_h1 = true
        }
        if p.length() == 2 &&
          p[0].from_entity == "p45_h2" &&
          p[1].parent_ref_col == "ext_code" {
          saw_h2 = true
        }
        if p.length() == 3 &&
          p[0].from_entity == "p45_h3" &&
          p[2].parent_ref_col == "ext_code" {
          saw_h3 = true
        }
      }
      assert_true(saw_h1)
      assert_true(saw_h2)
      assert_true(saw_h3)
    }
    None => fail("expected SubjectErasurePlan for p45_subj")
  }
}

///|
priv enum PlanB06A {
  Witness
}

///|
priv enum PlanB06Y {
  Witness
}

///|
priv enum PlanB06Z {
  Witness
}

///|
priv enum PlanB06Subj {
  Witness
}

///|
priv enum PlanB06Order {
  Witness
}

///|
test "plan: B-06 & N-04 cross-layer IVM, Step 1c caller_policy, synthetic TimerDecl SCC gates vs acyclic zero false-positive (R-03)" {
  // 1. Acyclic cross-layer (A -> Z(IVM), A -> Y, NO Y -> Z):
  //    Kahn topological sort reorders ord(A) < ord(Z) < ord(Y) with ZERO SCC gates!
  let (az1, ez1, z1_cnt) = @ontology.define_entity(
    PlanB06Z::Witness,
    "b06p_z1",
    fn(m) { m.derived_int("a_cnt") },
  )
  let (aa1, ea1, (_a1_z, a1_st)) = @ontology.define_entity(
    PlanB06A::Witness,
    "b06p_a1",
    fn(m) {
      (
        m.fact_ref(ez1, "z_id"),
        m.state_col("state", states=["open", "closed"], initial_states=["open"]),
      )
    },
  )
  let (ay1, _ey1, (_y1_a, y1_val)) = @ontology.define_entity(
    PlanB06Y::Witness,
    "b06p_y1",
    fn(m) { (m.fact_ref(ea1, "a_id"), m.registered_int("val")) },
  )
  let t_a1_close = aa1.export_transition(
    "t_a1_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(aa1, a1_st, "closed")]),
  )
  let t_y1_bump = ay1.export_transition(
    "t_y1_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(ay1, y1_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan_acyclic = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "b06p_acyclic",
      entities=[
        az1.build_spec(derived=[
          az1.define_derived(
            z1_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_a1",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("z_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(a1_st),
                  @ontology.Expr::LitString("closed"),
                ),
              ),
            ),
          ),
        ]),
        aa1.build_spec(),
        ay1.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("close_a1", actions=[
          @ontology.bind_action(
            "act_close_a1",
            t_a1_close,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
        ]),
        @ontology.InteractionDecl::new("bump_y1", actions=[
          @ontology.bind_action(
            "act_bump_y1",
            t_y1_bump,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="y1"),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_a1_to_y1",
          ea1,
          cause_state="closed",
          t_y1_bump,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="a_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_acyclic.interaction("close_a1").unwrap().required_scc_gates.length(),
    0,
  )
  assert_eq(
    plan_acyclic.interaction("bump_y1").unwrap().required_scc_gates.length(),
    0,
  )
  let ord1 : Map[String, Int32] = Map([])
  for p in plan_acyclic.table_write_graph().entity_lock_order {
    ord1[p.0] = p.1
  }
  assert_true(ord1["b06p_a1"] < ord1["b06p_z1"])
  assert_true(ord1["b06p_z1"] < ord1["b06p_y1"])

  // 2. Cyclic cross-layer IVM inversion (A -> Z(IVM), A -> Y, Y -> Z(IVM)):
  //    Cross-layer edge Z -> Y + IVM edge Y -> Z merges {Y, Z} into one SCC,
  //    and BOTH `close_a2` and `bump_y2` share the same advisory gate!
  let (az2, ez2, (z2_acnt, z2_ysum)) = @ontology.define_entity(
    PlanB06Z::Witness,
    "b06p_z2",
    fn(m) { (m.derived_int("a_cnt"), m.derived_int("y_sum")) },
  )
  let (aa2, ea2, (_a2_z, a2_st)) = @ontology.define_entity(
    PlanB06A::Witness,
    "b06p_a2",
    fn(m) {
      (
        m.fact_ref(ez2, "z_id"),
        m.state_col("state", states=["open", "closed"], initial_states=["open"]),
      )
    },
  )
  let (ay2, _ey2, (_y2_a, _y2_z, y2_val)) = @ontology.define_entity(
    PlanB06Y::Witness,
    "b06p_y2",
    fn(m) {
      (
        m.fact_ref(ea2, "a_id"),
        m.fact_ref(ez2, "z_id"),
        m.registered_int("val"),
      )
    },
  )
  let t_a2_close = aa2.export_transition(
    "t_a2_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(aa2, a2_st, "closed")]),
  )
  let t_y2_bump = ay2.export_transition(
    "t_y2_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(ay2, y2_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan_cyc = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "b06p_cyc",
      entities=[
        az2.build_spec(derived=[
          az2.define_derived(
            z2_acnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_a2",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("z_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(a2_st),
                  @ontology.Expr::LitString("closed"),
                ),
              ),
            ),
          ),
          az2.define_derived(
            z2_ysum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_y2",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("z_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(y2_val)),
              filter=None,
            ),
          ),
        ]),
        aa2.build_spec(),
        ay2.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("close_a2", actions=[
          @ontology.bind_action(
            "act_close_a2",
            t_a2_close,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a2"),
          ),
        ]),
        @ontology.InteractionDecl::new("bump_y2", actions=[
          @ontology.bind_action(
            "act_bump_y2",
            t_y2_bump,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="y2"),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_a2_to_y2",
          ea2,
          cause_state="closed",
          t_y2_bump,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="a_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    ),
  ])
  let g_close = plan_cyc.interaction("close_a2").unwrap().required_scc_gates
  let g_bump = plan_cyc.interaction("bump_y2").unwrap().required_scc_gates
  assert_eq(g_close.length(), 1)
  assert_eq(g_bump.length(), 1)
  assert_eq(g_close[0], g_bump[0])

  // 3. N-04: Step 1c non-locking `Has` / `IsLive` / `IsLiveEntity` MUST NOT create false-positive SCC,
  //    whereas locking `EntityCol(Subj, ...)` against `Order -> Subj` IVM DOES create `{Subj, Order}` SCC!
  let (asubj, esubj, (_s_email, _s_active, s_cnt)) = @ontology.define_entity(
    PlanB06Subj::Witness,
    "b06p_subj",
    fn(m) {
      (
        m.registered_personal_string("email", subject_entity="b06p_subj", subject_path=[
          "id",
        ]),
        m.registered_bool("active"),
        m.derived_int("ord_cnt"),
      )
    },
  )
  let (aord, _eord, (_o_subj, o_val)) = @ontology.define_entity(
    PlanB06Order::Witness,
    "b06p_ord",
    fn(m) { (m.fact_ref(esubj, "subj_id"), m.registered_int("val")) },
  )
  let t_ord_bump = aord.export_transition(
    "t_ord_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(aord, o_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let non_locking_pol = @ontology.PolicyExpr::And(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::CallerId,
      is_caller_param_derived=false,
    ),
    @ontology.PolicyExpr::Has(
      entity="b06p_subj",
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="b06p_subj", col="active"),
          @ontology.Expr::LitBool(true),
        ),
      ),
    ),
  )
  let plan_non_locking = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "b06p_pol_nonlock",
      entities=[
        asubj.build_spec(derived=[
          asubj.define_derived(
            s_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_ord",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("subj_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
        ]),
        aord.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "ord_with_nonlock_pol",
          reverify_caller_in_tx=true,
          caller_policy=Some(non_locking_pol),
          actions=[
            @ontology.bind_action(
              "act_ord_nl",
              t_ord_bump,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ],
        ),
      ],
    ),
  ])
  // Non-locking `IsLive` + `Has` => 0 SCC gates (`N-04`, `R-03`)!
  assert_eq(
    plan_non_locking.interaction("ord_with_nonlock_pol").unwrap().required_scc_gates.length(),
    0,
  )

  let locking_pol = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="b06p_subj",
        row_id_expr=@ontology.Expr::CallerId,
        col="active",
      ),
      @ontology.Expr::LitBool(true),
    ),
  )
  let plan_locking = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "b06p_pol_lock",
      entities=[
        asubj.build_spec(derived=[
          asubj.define_derived(
            s_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_ord",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("subj_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
        ]),
        aord.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "ord_with_lock_pol",
          reverify_caller_in_tx=true,
          caller_policy=Some(locking_pol),
          actions=[
            @ontology.bind_action(
              "act_ord_lk",
              t_ord_bump,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("ord_plain", actions=[
          @ontology.bind_action(
            "act_ord_pl",
            t_ord_bump,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
          ),
        ]),
      ],
    ),
  ])
  let g_lk = plan_locking.interaction("ord_with_lock_pol").unwrap().required_scc_gates
  let g_pl = plan_locking.interaction("ord_plain").unwrap().required_scc_gates
  assert_eq(g_lk.length(), 1)
  assert_eq(g_pl.length(), 1)
  assert_eq(g_lk[0], g_pl[0])

  // 4. N-04: Synthetic `TimerDecl` cross-layer IVM inversion creates shared SCC gate!
  let (at_z, et_z, (tz_cnt, tz_sum)) = @ontology.define_entity(
    PlanB06Z::Witness,
    "b06p_tz",
    fn(m) { (m.derived_int("exp_cnt"), m.derived_int("step_sum")) },
  )
  let (at_a, et_a, (_ta_z, _ta_created, _ta_due, ta_st)) = @ontology.define_entity(
    PlanB06A::Witness,
    "b06p_ta",
    fn(m) {
      (
        m.fact_ref(et_z, "z_id"),
        m.fact_int("created_at_ms"),
        m.registered_int("due_at_ms", nullable=true),
        m.state_col("state", states=["armed", "expired"], initial_states=[
          "armed",
        ]),
      )
    },
  )
  let (at_y, _et_y, (_ty_a, _ty_z, ty_val)) = @ontology.define_entity(
    PlanB06Y::Witness,
    "b06p_ty",
    fn(m) {
      (
        m.fact_ref(et_a, "a_id"),
        m.fact_ref(et_z, "z_id"),
        m.registered_int("val"),
      )
    },
  )
  let t_ta_exp = at_a.export_transition(
    "t_ta_exp",
    from_states=Some(["armed"]),
    body=@ontology.patch_stmt([@ontology.patch_state(at_a, ta_st, "expired")]),
  )
  let t_ty_bump = at_y.export_transition(
    "t_ty_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(at_y, ty_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan_timer = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "b06p_timer",
      entities=[
        at_z.build_spec(derived=[
          at_z.define_derived(
            tz_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_ta",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("z_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(ta_st),
                  @ontology.Expr::LitString("expired"),
                ),
              ),
            ),
          ),
          at_z.define_derived(
            tz_sum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="b06p_ty",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("z_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(ty_val)),
              filter=None,
            ),
          ),
        ]),
        at_a.build_spec(),
        at_y.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("bump_ty", actions=[
          @ontology.bind_action(
            "act_bump_ty",
            t_ty_bump,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="y1"),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_ta_to_ty",
          et_a,
          cause_state="expired",
          t_ty_bump,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="a_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_exp_ta",
          host=et_a,
          due_at_col="due_at_ms",
          transition=t_ta_exp,
          active_states=["armed"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="created_at_ms",
            delay_ms=1000L,
          ),
        ),
      ],
    ),
  ])
  let g_tm = plan_timer.timer_interaction_plan("tm_exp_ta").unwrap().required_scc_gates
  let g_ty = plan_timer.interaction("bump_ty").unwrap().required_scc_gates
  assert_eq(g_tm.length(), 1)
  assert_eq(g_ty.length(), 1)
  assert_eq(g_tm[0], g_ty[0])
}

///|
priv enum PlanC4P {
  Witness
}

///|
priv enum PlanC4A {
  Witness
}

///|
priv enum PlanC4H {
  Witness
}

///|
priv enum PlanC4B {
  Witness
}

///|
priv enum PlanC4KpS1 {
  Witness
}

///|
priv enum PlanC4KpS2 {
  Witness
}

///|
priv enum PlanC4KpH {
  Witness
}

///|
test "plan: DEF-C4-01 Mode D backward derived source lock footprint in G_tbl & required_scc_gates (Extremum, SameRowScalar, KP extra_sources, Timer host pre-lock) vs acyclic zero false-positive (R-03)" {
  // 1. Cross-layer IVM -> Mode D backward Extremum (via SameRowScalar!) creates shared {c4p_p, c4p_b} SCC gate,
  //    AND Step 1c `caller_policy` locking `c4p_p` -> Mode D backward Extremum shares that gate,
  //    AND TimerDecl host pre-lock `c4p_h -> c4p_b` creates shared SCC gate!
  let (ap, ep, (p_acnt, p_bsum, _p_act)) = @ontology.define_entity(
    PlanC4P::Witness,
    "c4p_p",
    fn(m) {
      (
        m.derived_int("a_cnt"),
        m.derived_int("b_sum"),
        m.registered_bool("active"),
      )
    },
  )
  let (aa, ea, (_a_p, a_st)) = @ontology.define_entity(
    PlanC4A::Witness,
    "c4p_a",
    fn(m) {
      (
        m.fact_ref(ep, "p_id"),
        m.state_col("state", states=["open", "closed"], initial_states=["open"]),
      )
    },
  )
  let (ah, eh, (_h_a, h_bmax, h_sc, h_seen, _h_cr, _h_due, h_st)) = @ontology.define_entity(
    PlanC4H::Witness,
    "c4p_h",
    fn(m) {
      (
        m.fact_ref(ea, "a_id"),
        m.derived_int("b_max", nullable=true),
        m.derived_int("sc_max", nullable=true),
        m.registered_int("seen"),
        m.fact_int("created_at_ms"),
        m.registered_int("due_at_ms", nullable=true),
        m.state_col("state", states=["armed", "done"], initial_states=["armed"]),
      )
    },
  )
  let (ab, _eb, (_b_h, _b_p, b_val)) = @ontology.define_entity(
    PlanC4B::Witness,
    "c4p_b",
    fn(m) {
      (m.fact_ref(eh, "h_id"), m.fact_ref(ep, "p_id"), m.registered_int("val"))
    },
  )
  let t_a_close = aa.export_transition(
    "t_a_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(aa, a_st, "closed")]),
  )
  // Reads `h_sc` (`SameRowScalar(h_bmax + 1)`), transitively pulling `Extremum` source `c4p_b`!
  let t_h_snap = ah.export_transition(
    "t_h_snap",
    from_states=Some(["armed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        ah,
        h_seen,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Coalesce,
          @ontology.field_expr(h_sc),
          @ontology.Expr::LitInt(0L),
        ),
      ),
      @ontology.patch_state(ah, h_st, "done"),
    ]),
  )
  let t_b_bump = ab.export_transition(
    "t_b_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(ab, b_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let pol_p = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="c4p_p",
        row_id_expr=@ontology.Expr::Param("p_id"),
        col="active",
      ),
      @ontology.Expr::LitBool(true),
    ),
  )
  let plan_c4 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_plan_c4",
      entities=[
        ap.build_spec(derived=[
          ap.define_derived(
            p_acnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="c4p_a",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("p_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(a_st),
                  @ontology.Expr::LitString("closed"),
                ),
              ),
            ),
          ),
          ap.define_derived(
            p_bsum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="c4p_b",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("p_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(b_val)),
              filter=None,
            ),
          ),
        ]),
        aa.build_spec(),
        ah.build_spec(derived=[
          ah.define_derived(
            h_bmax,
            @ontology.DerivedDef::Extremum(
              source_entity="c4p_b",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("h_id"),
              ]),
              kind=@ontology.ExtremumKind::Latest,
              order_col="val",
              value_col="val",
              filter=None,
            ),
          ),
          ah.define_derived(
            h_sc,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(h_bmax),
                @ontology.Expr::LitInt(1L),
              ),
            ),
          ),
        ]),
        ab.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("close_a", actions=[
          @ontology.bind_action(
            "act_ca",
            t_a_close,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
        ]),
        @ontology.InteractionDecl::new(
          "check_h_via_p",
          params=[
            {
              name: "p_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_p),
          actions=[
            @ontology.bind_action(
              "act_chp",
              t_h_snap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("bump_b", actions=[
          @ontology.bind_action(
            "act_bb",
            t_b_bump,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_a_to_h",
          ea,
          cause_state="closed",
          t_h_snap,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="a_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_h_snap",
          host=eh,
          due_at_col="due_at_ms",
          transition=t_h_snap,
          active_states=["armed"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="created_at_ms",
            delay_ms=1000L,
          ),
        ),
      ],
    ),
  ])
  let g_close = plan_c4.interaction("close_a").unwrap().required_scc_gates
  let g_chk = plan_c4.interaction("check_h_via_p").unwrap().required_scc_gates
  let g_bump = plan_c4.interaction("bump_b").unwrap().required_scc_gates
  let g_tm = plan_c4.timer_interaction_plan("tm_h_snap").unwrap().required_scc_gates
  assert_eq(g_close.length(), 1)
  assert_eq(g_chk.length(), 1)
  assert_eq(g_bump.length(), 1)
  assert_eq(g_tm.length(), 1)
  assert_eq(g_close[0], g_bump[0])
  assert_eq(g_chk[0], g_bump[0])
  assert_eq(g_tm[0], g_bump[0])

  // 2. Acyclic single-layer KP with sibling `extra_sources` (NO reverse cycle): ZERO false-positive SCC (`R-03`)!
  let (as1, _es1, (_s1k, s1v)) = @ontology.define_entity(
    PlanC4KpS1::Witness,
    "c4p_kps1",
    fn(m) { (m.fact_string("k"), m.registered_int("v1")) },
  )
  let (as2, _es2, (_s2k, s2v)) = @ontology.define_entity(
    PlanC4KpS2::Witness,
    "c4p_kps2",
    fn(m) { (m.fact_string("k"), m.registered_int("v2")) },
  )
  let (akh, _ekh, (_khk, kh_tot)) = @ontology.define_entity(
    PlanC4KpH::Witness,
    "c4p_kph",
    fn(m) { (m.fact_string("k"), m.derived_int("tot")) },
  )
  let t_s1 = as1.export_transition(
    "t_s1",
    body=@ontology.patch_stmt([
      @ontology.patch_add(as1, s1v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan_kp_acyclic = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_plan_c4_kp_acyclic",
      entities=[
        as1.build_spec(),
        as2.build_spec(),
        akh.build_spec(
          uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c4p_kph_k",
              cols=ReadOnlyArray::from_array(["k"]),
            ),
          ],
          derived=[
            akh.define_derived(
              kh_tot,
              @ontology.DerivedDef::keyed_projection(
                source_entity="c4p_kps1",
                key_cols=ReadOnlyArray::from_array(["k"]),
                value_expr=@ontology.field_expr(s1v),
                reducer=Some(
                  @ontology.ProjectionReducer::Sum(@ontology.field_expr(s1v)),
                ),
                extra_sources=ReadOnlyArray::from_array([
                  @ontology.KeyedProjectionSource::new(
                    source_entity="c4p_kps2",
                    key_cols=ReadOnlyArray::from_array(["k"]),
                    value_expr=@ontology.field_expr(s2v),
                    reducer=Some(
                      @ontology.ProjectionReducer::Sum(
                        @ontology.field_expr(s2v),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new("upd_s1_only", actions=[
          @ontology.bind_action(
            "act_s1",
            t_s1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
          ),
        ]),
      ],
    ),
  ])
  assert_eq(
    plan_kp_acyclic.interaction("upd_s1_only").unwrap().required_scc_gates.length(),
    0,
  )
}

///|
priv enum C5PKpQ1 {
  Witness
}

///|
priv enum C5PKpQ2 {
  Witness
}

///|
priv enum C5PKpS1 {
  Witness
}

///|
priv enum C5PKpS2 {
  Witness
}

///|
priv enum C5PKpHost {
  Witness
}

///|
priv enum C5PKpCaller {
  Witness
}

///|
test "def_c5_01: CompiledLayerPlan.lock_footprint exposes F_k and closes KeyedProjection source derived columns" {
  // KP_Host derives from S1 (primary) and S2 (extra_source); S1 has Extremum on Q1, S2 has Lookup on Q2.
  // Reading KP_Host in Layer 0 MUST include Q1 and Q2 in CompiledLayerPlan.lock_footprint (D-03.4).
  let (as1, es1, (s1_k, s1_ext)) = @ontology.define_entity(
    C5PKpS1::Witness,
    "c5p_s1",
    fn(m) { (m.fact_string("k"), m.derived_int("ext_v", nullable=true)) },
  )
  let (aq1, _eq1, (q1_s1, q1_v)) = @ontology.define_entity(
    C5PKpQ1::Witness,
    "c5p_q1",
    fn(m) { (m.fact_ref(es1, "s1_id"), m.registered_int("v")) },
  )
  let (aq2, eq2, q2_v) = @ontology.define_entity(C5PKpQ2::Witness, "c5p_q2", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (as2, _es2, (s2_k, s2_q2, s2_lkp)) = @ontology.define_entity(
    C5PKpS2::Witness,
    "c5p_s2",
    fn(m) {
      (
        m.fact_string("k"),
        m.fact_ref(eq2, "q2_id"),
        m.derived_int("lkp_v", nullable=true),
      )
    },
  )
  let (akh, _ekh, (_kh_k, kh_tot)) = @ontology.define_entity(
    C5PKpHost::Witness,
    "c5p_kph",
    fn(m) { (m.fact_string("k"), m.derived_int("tot")) },
  )
  let (ac, _ec, c_out) = @ontology.define_entity(
    C5PKpCaller::Witness,
    "c5p_caller",
    fn(m) { m.registered_int("out") },
  )
  let _ = (q1_s1, q1_v, q2_v, s1_k, s2_k, s2_q2)
  let t_read_kp = ac.export_transition(
    "t_read_kp",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        ac,
        c_out,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Coalesce,
          @ontology.Expr::EntityCol(
            entity="c5p_kph",
            row_id_expr=@ontology.Expr::LitString("kp1"),
            col="tot",
          ),
          @ontology.Expr::LitInt(0L),
        ),
      ),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c5_kp_src_derived_fp",
      entities=[
        aq1.build_spec(),
        aq2.build_spec(),
        as1.build_spec(derived=[
          as1.define_derived(
            s1_ext,
            @ontology.DerivedDef::Extremum(
              source_entity="c5p_q1",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("s1_id"),
              ]),
              kind=@ontology.ExtremumKind::Latest,
              order_col="v",
              value_col="v",
              filter=None,
            ),
          ),
        ]),
        as2.build_spec(derived=[
          as2.define_derived(
            s2_lkp,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("q2_id"),
              target_entity="c5p_q2",
              target_col="v",
            ),
          ),
        ]),
        akh.build_spec(
          uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c5p_kph_k",
              cols=ReadOnlyArray::from_array(["k"]),
            ),
          ],
          derived=[
            akh.define_derived(
              kh_tot,
              @ontology.DerivedDef::keyed_projection(
                source_entity="c5p_s1",
                key_cols=ReadOnlyArray::from_array(["k"]),
                value_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Coalesce,
                  @ontology.field_expr(s1_ext),
                  @ontology.Expr::LitInt(0L),
                ),
                reducer=Some(
                  @ontology.ProjectionReducer::Sum(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Coalesce,
                      @ontology.field_expr(s1_ext),
                      @ontology.Expr::LitInt(0L),
                    ),
                  ),
                ),
                extra_sources=ReadOnlyArray::from_array([
                  @ontology.KeyedProjectionSource::new(
                    source_entity="c5p_s2",
                    key_cols=ReadOnlyArray::from_array(["k"]),
                    value_expr=@ontology.Expr::Binary(
                      @ontology.BinaryOp::Coalesce,
                      @ontology.field_expr(s2_lkp),
                      @ontology.Expr::LitInt(0L),
                    ),
                    reducer=Some(
                      @ontology.ProjectionReducer::Sum(
                        @ontology.Expr::Binary(
                          @ontology.BinaryOp::Coalesce,
                          @ontology.field_expr(s2_lkp),
                          @ontology.Expr::LitInt(0L),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
        ac.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("read_kp", actions=[
          @ontology.bind_action(
            "act_read_kp",
            t_read_kp,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
    ),
  ])
  let lp0 = plan.interaction("read_kp").unwrap().layers[0]
  let fp_set : Map[String, Bool] = Map([])
  for e in lp0.lock_footprint {
    fp_set[e] = true
  }
  assert_true(fp_set.contains("c5p_caller"))
  assert_true(fp_set.contains("c5p_kph"))
  assert_true(fp_set.contains("c5p_s1"))
  assert_true(fp_set.contains("c5p_s2"))
  assert_true(fp_set.contains("c5p_q1"))
  assert_true(fp_set.contains("c5p_q2"))
}
