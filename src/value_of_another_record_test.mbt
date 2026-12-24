// An aggregation does not read a value of another record than the rows it is of,
// and `Schema::compile` refuses one that names it. A property of the row that is
// computed from that record is what it says to name: here that is done, and the
// sum follows the other record, and which record it is.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// `Team.sum` and `sum` are of the points of the owners of docs.
fn var_schema() -> @core.Schema raise Error {
  let int = (name : String, computation : @core.ComputationSpec?) => {
    @core.Property::int(name, nullable=true, computation~)
  }
  let sum = (property_name : String?) => {
    Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="Doc",
          property_name~,
          value_field="owner_points",
        ),
      ),
    )
  }
  let relation = (name : String, source_property : String, target : String) => {
    @core.Relation::new(
      name=Some(name),
      source="Doc",
      source_property~,
      target~,
      target_property="docs",
      cardinality=ManyToOne,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "var",
      entities=[
        @core.Entity::new("User", properties=[int("points", None)]),
        @core.Entity::new("Team", properties=[int("sum", sum(Some("docs")))]),
        @core.Entity::new("Doc", properties=[
          int(
            "owner_points",
            Some(
              Max(
                @core.MaxSpec::new(
                  record_name="User",
                  property_name=Some("owner"),
                  value_field="points",
                ),
              ),
            ),
          ),
        ]),
      ],
      relations=[
        relation("Owner", "owner", "User"),
        relation("InTeam", "team", "Team"),
      ],
      dictionaries=[
        @core.RealDictionary::new("sum", Int, computation=sum(None)),
      ],
    ),
  ])
}

///|
async fn var_check(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let ctrl = @axiom.new_managed_controller(var_schema(), driver).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let text = (value : String) => @driver.SqlValue::Text(value)
  let steps : Array[String] = []
  let look = async fn(step : String) {
    let shown = [
      ctrl.find_records("Team")[0].get("sum"),
      ctrl.get_global_value("sum"),
    ].map(value => {
      match value {
        Some(Int(n)) => n.to_string()
        Some(Float(n)) => n.to_string()
        other => @debug.to_string(other)
      }
    })
    steps.push("\{step} \{shown.join("/")}")
  }
  let _ = writer.create_fact("Team", Map([("id", text("t"))]))
  for user in [("a", 5L), ("b", 7L)] {
    let _ = writer.create_fact(
      "User",
      Map([("id", text(user.0)), ("points", Int(user.1))]),
    )
  }
  for doc in ["d", "e"] {
    let _ = writer.create_fact(
      "Doc",
      Map([("id", text(doc)), ("owner", text("a")), ("team", text("t"))]),
    )
  }
  look("made")
  let _ = writer.update_fact(
    "User",
    Eq("id", text("a")),
    Map([("points", Int(6))]),
  )
  look("points")
  let _ = writer.update_fact(
    "Doc",
    Eq("id", text("d")),
    Map([("owner", text("b"))]),
  )
  look("owner")
  let _ = writer.delete_fact("Doc", Eq("id", text("e")))
  look("deleted")
  assert_eq(steps, ["made 10/10", "points 12/12", "owner 13/13", "deleted 7/7"])
}

///|
async test "a sum follows a value of another record that a property of the row keeps (SQLite)" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  var_check(driver)
  driver.close()
}

///|
async test "a sum follows a value of another record that a property of the row keeps (PostgreSQL)" {
  @driver.with_isolated_pg_db("value_of_another", async fn(driver) {
    var_check(driver)
  })
}
