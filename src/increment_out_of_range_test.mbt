///|
/// What an increment starts from, what it adds and what it gives; no result
/// where the sum is beyond what the column holds.
priv struct IorCase {
  property : String
  start : @driver.SqlValue
  delta : @driver.SqlValue
  sum : @driver.SqlValue?
}

///|
let ior_max : Int64 = 9223372036854775807L

///|
let ior_cases : Array[IorCase] = {
  let min = -ior_max - 1L
  let int = fn(start : Int64, delta : Int64, sum : Int64?) -> IorCase {
    {
      property: "n",
      start: Int(start),
      delta: Int(delta),
      sum: sum.map(n => Int(n)),
    }
  }
  let float = fn(start : Double, delta : Double, sum : Double?) -> IorCase {
    {
      property: "f",
      start: Float(start),
      delta: Float(delta),
      sum: sum.map(n => Float(n)),
    }
  }
  [
    int(ior_max, 1L, None),
    int(ior_max, ior_max, None),
    int(1L, ior_max, None),
    int(min, -1L, None),
    int(min, min, None),
    int(ior_max - 1L, 1L, Some(ior_max)),
    int(min + 1L, -1L, Some(min)),
    int(ior_max, min, Some(-1L)),
    int(9007199254740993L, 2L, Some(9007199254740995L)),
    float(1.7e308, 1.7e308, None),
    float(-1.7e308, -1.7e308, None),
    float(1.7e308, -1.7e308, Some(0.0)),
  ]
}

///|
/// The runtime of an entity with a number of each kind. The second entity has
/// a view, for which an increment reads the record before it writes.
async fn ior_runtime(driver : &@driver.DatabaseDriver) -> @axiom.ManagedRuntime {
  let numbers = [
    @core.Property::int("n", nullable=true),
    @core.Property::float("f", nullable=true),
  ]
  let act = @core.Interaction::public(
    name="Act",
    action=@core.Action::new("Act", kind=Custom("Act")),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "numbers",
      entities=[
        @core.Entity::new("Plain", properties=numbers),
        @core.Entity::new("Viewed", properties=numbers),
        @core.Entity::filtered(
          "Positive",
          base_entity="Viewed",
          match_exp=@core.BoolExp::atom("n", @core.MatchOp::gt(Json::number(0))),
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("n", @core.ScalarType::Int),
        @core.RealDictionary::new("f", @core.ScalarType::Float),
      ],
      interactions=[act],
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, driver)
  rt.setup()
  rt
}

///|
/// Each case on each place that is incremented, in an action that goes on after
/// a refusal: what is refused has changed nothing.
async fn ior_dispatched(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let rt = ior_runtime(driver)
  let who = @debug.to_string(driver.dialect())
  for i, each in ior_cases {
    for place in ["Plain", "Viewed", "dictionary"] {
      let name = "\{who}, case \{i} on \{place}"
      let id = "r\{i}"
      let told : Ref[String] = Ref("")
      let given : Ref[@driver.SqlValue?] = Ref(None)
      rt.controller.register_action("Act", async fn(w, _x) {
        let target : @storage.AtomicTarget = if place == "dictionary" {
          let key = @storage.AtomicTarget::GlobalKey(each.property)
          let held = w.get_global_value(each.property).unwrap_or(Null)
          ignore(w.atomic_compare_and_set(key, held, each.start))
          key
        } else {
          ignore(
            w.create_fact(
              place,
              Map([("id", Text(id)), (each.property, each.start)]),
            ),
          )
          RecordField(entity=place, record_id=id, property=each.property)
        }
        given.val = Some(w.atomic_increment(target, each.delta)) catch {
          err => {
            told.val = @debug.to_string(err)
            None
          }
        }
      })
      ignore(rt.dispatch("Act", @runtime.InteractionContext::new())) catch {
        err => fail("\{name}: \{@debug.to_string(err)}")
      }
      if given.val != each.sum {
        fail("\{name} gave \{@debug.to_string(given.val)}")
      }
      let kept = if place == "dictionary" {
        rt.controller.get_global_value(each.property)
      } else {
        rt.controller
        .find_one(place, Eq("id", Text(id)))
        .unwrap()
        .get(each.property)
      }
      if kept != Some(each.sum.unwrap_or(each.start)) {
        fail("\{name} kept \{@debug.to_string(kept)}")
      }
      // Refused in the same way on both databases, without telling the number.
      if each.sum is None &&
        (
          !told.val.contains("InvalidRecord") ||
          told.val.contains("922337203685477580")
        ) {
        fail("\{name} is refused with \{told.val}")
      }
    }
  }
}

///|
async test "increment: beyond the range of a number is refused on both databases" {
  css_on_both("ior_dispatch", ior_dispatched)
}

///|
async test "increment: a refused statement of SQLite has written nothing" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let rt = ior_runtime(driver)
  let cap = @kernel.Cap::mint()
  let storage = rt.controller.storage(cap)
  for place in ["Plain", "Viewed"] {
    // One record would hold the sum, the other would not.
    for each in [("a", 1L), ("b", ior_max)] {
      ignore(
        storage.create(
          cap,
          driver,
          place,
          Map([("id", Text(each.0)), ("n", Int(each.1))]),
          [],
        ),
      )
    }
    let _ : Unit = @driver.with_transaction(cap, driver, async fn(tx) {
      let refused = try {
        ignore(
          storage.atomic_delta_in_tx(
            cap,
            tx,
            place,
            All,
            Map([("n", @driver.SqlValue::Int(1L))]),
            [],
          ),
        )
        false
      } catch {
        _ => true
      }
      assert_true(refused)
    })
    let kept = rt.controller.find_records(place).map(r => r.get("n").unwrap())
    kept.sort_by((a, b) => {
      if a == Int(1L) {
        -1
      } else if b == Int(1L) {
        1
      } else {
        0
      }
    })
    assert_true(kept == [Int(1L), Int(ior_max)])
  }
}
