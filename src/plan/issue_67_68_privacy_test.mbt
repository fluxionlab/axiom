///|
/// Regression tests for GitHub issues #67 and #68:
/// - #67: Self-referential `subject_path` on `subject_entity` (1-hop `User.referrer_id -> User.id`
///   and 2-hop cycle `User.team_id -> Team.owner_id -> User.id`) must populate
///   `guarded_child_refs` and `guarded_descendant_paths` with 1+-hop paths (never 0-hop root paths)
///   and terminate without infinite recursion.
/// - #68: Graph-1 `propagate_derived_privacy_flow` must join intrinsic derived confidentiality
///   labels (`filter`, `group_by_fks`, `key_cols`, `order_col`, `pointer_fk`, and cross-column
///   expressions) and propagate them transitively across multi-hop Graph-1 chains so public host
///   `_version`, `OutcomeSpec::UpdatedVersion`, public `Outbox`, and `KeyedProjection` existence
///   cannot leak confidential bits on unconditional public writes.

///|
priv enum I67User {
  Witness
}

///|
priv enum I67CycUser {
  Witness
}

///|
priv enum I67CycTeam {
  Witness
}

///|
priv enum I68Parent {
  Witness
}

///|
priv enum I68Child {
  Witness
}

///|
priv enum I68GrandParent {
  Witness
}

///|
priv enum I68KpHost {
  Witness
}

///|
priv enum I68LkpHost {
  Witness
}

///|
priv enum I68LkpTarget {
  Witness
}

///|
fn i68_param(
  name : String,
  ty : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type: ty, required: true, }
}

///|
test "issue_67_self_ref_erasure_plan: 1-hop and 2-hop self-referential subject_paths populate guarded_descendant_paths without 0-hop or cycles" {
  // 1) 1-hop self-referential FK `i67_user.referrer_id -> i67_user.id`
  let (auth_u, ent_u, _) = @ontology.define_entity(
    I67User::Witness,
    "i67_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="i67_user",
        subject_path=["id"],
      )
      let rf = m.fact_string("referrer_id", nullable=true)
      let rn = m.registered_personal_string(
        "referrer_note",
        subject_entity="i67_user",
        subject_path=["referrer_id"],
        nullable=true,
      )
      (em, rf, rn)
    },
  )
  let _ = ent_u
  let u_spec = auth_u.build_spec(foreign_keys=[
    {
      name: "fk_i67_user_referrer",
      child_fk_col: "referrer_id",
      target_entity: "i67_user",
      parent_ref_col: "id",
    },
  ])
  let plan_1hop = @plan.compile_modules([
    @ontology.SchemaModule::new("m_i67_1hop", entities=[u_spec]),
  ])
  let ep1 = plan_1hop.erasure_plan("i67_user").unwrap()
  assert_eq(ep1.targets.length(), 2)
  assert_true(
    ep1.guarded_child_refs.contains(("i67_user", "referrer_id", "id")),
  )
  let mut found_1hop_desc = false
  for hops in ep1.guarded_descendant_paths {
    assert_true(hops.length() >= 1)
    if hops.length() == 1 &&
      hops[0].from_entity == "i67_user" &&
      hops[0].fk_col == "referrer_id" &&
      hops[0].to_entity == "i67_user" &&
      hops[0].parent_ref_col == "id" {
      found_1hop_desc = true
    }
  }
  assert_true(
    found_1hop_desc,
    msg="issue #67: guarded_descendant_paths must include 1-hop self-referential path i67_user.referrer_id -> i67_user.id",
  )

  // 2) 2-hop cycle `i67_cyc_user.team_id -> i67_cyc_team.id` and `i67_cyc_team.owner_id -> i67_cyc_user.id`
  //    PLUS `i67_cyc_team.parent_team_id -> i67_cyc_team.id` self-loop to verify cycle termination.
  let (auth_cu, ent_cu, _) = @ontology.define_entity(
    I67CycUser::Witness,
    "i67_cyc_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="i67_cyc_user",
        subject_path=["id"],
      )
      let tid = m.fact_string("team_id", nullable=true)
      let tnote = m.registered_personal_string(
        "team_owner_note",
        subject_entity="i67_cyc_user",
        subject_path=["team_id", "owner_id"],
        nullable=true,
      )
      (em, tid, tnote)
    },
  )
  let (auth_ct, _ent_ct, _) = @ontology.define_entity(
    I67CycTeam::Witness,
    "i67_cyc_team",
    fn(m) {
      let oid = m.fact_ref(ent_cu, "owner_id")
      let ptid = m.fact_string("parent_team_id", nullable=true)
      (oid, ptid)
    },
  )
  let plan_2hop = @plan.compile_modules([
    @ontology.SchemaModule::new("m_i67_2hop", entities=[
      auth_cu.build_spec(foreign_keys=[
        {
          name: "fk_i67_cu_team",
          child_fk_col: "team_id",
          target_entity: "i67_cyc_team",
          parent_ref_col: "id",
        },
      ]),
      auth_ct.build_spec(foreign_keys=[
        {
          name: "fk_i67_ct_owner",
          child_fk_col: "owner_id",
          target_entity: "i67_cyc_user",
          parent_ref_col: "id",
        },
        {
          name: "fk_i67_ct_parent",
          child_fk_col: "parent_team_id",
          target_entity: "i67_cyc_team",
          parent_ref_col: "id",
        },
      ]),
    ]),
  ])
  let ep2 = plan_2hop.erasure_plan("i67_cyc_user").unwrap()
  let mut found_2hop_cycle = false
  for hops in ep2.guarded_descendant_paths {
    assert_true(hops.length() >= 1)
    if hops.length() == 2 &&
      hops[0].from_entity == "i67_cyc_user" &&
      hops[0].fk_col == "team_id" &&
      hops[0].to_entity == "i67_cyc_team" &&
      hops[1].from_entity == "i67_cyc_team" &&
      hops[1].fk_col == "owner_id" &&
      hops[1].to_entity == "i67_cyc_user" {
      found_2hop_cycle = true
    }
  }
  assert_true(
    found_2hop_cycle,
    msg="issue #67: guarded_descendant_paths must include 2-hop cycle i67_cyc_user.team_id -> i67_cyc_team.owner_id -> i67_cyc_user.id",
  )
}

///|
test "issue_68_derived_privacy_flow: confidential filter/key/order_by/pointer_fk and transitive chains must not leak via public host _version or KP existence" {
  let (auth_gp, ent_gp, gp_gtot) = @ontology.define_entity(
    I68GrandParent::Witness,
    "i68_gp",
    fn(m) { m.derived_int("gtot") },
  )
  let (
    auth_p,
    ent_p,
    (
      p_gp,
      p_sec_tot,
      p_hid_tot,
      p_pub_tot,
      p_sec_ext,
      p_sec_ord_ext,
      p_sec_cond_tot,
    ),
  ) = @ontology.define_entity(I68Parent::Witness, "i68_parent", fn(m) {
    let gpid = m.fact_ref(ent_gp, "gp_id")
    let stot = m.derived_secret_int("sec_tot")
    let htot = m.derived_int("hid_tot")
    let ptot = m.derived_int("pub_tot")
    let sext = m.derived_secret_int("sec_ext")
    let soext = m.derived_secret_int("sec_ord_ext")
    let sctot = m.derived_secret_int("sec_cond_tot")
    (gpid, stot, htot, ptot, sext, soext, sctot)
  })
  let (
    auth_c,
    _ent_c,
    (
      _c_pid,
      c_pub_amt,
      c_s_flag,
      c_h_flag,
      c_pub_flag,
      c_s_ord,
      c_pub_ord,
      c_s_key,
      c_sku,
      c_s_cond,
    ),
  ) = @ontology.define_entity(I68Child::Witness, "i68_child", fn(m) {
    let pid = m.fact_ref(ent_p, "parent_id")
    let pamt = m.registered_int("pub_amt")
    let sflag = m.registered_secret_bool("s_flag")
    let hflag = m.registered_bool("h_flag")
    let pflag = m.registered_bool("pub_flag")
    let sord = m.registered_secret_int("s_ord")
    let pord = m.registered_int("pub_ord")
    let skey = m.fact_secret_string("s_key")
    let sku = m.fact_string("sku")
    let scond = m.derived_secret_int("s_cond")
    (pid, pamt, sflag, hflag, pflag, sord, pord, skey, sku, scond)
  })
  let _ = (c_s_flag, c_h_flag, c_pub_flag, c_s_ord, c_pub_ord, c_s_key, c_sku)

  let fk_c_p = @ontology.FkPair::new("parent_id")
  let fk_p_gp = @ontology.FkPair::new("gp_id")
  let c_fk_spec : @ontology.ForeignKeyConstraint = {
    name: "fk_i68_c_p",
    child_fk_col: "parent_id",
    target_entity: "i68_parent",
    parent_ref_col: "id",
  }
  let p_fk_spec : @ontology.ForeignKeyConstraint = {
    name: "fk_i68_p_gp",
    child_fk_col: "gp_id",
    target_entity: "i68_gp",
    parent_ref_col: "id",
  }

  // Unconditional public write to `i68_child.pub_amt` (`pc = Public`, `rhs = Public` => `eff_lbl = Public`)
  let tr_pub_upd = auth_c.export_transition(
    "tr_i68_pub_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_pub_amt, @ontology.Expr::Param("x")),
    ]),
  )
  let act_pub_upd = @ontology.bind_action(
    "act_i68_pub_upd",
    tr_pub_upd,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )
  let inter_pub_upd = @ontology.InteractionDecl::new(
    "i68_upd_pub_amt",
    params=[
      i68_param("cid", @ontology.ColumnValueType::Text),
      i68_param("x", @ontology.ColumnValueType::Int64),
    ],
    actions=[act_pub_upd],
  )

  // 1) GroupAggregate with Secret filter (`s_flag == true`) on Secret `Parent.sec_tot`,
  //    but PUBLIC `Parent._version` -> MUST REJECT (`ImplicitConfidentialControlFlowLeak`)!
  let p_ga_sec_filter = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_sec_tot,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
        ),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="i68_child", col="s_flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
  ])
  let c_plain = auth_c.build_spec(foreign_keys=[c_fk_spec])
  let gp_plain = auth_gp.build_spec()
  let r_ga_filter : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_1",
        entities=[gp_plain, p_ga_sec_filter, c_plain],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ga_filter is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (1): GroupAggregate with Secret filter must reject on public Parent._version",
  )

  // 2) KeyedProjection with Secret filter (`s_flag == true`) on public KP host (public existence + _version) -> MUST REJECT!
  let (auth_kp1, _ent_kp1, (_kp1_sku, kp1_sec_sum)) = @ontology.define_entity(
    I68KpHost::Witness,
    "i68_kp_host",
    fn(m) {
      let sku = m.fact_string("sku")
      let ss = m.derived_secret_int("sec_sum")
      (sku, ss)
    },
  )
  let kp_sec_filter = auth_kp1.build_spec(derived=[
    auth_kp1.define_derived(
      kp1_sec_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i68_child",
        key_cols=["sku"],
        value_expr=@ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
          ),
        ),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="i68_child", col="s_flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
  ])
  let r_kp_filter : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_2",
        entities=[
          gp_plain,
          auth_p.build_spec(foreign_keys=[p_fk_spec]),
          c_plain,
          kp_sec_filter,
        ],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kp_filter is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (2): KeyedProjection with Secret filter must reject on public KP existence/_version",
  )

  // 3) KeyedProjection with Secret key_col (`s_key`) on public KP host -> MUST REJECT!
  let (auth_kp2, _ent_kp2, (_kp2_skey, kp2_sec_sum)) = @ontology.define_entity(
    I68KpHost::Witness,
    "i68_kp_key_host",
    fn(m) {
      let sk = m.fact_secret_string("s_key")
      let ss = m.derived_secret_int("sec_sum")
      (sk, ss)
    },
  )
  let kp_sec_key = auth_kp2.build_spec(derived=[
    auth_kp2.define_derived(
      kp2_sec_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i68_child",
        key_cols=["s_key"],
        value_expr=@ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
          ),
        ),
      ),
    ),
  ])
  let r_kp_key : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_3",
        entities=[
          gp_plain,
          auth_p.build_spec(foreign_keys=[p_fk_spec]),
          c_plain,
          kp_sec_key,
        ],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kp_key is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (3): KeyedProjection with Secret key_col must reject on public KP existence/_version",
  )

  // 4) Extremum with Secret filter (`s_flag == true`) on public Parent._version -> MUST REJECT!
  let p_ext_sec_filter = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_sec_ext,
      @ontology.DerivedDef::Extremum(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="pub_ord",
        value_col="pub_amt",
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="i68_child", col="s_flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
  ])
  let r_ext_filter : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_4",
        entities=[gp_plain, p_ext_sec_filter, c_plain],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ext_filter
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (4): Extremum with Secret filter must reject on public Parent._version",
  )

  // 5) Extremum with Secret order_col (`s_ord`, filter=None) on public Parent._version -> MUST REJECT!
  let p_ext_sec_ord = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_sec_ord_ext,
      @ontology.DerivedDef::Extremum(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="s_ord",
        value_col="pub_amt",
        filter=None,
      ),
    ),
  ])
  let r_ext_ord : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_5",
        entities=[gp_plain, p_ext_sec_ord, c_plain],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ext_ord is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (5): Extremum with Secret order_col must reject on public Parent._version",
  )

  // 6) Lookup with Secret pointer_fk on public host._version -> MUST REJECT!
  let (auth_lt, ent_lt, lt_pub_name) = @ontology.define_entity(
    I68LkpTarget::Witness,
    "i68_lkp_tgt",
    fn(m) { m.registered_string("pub_name") },
  )
  let (auth_lh, _ent_lh, (_lh_ptr, lh_sec_name)) = @ontology.define_entity(
    I68LkpHost::Witness,
    "i68_lkp_host",
    fn(m) {
      let ptr = m.fact_secret_string("sec_ptr")
      let sname = m.derived_secret_string("sec_name")
      (ptr, sname)
    },
  )
  let _ = ent_lt
  let tr_lt_upd = auth_lt.export_transition(
    "tr_i68_lt_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_lt, lt_pub_name, @ontology.Expr::Param("n")),
    ]),
  )
  let act_lt_upd = @ontology.bind_action(
    "act_i68_lt_upd",
    tr_lt_upd,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("tid"),
      extra_filter=None,
    ),
  )
  let r_lkp_ptr : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_6",
        entities=[
          auth_lt.build_spec(),
          auth_lh.build_spec(
            foreign_keys=[
              {
                name: "fk_i68_lh_lt",
                child_fk_col: "sec_ptr",
                target_entity: "i68_lkp_tgt",
                parent_ref_col: "id",
              },
            ],
            derived=[
              auth_lh.define_derived(
                lh_sec_name,
                @ontology.DerivedDef::Lookup(
                  pointer_fk=@ontology.FkPair::new("sec_ptr"),
                  target_entity="i68_lkp_tgt",
                  target_col="pub_name",
                ),
              ),
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "i68_upd_lkp_tgt",
            params=[
              i68_param("tid", @ontology.ColumnValueType::Text),
              i68_param("n", @ontology.ColumnValueType::Text),
            ],
            actions=[act_lt_upd],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_lkp_ptr is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (6): Lookup with Secret pointer_fk must reject on public host._version",
  )

  // 7) Multi-hop transitive Graph-1 chain A -> B -> C:
  //    `Child.pub_amt` (Public) -> `Parent.hid_tot` (vis=1, filter=Child.h_flag vis=1, Parent._version hidden vis=1)
  //    -> `GrandParent.gtot` (vis=1, filter=None, GrandParent._version PUBLIC vis=0) -> MUST REJECT!
  let pol_hide_c_hflag = @ontology.PolicySpec::new(
    name="pol_i68_c",
    entity="i68_child",
    shows_cols=["id", "parent_id", "pub_amt", "pub_flag", "pub_ord", "sku"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_hide_p_all = @ontology.PolicySpec::new(
    name="pol_i68_p",
    entity="i68_parent",
    shows_cols=["id", "gp_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_gp_pub_ver = @ontology.PolicySpec::new(
    name="pol_i68_gp_pub_ver",
    entity="i68_gp",
    shows_cols=["id", "_version"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let p_hid_filter = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_hid_tot,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
        ),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="i68_child", col="h_flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
  ])
  let gp_chain = auth_gp.build_spec(derived=[
    auth_gp.define_derived(
      gp_gtot,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="i68_parent",
        group_by_fks=ReadOnlyArray::from_array([fk_p_gp]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="i68_parent", col="hid_tot"),
        ),
        filter=None,
      ),
    ),
  ])
  let r_chain_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_7",
        entities=[gp_chain, p_hid_filter, c_plain],
        policies=[pol_hide_c_hflag, pol_hide_p_all, pol_gp_pub_ver],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_chain_leak
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (7): multi-hop A->B->C transitive closure must carry confidential filter label into GrandParent._version",
  )

  // 8) SameRowScalar(IfElse(s_flag, pub_amt, 0)) -> GroupAggregate(Sum(s_cond), filter=None) on public Parent._version -> MUST REJECT!
  let c_with_scond = auth_c.build_spec(foreign_keys=[c_fk_spec], derived=[
    auth_c.define_derived(
      c_s_cond,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::IfElse(
          cond=@ontology.Expr::TargetCol(entity="i68_child", col="s_flag"),
          then_expr=@ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
          else_expr=@ontology.Expr::LitInt(0L),
        ),
      ),
    ),
  ])
  let p_sum_scond = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_sec_cond_tot,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="i68_child", col="s_cond"),
        ),
        filter=None,
      ),
    ),
  ])
  let r_srs_ga : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_8",
        entities=[gp_plain, p_sum_scond, c_with_scond],
        interactions=[inter_pub_upd],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_srs_ga is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (8): SameRowScalar(IfElse(s_flag, pub_amt, 0)) -> GroupAggregate must reject on public Parent._version",
  )

  // 9) Hidden filter (`h_flag`, vis=1) + Parent hides `_version` (vis=1), BUT OutcomeSpec::Projected("i68_parent", ["gp_id"])
  //    (where `gp_id` IS visible in `shows_cols`) exposes `acc.entity_update_pc["i68_parent"]` -> MUST REJECT!
  let r_outcome_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_9",
        entities=[gp_plain, p_hid_filter, c_plain],
        policies=[pol_hide_c_hflag, pol_hide_p_all],
        interactions=[
          @ontology.InteractionDecl::new(
            "i68_upd_outcome",
            params=[
              i68_param("cid", @ontology.ColumnValueType::Text),
              i68_param("x", @ontology.ColumnValueType::Int64),
            ],
            actions=[act_pub_upd],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="i68_parent",
              cols=ReadOnlyArray::from_array([@ontology.project_field(p_gp)]),
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_outcome_leak
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (9): OutcomeSpec::Projected on host with confidential filter must reject via entity_update_pc",
  )

  // 9b) GroupAggregate with Secret filter + OutcomeSpec::UpdatedVersion("i68_parent") (public _version) -> MUST REJECT!
  let r_ver_outcome_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_9b",
        entities=[gp_plain, p_ga_sec_filter, c_plain],
        interactions=[
          @ontology.InteractionDecl::new(
            "i68_upd_ver_outcome",
            params=[
              i68_param("cid", @ontology.ColumnValueType::Text),
              i68_param("x", @ontology.ColumnValueType::Int64),
            ],
            actions=[act_pub_upd],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i68_parent"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ver_outcome_leak
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (9b): OutcomeSpec::UpdatedVersion on host with Secret filter must reject",
  )

  // 9c) GroupAggregate with policy-hidden Personal filter (`p_flag` hidden by shows_cols, vis=1) on public host._version -> MUST REJECT!
  let (auth_pu, ent_pu, (_pu_em, pu_tot)) = @ontology.define_entity(
    I67User::Witness,
    "i68_pers_u",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="i68_pers_u",
        subject_path=["id"],
      )
      let pt = m.derived_personal_int("ptot", subject_entity="i68_pers_u", subject_path=[
        "id",
      ])
      (em, pt)
    },
  )
  let (auth_pc, _ent_pc, (_pc_pid, pc_amt, _pc_pf)) = @ontology.define_entity(
    I68Child::Witness,
    "i68_pers_c",
    fn(m) {
      let pid = m.fact_ref(ent_pu, "parent_id")
      let amt = m.registered_int("pub_amt")
      let pf = m.registered_personal_bool(
        "p_flag",
        subject_entity="i68_pers_u",
        subject_path=["parent_id"],
      )
      (pid, amt, pf)
    },
  )
  let tr_pc_upd = auth_pc.export_transition(
    "tr_i68_pc_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_pc, pc_amt, @ontology.Expr::Param("x")),
    ]),
  )
  let act_pc_upd = @ontology.bind_action(
    "act_i68_pc_upd",
    tr_pc_upd,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )
  let pol_hide_pc_pflag = @ontology.PolicySpec::new(
    name="pol_i68_pc_hide_pf",
    entity="i68_pers_c",
    shows_cols=["id", "parent_id", "pub_amt"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_hide_pu_ptot_pub_ver = @ontology.PolicySpec::new(
    name="pol_i68_pu_pub_ver",
    entity="i68_pers_u",
    shows_cols=["id", "email", "_version"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_pers_filter : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i68_9c",
        entities=[
          auth_pu.build_spec(derived=[
            auth_pu.define_derived(
              pu_tot,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="i68_pers_c",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("parent_id"),
                ]),
                agg=@ontology.AggOp::Sum(
                  @ontology.Expr::TargetCol(entity="i68_pers_c", col="pub_amt"),
                ),
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(entity="i68_pers_c", col="p_flag"),
                    @ontology.Expr::LitBool(true),
                  ),
                ),
              ),
            ),
          ]),
          auth_pc.build_spec(foreign_keys=[
            {
              name: "fk_i68_pc_pu",
              child_fk_col: "parent_id",
              target_entity: "i68_pers_u",
              parent_ref_col: "id",
            },
          ]),
        ],
        policies=[pol_hide_pc_pflag, pol_hide_pu_ptot_pub_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "i68_upd_pc_amt",
            params=[
              i68_param("cid", @ontology.ColumnValueType::Text),
              i68_param("x", @ontology.ColumnValueType::Int64),
            ],
            actions=[act_pc_upd],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_pers_filter
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    msg="issue #68 (9c): GroupAggregate with policy-hidden Personal filter must reject on public host._version",
  )

  // 10) Positive controls:
  //     10a) Hidden filter (`h_flag`, vis=1) + Parent hides `hid_tot` & `_version` (vis=1) + no public Outcome/Outbox -> compiles cleanly!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i68_10a",
      entities=[gp_plain, p_hid_filter, c_plain],
      policies=[pol_hide_c_hflag, pol_hide_p_all],
      interactions=[inter_pub_upd],
    ),
  ])

  //     10b) Public filter (`pub_flag == true`) on public Parent.pub_tot & public Parent._version -> compiles cleanly!
  let p_pub_filter = auth_p.build_spec(foreign_keys=[p_fk_spec], derived=[
    auth_p.define_derived(
      p_pub_tot,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="i68_child",
        group_by_fks=ReadOnlyArray::from_array([fk_c_p]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="i68_child", col="pub_amt"),
        ),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="i68_child", col="pub_flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
  ])
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i68_10b",
      entities=[gp_plain, p_pub_filter, c_plain],
      interactions=[inter_pub_upd],
    ),
  ])
}
