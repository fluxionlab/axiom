///|
priv struct RrlTraceState {
  queries : Array[String]
  mut after_preread_hook : (async (String) -> Unit)?
  mut before_for_update_hook : (async (String) -> Unit)?
}

///|
priv struct RrlTracingTx {
  inner : &@driver.TransactionConn
  state : RrlTraceState
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn query(self, sql, params) {
  self.state.queries.push(sql)
  let is_for_update = sql.contains("FOR UPDATE")
  if is_for_update {
    match self.state.before_for_update_hook {
      Some(hook) =>
        hook(sql) catch {
          err =>
            raise @driver.DriverError::QueryFailed(
              sqlstate=None,
              message="before_for_update_hook failed: " + @debug.to_string(err),
            )
        }
      None => ()
    }
  }
  let rows = self.inner.query(sql, params)
  if !is_for_update && sql.contains("SELECT") {
    match self.state.after_preread_hook {
      Some(hook) =>
        hook(sql) catch {
          err =>
            raise @driver.DriverError::QueryFailed(
              sqlstate=None,
              message="after_preread_hook failed: " + @debug.to_string(err),
            )
        }
      None => ()
    }
  }
  rows
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for RrlTracingTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct RrlTracingDriver {
  inner : &@driver.DatabaseDriver
  state : RrlTraceState
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
fn RrlTracingDriver::new(
  inner : &@driver.DatabaseDriver,
) -> (RrlTracingDriver, RrlTraceState) {
  let state : RrlTraceState = {
    queries: [],
    after_preread_hook: None,
    before_for_update_hook: None,
  }
  ({ inner, state, tx_map: Map([]), }, state)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  self.tx_map.set(inner_tx.tx_id(), inner_tx)
  ({ inner: inner_tx, state: self.state, } : RrlTracingTx)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn commit(self, tx) {
  let tid = tx.tx_id()
  let inner_tx = match self.tx_map.get(tid) {
    Some(orig) => {
      self.tx_map.remove(tid)
      orig
    }
    None => tx
  }
  self.inner.commit(inner_tx)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn rollback(self, tx) {
  let tid = tx.tx_id()
  let inner_tx = match self.tx_map.get(tid) {
    Some(orig) => {
      self.tx_map.remove(tid)
      orig
    }
    None => tx
  }
  self.inner.rollback(inner_tx)
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for RrlTracingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
fn build_related_lock_test_schema() -> @axiom.Schema raise {
  // Intentionally declare AChild BEFORE ZParent so alphabetical & declaration order
  // (AChild < ZParent) is opposite to FK topological order (ZParent < AChild).
  let a_child = @axiom.Entity::new("AChild", properties=[
    @axiom.Property::string("title"),
    @axiom.Property::string("status"),
    @axiom.Property::int("counter"),
    @axiom.Property::string("alt_parent_id", nullable=true),
  ])
  let active_a_child = @axiom.Entity::filtered(
    "ActiveAChild",
    base_entity="AChild",
    match_exp=@axiom.BoolExp::atom(
      "status",
      @axiom.MatchOp::eq(Json::string("active")),
    ),
  )
  let z_parent = @axiom.Entity::new("ZParent", properties=[
    @axiom.Property::int("quota"),
    @axiom.Property::int("counter"),
    @axiom.Property::string(
      "secret_token",
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])
  let child_parent_rel = @axiom.Relation::new(
    name=Some("ChildToParent"),
    source="AChild",
    source_property="parent",
    target="ZParent",
    target_property="children",
    cardinality=@axiom.Cardinality::ManyToOne,
  )

  // 1. Projected RelatedRecordLock omitting foreign_key_field ("parent") from child_attribute_query
  let update_projected = @axiom.Interaction::new(
    name="UpdateProjectedChild",
    action=@axiom.Action::new("upd_proj", kind=@axiom.ActionKind::Update),
    data=Some(@axiom.Data::new("AChild")),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::related_record_lock(
          child_record_name="AChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent",
          parent_record_name="ZParent",
          child_attribute_query=["title"],
          parent_attribute_query=["quota"],
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "check_projected_snapshot",
          handler_name=Some("check_projected_snapshot"),
        ),
      ),
    ),
  )

  // 2. Scalar FK + FilteredEntity child
  let update_filtered_scalar = @axiom.Interaction::new(
    name="UpdateFilteredScalarChild",
    action=@axiom.Action::new("upd_fs", kind=@axiom.ActionKind::Update),
    data=Some(@axiom.Data::new("AChild")),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::related_record_lock(
          child_record_name="ActiveAChild",
          child_id_path="payload.child_id",
          foreign_key_field="alt_parent_id",
          parent_record_name="ZParent",
          child_attribute_query=["title"],
          parent_attribute_query=["quota"],
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "check_filtered_scalar_snapshot",
          handler_name=Some("check_filtered_scalar_snapshot"),
        ),
      ),
    ),
  )

  // 3. Mixed RecordLock + RelatedRecordLock in reverse order with overlapping targets & distinct projections
  let mixed_locks = @axiom.Interaction::new(
    name="MixedLockOrder",
    action=@axiom.Action::new("mixed", kind=@axiom.ActionKind::Update),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::RecordLock(
          record_name="AChild",
          id_path="payload.child_id",
          attribute_query=["counter"],
        ),
        @axiom.AdmissionLockMode::related_record_lock(
          child_record_name="AChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent",
          parent_record_name="ZParent",
          child_attribute_query=["title"],
          parent_attribute_query=["quota"],
        ),
        @axiom.AdmissionLockMode::RecordLock(
          record_name="ZParent",
          id_path="payload.parent_id",
          attribute_query=["counter"],
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "check_mixed_snapshot",
          handler_name=Some("check_mixed_snapshot"),
        ),
      ),
    ),
  )

  // 4. Secret redaction via RelatedRecordLock full snapshot
  let secret_guard = @axiom.Interaction::new(
    name="SecretGuardRelated",
    action=@axiom.Action::new("sec_guard", kind=@axiom.ActionKind::Update),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::related_record_lock(
          child_record_name="AChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent",
          parent_record_name="ZParent",
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "deny_leaking_parent_secret",
          handler_name=Some("deny_leaking_parent_secret"),
        ),
      ),
    ),
  )

  // 5. Concurrent counter bump via RelatedRecordLock vs reverse RecordLock
  let bump_via_related = @axiom.Interaction::new(
    name="BumpViaRelatedLock",
    action=@axiom.Action::new("bump_rel", kind=@axiom.ActionKind::Update),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::related_record_lock(
          child_record_name="AChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent",
          parent_record_name="ZParent",
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "allow_bump_related",
          handler_name=Some("allow_bump_related"),
        ),
      ),
    ),
  )

  let bump_via_record_locks = @axiom.Interaction::new(
    name="BumpViaRecordLocks",
    action=@axiom.Action::new("bump_rec", kind=@axiom.ActionKind::Update),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        // Intentionally list AChild before ZParent in declaration too
        @axiom.AdmissionLockMode::RecordLock(
          record_name="AChild",
          id_path="payload.child_id",
          attribute_query=[],
        ),
        @axiom.AdmissionLockMode::RecordLock(
          record_name="ZParent",
          id_path="payload.parent_id",
          attribute_query=[],
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "allow_bump_record",
          handler_name=Some("allow_bump_record"),
        ),
      ),
    ),
  )

  // Takes no lock and has no condition: sets both counters to what the caller,
  // that has the rows locked, read there.
  let set_counters = @axiom.Interaction::new(
    name="SetCounters",
    action=@axiom.Action::new("set_counters", kind=@axiom.ActionKind::Update),
    visibility=@axiom.InteractionVisibility::Public,
  )

  // 7. PolicyBinding-attached dual RelatedRecordLocks (reverse ID order)
  let dual_related_policy = @axiom.Interaction::new(
    name="DualRelatedPolicyLock",
    action=@axiom.Action::new("dual_rel", kind=@axiom.ActionKind::Update),
  )

  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "rrl_test_mod",
      entities=[a_child, active_a_child, z_parent],
      relations=[child_parent_rel],
      interactions=[
        update_projected, update_filtered_scalar, mixed_locks, secret_guard, bump_via_related,
        bump_via_record_locks, set_counters, dual_related_policy,
      ],
      policy_bindings=[
        @axiom.PolicyBinding::new(
          interaction_name="DualRelatedPolicyLock",
          conditions=@axiom.Conditions::single(
            @axiom.Condition::new(
              "check_dual_related_policy",
              handler_name=Some("check_dual_related_policy"),
              admission_snapshot=Some(
                @axiom.AdmissionSnapshot::new([
                  @axiom.AdmissionLockMode::related_record_lock(
                    child_record_name="AChild",
                    child_id_path="payload.child_b",
                    foreign_key_field="parent",
                    parent_record_name="ZParent",
                    child_attribute_query=["title"],
                    parent_attribute_query=["quota"],
                  ),
                  @axiom.AdmissionLockMode::related_record_lock(
                    child_record_name="AChild",
                    child_id_path="payload.child_a",
                    foreign_key_field="parent",
                    parent_record_name="ZParent",
                    child_attribute_query=["title"],
                    parent_attribute_query=["quota"],
                  ),
                ]),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// A controller is complete before its first write: every condition of the schema refuses until
/// the test registers its own for it.
fn refuse_by_every_condition(ctrl : @axiom.Controller) -> Unit raise {
  for
    name in [
      "check_projected_snapshot", "check_filtered_scalar_snapshot", "check_mixed_snapshot",
      "deny_leaking_parent_secret", "check_dual_related_policy", "allow_bump_related",
      "allow_bump_record",
    ] {
    ctrl.register_condition(name, _cctx => false)
  }
}

///|
async fn run_related_lock_functional_parity(
  driver : &@driver.DatabaseDriver,
  expect_for_update : Bool,
) -> Unit {
  let schema = build_related_lock_test_schema()
  let (tracing_drv, trace) = RrlTracingDriver::new(driver)
  let ctrl = @axiom.new_controller(schema, tracing_drv)
  refuse_by_every_condition(ctrl)
  ctrl.setup()

  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZParent",
      Map([
        ("id", @driver.SqlValue::Text("p1")),
        ("quota", @driver.SqlValue::Int(50L)),
        ("counter", @driver.SqlValue::Int(7L)),
        ("secret_token", @driver.SqlValue::Text("SUPER_SECRET_PARENT_991")),
      ]),
    )
  assert_eq(p1.id(), Some("p1"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AChild",
      Map([
        ("id", @driver.SqlValue::Text("c1")),
        ("title", @driver.SqlValue::Text("doc_alpha")),
        ("status", @driver.SqlValue::Text("active")),
        ("counter", @driver.SqlValue::Int(3L)),
        ("parent", @driver.SqlValue::Text("p1")),
        ("alt_parent_id", @driver.SqlValue::Text("p1")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AChild",
      Map([
        ("id", @driver.SqlValue::Text("c_null_fk")),
        ("title", @driver.SqlValue::Text("orphan")),
        ("status", @driver.SqlValue::Text("active")),
        ("counter", @driver.SqlValue::Int(0L)),
        ("parent", @driver.SqlValue::Null),
        ("alt_parent_id", @driver.SqlValue::Text("missing_parent_id")),
      ]),
    )

  // Track observed snapshots inside condition handlers
  let mut observed_child : @storage.Record? = None
  let mut observed_parent : @storage.Record? = None
  ctrl.register_condition("check_projected_snapshot", fn(cctx) {
    let cid = match cctx.interaction_ctx.payload.get("child_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    observed_child = cctx.snapshot().get("AChild", cid)
    let parents = cctx.snapshot().get_all("ZParent")
    observed_parent = if parents.length() > 0 { Some(parents[0]) } else { None }
    true
  })
  ctrl.register_action("UpdateProjectedChild", fn(_wctx, _ictx) { () })

  // 1. Projected RelatedRecordLock: verifies child & parent locked, temporary FK ("parent") trimmed!
  trace.queries.clear()
  let r1 = ctrl.dispatch(
    "UpdateProjectedChild",
    @axiom.InteractionContext::new(
      payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
    ),
  )
  assert_true(r1.error is None)
  let c_snap = observed_child.unwrap()
  assert_eq(c_snap.id(), Some("c1"))
  assert_eq(c_snap.get("title"), Some(@driver.SqlValue::Text("doc_alpha")))
  // N-02: foreign_key_field ("parent") was temporarily fetched for TOCTOU check and trimmed!
  assert_eq(c_snap.get("parent"), None)
  assert_eq(c_snap.get("status"), None)
  let p_snap = observed_parent.unwrap()
  assert_eq(p_snap.id(), Some("p1"))
  assert_eq(p_snap.get("quota"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(p_snap.get("secret_token"), None)

  // Verify SQL lock ordering in trace: unlocked pre-read on AChild, then ZParent BEFORE AChild
  let child_table = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("AChild")
    .unwrap().table_name
  let parent_table = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("ZParent")
    .unwrap().table_name
  let mut preread_idx = -1
  let mut parent_lock_idx = -1
  let mut child_lock_idx = -1
  for i = 0; i < trace.queries.length(); i = i + 1 {
    let q = trace.queries[i]
    let has_fu = q.contains("FOR UPDATE")
    if q.contains(child_table) && !has_fu && preread_idx < 0 {
      preread_idx = i
    } else if q.contains(parent_table) && (!expect_for_update || has_fu) {
      if parent_lock_idx < 0 {
        parent_lock_idx = i
      }
    } else if q.contains(child_table) &&
      i > preread_idx &&
      (!expect_for_update || has_fu) {
      if child_lock_idx < 0 {
        child_lock_idx = i
      }
    }
  }
  assert_true(preread_idx >= 0)
  assert_true(parent_lock_idx > preread_idx)
  assert_true(child_lock_idx > parent_lock_idx)

  // 2. Boundary: missing child row -> safe empty snapshot, no crash
  observed_child = None
  observed_parent = None
  let r_missing = ctrl.dispatch(
    "UpdateProjectedChild",
    @axiom.InteractionContext::new(
      payload=Map([("child_id", @driver.SqlValue::Text("no_such_child"))]),
    ),
  )
  assert_true(r_missing.error is None)
  assert_true(observed_child is None)
  assert_true(observed_parent is None)

  // 3. Boundary: missing payload path -> safe empty snapshot, no crash
  let r_no_path = ctrl.dispatch(
    "UpdateProjectedChild",
    @axiom.InteractionContext::new(),
  )
  assert_true(r_no_path.error is None)
  assert_true(observed_child is None)
  assert_true(observed_parent is None)

  // 4. Boundary: NULL FK on child -> locks child only, skips parent, no crash
  let r_null_fk = ctrl.dispatch(
    "UpdateProjectedChild",
    @axiom.InteractionContext::new(
      payload=Map([("child_id", @driver.SqlValue::Text("c_null_fk"))]),
    ),
  )
  assert_true(r_null_fk.error is None)
  assert_eq(observed_child.unwrap().id(), Some("c_null_fk"))
  assert_eq(observed_child.unwrap().get("parent"), None)
  assert_true(observed_parent is None)

  // 5. FilteredEntity + scalar FK + dangling scalar FK boundary
  let mut fs_child : @storage.Record? = None
  let mut fs_parent : @storage.Record? = None
  ctrl.register_condition("check_filtered_scalar_snapshot", fn(cctx) {
    let cid = match cctx.interaction_ctx.payload.get("child_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    fs_child = cctx.snapshot().get("ActiveAChild", cid)
    let ps = cctx.snapshot().get_all("ZParent")
    fs_parent = if ps.length() > 0 { Some(ps[0]) } else { None }
    true
  })
  ctrl.register_action("UpdateFilteredScalarChild", fn(_wctx, _ictx) { () })

  let r_fs_ok = ctrl.dispatch(
    "UpdateFilteredScalarChild",
    @axiom.InteractionContext::new(
      payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
    ),
  )
  assert_true(r_fs_ok.error is None)
  assert_eq(fs_child.unwrap().id(), Some("c1"))
  assert_eq(
    fs_child.unwrap().get("title"),
    Some(@driver.SqlValue::Text("doc_alpha")),
  )
  assert_eq(fs_child.unwrap().get("alt_parent_id"), None)
  assert_eq(fs_parent.unwrap().id(), Some("p1"))
  assert_eq(fs_parent.unwrap().get("quota"), Some(@driver.SqlValue::Int(50L)))

  // Dangling scalar FK ("missing_parent_id"): locks ActiveAChild, skips missing ZParent, zero retry storm
  let r_fs_dangling = ctrl.dispatch(
    "UpdateFilteredScalarChild",
    @axiom.InteractionContext::new(
      payload=Map([("child_id", @driver.SqlValue::Text("c_null_fk"))]),
    ),
  )
  assert_true(r_fs_dangling.error is None)
  assert_eq(fs_child.unwrap().id(), Some("c_null_fk"))
  assert_true(fs_parent is None)

  // 6. Mixed RecordLock + RelatedRecordLock: single globally ordered deduped pass + merged projections
  let mut mixed_child : @storage.Record? = None
  let mut mixed_parent : @storage.Record? = None
  ctrl.register_condition("check_mixed_snapshot", fn(cctx) {
    mixed_child = cctx.snapshot().get("AChild", "c1")
    mixed_parent = cctx.snapshot().get("ZParent", "p1")
    true
  })
  ctrl.register_action("MixedLockOrder", fn(_wctx, _ictx) { () })
  trace.queries.clear()
  let r_mixed = ctrl.dispatch(
    "MixedLockOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("child_id", @driver.SqlValue::Text("c1")),
        ("parent_id", @driver.SqlValue::Text("p1")),
      ]),
    ),
  )
  assert_true(r_mixed.error is None)
  let mc = mixed_child.unwrap()
  assert_eq(mc.get("title"), Some(@driver.SqlValue::Text("doc_alpha")))
  assert_eq(mc.get("counter"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(mc.get("parent"), None)
  let mp = mixed_parent.unwrap()
  assert_eq(mp.get("quota"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(mp.get("counter"), Some(@driver.SqlValue::Int(7L)))

  // Count lock queries: ZParent locked ONCE before AChild locked ONCE (deduped across 3 lock entries!)
  let mut z_locks = 0
  let mut a_locks = 0
  let mut first_z = -1
  let mut first_a_lock = -1
  let mut a_prereads = 0
  for i = 0; i < trace.queries.length(); i = i + 1 {
    let q = trace.queries[i]
    let has_fu = q.contains("FOR UPDATE")
    if q.contains(parent_table) && (!expect_for_update || has_fu) {
      z_locks = z_locks + 1
      if first_z < 0 {
        first_z = i
      }
    } else if q.contains(child_table) {
      if a_prereads == 0 && !has_fu {
        a_prereads = a_prereads + 1
      } else if !expect_for_update || has_fu {
        a_locks = a_locks + 1
        if first_a_lock < 0 {
          first_a_lock = i
        }
      }
    }
  }
  assert_eq(a_prereads, 1)
  assert_eq(z_locks, 1)
  assert_eq(a_locks, 1)
  assert_true(first_z >= 0 && first_a_lock > first_z)

  // 7. @secret redaction via AdmissionSnapshotView populated by RelatedRecordLock
  ctrl.register_policy_condition("deny_leaking_parent_secret", fn(cctx) {
    let p = cctx.snapshot().get("ZParent", "p1").unwrap()
    let tok = p.get("secret_token").unwrap().as_text().unwrap()
    @axiom.PolicyDecision::deny(
      code="PARENT_TOKEN_DENIED",
      reason="parent token rejected: " + tok,
      status_hint=Some(403),
      params=Some(Map([("leaked", Json::string(tok))])),
    )
  })
  ctrl.register_action("SecretGuardRelated", fn(_wctx, _ictx) { () })
  let mut got_redacted_deny = false
  try {
    let _ = ctrl.dispatch(
      "SecretGuardRelated",
      @axiom.InteractionContext::new(
        payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
      ),
    )
    fail("expected AdmissionDenied")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("PARENT_TOKEN_DENIED"),
      reason~,
      status_hint=Some(403),
      params=Some(pmap),
      ..
    ) => {
      assert_false(reason.contains("SUPER_SECRET_PARENT_991"))
      assert_true(reason.contains("[REDACTED]"))
      assert_eq(pmap.get("leaked"), Some(Json::string("[REDACTED]")))
      got_redacted_deny = true
    }
    other => fail("unexpected error: " + @debug.to_string(other))
  }
  assert_true(got_redacted_deny)

  // 8. PolicyBinding dual RelatedRecordLock in reverse ID order (c2->p2, c1->p1)
  //    must lock ZParent(p1), ZParent(p2), AChild(c1), AChild(c2) in exact global topological + id ASC order
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZParent",
      Map([
        ("id", @driver.SqlValue::Text("p2")),
        ("quota", @driver.SqlValue::Int(80L)),
        ("counter", @driver.SqlValue::Int(2L)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AChild",
      Map([
        ("id", @driver.SqlValue::Text("c2")),
        ("title", @driver.SqlValue::Text("doc_beta")),
        ("status", @driver.SqlValue::Text("active")),
        ("counter", @driver.SqlValue::Int(4L)),
        ("parent", @driver.SqlValue::Text("p2")),
      ]),
    )
  let mut dual_parent_ids : Array[String] = []
  let mut dual_child_ids : Array[String] = []
  ctrl.register_condition("check_dual_related_policy", fn(cctx) raise {
    dual_parent_ids = cctx
      .snapshot()
      .get_all("ZParent")
      .map(fn(r) { r.id().unwrap_or("") })
    dual_child_ids = cctx
      .snapshot()
      .get_all("AChild")
      .map(fn(r) { r.id().unwrap_or("") })
    // Verify projection trimming applied to both children
    assert_true(
      cctx.snapshot().get("AChild", "c1").unwrap().get("parent") is None,
    )
    assert_true(
      cctx.snapshot().get("AChild", "c2").unwrap().get("parent") is None,
    )
    true
  })
  ctrl.register_action("DualRelatedPolicyLock", fn(_wctx, _ictx) { () })
  let r_dual = ctrl.dispatch(
    "DualRelatedPolicyLock",
    @axiom.InteractionContext::new(
      payload=Map([
        ("child_b", @driver.SqlValue::Text("c2")),
        ("child_a", @driver.SqlValue::Text("c1")),
      ]),
    ),
  )
  assert_true(r_dual.error is None)
  assert_eq(dual_parent_ids, ["p1", "p2"])
  assert_eq(dual_child_ids, ["c1", "c2"])
}

///|
async test "RelatedRecordLock functional parity, projection trimming, lock dedup, and secret redaction (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() {
    @driver.DatabaseDriver::close(sqlite)
  })
  run_related_lock_functional_parity(sqlite, false)

  @driver.with_isolated_pg_db("v21_rrl_parity", max_connections=6, async fn(
    pg,
  ) {
    run_related_lock_functional_parity(pg, true)
  })
}

///|
async test "PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence" {
  @driver.with_isolated_pg_db("v21_rrl_pg_conc", max_connections=10, async fn(
    pg,
  ) {
    let schema = build_related_lock_test_schema()
    let ctrl_plain = @axiom.new_controller(schema, pg)
    refuse_by_every_condition(ctrl_plain)
    ctrl_plain.setup()
    let child_table = ctrl_plain
      .storage(@kernel.Cap::mint())
      .table_map(@kernel.Cap::mint())
      .get_entity("AChild")
      .unwrap().table_name
    let parent_table = ctrl_plain
      .storage(@kernel.Cap::mint())
      .table_map(@kernel.Cap::mint())
      .get_entity("ZParent")
      .unwrap().table_name

    let _ = ctrl_plain
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ZParent",
        Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("quota", @driver.SqlValue::Int(10L)),
          ("counter", @driver.SqlValue::Int(0L)),
        ]),
      )
    let _ = ctrl_plain
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ZParent",
        Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("quota", @driver.SqlValue::Int(99L)),
          ("counter", @driver.SqlValue::Int(0L)),
        ]),
      )
    let _ = ctrl_plain
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AChild",
        Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("title", @driver.SqlValue::Text("doc1")),
          ("status", @driver.SqlValue::Text("active")),
          ("counter", @driver.SqlValue::Int(0L)),
          ("parent", @driver.SqlValue::Text("p1")),
        ]),
      )

    // =========================================================================
    // Part A: Deterministic two-way Mutex handshake proving RelatedRecordLock
    // acquires ZParent BEFORE AChild (zero AB-BA deadlock with max_retries=0)
    // =========================================================================
    let (tx2_drv, tx2_trace) = RrlTracingDriver::new(pg)
    let ctrl_tx2 = @axiom.new_controller(schema, tx2_drv)
    refuse_by_every_condition(ctrl_tx2)
    let mut tx2_seen_parent_counter = -1L
    let mut tx2_seen_child_counter = -1L
    ctrl_tx2.register_condition("allow_bump_related", fn(cctx) {
      let p = cctx.snapshot().get("ZParent", "p1").unwrap()
      let c = cctx.snapshot().get("AChild", "c1").unwrap()
      tx2_seen_parent_counter = p.get("counter").unwrap().as_int().unwrap()
      tx2_seen_child_counter = c.get("counter").unwrap().as_int().unwrap()
      true
    })
    ctrl_tx2.register_action("BumpViaRelatedLock", async fn(wctx, _ictx) {
      let p = wctx
        .find_one(
          "ZParent",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        )
        .unwrap()
      let c = wctx
        .find_one(
          "AChild",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        )
        .unwrap()
      let _ = wctx.update_fact(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        Map([
          (
            "counter",
            @driver.SqlValue::Int(
              p.get("counter").unwrap().as_int().unwrap() + 1L,
            ),
          ),
        ]),
      )
      let _ = wctx.update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([
          (
            "counter",
            @driver.SqlValue::Int(
              c.get("counter").unwrap().as_int().unwrap() + 1L,
            ),
          ),
        ]),
      )
      ()
    })

    // Gates start acquired; release() wakes the single waiter deterministically (zero sleep)
    let tx1_locked_parent_gate = @async.Mutex::Mutex()
    tx1_locked_parent_gate.acquire()
    let tx2_preread_done_gate = @async.Mutex::Mutex()
    tx2_preread_done_gate.acquire()
    let mut tx2_hook_signaled = false
    let mut tx2_first_for_update_sql = ""
    tx2_trace.before_for_update_hook = Some(fn(sql) {
      if !tx2_hook_signaled {
        tx2_hook_signaled = true
        tx2_first_for_update_sql = sql
        // Signal Tx 1 right before Tx 2 issues its FIRST FOR UPDATE (on ZParent).
        // If Tx 2 had tried to lock AChild before ZParent, Tx 1 locking AChild below would deadlock/skip!
        tx2_preread_done_gate.release()
      }
    })

    ctrl_plain.register_action("SetCounters", async fn(wctx, ictx) {
      let _ = wctx.update_fact(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        Map([("counter", ictx.payload.get("parent_counter").unwrap())]),
      )
      let _ = wctx.update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([("counter", ictx.payload.get("child_counter").unwrap())]),
      )
    })
    let mut tx1_skip_locked_saw_child = false
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let rc_no_retry = @axiom.BusinessTransactionOptions::new(
          isolation=@driver.IsolationLevel::ReadCommitted,
          max_retries=0,
        )
        let _ = ctrl_plain.run_in_business_transaction(rc_no_retry, async fn(
          bt,
        ) {
          let p = bt
            .find_one(
              "ZParent",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
              for_update=true,
            )
            .unwrap()
          tx1_locked_parent_gate.release()
          // Wait until Tx 2 finished its unlocked pre-read of AChild and is entering FOR UPDATE on ZParent
          tx2_preread_done_gate.acquire()
          // Prove AChild is NOT locked by Tx 2 (SKIP LOCKED sees c1 immediately!)
          let skipped_probe = bt.find_records(
            "AChild",
            match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
            lock_mode=Some(@storage.RowLockMode::ForUpdateSkipLocked),
          )
          tx1_skip_locked_saw_child = skipped_probe.length() == 1
          let c = bt
            .find_one(
              "AChild",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
              for_update=true,
            )
            .unwrap()
          let _ = bt.dispatch(
            "SetCounters",
            @axiom.InteractionContext::new(
              payload=Map([
                (
                  "parent_counter",
                  @driver.SqlValue::Int(
                    p.get("counter").unwrap().as_int().unwrap() + 1L,
                  ),
                ),
                (
                  "child_counter",
                  @driver.SqlValue::Int(
                    c.get("counter").unwrap().as_int().unwrap() + 1L,
                  ),
                ),
              ]),
            ),
          )
          ()
        })
      })
      let t2 = group.spawn(async fn() {
        tx1_locked_parent_gate.acquire()
        let res = ctrl_tx2.dispatch(
          "BumpViaRelatedLock",
          @axiom.InteractionContext::new(
            payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
          ),
          options=@axiom.DispatchOptions::new(
            isolation=@driver.IsolationLevel::ReadCommitted,
            max_retries=0,
          ),
        )
        assert_true(res.error is None)
      })
      t1.wait()
      t2.wait()
    })
    assert_true(tx1_skip_locked_saw_child)
    assert_true(tx2_first_for_update_sql.contains(parent_table))
    assert_eq(tx2_seen_parent_counter, 1L)
    assert_eq(tx2_seen_child_counter, 1L)
    assert_eq(
      ctrl_plain
      .find_one(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      )
      .unwrap()
      .get("counter"),
      Some(@driver.SqlValue::Int(2L)),
    )
    assert_eq(
      ctrl_plain
      .find_one(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
      )
      .unwrap()
      .get("counter"),
      Some(@driver.SqlValue::Int(2L)),
    )

    // =========================================================================
    // Part B: 6 concurrent rounds of RelatedRecordLock vs RecordLock (reverse order)
    // under READ COMMITTED with max_retries=0 -> ZERO 40P01 deadlocks, exact counter sum
    // =========================================================================
    ctrl_plain.register_condition("allow_bump_related", fn(_cctx) { true })
    ctrl_plain.register_condition("allow_bump_record", fn(_cctx) { true })
    let bump_both_action = async fn(
      wctx : @axiom.ActionWriteContext,
      _ictx : @axiom.InteractionContext,
    ) {
      let p = wctx
        .find_one(
          "ZParent",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        )
        .unwrap()
      let c = wctx
        .find_one(
          "AChild",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        )
        .unwrap()
      let _ = wctx.update_fact(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        Map([
          (
            "counter",
            @driver.SqlValue::Int(
              p.get("counter").unwrap().as_int().unwrap() + 1L,
            ),
          ),
        ]),
      )
      let _ = wctx.update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([
          (
            "counter",
            @driver.SqlValue::Int(
              c.get("counter").unwrap().as_int().unwrap() + 1L,
            ),
          ),
        ]),
      )
      ()
    }
    ctrl_plain.register_action("BumpViaRelatedLock", bump_both_action)
    ctrl_plain.register_action("BumpViaRecordLocks", bump_both_action)

    let no_retry_opts = @axiom.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
      max_retries=0,
    )
    for _round = 0; _round < 6; _round = _round + 1 {
      @async.with_task_group(async fn(group) {
        let a = group.spawn(async fn() {
          let r = ctrl_plain.dispatch(
            "BumpViaRelatedLock",
            @axiom.InteractionContext::new(
              payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
            ),
            options=no_retry_opts,
          )
          assert_true(r.error is None)
        })
        let b = group.spawn(async fn() {
          let r = ctrl_plain.dispatch(
            "BumpViaRecordLocks",
            @axiom.InteractionContext::new(
              payload=Map([
                ("child_id", @driver.SqlValue::Text("c1")),
                ("parent_id", @driver.SqlValue::Text("p1")),
              ]),
            ),
            options=no_retry_opts,
          )
          assert_true(r.error is None)
        })
        a.wait()
        b.wait()
      })
    }
    // 2 from Part A + 6*2 from Part B = 14 on both parent and child (0 deadlocks, 0 lost updates)
    assert_eq(
      ctrl_plain
      .find_one(
        "ZParent",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      )
      .unwrap()
      .get("counter"),
      Some(@driver.SqlValue::Int(14L)),
    )
    assert_eq(
      ctrl_plain
      .find_one(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
      )
      .unwrap()
      .get("counter"),
      Some(@driver.SqlValue::Int(14L)),
    )

    // =========================================================================
    // Part C: Deterministic FK drift TOCTOU detection & automatic retry convergence
    // =========================================================================
    let (toctou_drv, toctou_trace) = RrlTracingDriver::new(pg)
    let ctrl_toctou = @axiom.new_controller(schema, toctou_drv)
    refuse_by_every_condition(ctrl_toctou)
    let mut cond_runs = 0
    let mut seen_parent_id = ""
    let mut seen_parent_quota = -1L
    let mut seen_child_had_parent_col = true
    ctrl_toctou.register_condition("check_projected_snapshot", fn(cctx) raise {
      cond_runs = cond_runs + 1
      let c = cctx.snapshot().get("AChild", "c1").unwrap()
      seen_child_had_parent_col = c.get("parent") is Some(_)
      let ps = cctx.snapshot().get_all("ZParent")
      assert_eq(ps.length(), 1)
      seen_parent_id = ps[0].id().unwrap()
      seen_parent_quota = ps[0].get("quota").unwrap().as_int().unwrap()
      true
    })
    ctrl_toctou.register_action("UpdateProjectedChild", async fn(wctx, _ictx) {
      let _ = wctx.update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([("title", @driver.SqlValue::Text("seen:" + seen_parent_id))]),
      )
      ()
    })

    // C1 Negative control: with max_retries=0, FK drift between unlocked pre-read and FOR UPDATE
    // MUST raise RetryableWriteConflict and NEVER let condition observe stale ZParent("p1")!
    let mut drift_injected_c1 = false
    toctou_trace.after_preread_hook = Some(async fn(sql) {
      if !drift_injected_c1 && sql.contains(child_table) {
        drift_injected_c1 = true
        // Mutate AChild("c1").parent from "p1" to "p2" on a separate real PG connection before FOR UPDATE
        let _ = ctrl_plain
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "AChild",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
            Map([("parent", @driver.SqlValue::Text("p2"))]),
          ) catch {
            err =>
              raise @driver.DriverError::QueryFailed(
                sqlstate=None,
                message="concurrent fk update failed: " + @debug.to_string(err),
              )
          }
      }
    })
    let mut got_toctou_conflict = false
    try {
      let _ = ctrl_toctou.dispatch(
        "UpdateProjectedChild",
        @axiom.InteractionContext::new(
          payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
        ),
        options=@axiom.DispatchOptions::new(
          isolation=@driver.IsolationLevel::ReadCommitted,
          max_retries=0,
        ),
      )
      fail("expected RetryableWriteConflict on FK drift with max_retries=0")
    } catch {
      @axiom.RuntimeError::TransactionRetryExhausted(
        attempts=1,
        last_error~,
        ..
      ) => {
        assert_true(last_error.contains("RetryableWriteConflict"))
        got_toctou_conflict = true
      }
      @axiom.RuntimeError::RetryableWriteConflict(reason~) => {
        assert_true(reason.contains("foreign key drift"))
        got_toctou_conflict = true
      }
      other =>
        fail(
          "expected TransactionRetryExhausted(RetryableWriteConflict), got: " +
          @debug.to_string(other),
        )
    }
    assert_true(got_toctou_conflict)
    assert_eq(cond_runs, 0)

    // C2 Automatic retry convergence: reset c1.parent = "p1", inject drift once on attempt 1,
    // verify attempt 2 automatically locks ZParent("p2") and converges cleanly!
    let _ = ctrl_plain
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([("parent", @driver.SqlValue::Text("p1"))]),
      )
    let mut preread_count = 0
    let mut drift_injected_c2 = false
    toctou_trace.after_preread_hook = Some(async fn(sql) {
      if sql.contains(child_table) {
        preread_count = preread_count + 1
        if !drift_injected_c2 {
          drift_injected_c2 = true
          let _ = ctrl_plain
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "AChild",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
              Map([("parent", @driver.SqlValue::Text("p2"))]),
            ) catch {
              err =>
                raise @driver.DriverError::QueryFailed(
                  sqlstate=None,
                  message="concurrent fk update failed: " +
                    @debug.to_string(err),
                )
            }
        }
      }
    })
    let r_conv = ctrl_toctou.dispatch(
      "UpdateProjectedChild",
      @axiom.InteractionContext::new(
        payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
      ),
      options=@axiom.DispatchOptions::new(
        isolation=@driver.IsolationLevel::ReadCommitted,
        max_retries=3,
      ),
    )
    assert_true(r_conv.error is None)
    assert_eq(preread_count, 2)
    assert_eq(cond_runs, 1)
    assert_eq(seen_parent_id, "p2")
    assert_eq(seen_parent_quota, 99L)
    assert_false(seen_child_had_parent_col)
    assert_eq(
      ctrl_plain
      .find_one(
        "AChild",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
      )
      .unwrap()
      .get("title"),
      Some(@driver.SqlValue::Text("seen:p2")),
    )

    // C3 Concurrent child deletion between pre-read and FOR UPDATE:
    // RetryableWriteConflict retries and converges to clean empty snapshot without stale parent!
    let mut del_cond_child : @storage.Record? = None
    let mut del_cond_parent_count = -1
    let mut del_prereads = 0
    let mut del_injected = false
    ctrl_toctou.register_condition("check_projected_snapshot", fn(cctx) {
      del_cond_child = cctx.snapshot().get("AChild", "c1")
      del_cond_parent_count = cctx.snapshot().get_all("ZParent").length()
      true
    })
    ctrl_toctou.register_action("UpdateProjectedChild", fn(_wctx, _ictx) { () })
    toctou_trace.after_preread_hook = Some(async fn(sql) {
      if sql.contains(child_table) {
        del_prereads = del_prereads + 1
        if !del_injected {
          del_injected = true
          let _ = ctrl_plain
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "AChild",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
            ) catch {
              err =>
                raise @driver.DriverError::QueryFailed(
                  sqlstate=None,
                  message="concurrent child delete failed: " +
                    @debug.to_string(err),
                )
            }
        }
      }
    })
    let r_del_conv = ctrl_toctou.dispatch(
      "UpdateProjectedChild",
      @axiom.InteractionContext::new(
        payload=Map([("child_id", @driver.SqlValue::Text("c1"))]),
      ),
      options=@axiom.DispatchOptions::new(
        isolation=@driver.IsolationLevel::ReadCommitted,
        max_retries=3,
      ),
    )
    assert_true(r_del_conv.error is None)
    assert_eq(del_prereads, 2)
    assert_true(del_cond_child is None)
    assert_eq(del_cond_parent_count, 0)
  })
}
