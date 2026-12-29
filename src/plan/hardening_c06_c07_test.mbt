///|
/// Hardening regression tests for `M-02 / S2.2` (`C-06`, `C-07`, `N-02`, `N-03`, `N-06`):
/// - `C-06`: `O1` forbids `Personal(src_subj) -> Secret` across ALL 5 `DerivedDef` kinds
///   (`SameRowScalar`, `GroupAggregate`, `Extremum`, `Lookup`, `KeyedProjection`) plus
///   multi-hop chains and `KeyedProjection` host key-column sensitivity alignment.
/// - `C-07`: Compile-time cardinality rejection, deterministic `erasure_gate_id` (`1..9999`),
///   authoritative `covered_entities`, and `CompiledInteractionPlan.required_erasure_gates`.

///|
priv enum C06Subj {
  Witness
}

///|
priv enum C06Child {
  Witness
}

///|
priv enum C06Host {
  Witness
}

///|
priv enum C06KpHost {
  Witness
}

///|
priv enum C06ChainMid {
  Witness
}

///|
priv enum C06ChainEnd {
  Witness
}

///|
test "hardening_c06_o1_personal_to_secret_all_5_derived_defs" {
  let (auth_u, ent_u, (u_email, u_sec_same)) = @ontology.define_entity(
    C06Subj::Witness,
    "c06_subj",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="c06_subj",
        subject_path=["id"],
      )
      let d_sec = m.derived_secret_string("sec_email_copy")
      (em, d_sec)
    },
  )

  // 1. SameRowScalar: Personal(c06_subj) -> Secret MUST be rejected with Personal(c06_subj)
  let r_srs : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_srs", entities=[
        auth_u.build_spec(derived=[
          auth_u.define_derived(
            u_sec_same,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.field_expr(u_email),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_srs
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_subj",
        col="sec_email_copy",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // 2. Lookup: Personal(c06_subj) -> Secret MUST be rejected
  let (auth_c, _, (_c_u, c_sec_lkp, _c_ord, c_note)) = @ontology.define_entity(
    C06Child::Witness,
    "c06_child",
    fn(m) {
      let ufk = m.fact_ref(ent_u, "user_id")
      let dl = m.derived_secret_string("sec_lkp_email")
      let ord = m.fact_int("ord_seq")
      let nt = m.fact_personal_string("note_pii", subject_entity="c06_subj", subject_path=[
        "user_id",
      ])
      (ufk, dl, ord, nt)
    },
  )
  let r_lkp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_lkp", entities=[
        auth_u.build_spec(),
        auth_c.build_spec(
          foreign_keys=[
            {
              name: "fk_c06_c_u",
              child_fk_col: "user_id",
              target_entity: "c06_subj",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_c.define_derived(
              c_sec_lkp,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("user_id"),
                target_entity="c06_subj",
                target_col="email",
              ),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_lkp
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_child",
        col="sec_lkp_email",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // 3. Extremum: Personal(c06_subj) value_col -> Secret MUST be rejected
  let (auth_h, _, (h_sec_ext, h_sec_agg)) = @ontology.define_entity(
    C06Host::Witness,
    "c06_host",
    fn(m) {
      let de = m.derived_secret_string("sec_latest_note")
      let da = m.derived_secret_string("sec_filtered_cnt")
      (de, da)
    },
  )
  let r_ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_ext", entities=[
        auth_u.build_spec(),
        auth_c.build_spec(foreign_keys=[
          {
            name: "fk_c06_c_u2",
            child_fk_col: "user_id",
            target_entity: "c06_subj",
            parent_ref_col: "id",
          },
        ]),
        auth_h.build_spec(derived=[
          auth_h.define_derived(
            h_sec_ext,
            @ontology.DerivedDef::Extremum(
              source_entity="c06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              kind=@ontology.ExtremumKind::Latest,
              order_col="ord_seq",
              value_col="note_pii",
              filter=None,
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ext
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_host",
        col="sec_latest_note",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // 4. GroupAggregate (filter referencing Personal(c06_subj)) -> Secret MUST be rejected
  let r_agg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_agg", entities=[
        auth_u.build_spec(),
        auth_c.build_spec(foreign_keys=[
          {
            name: "fk_c06_c_u3",
            child_fk_col: "user_id",
            target_entity: "c06_subj",
            parent_ref_col: "id",
          },
        ]),
        auth_h.build_spec(derived=[
          auth_h.define_derived(
            h_sec_agg,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="c06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("user_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(c_note),
                  @ontology.Expr::LitString("vip"),
                ),
              ),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_agg
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_host",
        col="sec_filtered_cnt",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // 5. KeyedProjection: Personal(c06_subj) value_expr -> Secret MUST be rejected
  let (auth_kp, _, (_kp_id, kp_sec_val)) = @ontology.define_entity(
    C06KpHost::Witness,
    "c06_kp_host",
    fn(m) {
      let uid = m.fact_string("user_id")
      let dv = m.derived_secret_string("sec_kp_note")
      (uid, dv)
    },
  )
  let r_kp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_kp", entities=[
        auth_u.build_spec(),
        auth_c.build_spec(
          uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c06_c_uid",
              cols=ReadOnlyArray::from_array(["user_id"]),
            ),
          ],
          foreign_keys=[
            {
              name: "fk_c06_c_u4",
              child_fk_col: "user_id",
              target_entity: "c06_subj",
              parent_ref_col: "id",
            },
          ],
        ),
        auth_kp.build_spec(derived=[
          auth_kp.define_derived(
            kp_sec_val,
            @ontology.DerivedDef::keyed_projection(
              source_entity="c06_child",
              key_cols=["user_id"],
              value_expr=@ontology.field_expr(c_note),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kp
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_kp_host",
        col="sec_kp_note",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // 6. Multi-hop chain: Personal(c06_subj) -> Personal(c06_subj) -> Secret MUST be rejected
  let (auth_mid, ent_mid, (_m_u, m_pii_lkp)) = @ontology.define_entity(
    C06ChainMid::Witness,
    "c06_mid",
    fn(m) {
      let ufk = m.fact_ref(ent_u, "user_id")
      let dp = m.derived_personal_string(
        "mid_email",
        subject_entity="c06_subj",
        subject_path=["user_id"],
      )
      (ufk, dp)
    },
  )
  let (auth_end, _, (_e_m, e_sec_lkp, e_pii_lkp)) = @ontology.define_entity(
    C06ChainEnd::Witness,
    "c06_end",
    fn(m) {
      let mfk = m.fact_ref(ent_mid, "mid_id")
      let ds = m.derived_secret_string("end_sec_email")
      let dp = m.derived_personal_string(
        "end_pii_email",
        subject_entity="c06_subj",
        subject_path=["mid_id", "user_id"],
      )
      (mfk, ds, dp)
    },
  )
  let r_chain_bad : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_chain_bad", entities=[
        auth_u.build_spec(),
        auth_mid.build_spec(
          foreign_keys=[
            {
              name: "fk_c06_m_u",
              child_fk_col: "user_id",
              target_entity: "c06_subj",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_mid.define_derived(
              m_pii_lkp,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("user_id"),
                target_entity="c06_subj",
                target_col="email",
              ),
            ),
          ],
        ),
        auth_end.build_spec(
          foreign_keys=[
            {
              name: "fk_c06_e_m",
              child_fk_col: "mid_id",
              target_entity: "c06_mid",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_end.define_derived(
              e_sec_lkp,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("mid_id"),
                target_entity="c06_mid",
                target_col="mid_email",
              ),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_chain_bad
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_end",
        col="end_sec_email",
        required_sensitivity="Personal(c06_subj)",
        ..
      ),
    ),
  )

  // Positive control: Personal(c06_subj) -> Personal(c06_subj) -> Personal(c06_subj) compiles cleanly!
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new("m_c06_chain_ok", entities=[
      auth_u.build_spec(),
      auth_mid.build_spec(
        foreign_keys=[
          {
            name: "fk_c06_m_u2",
            child_fk_col: "user_id",
            target_entity: "c06_subj",
            parent_ref_col: "id",
          },
        ],
        derived=[
          auth_mid.define_derived(
            m_pii_lkp,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("user_id"),
              target_entity="c06_subj",
              target_col="email",
            ),
          ),
        ],
      ),
      auth_end.build_spec(
        foreign_keys=[
          {
            name: "fk_c06_e_m2",
            child_fk_col: "mid_id",
            target_entity: "c06_mid",
            parent_ref_col: "id",
          },
        ],
        derived=[
          auth_end.define_derived(
            e_pii_lkp,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("mid_id"),
              target_entity="c06_mid",
              target_col="mid_email",
            ),
          ),
        ],
      ),
    ]),
  ])
  let ep_ok = plan_ok.erasure_plan("c06_subj").unwrap()
  assert_eq(ep_ok.targets.length(), 3)
}

///|
priv enum C07CardBool {
  Witness
}

///|
priv enum C07CardDec {
  Witness
}

///|
priv enum C07CardOk {
  Witness
}

///|
test "hardening_c07_compile_time_cardinality_rejection_bool_and_small_decimal" {
  // 1. Non-null single-col UNIQUE Personal Bool MUST be rejected at compile time
  let (auth_b, _, _) = @ontology.define_entity(
    C07CardBool::Witness,
    "c07_card_bool",
    fn(m) {
      m.registered_personal_bool(
        "flag",
        subject_entity="c07_card_bool",
        subject_path=["id"],
        nullable=false,
      )
    },
  )
  let r_bool : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c07_cb", entities=[
        auth_b.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_c07_flag",
            cols=ReadOnlyArray::from_array(["flag"]),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_bool
    is Err(
      @plan.PlanError::InvalidPersonalSubjectPath(
        entity="c07_card_bool",
        col="flag",
        ..
      ),
    ),
  )

  // 2. Non-null single-col UNIQUE Personal Decimal(precision=2, scale=0) MUST be rejected
  let (auth_d, _, _) = @ontology.define_entity(
    C07CardDec::Witness,
    "c07_card_dec",
    fn(m) {
      m.registered_personal_decimal(
        "tiny_dec",
        precision=2,
        scale=0,
        subject_entity="c07_card_dec",
        subject_path=["id"],
        nullable=false,
      )
    },
  )
  let r_dec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c07_cd", entities=[
        auth_d.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_c07_tiny",
            cols=ReadOnlyArray::from_array(["tiny_dec"]),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_dec
    is Err(
      @plan.PlanError::InvalidPersonalSubjectPath(
        entity="c07_card_dec",
        col="tiny_dec",
        ..
      ),
    ),
  )

  // 3. Positive control: nullable Bool UNIQUE and Decimal(precision=3, scale=2) NOT NULL UNIQUE compile cleanly!
  let (auth_ok, _, _) = @ontology.define_entity(
    C07CardOk::Witness,
    "c07_card_ok",
    fn(m) {
      let b_null = m.registered_personal_bool(
        "opt_flag",
        subject_entity="c07_card_ok",
        subject_path=["id"],
        nullable=true,
      )
      let d3 = m.registered_personal_decimal(
        "dec3",
        precision=3,
        scale=2,
        subject_entity="c07_card_ok",
        subject_path=["id"],
        nullable=false,
      )
      (b_null, d3)
    },
  )
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new("m_c07_ok", entities=[
      auth_ok.build_spec(uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c07_opt_flag",
          cols=ReadOnlyArray::from_array(["opt_flag"]),
        ),
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c07_dec3",
          cols=ReadOnlyArray::from_array(["dec3"]),
        ),
      ]),
    ]),
  ])
  assert_true(plan_ok.erasure_plan("c07_card_ok") is Some(_))
}

///|
priv enum C07GateAlpha {
  Witness
}

///|
priv enum C07GateBeta {
  Witness
}

///|
priv enum C07GateChild {
  Witness
}

///|
priv enum C07GateUnrel {
  Witness
}

///|
priv enum C06KpKeySrc {
  Witness
}

///|
priv enum C06KpKeyHost {
  Witness
}

///|
test "hardening_c06_kp_host_key_sensitivity_and_c07_erasure_gate_planning_n06" {
  // 1. C-06: KeyedProjection verbatim-copied host key column MUST preserve Personal sensitivity
  let (auth_ks, ent_ks, (_ks_em, _ks_u)) = @ontology.define_entity(
    C06KpKeySrc::Witness,
    "c06_kp_ksrc",
    fn(m) {
      let em = m.fact_personal_string("email", subject_entity="c06_kp_ksrc", subject_path=[
        "id",
      ])
      let uid = m.fact_string("user_id")
      (em, uid)
    },
  )
  let (auth_kh, _, (_kh_u, _kh_em, kh_cnt)) = @ontology.define_entity(
    C06KpKeyHost::Witness,
    "c06_kp_khost",
    fn(m) {
      let uid = m.fact_ref(ent_ks, "user_id")
      // Deliberately Public key column `email` copying Personal `c06_kp_ksrc.email`
      let em = m.fact_string("email")
      let cnt = m.derived_personal_int("cnt", subject_entity="c06_kp_ksrc", subject_path=[
        "user_id",
      ])
      (uid, em, cnt)
    },
  )
  let r_kp_key : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c06_kpk", entities=[
        auth_ks.build_spec(),
        auth_kh.build_spec(
          foreign_keys=[
            {
              name: "fk_c06_kh_ks",
              child_fk_col: "user_id",
              target_entity: "c06_kp_ksrc",
              parent_ref_col: "id",
            },
          ],
          derived=[
            auth_kh.define_derived(
              kh_cnt,
              @ontology.DerivedDef::keyed_projection(
                source_entity="c06_kp_ksrc",
                key_cols=["user_id", "email"],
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
  assert_true(
    r_kp_key
    is Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c06_kp_khost",
        col="email",
        required_sensitivity="Personal(c06_kp_ksrc)",
        ..
      ),
    ),
  )

  // 2. C-07 + N-06: Erasure gate IDs (1..9999 lexical order), covered_entities, and
  //    required_erasure_gates (empty for unrelated entities; populated for covered entities & timers)
  let (auth_a, ent_a, a_em) = @ontology.define_entity(
    C07GateAlpha::Witness,
    "c07g_alpha",
    fn(m) {
      m.registered_personal_string("email", subject_entity="c07g_alpha", subject_path=[
        "id",
      ])
    },
  )
  let (auth_b, ent_b, b_em) = @ontology.define_entity(
    C07GateBeta::Witness,
    "c07g_beta",
    fn(m) {
      m.registered_personal_string("email", subject_entity="c07g_beta", subject_path=[
        "id",
      ])
    },
  )
  let (auth_ch, ent_ch, (_ch_a, _ch_b, ch_st, ch_due)) = @ontology.define_entity(
    C07GateChild::Witness,
    "c07g_child",
    fn(m) {
      let fa = m.fact_ref(ent_a, "alpha_id")
      let fb = m.fact_ref(ent_b, "beta_id")
      let st = m.state_col("state", states=["open", "done"], initial_states=[
        "open",
      ])
      let due = m.registered_timestamp("due_ms", nullable=true)
      (fa, fb, st, due)
    },
  )
  let (auth_u, _, u_v) = @ontology.define_entity(
    C07GateUnrel::Witness,
    "c07g_unrel",
    fn(m) { m.registered_int("v") },
  )
  let _ = (a_em, b_em, ch_due)
  let tr_unrel = auth_u.export_transition(
    "tu",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_u, u_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_ch_done = auth_ch.export_transition(
    "tcd",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_ch, ch_st, "done")]),
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c07g",
      entities=[
        auth_a.build_spec(),
        auth_b.build_spec(),
        auth_ch.build_spec(foreign_keys=[
          {
            name: "fk_c07g_a",
            child_fk_col: "alpha_id",
            target_entity: "c07g_alpha",
            parent_ref_col: "id",
          },
          {
            name: "fk_c07g_b",
            child_fk_col: "beta_id",
            target_entity: "c07g_beta",
            parent_ref_col: "id",
          },
        ]),
        auth_u.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("bump_unrel", actions=[
          @ontology.bind_action(
            "au",
            tr_unrel,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="u1"),
          ),
        ]),
        @ontology.InteractionDecl::new("close_child", actions=[
          @ontology.bind_action(
            "ac",
            tr_ch_done,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_c07g_ch",
          host=ent_ch,
          due_at_col="due_ms",
          transition=tr_ch_done,
          active_states=["open"],
          causal_root_entity=Some("c07g_child"),
        ),
      ],
    ),
  ])

  let ep_a = plan.erasure_plan("c07g_alpha").unwrap()
  let ep_b = plan.erasure_plan("c07g_beta").unwrap()
  assert_eq(ep_a.erasure_gate_id, 1L)
  assert_eq(ep_b.erasure_gate_id, 2L)
  assert_true(ep_a.erasure_gate_id < 10000L && ep_b.erasure_gate_id < 10000L)
  assert_true(ep_a.covered_entities.contains("c07g_child"))
  assert_true(ep_b.covered_entities.contains("c07g_child"))
  assert_false(ep_a.covered_entities.contains("c07g_unrel"))

  // Unrelated interaction gets ZERO erasure gates (zero extra SQL!)
  let ip_unrel = plan.interaction("bump_unrel").unwrap()
  assert_eq(ip_unrel.required_erasure_gates.length(), 0)

  // Shared child interaction gets BOTH erasure gates [1L, 2L] in strict ASC order!
  let ip_child = plan.interaction("close_child").unwrap()
  assert_eq(
    ip_child.required_erasure_gates,
    ReadOnlyArray::from_array([1L, 2L]),
  )

  // Synthetic timer interaction ALSO gets [1L, 2L]
  let tip = plan.timer_interaction_plan("tm_c07g_ch").unwrap()
  assert_eq(tip.required_erasure_gates, ReadOnlyArray::from_array([1L, 2L]))
}
