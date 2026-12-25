// A migration counts the numbers of the rows there by the scope the sequence goes on with: two
// numbers of JSON that are one float are two scopes.

///|
async test "a sequence that comes to rows goes on in the scope each of them is in" {
  let controller = fn(db : &@driver.DatabaseDriver, numbered : Bool) raise {
    let sequence = @core.ScopedSequenceSpec::new(
      name="no",
      scope=[ScalarScope(name="j", scalar_type=Json, path="j")],
      allow_manual_value=true,
      initialize_from=Some(
        @core.ScopedSequenceInitializer::new(record_name="Row", value_path="no"),
      ),
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "ssj",
        entities=[
          @core.Entity::new("Row", properties=[
            @core.Property::json("j"),
            @core.Property::string("name"),
            @core.Property::int("no", nullable=true),
          ]),
        ],
        computation_bindings=if numbered {
          [
            @core.ComputationBinding::new(
              id=Some("no"),
              target=Property(record="Row", property="no"),
              spec=ScopedSequence(sequence),
            ),
          ]
        } else {
          []
        },
      ),
    ])
    @computations.new_controller(schema, db)
  }
  iskm_on_both("ssj_scope", async fn(db) {
    let engine = MigrationEngine::new()
    let before = controller(db, false)
    let _ = engine.setup(before, options=SetupMigrationOptions::install())
    let writer = before.test_writer(@test_support.TestCap::mint())
    let row = (name : String, doc : String) => {
      let row : Map[String, @driver.SqlValue] = {
        "name": Text(name),
        "j": Text("{\"n\":\{doc}}"),
      }
      row
    }
    for
      one in [
        ("a", "9007199254740992", 3L),
        ("b", "9007199254740993", 10L),
        ("c", "0.1", 5L),
        ("d", "0.10000000000000000001", 20L),
      ] {
      let row = row(one.0, one.1)
      row["no"] = Int(one.2)
      let _ = writer.create_fact("Row", row)
    }
    let after = controller(db, true)
    assert_eq(crp_migrate(engine, after), "ok")
    let writer = after.test_writer(@test_support.TestCap::mint())
    for
      one in [
        ("A", "9007199254740992.0"),
        ("B", "9007199254740993"),
        ("C", "1e-1"),
        ("D", "0.10000000000000000001"),
      ] {
      let _ = writer.create_fact("Row", row(one.0, one.1))
    }
    let given : Map[String, Int64] = Map([])
    for row in after.find_records("Row") {
      guard! (row.get("name"), row.get("no"))
        is (Some(Text(name)), Some(Int(no)))
      given[name] = no
    }
    assert_eq(["A", "B", "C", "D"].map(name => given[name]), [4, 11, 6, 21])
  })
}
