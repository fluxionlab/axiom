// A computation that takes over a relation on a merged entity whose inputs are
// merged entities themselves: the links it asks to delete are those of every
// input, at whatever depth.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `MM` is `M` and `In3`, and `M` is `In1` and `In2`. The foreign key of `Lk` is
/// on `MM`, that is its target if `one_to_many`. The next version, with
/// `computed`, has a computation in place of what applications linked, and it
/// makes nothing.
fn tnm_controller(
  driver : &@driver.DatabaseDriver,
  one_to_many : Bool,
  computed : Bool,
) -> @runtime.Controller raise Error {
  let name = fn() { @core.Property::string("name", nullable=true) }
  let input = fn(entity : String) {
    @core.Entity::new(entity, properties=[name()])
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tnm",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        input("Peer"),
        input("In1"),
        input("In2"),
        input("In3"),
        @core.Entity::merged("M", input_entities=["In1", "In2"], common_properties=[
          name(),
        ]),
        @core.Entity::merged("MM", input_entities=["M", "In3"], common_properties=[
          name(),
        ]),
      ],
      relations=[
        if one_to_many {
          @core.Relation::new(
            name=Some("Lk"),
            source="Peer",
            source_property="hosts",
            target="MM",
            target_property="p",
            cardinality=OneToMany,
          )
        } else {
          @core.Relation::new(
            name=Some("Lk"),
            source="MM",
            source_property="p",
            target="Peer",
            target_property="hosts",
            cardinality=ManyToOne,
          )
        },
      ],
      computation_bindings=if computed {
        [crp_bind("taker", Relation("Lk"), crp_rows_of_src())]
      } else {
        []
      },
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("rows", (_ctx, _source) => [])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
}

///|
async test "a computation that takes over the links of a merged entity of merged entities is to delete those of every input" {
  let actual : Array[(Bool, Array[Array[String]], Array[String], String)] = []
  let wanted : Array[(Bool, Array[Array[String]], Array[String], String)] = []
  for one_to_many in [false, true] {
    iskm_on_both("tnm", async fn(driver) {
      let engine = MigrationEngine::new()
      let c1 = tnm_controller(driver, one_to_many, false)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let tw = c1.test_writer(@test_support.TestCap::mint())
      let _ = tw.create_fact("Src", Map([]))
      let peer = tw.create_fact("Peer", Map([])).id().unwrap()
      let hosts : Array[String] = []
      for input in ["In1", "In2", "In3"] {
        // The second row of each input has no link.
        let host = tw.create_fact(input, Map([])).id().unwrap()
        let _ = tw.create_fact(input, Map([]))
        let _ = if one_to_many {
          tw.create_relation("Lk", peer, host)
        } else {
          tw.create_relation("Lk", host, peer)
        }
        hosts.push(host)
      }
      hosts.sort()
      let linked = async fn(ctrl : @runtime.Controller) raise Error {
        let out : Array[String] = []
        for input in ["In1", "In2", "In3"] {
          for row in ctrl.find_records(input) {
            if row.get("p") is Some(Text(_)) {
              out.push(row.id().unwrap())
            }
          }
        }
        out
      }
      let before = linked(c1)
      let c2 = tnm_controller(driver, one_to_many, true)
      let asked : Array[Array[String]] = []
      for
        decision in exec_test_build_decisions(
          engine.generate_migration_diff(c2),
        ) {
        if decision is DestructiveScope(ids~, ..) {
          asked.push(ids)
        }
      }
      let outcome = crp_migrate(engine, c2)
      let after = linked(c2)
      let changed = before.filter(id => !after.contains(id))
      changed.sort()
      actual.push((one_to_many, asked, changed, outcome))
      wanted.push((one_to_many, [hosts], hosts, "ok"))
    })
  }
  assert_eq(actual, wanted)
}
