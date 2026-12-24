// The inputs of a merged entity share a table, and a name in it is one property
// or one relation. A relation that the inputs have in common is declared once,
// on the merged entity: each input has it, and can name it in a condition or a
// computation of its own.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// How the relation `Owns` between `Paper` and `Person` is declared.
priv struct RmeCase {
  label : String
  cardinality : @core.Cardinality
  /// `Person` is its source.
  from_person : Bool
  /// It has a property, so its links are rows of their own.
  with_note : Bool
  /// Each card has the age of its owner; else each person counts its cards.
  aged : Bool
}

///|
fn rme_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
/// `Card` and `Note` are merged into `Paper`. With `more`, the notes have a
/// property and a count of their own too. The relation is declared on `on`.
fn rme_schema(
  c : RmeCase,
  more~ : Bool = false,
  on~ : String = "Paper",
) -> @core.Schema raise @core.SchemaError {
  let title = () => @core.Property::string("title", nullable=true)
  let ann = @core.BoolExp::atom(
    "owner.name",
    @core.MatchOp::eq(Json::string("ann")),
  )
  let count = (
    record_name : String,
    property_name : String?,
    match_exp : @core.BoolExp?,
  ) => {
    Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name~, property_name~, match_exp~),
      ),
    )
  }
  let global = (name : String, computation : @core.ComputationSpec?) => {
    @core.RealDictionary::new(name, @core.ScalarType::Int, computation~)
  }
  let properties = if c.with_note {
    [@core.Property::string("since", nullable=true)]
  } else {
    []
  }
  let relation = if c.from_person {
    @core.Relation::new(
      name=Some("Owns"),
      source="Person",
      source_property="owned",
      target=on,
      target_property="owner",
      cardinality=match c.cardinality {
        ManyToOne => OneToMany
        other => other
      },
      properties~,
    )
  } else {
    @core.Relation::new(
      name=Some("Owns"),
      source=on,
      source_property="owner",
      target="Person",
      target_property="owned",
      cardinality=c.cardinality,
      properties~,
    )
  }
  let of_paper = on == "Paper"
  let age = @core.Property::int(
    "owner_age",
    nullable=true,
    computation=Some(
      Max(
        @core.MaxSpec::new(
          record_name="Person",
          property_name=Some("owner"),
          value_field="age",
        ),
      ),
    ),
  )
  let of_person = [
    @core.Property::string("name", nullable=true),
    @core.Property::int("age", nullable=true),
  ]
  if !c.aged {
    of_person.push(
      @core.Property::int(
        "cards",
        nullable=true,
        computation=count("Card", Some("owned"), None),
      ),
    )
  }
  let entities = [
    @core.Entity::new(
      "Card",
      properties=if c.aged { [title(), age] } else { [title()] },
    ),
    @core.Entity::new(
      "Note",
      properties=if more {
        [title(), @core.Property::string("extra", nullable=true)]
      } else {
        [title()]
      },
    ),
    @core.Entity::merged("Paper", input_entities=["Card", "Note"], common_properties=[
      title(),
    ]),
    @core.Entity::new("Person", properties=of_person),
    @core.Entity::filtered("CardOfAnn", base_entity="Card", match_exp=ann),
  ]
  let dictionaries = [
    global("cards_of_ann", count("Card", None, Some(ann))),
    global("view_of_ann", count("CardOfAnn", None, None)),
    global("links", count("Owns", None, None)),
  ]
  if of_paper {
    dictionaries.push(global("papers_of_ann", count("Paper", None, Some(ann))))
  }
  if more {
    dictionaries.push(global("notes_of_ann", count("Note", None, Some(ann))))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rme",
      entities~,
      relations=[relation],
      dictionaries~,
    ),
  ])
}

///|
fn rme_int(value : @driver.SqlValue?) -> String {
  match value {
    Some(Int(n)) => n.to_string()
    _ => "-"
  }
}

///|
/// The links; the cards and the papers of `ann` as they are read, and as they
/// are counted; and of each person the cards that are counted.
async fn rme_tell(
  ctrl : @runtime.Controller,
  c : RmeCase,
) -> String raise Error {
  let of_ann = @storage.MatchExp::Eq("owner.name", rme_text("ann"))
  let ids = async fn(
    record : String,
    match_exp : @storage.MatchExp,
  ) raise Error {
    let ids = ctrl
      .find_records(record, match_exp~)
      .map(row => row.id().unwrap_or(""))
    ids.sort()
    ids.join("+")
  }
  let count = async fn(name : String) raise Error {
    rme_int(ctrl.get_global_value(name))
  }
  let end = (link : @storage.Record, name : String) => {
    link.get(name).bind(@driver.SqlValue::as_text).unwrap_or("")
  }
  let links = ctrl
    .find_relations("Owns")
    .map(link => {
      if c.from_person {
        "\{end(link, "target_id")}-\{end(link, "source_id")}"
      } else {
        "\{end(link, "source_id")}-\{end(link, "target_id")}"
      }
    })
  links.sort()
  let own = if c.aged {
    "age of the owner: " +
    ctrl
    .find_records("Card")
    .map(row => rme_int(row.get("owner_age")))
    .join("+")
  } else {
    let people = ctrl
      .find_records("Person")
      .map(row => "\{row.id().unwrap_or("")} \{rme_int(row.get("cards"))}")
    people.sort()
    "cards of each: " + people.join(", ")
  }
  "\{links.join(" ")} (\{count("links")}); of ann: cards \{ids("Card", of_ann)} \{ids("CardOfAnn", All)} \{count("cards_of_ann")} \{count("view_of_ann")}, notes \{ids("Note", of_ann)}, papers \{ids("Paper", of_ann)} \{count("papers_of_ann")}; \{own}"
}

///|
async fn rme_link(
  writer : @runtime.TestWriter,
  c : RmeCase,
  paper : String,
  person : String,
  linked~ : Bool,
) -> Unit raise Error {
  let (source, target) = if c.from_person {
    (person, paper)
  } else {
    (paper, person)
  }
  if linked {
    let _ = writer.create_relation("Owns", source, target)
  } else {
    let _ = writer.delete_relation("Owns", source, target)
  }
}

///|
/// The card `c` of `ann` and the note `n` of `bob`.
async fn rme_seed(
  writer : @runtime.TestWriter,
  c : RmeCase,
  only_card~ : Bool = false,
) -> Unit raise Error {
  for person in [("ann", 30L), ("bob", 40L)] {
    let _ = writer.create_fact(
      "Person",
      Map([
        ("id", rme_text(person.0)),
        ("name", rme_text(person.0)),
        ("age", Int(person.1)),
      ]),
    )
  }
  for paper in [("Card", "c", "ann"), ("Note", "n", "bob")] {
    let _ = writer.create_fact(paper.0, Map([("id", rme_text(paper.1))]))
    if paper.0 == "Card" || !only_card {
      rme_link(writer, c, paper.1, paper.2, linked=true)
    }
  }
}

///|
async fn rme_run(
  driver : &@driver.DatabaseDriver,
  c : RmeCase,
) -> String raise Error {
  let ctrl = @axiom.new_managed_controller(rme_schema(c), driver).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let by_id = (id : String) => @storage.MatchExp::Eq("id", rme_text(id))
  let told : Array[String] = []
  let tell = async fn(what : String) raise Error {
    told.push("\{what}: \{rme_tell(ctrl, c)}")
  }
  let rename = async fn(name : String) raise Error {
    let _ = writer.update_fact(
      "Person",
      by_id("ann"),
      Map([("name", rme_text(name))]),
    )
  }
  rme_seed(writer, c)
  tell("made")
  rme_link(writer, c, "c", "ann", linked=false)
  tell("card free")
  rme_link(writer, c, "n", "bob", linked=false)
  rme_link(writer, c, "n", "ann", linked=true)
  tell("note of ann")
  rename("eve")
  tell("renamed")
  rename("ann")
  rme_link(writer, c, "c", "bob", linked=true)
  tell("card of bob")
  let _ = writer.delete_fact("Person", by_id("ann"))
  tell("ann gone")
  let _ = writer.delete_fact("Card", by_id("c"))
  tell("card gone")
  told.join("\n")
}

///|
fn rme_expected(aged : Bool) -> String {
  let own = (cards : String, age : String) => {
    if aged {
      "age of the owner: " + age
    } else {
      "cards of each: " + cards
    }
  }
  [
    "made: c-ann n-bob (2); of ann: cards c c 1 1, notes , papers c 1; " +
    own("ann 1, bob 0", "30"),
    "card free: n-bob (1); of ann: cards   0 0, notes , papers  0; " +
    own("ann 0, bob 0", "-"),
    "note of ann: n-ann (1); of ann: cards   0 0, notes n, papers n 1; " +
    own("ann 0, bob 0", "-"),
    "renamed: n-ann (1); of ann: cards   0 0, notes , papers  0; " +
    own("ann 0, bob 0", "-"),
    "card of bob: c-bob n-ann (2); of ann: cards   0 0, notes n, papers n 1; " +
    own("ann 0, bob 1", "40"),
    "ann gone: c-bob (1); of ann: cards   0 0, notes , papers  0; " +
    own("bob 1", "40"),
    "card gone:  (0); of ann: cards   0 0, notes , papers  0; " +
    own("bob 0", ""),
  ].join("\n")
}

///|
let rme_cases : Array[RmeCase] = {
  let cases = []
  for
    cardinality in [
      ("n:1", @core.Cardinality::ManyToOne),
      ("1:1", OneToOne),
      ("n:n", ManyToMany),
    ] {
    for from_person in [false, true] {
      for with_note in [false, true] {
        for aged in [false, true] {
          cases.push({
            label: "\{cardinality.0}, from the person \{from_person}, with a property \{with_note}, aged \{aged}",
            cardinality: cardinality.1,
            from_person,
            with_note,
            aged,
          })
        }
      }
    }
  }
  cases
}

///|
async test "a relation of a merged entity is one of each input (SQLite)" {
  for c in rme_cases {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    assert_eq(
      "\{c.label}\n\{rme_run(driver, c)}",
      "\{c.label}\n\{rme_expected(c.aged)}",
    )
    driver.close()
  }
}

///|
async test "a relation of a merged entity is one of each input (PostgreSQL)" {
  for c in rme_cases {
    @driver.with_isolated_pg_db("rme", async fn(pg) {
      assert_eq(
        "\{c.label}\n\{rme_run(pg, c)}",
        "\{c.label}\n\{rme_expected(c.aged)}",
      )
    })
  }
}

///|
/// Installs the first schema, writes, and migrates to one where the relation is
/// on the merged entity and the notes have more. What was linked by then is
/// linked still, and what is linked after counts for both.
async fn rme_migrate(
  driver : &@driver.DatabaseDriver,
  c : RmeCase,
  on : String,
) -> String raise Error {
  let engine = @migration.MigrationEngine::new()
  let first = @axiom.new_managed_controller(rme_schema(c, on~), driver).controller
  let _ = engine.setup(
    first,
    options=@migration.SetupMigrationOptions::install(),
  )
  rme_seed(
    first.test_writer(@test_support.TestCap::mint()),
    c,
    only_card=on == "Card",
  )
  let ctrl = @axiom.new_managed_controller(rme_schema(c, more=true), driver).controller
  let diff = engine.generate_migration_diff(ctrl)
  let decisions : Array[@migration.MigrationDecision] = []
  for needed in diff.required_decisions {
    match needed {
      Computation(id~, data_context~, ..) =>
        decisions.push(
          Computation(id~, data_context~, decision=Changed, reason="test"),
        )
      other => fail(@debug.to_string(other))
    }
  }
  let _ = engine.migrate(
    ctrl,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, decisions)),
    ),
  )
  let migrated = rme_tell(ctrl, c)
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  if on == "Paper" {
    rme_link(writer, c, "n", "bob", linked=false)
  }
  if c.cardinality is OneToOne {
    rme_link(writer, c, "c", "ann", linked=false)
  }
  rme_link(writer, c, "n", "ann", linked=true)
  "\{migrated}\n\{rme_tell(ctrl, c)}; notes counted \{rme_int(ctrl.get_global_value("notes_of_ann"))}"
}

///|
fn rme_migrated(c : RmeCase, on : String) -> String {
  let own = (cards : String, age : String) => {
    if c.aged {
      "age of the owner: " + age
    } else {
      "cards of each: " + cards
    }
  }
  let first = if on == "Paper" { "c-ann n-bob (2)" } else { "c-ann (1)" }
  let last = if c.cardinality is OneToOne {
    "n-ann (1); of ann: cards   0 0, notes n, papers n 1; " +
    own("ann 0, bob 0", "-")
  } else {
    "c-ann n-ann (2); of ann: cards c c 1 1, notes n, papers c+n 2; " +
    own("ann 1, bob 0", "30")
  }
  "\{first}; of ann: cards c c 1 1, notes , papers c 1; \{own("ann 1, bob 0", "30")}\n\{last}; notes counted 1"
}

///|
async test "a relation of a merged entity through a migration (SQLite)" {
  for c in rme_cases {
    for on in ["Paper", "Card"] {
      let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      let label = "\{c.label}, at first on \{on}\n"
      assert_eq(label + rme_migrate(driver, c, on), label + rme_migrated(c, on))
      driver.close()
    }
  }
}

///|
async test "a relation of a merged entity through a migration (PostgreSQL)" {
  for c in rme_cases {
    for on in ["Paper", "Card"] {
      let label = "\{c.label}, at first on \{on}\n"
      @driver.with_isolated_pg_db("rme_migrate", async fn(pg) {
        assert_eq(label + rme_migrate(pg, c, on), label + rme_migrated(c, on))
      })
    }
  }
}
