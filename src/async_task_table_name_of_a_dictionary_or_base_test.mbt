// Two more names events have another meaning under, and a task table therefore may not have: the
// name of a dictionary, where a migration makes the table, and the name under which the framework
// keeps the rows of a merged entity or relation.
//
// Runs on SQLite and on PostgreSQL. Helpers of `async_task_table_record_name_test.mbt`.

///|
async test "a migration makes no task table named as a dictionary" {
  css_on_both("adb_dictionary", async fn(driver) {
    let engine = @migration.MigrationEngine::new()
    let outcomes = []
    for name in ["n_OpenBox", "heard"] {
      let installed = try
        engine.setup(
          arn_controller(driver, Some(name), []),
          options=@migration.SetupMigrationOptions::install(),
        )
      catch {
        err => arn_refusal(err, name)
      } noraise {
        _ => "installed"
      }
      outcomes.push((name, installed, arn_tables(driver)))
    }
    assert_eq(outcomes, [("n_OpenBox", "refused", 0), ("heard", "refused", 0)])
  })
}

///|
/// `Pet` and `AnyTag` are merged, and an input of each is a filtered view: the framework keeps
/// their rows under the names `__Pet_base` and `__AnyTag_base`. `Job.mark` is asynchronous with the
/// task table `table`.
fn adb_schema(table : String) -> @core.Schema raise Error {
  let text = (name : String) => @core.Property::string(name, nullable=true)
  let tagged = (name : String) => {
    @core.Relation::new(
      name=Some(name),
      source="Box",
      source_property="\{name}_to",
      target="Tag",
      target_property="\{name}_from",
      cardinality=ManyToMany,
      properties=[text("kind")],
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "adb",
      entities=[
        @core.Entity::new("Job", properties=[text("name"), text("mark")]),
        @core.Entity::new("Box", properties=[text("name")]),
        @core.Entity::new("Tag", properties=[text("name")]),
        @core.Entity::new("Cat", properties=[text("size")]),
        @core.Entity::new("Dog", properties=[text("size")]),
        @core.Entity::filtered(
          "BigDog",
          base_entity="Dog",
          match_exp=@core.BoolExp::atom(
            "size",
            @core.MatchOp::eq(Json::string("big")),
          ),
        ),
        @core.Entity::merged("Pet", input_entities=["Cat", "BigDog"]),
      ],
      relations=[
        tagged("BoxTag"),
        tagged("OldTag"),
        @core.Relation::filtered(
          name="NewTag",
          base_relation="BoxTag",
          source="Box",
          source_property="new_to",
          target="Tag",
          target_property="new_from",
          cardinality=ManyToMany,
          match_exp=@core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("new")),
          ),
        ),
        @core.Relation::merged(
          name="AnyTag",
          input_relations=["NewTag", "OldTag"],
          source="Box",
          source_property="any_to",
          target="Tag",
          target_property="any_from",
          cardinality=ManyToMany,
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("later"),
          target=Property(record="Job", property="mark"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="later",
              async_config=Some(@core.AsyncConfig::new(task_record_name=table)),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
async test "a task table is not named as the framework names the rows of a merged entity or relation" {
  let cells : Array[(String, String, String)] = []
  for
    cell in [
      ("__Pet_base", "refused, tables 0"),
      ("__AnyTag_base", "refused, tables 0"),
      ("__Cat_base", "attached, tables 0"),
    ] {
    let (name, expected) = cell
    css_on_both("adb_base", async fn(driver) {
      let on = if driver.dialect() is Sqlite { "sqlite" } else { "pg" }
      let schema = adb_schema(name)
      let ctrl = @runtime.Controller::new(
        schema,
        driver,
        registry=@computations.builtin_computation_registry(schema),
      )
      let engine = @async_computations.AsyncComputationEngine::new()
      engine.register(arn_def(name))
      let attached = try engine.attach(ctrl) catch {
        err => arn_refusal(err, name)
      } noraise {
        _ => "attached"
      }
      cells.push(
        (
          "\{on} '\{name}'",
          "\{attached}, tables \{arn_tables(driver)}",
          expected,
        ),
      )
    })
  }
  assert_eq(htc_differing(cells), "")
}
