// What a declaration has a computation run again for, path by path. The plan, the graph of
// dependencies and the subscriptions at run time are all made from this.

///|
/// `User` has many `Post`, over a relation with a column of its own and over one without;
/// `Active` is a view of `User`, `Any` is `User` and `Bot` merged.
fn cso_shapes() -> @core.RecordShapes raise @core.SchemaError {
  let named = @core.Property::string("name", nullable=true)
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cso",
      entities=[
        @core.Entity::new("User", properties=[
          named,
          // A column called like a record.
          @core.Property::string("Tag", nullable=true),
        ]),
        @core.Entity::new("Bot", properties=[named]),
        @core.Entity::new("Post", properties=[
          @core.Property::string("title", nullable=true),
        ]),
        @core.Entity::new("Tag", properties=[named]),
        @core.Entity::filtered(
          "Active",
          base_entity="User",
          match_exp=@core.BoolExp::atom(
            "name",
            @core.MatchOp::eq(Json::string("x")),
          ),
        ),
        @core.Entity::merged("Any", input_entities=["User", "Bot"], common_properties=[
          named,
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Likes"),
          source="User",
          source_property="liked",
          target="Post",
          target_property="fans",
          cardinality=ManyToMany,
          properties=[@core.Property::string("since", nullable=true)],
        ),
        @core.Relation::new(
          name=Some("Wrote"),
          source="Active",
          source_property="posts",
          target="Post",
          target_property="author",
          cardinality=OneToMany,
        ),
      ],
    ),
  ]).shapes()
}

///|
fn cso_text(sources : Array[@core.ComputationSource]) -> String {
  sources
  .map(source => {
    match source {
      Rows(record~, any_column~, interactions~) =>
        record +
        (if any_column { ".*" } else { "" }) +
        (match interactions {
          Some(names) => "{" + names.iter().join(",") + "}"
          None => ""
        })
      Passed(record~) => "+" + record
      Column(record~, column~) => "\{record}.\{column}"
      Dictionary(name~) => "$" + name
      OwnRow(record~) => "own " + record
      Trigger(record~, ..) => "on " + record
    }
  })
  .join(" ")
}

///|
fn cso_property(
  shapes : @core.RecordShapes,
  owner : String?,
  path : String,
) -> String {
  cso_text(
    shapes.sources_of_data_deps(
      owner,
      [@core.DataDepSpec::new("d", PropertyDep(property_path=path))],
      [],
    ),
  )
}

///|
test "a property names the record it is of, unless the row computed for has such a column" {
  let shapes = cso_shapes()
  // With no row to start from there is nothing else it could name.
  assert_true(shapes.is_qualified(None, "Post.title"))
  assert_true(shapes.is_qualified(Some("User"), "Post.title"))
  assert_true(shapes.is_qualified(Some("User"), "_InteractionEvent_.user_id"))
  assert_false(shapes.is_qualified(Some("User"), "Tag.name"))
  assert_true(shapes.is_qualified(Some("Post"), "Tag.name"))
  assert_false(shapes.is_qualified(Some("User"), "liked.title"))
  assert_false(shapes.is_qualified(Some("User"), "nowhere.title"))
  assert_false(shapes.is_qualified(Some("User"), "name"))
  // The ends of a link come before a record of that name.
  assert_false(shapes.is_qualified(Some("Likes"), "source.name"))
  assert_true(shapes.is_qualified(Some("Likes"), "Post.title"))
}

///|
test "a property that names its record depends on the rows and the column of it" {
  let shapes = cso_shapes()
  for owner in [None, Some("User")] {
    assert_eq(cso_property(shapes, owner, "Post.title"), "+Post Post.title")
  }
  assert_eq(cso_property(shapes, Some("Post"), "title"), "own Post Post.title")
  assert_eq(cso_property(shapes, None, "Post"), "Post.*")
}

///|
test "a path over a relation depends on the relation and on what is at its other end" {
  let shapes = cso_shapes()
  assert_eq(
    cso_property(shapes, Some("User"), "liked.title"),
    "own User User.liked +Likes +Post Post.title",
  )
  // A view and a merged record have the relations of what they are made of.
  assert_eq(
    cso_property(shapes, Some("Active"), "liked.title"),
    "own Active Active.liked +Likes +Post Post.title",
  )
  assert_eq(
    cso_property(shapes, Some("Any"), "liked.title"),
    "own Any Any.liked +Likes +Post Post.title",
  )
  assert_eq(
    cso_property(shapes, Some("User"), "liked.&.since"),
    "own User User.liked +Likes Likes.since",
  )
  assert_eq(
    cso_property(shapes, None, "Likes.target.title"),
    "+Likes +Post Post.title",
  )
  assert_eq(
    cso_property(shapes, Some("User"), "liked.author.name"),
    "own User User.liked +Likes +Post Post.author +Wrote +Active Active.name",
  )
}

///|
test "the interactions of event rows are known only when every source names them" {
  let shapes = cso_shapes()
  let event = @core.interaction_event_entity_name
  let rows = (names : Array[String]) => {
    @core.DataDepSpec::new(
      names.join("-"),
      RecordDep(
        record_name=event,
        attribute_query=["user_id"],
        match_exp=if names.is_empty() {
          None
        } else {
          Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::in_(names.map(name => Json::string(name))),
            ),
          )
        },
      ),
    )
  }
  let column = @core.DataDepSpec::new(
    "column",
    PropertyDep(property_path=event + ".user_id"),
  )
  let heard = (deps : Array[@core.DataDepSpec]) => {
    @core.interactions_that_reach(
      shapes.sources_of_data_deps(None, deps, []),
      event,
    ).map(names => names.iter().join(","))
  }
  assert_eq(heard([rows(["b", "a"])]), Some("a,b"))
  assert_eq(heard([rows(["a"]), rows(["c"])]), Some("a,c"))
  assert_eq(heard([rows(["a"]), rows([])]), None)
  assert_eq(heard([rows(["a"]), column]), None)
  assert_eq(heard([]), Some(""))
}

///|
test "an aggregate over links to a view depends on the rows of the view" {
  let shapes = cso_shapes()
  let count = (record, property) => {
    cso_text(
      shapes.sources(
        Some("Post"),
        Count(@core.CountSpec::new(record_name=record, property_name=property)),
        None,
      ),
    )
  }
  assert_eq(count("Active", Some("author")), "Active Wrote.* +Active")
  assert_eq(count("User", Some("fans")), "User Likes.*")
  assert_eq(count("Wrote", None), "Wrote +Active")
}
