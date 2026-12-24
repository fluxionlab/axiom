// What a dispatch with an idempotency key did is kept, without what is secret.
// The search for it went 8 levels into JSON: what was deeper was kept.

///|
async test "kept result: a secret is left out however deep in JSON it is" {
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
  for property in ["doc", "text"] {
    for depth in [1, 7, 8, 9, 10, 50, 255] {
      let secret = Json::object(
        Map([("pin", Json::string("s3cret")), ("open", Json::string("shown"))]),
      )
      let text = jtd_nested(depth, secret).stringify()
      rt.controller.register_action("Put", async fn(w, _ctx) {
        ignore(w.create_fact("Card", Map([(property, rcl_text(text))])))
      })
      let key = "\{property} \{depth}"
      ignore(
        rt.dispatch(
          "Put",
          @runtime.InteractionContext::new(
            payload=Map([("key", rcl_text(key))]),
          ),
        ),
      )
      let rows = db.query(
        "SELECT result_json FROM \"_DispatchIdempotency_\" ORDER BY rowid DESC LIMIT 1",
        [],
      )
      guard rows is [row] && row.get_at(0) is Some(Text(kept)) else {
        fail("nothing is kept")
      }
      assert_eq((key, kept.contains("s3cret")), (key, false))
      assert_eq((key, kept.contains("shown")), (key, true))
    }
  }
  // Too deep to be read, so that it cannot be told whether it has a secret.
  rt.controller.register_action("Put", async fn(w, _ctx) {
    let text = "[".repeat(600) + "{\"pin\":\"s3cret\"}" + "]".repeat(600)
    ignore(w.create_fact("Card", Map([("text", rcl_text(text))])))
  })
  ignore(
    rt.dispatch(
      "Put",
      @runtime.InteractionContext::new(payload=Map([("key", rcl_text("600"))])),
    ),
  )
  let rows = db.query("SELECT result_json FROM \"_DispatchIdempotency_\"", [])
  for row in rows {
    assert_true(row.get_at(0) is Some(Text(kept)) && !kept.contains("s3cret"))
  }
  db.close()
}
