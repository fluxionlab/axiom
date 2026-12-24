// What an application writes, and what it names a row or a dictionary entry by,
// is taken as it is given or refused. SQLite keeps a NUL in text; PostgreSQL
// cannot.

///|
/// `Item.name` and the entry `left` are the application's; `count` is the
/// number of items.
fn nul_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "nul",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::string("name"),
          @core.Property::int("n"),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("count", Int),
        @core.RealDictionary::new("left", Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("count"),
          target=Global("count"),
          spec=Count(@core.CountSpec::new(record_name="Item")),
        ),
      ],
    ),
  ])
}

///|
async test "text with a NUL is stored or refused, never taken for the text before it" {
  let cut = "a\u{0}beyond"
  let of_id = @storage.MatchExp::Eq("id", rcl_text(cut))
  let of_name = @storage.MatchExp::Eq("name", rcl_text(cut))
  let n = @storage.AtomicTarget::RecordField(
    entity="Item",
    record_id=cut,
    property="n",
  )
  let writes : Array[
    (String, async (@runtime.ActionWriteContext) -> String raise Error),
  ] = [
    (
      "update, row by id",
      async fn(w) {
        w.update_fact("Item", of_id, Map([("n", Int(2L))])).length().to_string()
      },
    ),
    (
      "update, row by name",
      async fn(w) {
        w
        .update_fact("Item", of_name, Map([("n", Int(2L))]))
        .length()
        .to_string()
      },
    ),
    (
      "delete, row by id",
      async fn(w) { w.delete_fact("Item", of_id).length().to_string() },
    ),
    (
      "read, row by id",
      async fn(w) { (w.find_one("Item", of_id) is Some(_)).to_string() },
    ),
    (
      "increment, row by id",
      async fn(w) { aae_value(Some(w.atomic_increment(n, Int(1L)))) },
    ),
    (
      "compare and set, row by id",
      async fn(w) { w.atomic_compare_and_set(n, Int(1L), Int(2L)).to_string() },
    ),
    (
      "increment, entry by key",
      async fn(w) {
        aae_value(Some(w.atomic_increment(GlobalKey("left\u{0}x"), Int(1L))))
      },
    ),
    (
      "create, id",
      async fn(w) {
        let fields = Map([
          ("id", rcl_text(cut)),
          ("name", rcl_text("b")),
          ("n", @driver.SqlValue::Int(1L)),
        ])
        ignore(w.create_fact("Item", fields))
        "created"
      },
    ),
    (
      "create, column",
      async fn(w) {
        let fields = Map([
          ("id", rcl_text("c")),
          ("name", rcl_text(cut)),
          ("n", @driver.SqlValue::Int(1L)),
        ])
        ignore(w.create_fact("Item", fields))
        "created"
      },
    ),
    (
      "update, column",
      async fn(w) {
        let patch = Map([("name", rcl_text(cut))])
        w
        .update_fact("Item", Eq("id", rcl_text("a")), patch)
        .length()
        .to_string()
      },
    ),
  ]
  let schema = nul_schema()
  let run = async fn(
    driver : &@driver.DatabaseDriver,
  ) -> Array[String] raise Error {
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let row = Map([
      ("id", rcl_text("a")),
      ("name", rcl_text("a")),
      ("n", @driver.SqlValue::Int(1L)),
    ])
    ignore(tw.create_fact("Item", row))
    ctrl.register_action("Act", async fn(w, _ctx) {
      ignore(w.atomic_increment(GlobalKey("left"), Int(1L)))
    })
    ignore(ctrl.dispatch("Act", @runtime.InteractionContext::new()))
    let state = async fn() {
      let items = ctrl
        .find_records("Item")
        .map(r => {
          "\{aae_value(r.get("id"))}/\{aae_value(r.get("name"))}/\{aae_value(r.get("n"))}"
        })
      items.sort()
      [
        ..items,
        aae_value(ctrl.get_global_value("count")),
        aae_value(ctrl.get_global_value("left")),
      ].join(" ")
    }
    let lines = []
    for write in writes {
      let (name, body) = write
      let outcome = Ref("not run")
      ctrl.register_action("Act", async fn(w, _ctx) {
        outcome.val = body(w) catch {
          @runtime.RuntimeError::Storage(
            @storage.StorageError::RecordNotFound(..),
          ) => "no row"
          err => {
            let told = @debug.to_string(err)
            if told.contains("22021") || told.contains("cannot store") {
              "refused"
            } else {
              told
            }
          }
        }
      })
      let result = ctrl.dispatch("Act", @runtime.InteractionContext::new())
      assert_true(result.error is None)
      lines.push("\{name}: \{outcome.val}; \{state()}")
    }
    lines
  }
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("nul_facts", async fn(pg) {
    run(pg)
  })
  let was = "a/a/1 1 1"
  assert_eq(on_sqlite, [
    "update, row by id: 0; \{was}",
    "update, row by name: 0; \{was}",
    "delete, row by id: 0; \{was}",
    "read, row by id: false; \{was}",
    "increment, row by id: no row; \{was}",
    "compare and set, row by id: false; \{was}",
    "increment, entry by key: 1; \{was}",
    "create, id: created; a/a/1 \{cut}/b/1 2 1",
    "create, column: created; a/a/1 \{cut}/b/1 c/\{cut}/1 3 1",
    "update, column: 1; \{cut}/b/1 a/\{cut}/1 c/\{cut}/1 3 1",
  ])
  assert_eq(on_postgres, writes.map(write => "\{write.0}: refused; \{was}"))
}
