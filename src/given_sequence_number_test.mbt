// A sequence that takes numbers from the writer of a row (`allow_manual_value`)
// goes on after them: no number it gives is one it was given before.

///|
/// Each `Src` becomes a `Doc` in its book. A number the `Src` has goes along and
/// is the one of the `Doc`; without it the sequence gives one. `counted` goes on
/// from the numbers of `Old` as well, and counts from 10 in steps of 5.
async fn gsn_runtime(driver : &@driver.DatabaseDriver) -> @axiom.ManagedRuntime {
  let sequence = fn(
    property : String,
    initial_value : Int64,
    step : Int64,
    initialize_from : @core.ScopedSequenceInitializer?,
  ) {
    @core.ComputationBinding::new(
      target=Property(record="Doc", property~),
      spec=ScopedSequence(
        @core.ScopedSequenceSpec::new(
          name=property,
          scope=[ScalarScope(name="book", scalar_type=String, path="book")],
          initial_value~,
          step~,
          allow_manual_value=true,
          initialize_from~,
        ),
      ),
    )
  }
  let numbers = [
    @core.Property::string("book", nullable=true),
    @core.Property::int("no", nullable=true),
    @core.Property::int("counted", nullable=true),
    @core.Property::float("part", nullable=true),
  ]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "books",
      entities=[
        @core.Entity::new("Src", properties=numbers),
        @core.Entity::new("Old", properties=numbers),
        @core.Entity::new("Doc", properties=numbers),
      ],
      interactions=[
        @core.Interaction::public(
          name="Write",
          action=@core.Action::new("Write", kind=Custom("Write")),
          payload=Some(
            @core.Payload::new([@core.PayloadItem::new("rows", Scalar(Json))]),
          ),
        ),
      ],
      computation_bindings=[
        sequence("no", 1L, 1L, None),
        sequence(
          "counted",
          10L,
          5L,
          Some(
            @core.ScopedSequenceInitializer::new(
              record_name="Old",
              value_path="counted",
            ),
          ),
        ),
        sequence("part", 1L, 1L, None),
        @core.ComputationBinding::new(
          id=Some("docs"),
          target=Entity("Doc"),
          spec=Transform({
            track: DataTrack(record_name="Src", attribute_query=[
              "book", "no", "counted", "part",
            ]),
            callback_name: "docs",
            async_config: None,
          }),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("docs", fn(_ctx, src) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    for name in ["book", "no", "counted", "part"] {
      if src.get(name) is Some(value) && !value.is_null() {
        fields[name] = value
      }
    }
    [@computations.TransformRowOutput::entity(fields)]
  })
  let rt = @axiom.new_managed_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
  )
  rt.setup()
  rt.controller.register_action("Write", async fn(w, x) {
    guard x.payload.get("rows") is Some(Text(rows)) &&
      @json.parse(rows) is Array(rows) else {
      fail("no rows")
    }
    for row in rows {
      guard row is Object(row) else { fail("no row") }
      let fields : Map[String, @driver.SqlValue] = Map([])
      for name, value in row {
        fields[name] = match value {
          String(text) => Text(text)
          Number(n, ..) if name == "part" => Float(n)
          Number(n, ..) => Int(n.to_int64())
          _ => Null
        }
      }
      let record = if fields.contains("old") { "Old" } else { "Src" }
      fields.remove("old")
      ignore(w.create_fact(record, fields))
    }
  })
  rt
}

///|
/// Writes the rows in one transaction.
async fn gsn_write(rt : @axiom.ManagedRuntime, rows : Json) -> Unit raise Error {
  ignore(
    rt.dispatch(
      "Write",
      @runtime.InteractionContext::new(
        payload=Map([("rows", @driver.SqlValue::Text(rows.stringify()))]),
      ),
    ),
  )
}

///|
/// The numbers in a book, the least first.
async fn gsn_numbers(
  rt : @axiom.ManagedRuntime,
  book : String,
  property : String,
) -> Array[Double] raise Error {
  let numbers = rt.controller
    .find_records("Doc", match_exp=Eq("book", Text(book)))
    .map(row => {
      match row.get(property) {
        Some(Int(n)) => n.to_double()
        Some(Float(n)) => n
        _ => -1.0
      }
    })
  numbers.sort()
  numbers
}

///|
async test "sequence: the numbers after a given one are beyond it" {
  css_on_both("gsn_after", async fn(driver) {
    let rt = gsn_runtime(driver)
    let who = @debug.to_string(driver.dialect())
    let writes : Array[(Json, String, Array[Double])] = [
      // The sequence has given 1 and goes on from 5; 3 takes nothing back.
      ([{ "book": "a" }], "no", [1.0]),
      ([{ "book": "a", "no": 5 }], "no", [1.0, 5.0]),
      ([{ "book": "a" }], "no", [1.0, 5.0, 6.0]),
      ([{ "book": "a", "no": 3 }], "no", [1.0, 3.0, 5.0, 6.0]),
      ([{ "book": "a" }], "no", [1.0, 3.0, 5.0, 6.0, 7.0]),
      // Each book has numbers of its own, and `counted` is a sequence of its own.
      ([{ "book": "b" }], "no", [1.0]),
      ([{ "book": "b" }], "counted", [10.0, 15.0]),
      // The first number of a book is a given one.
      ([{ "book": "c", "no": 40 }], "no", [40.0]),
      ([{ "book": "c" }], "no", [40.0, 41.0]),
      // One before the first the sequence gives leaves that as it is.
      ([{ "book": "d", "counted": 3 }], "counted", [3.0]),
      ([{ "book": "d" }], "counted", [3.0, 10.0]),
      ([{ "book": "e", "counted": 12 }], "counted", [12.0]),
      ([{ "book": "e" }], "counted", [12.0, 17.0]),
      // The numbers of `Old` count where a given one comes first as well.
      (
        [
          { "old": 1, "book": "f", "counted": 100 },
          { "book": "f", "counted": 20 },
        ],
        "counted",
        [20.0],
      ),
      ([{ "book": "f" }], "counted", [20.0, 105.0]),
      // Not a whole number.
      ([{ "book": "g", "part": 7.5 }], "part", [7.5]),
      ([{ "book": "g" }], "part", [7.5, 8.0]),
      ([{ "book": "h", "part": -7.5 }], "part", [-7.5]),
      ([{ "book": "h" }], "part", [-7.5, 1.0]),
    ]
    for i, write in writes {
      let (rows, property, expected) = write
      gsn_write(rt, rows)
      guard rows is [.., { "book": String(book), .. }] else { fail("no book") }
      let numbers = gsn_numbers(rt, book, property)
      if numbers != expected {
        fail(
          "\{who}, write \{i}: \{@debug.to_string(numbers)}, not \{@debug.to_string(expected)}",
        )
      }
    }
  })
}

///|
async test "sequence: a given number is not given again to a row written with it" {
  css_on_both("gsn_together", async fn(driver) {
    let rt = gsn_runtime(driver)
    for
      i, rows in [
        ([{}, { "no": 2 }, {}] : Array[Map[String, Json]]),
        [{ "no": 1 }, {}, {}],
        [{}, {}, { "no": 1 }],
        [{ "no": 3 }, {}, { "no": 2 }, {}, {}],
      ] {
      let book = "book \{i}"
      let given : Array[Double] = []
      for row in rows {
        if row.get("no") is Some(Number(n, ..)) {
          given.push(n)
        }
        row["book"] = Json::string(book)
      }
      gsn_write(rt, Json::array(rows.map(row => Json::object(row))))
      let numbers = gsn_numbers(rt, book, "no")
      let who = "\{@debug.to_string(driver.dialect())}, \{book}: \{@debug.to_string(numbers)}"
      if numbers.length() != rows.length() {
        fail("another number of rows, " + who)
      }
      for number in given {
        if !numbers.contains(number) {
          fail("a given number is lost, " + who)
        }
      }
      for k in 1..<numbers.length() {
        if numbers[k - 1] == numbers[k] {
          fail("a number is there twice, " + who)
        }
      }
    }
  })
}

///|
async test "sequence: numbers that are given while it gives others are passed" {
  @driver.with_isolated_pg_db("gsn_at_once", max_connections=8, async fn(pg) {
    let rt = gsn_runtime(pg)
    for round in 0..<4 {
      let book = "book \{round}"
      let _ : Unit = @async.with_task_group(fn(group) {
        for i in 0..<12 {
          group.spawn_bg(async fn() {
            // Low ones among them: what is passed is not taken back for one.
            let row : Json = if i % 3 == 0 {
              { "book": book, "no": 1000 - 90 * i }
            } else {
              { "book": book }
            }
            // A dispatch gives up where too many others are in its way.
            for ;; {
              try gsn_write(rt, [row]) catch {
                @runtime.RuntimeError::TransactionRetryExhausted(..) => continue
                err => raise err
              } noraise {
                _ => break
              }
            }
          })
        }
      })
      let before = gsn_numbers(rt, book, "no")
      assert_eq(before.length(), 12)
      for k in 1..<before.length() {
        if before[k - 1] == before[k] {
          fail("a number is there twice: \{@debug.to_string(before)}")
        }
      }
      gsn_write(rt, [{ "book": book }])
      let after = gsn_numbers(rt, book, "no")
      if after[12] <= before[11] || after[:12].to_owned() != before {
        fail(
          "after \{@debug.to_string(before)} came \{@debug.to_string(after)}",
        )
      }
    }
  })
}

///|
async test "sequence: a given number that no counter can pass is refused" {
  let rt = gsn_runtime(@driver.SqliteDriver::open_memory())
  let refused = try {
    gsn_write(rt, [{ "book": "a", "part": 1.0e300 }])
    false
  } catch {
    _ => true
  }
  assert_true(refused)
  gsn_write(rt, [{ "book": "a", "part": -1.0e300 }])
  gsn_write(rt, [{ "book": "a" }])
  assert_eq(gsn_numbers(rt, "a", "part"), [-1.0e300, 1.0])
}

///|
async test "sequence: a row with a number of its own needs no scope" {
  let rt = gsn_runtime(@driver.SqliteDriver::open_memory())
  // It is in no book, so that no other number can be the same as its own.
  gsn_write(rt, [{ "no": 5, "counted": 5, "part": 5 }])
  let rows = rt.controller.find_records("Doc")
  assert_eq(rows.length(), 1)
  assert_true(rows[0].get("no") is Some(Int(5)))
}

///|
/// Documents are there before they are numbered.
fn gsn_late_schema(numbered : Bool) -> @core.Schema raise Error {
  let sequence = @core.ScopedSequenceSpec::new(
    name="no",
    scope=[ScalarScope(name="book", scalar_type=String, path="book")],
    initial_value=1L,
    step=1L,
    allow_manual_value=true,
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "late",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("book", nullable=true),
          @core.Property::int("no", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Write",
          action=@core.Action::new("Write", kind=Custom("Write")),
        ),
      ],
      computation_bindings=if numbered {
        [
          @core.ComputationBinding::new(
            target=Property(record="Doc", property="no"),
            spec=ScopedSequence(sequence),
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
async test "sequence: which row it is that waits for a number and is in no scope" {
  wtw_on_both("gsn_no_scope", async fn(db, on) {
    let before = @axiom.new_managed_controller(gsn_late_schema(false), db)
    before.setup()
    before.controller.register_action("Write", async fn(w, _ctx) {
      for id in ["one", "stray", "two"] {
        let doc : Map[String, @driver.SqlValue] = Map([("id", Text(id))])
        if id != "stray" {
          doc["book"] = Text("a")
        }
        ignore(w.create_fact("Doc", doc))
      }
    })
    ignore(before.dispatch("Write", @runtime.InteractionContext::new()))
    let told = try {
      @axiom.new_managed_controller(gsn_late_schema(true), db).setup()
      "each was given one"
    } catch {
      err => @debug.to_string(err)
    }
    if !told.contains("ComputationFailed") ||
      !told.contains("in the row 'stray' of 'Doc'") {
      fail("\{on}: \{told}")
    }
  })
}

///|
async test "sequence: one that has no number left says which, and in which scope" {
  let rt = gsn_runtime(@driver.SqliteDriver::open_memory())
  gsn_write(rt, [{ "book": "a", "no": 9223372036854775807 }])
  let left = try {
    gsn_write(rt, [{ "book": "a" }])
    "it gave one"
  } catch {
    @runtime.RuntimeError::SequenceExhausted(sequence~, scope~) =>
      "\{sequence} \{scope}"
    _ => "another error"
  }
  assert_eq(left, "no [[\"book\",\"string\",\"a\"]]")
  // The other scopes go on.
  gsn_write(rt, [{ "book": "b" }])
  assert_eq(gsn_numbers(rt, "b", "no"), [1.0])
}

///|
async test "sequence: the number a row is made for by a count is passed" {
  css_on_both("gsn_made_for", async fn(driver) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "gsn",
        entities=[
          @core.Entity::new("Src", properties=[
            @core.Property::string("book"),
            @core.Property::int("of"),
          ]),
          @core.Entity::new(
            "Page",
            properties=[
              @core.Property::string("book"),
              @core.Property::int("no", nullable=true),
              @core.Property::int("n", nullable=true),
            ],
            constraints=[@core.UniqueConstraint::new("page_no", ["book", "no"])],
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=Property(record="Page", property="no"),
            spec=ScopedSequence(
              @core.ScopedSequenceSpec::new(
                name="no",
                scope=[
                  ScalarScope(name="book", scalar_type=String, path="book"),
                ],
                allow_manual_value=true,
              ),
            ),
          ),
          @core.ComputationBinding::new(
            target=Property(record="Page", property="n"),
            spec=Count(@core.CountSpec::new(record_name="Src")),
            join_key=Some(
              KeyEquiJoin(pairs=[
                @core.KeyEquiJoinPair::new(
                  host_property="book",
                  source_property="book",
                ),
                @core.KeyEquiJoinPair::new(
                  host_property="no",
                  source_property="of",
                ),
              ]),
            ),
            auto_create_host=true,
          ),
        ],
      ),
    ])
    let rt = @axiom.new_managed_controller(schema, driver)
    rt.setup()
    let w = rt.controller.test_writer(@test_support.TestCap::mint())
    ignore(w.create_fact("Src", Map([("book", Text("a")), ("of", Int(1L))])))
    ignore(w.create_fact("Page", Map([("book", Text("a"))])))
    ignore(w.create_fact("Src", Map([("book", Text("a")), ("of", Int(7L))])))
    ignore(w.create_fact("Page", Map([("book", Text("a"))])))
    let numbers = rt.controller.find_records("Page").map(row => row.get("no"))
    numbers.sort_by_key(number => if number is Some(Int(n)) { n } else { -1L })
    assert_eq(
      numbers,
      [1L, 2L, 7L, 8L].map(n => Some(@driver.SqlValue::Int(n))),
    )
  })
}

///|
/// As numbers given by hand before the sequence looked at them have left it.
async test "sequence: a counter that is behind catches up when the application starts" {
  css_on_both("gsn_behind", async fn(driver) {
    let before = gsn_runtime(driver)
    gsn_write(before, [{ "book": "a" }, { "book": "a" }, { "book": "b" }])
    ignore(
      driver.execute(
        "UPDATE \"Doc\" SET \"no\" = 50 WHERE \"book\" = 'a' AND \"no\" = 2",
        [],
      ),
    )
    let after = gsn_runtime(driver)
    gsn_write(after, [{ "book": "a" }, { "book": "b" }])
    assert_eq(gsn_numbers(after, "a", "no"), [1.0, 50.0, 51.0])
    assert_eq(gsn_numbers(after, "b", "no"), [1.0, 2.0])
  })
}
