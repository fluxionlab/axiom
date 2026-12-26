// Two indexes of the same columns are one only where their conditions are the same. 9007199254740992
// and 9007199254740993 are one float, and two integers.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `n` is 9007199254740`last`, written with `suffix`.
fn icd_is(last : Int32, suffix~ : String = "") -> @core.BoolExp {
  let text = "9007199254740\{last}"
  @core.BoolExp::atom(
    "n",
    @core.MatchOp::eq(Json::number(9007199254740992.0, repr=text + suffix)),
  )
}

///|
/// The kinds of index that refuse a second `k` among the rows where `n` is 992, and among those
/// where it is 993.
fn icd_schema() -> @core.Schema raise Error {
  let properties = [@core.Property::string("k"), @core.Property::int("n")]
  let index = (name : String, last : Int32) => {
    @core.IndexSpec::new(
      name,
      ["k"],
      unique=true,
      where_clause=Some(icd_is(last)),
    )
  }
  let constraint = @core.UniqueConstraint::new(
    "first",
    ["k"],
    where_clause=Some(icd_is(992)),
  )
  let end = @core.Entity::new("End", properties=[@core.Property::string("name")])
  let link = (
    name : String,
    constraints : Array[@core.UniqueConstraint],
    indexes : Array[@core.IndexSpec],
  ) => {
    @core.Relation::new(
      name=Some(name),
      source="End",
      source_property="\{name}_to",
      target="End",
      target_property="\{name}_from",
      cardinality=ManyToMany,
      properties~,
      constraints~,
      indexes~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "icd",
      entities=[
        end,
        @core.Entity::new("Indexed", properties~, indexes=[
          index("first", 992),
          index("second", 993),
        ]),
        @core.Entity::new(
          "Constrained",
          properties~,
          constraints=[constraint],
          indexes=[index("second", 993)],
        ),
      ],
      relations=[
        link("IndexedLink", [], [index("first", 992), index("second", 993)]),
        link("ConstrainedLink", [constraint], [index("second", 993)]),
      ],
    ),
  ])
}

///|
async test "two unique indexes whose conditions are two integers and one float are both there" {
  let schema = icd_schema()
  css_on_both("icd_unique", async fn(db) {
    let ctrl = @computations.new_controller(schema, db)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let ends = []
    for name in ["a", "b", "c"] {
      ends.push(writer.create_fact("End", { "name": Text(name) }).id().unwrap())
    }
    let answers : Array[String] = []
    for record in ["Indexed", "Constrained", "IndexedLink", "ConstrainedLink"] {
      let taken = []
      for last in [991L, 992L, 993L, 994L] {
        let row : Map[String, @driver.SqlValue] = {
          "k": Text("k"),
          "n": Int(9007199254740000L + last),
        }
        for i in 1..<3 {
          let is_taken = try {
            if record.has_suffix("Link") {
              // Another pair of ends for every link.
              let _ = writer.create_relation(
                record,
                ends[i],
                writer
                .create_fact("End", { "name": Text("other") })
                .id()
                .unwrap(),
                properties=row,
              )
            } else {
              let _ = writer.create_fact(record, row)
            }
            true
          } catch {
            _ => false
          }
          if is_taken {
            taken.push(last)
          }
        }
      }
      answers.push(
        "\{record} [\{taken.map(last => last.to_string()).join(", ")}]",
      )
    }
    let each = "[991, 991, 992, 993, 994, 994]"
    assert_eq(answers, [
      "Indexed \{each}",
      "Constrained \{each}",
      "IndexedLink \{each}",
      "ConstrainedLink \{each}",
    ])
  })
}

///|
test "an index whose condition is another one's, written in another way, is not made twice" {
  let properties = [@core.Property::string("k"), @core.Property::int("n")]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("icd", entities=[
      @core.Entity::new("Row", properties~, indexes=[
        @core.IndexSpec::new("one", ["k"], where_clause=Some(icd_is(993))),
        @core.IndexSpec::new(
          "again",
          ["k"],
          where_clause=Some(icd_is(993, suffix=".0")),
        ),
        @core.IndexSpec::new("other", ["k"], where_clause=Some(icd_is(992))),
      ]),
    ]),
  ])
  let cap = @kernel.Cap::mint()
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let names = []
  for one in storage.table_map(cap).entities {
    if one.1.entity_name == "Row" {
      for index in one.1.indexes {
        if index.where_clause is Some(_) {
          names.push(index.index_name)
        }
      }
    }
  }
  assert_eq(names, ["one", "other"])
}

///|
async test "a message is sent for the row with the object in its JSON that the condition writes" {
  let object = (last : Int32) => {
    let number = Json::number(9007199254740992.0, repr="9007199254740\{last}")
    Json::object({ "n": number, "of": [number] })
  }
  let outboxes = []
  for last in [992, 993] {
    outboxes.push(
      @core.OutboxSpec::new(
        name="o\{last}",
        topic="o\{last}",
        source_record="Row",
        match_exp=Some(
          @core.BoolExp::atom("j.part", @core.MatchOp::eq(object(last))),
        ),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "icd",
      entities=[
        @core.Entity::new("Row", properties=[@core.Property::json("j")]),
      ],
      interactions=[
        @core.Interaction::public(name="Add", action=@core.Action::new("Add")),
      ],
      outboxes~,
    ),
  ])
  css_on_both("icd_outbox", async fn(db) {
    let ctrl = @axiom.new_managed_controller(schema, db)
    ctrl.setup()
    ctrl.controller.register_action("Add", async fn(writer, _) {
      for last in [992, 993, 994] {
        let n = "9007199254740\{last}"
        let _ = writer.create_fact("Row", {
          "id": Text("\{last}"),
          "j": Text("{\"part\":{\"of\":[\{n}],\"n\":\{n}.0}}"),
        })
      }
    })
    let _ = ctrl.controller.dispatch("Add", @runtime.InteractionContext::new())
    let sent = db
      .query("SELECT \"spec_name\", \"record_id\" FROM \"_Outbox_\"", [])
      .map(row => {
        let text = (name : String) => {
          if row.get(name) is Some(Text(text)) {
            text
          } else {
            "?"
          }
        }
        "\{text("spec_name")} \{text("record_id")}"
      })
    sent.sort()
    assert_eq(sent, ["o992 992", "o993 993"])
  })
}
