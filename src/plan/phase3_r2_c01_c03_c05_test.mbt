///|
/// Phase 3 M-02 / S2.1 red-first regression tests for `R2-C-01`, `R2-C-02`, `R2-C-03`, `R2-C-05`:
/// - `R2-C-01`: `ExternalProcessDecl.causal_root_col` rejects `Personal` (non-bottom confidentiality).
/// - `R2-C-02` (`D-04.2`, `L-01`, `L-06`): Write-side orthogonal product lattice
///   `ConfLabel(vis_level, owners: Set[SubjectOwnerKey])` + Graph 1 `O1` path composition consistency.
/// - `R2-C-03` (`D-04.3`): `MatchKeyOrBorn` (`KeyOrBornBranch`) and `MatchConst` incorporate target
///   entity existence + `"id"` confidentiality into `pc`, blocking zero-write `Refuse` oracles on
///   `CountOnly`/`OnlyBy` entities unless `(target_ent, "id")` is explicitly declassified.
/// - `R2-C-05` (`D-04.4`, `L-02`): Composite `UniqueCols`/`SymmetricUnique`/`KeyedProjection` with
///   non-null low-cardinality `Personal` (`Bool`/`Decimal(p<=2)`) rejected; scoped per-target
///   `NeqCols` non-null `Personal Bool` bipartiteness and `<= 1` external neighbor validation.

///|
priv enum P3C01User {
  Witness
}

///|
priv enum P3C01Order {
  Witness
}

///|
priv enum P3C02Buyer {
  Witness
}

///|
priv enum P3C02Seller {
  Witness
}

///|
priv enum P3C02User {
  Witness
}

///|
priv enum P3C02Deal {
  Witness
}

///|
priv enum P3C02DealKp {
  Witness
}

///|
priv enum P3C03CountOnly {
  Witness
}

///|
priv enum P3C03OnlyBy {
  Witness
}

///|
priv enum P3C05CompUq {
  Witness
}

///|
priv enum P3C05SymUq {
  Witness
}

///|
priv enum P3C05KpSrc {
  Witness
}

///|
priv enum P3C05KpHost {
  Witness
}

///|
priv enum P3C05Neq {
  Witness
}

///|
priv enum P3C05MultiSubj {
  Witness
}

///|
fn p3c_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
test "phase3_r2_c01_plan: ExternalProcessDecl.causal_root_col rejects Personal and accepts visible Public Text" {
  let (auth_u, ent_u, _u_email) = @ontology.define_entity(
    P3C01User::Witness,
    "p3c01_user",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p3c01_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_o, _, (_o_u, _o_pii_root, _o_pub_root)) = @ontology.define_entity(
    P3C01Order::Witness,
    "p3c01_order",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let pr = m.fact_personal_string("pii_root", subject_entity="p3c01_user", subject_path=[
        "user_id",
      ])
      let pubr = m.fact_string("pub_root")
      (uf, pr, pubr)
    },
  )
  let o_spec = auth_o.build_spec(foreign_keys=[
    {
      name: "fk_p3c01_o_u",
      child_fk_col: "user_id",
      target_entity: "p3c01_user",
      parent_ref_col: "id",
    },
  ])

  // Negative: ExternalProcessDecl.causal_root_col referencing Personal column MUST fail compile
  let r_bad : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c01_bad",
        entities=[auth_u.build_spec(), o_spec],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_pii_root",
            host_entity="p3c01_order",
            trigger_on_born=true,
            causal_root_col=Some("pii_root"),
            subject_id_col=Some("user_id"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_bad is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Positive: visible Public Text causal_root_col compiles cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p3c01_ok",
      entities=[auth_u.build_spec(), o_spec],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_pub_root",
          host_entity="p3c01_order",
          trigger_on_born=true,
          causal_root_col=Some("pub_root"),
          subject_id_col=Some("user_id"),
        ),
      ],
    ),
  ])
}

///|
test "phase3_r2_c02_write_lattice_plan: subject-path-aware ConfLabel rejects cross-subject, cross-path, Personal->Secret, Personal->hidden-Public, hidden-Public->visible-Personal" {
  let (auth_b, ent_b, _b_em) = @ontology.define_entity(
    P3C02Buyer::Witness,
    "p3c02_buyer",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p3c02_buyer", subject_path=[
        "id",
      ])
    },
  )
  let (auth_s, ent_s, _s_em) = @ontology.define_entity(
    P3C02Seller::Witness,
    "p3c02_seller",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p3c02_seller", subject_path=[
        "id",
      ])
    },
  )
  let (auth_u, ent_u, (u_em, u_note, u_st)) = @ontology.define_entity(
    P3C02User::Witness,
    "p3c02_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="p3c02_user",
        subject_path=["id"],
      )
      let nt = m.registered_personal_string(
        "note",
        subject_entity="p3c02_user",
        subject_path=["id"],
      )
      let st = m.state_col("state", states=["open", "notified"], initial_states=[
        "open",
      ])
      (em, nt, st)
    },
  )
  let (
    auth_d,
    ent_d,
    (
      _d_bfk,
      _d_sfk,
      _d_ub,
      _d_us,
      d_buyer_pii,
      d_seller_pii,
      d_ub_note,
      d_ub_note2,
      d_us_note,
      d_sec,
      d_hidden_pub,
      d_st,
    ),
  ) = @ontology.define_entity(P3C02Deal::Witness, "p3c02_deal", fn(m) {
    let bfk = m.fact_ref(ent_b, "buyer_ent_id")
    let sfk = m.fact_ref(ent_s, "seller_ent_id")
    let ub = m.fact_ref(ent_u, "u_buyer_id")
    let us = m.fact_ref(ent_u, "u_seller_id")
    let bpii = m.registered_personal_string(
      "buyer_pii",
      subject_entity="p3c02_buyer",
      subject_path=["buyer_ent_id"],
    )
    let spii = m.registered_personal_string(
      "seller_pii",
      subject_entity="p3c02_seller",
      subject_path=["seller_ent_id"],
    )
    let ubn = m.registered_personal_string(
      "u_buyer_note",
      subject_entity="p3c02_user",
      subject_path=["u_buyer_id"],
    )
    let ubn2 = m.registered_personal_string(
      "u_buyer_note2",
      subject_entity="p3c02_user",
      subject_path=["u_buyer_id"],
    )
    let usn = m.registered_personal_string(
      "u_seller_note",
      subject_entity="p3c02_user",
      subject_path=["u_seller_id"],
    )
    let sec = m.registered_secret_string("sec_vault")
    let hpub = m.registered_string("hidden_pub")
    let st = m.state_col("state", states=["open", "closed"], initial_states=[
      "open",
    ])
    (bfk, sfk, ub, us, bpii, spii, ubn, ubn2, usn, sec, hpub, st)
  })
  let d_spec = auth_d.build_spec(foreign_keys=[
    {
      name: "fk_p3c02_b",
      child_fk_col: "buyer_ent_id",
      target_entity: "p3c02_buyer",
      parent_ref_col: "id",
    },
    {
      name: "fk_p3c02_s",
      child_fk_col: "seller_ent_id",
      target_entity: "p3c02_seller",
      parent_ref_col: "id",
    },
    {
      name: "fk_p3c02_ub",
      child_fk_col: "u_buyer_id",
      target_entity: "p3c02_user",
      parent_ref_col: "id",
    },
    {
      name: "fk_p3c02_us",
      child_fk_col: "u_seller_id",
      target_entity: "p3c02_user",
      parent_ref_col: "id",
    },
  ])
  // Policy that hides `hidden_pub` via `shows_cols` while exposing `u_buyer_note`, `buyer_pii`, `state`, `_version`
  let pol_d = @ontology.PolicySpec::new(
    name="pol_p3c02_d",
    entity="p3c02_deal",
    shows_cols=[
      "buyer_ent_id", "seller_ent_id", "u_buyer_id", "u_seller_id", "buyer_pii",
      "seller_pii", "u_buyer_note", "u_buyer_note2", "u_seller_note", "state", "_version",
    ],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )
  let base_ents = [
    auth_b.build_spec(),
    auth_s.build_spec(),
    auth_u.build_spec(),
    d_spec,
  ]

  // 1. Negative: Personal(Buyer) -> Secret (un-subjected) MUST be rejected
  let tr_p_to_sec = auth_d.export_transition(
    "tr_p_to_sec",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_sec, @ontology.field_expr(d_buyer_pii)),
    ]),
  )
  let r1 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_1",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i1",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a1", tr_p_to_sec, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r1 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. Negative: Personal(Buyer) -> Personal(Seller) (cross-subject) MUST be rejected
  let tr_b_to_s = auth_d.export_transition(
    "tr_b_to_s",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_d,
        d_seller_pii,
        @ontology.field_expr(d_buyer_pii),
      ),
    ]),
  )
  let r2 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_2",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i2",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a2", tr_b_to_s, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r2 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. Negative (L-01): Same subject entity `p3c02_user`, DIFFERENT path (`u_buyer_id` -> `u_seller_id`) MUST be rejected
  let tr_same_subj_diff_path = auth_d.export_transition(
    "tr_diff_path",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_us_note, @ontology.field_expr(d_ub_note)),
    ]),
  )
  let r3 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_3",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i3",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a3",
                tr_same_subj_diff_path,
                match_spec=id_match,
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
    r3 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. Negative: Personal -> shows_cols-hidden Public MUST be rejected
  let tr_p_to_hpub = auth_d.export_transition(
    "tr_p_to_hpub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_d,
        d_hidden_pub,
        @ontology.field_expr(d_buyer_pii),
      ),
    ]),
  )
  let r4 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_4",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i4",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a4", tr_p_to_hpub, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r4 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. Negative: shows_cols-hidden Public -> visible Personal MUST be rejected (vis_level 1 > 0)
  let tr_hpub_to_vis_p = auth_d.export_transition(
    "tr_hpub_to_vis_p",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_d,
        d_buyer_pii,
        @ontology.field_expr(d_hidden_pub),
      ),
    ]),
  )
  let r5 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_5",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i5",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a5", tr_hpub_to_vis_p, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r5 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. Negative: CauseCol via MatchUpFk along WRONG FK path (`u_buyer_note` cascaded via `u_seller_id` to `user.note`)
  let tr_d_close = auth_d.export_transition(
    "tr_d_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_d, d_st, "closed")]),
  )
  let tr_u_copy_cause = auth_u.export_transition(
    "tr_u_copy_cause",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_u, u_note, @ontology.cause_field_expr(d_ub_note)),
    ]),
  )
  let r6 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_6",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i6",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a6", tr_d_close, match_spec=id_match),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r6_wrong_fk",
            ent_d,
            cause_state="closed",
            tr_u_copy_cause,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="u_seller_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r6 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 7. Negative: CauseCol via MatchByColEq(CausePkScalar) onto WRONG path (`user.email` -> `deal.u_seller_note` matched by `u_buyer_id`)
  let tr_u_notify = auth_u.export_transition(
    "tr_u_notify",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "notified")]),
  )
  let tr_d_wrong_us = auth_d.export_transition(
    "tr_d_wrong_us",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_us_note, @ontology.cause_field_expr(u_em)),
    ]),
  )
  let r7 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c02_7",
        entities=base_ents,
        policies=[pol_d],
        interactions=[
          @ontology.InteractionDecl::new(
            "i7",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a7", tr_u_notify, match_spec=id_match),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r7_wrong_col",
            ent_u,
            cause_state="notified",
            tr_d_wrong_us,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="u_buyer_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r7 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 8. Positive controls:
  // (a) same entity + same subject + same path (`u_buyer_note -> u_buyer_note2`);
  // (b) `MatchUpFk` along matching path (`u_buyer_note` -> `user.note` via `u_buyer_id`);
  // (c) `MatchByColEq(CausePkScalar)` along matching path (`user.email` -> `deal.u_buyer_note` via `u_buyer_id`);
  // (d) explicit `declassified_cols` allows `Personal(Buyer) -> Secret`.
  let tr_same_path_ok = auth_d.export_transition(
    "tr_same_path_ok",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_ub_note2, @ontology.field_expr(d_ub_note)),
    ]),
  )
  let tr_d_match_ub = auth_d.export_transition(
    "tr_d_match_ub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_ub_note, @ontology.cause_field_expr(u_em)),
    ]),
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p3c02_ok",
      entities=base_ents,
      policies=[pol_d],
      interactions=[
        @ontology.InteractionDecl::new(
          "ok_same_path",
          params=[p3c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("ao1", tr_same_path_ok, match_spec=id_match),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ok_up_fk",
          params=[p3c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("ao2", tr_d_close, match_spec=id_match),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ok_col_eq",
          params=[p3c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("ao3", tr_u_notify, match_spec=id_match),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ok_declass",
          params=[p3c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("ao4", tr_p_to_sec, match_spec=id_match),
          ],
          declassified_cols=[@ontology.ColRef::new("p3c02_deal", "buyer_pii")],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_ok_up",
          ent_d,
          cause_state="closed",
          tr_u_copy_cause,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="u_buyer_id",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_ok_eq",
          ent_u,
          cause_state="notified",
          tr_d_match_ub,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="u_buyer_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    ),
  ])
}

///|
test "phase3_r2_c02_graph1_o1_path_consistency_plan: all 5 DerivedDefs enforce subject path composition + L-06 KeyedProjection first-hop key_cols" {
  let (auth_u, ent_u, (u_em, u_d_agg, u_d_ext)) = @ontology.define_entity(
    P3C02User::Witness,
    "p3c02g_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="p3c02g_user",
        subject_path=["id"],
      )
      let da = m.derived_personal_int("agg_cnt", subject_entity="p3c02g_user", subject_path=[
        "id",
      ])
      let de = m.derived_personal_string(
        "ext_note",
        subject_entity="p3c02g_user",
        subject_path=["id"],
        nullable=true,
      )
      (em, da, de)
    },
  )
  let _ = u_em
  let (
    auth_d,
    _,
    (
      _d_ub,
      _d_us,
      d_seq,
      d_ub_note,
      d_ub_amt,
      d_d_srs_bad,
      d_d_lkp_bad,
      d_d_srs_ok,
      d_d_lkp_ok,
    ),
  ) = @ontology.define_entity(P3C02Deal::Witness, "p3c02g_deal", fn(m) {
    let ub = m.fact_ref(ent_u, "u_buyer_id")
    let us = m.fact_ref(ent_u, "u_seller_id")
    let sq = m.fact_int("seq_n")
    let ubn = m.fact_personal_string(
      "u_buyer_note",
      subject_entity="p3c02g_user",
      subject_path=["u_buyer_id"],
    )
    let uba = m.fact_personal_int("u_buyer_amt", subject_entity="p3c02g_user", subject_path=[
      "u_buyer_id",
    ])
    let srs_bad = m.derived_personal_string(
      "srs_seller_bad",
      subject_entity="p3c02g_user",
      subject_path=["u_seller_id"],
    )
    let lkp_bad = m.derived_personal_string(
      "lkp_seller_bad",
      subject_entity="p3c02g_user",
      subject_path=["u_seller_id"],
      nullable=true,
    )
    let srs_ok = m.derived_personal_string(
      "srs_buyer_ok",
      subject_entity="p3c02g_user",
      subject_path=["u_buyer_id"],
    )
    let lkp_ok = m.derived_personal_string(
      "lkp_buyer_ok",
      subject_entity="p3c02g_user",
      subject_path=["u_buyer_id"],
      nullable=true,
    )
    (ub, us, sq, ubn, uba, srs_bad, lkp_bad, srs_ok, lkp_ok)
  })
  let _ = d_seq
  let d_fks : Array[@ontology.ForeignKeyConstraint] = [
    {
      name: "fk_p3c02g_ub",
      child_fk_col: "u_buyer_id",
      target_entity: "p3c02g_user",
      parent_ref_col: "id",
    },
    {
      name: "fk_p3c02g_us",
      child_fk_col: "u_seller_id",
      target_entity: "p3c02g_user",
      parent_ref_col: "id",
    },
  ]

  // 1. SameRowScalar: buyer_path -> seller_path MUST be rejected
  let r_srs : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_srs", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(foreign_keys=d_fks, derived=[
          auth_d.define_derived(
            d_d_srs_bad,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.field_expr(d_ub_note),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_srs is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 2. GroupAggregate: Deal.u_buyer_amt aggregated via `u_seller_id` MUST be rejected
  let r_agg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_agg", entities=[
        auth_u.build_spec(derived=[
          auth_u.define_derived(
            u_d_agg,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="p3c02g_deal",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("u_seller_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(d_ub_amt)),
              filter=None,
            ),
          ),
        ]),
        auth_d.build_spec(foreign_keys=d_fks),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_agg is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 3. Extremum: Deal.u_buyer_note grouped by `u_seller_id` MUST be rejected
  let r_ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_ext", entities=[
        auth_u.build_spec(derived=[
          auth_u.define_derived(
            u_d_ext,
            @ontology.DerivedDef::Extremum(
              source_entity="p3c02g_deal",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("u_seller_id"),
              ]),
              kind=@ontology.ExtremumKind::Latest,
              order_col="seq_n",
              value_col="u_buyer_note",
              filter=None,
            ),
          ),
        ]),
        auth_d.build_spec(foreign_keys=d_fks),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_ext is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 4. Lookup: Deal looking up User.email via `u_buyer_id` stored into `lkp_seller_bad` (path `u_seller_id`) MUST be rejected
  let r_lkp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_lkp", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(foreign_keys=d_fks, derived=[
          auth_d.define_derived(
            d_d_lkp_bad,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("u_buyer_id"),
              target_entity="p3c02g_user",
              target_col="email",
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_lkp is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 5. KeyedProjection (mismatched host path) AND (L-06: first hop `u_buyer_id` NOT in `key_cols`) MUST BOTH be rejected
  let (auth_kp, _, (_kp_ub, _kp_us, kp_bad_path, kp_ok_path)) = @ontology.define_entity(
    P3C02DealKp::Witness,
    "p3c02g_kp",
    fn(m) {
      let ub = m.fact_ref(ent_u, "u_buyer_id")
      let us = m.fact_ref(ent_u, "u_seller_id")
      let bp = m.derived_personal_int("kp_bad", subject_entity="p3c02g_user", subject_path=[
        "u_seller_id",
      ])
      let op = m.derived_personal_int("kp_ok", subject_entity="p3c02g_user", subject_path=[
        "u_buyer_id",
      ])
      (ub, us, bp, op)
    },
  )
  let kp_fks : Array[@ontology.ForeignKeyConstraint] = [
    {
      name: "fk_p3c02g_kp_ub",
      child_fk_col: "u_buyer_id",
      target_entity: "p3c02g_user",
      parent_ref_col: "id",
    },
    {
      name: "fk_p3c02g_kp_us",
      child_fk_col: "u_seller_id",
      target_entity: "p3c02g_user",
      parent_ref_col: "id",
    },
  ]
  // 5a: `key_cols = ["u_buyer_id", "u_seller_id"]`, source `u_buyer_amt` -> target path `u_seller_id`
  let r_kp_mismatch : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_kp_mm", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(foreign_keys=d_fks),
        auth_kp.build_spec(foreign_keys=kp_fks, derived=[
          auth_kp.define_derived(
            kp_bad_path,
            @ontology.DerivedDef::keyed_projection(
              source_entity="p3c02g_deal",
              key_cols=["u_buyer_id", "u_seller_id"],
              value_expr=@ontology.field_expr(d_ub_amt),
              reducer=Some(
                @ontology.ProjectionReducer::Sum(@ontology.field_expr(d_ub_amt)),
              ),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_kp_mismatch is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 5b (L-06): `key_cols = ["u_seller_id"]` (first hop `u_buyer_id` missing from `key_cols`!) -> multi-subject merge MUST be rejected
  let r_kp_l06 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_g1_kp_l06", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(foreign_keys=d_fks),
        auth_kp.build_spec(foreign_keys=kp_fks, derived=[
          auth_kp.define_derived(
            kp_bad_path,
            @ontology.DerivedDef::keyed_projection(
              source_entity="p3c02g_deal",
              key_cols=["u_seller_id"],
              value_expr=@ontology.field_expr(d_ub_amt),
              reducer=Some(
                @ontology.ProjectionReducer::Sum(@ontology.field_expr(d_ub_amt)),
              ),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_kp_l06 is Err(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 5c: shows_cols-hidden Public -> visible Personal via SameRowScalar in Graph 1 O1 MUST be rejected
  let pol_hide_seq = @ontology.PolicySpec::new(
    name="pol_p3c02g_hide_seq",
    entity="p3c02g_deal",
    shows_cols=["u_buyer_id", "u_seller_id", "u_buyer_note", "srs_buyer_ok"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_hidden_to_vis_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_g1_hidden_to_pers",
        entities=[
          auth_u.build_spec(),
          auth_d.build_spec(foreign_keys=d_fks, derived=[
            auth_d.define_derived(
              d_d_srs_ok,
              @ontology.DerivedDef::SameRowScalar(
                expr=@ontology.Expr::IfElse(
                  cond=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Gt,
                    @ontology.field_expr(d_seq),
                    @ontology.Expr::LitInt(0L),
                  ),
                  then_expr=@ontology.field_expr(d_ub_note),
                  else_expr=@ontology.Expr::LitString(""),
                ),
              ),
            ),
          ]),
        ],
        policies=[pol_hide_seq],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_hidden_to_vis_pers is Err(@plan.PlanError::DerivedSensitivityLeak(..)),
  )

  // 6. Positive control: all 5 derived kinds with exact matching paths compile cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_g1_all_ok", entities=[
      auth_u.build_spec(derived=[
        auth_u.define_derived(
          u_d_agg,
          @ontology.DerivedDef::GroupAggregate(
            source_entity="p3c02g_deal",
            group_by_fks=ReadOnlyArray::from_array([
              @ontology.FkPair::new("u_buyer_id"),
            ]),
            agg=@ontology.AggOp::Sum(@ontology.field_expr(d_ub_amt)),
            filter=None,
          ),
        ),
        auth_u.define_derived(
          u_d_ext,
          @ontology.DerivedDef::Extremum(
            source_entity="p3c02g_deal",
            group_by_fks=ReadOnlyArray::from_array([
              @ontology.FkPair::new("u_buyer_id"),
            ]),
            kind=@ontology.ExtremumKind::Latest,
            order_col="seq_n",
            value_col="u_buyer_note",
            filter=None,
          ),
        ),
      ]),
      auth_d.build_spec(foreign_keys=d_fks, derived=[
        auth_d.define_derived(
          d_d_srs_ok,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.field_expr(d_ub_note),
          ),
        ),
        auth_d.define_derived(
          d_d_lkp_ok,
          @ontology.DerivedDef::Lookup(
            pointer_fk=@ontology.FkPair::new("u_buyer_id"),
            target_entity="p3c02g_user",
            target_col="email",
          ),
        ),
      ]),
      auth_kp.build_spec(foreign_keys=kp_fks, derived=[
        auth_kp.define_derived(
          kp_ok_path,
          @ontology.DerivedDef::keyed_projection(
            source_entity="p3c02g_deal",
            key_cols=["u_buyer_id", "u_seller_id"],
            value_expr=@ontology.field_expr(d_ub_amt),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(d_ub_amt)),
            ),
          ),
        ),
      ]),
    ]),
  ])
}

///|
test "phase3_r2_c03_existence_oracle_plan: MatchKeyOrBorn/KeyOrBornBranch/MatchConst reject zero-write Refuse existence oracles on CountOnly & OnlyBy unless id declassified" {
  let (auth_co, _, co_tag) = @ontology.define_entity(
    P3C03CountOnly::Witness,
    "p3c03_co",
    fn(m) { m.registered_string("tag") },
  )
  let (auth_ob, _, (_ob_tok, ob_tag)) = @ontology.define_entity(
    P3C03OnlyBy::Witness,
    "p3c03_ob",
    fn(m) {
      let tk = m.fact_string("access_token")
      let tg = m.registered_string("tag")
      (tk, tg)
    },
  )
  let _ = (co_tag, ob_tag)
  let pol_co = @ontology.PolicySpec::new(
    name="pol_p3c03_co",
    entity="p3c03_co",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_ob = @ontology.PolicySpec::new(
    name="pol_p3c03_ob",
    entity="p3c03_ob",
    mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
    predicate=@ontology.PolicyExpr::OnlyBy(col="access_token"),
  )

  let kob_co_probe = auth_co.export_birth(
    "kob_co_probe",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Skip,
      on_existing=@ontology.TransitionStmt::Refuse(
        code="EXISTS_ORACLE",
        branch_ordinal=0,
      ),
    ),
  )
  let kob_ob_probe = auth_ob.export_birth(
    "kob_ob_probe",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.TransitionStmt::Refuse(
        code="MISSING_ORACLE",
        branch_ordinal=0,
      ),
      on_existing=@ontology.TransitionStmt::Skip,
    ),
  )
  let mc_co_probe = auth_co.export_transition(
    "mc_co_probe",
    body=@ontology.TransitionStmt::Refuse(
      code="CONST_EXISTS_CO",
      branch_ordinal=0,
    ),
  )
  let mc_ob_probe = auth_ob.export_transition(
    "mc_ob_probe",
    body=@ontology.TransitionStmt::Refuse(
      code="CONST_EXISTS_OB",
      branch_ordinal=0,
    ),
  )

  // 1. MatchKeyOrBorn + KeyOrBornBranch Refuse on CountOnly MUST be rejected
  let r1 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c03_1",
        entities=[auth_co.build_spec()],
        policies=[pol_co],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_co_kob",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a1",
                kob_co_probe,
                id_expr=@ontology.Expr::Param("id"),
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
    r1 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. MatchKeyOrBorn + KeyOrBornBranch Refuse on OnlyBy MUST be rejected
  let r2 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c03_2",
        entities=[auth_ob.build_spec()],
        policies=[pol_ob],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_ob_kob",
            params=[p3c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a2",
                kob_ob_probe,
                id_expr=@ontology.Expr::Param("id"),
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
    r2 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. MatchConst + Refuse on CountOnly MUST be rejected
  let r3 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c03_3",
        entities=[auth_co.build_spec()],
        policies=[pol_co],
        interactions=[
          @ontology.InteractionDecl::new("probe_co_mc", actions=[
            @ontology.bind_action(
              "a3",
              mc_co_probe,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            ),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r3 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. MatchConst + Refuse on OnlyBy MUST be rejected
  let r4 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3c03_4",
        entities=[auth_ob.build_spec()],
        policies=[pol_ob],
        interactions=[
          @ontology.InteractionDecl::new("probe_ob_mc", actions=[
            @ontology.bind_action(
              "a4",
              mc_ob_probe,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ]),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r4 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. Positive control: explicit declassified_cols=[(target_ent, "id")] permits both cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p3c03_ok",
      entities=[auth_co.build_spec(), auth_ob.build_spec()],
      policies=[pol_co, pol_ob],
      interactions=[
        @ontology.InteractionDecl::new(
          "probe_co_kob_declass",
          params=[p3c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a1",
              kob_co_probe,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          declassified_cols=[@ontology.ColRef::new("p3c03_co", "id")],
        ),
        @ontology.InteractionDecl::new(
          "probe_ob_mc_declass",
          actions=[
            @ontology.bind_action(
              "a2",
              mc_ob_probe,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            ),
          ],
          declassified_cols=[@ontology.ColRef::new("p3c03_ob", "id")],
        ),
      ],
    ),
  ])
}

///|
test "phase3_r2_c05_composite_unique_and_neq_bool_plan: rejects low-card composite UniqueCols/SymmetricUnique/KeyedProjection and non-bipartite or >=2 external-neighbor NeqCols Bool" {
  // 1. Composite UniqueCols(["tenant", "opt_in"]) with non-null Personal Bool -> rejected
  let (auth_cu, _, _) = @ontology.define_entity(
    P3C05CompUq::Witness,
    "p3c05_cu",
    fn(m) {
      let ten = m.fact_string("tenant")
      let opt = m.registered_personal_bool(
        "opt_in",
        subject_entity="p3c05_cu",
        subject_path=["id"],
        nullable=false,
      )
      let tiny = m.registered_personal_decimal(
        "tiny_dec",
        precision=2,
        scale=0,
        subject_entity="p3c05_cu",
        subject_path=["id"],
        nullable=false,
      )
      let opt_null = m.registered_personal_bool(
        "opt_null",
        subject_entity="p3c05_cu",
        subject_path=["id"],
        nullable=true,
      )
      let em = m.registered_personal_string(
        "email",
        subject_entity="p3c05_cu",
        subject_path=["id"],
        nullable=false,
      )
      (ten, opt, tiny, opt_null, em)
    },
  )
  let r_cu_bool : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_cub", entities=[
        auth_cu.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_p3c05_ten_opt",
            cols=ReadOnlyArray::from_array(["tenant", "opt_in"]),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_cu_bool is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 2. Composite UniqueCols(["tenant", "tiny_dec"]) with non-null Personal Decimal(p<=2) -> rejected
  let r_cu_dec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_cud", entities=[
        auth_cu.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_p3c05_ten_dec",
            cols=ReadOnlyArray::from_array(["tenant", "tiny_dec"]),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_cu_dec is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 3. SymmetricUnique(Public Bool, non-null Personal Bool) -> rejected
  let (auth_su, _, _) = @ontology.define_entity(
    P3C05SymUq::Witness,
    "p3c05_su",
    fn(m) {
      let pb = m.fact_bool("pub_flag")
      let pr = m.registered_personal_bool(
        "pers_flag",
        subject_entity="p3c05_su",
        subject_path=["id"],
        nullable=false,
      )
      (pb, pr)
    },
  )
  let r_su : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_su", entities=[
        auth_su.build_spec(uniques=[
          @ontology.UniqueConstraint::SymmetricUnique(
            name="uq_p3c05_sym",
            col_a="pub_flag",
            col_b="pers_flag",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_su is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 4. Composite KeyedProjection key_cols=["user_id", "opt_in"] with non-null Personal Bool -> rejected
  let (auth_ks, ent_ks, _) = @ontology.define_entity(
    P3C05KpSrc::Witness,
    "p3c05_ksrc",
    fn(m) {
      let uid = m.fact_string("user_id")
      let opt = m.fact_personal_bool(
        "opt_in",
        subject_entity="p3c05_ksrc",
        subject_path=["id"],
        nullable=false,
      )
      (uid, opt)
    },
  )
  let (auth_kh, _, (_kh_u, _kh_o, kh_cnt)) = @ontology.define_entity(
    P3C05KpHost::Witness,
    "p3c05_khost",
    fn(m) {
      let uid = m.fact_ref(ent_ks, "user_id")
      let opt = m.fact_personal_bool(
        "opt_in",
        subject_entity="p3c05_ksrc",
        subject_path=["user_id"],
        nullable=false,
      )
      let cnt = m.derived_personal_int("cnt", subject_entity="p3c05_ksrc", subject_path=[
        "user_id",
      ])
      (uid, opt, cnt)
    },
  )
  let r_kp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_kp", entities=[
        auth_ks.build_spec(),
        auth_kh.build_spec(
          foreign_keys=[
            {
              name: "fk_p3c05_kh",
              child_fk_col: "user_id",
              target_entity: "p3c05_ksrc",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_kh.define_derived(
              kh_cnt,
              @ontology.DerivedDef::keyed_projection(
                source_entity="p3c05_ksrc",
                key_cols=["user_id", "opt_in"],
                value_expr=@ontology.Expr::LitInt(1L),
                reducer=Some(@ontology.ProjectionReducer::Count),
              ),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_kp is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 5. Positive composite uniques: nullable Personal Bool OR high-card Personal Text companion
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p3c05_cu_ok", entities=[
      auth_cu.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_p3c05_ten_opt_null",
          cols=ReadOnlyArray::from_array(["tenant", "opt_null"]),
        ),
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_p3c05_ten_opt_em",
          cols=ReadOnlyArray::from_array(["tenant", "opt_in", "email"]),
        ),
      ]),
    ]),
  ])

  // 6. NeqCols non-null Personal Bool odd cycle (triangle b1<>b2<>b3<>b1) -> rejected
  let (auth_nq, _, _) = @ontology.define_entity(
    P3C05Neq::Witness,
    "p3c05_neq",
    fn(m) {
      let b1 = m.registered_personal_bool(
        "b1",
        subject_entity="p3c05_neq",
        subject_path=["id"],
        nullable=false,
      )
      let b2 = m.registered_personal_bool(
        "b2",
        subject_entity="p3c05_neq",
        subject_path=["id"],
        nullable=false,
      )
      let b3 = m.registered_personal_bool(
        "b3",
        subject_entity="p3c05_neq",
        subject_path=["id"],
        nullable=false,
      )
      let pub1 = m.registered_bool("pub1", nullable=false)
      let pub2 = m.registered_bool("pub2", nullable=false)
      (b1, b2, b3, pub1, pub2)
    },
  )
  let r_tri : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_tri", entities=[
        auth_nq.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="c_12",
            col_a="b1",
            col_b="b2",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_23",
            col_a="b2",
            col_b="b3",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_31",
            col_a="b3",
            col_b="b1",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_tri is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 7. NeqCols non-null Personal Bool component with >= 2 distinct non-erased Bool neighbors -> rejected
  let r_two_ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_2ext", entities=[
        auth_nq.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="c_b1_p1",
            col_a="b1",
            col_b="pub1",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_b1_b2",
            col_a="b1",
            col_b="b2",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_b2_p2",
            col_a="b2",
            col_b="pub2",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_two_ext is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 8. Triangle with 1 external neighbor (`b1<>b2`, `b1<>pub1`, `b2<>pub1`) -> rejected
  let r_ext_tri : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_ext_tri", entities=[
        auth_nq.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="c_b1_b2",
            col_a="b1",
            col_b="b2",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_b1_p1",
            col_a="b1",
            col_b="pub1",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_b2_p1",
            col_a="b2",
            col_b="pub1",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_ext_tri is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 9. Positive bipartite 3-col chain `b1 <> b2 <> b3` & 1-external-neighbor chain `pub1 <> b1 <> b2 <> b3` compile cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p3c05_chain_ok", entities=[
      auth_nq.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="c_p1_b1",
          col_a="pub1",
          col_b="b1",
        ),
        @ontology.CheckConstraint::NeqCols(
          name="c_b1_b2",
          col_a="b1",
          col_b="b2",
        ),
        @ontology.CheckConstraint::NeqCols(
          name="c_b2_b3",
          col_a="b2",
          col_b="b3",
        ),
      ]),
    ]),
  ])

  // 10. L-02 multi-subject entity: buyer_flag <> seller_flag (each target sees 1 external neighbor -> OK),
  //     but buyer_flag <> seller_flag AND buyer_flag <> pub_flag (buyer target sees 2 external neighbors -> rejected!)
  let (auth_u, ent_u, _) = @ontology.define_entity(
    P3C01User::Witness,
    "p3c05_ms_u",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p3c05_ms_u", subject_path=[
        "id",
      ])
    },
  )
  let (auth_ms, _, _) = @ontology.define_entity(
    P3C05MultiSubj::Witness,
    "p3c05_ms_deal",
    fn(m) {
      let bf = m.fact_ref(ent_u, "buyer_id")
      let sf = m.fact_ref(ent_u, "seller_id")
      let bflag = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p3c05_ms_u",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sflag = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p3c05_ms_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      let pflag = m.registered_bool("pub_flag", nullable=false)
      (bf, sf, bflag, sflag, pflag)
    },
  )
  let ms_fks : Array[@ontology.ForeignKeyConstraint] = [
    {
      name: "fk_ms_b",
      child_fk_col: "buyer_id",
      target_entity: "p3c05_ms_u",
      parent_ref_col: "id",
    },
    {
      name: "fk_ms_s",
      child_fk_col: "seller_id",
      target_entity: "p3c05_ms_u",
      parent_ref_col: "id",
    },
  ]
  // Valid L-02: buyer_flag <> seller_flag
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p3c05_ms_ok", entities=[
      auth_u.build_spec(),
      auth_ms.build_spec(foreign_keys=ms_fks, checks=[
        @ontology.CheckConstraint::NeqCols(
          name="c_bs",
          col_a="buyer_flag",
          col_b="seller_flag",
        ),
      ]),
    ]),
  ])
  // Invalid L-02: buyer_flag <> seller_flag AND buyer_flag <> pub_flag (2 non-erased neighbors in Buyer's target!)
  let r_ms_2ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p3c05_ms_bad", entities=[
        auth_u.build_spec(),
        auth_ms.build_spec(foreign_keys=ms_fks, checks=[
          @ontology.CheckConstraint::NeqCols(
            name="c_bs",
            col_a="buyer_flag",
            col_b="seller_flag",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="c_bp",
            col_a="buyer_flag",
            col_b="pub_flag",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_ms_2ext is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))
}
