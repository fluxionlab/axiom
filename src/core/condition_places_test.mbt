// A condition is asked where it is declared: of the database, for a
// computation or for a lock, of a row that is read already, or in an index.
// What cannot be asked there, whatever the rows are, does not compile. It was
// an error of `setup`, of every write, or of every dispatch.

///|
fn cpl_type() -> @core.CustomPropertyTypeDesc {
  @core.CustomPropertyTypeDesc::new(
    "cpl_tag",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
}

///|
/// Compiles a schema where `exp` is the condition on `Doc` at `place`. What
/// refuses it is given.
fn cpl_refusal(place : String, exp : @core.BoolExp) -> String? raise {
  let doc = [
    @core.Property::string("title", nullable=true),
    @core.Property::int("level", nullable=true),
    @core.Property::decimal("price", precision=10, scale=2, nullable=true),
    @core.Property::custom("tag", cpl_type(), nullable=true),
    @core.Property::json("meta", nullable=true),
    @core.Property::int("fence", nullable=true),
    @core.Property::timestamp("due", nullable=true),
  ]
  let total : Array[@core.RealDictionary] = []
  let sum = fn(kind : @core.ScalarType, computation : @core.ComputationSpec) {
    total.push(
      @core.RealDictionary::new("total", kind, computation=Some(computation)),
    )
  }
  let bindings : Array[@core.ComputationBinding] = []
  let processes : Array[@core.ExternalProcessSpec] = []
  let timers : Array[@core.ScheduledTriggerSpec] = []
  let indexes : Array[@core.IndexSpec] = []
  let match_exp = Some(exp)
  let on_doc = @core.DataDepSpec::new(
    "docs",
    RecordDep(record_name="Doc", attribute_query=["title"], match_exp~),
  )
  let projection = fn(
    match_exp : @core.BoolExp?,
    data_deps : Array[@core.DataDepSpec],
  ) {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("made"),
        target=Entity("Made"),
        spec=KeyedProjection(
          @core.KeyedProjectionSpec::new(
            sources=[
              @core.KeyedProjectionSourceSpec::new(
                alias_name="doc",
                record_name="Doc",
                attribute_query=["title"],
                match_exp~,
              ),
            ],
            key_properties=["title"],
            callback_name="made",
            data_deps~,
          ),
        ),
      ),
    )
  }
  let sequence = fn(
    match_exp : @core.BoolExp?,
    initialize_from : @core.ScopedSequenceInitializer?,
  ) {
    doc.push(
      @core.Property::int(
        "no",
        nullable=true,
        computation=Some(
          ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="no",
              scope=[
                ScalarScope(name="title", scalar_type=String, path="title"),
              ],
              match_exp~,
              initialize_from~,
            ),
          ),
        ),
      ),
    )
  }
  let process = fn(
    trigger_match : @core.BoolExp?,
    settle_host_match : @core.BoolExp?,
  ) {
    processes.push(
      @core.ExternalProcessSpec::new(
        name="job",
        host_entity="Doc",
        attempt_fence_property="fence",
        outbox_topic="job",
        trigger_match~,
        settle_host_match~,
      ),
    )
  }
  let locks = @core.AdmissionSnapshot::new([
    MatchLock(record_name="Doc", match_exp=exp, attribute_query=["title"]),
  ])
  let mut admission_snapshot : @core.AdmissionSnapshot? = None
  let mut conditions : @core.Conditions? = None
  let condition = @core.Condition::new(
    "held",
    handler_name=Some("held"),
    admission_snapshot=Some(locks),
  )
  let policies : Array[@core.PolicyBinding] = []
  match place {
    "Count" =>
      sum(Int, Count(@core.CountSpec::new(record_name="Doc", match_exp~)))
    "Summation" =>
      sum(
        Int,
        Summation(
          @core.SummationSpec::new(
            record_name="Doc",
            value_field="level",
            match_exp~,
          ),
        ),
      )
    "WeightedSummation" =>
      sum(
        Float,
        WeightedSummation(
          @core.WeightedSummationSpec::new(
            record_name="Doc",
            weight_field="level",
            value_field="level",
            match_exp~,
          ),
        ),
      )
    "Average" =>
      sum(
        Float,
        Average(
          @core.AverageSpec::new(
            record_name="Doc",
            value_field="level",
            match_exp~,
          ),
        ),
      )
    "Min" =>
      sum(
        Int,
        Min(
          @core.MinSpec::new(record_name="Doc", value_field="level", match_exp~),
        ),
      )
    "Max" =>
      sum(
        Int,
        Max(
          @core.MaxSpec::new(record_name="Doc", value_field="level", match_exp~),
        ),
      )
    "LatestBy" =>
      sum(
        Int,
        LatestBy(
          @core.LatestBySpec::new(
            record_name="Doc",
            order_field="level",
            value_field="level",
            match_exp~,
          ),
        ),
      )
    "Any" =>
      sum(Boolean, Any(@core.AnySpec::new(record_name="Doc", match_exp~)))
    "Every" =>
      sum(Boolean, Every(@core.EverySpec::new(record_name="Doc", match_exp~)))
    "KeyedProjection" => projection(match_exp, [])
    "RecordDep" => projection(None, [on_doc])
    "ScopedSequence" => sequence(match_exp, None)
    "ScopedSequenceInitializer" =>
      sequence(
        None,
        Some(
          @core.ScopedSequenceInitializer::new(
            record_name="Doc",
            value_path="level",
            scope_paths=[("title", "title")],
            match_exp~,
          ),
        ),
      )
    "ScheduledTrigger" =>
      timers.push(
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Doc",
          due_at_property="due",
          match_exp~,
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="title",
              expr=Literal(@core.JsonLiteral::new(Json::string("late"))),
            ),
          ],
        ),
      )
    "trigger_match" => process(match_exp, None)
    "settle_host_match" => process(None, match_exp)
    "IndexSpec" =>
      indexes.push(
        @core.IndexSpec::new("by_level", ["level"], where_clause=match_exp),
      )
    "MatchLock" => admission_snapshot = Some(locks)
    "MatchLock of a condition" => conditions = Some(Single(condition))
    "MatchLock of a policy" =>
      policies.push(
        @core.PolicyBinding::new(
          interaction_name="Do",
          conditions=Single(condition),
        ),
      )
    _ => fail(place)
  }
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "cpl",
        entities=[
          @core.Entity::new("Doc", properties=doc, indexes~),
          @core.Entity::new("Made", properties=[
            @core.Property::string("title", nullable=true),
          ]),
          @core.Entity::new("Person", properties=[
            @core.Property::string("team"),
            @core.Property::json("meta", nullable=true),
          ]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Share"),
            source="Person",
            source_property="shared",
            target="Doc",
            target_property="readers",
            cardinality=ManyToMany,
          ),
          @core.Relation::new(
            name=Some("Author"),
            source="Doc",
            source_property="author",
            target="Person",
            target_property="written",
            cardinality=ManyToOne,
          ),
        ],
        dictionaries=total,
        interactions=[
          @core.Interaction::new(
            name="Do",
            action=@core.Action::new("Do"),
            visibility=Public,
            admission_snapshot~,
            conditions~,
          ),
        ],
        policy_bindings=policies,
        external_processes=processes,
        scheduled_triggers=timers,
        custom_property_types=[cpl_type()],
        computation_bindings=bindings,
      ),
    ])
    None
  } catch {
    InvalidComputation(detail~, ..)
    | InvalidIndex(detail~, ..)
    | InvalidExternalProcess(detail~, ..)
    | InvalidScheduledTrigger(detail~, ..)
    | InvalidInteraction(detail~, ..) => Some(detail)
    err => raise err
  }
}

///|
test "a condition that cannot be asked where it is declared does not compile" {
  let text = Json::string("x")
  let json = @core.BoolExp::atom("meta.a", @core.MatchOp::eq(text))
  let null = @core.BoolExp::atom("level", @core.MatchOp::gt(Json::null()))
  let team = @core.BoolExp::FieldRef(lhs="title", op=Eq, rhs="author.team")
  let exists = @core.BoolExp::exists(target_entity="Person", join_pairs=[
    @core.KeyEquiJoinPair::new(host_property="title", source_property="team"),
  ])
  let conditions : Array[(String, @core.BoolExp)] = [
    ("fits", @core.BoolExp::atom("author.team", @core.MatchOp::eq(text))),
    ("list", @core.BoolExp::atom("tag", @core.MatchOp::in_([text]))),
    ("null", @core.BoolExp::atom("level", @core.MatchOp::gt(Json::null()))),
    ("decimal", @core.BoolExp::atom("price", @core.MatchOp::eq(text))),
    ("custom", FieldRef(lhs="tag", op=Eq, rhs="tag")),
    ("many", FieldRef(lhs="title", op=Eq, rhs="readers.team")),
    ("path", @core.BoolExp::atom("author.nope", @core.MatchOp::eq(text))),
    ("relation", @core.BoolExp::atom("readers", IsNull)),
    ("parent", @core.BoolExp::hierarchy_match(parent_key="tag", root_id=text)),
    (
      "join",
      @core.BoolExp::exists(target_entity="Person", join_pairs=[
        @core.KeyEquiJoinPair::new(host_property="tag", source_property="team"),
      ]),
    ),
    ("json", json),
    (
      "json-far",
      @core.BoolExp::atom("author.meta.a.b", @core.MatchOp::eq(text)),
    ),
    ("json-ref", FieldRef(lhs="meta.a", op=Eq, rhs="title")),
    ("in-text", @core.BoolExp::atom("title.a", @core.MatchOp::eq(text))),
    // Of these the second half would hold for none, whatever the rows are
    ("json+ref", And(json, team)),
    ("null+exists", Or(null, exists)),
    ("text", @core.BoolExp::atom("title", Contains("x"))),
    ("ref", team),
    ("exists", exists),
    ("above", @core.BoolExp::hierarchy_match(parent_key="title", root_id=text)),
  ]
  let of_a_computation = "list decimal custom many path relation parent join in-text json+ref null+exists"
  let of_a_row = "many path relation parent join in-text json+ref null+exists exists above"
  let of_a_process = "list null decimal custom many path relation parent join json json-far json-ref in-text json+ref null+exists"
  let of_a_lock = "list null decimal custom many path relation parent join json json-far json-ref in-text json+ref null+exists text"
  let of_an_index = "fits null decimal many path relation parent join json json-far json-ref in-text json+ref null+exists ref exists above"
  let places = [
    ("Count", of_a_computation),
    ("Summation", of_a_computation),
    ("WeightedSummation", of_a_computation),
    ("Average", of_a_computation),
    ("Min", of_a_computation),
    ("Max", of_a_computation),
    ("LatestBy", of_a_computation),
    ("Any", of_a_row),
    ("Every", of_a_row),
    ("KeyedProjection", of_a_computation),
    ("RecordDep", of_a_computation),
    ("ScopedSequence", of_a_computation),
    ("ScopedSequenceInitializer", of_a_computation),
    ("ScheduledTrigger", of_a_process),
    ("trigger_match", of_a_process),
    ("settle_host_match", of_a_process + " exists above"),
    ("IndexSpec", of_an_index),
    ("MatchLock", of_a_lock),
    ("MatchLock of a condition", of_a_lock),
    ("MatchLock of a policy", of_a_lock),
  ]
  let wrong : Array[String] = []
  for place in places {
    let refused = conditions
      .filter(condition => cpl_refusal(place.0, condition.1) is Some(_))
      .map(condition => condition.0)
      .join(" ")
    if refused != place.1 {
      wrong.push("\{place.0}: \{refused}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
test "a lock on a hierarchy names the column of their parent" {
  let answer = fn(parent_key : String) -> String {
    let lock = @core.AdmissionLockMode::hierarchy_lock(
      record_name="Doc",
      parent_key~,
      root_id_path="payload.root",
    )
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "cpl",
          entities=[
            @core.Entity::new("Doc", properties=[
              @core.Property::string("above", nullable=true),
              @core.Property::custom("tag", cpl_type(), nullable=true),
            ]),
            @core.Entity::new("Person", properties=[]),
          ],
          relations=[
            @core.Relation::new(
              name=Some("Parent"),
              source="Doc",
              source_property="parent",
              target="Doc",
              target_property="children",
              cardinality=ManyToOne,
            ),
            @core.Relation::new(
              name=Some("Author"),
              source="Doc",
              source_property="author",
              target="Person",
              target_property="written",
              cardinality=ManyToOne,
            ),
          ],
          interactions=[
            @core.Interaction::new(
              name="Do",
              action=@core.Action::new("Do"),
              visibility=Public,
              payload=Some(
                @core.Payload::new([
                  @core.PayloadItem::new("root", Scalar(String)),
                ]),
              ),
              admission_snapshot=Some(@core.AdmissionSnapshot::new([lock])),
            ),
          ],
          custom_property_types=[cpl_type()],
        ),
      ])
      "yes"
    } catch {
      InvalidInteraction(..) => "no"
      _ => "another error"
    }
  }
  let answers = ["above", "parent", "tag", "author", "children"].map(key => {
    "\{key} \{answer(key)}"
  })
  assert_eq(answers, [
    "above yes", "parent yes", "tag no", "author no", "children no",
  ])
}

///|
test "a condition on the links of a computation goes no further than their ends" {
  let text = Json::string("x")
  let answer = fn(exp : @core.BoolExp) -> String {
    let columns = [
      @core.Property::string("title", nullable=true),
      @core.Property::json("meta", nullable=true),
    ]
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "cpl",
          entities=[
            @core.Entity::new("Doc", properties=columns),
            @core.Entity::new("Person", properties=columns),
          ],
          relations=[
            @core.Relation::new(
              name=Some("Share"),
              source="Person",
              source_property="shared",
              target="Doc",
              target_property="readers",
              cardinality=ManyToMany,
              properties=columns,
            ),
            @core.Relation::new(
              name=Some("Author"),
              source="Doc",
              source_property="author",
              target="Person",
              target_property="written",
              cardinality=ManyToOne,
            ),
          ],
          dictionaries=[
            @core.RealDictionary::new(
              "total",
              Int,
              computation=Some(
                Count(
                  @core.CountSpec::new(record_name="Share", match_exp=Some(exp)),
                ),
              ),
            ),
          ],
        ),
      ])
      "yes"
    } catch {
      InvalidComputation(..) => "no"
      _ => "another error"
    }
  }
  let answers : Array[String] = []
  for
    path in [
      "title", "meta.a", "target.title", "target.meta.a", "target.author.title",
      "target.author.meta.a", "target.shared.title",
    ] {
    let of_a_value = answer(@core.BoolExp::atom(path, @core.MatchOp::eq(text)))
    let of_a_column = answer(FieldRef(lhs="source.title", op=Eq, rhs=path))
    answers.push("\{path} \{of_a_value} \{of_a_column}")
  }
  let above = @core.BoolExp::hierarchy_match(
    parent_key="target.title",
    root_id=text,
  )
  answers.push("above \{answer(above)}")
  assert_eq(answers, [
    "title yes yes", "meta.a yes yes", "target.title yes yes", "target.meta.a yes yes",
    "target.author.title yes no", "target.author.meta.a yes no", "target.shared.title no no",
    "above no",
  ])
}
