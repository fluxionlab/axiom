///|
/// `M-02-S1` Planner Static Rejection Tests for Plan 2A (`REQ-03`, `D-02`):
/// Verifies `PolicyExpr::OnlyToExclude` is statically rejected (`PlanError::OnlyToExcludeCannotGrantAccess`)
/// across all write-side (`InteractionDecl.caller_policy`, `InteractionDecl.caller_guards`) and
/// read-side (`PolicySpec.predicate` under all 4 `PolicyMode`s, including `PolicyMode::OnlyToExclude`
/// and `Not(OnlyToExclude)`), while preserving valid top-level `PolicyMode::OnlyToExclude` policies.

///|
priv enum P2AItem {
  Witness
}

///|
priv enum P2ABan {
  Witness
}

///|
test "m02_s1_plan_2a_only_to_exclude: statically rejects PolicyExpr::OnlyToExclude in caller_policy, caller_guards, and PolicyMode::OnlyToExclude" {
  let (auth_item, _ent_item, col_flag) = @ontology.define_entity(
    P2AItem::Witness,
    "p2a_item",
    fn(m) { m.registered_bool("hidden") },
  )
  let (auth_ban, _ent_ban, _col_uid) = @ontology.define_entity(
    P2ABan::Witness,
    "p2a_ban",
    fn(m) { m.registered_string("user_id", nullable=true) },
  )
  let b_item = auth_item.export_birth(
    "b_p2a_item",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_item, col_flag, @ontology.Expr::LitBool(false)),
    ]),
  )

  // 1. InteractionDecl.caller_policy = Some(PolicyExpr::OnlyToExclude) -> rejected
  let r_cp_direct : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_cp_direct",
        entities=[auth_item.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_cp_direct",
            caller_policy=Some(@ontology.PolicyExpr::OnlyToExclude),
            actions=[
              @ontology.bind_birth_action(
                "bi",
                b_item,
                id_expr=@ontology.Expr::LitString("i1"),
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
    r_cp_direct is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 2. InteractionDecl.caller_policy = Some(Not(PolicyExpr::OnlyToExclude)) -> rejected
  let r_cp_not : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_cp_not",
        entities=[auth_item.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_cp_not",
            caller_policy=Some(
              @ontology.PolicyExpr::Not(@ontology.PolicyExpr::OnlyToExclude),
            ),
            actions=[
              @ontology.bind_birth_action(
                "bi",
                b_item,
                id_expr=@ontology.Expr::LitString("i1"),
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
    r_cp_not is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 3. InteractionDecl.caller_policy = Some(Not(Has("p2a_ban", OnlyToExclude))) -> rejected
  let r_cp_has : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_cp_has",
        entities=[auth_item.build_spec(), auth_ban.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_cp_has",
            caller_policy=Some(
              @ontology.PolicyExpr::Not(
                @ontology.PolicyExpr::Has(
                  entity="p2a_ban",
                  predicate=@ontology.PolicyExpr::OnlyToExclude,
                ),
              ),
            ),
            actions=[
              @ontology.bind_birth_action(
                "bi",
                b_item,
                id_expr=@ontology.Expr::LitString("i1"),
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
    r_cp_has is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 4. InteractionDecl.caller_guards with Not(PolicyExpr::OnlyToExclude) -> rejected
  let r_cg_not : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_cg_not",
        entities=[auth_item.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_cg_not",
            caller_guards=[
              ("GUARD_OK", @ontology.PolicyExpr::AllowAll),
              (
                "GUARD_BAD",
                @ontology.PolicyExpr::Not(@ontology.PolicyExpr::OnlyToExclude),
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bi",
                b_item,
                id_expr=@ontology.Expr::LitString("i1"),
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
    r_cg_not is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 5. PolicyMode::OnlyToExclude with predicate containing PolicyExpr::OnlyToExclude -> rejected
  //    (even when entity has a positive Allow policy)
  let r_mode_excl_direct : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_mode_excl_direct",
        entities=[auth_item.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_allow",
            entity="p2a_item",
            mode=@ontology.PolicyMode::Allow,
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_excl_bad",
            entity="p2a_item",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::OnlyToExclude,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_mode_excl_direct
    is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 6. PolicyMode::OnlyToExclude with predicate = Not(PolicyExpr::OnlyToExclude) -> rejected
  let r_mode_excl_not : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_mode_excl_not",
        entities=[auth_item.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_allow",
            entity="p2a_item",
            mode=@ontology.PolicyMode::Allow,
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_excl_not_bad",
            entity="p2a_item",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::OnlyToExclude,
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_mode_excl_not is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 7. PolicyMode::Allow with Not(PolicyExpr::OnlyToExclude) -> rejected (existing Q7 + Plan 2A parity)
  let r_allow_not : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_allow_not",
        entities=[auth_item.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_allow_not_excl",
            entity="p2a_item",
            mode=@ontology.PolicyMode::Allow,
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::OnlyToExclude,
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_allow_not is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
  )

  // 8. Positive control: valid top-level PolicyMode::OnlyToExclude paired with Allow compiles cleanly
  let r_valid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p2a_valid_excl",
        entities=[auth_item.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_allow",
            entity="p2a_item",
            mode=@ontology.PolicyMode::Allow,
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_excl_hidden",
            entity="p2a_item",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p2a_item", col="hidden"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_valid is Ok(_))
}
