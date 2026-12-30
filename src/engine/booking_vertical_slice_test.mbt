///|
/// M-01 / S1.4 Booking Vertical Slice (Black-Box PostgreSQL 18 Suite, native + js).
///
/// Target-owned domain architecture (zero pure-transit `*StateEvent` tables, zero cross-table
/// imperative patches, 100% of birth/transition/derived/guard rules owned by target entities):
///   1. `bk_member`  (witness `BkMember`)  — active / suspended member identity
///   2. `bk_slot`    (witness `BkSlot`)    — open / full / closed host anchor with derived `taken`
///   3. `bk_booking` (witness `BkBooking`) — held / declined / cancelled reservation fact & lifecycle

///|
enum BkMember {
  Witness
}

///|
enum BkSlot {
  Witness
}

///|
enum BkBooking {
  Witness
}

///|
/// Builds the complete target-owned Booking domain module.
/// When `batch_ordered` is `false`, `book_batch` omits its `OrderSpec` so tests can verify
/// that `compile_modules` deterministically rejects unordered competing batch reservations.
fn build_booking_vertical_module(
  batch_ordered~ : Bool = true,
) -> @ontology.SchemaModule {
  // =========================================================================
  // Entity 1: `bk_member` (target-owned caller identity & qualification state)
  // =========================================================================
  let (auth_member, ent_member, (m_name, m_state)) = @ontology.define_entity(
    BkMember::Witness,
    "bk_member",
    fn(m) {
      let name = m.fact_string("name")
      let state = m.state_col("state", states=["active", "suspended"], initial_states=[
        "active",
      ])
      (name, state)
    },
  )
  let b_register_member = auth_member.export_birth(
    "register_member",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_member, m_name, @ontology.Expr::Param("name")),
      @ontology.birth_state(auth_member, m_state, "active"),
    ]),
  )
  let t_suspend_member = auth_member.export_transition(
    "suspend_member",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_member, m_state, "suspended"),
    ]),
  )

  // =========================================================================
  // Entity 2: `bk_slot` (target-owned host anchor with capacity & derived `taken`)
  // =========================================================================
  let (auth_slot, ent_slot, (s_owner, s_title, s_cap, s_state, s_taken)) = @ontology.define_entity(
    BkSlot::Witness,
    "bk_slot",
    fn(m) {
      let owner = m.fact_ref(ent_member, "owner_id")
      let title = m.registered_string("title")
      let cap = m.fact_int("cap")
      let state = m.state_col("state", states=["open", "full", "closed"], initial_states=[
        "open",
      ])
      let taken = m.derived_int("taken")
      (owner, title, cap, state, taken)
    },
  )
  let b_create_slot = auth_slot.export_birth(
    "create_slot",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_slot, s_owner, @ontology.Expr::CallerId),
      @ontology.birth_set(auth_slot, s_title, @ontology.Expr::Param("title")),
      @ontology.birth_set(auth_slot, s_cap, @ontology.Expr::Param("cap")),
      @ontology.birth_state(auth_slot, s_state, "open"),
    ]),
  )
  // Parameterless target-owned `SharedTransition` for capacity-reached auto-close (`open -> full`):
  // preserves all `held` bookings while stopping further admissions; exempt from artificial ordering
  // under concurrent/batch `Enters(bk_booking, "held")` causes (D-03.4).
  let t_auto_close_full = auth_slot.export_shared_transition(
    "auto_close_full",
    from_states=Some(["open"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.field_expr(s_taken),
        @ontology.field_expr(s_cap),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_slot, s_state, "full"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let t_close_slot = auth_slot.export_transition(
    "close_slot",
    from_states=Some(["open", "full"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_slot, s_state, "closed"),
    ]),
  )
  let t_close_slot_strict = auth_slot.export_transition(
    "close_slot_strict",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(s_state),
        @ontology.Expr::LitString("closed"),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="SLOT_ALREADY_CLOSED",
        branch_ordinal=0,
      ),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_slot, s_state, "closed"),
      ]),
    ),
  )

  // =========================================================================
  // Entity 3: `bk_booking` (target-owned conditional birth & set-cancel lifecycle)
  // =========================================================================
  let (auth_bk, ent_bk, (b_slot, b_guest, b_state)) = @ontology.define_entity(
    BkBooking::Witness,
    "bk_booking",
    fn(m) {
      let slot = m.fact_ref(ent_slot, "slot_id")
      let guest = m.fact_ref(ent_member, "guest_id")
      let state = m.state_col(
        "state",
        states=["held", "declined", "cancelled"],
        initial_states=["held", "declined"],
      )
      (slot, guest, state)
    },
  )

  // Derived column owned by `bk_slot`: exact count of `held` bookings on this slot.
  let d_slot_taken = auth_slot.define_derived(
    s_taken,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="bk_booking",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("slot_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_state),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )

  // Host-locked conditional birth for single reservation: atomically persists `held` or `declined`.
  let slot_has_room_expr = @ontology.Expr::Binary(
    @ontology.BinaryOp::And,
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="bk_slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="state",
      ),
      @ontology.Expr::LitString("open"),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Lt,
      @ontology.Expr::EntityCol(
        entity="bk_slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="taken",
      ),
      @ontology.Expr::EntityCol(
        entity="bk_slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="cap",
      ),
    ),
  )
  let b_request_booking = auth_bk.export_birth(
    "request_booking",
    body=@ontology.TransitionStmt::Branch(
      cond=slot_has_room_expr,
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::Param("slot_id")),
        @ontology.birth_set(auth_bk, b_guest, @ontology.Expr::CallerId),
        @ontology.birth_state(auth_bk, b_state, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::Param("slot_id")),
        @ontology.birth_set(auth_bk, b_guest, @ontology.Expr::CallerId),
        @ontology.birth_state(auth_bk, b_state, "declined"),
      ]),
    ),
  )
  let b_request_booking_batch = auth_bk.export_birth(
    "request_booking_batch",
    body=@ontology.TransitionStmt::Branch(
      cond=slot_has_room_expr,
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::Param("slot_id")),
        @ontology.birth_set(
          auth_bk,
          b_guest,
          @ontology.Expr::ArgField("guest_id"),
        ),
        @ontology.birth_state(auth_bk, b_state, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_bk, b_slot, @ontology.Expr::Param("slot_id")),
        @ontology.birth_set(
          auth_bk,
          b_guest,
          @ontology.Expr::ArgField("guest_id"),
        ),
        @ontology.birth_state(auth_bk, b_state, "declined"),
      ]),
    ),
  )
  let t_cancel_held = auth_bk.export_transition(
    "cancel_held_booking",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_bk, b_state, "cancelled"),
    ]),
  )

  // =========================================================================
  // Caller Qualification Policies (re-verified in-tx under lock)
  // =========================================================================
  let caller_is_active = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="bk_member",
        row_id_expr=@ontology.Expr::CallerId,
        col="state",
      ),
      @ontology.Expr::LitString("active"),
    ),
  )
  let caller_owns_slot = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="bk_slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="owner_id",
      ),
      @ontology.Expr::CallerId,
    ),
  )
  let active_owner_policy = @ontology.PolicyExpr::And(
    caller_is_active, caller_owns_slot,
  )

  let member_spec = auth_member.build_spec()
  let slot_spec = auth_slot.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_bk_slot_cap_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(s_cap),
          @ontology.Expr::LitInt(1L),
        ),
      ),
    ],
    foreign_keys=[
      {
        name: "fk_bk_slot_owner",
        child_fk_col: "owner_id",
        target_entity: "bk_member",
        parent_ref_col: "id",
      },
    ],
    derived=[d_slot_taken],
  )
  let booking_spec = auth_bk.build_spec(foreign_keys=[
    {
      name: "fk_bk_booking_slot",
      child_fk_col: "slot_id",
      target_entity: "bk_slot",
      parent_ref_col: "id",
    },
    {
      name: "fk_bk_booking_guest",
      child_fk_col: "guest_id",
      target_entity: "bk_member",
      parent_ref_col: "id",
    },
  ])

  @ontology.SchemaModule::new(
    "m_booking_vertical",
    entities=[member_spec, slot_spec, booking_spec],
    interactions=[
      @ontology.InteractionDecl::new(
        "register_member",
        params=[
          {
            name: "member_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "name",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_register_member",
            b_register_member,
            id_expr=@ontology.Expr::Param("member_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="bk_member"),
      ),
      @ontology.InteractionDecl::new(
        "suspend_member",
        params=[
          {
            name: "member_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "a_suspend_member",
            t_suspend_member,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("member_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="bk_member"),
      ),
      @ontology.InteractionDecl::new(
        "create_slot",
        params=[
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "title",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "cap",
            value_type: @ontology.ColumnValueType::Int64,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(caller_is_active),
        actions=[
          @ontology.bind_birth_action(
            "a_create_slot",
            b_create_slot,
            id_expr=@ontology.Expr::Param("slot_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="bk_slot"),
      ),
      @ontology.InteractionDecl::new(
        "book_one",
        params=[
          {
            name: "booking_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(caller_is_active),
        actions=[
          @ontology.bind_birth_action(
            "a_book_one",
            b_request_booking,
            id_expr=@ontology.Expr::Param("booking_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="bk_booking",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(b_slot),
            @ontology.project_field(b_state),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "book_batch",
        params=[
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(caller_is_active),
        actions=[
          @ontology.bind_birth_action(
            "a_book_batch",
            b_request_booking_batch,
            id_expr=@ontology.Expr::ArgField("booking_id"),
            order=if batch_ordered {
              Some(@ontology.OrderSpec::ConstOrder(0L))
            } else {
              None
            },
            is_batch=true,
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="bk_booking"),
      ),
      @ontology.InteractionDecl::new(
        "close_slot",
        params=[
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(active_owner_policy),
        actions=[
          @ontology.bind_action(
            "a_close_slot",
            t_close_slot,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("slot_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="bk_slot"),
      ),
      @ontology.InteractionDecl::new(
        "close_slot_strict",
        params=[
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(active_owner_policy),
        actions=[
          @ontology.bind_action(
            "a_close_slot_strict",
            t_close_slot_strict,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("slot_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="bk_slot"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_shared_transition_on_enter(
        "r_auto_close_slot_on_full",
        ent_bk,
        cause_state="held",
        t_auto_close_full,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="slot_id",
          parent_ref_col="id",
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_cancel_held_on_slot_close",
        ent_slot,
        cause_state="closed",
        t_cancel_held,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="slot_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
  )
}

///|
/// Driver wrapper that captures every executed `(sql, params)` statement inside transactions
/// so Test 6 can run real PostgreSQL 18 `EXPLAIN (COSTS OFF)` on the exact compiled SQL emitted
/// by `Engine::dispatch` (zero hand-written SQL approximations).
priv struct SqlCaptureDriver {
  inner : &@driver.DatabaseDriver
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
priv struct SqlCaptureTx {
  inner : &@driver.TransactionConn
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn query(self, sql, params) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn execute(self, sql, params) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for SqlCaptureTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn begin_transaction(
  self,
  iso,
) {
  let tx = self.inner.begin_transaction(iso)
  let wrapped : SqlCaptureTx = { inner: tx, captured: self.captured, }
  let dyn_tx : &@driver.TransactionConn = wrapped
  dyn_tx
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SqlCaptureDriver with fn close(self) {
  self.inner.close()
}

///|
async fn bk_query_slot(
  pg : &@driver.DatabaseDriver,
  slot_id : String,
) -> (String, Int64, Int64) {
  let rows = pg.query(
    "SELECT \"state\", \"taken\", \"_version\" FROM \"bk_slot\" WHERE \"id\" = $1",
    [@driver.SqlValue::Text(slot_id)],
  )
  assert_eq(rows.length(), 1)
  let st = match rows[0].get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected slot state text")
  }
  let taken = match rows[0].get_at(1) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => fail("expected slot taken int")
  }
  let ver = match rows[0].get_at(2) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => fail("expected slot version int")
  }
  (st, taken, ver)
}

///|
async fn bk_query_booking_states(
  pg : &@driver.DatabaseDriver,
  slot_id : String,
) -> Map[String, String] {
  let rows = pg.query(
    "SELECT \"id\", \"state\" FROM \"bk_booking\" WHERE \"slot_id\" = $1 ORDER BY \"id\" COLLATE \"C\" ASC",
    [@driver.SqlValue::Text(slot_id)],
  )
  let out : Map[String, String] = Map([])
  for r in rows {
    match (r.get_at(0), r.get_at(1)) {
      (Some(@driver.SqlValue::Text(id)), Some(@driver.SqlValue::Text(st))) =>
        out[id] = st
      _ => ()
    }
  }
  out
}

///|
/// Scenario 1: Host-locked conditional branch atomically persists `held`/`declined`
/// birth facts and complete column-level birth `_Change_` audit rows.
async test "booking_s14_01: host-locked conditional birth atomically persists held and declined facts with complete birth _Change_ audit" {
  @driver.with_isolated_pg_db("bk_s14_01", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host Alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("guest_1")),
          ("name", @driver.SqlValue::Text("Guest Bob")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s1")),
          ("title", @driver.SqlValue::Text("Morning Yoga")),
          ("cap", @driver.SqlValue::Int(1L)),
        ]),
        caller_id=Some("host_1"),
      ),
    )

    // 1. First booking sees open slot with taken=0 < cap=1 -> born `held`
    let r1 = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b1")),
          ("slot_id", @driver.SqlValue::Text("s1")),
        ]),
        caller_id=Some("guest_1"),
      ),
    )
    assert_eq(r1.attempts, 1)
    match r1.outcome {
      @engine.DispatchOutcome::Projected(entity="bk_booking", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(rows[0][0], ("id", @driver.SqlValue::Text("b1")))
        assert_eq(rows[0][1], ("slot_id", @driver.SqlValue::Text("s1")))
        assert_eq(rows[0][2], ("state", @driver.SqlValue::Text("held")))
      }
      _ => fail("unexpected outcome for b1")
    }
    // Verify complete birth `_Change_` audit rows for `b1` (slot_id, guest_id, state)
    let chg1 = eng.read_changes(r1.tx_id)
    let b1_audit : Map[String, (Bool, String)] = Map([])
    for row in chg1 {
      if row.get("entity") == Some(@driver.SqlValue::Text("bk_booking")) &&
        row.get("row_id") == Some(@driver.SqlValue::Text("b1")) {
        let col = match row.get("col_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let old_is_null = row.get("old_val") == Some(@driver.SqlValue::Null)
        let nv = match row.get("new_val") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        b1_audit[col] = (old_is_null, nv)
      }
    }
    assert_eq(b1_audit.get("slot_id"), Some((true, "s1")))
    assert_eq(b1_audit.get("guest_id"), Some((true, "guest_1")))
    assert_eq(b1_audit.get("state"), Some((true, "held")))

    // 2. Second booking sees full slot -> atomically commits `declined` birth fact (no rollback!)
    let r2 = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b2")),
          ("slot_id", @driver.SqlValue::Text("s1")),
        ]),
        caller_id=Some("guest_1"),
      ),
    )
    assert_eq(r2.attempts, 1)
    match r2.outcome {
      @engine.DispatchOutcome::Projected(entity="bk_booking", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(rows[0][2], ("state", @driver.SqlValue::Text("declined")))
      }
      _ => fail("unexpected outcome for b2")
    }
    // Verify complete birth `_Change_` audit rows for `b2`
    let chg2 = eng.read_changes(r2.tx_id)
    let b2_audit : Map[String, (Bool, String)] = Map([])
    for row in chg2 {
      if row.get("entity") == Some(@driver.SqlValue::Text("bk_booking")) &&
        row.get("row_id") == Some(@driver.SqlValue::Text("b2")) {
        let col = match row.get("col_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let old_is_null = row.get("old_val") == Some(@driver.SqlValue::Null)
        let nv = match row.get("new_val") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        b2_audit[col] = (old_is_null, nv)
      }
    }
    assert_eq(b2_audit.get("slot_id"), Some((true, "s1")))
    assert_eq(b2_audit.get("guest_id"), Some((true, "guest_1")))
    assert_eq(b2_audit.get("state"), Some((true, "declined")))

    let (st, taken, _ver) = bk_query_slot(pg, "s1")
    assert_eq(st, "full")
    assert_eq(taken, 1L)
  })
}

///|
/// Scenario 2: `is_batch=true` batch seat race folds deterministically by `payload_index`
/// across random arrival shuffles (`slot.taken == actual held count`), while omitting `OrderSpec`
/// is statically rejected with `PlanError::CompileNeedsOrder`.
async test "booking_s14_02: is_batch=true batch seat race folds deterministically by payload_index and rejects unordered batch" {
  // 1. Unordered `book_batch` MUST be statically rejected by `compile_modules`
  let mut got_needs_order = false
  try {
    let _ = @plan.compile_modules([
      build_booking_vertical_module(batch_ordered=false),
    ])
  } catch {
    @plan.PlanError::CompileNeedsOrder(..) => got_needs_order = true
    _ => fail("expected CompileNeedsOrder")
  }
  assert_true(got_needs_order)

  // 2. Ordered `book_batch` folds strictly by `payload_index` regardless of shuffle_seed
  @driver.with_isolated_pg_db("bk_s14_02", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    for g in ["g_0", "g_1", "g_2", "g_3", "g_4"] {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text(g)),
            ("name", @driver.SqlValue::Text("Guest \{g}")),
          ]),
        ),
      )
    }

    // Run 6 distinct shuffle seeds on independent slots (reverse lexicographical IDs to prove
    // ordering follows `payload_index`, NOT primary-key alphabetical order!).
    for seed_i = 1; seed_i <= 6; seed_i = seed_i + 1 {
      let sid = "s_batch_\{seed_i}"
      let _ = eng.dispatch(
        "create_slot",
        input=@engine.DispatchInput::new(
          params=Map([
            ("slot_id", @driver.SqlValue::Text(sid)),
            ("title", @driver.SqlValue::Text("Batch Slot \{seed_i}")),
            ("cap", @driver.SqlValue::Int(2L)),
          ]),
          caller_id=Some("host_1"),
        ),
      )
      // IDs intentionally ordered z > y > x > w > v so PK order opposes payload_index order!
      let batch_items : Array[Map[String, @driver.SqlValue]] = [
        Map([
          ("booking_id", @driver.SqlValue::Text("z_\{seed_i}_0")),
          ("guest_id", @driver.SqlValue::Text("g_0")),
        ]),
        Map([
          ("booking_id", @driver.SqlValue::Text("y_\{seed_i}_1")),
          ("guest_id", @driver.SqlValue::Text("g_1")),
        ]),
        Map([
          ("booking_id", @driver.SqlValue::Text("x_\{seed_i}_2")),
          ("guest_id", @driver.SqlValue::Text("g_2")),
        ]),
        Map([
          ("booking_id", @driver.SqlValue::Text("w_\{seed_i}_3")),
          ("guest_id", @driver.SqlValue::Text("g_3")),
        ]),
        Map([
          ("booking_id", @driver.SqlValue::Text("v_\{seed_i}_4")),
          ("guest_id", @driver.SqlValue::Text("g_4")),
        ]),
      ]
      let _ = eng.dispatch(
        "book_batch",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text(sid))]),
          batch_items=Map([("a_book_batch", batch_items)]),
          caller_id=Some("host_1"),
          shuffle_seed=Some(seed_i.to_int64() * 97L),
        ),
      )
      let states = bk_query_booking_states(pg, sid)
      assert_eq(states.get("z_\{seed_i}_0"), Some("held"))
      assert_eq(states.get("y_\{seed_i}_1"), Some("held"))
      assert_eq(states.get("x_\{seed_i}_2"), Some("declined"))
      assert_eq(states.get("w_\{seed_i}_3"), Some("declined"))
      assert_eq(states.get("v_\{seed_i}_4"), Some("declined"))

      let (s_st, taken, _ver) = bk_query_slot(pg, sid)
      assert_eq(taken, 2L)
      assert_eq(s_st, "full")
    }
  })
}

///|
/// Scenario 3: Reaching capacity (`taken >= cap`) cascades `bk_slot` auto-close (`open -> full`),
/// keeping existing `held` reservations intact and declining any subsequent booking requests.
async test "booking_s14_03: reaching capacity auto-closes slot (open -> full), preserves held bookings, and declines further bookings" {
  @driver.with_isolated_pg_db("bk_s14_03", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s_cap3")),
          ("title", @driver.SqlValue::Text("Workshop")),
          ("cap", @driver.SqlValue::Int(3L)),
        ]),
        caller_id=Some("host_1"),
      ),
    )

    // Bookings 1 & 2: slot remains `open`
    for i = 1; i <= 2; i = i + 1 {
      let _ = eng.dispatch(
        "book_one",
        input=@engine.DispatchInput::new(
          params=Map([
            ("booking_id", @driver.SqlValue::Text("b_\{i}")),
            ("slot_id", @driver.SqlValue::Text("s_cap3")),
          ]),
          caller_id=Some("host_1"),
        ),
      )
      let (st, taken, _ver) = bk_query_slot(pg, "s_cap3")
      assert_eq(st, "open")
      assert_eq(taken, i.to_int64())
    }

    // Booking 3 fills capacity (taken=3 == cap=3) -> Layer 1 cascades `open -> full`
    let r3 = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b_3")),
          ("slot_id", @driver.SqlValue::Text("s_cap3")),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    assert_eq(r3.layers_executed, 2)
    let (st3, taken3, _ver3) = bk_query_slot(pg, "s_cap3")
    assert_eq(st3, "full")
    assert_eq(taken3, 3L)

    // Booking 4 arrives after auto-close -> born `declined`, slot stays `full` with `taken == 3`
    let _ = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b_4")),
          ("slot_id", @driver.SqlValue::Text("s_cap3")),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    let states = bk_query_booking_states(pg, "s_cap3")
    assert_eq(states.get("b_1"), Some("held"))
    assert_eq(states.get("b_2"), Some("held"))
    assert_eq(states.get("b_3"), Some("held"))
    assert_eq(states.get("b_4"), Some("declined"))
    let (st4, taken4, _ver4) = bk_query_slot(pg, "s_cap3")
    assert_eq(st4, "full")
    assert_eq(taken4, 3L)
  })
}

///|
/// Scenario 4: Closing a slot (from `open` OR `full`) bumps parent-anchor `_version` and
/// set-cancels all `held` bookings while leaving `declined` bookings untouched (`taken == 0`).
async test "booking_s14_04: manual close from open and full bumps parent anchor _version and set-cancels held while preserving declined" {
  @driver.with_isolated_pg_db("bk_s14_04", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )

    // Case A: Close a `full` slot that has both `held` (2) and `declined` (2) bookings
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s_full")),
          ("title", @driver.SqlValue::Text("Full Slot")),
          ("cap", @driver.SqlValue::Int(2L)),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    let (_, _, ver0) = bk_query_slot(pg, "s_full")
    assert_eq(ver0, 1L)

    let _ = eng.dispatch(
      "book_batch",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_full"))]),
        batch_items=Map([
          (
            "a_book_batch",
            [
              Map([
                ("booking_id", @driver.SqlValue::Text("bf_1")),
                ("guest_id", @driver.SqlValue::Text("host_1")),
              ]),
              Map([
                ("booking_id", @driver.SqlValue::Text("bf_2")),
                ("guest_id", @driver.SqlValue::Text("host_1")),
              ]),
              Map([
                ("booking_id", @driver.SqlValue::Text("bf_3")),
                ("guest_id", @driver.SqlValue::Text("host_1")),
              ]),
              Map([
                ("booking_id", @driver.SqlValue::Text("bf_4")),
                ("guest_id", @driver.SqlValue::Text("host_1")),
              ]),
            ],
          ),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    let (st_before, taken_before, ver_before) = bk_query_slot(pg, "s_full")
    assert_eq(st_before, "full")
    assert_eq(taken_before, 2L)
    // Parent anchor `_version` was incremented on entry + auto-close!
    assert_true(ver_before > ver0)

    let r_close = eng.dispatch(
      "close_slot",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_full"))]),
        caller_id=Some("host_1"),
      ),
    )
    let (st_after, taken_after, ver_after) = bk_query_slot(pg, "s_full")
    assert_eq(st_after, "closed")
    assert_eq(taken_after, 0L)
    // Layer 0 close (+1) + Layer 1 Mode C IVM delta (+1) == ver_before + 2, strictly matching UpdatedVersion!
    assert_eq(ver_after, ver_before + 2L)
    match r_close.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="bk_slot", version~) =>
        assert_eq(version, ver_after)
      _ => fail("expected UpdatedVersion")
    }
    let full_states = bk_query_booking_states(pg, "s_full")
    assert_eq(full_states.get("bf_1"), Some("cancelled"))
    assert_eq(full_states.get("bf_2"), Some("cancelled"))
    assert_eq(full_states.get("bf_3"), Some("declined"))
    assert_eq(full_states.get("bf_4"), Some("declined"))

    // Verify `_Change_` recorded cancellations ONLY for `bf_1`/`bf_2`, NEVER for `bf_3`/`bf_4`
    let close_changes = eng.read_changes(r_close.tx_id)
    let cancelled_ids : Map[String, Bool] = Map([])
    for row in close_changes {
      if row.get("entity") == Some(@driver.SqlValue::Text("bk_booking")) {
        match row.get("row_id") {
          Some(@driver.SqlValue::Text(rid)) => cancelled_ids[rid] = true
          _ => ()
        }
      }
    }
    assert_true(cancelled_ids.contains("bf_1"))
    assert_true(cancelled_ids.contains("bf_2"))
    assert_false(cancelled_ids.contains("bf_3"))
    assert_false(cancelled_ids.contains("bf_4"))

    // Case B: Close an `open` slot directly (`open -> closed`)
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s_open")),
          ("title", @driver.SqlValue::Text("Open Slot")),
          ("cap", @driver.SqlValue::Int(5L)),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    let _ = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("bo_1")),
          ("slot_id", @driver.SqlValue::Text("s_open")),
        ]),
        caller_id=Some("host_1"),
      ),
    )
    let (_, _, v_open_before) = bk_query_slot(pg, "s_open")
    let r_close_open = eng.dispatch(
      "close_slot",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_open"))]),
        caller_id=Some("host_1"),
      ),
    )
    let (st_o, taken_o, v_open_after) = bk_query_slot(pg, "s_open")
    assert_eq(st_o, "closed")
    assert_eq(taken_o, 0L)
    assert_eq(v_open_after, v_open_before + 2L)
    match r_close_open.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="bk_slot", version~) =>
        assert_eq(version, v_open_after)
      _ => fail("expected UpdatedVersion on open slot close")
    }
    assert_eq(
      bk_query_booking_states(pg, "s_open").get("bo_1"),
      Some("cancelled"),
    )
  })
}

///|
/// Scenario 5: `@driver.CountingDriver` proves strictly constant `tx_attempts == 1`,
/// `committed_tx == 1`, `sql_count`, `total_bound_params`, and `normalized_sql_templates`
/// across `M in {1, 20, 1000}` for `close_slot`, `book_one`, and `book_batch`.
async test "booking_s14_05: CountingDriver proves O(1) constant SQL, params, and templates across M in {1,20,1000} for close_slot, book_one, and book_batch" {
  @driver.with_isolated_pg_db("bk_s14_05", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng = @engine.Engine::open(cd_drv, plan)

    // Seed background members, slots, and bookings via bulk SQL so M in {1, 20, 1000} is fast
    let _ = pg.execute(
      "INSERT INTO \"bk_member\" (\"id\", \"name\", \"state\") VALUES ('host_1', 'Host', 'active'), ('guest_1', 'Guest', 'active')",
      [],
    )
    // Slots for close_slot (M = 1, 20, 1000 held + 2 declined each)
    let _ = pg.execute(
      "INSERT INTO \"bk_slot\" (\"id\", \"owner_id\", \"title\", \"cap\", \"state\", \"taken\") VALUES ('sc_1', 'host_1', 'C1', 5000, 'open', 1), ('sc_20', 'host_1', 'C20', 5000, 'open', 20), ('sc_1000', 'host_1', 'C1000', 5000, 'open', 1000), ('sb_1', 'host_1', 'B1', 5000, 'open', 1), ('sb_20', 'host_1', 'B20', 5000, 'open', 20), ('sb_1000', 'host_1', 'B1000', 5000, 'open', 1000), ('sbat_1', 'host_1', 'Bat1', 1, 'open', 0), ('sbat_20', 'host_1', 'Bat20', 1, 'open', 0), ('sbat_1000', 'host_1', 'Bat1000', 1, 'open', 0)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"bk_booking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") SELECT 'c1_' || g, 'sc_1', 'guest_1', 'held' FROM generate_series(1, 1) AS g UNION ALL SELECT 'c20_' || g, 'sc_20', 'guest_1', 'held' FROM generate_series(1, 20) AS g UNION ALL SELECT 'c1000_' || g, 'sc_1000', 'guest_1', 'held' FROM generate_series(1, 1000) AS g UNION ALL VALUES ('cd_1', 'sc_1', 'guest_1', 'declined'), ('cd_20', 'sc_20', 'guest_1', 'declined'), ('cd_1000', 'sc_1000', 'guest_1', 'declined') UNION ALL SELECT 'b1_' || g, 'sb_1', 'guest_1', 'held' FROM generate_series(1, 1) AS g UNION ALL SELECT 'b20_' || g, 'sb_20', 'guest_1', 'held' FROM generate_series(1, 20) AS g UNION ALL SELECT 'b1000_' || g, 'sb_1000', 'guest_1', 'held' FROM generate_series(1, 1000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"bk_member\", \"bk_slot\", \"bk_booking\"", [])

    // 1. `close_slot` cancelling M in {1, 20, 1000} held bookings
    let mut close_sql = -1
    let mut close_params = -1
    let mut close_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for sid in ["sc_1", "sc_20", "sc_1000"] {
      cd.reset()
      let _ = eng.dispatch(
        "close_slot",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text(sid))]),
          caller_id=Some("host_1"),
        ),
      )
      let snap = cd.snapshot()
      assert_eq(snap.tx_attempts, 1)
      assert_eq(snap.committed_tx, 1)
      if close_sql < 0 {
        close_sql = snap.sql_count
        close_params = snap.total_bound_params
        close_tmpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, close_sql)
        assert_eq(snap.total_bound_params, close_params)
        assert_eq(snap.normalized_sql_templates, close_tmpls)
      }
      let (st, taken, _) = bk_query_slot(pg, sid)
      assert_eq(st, "closed")
      assert_eq(taken, 0L)
      let decl_rows = pg.query(
        "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1 AND \"state\" = 'declined'",
        [@driver.SqlValue::Text(sid)],
      )
      assert_eq(decl_rows[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    }

    // 2. `book_one` birth on slots with M in {1, 20, 1000} existing bookings
    let mut one_sql = -1
    let mut one_params = -1
    let mut one_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for pair in [("sb_1", 2L), ("sb_20", 21L), ("sb_1000", 1001L)] {
      cd.reset()
      let _ = eng.dispatch(
        "book_one",
        input=@engine.DispatchInput::new(
          params=Map([
            ("booking_id", @driver.SqlValue::Text("new_one_\{pair.0}")),
            ("slot_id", @driver.SqlValue::Text(pair.0)),
          ]),
          caller_id=Some("guest_1"),
        ),
      )
      let snap = cd.snapshot()
      assert_eq(snap.tx_attempts, 1)
      assert_eq(snap.committed_tx, 1)
      if one_sql < 0 {
        one_sql = snap.sql_count
        one_params = snap.total_bound_params
        one_tmpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, one_sql)
        assert_eq(snap.total_bound_params, one_params)
        assert_eq(snap.normalized_sql_templates, one_tmpls)
      }
      let (_, taken, _) = bk_query_slot(pg, pair.0)
      assert_eq(taken, pair.1)
    }

    // 3. `book_batch` racing M in {1, 20, 1000} batch items against cap=1 slot (1 held + M-1 declined)
    let mut bat_sql = -1
    let mut bat_params = -1
    let mut bat_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for spec in [("sbat_1", 1), ("sbat_20", 20), ("sbat_1000", 1000)] {
      let sid = spec.0
      let cnt = spec.1
      let items : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < cnt; i = i + 1 {
        items.push(
          Map([
            ("booking_id", @driver.SqlValue::Text("bat_\{sid}_\{i}")),
            ("guest_id", @driver.SqlValue::Text("guest_1")),
          ]),
        )
      }
      cd.reset()
      let _ = eng.dispatch(
        "book_batch",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text(sid))]),
          batch_items=Map([("a_book_batch", items)]),
          caller_id=Some("host_1"),
        ),
      )
      let snap = cd.snapshot()
      assert_eq(snap.tx_attempts, 1)
      assert_eq(snap.committed_tx, 1)
      if bat_sql < 0 {
        bat_sql = snap.sql_count
        bat_params = snap.total_bound_params
        bat_tmpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, bat_sql)
        assert_eq(snap.total_bound_params, bat_params)
        assert_eq(snap.normalized_sql_templates, bat_tmpls)
      }
      let (st, taken, _) = bk_query_slot(pg, sid)
      assert_eq(st, "full")
      assert_eq(taken, 1L)
      let decl_cnt = pg.query(
        "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1 AND \"state\" = 'declined'",
        [@driver.SqlValue::Text(sid)],
      )
      assert_eq(
        decl_cnt[0].get_at(0),
        Some(@driver.SqlValue::Int((cnt - 1).to_int64())),
      )
    }
  })
}

///|
/// Scenario 6: High-cardinality (5,000+ rows per table) real PG 18.7 `EXPLAIN (COSTS OFF)`
/// on EVERY captured SQL statement emitted by `book_one`, `book_batch`, and `close_slot`
/// proves zero unindexed `Seq Scan`.
async test "booking_s14_06: high-cardinality (5,000+ rows) real PG 18.7 EXPLAIN on captured engine SQL has zero unindexed Seq Scan" {
  @driver.with_isolated_pg_db("bk_s14_06", max_connections=2, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let cap_drv : SqlCaptureDriver = { inner: pg, captured: [], }
    let drv_dyn : &@driver.DatabaseDriver = cap_drv
    let eng = @engine.Engine::open(drv_dyn, plan)

    // Seed 5,000+ background members, 5,000+ background slots, and 5,050+ high-cardinality bookings
    // distributed across the 5,000 background slots so PG 18 planner sees true high cardinality.
    let _ = pg.execute(
      "INSERT INTO \"bk_member\" (\"id\", \"name\", \"state\") SELECT 'm_pad_' || g, 'Member ' || g, 'active' FROM generate_series(1, 5000) AS g UNION ALL VALUES ('host_hc', 'Host HC', 'active'), ('guest_hc', 'Guest HC', 'active')",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"bk_slot\" (\"id\", \"owner_id\", \"title\", \"cap\", \"state\", \"taken\") SELECT 's_pad_' || g, 'm_pad_' || g, 'Pad ' || g, 10, 'open', 1 FROM generate_series(1, 5000) AS g UNION ALL VALUES ('s_hc_one', 'host_hc', 'One', 5, 'open', 0), ('s_hc_bat', 'host_hc', 'Bat', 2, 'open', 0), ('s_hc_close', 'host_hc', 'Close', 100, 'open', 50)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"bk_booking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") SELECT 'b_pad_' || g, 's_pad_' || g, 'guest_hc', 'held' FROM generate_series(1, 5000) AS g UNION ALL SELECT 'b_hc_cl_' || g, 's_hc_close', 'guest_hc', 'held' FROM generate_series(1, 50) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"bk_member\", \"bk_slot\", \"bk_booking\"", [])

    // Capture real SQL statements from `book_one`, `book_batch`, and `close_slot`
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b_hc_one_1")),
          ("slot_id", @driver.SqlValue::Text("s_hc_one")),
        ]),
        caller_id=Some("guest_hc"),
      ),
    )
    let _ = eng.dispatch(
      "book_batch",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_hc_bat"))]),
        batch_items=Map([
          (
            "a_book_batch",
            [
              Map([
                ("booking_id", @driver.SqlValue::Text("b_hc_bat_1")),
                ("guest_id", @driver.SqlValue::Text("guest_hc")),
              ]),
              Map([
                ("booking_id", @driver.SqlValue::Text("b_hc_bat_2")),
                ("guest_id", @driver.SqlValue::Text("guest_hc")),
              ]),
              Map([
                ("booking_id", @driver.SqlValue::Text("b_hc_bat_3")),
                ("guest_id", @driver.SqlValue::Text("guest_hc")),
              ]),
            ],
          ),
        ]),
        caller_id=Some("host_hc"),
      ),
    )
    let _ = eng.dispatch(
      "close_slot",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_hc_close"))]),
        caller_id=Some("host_hc"),
      ),
    )

    // Run real `EXPLAIN (COSTS OFF)` on every captured DML/query statement
    let mut explained_count : Int32 = 0
    for entry in cap_drv.captured {
      let sql = entry.0
      let params = entry.1
      if sql.has_prefix("SET ") || sql.has_prefix("LOCK TABLE ") {
        continue
      }
      let ex_rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
      let plan_buf = StringBuilder()
      for r in ex_rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(line)) =>
            plan_buf.write_string(line + "\n")
          _ => ()
        }
      }
      let plan_text = plan_buf.to_string()
      if plan_text.contains("Seq Scan") {
        fail("Unexpected Seq Scan!\nSQL: \{sql}\nPLAN:\n\{plan_text}")
      }
      explained_count = explained_count + 1
    }
    assert_true(explained_count >= 15)
  })
}

///|
/// Scenario 7: Real PostgreSQL 18 multi-connection concurrent race for the last seat(s)
/// via `@async.with_task_group` converges under bounded retries with zero overselling.
async test "booking_s14_07: PG 18 multi-connection concurrent race for last seat converges with zero overselling" {
  @driver.with_isolated_pg_db("bk_s14_07", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan, max_retries=16)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    for i = 0; i < 4; i = i + 1 {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text("racer_\{i}")),
            ("name", @driver.SqlValue::Text("Racer \{i}")),
          ]),
        ),
      )
    }

    // Round 1 (cap=1, 4 concurrent racers) and Round 2 (cap=2, 4 concurrent racers)
    for round in [("s_race_1", 1L), ("s_race_2", 2L)] {
      let sid = round.0
      let cap = round.1
      let _ = eng.dispatch(
        "create_slot",
        input=@engine.DispatchInput::new(
          params=Map([
            ("slot_id", @driver.SqlValue::Text(sid)),
            ("title", @driver.SqlValue::Text("Race \{sid}")),
            ("cap", @driver.SqlValue::Int(cap)),
          ]),
          caller_id=Some("host_1"),
        ),
      )

      let outcomes : Array[String] = Array::make(4, "")
      @async.with_task_group(fn(group) {
        for i = 0; i < 4; i = i + 1 {
          let idx = i
          group.spawn_bg(async fn() {
            let res = eng.dispatch(
              "book_one",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("booking_id", @driver.SqlValue::Text("b_\{sid}_\{idx}")),
                  ("slot_id", @driver.SqlValue::Text(sid)),
                ]),
                caller_id=Some("racer_\{idx}"),
              ),
            )
            match res.outcome {
              @engine.DispatchOutcome::Projected(rows~, ..) =>
                if rows.length() == 1 {
                  match rows[0][2].1 {
                    @driver.SqlValue::Text(st) => outcomes[idx] = st
                    _ => ()
                  }
                }
              _ => ()
            }
          })
        }
      })

      let mut held_cnt : Int64 = 0L
      let mut decl_cnt : Int64 = 0L
      for st in outcomes {
        if st == "held" {
          held_cnt = held_cnt + 1L
        } else if st == "declined" {
          decl_cnt = decl_cnt + 1L
        } else {
          fail("unexpected booking state: \{st}")
        }
      }
      assert_eq(held_cnt, cap)
      assert_eq(decl_cnt, 4L - cap)

      let (slot_st, slot_taken, _ver) = bk_query_slot(pg, sid)
      assert_eq(slot_st, "full")
      assert_eq(slot_taken, cap)
    }
  })
}

///|
/// Scenario 8: Real PostgreSQL 18 multi-connection concurrent `book_one` vs `close_slot`
/// interleaving converges under bounded retries with zero leaked `held` rows (`held == 0 && taken == 0`).
async test "booking_s14_08: PG 18 multi-connection concurrent book_one vs close_slot interleaving has zero leaked held rows" {
  @driver.with_isolated_pg_db("bk_s14_08", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan, max_retries=20)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    for i = 0; i < 3; i = i + 1 {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text("g_\{i}")),
            ("name", @driver.SqlValue::Text("Guest \{i}")),
          ]),
        ),
      )
    }

    // Run 4 independent concurrent rounds of 3 concurrent `book_one` + 1 concurrent `close_slot`
    for r = 0; r < 4; r = r + 1 {
      let sid = "s_interleave_\{r}"
      let _ = eng.dispatch(
        "create_slot",
        input=@engine.DispatchInput::new(
          params=Map([
            ("slot_id", @driver.SqlValue::Text(sid)),
            ("title", @driver.SqlValue::Text("Interleave \{r}")),
            ("cap", @driver.SqlValue::Int(10L)),
          ]),
          caller_id=Some("host_1"),
        ),
      )

      @async.with_task_group(fn(group) {
        // 3 concurrent booking tasks
        for i = 0; i < 3; i = i + 1 {
          let idx = i
          group.spawn_bg(async fn() {
            let _ = eng.dispatch(
              "book_one",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("booking_id", @driver.SqlValue::Text("bi_\{r}_\{idx}")),
                  ("slot_id", @driver.SqlValue::Text(sid)),
                ]),
                caller_id=Some("g_\{idx}"),
              ),
            )
          })
        }
        // 1 concurrent close_slot task
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "close_slot",
            input=@engine.DispatchInput::new(
              params=Map([("slot_id", @driver.SqlValue::Text(sid))]),
              caller_id=Some("host_1"),
            ),
          )
        })
      })

      let (slot_st, slot_taken, _ver) = bk_query_slot(pg, sid)
      assert_eq(slot_st, "closed")
      assert_eq(slot_taken, 0L)
      let states = bk_query_booking_states(pg, sid)
      assert_eq(states.length(), 3)
      let mut leaked_held : Int32 = 0
      for _, st in states {
        if st == "held" {
          leaked_held = leaked_held + 1
        }
        assert_true(st == "cancelled" || st == "declined")
      }
      assert_eq(leaked_held, 0)
    }
  })
}

///|
/// Scenario 9: In-transaction caller qualification re-verification (`reverify_caller_in_tx`)
/// and deterministic refusal codes (unauthenticated, suspended, non-owner, already-closed,
/// and real concurrent `suspend_member` vs `book_one`).
async test "booking_s14_09: reverify_caller_in_tx enforces lock-protected caller and owner qualification with deterministic refusals" {
  @driver.with_isolated_pg_db("bk_s14_09", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan, max_retries=16)

    for
      pair in [
        ("host_1", "Host"),
        ("guest_ok", "Active Guest"),
        ("guest_bad", "Suspended Guest"),
        ("guest_race", "Racing Guest"),
      ] {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text(pair.0)),
            ("name", @driver.SqlValue::Text(pair.1)),
          ]),
        ),
      )
    }
    let _ = eng.dispatch(
      "suspend_member",
      input=@engine.DispatchInput::new(
        params=Map([("member_id", @driver.SqlValue::Text("guest_bad"))]),
      ),
    )
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s_auth")),
          ("title", @driver.SqlValue::Text("Auth Slot")),
          ("cap", @driver.SqlValue::Int(5L)),
        ]),
        caller_id=Some("host_1"),
      ),
    )

    // 1. Unauthenticated caller -> `CALLER_UNAUTHENTICATED`
    let mut got_unauth = false
    try {
      let _ = eng.dispatch(
        "book_one",
        input=@engine.DispatchInput::new(
          params=Map([
            ("booking_id", @driver.SqlValue::Text("b_unauth")),
            ("slot_id", @driver.SqlValue::Text("s_auth")),
          ]),
          caller_id=None,
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_UNAUTHENTICATED") =>
        got_unauth = true
      err => fail("expected CALLER_UNAUTHENTICATED, got: \{err}")
    }
    assert_true(got_unauth)

    // 2. Non-existent caller -> Fail-Closed `CALLER_POLICY_DENIED`
    let mut got_unknown = false
    try {
      let _ = eng.dispatch(
        "book_one",
        input=@engine.DispatchInput::new(
          params=Map([
            ("booking_id", @driver.SqlValue::Text("b_ghost")),
            ("slot_id", @driver.SqlValue::Text("s_auth")),
          ]),
          caller_id=Some("ghost_caller"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
        got_unknown = true
      err => fail("expected CALLER_POLICY_DENIED for ghost, got: \{err}")
    }
    assert_true(got_unknown)

    // 3. Suspended caller -> `CALLER_POLICY_DENIED`, zero booking rows persisted
    let mut got_susp = false
    try {
      let _ = eng.dispatch(
        "book_one",
        input=@engine.DispatchInput::new(
          params=Map([
            ("booking_id", @driver.SqlValue::Text("b_susp")),
            ("slot_id", @driver.SqlValue::Text("s_auth")),
          ]),
          caller_id=Some("guest_bad"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
        got_susp = true
      err => fail("expected CALLER_POLICY_DENIED for suspended, got: \{err}")
    }
    assert_true(got_susp)

    // 4. Active non-owner calling `close_slot` -> `CALLER_POLICY_DENIED`
    let mut got_non_owner = false
    try {
      let _ = eng.dispatch(
        "close_slot",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text("s_auth"))]),
          caller_id=Some("guest_ok"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
        got_non_owner = true
      err => fail("expected CALLER_POLICY_DENIED for non-owner, got: \{err}")
    }
    assert_true(got_non_owner)
    assert_eq(bk_query_booking_states(pg, "s_auth").length(), 0)

    // 5. Real concurrent `suspend_member(guest_race)` vs `book_one(caller=guest_race)`:
    //    must serialize cleanly without TOCTOU anomalies.
    let race_book_result : Ref[String] = { val: "", }
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = eng.dispatch(
          "suspend_member",
          input=@engine.DispatchInput::new(
            params=Map([("member_id", @driver.SqlValue::Text("guest_race"))]),
          ),
        )
      })
      group.spawn_bg(async fn() {
        try {
          let _ = eng.dispatch(
            "book_one",
            input=@engine.DispatchInput::new(
              params=Map([
                ("booking_id", @driver.SqlValue::Text("b_race_auth")),
                ("slot_id", @driver.SqlValue::Text("s_auth")),
              ]),
              caller_id=Some("guest_race"),
            ),
          )
          race_book_result.val = "COMMITTED"
        } catch {
          @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
            race_book_result.val = "REFUSED"
          err => fail("unexpected error in concurrent caller race: \{err}")
        }
      })
    })
    assert_true(
      race_book_result.val == "COMMITTED" || race_book_result.val == "REFUSED",
    )
    let race_rows = bk_query_booking_states(pg, "s_auth")
    if race_book_result.val == "REFUSED" {
      assert_false(race_rows.contains("b_race_auth"))
    } else {
      assert_eq(race_rows.get("b_race_auth"), Some("held"))
    }

    // 6. Owner closes slot, then strict second close returns deterministic `SLOT_ALREADY_CLOSED`
    let _ = eng.dispatch(
      "close_slot_strict",
      input=@engine.DispatchInput::new(
        params=Map([("slot_id", @driver.SqlValue::Text("s_auth"))]),
        caller_id=Some("host_1"),
      ),
    )
    let mut got_already_closed = false
    try {
      let _ = eng.dispatch(
        "close_slot_strict",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text("s_auth"))]),
          caller_id=Some("host_1"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SLOT_ALREADY_CLOSED") =>
        got_already_closed = true
      err => fail("expected SLOT_ALREADY_CLOSED, got: \{err}")
    }
    assert_true(got_already_closed)
  })
}

///|
/// Scenario 10: Passing `SqliteDriver::open_memory()` with the compiled Booking `CompiledPlan`
/// into `Engine::open` / `Engine::new` returns `EngineError::UnsupportedDialect`, and verifies
/// `R-04` (zero false compiler rejections across all normal Booking domain rules, zero `*StateEvent` tables).
async test "booking_s14_10: SqliteDriver rejected with UnsupportedDialect on Booking CompiledPlan and R-04 zero false rejections" {
  let booking_mod = build_booking_vertical_module()
  // Verify R-04 structural purity: 3 target-owned entities, 0 pure-transit `*StateEvent` tables
  assert_eq(booking_mod.entities.length(), 3)
  for ent in booking_mod.entities {
    assert_false(ent.name().contains("StateEvent"))
  }
  // Normal Booking domain rules compile with 0 false rejections
  let plan = @plan.compile_modules([booking_mod])
  assert_eq(plan.interactions().length(), 7)
  assert_eq(plan.cascade_rules().length(), 2)
  // D-07 / D-08 / R-06: all 7 Booking interactions form one closed conflict group with
  // Shared two-level group gate and G_tbl-ordered exclusive anchor prelocks (`bk_member < bk_slot`).
  for ip in plan.interactions() {
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip.requires_step2_runtime_protocol)
    if ip.name == "book_one" ||
      ip.name == "book_batch" ||
      ip.name == "close_slot" ||
      ip.name == "close_slot_strict" {
      assert_eq(ip.unified_prelocks.length(), 2)
      assert_eq(ip.unified_prelocks[0].entity, "bk_member")
      assert_eq(ip.unified_prelocks[1].entity, "bk_slot")
    } else if ip.name == "create_slot" {
      assert_eq(ip.unified_prelocks.length(), 1)
      assert_eq(ip.unified_prelocks[0].entity, "bk_member")
    }
  }

  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  let mut got_new_err = false
  try {
    let _ = @engine.Engine::new(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect="sqlite") =>
      got_new_err = true
    err => fail("expected UnsupportedDialect from Engine::new, got: \{err}")
  }
  assert_true(got_new_err)

  let mut got_open_err = false
  try {
    let _ = @engine.Engine::open(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect="sqlite") =>
      got_open_err = true
    err => fail("expected UnsupportedDialect from Engine::open, got: \{err}")
  }
  assert_true(got_open_err)
  sqlite_drv.close()
}
