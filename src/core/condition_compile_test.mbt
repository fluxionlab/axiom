// A condition of a view is applied to every write of what it is a view of, one
// of a policy to every read. One that the storage refuses whatever the rows are
// does not compile, wherever it is declared.

///|
fn ccp_custom() -> @core.CustomPropertyTypeDesc {
  @core.CustomPropertyTypeDesc::new(
    "ccp_tag",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
}

///|
/// Where `exp`, a condition on `Doc`, compiles: as that of a view of `Doc`, of
/// a view of the links to `Doc`, and of a policy. What refuses it is named.
fn ccp_answer(exp : @core.BoolExp, on_link : @core.BoolExp?) -> String {
  let docs = [
    @core.Property::string("title"),
    @core.Property::string("other"),
    @core.Property::int("level"),
    @core.Property::decimal("price", precision=10, scale=2),
    @core.Property::custom("tag", ccp_custom()),
  ]
  let relations = [
    @core.Relation::new(
      name=Some("Share"),
      source="Person",
      source_property="shared",
      target="Doc",
      target_property="readers",
      cardinality=ManyToMany,
      properties=[
        @core.Property::string("role"),
        @core.Property::custom("mark", ccp_custom()),
      ],
    ),
    @core.Relation::new(
      name=Some("Author"),
      source="Doc",
      source_property="author",
      target="Person",
      target_property="written",
      cardinality=ManyToOne,
    ),
  ]
  let compile = fn(
    place : String,
    views : Array[@core.Entity],
    links : Array[@core.Relation],
    interactions : Array[@core.Interaction],
  ) -> String {
    try {
      let _ = @core.Schema::new(
        entities=[
          @core.Entity::new("Person", properties=[
            @core.Property::string("team"),
            @core.Property::custom("badge", ccp_custom()),
          ]),
          @core.Entity::new("Doc", properties=docs),
          ..views,
        ],
        relations=[..relations, ..links],
        interactions~,
        custom_property_types=[ccp_custom()],
      )
      place
    } catch {
      @core.SchemaError::ConflictingDeclaration(kind~, name~, ..) =>
        "no \{kind} \{name}"
      @core.SchemaError::InvalidInteraction(interaction~, detail~) =>
        "no \{interaction} " +
        (if detail.has_prefix("DataPolicy.match_exp: ") {
          "policy"
        } else {
          "?"
        })
      _ => "another error"
    }
  }
  let view = @core.Entity::filtered("DocView", base_entity="Doc", match_exp=exp)
  let policy = @core.Interaction::new(
    name="List",
    action=@core.Action::new("List", kind=Get),
    data=Some(
      @core.Data::new(
        "Doc",
        policy=Some(@core.DataPolicy::new(match_exp=Some(exp))),
      ),
    ),
    visibility=Public,
  )
  let answers = [compile("view", [view], [], [])]
  if on_link is Some(match_exp) {
    let links = @core.Relation::filtered(
      name="ShareView",
      base_relation="Share",
      source="Person",
      source_property="shared_view",
      target="Doc",
      target_property="readers_view",
      cardinality=ManyToMany,
      match_exp~,
    )
    answers.push(compile("links", [], [links], []))
  }
  answers.push(compile("policy", [], [], [policy]))
  answers.join(", ")
}

///|
/// Names the conditions that are not answered as `expected`. Each is given on
/// `Doc`, and on the links to it by `target.`.
fn ccp_check(
  cases : Array[(String, (String) -> @core.BoolExp)],
  expected : String,
) -> Unit raise {
  let wrong : Array[String] = []
  for c in cases {
    let answer = ccp_answer((c.1)(""), Some((c.1)("target.")))
    if answer != expected {
      wrong.push("\{c.0}: \{answer}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
fn ccp_is(key : String, op : @core.MatchOp) -> (String) -> @core.BoolExp {
  at => @core.BoolExp::atom(at + key, op)
}

///|
fn ccp_ref(lhs : String, rhs : String) -> (String) -> @core.BoolExp {
  at => FieldRef(lhs=at + lhs, op=Eq, rhs=at + rhs)
}

///|
test "a condition that no row can be asked does not compile, as a view or a policy" {
  let refused = "no FilteredEntity DocView, no FilteredRelation ShareView, no List policy"
  let text = Json::string("x")
  let cases : Array[(String, (String) -> @core.BoolExp)] = [
    ("custom type compared", ccp_ref("tag", "tag")),
    ("text with custom type", ccp_ref("title", "tag")),
    ("custom type of the author", ccp_ref("title", "author.badge")),
    ("many records compared", ccp_ref("title", "readers.team")),
    ("not a column compared", ccp_ref("title", "author.nope")),
    ("custom type in a list", ccp_is("tag", @core.MatchOp::in_([text]))),
    ("custom type in no list", ccp_is("tag", @core.MatchOp::not_in([]))),
    (
      "custom type, many hops",
      ccp_is("readers.badge", @core.MatchOp::in_([text])),
    ),
    ("over nothing", ccp_is("level", @core.MatchOp::gt(Json::null()))),
    ("from nothing", ccp_is("title", @core.MatchOp::gte(Json::null()))),
    ("under nothing", ccp_is("level", @core.MatchOp::lt(Json::null()))),
    ("up to nothing", ccp_is("tag", @core.MatchOp::lte(Json::null()))),
    ("not a decimal", ccp_is("price", @core.MatchOp::eq(text))),
    ("a truth value", ccp_is("price", @core.MatchOp::ne(Json::boolean(true)))),
    ("an object", ccp_is("price", @core.MatchOp::eq({ "a": 1 }))),
    (
      "too many places",
      ccp_is("price", @core.MatchOp::gt(Json::string("1.255"))),
    ),
    ("too large", ccp_is("price", @core.MatchOp::lt(Json::number(123456789.0)))),
    (
      "one in the list",
      ccp_is("price", @core.MatchOp::in_([Json::number(1.5), text])),
    ),
    ("no such column", ccp_is("author.nope", @core.MatchOp::eq(text))),
    ("no such relation", ccp_is("title.nope", @core.MatchOp::eq(text))),
    ("a relation", ccp_is("readers", IsNull)),
    (
      "within",
      at => {
        @core.BoolExp::not_(
          @core.BoolExp::or_(
            @core.BoolExp::True,
            ccp_is("price", @core.MatchOp::eq(text))(at),
          ),
        )
      },
    ),
  ]
  ccp_check(cases, refused)
}

///|
test "a condition that rows can be asked compiles, as a view or a policy" {
  let text = Json::string("x")
  let cases : Array[(String, (String) -> @core.BoolExp)] = [
    ("two columns", ccp_ref("title", "other")),
    ("a column of the author", ccp_ref("title", "author.team")),
    ("custom type", ccp_is("tag", @core.MatchOp::eq(text))),
    ("custom type without a value", ccp_is("tag", IsNull)),
    ("nothing", ccp_is("level", @core.MatchOp::ne(Json::null()))),
    ("nothing in the list", ccp_is("price", @core.MatchOp::in_([Json::null()]))),
    ("empty list", ccp_is("title", @core.MatchOp::in_([]))),
    ("decimal", ccp_is("price", @core.MatchOp::eq(Json::string("1.50")))),
    (
      "decimal, zeros at the end",
      ccp_is("price", @core.MatchOp::eq(Json::string("1.5000"))),
    ),
    ("number", ccp_is("price", @core.MatchOp::gt(Json::number(1.5)))),
    (
      "whole number",
      ccp_is("price", @core.MatchOp::gt(Json::number(12345678.0))),
    ),
    ("many hops", ccp_is("readers.written.title", Contains("x"))),
  ]
  ccp_check(cases, "view, links, policy")
}

///|
/// A view of an entity may ask for other records, that of a relation may not.
test "what a condition joins other records by can be compared" {
  let exists = fn(host_property : String, source_property : String) {
    ccp_answer(
      @core.BoolExp::exists(target_entity="Person", join_pairs=[
        @core.KeyEquiJoinPair::new(host_property~, source_property~),
      ]),
      None,
    )
  }
  let filtered = ccp_answer(
    @core.BoolExp::exists(
      target_entity="Person",
      join_pairs=[
        @core.KeyEquiJoinPair::new(host_property="title", source_property="id"),
      ],
      filter=@core.BoolExp::atom("written.nope", IsNull),
    ),
    None,
  )
  let refused = "no FilteredEntity DocView, no List policy"
  assert_eq(
    [
      exists("title", "team"),
      exists("tag", "team"),
      exists("title", "badge"),
      exists("readers.team", "team"),
      exists("title", "written.title"),
      filtered,
    ],
    ["view, policy", refused, refused, refused, refused, refused],
  )
}

///|
/// Links that are a foreign key are not rows, and have no id of their own.
test "a view of links that are a foreign key does not ask for their id" {
  let answer = fn(properties : Array[@core.Property]) {
    try {
      let _ = @core.Schema::new(
        entities=[@core.Entity::new("Person"), @core.Entity::new("Doc")],
        relations=[
          @core.Relation::new(
            name=Some("Author"),
            source="Doc",
            source_property="author",
            target="Person",
            target_property="written",
            cardinality=ManyToOne,
            properties~,
          ),
          @core.Relation::filtered(
            name="AuthorView",
            base_relation="Author",
            source="Doc",
            source_property="author_view",
            target="Person",
            target_property="written_view",
            cardinality=ManyToOne,
            match_exp=@core.BoolExp::atom("id", IsNotNull),
          ),
        ],
      )
      "compiles"
    } catch {
      @core.SchemaError::ConflictingDeclaration(kind~, name~, ..) =>
        "no \{kind} \{name}"
      _ => "another error"
    }
  }
  assert_eq([answer([]), answer([@core.Property::string("role")])], [
    "no FilteredRelation AuthorView", "compiles",
  ])
}

///|
/// `Vip` is a view of `Member` and an input of `Reader`, whose table is then
/// that of `Member` too; `Fan` and `Follow` are the same for relations.
test "a view that is merged is asked for the columns of what it is a view of" {
  let is_set = fn(key : String) { @core.BoolExp::atom(key, IsNotNull) }
  let relation = fn(name : String, property : String) {
    @core.Relation::new(
      name=Some(name),
      source="Member",
      source_property=name.to_lower(),
      target="Partner",
      target_property=name.to_lower() + "_of",
      cardinality=ManyToMany,
      properties=[@core.Property::string(property)],
    )
  }
  let compiles = fn(tier : String, since : String, policy : (String, String)) {
    try {
      let _ = @core.Schema::new(
        entities=[
          @core.Entity::new("Member", properties=[
            @core.Property::string("tier"),
          ]),
          @core.Entity::new("Partner", properties=[
            @core.Property::string("code"),
          ]),
          @core.Entity::filtered(
            "Vip",
            base_entity="Member",
            match_exp=is_set(tier),
          ),
          @core.Entity::merged("Reader", input_entities=["Vip", "Partner"]),
        ],
        relations=[
          relation("Fan", "since"),
          relation("Critic", "score"),
          @core.Relation::filtered(
            name="OldFan",
            base_relation="Fan",
            source="Member",
            source_property="old_fan",
            target="Partner",
            target_property="old_fan_of",
            cardinality=ManyToMany,
            match_exp=is_set(since),
          ),
          @core.Relation::merged(
            name="Follow",
            input_relations=["OldFan", "Critic"],
            source="Member",
            source_property="follow",
            target="Partner",
            target_property="follow_of",
            cardinality=ManyToMany,
          ),
        ],
        interactions=[
          @core.Interaction::new(
            name="List",
            action=@core.Action::new("List", kind=Get),
            data=Some(
              @core.Data::new(
                policy.0,
                policy=Some(
                  @core.DataPolicy::new(match_exp=Some(is_set(policy.1))),
                ),
              ),
            ),
            visibility=Public,
          ),
        ],
      )
      true
    } catch {
      _ => false
    }
  }
  assert_eq(
    [
      compiles("tier", "since", ("Vip", "tier")),
      compiles("tier", "since", ("OldFan", "since")),
      compiles("nope", "since", ("Vip", "tier")),
      compiles("tier", "nope", ("Vip", "tier")),
      compiles("tier", "since", ("OldFan", "nope")),
    ],
    [true, true, false, false, false],
  )
}

///|
/// The records above one are those of the same kind that a column, or the
/// foreign key of a relation, names. A view of that relation keeps no column.
test "a view of records by a hierarchy names the column of their parent" {
  let answer = fn(on_links : Bool, parent_key : String) {
    let match_exp = @core.BoolExp::hierarchy_match(
      parent_key~,
      root_id=Json::string("a"),
    )
    let relation = fn(name : String, target : String, base : String?) {
      let (source_property, target_property) = (name.to_lower(), "of_" + name)
      match base {
        None =>
          @core.Relation::new(
            name=Some(name),
            source="Doc",
            source_property~,
            target~,
            target_property~,
            cardinality=ManyToOne,
          )
        Some(base_relation) =>
          @core.Relation::filtered(
            name~,
            base_relation~,
            source="Doc",
            source_property~,
            target~,
            target_property~,
            cardinality=ManyToOne,
            match_exp=if name == "DocView" {
              match_exp
            } else {
              @core.BoolExp::atom("source.title", IsNotNull)
            },
          )
      }
    }
    let entities = [
      @core.Entity::new("Person"),
      @core.Entity::new("Doc", properties=[
        @core.Property::string("title"),
        @core.Property::string("above"),
        @core.Property::custom("tag", ccp_custom()),
      ]),
    ]
    let relations = [
      relation("Author", "Person", None),
      relation("Parent", "Doc", None),
      relation("Titled", "Doc", Some("Parent")),
    ]
    if on_links {
      relations.push(relation("DocView", "Person", Some("Author")))
    } else {
      entities.push(
        @core.Entity::filtered("DocView", base_entity="Doc", match_exp~),
      )
    }
    try {
      let _ = @core.Schema::new(entities~, relations~, custom_property_types=[
        ccp_custom(),
      ])
      "compiles"
    } catch {
      @core.SchemaError::ConflictingDeclaration(name="DocView", ..) => "refused"
      _ => "another error"
    }
  }
  for place in [(false, ""), (true, "source.")] {
    let (on_links, at) = place
    assert_eq(
      ["above", "parent", "tag", "author", "titled"].map(key => {
        answer(on_links, at + key)
      }),
      ["compiles", "compiles", "refused", "refused", "refused"],
    )
  }
}
