// A dictionary that no computation gives a value has the default it declares until something writes
// it: every read gives the default, and a compare-and-set and an increment go from it.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn ddf_show(value : @driver.SqlValue?) -> String {
  match value {
    None => "none"
    Some(Null) => "null"
    Some(Int(n)) => n.to_string()
    Some(other) => @debug.to_string(other)
  }
}

///|
/// `limit` has a default, `mirror` is computed from it, and `Go` does what `act` says.
fn ddf_controller(
  db : &@driver.DatabaseDriver,
  default_value : Json?,
  seen : Array[String],
  act : Ref[async (@runtime.ActionWriteContext) -> Unit raise Error],
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ddf",
      entities=[
        @core.Entity::new("Box", properties=[@core.Property::string("name")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("mirror", Int),
        @core.RealDictionary::new(
          "limit",
          Int,
          default_value=default_value.map(@core.DefaultValueSpec::literal),
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Go",
          action=@core.Action::new("Go"),
          persistence=@core.EventPersistence::TransactionalAudit(
            capture_result_ids=true,
            retention_ttl_ms=None,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("may", handler_name=Some("may")),
            ),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("mirror"),
          target=Global("mirror"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="mirror", data_deps=[
              @core.DataDepSpec::new(
                "l",
                DictionaryDep(dictionary_name="limit"),
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((ctx, _host, deps) => {
        seen.push("computation \{ddf_show(ctx.get_global_value("limit"))}")
        Value(
          match deps.get("l") {
            Some(Value(Some(value))) => value
            _ => Int(-1L)
          },
        )
      }),
    ),
  )
  let ctrl = @computations.new_controller(schema, db, callbacks=Some(callbacks))
  ctrl.register_condition("may", async fn(c) {
    seen.push("condition \{ddf_show(c.get_global_value("limit"))}")
    true
  })
  ctrl.register_action("Go", async fn(w, _c) {
    seen.push("action \{ddf_show(w.get_global_value("limit"))}")
    (act.val)(w)
  })
  ctrl.register_after_dispatch("Go", async fn(c) {
    seen.push("after the dispatch \{ddf_show(c.get_global_value("limit"))}")
    Map([])
  })
  ctrl.register_transactional_audit_callback(async fn(c) {
    seen.push("audit \{ddf_show(c.get_global_value("limit"))}")
  })
  ctrl.register_post_commit("Go", async fn(c) {
    seen.push("after the commit \{ddf_show(c.get_global_value("limit"))}")
    None
  })
  ctrl
}

///|
/// The events of `limit` in a dispatch.
fn ddf_events(result : @runtime.DispatchResult) -> String {
  let value = fn(record : @storage.Record?) {
    ddf_show(record.bind(r => r.get("value")))
  }
  "[" +
  result.mutations
  .filter(event => event.record_id == "limit")
  .map(event => {
    "\{@debug.to_string(event.kind)} \{value(event.old_record)}->\{value(event.record)}"
  })
  .join(", ") +
  "]"
}

///|
async test "every read of a dictionary without a value gives its default" {
  css_on_both("ddf_read", async fn(db) {
    let seen = []
    let ctrl = ddf_controller(db, Some(5), seen, Ref(_w => ()))
    ctrl.setup()
    let _ = ctrl.dispatch("Go", @runtime.InteractionContext::new())
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="ddf",
        isolation=Serializable,
        on_dispatch_error=Abort,
      ),
      async fn(bt) {
        seen.push(
          "business transaction \{ddf_show(bt.get_global_value("limit"))}",
        )
      },
    )
    seen.push("controller \{ddf_show(ctrl.get_global_value("limit"))}")
    seen.push("mirror \{ddf_show(ctrl.get_global_value("mirror"))}")
    assert_eq(seen, [
      "computation 5", "condition 5", "action 5", "after the dispatch 5", "audit 5",
      "after the commit 5", "business transaction 5", "controller 5", "mirror 5",
    ])
  })
}

///|
async test "a write to a dictionary without a value goes from its default" {
  let limit = @storage.AtomicTarget::GlobalKey("limit")
  let set = (
    expected : @driver.SqlValue,
    next : @driver.SqlValue,
    default_value : @driver.SqlValue?,
  ) => {
    async fn(w : @runtime.ActionWriteContext) -> String raise Error {
      let is_set = w.atomic_compare_and_set(
        limit,
        expected,
        next,
        default_value~,
      )
      is_set.to_string()
    }
  }
  let add = (delta : @driver.SqlValue) => {
    async fn(w : @runtime.ActionWriteContext) -> String raise Error {
      ddf_show(Some(w.atomic_increment(limit, delta)))
    }
  }
  let cases : Array[
    (String, async (@runtime.ActionWriteContext) -> String raise Error, String),
  ] = [
    (
      "sets, expecting the default",
      set(Int(5L), Int(9L), None),
      "true 9 9 [Update 5->9]",
    ),
    ("does not set, expecting none", set(Null, Int(9L), None), "false 5 5 []"),
    // The entry has a value, so that what the caller takes for none does not count.
    (
      "does not set, expecting what the caller takes for none",
      set(Int(0L), Int(9L), Some(Int(0L))),
      "false 5 5 []",
    ),
    ("sets the default", set(Int(5L), Int(5L), None), "true 5 5 []"),
    ("sets null", set(Int(5L), Null, None), "true null null [Update 5->null]"),
    ("adds one", add(Int(1L)), "6 6 6 [Update 5->6]"),
    ("adds nothing", add(Int(0L)), "5 5 5 []"),
    (
      "adds a float",
      add(Float(0.5)),
      "Float(5.5) Float(5.5) Float(5.5) [Update 5->Float(5.5)]",
    ),
  ]
  css_on_both("ddf_write", async fn(db) {
    let table = db.dialect().quote_identifier("_RealDictionary_")
    let key = db.dialect().quote_identifier("key")
    let answer = Ref("")
    let act : Ref[async (@runtime.ActionWriteContext) -> Unit raise Error] = Ref(_w => {
        ()
      },
    )
    let ctrl = ddf_controller(db, Some(5), [], act)
    ctrl.setup()
    let wrong : Array[String] = []
    for one in cases {
      let _ = db.execute("DELETE FROM \{table} WHERE \{key} = 'limit'", [])
      let _ = db.execute(
        "UPDATE \{table} SET value_type = 'int', value_int = 5, value_float = NULL WHERE \{key} = 'mirror'",
        [],
      )
      act.val = async fn(w) { answer.val = (one.1)(w) }
      let result = ctrl.dispatch("Go", @runtime.InteractionContext::new())
      let got = "\{answer.val} \{ddf_show(ctrl.get_global_value("limit"))} \{ddf_show(ctrl.get_global_value("mirror"))} \{ddf_events(result)}"
      if got != one.2 {
        wrong.push("\{one.0}: \{got}, not \{one.2}")
      }
    }
    // What was written as null is null, and not the default.
    act.val = async fn(w) {
      answer.val = "\{set(Null, Null, None)(w)} \{ddf_show(w.get_global_value("limit"))} \{add(Int(1L))(w)}"
    }
    let _ = db.execute("DELETE FROM \{table} WHERE \{key} = 'limit'", [])
    let _ = db.execute(
      "INSERT INTO \{table} (\{key}, value_type) VALUES ('limit', 'null')",
      [],
    )
    let _ = ctrl.dispatch("Go", @runtime.InteractionContext::new())
    if answer.val != "true null 1" {
      wrong.push("from a null: \{answer.val}")
    }
    assert_eq(wrong, [])
  })
}

///|
async test "the default of a dictionary is a value of its type" {
  let big = Json::number(9007199254740992.0, repr="9007199254740993")
  let cases : Array[(String, @core.ScalarType, Json, @driver.SqlValue)] = [
    ("int", Int, big, Int(9007199254740993L)),
    ("time", Timestamp, 7, Int(7L)),
    ("float", Float, 2, Float(2.0)),
    ("flag", Boolean, false, Bool(false)),
    ("text", String, "a", Text("a")),
    ("ref", Id, "rec_1", Text("rec_1")),
    (
      "price",
      Decimal(precision=18, scale=2),
      "1.5",
      Decimal(@core.DecimalValue::from_string("1.50")),
    ),
    (
      "price_as_number",
      Decimal(precision=18, scale=2),
      1.5,
      Decimal(@core.DecimalValue::from_string("1.50")),
    ),
    ("doc", Json, { "a": [1, true] }, Text("{\"a\":[1,true]}")),
    ("text_in_json", Json, "a", Text("\"a\"")),
    ("flag_in_json", Json, true, Text("true")),
  ]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ddf",
      dictionaries=[
        ..cases.map(one => {
          @core.RealDictionary::new(
            one.0,
            one.1,
            default_value=Some(@core.DefaultValueSpec::literal(one.2)),
          )
        }),
        @core.RealDictionary::new(
          "list",
          Int,
          collection=true,
          default_value=Some(@core.DefaultValueSpec::literal([1, 2])),
        ),
      ],
    ),
  ])
  css_on_both("ddf_types", async fn(db) {
    let ctrl = @computations.new_controller(schema, db)
    ctrl.setup()
    let wrong : Array[String] = []
    for one in [..cases.map(c => (c.0, c.3)), ("list", Text("[1,2]"))] {
      let got = ctrl.get_global_value(one.0)
      if got != Some(one.1) {
        wrong.push("\{one.0}: \{ddf_show(got)}")
      }
    }
    assert_eq(wrong, [])
  })
}

///|
async test "a dictionary is set where it holds the decimal that is expected, however it is written" {
  let decimal = (text : String) => {
    @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
  }
  let price = (name : String, default_value : Json?) => {
    @core.RealDictionary::new(
      name,
      Decimal(precision=5, scale=2),
      default_value=default_value.map(@core.DefaultValueSpec::literal),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("ddf", dictionaries=[
      price("declared", Some(1.5)),
      price("written", None),
      price("given", None),
      price("whole", Some(2)),
    ]),
  ])
  css_on_both("ddf_decimal", async fn(db) {
    let cap = @kernel.Cap::mint()
    let storage = @computations.new_controller(schema, db).storage(cap)
    storage.setup(db)
    storage.set_global_value(cap, db, "written", decimal("1.50"))
    let set = async fn(
      key : String,
      expected : @driver.SqlValue,
      default_value : @driver.SqlValue?,
    ) {
      storage.atomic_compare_and_set_global(
        cap,
        db,
        key,
        expected,
        decimal("3.00"),
        default_value~,
      )
    }
    assert_eq(
      [
        set("declared", decimal("1.51"), None),
        set("declared", decimal("1.5"), None),
        set("written", decimal("1.500"), None),
        set("given", decimal("1.5"), Some(decimal("1.50"))),
        set("whole", Int(3L), None),
        set("whole", Int(2L), None),
        set("whole", Int(3L), None),
      ],
      [false, true, true, true, false, true, true],
    )
  })
}
