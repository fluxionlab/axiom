// A relation that declares a view or an input of a merged entity as its target
// takes no link to another row of the table: neither one outside the view nor
// one of another input. The source end has the same rule.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `Lk` has `on` at its target end, or at its source end if `at_source`. `M` is
/// `In1` and `In2`; `V` has the rows of `In1` named "in".
fn ltm_schema(
  on : String,
  at_source : Bool,
  cardinality : @core.Cardinality,
) -> @core.Schema raise @core.SchemaError {
  let own = fn(name : String) {
    @core.Entity::new(name, properties=[
      @core.Property::string("name", nullable=true),
    ])
  }
  let (source, target) = if at_source { (on, "Other") } else { ("Other", on) }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ltm",
      entities=[
        own("Other"),
        own("In1"),
        own("In2"),
        @core.Entity::merged("M", input_entities=["In1", "In2"], common_properties=[
          @core.Property::string("name", nullable=true),
        ]),
        @core.Entity::filtered(
          "V",
          base_entity="In1",
          match_exp=@core.BoolExp::atom(
            "name",
            @core.MatchOp::eq(Json::string("in")),
          ),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Lk"),
          source~,
          source_property="to",
          target~,
          target_property="of",
          cardinality~,
        ),
      ],
    ),
  ])
}

///|
/// Links a row of `entity` named `name` where `on` is declared, and returns
/// what came of it and how many links there are after that.
async fn ltm_link(
  driver : &@driver.DatabaseDriver,
  on : String,
  at_source : Bool,
  cardinality : @core.Cardinality,
  entity : String,
  name : String,
) -> (String, Int32) raise Error {
  let schema = ltm_schema(on, at_source, cardinality)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let other = tw.create_fact("Other", Map([])).id().unwrap()
  let row = tw
    .create_fact(entity, Map([("name", @driver.SqlValue::Text(name))]))
    .id()
    .unwrap()
  let (source, target) = if at_source { (row, other) } else { (other, row) }
  let end = if at_source { "source" } else { "target" }
  let outcome = try {
    let _ = tw.create_relation("Lk", source, target)
    "linked"
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::InvalidRecord(message),
    ) =>
      if message ==
        "\{end} record '\{row}' does not belong to declared \{end} entity '\{on}' of relation 'Lk'" {
        "refused"
      } else {
        message
      }
    err => @debug.to_string(err)
  }
  (outcome, ctrl.find_relations("Lk").length())
}

///|
async test "link target membership: a link to a row the declared end does not have is refused, on SQLite and PostgreSQL" {
  let actual : Array[(String, (String, Int32))] = []
  let wanted : Array[(String, (String, Int32))] = []
  for at_source in [false, true] {
    for
      cardinality in [
        @core.Cardinality::ManyToOne,
        @core.Cardinality::OneToMany,
        @core.Cardinality::ManyToMany,
      ] {
      for
        row in [
          ("In1", "In1", "in", true),
          ("In1", "In2", "in", false),
          ("V", "In1", "in", true),
          ("V", "In1", "out", false),
          ("V", "In2", "in", false),
        ] {
        let (on, entity, name, belongs) = row
        let label = "\{cardinality.as_str()}, at source \{at_source}, on \{on}, \{entity} \{name}"
        let expected = if belongs { ("linked", 1) } else { ("refused", 0) }
        let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
        actual.push(
          (
            label + ", sqlite",
            ltm_link(sqlite, on, at_source, cardinality, entity, name),
          ),
        )
        sqlite.close()
        wanted.push((label + ", sqlite", expected))
        let _ : Unit = @driver.with_isolated_pg_db("ltm", async fn(pg) {
          actual.push(
            (
              label + ", pg",
              ltm_link(pg, on, at_source, cardinality, entity, name),
            ),
          )
        })
        wanted.push((label + ", pg", expected))
      }
    }
  }
  assert_eq(actual, wanted)
}
