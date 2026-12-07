///|
fn build_f3_filtered_views_cascade_schema() -> @core.Schema raise @core.SchemaError {
  // Reverse declaration order on purpose:
  // Declare downstream FilteredEntity views and Count consumers BEFORE physical User / Department
  // and their upstream StateMachine derived properties to verify schema-aware topological sorting.
  let senior_approved_users = @core.Entity::filtered(
    "SeniorApprovedUsers",
    base_entity="ApprovedUsers",
    match_exp=@core.BoolExp::atom(
      "level",
      @core.MatchOp::Gte(@json.Json::number(3.0)),
    ),
  )
  let approved_users = @core.Entity::filtered(
    "ApprovedUsers",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(@json.Json::string("approved")),
    ),
  )
  let high_budget_users = @core.Entity::filtered(
    "HighBudgetUsers",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "team.department.tier",
      @core.MatchOp::Eq(@json.Json::string("enterprise")),
    ),
  )

  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("active"),
    @core.Property::int(
      "approvedMemberCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="ApprovedUsers",
            property_name=Some("members"),
          ),
        ),
      ),
    ),
  ])

  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
    @core.Property::int("priority"),
  ])

  let department = @core.Entity::new("Department", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "tier",
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("standard"),
              @core.StateNodeSpec::new("enterprise"),
            ],
            initial_state="standard",
            transfers=[
              @core.StateTransferSpec::new(
                current="standard",
                next="enterprise",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.department_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::Eq(@json.Json::string("upgrade_department")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="enterprise",
                next="standard",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.department_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::Eq(
                      @json.Json::string("downgrade_department"),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ])

  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int("level"),
    @core.Property::string(
      "status",
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("pending"),
              @core.StateNodeSpec::new("approved"),
              @core.StateNodeSpec::new("revoked"),
            ],
            initial_state="pending",
            transfers=[
              @core.StateTransferSpec::new(
                current="pending",
                next="approved",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.user_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::Eq(@json.Json::string("approve_user")),
                  ),
                ),
              ),
              @core.StateTransferSpec::new(
                current="approved",
                next="revoked",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.user_id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::Eq(@json.Json::string("revoke_user")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    @core.Property::int(
      "activeAssignmentCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="ActiveAssignments",
            property_name=Some("activeAssignments"),
          ),
        ),
      ),
    ),
  ])

  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::timestamp("created_at"),
  ])

  let team_dept_rel = @core.Relation::new(
    name=Some("TeamDeptRel"),
    source="Team",
    source_property="department",
    target="Department",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let user_team_rel = @core.Relation::new(
    name=Some("UserTeamRel"),
    source="User",
    source_property="team",
    target="Team",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // InlineForeignKey FilteredRelation over UserTeamRel
  let active_team_members_rel = @core.Relation::filtered(
    name="ActiveTeamMembersRel",
    base_relation="UserTeamRel",
    source="User",
    source_property="activeTeam",
    target="Team",
    target_property="approvedActiveMembers",
    cardinality=@core.Cardinality::ManyToOne,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom(
        "source.status",
        @core.MatchOp::Eq(@json.Json::string("approved")),
      ),
      @core.BoolExp::atom(
        "target.active",
        @core.MatchOp::Eq(@json.Json::boolean(true)),
      ),
    ),
  )
  // JoinTable physical relation with attached properties (including a computed/derived property for guard test)
  let assignments_rel = @core.Relation::new(
    name=Some("Assignments"),
    source="User",
    source_property="assignments",
    target="Task",
    target_property="assignees",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::boolean("isActive"),
      @core.Property::new(
        "computed_note",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        nullable=true,
        computed_expr=Some("concat(role, '_derived')"),
      ),
    ],
  )
  // Nested JoinTable FilteredRelations declared in reverse order
  let lead_active_assignments_rel = @core.Relation::filtered(
    name="LeadActiveAssignments",
    base_relation="ActiveAssignments",
    source="User",
    source_property="leadActiveAssignments",
    target="Task",
    target_property="leadActiveAssignees",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom("role", @core.MatchOp::Eq(@json.Json::string("lead"))),
      @core.BoolExp::atom(
        "source.level",
        @core.MatchOp::Gte(@json.Json::number(3.0)),
      ),
    ),
  )
  let active_assignments_rel = @core.Relation::filtered(
    name="ActiveAssignments",
    base_relation="Assignments",
    source="User",
    source_property="activeAssignments",
    target="Task",
    target_property="activeAssignees",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::Eq(@json.Json::boolean(true)),
    ),
  )

  // Global Count dictionaries declared BEFORE everything else in schema
  let dict_approved_users = @core.RealDictionary::new(
    "approved_user_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ApprovedUsers"),
      ),
    ),
  )
  let dict_senior_approved_users = @core.RealDictionary::new(
    "senior_approved_user_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="SeniorApprovedUsers"),
      ),
    ),
  )
  let dict_high_budget_users = @core.RealDictionary::new(
    "high_budget_user_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="HighBudgetUsers"),
      ),
    ),
  )
  let dict_active_assignments = @core.RealDictionary::new(
    "active_assignment_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActiveAssignments"),
      ),
    ),
  )
  let dict_lead_active_assignments = @core.RealDictionary::new(
    "lead_active_assignment_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="LeadActiveAssignments"),
      ),
    ),
  )
  let dict_active_team_members_rel = @core.RealDictionary::new(
    "active_team_members_rel_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActiveTeamMembersRel"),
      ),
    ),
  )

  let approve_user = @core.Interaction::new(
    name="approve_user",
    action=@core.Action::new("approve_user", kind=@core.ActionKind::Update),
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
  let revoke_user = @core.Interaction::new(
    name="revoke_user",
    action=@core.Action::new("revoke_user", kind=@core.ActionKind::Update),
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
  let upgrade_department = @core.Interaction::new(
    name="upgrade_department",
    action=@core.Action::new(
      "upgrade_department",
      kind=@core.ActionKind::Update,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "department_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let downgrade_department = @core.Interaction::new(
    name="downgrade_department",
    action=@core.Action::new(
      "downgrade_department",
      kind=@core.ActionKind::Update,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "department_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let toggle_assignment_active = @core.Interaction::new(
    name="toggle_assignment_active",
    action=@core.Action::new(
      "toggle_assignment_active",
      kind=@core.ActionKind::Update,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "link_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "is_active",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=true,
        ),
      ]),
    ),
  )

  @core.Schema::new(
    entities=[
      senior_approved_users, approved_users, high_budget_users, team, task, department,
      user, event_entity,
    ],
    relations=[
      lead_active_assignments_rel, active_assignments_rel, active_team_members_rel,
      assignments_rel, user_team_rel, team_dept_rel,
    ],
    dictionaries=[
      dict_approved_users, dict_senior_approved_users, dict_high_budget_users, dict_active_assignments,
      dict_lead_active_assignments, dict_active_team_members_rel,
    ],
    interactions=[
      approve_user, revoke_user, upgrade_department, downgrade_department, toggle_assignment_active,
    ],
  )
}

///|
fn find_index_str(arr : Array[String], target : String) -> Int32 {
  for i = 0; i < arr.length(); i = i + 1 {
    if arr[i] == target {
      return i
    }
  }
  -1
}

///|
async fn verify_f3_filtered_views_reactive_cascade(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_f3_filtered_views_cascade_schema()
  let clock = @runtime.ManualClock::new(initial_ms=20000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl)

  ctrl.register_action("approve_user", fn(_w, _ic) { () })
  ctrl.register_action("revoke_user", fn(_w, _ic) { () })
  ctrl.register_action("upgrade_department", fn(_w, _ic) { () })
  ctrl.register_action("downgrade_department", fn(_w, _ic) { () })
  ctrl.register_action("toggle_assignment_active", async fn(w, ic) {
    let link_id = match ic.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let is_active = match ic.payload.get("is_active") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    let _ = w.update_relation(
      "Assignments",
      link_id,
      Map([("isActive", @driver.SqlValue::Bool(is_active))]),
    )
  })

  // 1. Verify schema-aware topological order even under reverse schema declaration order
  let sm = ctrl.build_source_map()
  let topo = sm.topo_order_ids()
  let idx_user_status = find_index_str(topo, "User.status")
  let idx_dept_tier = find_index_str(topo, "Department.tier")
  let idx_approved_cnt = find_index_str(topo, "global:approved_user_count")
  let idx_senior_approved_cnt = find_index_str(
    topo, "global:senior_approved_user_count",
  )
  let idx_high_budget_cnt = find_index_str(
    topo, "global:high_budget_user_count",
  )
  let idx_team_approved_cnt = find_index_str(topo, "Team.approvedMemberCount")
  let idx_inline_rel_cnt = find_index_str(
    topo, "global:active_team_members_rel_count",
  )

  assert_true(idx_user_status >= 0)
  assert_true(idx_dept_tier >= 0)
  assert_true(idx_approved_cnt > idx_user_status)
  assert_true(idx_senior_approved_cnt > idx_user_status)
  assert_true(idx_team_approved_cnt > idx_user_status)
  assert_true(idx_inline_rel_cnt > idx_user_status)
  assert_true(idx_high_budget_cnt > idx_dept_tier)

  // Also explicitly verify reverse manual handle registration order with ComputationSourceMap::build_with_schema
  let rev_handles : Array[&@runtime.ComputationHandle] = [
    @computations.CountHandle::new(
      "global:senior_approved_user_count",
      @runtime.ComputationTarget::Global("senior_approved_user_count"),
      @core.CountSpec::new(record_name="SeniorApprovedUsers"),
      schema=Some(schema),
    ),
    @computations.CountHandle::new(
      "global:approved_user_count",
      @runtime.ComputationTarget::Global("approved_user_count"),
      @core.CountSpec::new(record_name="ApprovedUsers"),
      schema=Some(schema),
    ),
    @computations.CountHandle::new(
      "global:high_budget_user_count",
      @runtime.ComputationTarget::Global("high_budget_user_count"),
      @core.CountSpec::new(record_name="HighBudgetUsers"),
      schema=Some(schema),
    ),
    @computations.StateMachineHandle::new(
      "User.status",
      @runtime.ComputationTarget::Property(entity="User", property="status"),
      @core.StateMachineSpec::new(
        states=[
          @core.StateNodeSpec::new("pending"),
          @core.StateNodeSpec::new("approved"),
        ],
        initial_state="pending",
        transfers=[],
      ),
    ),
    @computations.StateMachineHandle::new(
      "Department.tier",
      @runtime.ComputationTarget::Property(entity="Department", property="tier"),
      @core.StateMachineSpec::new(
        states=[
          @core.StateNodeSpec::new("standard"),
          @core.StateNodeSpec::new("enterprise"),
        ],
        initial_state="standard",
        transfers=[],
      ),
    ),
  ]
  let rev_sm = @runtime.ComputationSourceMap::build_with_schema(
    rev_handles, schema,
  )
  let rev_topo = rev_sm.topo_order_ids()
  assert_true(
    find_index_str(rev_topo, "User.status") <
    find_index_str(rev_topo, "global:approved_user_count"),
  )
  assert_true(
    find_index_str(rev_topo, "User.status") <
    find_index_str(rev_topo, "global:senior_approved_user_count"),
  )
  assert_true(
    find_index_str(rev_topo, "Department.tier") <
    find_index_str(rev_topo, "global:high_budget_user_count"),
  )

  ctrl.setup()

  // 2. Seed physical entities: Department -> Team -> Users & Task
  let _ = ctrl.create_fact(
    "Department",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("name", @driver.SqlValue::Text("Core")),
    ]),
  )
  let _ = ctrl.create_fact(
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("name", @driver.SqlValue::Text("Engine")),
      ("active", @driver.SqlValue::Bool(true)),
      ("department", @driver.SqlValue::Text("d1")),
    ]),
  )
  let _ = ctrl.create_fact(
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u1")),
      ("name", @driver.SqlValue::Text("Alice")),
      ("level", @driver.SqlValue::Int(4L)),
      ("team", @driver.SqlValue::Text("t1")),
    ]),
  )
  let _ = ctrl.create_fact(
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u2")),
      ("name", @driver.SqlValue::Text("Bob")),
      ("level", @driver.SqlValue::Int(2L)),
      ("team", @driver.SqlValue::Text("t1")),
    ]),
  )
  let _ = ctrl.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("tk1")),
      ("title", @driver.SqlValue::Text("Ship Views")),
      ("priority", @driver.SqlValue::Int(1L)),
    ]),
  )

  // Initially status = "pending" and tier = "standard" -> all view counts are 0
  assert_eq(
    ctrl.get_global_value("approved_user_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("senior_approved_user_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("high_budget_user_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 3. Single-transaction cascade: approve u1 (level 4) and u2 (level 2)
  // StateMachine(User.status: pending -> approved) -> ApprovedUsers / SeniorApprovedUsers / ActiveTeamMembersRel -> Count!
  let res_u1 = ctrl.dispatch(
    "approve_user",
    @runtime.InteractionContext::new(
      payload=Map([("user_id", @driver.SqlValue::Text("u1"))]),
    ),
  )
  assert_eq(res_u1.error, None)
  assert_eq(
    ctrl.get_global_value("approved_user_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("senior_approved_user_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let t1_after_u1 = ctrl.find_one(
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
  )
  assert_eq(
    t1_after_u1.unwrap().get("approvedMemberCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  let res_u2 = ctrl.dispatch(
    "approve_user",
    @runtime.InteractionContext::new(
      payload=Map([("user_id", @driver.SqlValue::Text("u2"))]),
    ),
  )
  assert_eq(res_u2.error, None)
  assert_eq(
    ctrl.get_global_value("approved_user_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("senior_approved_user_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let t1_after_u2 = ctrl.find_one(
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
  )
  assert_eq(
    t1_after_u2.unwrap().get("approvedMemberCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 4. Cross-entity StateMachine cascade: upgrade_department (d1.tier: standard -> enterprise)
  // triggers HighBudgetUsers (team.department.tier = 'enterprise') for BOTH u1 & u2 in ONE transaction!
  let res_up = ctrl.dispatch(
    "upgrade_department",
    @runtime.InteractionContext::new(
      payload=Map([("department_id", @driver.SqlValue::Text("d1"))]),
    ),
  )
  assert_eq(res_up.error, None)
  assert_eq(
    ctrl.get_global_value("high_budget_user_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Downgrade back: enterprise -> standard => HighBudgetUsers drops to 0 in one transaction
  let res_down = ctrl.dispatch(
    "downgrade_department",
    @runtime.InteractionContext::new(
      payload=Map([("department_id", @driver.SqlValue::Text("d1"))]),
    ),
  )
  assert_eq(res_down.error, None)
  assert_eq(
    ctrl.get_global_value("high_budget_user_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Toggle Team.active (true -> false): ActiveTeamMembersRel (InlineForeignKey FilteredRelation) drops to 0!
  let _ = ctrl.update_fact(
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  // Restore Team.active = true
  let _ = ctrl.update_fact(
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Revoke u1: ApprovedUsers drops 2 -> 1, SeniorApprovedUsers drops 1 -> 0, Team.approvedMemberCount drops 2 -> 1
  let res_rev = ctrl.dispatch(
    "revoke_user",
    @runtime.InteractionContext::new(
      payload=Map([("user_id", @driver.SqlValue::Text("u1"))]),
    ),
  )
  assert_eq(res_rev.error, None)
  assert_eq(
    ctrl.get_global_value("approved_user_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("senior_approved_user_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("active_team_members_rel_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let t1_after_rev = ctrl.find_one(
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
  )
  assert_eq(
    t1_after_rev.unwrap().get("approvedMemberCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 5. JoinTable FilteredRelation counts + Controller::update_relation, ActionWriteContext::update_relation, BusinessTransactionScope::update_relation
  let link1 = ctrl.create_relation(
    "Assignments",
    "u1",
    "tk1",
    properties=Map([
      ("role", @driver.SqlValue::Text("member")),
      ("isActive", @driver.SqlValue::Bool(true)),
    ]),
  )
  let link1_id = link1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("lead_active_assignment_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let u1_rec1 = ctrl.find_one(
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
  )
  assert_eq(
    u1_rec1.unwrap().get("activeAssignmentCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 5a. Controller::update_relation: role member -> lead triggers LeadActiveAssignments entry!
  let _ = ctrl.update_relation(
    "Assignments",
    link1_id,
    Map([("role", @driver.SqlValue::Text("lead"))]),
  )
  assert_eq(
    ctrl.get_global_value("active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("lead_active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 5b. ActionWriteContext::update_relation inside dispatch: isActive true -> false
  let res_deact = ctrl.dispatch(
    "toggle_assignment_active",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(link1_id)),
        ("is_active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  assert_eq(res_deact.error, None)
  assert_eq(
    ctrl.get_global_value("active_assignment_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("lead_active_assignment_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let u1_rec2 = ctrl.find_one(
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
  )
  assert_eq(
    u1_rec2.unwrap().get("activeAssignmentCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 5c. BusinessTransactionScope::update_relation inside run_in_business_transaction: isActive false -> true
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="reactivate_assignment"),
    async fn(scope) {
      let _ = scope.update_relation(
        "Assignments",
        link1_id,
        Map([("isActive", @driver.SqlValue::Bool(true))]),
      )
      true
    },
  )
  assert_true(bt_res.value)
  assert_eq(
    ctrl.get_global_value("active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("lead_active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let u1_rec3 = ctrl.find_one(
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
  )
  assert_eq(
    u1_rec3.unwrap().get("activeAssignmentCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Endpoint entity mutation: lower u1.level (4 -> 1) -> LeadActiveAssignments drops 1 -> 0 while ActiveAssignments stays 1
  let _ = ctrl.update_fact(
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
    Map([("level", @driver.SqlValue::Int(1L))]),
  )
  assert_eq(
    ctrl.get_global_value("active_assignment_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("lead_active_assignment_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 6. DerivedFieldGuard fail-fast on direct FilteredEntity / FilteredRelation / derived relation property writes
  let mut guard_filtered_rel_upd = false
  try {
    let _ = ctrl.update_relation(
      "ActiveAssignments",
      link1_id,
      Map([("role", @driver.SqlValue::Text("owner"))]),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(..) =>
      guard_filtered_rel_upd = true
    _ => fail("expected DerivedFieldWriteForbidden on ActiveAssignments update")
  }
  assert_true(guard_filtered_rel_upd)

  let mut guard_derived_rel_prop = false
  try {
    let _ = ctrl.update_relation(
      "Assignments",
      link1_id,
      Map([("computed_note", @driver.SqlValue::Text("tampered"))]),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Assignments",
      field="computed_note",
    ) => guard_derived_rel_prop = true
    _ => fail("expected DerivedFieldWriteForbidden(Assignments.computed_note)")
  }
  assert_true(guard_derived_rel_prop)

  let mut guard_filtered_ent_create = false
  try {
    let _ = ctrl.create_fact(
      "ApprovedUsers",
      Map([
        ("id", @driver.SqlValue::Text("u_bad")),
        ("name", @driver.SqlValue::Text("Bad")),
        ("level", @driver.SqlValue::Int(5L)),
      ]),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(..) =>
      guard_filtered_ent_create = true
    _ => fail("expected DerivedFieldWriteForbidden on ApprovedUsers create")
  }
  assert_true(guard_filtered_ent_create)
}

///|
async test "[Q03-C2-F3] FilteredEntity/FilteredRelation reactive Count cascade, schema topo ordering, and update_relation on SQLite" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_f3_filtered_views_reactive_cascade(driver)
  driver.close()
}

///|
async test "[Q03-C2-F3] FilteredEntity/FilteredRelation reactive Count cascade, schema topo ordering, and update_relation on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_f3", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_f3_filtered_views_reactive_cascade(driver)
  })
}
