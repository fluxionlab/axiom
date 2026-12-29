///|
/// Hardening regression tests for `M-02 / S2.1` (`C-01..C-05` + `N-01`):
/// - `C-01`: `OrderSpec` (`TargetColOrder`/`CauseColOrder`/`ArgOrder`/`ConstOrder`) and
///   `param_expr` -> `Expr::ArgField` confidentiality propagation in `privacy_flow.mbt`.
/// - `C-02`: `TimerDecl` synthetic interactions (`on_transition` / `on_shared_transition`)
///   included in `validate_all_interactions_privacy_flow`.
/// - `C-03`: `OutboxDecl`, `ExternalProcessDecl`, and `TimerDecl` trigger `L_pc == 0` and
///   timing/subject/causal/state column confidentiality enforcement.
/// - `C-04` + `N-01`: Write-side `Expr::EntityCol` row-policy isolation blocking cross-tenant
///   reads from `entity_existence_level > 0` / `OnlyToExclude` / `CountOnly` entities even into
///   same-level restricted columns (`level 1 -> 1` and `level 1 -> 2`), while remaining
///   compatible with `entity_existence_level == 0` entities (`deact_user` pattern).
/// - `C-05`: Write-side `Expr::VisibleOr` full confidentiality propagation (`Secret`, `Personal`,
///   `shows_cols`-hidden, `CountOnly`, row-policy `EntityCol`) preventing `Personal -> Public`
///   downgrade while preserving read-side `VisibleOr` (`Q2`).

///|
priv enum C01Ent {
  Witness
}

///|
priv enum C01Cause {
  Witness
}

///|
priv enum C02Job {
  Witness
}

///|
priv enum C02Sink {
  Witness
}

///|
priv enum C03Host {
  Witness
}

///|
priv enum C04TenantDoc {
  Witness
}

///|
priv enum C04Target {
  Witness
}

///|
priv enum C04PubUser {
  Witness
}

///|
priv enum C04Excl {
  Witness
}

///|
priv enum C04CountOnly {
  Witness
}

///|
priv enum C05User {
  Witness
}

///|
priv enum C05CountOnly {
  Witness
}

///|
priv enum C8AdvDoc {
  Witness
}

///|
priv enum C8AdvTok {
  Witness
}

///|
priv enum C8AdvExcl {
  Witness
}

///|
priv enum C8AdvTgt {
  Witness
}

///|
priv enum C8KobHost {
  Witness
}

///|
priv enum C8KobCause {
  Witness
}

///|
priv enum C8KobSink {
  Witness
}

///|
fn c_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
test "hardening_c01: OrderSpec (TargetColOrder/CauseColOrder/ArgOrder) and param_expr -> ArgField propagate confidentiality into L_pc" {
  let (auth_e, _, (e_pub, e_sec_rank, e_pers_rank, e_state)) = @ontology.define_entity(
    C01Ent::Witness,
    "c01_ent",
    fn(m) {
      let pb = m.registered_string("pub_winner")
      let sr = m.registered_secret_string("sec_rank")
      let pr = m.registered_personal_string(
        "pers_rank",
        subject_entity="c01_ent",
        subject_path=["id"],
      )
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      (pb, sr, pr, st)
    },
  )
  let (auth_c, ent_c, (c_sec_prio, c_pub_prio, c_state)) = @ontology.define_entity(
    C01Cause::Witness,
    "c01_cause",
    fn(m) {
      let sp = m.registered_secret_string("sec_prio")
      let pp = m.registered_int("pub_prio")
      let st = m.state_col("state", states=["init", "fired"], initial_states=[
        "init",
      ])
      (sp, pp, st)
    },
  )

  let tr_write_pub = auth_e.export_transition(
    "tr_write_pub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_pub, @ontology.Expr::LitString("won")),
    ]),
  )
  let tr_arg_to_pub = auth_e.export_transition(
    "tr_arg_to_pub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_pub, @ontology.Expr::ArgField("val")),
    ]),
  )
  let tr_arg_refuse = auth_e.export_transition(
    "tr_arg_refuse",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::ArgField("val"),
        @ontology.Expr::LitString("trigger"),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="LEAK_REFUSE",
        branch_ordinal=0,
      ),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_fire_cause = auth_c.export_transition(
    "tr_fire_cause",
    from_states=Some(["init"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_state, "fired")]),
  )
  let _ = (e_state, c_sec_prio, c_pub_prio)

  let e_spec = auth_e.build_spec()
  let c_spec = auth_c.build_spec()
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  // 1a. TargetColOrder on Secret column writing Public column -> rejected
  let r_tco_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_tco_sec", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_tco_sec",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_write_pub,
              match_spec=id_match,
              order=Some(@ontology.OrderSpec::TargetColOrder(col="sec_rank")),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tco_sec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 1b. TargetColOrder on Personal column writing Public column -> rejected
  let r_tco_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_tco_pers", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_tco_pers",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_write_pub,
              match_spec=id_match,
              order=Some(@ontology.OrderSpec::TargetColOrder(col="pers_rank")),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tco_pers is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. CascadeRuleDecl CauseColOrder on Secret column writing Public column -> rejected
  let r_cco_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c01_cco_sec",
        entities=[e_spec, c_spec],
        interactions=[
          @ontology.InteractionDecl::new(
            "fire_c",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ac", tr_fire_cause, match_spec=id_match),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_cco",
            ent_c,
            cause_state="fired",
            tr_write_pub,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="sec_prio")),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_cco_sec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. ArgOrder referencing Secret column writing Public column -> rejected
  let r_ao_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_ao_sec", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_ao_sec",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_write_pub,
              match_spec=id_match,
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.field_expr(e_sec_rank),
                ),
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
    r_ao_sec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. ActionDecl param_expr=Secret -> ArgField written to Public column -> rejected
  let r_pe_body : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_pe_body", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_pe_body",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_arg_to_pub,
              match_spec=id_match,
              param_expr=Some(@ontology.field_expr(e_sec_rank)),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_pe_body is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. ActionDecl param_expr=Personal -> ArgOrder(ArgField) driving Public write -> rejected
  let r_pe_argord : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_pe_argord", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_pe_argord",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_write_pub,
              match_spec=id_match,
              param_expr=Some(@ontology.field_expr(e_pers_rank)),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::ArgField("val"),
                ),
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
    r_pe_argord is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. ActionDecl param_expr=Secret -> ArgField in Branch -> Refuse -> rejected
  let r_pe_refuse : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c01_pe_refuse", entities=[e_spec], interactions=[
        @ontology.InteractionDecl::new(
          "act_pe_refuse",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              tr_arg_refuse,
              match_spec=id_match,
              param_expr=Some(@ontology.field_expr(e_sec_rank)),
            ),
          ],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_pe_refuse is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 7. CascadeRuleDecl param_expr=CauseCol(Secret) -> ArgField written to Public column -> rejected
  let r_rule_pe : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c01_rule_pe",
        entities=[e_spec, c_spec],
        interactions=[
          @ontology.InteractionDecl::new(
            "fire_c",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ac", tr_fire_cause, match_spec=id_match),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_pe",
            ent_c,
            cause_state="fired",
            tr_arg_to_pub,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
            param_expr=Some(@ontology.cause_field_expr(c_sec_prio)),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_rule_pe is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 8. Positive control: ConstOrder + public CauseColOrder + public param_expr compile cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c01_ok",
      entities=[e_spec, c_spec],
      interactions=[
        @ontology.InteractionDecl::new(
          "act_ok",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_ok",
              tr_arg_to_pub,
              match_spec=id_match,
              param_expr=Some(@ontology.Expr::LitString("safe")),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
            @ontology.bind_action("ac_ok", tr_fire_cause, match_spec=id_match),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_ok",
          ent_c,
          cause_state="fired",
          tr_write_pub,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="e1"),
          order=Some(@ontology.OrderSpec::CauseColOrder(col="pub_prio")),
        ),
      ],
    ),
  ])
}

///|
test "hardening_c02: TimerDecl synthetic interactions (on_transition and on_shared_transition) are checked by privacy_flow" {
  let (auth_j, ent_j, (j_pub, j_sec, j_due, j_state)) = @ontology.define_entity(
    C02Job::Witness,
    "c02_job",
    fn(m) {
      let pb = m.registered_string("pub_out")
      let sc = m.registered_secret_string("sec_tok")
      let due = m.registered_timestamp("due_at", nullable=true)
      let st = m.state_col("state", states=["pending", "expired", "done"], initial_states=[
        "pending",
      ])
      (pb, sc, due, st)
    },
  )
  let (auth_s, _, s_pub) = @ontology.define_entity(
    C02Sink::Witness,
    "c02_sink",
    fn(m) { m.registered_string("leaked") },
  )
  let _ = j_due

  let tr_leak_direct = auth_j.export_transition(
    "tr_leak_direct",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_j, j_state, "expired"),
      @ontology.patch_set(auth_j, j_pub, @ontology.field_expr(j_sec)),
    ]),
  )
  let st_leak_shared = auth_j.export_shared_transition(
    "st_leak_shared",
    from_states=Some(["pending"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(j_sec),
        @ontology.Expr::LitString("flag"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_j, j_state, "expired"),
        @ontology.patch_set(auth_j, j_pub, @ontology.Expr::LitString("yes")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_leak_param_expr = auth_j.export_transition(
    "tr_leak_param_expr",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_j, j_state, "expired"),
      @ontology.patch_set(auth_j, j_pub, @ontology.Expr::ArgField("x")),
    ]),
  )
  let tr_clean_expire = auth_j.export_transition(
    "tr_clean_expire",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_j, j_state, "expired"),
    ]),
  )
  let b_sink_leak = auth_s.export_birth(
    "b_sink_leak",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_s, s_pub, @ontology.cause_field_expr(j_sec)),
    ]),
  )

  let j_spec = auth_j.build_spec()
  let s_spec = auth_s.build_spec()

  // 1. TimerDecl::on_transition directly copying Secret -> Public -> rejected
  let r_tm_direct : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c02_direct", entities=[j_spec], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_leak_direct",
          host=ent_j,
          due_at_col="due_at",
          transition=tr_leak_direct,
          active_states=["pending"],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_direct is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. TimerDecl::on_shared_transition branching on Secret -> Public -> rejected
  let r_tm_shared : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c02_shared", entities=[j_spec], timers=[
        @ontology.TimerDecl::on_shared_transition(
          name="tm_leak_shared",
          host=ent_j,
          due_at_col="due_at",
          transition=st_leak_shared,
          active_states=["pending"],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_shared is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. TimerDecl::on_transition with param_expr=Secret -> ArgField -> Public -> rejected
  let r_tm_pe : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c02_pe", entities=[j_spec], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_leak_pe",
          host=ent_j,
          due_at_col="due_at",
          transition=tr_leak_param_expr,
          active_states=["pending"],
          param_expr=Some(@ontology.field_expr(j_sec)),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_pe is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. TimerDecl::on_transition triggering cascade rule that leaks Secret -> Public -> rejected
  let r_tm_casc : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c02_casc",
        entities=[j_spec, s_spec],
        cascade_rules=[
          @ontology.bind_birth_on_enter(
            "r_sink",
            ent_j,
            cause_state="expired",
            b_sink_leak,
            id_expr=@ontology.Expr::CausePk,
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_casc_leak",
            host=ent_j,
            due_at_col="due_at",
            transition=tr_clean_expire,
            active_states=["pending"],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_casc is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. Positive control: clean synthetic timer compiles
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_c02_ok", entities=[j_spec], timers=[
      @ontology.TimerDecl::on_transition(
        name="tm_ok",
        host=ent_j,
        due_at_col="due_at",
        transition=tr_clean_expire,
        active_states=["pending"],
      ),
    ]),
  ])
}

///|
test "hardening_c03: OutboxDecl, ExternalProcessDecl, and TimerDecl reject confidential L_pc triggers and confidential/hidden fields" {
  let (
    auth_h,
    ent_h,
    (
      h_owner,
      h_pub,
      h_hidden_subj,
      h_pers,
      h_sec,
      h_due,
      h_src_ts,
      h_tz_pers,
      h_state,
    ),
  ) = @ontology.define_entity(C03Host::Witness, "c03_host", fn(m) {
    let ow = m.fact_string("owner_id")
    let pb = m.registered_string("pub_col")
    let hs = m.registered_string("hidden_subj")
    let ps = m.registered_personal_string(
      "pers_flag",
      subject_entity="c03_host",
      subject_path=["id"],
    )
    let sc = m.registered_secret_string("sec_val")
    let due = m.registered_timestamp("due_at", nullable=true)
    let sts = m.registered_timestamp("src_ts", nullable=true)
    let tzp = m.registered_personal_string(
      "tz_pers",
      subject_entity="c03_host",
      subject_path=["id"],
      nullable=true,
    )
    let st = m.state_col("state", states=["open", "alert", "done"], initial_states=[
      "open",
    ])
    (ow, pb, hs, ps, sc, due, sts, tzp, st)
  })
  let _ = (h_pub, h_hidden_subj, h_src_ts, h_tz_pers)

  // Owner-only row policy: entity_existence_level == 1, hides `hidden_subj`, `src_ts`, `_version`, and `state`
  let pol_hide_state_and_ver = @ontology.PolicySpec::new(
    name="pol_c03_owner",
    entity="c03_host",
    shows_cols=["owner_id", "pub_col", "due_at"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c03_host", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  // Owner-only row policy that keeps `state` visible, hides `hidden_subj` & `_version`
  let pol_vis_state = @ontology.PolicySpec::new(
    name="pol_c03_vis_state",
    entity="c03_host",
    shows_cols=["owner_id", "pub_col", "state", "due_at"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c03_host", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )

  let b_cond_pers_born = auth_h.export_birth(
    "b_cond_pers_born",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("yes"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_h, h_owner, @ontology.Expr::Param("owner")),
        @ontology.birth_set(auth_h, h_pers, @ontology.Expr::LitString("yes")),
        @ontology.birth_state(auth_h, h_state, "open"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  // Enters `alert` under Personal condition (when `state` is hidden -> base write L=1 <= 1 passes!)
  let tr_pers_alert = auth_h.export_transition(
    "tr_pers_alert",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("go"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_state, "alert"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  // Symmetric Secret update (passes base write checks, but bumps entity_update_pc=2 -> leaks trigger_on_enter_only=false!)
  let tr_sym_sec_upd = auth_h.export_transition(
    "tr_sym_sec_upd",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_sec),
        @ontology.Expr::LitString("a"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_sec, @ontology.Expr::LitString("b")),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_sec, @ontology.Expr::LitString("c")),
      ]),
    ),
  )
  let tr_clean_done = auth_h.export_transition(
    "tr_clean_done",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_state, "done")]),
  )
  // Writes `due_at` (hidden by policy -> L=1 <= 1) under Personal branch -> leaks Timer schedule!
  let tr_pers_due = auth_h.export_transition(
    "tr_pers_due",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("soon"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_due, @ontology.Expr::LitInt(1000L)),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_due, @ontology.Expr::LitInt(9000L)),
      ]),
    ),
  )

  let h_spec = auth_h.build_spec()
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  // 1. Outbox(trigger_on_born=true) driven by Personal-conditional birth (L_pc=1) -> rejected
  let r_ob_born : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ob_born",
        entities=[h_spec],
        policies=[pol_vis_state],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_cond",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("owner", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                b_cond_pers_born,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_born",
            topic="t.born",
            source_entity="c03_host",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ob_born is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. Outbox(trigger_state=Some("alert")) entered under Personal condition on hidden state -> rejected
  let r_ob_state : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ob_state",
        entities=[h_spec],
        policies=[pol_hide_state_and_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "alert_cond",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("aa", tr_pers_alert, match_spec=id_match),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_alert",
            topic="t.alert",
            source_entity="c03_host",
            trigger_state=Some("alert"),
            trigger_on_enter_only=true,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ob_state is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. Outbox(trigger_on_enter_only=false) with entity_update_pc > 0 -> rejected
  let r_ob_upd : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ob_upd",
        entities=[h_spec],
        interactions=[
          @ontology.InteractionDecl::new(
            "sym_sec",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("as", tr_sym_sec_upd, match_spec=id_match),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_upd",
            topic="t.upd",
            source_entity="c03_host",
            trigger_state=Some("open"),
            trigger_on_enter_only=false,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ob_upd is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. Outbox with hidden `subject_id_col` -> OutboxColumnNotVisible
  let r_ob_subj : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ob_subj",
        entities=[h_spec],
        policies=[pol_vis_state],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_hid_subj",
            topic="t.hs",
            source_entity="c03_host",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_pub)],
            subject_id_col=Some("hidden_subj"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ob_subj
    is Err(@plan.PlanError::OutboxColumnNotVisible(col="hidden_subj", ..)),
  )

  // 5. ExternalProcess(trigger_on_born=true) driven by Personal-conditional birth (L_pc=1) -> rejected
  let r_ep_born : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ep_born",
        entities=[h_spec],
        policies=[pol_vis_state],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_cond",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("owner", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                b_cond_pers_born,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_born",
            host_entity="c03_host",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ep_born is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. ExternalProcess with hidden `subject_id_col` -> ExternalProcessColumnNotVisible
  let r_ep_subj : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_ep_subj",
        entities=[h_spec],
        policies=[pol_vis_state],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_hid_subj",
            host_entity="c03_host",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(h_pub)],
            subject_id_col=Some("hidden_subj"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ep_subj
    is Err(
      @plan.PlanError::ExternalProcessColumnNotVisible(col="hidden_subj", ..),
    ),
  )

  // 7. TimerDecl with Personal `timezone_col` -> ImplicitConfidentialControlFlowLeak
  let r_tm_tz_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c03_tm_tz", entities=[h_spec], timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_tz_pers",
          host=ent_h,
          due_at_col="due_at",
          transition=tr_clean_done,
          active_states=["open"],
          schedule=@ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col="src_ts",
            fixed_timezone=None,
            timezone_col=Some("tz_pers"),
            day_offset=1L,
            cutover_minute=0L,
          ),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_tz_pers
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 8. TimerDecl with shows_cols-hidden `source_ts_col` -> ImplicitConfidentialControlFlowLeak
  let r_tm_src_hid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_tm_src",
        entities=[h_spec],
        policies=[pol_vis_state],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_src_hid",
            host=ent_h,
            due_at_col="due_at",
            transition=tr_clean_done,
            active_states=["open"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="src_ts",
              delay_ms=60000L,
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_src_hid
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 9. TimerDecl whose `due_at_col` is written under Personal control flow -> rejected
  let pol_hide_due = @ontology.PolicySpec::new(
    name="pol_hide_due",
    entity="c03_host",
    shows_cols=["owner_id", "pub_col", "state"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_tm_due_pc : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_tm_due_pc",
        entities=[h_spec],
        policies=[pol_hide_due],
        interactions=[
          @ontology.InteractionDecl::new(
            "set_due_pers",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ad", tr_pers_due, match_spec=id_match),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_due_pc",
            host=ent_h,
            due_at_col="due_at",
            transition=tr_clean_done,
            active_states=["open"],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_due_pc is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 10. TimerDecl whose host is born under Personal control flow -> rejected
  let r_tm_born_pc : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c03_tm_born_pc",
        entities=[h_spec],
        policies=[pol_vis_state],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_cond",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("owner", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                b_cond_pers_born,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_born_pc",
            host=ent_h,
            due_at_col="due_at",
            transition=tr_clean_done,
            active_states=["open"],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_tm_born_pc
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )
}

///|
test "hardening_c04_n01: write-side EntityCol blocks cross-tenant reads from row-policy entities (public target, caller_policy, extra_filter, ArgOrder, param_expr, GateDecl) while allowing level 0" {
  let (auth_doc, _, (d_owner, d_title)) = @ontology.define_entity(
    C04TenantDoc::Witness,
    "c04_doc",
    fn(m) {
      let ow = m.fact_string("owner_id")
      let tt = m.registered_string("title")
      (ow, tt)
    },
  )
  let (auth_tgt, _, (t_pub, t_state)) = @ontology.define_entity(
    C04Target::Witness,
    "c04_tgt",
    fn(m) {
      let pb = m.registered_string("pub_copy")
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      (pb, st)
    },
  )
  let (auth_pu, _, (pu_state, pu_email)) = @ontology.define_entity(
    C04PubUser::Witness,
    "c04_pub_user",
    fn(m) {
      let st = m.state_col("state", states=["active", "off"], initial_states=[
        "active",
      ])
      let em = m.registered_personal_string(
        "email",
        subject_entity="c04_pub_user",
        subject_path=["id"],
      )
      (st, em)
    },
  )
  let _ = (d_owner, d_title, pu_state, pu_email)

  let pol_doc_tenant = @ontology.PolicySpec::new(
    name="pol_c04_doc_owner",
    entity="c04_doc",
    shows_cols=["owner_id", "title"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c04_doc", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  // Like `deact_user`: entity_existence_level == 0 because `pol_pu_pub` is AllowAll!
  let pol_pu_self = @ontology.PolicySpec::new(
    name="pol_c04_pu_self",
    entity="c04_pub_user",
    shows_cols=["state", "email"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c04_pub_user", col="id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_pu_pub = @ontology.PolicySpec::new(
    name="pol_c04_pu_pub",
    entity="c04_pub_user",
    shows_cols=["state"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  let ec_doc_title = @ontology.Expr::EntityCol(
    entity="c04_doc",
    row_id_expr=@ontology.Expr::Param("doc_id"),
    col="title",
  )
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )
  let doc_spec = auth_doc.build_spec()
  let tgt_spec = auth_tgt.build_spec()
  let pu_spec = auth_pu.build_spec()

  // 1. EntityCol from row-policy entity -> Public column (level 1 -> 0) -> rejected
  let tr_copy_pub = auth_tgt.export_transition(
    "tr_copy_pub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pub, ec_doc_title),
    ]),
  )
  let r_1_0 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_1_0",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_pub",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_pub, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1_0 is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. EntityCol in caller_policy targeting row-policy entity -> rejected
  let tr_noop = auth_tgt.export_transition(
    "tr_noop",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pub, @ontology.Expr::LitString("ok")),
    ]),
  )
  let r_cp_ec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_cp",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_doc",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  ec_doc_title,
                  @ontology.Expr::LitString("secret-plan"),
                ),
              ),
            ),
            actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_cp_ec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. EntityCol in extra_filter / ArgOrder / param_expr / GateDecl.predicate -> rejected
  let r_ef_ec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_ef",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_ef",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a",
                tr_noop,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=Some(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      ec_doc_title,
                      @ontology.Expr::LitString("x"),
                    ),
                  ),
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
    r_ef_ec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  let tr_close_tgt = auth_tgt.export_transition(
    "tr_close_tgt",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_tgt, t_state, "closed"),
    ]),
  )
  let g_doc_ec = auth_tgt.define_gate(
    "g_doc_ec",
    entered_state="closed",
    refusal_code="DOC_GATE",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="c04_doc",
        row_id_expr=@ontology.Expr::LitString("d1"),
        col="title",
      ),
      @ontology.Expr::LitString("x"),
    ),
  )
  let r_gate_ec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_gate",
        entities=[doc_spec, auth_tgt.build_spec(gates=[g_doc_ec])],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "close_t",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a", tr_close_tgt, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_gate_ec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. Positive control (deactivation_vertical_slice compatibility):
  //    EntityCol in caller_policy on entity_existence_level == 0 (`pol_pu_pub = AllowAll`) compiles cleanly!
  //    And explicit `declassified_cols` on row-policy EntityCol also compiles cleanly!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c04_ok",
      entities=[pu_spec, doc_spec, tgt_spec],
      policies=[pol_pu_self, pol_pu_pub, pol_doc_tenant],
      interactions=[
        @ontology.InteractionDecl::new(
          "check_pub_user_active",
          params=[
            c_param("id", @ontology.ColumnValueType::Text),
            c_param("uid", @ontology.ColumnValueType::Text),
          ],
          caller_policy=Some(
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::EntityCol(
                  entity="c04_pub_user",
                  row_id_expr=@ontology.Expr::Param("uid"),
                  col="state",
                ),
                @ontology.Expr::LitString("active"),
              ),
            ),
          ),
          actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
        ),
        @ontology.InteractionDecl::new(
          "copy_doc_declassified",
          params=[
            c_param("id", @ontology.ColumnValueType::Text),
            c_param("doc_id", @ontology.ColumnValueType::Text),
          ],
          declassified_cols=[@ontology.ColRef::new("c04_doc", "title")],
          actions=[
            @ontology.bind_action("a2", tr_copy_pub, match_spec=id_match),
          ],
        ),
      ],
    ),
  ])
}

///|
test "hardening_c04_n01_same_level: write-side EntityCol blocks cross-tenant reads even into level 1 (Personal/hidden) and level 2 (Secret), plus OnlyToExclude and CountOnly" {
  let (auth_doc, _, (d_owner, d_title)) = @ontology.define_entity(
    C04TenantDoc::Witness,
    "c04_doc",
    fn(m) {
      let ow = m.fact_string("owner_id")
      let tt = m.registered_string("title")
      (ow, tt)
    },
  )
  let (auth_tgt, _, (t_pub, t_pers, t_hidden, t_sec)) = @ontology.define_entity(
    C04Target::Witness,
    "c04_tgt",
    fn(m) {
      let pb = m.registered_string("pub_copy")
      let ps = m.registered_personal_string(
        "pers_copy",
        subject_entity="c04_tgt",
        subject_path=["id"],
      )
      let hd = m.registered_string("hidden_copy")
      let sc = m.registered_secret_string("sec_copy")
      (pb, ps, hd, sc)
    },
  )
  let (auth_ex, _, (ex_flag, ex_val)) = @ontology.define_entity(
    C04Excl::Witness,
    "c04_excl",
    fn(m) {
      let fl = m.registered_bool("is_excluded")
      let vl = m.registered_string("val")
      (fl, vl)
    },
  )
  let (auth_co, _, co_val) = @ontology.define_entity(
    C04CountOnly::Witness,
    "c04_co",
    fn(m) { m.registered_string("val") },
  )
  let _ = (d_owner, d_title, t_pub, ex_flag, ex_val, co_val)

  let pol_doc_tenant = @ontology.PolicySpec::new(
    name="pol_c04_doc_owner",
    entity="c04_doc",
    shows_cols=["owner_id", "title"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c04_doc", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_tgt_hide = @ontology.PolicySpec::new(
    name="pol_c04_tgt_pub",
    entity="c04_tgt",
    shows_cols=["pub_copy"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_ex_allow = @ontology.PolicySpec::new(
    name="pol_c04_ex_allow",
    entity="c04_excl",
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_ex_excl = @ontology.PolicySpec::new(
    name="pol_c04_ex_excl",
    entity="c04_excl",
    mode=@ontology.PolicyMode::OnlyToExclude,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::TargetCol(entity="c04_excl", col="is_excluded"),
    ),
  )
  let pol_co = @ontology.PolicySpec::new(
    name="pol_c04_co",
    entity="c04_co",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  let ec_doc_title = @ontology.Expr::EntityCol(
    entity="c04_doc",
    row_id_expr=@ontology.Expr::Param("doc_id"),
    col="title",
  )
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )
  let doc_spec = auth_doc.build_spec()
  let tgt_spec = auth_tgt.build_spec()
  let ex_spec = auth_ex.build_spec()
  let co_spec = auth_co.build_spec()

  // 1. N-01: EntityCol from row-policy entity -> Personal column (level 1 -> 1) -> MUST BE REJECTED!
  let tr_copy_pers = auth_tgt.export_transition(
    "tr_copy_pers",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pers, ec_doc_title),
    ]),
  )
  let r_1_1_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_1_1_pers",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_pers",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_pers, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1_1_pers is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. N-01: EntityCol from row-policy entity -> shows_cols-hidden column (level 1 -> 1) -> MUST BE REJECTED!
  let tr_copy_hid = auth_tgt.export_transition(
    "tr_copy_hid",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_hidden, ec_doc_title),
    ]),
  )
  let r_1_1_hid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_1_1_hid",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant, pol_tgt_hide],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_hid",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_hid, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1_1_hid is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. N-01: EntityCol from row-policy entity -> Secret column (level 1 -> 2) -> MUST BE REJECTED!
  let tr_copy_sec = auth_tgt.export_transition(
    "tr_copy_sec",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_sec, ec_doc_title),
    ]),
  )
  let r_1_2_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_1_2_sec",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_tenant],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_sec",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_sec, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1_2_sec is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. EntityCol from OnlyToExclude entity (even with AllowAll) -> Personal column -> rejected
  let tr_copy_excl = auth_tgt.export_transition(
    "tr_copy_excl",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_tgt,
        t_pers,
        @ontology.Expr::EntityCol(
          entity="c04_excl",
          row_id_expr=@ontology.Expr::Param("ex_id"),
          col="val",
        ),
      ),
    ]),
  )
  let r_excl : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_excl",
        entities=[ex_spec, tgt_spec],
        policies=[pol_ex_allow, pol_ex_excl],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_excl",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("ex_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_excl, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_excl is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. EntityCol from CountOnly entity -> Personal column -> rejected
  let tr_copy_co = auth_tgt.export_transition(
    "tr_copy_co",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_tgt,
        t_pers,
        @ontology.Expr::EntityCol(
          entity="c04_co",
          row_id_expr=@ontology.Expr::Param("co_id"),
          col="val",
        ),
      ),
    ]),
  )
  let r_co : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_co",
        entities=[co_spec, tgt_spec],
        policies=[pol_co],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_co",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("co_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_co, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_co is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. Cross-subject EntityCol on AllowAll entity reading Personal/hidden column into Personal target (level 1 -> 1) -> rejected
  let (auth_pu2, _, (pu2_st, pu2_em)) = @ontology.define_entity(
    C04PubUser::Witness,
    "c04_pu2",
    fn(m) {
      let st = m.state_col("state", states=["active", "off"], initial_states=[
        "active",
      ])
      let em = m.registered_personal_string("email", subject_entity="c04_pu2", subject_path=[
        "id",
      ])
      (st, em)
    },
  )
  let _ = (pu2_st, pu2_em)
  let tr_steal_pu2_email = auth_tgt.export_transition(
    "tr_steal_pu2_email",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_tgt,
        t_pers,
        @ontology.Expr::EntityCol(
          entity="c04_pu2",
          row_id_expr=@ontology.Expr::Param("uid"),
          col="email",
        ),
      ),
    ]),
  )
  let r_pu2_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_pu2_pers",
        entities=[auth_pu2.build_spec(), tgt_spec],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_pu2_pub",
            entity="c04_pu2",
            shows_cols=["state"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_pu2_self",
            entity="c04_pu2",
            shows_cols=["state", "email"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c04_pu2", col="id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_pu2_email",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("uid", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a",
                tr_steal_pu2_email,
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
    r_pu2_pers is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )
}

///|
test "hardening_c05: write-side VisibleOr blocks Personal, shows_cols-hidden, CountOnly, and row-policy downgrade while keeping read-side Q2 VisibleOr intact" {
  let (auth_u, _, (u_pub, u_email, u_hidden, u_owner)) = @ontology.define_entity(
    C05User::Witness,
    "c05_user",
    fn(m) {
      let pb = m.registered_string("pub_bio")
      let em = m.registered_personal_string(
        "email",
        subject_entity="c05_user",
        subject_path=["id"],
      )
      let hd = m.registered_string("admin_note")
      let ow = m.fact_string("owner_id")
      (pb, em, hd, ow)
    },
  )
  let (auth_co, _, _co_v) = @ontology.define_entity(
    C05CountOnly::Witness,
    "c05_co",
    fn(m) { m.registered_string("v") },
  )
  let _ = u_owner

  let pol_pub = @ontology.PolicySpec::new(
    name="pol_c05_pub",
    entity="c05_user",
    shows_cols=["pub_bio"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_owner = @ontology.PolicySpec::new(
    name="pol_c05_owner",
    entity="c05_user",
    shows_cols=["pub_bio", "email", "admin_note"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c05_user", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_co = @ontology.PolicySpec::new(
    name="pol_c05_co",
    entity="c05_co",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  let u_spec = auth_u.build_spec()
  let co_spec = auth_co.build_spec()
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  // 1. Write-side VisibleOr copying Personal `email` -> Public `pub_bio` -> rejected!
  let tr_vo_pers = auth_u.export_transition(
    "tr_vo_pers",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_u,
        u_pub,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.field_expr(u_email),
          fallback=@ontology.Expr::LitString("REDACTED"),
        ),
      ),
    ]),
  )
  let r_vo_pers : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_c05_pers", entities=[u_spec], interactions=[
        @ontology.InteractionDecl::new(
          "leak_email_vo",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          actions=[@ontology.bind_action("a", tr_vo_pers, match_spec=id_match)],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_vo_pers is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. Write-side VisibleOr copying shows_cols-hidden `admin_note` -> Public `pub_bio` -> rejected!
  let tr_vo_hid = auth_u.export_transition(
    "tr_vo_hid",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_u,
        u_pub,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.field_expr(u_hidden),
          fallback=@ontology.Expr::LitString("REDACTED"),
        ),
      ),
    ]),
  )
  let r_vo_hid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c05_hid",
        entities=[u_spec],
        policies=[pol_pub, pol_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "leak_hid_vo",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("a", tr_vo_hid, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_vo_hid is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. Write-side VisibleOr reading CountOnly `"id"` -> Public `pub_bio` -> rejected!
  let tr_vo_co = auth_u.export_transition(
    "tr_vo_co",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_u,
        u_pub,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::EntityCol(
            entity="c05_co",
            row_id_expr=@ontology.Expr::LitString("k1"),
            col="id",
          ),
          fallback=@ontology.Expr::LitString("REDACTED"),
        ),
      ),
    ]),
  )
  let r_vo_co : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c05_co",
        entities=[u_spec, co_spec],
        policies=[pol_co],
        interactions=[
          @ontology.InteractionDecl::new(
            "leak_co_vo",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("a", tr_vo_co, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_vo_co is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. Positive control: read-side Q2 VisibleOr over Personal & shows_cols-hidden columns still compiles cleanly!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c05_read_ok",
      entities=[u_spec],
      policies=[pol_pub, pol_owner],
      queries=[
        @ontology.QuerySpec::new(
          name="q_user_vo",
          entity="c05_user",
          projections=[@ontology.project_field(u_pub)],
          computed_projections=[
            (
              "email_vo",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="c05_user",
                  col="email",
                ),
                fallback=@ontology.Expr::LitString("[masked]"),
              ),
            ),
            (
              "note_vo",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="c05_user",
                  col="admin_note",
                ),
                fallback=@ontology.Expr::LitString("[masked]"),
              ),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
test "hardening_def_c8_01: Allow(restricted)+CountOnly(AllowAll), OnlyBy+CountOnly(AllowAll), and AllowAll+OnlyToExclude block write-side EntityCol and caller_policy Has" {
  let (auth_doc, _, (d_owner, d_title)) = @ontology.define_entity(
    C8AdvDoc::Witness,
    "c8_adv_doc",
    fn(m) {
      let ow = m.fact_string("owner_id")
      let tt = m.registered_string("title")
      (ow, tt)
    },
  )
  let (auth_tok, _, (tk_token, tk_val)) = @ontology.define_entity(
    C8AdvTok::Witness,
    "c8_adv_tok",
    fn(m) {
      let tk = m.fact_string("token")
      let vl = m.registered_string("val")
      (tk, vl)
    },
  )
  let (auth_ex, _, (ex_flag, ex_title)) = @ontology.define_entity(
    C8AdvExcl::Witness,
    "c8_adv_ex",
    fn(m) {
      let fl = m.registered_bool("is_excluded")
      let tt = m.registered_string("title")
      (fl, tt)
    },
  )
  let (auth_tgt, _, (t_pub, t_pers)) = @ontology.define_entity(
    C8AdvTgt::Witness,
    "c8_adv_tgt",
    fn(m) {
      let pb = m.registered_string("pub_out")
      let ps = m.registered_personal_string(
        "pers_out",
        subject_entity="c8_adv_tgt",
        subject_path=["id"],
      )
      (pb, ps)
    },
  )
  let _ = (d_owner, d_title, tk_token, tk_val, ex_flag, ex_title)

  let doc_spec = auth_doc.build_spec()
  let tok_spec = auth_tok.build_spec()
  let ex_spec = auth_ex.build_spec()
  let tgt_spec = auth_tgt.build_spec()

  let pol_doc_owner = @ontology.PolicySpec::new(
    name="pol_c8_doc_owner",
    entity="c8_adv_doc",
    shows_cols=["owner_id", "title"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c8_adv_doc", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_doc_count = @ontology.PolicySpec::new(
    name="pol_c8_doc_count",
    entity="c8_adv_doc",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_tok_onlyby = @ontology.PolicySpec::new(
    name="pol_c8_tok_onlyby",
    entity="c8_adv_tok",
    mode=@ontology.PolicyMode::OnlyBy(col="token"),
    shows_cols=["token", "val"],
    predicate=@ontology.PolicyExpr::OnlyBy(col="token"),
  )
  let pol_tok_count = @ontology.PolicySpec::new(
    name="pol_c8_tok_count",
    entity="c8_adv_tok",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_ex_allow = @ontology.PolicySpec::new(
    name="pol_c8_ex_allow",
    entity="c8_adv_ex",
    shows_cols=["title"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_ex_excl = @ontology.PolicySpec::new(
    name="pol_c8_ex_excl",
    entity="c8_adv_ex",
    mode=@ontology.PolicyMode::OnlyToExclude,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::TargetCol(entity="c8_adv_ex", col="is_excluded"),
    ),
  )

  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )
  let ec_doc_title = @ontology.Expr::EntityCol(
    entity="c8_adv_doc",
    row_id_expr=@ontology.Expr::Param("doc_id"),
    col="title",
  )
  let tr_copy_doc_pub = auth_tgt.export_transition(
    "tr_copy_doc_pub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pub, ec_doc_title),
    ]),
  )
  let tr_copy_doc_pers = auth_tgt.export_transition(
    "tr_copy_doc_pers",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pers, ec_doc_title),
    ]),
  )
  let tr_copy_doc_vo = auth_tgt.export_transition(
    "tr_copy_doc_vo",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_tgt,
        t_pub,
        @ontology.Expr::VisibleOr(
          col_expr=ec_doc_title,
          fallback=@ontology.Expr::LitString("FB"),
        ),
      ),
    ]),
  )
  let tr_copy_tok_pub = auth_tgt.export_transition(
    "tr_copy_tok_pub",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_tgt,
        t_pub,
        @ontology.Expr::EntityCol(
          entity="c8_adv_tok",
          row_id_expr=@ontology.Expr::Param("tok_id"),
          col="val",
        ),
      ),
    ]),
  )
  let tr_noop = auth_tgt.export_transition(
    "tr_noop",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, t_pub, @ontology.Expr::LitString("ok")),
    ]),
  )

  // 1a. Allow(owner) + CountOnly(AllowAll): write-side EntityCol -> Public MUST fail
  let r_1a : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_1a",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_owner, pol_doc_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_doc_pub",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_doc_pub, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1a is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 1b. Allow(owner) + CountOnly(AllowAll): write-side EntityCol -> Personal (level 1->1) MUST fail
  let r_1b : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_1b",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_owner, pol_doc_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_doc_pers",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_doc_pers, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1b is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 1c. Allow(owner) + CountOnly(AllowAll): VisibleOr(EntityCol(...)) -> Public MUST fail
  let r_1c : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_1c",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_owner, pol_doc_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_doc_vo",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("doc_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_doc_vo, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1c is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 1d. Allow(owner) + CountOnly(AllowAll): caller_policy Has(doc, title == guess) MUST fail
  let r_1d : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_1d",
        entities=[doc_spec, tgt_spec],
        policies=[pol_doc_owner, pol_doc_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_doc_has",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("guess", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Has(
                entity="c8_adv_doc",
                predicate=@ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(entity="c8_adv_doc", col="title"),
                    @ontology.Expr::Param("guess"),
                  ),
                ),
              ),
            ),
            actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_1d is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2a. OnlyBy + CountOnly(AllowAll): write-side EntityCol MUST fail
  let r_2a : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_2a",
        entities=[tok_spec, tgt_spec],
        policies=[pol_tok_onlyby, pol_tok_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "steal_tok",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("tok_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a", tr_copy_tok_pub, match_spec=id_match),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_2a is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2b. OnlyBy + CountOnly(AllowAll): caller_policy Has MUST fail
  let r_2b : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_2b",
        entities=[tok_spec, tgt_spec],
        policies=[pol_tok_onlyby, pol_tok_count],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_tok_has",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("guess", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Has(
                entity="c8_adv_tok",
                predicate=@ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(entity="c8_adv_tok", col="val"),
                    @ontology.Expr::Param("guess"),
                  ),
                ),
              ),
            ),
            actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_2b is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3a. Allow(AllowAll) + OnlyToExclude: caller_policy Has MUST fail
  let r_3a : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_3a",
        entities=[ex_spec, tgt_spec],
        policies=[pol_ex_allow, pol_ex_excl],
        interactions=[
          @ontology.InteractionDecl::new(
            "probe_ex_has",
            params=[
              c_param("id", @ontology.ColumnValueType::Text),
              c_param("guess", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Has(
                entity="c8_adv_ex",
                predicate=@ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(entity="c8_adv_ex", col="title"),
                    @ontology.Expr::Param("guess"),
                  ),
                ),
              ),
            ),
            actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_3a is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. Positive controls: zero-policy Has/EntityCol, Allow(AllowAll)+Allow(self) Has/EntityCol,
  //    and explicitly declassified Has/EntityCol on Allow(owner)+CountOnly(AllowAll) compile cleanly.
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c8_pos",
      entities=[doc_spec, ex_spec, tgt_spec],
      policies=[
        pol_doc_owner,
        pol_doc_count,
        @ontology.PolicySpec::new(
          name="pol_ex_pub_only",
          entity="c8_adv_ex",
          shows_cols=["title"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_ex_self_extra",
          entity="c8_adv_ex",
          shows_cols=["title", "is_excluded"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="c8_adv_ex", col="id"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "ok_allow_all_has",
          params=[c_param("id", @ontology.ColumnValueType::Text)],
          caller_policy=Some(
            @ontology.PolicyExpr::Has(
              entity="c8_adv_ex",
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c8_adv_ex", col="title"),
                  @ontology.Expr::LitString("hello"),
                ),
              ),
            ),
          ),
          actions=[@ontology.bind_action("a", tr_noop, match_spec=id_match)],
        ),
        @ontology.InteractionDecl::new(
          "ok_declassified_doc_has",
          params=[
            c_param("id", @ontology.ColumnValueType::Text),
            c_param("doc_id", @ontology.ColumnValueType::Text),
          ],
          declassified_cols=[
            @ontology.ColRef::new("c8_adv_doc", "id"),
            @ontology.ColRef::new("c8_adv_doc", "title"),
          ],
          caller_policy=Some(
            @ontology.PolicyExpr::Has(
              entity="c8_adv_doc",
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ),
          actions=[
            @ontology.bind_action("a2", tr_copy_doc_pub, match_spec=id_match),
          ],
        ),
      ],
    ),
  ])
}

///|
test "hardening_def_c8_02: MatchKeyOrBorn without KeyOrBornBranch and empty Patch([]) enforce birth L_pc, Outbox/EP/Timer, CreatedIds, and on_born cascade flows" {
  let (auth_h, ent_h, (h_owner, h_pub, h_pers, h_sec, h_due, h_state)) = @ontology.define_entity(
    C8KobHost::Witness,
    "c8_kob_host",
    fn(m) {
      let ow = m.fact_string("owner_id", nullable=true)
      let pb = m.registered_string("pub_col", nullable=true)
      let ps = m.registered_personal_string(
        "pers_col",
        subject_entity="c8_kob_host",
        subject_path=["id"],
        nullable=true,
      )
      let sc = m.registered_secret_string("sec_col", nullable=true)
      let due = m.registered_timestamp("due_at", nullable=true)
      let st = m.state_col("state", states=["open", "done"], initial_states=[
        "open",
      ])
      (ow, pb, ps, sc, due, st)
    },
  )
  let (auth_c, ent_c, (c_sec, c_state)) = @ontology.define_entity(
    C8KobCause::Witness,
    "c8_kob_cause",
    fn(m) {
      let sc = m.registered_secret_string("sec_flag")
      let st = m.state_col("state", states=["init", "go"], initial_states=[
        "init",
      ])
      (sc, st)
    },
  )
  let (auth_s, _, s_pub) = @ontology.define_entity(
    C8KobSink::Witness,
    "c8_kob_sink",
    fn(m) { m.registered_string("leaked") },
  )
  let _ = (h_owner, h_due, c_sec)

  // Owner-only policy hiding `_version` so base update/birth at L_pc=1 passes base checks
  // and isolates Outbox / ExternalProcess / Timer / CreatedIds enforcement.
  let pol_h_owner = @ontology.PolicySpec::new(
    name="pol_c8_kob_owner",
    entity="c8_kob_host",
    shows_cols=["owner_id", "pub_col", "state", "due_at"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="c8_kob_host", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  // Public AllowAll policy hiding `_version` (so asymmetric update passes, isolating `pc > exist_lvl`)
  let pol_h_pub_hide_ver = @ontology.PolicySpec::new(
    name="pol_c8_kob_pub_nover",
    entity="c8_kob_host",
    shows_cols=["owner_id", "pub_col", "state", "due_at"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  let kob_pers_branch = auth_h.export_birth(
    "kob_pers_branch",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("yes"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_pers, @ontology.Expr::LitString("seen")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let kob_sec_branch = auth_h.export_birth(
    "kob_sec_branch",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_sec),
        @ontology.Expr::LitString("go"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_sec, @ontology.Expr::LitString("done")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let kob_plain_patch = auth_h.export_birth(
    "kob_plain_patch",
    is_key_or_born=true,
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_pub, @ontology.Expr::LitString("hi")),
    ]),
  )
  let kob_empty_patch = auth_h.export_birth(
    "kob_empty_patch",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("yes"),
      ),
      then_branch=@ontology.patch_stmt([]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let born_empty_patch = auth_h.export_birth(
    "born_empty_patch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(h_pers),
        @ontology.Expr::LitString("yes"),
      ),
      then_branch=@ontology.patch_stmt([]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_done = auth_h.export_transition(
    "tr_done",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_state, "done")]),
  )
  let b_sink_leak = auth_s.export_birth(
    "b_sink_leak",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_s, s_pub, @ontology.cause_field_expr(h_sec)),
    ]),
  )
  let tr_cause_go = auth_c.export_transition(
    "tr_cause_go",
    from_states=Some(["init"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_state, "go")]),
  )

  let h_spec = auth_h.build_spec()
  let c_spec = auth_c.build_spec()
  let s_spec = auth_s.build_spec()

  // 1. MatchKeyOrBorn (no KeyOrBornBranch) + Outbox(trigger_on_born=true) under L_pc=1 -> rejected
  let r_kob_ob : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_ob",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_h",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_pers_branch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_kob",
            topic="t.kob",
            source_entity="c8_kob_host",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_ob is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. MatchKeyOrBorn (no KeyOrBornBranch) + ExternalProcess(trigger_on_born=true) under L_pc=1 -> rejected
  let r_kob_ep : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_ep",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_h",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_pers_branch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_kob",
            host_entity="c8_kob_host",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_ep is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. MatchKeyOrBorn (no KeyOrBornBranch) + TimerDecl under L_pc=1 -> rejected
  let r_kob_tm : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_tm",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_h",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_pers_branch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_kob",
            host=ent_h,
            due_at_col="due_at",
            transition=tr_done,
            active_states=["open"],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_tm is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4. MatchKeyOrBorn (no KeyOrBornBranch) + OutcomeSpec::CreatedIds under L_pc=1 -> rejected
  let r_kob_cid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_cid",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_h",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_pers_branch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="c8_kob_host"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_cid is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. MatchKeyOrBorn (no KeyOrBornBranch) on public-existence entity under Secret branch -> rejected (pc > exist_lvl)
  let r_kob_exist : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_exist",
        entities=[h_spec],
        policies=[pol_h_pub_hide_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_sec",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_sec_branch,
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
    r_kob_exist is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. MatchKeyOrBorn (no KeyOrBornBranch) at L_pc=0 triggers on_born CascadeRule leaking Secret -> Public -> rejected!
  let r_kob_casc : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_casc",
        entities=[h_spec, s_spec],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_plain",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_plain_patch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_birth_on_born(
            "r_sink_on_born",
            ent_h,
            b_sink_leak,
            id_expr=@ontology.Expr::CausePk,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_casc is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 7. MatchKeyOrBorn inside a CascadeRuleDecl triggers on_born cascade Secret -> Public -> rejected!
  let r_rule_kob_casc : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_rkob_casc",
        entities=[c_spec, h_spec, s_spec],
        interactions=[
          @ontology.InteractionDecl::new(
            "fire_c",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ac",
                tr_cause_go,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_birth_on_enter(
            "r_kob_h",
            ent_c,
            cause_state="go",
            kob_plain_patch,
            id_expr=@ontology.Expr::CausePk,
          ),
          @ontology.bind_birth_on_born(
            "r_sink_on_born",
            ent_h,
            b_sink_leak,
            id_expr=@ontology.Expr::CausePk,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_rule_kob_casc
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 8a. MatchKeyOrBorn with empty Patch([]) under L_pc=1 + Outbox(trigger_on_born=true) -> rejected
  let r_kob_empty : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_kob_empty",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "upsert_empty",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_empty_patch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_kob_empty",
            topic="t.kob.empty",
            source_entity="c8_kob_host",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kob_empty is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 8b. MatchBorn with empty Patch([]) under L_pc=1 + Outbox(trigger_on_born=true) -> rejected
  let r_born_empty : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c8_born_empty",
        entities=[h_spec],
        policies=[pol_h_owner],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_empty",
            params=[c_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                born_empty_patch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_born_empty",
            topic="t.born.empty",
            source_entity="c8_kob_host",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_pub)],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_born_empty
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 9. Positive control: KeyOrBornBranch cleanly separates `on_born` (L_pc=0, triggers Outbox safely)
  //    from `on_existing` (symmetric Personal update at L_pc=1 without falsely bumping entity_born_pc).
  let kob_split_ok = auth_h.export_birth(
    "kob_split_ok",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_h, h_owner, @ontology.Expr::Param("owner")),
        @ontology.birth_set(auth_h, h_pub, @ontology.Expr::LitString("init")),
        @ontology.birth_state(auth_h, h_state, "open"),
      ]),
      on_existing=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(h_pers),
          @ontology.Expr::LitString("a"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_pers, @ontology.Expr::LitString("b")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_pers, @ontology.Expr::LitString("c")),
        ]),
      ),
    ),
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c8_kob_ok",
      entities=[h_spec],
      policies=[pol_h_owner],
      interactions=[
        @ontology.InteractionDecl::new(
          "upsert_split_ok",
          params=[
            c_param("id", @ontology.ColumnValueType::Text),
            c_param("owner", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ak_ok",
              kob_split_ok,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="c8_kob_host"),
          declassified_cols=[@ontology.ColRef::new("c8_kob_host", "id")],
        ),
      ],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_kob_ok",
          topic="t.kob.ok",
          source_entity="c8_kob_host",
          trigger_on_born=true,
          payload_cols=[@ontology.project_field(h_pub)],
        ),
      ],
    ),
  ])
}
