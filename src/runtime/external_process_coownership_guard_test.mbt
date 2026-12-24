///|
/// Runtime `DerivedFieldGuard` controlled co-ownership tests for `ExternalProcessSpec`:
/// verifies the full positive and negative access matrix across `Controller`,
/// `Public` interactions (on their own and in a business transaction), and `Protected` interactions
/// (with fence guard, `IsNull` fence guard, RSM version guard, stale guard 0-row CAS,
/// unguarded/weak/disjunctive-bypass rejection, and exclusive column rejection)
/// on both SQLite and real PostgreSQL.

///|
fn mk_protected_interaction(
  name : String,
  action_name : String,
  cond_name : String,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(action_name),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(cond_name, handler_name=Some(cond_name)),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
}

///|
async fn run_ep_coownership_guard_matrix(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @core.Entity::new("GuardJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("version", nullable=false),
    @core.Property::int("attempt_fence", nullable=true),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("review_note", nullable=true),
    @core.Property::int("settled_at", nullable=true),
    @core.Property::string("title"),
  ])
  let bare_job = @core.Entity::new("BareFenceJob", properties=[
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("label"),
  ])
  let start_evt = @core.Entity::new("GuardStartEvt", properties=[
    @core.Property::string("job_id"),
  ])

  let prot_create = mk_protected_interaction(
    "ProtCreateJob", "create", "allow_admin",
  )
  let prot_batch = mk_protected_interaction(
    "ProtBatchCreateJob", "create", "allow_admin",
  )
  let prot_upd_fence = mk_protected_interaction(
    "ProtUpdateWithFence", "update", "allow_admin",
  )
  let prot_upd_null_fence = mk_protected_interaction(
    "ProtUpdateWithNullFence", "update", "allow_admin",
  )
  let prot_upd_ver = mk_protected_interaction(
    "ProtUpdateWithVersion", "update", "allow_admin",
  )
  let prot_upd_unguarded = mk_protected_interaction(
    "ProtUpdateUnguarded", "update", "allow_admin",
  )
  let prot_upd_weak = mk_protected_interaction(
    "ProtUpdateWeakGuard", "update", "allow_admin",
  )
  let prot_upd_or_bypass = mk_protected_interaction(
    "ProtUpdateOrBypass", "update", "allow_admin",
  )
  let prot_upd_exclusive = mk_protected_interaction(
    "ProtUpdateExclusiveCol", "update", "allow_admin",
  )
  let prot_upd_fence_col = mk_protected_interaction(
    "ProtUpdateAttemptFence", "update", "allow_admin",
  )
  let prot_upd_mixed = mk_protected_interaction(
    "ProtUpdateMixedCols", "update", "allow_admin",
  )
  let prot_upd_bare_no_rsm = mk_protected_interaction(
    "ProtUpdateBareJob", "update", "allow_admin",
  )
  let pub_create = @core.Interaction::new(
    name="PubCreateJob",
    action=@core.Action::new("create"),
    visibility=@core.InteractionVisibility::Public,
  )
  let pub_upd = @core.Interaction::new(
    name="PubUpdateWithFence",
    action=@core.Action::new("update"),
    visibility=@core.InteractionVisibility::Public,
  )

  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("completed"),
    ],
    initial_state="queued",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record="GuardStartEvt",
        target_id_path="job_id",
      ),
    ],
  )

  let ep_main = @core.ExternalProcessSpec::new(
    name="guard_render_ep",
    host_entity="GuardJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="guard.render",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    co_owned_properties=["result_url", "review_note"],
  )
  let ep_bare = @core.ExternalProcessSpec::new(
    name="bare_render_ep",
    host_entity="BareFenceJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="guard.bare",
    on_completed=[
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    co_owned_properties=["result_url"],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "guard_mod",
      entities=[job, bare_job, start_evt],
      interactions=[
        prot_create, prot_batch, prot_upd_fence, prot_upd_null_fence, prot_upd_ver,
        prot_upd_unguarded, prot_upd_weak, prot_upd_or_bypass, prot_upd_exclusive,
        prot_upd_fence_col, prot_upd_mixed, prot_upd_bare_no_rsm, pub_create, pub_upd,
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("guard_job_rsm"),
          target=@core.BindingTarget::Properties(record="GuardJob", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep_main, ep_bare],
    ),
  ])

  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  ctrl.register_condition("allow_admin", fn(_ctx) { true })
  ctrl.setup()

  // Introspection on DerivedFieldGuard
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("GuardJob", "result_url"),
    Some(["attempt_fence", "version"]),
    msg=label + ": co-owned guard columns include attempt_fence and RSM version",
  )
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("GuardJob", "review_note"),
    Some(["attempt_fence", "version"]),
  )
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("GuardJob", "settled_at"),
    None,
  )
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("GuardJob", "attempt_fence"),
    None,
  )
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("BareFenceJob", "result_url"),
    Some(["attempt_fence"]),
  )

  // Register action handlers
  let last_updated_count : Ref[Int32] = Ref(-1)

  ctrl.register_action("ProtCreateJob", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "GuardJob",
      Map([
        ("id", ctx.payload.get("id").unwrap()),
        ("title", @driver.SqlValue::Text("seed")),
        ("result_url", @driver.SqlValue::Text("https://initial")),
        ("review_note", @driver.SqlValue::Text("init-note")),
      ]),
    )
  })
  ctrl.register_action("ProtBatchCreateJob", async fn(wctx, _ctx) {
    let _ = wctx.create_facts_batch("GuardJob", [
      Map([
        ("id", @driver.SqlValue::Text("job-b1")),
        ("title", @driver.SqlValue::Text("batch-1")),
        ("result_url", @driver.SqlValue::Text("https://b1")),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("job-b2")),
        ("title", @driver.SqlValue::Text("batch-2")),
        ("review_note", @driver.SqlValue::Text("b2-note")),
      ]),
    ])
  })
  ctrl.register_action("ProtUpdateWithNullFence", async fn(wctx, ctx) {
    let updated = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::IsNull("attempt_fence"),
      ),
      Map([
        ("result_url", ctx.payload.get("url").unwrap()),
        ("review_note", @driver.SqlValue::Text("null-fence-ok")),
      ]),
    )
    last_updated_count.val = updated.length()
  })
  ctrl.register_action("ProtUpdateWithFence", async fn(wctx, ctx) {
    let updated = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq(
          "attempt_fence",
          ctx.payload.get("fence").unwrap(),
        ),
      ),
      Map([("result_url", ctx.payload.get("url").unwrap())]),
    )
    last_updated_count.val = updated.length()
  })
  ctrl.register_action("ProtUpdateWithVersion", async fn(wctx, ctx) {
    let updated = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("version", ctx.payload.get("ver").unwrap()),
      ),
      Map([
        ("result_url", ctx.payload.get("url").unwrap()),
        ("review_note", @driver.SqlValue::Text("ver-guard-ok")),
      ]),
    )
    last_updated_count.val = updated.length()
  })
  ctrl.register_action("ProtUpdateUnguarded", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
      Map([("result_url", @driver.SqlValue::Text("https://unguarded"))]),
    )
  })
  ctrl.register_action("ProtUpdateWeakGuard", async fn(wctx, ctx) {
    let mode = match ctx.payload.get("mode") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "gte"
    }
    let mexp = if mode == "gte" {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Gte("attempt_fence", @driver.SqlValue::Int(0L)),
      )
    } else if mode == "is_not_null" {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::IsNotNull("version"),
      )
    } else if mode == "ne" {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Ne("version", @driver.SqlValue::Int(-1L)),
      )
    } else {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Not(
          @storage.MatchExp::Eq("version", @driver.SqlValue::Int(999L)),
        ),
      )
    }
    let _ = wctx.update_fact(
      "GuardJob",
      mexp,
      Map([("result_url", @driver.SqlValue::Text("https://weak"))]),
    )
  })
  ctrl.register_action("ProtUpdateOrBypass", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::Or(
        @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
      ),
      Map([("result_url", @driver.SqlValue::Text("https://or-bypass"))]),
    )
  })
  ctrl.register_action("ProtUpdateExclusiveCol", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
      ),
      Map([("settled_at", @driver.SqlValue::Int(12345L))]),
    )
  })
  ctrl.register_action("ProtUpdateAttemptFence", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
      ),
      Map([("attempt_fence", @driver.SqlValue::Int(42L))]),
    )
  })
  ctrl.register_action("ProtUpdateMixedCols", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
      ),
      Map([
        ("result_url", @driver.SqlValue::Text("https://mixed")),
        ("settled_at", @driver.SqlValue::Int(999L)),
      ]),
    )
  })
  ctrl.register_action("ProtUpdateBareJob", async fn(wctx, ctx) {
    let use_fence = match ctx.payload.get("use_fence") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    let mexp = if use_fence {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("attempt_fence", @driver.SqlValue::Int(0L)),
      )
    } else {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("label", @driver.SqlValue::Text("bare")),
      )
    }
    let _ = wctx.update_fact(
      "BareFenceJob",
      mexp,
      Map([("result_url", @driver.SqlValue::Text("https://bare-ok"))]),
    )
  })
  ctrl.register_action("PubCreateJob", async fn(wctx, _ctx) {
    let _ = wctx.create_fact(
      "GuardJob",
      Map([
        ("id", @driver.SqlValue::Text("job-pub")),
        ("title", @driver.SqlValue::Text("pub")),
        ("result_url", @driver.SqlValue::Text("https://pub")),
      ]),
    )
  })
  ctrl.register_action("PubUpdateWithFence", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "GuardJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
      ),
      Map([("result_url", @driver.SqlValue::Text("https://pub-upd"))]),
    )
  })

  // 1. Positive: Protected create_fact & create_facts_batch allow initial co_owned_properties
  let _ = ctrl.dispatch(
    "ProtCreateJob",
    @runtime.InteractionContext::new(
      payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
    ),
  )
  let r1 = ctrl
    .find_one(
      "GuardJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-1")),
    )
    .unwrap()
  assert_eq(
    r1.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://initial")),
    msg=label + ": Protected create_fact persists co-owned result_url",
  )
  assert_eq(
    r1.fields.get("review_note"),
    Some(@driver.SqlValue::Text("init-note")),
  )
  assert_eq(r1.fields.get("status"), Some(@driver.SqlValue::Text("queued")))
  assert_eq(r1.fields.get("version"), Some(@driver.SqlValue::Int(0L)))

  let _ = ctrl.dispatch(
    "ProtBatchCreateJob",
    @runtime.InteractionContext::new(),
  )
  let rb1 = ctrl
    .find_one(
      "GuardJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-b1")),
    )
    .unwrap()
  assert_eq(
    rb1.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://b1")),
  )

  // 2. Positive: Protected update_fact with IsNull(attempt_fence) and Eq(version)
  let _ = ctrl.dispatch(
    "ProtUpdateWithNullFence",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("job-1")),
        ("url", @driver.SqlValue::Text("https://null-fence")),
      ]),
    ),
  )
  assert_eq(last_updated_count.val, 1)
  let r1_after_null = ctrl
    .find_one(
      "GuardJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-1")),
    )
    .unwrap()
  assert_eq(
    r1_after_null.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://null-fence")),
  )

  let _ = ctrl.dispatch(
    "ProtUpdateWithVersion",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("job-1")),
        ("ver", @driver.SqlValue::Int(0L)),
        ("url", @driver.SqlValue::Text("https://ver-0")),
      ]),
    ),
  )
  assert_eq(last_updated_count.val, 1)
  let r1_after_ver = ctrl
    .find_one(
      "GuardJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-1")),
    )
    .unwrap()
  assert_eq(
    r1_after_ver.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://ver-0")),
  )

  // 3. Stale guard (non-matching version or attempt_fence) executes 0-row CAS without overwriting
  let _ = ctrl.dispatch(
    "ProtUpdateWithVersion",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("job-1")),
        ("ver", @driver.SqlValue::Int(99L)),
        ("url", @driver.SqlValue::Text("https://stale-overwrite")),
      ]),
    ),
  )
  assert_eq(
    last_updated_count.val,
    0,
    msg=label + ": stale version guard must update 0 rows",
  )
  let _ = ctrl.dispatch(
    "ProtUpdateWithFence",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("job-1")),
        ("fence", @driver.SqlValue::Int(7L)),
        ("url", @driver.SqlValue::Text("https://stale-fence")),
      ]),
    ),
  )
  assert_eq(
    last_updated_count.val,
    0,
    msg=label + ": stale fence guard must update 0 rows",
  )
  let r1_unchanged = ctrl
    .find_one(
      "GuardJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-1")),
    )
    .unwrap()
  assert_eq(
    r1_unchanged.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://ver-0")),
  )

  // 4. Negative controls: bare Controller writes MUST fail with DerivedFieldWriteForbidden
  let assert_derived_forbidden = fn(
    res : Result[Unit, @runtime.RuntimeError],
    expected_field : String,
    case_desc : String,
  ) -> Unit raise {
    match res {
      Err(@runtime.RuntimeError::DerivedFieldWriteForbidden(field~, ..)) =>
        assert_eq(field, expected_field, msg=label + ": " + case_desc)
      other =>
        fail(
          label +
          ": expected DerivedFieldWriteForbidden(" +
          expected_field +
          ") for " +
          case_desc +
          ", got " +
          Debug::to_repr(other).to_string(),
        )
    }
  }

  let bare_create_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "GuardJob",
        Map([
          ("title", @driver.SqlValue::Text("bare")),
          ("result_url", @driver.SqlValue::Text("https://bare")),
        ]),
      )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    bare_create_res, "result_url", "Controller::create_fact",
  )

  let bare_batch_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_facts_batch("GuardJob", [
        Map([
          ("title", @driver.SqlValue::Text("bare-b")),
          ("review_note", @driver.SqlValue::Text("nope")),
        ]),
      ])
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    bare_batch_res, "review_note", "Controller::create_facts_batch",
  )

  let bare_upd_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "GuardJob",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job-1")),
          @storage.MatchExp::Eq("version", @driver.SqlValue::Int(0L)),
        ),
        Map([("result_url", @driver.SqlValue::Text("https://bare-upd"))]),
      )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    bare_upd_res, "result_url", "Controller::update_fact even with version predicate",
  )

  // 5. Negative: a Public interaction in a business transaction MUST fail (even with guard predicate)
  let bt_upd_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_coown_neg"),
      async fn(bt) {
        let _ = bt.dispatch(
          "PubUpdateWithFence",
          @runtime.InteractionContext::new(
            payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
          ),
        )
      },
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    bt_upd_res, "result_url", "Public interaction update_fact with guard, in a business transaction",
  )

  // 6. Negative: Public interactions MUST fail (even with guard predicate)
  let pub_create_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch("PubCreateJob", @runtime.InteractionContext::new())
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    pub_create_res, "result_url", "Public interaction create_fact",
  )

  let pub_upd_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "PubUpdateWithFence",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    pub_upd_res, "result_url", "Public interaction update_fact with guard",
  )

  // 7. Negative: Protected update without guard / with weak guard / with Or-bypass MUST fail
  let prot_unguarded_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateUnguarded",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    prot_unguarded_res, "result_url", "Protected update without guard",
  )

  for mode in ["gte", "is_not_null", "ne", "not_eq"] {
    let weak_res : Result[Unit, @runtime.RuntimeError] = try {
      let _ = ctrl.dispatch(
        "ProtUpdateWeakGuard",
        @runtime.InteractionContext::new(
          payload=Map([
            ("id", @driver.SqlValue::Text("job-1")),
            ("mode", @driver.SqlValue::Text(mode)),
          ]),
        ),
      )
      Ok(())
    } catch {
      err => Err(err)
    }
    assert_derived_forbidden(
      weak_res,
      "result_url",
      "Protected update with weak guard (" + mode + ")",
    )
  }

  let or_bypass_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateOrBypass",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    or_bypass_res, "result_url", "Protected update with Or-bypass guard",
  )

  // 8. Negative: Exclusive EP columns and attempt_fence_property MUST fail even with guard
  let excl_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateExclusiveCol",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    excl_res, "settled_at", "Protected update targeting non-co-owned EP column",
  )

  let fence_col_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateAttemptFence",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    fence_col_res, "attempt_fence", "Protected update targeting exclusive attempt_fence_property",
  )

  let mixed_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateMixedCols",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("job-1"))]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    mixed_res, "settled_at", "Protected mixed update containing non-co-owned column",
  )

  // 9. Host without RSM: only attempt_fence satisfies guard; non-guard column rejected
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BareFenceJob",
      Map([
        ("id", @driver.SqlValue::Text("bare-1")),
        ("label", @driver.SqlValue::Text("bare")),
      ]),
    )
  let bare_no_guard_res : Result[Unit, @runtime.RuntimeError] = try {
    let _ = ctrl.dispatch(
      "ProtUpdateBareJob",
      @runtime.InteractionContext::new(
        payload=Map([
          ("id", @driver.SqlValue::Text("bare-1")),
          ("use_fence", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_derived_forbidden(
    bare_no_guard_res, "result_url", "BareFenceJob Protected update without attempt_fence",
  )
  let _ = ctrl.dispatch(
    "ProtUpdateBareJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("bare-1")),
        ("use_fence", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let bare_after = ctrl
    .find_one(
      "BareFenceJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bare-1")),
    )
    .unwrap()
  assert_eq(
    bare_after.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://bare-ok")),
  )
}

///|
async test "DerivedFieldGuard controlled co-owned property guard matrix on SQLite" {
  let drv = @driver.SqliteDriver::open_memory()
  run_ep_coownership_guard_matrix(drv, "SQLite")
  @driver.DatabaseDriver::close(drv)
}

///|
async test "DerivedFieldGuard controlled co-owned property guard matrix on PostgreSQL" {
  @driver.with_isolated_pg_db("ep_coown_guard", async fn(pg) {
    run_ep_coownership_guard_matrix(pg, "PostgreSQL")
  })
}

///|
async fn run_merged_ep_member_rsm_version_guard_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let sub_with_rsm = @core.Entity::new("MergedGuardSubRsm", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("title"),
  ])
  let sub_plain = @core.Entity::new("MergedGuardSubPlain", properties=[
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("title"),
  ])
  let all_jobs = @core.Entity::merged(
    "MergedGuardAllJobs",
    input_entities=["MergedGuardSubRsm", "MergedGuardSubPlain"],
    common_properties=[
      @core.Property::int(
        "attempt_fence",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::string("result_url", nullable=true),
      @core.Property::string("title"),
    ],
  )
  let start_evt = @core.Entity::new("MergedGuardStartEvt", properties=[
    @core.Property::string("job_id"),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running"),
    ],
    initial_state="queued",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record="MergedGuardStartEvt",
        target_id_path="job_id",
      ),
    ],
  )
  let ep_merged = @core.ExternalProcessSpec::new(
    name="merged_guard_ep",
    host_entity="MergedGuardAllJobs",
    attempt_fence_property="attempt_fence",
    outbox_topic="merged.guard",
    on_completed=[
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    co_owned_properties=["result_url"],
  )

  let prot_create = mk_protected_interaction(
    "ProtCreateMergedSub", "create", "allow_merged_admin",
  )
  let prot_upd_ver = mk_protected_interaction(
    "ProtUpdateMergedSubByVer", "update", "allow_merged_admin",
  )
  let prot_upd_fence = mk_protected_interaction(
    "ProtUpdateMergedSubByFence", "update", "allow_merged_admin",
  )
  let prot_upd_unguarded = mk_protected_interaction(
    "ProtUpdateMergedSubUnguarded", "update", "allow_merged_admin",
  )
  let pub_upd_ver = @core.Interaction::new(
    name="PubUpdateMergedSubByVer",
    action=@core.Action::new("update"),
    visibility=@core.InteractionVisibility::Public,
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "merged_guard_mod",
      entities=[sub_with_rsm, sub_plain, all_jobs, start_evt],
      interactions=[
        prot_create, prot_upd_ver, prot_upd_fence, prot_upd_unguarded, pub_upd_ver,
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("merged_sub_rsm"),
          target=@core.BindingTarget::Properties(record="MergedGuardSubRsm", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep_merged],
    ),
  ])

  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  ctrl.register_condition("allow_merged_admin", fn(_ctx) { true })
  ctrl.setup()

  // Concrete member with RSM exposes BOTH attempt_fence and its own RSM ver;
  // sibling without RSM exposes ONLY attempt_fence (no cross-sibling leakage).
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns("MergedGuardSubRsm", "result_url"),
    Some(["attempt_fence", "ver"]),
    msg=label +
      ": concrete member with RSM must include both attempt_fence and ver",
  )
  assert_eq(
    ctrl.derived_guard.co_owned_guard_columns(
      "MergedGuardSubPlain", "result_url",
    ),
    Some(["attempt_fence"]),
    msg=label + ": plain sibling must not inherit another member's RSM ver",
  )

  let updated_rows : Ref[Int32] = Ref(-1)
  ctrl.register_action("ProtCreateMergedSub", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "MergedGuardSubRsm",
      Map([
        ("id", ctx.payload.get("id").unwrap()),
        ("title", @driver.SqlValue::Text("merged-sub")),
        ("result_url", @driver.SqlValue::Text("https://seed")),
      ]),
    )
  })
  ctrl.register_action("ProtUpdateMergedSubByVer", async fn(wctx, ctx) {
    let rows = wctx.update_fact(
      "MergedGuardSubRsm",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("ver", ctx.payload.get("ver").unwrap()),
      ),
      Map([("result_url", ctx.payload.get("url").unwrap())]),
    )
    updated_rows.val = rows.length()
  })
  ctrl.register_action("ProtUpdateMergedSubByFence", async fn(wctx, ctx) {
    let rows = wctx.update_fact(
      "MergedGuardSubRsm",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq(
          "attempt_fence",
          ctx.payload.get("fence").unwrap(),
        ),
      ),
      Map([("result_url", ctx.payload.get("url").unwrap())]),
    )
    updated_rows.val = rows.length()
  })
  ctrl.register_action("ProtUpdateMergedSubUnguarded", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "MergedGuardSubRsm",
      @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
      Map([("result_url", @driver.SqlValue::Text("https://unguarded"))]),
    )
  })
  ctrl.register_action("PubUpdateMergedSubByVer", async fn(wctx, ctx) {
    let _ = wctx.update_fact(
      "MergedGuardSubRsm",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq("ver", @driver.SqlValue::Int(0L)),
      ),
      Map([("result_url", @driver.SqlValue::Text("https://public"))]),
    )
  })

  let _ = ctrl.dispatch(
    "ProtCreateMergedSub",
    @runtime.InteractionContext::new(
      payload=Map([("id", @driver.SqlValue::Text("ms-1"))]),
    ),
  )

  // Positive: Protected update guarded by concrete member RSM `ver` succeeds
  let _ = ctrl.dispatch(
    "ProtUpdateMergedSubByVer",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("ms-1")),
        ("ver", @driver.SqlValue::Int(0L)),
        ("url", @driver.SqlValue::Text("https://by-member-ver")),
      ]),
    ),
  )
  assert_eq(updated_rows.val, 1)
  let after_ver = ctrl
    .find_one(
      "MergedGuardSubRsm",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ms-1")),
    )
    .unwrap()
  assert_eq(
    after_ver.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://by-member-ver")),
  )

  // Positive: Protected update guarded by MergedEntity EP `attempt_fence` also succeeds
  let _ = ctrl.dispatch(
    "ProtUpdateMergedSubByFence",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("ms-1")),
        ("fence", @driver.SqlValue::Int(0L)),
        ("url", @driver.SqlValue::Text("https://by-merged-fence")),
      ]),
    ),
  )
  assert_eq(updated_rows.val, 1)

  // Stale concrete member RSM `ver` yields 0-row CAS without overwriting
  let _ = ctrl.dispatch(
    "ProtUpdateMergedSubByVer",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("ms-1")),
        ("ver", @driver.SqlValue::Int(99L)),
        ("url", @driver.SqlValue::Text("https://stale")),
      ]),
    ),
  )
  assert_eq(updated_rows.val, 0)

  // Negatives: unguarded Protected, Public with ver, and bare Controller with ver MUST fail
  let mut caught_unguarded = false
  try {
    let _ = ctrl.dispatch(
      "ProtUpdateMergedSubUnguarded",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("ms-1"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field="result_url", ..) =>
      caught_unguarded = true
    _ => ()
  }
  assert_true(
    caught_unguarded,
    msg=label + ": unguarded Protected update on concrete member must fail",
  )

  let mut caught_public = false
  try {
    let _ = ctrl.dispatch(
      "PubUpdateMergedSubByVer",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text("ms-1"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field="result_url", ..) =>
      caught_public = true
    _ => ()
  }
  assert_true(
    caught_public,
    msg=label + ": Public update with ver guard on concrete member must fail",
  )

  let mut caught_bare = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "MergedGuardSubRsm",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ms-1")),
          @storage.MatchExp::Eq("ver", @driver.SqlValue::Int(0L)),
        ),
        Map([("result_url", @driver.SqlValue::Text("https://bare"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field="result_url", ..) =>
      caught_bare = true
    _ => ()
  }
  assert_true(
    caught_bare,
    msg=label + ": bare Controller update on concrete member must fail",
  )
}

///|
async test "DerivedFieldGuard MergedEntity ExternalProcess with concrete member RSM version guard on SQLite" {
  let drv = @driver.SqliteDriver::open_memory()
  run_merged_ep_member_rsm_version_guard_case(drv, "SQLite")
  @driver.DatabaseDriver::close(drv)
}

///|
async test "DerivedFieldGuard MergedEntity ExternalProcess with concrete member RSM version guard on PostgreSQL" {
  @driver.with_isolated_pg_db("ep_merged_rsm_guard", async fn(pg) {
    run_merged_ep_member_rsm_version_guard_case(pg, "PostgreSQL")
  })
}
