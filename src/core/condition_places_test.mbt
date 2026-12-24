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
  let constraints : Array[@core.UniqueConstraint] = []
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
    "UniqueConstraint" =>
      constraints.push(
        @core.UniqueConstraint::new("one", ["level"], where_clause=match_exp),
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
          @core.Entity::new("Doc", properties=doc, indexes~, constraints~),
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
    | InvalidConstraint(detail~, ..)
    | UnknownReference(owner_kind="UniqueConstraintWhere", ref_name=detail, ..)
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
  // One that is asked of a row that changes, and of the database at first
  let of_an_aggregation = of_a_computation + " exists above"
  let of_a_row = "many path relation parent join in-text json+ref null+exists exists above"
  let of_a_process = "list null decimal custom many path relation parent join json json-far json-ref in-text json+ref null+exists"
  let of_a_lock = "list null decimal custom many path relation parent join json json-far json-ref in-text json+ref null+exists text"
  let of_an_index = "fits null decimal many path relation parent join json json-far json-ref in-text json+ref null+exists ref exists above"
  let places = [
    ("Count", of_an_aggregation),
    ("Summation", of_an_aggregation),
    ("WeightedSummation", of_an_aggregation),
    ("Average", of_an_aggregation),
    ("Min", of_an_aggregation),
    ("Max", of_an_aggregation),
    ("LatestBy", of_an_aggregation),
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
    ("UniqueConstraint", of_an_index),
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

///|
/// Compiles an aggregation of `Doc` on `Host` that finds its rows by `links`.
fn cpl_aggregation(
  kind : String,
  links : String,
  exp : @core.BoolExp,
) -> Bool raise {
  let record_name = "Doc"
  let value_field = "level"
  let match_exp = Some(exp)
  let (property_name, join_key) : (String?, @core.JoinKeySpec?) = match links {
    "all" => (None, None)
    "equal" =>
      (
        None,
        Some(
          KeyEquiJoin(pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="title",
              source_property="title",
            ),
          ]),
        ),
      )
    "path of the row" =>
      (
        None,
        Some(@core.JoinKeySpec::relation_path("Owner", direction=FromTarget)),
      )
    "path apart" => (None, Some(@core.JoinKeySpec::relation_path("Shelf")))
    property => (Some(property), None)
  }
  let (scalar, computation) : (@core.ScalarType, @core.ComputationSpec) = match
    kind {
    "Count" =>
      (
        Int,
        Count(@core.CountSpec::new(record_name~, property_name~, match_exp~)),
      )
    "Summation" =>
      (
        Int,
        Summation(
          @core.SummationSpec::new(
            record_name~,
            property_name~,
            value_field~,
            match_exp~,
          ),
        ),
      )
    "WeightedSummation" =>
      (
        Float,
        WeightedSummation(
          @core.WeightedSummationSpec::new(
            record_name~,
            property_name~,
            weight_field="level",
            value_field~,
            match_exp~,
          ),
        ),
      )
    "Average" =>
      (
        Float,
        Average(
          @core.AverageSpec::new(
            record_name~,
            property_name~,
            value_field~,
            match_exp~,
          ),
        ),
      )
    "Min" =>
      (
        Int,
        Min(
          @core.MinSpec::new(
            record_name~,
            property_name~,
            join_key~,
            value_field~,
            match_exp~,
          ),
        ),
      )
    "Max" =>
      (
        Int,
        Max(
          @core.MaxSpec::new(
            record_name~,
            property_name~,
            join_key~,
            value_field~,
            match_exp~,
          ),
        ),
      )
    "LatestBy" =>
      (
        Int,
        LatestBy(
          @core.LatestBySpec::new(
            record_name~,
            property_name~,
            join_key~,
            order_field="level",
            value_field~,
            match_exp~,
          ),
        ),
      )
    "Any" =>
      (
        Boolean,
        Any(@core.AnySpec::new(record_name~, property_name~, match_exp~)),
      )
    "Every" =>
      (
        Boolean,
        Every(@core.EverySpec::new(record_name~, property_name~, match_exp~)),
      )
    _ => fail(kind)
  }
  let relation = fn(
    name : String,
    from_host : Bool,
    cardinality : @core.Cardinality,
    properties : Array[@core.Property],
  ) {
    let (source, target) = if from_host {
      ("Host", "Doc")
    } else {
      ("Doc", "Host")
    }
    let on_host = name.to_lower()
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property=if from_host { on_host } else { on_host + "_of" },
      target~,
      target_property=if from_host { on_host + "_of" } else { on_host },
      cardinality~,
      properties~,
    )
  }
  let words = [
    @core.Property::string("title", nullable=true),
    @core.Property::int("level", nullable=true),
    @core.Property::custom("tag", cpl_type(), nullable=true),
    @core.Property::json("meta", nullable=true),
  ]
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "cpl",
        entities=[
          @core.Entity::new("Doc", properties=words),
          @core.Entity::new("Person", properties=words),
          @core.Entity::new("Host", properties=[
            @core.Property::string("title", nullable=true),
            @core.Property::new(
              "found",
              Scalar(scalar),
              nullable=true,
              computation=Some(computation),
            ),
          ]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Author"),
            source="Doc",
            source_property="author",
            target="Person",
            target_property="written",
            cardinality=ManyToOne,
          ),
          relation("Owner", false, ManyToOne, []),
          relation("Held", true, OneToMany, []),
          relation("Paired", false, OneToOne, []),
          relation("Current", true, ManyToOne, []),
          relation("Only", true, OneToOne, []),
          relation("Shelf", true, ManyToMany, []),
          relation("Noted", false, ManyToOne, [@core.Property::string("note")]),
          relation("Part", false, ManyToOne, []),
          relation("Other", false, ManyToOne, []),
          @core.Relation::new(
            name=Some("Whole"),
            source="Doc",
            source_property="whole_of",
            target="Host",
            target_property="whole",
            cardinality=ManyToOne,
            merged=Some(
              @core.MergedRelationSpec::new(input_relations=["Part", "Other"]),
            ),
          ),
          @core.Relation::filtered(
            name="Seen",
            base_relation="Owner",
            source="Doc",
            source_property="seen_of",
            target="Host",
            target_property="seen",
            cardinality=ManyToOne,
            match_exp=@core.BoolExp::atom("source.level", IsNotNull),
          ),
        ],
        custom_property_types=[cpl_type()],
      ),
    ])
    true
  } catch {
    InvalidComputation(..) => false
    err => raise err
  }
}

///|
test "what a condition of an aggregation may ask depends on where its links are" {
  let text = Json::string("x")
  let list = fn(path : String) {
    @core.BoolExp::atom(path, @core.MatchOp::in_([text]))
  }
  let conditions : Array[(String, @core.BoolExp)] = [
    ("far", @core.BoolExp::atom("author.title", @core.MatchOp::eq(text))),
    ("far-ref", FieldRef(lhs="title", op=Eq, rhs="author.title")),
    ("list", list("tag")),
    ("far-list", list("author.tag")),
    ("json+list", And(@core.BoolExp::atom("meta.a", IsNotNull), list("tag"))),
    ("above", @core.BoolExp::hierarchy_match(parent_key="title", root_id=text)),
  ]
  let of_the_row = [
    "all", "owner", "held", "paired", "equal", "path of the row",
  ]
  let of_the_host = ["current", "only"]
  let apart = ["shelf", "noted", "seen", "part", "path apart"]
  // Whether the database is asked, or the rows are, with what they lead to or
  // without
  let database = "list far-list above"
  let rows = "far-list above"
  let rows_alone = "far-ref far-list above"
  let wrong : Array[String] = []
  for
    kind in [
      ("Count", database, rows),
      ("WeightedSummation", database, rows),
      ("Average", database, rows),
      ("Summation", database, database),
      ("Min", database, rows_alone),
      ("Max", database, rows_alone),
      ("LatestBy", database, rows_alone),
      ("Any", rows, rows),
      ("Every", rows, rows),
    ] {
    for
      group in [
        (of_the_row, kind.1),
        (of_the_host, kind.2),
        (apart, rows_alone),
      ] {
      for links in group.0 {
        if links is ("equal" | "path of the row" | "path apart") &&
          !(kind.0 is ("Min" | "Max" | "LatestBy")) {
          continue
        }
        let refused = conditions
          .filter(condition => !cpl_aggregation(kind.0, links, condition.1))
          .map(condition => condition.0)
          .join(" ")
        if refused != group.1 {
          wrong.push("\{kind.0} by \{links}: \{refused}")
        }
      }
    }
  }
  assert_eq(wrong, [])
}
