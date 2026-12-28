///|
/// Vertical Slice 1 (Booking): Equivalent `close_slot` cascade comparison between
/// real frozen Axiom v2 (`Controller::dispatch`) and real target-owned new kernel
/// (`Engine::dispatch`) via the same `@driver.CountingDriver` on isolated PG 18.7.

///|
enum CmpBkMember {
  Witness
}

///|
enum CmpBkSlot {
  Witness
}

///|
enum CmpBkBooking {
  Witness
}

///|
fn build_nk_booking_module() -> @ontology.SchemaModule {
  let (auth_member, ent_member, (m_name, m_state)) = @ontology.define_entity(
    CmpBkMember::Witness,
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

  let (auth_slot, ent_slot, (s_owner, s_title, s_cap, s_state, s_taken)) = @ontology.define_entity(
    CmpBkSlot::Witness,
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
  let t_close_slot = auth_slot.export_transition(
    "close_slot",
    from_states=Some(["open", "full"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_slot, s_state, "closed"),
    ]),
  )

  let (auth_bk, _ent_bk, (b_slot, b_guest, b_state)) = @ontology.define_entity(
    CmpBkBooking::Witness,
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
  let t_cancel_held = auth_bk.export_transition(
    "cancel_held_booking",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_bk, b_state, "cancelled"),
    ]),
  )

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
  let _ = (b_slot, b_guest)

  @ontology.SchemaModule::new(
    "m_cmp_booking",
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
        "close_slot",
        params=[
          {
            name: "slot_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        reverify_caller_in_tx=true,
        caller_policy=Some(
          @ontology.PolicyExpr::And(caller_is_active, caller_owns_slot),
        ),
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
    ],
    cascade_rules=[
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
fn build_v2_booking_schema() -> @core.Schema raise {
  let member_ent = @core.Entity::new("V2BkMember", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("active")),
      ),
    ),
  ])
  let slot = @core.Entity::new("V2BkSlot", properties=[
    @core.Property::string("owner_id", nullable=false),
    @core.Property::string("title", nullable=false),
    @core.Property::int("cap", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("open"))),
    ),
    @core.Property::int(
      "taken",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let booking = @core.Entity::new("V2BkBooking", properties=[
    @core.Property::string("slot_id", nullable=false),
    @core.Property::string("guest_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("held"))),
    ),
  ])
  // Pure-transit state event tables required by frozen Axiom v2 RecordStateMachine
  let slot_evt = @core.Entity::new("V2BkSlotStateEvent", properties=[
    @core.Property::string("slot_id", nullable=false),
    @core.Property::string("op", nullable=false),
  ])
  let booking_evt = @core.Entity::new("V2BkBookingStateEvent", properties=[
    @core.Property::string("booking_id", nullable=false),
    @core.Property::string("op", nullable=false),
  ])

  let slot_rsm = @core.ComputationBinding::new(
    id=Some("v2_bk_slot_rsm"),
    target=@core.BindingTarget::Properties(record="V2BkSlot", properties=[
      "state",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="state",
        states=[
          @core.StateNodeSpec::new("open"),
          @core.StateNodeSpec::new("full"),
          @core.StateNodeSpec::new("closed"),
        ],
        initial_state="open",
        transfers=[
          @core.RecordStateTransferSpec::from_many(
            from_states=["open", "full"],
            next="closed",
            trigger_record="V2BkSlotStateEvent",
            target_id_path="slot_id",
            trigger_match=Some(
              @core.BoolExp::atom(
                "op",
                @core.MatchOp::eq(Json::string("close")),
              ),
            ),
          ),
        ],
      ),
    ),
  )
  let booking_rsm = @core.ComputationBinding::new(
    id=Some("v2_bk_booking_rsm"),
    target=@core.BindingTarget::Properties(record="V2BkBooking", properties=[
      "state",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="state",
        states=[
          @core.StateNodeSpec::new("held"),
          @core.StateNodeSpec::new("declined"),
          @core.StateNodeSpec::new("cancelled"),
        ],
        initial_state="held",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="held",
            next="cancelled",
            trigger_record="V2BkBookingStateEvent",
            target_id_path="booking_id",
            trigger_match=Some(
              @core.BoolExp::atom(
                "op",
                @core.MatchOp::eq(Json::string("cancel")),
              ),
            ),
          ),
        ],
      ),
    ),
  )
  let slot_taken_count = @core.ComputationBinding::new(
    id=Some("v2_bk_slot_taken"),
    target=@core.BindingTarget::Property(record="V2BkSlot", property="taken"),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="slot_id",
        ),
      ]),
    ),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(
        record_name="V2BkBooking",
        match_exp=Some(
          @core.BoolExp::atom("state", @core.MatchOp::eq(Json::string("held"))),
        ),
      ),
    ),
  )

  let close_slot_inter = @core.Interaction::public(
    name="close_slot",
    action=@core.Action::new(
      "close_slot",
      kind=@core.ActionKind::Custom("close_slot"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "slot_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )

  @axiom.Schema::compile([
    @core.SchemaModule::new(
      "v2_cmp_booking",
      entities=[member_ent, slot, booking, slot_evt, booking_evt],
      interactions=[close_slot_inter],
      computation_bindings=[slot_rsm, booking_rsm, slot_taken_count],
    ),
  ])
}

///|
async fn run_booking_vertical_comparison(
  scales : Array[Int32],
) -> VerticalSliceComparison {
  let mut pg_version = ""
  let v2_rows : Array[EngineScaleMeasurement] = []
  let nk_rows : Array[EngineScaleMeasurement] = []

  // 1. Measure real frozen Axiom v2 (`Controller::dispatch`) via `@driver.CountingDriver`
  @driver.with_isolated_pg_db("cmp_v2_bk", max_connections=2, async fn(pg_raw) {
    let pg_base : &@driver.DatabaseDriver = pg_raw
    pg_version = query_pg_version(pg_base)
    let counting = @driver.CountingDriver::new(pg_base)
    let counting_dyn : &@driver.DatabaseDriver = counting
    let schema = build_v2_booking_schema()
    let managed = @axiom.new_managed_controller(schema, counting_dyn)
    managed.controller.register_action("close_slot", async fn(wctx, ictx) {
      let slot_id = match ictx.payload.get("slot_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => abort("v2 booking close_slot: missing slot_id")
      }
      let caller = match ictx.user_id {
        Some(u) => u
        None => abort("v2 booking close_slot: missing caller")
      }
      let m_rec = wctx.find_one(
        "V2BkMember",
        @axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("id", @core.MatchOp::eq(Json::string(caller))),
        ),
      )
      guard m_rec is Some(mr) &&
        mr.get("state") == Some(@driver.SqlValue::Text("active")) else {
        wctx.reject(code="CALLER_INACTIVE", message="caller not active")
      }
      let s_rec = wctx.find_one(
        "V2BkSlot",
        @axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("id", @core.MatchOp::eq(Json::string(slot_id))),
        ),
      )
      guard s_rec is Some(sr) &&
        sr.get("owner_id") == Some(@driver.SqlValue::Text(caller)) else {
        wctx.reject(code="NOT_OWNER", message="caller does not own slot")
      }
      let _ = wctx.create_fact(
        "V2BkSlotStateEvent",
        Map([
          ("slot_id", @driver.SqlValue::Text(slot_id)),
          ("op", @driver.SqlValue::Text("close")),
        ]),
      )
      let held_rows = wctx.find_records(
        "V2BkBooking",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "slot_id",
              @core.MatchOp::eq(Json::string(slot_id)),
            ),
            @core.BoolExp::atom(
              "state",
              @core.MatchOp::eq(Json::string("held")),
            ),
          ),
        ),
      )
      let evts : Array[Map[String, @driver.SqlValue]] = []
      for b in held_rows {
        let bid = b.id().unwrap()
        evts.push(
          Map([
            ("booking_id", @driver.SqlValue::Text(bid)),
            ("op", @driver.SqlValue::Text("cancel")),
          ]),
        )
      }
      if evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2BkBookingStateEvent", evts)
      }
    })
    managed.setup()

    // Seed owner & guest once via direct SQL
    let _ = pg_base.execute(
      "INSERT INTO \"V2BkMember\" (\"id\", \"name\", \"state\") VALUES ('m_owner', 'Owner', 'active'), ('m_guest', 'Guest', 'active')",
      [],
    )

    for m in scales {
      let sid = "slot_v2_m\{m}"
      let _ = pg_base.execute(
        "INSERT INTO \"V2BkSlot\" (\"id\", \"owner_id\", \"title\", \"cap\", \"state\", \"taken\") VALUES ($1::text, 'm_owner', 'Session', $2::bigint, 'open', $3::bigint)",
        [
          @driver.SqlValue::Text(sid),
          @driver.SqlValue::Int((m + 10).to_int64()),
          @driver.SqlValue::Int(m.to_int64()),
        ],
      )
      let _ = pg_base.execute(
        "INSERT INTO \"V2BkBooking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") SELECT $1::text || '_h_' || g, $1::text, 'm_guest', 'held' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(sid), @driver.SqlValue::Int(m.to_int64())],
      )
      // 1 control declined booking that must remain untouched
      let _ = pg_base.execute(
        "INSERT INTO \"V2BkBooking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") VALUES ($1::text || '_dec_1', $1::text, 'm_guest', 'declined')",
        [@driver.SqlValue::Text(sid)],
      )

      counting.reset()
      let _ = managed.dispatch(
        "close_slot",
        @runtime.InteractionContext::new(
          user_id=Some("m_owner"),
          payload=Map([("slot_id", @driver.SqlValue::Text(sid))]),
        ),
      )
      let snap = counting.snapshot()
      v2_rows.push(capture_measurement(m, snap))

      // Verify exact equivalent post-dispatch business state on frozen v2
      assert_booking_pg_end_state(pg_base, "V2BkSlot", "V2BkBooking", sid, m)
    }

    // Reset public schema on the same isolated PG DB before measuring the new kernel
    // through the exact same `counting : @driver.CountingDriver` instance.
    let _ = pg_base.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg_base.execute("CREATE SCHEMA public", [])

    // 2. Measure real new kernel (`Engine::dispatch`) on the exact same `counting` probe
    let plan = @plan.compile_modules([build_nk_booking_module()])
    let eng = @engine.Engine::open(counting_dyn, plan, max_retries=8)

    let _ = pg_base.execute(
      "INSERT INTO \"bk_member\" (\"id\", \"name\", \"state\") VALUES ('m_owner', 'Owner', 'active'), ('m_guest', 'Guest', 'active')",
      [],
    )

    for m in scales {
      let sid = "slot_nk_m\{m}"
      let _ = pg_base.execute(
        "INSERT INTO \"bk_slot\" (\"id\", \"owner_id\", \"title\", \"cap\", \"state\", \"taken\") VALUES ($1::text, 'm_owner', 'Session', $2::bigint, 'open', $3::bigint)",
        [
          @driver.SqlValue::Text(sid),
          @driver.SqlValue::Int((m + 10).to_int64()),
          @driver.SqlValue::Int(m.to_int64()),
        ],
      )
      let _ = pg_base.execute(
        "INSERT INTO \"bk_booking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") SELECT $1::text || '_h_' || g, $1::text, 'm_guest', 'held' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(sid), @driver.SqlValue::Int(m.to_int64())],
      )
      let _ = pg_base.execute(
        "INSERT INTO \"bk_booking\" (\"id\", \"slot_id\", \"guest_id\", \"state\") VALUES ($1::text || '_dec_1', $1::text, 'm_guest', 'declined')",
        [@driver.SqlValue::Text(sid)],
      )

      counting.reset()
      let _ = eng.dispatch(
        "close_slot",
        input=@engine.DispatchInput::new(
          params=Map([("slot_id", @driver.SqlValue::Text(sid))]),
          caller_id=Some("m_owner"),
          now_ms=1000L,
        ),
      )
      let snap = counting.snapshot()
      nk_rows.push(capture_measurement(m, snap))

      // Verify exact equivalent post-dispatch business state on new kernel
      assert_booking_pg_end_state(pg_base, "bk_slot", "bk_booking", sid, m)
    }
  })

  {
    slice_name: "Booking",
    fixture_id: "booking_close_slot_cancel_held",
    operation_summary: "Active owner closes open slot -> cancels M held bookings, preserves 1 declined control booking, updates derived slot.taken M -> 0",
    pg_version,
    v2_rows,
    new_kernel_rows: nk_rows,
  }
}

///|
async fn assert_booking_pg_end_state(
  pg : &@driver.DatabaseDriver,
  slot_tbl : String,
  bk_tbl : String,
  slot_id : String,
  m : Int32,
) -> Unit {
  let s_rows = pg.query(
    "SELECT \"state\", \"taken\" FROM \"\{slot_tbl}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(slot_id)],
  )
  assert_eq(s_rows.length(), 1)
  assert_eq(s_rows[0].get("state"), Some(@driver.SqlValue::Text("closed")))
  assert_eq(s_rows[0].get("taken"), Some(@driver.SqlValue::Int(0L)))

  let c_rows = pg.query(
    "SELECT \"state\", COUNT(*) AS cnt FROM \"\{bk_tbl}\" WHERE \"slot_id\" = $1::text GROUP BY \"state\"",
    [@driver.SqlValue::Text(slot_id)],
  )
  let mut cancelled = 0L
  let mut held = 0L
  let mut declined = 0L
  for r in c_rows {
    match (r.get("state"), r.get("cnt")) {
      (Some(@driver.SqlValue::Text("cancelled")), Some(@driver.SqlValue::Int(n))
      ) => cancelled = n
      (Some(@driver.SqlValue::Text("held")), Some(@driver.SqlValue::Int(n))) =>
        held = n
      (Some(@driver.SqlValue::Text("declined")), Some(@driver.SqlValue::Int(n))) =>
        declined = n
      _ => ()
    }
  }
  assert_eq(cancelled, m.to_int64())
  assert_eq(held, 0L)
  assert_eq(declined, 1L)
}
