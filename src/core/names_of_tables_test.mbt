// The inputs of a merged entity and the views on an entity have their rows in
// one table, where a name is one property or one end of a relation. A schema
// that gives it to a relation and to anything else is refused.

///|
/// `Card` and `Note` are merged into `Paper`, `Paper` and `Slip` into `Any`.
/// `Red` is a view on `Card`. `Card.face`, `Note.back` and `Paper.title` are
/// properties.
fn not_schema(relations : Array[@core.Relation]) -> String {
  let text = (name : String) => @core.Property::string(name, nullable=true)
  let _ = @core.Schema::compile([
    @core.SchemaModule::new(
      "names",
      entities=[
        @core.Entity::new("Person", properties=[text("name")]),
        @core.Entity::new("Card", properties=[text("title"), text("face")]),
        @core.Entity::new("Note", properties=[text("title"), text("back")]),
        @core.Entity::merged("Paper", input_entities=["Card", "Note"], common_properties=[
          text("title"),
        ]),
        @core.Entity::new("Slip"),
        @core.Entity::merged("Any", input_entities=["Paper", "Slip"], common_properties=[]),
        @core.Entity::filtered(
          "Red",
          base_entity="Card",
          match_exp=@core.BoolExp::atom(
            "face",
            @core.MatchOp::eq(Json::string("red")),
          ),
        ),
      ],
      relations~,
    ),
  ]) catch {
    ConflictingDeclaration(kind="Relation", name~, detail~) =>
      return "\{name}: \{detail}"
    _ => return "another error"
  }
  "accepted"
}

///|
/// `source.property` to `Person`, which has `name` as the name of its end.
fn not_owns(
  name : String,
  source : String,
  source_property : String,
  cardinality~ : @core.Cardinality = ManyToOne,
) -> @core.Relation {
  @core.Relation::new(
    name=Some(name),
    source~,
    source_property~,
    target="Person",
    target_property="of_" + name,
    cardinality~,
  )
}

///|
test "a name of one table is that of one relation or one property" {
  let once = (on : String) => {
    "If they mean the same relation, declare it once, on '\{on}', and both have it; else give each a name of its own"
  }
  let own = "Give each a name of its own"
  let refused = (at : String, other : String, what : String, advice : String) => {
    "B: '\{at}' has the name of '\{other}', \{what}, and their rows are in one table. \{advice}"
  }
  let end = "an end of the relation 'A'"
  for
    cardinality in [
      @core.Cardinality::ManyToOne,
      OneToOne,
      OneToMany,
      ManyToMany,
    ] {
    let two = (a : (String, String), b : (String, String)) => {
      not_schema([
        not_owns("A", a.0, a.1, cardinality~),
        not_owns("B", b.0, b.1, cardinality~),
      ])
    }
    // Two relations
    assert_eq(
      two(("Card", "owner"), ("Note", "owner")),
      refused("Note.owner", "Card.owner", end, once("Paper")),
    )
    assert_eq(
      two(("Paper", "owner"), ("Note", "owner")),
      refused("Note.owner", "Paper.owner", end, once("Paper")),
    )
    assert_eq(
      two(("Note", "owner"), ("Paper", "owner")),
      refused("Paper.owner", "Note.owner", end, once("Paper")),
    )
    assert_eq(
      two(("Card", "owner"), ("Slip", "owner")),
      refused("Slip.owner", "Card.owner", end, once("Any")),
    )
    assert_eq(
      two(("Red", "owner"), ("Note", "owner")),
      refused("Note.owner", "Red.owner", end, once("Paper")),
    )
    assert_eq(
      two(("Card", "owner"), ("Red", "owner")),
      refused("Red.owner", "Card.owner", end, once("Card")),
    )
    // A relation and a property
    let one = (on : String, property : String) => {
      not_schema([not_owns("B", on, property, cardinality~)])
    }
    assert_eq(
      one("Note", "face"),
      refused("Note.face", "Card.face", "a property", own),
    )
    assert_eq(
      one("Slip", "back"),
      refused("Slip.back", "Note.back", "a property", own),
    )
    assert_eq(
      one("Red", "face"),
      refused("Red.face", "Card.face", "a property", own),
    )
    // Of its own, or of another table
    assert_eq(two(("Card", "owner"), ("Note", "holder")), "accepted")
    assert_eq(two(("Red", "owner"), ("Card", "holder")), "accepted")
    assert_eq(one("Paper", "owner"), "accepted")
    assert_eq(one("Any", "name"), "accepted")
  }
  // Both ends of one relation
  let both = (source_property : String, target_property : String) => {
    not_schema([
      @core.Relation::new(
        name=Some("A"),
        source="Card",
        source_property~,
        target="Note",
        target_property~,
        cardinality=ManyToMany,
      ),
    ])
  }
  assert_true(both("near", "near").has_prefix("A: 'Note.near' has the name of"))
  assert_eq(both("near", "far"), "accepted")
}

///|
/// `Card.owner` would be the links of `Two` as well.
test "a merged relation does not have the name of one it is merged from" {
  let merged = (on : String, property : String) => {
    not_schema([
      not_owns("One", "Card", "owner", cardinality=ManyToMany),
      not_owns("Two", "Card", "second", cardinality=ManyToMany),
      @core.Relation::new(
        name=Some("Both"),
        source=on,
        source_property=property,
        target="Person",
        target_property="of_both",
        cardinality=ManyToMany,
        merged=Some(
          @core.MergedRelationSpec::new(input_relations=["One", "Two"]),
        ),
      ),
    ])
  }
  assert_eq(
    merged("Any", "owner"),
    "Both: 'Any.owner' has the name of 'Card.owner', an end of the relation 'One', and their rows are in one table. If they mean the same relation, declare it once, on 'Any', and both have it; else give each a name of its own",
  )
  assert_eq(merged("Any", "person"), "accepted")
}

///|
test "a view on a relation does not have a name of another relation" {
  let view = (source_property : String, target_property : String) => {
    not_schema([
      not_owns("One", "Card", "owner"),
      not_owns("Two", "Note", "holder"),
      @core.Relation::filtered(
        name="View",
        base_relation="One",
        source="Card",
        source_property~,
        target="Person",
        target_property~,
        cardinality=ManyToOne,
        match_exp=@core.BoolExp::atom(
          "source.face",
          @core.MatchOp::eq(Json::string("red")),
        ),
      ),
    ])
  }
  assert_true(
    view("holder", "seen").has_prefix(
      "View: 'Card.holder' has the name of 'Note.holder'",
    ),
  )
  assert_eq(view("seen", "seen"), "accepted")
}
