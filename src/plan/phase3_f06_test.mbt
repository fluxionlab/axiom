///|
/// Phase 3 M-03 / S3.3 compile-time positive & negative tests for `F-06` (`D-06.1`, `L-04`):
/// 1. Target-owned `RowDelete` ownership validation (cross-entity foreign owner rejected).
/// 2. Static prohibitions: `MatchBorn`, `KeyOrBornBranch.on_born`, bare `MatchKeyOrBorn`,
///    pure `Fact` append-only table, parent with active incoming child FK, and `L-04`
///    `SubjectErasurePlan` `subject_entity` / intermediate `subject_path` hop entities
///    (including single-hop convention without explicit physical FK).
/// 3. Positive leaf `Personal` entity deletion compiles cleanly & acquires erasure gate.
/// 4. Collisions (`Patch` + `Delete` unordered -> `CompileNeedsOrder`), lock footprint
///    (all 4 cross-table IVM hosts), isolation Pass 2 upgrade, and privacy flow enforcement.

///|
priv enum F06FactLog {
  Witness
}

///|
priv enum F06Parent {
  Witness
}

///|
priv enum F06Child {
  Witness
}

///|
priv enum F06User {
  Witness
}

///|
priv enum F06Mid {
  Witness
}

///|
priv enum F06Leaf {
  Witness
}

///|
priv enum F06SingleHopLeaf {
  Witness
}

///|
priv enum F06Kp {
  Witness
}

///|
priv enum F06LkpHost {
  Witness
}

///|
priv enum F06PrivItem {
  Witness
}

///|
priv enum F06PrivHost {
  Witness
}

///|
fn f06_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn f06_try_compile_err(
  mods : Array[@ontology.SchemaModule],
) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "phase3_f06: static prohibitions (foreign owner, MatchBorn, on_born, bare KeyOrBorn, pure Fact, incoming FK, L-04 SubjectErasurePlan)" {
  // 1. Foreign owner RowDelete rejected with TargetOwnershipViolation
  let (auth_a, _ent_a, a_val) = @ontology.define_entity(
    F06Parent::Witness,
    "f06_a",
    fn(m) { m.registered_int("val") },
  )
  let (auth_b, _ent_b, b_val) = @ontology.define_entity(
    F06Child::Witness,
    "f06_b",
    fn(m) { m.registered_int("val") },
  )
  let _ = (a_val, b_val)
  let bad_foreign_del = auth_a.export_transition(
    "bad_foreign_del",
    body=@ontology.delete_stmt(auth_b),
  )
  let err_foreign = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_foreign",
      entities=[auth_a.build_spec(), auth_b.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("do_del", actions=[
          @ontology.bind_action(
            "a1",
            bad_foreign_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(
    err_foreign is Some(@plan.PlanError::TargetOwnershipViolation(..)),
  )

  // 2. Delete inside MatchBorn rejected with DeleteForbidden
  let bad_born_del = auth_a.export_birth(
    "bad_born_del",
    body=@ontology.delete_stmt(auth_a),
  )
  let err_born = f06_try_compile_err([
    @ontology.SchemaModule::new("m_f06_born", entities=[auth_a.build_spec()], interactions=[
      @ontology.InteractionDecl::new(
        "do_born",
        params=[f06_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a1",
            bad_born_del,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_born is Some(@plan.PlanError::DeleteForbidden(..)))

  // 3. Delete inside KeyOrBornBranch.on_born rejected with DeleteForbidden
  let bad_kob_on_born = auth_a.export_birth(
    "bad_kob_on_born",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.delete_stmt(auth_a),
      on_existing=@ontology.TransitionStmt::Skip,
    ),
  )
  let err_kob_born = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_kob_born",
      entities=[auth_a.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "do_kob",
          params=[f06_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a1",
              bad_kob_on_born,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(err_kob_born is Some(@plan.PlanError::DeleteForbidden(..)))

  // 4. Bare Delete on MatchKeyOrBorn (outside KeyOrBornBranch.on_existing) rejected
  let bad_kob_bare = auth_a.export_birth(
    "bad_kob_bare",
    is_key_or_born=true,
    body=@ontology.delete_stmt(auth_a),
  )
  let err_kob_bare = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_kob_bare",
      entities=[auth_a.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "do_kob_bare",
          params=[f06_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a1",
              bad_kob_bare,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(err_kob_bare is Some(@plan.PlanError::DeleteForbidden(..)))

  // 4b. Positive: KeyOrBornBranch(on_born=Patch, on_existing=Delete) compiles cleanly
  let ok_kob_toggle = auth_a.export_birth(
    "ok_kob_toggle",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::LitInt(1L)),
      ]),
      on_existing=@ontology.delete_stmt(auth_a),
    ),
  )
  let ok_kob_err = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_kob_ok",
      entities=[auth_a.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "toggle_a",
          params=[f06_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a1",
              ok_kob_toggle,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(ok_kob_err, None)

  // 5. Pure Fact / append-only entity deletion rejected with DeleteForbidden
  let (auth_fact, _ent_fact, _f_note) = @ontology.define_entity(
    F06FactLog::Witness,
    "f06_fact_log",
    fn(m) { m.fact_string("note") },
  )
  let bad_fact_del = auth_fact.export_transition(
    "bad_fact_del",
    body=@ontology.delete_stmt(auth_fact),
  )
  let err_fact = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_fact",
      entities=[auth_fact.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("del_fact", actions=[
          @ontology.bind_action(
            "a1",
            bad_fact_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="f1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(err_fact is Some(@plan.PlanError::DeleteForbidden(..)))

  // 6. Parent with active incoming child FK rejected with DeleteForbidden
  let (auth_p, ent_p, _p_v) = @ontology.define_entity(
    F06Parent::Witness,
    "f06_parent_fk",
    fn(m) { m.registered_int("v") },
  )
  let (auth_c, _ent_c, _c_p) = @ontology.define_entity(
    F06Child::Witness,
    "f06_child_fk",
    fn(m) { (m.fact_ref(ent_p, "parent_id"), m.registered_int("x")) },
  )
  let bad_parent_del = auth_p.export_transition(
    "bad_parent_del",
    body=@ontology.delete_stmt(auth_p),
  )
  let err_fk = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_fk",
      entities=[auth_p.build_spec(), auth_c.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("del_p", actions=[
          @ontology.bind_action(
            "a1",
            bad_parent_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(err_fk is Some(@plan.PlanError::DeleteForbidden(..)))

  // 7. L-04: SubjectErasurePlan subject_entity (even with NO explicit FK, single-hop convention!)
  //    AND intermediate subject_path hop entity cannot be deleted; leaf Personal entity CAN be deleted!
  let (auth_u, ent_u, _u_name) = @ontology.define_entity(
    F06User::Witness,
    "f06_user",
    fn(m) { m.registered_string("name") },
  )
  let (auth_sh, _ent_sh, (_sh_uid, _sh_email)) = @ontology.define_entity(
    F06SingleHopLeaf::Witness,
    "f06_sh_leaf",
    fn(m) {
      (
        m.fact_string("user_id"),
        m.registered_personal_string("email", subject_entity="f06_user", subject_path=[
          "user_id",
        ]),
      )
    },
  )
  let bad_del_subj = auth_u.export_transition(
    "bad_del_subj",
    body=@ontology.delete_stmt(auth_u),
  )
  let err_subj = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_subj",
      entities=[auth_u.build_spec(), auth_sh.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("del_u", actions=[
          @ontology.bind_action(
            "a1",
            bad_del_subj,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="u1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(err_subj is Some(@plan.PlanError::DeleteForbidden(..)))

  // 7b. Intermediate 2-hop entity (`f06_leaf -> f06_mid -> f06_user`) rejected
  let (auth_mid, ent_mid, _mid_u) = @ontology.define_entity(
    F06Mid::Witness,
    "f06_mid",
    fn(m) { (m.fact_ref(ent_u, "user_id"), m.registered_string("tag")) },
  )
  let (auth_leaf, _ent_leaf, (_lf_mid, _lf_pii)) = @ontology.define_entity(
    F06Leaf::Witness,
    "f06_leaf",
    fn(m) {
      (
        m.fact_ref(ent_mid, "mid_id"),
        m.registered_personal_string("pii", subject_entity="f06_user", subject_path=[
          "mid_id", "user_id",
        ]),
      )
    },
  )
  let bad_del_mid = auth_mid.export_transition(
    "bad_del_mid",
    body=@ontology.delete_stmt(auth_mid),
  )
  let err_mid = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_mid",
      entities=[
        auth_u.build_spec(),
        auth_mid.build_spec(),
        auth_leaf.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("del_mid", actions=[
          @ontology.bind_action(
            "a1",
            bad_del_mid,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(err_mid is Some(@plan.PlanError::DeleteForbidden(..)))

  // 7c. Positive: deleting the leaf `Personal` entity compiles & acquires erasure gate for `f06_user`
  let ok_del_leaf = auth_sh.export_transition(
    "ok_del_leaf",
    body=@ontology.delete_stmt(auth_sh),
  )
  let leaf_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f06_leaf_ok",
      entities=[auth_u.build_spec(), auth_sh.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("del_leaf", actions=[
          @ontology.bind_action(
            "a1",
            ok_del_leaf,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="l1"),
          ),
        ]),
      ],
    ),
  ])
  let del_leaf_ip = leaf_plan.interaction("del_leaf").unwrap()
  assert_eq(del_leaf_ip.required_erasure_gates.length(), 1)
}

///|
test "phase3_f06: collisions, full 4-host lock_footprint, Serializable Pass 2 upgrade, and privacy_flow" {
  // 1. Collisions: unordered Patch + Delete on same entity -> CompileNeedsOrder; ordered -> fold_entities
  let (auth_p, ent_p, (p_cnt, p_latest)) = @ontology.define_entity(
    F06Parent::Witness,
    "f06_c_parent",
    fn(m) { (m.derived_int("cnt"), m.derived_int("latest_v", nullable=true)) },
  )
  let (auth_c, _ent_c, (c_pid, c_grp, c_val)) = @ontology.define_entity(
    F06Child::Witness,
    "f06_c_child",
    fn(m) {
      (
        m.fact_ref(ent_p, "parent_id"),
        m.fact_string("grp"),
        m.registered_int("val"),
      )
    },
  )
  let (auth_kp, _ent_kp, (_kp_g, kp_cnt)) = @ontology.define_entity(
    F06Kp::Witness,
    "f06_c_kp",
    fn(m) { (m.fact_string("grp"), m.derived_int("k_cnt")) },
  )
  let (auth_lh, _ent_lh, (_lh_ref, lh_val)) = @ontology.define_entity(
    F06LkpHost::Witness,
    "f06_c_lkp_host",
    fn(m) {
      (
        m.registered_string("child_ref", nullable=true),
        m.derived_int("child_val", nullable=true),
      )
    },
  )
  let t_patch = auth_c.export_transition(
    "t_patch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_val, @ontology.Expr::LitInt(99L)),
    ]),
  )
  let t_del = auth_c.export_transition(
    "t_del",
    body=@ontology.delete_stmt(auth_c),
  )
  let spec_p = auth_p.build_spec(derived=[
    auth_p.define_derived(
      p_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="f06_c_child",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("parent_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=None,
      ),
    ),
    auth_p.define_derived(
      p_latest,
      @ontology.DerivedDef::Extremum(
        source_entity="f06_c_child",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("parent_id"),
        ]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="val",
        value_col="val",
        filter=None,
      ),
    ),
  ])
  let spec_c = auth_c.build_spec()
  let spec_kp = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="f06_c_child",
        key_cols=ReadOnlyArray::from_array(["grp"]),
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
      ),
    ),
  ])
  let spec_lh = auth_lh.build_spec(derived=[
    auth_lh.define_derived(
      lh_val,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("child_ref"),
        target_entity="f06_c_child",
        target_col="val",
      ),
    ),
  ])
  let _ = (c_pid, c_grp)

  // Unordered Patch + Delete on same entity -> CompileNeedsOrder
  let err_clash = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_clash",
      entities=[spec_p, spec_c, spec_kp, spec_lh],
      interactions=[
        @ontology.InteractionDecl::new("clash_pd", actions=[
          @ontology.bind_action(
            "a_p",
            t_patch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
          @ontology.bind_action(
            "a_d",
            t_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
    ),
  ])
  assert_true(err_clash is Some(@plan.PlanError::CompileNeedsOrder(..)))

  // Ordered Patch + Delete -> compiles, puts f06_c_child in fold_entities, and lock_footprint
  // contains ALL affected IVM/Extremum/KP/Lookup hosts!
  let ok_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f06_ok",
      entities=[spec_p, spec_c, spec_kp, spec_lh],
      interactions=[
        @ontology.InteractionDecl::new("ord_pd", actions=[
          @ontology.bind_action(
            "a_p",
            t_patch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          ),
          @ontology.bind_action(
            "a_d",
            t_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          ),
        ]),
        @ontology.InteractionDecl::new("pure_del", actions=[
          @ontology.bind_action(
            "a_d2",
            t_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
    ),
  ])
  let lp_del = ok_plan.interaction("pure_del").unwrap().layers[0]
  let fp_set : Map[String, Bool] = Map([])
  for e in lp_del.lock_footprint {
    fp_set[e] = true
  }
  assert_true(fp_set.contains("f06_c_child"))
  assert_true(fp_set.contains("f06_c_parent"))
  assert_true(fp_set.contains("f06_c_kp"))
  assert_true(fp_set.contains("f06_c_lkp_host"))
  assert_true(
    ok_plan.interaction("ord_pd").unwrap().layers[0].fold_entities.contains(
      "f06_c_child",
    ),
  )

  // 2. Serializable Pass 2 upgrade: PK point delete upgraded when a Serializable interaction reads target col
  let (auth_iso, _ent_iso, iso_v) = @ontology.define_entity(
    F06PrivItem::Witness,
    "f06_iso_item",
    fn(m) { m.registered_int("v") },
  )
  let (auth_iso2, _ent_iso2, iso2_v) = @ontology.define_entity(
    F06PrivHost::Witness,
    "f06_iso_sink",
    fn(m) { m.registered_int("v") },
  )
  let t_iso_del = auth_iso.export_transition(
    "t_iso_del",
    body=@ontology.delete_stmt(auth_iso),
  )
  let t_iso_read = auth_iso2.export_transition(
    "t_iso_read",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_iso2,
        iso2_v,
        @ontology.Expr::EntityCol(
          entity="f06_iso_item",
          row_id_expr=@ontology.Expr::LitString("i1"),
          col="v",
        ),
      ),
    ]),
  )
  let _ = iso_v
  let iso_plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f06_iso",
      entities=[auth_iso.build_spec(), auth_iso2.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("del_i", actions=[
          @ontology.bind_action(
            "a1",
            t_iso_del,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
          ),
        ]),
        @ontology.InteractionDecl::new("ser_reader", actions=[
          @ontology.bind_action(
            "a2",
            t_iso_read,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
          ),
        ]),
      ],
    ),
  ])
  // D-06 / D-07.4 / D-08.4: `del_i` (deletable entity) and `ser_reader` share one conflict group;
  // `ser_reader` prelocks `f06_iso_item` with `ForUpdate` (because `f06_iso_item` is deletable!).
  let del_ip = iso_plan.interaction("del_i").unwrap()
  let ser_r_ip = iso_plan.interaction("ser_reader").unwrap()
  assert_eq(del_ip.conflict_group_id, ser_r_ip.conflict_group_id)
  assert_eq(del_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    ser_r_ip.unified_prelocks
    .iter()
    .any(fn(pl) {
      pl.entity == "f06_iso_item" &&
      pl.strength == @plan.PrelockStrength::ForUpdate
    }),
  )

  // 3. Privacy flow: branching on Secret column to Delete a Public entity is rejected!
  let (auth_pi, _ent_pi, (pi_sec, pi_tag)) = @ontology.define_entity(
    F06PrivItem::Witness,
    "f06_priv_item",
    fn(m) { (m.registered_secret_string("sec"), m.registered_string("tag")) },
  )
  let _ = pi_tag
  let t_leak_del = auth_pi.export_transition(
    "t_leak_del",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(pi_sec),
        @ontology.Expr::LitString("boom"),
      ),
      then_branch=@ontology.delete_stmt(auth_pi),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let err_priv = f06_try_compile_err([
    @ontology.SchemaModule::new("m_f06_priv", entities=[auth_pi.build_spec()], interactions=[
      @ontology.InteractionDecl::new("leak_del", actions=[
        @ontology.bind_action(
          "a1",
          t_leak_del,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
        ),
      ]),
    ]),
  ])
  assert_true(
    err_priv is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3b. Privacy flow: declassifying the secret branch explicitly allows compiling
  let ok_priv_err = f06_try_compile_err([
    @ontology.SchemaModule::new(
      "m_f06_priv_ok",
      entities=[auth_pi.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "declass_del",
          actions=[
            @ontology.bind_action(
              "a1",
              t_leak_del,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="p1"),
            ),
          ],
          declassified_cols=[@ontology.ColRef::new("f06_priv_item", "sec")],
        ),
      ],
    ),
  ])
  assert_eq(ok_priv_err, None)
}
