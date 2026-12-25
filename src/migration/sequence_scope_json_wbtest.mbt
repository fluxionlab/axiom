// A migration counts the numbers of the rows there by the scope the sequence goes on with: two
// numbers of JSON that are one float are two scopes.

///|
/// What rows of `A` 9007199254740992, `B` 9007199254740993, `C` 0.1 and `D` 0.10000000000000000001
/// are given after a migration has numbered the rows there. With `older`, the counter that `A` and
/// `B` had in common stands at it.
async fn ssj_numbers_after(
  older : Int64?,
  mode : ScopedSequenceSeedMode,
  expected : Array[Int64],
) -> Unit {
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
    if older is Some(at) {
      let scope_json = "[[\"j\",\"json\",{\"n\":9007199254740992}]]"
      let key = @storage.internal_state_key("no", SequenceCounter(scope_json~))
      iskm_store_row(db, key, "value_int", Int(at))
    }
    let after = controller(db, true)
    assert_eq(iskm_migrate(engine, after, seq_seed_mode=mode), "accepted")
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
    assert_eq(["A", "B", "C", "D"].map(name => given[name]), expected)
  })
}

///|
async test "a sequence that comes to rows goes on in the scope each of them is in" {
  ssj_numbers_after(None, Max, [4, 11, 6, 21])
}

///|
async test "a migration goes on from the counter two scopes had in common, unless it is replaced" {
  ssj_numbers_after(Some(30L), Max, [31, 31, 6, 21])
  ssj_numbers_after(Some(30L), Replace, [4, 11, 6, 21])
}
