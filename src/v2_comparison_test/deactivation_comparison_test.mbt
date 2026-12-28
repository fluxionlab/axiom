///|
/// Vertical Slice 3 (Deactivation): Equivalent `deactivate_user` bidirectional
/// buyer/seller deal cancellation (`Check(buyer_id != seller_id)`, `2M` deals) +
/// derived buyer/seller deal count IVM + uneven-depth diamond (storefront ->
/// compliance notice -> escrow hold) + same-tx Outbox comparison between real
/// frozen Axiom v2 (`Controller::dispatch`) and real target-owned new kernel
/// (`Engine::dispatch`) via the same `@driver.CountingDriver` on isolated PG 18.7.

///|
enum CmpDeactUser {
  Witness
}

///|
enum CmpDeactDeal {
  Witness
}

///|
enum CmpDeactStorefront {
  Witness
}

///|
enum CmpDeactNotice {
  Witness
}

///|
enum CmpDeactEscrow {
  Witness
}

///|
fn build_nk_deactivation_module() -> @ontology.SchemaModule {
  let (auth_u, ent_u, (u_handle, u_state, u_buyer_cnt, u_seller_cnt)) = @ontology.define_entity(
    CmpDeactUser::Witness,
    "deact_user",
    fn(m) {
      let handle = m.fact_string("display_handle")
      let st = m.state_col("state", states=["active", "deactivated"], initial_states=[
        "active",
      ])
      let bcnt = m.derived_int("active_buyer_deals")
      let scnt = m.derived_int("active_seller_deals")
      (handle, st, bcnt, scnt)
    },
  )
  let t_deactivate_user = auth_u.export_transition(
    "deactivate_user",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_u, u_state, "deactivated"),
    ]),
  )

  let (auth_d, _ent_d, (_d_buyer, _d_seller, d_side, d_state)) = @ontology.define_entity(
    CmpDeactDeal::Witness,
    "deact_deal",
    fn(m) {
      let buyer = m.fact_ref(ent_u, "buyer_id")
      let seller = m.fact_ref(ent_u, "seller_id")
      let side = m.registered_string("cancel_side", nullable=true)
      let st = m.state_col("state", states=["active", "cancelled"], initial_states=[
        "active",
      ])
      (buyer, seller, side, st)
    },
  )
  let t_cancel_as_buyer = auth_d.export_transition(
    "cancel_deal_as_buyer",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(auth_d, d_side, @ontology.Expr::LitString("buyer")),
    ]),
  )
  let t_cancel_as_seller = auth_d.export_transition(
    "cancel_deal_as_seller",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(auth_d, d_side, @ontology.Expr::LitString("seller")),
    ]),
  )

  let d_u_buyer_cnt = auth_u.define_derived(
    u_buyer_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="deact_deal",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("buyer_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(d_state),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )
  let d_u_seller_cnt = auth_u.define_derived(
    u_seller_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="deact_deal",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("seller_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(d_state),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )

  let (auth_sf, ent_sf, (_sf_owner, sf_state)) = @ontology.define_entity(
    CmpDeactStorefront::Witness,
    "deact_storefront",
    fn(m) {
      let owner = m.fact_ref(ent_u, "owner_id")
      let st = m.state_col("state", states=["open", "suspended"], initial_states=[
        "open",
      ])
      (owner, st)
    },
  )
  let t_suspend_sf = auth_sf.export_transition(
    "suspend_storefront",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_sf, sf_state, "suspended"),
    ]),
  )

  let (auth_cn, ent_cn, (_cn_sf, cn_state)) = @ontology.define_entity(
    CmpDeactNotice::Witness,
    "deact_compliance_notice",
    fn(m) {
      let sf = m.fact_ref(ent_sf, "store_id")
      let st = m.state_col("state", states=["active", "flagged"], initial_states=[
        "active",
      ])
      (sf, st)
    },
  )
  let t_flag_cn = auth_cn.export_transition(
    "flag_compliance_notice",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_cn, cn_state, "flagged"),
    ]),
  )

  let (auth_eh, _ent_eh, (_eh_buyer, _eh_cn, eh_state)) = @ontology.define_entity(
    CmpDeactEscrow::Witness,
    "deact_escrow_hold",
    fn(m) {
      let buyer = m.fact_ref(ent_u, "buyer_id")
      let cn = m.fact_ref(ent_cn, "notice_id")
      let st = m.state_col("state", states=["held", "released"], initial_states=[
        "held",
      ])
      (buyer, cn, st)
    },
  )
  let t_release_eh = auth_eh.export_transition(
    "release_escrow",
    from_states=Some(["held"]),
    transition_tag=Some("release_escrow"),
    reached_state=Some("released"),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_eh, eh_state, "released"),
    ]),
  )

  @ontology.SchemaModule::new(
    "m_cmp_deactivation",
    entities=[
      auth_u.build_spec(derived=[d_u_buyer_cnt, d_u_seller_cnt]),
      auth_d.build_spec(
        checks=[
          @ontology.CheckConstraint::NeqCols(
            name="chk_cmp_deal_buyer_neq_seller",
            col_a="buyer_id",
            col_b="seller_id",
          ),
        ],
        foreign_keys=[
          {
            name: "fk_cmp_deal_buyer",
            child_fk_col: "buyer_id",
            target_entity: "deact_user",
            parent_ref_col: "id",
          },
          {
            name: "fk_cmp_deal_seller",
            child_fk_col: "seller_id",
            target_entity: "deact_user",
            parent_ref_col: "id",
          },
        ],
      ),
      auth_sf.build_spec(foreign_keys=[
        {
          name: "fk_cmp_sf_owner",
          child_fk_col: "owner_id",
          target_entity: "deact_user",
          parent_ref_col: "id",
        },
      ]),
      auth_cn.build_spec(foreign_keys=[
        {
          name: "fk_cmp_cn_sf",
          child_fk_col: "store_id",
          target_entity: "deact_storefront",
          parent_ref_col: "id",
        },
      ]),
      auth_eh.build_spec(foreign_keys=[
        {
          name: "fk_cmp_eh_buyer",
          child_fk_col: "buyer_id",
          target_entity: "deact_user",
          parent_ref_col: "id",
        },
        {
          name: "fk_cmp_eh_cn",
          child_fk_col: "notice_id",
          target_entity: "deact_compliance_notice",
          parent_ref_col: "id",
        },
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "deactivate_user",
        params=[
          {
            name: "user_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "a_deactivate_user",
            t_deactivate_user,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("user_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="deact_user"),
      ),
    ],
    cascade_rules=[
      // Order-free bidirectional cancellation statically disambiguated by Check(buyer_id != seller_id)
      @ontology.bind_transition_on_enter(
        "r_cancel_deal_as_buyer",
        ent_u,
        cause_state="deactivated",
        t_cancel_as_buyer,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_cancel_deal_as_seller",
        ent_u,
        cause_state="deactivated",
        t_cancel_as_seller,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="seller_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      // Uneven-depth diamond: Layer 1 direct + Layer 3 slow path converging on `deact_escrow_hold`
      @ontology.bind_transition_on_enter(
        "r_suspend_storefront",
        ent_u,
        cause_state="deactivated",
        t_suspend_sf,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="owner_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_flag_notice",
        ent_sf,
        cause_state="suspended",
        t_flag_cn,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="store_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_release_escrow_direct",
        ent_u,
        cause_state="deactivated",
        t_release_eh,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_release_escrow_slow",
        ent_cn,
        cause_state="flagged",
        t_release_eh,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="notice_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
    outboxes=[
      @ontology.OutboxDecl::new(
        name="ob_user_deactivated",
        topic="deact.user.deactivated",
        source_entity="deact_user",
        trigger_state=Some("deactivated"),
        trigger_on_enter_only=true,
        payload_cols=[@ontology.project_field(u_handle)],
      ),
    ],
  )
}

///|
fn build_v2_deactivation_schema() -> @core.Schema raise {
  let user = @core.Entity::new("V2DeactUser", properties=[
    @core.Property::string("display_handle", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("active")),
      ),
    ),
    @core.Property::int(
      "active_buyer_deals",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "active_seller_deals",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let deal = @core.Entity::new(
    "V2DeactDeal",
    properties=[
      @core.Property::string("buyer_id", nullable=false),
      @core.Property::string("seller_id", nullable=false),
      @core.Property::string("cancel_side", nullable=true),
      @core.Property::string(
        "state",
        nullable=false,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("active")),
        ),
      ),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "chk_v2_deal_buyer_neq_seller",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Ne,
          lhs=@core.ScalarExpr::Column("buyer_id"),
          rhs=@core.ScalarExpr::Column("seller_id"),
        ),
      ),
    ],
  )
  let sf = @core.Entity::new("V2DeactStorefront", properties=[
    @core.Property::string("owner_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("open"))),
    ),
  ])
  let cn = @core.Entity::new("V2DeactNotice", properties=[
    @core.Property::string("store_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("active")),
      ),
    ),
  ])
  let eh = @core.Entity::new("V2DeactEscrow", properties=[
    @core.Property::string("buyer_id", nullable=false),
    @core.Property::string("notice_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("held"))),
    ),
  ])

  let u_evt = @core.Entity::new("V2DeactUserEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let d_evt = @core.Entity::new("V2DeactDealEvt", properties=[
    @core.Property::string("target_id", nullable=false),
    @core.Property::string("side", nullable=false),
  ])
  let sf_evt = @core.Entity::new("V2DeactSfEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let cn_evt = @core.Entity::new("V2DeactCnEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let eh_evt = @core.Entity::new("V2DeactEhEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])

  let deal_rsm = @core.ComputationBinding::new(
    id=Some("rsm_v2_deal"),
    target=@core.BindingTarget::Properties(record="V2DeactDeal", properties=[
      "state", "cancel_side",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="state",
        owned_properties=["cancel_side"],
        states=[
          @core.StateNodeSpec::new("active"),
          @core.StateNodeSpec::new("cancelled"),
        ],
        initial_state="active",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="active",
            next="cancelled",
            trigger_record="V2DeactDealEvt",
            target_id_path="target_id",
            patch_fields=[
              @core.FieldPatchSpec::new(
                property="cancel_side",
                expr=@core.FieldPatchExpr::EventPath("side"),
              ),
            ],
          ),
        ],
      ),
    ),
  )

  let buyer_cnt = @core.ComputationBinding::new(
    id=Some("v2_deact_buyer_cnt"),
    target=@core.BindingTarget::Property(
      record="V2DeactUser",
      property="active_buyer_deals",
    ),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="buyer_id",
        ),
      ]),
    ),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(
        record_name="V2DeactDeal",
        match_exp=Some(
          @core.BoolExp::atom(
            "state",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ),
  )
  let seller_cnt = @core.ComputationBinding::new(
    id=Some("v2_deact_seller_cnt"),
    target=@core.BindingTarget::Property(
      record="V2DeactUser",
      property="active_seller_deals",
    ),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="seller_id",
        ),
      ]),
    ),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(
        record_name="V2DeactDeal",
        match_exp=Some(
          @core.BoolExp::atom(
            "state",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ),
  )

  let ob_user = @core.OutboxSpec::new(
    name="ob_user_deactivated",
    topic="deact.user.deactivated",
    source_record="V2DeactUser",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom(
        "state",
        @core.MatchOp::eq(Json::string("deactivated")),
      ),
    ),
    payload_fields=["display_handle"],
    trigger_on_enter_match=true,
  )

  let deact_inter = @core.Interaction::public(
    name="deactivate_user",
    action=@core.Action::new(
      "deactivate_user",
      kind=@core.ActionKind::Custom("deactivate_user"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "user_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )

  @axiom.Schema::compile([
    @core.SchemaModule::new(
      "v2_cmp_deactivation",
      entities=[user, deal, sf, cn, eh, u_evt, d_evt, sf_evt, cn_evt, eh_evt],
      interactions=[deact_inter],
      computation_bindings=[
        v2_simple_rsm_binding(
          "rsm_v2_u", "V2DeactUser", "V2DeactUserEvt", "target_id", "active", "deactivated",
        ),
        deal_rsm,
        buyer_cnt,
        seller_cnt,
        v2_simple_rsm_binding(
          "rsm_v2_sf", "V2DeactStorefront", "V2DeactSfEvt", "target_id", "open",
          "suspended",
        ),
        v2_simple_rsm_binding(
          "rsm_v2_cn", "V2DeactNotice", "V2DeactCnEvt", "target_id", "active", "flagged",
        ),
        v2_simple_rsm_binding(
          "rsm_v2_eh", "V2DeactEscrow", "V2DeactEhEvt", "target_id", "held", "released",
        ),
      ],
      outboxes=[ob_user],
    ),
  ])
}

///|
async fn seed_deactivation_pg(
  pg : &@driver.DatabaseDriver,
  tbl_u : String,
  tbl_d : String,
  tbl_sf : String,
  tbl_cn : String,
  tbl_eh : String,
  uid : String,
  peer_id : String,
  m : Int32,
) -> Unit {
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_u}\" (\"id\", \"display_handle\", \"state\", \"active_buyer_deals\", \"active_seller_deals\") VALUES ($1::text, $1::text, 'active', $2::bigint, $2::bigint), ($3::text, $3::text, 'active', $2::bigint, $2::bigint)",
    [
      @driver.SqlValue::Text(uid),
      @driver.SqlValue::Int(m.to_int64()),
      @driver.SqlValue::Text(peer_id),
    ],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_d}\" (\"id\", \"buyer_id\", \"seller_id\", \"state\") SELECT $1::text || '_db_' || g, $1::text, $2::text, 'active' FROM generate_series(1, $3::int) AS g",
    [
      @driver.SqlValue::Text(uid),
      @driver.SqlValue::Text(peer_id),
      @driver.SqlValue::Int(m.to_int64()),
    ],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_d}\" (\"id\", \"buyer_id\", \"seller_id\", \"state\") SELECT $1::text || '_ds_' || g, $2::text, $1::text, 'active' FROM generate_series(1, $3::int) AS g",
    [
      @driver.SqlValue::Text(uid),
      @driver.SqlValue::Text(peer_id),
      @driver.SqlValue::Int(m.to_int64()),
    ],
  )
  let sf_id = uid + "_sf_1"
  let cn_id = uid + "_cn_1"
  let eh_id = uid + "_eh_1"
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_sf}\" (\"id\", \"owner_id\", \"state\") VALUES ($1::text, $2::text, 'open')",
    [@driver.SqlValue::Text(sf_id), @driver.SqlValue::Text(uid)],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_cn}\" (\"id\", \"store_id\", \"state\") VALUES ($1::text, $2::text, 'active')",
    [@driver.SqlValue::Text(cn_id), @driver.SqlValue::Text(sf_id)],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_eh}\" (\"id\", \"buyer_id\", \"notice_id\", \"state\") VALUES ($1::text, $2::text, $3::text, 'held')",
    [
      @driver.SqlValue::Text(eh_id),
      @driver.SqlValue::Text(uid),
      @driver.SqlValue::Text(cn_id),
    ],
  )
}

///|
async fn assert_deactivation_pg_end_state(
  pg : &@driver.DatabaseDriver,
  tbl_u : String,
  tbl_d : String,
  tbl_sf : String,
  tbl_cn : String,
  tbl_eh : String,
  uid : String,
  peer_id : String,
  m : Int32,
  expected_outbox_total : Int64,
) -> Unit {
  let u_rows = pg.query(
    "SELECT \"state\", \"active_buyer_deals\", \"active_seller_deals\" FROM \"\{tbl_u}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(uid)],
  )
  assert_eq(u_rows.length(), 1)
  assert_eq(u_rows[0].get("state"), Some(@driver.SqlValue::Text("deactivated")))
  assert_eq(
    u_rows[0].get("active_buyer_deals"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    u_rows[0].get("active_seller_deals"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let p_rows = pg.query(
    "SELECT \"active_buyer_deals\", \"active_seller_deals\" FROM \"\{tbl_u}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(peer_id)],
  )
  assert_eq(p_rows.length(), 1)
  assert_eq(
    p_rows[0].get("active_buyer_deals"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    p_rows[0].get("active_seller_deals"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let b_cnt = pg.query(
    "SELECT COUNT(*) FROM \"\{tbl_d}\" WHERE \"buyer_id\" = $1::text AND \"state\" = 'cancelled' AND \"cancel_side\" = 'buyer'",
    [@driver.SqlValue::Text(uid)],
  )
  assert_eq(b_cnt[0].get_at(0), Some(@driver.SqlValue::Int(m.to_int64())))
  let s_cnt = pg.query(
    "SELECT COUNT(*) FROM \"\{tbl_d}\" WHERE \"seller_id\" = $1::text AND \"state\" = 'cancelled' AND \"cancel_side\" = 'seller'",
    [@driver.SqlValue::Text(uid)],
  )
  assert_eq(s_cnt[0].get_at(0), Some(@driver.SqlValue::Int(m.to_int64())))

  let sf_r = pg.query(
    "SELECT \"state\" FROM \"\{tbl_sf}\" WHERE \"owner_id\" = $1::text",
    [@driver.SqlValue::Text(uid)],
  )
  assert_eq(sf_r[0].get("state"), Some(@driver.SqlValue::Text("suspended")))
  let cn_r = pg.query(
    "SELECT \"state\" FROM \"\{tbl_cn}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(uid + "_cn_1")],
  )
  assert_eq(cn_r[0].get("state"), Some(@driver.SqlValue::Text("flagged")))
  let eh_r = pg.query(
    "SELECT \"state\" FROM \"\{tbl_eh}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(uid + "_eh_1")],
  )
  assert_eq(eh_r[0].get("state"), Some(@driver.SqlValue::Text("released")))

  let ob_cnt = pg.query(
    "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"topic\" = 'deact.user.deactivated'",
    [],
  )
  assert_eq(
    ob_cnt[0].get_at(0),
    Some(@driver.SqlValue::Int(expected_outbox_total)),
  )
}

///|
async fn run_deactivation_vertical_comparison(
  scales : Array[Int32],
) -> VerticalSliceComparison {
  let mut pg_version = ""
  let v2_rows : Array[EngineScaleMeasurement] = []
  let nk_rows : Array[EngineScaleMeasurement] = []

  // 1. Real frozen Axiom v2 (`Controller::dispatch`) via `@driver.CountingDriver`
  @driver.with_isolated_pg_db("cmp_v2_deact", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg_base : &@driver.DatabaseDriver = pg_raw
    pg_version = query_pg_version(pg_base)
    let counting = @driver.CountingDriver::new(pg_base)
    let counting_dyn : &@driver.DatabaseDriver = counting
    let schema = build_v2_deactivation_schema()
    let managed = @axiom.new_managed_controller(schema, counting_dyn)
    managed.controller.register_action("deactivate_user", async fn(wctx, ictx) {
      let uid = match ictx.payload.get("user_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => abort("v2 deactivation: missing user_id")
      }
      let _ = wctx.create_fact(
        "V2DeactUserEvt",
        Map([("target_id", @driver.SqlValue::Text(uid))]),
      )

      // Bidirectional buyer & seller deal cancellation via v2 RSM state events
      let buyer_deals = wctx.find_records(
        "V2DeactDeal",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "buyer_id",
              @core.MatchOp::eq(Json::string(uid)),
            ),
            @core.BoolExp::atom(
              "state",
              @core.MatchOp::eq(Json::string("active")),
            ),
          ),
        ),
      )
      let seller_deals = wctx.find_records(
        "V2DeactDeal",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "seller_id",
              @core.MatchOp::eq(Json::string(uid)),
            ),
            @core.BoolExp::atom(
              "state",
              @core.MatchOp::eq(Json::string("active")),
            ),
          ),
        ),
      )
      let deal_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in buyer_deals {
        deal_evts.push(
          Map([
            ("target_id", @driver.SqlValue::Text(r.id().unwrap())),
            ("side", @driver.SqlValue::Text("buyer")),
          ]),
        )
      }
      for r in seller_deals {
        deal_evts.push(
          Map([
            ("target_id", @driver.SqlValue::Text(r.id().unwrap())),
            ("side", @driver.SqlValue::Text("seller")),
          ]),
        )
      }
      if deal_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2DeactDealEvt", deal_evts)
      }

      // Diamond: storefront -> compliance notice -> escrow hold
      let sfs = wctx.find_records(
        "V2DeactStorefront",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("owner_id", @core.MatchOp::eq(Json::string(uid))),
        ),
      )
      let sf_ids : Array[@json.Json] = []
      for sf in sfs {
        let id = sf.id().unwrap()
        sf_ids.push(Json::string(id))
        let _ = wctx.create_fact(
          "V2DeactSfEvt",
          Map([("target_id", @driver.SqlValue::Text(id))]),
        )
      }
      let cns = wctx.find_records(
        "V2DeactNotice",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("store_id", @core.MatchOp::in_(sf_ids)),
        ),
      )
      for cn in cns {
        let _ = wctx.create_fact(
          "V2DeactCnEvt",
          Map([("target_id", @driver.SqlValue::Text(cn.id().unwrap()))]),
        )
      }
      let ehs = wctx.find_records(
        "V2DeactEscrow",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("buyer_id", @core.MatchOp::eq(Json::string(uid))),
        ),
      )
      for eh in ehs {
        let _ = wctx.create_fact(
          "V2DeactEhEvt",
          Map([("target_id", @driver.SqlValue::Text(eh.id().unwrap()))]),
        )
      }
    })
    managed.setup()

    let mut cum_ob = 0L
    for m in scales {
      let uid = "u_v2_m\{m}"
      let peer = "p_v2_m\{m}"
      seed_deactivation_pg(
        pg_base, "V2DeactUser", "V2DeactDeal", "V2DeactStorefront", "V2DeactNotice",
        "V2DeactEscrow", uid, peer, m,
      )
      counting.reset()
      let _ = managed.dispatch(
        "deactivate_user",
        @runtime.InteractionContext::new(
          payload=Map([("user_id", @driver.SqlValue::Text(uid))]),
        ),
      )
      let snap = counting.snapshot()
      v2_rows.push(capture_measurement(m, snap))
      cum_ob = cum_ob + 1L
      assert_deactivation_pg_end_state(
        pg_base, "V2DeactUser", "V2DeactDeal", "V2DeactStorefront", "V2DeactNotice",
        "V2DeactEscrow", uid, peer, m, cum_ob,
      )
    }

    // Reset public schema on the same isolated PG DB before measuring the new kernel
    // through the exact same `counting : @driver.CountingDriver` instance.
    let _ = pg_base.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg_base.execute("CREATE SCHEMA public", [])

    // 2. Real new kernel (`Engine::dispatch`) on the exact same `counting` probe
    let plan = @plan.compile_modules([build_nk_deactivation_module()])
    let eng = @engine.Engine::open(counting_dyn, plan, max_retries=8)

    cum_ob = 0L
    for m in scales {
      let uid = "u_nk_m\{m}"
      let peer = "p_nk_m\{m}"
      seed_deactivation_pg(
        pg_base, "deact_user", "deact_deal", "deact_storefront", "deact_compliance_notice",
        "deact_escrow_hold", uid, peer, m,
      )
      counting.reset()
      let _ = eng.dispatch(
        "deactivate_user",
        input=@engine.DispatchInput::new(
          params=Map([("user_id", @driver.SqlValue::Text(uid))]),
          now_ms=3000L,
        ),
      )
      let snap = counting.snapshot()
      nk_rows.push(capture_measurement(m, snap))
      cum_ob = cum_ob + 1L
      assert_deactivation_pg_end_state(
        pg_base, "deact_user", "deact_deal", "deact_storefront", "deact_compliance_notice",
        "deact_escrow_hold", uid, peer, m, cum_ob,
      )
    }
  })

  {
    slice_name: "Deactivation",
    fixture_id: "deactivation_user_bidirectional_deals_and_diamond",
    operation_summary: "Deactivate user -> cancel 2M bidirectional deals (M buyer + M seller via Check(buyer != seller)) + update buyer/seller derived counts + uneven-depth diamond (storefront -> notice -> escrow hold) + same-tx Outbox",
    pg_version,
    v2_rows,
    new_kernel_rows: nk_rows,
  }
}
