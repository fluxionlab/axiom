// What a dispatch with an idempotency key did is kept: its context without the fields that are called
// as a secret column is, and the rows it wrote without the columns that are secret.

///|
async test "kept result: a field called as a secret is left out of the context however deep it is" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "sdk",
      entities=[
        @core.Entity::new("Card", properties=[
          @core.Property::string("pin", nullable=true, sensitivity=Secret),
          @core.Property::json("doc", nullable=true),
          @core.Property::string("text", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Put",
          action=@core.Action::new("Put", kind=Custom("Put")),
          payload=Some(
            @core.Payload::new([@core.PayloadItem::new("key", Scalar(String))]),
          ),
          idempotency=Some(@core.IdempotencySpec::new("payload.key")),
        ),
      ],
    ),
  ])
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, db)
  rt.setup()
  // Dispatches an operation that writes `fields` and whose handler gives back `given`, twice, and
  // gives back what is stored for the replay.
  let put = async fn(
    key : String,
    fields : Map[String, @driver.SqlValue],
    given : Json,
  ) -> (String, String) {
    rt.controller.register_action("Put", async fn(w, _ctx) {
      ignore(w.create_fact("Card", fields))
    })
    rt.controller.register_after_dispatch("Put", _ctx => Map([("more", given)]))
    let ctx = @runtime.InteractionContext::new(
      payload=Map([("key", rcl_text(key))]),
    )
    let first = rt.dispatch("Put", ctx)
    let again = rt.dispatch("Put", ctx)
    assert_eq((key, first.mutations == again.mutations), (key, true))
    assert_eq(
      (key, first.after_dispatch_context),
      (key, again.after_dispatch_context),
    )
    let rows = db.query(
      "SELECT result_json, context_json FROM \"_DispatchIdempotency_\" ORDER BY rowid DESC LIMIT 1",
      [],
    )
    guard rows is [row] &&
      (row.get_at(0), row.get_at(1))
      is (Some(Text(result)), Some(Text(context))) else {
      fail("nothing is kept")
    }
    (result, context)
  }
  for property in ["doc", "text"] {
    for depth in [1, 7, 8, 9, 10, 50, 250] {
      let secret = Json::object(
        Map([("pin", Json::string("s3cret")), ("open", Json::string("shown"))]),
      )
      let nested = jtd_nested(depth, secret)
      let text = nested.stringify()
      let key = "\{property} \{depth}"
      let (result, context) = put(
        key,
        Map([(property, rcl_text(text))]),
        if property == "doc" {
          nested
        } else {
          Json::string(text)
        },
      )
      assert_eq((key, context.contains("s3cret")), (key, false))
      assert_eq((key, context.contains("shown")), (key, true))
      // `doc` and `text` are not secret, whatever their JSON is called.
      assert_eq((key, result.contains("s3cret")), (key, true))
    }
  }
  // Too deep to be read, so that it cannot be told whether it has a secret.
  let text = "[".repeat(600) + "{\"pin\":\"s3cret\"}" + "]".repeat(600)
  let (_, context) = put("600", Map([]), Json::string(text))
  assert_false(context.contains("s3cret"))
  db.close()
}
