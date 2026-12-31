///|
/// M-04 / S4.2 Deactivation Vertical Slice (Black-Box PostgreSQL 18.7 Suite, native + js).
///
/// Target-owned Open Schema architecture — 3 high-cohesion business domain units
/// (`M-05 / S5.4` C-class 3-unit full audit), 6 target-owned entities with private
/// single-variant witness enums (`enum X { Witness }`), ZERO pure-transit `*StateEvent`
/// tables, ZERO cross-table imperative write patches, ZERO `V-5` workarounds:
///
///   - **Unit 1 (`build_deact_identity_privacy_module`)**: Subject Identity, Privacy,
///     Outbox & External Process / Receipt Domain
///       1. `deact_user` (`DeactUser`) — subject entity owning `Personal` (`email`, `phone`,
///          `full_name`) & `Secret` (`kyc_token`) columns, derived buyer/seller deal counts
///          & exact `Decimal(18, 2)` `open_escrow_total`, `deactivate_user` lifecycle,
///          disjunctive `pol_user_self` / `pol_user_pub` policies, `VisibleOr` public query,
///          and same-tx `ob_user_deactivated` Outbox.
///       2. `deact_profile_note` (`DeactProfileNote`) — 1-hop subject-owned profile note
///          with `Personal` `bio_text`, same-tx `ob_profile_note_created` Outbox, and
///          fenced `ep_profile_verify` `ExternalProcess` (populating `_Outbox_`,
///          `_ExternalProcessAttempt_`, `_CausalRoot_`, `_Idempotency_`).
///   - **Unit 2 (`build_deact_marketplace_deal_module`)**: Bidirectional Buyer/Seller Deal
///     & Dual-Parent-Anchor Domain
///       3. `deact_deal` (`DeactDeal`) — non-null dual foreign keys (`buyer_id`, `seller_id`)
///          with `CheckConstraint::NeqCols("buyer_id", "seller_id")`, dual-path `Personal`
///          notes (`buyer_note -> ["buyer_id"]`, `seller_note -> ["seller_id"]`),
///          `reverify_caller_in_tx` dual-parent-anchor ascending `OrderedLateralLock`,
///          order-free bidirectional deactivation cascades (`r_cancel_deal_as_buyer` &
///          `r_cancel_deal_as_seller`), and `ob_deal_cancelled` Outbox.
///   - **Unit 3 (`build_deact_diamond_escrow_module`)**: Uneven-Depth Diamond Fulfillment
///     & Escrow Archival Domain
///       4. `deact_storefront` (`DeactStorefront`) — 1-hop owner storefront (`open -> suspended`)
///          with `Personal` `store_contact`.
///       5. `deact_compliance_notice` (`DeactComplianceNotice`) — 2-hop grandchild entity
///          (`store_id -> deact_storefront -> owner_id -> deact_user`, `active -> flagged`)
///          with 2-hop `Personal` `auditor_contact`.
///       6. `deact_escrow_hold` (`DeactEscrowHold`) — uneven-depth diamond convergence target
///          (Layer 1 direct from `deact_user` vs Layer 3 via `deact_storefront -> deact_compliance_notice`,
///          plus Layer 2 optional `auto_archive` `released -> archived` transition) verifying
///          Rule 6 already-reached extra cause vs left-state strict guard refusal.

// =============================================================================
// Private Single-Variant Ownership Witnesses (6 Target-Owned Entities)
// =============================================================================

///|
enum DeactUser {
  Witness
}

///|
enum DeactProfileNote {
  Witness
}

///|
enum DeactDeal {
  Witness
}

///|
enum DeactStorefront {
  Witness
}

///|
enum DeactComplianceNotice {
  Witness
}

///|
enum DeactEscrowHold {
  Witness
}

// =============================================================================
// Test-Local Helpers (`priv`)
// =============================================================================

///|
fn deact_dec(cents : Int64) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(
    @bigint.BigInt::from_int64(cents),
    scale=2,
  )
}

///|
fn deact_dec_lit(cents : Int64) -> @ontology.Expr {
  @ontology.Expr::LitDecimal(unscaled=cents.to_string(), scale=2)
}

///|
fn deact_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn deact_row_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => abort("deact_row_str: col=\{col} expected Text")
  }
}

///|
fn deact_row_str_opt(row : @driver.SqlRow, col : String) -> String? {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Null) | None => None
    _ => abort("deact_row_str_opt: col=\{col} expected Text/Null")
  }
}

///|
fn deact_row_int(row : @driver.SqlRow, col : String) -> Int64 {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => abort("deact_row_int: col=\{col} expected Int")
  }
}

///|
fn deact_row_dec_cents(row : @driver.SqlRow, col : String) -> Int64 {
  match row.get(col) {
    Some(v) =>
      match v.as_decimal_unscaled() {
        Some((u, s)) => {
          let mut val = u.to_int64()
          if s == 0 {
            val = val * 100L
          } else if s == 1 {
            val = val * 10L
          }
          val
        }
        None =>
          match v {
            @driver.SqlValue::Int(n) => n * 100L
            _ => abort("deact_row_dec_cents: col=\{col} not decimal")
          }
      }
    None => abort("deact_row_dec_cents: missing col=\{col}")
  }
}

///|
fn deact_find_row(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if r.get("id") == Some(@driver.SqlValue::Text(id)) {
      return r
    }
  }
  abort("deact_find_row: missing row id=\{id}")
}

///|
fn deact_pad5(n : Int32) -> String {
  let s = n.to_string()
  let mut pad = ""
  for _i = s.length(); _i < 5; _i = _i + 1 {
    pad = pad + "0"
  }
  pad + s
}

///|
/// Local SQL capture driver for real PG 18.7 `EXPLAIN (COSTS OFF)` 0-Seq-Scan verification
/// and `OrderedLateralLock` inspection on every executed statement.
priv struct DeactSqlCaptureTx {
  inner : &@driver.TransactionConn
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn query(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn execute(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for DeactSqlCaptureTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
priv struct DeactLiveCaptureDriver {
  inner : &@driver.DatabaseDriver
  captured : Array[(String, Array[@driver.SqlValue])]
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn capabilities(
  self,
) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn query(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn execute(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn begin_transaction(
  self,
  iso,
) {
  let raw_tx = self.inner.begin_transaction(iso)
  let tid = raw_tx.tx_id()
  self.tx_map[tid] = raw_tx
  let wrapped : DeactSqlCaptureTx = { inner: raw_tx, captured: self.captured, }
  wrapped
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn commit(self, tx) {
  let tid = tx.tx_id()
  match self.tx_map.get(tid) {
    Some(raw) => {
      self.tx_map.remove(tid)
      self.inner.commit(raw)
    }
    None => self.inner.commit(tx)
  }
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn rollback(
  self,
  tx,
) {
  let tid = tx.tx_id()
  match self.tx_map.get(tid) {
    Some(raw) => {
      self.tx_map.remove(tid)
      self.inner.rollback(raw)
    }
    None => self.inner.rollback(tx)
  }
}

///|
impl @driver.DatabaseDriver for DeactLiveCaptureDriver with fn close(self) {
  self.inner.close()
}

// =============================================================================
// 3-Unit Target-Owned Deactivation Domain Builder
// =============================================================================

///|
/// Builds the complete 3-unit target-owned Deactivation vertical slice modules.
/// Configuration knobs are ONLY for negative/counterexample tests in Scenario 1 & 2:
/// - `include_neq_check`: `false` tests counterexample (a) missing `Check(buyer_id != seller_id)` -> `CompileNeedsOrder`
/// - `nullable_deal_parties`: `true` tests counterexample (b) nullable `buyer_id`/`seller_id` -> `CompileNeedsOrder`
/// - `include_batch_deactivate`: `true` adds a `Many`-cause (`is_batch=true`) deactivation interaction
///   (testing counterexample (c): `CompileNeedsOrder` when `batch_ordered=false`, deterministic fold when `batch_ordered=true`)
fn build_deactivation_vertical_modules(
  include_neq_check~ : Bool = true,
  nullable_deal_parties~ : Bool = false,
  include_batch_deactivate~ : Bool = false,
  batch_ordered~ : Bool = false,
) -> Array[@ontology.SchemaModule] {
  // ===========================================================================
  // Entity 1 (`deact_user`, Unit 1): Subject identity, Personal/Secret cols, IVM
  // ===========================================================================
  let (
    auth_u,
    ent_u,
    (
      u_handle,
      u_email,
      u_phone,
      u_full_name,
      u_kyc_token,
      u_state,
      u_active_buyer_deals,
      u_active_seller_deals,
      u_open_escrow_total,
    ),
  ) = @ontology.define_entity(DeactUser::Witness, "deact_user", fn(m) {
    let handle = m.fact_string("display_handle")
    let email = m.registered_personal_string(
      "email",
      subject_entity="deact_user",
      subject_path=["id"],
    )
    let phone = m.registered_personal_string(
      "phone",
      subject_entity="deact_user",
      subject_path=["id"],
      nullable=true,
    )
    let full_name = m.registered_personal_string(
      "full_name",
      subject_entity="deact_user",
      subject_path=["id"],
    )
    let kyc_token = m.registered_secret_string("kyc_token")
    let state = m.state_col("state", states=["active", "deactivated"], initial_states=[
      "active",
    ])
    let active_buyer = m.derived_int("active_buyer_deals")
    let active_seller = m.derived_int("active_seller_deals")
    let open_escrow = m.derived_decimal(
      "open_escrow_total",
      precision=18,
      scale=2,
    )
    (
      handle, email, phone, full_name, kyc_token, state, active_buyer, active_seller,
      open_escrow,
    )
  })

  // ===========================================================================
  // Entity 2 (`deact_profile_note`, Unit 1): 1-hop child + Outbox + ExternalProcess
  // ===========================================================================
  let (auth_pn, _ent_pn, (pn_user, pn_bio, pn_tag, pn_state)) = @ontology.define_entity(
    DeactProfileNote::Witness,
    "deact_profile_note",
    fn(m) {
      let uid = m.fact_ref(ent_u, "user_id")
      let bio = m.registered_personal_string(
        "bio_text",
        subject_entity="deact_user",
        subject_path=["user_id"],
      )
      let tag = m.fact_string("tag")
      let st = m.state_col(
        "state",
        states=["pending", "verified", "rejected"],
        initial_states=["pending"],
      )
      (uid, bio, tag, st)
    },
  )

  // ===========================================================================
  // Entity 3 (`deact_deal`, Unit 2): Bidirectional buyer/seller + Check(buyer != seller)
  // ===========================================================================
  let (
    auth_d,
    ent_d,
    (
      d_buyer,
      d_seller,
      d_amount,
      d_buyer_note,
      d_seller_note,
      d_cancel_side,
      d_state,
    ),
  ) = @ontology.define_entity(DeactDeal::Witness, "deact_deal", fn(m) {
    let buyer = m.fact_ref(ent_u, "buyer_id", nullable=nullable_deal_parties)
    let seller = m.fact_ref(ent_u, "seller_id", nullable=nullable_deal_parties)
    let amount = m.fact_decimal("amount", precision=18, scale=2)
    let bnote = m.registered_personal_string(
      "buyer_note",
      subject_entity="deact_user",
      subject_path=["buyer_id"],
      nullable=true,
    )
    let snote = m.registered_personal_string(
      "seller_note",
      subject_entity="deact_user",
      subject_path=["seller_id"],
      nullable=true,
    )
    let cside = m.registered_string("cancel_side", nullable=true)
    let st = m.state_col("state", states=["active", "cancelled", "completed"], initial_states=[
      "active",
    ])
    (buyer, seller, amount, bnote, snote, cside, st)
  })

  // ===========================================================================
  // Entity 4 (`deact_storefront`, Unit 3): 1-hop owner storefront
  // ===========================================================================
  let (auth_sf, ent_sf, (sf_owner, sf_name, sf_contact, sf_state)) = @ontology.define_entity(
    DeactStorefront::Witness,
    "deact_storefront",
    fn(m) {
      let owner = m.fact_ref(ent_u, "owner_id")
      let sname = m.fact_string("store_name")
      let contact = m.registered_personal_string(
        "store_contact",
        subject_entity="deact_user",
        subject_path=["owner_id"],
        nullable=true,
      )
      let st = m.state_col("state", states=["open", "suspended"], initial_states=[
        "open",
      ])
      (owner, sname, contact, st)
    },
  )

  // ===========================================================================
  // Entity 5 (`deact_compliance_notice`, Unit 3): 2-hop grandchild entity
  // ===========================================================================
  let (auth_cn, ent_cn, (cn_store, cn_auditor, cn_state)) = @ontology.define_entity(
    DeactComplianceNotice::Witness,
    "deact_compliance_notice",
    fn(m) {
      let store = m.fact_ref(ent_sf, "store_id")
      let auditor = m.registered_personal_string(
        "auditor_contact",
        subject_entity="deact_user",
        subject_path=["store_id", "owner_id"],
        nullable=true,
      )
      let st = m.state_col("state", states=["active", "flagged"], initial_states=[
        "active",
      ])
      (store, auditor, st)
    },
  )

  // ===========================================================================
  // Entity 6 (`deact_escrow_hold`, Unit 3): Uneven-depth diamond target
  // ===========================================================================
  let (
    auth_eh,
    ent_eh,
    (eh_buyer, eh_notice, eh_deal, eh_auto_archive, eh_addr, eh_reason, eh_state
    ),
  ) = @ontology.define_entity(DeactEscrowHold::Witness, "deact_escrow_hold", fn(
    m,
  ) {
    let buyer = m.fact_ref(ent_u, "buyer_id")
    let notice = m.fact_ref(ent_cn, "notice_id")
    let deal = m.fact_ref(ent_d, "deal_id")
    let auto_arch = m.fact_bool("auto_archive")
    let addr = m.registered_personal_string(
      "recipient_addr",
      subject_entity="deact_user",
      subject_path=["buyer_id"],
      nullable=true,
    )
    let rsn = m.registered_string("release_reason", nullable=true)
    let st = m.state_col("state", states=["held", "released", "archived"], initial_states=[
      "held",
    ])
    (buyer, notice, deal, auto_arch, addr, rsn, st)
  })

  // ===========================================================================
  // Derived Columns owned by `deact_user` (Unit 1)
  // ===========================================================================
  let deal_is_active = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(d_state),
    @ontology.Expr::LitString("active"),
  )
  let d_u_active_buyer = auth_u.define_derived(
    u_active_buyer_deals,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="deact_deal",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("buyer_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(deal_is_active),
    ),
  )
  let d_u_active_seller = auth_u.define_derived(
    u_active_seller_deals,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="deact_deal",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("seller_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(deal_is_active),
    ),
  )
  let d_u_open_escrow = auth_u.define_derived(
    u_open_escrow_total,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="deact_deal",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("buyer_id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(d_amount)),
      filter=Some(deal_is_active),
    ),
  )

  // ===========================================================================
  // Unit 1 Transitions, Interactions, Policies, Queries, Outboxes & ExternalProcess
  // ===========================================================================
  let b_register_user = auth_u.export_birth(
    "register_user",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_u,
        u_handle,
        @ontology.Expr::Param("display_handle"),
      ),
      @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      @ontology.birth_set(auth_u, u_phone, @ontology.Expr::Param("phone")),
      @ontology.birth_set(
        auth_u,
        u_full_name,
        @ontology.Expr::Param("full_name"),
      ),
      @ontology.birth_set(
        auth_u,
        u_kyc_token,
        @ontology.Expr::Param("kyc_token"),
      ),
      @ontology.birth_state(auth_u, u_state, "active"),
    ]),
  )
  let t_deactivate_user = auth_u.export_transition(
    "deactivate_user",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_u, u_state, "deactivated"),
    ]),
  )
  let b_add_profile_note = auth_pn.export_birth(
    "add_profile_note",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_pn, pn_user, @ontology.Expr::Param("user_id")),
      @ontology.birth_set(auth_pn, pn_bio, @ontology.Expr::Param("bio_text")),
      @ontology.birth_set(auth_pn, pn_tag, @ontology.Expr::Param("tag")),
      @ontology.birth_state(auth_pn, pn_state, "pending"),
    ]),
  )
  let t_verify_profile_note = auth_pn.export_transition(
    "verify_profile_note",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_pn, pn_state, "verified"),
    ]),
  )
  let t_reject_profile_note = auth_pn.export_transition(
    "reject_profile_note",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_pn, pn_state, "rejected"),
    ]),
  )

  let u1_interactions : Array[@ontology.InteractionDecl] = [
    @ontology.InteractionDecl::new(
      "register_user",
      params=[
        deact_param("user_id", @ontology.ColumnValueType::Text),
        deact_param("display_handle", @ontology.ColumnValueType::Text),
        deact_param("email", @ontology.ColumnValueType::Text),
        deact_param("phone", @ontology.ColumnValueType::Text, required=false),
        deact_param("full_name", @ontology.ColumnValueType::Text),
        deact_param("kyc_token", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_register_user",
          b_register_user,
          id_expr=@ontology.Expr::Param("user_id"),
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="deact_user"),
    ),
    @ontology.InteractionDecl::new(
      "deactivate_user",
      params=[deact_param("user_id", @ontology.ColumnValueType::Text)],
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
    @ontology.InteractionDecl::new(
      "add_profile_note",
      params=[
        deact_param("note_id", @ontology.ColumnValueType::Text),
        deact_param("user_id", @ontology.ColumnValueType::Text),
        deact_param("bio_text", @ontology.ColumnValueType::Text),
        deact_param("tag", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_add_profile_note",
          b_add_profile_note,
          id_expr=@ontology.Expr::Param("note_id"),
        ),
      ],
      outcome=@ontology.OutcomeSpec::Projected(
        entity="deact_profile_note",
        cols=ReadOnlyArray::from_array([
          @ontology.project_field(pn_user),
          @ontology.project_field(pn_bio),
          @ontology.project_field(pn_tag),
        ]),
      ),
    ),
    @ontology.InteractionDecl::new(
      "verify_profile_note",
      params=[deact_param("note_id", @ontology.ColumnValueType::Text)],
      allow_external_receipt=true,
      actions=[
        @ontology.bind_action(
          "a_verify_profile_note",
          t_verify_profile_note,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("note_id"),
            extra_filter=None,
          ),
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="deact_profile_note"),
    ),
    @ontology.InteractionDecl::new(
      "reject_profile_note",
      params=[deact_param("note_id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_reject_profile_note",
          t_reject_profile_note,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("note_id"),
            extra_filter=None,
          ),
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="deact_profile_note"),
    ),
  ]
  if include_batch_deactivate {
    u1_interactions.push(
      @ontology.InteractionDecl::new(
        "deactivate_users_batch",
        actions=[
          @ontology.bind_action(
            "a_deactivate_users_batch",
            t_deactivate_user,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("uid_unused"),
              extra_filter=None,
            ),
            is_batch=true,
            order=Some(@ontology.OrderSpec::ConstOrder(0L)),
            binding_ordinal=0,
          ),
        ],
        outcome=@ontology.OutcomeSpec::Unit,
      ),
    )
  }

  let pol_user_self = @ontology.PolicySpec::new(
    name="pol_deact_user_self",
    entity="deact_user",
    shows_cols=[
      "display_handle", "email", "phone", "full_name", "state", "active_buyer_deals",
      "active_seller_deals", "open_escrow_total", "_version",
    ],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="deact_user", col="id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_user_pub = @ontology.PolicySpec::new(
    name="pol_deact_user_pub",
    entity="deact_user",
    shows_cols=[
      "display_handle", "state", "active_buyer_deals", "active_seller_deals", "_version",
    ],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_note_owner = @ontology.PolicySpec::new(
    name="pol_deact_note_owner",
    entity="deact_profile_note",
    shows_cols=["user_id", "bio_text", "tag", "state", "_version"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="deact_profile_note", col="user_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )

  let q_user_public = @ontology.QuerySpec::new(
    name="q_deact_user_public",
    entity="deact_user",
    projections=[
      @ontology.project_field(u_handle),
      @ontology.project_field(u_state),
      @ontology.project_field(u_active_buyer_deals),
      @ontology.project_field(u_active_seller_deals),
    ],
    computed_projections=[
      (
        "email_or_hidden",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="deact_user", col="email"),
          fallback=@ontology.Expr::LitString("[hidden]"),
        ),
      ),
    ],
    order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    limit=Some(50),
  )

  let ob_user_deactivated = @ontology.OutboxDecl::new(
    name="ob_user_deactivated",
    topic="deact.user.deactivated",
    source_entity="deact_user",
    trigger_state=Some("deactivated"),
    trigger_on_enter_only=true,
    payload_cols=[
      @ontology.project_field(u_handle),
      @ontology.project_field(u_state),
    ],
    subject_id_col=Some("id"),
  )
  let ob_profile_note_created = @ontology.OutboxDecl::new(
    name="ob_profile_note_created",
    topic="deact.profile_note.created",
    source_entity="deact_profile_note",
    trigger_on_born=true,
    payload_cols=[
      @ontology.project_field(pn_user),
      @ontology.project_field(pn_bio),
      @ontology.project_field(pn_tag),
    ],
    subject_id_col=Some("user_id"),
  )
  let ep_profile_verify = @ontology.ExternalProcessDecl::new(
    name="ep_profile_verify",
    host_entity="deact_profile_note",
    trigger_on_born=true,
    input_cols=[
      @ontology.project_field(pn_user),
      @ontology.project_field(pn_bio),
    ],
    idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
    timeout_ms=60000L,
    causal_root_entity=Some("deact_user"),
    causal_root_col=Some("user_id"),
    subject_id_col=Some("user_id"),
    on_success_interaction=Some("verify_profile_note"),
    on_failure_interaction=Some("reject_profile_note"),
    host_id_param="note_id",
    active_states=["pending"],
  )

  let unit1 = @ontology.SchemaModule::new(
    "m_deact_identity_privacy",
    entities=[
      auth_u.build_spec(derived=[
        d_u_active_buyer, d_u_active_seller, d_u_open_escrow,
      ]),
      auth_pn.build_spec(),
    ],
    interactions=u1_interactions,
    policies=[pol_user_self, pol_user_pub, pol_note_owner],
    queries=[q_user_public],
    outboxes=[ob_user_deactivated, ob_profile_note_created],
    external_processes=[ep_profile_verify],
  )

  // ===========================================================================
  // Unit 2 (`m_deact_marketplace_deal`): Bidirectional Deal & Dual-Parent-Anchor
  // ===========================================================================
  let b_place_deal = auth_d.export_birth(
    "place_deal",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_buyer, @ontology.Expr::Param("buyer_id")),
      @ontology.birth_set(auth_d, d_seller, @ontology.Expr::Param("seller_id")),
      @ontology.birth_set(auth_d, d_amount, @ontology.Expr::Param("amount")),
      @ontology.birth_set(
        auth_d,
        d_buyer_note,
        @ontology.Expr::Param("buyer_note"),
      ),
      @ontology.birth_set(
        auth_d,
        d_seller_note,
        @ontology.Expr::Param("seller_note"),
      ),
      @ontology.birth_state(auth_d, d_state, "active"),
    ]),
  )
  let t_complete_deal = auth_d.export_transition(
    "complete_deal",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "completed"),
    ]),
  )
  let t_cancel_deal_as_buyer = auth_d.export_transition(
    "cancel_deal_as_buyer",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(
        auth_d,
        d_cancel_side,
        @ontology.Expr::LitString("buyer"),
      ),
    ]),
  )
  let t_cancel_deal_as_seller = auth_d.export_transition(
    "cancel_deal_as_seller",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(
        auth_d,
        d_cancel_side,
        @ontology.Expr::LitString("seller"),
      ),
    ]),
  )

  let deal_checks : Array[@ontology.CheckConstraint] = [
    @ontology.CheckConstraint::Predicate(
      name="chk_deact_deal_amount_pos",
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.field_expr(d_amount),
        deact_dec_lit(0L),
      ),
    ),
  ]
  if include_neq_check {
    deal_checks.push(
      @ontology.CheckConstraint::NeqCols(
        name="chk_deact_deal_buyer_neq_seller",
        col_a="buyer_id",
        col_b="seller_id",
      ),
    )
  }

  // Dual-parent-anchor caller policy: re-verified in-tx under ascending `OrderedLateralLock`
  // (`FOR NO KEY UPDATE` on both `buyer_id` and `seller_id` in `id COLLATE "C" ASC` order).
  let both_parties_active_policy = @ontology.PolicyExpr::And(
    @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="deact_user",
          row_id_expr=@ontology.Expr::Param("buyer_id"),
          col="state",
        ),
        @ontology.Expr::LitString("active"),
      ),
    ),
    @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="deact_user",
          row_id_expr=@ontology.Expr::Param("seller_id"),
          col="state",
        ),
        @ontology.Expr::LitString("active"),
      ),
    ),
  )

  let buyer_rule_order : @ontology.OrderSpec? = if batch_ordered {
    Some(@ontology.OrderSpec::ConstOrder(0L))
  } else {
    None
  }
  let seller_rule_order : @ontology.OrderSpec? = if batch_ordered {
    Some(@ontology.OrderSpec::ConstOrder(1L))
  } else {
    None
  }

  let ob_deal_cancelled = @ontology.OutboxDecl::new(
    name="ob_deal_cancelled",
    topic="deact.deal.cancelled",
    source_entity="deact_deal",
    trigger_state=Some("cancelled"),
    trigger_on_enter_only=true,
    payload_cols=[
      @ontology.project_field(d_buyer),
      @ontology.project_field(d_seller),
      @ontology.project_field(d_cancel_side),
      @ontology.project_field(d_state),
    ],
    subject_id_col=Some("buyer_id"),
  )

  let unit2 = @ontology.SchemaModule::new(
    "m_deact_marketplace_deal",
    entities=[auth_d.build_spec(checks=deal_checks)],
    interactions=[
      @ontology.InteractionDecl::new(
        "place_deal",
        params=[
          deact_param("deal_id", @ontology.ColumnValueType::Text),
          deact_param("buyer_id", @ontology.ColumnValueType::Text),
          deact_param("seller_id", @ontology.ColumnValueType::Text),
          deact_param(
            "amount",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          ),
          deact_param(
            "buyer_note",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
          deact_param(
            "seller_note",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        caller_policy=Some(both_parties_active_policy),
        reverify_caller_in_tx=true,
        actions=[
          @ontology.bind_birth_action(
            "a_place_deal",
            b_place_deal,
            id_expr=@ontology.Expr::Param("deal_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="deact_deal"),
      ),
      @ontology.InteractionDecl::new(
        "complete_deal",
        params=[deact_param("deal_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_complete_deal",
            t_complete_deal,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("deal_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="deact_deal"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_cancel_deal_as_buyer",
        ent_u,
        cause_state="deactivated",
        t_cancel_deal_as_buyer,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=buyer_rule_order,
        binding_ordinal=0,
      ),
      @ontology.bind_transition_on_enter(
        "r_cancel_deal_as_seller",
        ent_u,
        cause_state="deactivated",
        t_cancel_deal_as_seller,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="seller_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=seller_rule_order,
        binding_ordinal=1,
      ),
    ],
    outboxes=[ob_deal_cancelled],
  )

  // ===========================================================================
  // Unit 3 (`m_deact_diamond_escrow`): Uneven-Depth Diamond Fulfillment & Archival
  // ===========================================================================
  let b_open_storefront = auth_sf.export_birth(
    "open_storefront",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_sf, sf_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_sf, sf_name, @ontology.Expr::Param("store_name")),
      @ontology.birth_set(
        auth_sf,
        sf_contact,
        @ontology.Expr::Param("store_contact"),
      ),
      @ontology.birth_state(auth_sf, sf_state, "open"),
    ]),
  )
  let t_suspend_storefront = auth_sf.export_transition(
    "suspend_storefront",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_sf, sf_state, "suspended"),
    ]),
  )

  let b_open_compliance_notice = auth_cn.export_birth(
    "open_compliance_notice",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_cn, cn_store, @ontology.Expr::Param("store_id")),
      @ontology.birth_set(
        auth_cn,
        cn_auditor,
        @ontology.Expr::Param("auditor_contact"),
      ),
      @ontology.birth_state(auth_cn, cn_state, "active"),
    ]),
  )
  let t_flag_compliance_notice = auth_cn.export_transition(
    "flag_compliance_notice",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_cn, cn_state, "flagged"),
    ]),
  )

  let b_create_escrow_hold = auth_eh.export_birth(
    "create_escrow_hold",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_eh, eh_buyer, @ontology.Expr::Param("buyer_id")),
      @ontology.birth_set(
        auth_eh,
        eh_notice,
        @ontology.Expr::Param("notice_id"),
      ),
      @ontology.birth_set(auth_eh, eh_deal, @ontology.Expr::Param("deal_id")),
      @ontology.birth_set(
        auth_eh,
        eh_auto_archive,
        @ontology.Expr::Param("auto_archive"),
      ),
      @ontology.birth_set(
        auth_eh,
        eh_addr,
        @ontology.Expr::Param("recipient_addr"),
      ),
      @ontology.birth_state(auth_eh, eh_state, "held"),
    ]),
  )
  fn make_release_escrow_transition(
    reason_tag : String,
  ) -> @ontology.NamedTransition[DeactEscrowHold, Unit] {
    auth_eh.export_transition(
      "release_escrow_\{reason_tag}",
      valid_from_states=Some(["held"]),
      transition_tag=Some("release_escrow"),
      reached_state=Some("released"),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(eh_state),
          @ontology.Expr::LitString("held"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_eh, eh_state, "released"),
          @ontology.patch_set(
            auth_eh,
            eh_reason,
            @ontology.Expr::LitString(reason_tag),
          ),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="ESCROW_NOT_HELD",
          branch_ordinal=0,
        ),
      ),
    )
  }

  let t_release_escrow_by_user = make_release_escrow_transition(
    "user_deactivated",
  )
  let t_release_escrow_by_compliance = make_release_escrow_transition(
    "compliance_flagged",
  )
  let t_archive_released_escrow = auth_eh.export_transition(
    "archive_released_escrow",
    from_states=Some(["released"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(eh_auto_archive),
        @ontology.Expr::LitBool(true),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_eh, eh_state, "archived"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )

  let unit3 = @ontology.SchemaModule::new(
    "m_deact_diamond_escrow",
    entities=[auth_sf.build_spec(), auth_cn.build_spec(), auth_eh.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new(
        "open_storefront",
        params=[
          deact_param("store_id", @ontology.ColumnValueType::Text),
          deact_param("owner_id", @ontology.ColumnValueType::Text),
          deact_param("store_name", @ontology.ColumnValueType::Text),
          deact_param(
            "store_contact",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_open_storefront",
            b_open_storefront,
            id_expr=@ontology.Expr::Param("store_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="deact_storefront"),
      ),
      @ontology.InteractionDecl::new(
        "open_compliance_notice",
        params=[
          deact_param("notice_id", @ontology.ColumnValueType::Text),
          deact_param("store_id", @ontology.ColumnValueType::Text),
          deact_param(
            "auditor_contact",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_open_compliance_notice",
            b_open_compliance_notice,
            id_expr=@ontology.Expr::Param("notice_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(
          entity="deact_compliance_notice",
        ),
      ),
      @ontology.InteractionDecl::new(
        "create_escrow_hold",
        params=[
          deact_param("escrow_id", @ontology.ColumnValueType::Text),
          deact_param("buyer_id", @ontology.ColumnValueType::Text),
          deact_param("notice_id", @ontology.ColumnValueType::Text),
          deact_param("deal_id", @ontology.ColumnValueType::Text),
          deact_param("auto_archive", @ontology.ColumnValueType::Bool),
          deact_param(
            "recipient_addr",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_create_escrow_hold",
            b_create_escrow_hold,
            id_expr=@ontology.Expr::Param("escrow_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="deact_escrow_hold"),
      ),
    ],
    cascade_rules=[
      // Layer 1 (slow path hop 1): deact_user -> deact_storefront
      @ontology.bind_transition_on_enter(
        "r_suspend_storefront_on_owner_deact",
        ent_u,
        cause_state="deactivated",
        t_suspend_storefront,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="owner_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      // Layer 1 (fast path direct): deact_user -> deact_escrow_hold
      @ontology.bind_transition_on_enter(
        "r_release_escrow_on_user_deact",
        ent_u,
        cause_state="deactivated",
        t_release_escrow_by_user,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      // Layer 2 (intermediate archival): deact_escrow_hold(released) -> archived (when auto_archive=true)
      @ontology.bind_transition_on_enter(
        "r_archive_released_escrow",
        ent_eh,
        cause_state="released",
        t_archive_released_escrow,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
      // Layer 2 (slow path hop 2): deact_storefront -> deact_compliance_notice
      @ontology.bind_transition_on_enter(
        "r_flag_notice_on_store_susp",
        ent_sf,
        cause_state="suspended",
        t_flag_compliance_notice,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="store_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      // Layer 3 (slow path hop 3): deact_compliance_notice -> deact_escrow_hold
      @ontology.bind_transition_on_enter(
        "r_release_escrow_on_compliance_flag",
        ent_cn,
        cause_state="flagged",
        t_release_escrow_by_compliance,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="notice_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
  )

  [unit1, unit2, unit3]
}

///|
/// Helper: builds a focused `Many`-cause (`is_batch=true`) deactivation model using the exact
/// same `deact_user` + `deact_deal` non-null `Check(buyer_id != seller_id)` domain, so we can
/// verify both:
///   (1) compile-time rejection `CompileNeedsOrder` when `ordered=false` (proving `Check`
///       disambiguation is disabled under `cause_mult == Many`);
///   (2) real PG 18.7 deterministic ordered folding across shuffled batch orders when `ordered=true`.
fn build_deact_many_cause_module(ordered~ : Bool) -> @ontology.SchemaModule {
  let (auth_u, ent_u, (u_name, u_state)) = @ontology.define_entity(
    DeactUser::Witness,
    "deact_many_user",
    fn(m) {
      (
        m.fact_string("name"),
        m.state_col("state", states=["active", "deactivated"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let (auth_d, _ent_d, (d_buyer, d_seller, d_side, d_state)) = @ontology.define_entity(
    DeactDeal::Witness,
    "deact_many_deal",
    fn(m) {
      (
        m.fact_ref(ent_u, "buyer_id"),
        m.fact_ref(ent_u, "seller_id"),
        m.registered_string("cancel_side", nullable=true),
        m.state_col("state", states=["active", "cancelled"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let b_u = auth_u.export_birth(
    "mk_user",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
      @ontology.birth_state(auth_u, u_state, "active"),
    ]),
  )
  let b_d = auth_d.export_birth(
    "mk_deal",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_buyer, @ontology.Expr::Param("buyer_id")),
      @ontology.birth_set(auth_d, d_seller, @ontology.Expr::Param("seller_id")),
      @ontology.birth_state(auth_d, d_state, "active"),
    ]),
  )
  let t_deact = auth_u.export_transition(
    "deact_u",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_u, u_state, "deactivated"),
    ]),
  )
  let t_cb = auth_d.export_transition(
    "cb",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(auth_d, d_side, @ontology.Expr::LitString("buyer")),
    ]),
  )
  let t_cs = auth_d.export_transition(
    "cs",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "cancelled"),
      @ontology.patch_set(auth_d, d_side, @ontology.Expr::LitString("seller")),
    ]),
  )
  let ord_b : @ontology.OrderSpec? = if ordered {
    Some(@ontology.OrderSpec::ConstOrder(0L))
  } else {
    None
  }
  let ord_s : @ontology.OrderSpec? = if ordered {
    Some(@ontology.OrderSpec::ConstOrder(1L))
  } else {
    None
  }
  @ontology.SchemaModule::new(
    "m_deact_many_cause",
    entities=[
      auth_u.build_spec(),
      auth_d.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="chk_many_buyer_neq_seller",
          col_a="buyer_id",
          col_b="seller_id",
        ),
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "mk_user",
        params=[
          deact_param("id", @ontology.ColumnValueType::Text),
          deact_param("name", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_user",
            b_u,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "mk_deal",
        params=[
          deact_param("id", @ontology.ColumnValueType::Text),
          deact_param("buyer_id", @ontology.ColumnValueType::Text),
          deact_param("seller_id", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_deal",
            b_d,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      // Batch deactivation of multiple users via `MatchByColEq("id", ParamScalar("tag"))` / `ArgField`
      // triggers `cause_mult == Many` on `Enters(deact_many_user, "deactivated")`.
      @ontology.InteractionDecl::new(
        "deactivate_all_by_name",
        params=[deact_param("group_name", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_deact_group",
            t_deact,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="name",
              scalar=@ontology.ScalarRef::ParamScalar("group_name"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_many_buyer",
        ent_u,
        cause_state="deactivated",
        t_cb,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="buyer_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=ord_b,
        binding_ordinal=0,
      ),
      @ontology.bind_transition_on_enter(
        "r_many_seller",
        ent_u,
        cause_state="deactivated",
        t_cs,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="seller_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        order=ord_s,
        binding_ordinal=1,
      ),
    ],
  )
}

// =============================================================================
// Scenario 01: 3-Unit Target-Owned Purity, R-04 Zero False Rejections,
// Non-Null Single-Scalar Check(buyer != seller) Disambiguation & 3 Counterexamples,
// and SqliteDriver UnsupportedDialect
// =============================================================================

///|
async test "deact_s42_01: 3-unit target-owned Deactivation purity, R-04 zero false rejections, Check(buyer!=seller) disambiguation & 3 counterexamples, and SqliteDriver UnsupportedDialect" {
  // 1. Positive compilation of all 3 high-cohesion Deactivation modules with ZERO artificial OrderSpec
  let mods = build_deactivation_vertical_modules()
  assert_eq(mods.length(), 3)
  let plan = @plan.compile_modules(mods)

  // Verify 6 target-owned entities, 0 pure-transit `*StateEvent` tables, 10 interactions,
  // 7 cascade rules, 3 outboxes, 1 external process, 1 subject erasure plan (`deact_user`).
  assert_eq(plan.entities().length(), 6)
  for ent in plan.entities() {
    assert_false(ent.name().contains("StateEvent"))
    assert_false(ent.name().contains("Edited"))
  }
  assert_eq(plan.interactions().length(), 10)
  assert_eq(plan.outboxes().length(), 3)
  assert_eq(plan.external_processes().length(), 1)
  assert_eq(plan.subject_entities().length(), 1)
  assert_eq(plan.subject_entities()[0], "deact_user")
  match plan.erasure_plan("deact_user") {
    Some(ep) =>
      // 7 targets across all 6 business tables (deact_deal has 2 distinct paths: buyer_id & seller_id!)
      assert_eq(ep.targets.length(), 7)
    None => fail("expected SubjectErasurePlan for deact_user")
  }

  // Verify non-PG SqliteDriver rejected Fail-Closed with UnsupportedDialect
  let sqlite = @driver.SqliteDriver::open_memory()
  let mut got_unsupported = false
  try {
    let _ = @engine.Engine::new(sqlite, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(..) => got_unsupported = true
    err => fail("expected UnsupportedDialect, got: \{err}")
  }
  assert_true(got_unsupported)
  @driver.DatabaseDriver::close(sqlite)

  // 2. Counterexample (a): Missing `Check(buyer_id != seller_id)` -> CompileNeedsOrder
  let no_chk_res : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules(
      build_deactivation_vertical_modules(include_neq_check=false),
    ),
  ) catch {
    err => Err(err)
  }
  match no_chk_res {
    Err(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ => fail("counterexample (a): expected CompileNeedsOrder without Check")
  }

  // 3. Counterexample (b): Nullable `buyer_id`/`seller_id` EVEN WITH `Check` -> CompileNeedsOrder
  let nullable_res : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules(
      build_deactivation_vertical_modules(nullable_deal_parties=true),
    ),
  ) catch {
    err => Err(err)
  }
  match nullable_res {
    Err(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "counterexample (b): expected CompileNeedsOrder when buyer_id/seller_id are nullable",
      )
  }

  // 4. Counterexample (c): Many-cause layer (non-unique group match deactivating multiple users)
  //    disables Check disambiguation -> CompileNeedsOrder when unordered, compiles when ordered!
  let many_unord_res : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([build_deact_many_cause_module(ordered=false)]),
  ) catch {
    err => Err(err)
  }
  match many_unord_res {
    Err(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "counterexample (c): expected CompileNeedsOrder under Many-cause layer even with Check",
      )
  }
  let many_ord_plan = @plan.compile_modules([
    build_deact_many_cause_module(ordered=true),
  ])
  assert_eq(many_ord_plan.entities().length(), 2)
}

// =============================================================================
// Scenarios 02..05 (Single Reused Isolated PG 18.7 DB):
//   - Scenario 02: Bidirectional `Check(buyer != seller)` live PG deactivation +
//                  self-deal CHECK 23514 + Many-cause ordered deterministic fold
//   - Scenario 03: Uneven-depth diamond Rule 6 (a) — already reached `"released"`
//                  & still in `"released"` -> no double `_version`, preserves first
//                  write, appends extra cause in `reached_causes` & `_Change_`
//   - Scenario 04: Uneven-depth diamond Rule 6 (b) — entered `"released"` then left
//                  to `"archived"` in Layer 2 -> NOT already reached -> strict guard
//                  refuses `ESCROW_NOT_HELD` & atomically rolls back
//   - Scenario 05: Cross-DB `Engine::erase_subject` across ALL 6 business tables +
//                  ALL 6 internal tables + unattributed rejected receipt dismissal +
//                  dynamic `pg_catalog` canary `> 0 -> == 0` + counterparty preservation +
//                  late write & late external callback rejection with zero aggregate pollution
// =============================================================================

///|
async test "deact_s42_02_to_05: bidirectional Check deactivation, Many-cause fold, uneven-depth diamond Rule 6 (reached vs left-archived), full-DB erasure canary == 0, and late write/callback guard" {
  @driver.with_isolated_pg_db("deact_s42_core", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let eng = @engine.Engine::open(pg, plan, max_retries=10)

    // -------------------------------------------------------------------------
    // Scenario 02: Bidirectional `Check(buyer != seller)` live PG 18.7 execution
    // -------------------------------------------------------------------------
    for
      u in [
        ("u_alice", "alice_h", "alice@ex.test", "Alice"),
        ("u_bob", "bob_h", "bob@ex.test", "Bob"),
        ("u_carol", "carol_h", "carol@ex.test", "Carol"),
      ] {
      let _ = eng.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(u.0)),
            ("display_handle", @driver.SqlValue::Text(u.1)),
            ("email", @driver.SqlValue::Text(u.2)),
            ("phone", @driver.SqlValue::Text("+1-555-0001")),
            ("full_name", @driver.SqlValue::Text(u.3)),
            ("kyc_token", @driver.SqlValue::Text("sec_tok_\{u.0}")),
          ]),
        ),
      )
    }

    // Self-deal (`buyer_id == seller_id`) rejected by PG 18 CHECK constraint `23514`
    let mut got_self_chk = false
    try {
      let _ = eng.dispatch(
        "place_deal",
        input=@engine.DispatchInput::new(
          params=Map([
            ("deal_id", @driver.SqlValue::Text("d_self_bad")),
            ("buyer_id", @driver.SqlValue::Text("u_alice")),
            ("seller_id", @driver.SqlValue::Text("u_alice")),
            ("amount", deact_dec(5000L)),
          ]),
          caller_id=Some("u_alice"),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(
        sqlstate=Some("23514"),
        constraint=Some("chk_deact_deal_buyer_neq_seller"),
        ..
      ) => got_self_chk = true
      err => fail("expected 23514 chk_deact_deal_buyer_neq_seller, got: \{err}")
    }
    assert_true(got_self_chk)

    // Place 3 active deals: alice->bob ($100), carol->alice ($250), bob->carol ($50)
    for
      d in [
        ("d_ab", "u_alice", "u_bob", 10000L),
        ("d_ca", "u_carol", "u_alice", 25000L),
        ("d_bc", "u_bob", "u_carol", 5000L),
      ] {
      let _ = eng.dispatch(
        "place_deal",
        input=@engine.DispatchInput::new(
          params=Map([
            ("deal_id", @driver.SqlValue::Text(d.0)),
            ("buyer_id", @driver.SqlValue::Text(d.1)),
            ("seller_id", @driver.SqlValue::Text(d.2)),
            ("amount", deact_dec(d.3)),
          ]),
          caller_id=Some(d.1),
        ),
      )
    }

    // Verify pre-deactivation derived IVM counts & exact Decimal sums
    let users_pre = eng.read_table("deact_user")
    let alice_pre = deact_find_row(users_pre, "u_alice")
    assert_eq(deact_row_int(alice_pre, "active_buyer_deals"), 1L)
    assert_eq(deact_row_int(alice_pre, "active_seller_deals"), 1L)
    assert_eq(deact_row_dec_cents(alice_pre, "open_escrow_total"), 10000L)

    // Deactivate `u_alice`: cancels BOTH buyer-side `d_ab` and seller-side `d_ca` without
    // any artificial OrderSpec, leaving `d_bc` untouched!
    let _ = eng.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_alice"))]),
      ),
    )

    let deals_post = eng.read_table("deact_deal")
    let r_ab = deact_find_row(deals_post, "d_ab")
    let r_ca = deact_find_row(deals_post, "d_ca")
    let r_bc = deact_find_row(deals_post, "d_bc")
    assert_eq(deact_row_str(r_ab, "state"), "cancelled")
    assert_eq(deact_row_str_opt(r_ab, "cancel_side"), Some("buyer"))
    assert_eq(deact_row_str(r_ca, "state"), "cancelled")
    assert_eq(deact_row_str_opt(r_ca, "cancel_side"), Some("seller"))
    assert_eq(deact_row_str(r_bc, "state"), "active")
    assert_eq(deact_row_str_opt(r_bc, "cancel_side"), None)

    let users_post = eng.read_table("deact_user")
    let alice_post = deact_find_row(users_post, "u_alice")
    let bob_post = deact_find_row(users_post, "u_bob")
    let carol_post = deact_find_row(users_post, "u_carol")
    assert_eq(deact_row_str(alice_post, "state"), "deactivated")
    assert_eq(deact_row_int(alice_post, "active_buyer_deals"), 0L)
    assert_eq(deact_row_int(alice_post, "active_seller_deals"), 0L)
    assert_eq(deact_row_dec_cents(alice_post, "open_escrow_total"), 0L)
    assert_eq(deact_row_int(bob_post, "active_buyer_deals"), 1L)
    assert_eq(deact_row_int(bob_post, "active_seller_deals"), 0L)
    assert_eq(deact_row_int(carol_post, "active_buyer_deals"), 0L)
    assert_eq(deact_row_int(carol_post, "active_seller_deals"), 1L)

    // Counterexample (c) live PG deterministic fold: Many-cause layer with explicit priority
    // cancels mutual deals `(m1->m2)` and `(m2->m1)` deterministically with `cancel_side="buyer"`
    // across distinct shuffle seeds.
    let many_plan = @plan.compile_modules([
      build_deact_many_cause_module(ordered=true),
    ])
    let many_eng = @engine.Engine::open(pg, many_plan, max_retries=8)
    for seed_i = 0; seed_i < 2; seed_i = seed_i + 1 {
      let grp = "grp_\{seed_i}"
      let u1 = "mu1_\{seed_i}"
      let u2 = "mu2_\{seed_i}"
      let d1 = "md1_\{seed_i}"
      let d2 = "md2_\{seed_i}"
      let _ = many_eng.dispatch(
        "mk_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(u1)),
            ("name", @driver.SqlValue::Text(grp)),
          ]),
        ),
      )
      let _ = many_eng.dispatch(
        "mk_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(u2)),
            ("name", @driver.SqlValue::Text(grp)),
          ]),
        ),
      )
      let _ = many_eng.dispatch(
        "mk_deal",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(d1)),
            ("buyer_id", @driver.SqlValue::Text(u1)),
            ("seller_id", @driver.SqlValue::Text(u2)),
          ]),
        ),
      )
      let _ = many_eng.dispatch(
        "mk_deal",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(d2)),
            ("buyer_id", @driver.SqlValue::Text(u2)),
            ("seller_id", @driver.SqlValue::Text(u1)),
          ]),
        ),
      )
      let _ = many_eng.dispatch(
        "deactivate_all_by_name",
        input=@engine.DispatchInput::new(
          params=Map([("group_name", @driver.SqlValue::Text(grp))]),
          shuffle_seed=Some((101 + seed_i * 7919).to_int64()),
        ),
      )
      let mdeals = many_eng.read_table("deact_many_deal")
      assert_eq(deact_row_str(deact_find_row(mdeals, d1), "state"), "cancelled")
      assert_eq(
        deact_row_str_opt(deact_find_row(mdeals, d1), "cancel_side"),
        Some("buyer"),
      )
      assert_eq(deact_row_str(deact_find_row(mdeals, d2), "state"), "cancelled")
      assert_eq(
        deact_row_str_opt(deact_find_row(mdeals, d2), "cancel_side"),
        Some("buyer"),
      )
    }

    // -------------------------------------------------------------------------
    // Scenario 03: Uneven-depth diamond Rule 6 — Case (a) already reached &
    // still in `"released"` -> succeeds, preserves first write, single `_version`
    // bump (`1 -> 2`), and records BOTH causes in `reached_causes` & `_Change_`!
    // -------------------------------------------------------------------------
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_dia1")),
          ("display_handle", @driver.SqlValue::Text("dia1")),
          ("email", @driver.SqlValue::Text("dia1@ex.test")),
          ("full_name", @driver.SqlValue::Text("Diamond One")),
          ("kyc_token", @driver.SqlValue::Text("sec_dia1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_dia1")),
          ("buyer_id", @driver.SqlValue::Text("u_dia1")),
          ("seller_id", @driver.SqlValue::Text("u_bob")),
          ("amount", deact_dec(8000L)),
        ]),
        caller_id=Some("u_dia1"),
      ),
    )
    let _ = eng.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_dia1")),
          ("owner_id", @driver.SqlValue::Text("u_dia1")),
          ("store_name", @driver.SqlValue::Text("Dia1 Store")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_dia1")),
          ("store_id", @driver.SqlValue::Text("sf_dia1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_escrow_hold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("escrow_id", @driver.SqlValue::Text("eh_dia1")),
          ("buyer_id", @driver.SqlValue::Text("u_dia1")),
          ("notice_id", @driver.SqlValue::Text("cn_dia1")),
          ("deal_id", @driver.SqlValue::Text("d_dia1")),
          ("auto_archive", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let eh1_pre = deact_find_row(eng.read_table("deact_escrow_hold"), "eh_dia1")
    assert_eq(deact_row_int(eh1_pre, "_version"), 1L)

    let dia1_res = eng.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_dia1"))]),
      ),
    )
    let eh1_post = deact_find_row(
      eng.read_table("deact_escrow_hold"),
      "eh_dia1",
    )
    assert_eq(deact_row_str(eh1_post, "state"), "released")
    // First path (Layer 1 direct from deact_user) won; Layer 3 slow path did NOT overwrite
    assert_eq(
      deact_row_str_opt(eh1_post, "release_reason"),
      Some("user_deactivated"),
    )
    // `_version` incremented EXACTLY ONCE (`1 -> 2`), NOT twice!
    assert_eq(deact_row_int(eh1_post, "_version"), 2L)
    // Storefront & compliance notice on the slow path both transitioned cleanly
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_storefront"), "sf_dia1"),
        "state",
      ),
      "suspended",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_compliance_notice"), "cn_dia1"),
        "state",
      ),
      "flagged",
    )
    // Both causes recorded in `DispatchResult.reached_causes` AND `_Change_`
    let mut saw_user_cause = false
    let mut saw_notice_cause = false
    let mut eh1_cause_cnt = 0
    for rc in dia1_res.reached_causes {
      if rc.entity == "deact_escrow_hold" &&
        rc.row_id == "eh_dia1" &&
        rc.transition_name == "release_escrow" &&
        rc.target_state == "released" {
        eh1_cause_cnt = eh1_cause_cnt + 1
        if rc.cause_ent == "deact_user" && rc.cause_pk == "u_dia1" {
          saw_user_cause = true
        }
        if rc.cause_ent == "deact_compliance_notice" && rc.cause_pk == "cn_dia1" {
          saw_notice_cause = true
        }
      }
    }
    assert_eq(eh1_cause_cnt, 2)
    assert_true(saw_user_cause)
    assert_true(saw_notice_cause)

    let dia1_changes = eng.read_changes(dia1_res.tx_id)
    let mut chg_reached_cnt = 0
    for ch in dia1_changes {
      if deact_row_str(ch, "entity") == "deact_escrow_hold" &&
        deact_row_str(ch, "row_id") == "eh_dia1" &&
        deact_row_str(ch, "col_name") == "_reached_cause" {
        chg_reached_cnt = chg_reached_cnt + 1
      }
    }
    assert_eq(chg_reached_cnt, 2)

    // -------------------------------------------------------------------------
    // Scenario 04: Uneven-depth diamond Rule 6 — Case (b) entered `"released"`
    // in Layer 1, LEFT to `"archived"` in Layer 2 -> Layer 3 arrival is NOT
    // "already reached" -> strictly enforces guard -> Refused("ESCROW_NOT_HELD")
    // & atomically rolls back!
    // -------------------------------------------------------------------------
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_dia2")),
          ("display_handle", @driver.SqlValue::Text("dia2")),
          ("email", @driver.SqlValue::Text("dia2@ex.test")),
          ("full_name", @driver.SqlValue::Text("Diamond Two")),
          ("kyc_token", @driver.SqlValue::Text("sec_dia2")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_dia2")),
          ("buyer_id", @driver.SqlValue::Text("u_dia2")),
          ("seller_id", @driver.SqlValue::Text("u_bob")),
          ("amount", deact_dec(9000L)),
        ]),
        caller_id=Some("u_dia2"),
      ),
    )
    let _ = eng.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_dia2")),
          ("owner_id", @driver.SqlValue::Text("u_dia2")),
          ("store_name", @driver.SqlValue::Text("Dia2 Store")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_dia2")),
          ("store_id", @driver.SqlValue::Text("sf_dia2")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_escrow_hold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("escrow_id", @driver.SqlValue::Text("eh_dia2")),
          ("buyer_id", @driver.SqlValue::Text("u_dia2")),
          ("notice_id", @driver.SqlValue::Text("cn_dia2")),
          ("deal_id", @driver.SqlValue::Text("d_dia2")),
          ("auto_archive", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )

    let mut got_left_refusal = false
    try {
      let _ = eng.dispatch(
        "deactivate_user",
        input=@engine.DispatchInput::new(
          params=Map([("user_id", @driver.SqlValue::Text("u_dia2"))]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="ESCROW_NOT_HELD") =>
        got_left_refusal = true
      err => fail("expected Refused(ESCROW_NOT_HELD), got: \{err}")
    }
    assert_true(got_left_refusal)

    // Verify full atomic rollback across all entities
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_user"), "u_dia2"),
        "state",
      ),
      "active",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_storefront"), "sf_dia2"),
        "state",
      ),
      "open",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_compliance_notice"), "cn_dia2"),
        "state",
      ),
      "active",
    )
    let eh2_after = deact_find_row(
      eng.read_table("deact_escrow_hold"),
      "eh_dia2",
    )
    assert_eq(deact_row_str(eh2_after, "state"), "held")
    assert_eq(deact_row_int(eh2_after, "_version"), 1L)

    // -------------------------------------------------------------------------
    // Scenario 05: Full-DB `Engine::erase_subject` across ALL 6 business tables
    // + ALL 6 internal tables + unattributed rejected receipt dismissal +
    // dynamic `pg_catalog` canary `> 0 -> == 0` + counterparty preservation +
    // late write & late external callback tombstone guard
    // -------------------------------------------------------------------------
    let canary_alice = "CANARY_DEACT_S42_ALICE_88776655"
    let canary_bob = "CANARY_DEACT_S42_COUNTERPARTY_BOB_334455"
    let canary_unattr = "CANARY_DEACT_S42_UNATTR_GHOST_992211"
    let canary_late = "CANARY_DEACT_S42_LATE_WRITE_556677"

    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_e1")),
          ("display_handle", @driver.SqlValue::Text("e1_handle")),
          ("email", @driver.SqlValue::Text("\{canary_alice}@mail.test")),
          ("phone", @driver.SqlValue::Text("tel:\{canary_alice}")),
          ("full_name", @driver.SqlValue::Text("Name \{canary_alice}")),
          ("kyc_token", @driver.SqlValue::Text("sec_e1_token")),
        ]),
        caller_id=Some("u_e1"),
        idempotency_key=Some("idem_reg_e1"),
      ),
    )
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_e2")),
          ("display_handle", @driver.SqlValue::Text("e2_handle")),
          ("email", @driver.SqlValue::Text("\{canary_bob}@mail.test")),
          ("phone", @driver.SqlValue::Text("tel:\{canary_bob}")),
          ("full_name", @driver.SqlValue::Text("Name \{canary_bob}")),
          ("kyc_token", @driver.SqlValue::Text("sec_e2_token")),
        ]),
        caller_id=Some("u_e2"),
      ),
    )
    // Profile note plants canary in `deact_profile_note`, `_Change_`, `_Outbox_`,
    // `_ExternalProcessAttempt_`, `_Idempotency_` (Projected outcome), & `_CausalRoot_`!
    let _ = eng.dispatch(
      "add_profile_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("note_id", @driver.SqlValue::Text("pn_e1")),
          ("user_id", @driver.SqlValue::Text("u_e1")),
          ("bio_text", @driver.SqlValue::Text("Bio \{canary_alice}")),
          ("tag", @driver.SqlValue::Text("profile")),
        ]),
        caller_id=Some("u_e1"),
        idempotency_key=Some("idem_note_e1"),
      ),
    )
    // Dual-path deals: `u_e1` as buyer on `d_e1_ab`, as seller on `d_e1_ba`
    let _ = eng.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_e1_ab")),
          ("buyer_id", @driver.SqlValue::Text("u_e1")),
          ("seller_id", @driver.SqlValue::Text("u_e2")),
          ("amount", deact_dec(12000L)),
          ("buyer_note", @driver.SqlValue::Text("BNote \{canary_alice}")),
          ("seller_note", @driver.SqlValue::Text("SNote \{canary_bob}")),
        ]),
        caller_id=Some("u_e1"),
      ),
    )
    let _ = eng.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_e1_ba")),
          ("buyer_id", @driver.SqlValue::Text("u_e2")),
          ("seller_id", @driver.SqlValue::Text("u_e1")),
          ("amount", deact_dec(15000L)),
          ("buyer_note", @driver.SqlValue::Text("BNote \{canary_bob}")),
          ("seller_note", @driver.SqlValue::Text("SNote \{canary_alice}")),
        ]),
        caller_id=Some("u_e2"),
      ),
    )
    // Storefront (1-hop), Compliance Notice (2-hop grandchild), & Escrow Hold (1-hop)
    let _ = eng.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_e1")),
          ("owner_id", @driver.SqlValue::Text("u_e1")),
          ("store_name", @driver.SqlValue::Text("E1 Shop")),
          ("store_contact", @driver.SqlValue::Text("Shop \{canary_alice}")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_e1")),
          ("store_id", @driver.SqlValue::Text("sf_e1")),
          (
            "auditor_contact",
            @driver.SqlValue::Text("Audit2Hop \{canary_alice}"),
          ),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_escrow_hold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("escrow_id", @driver.SqlValue::Text("eh_e1")),
          ("buyer_id", @driver.SqlValue::Text("u_e1")),
          ("notice_id", @driver.SqlValue::Text("cn_e1")),
          ("deal_id", @driver.SqlValue::Text("d_e1_ab")),
          ("auto_archive", @driver.SqlValue::Bool(false)),
          ("recipient_addr", @driver.SqlValue::Text("Addr \{canary_alice}")),
        ]),
      ),
    )
    // Attributed external receipt (populates `_ExternalReceipt_` + `_CausalRoot_`)
    let attr_rcpt = eng.ingest_external_receipt(
      port_name="kyc_webhook",
      correlation_key="pn_e1",
      causal_root_key="deact_user:u_e1",
      received_at_ms=1000L,
      payload_json="{\"email\":\"\{canary_alice}\",\"status\":\"ok\"}",
      provider_receipt_id=Some("prov_e1_1"),
      subject_entity=Some("deact_user"),
      subject_id=Some("u_e1"),
      now_ms=Some(1000L),
    )
    // Unattributed rejected external receipt (`personal-data-of-nobody-known`)
    let unattr_rcpt = eng.ingest_external_receipt(
      port_name="kyc_webhook",
      correlation_key="unknown_corr_99",
      causal_root_key="unattributed:99",
      received_at_ms=1100L,
      payload_json="{\"raw_email\":\"\{canary_unattr}\",\"code\":\"bad_sig\"}",
      provider_receipt_id=Some("prov_unattr_1"),
      unattributed_personal_fields=["raw_email"],
      initial_manual_review_reason=Some("UNKNOWN_SUBJECT"),
      now_ms=Some(1100L),
    )
    // Deactivate `u_e1` before erasure (also triggers `ob_user_deactivated` & `ob_deal_cancelled`)
    let _ = eng.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_e1"))]),
      ),
    )

    // Pre-erasure dynamic `pg_catalog` canary scan: MUST find hits across ALL 6 business tables
    // AND ALL 5 payload-bearing internal tables (`_Change_`, `_Outbox_`, `_Idempotency_`,
    // `_ExternalReceipt_`, `_ExternalProcessAttempt_`), plus `_CausalRoot_` row present!
    let pre_scan = eng.scan_canary_across_public_schema(canary_alice)
    assert_true(pre_scan.total_hits > 0)
    let pre_hit_tables : Map[String, Bool] = Map([])
    for h in pre_scan.hits {
      pre_hit_tables[h.table_name] = true
    }
    for
      req_tbl in [
        "deact_user", "deact_profile_note", "deact_deal", "deact_storefront", "deact_compliance_notice",
        "deact_escrow_hold", "_Change_", "_Outbox_", "_Idempotency_", "_ExternalReceipt_",
        "_ExternalProcessAttempt_",
      ] {
      assert_true(pre_hit_tables.contains(req_tbl))
    }
    let cr_before = pg.query(
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = 'deact_user:u_e1'",
      [],
    )
    assert_eq(cr_before[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    let pre_unattr = eng.scan_canary_across_public_schema(canary_unattr)
    assert_true(pre_unattr.total_hits > 0)

    // Verify `VisibleOr` query before erasure: self sees email, other sees "[hidden]"
    let q_self = eng.query(
      "q_deact_user_public",
      input=@engine.QueryInput::new(caller_id=Some("u_e2")),
    )
    let mut saw_e2_email = false
    let mut saw_e1_hidden = false
    for r in q_self.rows {
      let mut rid = ""
      let mut em = ""
      for p in r {
        if p.0 == "id" {
          match p.1 {
            @driver.SqlValue::Text(s) => rid = s
            _ => ()
          }
        }
        if p.0 == "email_or_hidden" {
          match p.1 {
            @driver.SqlValue::Text(s) => em = s
            _ => ()
          }
        }
      }
      if rid == "u_e2" && em == "\{canary_bob}@mail.test" {
        saw_e2_email = true
      }
      if rid == "u_e1" && em == "[hidden]" {
        saw_e1_hidden = true
      }
    }
    assert_true(saw_e2_email)
    assert_true(saw_e1_hidden)

    // Execute cross-database atomic `Engine::erase_subject` + `dismiss_external_receipt`
    let erase_res = eng.erase_subject(
      subject_entity="deact_user",
      subject_id="u_e1",
      now_ms=2000L,
    )
    assert_true(erase_res.subject_found)
    assert_eq(erase_res.business_tables_erased, 6)
    assert_eq(erase_res.internal_tables_erased, 6)
    eng.dismiss_external_receipt(receipt_id=unattr_rcpt.id, now_ms=2000L)

    // Post-erasure dynamic `pg_catalog` canary scan: STRICTLY `== 0` across ENTIRE public schema!
    let post_scan = eng.scan_canary_across_public_schema(canary_alice)
    assert_eq(post_scan.total_hits, 0)
    assert_eq(post_scan.hits.length(), 0)
    let post_unattr = eng.scan_canary_across_public_schema(canary_unattr)
    assert_eq(post_unattr.total_hits, 0)
    let cr_after = pg.query(
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = 'deact_user:u_e1'",
      [],
    )
    assert_eq(cr_after[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // Counterparty `u_e2` personal data (including `d_e1_ab.seller_note` and `d_e1_ba.buyer_note`)
    // MUST remain 100% preserved!
    let bob_scan = eng.scan_canary_across_public_schema(canary_bob)
    assert_true(bob_scan.total_hits > 0)
    let deals_erased = eng.read_table("deact_deal")
    let r_e1_ab = deact_find_row(deals_erased, "d_e1_ab")
    let r_e1_ba = deact_find_row(deals_erased, "d_e1_ba")
    assert_eq(deact_row_str_opt(r_e1_ab, "buyer_note"), None)
    assert_eq(
      deact_row_str_opt(r_e1_ab, "seller_note"),
      Some("SNote \{canary_bob}"),
    )
    assert_eq(
      deact_row_str_opt(r_e1_ba, "buyer_note"),
      Some("BNote \{canary_bob}"),
    )
    assert_eq(deact_row_str_opt(r_e1_ba, "seller_note"), None)

    // Late write after erasure MUST be rejected by tombstone lock with ZERO aggregate/canary pollution
    let e2_buyer_before = deact_row_int(
      deact_find_row(eng.read_table("deact_user"), "u_e2"),
      "active_buyer_deals",
    )
    let e2_seller_before = deact_row_int(
      deact_find_row(eng.read_table("deact_user"), "u_e2"),
      "active_seller_deals",
    )

    let mut late_note_erased = false
    try {
      let _ = eng.dispatch(
        "add_profile_note",
        input=@engine.DispatchInput::new(
          params=Map([
            ("note_id", @driver.SqlValue::Text("pn_late_after_erase")),
            ("user_id", @driver.SqlValue::Text("u_e1")),
            ("bio_text", @driver.SqlValue::Text("Late \{canary_late}")),
            ("tag", @driver.SqlValue::Text("late")),
          ]),
          caller_id=Some("u_e1"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        late_note_erased = true
      err => fail("expected SUBJECT_ERASED on late profile note, got: \{err}")
    }
    assert_true(late_note_erased)

    // Late `place_deal` referencing erased `u_e1` (as buyer or seller) rejected without polluting `u_e2`
    let mut late_deal_rejected = false
    try {
      let _ = eng.dispatch(
        "place_deal",
        input=@engine.DispatchInput::new(
          params=Map([
            ("deal_id", @driver.SqlValue::Text("d_late_after_erase")),
            ("buyer_id", @driver.SqlValue::Text("u_e2")),
            ("seller_id", @driver.SqlValue::Text("u_e1")),
            ("amount", deact_dec(77700L)),
            ("seller_note", @driver.SqlValue::Text("Late \{canary_late}")),
          ]),
          caller_id=Some("u_e2"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_POLICY_DENIED")
      | @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        late_deal_rejected = true
      err => fail("expected refusal on late deal, got: \{err}")
    }
    assert_true(late_deal_rejected)

    // Late external process callback & late external receipt targeting erased `u_e1`'s profile note
    // MUST be rejected by tombstone lock (never flipping `pn_e1` to `verified` or rewriting PII)
    let mut late_ep_rejected = false
    try {
      let _ = eng.settle_external_process(
        process_name="ep_profile_verify",
        host_id="pn_e1",
        attempt_fence=1L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        provider_receipt_id=Some("prov_late_cb_1"),
        now_ms=3000L,
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        late_ep_rejected = true
      err =>
        fail("expected SUBJECT_ERASED on late external callback, got: \{err}")
    }
    assert_true(late_ep_rejected)

    let mut late_rcpt_erased = false
    try {
      let _ = eng.settle_external_receipt(
        receipt_id=attr_rcpt.id,
        now_ms=3100L,
        interaction_name=Some("verify_profile_note"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("note_id", @driver.SqlValue::Text("pn_e1"))]),
          ),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        late_rcpt_erased = true
      err =>
        fail("expected SUBJECT_ERASED for late external receipt, got: \{err}")
    }
    assert_true(late_rcpt_erased)

    // Confirm `pn_e1` stayed `pending`, `u_e2` aggregates unchanged, and `canary_late` == 0
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("deact_profile_note"), "pn_e1"),
        "state",
      ),
      "pending",
    )
    let u_e2_after = deact_find_row(eng.read_table("deact_user"), "u_e2")
    assert_eq(deact_row_int(u_e2_after, "active_buyer_deals"), e2_buyer_before)
    assert_eq(
      deact_row_int(u_e2_after, "active_seller_deals"),
      e2_seller_before,
    )
    assert_eq(eng.scan_canary_across_public_schema(canary_late).total_hits, 0)
  })
}

// =============================================================================
// Scenarios 06 & 07: Dual-Parent-Anchor Ascending `OrderedLateralLock` PG 18.7
// Multi-Connection Concurrency:
//   - Cross-deal concurrent creation (`A -> B` vs `B -> A`) — 0 deadlocks, 0 errors
//   - Concurrent `place_deal` vs buyer/seller `deactivate_user` — 0 leaked active deals
//   - Concurrent `add_profile_note` vs `erase_subject` — 0 canary leakage
// =============================================================================

///|
async test "deact_s42_06_07: PG 18.7 multi-connection dual-parent-anchor ascending lock concurrency (A->B vs B->A cross-deals, place_deal vs deactivate_user, and write vs erase_subject)" {
  @driver.with_isolated_pg_db("deact_s42_conc", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_dyn : &@driver.DatabaseDriver = cap_drv
    let eng_cap = @engine.Engine::open(cap_dyn, plan, max_retries=24)

    // Register cross-deal pair (`u_a`, `u_b`) and verify `place_deal(u_b -> u_a)` executes
    // ascending `OrderedLateralLock` with `FOR NO KEY UPDATE` (NOT `FOR SHARE`!) and
    // merged single `FOR SHARE` erasure guard!
    for u in [("u_a", "A"), ("u_b", "B")] {
      let _ = eng_cap.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(u.0)),
            ("display_handle", @driver.SqlValue::Text(u.1)),
            ("email", @driver.SqlValue::Text("\{u.0}@conc.test")),
            ("full_name", @driver.SqlValue::Text(u.1)),
            ("kyc_token", @driver.SqlValue::Text("tok_\{u.0}")),
          ]),
        ),
      )
    }
    cap_drv.captured.clear()
    let _ = eng_cap.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_probe_ba")),
          ("buyer_id", @driver.SqlValue::Text("u_b")),
          ("seller_id", @driver.SqlValue::Text("u_a")),
          ("amount", deact_dec(1000L)),
        ]),
        caller_id=Some("u_b"),
      ),
    )
    let mut saw_asc_lateral_nokey = false
    let mut erased_guard_count = 0
    for entry in cap_drv.captured {
      let s = entry.0
      if s.contains("CROSS JOIN LATERAL") &&
        s.contains("\"deact_user\"") &&
        s.contains("ORDER BY u.k COLLATE \"C\" ASC") &&
        s.contains("FOR NO KEY UPDATE") {
        saw_asc_lateral_nokey = true
      }
      if s.contains("\"_erased\"") && s.contains("FOR SHARE") {
        erased_guard_count = erased_guard_count + 1
        assert_true(s.contains("ORDER BY u.sid COLLATE \"C\" ASC"))
      }
    }
    assert_true(saw_asc_lateral_nokey)
    // Dual FKs (`buyer_id`, `seller_id`) merged into ONE single ascending `FOR SHARE` query!
    assert_eq(erased_guard_count, 1)

    // Switch to direct pooled PG driver for high-concurrency multi-connection waves
    let eng = @engine.Engine::new(pg, plan, max_retries=24)

    // Snapshot PG 18.7 kernel deadlock counter BEFORE concurrency waves
    let dl_before_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let deadlocks_before = match dl_before_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }

    // -------------------------------------------------------------------------
    // Part A: Cross-deal concurrent creation (`u_a -> u_b` vs `u_b -> u_a`),
    // 6 waves × 4 simultaneous tasks (2× A->B + 2× B->A = 24 concurrent deals)
    // -------------------------------------------------------------------------
    for wave = 0; wave < 6; wave = wave + 1 {
      let w = wave
      @async.with_task_group(fn(group) {
        for slot = 0; slot < 4; slot = slot + 1 {
          let s_idx = slot
          group.spawn_bg(async fn() {
            let (buyer, seller) = if s_idx % 2 == 0 {
              ("u_a", "u_b")
            } else {
              ("u_b", "u_a")
            }
            let _ = eng.dispatch(
              "place_deal",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("deal_id", @driver.SqlValue::Text("d_cross_w\{w}_s\{s_idx}")),
                  ("buyer_id", @driver.SqlValue::Text(buyer)),
                  ("seller_id", @driver.SqlValue::Text(seller)),
                  ("amount", deact_dec(2500L)),
                ]),
                caller_id=Some(buyer),
              ),
            )
          })
        }
      })
    }
    // Verify exact IVM convergence: 12 A->B + 12 B->A + 1 initial probe B->A
    let users_cross = eng.read_table("deact_user")
    let ua = deact_find_row(users_cross, "u_a")
    let ub = deact_find_row(users_cross, "u_b")
    assert_eq(deact_row_int(ua, "active_buyer_deals"), 12L)
    assert_eq(deact_row_int(ua, "active_seller_deals"), 13L)
    assert_eq(deact_row_dec_cents(ua, "open_escrow_total"), 30000L)
    assert_eq(deact_row_int(ub, "active_buyer_deals"), 13L)
    assert_eq(deact_row_int(ub, "active_seller_deals"), 12L)
    assert_eq(deact_row_dec_cents(ub, "open_escrow_total"), 31000L)

    // -------------------------------------------------------------------------
    // Part B: Concurrent `place_deal(u1->u2)` & `place_deal(u2->u1)` racing
    // against `deactivate_user(u1)` (rounds 0..2) and `deactivate_user(u2)` (rounds 3..5)
    // -------------------------------------------------------------------------
    for round = 0; round < 6; round = round + 1 {
      let r = round
      let u1 = "u_r\{r}_1"
      let u2 = "u_r\{r}_2"
      let target_deact = if r < 3 { u1 } else { u2 }
      for u in [u1, u2] {
        let _ = eng.dispatch(
          "register_user",
          input=@engine.DispatchInput::new(
            params=Map([
              ("user_id", @driver.SqlValue::Text(u)),
              ("display_handle", @driver.SqlValue::Text(u)),
              ("email", @driver.SqlValue::Text("\{u}@race.test")),
              ("full_name", @driver.SqlValue::Text(u)),
              ("kyc_token", @driver.SqlValue::Text("tok_\{u}")),
            ]),
          ),
        )
      }
      @async.with_task_group(fn(group) {
        // 2× u1->u2 and 2× u2->u1 concurrent deal creations
        for k = 0; k < 4; k = k + 1 {
          let ki = k
          group.spawn_bg(async fn() {
            let (b, s) = if ki % 2 == 0 { (u1, u2) } else { (u2, u1) }
            try {
              let _ = eng.dispatch(
                "place_deal",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("deal_id", @driver.SqlValue::Text("d_race_r\{r}_k\{ki}")),
                    ("buyer_id", @driver.SqlValue::Text(b)),
                    ("seller_id", @driver.SqlValue::Text(s)),
                    ("amount", deact_dec(4000L)),
                  ]),
                  caller_id=Some(b),
                ),
              )
            } catch {
              @engine.EngineError::Refused(code="CALLER_POLICY_DENIED")
              | @engine.EngineError::Refused(code="SUBJECT_ERASED") => ()
              err =>
                fail(
                  "unexpected error in place_deal vs deactivate race: \{err}",
                )
            }
          })
        }
        // Concurrent deactivation of buyer or seller
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "deactivate_user",
            input=@engine.DispatchInput::new(
              params=Map([("user_id", @driver.SqlValue::Text(target_deact))]),
            ),
          )
        })
      })

      // ZERO leaked `active` deals involving `target_deact`!
      let leaked = pg.query(
        "SELECT COUNT(*) FROM \"deact_deal\" WHERE (\"buyer_id\" = $1::text OR \"seller_id\" = $1::text) AND \"state\" = 'active'",
        [@driver.SqlValue::Text(target_deact)],
      )
      assert_eq(leaked[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
      let u_row = deact_find_row(eng.read_table("deact_user"), target_deact)
      assert_eq(deact_row_str(u_row, "state"), "deactivated")
      assert_eq(deact_row_int(u_row, "active_buyer_deals"), 0L)
      assert_eq(deact_row_int(u_row, "active_seller_deals"), 0L)
      assert_eq(deact_row_dec_cents(u_row, "open_escrow_total"), 0L)
    }

    // -------------------------------------------------------------------------
    // Part C: Concurrent `add_profile_note` vs `erase_subject` — zero canary leak
    // -------------------------------------------------------------------------
    for er = 0; er < 4; er = er + 1 {
      let uid = "u_erace_\{er}"
      let canary = "CANARY_CONC_ERASE_R\{er}_918273"
      let _ = eng.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(uid)),
            ("display_handle", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("\{canary}@erace.test")),
            ("full_name", @driver.SqlValue::Text("Name \{canary}")),
            ("kyc_token", @driver.SqlValue::Text("tok_\{uid}")),
          ]),
        ),
      )
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "add_profile_note",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("note_id", @driver.SqlValue::Text("pn_erace_\{er}")),
                  ("user_id", @driver.SqlValue::Text(uid)),
                  ("bio_text", @driver.SqlValue::Text("Bio \{canary}")),
                  ("tag", @driver.SqlValue::Text("race")),
                ]),
                caller_id=Some(uid),
              ),
            )
          } catch {
            @engine.EngineError::Refused(code="SUBJECT_ERASED") => ()
            err => fail("unexpected error in note vs erase race: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          let _ = eng.erase_subject(
            subject_entity="deact_user",
            subject_id=uid,
            now_ms=4000L,
          )
        })
      })
      assert_eq(eng.scan_canary_across_public_schema(canary).total_hits, 0)
    }

    // -------------------------------------------------------------------------
    // Part D: Simultaneous `deactivate_user(u1)` vs `deactivate_user(u2)` on
    // mutual cross-deals (`u1 -> u2` and `u2 -> u1`) — zero deadlocks, zero leaks
    // -------------------------------------------------------------------------
    for dr = 0; dr < 4; dr = dr + 1 {
      let u1 = "u_dsim_\{dr}_a"
      let u2 = "u_dsim_\{dr}_b"
      for u in [u1, u2] {
        let _ = eng.dispatch(
          "register_user",
          input=@engine.DispatchInput::new(
            params=Map([
              ("user_id", @driver.SqlValue::Text(u)),
              ("display_handle", @driver.SqlValue::Text(u)),
              ("email", @driver.SqlValue::Text("\{u}@dsim.test")),
              ("full_name", @driver.SqlValue::Text(u)),
              ("kyc_token", @driver.SqlValue::Text("tok_\{u}")),
            ]),
          ),
        )
      }
      for k = 0; k < 2; k = k + 1 {
        let _ = eng.dispatch(
          "place_deal",
          input=@engine.DispatchInput::new(
            params=Map([
              ("deal_id", @driver.SqlValue::Text("d_dsim_\{dr}_ab_\{k}")),
              ("buyer_id", @driver.SqlValue::Text(u1)),
              ("seller_id", @driver.SqlValue::Text(u2)),
              ("amount", deact_dec(1500L)),
            ]),
            caller_id=Some(u1),
          ),
        )
        let _ = eng.dispatch(
          "place_deal",
          input=@engine.DispatchInput::new(
            params=Map([
              ("deal_id", @driver.SqlValue::Text("d_dsim_\{dr}_ba_\{k}")),
              ("buyer_id", @driver.SqlValue::Text(u2)),
              ("seller_id", @driver.SqlValue::Text(u1)),
              ("amount", deact_dec(1500L)),
            ]),
            caller_id=Some(u2),
          ),
        )
      }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "deactivate_user",
            input=@engine.DispatchInput::new(
              params=Map([("user_id", @driver.SqlValue::Text(u1))]),
            ),
          )
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "deactivate_user",
            input=@engine.DispatchInput::new(
              params=Map([("user_id", @driver.SqlValue::Text(u2))]),
            ),
          )
        })
      })
      let rem_active = pg.query(
        "SELECT COUNT(*) FROM \"deact_deal\" WHERE \"buyer_id\" IN ($1::text, $2::text) AND \"state\" = 'active'",
        [@driver.SqlValue::Text(u1), @driver.SqlValue::Text(u2)],
      )
      assert_eq(rem_active[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
      let tbl_u = eng.read_table("deact_user")
      for u in [u1, u2] {
        let ur = deact_find_row(tbl_u, u)
        assert_eq(deact_row_str(ur, "state"), "deactivated")
        assert_eq(deact_row_int(ur, "active_buyer_deals"), 0L)
        assert_eq(deact_row_int(ur, "active_seller_deals"), 0L)
        assert_eq(deact_row_dec_cents(ur, "open_escrow_total"), 0L)
      }
    }

    // PG 18.7 kernel deadlock counter delta MUST be strictly `0`!
    let dl_after_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let deadlocks_after = match dl_after_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
    assert_eq(deadlocks_after - deadlocks_before, 0L)
  })
}

// =============================================================================
// Scenarios 08 & 09: M in {1, 20, 1000} O(1) Constant SQL/Params/Templates for
// Bidirectional Deactivation Cascade & Cross-DB `erase_subject`, AND 5,000-Row
// Real PG 18.7 `EXPLAIN (COSTS OFF)` Strict `0 Seq Scan`
// =============================================================================

///|
async test "deact_s42_08_09: M in {1, 20, 1000} O(1) SQL/params/templates for bidirectional deactivation + erase_subject AND 5,000-row EXPLAIN strict 0 Seq Scan" {
  @driver.with_isolated_pg_db("deact_s42_scale", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let cd = @driver.CountingDriver::new(pg)
    let cd_dyn : &@driver.DatabaseDriver = cd
    let eng = @engine.Engine::open(cd_dyn, plan, max_retries=8)

    // Seed shared counterparty for scaling experiments
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_scale_peer")),
          ("display_handle", @driver.SqlValue::Text("peer")),
          ("email", @driver.SqlValue::Text("peer@scale.test")),
          ("full_name", @driver.SqlValue::Text("Scale Peer")),
          ("kyc_token", @driver.SqlValue::Text("tok_peer")),
        ]),
      ),
    )

    // -------------------------------------------------------------------------
    // Scenario 08: M in {1, 20, 1000} constant SQL / bound params / templates
    // for BOTH `deactivate_user` (bidirectional buyer+seller + diamond cascade)
    // AND `erase_subject` (all 6 business tables + all 6 internal tables)
    // -------------------------------------------------------------------------
    let mut deact_sql = -1
    let mut deact_params = -1
    let mut deact_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    let mut erase_sql = -1
    let mut erase_params = -1
    let mut erase_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])

    for m_val in [1, 20, 1000] {
      let uid = "u_scale_\{m_val}"
      let sf_id = "sf_scale_\{m_val}"
      let cn_id = "cn_scale_\{m_val}"
      let eh_id = "eh_scale_\{m_val}"
      let _ = pg.execute(
        "INSERT INTO \"deact_user\" (\"id\", \"display_handle\", \"email\", \"phone\", \"full_name\", \"kyc_token\", \"state\", \"active_buyer_deals\", \"active_seller_deals\", \"open_escrow_total\") VALUES ($1::text, $1::text, $1::text || '@s.test', '+1', $1::text, 'sec', 'active', $2::bigint, $2::bigint, ($2::numeric * 10.00))",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m_val.to_int64())],
      )
      // M buyer deals + M seller deals (`2M` bidirectional active deals)
      let _ = pg.execute(
        "INSERT INTO \"deact_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"amount\", \"buyer_note\", \"seller_note\", \"state\") SELECT 'db_' || $1::text || '_' || g, $1::text, 'u_scale_peer', 10.00, 'bn_' || g, 'sn_' || g, 'active' FROM generate_series(1, $2::int) AS g UNION ALL SELECT 'ds_' || $1::text || '_' || g, 'u_scale_peer', $1::text, 10.00, 'bn_' || g, 'sn_' || g, 'active' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m_val.to_int64())],
      )
      // M profile notes
      let _ = pg.execute(
        "INSERT INTO \"deact_profile_note\" (\"id\", \"user_id\", \"bio_text\", \"tag\", \"state\") SELECT 'pn_' || $1::text || '_' || g, $1::text, 'bio_' || g, 't', 'pending' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m_val.to_int64())],
      )
      // Diamond storefront + compliance notice + escrow hold (`auto_archive=false`)
      let _ = pg.execute(
        "INSERT INTO \"deact_storefront\" (\"id\", \"owner_id\", \"store_name\", \"store_contact\", \"state\") VALUES ($1::text, $2::text, 'S', 'c', 'open')",
        [@driver.SqlValue::Text(sf_id), @driver.SqlValue::Text(uid)],
      )
      let _ = pg.execute(
        "INSERT INTO \"deact_compliance_notice\" (\"id\", \"store_id\", \"auditor_contact\", \"state\") VALUES ($1::text, $2::text, 'ac', 'active')",
        [@driver.SqlValue::Text(cn_id), @driver.SqlValue::Text(sf_id)],
      )
      let _ = pg.execute(
        "INSERT INTO \"deact_escrow_hold\" (\"id\", \"buyer_id\", \"notice_id\", \"deal_id\", \"auto_archive\", \"recipient_addr\", \"state\") VALUES ($1::text, $2::text, $3::text, 'db_' || $2::text || '_1', FALSE, 'addr', 'held')",
        [
          @driver.SqlValue::Text(eh_id),
          @driver.SqlValue::Text(uid),
          @driver.SqlValue::Text(cn_id),
        ],
      )
      let _ = pg.execute(
        "UPDATE \"deact_user\" SET \"active_buyer_deals\" = \"active_buyer_deals\" + $1::bigint, \"active_seller_deals\" = \"active_seller_deals\" + $1::bigint, \"open_escrow_total\" = \"open_escrow_total\" + ($1::numeric * 10.00) WHERE \"id\" = 'u_scale_peer'",
        [@driver.SqlValue::Int(m_val.to_int64())],
      )

      // 1. Measure `deactivate_user(uid)` across M in {1, 20, 1000}
      cd.reset()
      let _ = eng.dispatch(
        "deactivate_user",
        input=@engine.DispatchInput::new(
          params=Map([("user_id", @driver.SqlValue::Text(uid))]),
        ),
      )
      let dsnap = cd.snapshot()
      assert_eq(dsnap.tx_attempts, 1)
      assert_eq(dsnap.committed_tx, 1)
      if deact_sql < 0 {
        deact_sql = dsnap.sql_count
        deact_params = dsnap.total_bound_params
        deact_tmpls = dsnap.normalized_sql_templates
        // DEF-C45-02: Directly assert full 3-unit `deactivate_user` runs Mode C zero-row-pull
        // on `deact_deal` & `deact_storefront` (0 `FoldReadLocked` pulls, merged ascending lock +
        // `SetUpdateWithChange`)!
        let mut saw_deal_mode_c_upd = false
        let mut saw_deal_merged_lk = false
        for tmpl in dsnap.normalized_sql_templates {
          assert_false(
            tmpl.has_prefix("SELECT \"id\", \"_version\"") &&
            tmpl.contains("FROM \"deact_deal\""),
          )
          assert_false(
            tmpl.has_prefix("SELECT \"id\", \"_version\"") &&
            tmpl.contains("FROM \"deact_storefront\""),
          )
          if tmpl.contains("FROM \"deact_deal\"") &&
            tmpl.contains("\"buyer_id\" = ANY") &&
            tmpl.contains("\"seller_id\" = ANY") &&
            tmpl.contains(
              "ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE",
            ) {
            saw_deal_merged_lk = true
          }
          if tmpl.contains("UPDATE \"deact_deal\" AS t SET") &&
            tmpl.contains("CASE WHEN") {
            saw_deal_mode_c_upd = true
          }
        }
        assert_true(saw_deal_merged_lk)
        assert_true(saw_deal_mode_c_upd)
      } else {
        assert_eq(dsnap.sql_count, deact_sql)
        assert_eq(dsnap.total_bound_params, deact_params)
        assert_eq(dsnap.normalized_sql_templates, deact_tmpls)
      }
      // Verify all 2M deals cancelled cleanly with exact buyer/seller side labels
      let b_cnt = pg.query(
        "SELECT COUNT(*) FROM \"deact_deal\" WHERE \"buyer_id\" = $1::text AND \"state\" = 'cancelled' AND \"cancel_side\" = 'buyer'",
        [@driver.SqlValue::Text(uid)],
      )
      let s_cnt = pg.query(
        "SELECT COUNT(*) FROM \"deact_deal\" WHERE \"seller_id\" = $1::text AND \"state\" = 'cancelled' AND \"cancel_side\" = 'seller'",
        [@driver.SqlValue::Text(uid)],
      )
      assert_eq(
        b_cnt[0].get_at(0),
        Some(@driver.SqlValue::Int(m_val.to_int64())),
      )
      assert_eq(
        s_cnt[0].get_at(0),
        Some(@driver.SqlValue::Int(m_val.to_int64())),
      )

      // 2. Measure `erase_subject("deact_user", uid)` across M in {1, 20, 1000}
      cd.reset()
      let _ = eng.erase_subject(
        subject_entity="deact_user",
        subject_id=uid,
        now_ms=5000L,
      )
      let esnap = cd.snapshot()
      assert_eq(esnap.tx_attempts, 1)
      assert_eq(esnap.committed_tx, 1)
      if erase_sql < 0 {
        erase_sql = esnap.sql_count
        erase_params = esnap.total_bound_params
        erase_tmpls = esnap.normalized_sql_templates
      } else {
        assert_eq(esnap.sql_count, erase_sql)
        assert_eq(esnap.total_bound_params, erase_params)
        assert_eq(esnap.normalized_sql_templates, erase_tmpls)
      }
    }

    // -------------------------------------------------------------------------
    // Scenario 09: 5,000+ rows per table + `ANALYZE` -> real PG 18.7
    // `EXPLAIN (COSTS OFF)` on EVERY captured SQL statement of `place_deal`,
    // `deactivate_user`, and `erase_subject` -> STRICT `0 Seq Scan`!
    // -------------------------------------------------------------------------
    let _ = pg.execute(
      "INSERT INTO \"deact_user\" (\"id\", \"display_handle\", \"email\", \"phone\", \"full_name\", \"kyc_token\", \"state\") SELECT 'u_bg_' || lpad(g::text, 5, '0'), 'bg_' || g, 'bg_' || g || '@ex.test', '+1', 'BG ' || g, 'sec', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"amount\", \"buyer_note\", \"seller_note\", \"state\") SELECT 'd_bg_' || lpad(g::text, 5, '0'), 'u_bg_' || lpad(g::text, 5, '0'), 'u_bg_' || lpad(((g % 5000) + 1)::text, 5, '0'), 15.00, 'bn', 'sn', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_profile_note\" (\"id\", \"user_id\", \"bio_text\", \"tag\", \"state\") SELECT 'pn_bg_' || lpad(g::text, 5, '0'), 'u_bg_' || lpad(g::text, 5, '0'), 'bio', 't', 'pending' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_storefront\" (\"id\", \"owner_id\", \"store_name\", \"store_contact\", \"state\") SELECT 'sf_bg_' || lpad(g::text, 5, '0'), 'u_bg_' || lpad(g::text, 5, '0'), 'S', 'c', 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_compliance_notice\" (\"id\", \"store_id\", \"auditor_contact\", \"state\") SELECT 'cn_bg_' || lpad(g::text, 5, '0'), 'sf_bg_' || lpad(g::text, 5, '0'), 'ac', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_escrow_hold\" (\"id\", \"buyer_id\", \"notice_id\", \"deal_id\", \"auto_archive\", \"recipient_addr\", \"state\") SELECT 'eh_bg_' || lpad(g::text, 5, '0'), 'u_bg_' || lpad(g::text, 5, '0'), 'cn_bg_' || lpad(g::text, 5, '0'), 'd_bg_' || lpad(g::text, 5, '0'), FALSE, 'addr', 'held' FROM generate_series(1, 5000) AS g",
      [],
    )
    // Seed 5,000 rows in all 6 internal tables too (`_Idempotency_` with multi-element subject_refs!)
    let _ = pg.execute(
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"subject_id\") SELECT 900000 + g, 0, 'deact_user', 'u_bg_' || lpad(g::text, 5, '0'), 'email', NULL, 'x', 'u_bg_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_Outbox_\" (\"id\", \"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"subject_id\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'ob_bg_' || g, 900000 + g, 'ob_user_deactivated', 'deact.user.deactivated', 'deact_user', 'u_bg_' || lpad(g::text, 5, '0'), 'enter', '{}', 'u_bg_' || lpad(g::text, 5, '0'), 'pending', 0, 5, 100, 1000, 0, 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\", \"subject_refs\") SELECT 'place_deal', 'ik_bg_' || g, 'u_bg_' || lpad(g::text, 5, '0'), 'sha', 'u_bg_' || lpad(g::text, 5, '0'), '{}', 0, ARRAY['deact_user:u_bg_' || lpad(g::text, 5, '0'), 'deact_user:u_bg_' || lpad(((g % 5000) + 1)::text, 5, '0')]::text[] FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_ExternalReceipt_\" (\"id\", \"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"status\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'rc_bg_' || g, 'kyc_webhook', 'ck_' || g, 'deact_user:u_bg_' || lpad(g::text, 5, '0'), g, 1000, 'settled', '{}', 'deact_user', 'u_bg_' || lpad(g::text, 5, '0'), 1000, 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 'deact_user:u_bg_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g ON CONFLICT DO NOTHING",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"subject_id\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'ep_bg_' || g, 900000 + g, 'ep_profile_verify', 'deact_profile_note', 'pn_bg_' || lpad(g::text, 5, '0'), 1, 'op_bg_' || g, 'atomic_idempotent', '{}', 'u_bg_' || lpad(g::text, 5, '0'), 'pending', 0, 5, 100, 1000, 60000, 0, 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "ANALYZE \"deact_user\", \"deact_deal\", \"deact_profile_note\", \"deact_storefront\", \"deact_compliance_notice\", \"deact_escrow_hold\", \"_Change_\", \"_Outbox_\", \"_Idempotency_\", \"_ExternalReceipt_\", \"_CausalRoot_\", \"_ExternalProcessAttempt_\"",
      [],
    )

    // Capture real SQL from `place_deal`, `deactivate_user`, and `erase_subject` on high-cardinality tables
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_dyn : &@driver.DatabaseDriver = cap_drv
    let eng_cap = @engine.Engine::new(cap_dyn, plan, max_retries=8)
    let target_u = "u_bg_\{deact_pad5(42)}"
    let peer_u = "u_bg_\{deact_pad5(43)}"

    cap_drv.captured.clear()
    let _ = eng_cap.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_hc_live_1")),
          ("buyer_id", @driver.SqlValue::Text(target_u)),
          ("seller_id", @driver.SqlValue::Text(peer_u)),
          ("amount", deact_dec(3300L)),
        ]),
        caller_id=Some(target_u),
      ),
    )
    let _ = eng_cap.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text(target_u))]),
      ),
    )
    let _ = eng_cap.erase_subject(
      subject_entity="deact_user",
      subject_id=target_u,
      now_ms=6000L,
    )

    let mut explained = 0
    for entry in cap_drv.captured {
      let sql = entry.0
      let params = entry.1
      if sql.has_prefix("SET ") || sql.has_prefix("LOCK TABLE ") {
        continue
      }
      // Skip ephemeral scratch table cleanup (`_DispatchReached_` is transaction-scoped & empty post-tx)
      if sql.contains("\"_DispatchReached_\"") {
        continue
      }
      let ex_rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
      let pbuf = StringBuilder()
      for r in ex_rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
          _ => ()
        }
      }
      let plan_text = pbuf.to_string()
      if plan_text.contains("Seq Scan") {
        fail(
          "Unexpected Seq Scan on 5,000-row table!\nSQL: \{sql}\nPLAN:\n\{plan_text}",
        )
      }
      explained = explained + 1
    }
    assert_true(explained >= 20)

    // Verify Mode C zero-row-pull bidirectional `Check(buyer_id != seller_id)` deactivation
    // (2-unit subset without Mode-D Refuse diamond) uses merged ascending lock + single
    // `SetUpdateWithChange` SQL with `0 Seq Scan` on the 5,000-row table!
    let all_mods = build_deactivation_vertical_modules()
    let mode_c_plan = @plan.compile_modules([all_mods[0], all_mods[1]])
    let mode_c_cap : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let mode_c_dyn : &@driver.DatabaseDriver = mode_c_cap
    let eng_mc = @engine.Engine::new(mode_c_dyn, mode_c_plan, max_retries=8)
    let mc_target = "u_bg_\{deact_pad5(99)}"
    mode_c_cap.captured.clear()
    let _ = eng_mc.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text(mc_target))]),
      ),
    )
    let mut saw_merged_deal_lock = false
    for entry in mode_c_cap.captured {
      let sql = entry.0
      let params = entry.1
      if sql.has_prefix("SET ") ||
        sql.has_prefix("LOCK TABLE ") ||
        sql.contains("\"_DispatchReached_\"") {
        continue
      }
      if sql.contains("FROM \"deact_deal\"") &&
        sql.contains("\"buyer_id\" = ANY") &&
        sql.contains("\"seller_id\" = ANY") &&
        sql.contains("ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE") {
        saw_merged_deal_lock = true
      }
      let ex_rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
      let pbuf = StringBuilder()
      for r in ex_rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
          _ => ()
        }
      }
      let plan_text = pbuf.to_string()
      if plan_text.contains("Seq Scan") {
        fail(
          "Mode-C Seq Scan on 5,000-row table!\nSQL: \{sql}\nPLAN:\n\{plan_text}",
        )
      }
    }
    assert_true(saw_merged_deal_lock)

    // Verify all compiled `erase_subject` SQL statements also have `0 Seq Scan` under
    // PostgreSQL `force_generic_plan` (defending against GIN/index generic-plan regression).
    let erase_ops = eng.compile_erase_subject_sql("deact_user")
    assert_eq(erase_ops.length(), 13)
    let gtx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = gtx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
    for eop in erase_ops {
      let esql = match eop {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..) => sql
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => continue
      }
      let ex_rows = gtx.query("EXPLAIN (COSTS OFF) " + esql, [
        @driver.SqlValue::Text(target_u),
      ])
      let pbuf = StringBuilder()
      for r in ex_rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
          _ => ()
        }
      }
      let plan_text = pbuf.to_string()
      if plan_text.contains("Seq Scan") {
        fail(
          "force_generic_plan Seq Scan on erase_subject!\nSQL: \{esql}\nPLAN:\n\{plan_text}",
        )
      }
    }
    pg.rollback(gtx)
  })
}
