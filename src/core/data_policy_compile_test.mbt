// What a `DataPolicy` says is applied to every read of its interaction. One
// that says what no read can apply does not compile.

///|
fn dpc_text(key : String) -> @core.BoolExp {
  @core.BoolExp::atom(key, @core.MatchOp::eq(Json::string("x")))
}

///|
fn dpc_exists(filter : @core.BoolExp) -> @core.BoolExp {
  @core.BoolExp::exists(
    target_entity="Person",
    join_pairs=[
      @core.KeyEquiJoinPair::new(host_property="id", source_property="id"),
    ],
    filter~,
  )
}

///|
/// `compiles`, or the error, for an interaction `List` that reads `record`.
fn dpc_answer(record : String, policy : @core.DataPolicy) -> String {
  let entity = fn(name : String, properties : Array[@core.Property]) {
    @core.Entity::new(name, properties~)
  }
  let relation = fn(
    name : String,
    source : (String, String),
    target : (String, String),
    cardinality : @core.Cardinality,
    properties : Array[@core.Property],
  ) {
    @core.Relation::new(
      name=Some(name),
      source=source.0,
      source_property=source.1,
      target=target.0,
      target_property=target.1,
      cardinality~,
      properties~,
    )
  }
  let module_ = @core.SchemaModule::new(
    "dpc",
    entities=[
      entity("Person", [@core.Property::string("team")]),
      entity("Doc", [
        @core.Property::string("title"),
        @core.Property::int("level"),
      ]),
      @core.Entity::filtered(
        "OpenDoc",
        base_entity="Doc",
        match_exp=dpc_text("title"),
      ),
    ],
    relations=[
      relation("Share", ("Person", "shared"), ("Doc", "readers"), ManyToMany, [
        @core.Property::string("role"),
      ]),
      @core.Relation::filtered(
        name="OwnerShare",
        base_relation="Share",
        source="Person",
        source_property="owned",
        target="Doc",
        target_property="owners",
        cardinality=ManyToMany,
        match_exp=dpc_text("role"),
      ),
      relation("Author", ("Doc", "author"), ("Person", "written"), ManyToOne, []),
      relation("Folder", ("Doc", "parent"), ("Doc", "children"), ManyToOne, []),
    ],
    interactions=[
      @core.Interaction::new(
        name="List",
        action=@core.Action::new("List", kind=Get),
        data=Some(@core.Data::new(record, policy=Some(policy))),
        visibility=Public,
      ),
    ],
  )
  try {
    let _ = @core.Schema::compile([module_])
    "compiles"
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, detail~) =>
      "\{interaction}: \{detail}"
    @core.SchemaError::UnknownReference(owner_name~, ref_name~, ..) =>
      "\{owner_name}: no \{ref_name}"
    _ => "another error"
  }
}

///|
/// Names the cases that do not begin with what is expected of them.
fn dpc_check(
  cases : Array[(String, @core.DataPolicy)],
  expected : String,
) -> Unit raise {
  let wrong : Array[String] = []
  for i, c in cases {
    let answer = dpc_answer(c.0, c.1)
    if !answer.has_prefix(expected) {
      wrong.push("\{i} \{c.0}: \{answer}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
test "a policy that every read can apply compiles" {
  let modifier = fn(value : Json) {
    @core.DataPolicy::new(modifier=Some(value))
  }
  let columns = fn(names : Array[String]) {
    @core.DataPolicy::new(attribute_query=names)
  }
  let matching = fn(match_exp : @core.BoolExp) {
    @core.DataPolicy::new(match_exp=Some(match_exp))
  }
  let below = fn(parent_key : String) {
    matching(
      @core.BoolExp::hierarchy_match(parent_key~, root_id=Json::string("r")),
    )
  }
  dpc_check(
    [
      ("Doc", columns(["*"])),
      ("Doc", columns(["id", "Doc.*"])),
      ("OpenDoc", columns(["OpenDoc.*"])),
      ("OpenDoc", columns(["Doc.*"])),
      ("Doc", columns(["id", "title", "author", "readers"])),
      ("Share", columns(["id", "source_id", "target_id", "role"])),
      ("OwnerShare", columns(["Share.*"])),
      ("Author", columns(["source_id", "target_id"])),
      ("Doc", modifier({})),
      ("Doc", modifier({ "limit": 0, "offset": 2 })),
      ("Doc", modifier({ "orderBy": [["level", "desc"]] })),
      (
        "Doc",
        modifier({
          "order_by": { "field": "author.team", "dir": "ASC", "nulls": "last" },
        }),
      ),
      (
        "Share",
        modifier({
          "orderBy": [
            { "property": "target.author.team" },
            ["source_id", "asc"],
          ],
        }),
      ),
      ("Doc", matching(dpc_text("readers.written.title"))),
      ("Doc", matching(dpc_exists(dpc_text("written.title")))),
      ("Doc", below("parent")),
      ("Share", matching(dpc_text("target.readers.team"))),
      ("Share", matching(dpc_text("source.id"))),
      ("Share", matching(dpc_text("target_id"))),
      ("Author", matching(dpc_text("source_id"))),
      ("Share", below("target.parent")),
      ("Folder", below("source.parent")),
    ],
    "compiles",
  )
}

///|
test "a policy whose modifier is not understood is refused by name" {
  let modifiers : Array[Json] = [
    [],
    null,
    5,
    { "limit": "1" },
    { "limit": null },
    { "limit": -1 },
    { "limit": 1.5 },
    { "limit": 4294967296 },
    { "offset": "1" },
    { "Limit": 1 },
    { "limit": 1, "page": 2 },
    { "orderBy": "level" },
    { "orderBy": ["level", "desc"] },
    { "orderBy": [["level"]] },
    { "orderBy": [["level", "down"]] },
    { "orderBy": [["level", "asc", "last"]] },
    { "orderBy": [{ "direction": "desc" }] },
    { "orderBy": [{ "property": "level", "field": "level" }] },
    { "orderBy": [{ "property": "level", "direction": "down" }] },
    { "orderBy": [{ "property": "level", "nulls": "never" }] },
    { "orderBy": [{ "property": "level", "by": 1 }] },
    { "orderBy": [], "order_by": [] },
    { "orderBy": [["nope", "asc"]] },
    { "orderBy": [["author.nope", "asc"]] },
    { "orderBy": [["readers", "asc"]] },
    { "orderBy": [["readers.team", "asc"]] },
  ]
  let cases = modifiers.map(modifier => {
    ("Doc", @core.DataPolicy::new(modifier=Some(modifier)))
  })
  dpc_check(cases, "List: DataPolicy.modifier")
}

///|
test "a policy that limits columns names columns of what it reads" {
  let of = fn(record : String, name : String) {
    (record, @core.DataPolicy::new(attribute_query=["id", name]))
  }
  dpc_check(
    [
      of("Doc", "Person.*"),
      of("Doc", "author.*"),
      of("Doc", "OpenDoc.*"),
      of("Doc", ".*"),
      of("Doc", "nope"),
      of("Doc", "author.team"),
      of("Doc", ""),
      of("Share", "source"),
      of("Share", "source.team"),
      of("Share", "Person.*"),
      of("Author", "source_id"),
    ],
    "List: DataPolicy.attribute_query",
  )
}

///|
test "a policy matches only what a read of its record can match" {
  let of = fn(record : String, match_exp : @core.BoolExp) {
    (record, @core.DataPolicy::new(match_exp=Some(match_exp)))
  }
  let below = fn(parent_key : String) {
    @core.BoolExp::hierarchy_match(parent_key~, root_id=Json::string("r"))
  }
  let compared = fn(lhs : String, rhs : String) {
    @core.BoolExp::FieldRef(lhs~, op=Eq, rhs~)
  }
  dpc_check(
    [
      of("Doc", dpc_text("author.nope")),
      of("Doc", dpc_text("title.nope")),
      of("Doc", dpc_text("readers")),
      of("Doc", dpc_exists(dpc_text("written.nope"))),
      of("Doc", compared("title", "readers.team")),
      of("Doc", below("title.nope")),
      of("Share", dpc_text("source")),
      of("Share", dpc_text("source.nope")),
      of("Share", dpc_text("target.author.nope")),
      of("Share", dpc_exists(@core.BoolExp::True)),
      of("Share", @core.BoolExp::not_(dpc_exists(@core.BoolExp::True))),
      of("Share", below("role")),
      of("Author", dpc_text("id")),
    ],
    "List: DataPolicy.match_exp",
  )
}

///|
/// The answer of `Schema::compile` to a view of the links from `Item` to
/// `Folder` that holds those below a root by `parent_key`.
fn dpc_view_answer(parent_key : String) -> String {
  let relation = fn(
    name : String,
    source : (String, String),
    target_property : String,
  ) {
    @core.Relation::new(
      name=Some(name),
      source=source.0,
      source_property=source.1,
      target="Folder",
      target_property~,
      cardinality=ManyToOne,
      properties=if name == "Pin" {
        [@core.Property::string("role")]
      } else {
        []
      },
    )
  }
  let below = @core.BoolExp::hierarchy_match(
    parent_key~,
    root_id=Json::string("r"),
  )
  let module_ = @core.SchemaModule::new(
    "dpc_view",
    entities=[
      @core.Entity::new("Folder", properties=[@core.Property::string("name")]),
      @core.Entity::new("Item", properties=[@core.Property::string("label")]),
    ],
    relations=[
      relation("Parent", ("Folder", "parent"), "children"),
      relation("Pin", ("Item", "pinned_to"), "pins"),
      @core.Relation::filtered(
        name="PinBelow",
        base_relation="Pin",
        source="Item",
        source_property="pinned_below",
        target="Folder",
        target_property="pins_below",
        cardinality=ManyToOne,
        match_exp=@core.BoolExp::and_(dpc_text("role"), below),
      ),
    ],
  )
  try {
    let _ = @core.Schema::compile([module_])
    "compiles"
  } catch {
    @core.SchemaError::ConflictingDeclaration(kind~, name~, ..) =>
      "\{kind} \{name}"
    @core.SchemaError::UnknownReference(owner_name~, ref_name~, ..) =>
      "\{owner_name}: no \{ref_name}"
    _ => "another error"
  }
}

///|
test "a view of a relation by a hierarchy names the parent of an end" {
  let answers = [
    "target.parent", "parent", "role", "target.nope", "source.label", "source.nope",
    "target.pins",
  ].map(key => "\{key}: \{dpc_view_answer(key)}")
  assert_eq(answers, [
    "target.parent: compiles", "parent: PinBelow: no Pin.parent", "role: FilteredRelation PinBelow",
    "target.nope: FilteredRelation PinBelow", "source.label: compiles", "source.nope: FilteredRelation PinBelow",
    "target.pins: FilteredRelation PinBelow",
  ])
}
