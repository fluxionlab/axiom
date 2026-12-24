///|
/// What an `after_dispatch` handler gives back is returned to the caller, and kept for the
/// replays of the idempotency key in `_DispatchIdempotency_.context_json`. A handler given the
/// events of the dispatch can put a secret value in it. What it gives under the name of the secret
/// column is left out. What it gives under another name is what the application says it is, and is
/// the same in the context returned, in the one kept, and in the one a replay gives back.

///|
fn told_by_name(value : String) -> Json {
  { "held": Json::string("told " + value) }
}

///|
fn telling_schema() -> @core.Schema raise @core.SchemaError {
  let idempotency = Some(@core.IdempotencySpec::new("payload.key"))
  @core.Schema::compile([
    @core.SchemaModule::new(
      "telling_mod",
      entities=[
        // The entity of the event `StagedHook` returns
        @core.Entity::new("StagedBox", properties=[
          @core.Property::string("label", nullable=true),
          @core.Property::string(
            "token",
            nullable=true,
            sensitivity=@core.FieldSensitivity::Secret,
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::new(
          name="Telling",
          action=@core.Action::new("Telling", kind=@core.ActionKind::Update),
          visibility=@core.InteractionVisibility::Public,
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "key",
                @core.PayloadItemType::Scalar(@core.ScalarType::String),
                required=true,
              ),
            ]),
          ),
          idempotency~,
        ),
      ],
      event_sources=[
        @core.EventSource::new("TellingSource", "StagedBox", idempotency~),
      ],
    ),
  ])
}

///|
/// A controller whose `after_dispatch` handlers give back the secret value they find in the
/// events, under the name of the secret column and under another. `staged.origin` is how the value comes to be there, `staged.seen` what they found.
async fn open_telling(
  driver : &@driver.DatabaseDriver,
) -> (@runtime.Controller, Staged) {
  let ctrl = @runtime.Controller::new(
    telling_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  let staged : Staged = {
    origin: ReplacedValue,
    fails_at: Nowhere,
    seen: "",
    failed: false,
  }
  ctrl.register_hook(StagedHook::{ staged, first: true, })
  ctrl.register_action("Telling", async fn(wctx, _ictx) {
    if staged.origin == ReplacedValue {
      // The write returns the new row, without the value it replaced
      let _ = wctx.update_fact(
        "StagedBox",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b1")),
        Map([("token", @driver.SqlValue::Null)]),
      )
    }
  })
  for name in ["Telling", "TellingSource"] {
    ctrl.register_after_dispatch(name, actx => {
      staged.seen = ""
      staged.look(actx.mutations)
      Map([
        ("held", Json::string("told " + staged.seen)),
        ("token", Json::string(staged.seen)),
      ])
    })
  }
  ctrl.setup()
  (ctrl, staged)
}

///|
fn telling_context(key : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    payload=Map([("key", @driver.SqlValue::Text(key))]),
  )
}

///|
/// Every context kept for a replay, as its text.
async fn kept_contexts(driver : &@driver.DatabaseDriver) -> Array[String] {
  driver
  .query("SELECT \"context_json\" FROM \"_DispatchIdempotency_\"", [])
  .map(row => {
    match row.get("context_json") {
      Some(@driver.SqlValue::Text(text)) => text
      _ => "none"
    }
  })
}

///|
/// The interaction, dispatched alone and in a business transaction.
async fn run_telling_dispatches(driver : &@driver.DatabaseDriver) -> Unit {
  let (ctrl, staged) = open_telling(driver)
  let seed = ctrl.test_writer(@test_support.TestCap::mint())
  let token = @driver.SqlValue::Text("box-90d2c7")
  let b1 = @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b1"))
  let _ = seed.create_fact(
    "StagedBox",
    Map([("id", @driver.SqlValue::Text("b1")), ("token", token)]),
  )
  let wrong : Array[String] = []
  let expected : Array[String] = []
  for
    row in [
      (InEvents::ReplacedValue, "box-90d2c7"),
      (ReturnedByHook, "hook-61b0e4"),
    ] {
    let (origin, value) = row
    for in_transaction in [false, true] {
      let _ = seed.update_fact("StagedBox", b1, Map([("token", token)]))
      staged.origin = origin
      expected.push(told_by_name(value).stringify())
      let ictx = telling_context("k\{expected.length()}")
      let results = if in_transaction {
        ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(name="telling"),
          async fn(bt) {
            [bt.dispatch("Telling", ictx), bt.dispatch("Telling", ictx)]
          },
        ).value
      } else {
        [ctrl.dispatch("Telling", ictx), ctrl.dispatch("Telling", ictx)]
      }
      // The handler did hold the value, and the second dispatch did not run it again
      assert_eq(staged.seen, value)
      assert_eq(results[0].outcome, Some(Applied))
      assert_eq(results[1].outcome, Some(Replayed))
      for i, res in results {
        let given = Json::object(res.after_dispatch_context)
        if given != told_by_name(value) {
          wrong.push(
            "\{origin.text()} | in a transaction: \{in_transaction} | dispatch \{i} | \{given.stringify()}",
          )
        }
      }
    }
  }
  let kept = kept_contexts(driver)
  assert_eq(wrong, [])
  kept.sort()
  expected.sort()
  assert_eq(kept, expected)
}

///|
/// The event source, whose events hold the value a phase 1 hook put in them.
async fn run_telling_source(driver : &@driver.DatabaseDriver) -> Unit {
  let (ctrl, staged) = open_telling(driver)
  staged.origin = ReturnedByHook
  let given : Array[Json] = []
  for _ in 0..<2 {
    given.push(
      Json::object(
        ctrl.dispatch_event_source("TellingSource", telling_context("k")).after_dispatch_context,
      ),
    )
  }
  assert_eq(staged.seen, "hook-61b0e4")
  let expected = told_by_name("hook-61b0e4")
  assert_eq(given, [expected, expected])
  assert_eq(kept_contexts(driver), [expected.stringify()])
}

///|
async test "the after_dispatch context of a dispatch is without what is called as a secret, and the same each time (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_telling_dispatches(db)
  db.close()
}

///|
async test "the after_dispatch context of a dispatch is without what is called as a secret, and the same each time (PostgreSQL)" {
  @driver.with_isolated_pg_db("after_dispatch_context", async fn(pg) {
    run_telling_dispatches(pg)
  })
}

///|
async test "the after_dispatch context of an event source is without what is called as a secret, and the same each time (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_telling_source(db)
  db.close()
}

///|
async test "the after_dispatch context of an event source is without what is called as a secret, and the same each time (PostgreSQL)" {
  @driver.with_isolated_pg_db("after_dispatch_source", async fn(pg) {
    run_telling_source(pg)
  })
}
