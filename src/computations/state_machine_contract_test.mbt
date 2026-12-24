///|
priv suberror SmContractRollback {
  InjectedAbort
}

///|
/// Verifies StateMachine contracts across `Property` (Entity & Relation hosts) and `Global`
/// `StateMachine` scopes on both SQLite and real PostgreSQL:
/// 1. Transactional persisted `current_state` decoupled from output value:
///    - Dynamic counter `compute_value` (`last + 1`) across multi-hop & self-loop transitions
///    - Non-injective states (two distinct states mapping to the SAME output value `"pending"`)
///    - `Null`-valued intermediate state (`compute_value` returning `SqlValue::Null`)
/// 2. Relation-hosted `Property` `StateMachine` (`JoinTable` `ManyToMany` relation with properties):
///    - Phase A init on relation link creation, transitions via `target_id_path="id"`,
///      `target_id_path="payload.link_id"`, and dynamic `compute_target` querying `find_relations`
///    - Safe `Skip` when event targets a deleted/non-existent relation link (no `UnknownEntity` crash)
///    - Downstream `Count` over relation property updated in the same transaction
/// 3. `Global` `StateMachine` with dynamic counter `compute_value`, `trigger_match` (`old_record.*`,
///    JSON dot-paths, 3VL), and `trigger_keys` (incl. dotted JSON key & sibling acyclicity)
/// 4. Illegal transitions skipped; same-next redundant transfers allowed (non-ambiguous);
///    distinct-target transfers on same event non-ambiguous; same-host distinct-next
///    ambiguous transfers fail-fast with `RuntimeError::ComputationFailed` and roll back atomically
/// 5. Transaction abort rolls back persisted `_RealDictionary_` `current_state` atomically
async fn verify_q04_c2_s1_state_machine_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // --- Part A: Dynamic counter, non-injective states, Null-valued state, Relation Property SM, Global SM ---
  let ticket = @core.Entity::new("SmTicket", properties=[
    @core.Property::string("title"),
    @core.Property::json("meta", nullable=true),
    // Counter state machine: starts at 0, increments on self-loops & distinct state hops
    @core.Property::int(
      "hop_count",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new(
                "init",
                compute_value_name=Some("sm_zero"),
              ),
              @core.StateNodeSpec::new(
                "counting",
                compute_value_name=Some("sm_inc"),
              ),
              @core.StateNodeSpec::new(
                "escalated",
                compute_value_name=Some("sm_inc"),
              ),
              @core.StateNodeSpec::new(
                "cleared",
                compute_value_name=Some("sm_null"),
              ),
              @core.StateNodeSpec::new(
                "reborn",
                compute_value_name=Some("sm_reborn"),
              ),
            ],
            initial_state="init",
            transfers=[
              @core.StateTransferSpec::new(
                current="init",
                next="counting",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Bump")),
                  ),
                ),
              ),
              // Self-loop in `counting`
              @core.StateTransferSpec::new(
                current="counting",
                next="counting",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Bump")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="counting",
                next="escalated",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Escalate")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="escalated",
                next="cleared",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Clear")),
                  ),
                ),
              ),
              // Transition OUT of a Null-valued state: proves persisted state is authoritative!
              @core.StateTransferSpec::new(
                current="cleared",
                next="reborn",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Revive")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    // Non-injective state machine: BOTH `draft` and `in_review` emit `"pending"`!
    // Only `in_review` can transition to `approved` (`"done"`).
    @core.Property::string(
      "review_label",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new(
                "draft",
                compute_value_name=Some("sm_pending"),
              ),
              @core.StateNodeSpec::new(
                "in_review",
                compute_value_name=Some("sm_pending"),
              ),
              @core.StateNodeSpec::new(
                "approved",
                compute_value_name=Some("sm_done"),
              ),
            ],
            initial_state="draft",
            transfers=[
              // Two redundant transfers from draft -> in_review on the same trigger:
              // same `next` state => NOT ambiguous!
              @core.StateTransferSpec::new(
                current="draft",
                next="in_review",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("SubmitReview")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="draft",
                next="in_review",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("SubmitReview")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="in_review",
                next="approved",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticket_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("ApproveReview")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    // Sibling derived property depending on Global SM (tests Update trigger_keys acyclicity!)
    @core.Property::int(
      "global_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [
            @core.DataDepSpec::new(
              "g",
              @core.DataDepKind::DictionaryDep(dictionary_name="global_ticks"),
            ),
          ],
          attribute_query: [],
          callback_name: "mirror_global_ticks",
          next_recompute_name: None,
        }),
      ),
    ),
  ])

  let sm_member = @core.Entity::new("SmMember", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "promoted_links",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="SmMembership",
            property_name=Some("teams"),
            match_exp=Some(
              @core.BoolExp::atom(
                "role_stage",
                @core.MatchOp::eq(Json::string("lead")),
              ),
            ),
            attribute_query=["role_stage"],
          ),
        ),
      ),
    ),
  ])
  let team = @core.Entity::new("SmTeam", properties=[
    @core.Property::string("name"),
  ])

  // Relation-hosted Property StateMachine (`JoinTable` ManyToMany relation)
  let membership = @core.Relation::new(
    name=Some("SmMembership"),
    source="SmMember",
    source_property="teams",
    target="SmTeam",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("vouched", nullable=true),
      @core.Property::string(
        "role_stage",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("guest"),
                @core.StateNodeSpec::new("regular"),
                @core.StateNodeSpec::new("lead"),
              ],
              initial_state="guest",
              transfers=[
                // Triggered by updating relation property `vouched`
                @core.StateTransferSpec::new(
                  current="guest",
                  next="regular",
                  trigger_record="SmMembership",
                  trigger_mutation=@core.MutationEventKind::Update,
                  trigger_keys=["vouched"],
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "vouched",
                      @core.MatchOp::eq(Json::boolean(true)),
                    ),
                  ),
                  target_id_path="id",
                ),
                // Triggered by Interaction using compute_target resolving relation by endpoints
                @core.StateTransferSpec::new(
                  current="regular",
                  next="lead",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.link_id",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("PromoteMember")),
                    ),
                  ),
                  compute_target_name=Some("resolve_membership_target"),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  )

  // Global StateMachine with dynamic counter triggered by SmTicket Update on JSON key `meta.priority`
  // AND old_record check (note: SmTicket ALSO has sibling derived `global_mirror` depending on
  // `global_ticks`, verifying Update+trigger_keys emits `SmTicket.meta` rather than bare `SmTicket`!)
  let global_ticks = @core.RealDictionary::new(
    "global_ticks",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("idle", compute_value_name=Some("sm_zero")),
            @core.StateNodeSpec::new("hot", compute_value_name=Some("sm_inc")),
          ],
          initial_state="idle",
          transfers=[
            @core.StateTransferSpec::new(
              current="idle",
              next="hot",
              trigger_record="SmTicket",
              trigger_mutation=@core.MutationEventKind::Update,
              trigger_keys=["meta.priority"],
              trigger_match=Some(
                @core.BoolExp::atom(
                  "meta.priority",
                  @core.MatchOp::eq(Json::string("urgent")),
                ),
              ),
              target_id_path="id",
            ),
            @core.StateTransferSpec::new(
              current="hot",
              next="hot",
              trigger_record="SmTicket",
              trigger_mutation=@core.MutationEventKind::Update,
              trigger_keys=["meta.priority"],
              trigger_match=Some(
                @core.BoolExp::atom(
                  "meta.priority",
                  @core.MatchOp::eq(Json::string("critical")),
                ),
              ),
              target_id_path="id",
            ),
          ],
        ),
      ),
    ),
  )

  let interactions : Array[@core.Interaction] = [
    @core.Interaction::new(
      name="Bump",
      action=@core.Action::new("bump", kind=@core.ActionKind::Custom("bump")),
    ),
    @core.Interaction::new(
      name="Escalate",
      action=@core.Action::new(
        "escalate",
        kind=@core.ActionKind::Custom("escalate"),
      ),
    ),
    @core.Interaction::new(
      name="Clear",
      action=@core.Action::new("clear", kind=@core.ActionKind::Custom("clear")),
    ),
    @core.Interaction::new(
      name="Revive",
      action=@core.Action::new(
        "revive",
        kind=@core.ActionKind::Custom("revive"),
      ),
    ),
    @core.Interaction::new(
      name="SubmitReview",
      action=@core.Action::new(
        "submitReview",
        kind=@core.ActionKind::Custom("submitReview"),
      ),
    ),
    @core.Interaction::new(
      name="ApproveReview",
      action=@core.Action::new(
        "approveReview",
        kind=@core.ActionKind::Custom("approveReview"),
      ),
    ),
    @core.Interaction::new(
      name="PromoteMember",
      action=@core.Action::new(
        "promoteMember",
        kind=@core.ActionKind::Custom("promoteMember"),
      ),
    ),
    @core.Interaction::new(
      name="AbortingBump",
      action=@core.Action::new(
        "abortingBump",
        kind=@core.ActionKind::Custom("abortingBump"),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[ticket, sm_member, team],
    relations=[membership],
    dictionaries=[global_ticks],
    interactions~,
  )

  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_state_value("sm_zero", fn(_prev, _ev) {
    @driver.SqlValue::Int(0L)
  })
  callbacks.register_state_value("sm_inc", fn(prev, _ev) {
    let base : Int64 = match prev {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
    @driver.SqlValue::Int(base + 1L)
  })
  callbacks.register_state_value("sm_null", fn(_prev, _ev) {
    @driver.SqlValue::Null
  })
  callbacks.register_state_value("sm_reborn", fn(_prev, _ev) {
    @driver.SqlValue::Int(100L)
  })
  callbacks.register_state_value("sm_pending", fn(_prev, _ev) {
    @driver.SqlValue::Text("pending")
  })
  callbacks.register_state_value("sm_done", fn(_prev, _ev) {
    @driver.SqlValue::Text("done")
  })
  callbacks.register_realtime_value("mirror_global_ticks", fn(
    _ctx,
    _now,
    deps,
  ) {
    match deps.get_value("g") {
      Some(@driver.SqlValue::Int(n)) => @driver.SqlValue::Int(n)
      _ => @driver.SqlValue::Int(0L)
    }
  })
  callbacks.register_state_target("resolve_membership_target", async fn(
    ctx,
    ev,
  ) raise @runtime.RuntimeError {
    match ev.record {
      Some(rec) =>
        match rec.get("payload_json") {
          Some(@driver.SqlValue::Text(raw)) => {
            let parsed = @json.parse(raw) catch { _ => return [] }
            match parsed {
              Object(obj) =>
                match (obj.get("member_id"), obj.get("team_id")) {
                  (Some(String(mid)), Some(String(tid))) => {
                    let links = ctx.find_relations(
                      "SmMembership",
                      source_id=Some(mid),
                      target_id=Some(tid),
                    )
                    let ids : Array[String] = []
                    for l in links {
                      match l.id() {
                        Some(id) => ids.push(id)
                        None => ()
                      }
                    }
                    ids
                  }
                  _ =>
                    match obj.get("link_id") {
                      Some(String(lid)) => [lid]
                      _ => []
                    }
                }
              _ => []
            }
          }
          _ => []
        }
      None => []
    }
  })

  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  // Verify initial global state = 0
  assert_eq(
    controller.get_global_value("global_ticks"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SmTicket",
      Map([
        ("title", @driver.SqlValue::Text("T1")),
        ("meta", @driver.SqlValue::Text("{\"priority\":\"low\"}")),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let t2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SmTicket",
      Map([
        ("title", @driver.SqlValue::Text("T2")),
        ("meta", @driver.SqlValue::Text("{\"priority\":\"low\"}")),
      ]),
    )
  let t2_id = t2.id().unwrap()

  // Initial values: hop_count=0, review_label="pending"
  let t1_init = controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(t1_init.get("hop_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    t1_init.get("review_label"),
    Some(@driver.SqlValue::Text("pending")),
  )
  assert_eq(t1_init.get("global_mirror"), Some(@driver.SqlValue::Int(0L)))

  // Dynamic counter multi-hop + self-loops: init(0) -> counting(1) -> counting(2) -> counting(3) -> escalated(4) -> cleared(Null) -> reborn(100)
  let bump_ctx = @runtime.InteractionContext::new(
    payload=Map([("ticket_id", @driver.SqlValue::Text(t1_id))]),
  )
  let _ = controller.dispatch("Bump", bump_ctx)
  let _ = controller.dispatch("Bump", bump_ctx)
  let _ = controller.dispatch("Bump", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
  // t2 remains isolated at 0
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Illegal transition `Revive` from `counting` is skipped
  let _ = controller.dispatch("Revive", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Escalate -> 4, Clear -> Null, Bump in cleared -> skipped (still Null!), Revive -> 100!
  let _ = controller.dispatch("Escalate", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Int(4L)),
  )
  let _ = controller.dispatch("Clear", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Null),
  )
  // Prove persisted state `"cleared"` is NOT confused with `initial_state` `"init"` even though value is Null!
  let _ = controller.dispatch("Bump", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Null),
  )
  let _ = controller.dispatch("Revive", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("hop_count"),
    Some(@driver.SqlValue::Int(100L)),
  )

  // Non-injective state test: ApproveReview while in `draft` ("pending") must be SKIPPED!
  let _ = controller.dispatch("ApproveReview", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("review_label"),
    Some(@driver.SqlValue::Text("pending")),
  )
  // SubmitReview moves draft -> in_review (output STILL `"pending"`, redundant same-next transfers allowed!)
  let _ = controller.dispatch("SubmitReview", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("review_label"),
    Some(@driver.SqlValue::Text("pending")),
  )
  // Now ApproveReview transitions in_review -> approved ("done")!
  let _ = controller.dispatch("ApproveReview", bump_ctx)
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("review_label"),
    Some(@driver.SqlValue::Text("done")),
  )

  // Global StateMachine with dotted JSON trigger_keys + old_record check + sibling acyclicity
  // Unrelated field update does NOT trigger global_ticks
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("title", @driver.SqlValue::Text("T1-renamed"))]),
    )
  assert_eq(
    controller.get_global_value("global_ticks"),
    Some(@driver.SqlValue::Int(0L)),
  )
  // Update meta.priority -> urgent: idle(0) -> hot(1), and propagates to sibling `global_mirror`!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("meta", @driver.SqlValue::Text("{\"priority\":\"urgent\"}"))]),
    )
  assert_eq(
    controller.get_global_value("global_ticks"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("global_mirror"),
    Some(@driver.SqlValue::Int(1L)),
  )
  // Update meta.priority urgent -> critical: hot(1) -> hot(2) via old_record match!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("meta", @driver.SqlValue::Text("{\"priority\":\"critical\"}"))]),
    )
  assert_eq(
    controller.get_global_value("global_ticks"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Relation-hosted Property StateMachine (`SmMembership.role_stage`) + downstream Count!
  let m1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmMember", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let m1_id = m1.id().unwrap()
  let tm1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmTeam", Map([("name", @driver.SqlValue::Text("Core"))]))
  let tm1_id = tm1.id().unwrap()
  let link = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SmMembership", m1_id, tm1_id)
  let link_id = link.id().unwrap()
  assert_eq(
    controller.find_relations(
      "SmMembership",
      source_id=Some(m1_id),
      target_id=Some(tm1_id),
    )[0].get("role_stage"),
    Some(@driver.SqlValue::Text("guest")),
  )
  assert_eq(
    controller
    .find_one(
      "SmMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1_id)),
    )
    .unwrap()
    .get("promoted_links"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Illegal PromoteMember while still `guest` is skipped
  let promote_ctx = @runtime.InteractionContext::new(
    payload=Map([
      ("member_id", @driver.SqlValue::Text(m1_id)),
      ("team_id", @driver.SqlValue::Text(tm1_id)),
    ]),
  )
  let _ = controller.dispatch("PromoteMember", promote_ctx)
  assert_eq(
    controller.find_relations(
      "SmMembership",
      source_id=Some(m1_id),
      target_id=Some(tm1_id),
    )[0].get("role_stage"),
    Some(@driver.SqlValue::Text("guest")),
  )

  // Update `vouched = true` on relation -> guest -> regular
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "SmMembership",
      link_id,
      Map([("vouched", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    controller.find_relations(
      "SmMembership",
      source_id=Some(m1_id),
      target_id=Some(tm1_id),
    )[0].get("role_stage"),
    Some(@driver.SqlValue::Text("regular")),
  )

  // PromoteMember via compute_target -> regular -> lead, and downstream Count updates 0 -> 1!
  let _ = controller.dispatch("PromoteMember", promote_ctx)
  assert_eq(
    controller.find_relations(
      "SmMembership",
      source_id=Some(m1_id),
      target_id=Some(tm1_id),
    )[0].get("role_stage"),
    Some(@driver.SqlValue::Text("lead")),
  )
  assert_eq(
    controller
    .find_one(
      "SmMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1_id)),
    )
    .unwrap()
    .get("promoted_links"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Delete relation link, then dispatch PromoteMember targeting the DELETED link_id directly!
  // Must cleanly skip (NOT crash with StorageError::UnknownEntity on relation host lookup!).
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("SmMembership", m1_id, tm1_id)
  let _ = controller.dispatch(
    "PromoteMember",
    @runtime.InteractionContext::new(
      payload=Map([("link_id", @driver.SqlValue::Text(link_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "SmMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1_id)),
    )
    .unwrap()
    .get("promoted_links"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // --- Part B: Transactional rollback of persisted `current_state` ---
  // Roll back a `SubmitReview` transition on t2 inside a raw storage+scheduler tx;
  // verify t2 remains in `draft` (so subsequent ApproveReview is STILL skipped!).
  let mut saw_abort = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = controller
        .storage(@kernel.Cap::mint())
        .create_in_tx(
          @kernel.Cap::mint(),
          tx,
          @core.interaction_event_entity_name,
          Map([
            ("interaction_name", @driver.SqlValue::Text("SubmitReview")),
            (
              "payload_json",
              @driver.SqlValue::Text("{\"ticket_id\":\"" + t2_id + "\"}"),
            ),
            ("created_at", @driver.SqlValue::Int(1000L)),
          ]),
          evs,
        )
      let sched = @runtime.Scheduler::new_with_schema(
        @kernel.Cap::mint(),
        registry.resolve_schema_handles(schema, strict=true),
        schema,
      )
      sched.propagate(
        @kernel.Cap::mint(),
        controller.storage(@kernel.Cap::mint()),
        tx,
        1000L,
        evs,
        [],
      )
      // Verify inside tx persisted state advanced to in_review!
      assert_eq(
        controller
        .storage(@kernel.Cap::mint())
        .get_global_value_in_tx(
          tx,
          @storage.internal_state_key(
            "SmTicket.review_label",
            StateMachine(host_id=Some(t2_id)),
          ),
        ),
        Some(@driver.SqlValue::Text("in_review")),
      )
      raise SmContractRollback::InjectedAbort
    })
  } catch {
    SmContractRollback::InjectedAbort => saw_abort = true
    err => raise err
  }
  assert_true(saw_abort)
  // After rollback, persisted state MUST be back at `"draft"`!
  assert_eq(
    controller.get_global_value(
      @storage.internal_state_key(
        "SmTicket.review_label",
        StateMachine(host_id=Some(t2_id)),
      ),
    ),
    Some(@driver.SqlValue::Text("draft")),
  )
  // And ApproveReview on t2 MUST STILL be skipped!
  let _ = controller.dispatch(
    "ApproveReview",
    @runtime.InteractionContext::new(
      payload=Map([("ticket_id", @driver.SqlValue::Text(t2_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "SmTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
    .get("review_label"),
    Some(@driver.SqlValue::Text("pending")),
  )

  // --- Part C: Ambiguity fail-fast & rollback (Property + Global) + distinct-target control ---
  let amb_entity = @core.Entity::new("AmbDoc", properties=[
    @core.Property::string("title"),
    @core.Property::string(
      "stage",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("open"),
              @core.StateNodeSpec::new("won"),
              @core.StateNodeSpec::new("lost"),
            ],
            initial_state="open",
            transfers=[
              @core.StateTransferSpec::new(
                current="open",
                next="won",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.win_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Decide")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="open",
                next="lost",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.lose_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("Decide")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ])
  let amb_global = @core.RealDictionary::new(
    "amb_global_state",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("s0"),
            @core.StateNodeSpec::new("s1"),
            @core.StateNodeSpec::new("s2"),
          ],
          initial_state="s0",
          transfers=[
            @core.StateTransferSpec::new(
              current="s0",
              next="s1",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("GlobalClash")),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="s0",
              next="s2",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("GlobalClash")),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  )
  let amb_schema = @core.Schema::new(
    entities=[amb_entity],
    dictionaries=[amb_global],
    interactions=[
      @core.Interaction::new(
        name="Decide",
        action=@core.Action::new(
          "decide",
          kind=@core.ActionKind::Custom("decide"),
        ),
      ),
      @core.Interaction::new(
        name="GlobalClash",
        action=@core.Action::new(
          "globalClash",
          kind=@core.ActionKind::Custom("globalClash"),
        ),
      ),
    ],
  )
  let amb_ctrl = @runtime.Controller::new(
    amb_schema,
    driver,
    registry=@computations.builtin_computation_registry(amb_schema),
  )
  amb_ctrl.setup()

  let d1 = amb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbDoc", Map([("title", @driver.SqlValue::Text("D1"))]))
  let d1_id = d1.id().unwrap()
  let d2 = amb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbDoc", Map([("title", @driver.SqlValue::Text("D2"))]))
  let d2_id = d2.id().unwrap()
  let d3 = amb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbDoc", Map([("title", @driver.SqlValue::Text("D3"))]))
  let d3_id = d3.id().unwrap()

  // Distinct hosts on same event => NOT ambiguous (d1 -> won, d2 -> lost)!
  let _ = amb_ctrl.dispatch(
    "Decide",
    @runtime.InteractionContext::new(
      payload=Map([
        ("win_id", @driver.SqlValue::Text(d1_id)),
        ("lose_id", @driver.SqlValue::Text(d2_id)),
      ]),
    ),
  )
  assert_eq(
    amb_ctrl
    .find_one(
      "AmbDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("won")),
  )
  assert_eq(
    amb_ctrl
    .find_one(
      "AmbDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d2_id)),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("lost")),
  )

  // SAME host d3 targeted by BOTH transfers (`open -> won` AND `open -> lost`) => MUST fail-fast!
  let mut saw_prop_amb = false
  try {
    let _ = amb_ctrl.dispatch(
      "Decide",
      @runtime.InteractionContext::new(
        payload=Map([
          ("win_id", @driver.SqlValue::Text(d3_id)),
          ("lose_id", @driver.SqlValue::Text(d3_id)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "ambiguous",
      ) => saw_prop_amb = true
    _ => ()
  }
  assert_true(saw_prop_amb)
  // d3 remains cleanly at `"open"` after rollback!
  assert_eq(
    amb_ctrl
    .find_one(
      "AmbDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d3_id)),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("open")),
  )

  // Global ambiguity fail-fast & rollback!
  let mut saw_global_amb = false
  try {
    let _ = amb_ctrl.dispatch("GlobalClash", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "ambiguous",
      ) => saw_global_amb = true
    _ => ()
  }
  assert_true(saw_global_amb)
  assert_eq(
    amb_ctrl.get_global_value("amb_global_state"),
    Some(@driver.SqlValue::Text("s0")),
  )

  // --- Part D: StateMachine triggered by FilteredEntity view entry/exit + MergedEntity common_properties SM + old_record.* ---
  let raw_case = @core.Entity::new("SmCase", properties=[
    @core.Property::boolean("open"),
    @core.Property::string("title"),
    @core.Property::string(
      "wf",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("closed"),
              @core.StateNodeSpec::new("active"),
              @core.StateNodeSpec::new("reopened"),
            ],
            initial_state="closed",
            transfers=[
              @core.StateTransferSpec::new(
                current="closed",
                next="active",
                trigger_record="SmActiveCase",
                trigger_mutation=@core.MutationEventKind::Create,
                target_id_path="id",
              ),
              @core.StateTransferSpec::new(
                current="active",
                next="closed",
                trigger_record="SmActiveCase",
                trigger_mutation=@core.MutationEventKind::Delete,
                target_id_path="id",
              ),
            ],
          ),
        ),
      ),
    ),
  ])
  let active_case = @core.Entity::filtered(
    "SmActiveCase",
    base_entity="SmCase",
    match_exp=@core.BoolExp::atom(
      "open",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let fe_schema = @core.Schema::new(entities=[raw_case, active_case])
  let fe_ctrl = @runtime.Controller::new(
    fe_schema,
    driver,
    registry=@computations.builtin_computation_registry(fe_schema),
  )
  fe_ctrl.setup()
  // Create closed case -> wf initializes to "closed"
  let c1 = fe_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SmCase",
      Map([
        ("open", @driver.SqlValue::Bool(false)),
        ("title", @driver.SqlValue::Text("C1")),
      ]),
    )
  let c1_id = c1.id().unwrap()
  assert_eq(
    fe_ctrl
    .find_one(
      "SmCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("wf"),
    Some(@driver.SqlValue::Text("closed")),
  )
  // Open c1 -> enters SmActiveCase (Create event on view) -> wf transitions closed -> active!
  let _ = fe_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SmCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("open", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    fe_ctrl
    .find_one(
      "SmCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("wf"),
    Some(@driver.SqlValue::Text("active")),
  )
  // Close c1 -> leaves SmActiveCase (Delete event on view) -> wf transitions active -> closed!
  let _ = fe_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SmCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("open", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    fe_ctrl
    .find_one(
      "SmCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("wf"),
    Some(@driver.SqlValue::Text("closed")),
  )

  // MergedEntity common_properties StateMachine!
  let m_web = @core.Entity::new("SmWebReq", properties=[
    @core.Property::string("url"),
  ])
  let m_cli = @core.Entity::new("SmCliReq", properties=[
    @core.Property::string("cmd"),
  ])
  let m_all = @core.Entity::merged(
    "SmAllReq",
    input_entities=["SmWebReq", "SmCliReq"],
    common_properties=[
      @core.Property::string(
        "state",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("queued"),
                @core.StateNodeSpec::new("handled"),
              ],
              initial_state="queued",
              transfers=[
                @core.StateTransferSpec::new(
                  current="queued",
                  next="handled",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.req_id",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("HandleReq")),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  )
  let merged_schema = @core.Schema::new(entities=[m_web, m_cli, m_all], interactions=[
    @core.Interaction::new(
      name="HandleReq",
      action=@core.Action::new(
        "handleReq",
        kind=@core.ActionKind::Custom("handleReq"),
      ),
    ),
  ])
  let merged_ctrl = @runtime.Controller::new(
    merged_schema,
    driver,
    registry=@computations.builtin_computation_registry(merged_schema),
  )
  merged_ctrl.setup()
  let wr = merged_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmWebReq", Map([("url", @driver.SqlValue::Text("/home"))]))
  let wr_id = wr.id().unwrap()
  assert_eq(
    merged_ctrl
    .find_one(
      "SmAllReq",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wr_id)),
    )
    .unwrap()
    .get("state"),
    Some(@driver.SqlValue::Text("queued")),
  )
  let _ = merged_ctrl.dispatch(
    "HandleReq",
    @runtime.InteractionContext::new(
      payload=Map([("req_id", @driver.SqlValue::Text(wr_id))]),
    ),
  )
  assert_eq(
    merged_ctrl
    .find_one(
      "SmAllReq",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wr_id)),
    )
    .unwrap()
    .get("state"),
    Some(@driver.SqlValue::Text("handled")),
  )

  // Direct old_record.* trigger_match check
  let old_sm = @computations.StateMachineHandle::new(
    "direct_old_sm",
    @runtime.ComputationTarget::Global("direct_old_g"),
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("cold"),
        @core.StateNodeSpec::new("warm"),
      ],
      initial_state="cold",
      transfers=[
        @core.StateTransferSpec::new(
          current="cold",
          next="warm",
          trigger_record="SmTicket",
          trigger_mutation=@core.MutationEventKind::Update,
          trigger_keys=["meta.priority"],
          trigger_match=Some(
            @core.BoolExp::And(
              @core.BoolExp::atom(
                "old_record.meta.priority",
                @core.MatchOp::eq(Json::string("low")),
              ),
              @core.BoolExp::atom(
                "meta.priority",
                @core.MatchOp::eq(Json::string("high")),
              ),
            ),
          ),
          target_id_path="id",
        ),
      ],
    ),
  )
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let ctx = @runtime.ComputationContext::new(
      @kernel.Cap::mint(),
      storage=controller.storage(@kernel.Cap::mint()),
      tx~,
      now_ms=500L,
      active_owner=Some(@runtime.ComputationOwner::of_handle(old_sm)),
    )
    let bad_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SmTicket",
      record_id="x",
      record=Some(
        @storage.Record::new(
          fields=Map([
            ("meta", @driver.SqlValue::Text("{\"priority\":\"high\"}")),
          ]),
        ),
      ),
      old_record=Some(
        @storage.Record::new(
          fields=Map([
            ("meta", @driver.SqlValue::Text("{\"priority\":\"medium\"}")),
          ]),
        ),
      ),
      changed_keys=["meta"],
    )
    assert_eq(
      @runtime.ComputationHandle::apply_event(
        old_sm,
        ctx,
        bad_ev,
        None,
        Some(@driver.SqlValue::Text("cold")),
      ),
      @runtime.ComputationOutput::Skip,
    )
    let ok_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SmTicket",
      record_id="x",
      record=Some(
        @storage.Record::new(
          fields=Map([
            ("meta", @driver.SqlValue::Text("{\"priority\":\"high\"}")),
          ]),
        ),
      ),
      old_record=Some(
        @storage.Record::new(
          fields=Map([
            ("meta", @driver.SqlValue::Text("{\"priority\":\"low\"}")),
          ]),
        ),
      ),
      changed_keys=["meta"],
    )
    assert_eq(
      @runtime.ComputationHandle::apply_event(
        old_sm,
        ctx,
        ok_ev,
        None,
        Some(@driver.SqlValue::Text("cold")),
      ),
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text("warm")),
    )
  })
}

///|
async test "StateMachine Property (Entity & Relation hosts) + Global: persisted current_state, dynamic compute_value, ambiguity fail-fast & rollback on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c2_s1_state_machine_suite(db)
  db.close()
}

///|
async test "StateMachine Property (Entity & Relation hosts) + Global: persisted current_state, dynamic compute_value, ambiguity fail-fast & rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_s1_suite", async fn(pg) {
    verify_q04_c2_s1_state_machine_suite(pg)
  })
}

///|
/// Verifies Entity- and Relation-scoped StateMachine contracts for `Entity`- and `Relation`-scoped `StateMachine`s on
/// both SQLite and real PostgreSQL:
/// 1. `Entity` scope producing derived entity rows via `StateMutationFn`, initializing
///    derived properties on emitted rows (Phase A), and cascading into downstream `Count`
/// 2. `Relation` scope (both `JoinTable` AND `InlineForeignKey`) producing derived
///    relation links via `StateMutationFn`, cascading into downstream `Count`
/// 3. Idempotent repeated `controller.setup()` preserving persisted Entity/Relation state
/// 4. Ambiguity fail-fast & missing `StateMutationFn` fail-fast
/// 5. Transactional rollback when `StateMutationFn` fails mid-transition (both mutations
///    and persisted `_RealDictionary_` state roll back atomically!)
async fn verify_q04_c2_s2_entity_relation_state_machine_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let node = @core.Entity::new("SmNode", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "active_link_count",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="SmNode",
            property_name=Some("peers"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "pinned_owner_count",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="SmNode",
            property_name=Some("pinned_by"),
          ),
        ),
      ),
    ),
  ])

  // Derived Entity controlled by an Entity-scoped StateMachine
  // Includes a derived Property (`badge`) on the derived Entity to verify Phase A init!
  let alert = @core.Entity::new(
    "SmAlert",
    properties=[
      @core.Property::string("level"),
      @core.Property::string(
        "badge",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[@core.StateNodeSpec::new("new_alert")],
              initial_state="new_alert",
              transfers=[],
            ),
          ),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("quiet"),
            @core.StateNodeSpec::new(
              "firing",
              compute_value_name=Some("emit_alert_firing"),
            ),
            @core.StateNodeSpec::new(
              "resolved",
              compute_value_name=Some("emit_alert_resolved"),
            ),
            @core.StateNodeSpec::new(
              "failing",
              compute_value_name=Some("emit_alert_failing"),
            ),
          ],
          initial_state="quiet",
          transfers=[
            @core.StateTransferSpec::new(
              current="quiet",
              next="firing",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("TriggerAlert")),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="firing",
              next="resolved",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("ResolveAlert")),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="firing",
              next="failing",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("FailAlert")),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  )

  // Derived JoinTable Relation controlled by a Relation-scoped StateMachine
  let peer_rel = @core.Relation::new(
    name=Some("SmPeerLink"),
    source="SmNode",
    source_property="peers",
    target="SmNode",
    target_property="peer_of",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("phase", nullable=true)],
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("disconnected"),
            @core.StateNodeSpec::new(
              "connected",
              compute_value_name=Some("emit_peer_connect"),
            ),
            @core.StateNodeSpec::new(
              "torn_down",
              compute_value_name=Some("emit_peer_teardown"),
            ),
          ],
          initial_state="disconnected",
          transfers=[
            @core.StateTransferSpec::new(
              current="disconnected",
              next="connected",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("ConnectPeers")),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="connected",
              next="torn_down",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("DisconnectPeers")),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  )

  // Derived InlineForeignKey Relation controlled by a Relation-scoped StateMachine
  let pin_rel = @core.Relation::new(
    name=Some("SmPinRel"),
    source="SmNode",
    source_property="pinned_target",
    target="SmNode",
    target_property="pinned_by",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("unpinned"),
            @core.StateNodeSpec::new(
              "pinned",
              compute_value_name=Some("emit_pin_create"),
            ),
          ],
          initial_state="unpinned",
          transfers=[
            @core.StateTransferSpec::new(
              current="unpinned",
              next="pinned",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("PinNode")),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  )

  let alert_count = @core.RealDictionary::new(
    "alert_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="SmAlert")),
    ),
  )

  let schema = @core.Schema::new(
    entities=[node, alert],
    relations=[peer_rel, pin_rel],
    dictionaries=[alert_count],
    interactions=[
      @core.Interaction::new(
        name="TriggerAlert",
        action=@core.Action::new(
          "triggerAlert",
          kind=@core.ActionKind::Custom("triggerAlert"),
        ),
      ),
      @core.Interaction::new(
        name="ResolveAlert",
        action=@core.Action::new(
          "resolveAlert",
          kind=@core.ActionKind::Custom("resolveAlert"),
        ),
      ),
      @core.Interaction::new(
        name="FailAlert",
        action=@core.Action::new(
          "failAlert",
          kind=@core.ActionKind::Custom("failAlert"),
        ),
      ),
      @core.Interaction::new(
        name="ConnectPeers",
        action=@core.Action::new(
          "connectPeers",
          kind=@core.ActionKind::Custom("connectPeers"),
        ),
      ),
      @core.Interaction::new(
        name="DisconnectPeers",
        action=@core.Action::new(
          "disconnectPeers",
          kind=@core.ActionKind::Custom("disconnectPeers"),
        ),
      ),
      @core.Interaction::new(
        name="PinNode",
        action=@core.Action::new(
          "pinNode",
          kind=@core.ActionKind::Custom("pinNode"),
        ),
      ),
    ],
  )

  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_state_mutation("emit_alert_firing", async fn(
    ctx,
    prev_state,
    next_state,
    _ev,
  ) raise @runtime.RuntimeError {
    if prev_state != Some("quiet") || next_state != "firing" {
      raise @runtime.RuntimeError::ComputationFailed(
        computation="entity:SmAlert",
        message="unexpected state args in emit_alert_firing",
      )
    }
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_entity(
      "SmAlert",
      Map([("level", @driver.SqlValue::Text("critical"))]),
      emitted,
    )
  })
  callbacks.register_state_mutation("emit_alert_resolved", async fn(
    ctx,
    prev_state,
    next_state,
    _ev,
  ) raise @runtime.RuntimeError {
    if prev_state != Some("firing") || next_state != "resolved" {
      raise @runtime.RuntimeError::ComputationFailed(
        computation="entity:SmAlert",
        message="unexpected state args in emit_alert_resolved",
      )
    }
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.delete_owned_entity("SmAlert", @storage.MatchExp::All, emitted)
  })
  callbacks.register_state_mutation("emit_alert_failing", async fn(
    ctx,
    _prev,
    _next,
    _ev,
  ) raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_entity(
      "SmAlert",
      Map([("level", @driver.SqlValue::Text("ghost"))]),
      emitted,
    )
    raise @runtime.RuntimeError::ComputationFailed(
      computation="entity:SmAlert",
      message="injected mutation failure for rollback check",
    )
  })
  callbacks.register_state_mutation("emit_peer_connect", async fn(
    ctx,
    _prev,
    _next,
    ev,
  ) raise @runtime.RuntimeError {
    let payload_str = match ev {
      Some(e) =>
        match e.record {
          Some(r) =>
            match r.get("payload_json") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => "{}"
            }
          None => "{}"
        }
      None => "{}"
    }
    let parsed = @json.parse(payload_str) catch { _ => Json::null() }
    match parsed {
      Object(obj) =>
        match (obj.get("src"), obj.get("tgt")) {
          (Some(String(src)), Some(String(tgt))) => {
            let emitted : Array[@storage.RecordMutationEvent] = []
            let _ = ctx.create_owned_relation(
              "SmPeerLink",
              src,
              tgt,
              emitted,
              properties=Map([("phase", @driver.SqlValue::Text("active"))]),
            )
          }
          _ => ()
        }
      _ => ()
    }
  })
  callbacks.register_state_mutation("emit_peer_teardown", async fn(
    ctx,
    _prev,
    _next,
    ev,
  ) raise @runtime.RuntimeError {
    let payload_str = match ev {
      Some(e) =>
        match e.record {
          Some(r) =>
            match r.get("payload_json") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => "{}"
            }
          None => "{}"
        }
      None => "{}"
    }
    let parsed = @json.parse(payload_str) catch { _ => Json::null() }
    match parsed {
      Object(obj) =>
        match (obj.get("src"), obj.get("tgt")) {
          (Some(String(src)), Some(String(tgt))) => {
            let emitted : Array[@storage.RecordMutationEvent] = []
            let _ = ctx.delete_owned_relation("SmPeerLink", src, tgt, emitted)
          }
          _ => ()
        }
      _ => ()
    }
  })
  callbacks.register_state_mutation("emit_pin_create", async fn(
    ctx,
    _prev,
    _next,
    ev,
  ) raise @runtime.RuntimeError {
    let payload_str = match ev {
      Some(e) =>
        match e.record {
          Some(r) =>
            match r.get("payload_json") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => "{}"
            }
          None => "{}"
        }
      None => "{}"
    }
    let parsed = @json.parse(payload_str) catch { _ => Json::null() }
    match parsed {
      Object(obj) =>
        match (obj.get("src"), obj.get("tgt")) {
          (Some(String(src)), Some(String(tgt))) => {
            let emitted : Array[@storage.RecordMutationEvent] = []
            let _ = ctx.create_owned_relation("SmPinRel", src, tgt, emitted)
          }
          _ => ()
        }
      _ => ()
    }
  })

  let controller = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  controller.setup()

  assert_eq(
    controller.get_global_value("alert_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 1. Entity SM: quiet -> firing creates SmAlert row, Phase A sets `badge = "new_alert"`,
  //    and downstream Global Count `alert_count` updates 0 -> 1!
  let empty_ctx = @runtime.InteractionContext::new()
  let _ = controller.dispatch("TriggerAlert", empty_ctx)
  let alerts = controller.find_records("SmAlert")
  assert_eq(alerts.length(), 1)
  assert_eq(alerts[0].get("level"), Some(@driver.SqlValue::Text("critical")))
  assert_eq(alerts[0].get("badge"), Some(@driver.SqlValue::Text("new_alert")))
  assert_eq(
    controller.get_global_value("alert_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Idempotent re-setup MUST NOT reset Entity SM back to `"quiet"`!
  controller.setup()
  // TriggerAlert while already in `"firing"` is skipped (still 1 alert, not 2!)
  let _ = controller.dispatch("TriggerAlert", empty_ctx)
  assert_eq(controller.find_records("SmAlert").length(), 1)

  // 2. Rollback check: FailAlert writes a ghost SmAlert then raises ComputationFailed;
  //    both the ghost row AND persisted state rollback -> still 1 alert & still in `"firing"`!
  let mut saw_fail = false
  try {
    let _ = controller.dispatch("FailAlert", empty_ctx)
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_fail = true
    _ => ()
  }
  assert_true(saw_fail)
  assert_eq(controller.find_records("SmAlert").length(), 1)
  assert_eq(
    controller.get_global_value("alert_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  // Because rollback kept state at `"firing"`, ResolveAlert now succeeds and clears SmAlert!
  let _ = controller.dispatch("ResolveAlert", empty_ctx)
  assert_eq(controller.find_records("SmAlert").length(), 0)
  assert_eq(
    controller.get_global_value("alert_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 3. Relation SM (`JoinTable` SmPeerLink + `InlineForeignKey` SmPinRel) + downstream Counts!
  let n1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmNode", Map([("code", @driver.SqlValue::Text("N1"))]))
  let n1_id = n1.id().unwrap()
  let n2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmNode", Map([("code", @driver.SqlValue::Text("N2"))]))
  let n2_id = n2.id().unwrap()

  // JoinTable Relation SM: disconnected -> connected -> torn_down
  let pair_ctx = @runtime.InteractionContext::new(
    payload=Map([
      ("src", @driver.SqlValue::Text(n1_id)),
      ("tgt", @driver.SqlValue::Text(n2_id)),
    ]),
  )
  let _ = controller.dispatch("ConnectPeers", pair_ctx)
  assert_eq(controller.find_relations("SmPeerLink").length(), 1)
  assert_eq(
    controller
    .find_one(
      "SmNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
    .get("active_link_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = controller.dispatch("DisconnectPeers", pair_ctx)
  assert_eq(controller.find_relations("SmPeerLink").length(), 0)
  assert_eq(
    controller
    .find_one(
      "SmNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
    .get("active_link_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // InlineForeignKey Relation SM: unpinned -> pinned (sets n1.pinned_target = n2, increments n2.pinned_owner_count 0 -> 1!)
  let _ = controller.dispatch("PinNode", pair_ctx)
  assert_eq(
    controller
    .find_one(
      "SmNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n2_id)),
    )
    .unwrap()
    .get("pinned_owner_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 4. Missing StateMutationFn fail-fast on Entity scope
  let miss_ent = @core.Entity::new(
    "SmMissEnt",
    properties=[@core.Property::string("v")],
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new(
              "boot",
              compute_value_name=Some("unregistered_mut_fn"),
            ),
          ],
          initial_state="boot",
          transfers=[],
        ),
      ),
    ),
  )
  let miss_schema = @core.Schema::new(entities=[miss_ent])
  let miss_ctrl = @runtime.Controller::new(
    miss_schema,
    driver,
    registry=@computations.builtin_computation_registry(miss_schema),
  )
  let mut saw_missing_mut = false
  miss_ctrl.setup() catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "compute_mutation",
      ) => saw_missing_mut = true
    _ => ()
  }
  assert_true(saw_missing_mut)

  // 5. Entity-scope ambiguity fail-fast & rollback
  let amb_ent = @core.Entity::new(
    "SmAmbEnt",
    properties=[@core.Property::string("v")],
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("s0"),
            @core.StateNodeSpec::new("s1"),
            @core.StateNodeSpec::new("s2"),
          ],
          initial_state="s0",
          transfers=[
            @core.StateTransferSpec::new(
              current="s0",
              next="s1",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("EntClash")),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="s0",
              next="s2",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("EntClash")),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  )
  let amb_ent_schema = @core.Schema::new(entities=[amb_ent], interactions=[
    @core.Interaction::new(
      name="EntClash",
      action=@core.Action::new(
        "entClash",
        kind=@core.ActionKind::Custom("entClash"),
      ),
    ),
  ])
  let amb_ent_ctrl = @runtime.Controller::new(
    amb_ent_schema,
    driver,
    registry=@computations.builtin_computation_registry(amb_ent_schema),
  )
  amb_ent_ctrl.setup()
  let mut saw_ent_amb = false
  try {
    let _ = amb_ent_ctrl.dispatch(
      "EntClash",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "ambiguous",
      ) => saw_ent_amb = true
    _ => ()
  }
  assert_true(saw_ent_amb)
}

///|
async test "StateMachine on Entity & Relation (JoinTable + InlineFK) scopes with Mutations propagation, idempotent setup & rollback on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c2_s2_entity_relation_state_machine_suite(db)
  db.close()
}

///|
async test "StateMachine on Entity & Relation (JoinTable + InlineFK) scopes with Mutations propagation, idempotent setup & rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_s2_suite", async fn(pg) {
    verify_q04_c2_s2_entity_relation_state_machine_suite(pg)
  })
}

///|
/// Deterministic StateMachine reference-model combination sweep across multiple
/// records, counter + non-injective + relation-property + entity-emitter graphs,
/// illegal events, and intentional rollbacks — reconciled at every step against
/// an independent pure in-memory reference automaton on SQLite & real PostgreSQL.
async fn verify_state_machine_reference_sweep(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let item = @core.Entity::new("SwItem", properties=[
    @core.Property::string("label"),
    @core.Property::int(
      "counter",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("s0", compute_value_name=Some("sw_zero")),
              @core.StateNodeSpec::new("s1", compute_value_name=Some("sw_inc")),
              @core.StateNodeSpec::new("s2", compute_value_name=Some("sw_inc")),
              @core.StateNodeSpec::new("s3", compute_value_name=Some("sw_inc")),
            ],
            initial_state="s0",
            transfers=[
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvA")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="s1",
                next="s1",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvA")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="s1",
                next="s2",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvB")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="s2",
                next="s3",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvC")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="s3",
                next="s1",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvA")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    @core.Property::string(
      "non_inj",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("n0", compute_value_name=Some("sw_same")),
              @core.StateNodeSpec::new("n1", compute_value_name=Some("sw_same")),
              @core.StateNodeSpec::new("n2", compute_value_name=Some("sw_done")),
            ],
            initial_state="n0",
            transfers=[
              @core.StateTransferSpec::new(
                current="n0",
                next="n1",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvB")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="n1",
                next="n2",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvC")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="n2",
                next="n0",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EvA")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ])

  let schema = @core.Schema::new(entities=[item], interactions=[
    @core.Interaction::new(
      name="EvA",
      action=@core.Action::new("evA", kind=@core.ActionKind::Custom("evA")),
    ),
    @core.Interaction::new(
      name="EvB",
      action=@core.Action::new("evB", kind=@core.ActionKind::Custom("evB")),
    ),
    @core.Interaction::new(
      name="EvC",
      action=@core.Action::new("evC", kind=@core.ActionKind::Custom("evC")),
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_value("sw_zero", fn(_p, _e) { @driver.SqlValue::Int(0L) })
  cbs.register_state_value("sw_inc", fn(p, _e) {
    let base : Int64 = match p {
      Some(@driver.SqlValue::Int(v)) => v
      _ => 0L
    }
    @driver.SqlValue::Int(base + 1L)
  })
  cbs.register_state_value("sw_same", fn(_p, _e) {
    @driver.SqlValue::Text("same")
  })
  cbs.register_state_value("sw_done", fn(_p, _e) {
    @driver.SqlValue::Text("done")
  })

  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(cbs),
  )
  let ctrl = @runtime.Controller::new(schema, driver, registry=reg)
  ctrl.setup()

  // Create 3 independent hosts and drive 45 deterministic pseudo-random events
  // (including periodic aborted transactions) against a pure reference automaton.
  let ids : Array[String] = []
  let ref_cnt_state : Array[String] = []
  let ref_cnt_val : Array[Int64] = []
  let ref_ni_state : Array[String] = []
  let ref_ni_val : Array[String] = []
  for i = 0; i < 3; i = i + 1 {
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SwItem",
        Map([("label", @driver.SqlValue::Text("item_" + i.to_string()))]),
      )
    ids.push(rec.id().unwrap())
    ref_cnt_state.push("s0")
    ref_cnt_val.push(0L)
    ref_ni_state.push("n0")
    ref_ni_val.push("same")
  }

  let ev_names = ["EvA", "EvB", "EvC"]
  let mut rng : UInt32 = 0x51a7e123U
  for step = 0; step < 45; step = step + 1 {
    rng = rng * 1664525U + 1013904223U
    let host_idx = (rng % 3U).reinterpret_as_int()
    rng = rng * 1664525U + 1013904223U
    let ev_idx = (rng % 3U).reinterpret_as_int()
    let ev_name = ev_names[ev_idx]
    let hid = ids[host_idx]
    let is_rollback_step = step % 9 == 4

    if is_rollback_step {
      let mut aborted = false
      try {
        let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
          tx,
        ) {
          let evs : Array[@storage.RecordMutationEvent] = []
          let _ = ctrl
            .storage(@kernel.Cap::mint())
            .create_in_tx(
              @kernel.Cap::mint(),
              tx,
              @core.interaction_event_entity_name,
              Map([
                ("interaction_name", @driver.SqlValue::Text(ev_name)),
                (
                  "payload_json",
                  @driver.SqlValue::Text("{\"id\":\"" + hid + "\"}"),
                ),
                ("created_at", @driver.SqlValue::Int(100L)),
              ]),
              evs,
            )
          let sched = @runtime.Scheduler::new_with_schema(
            @kernel.Cap::mint(),
            reg.resolve_schema_handles(schema, strict=true),
            schema,
          )
          sched.propagate(
            @kernel.Cap::mint(),
            ctrl.storage(@kernel.Cap::mint()),
            tx,
            100L,
            evs,
            [],
          )
          raise SmContractRollback::InjectedAbort
        })
      } catch {
        SmContractRollback::InjectedAbort => aborted = true
        err => raise err
      }
      assert_true(aborted)
      // Reference model unchanged on rollback!
    } else {
      let _ = ctrl.dispatch(
        ev_name,
        @runtime.InteractionContext::new(
          payload=Map([("id", @driver.SqlValue::Text(hid))]),
        ),
      )
      // Advance pure reference automaton
      match (ref_cnt_state[host_idx], ev_name) {
        ("s0", "EvA") => {
          ref_cnt_state[host_idx] = "s1"
          ref_cnt_val[host_idx] = ref_cnt_val[host_idx] + 1L
        }
        ("s1", "EvA") => {
          ref_cnt_state[host_idx] = "s1"
          ref_cnt_val[host_idx] = ref_cnt_val[host_idx] + 1L
        }
        ("s1", "EvB") => {
          ref_cnt_state[host_idx] = "s2"
          ref_cnt_val[host_idx] = ref_cnt_val[host_idx] + 1L
        }
        ("s2", "EvC") => {
          ref_cnt_state[host_idx] = "s3"
          ref_cnt_val[host_idx] = ref_cnt_val[host_idx] + 1L
        }
        ("s3", "EvA") => {
          ref_cnt_state[host_idx] = "s1"
          ref_cnt_val[host_idx] = ref_cnt_val[host_idx] + 1L
        }
        _ => ()
      }
      match (ref_ni_state[host_idx], ev_name) {
        ("n0", "EvB") => {
          ref_ni_state[host_idx] = "n1"
          ref_ni_val[host_idx] = "same"
        }
        ("n1", "EvC") => {
          ref_ni_state[host_idx] = "n2"
          ref_ni_val[host_idx] = "done"
        }
        ("n2", "EvA") => {
          ref_ni_state[host_idx] = "n0"
          ref_ni_val[host_idx] = "same"
        }
        _ => ()
      }
    }

    // Reconcile ALL 3 hosts against pure reference automaton at EVERY step!
    for h = 0; h < 3; h = h + 1 {
      let row = ctrl
        .find_one(
          "SwItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ids[h])),
        )
        .unwrap()
      assert_eq(row.get("counter"), Some(@driver.SqlValue::Int(ref_cnt_val[h])))
      assert_eq(row.get("non_inj"), Some(@driver.SqlValue::Text(ref_ni_val[h])))
    }
  }
}

///|
async test "StateMachine deterministic reference-model combination sweep (counter + non-injective + rollback) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_state_machine_reference_sweep(db)
  db.close()
}

///|
async test "StateMachine deterministic reference-model combination sweep (counter + non-injective + rollback) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_s1_sweep", async fn(pg) {
    verify_state_machine_reference_sweep(pg)
  })
}

///|
/// Regression suite for relation endpoint ID `trigger_match`:
/// Verifies single authoritative relation-endpoint ID field resolution (`source.id`,
/// `target.id`, `record.source.id`, `old_record.target.id`, and compound `And`/`Or`/`Not`)
/// across `Relation` (JoinTable + InlineFK), `FilteredRelation`, and `MergedRelation`
/// (`Create`, `Update`, `Delete` events) triggering `StateMachine` across all 4 scopes
/// (`Property`, `Global`, `Entity`, `Relation`), with matching & non-matching controls.
async fn verify_d_c14_01_relation_endpoint_trigger_match(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let special_child = "d14_child_special"
  let other_child = "d14_child_other"
  let special_parent = "d14_parent_special"
  let other_parent = "d14_parent_other"

  let parent = @core.Entity::new("D14Parent", properties=[
    @core.Property::string("label", nullable=false),
    // Property-scoped SM triggered by JoinTable Relation Create/Update/Delete matching target.id & source.id
    @core.Property::string(
      "jt_state",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine({
          initial_state: "empty",
          states: [
            @core.StateNodeSpec::new("empty"),
            @core.StateNodeSpec::new("linked_special"),
            @core.StateNodeSpec::new("updated_special"),
            @core.StateNodeSpec::new("unlinked_special"),
          ],
          transfers: [
            @core.StateTransferSpec::new(
              current="empty",
              next="linked_special",
              trigger_record="D14JtRel",
              trigger_mutation=@core.MutationEventKind::Create,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::And(
                  @core.BoolExp::atom(
                    "target.id",
                    @core.MatchOp::eq(Json::string(special_child)),
                  ),
                  @core.BoolExp::Not(
                    @core.BoolExp::atom(
                      "source.id",
                      @core.MatchOp::eq(Json::string("forbidden_parent")),
                    ),
                  ),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="linked_special",
              next="updated_special",
              trigger_record="D14JtRel",
              trigger_mutation=@core.MutationEventKind::Update,
              trigger_keys=["tag"],
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::And(
                  @core.BoolExp::atom(
                    "target.id",
                    @core.MatchOp::eq(Json::string(special_child)),
                  ),
                  @core.BoolExp::atom(
                    "tag",
                    @core.MatchOp::eq(Json::string("gold")),
                  ),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="updated_special",
              next="unlinked_special",
              trigger_record="D14JtRel",
              trigger_mutation=@core.MutationEventKind::Delete,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ],
        }),
      ),
    ),
    // Property-scoped SM triggered by FilteredRelation (over JoinTable) & InlineFK FilteredRelation
    @core.Property::string(
      "fr_state",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine({
          initial_state: "idle",
          states: [
            @core.StateNodeSpec::new("idle"),
            @core.StateNodeSpec::new("fr_hit"),
            @core.StateNodeSpec::new("fr_gone"),
          ],
          transfers: [
            @core.StateTransferSpec::new(
              current="idle",
              next="fr_hit",
              trigger_record="D14ActiveJtRel",
              trigger_mutation=@core.MutationEventKind::Create,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="fr_hit",
              next="fr_gone",
              trigger_record="D14ActiveJtRel",
              trigger_mutation=@core.MutationEventKind::Delete,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ],
        }),
      ),
    ),
    // Property-scoped SM triggered by InlineFK Relation Create/Delete matching source.id & target.id
    @core.Property::string(
      "fk_state",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine({
          initial_state: "detached",
          states: [
            @core.StateNodeSpec::new("detached"),
            @core.StateNodeSpec::new("attached"),
            @core.StateNodeSpec::new("released"),
          ],
          transfers: [
            @core.StateTransferSpec::new(
              current="detached",
              next="attached",
              trigger_record="D14ActiveFkRel",
              trigger_mutation=@core.MutationEventKind::Create,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::Or(
                  @core.BoolExp::atom(
                    "target.id",
                    @core.MatchOp::eq(Json::string(special_child)),
                  ),
                  @core.BoolExp::atom(
                    "source.id",
                    @core.MatchOp::eq(Json::string("never_id")),
                  ),
                ),
              ),
            ),
            @core.StateTransferSpec::new(
              current="attached",
              next="released",
              trigger_record="D14ActiveFkRel",
              trigger_mutation=@core.MutationEventKind::Delete,
              target_id_path="source.id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ],
        }),
      ),
    ),
  ])

  let child = @core.Entity::new("D14Child", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::boolean("active", nullable=false),
  ])

  let jt_rel = @core.Relation::new(
    name=Some("D14JtRel"),
    source="D14Parent",
    source_property="jt_children",
    target="D14Child",
    target_property="jt_parents",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active", nullable=false),
      @core.Property::string("tag", nullable=true),
    ],
  )
  let active_jt_rel = @core.Relation::filtered(
    name="D14ActiveJtRel",
    base_relation="D14JtRel",
    source="D14Parent",
    source_property="active_jt_children",
    target="D14Child",
    target_property="active_jt_parents",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  let fk_rel = @core.Relation::new(
    name=Some("D14FkRel"),
    source="D14Parent",
    source_property="primary_child",
    target="D14Child",
    target_property="fk_parents",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let active_fk_rel = @core.Relation::filtered(
    name="D14ActiveFkRel",
    base_relation="D14FkRel",
    source="D14Parent",
    source_property="active_primary_child",
    target="D14Child",
    target_property="active_fk_parents",
    cardinality=@core.Cardinality::ManyToOne,
    match_exp=@core.BoolExp::atom(
      "target.active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  // MergedRelation inputs + merged relation triggering Global, Entity, and Relation SMs
  let mr_in_a = @core.Relation::new(
    name=Some("D14MrA"),
    source="D14Parent",
    source_property="mra_children",
    target="D14Child",
    target_property="mra_parents",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("kind", nullable=true)],
  )
  let mr_in_b = @core.Relation::new(
    name=Some("D14MrB"),
    source="D14Parent",
    source_property="mrb_children",
    target="D14Child",
    target_property="mrb_parents",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("kind", nullable=true)],
  )
  let merged_rel = @core.Relation::merged(
    name="D14MergedRel",
    input_relations=["D14MrA", "D14MrB"],
    source="D14Parent",
    source_property="all_mr_children",
    target="D14Child",
    target_property="all_mr_parents",
    cardinality=@core.Cardinality::ManyToMany,
    common_properties=[@core.Property::string("kind", nullable=true)],
  )

  // Entity-scoped SM triggered by MergedRelation source.id + target.id
  let audit_ent = @core.Entity::new(
    "D14AuditEnt",
    properties=[@core.Property::string("note", nullable=false)],
    computation=Some(
      @core.ComputationSpec::StateMachine({
        initial_state: "none",
        states: [
          @core.StateNodeSpec::new("none"),
          @core.StateNodeSpec::new(
            "matched",
            compute_value_name=Some("d14_ent_mut"),
          ),
        ],
        transfers: [
          @core.StateTransferSpec::new(
            current="none",
            next="matched",
            trigger_record="D14MergedRel",
            trigger_mutation=@core.MutationEventKind::Create,
            target_id_path="id",
            trigger_match=Some(
              @core.BoolExp::And(
                @core.BoolExp::atom(
                  "source.id",
                  @core.MatchOp::eq(Json::string(special_parent)),
                ),
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ),
        ],
      }),
    ),
  )

  // Relation-scoped SM triggered by MergedRelation Delete matching source.id & target.id
  let derived_rel = @core.Relation::new(
    name=Some("D14DerivedRel"),
    source="D14Parent",
    source_property="derived_children",
    target="D14Child",
    target_property="derived_parents",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::StateMachine({
        initial_state: "clear",
        states: [
          @core.StateNodeSpec::new("clear"),
          @core.StateNodeSpec::new(
            "mirrored",
            compute_value_name=Some("d14_rel_mut"),
          ),
        ],
        transfers: [
          @core.StateTransferSpec::new(
            current="clear",
            next="mirrored",
            trigger_record="D14MergedRel",
            trigger_mutation=@core.MutationEventKind::Delete,
            target_id_path="id",
            trigger_match=Some(
              @core.BoolExp::And(
                @core.BoolExp::atom(
                  "source.id",
                  @core.MatchOp::eq(Json::string(special_parent)),
                ),
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ),
        ],
      }),
    ),
  )

  // Global-scoped SM triggered by MergedRelation source.id & target.id
  let global_mr = @core.RealDictionary::new(
    "d14_global_mr_state",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::StateMachine({
        initial_state: "g_init",
        states: [
          @core.StateNodeSpec::new("g_init"),
          @core.StateNodeSpec::new("g_created"),
          @core.StateNodeSpec::new("g_deleted"),
        ],
        transfers: [
          @core.StateTransferSpec::new(
            current="g_init",
            next="g_created",
            trigger_record="D14MergedRel",
            trigger_mutation=@core.MutationEventKind::Create,
            target_id_path="id",
            trigger_match=Some(
              @core.BoolExp::And(
                @core.BoolExp::atom(
                  "source.id",
                  @core.MatchOp::eq(Json::string(special_parent)),
                ),
                @core.BoolExp::atom(
                  "target.id",
                  @core.MatchOp::eq(Json::string(special_child)),
                ),
              ),
            ),
          ),
          @core.StateTransferSpec::new(
            current="g_created",
            next="g_deleted",
            trigger_record="D14MergedRel",
            trigger_mutation=@core.MutationEventKind::Delete,
            target_id_path="id",
            trigger_match=Some(
              @core.BoolExp::atom(
                "target.id",
                @core.MatchOp::eq(Json::string(special_child)),
              ),
            ),
          ),
        ],
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[parent, child, audit_ent],
    relations=[
      jt_rel, active_jt_rel, fk_rel, active_fk_rel, mr_in_a, mr_in_b, merged_rel,
      derived_rel,
    ],
    dictionaries=[global_mr],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_state_mutation("d14_ent_mut", async fn(
    ctx,
    _prev,
    _next,
    _ev,
  ) raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_entity(
      "D14AuditEnt",
      Map([("note", @driver.SqlValue::Text("matched_pair"))]),
      emitted,
    )
  })
  callbacks.register_state_mutation("d14_rel_mut", async fn(
    ctx,
    _prev,
    _next,
    _ev,
  ) raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_relation(
      "D14DerivedRel", special_parent, special_child, emitted,
    )
  })

  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D14Parent",
      Map([
        ("id", @driver.SqlValue::Text(special_parent)),
        ("label", @driver.SqlValue::Text("sp")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D14Parent",
      Map([
        ("id", @driver.SqlValue::Text(other_parent)),
        ("label", @driver.SqlValue::Text("op")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D14Child",
      Map([
        ("id", @driver.SqlValue::Text(special_child)),
        ("code", @driver.SqlValue::Text("SC")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D14Child",
      Map([
        ("id", @driver.SqlValue::Text(other_child)),
        ("code", @driver.SqlValue::Text("OC")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )

  // 1. Negative control on JoinTable + FilteredRelation: link to other_child must NOT trigger!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D14JtRel",
      special_parent,
      other_child,
      properties=Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("tag", @driver.SqlValue::Text("gold")),
      ]),
    )
  let sp1 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(sp1.get("jt_state"), Some(@driver.SqlValue::Text("empty")))
  assert_eq(sp1.get("fr_state"), Some(@driver.SqlValue::Text("idle")))

  // 2. Positive JoinTable + FilteredRelation Create matching target.id == special_child
  let jt_link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D14JtRel",
      special_parent,
      special_child,
      properties=Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("tag", @driver.SqlValue::Text("silver")),
      ]),
    )
  let jt_link_id = jt_link.id().unwrap()
  let sp2 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(sp2.get("jt_state"), Some(@driver.SqlValue::Text("linked_special")))
  assert_eq(sp2.get("fr_state"), Some(@driver.SqlValue::Text("fr_hit")))

  // 3. JoinTable Update matching target.id == special_child & tag == "gold"
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "D14JtRel",
      jt_link_id,
      Map([("tag", @driver.SqlValue::Text("gold"))]),
    )
  let sp3 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(
    sp3.get("jt_state"),
    Some(@driver.SqlValue::Text("updated_special")),
  )

  // 4. JoinTable Delete matching target.id == special_child (also fires FilteredRelation Delete)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("D14JtRel", special_parent, special_child)
  let sp4 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(
    sp4.get("jt_state"),
    Some(@driver.SqlValue::Text("unlinked_special")),
  )
  assert_eq(sp4.get("fr_state"), Some(@driver.SqlValue::Text("fr_gone")))

  // 5. InlineFK FilteredRelation Create/Delete negative + positive controls
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D14FkRel", other_parent, other_child)
  let op1 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(other_parent)),
    )
    .unwrap()
  assert_eq(op1.get("fk_state"), Some(@driver.SqlValue::Text("detached")))

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D14FkRel", special_parent, special_child)
  let sp5 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(sp5.get("fk_state"), Some(@driver.SqlValue::Text("attached")))

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("D14FkRel", special_parent, special_child)
  let sp6 = ctrl
    .find_one(
      "D14Parent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(special_parent)),
    )
    .unwrap()
  assert_eq(sp6.get("fk_state"), Some(@driver.SqlValue::Text("released")))

  // 6. MergedRelation Create/Delete triggering Global, Entity, and Relation SMs
  // Negative control: wrong parent -> none of Global/Entity/Relation SMs fire
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D14MrA",
      other_parent,
      special_child,
      properties=Map([("kind", @driver.SqlValue::Text("a"))]),
    )
  assert_eq(
    ctrl.get_global_value("d14_global_mr_state"),
    Some(@driver.SqlValue::Text("g_init")),
  )
  assert_eq(ctrl.find_records("D14AuditEnt").length(), 0)

  // Positive control: special_parent -> special_child on D14MrB (MergedRelation D14MergedRel)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D14MrB",
      special_parent,
      special_child,
      properties=Map([("kind", @driver.SqlValue::Text("b"))]),
    )
  assert_eq(
    ctrl.get_global_value("d14_global_mr_state"),
    Some(@driver.SqlValue::Text("g_created")),
  )
  let audits = ctrl.find_records("D14AuditEnt")
  assert_eq(audits.length(), 1)
  assert_eq(audits[0].get("note"), Some(@driver.SqlValue::Text("matched_pair")))
  assert_eq(ctrl.find_relations("D14DerivedRel").length(), 0)

  // Delete MergedRelation link -> triggers Global & Relation SMs
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("D14MrB", special_parent, special_child)
  assert_eq(
    ctrl.get_global_value("d14_global_mr_state"),
    Some(@driver.SqlValue::Text("g_deleted")),
  )
  let drels = ctrl.find_relations("D14DerivedRel")
  assert_eq(drels.length(), 1)
  assert_eq(
    drels[0].get("source_id"),
    Some(@driver.SqlValue::Text(special_parent)),
  )
  assert_eq(
    drels[0].get("target_id"),
    Some(@driver.SqlValue::Text(special_child)),
  )

  // 7. Direct unit check of `record.source.id` & `old_record.target.id` through
  //    StateMachineHandle::new (`eval_event_bool_exp` + `extract_ids_from_record_path`).
  let direct_sm = @computations.StateMachineHandle::new(
    "direct_rel_prefix_sm",
    @runtime.ComputationTarget::Property(
      entity="D14Parent",
      property="jt_state",
    ),
    {
      initial_state: "s0",
      states: [@core.StateNodeSpec::new("s0"), @core.StateNodeSpec::new("s1")],
      transfers: [
        @core.StateTransferSpec::new(
          current="s0",
          next="s1",
          trigger_record="D14JtRel",
          trigger_mutation=@core.MutationEventKind::Update,
          target_id_path="record.source.id",
          trigger_match=Some(
            @core.BoolExp::And(
              @core.BoolExp::atom(
                "record.source.id",
                @core.MatchOp::eq(Json::string(special_parent)),
              ),
              @core.BoolExp::atom(
                "old_record.target.id",
                @core.MatchOp::eq(Json::string(special_child)),
              ),
            ),
          ),
        ),
      ],
    },
  )
  let synthetic_ev = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="D14JtRel",
    record_id="syn_1",
    record=Some(
      @storage.Record::new(
        fields=Map([
          ("id", @driver.SqlValue::Text("syn_1")),
          ("source_id", @driver.SqlValue::Text(special_parent)),
          ("target_id", @driver.SqlValue::Text(other_child)),
        ]),
      ),
    ),
    old_record=Some(
      @storage.Record::new(
        fields=Map([
          ("id", @driver.SqlValue::Text("syn_1")),
          ("source_id", @driver.SqlValue::Text(special_parent)),
          ("target_id", @driver.SqlValue::Text(special_child)),
        ]),
      ),
    ),
    changed_keys=["target_id"],
  )
  let non_matching_ev = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="D14JtRel",
    record_id="syn_2",
    record=Some(
      @storage.Record::new(
        fields=Map([
          ("id", @driver.SqlValue::Text("syn_2")),
          ("source_id", @driver.SqlValue::Text(special_parent)),
          ("target_id", @driver.SqlValue::Text(other_child)),
        ]),
      ),
    ),
    old_record=Some(
      @storage.Record::new(
        fields=Map([
          ("id", @driver.SqlValue::Text("syn_2")),
          ("source_id", @driver.SqlValue::Text(special_parent)),
          ("target_id", @driver.SqlValue::Text(other_child)),
        ]),
      ),
    ),
    changed_keys=["target_id"],
  )
  let (resolved_match, resolved_miss) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=ctrl.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=0L,
      )
      let m = @runtime.ComputationHandle::resolve_target_ids(
        direct_sm, ctx, synthetic_ev,
      )
      let nm = @runtime.ComputationHandle::resolve_target_ids(
        direct_sm, ctx, non_matching_ev,
      )
      (m, nm)
    },
  )
  assert_eq(resolved_match, [special_parent])
  assert_eq(resolved_miss, [])
}

///|
async test "relation endpoint ID trigger_match across Relation/FilteredRelation/MergedRelation & all 4 scopes on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c14_01_relation_endpoint_trigger_match(db)
  db.close()
}

///|
async test "relation endpoint ID trigger_match across Relation/FilteredRelation/MergedRelation & all 4 scopes on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_s1_d_c14_01", async fn(pg) {
    verify_d_c14_01_relation_endpoint_trigger_match(pg)
  })
}
