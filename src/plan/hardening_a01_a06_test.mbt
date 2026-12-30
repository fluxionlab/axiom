///|
/// Regression test suite for M-01 / S1.1 (`A-01..A-06`):
/// Static compiler soundness across all `@ontology` AST constructors.

///|
priv enum HA1 {
  W
}

///|
priv enum HA2 {
  W
}

///|
priv enum HA3 {
  W
}

///|
priv enum HA4 {
  W
}

///|
priv enum HA5 {
  W
}

///|
priv enum HA6 {
  W
}

///|
fn a_compile_err(mods : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "hardening_a01: SCC common-root potential tracks parent_ref_col and rejects cross-column alternating SCC" {
  // 1) Cross-column alternating SCC:
  //    Child -> Parent via MatchUpFk(fk_col="p_ref", parent_ref_col="code")
  //    Parent -> Child via MatchByColEq(target_col="p_ref", scalar=CausePkScalar) (which matches Parent.id != Parent.code!)
  //    Must be rejected statically (MultiParentFkBranchInScc or PotentialInvarianceViolated).
  let (p_auth, p_ent, (p_code, p_state)) = @ontology.define_entity(
    HA1::W,
    "A01Parent",
    fn(m) {
      (
        m.fact_string("code"),
        m.state_col("state", states=["p0", "p1", "p2"], initial_states=["p0"]),
      )
    },
  )
  let (c_auth, c_ent, (c_pref, c_state)) = @ontology.define_entity(
    HA2::W,
    "A01Child",
    fn(m) {
      (
        m.fact_ref(p_ent, "p_ref", parent_ref_col="code"),
        m.state_col("state", states=["c0", "c1", "c2"], initial_states=["c0"]),
      )
    },
  )
  let _ = p_code
  let _ = c_pref

  let p_to_p1 = p_auth.export_transition(
    "p_to_p1",
    from_states=Some(["p0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_state, "p1")]),
  )
  let c_to_c1 = c_auth.export_transition(
    "c_to_c1",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_state, "c1")]),
  )
  let p_to_p2 = p_auth.export_transition(
    "p_to_p2",
    from_states=Some(["p1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_state, "p2")]),
  )
  let c_to_c2 = c_auth.export_transition(
    "c_to_c2",
    from_states=Some(["c1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c_auth, c_state, "c2")]),
  )

  let bad_mod = @ontology.SchemaModule::new(
    "a01_bad",
    entities=[
      p_auth.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_p_code",
          cols=ReadOnlyArray::from_array(["code"]),
        ),
      ]),
      c_auth.build_spec(),
    ],
    cascade_rules=[
      // Child c1 -> Parent p1 via MatchUpFk(p_ref -> code)
      @ontology.bind_transition_on_enter(
        "c1_to_p1",
        c_ent,
        cause_state="c1",
        p_to_p1,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_ref",
          parent_ref_col="code",
        ),
        binding_ordinal=1,
      ),
      // Parent p1 -> Child c2 via MatchByColEq(p_ref = cause.id) -- DIFFERENT parent col ("id" vs "code")!
      @ontology.bind_transition_on_enter(
        "p1_to_c2",
        p_ent,
        cause_state="p1",
        c_to_c2,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_ref",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=2,
      ),
      // Child c2 -> Parent p2 via MatchUpFk(p_ref -> code)
      @ontology.bind_transition_on_enter(
        "c2_to_p2",
        c_ent,
        cause_state="c2",
        p_to_p2,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_ref",
          parent_ref_col="code",
        ),
        binding_ordinal=3,
      ),
      // Parent p2 -> Child c1 via MatchByColEq(p_ref = cause.id) (closes SCC!)
      @ontology.bind_transition_on_enter(
        "p2_to_c1",
        p_ent,
        cause_state="p2",
        c_to_c1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_ref",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=4,
      ),
    ],
  )
  match a_compile_err([bad_mod]) {
    Some(@plan.PlanError::MultiParentFkBranchInScc(entity="A01Child"))
    | Some(@plan.PlanError::PotentialInvarianceViolated(..)) => ()
    _ =>
      fail(
        "A-01: expected MultiParentFkBranchInScc or PotentialInvarianceViolated for cross-col SCC",
      )
  }

  // 2) Same child fk_col referencing TWO distinct parent_ref_cols ("code1" vs "code2") in the same SCC
  let (p2_auth, p2_ent, (_c1, _c2, p2_st)) = @ontology.define_entity(
    HA3::W,
    "A01Parent2",
    fn(m) {
      (
        m.fact_string("code1"),
        m.fact_string("code2"),
        m.state_col("state", states=["p0", "p1", "p2"], initial_states=["p0"]),
      )
    },
  )
  let (c2_auth, c2_ent, (_fk, c2_st)) = @ontology.define_entity(
    HA4::W,
    "A01Child2",
    fn(m) {
      (
        m.fact_string("p_ref"),
        m.state_col("state", states=["c0", "c1", "c2"], initial_states=["c0"]),
      )
    },
  )
  let p2_t1 = p2_auth.export_transition(
    "p2_t1",
    from_states=Some(["p0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p2_auth, p2_st, "p1")]),
  )
  let p2_t2 = p2_auth.export_transition(
    "p2_t2",
    from_states=Some(["p1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(p2_auth, p2_st, "p2")]),
  )
  let c2_t1 = c2_auth.export_transition(
    "c2_t1",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c2_auth, c2_st, "c1")]),
  )
  let c2_t2 = c2_auth.export_transition(
    "c2_t2",
    from_states=Some(["c1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c2_auth, c2_st, "c2")]),
  )
  let bad_mod2 = @ontology.SchemaModule::new(
    "a01_bad_dual_ref",
    entities=[
      p2_auth.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_code1",
          cols=ReadOnlyArray::from_array(["code1"]),
        ),
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_code2",
          cols=ReadOnlyArray::from_array(["code2"]),
        ),
      ]),
      c2_auth.build_spec(),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r1",
        c2_ent,
        cause_state="c1",
        p2_t1,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_ref",
          parent_ref_col="code1",
        ),
        binding_ordinal=1,
      ),
      @ontology.bind_transition_on_enter(
        "r2",
        p2_ent,
        cause_state="p1",
        c2_t2,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_ref",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=2,
      ),
      @ontology.bind_transition_on_enter(
        "r3",
        c2_ent,
        cause_state="c2",
        p2_t2,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_ref",
          parent_ref_col="code2",
        ),
        binding_ordinal=3,
      ),
      @ontology.bind_transition_on_enter(
        "r4",
        p2_ent,
        cause_state="p2",
        c2_t1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_ref",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=4,
      ),
    ],
  )
  match a_compile_err([bad_mod2]) {
    Some(@plan.PlanError::MultiParentFkBranchInScc(entity="A01Child2"))
    | Some(@plan.PlanError::PotentialInvarianceViolated(..)) => ()
    _ => fail("A-01: expected rejection for dual parent_ref_col SCC")
  }

  // 3) Positive control: matching parent_ref_col="id" on both MatchUpFk and CausePkScalar still compiles cleanly!
  let (gp_auth, gp_ent, gp_st) = @ontology.define_entity(
    HA5::W,
    "A01GoodParent",
    fn(m) {
      m.state_col("state", states=["p0", "p1", "p2"], initial_states=["p0"])
    },
  )
  let (gc_auth, gc_ent, (_gfk, gc_st)) = @ontology.define_entity(
    HA6::W,
    "A01GoodChild",
    fn(m) {
      (
        m.fact_ref(gp_ent, "p_id"),
        m.state_col("state", states=["c0", "c1", "c2"], initial_states=["c0"]),
      )
    },
  )
  let gp_t1 = gp_auth.export_transition(
    "gp_t1",
    from_states=Some(["p0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(gp_auth, gp_st, "p1")]),
  )
  let gp_t2 = gp_auth.export_transition(
    "gp_t2",
    from_states=Some(["p1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(gp_auth, gp_st, "p2")]),
  )
  let gc_t1 = gc_auth.export_transition(
    "gc_t1",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(gc_auth, gc_st, "c1")]),
  )
  let gc_t2 = gc_auth.export_transition(
    "gc_t2",
    from_states=Some(["c1"]),
    body=@ontology.patch_stmt([@ontology.patch_state(gc_auth, gc_st, "c2")]),
  )
  let good_mod = @ontology.SchemaModule::new(
    "a01_good",
    entities=[gp_auth.build_spec(), gc_auth.build_spec()],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "g1",
        gc_ent,
        cause_state="c1",
        gp_t1,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_id",
          parent_ref_col="id",
        ),
        binding_ordinal=1,
      ),
      @ontology.bind_transition_on_enter(
        "g2",
        gp_ent,
        cause_state="p1",
        gc_t2,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=2,
      ),
      @ontology.bind_transition_on_enter(
        "g3",
        gc_ent,
        cause_state="c2",
        gp_t2,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_id",
          parent_ref_col="id",
        ),
        binding_ordinal=3,
      ),
      @ontology.bind_transition_on_enter(
        "g4",
        gp_ent,
        cause_state="p2",
        gc_t1,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="p_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=4,
      ),
    ],
  )
  match a_compile_err([good_mod]) {
    None => ()
    Some(_) => fail("A-01 positive control failed unexpectedly")
  }
}

///|
test "hardening_a02: non-monotonic mixed_fold_set_entities in subset cascade layer is not skipped and keeps exact layer_index" {
  // Layer 0 emits N1:"a1", N2:"b1", N3:"c1", D:"d1".
  // Layer 1 (active = {N1:a1, N2:b1, N3:c1, D:d1}):
  //   - r1, r1b (on N1:a1) write T.x (fold collision)
  //   - r_bridge (on N2:b1) writes T.x and T.y (bridges all 4 into ONE fold group => mixed_fold_set_entities = [])
  //   - r_set (on N3:c1) writes T.y
  //   - r_reemit_n1 (on D:d1) -> N1:"a1"; r_reemit_n3 (on D:d1) -> N3:"c1"
  // Layer 2 (active = {N1:a1, N3:c1}, STRICT SUBSET of Layer 1!):
  //   - r1, r1b collide on T.x (fold_entities = ["A02T"])
  //   - r_set writes T.y alone without r_bridge (set_entities = ["A02T"])
  //   - Therefore Layer 2 MUST exist with layer_index == 2 AND mixed_fold_set_entities == ["A02T"]!
  let (n1_auth, n1_ent, n1_st) = @ontology.define_entity(HA1::W, "A02N1", fn(
    m,
  ) {
    m.state_col("state", states=["a0", "a1"], initial_states=["a0"])
  })
  let (n2_auth, n2_ent, n2_st) = @ontology.define_entity(HA2::W, "A02N2", fn(
    m,
  ) {
    m.state_col("state", states=["b0", "b1"], initial_states=["b0"])
  })
  let (n3_auth, n3_ent, n3_st) = @ontology.define_entity(HA3::W, "A02N3", fn(
    m,
  ) {
    m.state_col("state", states=["c0", "c1"], initial_states=["c0"])
  })
  let (d_auth, d_ent, d_st) = @ontology.define_entity(HA4::W, "A02D", fn(m) {
    m.state_col("state", states=["d0", "d1"], initial_states=["d0"])
  })
  let (t_auth, _t_ent, (t_x, t_y)) = @ontology.define_entity(HA5::W, "A02T", fn(
    m,
  ) {
    (m.registered_int("x"), m.registered_int("y"))
  })

  let tr_n1 = n1_auth.export_transition(
    "tr_n1",
    from_states=Some(["a0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n1_auth, n1_st, "a1")]),
  )
  let tr_n2 = n2_auth.export_transition(
    "tr_n2",
    from_states=Some(["b0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n2_auth, n2_st, "b1")]),
  )
  let tr_n3 = n3_auth.export_transition(
    "tr_n3",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n3_auth, n3_st, "c1")]),
  )
  let tr_d = d_auth.export_transition(
    "tr_d",
    from_states=Some(["d0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "d1")]),
  )
  let tr_x1 = t_auth.export_transition(
    "tr_x1",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_x2 = t_auth.export_transition(
    "tr_x2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(2L)),
    ]),
  )
  let tr_bridge = t_auth.export_transition(
    "tr_bridge",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(3L)),
      @ontology.patch_set(t_auth, t_y, @ontology.Expr::LitInt(30L)),
    ]),
  )
  let tr_y = t_auth.export_transition(
    "tr_y",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_y, @ontology.Expr::LitInt(40L)),
    ]),
  )

  let m = @ontology.SchemaModule::new(
    "a02_mod",
    entities=[
      n1_auth.build_spec(),
      n2_auth.build_spec(),
      n3_auth.build_spec(),
      d_auth.build_spec(),
      t_auth.build_spec(),
    ],
    interactions=[
      @ontology.InteractionDecl::new("go", actions=[
        @ontology.bind_action(
          "a_n1",
          tr_n1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n1_a"),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_n2",
          tr_n2,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n2_a"),
          binding_ordinal=2,
        ),
        @ontology.bind_action(
          "a_n3",
          tr_n3,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n3_a"),
          binding_ordinal=3,
        ),
        @ontology.bind_action(
          "a_d",
          tr_d,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="d_a"),
          binding_ordinal=4,
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_x1",
        n1_ent,
        cause_state="a1",
        tr_x1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
      @ontology.bind_transition_on_enter(
        "r_x2",
        n1_ent,
        cause_state="a1",
        tr_x2,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(2L)),
        binding_ordinal=2,
      ),
      @ontology.bind_transition_on_enter(
        "r_bridge",
        n2_ent,
        cause_state="b1",
        tr_bridge,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(3L)),
        binding_ordinal=3,
      ),
      @ontology.bind_transition_on_enter(
        "r_y",
        n3_ent,
        cause_state="c1",
        tr_y,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(4L)),
        binding_ordinal=4,
      ),
      @ontology.bind_transition_on_enter(
        "r_reemit_n1",
        d_ent,
        cause_state="d1",
        tr_n1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="n1_b"),
        binding_ordinal=5,
      ),
      @ontology.bind_transition_on_enter(
        "r_reemit_n3",
        d_ent,
        cause_state="d1",
        tr_n3,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="n3_b"),
        binding_ordinal=6,
      ),
    ],
  )
  let plan = @plan.compile_modules([m])
  let ip = plan.interaction("go").unwrap()
  // Layer 0, Layer 1 (full fold on A02T), Layer 2 (mixed fold+set on A02T)
  let mut found_l1 = false
  let mut found_l2_mixed = false
  for lp in ip.layers {
    if lp.layer_index == 1 {
      found_l1 = true
      assert_eq(lp.mixed_fold_set_entities.length(), 0)
    }
    if lp.layer_index == 2 {
      for e in lp.mixed_fold_set_entities {
        if e == "A02T" {
          found_l2_mixed = true
        }
      }
    }
  }
  assert_true(found_l1)
  assert_true(found_l2_mixed)
}

///|
test "hardening_a03: MatchBorn and MatchKeyOrBorn include implicit id and omitted nullable base cols in f_sets" {
  // Case 1: Batch MatchBorn on Item with KeyedProjection(key_cols=["id"]) on Summary,
  // and birth body reads Summary.cnt via EntityCol -> must require Order!
  let (item_auth, _item_ent, _item_tag) = @ontology.define_entity(
    HA1::W,
    "A03Item",
    fn(m) { m.fact_string("tag") },
  )
  let (sum_auth, _sum_ent, sum_cnt) = @ontology.define_entity(
    HA2::W,
    "A03Summary",
    fn(m) { m.derived_int("cnt") },
  )
  let kp_def = sum_auth.define_derived(
    sum_cnt,
    @ontology.DerivedDef::keyed_projection(
      source_entity="A03Item",
      key_cols=ReadOnlyArray::from_array(["id"]),
      value_expr=@ontology.Expr::LitInt(1L),
      reducer=Some(@ontology.ProjectionReducer::Count),
    ),
  )
  let b_item = item_auth.export_birth(
    "b_item",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        item_auth,
        _item_tag,
        @ontology.Expr::IfElse(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::EntityCol(
              entity="A03Summary",
              row_id_expr=@ontology.Expr::LitString("k1"),
              col="cnt",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          then_expr=@ontology.Expr::LitString("after"),
          else_expr=@ontology.Expr::LitString("first"),
        ),
      ),
    ]),
  )
  let m1 = @ontology.SchemaModule::new(
    "a03_id",
    entities=[item_auth.build_spec(), sum_auth.build_spec(derived=[kp_def])],
    interactions=[
      @ontology.InteractionDecl::new("batch_born_id", actions=[
        @ontology.bind_birth_action(
          "born_item",
          b_item,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  match a_compile_err([m1]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "A-03 Case 1: expected CompileNeedsOrder for batch MatchBorn pushing KP on (A03Item, id)",
      )
  }

  // Case 2: Batch MatchBorn omitting nullable base column `note` (implicitly NULL),
  // where a GroupAggregate on Parent depends on `note`, and birth reads Parent.null_cnt -> must require Order!
  let (par_auth, par_ent, par_cnt) = @ontology.define_entity(
    HA3::W,
    "A03Parent",
    fn(m) { m.derived_int("null_cnt") },
  )
  let (ch_auth, _ch_ent, (ch_pid, ch_note, ch_seen)) = @ontology.define_entity(
    HA4::W,
    "A03Child",
    fn(m) {
      (
        m.fact_ref(par_ent, "p_id"),
        m.registered_string("note", nullable=true),
        m.fact_int("seen_cnt"),
      )
    },
  )
  let _ = ch_note
  let d_par = par_auth.define_derived(
    par_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="A03Child",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("p_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::IsNull,
          @ontology.Expr::TargetCol(entity="A03Child", col="note"),
        ),
      ),
    ),
  )
  // Birth sets ONLY `seen_cnt` (omits `note` which becomes NULL, and `p_id` is nullable? Wait: use nullable `p_id` or test omitted `note` with `SameRowScalar` / `KeyedProjection`!).
  // Even cleaner: use a SameRowScalar / GroupAggregate with nullable `p_id` omitted -> `note` is omitted, `p_id` is set?
  // Wait: if `p_id` IS set, `p_id` is in `w_cols` and ALREADY pushes `par_cnt`!
  // To isolate the omitted nullable base column `note` specifically, use `KeyedProjection` keyed on `id` whose filter/value reads `note`, OR `Lookup` / `GroupAggregate` where `p_id` is NOT written (nullable FK `p_id` omitted? No, NULL FK doesn't match a parent; instead `SameRowScalar` on `A03Child` isn't cross-row).
  // Wait: `GroupAggregate` with `group_by_fks=[FkPair("p_id")]`: if `p_id` is set, `p_id` already triggers `closure_map[(A03Child, "p_id")]`.
  // What triggers ONLY via an omitted nullable column and NOT via `w_cols` or `"id"`?
  // A `MatchBorn` that sets NO explicit columns (body = Skip) on `A03NoteRow` where `note` (nullable) is the ONLY column read by `KeyedProjection(source_entity="A03NoteRow", key_cols=["k"], value_expr=note)`? No, `k` is non-null.
  // What about `MatchKeyOrBorn` with `on_born=Skip, on_existing=Skip` (writes NO columns in `w_cols`/`fact_init_cols`)?
  // Two batch `MatchKeyOrBorn` with `on_born=Skip, on_existing=Skip` collide on `(target_ent, "id")` in `w_sets`!
  let _ = ch_pid
  let _ = ch_seen
  let _ = d_par
  let _ = par_auth
  let _ = ch_auth

  let (kob_auth, _kob_ent, _kob_note) = @ontology.define_entity(
    HA5::W,
    "A03Kob",
    fn(m) { m.registered_string("note", nullable=true) },
  )
  let b_kob = kob_auth.export_birth(
    "b_kob",
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Skip,
      on_existing=@ontology.TransitionStmt::Skip,
    ),
    is_key_or_born=true,
  )
  let m2 = @ontology.SchemaModule::new(
    "a03_kob_id",
    entities=[kob_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("batch_kob", actions=[
        @ontology.bind_birth_action(
          "act_kob",
          b_kob,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  match a_compile_err([m2]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "A-03 Case 2: expected CompileNeedsOrder for unordered batch MatchKeyOrBorn writing implicit id",
      )
  }

  // Case 3: MatchBorn with body=Skip omitting nullable base col `note` on entity with nullable `group_key`
  // Wait: Lookup or GroupAggregate with nullable `p_id` omitted -> `closure_map[(ent, "p_id")]` pushes `Host.cnt`!
  let (h_auth, h_ent, h_cnt) = @ontology.define_entity(HA6::W, "A03NullHost", fn(
    m,
  ) {
    m.derived_int("cnt")
  })
  let (c3_auth, _c3_ent, (c3_pid, c3_out)) = @ontology.define_entity(
    HA1::W,
    "A03NullChild",
    fn(m) {
      (m.registered_ref(h_ent, "p_id", nullable=true), m.fact_int("out_v"))
    },
  )
  let _ = c3_pid
  let d_h = h_auth.define_derived(
    h_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="A03NullChild",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("p_id")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  // Birth writes ONLY `out_v` (reads `A03NullHost.cnt`), omitting nullable `p_id`!
  // Neither `out_v` nor `"id"` is in `direct_deps(A03NullHost.cnt)` — ONLY nullable `p_id` is!
  let b_c3 = c3_auth.export_birth(
    "b_c3",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        c3_auth,
        c3_out,
        @ontology.Expr::EntityCol(
          entity="A03NullHost",
          row_id_expr=@ontology.Expr::LitString("h1"),
          col="cnt",
        ),
      ),
    ]),
  )
  let m3 = @ontology.SchemaModule::new(
    "a03_omitted_nullable",
    entities=[h_auth.build_spec(derived=[d_h]), c3_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("batch_omitted_null", actions=[
        @ontology.bind_birth_action(
          "act_c3",
          b_c3,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  match a_compile_err([m3]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "A-03 Case 3: expected CompileNeedsOrder for batch MatchBorn omitting nullable base col in closure_map",
      )
  }
}

///|
test "hardening_a04: derive_isolation_levels captures all 8 read/write overlap paths" {
  // 1) PolicyExpr::IsLiveEntity reads (subject_entity, "id") and (subject_entity, live_col)
  let (u_auth, _u_ent, (u_status, u_email)) = @ontology.define_entity(
    HA1::W,
    "A04User",
    fn(m) {
      (
        m.state_col("status", states=["active", "suspended"], initial_states=[
          "active",
        ]),
        m.registered_personal_string("email", subject_entity="A04User", subject_path=[
          "id",
        ]),
      )
    },
  )
  let _ = u_email
  let (doc_auth, _doc_ent, doc_v) = @ontology.define_entity(HA2::W, "A04Doc", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let u_suspend = u_auth.export_transition(
    "u_suspend",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(u_auth, u_status, "suspended"),
    ]),
  )
  let u_born = u_auth.export_birth(
    "u_born",
    body=@ontology.patch_stmt([
      @ontology.birth_state(u_auth, u_status, "active"),
      @ontology.birth_set(
        u_auth,
        u_email,
        @ontology.Expr::LitString("a@example.com"),
      ),
    ]),
  )
  let doc_touch = doc_auth.export_transition(
    "doc_touch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(doc_auth, doc_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let m1 = @ontology.SchemaModule::new(
    "a04_islive_entity",
    entities=[u_auth.build_spec(), doc_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new(
        "ser_check_live",
        caller_policy=Some(
          @ontology.policy_is_live_entity(
            subject_entity="A04User",
            subject_expr=@ontology.Expr::CallerId,
            live_col=Some("status"),
            live_states=["active"],
          ),
        ),
        actions=[
          @ontology.bind_action(
            "touch_doc",
            doc_touch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            binding_ordinal=1,
          ),
        ],
      ),
      @ontology.InteractionDecl::new("suspend_user", actions=[
        @ontology.bind_action(
          "do_suspend",
          u_suspend,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="u1"),
          binding_ordinal=1,
        ),
      ]),
      @ontology.InteractionDecl::new("create_user", actions=[
        @ontology.bind_birth_action(
          "do_create",
          u_born,
          id_expr=@ontology.Expr::Param("uid"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p1 = @plan.compile_modules([m1])
  // D-06 / D-07.2 / D-07.4 / D-08.5: IsLiveEntity connects all 3 into one conflict group with
  // Shared group gate + exclusive prelock on A04User(CallerId) with escalate_on_missing=true.
  let p1_live = p1.interaction("ser_check_live").unwrap()
  let p1_susp = p1.interaction("suspend_user").unwrap()
  let p1_born = p1.interaction("create_user").unwrap()
  assert_eq(p1_live.conflict_group_id, p1_susp.conflict_group_id)
  assert_eq(p1_live.conflict_group_id, p1_born.conflict_group_id)
  assert_eq(p1_susp.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(p1_born.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(p1_live.required_erasure_gates.length() >= 1)
  assert_true(
    p1_live.unified_prelocks
    .iter()
    .any(fn(pl) { pl.entity == "A04User" && pl.escalate_on_missing }),
  )
  match
    (p1_live.group_gate_mode, p1_susp.group_gate_mode, p1_born.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
      @plan.GroupGateMode::Shared(gate_id=g3),
    ) => {
      assert_eq(g1, g2)
      assert_eq(g2, g3)
    }
    _ => fail("expected Shared group gate across m1 conflict group")
  }

  // 2) PolicyExpr::IsLive(CallerId) reads (subject_entity, "id") -> upgrades MatchBorn on subject_entity
  let m2 = @ontology.SchemaModule::new(
    "a04_islive_caller",
    entities=[u_auth.build_spec(), doc_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new(
        "ser_islive",
        caller_policy=Some(
          @ontology.PolicyExpr::IsLive(
            subject_expr=@ontology.Expr::CallerId,
            is_caller_param_derived=false,
          ),
        ),
        actions=[
          @ontology.bind_action(
            "touch_doc",
            doc_touch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            binding_ordinal=1,
          ),
        ],
      ),
      @ontology.InteractionDecl::new("create_user2", actions=[
        @ontology.bind_birth_action(
          "do_create2",
          u_born,
          id_expr=@ontology.Expr::Param("uid"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p2 = @plan.compile_modules([m2])
  // D-06 / D-07.2 / D-08.5: IsLive(CallerId) connects `ser_islive` & `create_user2` into one
  // conflict group with Shared group gate + exclusive A04User prelock (escalate_on_missing=true).
  let p2_live = p2.interaction("ser_islive").unwrap()
  let p2_born = p2.interaction("create_user2").unwrap()
  assert_eq(p2_live.conflict_group_id, p2_born.conflict_group_id)
  assert_eq(p2_born.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(p2_live.required_erasure_gates.length() >= 1)
  assert_true(
    p2_live.unified_prelocks
    .iter()
    .any(fn(pl) { pl.entity == "A04User" && pl.escalate_on_missing }),
  )

  // 3) PolicyExpr::Has(entity, AllowAll) reads (entity, "id") -> upgrades MatchBorn on Permit
  let (perm_auth, _perm_ent, perm_k) = @ontology.define_entity(
    HA3::W,
    "A04Permit",
    fn(m) { m.fact_string("k") },
  )
  let perm_born = perm_auth.export_birth(
    "perm_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(perm_auth, perm_k, @ontology.Expr::LitString("ok")),
    ]),
  )
  let m3 = @ontology.SchemaModule::new(
    "a04_has_allowall",
    entities=[perm_auth.build_spec(), doc_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new(
        "ser_has",
        caller_policy=Some(
          @ontology.policy_has("A04Permit", @ontology.PolicyExpr::AllowAll),
        ),
        actions=[
          @ontology.bind_action(
            "touch_doc",
            doc_touch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            binding_ordinal=1,
          ),
        ],
      ),
      @ontology.InteractionDecl::new("create_permit", actions=[
        @ontology.bind_birth_action(
          "do_perm",
          perm_born,
          id_expr=@ontology.Expr::Param("pid"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p3 = @plan.compile_modules([m3])
  // D-06 / D-07.2 / D-08.5: uncovered Has(A04Permit, AllowAll) connects `ser_has` (Exclusive)
  // and `create_permit` (Shared) into the same conflict group with two-level group gate.
  let p3_has = p3.interaction("ser_has").unwrap()
  let p3_perm = p3.interaction("create_permit").unwrap()
  assert_eq(p3_has.conflict_group_id, p3_perm.conflict_group_id)
  assert_eq(p3_perm.isolation, @plan.IsolationLevel::ReadCommitted)
  match (p3_has.group_gate_mode, p3_perm.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail("expected Exclusive(g) for ser_has and Shared(g) for create_permit")
  }

  // 4) MatchBorn omitting nullable col `assignee` overlaps Serializable predicate reading `assignee`
  let (tkt_auth, _tkt_ent, (tkt_title, tkt_assignee)) = @ontology.define_entity(
    HA4::W,
    "A04Ticket",
    fn(m) {
      (m.fact_string("title"), m.registered_string("assignee", nullable=true))
    },
  )
  let tkt_born = tkt_auth.export_birth(
    "tkt_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(tkt_auth, tkt_title, @ontology.Expr::LitString("bug")),
    ]),
  )
  let tkt_claim = tkt_auth.export_transition(
    "tkt_claim",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        tkt_auth,
        tkt_assignee,
        @ontology.Expr::LitString("alice"),
      ),
    ]),
  )
  let m4 = @ontology.SchemaModule::new(
    "a04_omitted_null",
    entities=[tkt_auth.build_spec()],
    interactions=[
      // Serializable because MatchByColEq on non-id column ("title") + extra_filter on `assignee`!
      @ontology.InteractionDecl::new("ser_scan_unassigned", actions=[
        @ontology.bind_action(
          "claim_by_title",
          tkt_claim,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="title",
            scalar=@ontology.ScalarRef::ConstScalar("bug"),
            extra_filter=Some(
              @ontology.Expr::Unary(
                @ontology.UnaryOp::IsNull,
                @ontology.field_expr(tkt_assignee),
              ),
            ),
          ),
          binding_ordinal=1,
        ),
      ]),
      // MatchBorn writes ONLY `title`, omits nullable `assignee` (implicitly NULL)
      @ontology.InteractionDecl::new("create_ticket", actions=[
        @ontology.bind_birth_action(
          "do_tkt",
          tkt_born,
          id_expr=@ontology.Expr::Param("tid"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p4 = @plan.compile_modules([m4])
  // D-06 / D-07.2 / D-08.5: MatchBorn omitted nullable `assignee` connects `create_ticket` (Shared)
  // and `ser_scan_unassigned` (Exclusive) into the same conflict group with two-level group gate.
  let p4_scan = p4.interaction("ser_scan_unassigned").unwrap()
  let p4_tkt = p4.interaction("create_ticket").unwrap()
  assert_eq(p4_scan.conflict_group_id, p4_tkt.conflict_group_id)
  assert_eq(p4_tkt.isolation, @plan.IsolationLevel::ReadCommitted)
  match (p4_scan.group_gate_mode, p4_tkt.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail(
        "expected Exclusive(g) for ser_scan_unassigned and Shared(g) for create_ticket",
      )
  }

  // 5) MatchUpFk(parent_ref_col="code") reads (Parent, "code") and (Parent, "id")
  let (par_auth, _par_ent, (par_code, par_flag)) = @ontology.define_entity(
    HA5::W,
    "A04Par",
    fn(m) { (m.fact_string("code"), m.registered_int("flag")) },
  )
  let (ev_auth, ev_ent, (ev_pcode, ev_st)) = @ontology.define_entity(
    HA6::W,
    "A04Ev",
    fn(m) {
      (
        m.fact_string("p_code"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
      )
    },
  )
  let _ = ev_pcode
  let par_born = par_auth.export_birth(
    "par_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(par_auth, par_code, @ontology.Expr::Param("c")),
    ]),
  )
  let par_bump = par_auth.export_transition(
    "par_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_set(par_auth, par_flag, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let ev_go = ev_auth.export_transition(
    "ev_go",
    from_states=Some(["s0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(ev_auth, ev_st, "s1")]),
  )
  let m5 = @ontology.SchemaModule::new(
    "a04_match_up_fk",
    entities=[
      par_auth.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_par_code",
          cols=ReadOnlyArray::from_array(["code"]),
        ),
      ]),
      ev_auth.build_spec(),
    ],
    interactions=[
      @ontology.InteractionDecl::new("fire_ev", actions=[
        @ontology.bind_action(
          "do_ev",
          ev_go,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          binding_ordinal=1,
        ),
      ]),
      @ontology.InteractionDecl::new("create_par", actions=[
        @ontology.bind_birth_action(
          "do_par",
          par_born,
          id_expr=@ontology.Expr::Param("pid"),
          binding_ordinal=1,
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "ev_to_par",
        ev_ent,
        cause_state="s1",
        par_bump,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="p_code",
          parent_ref_col="code",
        ),
        binding_ordinal=1,
      ),
    ],
  )
  let p5 = @plan.compile_modules([m5])
  // D-06 / D-07.2 / D-08.5: MatchUpFk(parent_ref_col="code") connects `fire_ev` (Exclusive)
  // and `create_par` (Shared) into the same conflict group with two-level group gate.
  let p5_ev = p5.interaction("fire_ev").unwrap()
  let p5_par = p5.interaction("create_par").unwrap()
  assert_eq(p5_ev.conflict_group_id, p5_par.conflict_group_id)
  assert_eq(p5_par.isolation, @plan.IsolationLevel::ReadCommitted)
  match (p5_ev.group_gate_mode, p5_par.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ => fail("expected Exclusive(g) for fire_ev and Shared(g) for create_par")
  }

  // 6 & 7 & 8) MatchConst reading ("id"), Expr::TargetPk reading ("id"), OutcomeSpec::Projected reading projected col
  let (box_auth, _box_ent, (box_a, box_b)) = @ontology.define_entity(
    HA1::W,
    "A04Box",
    fn(m) { (m.registered_int("a"), m.registered_int("b")) },
  )
  let box_born = box_auth.export_birth(
    "box_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(box_auth, box_a, @ontology.Expr::LitInt(0L)),
    ]),
  )
  let box_set_a = box_auth.export_transition(
    "box_set_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(box_auth, box_a, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let box_set_b = box_auth.export_transition(
    "box_set_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(box_auth, box_b, @ontology.Expr::LitInt(2L)),
    ]),
  )
  let m68 = @ontology.SchemaModule::new(
    "a04_const_proj",
    entities=[box_auth.build_spec()],
    interactions=[
      // Serializable (is_batch=true), touches box_a via MatchConst and projects box_b!
      @ontology.InteractionDecl::new(
        "ser_proj",
        actions=[
          @ontology.bind_action(
            "do_a",
            box_set_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            is_batch=true,
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="A04Box",
          cols=ReadOnlyArray::from_array([@ontology.project_field(box_b)]),
        ),
      ),
      // Single-row writer updating ONLY box_b (must upgrade to Serializable because ser_proj projects box_b!)
      @ontology.InteractionDecl::new("write_b", actions=[
        @ontology.bind_action(
          "do_b",
          box_set_b,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          binding_ordinal=1,
        ),
      ]),
      // MatchBorn on A04Box (must upgrade to Serializable because ser_proj reads (A04Box, "id") via MatchConst!)
      @ontology.InteractionDecl::new("born_box", actions=[
        @ontology.bind_birth_action(
          "do_born_box",
          box_born,
          id_expr=@ontology.Expr::Param("bid"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p68 = @plan.compile_modules([m68])
  // D-06 / D-07.2 / D-07.4: MatchConst + OutcomeSpec::Projected connect all 3 into one conflict
  // group with Shared group gate + exclusive A04Box("b1") prelock on `ser_proj`.
  let p68_proj = p68.interaction("ser_proj").unwrap()
  let p68_wb = p68.interaction("write_b").unwrap()
  let p68_born = p68.interaction("born_box").unwrap()
  assert_eq(p68_proj.conflict_group_id, p68_wb.conflict_group_id)
  assert_eq(p68_proj.conflict_group_id, p68_born.conflict_group_id)
  assert_eq(p68_wb.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(p68_born.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    p68_proj.unified_prelocks
    .iter()
    .any(fn(pl) { pl.entity == "A04Box" && pl.escalate_on_missing }),
  )

  // 7) Serializable interaction reading Expr::TargetPk in body upgrades MatchBorn on same entity
  let (tpk_auth, _tpk_ent, (tpk_tag, _tpk_flag, tpk_note)) = @ontology.define_entity(
    HA2::W,
    "A04Tpk",
    fn(m) {
      (
        m.registered_string("tag"),
        m.registered_int("flag"),
        m.registered_string("note"),
      )
    },
  )
  let tpk_born = tpk_auth.export_birth(
    "tpk_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(tpk_auth, tpk_note, @ontology.Expr::LitString("init")),
    ]),
  )
  let tpk_copy_id = tpk_auth.export_transition(
    "tpk_copy_id",
    body=@ontology.patch_stmt([
      @ontology.patch_set(tpk_auth, tpk_tag, @ontology.Expr::TargetPk),
    ]),
  )
  let m7 = @ontology.SchemaModule::new(
    "a04_target_pk",
    entities=[tpk_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("ser_copy_pk", actions=[
        @ontology.bind_action(
          "do_copy_pk",
          tpk_copy_id,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="flag",
            scalar=@ontology.ScalarRef::ConstScalar("0"),
            extra_filter=None,
          ),
          binding_ordinal=1,
        ),
      ]),
      @ontology.InteractionDecl::new("born_tpk", actions=[
        @ontology.bind_birth_action(
          "do_born_tpk",
          tpk_born,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  let p7 = @plan.compile_modules([m7])
  // D-06 / D-07.2 / D-08.5: Expr::TargetPk read connects `ser_copy_pk` (Exclusive non-PK scan)
  // and `born_tpk` (Shared) into the same conflict group with two-level group gate.
  let p7_copy = p7.interaction("ser_copy_pk").unwrap()
  let p7_born = p7.interaction("born_tpk").unwrap()
  assert_eq(p7_copy.conflict_group_id, p7_born.conflict_group_id)
  assert_eq(p7_born.isolation, @plan.IsolationLevel::ReadCommitted)
  match (p7_copy.group_gate_mode, p7_born.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail("expected Exclusive(g) for ser_copy_pk and Shared(g) for born_tpk")
  }
}

///|
test "hardening_a05: root actions reject MatchSelf/MatchUpFk/Cause* and write side rejects JoinCol/wrong CauseCol/non-KOB KeyOrBornBranch" {
  let (e_auth, e_ent, (e_v, e_st, e_fk)) = @ontology.define_entity(
    HA1::W,
    "A05E",
    fn(m) {
      (
        m.registered_int("v"),
        m.state_col("state", states=["s0", "s1"], initial_states=["s0"]),
        m.fact_string("fk"),
      )
    },
  )
  let (other_auth, _other_ent, other_v) = @ontology.define_entity(
    HA2::W,
    "A05Other",
    fn(m) { m.registered_int("v") },
  )
  let _ = e_fk
  let t_ok = e_auth.export_transition(
    "t_ok",
    body=@ontology.patch_stmt([
      @ontology.patch_set(e_auth, e_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let base_entities = [e_auth.build_spec(), other_auth.build_spec()]

  // 1) Root ActionDecl with MatchSelf
  let m_self = @ontology.SchemaModule::new("a05_self", entities=base_entities, interactions=[
    @ontology.InteractionDecl::new("i_self", actions=[
      @ontology.bind_action(
        "a_self",
        t_ok,
        match_spec=@ontology.MatchSpec::MatchSelf,
        binding_ordinal=1,
      ),
    ]),
  ])
  assert_true(a_compile_err([m_self]) is Some(_))

  // 2) Root ActionDecl with MatchUpFk
  let m_upfk = @ontology.SchemaModule::new("a05_upfk", entities=base_entities, interactions=[
    @ontology.InteractionDecl::new("i_upfk", actions=[
      @ontology.bind_action(
        "a_upfk",
        t_ok,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="nonexistent_fk",
          parent_ref_col="id",
        ),
        binding_ordinal=1,
      ),
    ]),
  ])
  assert_true(a_compile_err([m_upfk]) is Some(_))

  // 3) Root ActionDecl with ScalarRef::CausePkScalar
  let m_cpk_scalar = @ontology.SchemaModule::new(
    "a05_cpk_scalar",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i_cpks", actions=[
        @ontology.bind_action(
          "a_cpks",
          t_ok,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_cpk_scalar]) is Some(_))

  // 4) Root ActionDecl with Expr::CausePk in body, extra_filter, ArgOrder, param_expr, id_expr
  let t_cpk_body = e_auth.export_transition(
    "t_cpk_body",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::CausePk,
        @ontology.Expr::LitString("x"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(e_auth, e_v, @ontology.Expr::LitInt(2L)),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let m_cpk_body = @ontology.SchemaModule::new(
    "a05_cpk_body",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_cpk_body,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_cpk_body]) is Some(_))

  let m_cpk_filter = @ontology.SchemaModule::new(
    "a05_cpk_filter",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_ok,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ConstScalar("e1"),
            extra_filter=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CausePk,
                @ontology.Expr::LitString("x"),
              ),
            ),
          ),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_cpk_filter]) is Some(_))

  let m_ccol_order = @ontology.SchemaModule::new(
    "a05_ccol_order",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_ok,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          order=Some(
            @ontology.OrderSpec::ArgOrder(expr=@ontology.cause_field_expr(e_v)),
          ),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_ccol_order]) is Some(_))

  let b_cpk_id = e_auth.export_birth(
    "b_cpk_id",
    body=@ontology.TransitionStmt::Skip,
  )
  let m_cpk_id = @ontology.SchemaModule::new(
    "a05_cpk_id",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_birth_action(
          "a",
          b_cpk_id,
          id_expr=@ontology.Expr::CausePk,
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_cpk_id]) is Some(_))

  let m_ccol_param = @ontology.SchemaModule::new(
    "a05_ccol_param",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_ok,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          param_expr=Some(@ontology.cause_field_expr(e_v)),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_ccol_param]) is Some(_))

  // 5) Expr::JoinCol in write action and cascade rule
  let t_join = e_auth.export_transition(
    "t_join",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        e_auth,
        e_v,
        @ontology.Expr::JoinCol(join_alias="j1", col="v"),
      ),
    ]),
  )
  let m_join_act = @ontology.SchemaModule::new(
    "a05_join_act",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_join,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_join_act]) is Some(_))

  let m_join_rule = @ontology.SchemaModule::new(
    "a05_join_rule",
    entities=base_entities,
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_join",
        e_ent,
        cause_state="s1",
        t_join,
        match_spec=@ontology.MatchSpec::MatchSelf,
        binding_ordinal=1,
      ),
    ],
  )
  assert_true(a_compile_err([m_join_rule]) is Some(_))

  // 6) CascadeRuleDecl with CauseCol(entity != cause_ent)
  let t_wrong_ccol = e_auth.export_transition(
    "t_wrong_ccol",
    body=@ontology.patch_stmt([
      @ontology.patch_set(e_auth, e_v, @ontology.cause_field_expr(other_v)),
    ]),
  )
  let m_wrong_ccol = @ontology.SchemaModule::new(
    "a05_wrong_ccol",
    entities=base_entities,
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_wrong_ccol",
        e_ent,
        cause_state="s1",
        t_wrong_ccol,
        match_spec=@ontology.MatchSpec::MatchSelf,
        binding_ordinal=1,
      ),
    ],
  )
  assert_true(a_compile_err([m_wrong_ccol]) is Some(_))

  // 7) KeyOrBornBranch used on non-MatchKeyOrBorn transition
  let t_bad_kob = e_auth.export_transition(
    "t_bad_kob",
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Skip,
      on_existing=@ontology.patch_stmt([
        @ontology.patch_state(e_auth, e_st, "s1"),
      ]),
    ),
  )
  let m_bad_kob = @ontology.SchemaModule::new(
    "a05_bad_kob",
    entities=base_entities,
    interactions=[
      @ontology.InteractionDecl::new("i", actions=[
        @ontology.bind_action(
          "a",
          t_bad_kob,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          binding_ordinal=1,
        ),
      ]),
    ],
  )
  assert_true(a_compile_err([m_bad_kob]) is Some(_))
}

///|
test "hardening_a06: derived expression purity, KP SameRowScalar expansion & TargetPk FD, and per-col state validation" {
  // 1) DerivedDef expressions reject Param, ArgField, CausePk, CauseCol, CallerId, NowMs, VisibleOr, EntityCol, JoinCol, foreign TargetCol
  let (e_auth, e_ent, (e_a, e_d)) = @ontology.define_entity(HA1::W, "A06E", fn(
    m,
  ) {
    (m.fact_int("a"), m.derived_int("d"))
  })
  let (p_auth, _p_ent, p_d) = @ontology.define_entity(HA2::W, "A06P", fn(m) {
    m.derived_int("pd")
  })
  let (c_auth, _c_ent, (c_pid, c_val, c_ord)) = @ontology.define_entity(
    HA3::W,
    "A06C",
    fn(m) { (m.fact_ref(e_ent, "p_id"), m.fact_int("val"), m.fact_int("ord")) },
  )
  let _ = c_pid
  let _ = c_val
  let _ = c_ord

  let bad_exprs : Array[@ontology.Expr] = [
    @ontology.Expr::Param("x"),
    @ontology.Expr::ArgField("x"),
    @ontology.Expr::CausePk,
    @ontology.Expr::CauseCol(entity="A06E", col="a"),
    @ontology.Expr::CallerId,
    @ontology.Expr::NowMs,
    @ontology.Expr::VisibleOr(
      col_expr=@ontology.field_expr(e_a),
      fallback=@ontology.Expr::LitInt(0L),
    ),
    @ontology.Expr::JoinCol(join_alias="j", col="a"),
    @ontology.Expr::EntityCol(
      entity="A06P",
      row_id_expr=@ontology.Expr::LitString("p1"),
      col="pd",
    ),
    @ontology.Expr::TargetCol(entity="A06C", col="val"),
  ]
  for i = 0; i < bad_exprs.length(); i = i + 1 {
    let bx = bad_exprs[i]
    let d_srs = e_auth.define_derived(
      e_d,
      @ontology.DerivedDef::SameRowScalar(expr=bx),
    )
    let mod_srs = @ontology.SchemaModule::new("a06_srs_\{i}", entities=[
      e_auth.build_spec(derived=[d_srs]),
      p_auth.build_spec(),
      c_auth.build_spec(),
    ])
    assert_true(a_compile_err([mod_srs]) is Some(_))
  }

  // GroupAggregate agg & filter reject Param, CallerId, NowMs, foreign TargetCol
  let ga_bad_exprs : Array[@ontology.Expr] = [
    @ontology.Expr::Param("p"),
    @ontology.Expr::CallerId,
    @ontology.Expr::NowMs,
    @ontology.Expr::TargetCol(entity="A06E", col="a"),
  ]
  for i = 0; i < ga_bad_exprs.length(); i = i + 1 {
    let bx = ga_bad_exprs[i]
    let d_ga = p_auth.define_derived(
      p_d,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="A06C",
        group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("p_id")]),
        agg=@ontology.AggOp::Sum(bx),
        filter=None,
      ),
    )
    let mod_ga = @ontology.SchemaModule::new("a06_ga_\{i}", entities=[
      e_auth.build_spec(),
      p_auth.build_spec(derived=[d_ga]),
      c_auth.build_spec(),
    ])
    assert_true(a_compile_err([mod_ga]) is Some(_))

    let d_ext = p_auth.define_derived(
      p_d,
      @ontology.DerivedDef::Extremum(
        source_entity="A06C",
        group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("p_id")]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="ord",
        value_col="val",
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            bx,
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ),
    )
    let mod_ext = @ontology.SchemaModule::new("a06_ext_\{i}", entities=[
      e_auth.build_spec(),
      p_auth.build_spec(derived=[d_ext]),
      c_auth.build_spec(),
    ])
    assert_true(a_compile_err([mod_ext]) is Some(_))
  }

  // 2) Multi-source KeyedProjection(reducer=None) expands SameRowScalar before formula equivalence check
  let (sa_auth, _sa_ent, (sa_k, sa_calc)) = @ontology.define_entity(
    HA1::W,
    "A06SrcA",
    fn(m) { (m.fact_int("k"), m.derived_int("calc")) },
  )
  let (sb_auth, _sb_ent, (sb_k, sb_calc)) = @ontology.define_entity(
    HA2::W,
    "A06SrcB",
    fn(m) { (m.fact_int("k"), m.derived_int("calc")) },
  )
  let (kp_auth, _kp_ent, (_kp_k, kp_v)) = @ontology.define_entity(
    HA3::W,
    "A06KpHost",
    fn(m) { (m.fact_int("k"), m.derived_int("v")) },
  )
  let d_sa = sa_auth.define_derived(
    sa_calc,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.field_expr(sa_k),
        @ontology.Expr::LitInt(1L),
      ),
    ),
  )
  let d_sb_diff = sb_auth.define_derived(
    sb_calc,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.field_expr(sb_k),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )
  let d_kp_diff = kp_auth.define_derived(
    kp_v,
    @ontology.DerivedDef::keyed_projection(
      source_entity="A06SrcA",
      key_cols=ReadOnlyArray::from_array(["k"]),
      value_expr=@ontology.field_expr(sa_calc),
      reducer=None,
      extra_sources=ReadOnlyArray::from_array([
        @ontology.KeyedProjectionSource::new(
          source_entity="A06SrcB",
          key_cols=ReadOnlyArray::from_array(["k"]),
          value_expr=@ontology.field_expr(sb_calc),
          reducer=None,
        ),
      ]),
    ),
  )
  let m_kp_diff = @ontology.SchemaModule::new("a06_kp_diff", entities=[
    sa_auth.build_spec(derived=[d_sa]),
    sb_auth.build_spec(derived=[d_sb_diff]),
    kp_auth.build_spec(derived=[d_kp_diff]),
  ])
  match a_compile_err([m_kp_diff]) {
    Some(@plan.PlanError::KeyedProjectionFdViolation(..)) => ()
    _ =>
      fail(
        "A-06: expected KeyedProjectionFdViolation when SameRowScalar formulas differ across sources",
      )
  }

  // 3) KeyedProjection(reducer=None, key_cols=["k"]) rejects Expr::TargetPk when "id" not in key_cols
  let (kp2_auth, _kp2_ent, (_kp2_k, kp2_v)) = @ontology.define_entity(
    HA4::W,
    "A06KpPkHost",
    fn(m) { (m.fact_int("k"), m.derived_string("v")) },
  )
  let d_kp_tpk = kp2_auth.define_derived(
    kp2_v,
    @ontology.DerivedDef::keyed_projection(
      source_entity="A06SrcA",
      key_cols=ReadOnlyArray::from_array(["k"]),
      value_expr=@ontology.Expr::TargetPk,
      reducer=None,
    ),
  )
  let m_kp_tpk = @ontology.SchemaModule::new("a06_kp_tpk", entities=[
    sa_auth.build_spec(derived=[d_sa]),
    kp2_auth.build_spec(derived=[d_kp_tpk]),
  ])
  match a_compile_err([m_kp_tpk]) {
    Some(@plan.PlanError::KeyedProjectionFdViolation(..)) => ()
    _ =>
      fail(
        "A-06: expected KeyedProjectionFdViolation for TargetPk when id not in key_cols",
      )
  }

  // 4) State column validation: empty states, initial_states not subset of states, undeclared to_states / birth_state / from_states / cause_state / GateDecl.entered_state
  let (es_auth, _es_ent, _es_st) = @ontology.define_entity(
    HA5::W,
    "A06EmptySt",
    fn(m) { m.state_col("state", states=[], initial_states=[]) },
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new("a06_empty_st", entities=[
        es_auth.build_spec(),
      ]),
    ])
    is Some(_),
  )

  let (bi_auth, _bi_ent, _bi_st) = @ontology.define_entity(
    HA5::W,
    "A06BadInit",
    fn(m) { m.state_col("state", states=["open"], initial_states=["ghost"]) },
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new("a06_bad_init", entities=[
        bi_auth.build_spec(),
      ]),
    ])
    is Some(_),
  )

  let (st_auth, st_ent, st_col) = @ontology.define_entity(HA5::W, "A06St", fn(
    m,
  ) {
    m.state_col("state", states=["open", "closed"], initial_states=["open"])
  })
  // Undeclared to_state
  let t_ghost_to = st_auth.export_transition(
    "t_ghost_to",
    body=@ontology.patch_stmt([
      @ontology.patch_state(st_auth, st_col, "nonexistent"),
    ]),
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new(
        "a06_ghost_to",
        entities=[st_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("i", actions=[
            @ontology.bind_action(
              "a",
              t_ghost_to,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="1"),
              binding_ordinal=1,
            ),
          ]),
        ],
      ),
    ])
    is Some(_),
  )

  // Birth writing non-initial state ("closed" is in states, NOT in initial_states=["open"])
  let b_non_init = st_auth.export_birth(
    "b_non_init",
    body=@ontology.patch_stmt([@ontology.birth_state(st_auth, st_col, "closed")]),
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new(
        "a06_birth_non_init",
        entities=[st_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("i", actions=[
            @ontology.bind_birth_action(
              "a",
              b_non_init,
              id_expr=@ontology.Expr::LitString("1"),
              binding_ordinal=1,
            ),
          ]),
        ],
      ),
    ])
    is Some(_),
  )

  // Undeclared cause_state
  let t_valid = st_auth.export_transition(
    "t_valid",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(st_auth, st_col, "closed")]),
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new(
        "a06_ghost_cause",
        entities=[st_auth.build_spec()],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r",
            st_ent,
            cause_state="ghost_cause",
            t_valid,
            match_spec=@ontology.MatchSpec::MatchSelf,
            binding_ordinal=1,
          ),
        ],
      ),
    ])
    is Some(_),
  )

  // Undeclared GateDecl.entered_state
  let bad_gate = st_auth.define_gate(
    "g_bad",
    entered_state="ghost_gate",
    refusal_code="BAD",
    predicate=@ontology.Expr::LitBool(true),
  )
  assert_true(
    a_compile_err([
      @ontology.SchemaModule::new("a06_ghost_gate", entities=[
        st_auth.build_spec(gates=[bad_gate]),
      ]),
    ])
    is Some(_),
  )

  // 5) Multi-StateRole entity: from_states_disjoint ONLY applies within the SAME state column!
  let (ms_auth, _ms_ent, (ms_s1, ms_s2, ms_v)) = @ontology.define_entity(
    HA6::W,
    "A06MultiState",
    fn(m) {
      (
        m.state_col("s1", states=["a1", "b1"], initial_states=["a1"]),
        m.state_col("s2", states=["a2", "b2"], initial_states=["a2"]),
        m.registered_int("v"),
      )
    },
  )
  let _ = ms_s1
  let _ = ms_s2
  let t_ms1 = ms_auth.export_transition(
    "t_ms1",
    from_states=Some(["a1"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(ms_auth, ms_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let t_ms2 = ms_auth.export_transition(
    "t_ms2",
    from_states=Some(["a2"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(ms_auth, ms_v, @ontology.Expr::LitInt(2L)),
    ]),
  )
  let t_ms1_b = ms_auth.export_transition(
    "t_ms1_b",
    from_states=Some(["b1"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(ms_auth, ms_v, @ontology.Expr::LitInt(3L)),
    ]),
  )
  // Different state cols ("a1" on s1 vs "a2" on s2) are NOT disjoint -> must raise CompileNeedsOrder!
  let m_ms_bad = @ontology.SchemaModule::new(
    "a06_multi_state_bad",
    entities=[ms_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("i_ms_bad", actions=[
        @ontology.bind_action(
          "a_s1",
          t_ms1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_s2",
          t_ms2,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          binding_ordinal=2,
        ),
      ]),
    ],
  )
  match a_compile_err([m_ms_bad]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "A-06: expected CompileNeedsOrder for cross-state-col from_states (s1:a1 vs s2:a2)",
      )
  }

  // Positive control: SAME state col ("a1" vs "b1" on s1) IS disjoint -> compiles without OrderSpec!
  let m_ms_ok = @ontology.SchemaModule::new(
    "a06_multi_state_ok",
    entities=[ms_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("i_ms_ok", actions=[
        @ontology.bind_action(
          "a_s1_a",
          t_ms1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_s1_b",
          t_ms1_b,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          binding_ordinal=2,
        ),
      ]),
    ],
  )
  match a_compile_err([m_ms_ok]) {
    None => ()
    Some(_) =>
      fail(
        "A-06 positive control (same-col disjoint from_states s1:a1 vs s1:b1) failed",
      )
  }
}
