///|
/// Comprehensive host-boundary, allowed-topology end-to-end,
/// rejected dynamic-view dual-entry fail-fast, `Case X1`, `SAVEPOINT`, cross-restart
/// (`tx_id` reset), and deterministic reference-model sweeper test suite for
/// `ScopedSequence` (SQLite & real PostgreSQL).

///|
priv struct R1ResetTxConn {
  synthetic_id : Int64
  inner : &@driver.TransactionConn
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn tx_id(self) {
  self.synthetic_id
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for R1ResetTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// Wraps any real SQLite or PostgreSQL driver with a resettable process-local
/// `tx_id` counter (`1, 2, ...`) to deterministically simulate OS process restarts
/// and multi-replica reconnects where `tx_id()` restarts at `1L`.
priv struct R1ResetTxDriver {
  inner : &@driver.DatabaseDriver
  next_id : Ref[Int64]
  active : Map[Int64, &@driver.TransactionConn]
}

///|
fn R1ResetTxDriver::wrap(inner : &@driver.DatabaseDriver) -> R1ResetTxDriver {
  { inner, next_id: Ref(1L), active: Map([]), }
}

///|
fn R1ResetTxDriver::simulate_process_restart(
  self : R1ResetTxDriver,
) -> Unit raise Error {
  assert_eq(self.active.length(), 0)
  self.next_id.val = 1L
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn begin_transaction(
  self,
  isolation,
) {
  let real_tx = self.inner.begin_transaction(isolation)
  let sid = self.next_id.val
  self.next_id.val = sid + 1L
  self.active.set(sid, real_tx)
  ({ synthetic_id: sid, inner: real_tx, } : &@driver.TransactionConn)
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn commit(self, tx) {
  let sid = tx.tx_id()
  match self.active.get(sid) {
    Some(real_tx) => {
      self.active.remove(sid)
      self.inner.commit(real_tx)
    }
    None =>
      raise @driver.DriverError::TransactionCapability(
        "unknown synthetic tx_id on commit",
      )
  }
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn rollback(self, tx) {
  let sid = tx.tx_id()
  match self.active.get(sid) {
    Some(real_tx) => {
      self.active.remove(sid)
      self.inner.rollback(real_tx)
    }
    None =>
      raise @driver.DriverError::TransactionCapability(
        "unknown synthetic tx_id on rollback",
      )
  }
}

///|
impl @driver.DatabaseDriver for R1ResetTxDriver with fn close(self) {
  self.inner.close()
}

///|
/// Verifies at the SQL storage level that `_RealDictionary_` contains ONLY
/// counter keys of the one key format for `ScopedSequence`, at least one, and ZERO legacy `__axiom_seq_pa__:` / `__axiom_seq_alloc__:` coordination keys.
async fn r1_assert_clean_seq_dict_keys(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let rows = driver.query(
    "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
    [],
  )
  let mut counters = 0
  for row in rows {
    match row.get_at(0) {
      Some(@driver.SqlValue::Text(k)) => {
        if k.has_prefix("__axiom_seq_pa__:") ||
          k.has_prefix("__axiom_seq_alloc__:") {
          fail(
            "forbidden legacy ScopedSequence coordination key in _RealDictionary_: " +
            k,
          )
        }
        if k.has_prefix("__axiom_seq") {
          fail("unexpected ScopedSequence key in _RealDictionary_: " + k)
        }
        if @storage.decode_internal_state_key(k)
          is Some((_, SequenceCounter(..))) {
          counters = counters + 1
        }
      }
      _ => ()
    }
  }
  assert_true(counters > 0)
}

///|
fn r1_assert_computation_failed_not_unsupported(
  err : @runtime.RuntimeError,
  expected_id : String,
  context : String,
) -> Unit raise Error {
  match err {
    @runtime.RuntimeError::ComputationFailed(computation~, message~) => {
      assert_eq(computation, expected_id)
      if !message.contains("ScopedSequence") || !message.contains("match_exp") {
        fail(
          context +
          ": ComputationFailed message missing ScopedSequence/match_exp guidance: " +
          message,
        )
      }
    }
    @runtime.RuntimeError::Unsupported(msg) =>
      fail(context + ": MUST NOT raise RuntimeError::Unsupported, got: " + msg)
    _ =>
      fail(
        context +
        ": expected RuntimeError::ComputationFailed, got a different RuntimeError variant",
      )
  }
}

///|
fn r1_tenant_seq_spec(
  name : String,
  allow_manual_value~ : Bool = false,
  match_exp~ : @core.BoolExp? = None,
  initial_value~ : Int64 = 1L,
  step~ : Int64 = 1L,
  initialize_from~ : @core.ScopedSequenceInitializer? = None,
) -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(
    name~,
    scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="tenant",
        scalar_type=@core.ScalarType::String,
        path="tenant",
      ),
    ],
    initial_value~,
    step~,
    allow_manual_value~,
    match_exp~,
    initialize_from~,
  )
}

///|
fn r1_source_seq_spec(
  name : String,
  allow_manual_value~ : Bool = false,
  match_exp~ : @core.BoolExp? = None,
) -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(
    name~,
    scope=[
      @core.ScopedSequenceScopeItem::RefScope(
        name="src",
        base_entity="R1Owner",
        path="source",
      ),
    ],
    initial_value=1L,
    step=1L,
    allow_manual_value~,
    match_exp~,
  )
}

///|
/// Part 1: End-to-end verification of ALL ALLOWED `ScopedSequence` host topologies:
/// 1. Ordinary physical `Entity` (`R1OrdItem`) — `setup()`/`initialize_all`, runtime `create_fact`,
///    `match_exp`, `initialize_from`, dual-path `allow_manual_value=false/true` (incl. same-batch
///    `create(manual)+update(Null)` and `create(manual)+delete`), `Case X1` single-`Action`
///    `delete_fact` + same-ID `create_fact`, `SAVEPOINT` commit/rollback, simulated process restart
///    (`tx_id` reset to `1L`)
/// 2. Ordinary physical `JoinTable` `Relation` (`R1OrdLink`) — `setup()`, runtime `create_relation`,
///    `RefScope`, `match_exp`, dual-path `allow_manual_value`, `Case X1`, `SAVEPOINT`
/// 3. `Transform`-derived `Entity` (`R1TfEnt`) & `Transform`-derived `Relation` (`R1TfRel`)
/// 4. `MergedEntity` concrete input inside a MIXED merge group (`R1MixConA` on synthetic base
///    `__R1OuterMix_base` alongside filtered sibling `R1FiltMixC`)
/// 5. Nested pure concrete `MergedEntity` (`R1PureMid = MergedEntity([R1MixConA, R1MixConB])`)
///    nested inside that SAME mixed outer merge group `R1OuterMix`
/// 6. Top-level pure concrete `MergedEntity` (`R1TopPureAll = MergedEntity([R1PureW, R1PureA])`)
/// 7. `MergedRelation` concrete input inside a MIXED merge relation group (`R1MixRelA` on
///    synthetic base `__R1OuterMixRel_base` alongside filtered sibling `R1FiltMixRelC`)
/// 8. Nested pure concrete `MergedRelation` (`R1PureMidRel = MergedRelation([R1MixRelA, R1MixRelB])`)
///    nested inside `R1OuterMixRel`
/// 9. Top-level pure concrete `MergedRelation` (`R1TopPureRel = MergedRelation([R1PureRelX, R1PureRelY])`)
async fn verify_r1_allowed_host_topologies(
  raw_driver : &@driver.DatabaseDriver,
  reconnect_pg_url : String?,
) -> Unit {
  let reset_drv = R1ResetTxDriver::wrap(raw_driver)
  let driver : &@driver.DatabaseDriver = reset_drv

  let owner = @core.Entity::new("R1Owner", properties=[
    @core.Property::string("code"),
  ])
  let target = @core.Entity::new("R1Target", properties=[
    @core.Property::string("label"),
  ])
  let legacy_seed = @core.Entity::new("R1LegacySeed", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("old_no"),
  ])

  // 1. Ordinary physical Entity with strict + manual-allowed + match_exp + initialize_from
  let ord_item = @core.Entity::new("R1OrdItem", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("eligible"),
    @core.Property::int(
      "seq_strict",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec(
            "r1_ord_strict",
            allow_manual_value=false,
            match_exp=Some(
              @core.BoolExp::atom(
                "eligible",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
            initial_value=10L,
            step=2L,
            initialize_from=Some({
              record_name: "R1LegacySeed",
              value_path: "old_no",
              scope_paths: [("tenant", "tenant")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "seq_manual",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec("r1_ord_manual", allow_manual_value=true),
        ),
      ),
    ),
  ])

  // 2. Ordinary physical JoinTable Relation
  let ord_link = @core.Relation::new(
    name=Some("R1OrdLink"),
    source="R1Owner",
    source_property="ord_targets",
    target="R1Target",
    target_property="ord_owners",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::int(
        "link_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec(
              "r1_ord_link_seq",
              allow_manual_value=false,
              match_exp=Some(
                @core.BoolExp::atom(
                  "active",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
      ),
      @core.Property::int(
        "link_manual_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec(
              "r1_ord_link_manual_seq",
              allow_manual_value=true,
            ),
          ),
        ),
      ),
    ],
  )

  // 3. Transform-derived Entity & Transform-derived Relation
  let tf_ent = @core.Entity::new(
    "R1TfEnt",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string("src_id"),
      @core.Property::int(
        "tf_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("r1_tf_ent_seq"),
          ),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "on_ord_create",
            "R1OrdItem",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
        callback_name: "r1_emit_tf_ent",
        async_config: None,
      }),
    ),
  )
  let tf_rel = @core.Relation::new(
    name=Some("R1TfRel"),
    source="R1Owner",
    source_property="tf_targets",
    target="R1Target",
    target_property="tf_owners",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "tf_rel_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec("r1_tf_rel_seq"),
          ),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "on_ord_link_create",
            "R1OrdLink",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
        callback_name: "r1_emit_tf_rel",
        async_config: None,
      }),
    ),
  )

  // 4 & 5. Mixed MergedEntity group (`__R1OuterMix_base`):
  //   - concrete input `R1MixConA` carries its OWN ScopedSequence
  //   - concrete input `R1MixConB`
  //   - nested pure concrete `R1PureMid = MergedEntity([R1MixConA, R1MixConB])` carries ScopedSequence!
  //   - concrete input `R1MixConC` + filtered sibling `R1FiltMixC` (NOT hosting ScopedSequence)
  //   - outer mixed `R1OuterMix = MergedEntity([R1PureMid, R1FiltMixC])` (NOT hosting ScopedSequence)
  let mix_con_a = @core.Entity::new("R1MixConA", properties=[
    @core.Property::string("tenant"),
    @core.Property::int(
      "con_a_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec("r1_mix_con_a_seq", allow_manual_value=false),
        ),
      ),
    ),
    @core.Property::int(
      "con_a_manual_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec("r1_mix_con_a_manual", allow_manual_value=true),
        ),
      ),
    ),
  ])
  let mix_con_b = @core.Entity::new("R1MixConB", properties=[
    @core.Property::string("tenant"),
  ])
  let mix_con_c = @core.Entity::new("R1MixConC", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("flag"),
  ])
  let filt_mix_c = @core.Entity::filtered(
    "R1FiltMixC",
    base_entity="R1MixConC",
    match_exp=@core.BoolExp::atom(
      "flag",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let pure_mid = @core.Entity::merged(
    "R1PureMid",
    input_entities=["R1MixConA", "R1MixConB"],
    common_properties=[
      @core.Property::int(
        "mid_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("r1_pure_mid_seq", allow_manual_value=false),
          ),
        ),
      ),
      @core.Property::int(
        "mid_manual_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("r1_pure_mid_manual", allow_manual_value=true),
          ),
        ),
      ),
    ],
  )
  let outer_mix = @core.Entity::merged("R1OuterMix", input_entities=[
    "R1PureMid", "R1FiltMixC",
  ])

  // 6. Top-level pure concrete MergedEntity (`R1TopPureAll`)
  let pure_w = @core.Entity::new("R1PureW", properties=[
    @core.Property::string("tenant"),
  ])
  let pure_a = @core.Entity::new("R1PureA", properties=[
    @core.Property::string("tenant"),
  ])
  let top_pure_all = @core.Entity::merged(
    "R1TopPureAll",
    input_entities=["R1PureW", "R1PureA"],
    common_properties=[
      @core.Property::int(
        "top_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("r1_top_pure_seq", allow_manual_value=false),
          ),
        ),
      ),
      @core.Property::int(
        "top_manual_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("r1_top_pure_manual", allow_manual_value=true),
          ),
        ),
      ),
    ],
  )

  // 7 & 8. Mixed MergedRelation group (`__R1OuterMixRel_base`):
  //   - concrete input `R1MixRelA` carries its OWN ScopedSequence
  //   - concrete input `R1MixRelB`
  //   - nested pure concrete `R1PureMidRel = MergedRelation([R1MixRelA, R1MixRelB])` carries ScopedSequence!
  //   - concrete input `R1MixRelC` + filtered sibling `R1FiltMixRelC`
  //   - outer mixed `R1OuterMixRel = MergedRelation([R1PureMidRel, R1FiltMixRelC])`
  let mix_rel_a = @core.Relation::new(
    name=Some("R1MixRelA"),
    source="R1Owner",
    source_property="mix_rel_a_t",
    target="R1Target",
    target_property="mix_rel_a_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "rel_a_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec("r1_mix_rel_a_seq", allow_manual_value=false),
          ),
        ),
      ),
    ],
  )
  let mix_rel_b = @core.Relation::new(
    name=Some("R1MixRelB"),
    source="R1Owner",
    source_property="mix_rel_b_t",
    target="R1Target",
    target_property="mix_rel_b_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("note", nullable=true)],
  )
  let mix_rel_c = @core.Relation::new(
    name=Some("R1MixRelC"),
    source="R1Owner",
    source_property="mix_rel_c_t",
    target="R1Target",
    target_property="mix_rel_c_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::boolean("flag")],
  )
  let filt_mix_rel_c = @core.Relation::filtered(
    name="R1FiltMixRelC",
    base_relation="R1MixRelC",
    source="R1Owner",
    source_property="filt_mix_rel_c_t",
    target="R1Target",
    target_property="filt_mix_rel_c_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "flag",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let pure_mid_rel = @core.Relation::merged(
    name="R1PureMidRel",
    source="R1Owner",
    source_property="pure_mid_rel_t",
    target="R1Target",
    target_property="pure_mid_rel_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["R1MixRelA", "R1MixRelB"],
    common_properties=[
      @core.Property::int(
        "mid_rel_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec("r1_pure_mid_rel_seq", allow_manual_value=false),
          ),
        ),
      ),
      @core.Property::int(
        "mid_rel_manual",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec(
              "r1_pure_mid_rel_manual",
              allow_manual_value=true,
            ),
          ),
        ),
      ),
    ],
  )
  let outer_mix_rel = @core.Relation::merged(
    name="R1OuterMixRel",
    source="R1Owner",
    source_property="outer_mix_rel_t",
    target="R1Target",
    target_property="outer_mix_rel_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["R1PureMidRel", "R1FiltMixRelC"],
  )

  // 9. Top-level pure concrete MergedRelation (`R1TopPureRel`)
  let pure_rel_x = @core.Relation::new(
    name=Some("R1PureRelX"),
    source="R1Owner",
    source_property="pure_rel_x_t",
    target="R1Target",
    target_property="pure_rel_x_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tag", nullable=true)],
  )
  let pure_rel_y = @core.Relation::new(
    name=Some("R1PureRelY"),
    source="R1Owner",
    source_property="pure_rel_y_t",
    target="R1Target",
    target_property="pure_rel_y_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tag", nullable=true)],
  )
  let top_pure_rel = @core.Relation::merged(
    name="R1TopPureRel",
    source="R1Owner",
    source_property="top_pure_rel_t",
    target="R1Target",
    target_property="top_pure_rel_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["R1PureRelX", "R1PureRelY"],
    common_properties=[
      @core.Property::int(
        "top_rel_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_source_seq_spec("r1_top_pure_rel_seq", allow_manual_value=false),
          ),
        ),
      ),
    ],
  )

  // Interaction for `Case X1`: single-Action delete_fact + same-ID create_fact
  let replace_same_id_ix = @core.Interaction::new(
    name="R1ReplaceSameId",
    action=@core.Action::new("r1_replace_same_id"),
  )
  let replace_rel_ix = @core.Interaction::new(
    name="R1ReplaceLink",
    action=@core.Action::new("r1_replace_link"),
  )

  let schema = @core.Schema::new(
    entities=[
      owner, target, legacy_seed, ord_item, tf_ent, mix_con_a, mix_con_b, mix_con_c,
      filt_mix_c, pure_mid, outer_mix, pure_w, pure_a, top_pure_all,
    ],
    relations=[
      ord_link, tf_rel, mix_rel_a, mix_rel_b, mix_rel_c, filt_mix_rel_c, pure_mid_rel,
      outer_mix_rel, pure_rel_x, pure_rel_y, top_pure_rel,
    ],
    interactions=[replace_same_id_ix, replace_rel_ix],
  )

  let build_callbacks = fn() -> @computations.ComputationCallbacks {
    let cb = @computations.ComputationCallbacks::new()
    cb.register_transform_event("r1_emit_tf_ent", fn(_ctx, ev) {
      match ev.record {
        Some(rec) =>
          match (rec.get("eligible"), rec.get("tenant")) {
            (Some(@driver.SqlValue::Bool(true)), Some(@driver.SqlValue::Text(t))
            ) =>
              [
                @computations.TransformRowOutput::entity(
                  Map([
                    ("tenant", @driver.SqlValue::Text(t)),
                    ("src_id", @driver.SqlValue::Text(ev.record_id)),
                  ]),
                ),
              ]
            _ => []
          }
        None => []
      }
    })
    cb.register_transform_event("r1_emit_tf_rel", fn(_ctx, ev) {
      match ev.record {
        Some(rec) =>
          match
            (rec.get("active"), rec.get("source_id"), rec.get("target_id")) {
            (
              Some(@driver.SqlValue::Bool(true)),
              Some(@driver.SqlValue::Text(sid)),
              Some(@driver.SqlValue::Text(tid)),
            ) =>
              [
                @computations.TransformRowOutput::relation(
                  source_id=sid,
                  target_id=tid,
                ),
              ]
            _ => []
          }
        None => []
      }
    })
    cb
  }

  let register_actions = fn(ctrl : @runtime.Controller) -> Unit raise {
    ctrl.register_action("R1ReplaceSameId", async fn(act, ctx) {
      let ent = match ctx.payload.get("entity") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing entity")
      }
      let rid = match ctx.payload.get("id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing id")
      }
      let tenant = match ctx.payload.get("tenant") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing tenant")
      }
      let _ = act.delete_fact(
        ent,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      let fields : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(rid)),
        ("tenant", @driver.SqlValue::Text(tenant)),
      ])
      if ent == "R1OrdItem" {
        fields.set("eligible", @driver.SqlValue::Bool(true))
      }
      let _ = act.create_fact(ent, fields)
    })
    ctrl.register_action("R1ReplaceLink", async fn(act, ctx) {
      let sid = match ctx.payload.get("source_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing source_id")
      }
      let tid = match ctx.payload.get("target_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("missing target_id")
      }
      let _ = act.delete_relation("R1OrdLink", sid, tid)
      let _ = act.create_relation(
        "R1OrdLink",
        sid,
        tid,
        properties=Map([("active", @driver.SqlValue::Bool(true))]),
      )
    })
  }

  // Pre-populate rows BEFORE `Controller::setup()` to verify `initialize_all` on ALL allowed hosts!
  let raw_storage = @storage.ERStorage::new(schema, driver.dialect())
  raw_storage.setup(driver)
  let init_evs : Array[@storage.RecordMutationEvent] = []
  let o1 = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1Owner",
    Map([("code", @driver.SqlValue::Text("O1"))]),
    init_evs,
  )
  let o1_id = o1.id().unwrap()
  let t1 = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1Target",
    Map([("label", @driver.SqlValue::Text("T1"))]),
    init_evs,
  )
  let t1_id = t1.id().unwrap()
  let t2 = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1Target",
    Map([("label", @driver.SqlValue::Text("T2"))]),
    init_evs,
  )
  let t2_id = t2.id().unwrap()
  let t3 = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1Target",
    Map([("label", @driver.SqlValue::Text("T3"))]),
    init_evs,
  )
  let t3_id = t3.id().unwrap()
  let _ = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1LegacySeed",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("old_no", @driver.SqlValue::Int(20L)),
    ]),
    init_evs,
  )
  let pre_ord = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1OrdItem",
    Map([
      ("id", @driver.SqlValue::Text("pre_ord_1")),
      ("tenant", @driver.SqlValue::Text("acme")),
      ("eligible", @driver.SqlValue::Bool(true)),
    ]),
    init_evs,
  )
  let pre_mix_a = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1MixConA",
    Map([
      ("id", @driver.SqlValue::Text("pre_mix_a_1")),
      ("tenant", @driver.SqlValue::Text("m")),
    ]),
    init_evs,
  )
  let pre_pure_w = raw_storage.create(
    @kernel.Cap::mint(),
    driver,
    "R1PureW",
    Map([
      ("id", @driver.SqlValue::Text("pre_pw_1")),
      ("tenant", @driver.SqlValue::Text("p")),
    ]),
    init_evs,
  )
  let pre_ord_link = raw_storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "R1OrdLink",
    o1_id,
    t1_id,
    init_evs,
    properties=Map([("active", @driver.SqlValue::Bool(true))]),
  )
  let pre_mix_rel_a = raw_storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "R1MixRelA",
    o1_id,
    t1_id,
    init_evs,
  )
  let pre_pure_rel_x = raw_storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "R1PureRelX",
    o1_id,
    t1_id,
    init_evs,
  )

  // Verify strict resolution succeeds with ZERO Unsupported across all 9 allowed host types
  let reg1 = @computations.builtin_computation_registry(
    callbacks=Some(build_callbacks()),
  )
  let resolved_handles = reg1.resolve_schema_handles(schema)
  assert_true(resolved_handles.length() >= 12)

  // Process 1: `Controller::setup()` initializes all pre-populated rows (tx_id starts at 1L)
  reset_drv.simulate_process_restart()
  let ctrl1 = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=reg1,
  )
  register_actions(ctrl1)
  ctrl1.setup()

  // Verify `setup()` / `initialize_all` allocations
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre_ord.id().unwrap())),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(22L)), // seeded from legacy 20 + step 2
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre_ord.id().unwrap())),
    )
    .unwrap()
    .get("seq_manual"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let got_pre_mix_a = ctrl1
    .find_one(
      "R1MixConA",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(pre_mix_a.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(got_pre_mix_a.get("con_a_seq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(pre_mix_a.id().unwrap()),
      ),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(pre_pure_w.id().unwrap()),
      ),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1OrdLink",
      source_id=Some(o1_id),
      target_id=Some(t1_id),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1MixRelA",
      source_id=Some(o1_id),
      target_id=Some(t1_id),
    )[0].get("rel_a_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1PureMidRel",
      source_id=Some(o1_id),
      target_id=Some(t1_id),
    )[0].get("mid_rel_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1TopPureRel",
      source_id=Some(o1_id),
      target_id=Some(t1_id),
    )[0].get("top_rel_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = (pre_ord_link, pre_mix_rel_a, pre_pure_rel_x)
  r1_assert_clean_seq_dict_keys(driver)

  // Runtime creates across all 9 allowed host types
  // (a) Ordinary Entity + match_exp skip (does NOT burn counter) + Transform-derived Entity
  let ord_skip = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1OrdItem",
      Map([
        ("tenant", @driver.SqlValue::Text("acme")),
        ("eligible", @driver.SqlValue::Bool(false)),
      ]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ord_skip.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Null),
  )
  let ord2 = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1OrdItem",
      Map([
        ("id", @driver.SqlValue::Text("ord_2")),
        ("tenant", @driver.SqlValue::Text("acme")),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord2.id().unwrap())),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(24L)),
  )
  // Transform-derived Entity `R1TfEnt` got its own ScopedSequence = 1L
  let tf_ents = ctrl1.find_records(
    "R1TfEnt",
    match_exp=@storage.MatchExp::Eq("src_id", @driver.SqlValue::Text("ord_2")),
  )
  assert_eq(tf_ents.length(), 1)
  assert_eq(tf_ents[0].get("tf_seq"), Some(@driver.SqlValue::Int(1L)))

  // (b) Ordinary JoinTable Relation + Transform-derived Relation
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "R1OrdLink",
      o1_id,
      t2_id,
      properties=Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    ctrl1.find_relations(
      "R1OrdLink",
      source_id=Some(o1_id),
      target_id=Some(t2_id),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Null),
  )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "R1OrdLink",
      o1_id,
      t3_id,
      properties=Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    ctrl1.find_relations(
      "R1OrdLink",
      source_id=Some(o1_id),
      target_id=Some(t3_id),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let tf_rels = ctrl1.find_relations(
    "R1TfRel",
    source_id=Some(o1_id),
    target_id=Some(t3_id),
  )
  assert_eq(tf_rels.length(), 1)
  assert_eq(tf_rels[0].get("tf_rel_seq"), Some(@driver.SqlValue::Int(1L)))

  // (c) Concrete input of mixed MergedEntity + nested pure MergedEntity (`R1PureMid`)
  //     + non-member sibling `R1MixConC` must NOT increment `R1PureMid` or `R1MixConA`!
  let mix_b1 = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1MixConB",
      Map([
        ("id", @driver.SqlValue::Text("mix_b_1")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mix_b1.id().unwrap())),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1MixConC",
      Map([
        ("tenant", @driver.SqlValue::Text("m")),
        ("flag", @driver.SqlValue::Bool(true)),
      ]),
    )
  let mix_a2 = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1MixConA",
      Map([
        ("id", @driver.SqlValue::Text("mix_a_2")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1MixConA",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mix_a2.id().unwrap())),
    )
    .unwrap()
    .get("con_a_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mix_a2.id().unwrap())),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // (d) Top-level pure MergedEntity (`R1TopPureAll`)
  let pure_a1 = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1PureA",
      Map([
        ("id", @driver.SqlValue::Text("pa_1")),
        ("tenant", @driver.SqlValue::Text("p")),
      ]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pure_a1.id().unwrap())),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // (e) Mixed MergedRelation concrete input + nested pure MergedRelation + top-level pure MergedRelation
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("R1MixRelB", o1_id, t2_id)
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "R1MixRelC",
      o1_id,
      t2_id,
      properties=Map([("flag", @driver.SqlValue::Bool(true))]),
    )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("R1MixRelA", o1_id, t3_id)
  assert_eq(
    ctrl1.find_relations(
      "R1MixRelA",
      source_id=Some(o1_id),
      target_id=Some(t3_id),
    )[0].get("rel_a_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1PureMidRel",
      source_id=Some(o1_id),
      target_id=Some(t2_id),
    )[0].get("mid_rel_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl1.find_relations(
      "R1PureMidRel",
      source_id=Some(o1_id),
      target_id=Some(t3_id),
    )[0].get("mid_rel_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("R1PureRelY", o1_id, t2_id)
  assert_eq(
    ctrl1.find_relations(
      "R1TopPureRel",
      source_id=Some(o1_id),
      target_id=Some(t2_id),
    )[0].get("top_rel_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // (f) DerivedFieldGuard blocks manual writes on Controller across ordinary, concrete input,
  //     nested pure MergedEntity (`R1PureMid`), top-level pure MergedEntity (`R1TopPureAll`),
  //     and pure MergedRelation (`R1PureMidRel`, `R1TopPureRel`)!
  let assert_guard_blocks = async fn(
    work : async () -> Unit raise Error,
    label : String,
  ) {
    let blocked = try {
      work()
      false
    } catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(..) => true
      _ => false
    }
    if !blocked {
      fail("DerivedFieldGuard failed to block manual write on " + label)
    }
  }
  assert_guard_blocks(
    async fn() {
      let _ = ctrl1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "R1MixConA",
          Map([
            ("tenant", @driver.SqlValue::Text("m")),
            ("mid_seq", @driver.SqlValue::Int(999L)),
          ]),
        )
    },
    "R1MixConA.mid_seq (from nested R1PureMid)",
  )
  assert_guard_blocks(
    async fn() {
      let _ = ctrl1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "R1PureW",
          Map([
            ("tenant", @driver.SqlValue::Text("p")),
            ("top_seq", @driver.SqlValue::Int(999L)),
          ]),
        )
    },
    "R1PureW.top_seq (from R1TopPureAll)",
  )
  assert_guard_blocks(
    async fn() {
      let _ = ctrl1
        .test_writer(@test_support.TestCap::mint())
        .create_relation(
          "R1MixRelB",
          o1_id,
          t3_id,
          properties=Map([("mid_rel_seq", @driver.SqlValue::Int(999L))]),
        )
    },
    "R1MixRelB.mid_rel_seq (from nested R1PureMidRel)",
  )
  assert_guard_blocks(
    async fn() {
      let _ = ctrl1
        .test_writer(@test_support.TestCap::mint())
        .create_relation(
          "R1PureRelX",
          o1_id,
          t3_id,
          properties=Map([("top_rel_seq", @driver.SqlValue::Int(999L))]),
        )
    },
    "R1PureRelX.top_rel_seq (from R1TopPureRel)",
  )

  // (g) `Case X1`: Single-Action `delete_fact` + same-ID `create_fact` on ALL entity host families
  //     (Ordinary `R1OrdItem`, concrete mixed input `R1MixConA` [also hits nested `R1PureMid`!],
  //      and top-level pure merged `R1PureW` -> `R1TopPureAll`) + `R1OrdLink` relation!
  let r_x1_ord = ctrl1.dispatch(
    "R1ReplaceSameId",
    @runtime.InteractionContext::new(
      payload=Map([
        ("entity", @driver.SqlValue::Text("R1OrdItem")),
        ("id", @driver.SqlValue::Text("ord_2")),
        ("tenant", @driver.SqlValue::Text("acme")),
      ]),
    ),
  )
  assert_eq(r_x1_ord.error, None)
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ord_2")),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(26L)),
  )
  // Follow-up update after Case X1 MUST succeed and preserve seq_strict=26L
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ord_2")),
      Map([("eligible", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ord_2")),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(26L)),
  )

  let r_x1_mix = ctrl1.dispatch(
    "R1ReplaceSameId",
    @runtime.InteractionContext::new(
      payload=Map([
        ("entity", @driver.SqlValue::Text("R1MixConA")),
        ("id", @driver.SqlValue::Text("mix_a_2")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
    ),
  )
  assert_eq(r_x1_mix.error, None)
  assert_eq(
    ctrl1
    .find_one(
      "R1MixConA",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mix_a_2")),
    )
    .unwrap()
    .get("con_a_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mix_a_2")),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(4L)),
  )

  let r_x1_top = ctrl1.dispatch(
    "R1ReplaceSameId",
    @runtime.InteractionContext::new(
      payload=Map([
        ("entity", @driver.SqlValue::Text("R1PureW")),
        ("id", @driver.SqlValue::Text("pre_pw_1")),
        ("tenant", @driver.SqlValue::Text("p")),
      ]),
    ),
  )
  assert_eq(r_x1_top.error, None)
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pre_pw_1")),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )

  let r_x1_rel = ctrl1.dispatch(
    "R1ReplaceLink",
    @runtime.InteractionContext::new(
      payload=Map([
        ("source_id", @driver.SqlValue::Text(o1_id)),
        ("target_id", @driver.SqlValue::Text(t2_id)),
      ]),
    ),
  )
  assert_eq(r_x1_rel.error, None)
  assert_eq(
    ctrl1.find_relations(
      "R1OrdLink",
      source_id=Some(o1_id),
      target_id=Some(t2_id),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  // `R1OrdLink(o1, t2)` recreated with active=true also triggers Transform-derived `R1TfRel(o1, t2)` -> tf_rel_seq=2L!
  assert_eq(
    ctrl1.find_relations(
      "R1TfRel",
      source_id=Some(o1_id),
      target_id=Some(t2_id),
    )[0].get("tf_rel_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // (h) `ERStorage` + `Scheduler::propagate` Phase B dual-path `allow_manual_value` verification
  //     across Ordinary Entity, concrete mixed input, nested pure MergedEntity (`R1PureMid`),
  //     top-level pure MergedEntity (`R1TopPureAll`), and nested pure MergedRelation (`R1PureMidRel`)!
  let sched = @runtime.Scheduler::new_with_schema(
    @kernel.Cap::mint(),
    reg1.resolve_schema_handles(schema),
    schema,
  )
  let storage = ctrl1.storage(@kernel.Cap::mint())
  let no_hooks : Array[&@runtime.RuntimeHook] = []

  // h1: allow_manual_value=false rejects manual value & rolls back (even if same-batch update sets Null!)
  let rejected_strict_ord = try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "R1OrdItem",
        Map([
          ("id", @driver.SqlValue::Text("man_bad_ord")),
          ("tenant", @driver.SqlValue::Text("acme")),
          ("eligible", @driver.SqlValue::Bool(true)),
          ("seq_strict", @driver.SqlValue::Int(777L)),
        ]),
        evs,
      )
      // Even wiping seq_strict to Null in the same batch MUST NOT bypass Phase B check on Create snapshot!
      let _ = storage.update_in_tx(
        @kernel.Cap::mint(),
        tx,
        "R1OrdItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("man_bad_ord")),
        Map([("seq_strict", @driver.SqlValue::Null)]),
        evs,
      )
      sched.propagate(@kernel.Cap::mint(), storage, tx, 200L, evs, no_hooks)
    })
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(rejected_strict_ord)

  // h2: allow_manual_value=false rejects manual value on nested `R1PureMid` and `R1TopPureAll` and `R1PureMidRel`
  let rejected_mid_strict = try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "R1MixConB",
        Map([
          ("tenant", @driver.SqlValue::Text("m")),
          ("mid_seq", @driver.SqlValue::Int(888L)),
        ]),
        evs,
      )
      sched.propagate(@kernel.Cap::mint(), storage, tx, 200L, evs, no_hooks)
    })
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(rejected_mid_strict)

  let rejected_top_strict = try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "R1PureA",
        Map([
          ("tenant", @driver.SqlValue::Text("p")),
          ("top_seq", @driver.SqlValue::Int(888L)),
        ]),
        evs,
      )
      sched.propagate(@kernel.Cap::mint(), storage, tx, 200L, evs, no_hooks)
    })
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(rejected_top_strict)

  let rejected_mid_rel_strict = try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        "R1MixRelB",
        o1_id,
        t3_id,
        evs,
        properties=Map([("mid_rel_seq", @driver.SqlValue::Int(888L))]),
      )
      sched.propagate(@kernel.Cap::mint(), storage, tx, 200L, evs, no_hooks)
    })
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(rejected_mid_rel_strict)

  // h3: allow_manual_value=true preserves valid finite numeric manual value
  //     on `R1PureMid.mid_manual_seq`, `R1TopPureAll.top_manual_seq`, and `R1PureMidRel.mid_rel_manual`!
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1MixConB",
      Map([
        ("id", @driver.SqlValue::Text("mid_man_ok")),
        ("tenant", @driver.SqlValue::Text("m")),
        ("mid_manual_seq", @driver.SqlValue::Int(500L)),
      ]),
      evs,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1PureA",
      Map([
        ("id", @driver.SqlValue::Text("top_man_ok")),
        ("tenant", @driver.SqlValue::Text("p")),
        ("top_manual_seq", @driver.SqlValue::Int(600L)),
      ]),
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1MixRelB",
      o1_id,
      t3_id,
      evs,
      properties=Map([("mid_rel_manual", @driver.SqlValue::Int(700L))]),
    )
    sched.propagate(@kernel.Cap::mint(), storage, tx, 200L, evs, no_hooks)
  })
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mid_man_ok")),
    )
    .unwrap()
    .get("mid_manual_seq"),
    Some(@driver.SqlValue::Int(500L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mid_man_ok")),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("top_man_ok")),
    )
    .unwrap()
    .get("top_manual_seq"),
    Some(@driver.SqlValue::Int(600L)),
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("top_man_ok")),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl1
    .find_relations(
      "R1PureMidRel",
      source_id=Some(o1_id),
      target_id=Some(t3_id),
    )
    .length(),
    2,
  )

  // (i) `SAVEPOINT` commit & rollback inside single transaction across Ordinary, `R1PureMid`,
  //     `R1TopPureAll`, and `R1PureMidRel`: rolled-back savepoint MUST NOT burn sequence counters!
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    tx.savepoint("sp_abort")
    let evs_abort : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1OrdItem",
      Map([
        ("id", @driver.SqlValue::Text("sp_ord_abort")),
        ("tenant", @driver.SqlValue::Text("acme")),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
      evs_abort,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1MixConA",
      Map([
        ("id", @driver.SqlValue::Text("sp_mix_abort")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
      evs_abort,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1PureW",
      Map([
        ("id", @driver.SqlValue::Text("sp_top_abort")),
        ("tenant", @driver.SqlValue::Text("p")),
      ]),
      evs_abort,
    )
    sched.propagate(@kernel.Cap::mint(), storage, tx, 210L, evs_abort, no_hooks)
    // Rollback the savepoint: counters must revert!
    tx.rollback_to_savepoint("sp_abort")
    tx.release_savepoint("sp_abort")

    tx.savepoint("sp_commit")
    let evs_ok : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1OrdItem",
      Map([
        ("id", @driver.SqlValue::Text("sp_ord_ok")),
        ("tenant", @driver.SqlValue::Text("acme")),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
      evs_ok,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1MixConA",
      Map([
        ("id", @driver.SqlValue::Text("sp_mix_ok")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
      evs_ok,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "R1PureW",
      Map([
        ("id", @driver.SqlValue::Text("sp_top_ok")),
        ("tenant", @driver.SqlValue::Text("p")),
      ]),
      evs_ok,
    )
    sched.propagate(@kernel.Cap::mint(), storage, tx, 210L, evs_ok, no_hooks)
    tx.release_savepoint("sp_commit")
  })
  assert_eq(
    ctrl1
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_ord_ok")),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(28L)), // 26 + 2 (sp_ord_abort did NOT burn 28!)
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1MixConA",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_mix_ok")),
    )
    .unwrap()
    .get("con_a_seq"),
    Some(@driver.SqlValue::Int(4L)), // 3 + 1
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_mix_ok")),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(6L)), // 5 + 1
  )
  assert_eq(
    ctrl1
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_top_ok")),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(5L)), // 4 + 1
  )

  // (j) Simulated OS process restart (`tx_id` reset back to `1L`) + real separate PG connection
  //     reconnect when running on PostgreSQL! Verifies idempotent `setup()` + monotonic continuation
  //     + `Case X1` + ZERO legacy `__axiom_seq_pa__` / `__axiom_seq_alloc__` keys!
  reset_drv.simulate_process_restart()
  let mut pg_reconn_opt : @driver.PostgresDriver? = None
  let driver2 : &@driver.DatabaseDriver = match reconnect_pg_url {
    Some(url) => {
      let pg2 = @driver.PostgresDriver::open(url, max_connections=4)
      pg_reconn_opt = Some(pg2)
      let reset2 = R1ResetTxDriver::wrap((pg2 : &@driver.DatabaseDriver))
      (reset2 : &@driver.DatabaseDriver)
    }
    None => driver
  }
  let ctrl2 = @computations.new_controller(
    schema,
    driver2,
    callbacks=Some(build_callbacks()),
  )
  register_actions(ctrl2)
  ctrl2.setup()

  let post_ord = ctrl2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1OrdItem",
      Map([
        ("id", @driver.SqlValue::Text("post_restart_ord")),
        ("tenant", @driver.SqlValue::Text("acme")),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_eq(
    ctrl2
    .find_one(
      "R1OrdItem",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(post_ord.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq_strict"),
    Some(@driver.SqlValue::Int(30L)),
  )
  let post_mix = ctrl2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1MixConA",
      Map([
        ("id", @driver.SqlValue::Text("post_restart_mix")),
        ("tenant", @driver.SqlValue::Text("m")),
      ]),
    )
  assert_eq(
    ctrl2
    .find_one(
      "R1MixConA",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(post_mix.id().unwrap()),
      ),
    )
    .unwrap()
    .get("con_a_seq"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_eq(
    ctrl2
    .find_one(
      "R1PureMid",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(post_mix.id().unwrap()),
      ),
    )
    .unwrap()
    .get("mid_seq"),
    Some(@driver.SqlValue::Int(7L)),
  )
  let post_top = ctrl2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "R1PureA",
      Map([
        ("id", @driver.SqlValue::Text("post_restart_top")),
        ("tenant", @driver.SqlValue::Text("p")),
      ]),
    )
  assert_eq(
    ctrl2
    .find_one(
      "R1TopPureAll",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(post_top.id().unwrap()),
      ),
    )
    .unwrap()
    .get("top_seq"),
    Some(@driver.SqlValue::Int(6L)),
  )
  r1_assert_clean_seq_dict_keys(driver2)
  match pg_reconn_opt {
    Some(pg2) => (pg2 : &@driver.DatabaseDriver).close()
    None => ()
  }
}

///|
/// What `Schema::compile` says to a sequence: `None` where it takes it, the error where not.
fn r1_compile_refusal(modules : Array[@core.SchemaModule]) -> String? {
  try {
    let _ = @core.Schema::compile(modules)
    None
  } catch {
    @core.SchemaError::InvalidComputation(owner~, detail~) =>
      Some("InvalidComputation on \{owner}: \{detail}")
    err => {
      let other : Error = err
      Some("another error: " + other.to_string())
    }
  }
}

///|
/// The refusal is the one of the host rule and names the computation.
fn r1_is_host_refusal(
  answer : String?,
  computation : String,
  host : String,
) -> Bool {
  answer is Some(text) &&
  text.has_prefix("InvalidComputation on ") &&
  text.contains("computation '\{computation}'") &&
  text.contains("ScopedSequence") &&
  text.contains("is on '\{host}'") &&
  text.contains("match_exp")
}

///|
/// Part 2: every host whose rows come and go is refused, by both rules:
/// - `Schema::compile` refuses each of the 20 as the target of a declared sequence and names the
///   computation, refuses the filtered inputs of the merged ones too, and takes every other
///   record of the same schema; the runtime rule says the same of each of these records.
/// - A handle built by hand on a schema that does not declare the sequence is refused with
///   `RuntimeError::ComputationFailed` (never `Unsupported`): at construction with the schema
///   (`ScopedSequenceHandle::new`, `build_computation_handle`), and without it by `compute_full`,
///   `resolve_target_ids`, `apply_event` and `compute_incremental`, for every kind of event.
async fn verify_r1_rejected_dynamic_view_hosts(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let owner = @core.Entity::new("RejOwner", properties=[
    @core.Property::string("code"),
  ])
  let target = @core.Entity::new("RejTarget", properties=[
    @core.Property::string("code"),
  ])
  let base_e = @core.Entity::new("RejBase", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("active"),
    @core.Property::boolean("vip"),
    @core.Property::int("seq", nullable=true),
  ])
  let f1_e = @core.Entity::filtered(
    "RejFilt1",
    base_entity="RejBase",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let f2_e = @core.Entity::filtered(
    "RejFilt2",
    base_entity="RejFilt1",
    match_exp=@core.BoolExp::atom("vip", @core.MatchOp::eq(Json::boolean(true))),
  )
  let f_true_e = @core.Entity::filtered(
    "RejFiltTrue",
    base_entity="RejBase",
    match_exp=@core.BoolExp::True,
  )
  let f_false_e = @core.Entity::filtered(
    "RejFiltFalse",
    base_entity="RejBase",
    match_exp=@core.BoolExp::False,
  )

  // Pure merged group + Filtered over concrete input & Filtered over pure merged
  let p_a = @core.Entity::new("RejPureA", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("active"),
    @core.Property::int("seq", nullable=true),
  ])
  let p_b = @core.Entity::new("RejPureB", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("active"),
    @core.Property::int("seq", nullable=true),
  ])
  let pure_m = @core.Entity::merged("RejPureMerged", input_entities=[
    "RejPureA", "RejPureB",
  ])
  let filt_over_con = @core.Entity::filtered(
    "RejFiltOverCon",
    base_entity="RejPureA",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let filt_over_pure_m = @core.Entity::filtered(
    "RejFiltOverPureMerged",
    base_entity="RejPureMerged",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  // Mixed MergedEntity with normal filtered input
  let m1_a = @core.Entity::new("RejMix1A", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("active"),
    @core.Property::int("seq", nullable=true),
  ])
  let m1_b = @core.Entity::new("RejMix1B", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("active"),
    @core.Property::int("seq", nullable=true),
  ])
  let m1_fb = @core.Entity::filtered(
    "RejMix1FiltB",
    base_entity="RejMix1B",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let mix_norm = @core.Entity::merged("RejMixedNorm", input_entities=[
    "RejMix1A", "RejMix1FiltB",
  ])
  let filt_over_mix = @core.Entity::filtered(
    "RejFiltOverMixed",
    base_entity="RejMixedNorm",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  // Mixed MergedEntity with BoolExp::True filtered input
  let m2_a = @core.Entity::new("RejMix2A", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m2_b = @core.Entity::new("RejMix2B", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m2_fb = @core.Entity::filtered(
    "RejMix2FiltTrue",
    base_entity="RejMix2B",
    match_exp=@core.BoolExp::True,
  )
  let mix_true = @core.Entity::merged("RejMixedTrue", input_entities=[
    "RejMix2A", "RejMix2FiltTrue",
  ])

  // Mixed MergedEntity with BoolExp::False filtered input
  let m3_a = @core.Entity::new("RejMix3A", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m3_b = @core.Entity::new("RejMix3B", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m3_fb = @core.Entity::filtered(
    "RejMix3FiltFalse",
    base_entity="RejMix3B",
    match_exp=@core.BoolExp::False,
  )
  let mix_false = @core.Entity::merged("RejMixedFalse", input_entities=[
    "RejMix3A", "RejMix3FiltFalse",
  ])

  // Mixed MergedEntity with sneaky FilteredEntity(base=InnerPure, match_exp=Eq("__type", "RejMix4A"))!
  let m4_a = @core.Entity::new("RejMix4A", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m4_b = @core.Entity::new("RejMix4B", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m4_c = @core.Entity::new("RejMix4C", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("seq", nullable=true),
  ])
  let m4_mid = @core.Entity::merged("RejMix4Mid", input_entities=[
    "RejMix4A", "RejMix4B",
  ])
  let m4_sneaky_f = @core.Entity::filtered(
    "RejMix4SneakyFilt",
    base_entity="RejMix4Mid",
    match_exp=@core.BoolExp::atom(
      "__type",
      @core.MatchOp::eq(Json::string("RejMix4A")),
    ),
  )
  let mix_sneaky = @core.Entity::merged("RejMixedSneakyDisc", input_entities=[
    "RejMix4SneakyFilt", "RejMix4C",
  ])

  // Relation views
  let base_r = @core.Relation::new(
    name=Some("RejBaseRel"),
    source="RejOwner",
    source_property="rb_t",
    target="RejTarget",
    target_property="rb_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::boolean("vip"),
      @core.Property::int("seq", nullable=true),
    ],
  )
  let f1_r = @core.Relation::filtered(
    name="RejFiltRel1",
    base_relation="RejBaseRel",
    source="RejOwner",
    source_property="rf1_t",
    target="RejTarget",
    target_property="rf1_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let f2_r = @core.Relation::filtered(
    name="RejFiltRel2",
    base_relation="RejFiltRel1",
    source="RejOwner",
    source_property="rf2_t",
    target="RejTarget",
    target_property="rf2_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom("vip", @core.MatchOp::eq(Json::boolean(true))),
  )
  let f_true_r = @core.Relation::filtered(
    name="RejFiltRelTrue",
    base_relation="RejBaseRel",
    source="RejOwner",
    source_property="rft_t",
    target="RejTarget",
    target_property="rft_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::True,
  )
  let f_false_r = @core.Relation::filtered(
    name="RejFiltRelFalse",
    base_relation="RejBaseRel",
    source="RejOwner",
    source_property="rff_t",
    target="RejTarget",
    target_property="rff_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::False,
  )
  let pr_a = @core.Relation::new(
    name=Some("RejPureRelA"),
    source="RejOwner",
    source_property="rpra_t",
    target="RejTarget",
    target_property="rpra_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::int("seq", nullable=true),
    ],
  )
  let pr_b = @core.Relation::new(
    name=Some("RejPureRelB"),
    source="RejOwner",
    source_property="rprb_t",
    target="RejTarget",
    target_property="rprb_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::int("seq", nullable=true),
    ],
  )
  let pure_mr = @core.Relation::merged(
    name="RejPureMergedRel",
    source="RejOwner",
    source_property="rpmr_t",
    target="RejTarget",
    target_property="rpmr_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["RejPureRelA", "RejPureRelB"],
  )
  let filt_over_con_r = @core.Relation::filtered(
    name="RejFiltOverConRel",
    base_relation="RejPureRelA",
    source="RejOwner",
    source_property="rfcr_t",
    target="RejTarget",
    target_property="rfcr_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let filt_over_mr = @core.Relation::filtered(
    name="RejFiltOverMergedRel",
    base_relation="RejPureMergedRel",
    source="RejOwner",
    source_property="rfmr_t",
    target="RejTarget",
    target_property="rfmr_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let mr1_a = @core.Relation::new(
    name=Some("RejMixRel1A"),
    source="RejOwner",
    source_property="rmr1a_t",
    target="RejTarget",
    target_property="rmr1a_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::int("seq", nullable=true),
    ],
  )
  let mr1_b = @core.Relation::new(
    name=Some("RejMixRel1B"),
    source="RejOwner",
    source_property="rmr1b_t",
    target="RejTarget",
    target_property="rmr1b_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active"),
      @core.Property::int("seq", nullable=true),
    ],
  )
  let mr1_fb = @core.Relation::filtered(
    name="RejMixRel1FiltB",
    base_relation="RejMixRel1B",
    source="RejOwner",
    source_property="rmr1fb_t",
    target="RejTarget",
    target_property="rmr1fb_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let mix_rel_norm = @core.Relation::merged(
    name="RejMixedRelNorm",
    source="RejOwner",
    source_property="rmrn_t",
    target="RejTarget",
    target_property="rmrn_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["RejMixRel1A", "RejMixRel1FiltB"],
  )
  let mr2_a = @core.Relation::new(
    name=Some("RejMixRel2A"),
    source="RejOwner",
    source_property="rmr2a_t",
    target="RejTarget",
    target_property="rmr2a_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seq", nullable=true)],
  )
  let mr2_b = @core.Relation::new(
    name=Some("RejMixRel2B"),
    source="RejOwner",
    source_property="rmr2b_t",
    target="RejTarget",
    target_property="rmr2b_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seq", nullable=true)],
  )
  let mr2_fb = @core.Relation::filtered(
    name="RejMixRel2FiltTrue",
    base_relation="RejMixRel2B",
    source="RejOwner",
    source_property="rmr2fb_t",
    target="RejTarget",
    target_property="rmr2fb_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::True,
  )
  let mix_rel_true = @core.Relation::merged(
    name="RejMixedRelTrue",
    source="RejOwner",
    source_property="rmrt_t",
    target="RejTarget",
    target_property="rmrt_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["RejMixRel2A", "RejMixRel2FiltTrue"],
  )
  let mr3_a = @core.Relation::new(
    name=Some("RejMixRel3A"),
    source="RejOwner",
    source_property="rmr3a_t",
    target="RejTarget",
    target_property="rmr3a_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seq", nullable=true)],
  )
  let mr3_b = @core.Relation::new(
    name=Some("RejMixRel3B"),
    source="RejOwner",
    source_property="rmr3b_t",
    target="RejTarget",
    target_property="rmr3b_o",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seq", nullable=true)],
  )
  let mr3_fb = @core.Relation::filtered(
    name="RejMixRel3FiltFalse",
    base_relation="RejMixRel3B",
    source="RejOwner",
    source_property="rmr3fb_t",
    target="RejTarget",
    target_property="rmr3fb_o",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::False,
  )
  let mix_rel_false = @core.Relation::merged(
    name="RejMixedRelFalse",
    source="RejOwner",
    source_property="rmrf_t",
    target="RejTarget",
    target_property="rmrf_o",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["RejMixRel3A", "RejMixRel3FiltFalse"],
  )

  let entities = [
    owner, target, base_e, f1_e, f2_e, f_true_e, f_false_e, p_a, p_b, pure_m, filt_over_con,
    filt_over_pure_m, m1_a, m1_b, m1_fb, mix_norm, filt_over_mix, m2_a, m2_b, m2_fb,
    mix_true, m3_a, m3_b, m3_fb, mix_false, m4_a, m4_b, m4_c, m4_mid, m4_sneaky_f,
    mix_sneaky,
  ]
  let relations = [
    base_r, f1_r, f2_r, f_true_r, f_false_r, pr_a, pr_b, pure_mr, filt_over_con_r,
    filt_over_mr, mr1_a, mr1_b, mr1_fb, mix_rel_norm, mr2_a, mr2_b, mr2_fb, mix_rel_true,
    mr3_a, mr3_b, mr3_fb, mix_rel_false,
  ]
  let schema = @core.Schema::new(entities~, relations~)

  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let rejected_hosts : Array[(String, Bool)] = [
    ("RejFilt1", false),
    ("RejFilt2", false),
    ("RejFiltTrue", false),
    ("RejFiltFalse", false),
    ("RejFiltOverCon", false),
    ("RejFiltOverPureMerged", false),
    ("RejMixedNorm", false),
    ("RejFiltOverMixed", false),
    ("RejMixedTrue", false),
    ("RejMixedFalse", false),
    ("RejMixedSneakyDisc", false),
    ("RejFiltRel1", true),
    ("RejFiltRel2", true),
    ("RejFiltRelTrue", true),
    ("RejFiltRelFalse", true),
    ("RejFiltOverConRel", true),
    ("RejFiltOverMergedRel", true),
    ("RejMixedRelNorm", true),
    ("RejMixedRelTrue", true),
    ("RejMixedRelFalse", true),
  ]

  let spec_on = fn(host : String, is_rel : Bool) -> @core.ScopedSequenceSpec {
    if is_rel {
      @core.ScopedSequenceSpec::new(name="rej_" + host, scope=[
        @core.ScopedSequenceScopeItem::RefScope(
          name="src",
          base_entity="RejOwner",
          path="source",
        ),
      ])
    } else {
      r1_tenant_seq_spec("rej_" + host)
    }
  }

  // 0. The compile rule and the runtime rule agree on every record of the schema with a `seq`:
  //    the 20 are refused by both, and so are the views that the mixed merged records have as
  //    inputs; the others are taken by both.
  assert_eq(rejected_hosts.length(), 20)
  let filtered_inputs = [
    "RejMix1FiltB", "RejMix2FiltTrue", "RejMix3FiltFalse", "RejMix4SneakyFilt", "RejMixRel1FiltB",
    "RejMixRel2FiltTrue", "RejMixRel3FiltFalse",
  ]
  let records : Array[(String, Bool)] = []
  for e in entities {
    if e.name != "RejOwner" && e.name != "RejTarget" {
      records.push((e.name, false))
    }
  }
  for r in relations {
    records.push((r.name, true))
  }
  // A view or a merged record names the column of its base or inputs to have it computed.
  let seq_columns = ReadOnlyArray::from_array([
    @core.Property::int("seq", nullable=true),
  ])
  let wrong : Array[String] = []
  for entry in records {
    let (host, is_rel) = entry
    let answer = r1_compile_refusal([
      @core.SchemaModule::new(
        "rejected_host",
        entities=entities.map(e => {
          if e.name != host {
            e
          } else if e.merged is Some(merged) {
            {
              ..e,
              merged: Some({ ..merged, common_properties: seq_columns, }),
            }
          } else if e.filtered is Some(_) {
            { ..e, properties: seq_columns, }
          } else {
            e
          }
        }),
        relations=relations.map(r => {
          if r.name != host {
            r
          } else if r.merged is Some(merged) {
            {
              ..r,
              merged: Some({ ..merged, common_properties: seq_columns, }),
            }
          } else if r.filtered is Some(_) {
            { ..r, properties: seq_columns, }
          } else {
            r
          }
        }),
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("numbers_" + host),
            target=@core.BindingTarget::Property(record=host, property="seq"),
            spec=@core.ComputationSpec::ScopedSequence(spec_on(host, is_rel)),
          ),
        ],
      ),
    ])
    let runtime_refuses = try {
      let _ = @computations.ScopedSequenceHandle::new(
        host + ".seq",
        @runtime.ComputationTarget::Property(entity=host, property="seq"),
        spec_on(host, is_rel),
        schema=Some(schema),
      )
      false
    } catch {
      err => {
        r1_assert_computation_failed_not_unsupported(
          err,
          host + ".seq",
          "the runtime rule on " + host,
        )
        true
      }
    }
    let as_wanted = if rejected_hosts.contains(entry) ||
      filtered_inputs.contains(host) {
      r1_is_host_refusal(answer, "numbers_" + host, host) && runtime_refuses
    } else {
      answer is None && !runtime_refuses
    }
    if !as_wanted {
      wrong.push(
        host +
        ": compile says '" +
        answer.unwrap_or("it compiles") +
        "', refused at runtime: " +
        runtime_refuses.to_string(),
      )
    }
  }
  if !wrong.is_empty() {
    fail("the two host rules do not agree:\n" + wrong.join("\n"))
  }

  // 1. Handles built by hand on the schema, which declares no sequence: fail-fast for ALL 20
  for entry in rejected_hosts {
    let (host, is_rel) = entry
    let comp_id = host + ".seq"
    let target_scope = @runtime.ComputationTarget::Property(
      entity=host,
      property="seq",
    )
    let spec = spec_on(host, is_rel)

    // 1a. ScopedSequenceHandle::new(..., schema=Some(schema))
    let ctor_rejected = try {
      let _ = @computations.ScopedSequenceHandle::new(
        comp_id,
        target_scope,
        spec,
        schema=Some(schema),
      )
      false
    } catch {
      err => {
        r1_assert_computation_failed_not_unsupported(
          err,
          comp_id,
          "ScopedSequenceHandle::new(schema=Some) on " + host,
        )
        true
      }
    }
    if !ctor_rejected {
      fail("expected construction-time rejection for host: " + host)
    }

    // 1b. build_computation_handle(..., schema=Some(schema))
    let build_rejected = try {
      let _ = @computations.build_computation_handle(
        comp_id,
        target_scope,
        @core.ComputationSpec::ScopedSequence(spec),
        schema=Some(schema),
      )
      false
    } catch {
      err => {
        r1_assert_computation_failed_not_unsupported(
          err,
          comp_id,
          "build_computation_handle(schema=Some) on " + host,
        )
        true
      }
    }
    if !build_rejected {
      fail("expected build_computation_handle rejection for host: " + host)
    }

    // 1c. Runtime (`schema = None` bypass): ALL 4 runtime methods fail-fast with ComputationFailed!
    let bare_handle : &@runtime.ComputationHandle = @computations.ScopedSequenceHandle::new(
      comp_id,
      target_scope,
      spec,
      schema=None,
    )
    let update_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name=host,
      record_id="r1",
      changed_keys=["active"],
    )
    let delete_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name=host,
      record_id="r1",
    )
    let create_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name=host,
      record_id="r1",
    )
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage~,
        tx~,
        now_ms=100L,
      )

      // compute_full(Some("r1"))
      let cf1 = try {
        let _ = bare_handle.compute_full(ctx, Some("r1"))
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime compute_full(Some) on " + host,
          )
          true
        }
      }
      assert_true(cf1)

      // compute_full(None)
      let cf2 = try {
        let _ = bare_handle.compute_full(ctx, None)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime compute_full(None) on " + host,
          )
          true
        }
      }
      assert_true(cf2)

      // resolve_target_ids(Update) — MUST reject BEFORE event.kind filter!
      let rt_upd = try {
        let _ = bare_handle.resolve_target_ids(ctx, update_ev)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime resolve_target_ids(Update) on " + host,
          )
          true
        }
      }
      assert_true(rt_upd)

      // resolve_target_ids(Delete)
      let rt_del = try {
        let _ = bare_handle.resolve_target_ids(ctx, delete_ev)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime resolve_target_ids(Delete) on " + host,
          )
          true
        }
      }
      assert_true(rt_del)

      // resolve_target_ids(Create)
      let rt_cre = try {
        let _ = bare_handle.resolve_target_ids(ctx, create_ev)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime resolve_target_ids(Create) on " + host,
          )
          true
        }
      }
      assert_true(rt_cre)

      // apply_event(Update)
      let ae_upd = try {
        let _ = bare_handle.apply_event(ctx, update_ev, Some("r1"), None)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime apply_event(Update) on " + host,
          )
          true
        }
      }
      assert_true(ae_upd)

      // apply_event(Create)
      let ae_cre = try {
        let _ = bare_handle.apply_event(ctx, create_ev, Some("r1"), None)
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime apply_event(Create) on " + host,
          )
          true
        }
      }
      assert_true(ae_cre)

      // compute_incremental(Update)
      let ci_upd = try {
        let _ = bare_handle.compute_incremental(
          ctx,
          update_ev,
          Some("r1"),
          None,
        )
        false
      } catch {
        err => {
          r1_assert_computation_failed_not_unsupported(
            err,
            comp_id,
            "runtime compute_incremental(Update) on " + host,
          )
          true
        }
      }
      assert_true(ci_upd)
    })
  }

  // 2. The same refusal where the sequence is declared on the property itself:
  //    (a) FilteredEntity, (b) FilteredRelation, (c) Mixed MergedEntity (with BoolExp::True),
  //    (d) Mixed MergedRelation (with normal filter)
  let bad_fe = @core.SchemaModule::new("bad_fe", entities=[
    @core.Entity::new("BadFEBase", properties=[
      @core.Property::string("tenant"),
      @core.Property::boolean("active"),
      @core.Property::int("vseq", nullable=true),
    ]),
    @core.Entity::filtered(
      "BadFEView",
      base_entity="BadFEBase",
      match_exp=@core.BoolExp::atom(
        "active",
        @core.MatchOp::eq(Json::boolean(true)),
      ),
      properties=[
        @core.Property::int(
          "vseq",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::ScopedSequence(
              r1_tenant_seq_spec("bad_fe_s"),
            ),
          ),
        ),
      ],
    ),
  ])
  let bad_fe_refusal = r1_compile_refusal([bad_fe])
  assert_true(
    r1_is_host_refusal(bad_fe_refusal, "BadFEView.vseq", "BadFEView"),
    msg="BadFEView: " + bad_fe_refusal.unwrap_or("it compiles"),
  )

  let bad_fr = @core.SchemaModule::new(
    "bad_fr",
    entities=[
      @core.Entity::new("BadFRO", properties=[@core.Property::string("c")]),
      @core.Entity::new("BadFRT", properties=[@core.Property::string("c")]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("BadFRBase"),
        source="BadFRO",
        source_property="ts",
        target="BadFRT",
        target_property="os",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::boolean("active"),
          @core.Property::int("rseq", nullable=true),
        ],
      ),
      @core.Relation::new(
        name=Some("BadFRView"),
        source="BadFRO",
        source_property="ats",
        target="BadFRT",
        target_property="aos",
        cardinality=@core.Cardinality::ManyToMany,
        filtered=Some(
          @core.FilteredRelationSpec::new(
            base_relation="BadFRBase",
            match_exp=@core.BoolExp::True,
          ),
        ),
        properties=[
          @core.Property::int(
            "rseq",
            nullable=true,
            computation=Some(
              @core.ComputationSpec::ScopedSequence(
                @core.ScopedSequenceSpec::new(name="bad_fr_s", scope=[
                  @core.ScopedSequenceScopeItem::RefScope(
                    name="o",
                    base_entity="BadFRO",
                    path="source",
                  ),
                ]),
              ),
            ),
          ),
        ],
      ),
    ],
  )
  let bad_fr_refusal = r1_compile_refusal([bad_fr])
  assert_true(
    r1_is_host_refusal(bad_fr_refusal, "BadFRView.rseq", "BadFRView"),
    msg="BadFRView: " + bad_fr_refusal.unwrap_or("it compiles"),
  )

  let bad_me = @core.SchemaModule::new("bad_me", entities=[
    @core.Entity::new("BadMEA", properties=[@core.Property::string("tenant")]),
    @core.Entity::new("BadMEB", properties=[@core.Property::string("tenant")]),
    @core.Entity::filtered(
      "BadMEFiltB",
      base_entity="BadMEB",
      match_exp=@core.BoolExp::True,
    ),
    @core.Entity::merged(
      "BadMEMixed",
      input_entities=["BadMEA", "BadMEFiltB"],
      common_properties=[
        @core.Property::int(
          "mseq",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::ScopedSequence(
              r1_tenant_seq_spec("bad_me_s"),
            ),
          ),
        ),
      ],
    ),
  ])
  let bad_me_refusal = r1_compile_refusal([bad_me])
  assert_true(
    r1_is_host_refusal(bad_me_refusal, "BadMEMixed.mseq", "BadMEMixed"),
    msg="BadMEMixed: " + bad_me_refusal.unwrap_or("it compiles"),
  )

  let bad_mr = @core.SchemaModule::new(
    "bad_mr",
    entities=[
      @core.Entity::new("BadMRO", properties=[@core.Property::string("c")]),
      @core.Entity::new("BadMRT", properties=[@core.Property::string("c")]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("BadMRA"),
        source="BadMRO",
        source_property="ma_t",
        target="BadMRT",
        target_property="ma_o",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::boolean("ok")],
      ),
      @core.Relation::new(
        name=Some("BadMRB"),
        source="BadMRO",
        source_property="mb_t",
        target="BadMRT",
        target_property="mb_o",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::boolean("ok")],
      ),
      @core.Relation::filtered(
        name="BadMRFiltB",
        base_relation="BadMRB",
        source="BadMRO",
        source_property="mfb_t",
        target="BadMRT",
        target_property="mfb_o",
        cardinality=@core.Cardinality::ManyToMany,
        match_exp=@core.BoolExp::atom(
          "ok",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.Relation::merged(
        name="BadMRMixed",
        source="BadMRO",
        source_property="mm_t",
        target="BadMRT",
        target_property="mm_o",
        cardinality=@core.Cardinality::ManyToMany,
        input_relations=["BadMRA", "BadMRFiltB"],
        common_properties=[
          @core.Property::int(
            "mrseq",
            nullable=true,
            computation=Some(
              @core.ComputationSpec::ScopedSequence(
                @core.ScopedSequenceSpec::new(name="bad_mr_s", scope=[
                  @core.ScopedSequenceScopeItem::RefScope(
                    name="o",
                    base_entity="BadMRO",
                    path="source",
                  ),
                ]),
              ),
            ),
          ),
        ],
      ),
    ],
  )
  let bad_mr_refusal = r1_compile_refusal([bad_mr])
  assert_true(
    r1_is_host_refusal(bad_mr_refusal, "BadMRMixed.mrseq", "BadMRMixed"),
    msg="BadMRMixed: " + bad_mr_refusal.unwrap_or("it compiles"),
  )
}

///|
fn r1_mulberry32(state : Ref[UInt32]) -> UInt32 {
  let next = state.val + 0x6D2B79F5U
  state.val = next
  let mut t = (next ^ (next >> 15)) * (next | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn r1_rand_int(rng : Ref[UInt32], bound : Int32) -> Int32 {
  if bound <= 1 {
    0
  } else {
    (r1_mulberry32(rng) % bound.reinterpret_as_uint()).reinterpret_as_int()
  }
}

///|
priv struct R1ModelRow {
  entity : String
  strict_seq : Int64?
  manual_seq : Int64?
  mid_seq : Int64?
}

///|
/// Part 3: Deterministic `mulberry32` reference-model sweeper across allowed hosts
/// (Ordinary Entity, Mixed MergedEntity concrete input `SwConA`, Nested pure MergedEntity `SwPureMid`)
/// covering `create_fact`, `update_fact`, `delete_fact`, `Case X1` single-Action delete+same-ID-create,
/// `ERStorage`+`Scheduler` manual values (`allow_manual_value=false/true`), `SAVEPOINT` commit/rollback,
/// and periodic simulated process restarts (`tx_id` reset to `1L`)!
async fn verify_r1_allowed_host_reference_sweeper(
  raw_driver : &@driver.DatabaseDriver,
  seeds : Int32,
  steps_per_seed : Int32,
) -> Unit {
  let ord = @core.Entity::new("SwOrd", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("elig"),
    @core.Property::string("note", nullable=true),
    @core.Property::int(
      "strict_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec(
            "sw_ord_strict",
            allow_manual_value=false,
            match_exp=Some(
              @core.BoolExp::atom(
                "elig",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "manual_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec("sw_ord_manual", allow_manual_value=true),
        ),
      ),
    ),
  ])
  let con_a = @core.Entity::new("SwConA", properties=[
    @core.Property::string("tenant"),
    @core.Property::int(
      "strict_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          r1_tenant_seq_spec("sw_cona_strict", allow_manual_value=false),
        ),
      ),
    ),
  ])
  let con_b = @core.Entity::new("SwConB", properties=[
    @core.Property::string("tenant"),
  ])
  let con_c = @core.Entity::new("SwConC", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("flag"),
  ])
  let filt_c = @core.Entity::filtered(
    "SwFiltC",
    base_entity="SwConC",
    match_exp=@core.BoolExp::atom(
      "flag",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let pure_mid = @core.Entity::merged(
    "SwPureMid",
    input_entities=["SwConA", "SwConB"],
    common_properties=[
      @core.Property::int(
        "mid_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            r1_tenant_seq_spec("sw_pure_mid_seq", allow_manual_value=false),
          ),
        ),
      ),
    ],
  )
  let outer_mix = @core.Entity::merged("SwOuterMix", input_entities=[
    "SwPureMid", "SwFiltC",
  ])
  let x1_ix = @core.Interaction::new(
    name="SwCaseX1",
    action=@core.Action::new("sw_case_x1"),
  )
  let schema = @core.Schema::new(
    entities=[ord, con_a, con_b, con_c, filt_c, pure_mid, outer_mix],
    interactions=[x1_ix],
  )

  let reset_drv = R1ResetTxDriver::wrap(raw_driver)
  let driver : &@driver.DatabaseDriver = reset_drv
  let tenants = ["t1", "t2"]

  for seed = 1; seed <= seeds; seed = seed + 1 {
    // Clean DB schema per seed
    match driver.dialect() {
      @driver.Dialect::Postgres => {
        let _ = driver.execute("DROP SCHEMA public CASCADE", [])
        let _ = driver.execute("CREATE SCHEMA public", [])
      }
      @driver.Dialect::Sqlite => {
        let tbls = driver.query(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
          [],
        )
        for row in tbls {
          match row.get_at(0) {
            Some(@driver.SqlValue::Text(name)) => {
              let _ = driver.execute("DROP TABLE IF EXISTS \"" + name + "\"", [])
            }
            _ => ()
          }
        }
      }
    }
    reset_drv.simulate_process_restart()
    let reg = @computations.builtin_computation_registry()
    let mut ctrl = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      registry=reg,
    )
    let register_x1 = fn(c : @runtime.Controller) -> Unit raise {
      c.register_action("SwCaseX1", async fn(act, ctx) {
        let ent = match ctx.payload.get("entity") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => fail("missing entity")
        }
        let rid = match ctx.payload.get("id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => fail("missing id")
        }
        let tenant = match ctx.payload.get("tenant") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => fail("missing tenant")
        }
        let elig = match ctx.payload.get("elig") {
          Some(@driver.SqlValue::Bool(b)) => b
          _ => true
        }
        let _ = act.delete_fact(
          ent,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
        let fields : Map[String, @driver.SqlValue] = Map([
          ("id", @driver.SqlValue::Text(rid)),
          ("tenant", @driver.SqlValue::Text(tenant)),
        ])
        if ent == "SwOrd" {
          fields.set("elig", @driver.SqlValue::Bool(elig))
        }
        let _ = act.create_fact(ent, fields)
      })
    }
    register_x1(ctrl)
    ctrl.setup()
    let mut sched = @runtime.Scheduler::new_with_schema(
      @kernel.Cap::mint(),
      reg.resolve_schema_handles(schema),
      schema,
    )
    let mut storage = ctrl.storage(@kernel.Cap::mint())
    let no_hooks : Array[&@runtime.RuntimeHook] = []

    let rng = Ref(seed.reinterpret_as_uint() * 2654435761U + 17U)
    let ord_rows : Map[String, R1ModelRow] = Map([])
    let mid_rows : Map[String, R1ModelRow] = Map([])
    let ord_strict_cnt : Map[String, Int64] = Map([])
    let ord_manual_cnt : Map[String, Int64] = Map([])
    let cona_strict_cnt : Map[String, Int64] = Map([])
    let mid_cnt : Map[String, Int64] = Map([])
    let mut next_id_num : Int32 = 1

    let next_counter = fn(m : Map[String, Int64], t : String) -> Int64 {
      let v = m.get(t).unwrap_or(0L) + 1L
      m.set(t, v)
      v
    }

    for step = 1; step <= steps_per_seed; step = step + 1 {
      let op = r1_rand_int(rng, 9)
      let t = tenants[r1_rand_int(rng, tenants.length())]
      if op == 0 {
        // Create SwOrd via Controller
        let rid = "o_" + next_id_num.to_string()
        next_id_num = next_id_num + 1
        let elig = r1_rand_int(rng, 2) == 1
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "SwOrd",
            Map([
              ("id", @driver.SqlValue::Text(rid)),
              ("tenant", @driver.SqlValue::Text(t)),
              ("elig", @driver.SqlValue::Bool(elig)),
            ]),
          )
        let s_val = if elig {
          Some(next_counter(ord_strict_cnt, t))
        } else {
          None
        }
        let m_val = Some(next_counter(ord_manual_cnt, t))
        ord_rows.set(rid, {
          entity: "SwOrd",
          strict_seq: s_val,
          manual_seq: m_val,
          mid_seq: None,
        })
      } else if op == 1 {
        // Create SwConA or SwConB via Controller (both feed nested SwPureMid!)
        let rid = "m_" + next_id_num.to_string()
        next_id_num = next_id_num + 1
        let is_a = r1_rand_int(rng, 2) == 0
        let ent = if is_a { "SwConA" } else { "SwConB" }
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            ent,
            Map([
              ("id", @driver.SqlValue::Text(rid)),
              ("tenant", @driver.SqlValue::Text(t)),
            ]),
          )
        let s_val = if is_a {
          Some(next_counter(cona_strict_cnt, t))
        } else {
          None
        }
        let mid_v = Some(next_counter(mid_cnt, t))
        mid_rows.set(rid, {
          entity: ent,
          strict_seq: s_val,
          manual_seq: None,
          mid_seq: mid_v,
        })
      } else if op == 2 {
        // Update existing SwOrd: mutating non-match fields (or flipping elig on an
        // already-allocated row) MUST NEVER mutate or burn sequences — even across restarts!
        let keys : Array[String] = []
        ord_rows.each(fn(k, _v) { keys.push(k) })
        keys.sort()
        if keys.length() > 0 {
          let rid = keys[r1_rand_int(rng, keys.length())]
          let cur = ord_rows.get(rid).unwrap()
          let upd : Map[String, @driver.SqlValue] = Map([
            ("note", @driver.SqlValue::Text("u_" + step.to_string())),
          ])
          if cur.strict_seq is Some(_) {
            upd.set("elig", @driver.SqlValue::Bool(r1_rand_int(rng, 2) == 1))
          }
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "SwOrd",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              upd,
            )
        }
      } else if op == 3 {
        // Case X1: single-Action delete + same-ID recreate on existing SwOrd or SwConA/SwConB
        let use_ord = r1_rand_int(rng, 2) == 0
        if use_ord {
          let keys : Array[String] = []
          ord_rows.each(fn(k, _v) { keys.push(k) })
          keys.sort()
          if keys.length() > 0 {
            let rid = keys[r1_rand_int(rng, keys.length())]
            let elig = r1_rand_int(rng, 2) == 1
            let res = ctrl.dispatch(
              "SwCaseX1",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("entity", @driver.SqlValue::Text("SwOrd")),
                  ("id", @driver.SqlValue::Text(rid)),
                  ("tenant", @driver.SqlValue::Text(t)),
                  ("elig", @driver.SqlValue::Bool(elig)),
                ]),
              ),
            )
            assert_eq(res.error, None)
            let s_val = if elig {
              Some(next_counter(ord_strict_cnt, t))
            } else {
              None
            }
            let m_val = Some(next_counter(ord_manual_cnt, t))
            ord_rows.set(rid, {
              entity: "SwOrd",
              strict_seq: s_val,
              manual_seq: m_val,
              mid_seq: None,
            })
          }
        } else {
          let keys : Array[String] = []
          mid_rows.each(fn(k, _v) { keys.push(k) })
          keys.sort()
          if keys.length() > 0 {
            let rid = keys[r1_rand_int(rng, keys.length())]
            let old = mid_rows.get(rid).unwrap()
            let res = ctrl.dispatch(
              "SwCaseX1",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("entity", @driver.SqlValue::Text(old.entity)),
                  ("id", @driver.SqlValue::Text(rid)),
                  ("tenant", @driver.SqlValue::Text(t)),
                ]),
              ),
            )
            assert_eq(res.error, None)
            let s_val = if old.entity == "SwConA" {
              Some(next_counter(cona_strict_cnt, t))
            } else {
              None
            }
            let mid_v = Some(next_counter(mid_cnt, t))
            mid_rows.set(rid, {
              entity: old.entity,
              strict_seq: s_val,
              manual_seq: None,
              mid_seq: mid_v,
            })
          }
        }
      } else if op == 4 {
        // ERStorage + Scheduler: manual value on allow_manual_value=true (accepted, and the counter goes on from there)
        let rid = "om_" + next_id_num.to_string()
        next_id_num = next_id_num + 1
        let man_val = (1000 + step).to_int64()
        let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
          tx,
        ) {
          let evs : Array[@storage.RecordMutationEvent] = []
          let _ = storage.create_in_tx(
            @kernel.Cap::mint(),
            tx,
            "SwOrd",
            Map([
              ("id", @driver.SqlValue::Text(rid)),
              ("tenant", @driver.SqlValue::Text(t)),
              ("elig", @driver.SqlValue::Bool(true)),
              ("manual_seq", @driver.SqlValue::Int(man_val)),
            ]),
            evs,
          )
          sched.propagate(@kernel.Cap::mint(), storage, tx, 300L, evs, no_hooks)
        })
        let s_val = Some(next_counter(ord_strict_cnt, t))
        if ord_manual_cnt.get(t).unwrap_or(0L) < man_val {
          ord_manual_cnt.set(t, man_val)
        }
        ord_rows.set(rid, {
          entity: "SwOrd",
          strict_seq: s_val,
          manual_seq: Some(man_val),
          mid_seq: None,
        })
      } else if op == 5 {
        // ERStorage + Scheduler: illegal manual value on allow_manual_value=false -> rejected & rolled back!
        let bad_ent = if r1_rand_int(rng, 2) == 0 { "SwOrd" } else { "SwConA" }
        let failed_ok = try {
          let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
            tx,
          ) {
            let evs : Array[@storage.RecordMutationEvent] = []
            if bad_ent == "SwOrd" {
              let _ = storage.create_in_tx(
                @kernel.Cap::mint(),
                tx,
                "SwOrd",
                Map([
                  ("id", @driver.SqlValue::Text("bad_" + step.to_string())),
                  ("tenant", @driver.SqlValue::Text(t)),
                  ("elig", @driver.SqlValue::Bool(true)),
                  ("strict_seq", @driver.SqlValue::Int(999L)),
                ]),
                evs,
              )
            } else {
              let _ = storage.create_in_tx(
                @kernel.Cap::mint(),
                tx,
                "SwConA",
                Map([
                  ("id", @driver.SqlValue::Text("bad_" + step.to_string())),
                  ("tenant", @driver.SqlValue::Text(t)),
                  ("mid_seq", @driver.SqlValue::Int(999L)),
                ]),
                evs,
              )
            }
            sched.propagate(
              @kernel.Cap::mint(),
              storage,
              tx,
              300L,
              evs,
              no_hooks,
            )
          })
          false
        } catch {
          @runtime.RuntimeError::ComputationFailed(..) => true
          _ => false
        }
        if !failed_ok {
          fail(
            "seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            " illegal manual value was NOT rejected on " +
            bad_ent,
          )
        }
      } else if op == 6 {
        // SAVEPOINT rollback inside transaction: must NOT mutate rows or burn counters!
        let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
          tx,
        ) {
          tx.savepoint("sp_sw")
          let evs : Array[@storage.RecordMutationEvent] = []
          let _ = storage.create_in_tx(
            @kernel.Cap::mint(),
            tx,
            "SwConA",
            Map([
              ("id", @driver.SqlValue::Text("sp_ab_" + step.to_string())),
              ("tenant", @driver.SqlValue::Text(t)),
            ]),
            evs,
          )
          sched.propagate(@kernel.Cap::mint(), storage, tx, 300L, evs, no_hooks)
          tx.rollback_to_savepoint("sp_sw")
          tx.release_savepoint("sp_sw")
        })
      } else if op == 7 {
        // Delete existing row (never burns counters)
        let keys : Array[String] = []
        mid_rows.each(fn(k, _v) { keys.push(k) })
        keys.sort()
        if keys.length() > 0 {
          let rid = keys[r1_rand_int(rng, keys.length())]
          let old = mid_rows.get(rid).unwrap()
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              old.entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            )
          mid_rows.remove(rid)
        }
      } else {
        // Simulate process restart (`tx_id` reset to `1L`) + fresh Controller + idempotent setup()!
        reset_drv.simulate_process_restart()
        let reg_r = @computations.builtin_computation_registry()
        ctrl = @runtime.Controller::new(
          schema,
          driver,
          @kernel.Cap::mint(),
          registry=reg_r,
        )
        register_x1(ctrl)
        ctrl.setup()
        sched = @runtime.Scheduler::new_with_schema(
          @kernel.Cap::mint(),
          reg_r.resolve_schema_handles(schema),
          schema,
        )
        storage = ctrl.storage(@kernel.Cap::mint())
      }

      // Full state reconciliation every step against independent reference model
      let db_ords = ctrl.find_records("SwOrd")
      if db_ords.length() != ord_rows.length() {
        fail(
          "seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          " SwOrd count mismatch",
        )
      }
      for row in db_ords {
        let rid = row.id().unwrap()
        let exp = ord_rows.get(rid).unwrap()
        let got_s : Int64? = match row.get("strict_seq") {
          Some(@driver.SqlValue::Int(i)) => Some(i)
          _ => None
        }
        let got_m : Int64? = match row.get("manual_seq") {
          Some(@driver.SqlValue::Int(i)) => Some(i)
          _ => None
        }
        let fmt_opt = fn(v : Int64?) -> String {
          match v {
            Some(i) => i.to_string()
            None => "None"
          }
        }
        if got_s != exp.strict_seq || got_m != exp.manual_seq {
          fail(
            "seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            " op=" +
            op.to_string() +
            " SwOrd mismatch on id=" +
            rid +
            " got_s=" +
            fmt_opt(got_s) +
            " exp_s=" +
            fmt_opt(exp.strict_seq) +
            " got_m=" +
            fmt_opt(got_m) +
            " exp_m=" +
            fmt_opt(exp.manual_seq),
          )
        }
      }
      let db_mids = ctrl.find_records("SwPureMid")
      if db_mids.length() != mid_rows.length() {
        fail(
          "seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          " SwPureMid count mismatch",
        )
      }
      for row in db_mids {
        let rid = row.id().unwrap()
        let exp = mid_rows.get(rid).unwrap()
        let got_mid : Int64? = match row.get("mid_seq") {
          Some(@driver.SqlValue::Int(i)) => Some(i)
          _ => None
        }
        if got_mid != exp.mid_seq {
          fail(
            "seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            " SwPureMid.mid_seq mismatch on id=" +
            rid,
          )
        }
        if exp.entity == "SwConA" {
          let got_ca : Int64? = match row.get("strict_seq") {
            Some(@driver.SqlValue::Int(i)) => Some(i)
            _ => None
          }
          if got_ca != exp.strict_seq {
            fail(
              "seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " SwConA.strict_seq mismatch on id=" +
              rid,
            )
          }
        }
      }
    }
    r1_assert_clean_seq_dict_keys(driver)
  }
}

///|
async test "allowed host topologies end-to-end (ordinary/relation/Transform/concrete-merged/nested-pure-merged/top-pure-merged + Case X1 + SAVEPOINT + tx_id restart) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_r1_allowed_host_topologies(db, None)
  db.close()
}

///|
async test "allowed host topologies end-to-end (ordinary/relation/Transform/concrete-merged/nested-pure-merged/top-pure-merged + Case X1 + SAVEPOINT + tx_id restart) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_r1_allowed", async fn(pg) {
    let url = pg.url()
    verify_r1_allowed_host_topologies((pg : &@driver.DatabaseDriver), Some(url))
  })
}

///|
async test "rejected dynamic/re-enterable view hosts dual-entry ComputationFailed (zero Unsupported) across all 20 filtered & mixed-merged topologies on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_r1_rejected_dynamic_view_hosts(db)
  db.close()
}

///|
async test "rejected dynamic/re-enterable view hosts dual-entry ComputationFailed (zero Unsupported) across all 20 filtered & mixed-merged topologies on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_r1_rejected", async fn(pg) {
    verify_r1_rejected_dynamic_view_hosts((pg : &@driver.DatabaseDriver))
  })
}

///|
async test "deterministic allowed-host reference-model sweeper (Case X1 + SAVEPOINT + manual dual-path + tx_id restart) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_r1_allowed_host_reference_sweeper(db, 12, 30)
  db.close()
}

///|
async test "deterministic allowed-host reference-model sweeper (Case X1 + SAVEPOINT + manual dual-path + tx_id restart) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_r1_sweeper", async fn(pg) {
    verify_r1_allowed_host_reference_sweeper(
      (pg : &@driver.DatabaseDriver),
      4,
      25,
    )
  })
}
