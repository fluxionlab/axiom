///|
/// What refuses a schema where `follower` depends on `record_name`, of which
/// `match_exp` is asked, or `None` if it compiles.
fn utc_refusal(
  follower : String,
  record_name : String,
  match_exp : @core.BoolExp?,
) -> String? {
  let dictionaries : Array[@core.RealDictionary] = []
  let bindings : Array[@core.ComputationBinding] = []
  let outboxes : Array[@core.OutboxSpec] = []
  let side_effects : Array[@core.RecordMutationSideEffect] = []
  let external_processes : Array[@core.ExternalProcessSpec] = []
  let scheduled_triggers : Array[@core.ScheduledTriggerSpec] = []
  let interactions : Array[@core.Interaction] = []
  let global = fn(spec : @core.ComputationSpec) {
    dictionaries.push(
      @core.RealDictionary::new("found", Int, computation=Some(spec)),
    )
  }
  let made = fn(spec : @core.ComputationSpec) {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("made"),
        target=@core.BindingTarget::Entity("Made"),
        spec~,
      ),
    )
  }
  let deps = [
    @core.DataDepSpec::new(
      "rows",
      RecordDep(record_name~, attribute_query=["*"], match_exp~),
    ),
  ]
  match follower {
    "Count" => global(Count(@core.CountSpec::new(record_name~, match_exp~)))
    "Any" => global(Any(@core.AnySpec::new(record_name~, match_exp~)))
    "Custom" =>
      global(Custom(@core.CustomComputationSpec::new(name="c", data_deps=deps)))
    "event of Custom" =>
      made(
        Custom(
          @core.CustomComputationSpec::new(name="c", event_deps=[
            @core.EventDepSpec::new("e", record_name),
          ]),
        ),
      )
    "Transform" =>
      made(
        Transform(
          @core.TransformSpec::new(
            track=DataTrack(record_name~, attribute_query=["*"]),
            callback_name="t",
          ),
        ),
      )
    "event of Transform" =>
      made(
        Transform(
          @core.TransformSpec::new(
            track=EventTrack(event_deps=[
              @core.EventDepSpec::new("e", record_name),
            ]),
            callback_name="t",
          ),
        ),
      )
    "OutboxSpec" =>
      outboxes.push(
        @core.OutboxSpec::new(
          name="o",
          topic="t",
          source_record=record_name,
          match_exp~,
        ),
      )
    "RecordMutationSideEffect" =>
      side_effects.push(
        @core.RecordMutationSideEffect::new(
          name="s",
          record_name~,
          handler_name="s",
        ),
      )
    "ExternalProcessSpec" =>
      external_processes.push(
        @core.ExternalProcessSpec::new(
          name="p",
          host_entity=record_name,
          attempt_fence_property="fence",
          outbox_topic="t",
          trigger_match=match_exp,
        ),
      )
    "ScheduledTriggerSpec" =>
      scheduled_triggers.push(
        @core.ScheduledTriggerSpec::new(
          name="t",
          host_entity=record_name,
          due_at_property="due",
          match_exp~,
          target_event_source=None,
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="rung",
              expr=Literal(@core.JsonLiteral::new(Json::number(1))),
            ),
          ],
        ),
      )
    _ =>
      interactions.push(
        @core.Interaction::public(
          name="read",
          action=@core.Action::new("read", kind=@core.ActionKind::Get),
          data=Some(
            @core.Data::new(
              record_name,
              policy=match_exp.map(exp => {
                @core.DataPolicy::new(match_exp=Some(exp))
              }),
            ),
          ),
        ),
      )
  }
  let by_name = @core.BoolExp::exists(target_entity="Grant", join_pairs=[
    @core.KeyEquiJoinPair::new(host_property="name", source_property="who"),
  ])
  let below = @core.BoolExp::hierarchy_match(
    parent_key="parent",
    root_id=Json::string("top"),
  )
  let of_folder = [
    @core.Property::string("name", nullable=true),
    @core.Property::int("due", nullable=true),
  ]
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "utc",
        entities=[
          @core.Entity::new(
            "Folder",
            properties=[
              ..of_folder,
              @core.Property::int("fence", nullable=true),
              @core.Property::int("rung", nullable=true),
            ],
          ),
          @core.Entity::new("Grant", properties=[
            @core.Property::string("who", nullable=true),
          ]),
          @core.Entity::new("Made", properties=of_folder),
          @core.Entity::new("Other", properties=of_folder),
          @core.Entity::filtered("Below", base_entity="Folder", match_exp=below),
          @core.Entity::filtered(
            "Granted",
            base_entity="Folder",
            match_exp=by_name,
          ),
          @core.Entity::filtered(
            "NotGranted",
            base_entity="Folder",
            match_exp=Not(by_name),
          ),
          @core.Entity::filtered(
            "NamedBelow",
            base_entity="Below",
            match_exp=@core.BoolExp::atom("name", IsNotNull),
          ),
          @core.Entity::filtered(
            "Named",
            base_entity="Folder",
            match_exp=@core.BoolExp::atom("name", IsNotNull),
          ),
          @core.Entity::filtered(
            "OwnedBelow",
            base_entity="Folder",
            match_exp=@core.BoolExp::atom("granter.id", IsNotNull),
          ),
          @core.Entity::filtered(
            "Owned",
            base_entity="Folder",
            match_exp=@core.BoolExp::atom("owner.who", IsNotNull),
          ),
          @core.Entity::merged("Any", input_entities=["Below", "Other"]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Parent"),
            source="Folder",
            source_property="parent",
            target="Folder",
            target_property="children",
            cardinality=ManyToOne,
          ),
          @core.Relation::new(
            name=Some("Owner"),
            source="Folder",
            source_property="owner",
            target="Grant",
            target_property="folders",
            cardinality=ManyToOne,
          ),
          @core.Relation::filtered(
            name="OwnerBelow",
            base_relation="Owner",
            source="Folder",
            source_property="granter",
            target="Grant",
            target_property="folders_below",
            cardinality=ManyToOne,
            match_exp=@core.BoolExp::hierarchy_match(
              parent_key="source.parent",
              root_id=Json::string("top"),
            ),
          ),
          @core.Relation::new(
            name=Some("Shelf"),
            source="Below",
            source_property="shelves",
            target="Grant",
            target_property="shelved",
            cardinality=ManyToMany,
          ),
        ],
        dictionaries~,
        computation_bindings=bindings,
        outboxes~,
        side_effects~,
        external_processes~,
        scheduled_triggers~,
        interactions~,
      ),
    ])
    None
  } catch {
    InvalidComputation(detail~, ..)
    | InvalidOutbox(detail~, ..)
    | InvalidExternalProcess(detail~, ..)
    | InvalidScheduledTrigger(detail~, ..)
    | ConflictingDeclaration(kind="RecordMutationSideEffect", detail~, ..) =>
      Some(detail)
    err => {
      ignore(err)
      Some("another error")
    }
  }
}

///|
test "nothing that follows events depends on a view that other rows decide" {
  let views = [
    "Below", "Granted", "NotGranted", "NamedBelow", "OwnedBelow", "Any", "OwnerBelow",
    "Shelf",
  ]
  let followers = [
    "Count", "Any", "Custom", "event of Custom", "Transform", "event of Transform",
    "OutboxSpec", "RecordMutationSideEffect",
  ]
  let wrong : Array[String] = []
  for follower in followers {
    for view in views {
      match utc_refusal(follower, view, None) {
        Some(detail) if detail.contains("depends on other rows") => ()
        other =>
          wrong.push("\{follower} of \{view}: \{other.unwrap_or("compiles")}")
      }
    }
    for view in ["Folder", "Named", "Owned", "Owner"] {
      if utc_refusal(follower, view, None) is Some(detail) {
        wrong.push("\{follower} of \{view}: \{detail}")
      }
    }
  }
  // They can be read
  for view in views {
    if utc_refusal("Get", view, None) is Some(detail) {
      wrong.push("Get of \{view}: \{detail}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
test "nothing that follows events asks a condition that other rows decide" {
  let grants = fn(target_entity : String, source_property : String) {
    @core.BoolExp::exists(target_entity~, join_pairs=[
      @core.KeyEquiJoinPair::new(host_property="name", source_property~),
    ])
  }
  let conditions : Array[(String, @core.BoolExp)] = [
    ("exists", grants("Grant", "who")),
    ("not", Not(grants("Grant", "who"))),
    (
      "below",
      @core.BoolExp::hierarchy_match(
        parent_key="parent",
        root_id=Json::string("top"),
      ),
    ),
    // By a view
    ("exists below", grants("Below", "name")),
    ("path below", @core.BoolExp::atom("granter.who", IsNotNull)),
    // By no other rows than those that a path leads to
    ("path", @core.BoolExp::atom("owner.who", IsNotNull)),
    ("own", @core.BoolExp::atom("name", IsNotNull)),
  ]
  let untold = "exists not below exists below path below"
  let places = [
    ("Count", untold),
    ("Any", untold),
    ("Custom", untold),
    ("OutboxSpec", untold),
    ("ExternalProcessSpec", untold),
    // It asks all its hosts again when a record that the condition names changes
    ("ScheduledTriggerSpec", "exists below path below"),
    ("Get", ""),
  ]
  let wrong : Array[String] = []
  for place in places {
    let refused = conditions
      .filter(condition => {
        match utc_refusal(place.0, "Folder", Some(condition.1)) {
          Some(detail) => {
            if !detail.contains("depends on other rows") {
              wrong.push("\{place.0}, \{condition.0}: \{detail}")
            }
            true
          }
          None => false
        }
      })
      .map(condition => condition.0)
      .join(" ")
    if refused != place.1 {
      wrong.push("\{place.0}: \{refused}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
test "what is refused names the view, what it asks and what to do instead" {
  assert_eq(
    utc_refusal("Count", "NamedBelow", None).unwrap(),
    "'NamedBelow' depends on other rows: the view 'Below' asks HierarchyMatch by 'parent'. When they change, there is no event of the row that is let in or out, so nothing can follow it. Keep the answer in a column of the row, written by the interactions that move rows, and ask for that column",
  )
  assert_eq(
    utc_refusal(
      "OutboxSpec",
      "Folder",
      Some(@core.BoolExp::atom("granter.who", IsNotNull)),
    ).unwrap(),
    "the condition on 'Folder' depends on other rows: the view 'OwnerBelow' asks HierarchyMatch by 'source.parent'. When they change, there is no event of the row that is let in or out, so nothing can follow it. Keep the answer in a column of the row, written by the interactions that move rows, and ask for that column",
  )
  assert_eq(
    utc_refusal("Transform", "Granted", None).unwrap(),
    "'Granted' depends on other rows: the view 'Granted' asks Exists of 'Grant'. When they change, there is no event of the row that is let in or out, so nothing can follow it. Keep the answer in a column of the row, computed from those rows, as Count and Max do, and ask for that column",
  )
}
