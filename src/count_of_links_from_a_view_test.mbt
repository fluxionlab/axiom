// A relation may be declared on a view. A record counts its links to the
// records in the view: one that leaves the view is no longer counted, one that
// comes back is counted once, whether the foreign key is on the record that is
// in the view, on the other, or in a table of its own.
//
// Every case runs on SQLite and on PostgreSQL.

///|
fn clv_schema(
  cardinality : @core.Cardinality,
  merged~ : Bool,
) -> @core.Schema raise Error {
  let number = fn(name : String, computation : @core.ComputationSpec) {
    @core.Property::int(name, nullable=true, computation=Some(computation))
  }
  let entities = [
    @core.Entity::new("Doc", properties=[
      @core.Property::string("state", nullable=true),
      @core.Property::int("size", nullable=true),
    ]),
    @core.Entity::filtered(
      "OpenDoc",
      base_entity="Doc",
      match_exp=@core.BoolExp::atom(
        "state",
        @core.MatchOp::eq(Json::string("open")),
      ),
    ),
    @core.Entity::new("Shelf", properties=[
      @core.Property::string("name", nullable=true),
      number(
        "held",
        Count(
          @core.CountSpec::new(
            record_name="OpenDoc",
            property_name=Some("docs"),
          ),
        ),
      ),
      number(
        "filled",
        Summation(
          @core.SummationSpec::new(
            record_name="OpenDoc",
            property_name=Some("docs"),
            value_field="size",
          ),
        ),
      ),
    ]),
  ]
  if merged {
    entities.push(
      @core.Entity::new("Note", properties=[
        @core.Property::string("state", nullable=true),
      ]),
    )
    entities.push(
      @core.Entity::new(
        "Paper",
        merged=Some(
          @core.MergedEntitySpec::new(input_entities=["Doc", "Note"], common_properties=[
            @core.Property::string("state", nullable=true),
          ]),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new("clv", entities~, relations=[
      @core.Relation::new(
        name=Some("Placed"),
        source="OpenDoc",
        source_property="shelf",
        target="Shelf",
        target_property="docs",
        cardinality~,
      ),
    ]),
  ])
}

///|
/// `held` and `filled` of the shelf after each step.
async fn clv_steps(
  driver : &@driver.DatabaseDriver,
  cardinality : @core.Cardinality,
  merged~ : Bool,
) -> Array[String] {
  let ctrl = @axiom.new_managed_controller(
      clv_schema(cardinality, merged~),
      driver,
    ).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let text = fn(value : String) { @driver.SqlValue::Text(value) }
  let steps : Array[String] = []
  let look = async fn(step : String) {
    let shelf = ctrl.find_records("Shelf")[0]
    let shown = ["held", "filled"].map(name => {
      match shelf.get(name) {
        Some(Int(n)) => n.to_string()
        other => @debug.to_string(other)
      }
    })
    steps.push("\{step} \{shown.join("/")}")
  }
  let turn = async fn(state : String) {
    let _ = writer.update_fact(
      "Doc",
      Eq("id", text("d")),
      Map([("state", text(state))]),
    )
  }
  let _ = writer.create_fact(
    "Doc",
    Map([("id", text("d")), ("state", text("open")), ("size", Int(5))]),
  )
  let _ = writer.create_fact("Shelf", Map([("id", text("s"))]))
  let _ = writer.create_relation("Placed", "d", "s")
  look("placed")
  turn("shut")
  look("shut")
  turn("open")
  look("open")
  let _ = writer.delete_fact("Doc", Eq("id", text("d")))
  look("gone")
  steps
}

///|
async fn clv_check(
  run : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  let wrong : Array[String] = []
  for
    cardinality in (
      [OneToOne, ManyToOne, OneToMany, ManyToMany] : Array[@core.Cardinality]) {
    for merged in [false, true] {
      run(async fn(driver) {
        let steps = clv_steps(driver, cardinality, merged~).join(", ")
        if steps != "placed 1/5, shut 0/0, open 1/5, gone 0/0" {
          wrong.push(
            "\{@debug.to_string(cardinality)}, merged \{merged}: \{steps}",
          )
        }
      })
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a record that leaves the view a relation is declared on is no longer counted (SQLite)" {
  clv_check(async fn(run) { run(@driver.SqliteDriver::open_memory()) })
}

///|
async test "a record that leaves the view a relation is declared on is no longer counted (PostgreSQL)" {
  clv_check(async fn(run) {
    @driver.with_isolated_pg_db("links_from_a_view", async fn(driver) {
      run(driver)
    })
  })
}
