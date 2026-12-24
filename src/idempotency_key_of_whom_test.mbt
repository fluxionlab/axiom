// An idempotency key stands for one dispatch of one caller: it is no way around the conditions of
// an interaction, it is not that of another caller, and with another payload it is refused.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `cancel` is admitted only while an order is open, which it itself may change, and never for
/// `stranger`; `take` and `take_locked` only while the order they are for is open. `report` is an
/// event source and an interaction as well, and `hush` has a secret in its payload.
async fn ikw_app(
  db : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let idempotency = Some(@core.IdempotencySpec::new("payload.key"))
  let take = (name, admission_snapshot) => {
    @core.Interaction::new(
      name~,
      visibility=Public,
      action=@core.Action::new(name),
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new("is_open", handler_name=Some("is_open")),
        ),
      ),
      admission_snapshot~,
      idempotency~,
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ikw",
      entities=[
        @core.Entity::new("Order", properties=[
          @core.Property::string("status"),
          @core.Property::string("by", nullable=true),
        ]),
        @core.Entity::new("Report", properties=[
          @core.Property::string("key"),
          @core.Property::string("text", nullable=true),
        ]),
        @core.Entity::new("Card", properties=[
          @core.Property::string("title", nullable=true),
          @core.Property::string("pin", nullable=true, sensitivity=Secret),
        ]),
      ],
      interactions=[
        take("take", None),
        take(
          "take_locked",
          Some(
            @core.AdmissionSnapshot::new([
              RecordLock(record_name="Order", id_path="payload.order", attribute_query=[
                "status",
              ]),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="report",
          action=@core.Action::new("report"),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("key", Scalar(String)),
              @core.PayloadItem::new("text", Scalar(String)),
              @core.PayloadItem::new("card", EntityRef("Card")),
            ]),
          ),
          idempotency~,
        ),
        @core.Interaction::new(
          name="cancel",
          visibility=Public,
          action=@core.Action::new("cancel"),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("may", handler_name=Some("may")),
            ),
          ),
          idempotency~,
        ),
        @core.Interaction::public(
          name="hush",
          action=@core.Action::new("hush"),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "key",
                @core.PayloadItemType::Scalar(String),
              ),
              @core.PayloadItem::new(
                "text",
                @core.PayloadItemType::Scalar(String),
              ),
              @core.PayloadItem::new(
                "pin",
                @core.PayloadItemType::Scalar(String),
                sensitivity=Secret,
              ),
              @core.PayloadItem::new("card", EntityRef("Card")),
              @core.PayloadItem::new("doc", Scalar(Json)),
            ]),
          ),
          idempotency~,
        ),
      ],
      event_sources=[@core.EventSource::new("report", "Report", idempotency~)],
    ),
  ])
  let ctrl = @computations.new_controller(schema, db)
  ctrl.register_condition("may", async fn(ctx) {
    ctx.interaction_ctx.user_id != Some("stranger") &&
    ctx.count("Order", match_exp=Eq("status", css_text("open"))) > 0L
  })
  ctrl.register_condition("is_open", async fn(ctx) {
    ctx.count(
      "Order",
      match_exp=And(
        Eq("id", ctx.interaction_ctx.payload.get("order").unwrap()),
        Eq("status", css_text("open")),
      ),
    ) >
    0L
  })
  for name in ["cancel", "take", "take_locked"] {
    ctrl.register_action(name, async fn(writer, ctx) {
      let _ = writer.update_fact(
        "Order",
        Eq("id", ctx.payload.get("order").unwrap()),
        Map([
          ("status", css_text("cancelled")),
          ("by", css_text(ctx.user_id.unwrap_or("none"))),
        ]),
      )
    })
  }
  ctrl.register_action("report", fn(_writer, _ctx) {  })
  ctrl.register_action("hush", fn(_writer, _ctx) {  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["o1", "o2"] {
    let _ = writer.create_fact(
      "Order",
      Map([("id", css_text(id)), ("status", css_text("open"))]),
    )
  }
  ctrl
}

///|
/// What became of a dispatch, in one word, and how many mutations it tells of.
async fn ikw_said(dispatch : async () -> @runtime.DispatchResult) -> String {
  try {
    let res = dispatch()
    let word = match res.outcome {
      Some(Applied) => "applied"
      Some(Replayed) => "replayed"
      None => "no key"
    }
    "\{word} \{res.mutations.length()}"
  } catch {
    @runtime.RuntimeError::Idempotency(code~, ..) =>
      Debug::to_repr(code).to_string()
    @runtime.RuntimeError::AdmissionDenied(..) => "denied"
    @runtime.RuntimeError::InvalidPayload(..) => "refused"
    err => err.to_string()
  }
}

///|
async fn ikw_cancel(
  ctrl : @runtime.Controller,
  who : String?,
  order : String,
  name~ : String = "cancel",
) -> String {
  ikw_said(() => {
    ctrl.dispatch(
      name,
      @runtime.InteractionContext::new(
        user_id=who,
        payload=Map([("key", css_text("k")), ("order", css_text(order))]),
      ),
    )
  })
}

///|
/// The orders and who has cancelled them.
async fn ikw_orders(ctrl : @runtime.Controller) -> Array[String] {
  let orders = ctrl
    .find_records("Order")
    .map(row => {
      let text = name => {
        row.get(name).bind(@driver.SqlValue::as_text).unwrap_or("nobody")
      }
      "\{text("id")} \{text("by")}"
    })
  orders.sort()
  orders
}

///|
async test "idempotency key: a key another caller has used is not that of this one" {
  css_on_both("ikw_whose", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o1"), "applied 2")
    assert_eq(ikw_cancel(ctrl, Some("stranger"), "o1"), "denied")
    assert_eq(ikw_cancel(ctrl, Some("bob"), "o2"), "applied 2")
    assert_eq(ikw_orders(ctrl), ["o1 ann", "o2 bob"])
  })
}

///|
/// Names and keys that would be one text if they were only joined.
async test "idempotency key: no two callers have a key in common, whatever their names and keys are" {
  css_on_both("ikw_names", async fn(db) {
    let ctrl = ikw_app(db)
    let send = async fn(who : String?, key : String) {
      ikw_said(() => {
        ctrl.dispatch(
          "hush",
          @runtime.InteractionContext::new(
            user_id=who,
            payload=Map([
              ("key", css_text(key)),
              ("text", css_text("t")),
              ("pin", css_text("1")),
            ]),
          ),
        )
      })
    }
    for
      it in [
        (Some("a"), "b/c"),
        (Some("a/b"), "c"),
        (None, "b/c"),
        (None, "{\"key\":\"b/c\",\"user\":\"a\"}"),
        (Some(""), "b/c"),
        (Some("a\",\"x\":\""), "c"),
      ] {
      assert_eq((it, send(it.0, it.1)), (it, "applied 1"))
      assert_eq((it, send(it.0, it.1)), (it, "replayed 1"))
    }
  })
}

///|
async test "idempotency key: a key used with another payload is refused and nothing is done" {
  css_on_both("ikw_payload", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o1"), "applied 2")
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o2"), "PayloadMismatch")
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o1"), "replayed 2")
    assert_eq(ikw_orders(ctrl), ["o1 ann", "o2 nobody"])
  })
}

///|
async test "idempotency key: a dispatch made again is admitted again, and told that it is done where it is not" {
  css_on_both("ikw_admitted", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o1"), "applied 2")
    assert_eq(ikw_cancel(ctrl, Some("bob"), "o2"), "applied 2")
    // Nothing is open any more.
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o1"), "AlreadyDone")
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o2"), "denied")
    assert_eq(ikw_cancel(ctrl, Some("eve"), "o1"), "denied")
    assert_eq(ikw_orders(ctrl), ["o1 ann", "o2 bob"])
  })
}

///|
/// Every row of the database, as text.
async fn ikw_all_rows(db : &@driver.DatabaseDriver) -> Array[String] {
  let tables = db.query(
    match db.dialect() {
      Sqlite => "SELECT name AS \"t\" FROM sqlite_master WHERE type = 'table'"
      Postgres =>
        "SELECT table_name AS \"t\" FROM information_schema.tables WHERE table_schema = current_schema()"
    },
    [],
  )
  let rows : Array[String] = []
  for table in tables {
    guard table.get("t") is Some(Text(name)) else { fail("no name") }
    for row in db.query("SELECT * FROM \"\{name}\"", []) {
      rows.push("\{name} \{Debug::to_repr(row)}")
    }
  }
  rows.sort()
  rows
}

///|
/// Whoever has given no name may be anybody, and does not learn from a key what others did.
async test "idempotency key: one that is not admitted leaves nothing, and tells nothing to one without a name" {
  css_on_both("ikw_denied", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_cancel(ctrl, None, "o1"), "applied 2")
    assert_eq(ikw_cancel(ctrl, None, "o1"), "replayed 2")
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o2"), "applied 2")
    let before = ikw_all_rows(db)
    assert_true(before.length() > 4)
    // Nothing is open any more.
    assert_eq(ikw_cancel(ctrl, None, "o1"), "denied")
    assert_eq(ikw_cancel(ctrl, None, "o2"), "denied")
    assert_eq(ikw_cancel(ctrl, Some("ann"), "o2"), "AlreadyDone")
    assert_eq(ikw_cancel(ctrl, Some("stranger"), "o2"), "denied")
    assert_eq(ikw_all_rows(db), before)
  })
}

///|
async test "idempotency key: the key of a report belongs to its source" {
  css_on_both("ikw_report", async fn(db) {
    let ctrl = ikw_app(db)
    let send = async fn(key : String, text : String) {
      ikw_said(() => {
        ctrl.dispatch_event_source(
          "report",
          @runtime.InteractionContext::new(
            payload=Map([("key", css_text(key)), ("text", css_text(text))]),
          ),
        )
      })
    }
    assert_eq(send("k", "paid"), "applied 1")
    assert_eq(send("k", "paid"), "replayed 1")
    assert_eq(send("k", "refunded"), "PayloadMismatch")
    assert_eq(send("l", "refunded"), "applied 1")
    assert_eq(ctrl.find_records("Report").length(), 2)
  })
}

///|
/// What became of the two dispatches of `name` with one key, the first with the items of `first` and
/// the second with those of `second`.
async fn ikw_two(
  ctrl : @runtime.Controller,
  name : String,
  key : String,
  first : Array[(String, String)],
  second : Array[(String, String)],
) -> String {
  let told : Array[String] = []
  for items in [first, second] {
    let payload : Map[String, @driver.SqlValue] = Map([("key", css_text(key))])
    for item in items {
      payload[item.0] = css_text(item.1)
    }
    let ctx = @runtime.InteractionContext::new(user_id=Some("ann"), payload~)
    let word = ikw_said(() => {
      match name {
        "hush in a transaction" =>
          ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(name="ikw"),
            async fn(scope) { scope.dispatch("hush", ctx) },
          ).value
        "the source" => ctrl.dispatch_event_source("report", ctx)
        _ => ctrl.dispatch(name, ctx)
      }
    })
    told.push(word.split(" ").collect()[0].to_owned())
  }
  told.join(", ")
}

///|
/// The payloads differ in what is not declared secret, and then in nothing but what is.
async fn ikw_declared(
  ctrl : @runtime.Controller,
  name : String,
) -> Array[String] {
  let card = (title, pin) => {
    "{\"id\":\"c\",\"title\":\"\{title}\",\"pin\":\"\{pin}\"}"
  }
  [
    ikw_two(ctrl, name, "short", [("text", "o1"), ("pin", "1")], [
      ("text", "o2"),
      ("pin", "2"),
    ]),
    ikw_two(ctrl, name, "within", [("text", "order 1234"), ("pin", "1234")], [
      ("text", "order 9876"),
      ("pin", "9876"),
    ]),
    ikw_two(ctrl, name, "in card", [("card", card("a 1234", "1234"))], [
      ("card", card("a 9876", "9876")),
    ]),
    ikw_two(ctrl, name, "called so", [("doc", "{\"pin\":1}")], [
      ("doc", "{\"pin\":2}"),
    ]),
    ikw_two(ctrl, name, "called so in text", [("text", "{\"pin\":1}")], [
      ("text", "{\"pin\":2}"),
    ]),
    ikw_two(ctrl, name, "only pin", [("text", "t"), ("pin", "1234")], [
      ("text", "t"),
      ("pin", "9876"),
    ]),
    ikw_two(ctrl, name, "only pin of card", [("card", card("a", "1234"))], [
      ("card", card("a", "9876")),
    ]),
  ]
}

///|
let ikw_declared_told : Array[String] = [
  "applied, PayloadMismatch", "applied, PayloadMismatch", "applied, PayloadMismatch",
  "applied, PayloadMismatch", "applied, PayloadMismatch", "applied, replayed", "applied, replayed",
]

///|
/// Two payloads that differ in what is not declared secret are two things to do, also where it is what
/// a secret is, or is called as one is. The second is refused, and not taken for done.
async test "idempotency key: what is not declared secret is compared, whatever it holds" {
  css_on_both("ikw_declared", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_declared(ctrl, "hush"), ikw_declared_told)
  })
}

///|
async test "idempotency key: what is not declared secret is compared in a business transaction" {
  css_on_both("ikw_declared_bt", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_declared(ctrl, "hush in a transaction"), ikw_declared_told)
  })
}

///|
async test "idempotency key: what is not declared secret is compared for a source" {
  css_on_both("ikw_declared_es", async fn(db) {
    let ctrl = ikw_app(db)
    assert_eq(ikw_declared(ctrl, "the source"), ikw_declared_told)
  })
}

///|
/// What is in it cannot be told, so it cannot be compared either.
async test "idempotency key: a record that cannot be read is refused, and is not taken for done" {
  css_on_both("ikw_unread", async fn(db) {
    let ctrl = ikw_app(db)
    let unread = [("card", "{\"id\":\"c\",}")]
    let read = [("card", "{\"id\":\"c\"}")]
    for name in ["hush", "hush in a transaction", "the source"] {
      assert_eq(
        (
          name,
          ikw_two(ctrl, name, name, unread, read),
          ikw_two(ctrl, name, name, unread, read),
        ),
        (name, "refused, applied", "refused, replayed"),
      )
    }
  })
}

///|
/// A pin has few values: whoever reads the digest could try them all if it were in it.
async test "idempotency key: a secret of the payload is not in what is kept of it" {
  css_on_both("ikw_secret", async fn(db) {
    let ctrl = ikw_app(db)
    let digests : Array[String] = []
    for pin in ["1234", "9876"] {
      let ctx = @runtime.InteractionContext::new(
        user_id=Some("ann"),
        payload=Map([
          ("key", css_text("k")),
          ("text", css_text("t")),
          ("pin", css_text(pin)),
        ]),
      )
      assert_true(
        ikw_said(() => ctrl.dispatch("hush", ctx)) != "PayloadMismatch",
      )
      let rows = db.query("SELECT * FROM \"_DispatchIdempotency_\"", [])
      assert_eq(rows.length(), 1)
      guard rows[0].get("result_json") is Some(Text(kept)) else {
        fail("nothing is kept")
      }
      assert_true(!kept.contains(pin))
      guard @json.parse(kept) is Object(fields) &&
        fields.get("payload_sha256") is Some(String(digest)) else {
        fail(kept)
      }
      digests.push(digest)
      let _ = db.execute("DELETE FROM \"_DispatchIdempotency_\"", [])
    }
    assert_eq(digests[0], digests[1])
    // The same on native and on js.
    assert_eq(
      digests[0],
      "2e8aaabbaff66f59577a3e87e108ab9ca97653b9f689983902dbca251514ef60",
    )
  })
}

///|
/// Two at once with one key: `ann` twice, or `ann` and `bob`, or `ann` for two orders.
async test "idempotency key: of two at once with one key only the same dispatch is made once" {
  for
    it in [
      (Some("ann"), "o1", ["applied 2", "replayed 2"], ["o1 ann", "o2 nobody"]),
      (Some("bob"), "o2", ["applied 2", "applied 2"], ["o1 ann", "o2 bob"]),
      (
        Some("ann"),
        "o2",
        ["applied 2", "PayloadMismatch"],
        ["o1 ann", "o2 nobody"],
      ),
    ] {
    let (who, order, expected, orders) = it
    css_on_both("ikw_at_once", async fn(db) {
      let ctrl = ikw_app(db)
      // One that stays open, so that both are admitted whatever comes first.
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Order",
          Map([("id", css_text("o3")), ("status", css_text("open"))]),
        )
      let said : Array[String] = []
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          said.push(ikw_cancel(ctrl, Some("ann"), "o1"))
        })
        group.spawn_bg(async fn() { said.push(ikw_cancel(ctrl, who, order)) })
      })
      said.sort()
      let now = ikw_orders(ctrl)
      assert_eq(said, expected)
      assert_eq(
        now[:2].to_owned(),
        if now[0] == orders[0] {
          orders
        } else {
          // The other of the two payloads was first.
          ["o1 nobody", "o2 ann"]
        },
      )
    })
  }
}

///|
/// What admits the dispatch is what it changes, so that whoever is second is not admitted, or was
/// before the first was done. Neither is told of a conflict, and no two are done.
async test "idempotency key: a dispatch made twice at once is done once where it ends what admits it" {
  css_on_both("ikw_last_open", async fn(db) {
    let ctrl = ikw_app(db)
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    for name in ["take", "take_locked"] {
      for round in 0..<6 {
        let order = "\{name} \{round}"
        let _ = writer.create_fact(
          "Order",
          Map([("id", css_text(order)), ("status", css_text("open"))]),
        )
        let said : Array[String] = []
        @async.with_task_group(group => {
          for _ in 0..<3 {
            group.spawn_bg(async fn() {
              said.push(ikw_cancel(ctrl, Some(order), order, name~))
            })
          }
        })
        said.sort()
        assert_eq(said[0], "applied 2")
        for word in said[1:] {
          if word != "replayed 2" && word != "AlreadyDone" {
            fail("\{order}: \{said.join(", ")}")
          }
        }
        assert_eq(ikw_cancel(ctrl, Some(order), order, name~), "AlreadyDone")
      }
    }
  })
}

///|
/// An interaction and an event source with one name have one namespace.
async test "idempotency key: a caller without a name cannot take the key of a report" {
  css_on_both("ikw_nobody", async fn(db) {
    let ctrl = ikw_app(db)
    let ctx = text => {
      @runtime.InteractionContext::new(
        payload=Map([("key", css_text("k")), ("text", css_text(text))]),
      )
    }
    assert_eq(ikw_said(() => ctrl.dispatch("report", ctx("x"))), "applied 1")
    for expected in ["applied 1", "replayed 1"] {
      assert_eq(
        ikw_said(() => ctrl.dispatch_event_source("report", ctx("paid"))),
        expected,
      )
    }
    assert_eq(ikw_said(() => ctrl.dispatch("report", ctx("x"))), "replayed 1")
  })
}

///|
async fn ikw_hush(
  dispatch : async (String, @runtime.InteractionContext) -> @runtime.DispatchResult,
  who : String,
  key : String,
  text : String,
  pin : String,
) -> String {
  ikw_said(() => {
    dispatch(
      "hush",
      @runtime.InteractionContext::new(
        user_id=Some(who),
        payload=Map([
          ("key", css_text(key)),
          ("text", css_text(text)),
          ("pin", css_text(pin)),
        ]),
      ),
    )
  })
}

///|
/// The secrets of all it has dispatched are redacted from what a business transaction tells.
async test "idempotency key: a secret of another dispatch does not make a payload another one" {
  css_on_both("ikw_known", async fn(db) {
    let ctrl = ikw_app(db)
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(),
      async fn(scope) {
        let send = async fn(name, ctx) { scope.dispatch(name, ctx) }
        assert_eq(ikw_hush(send, "ann", "k", "call 1234", "0000"), "applied 1")
        assert_eq(ikw_hush(send, "ann", "l", "t", "1234"), "applied 1")
        assert_eq(ikw_hush(send, "ann", "k", "call 1234", "0000"), "replayed 1")
      },
    )
  })
}

///|
async test "idempotency key: what a person dispatched is not kept when the person is erased, however the name is written" {
  css_on_both("ikw_erased", async fn(db) {
    let ctrl = ikw_app(db)
    let send = async fn(name, ctx) { ctrl.dispatch(name, ctx) }
    for who in ["ann", "o\"neil\\1", "zoë"] {
      assert_eq(ikw_hush(send, who, "k", "t", "1"), "applied 1")
      assert_eq(
        ikw_said(() => {
          ctrl.dispatch_event_source(
            "report",
            @runtime.InteractionContext::new(
              user_id=Some(who),
              payload=Map([("key", css_text("k")), ("text", css_text("t"))]),
            ),
          )
        }),
        "applied 1",
      )
      // The event is another way to find the record by.
      let _ = db.execute(
        "UPDATE \"_DispatchIdempotency_\" SET \"result_json\" = '{}'",
        [],
      )
      let _ = ctrl.erase_subject("Person", who, Erase)
      assert_eq(
        (who, db.query("SELECT * FROM \"_DispatchIdempotency_\"", []).length()),
        (who, 0),
      )
    }
  })
}

///|
/// Whoever can send one: a person, a part of the system with or without a person it acts for, an
/// outside source with or without one, and somebody without a name. The names are alike.
async test "idempotency key: no two kinds of dispatch have a key in common" {
  css_on_both("ikw_kinds", async fn(db) {
    let ctrl = ikw_app(db)
    let ctx = (who : String?) => {
      @runtime.InteractionContext::new(
        user_id=who,
        payload=Map([("key", css_text("k")), ("text", css_text("x"))]),
      )
    }
    let by = (caller : String, who : String?) => {
      async fn() {
        ctrl.dispatch_internal(
          "report",
          ctx(who),
          credential=@runtime.InternalDispatchCredential::system(caller),
        )
      }
    }
    let kinds : Array[(String, async () -> @runtime.DispatchResult)] = [
      ("nobody", () => ctrl.dispatch("report", ctx(None))),
      ("ann", () => ctrl.dispatch("report", ctx(Some("ann")))),
      ("the system ann", by("ann", None)),
      ("the system job", by("job", None)),
      ("the system ann for ann", by("ann", Some("ann"))),
      ("the system job for ann", by("job", Some("ann"))),
      ("a source", () => ctrl.dispatch_event_source("report", ctx(None))),
      (
        "a source for ann",
        () => ctrl.dispatch_event_source("report", ctx(Some("ann"))),
      ),
    ]
    for word in ["applied 1", "replayed 1"] {
      let others : Array[String] = []
      for kind in kinds {
        let (name, send) = kind
        let said = ikw_said(send)
        if said != word {
          others.push("\{name}: \{said}")
        }
      }
      assert_eq(others, [])
    }
    assert_eq(ctrl.find_records("Report").length(), 2)
    assert_eq(
      db.query("SELECT * FROM \"_DispatchIdempotency_\"", []).length(),
      kinds.length(),
    )
  })
}

///|
/// `close` closes an order. Its conditions refuse one that is not open, by a condition handler or by
/// a policy, or fail to find out, with the error the order is named after. `busy` is not refused: the
/// database asks for another attempt the second time it is looked at. The action rejects `never`.
async fn ikw_refusing(
  db : &@driver.DatabaseDriver,
  registered~ : Bool = true,
) -> @runtime.Controller raise Error {
  let interaction = name => {
    @core.Interaction::new(
      name~,
      visibility=Public,
      action=@core.Action::new(name),
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(name, handler_name=Some(name)),
        ),
      ),
      idempotency=Some(@core.IdempotencySpec::new("payload.key")),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ikr",
      entities=[
        @core.Entity::new("Order", properties=[@core.Property::string("status")]),
      ],
      interactions=[
        interaction("close"),
        interaction("close_by_policy"),
        // It only reads, and a condition is asked for it too.
        @core.Interaction::new(
          name="look",
          visibility=Public,
          action=@core.Action::new("look", kind=Get),
          data=Some(@core.Data::new("Order")),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("look", handler_name=Some("look")),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @computations.new_controller(schema, db)
  let mut looks = 0
  let admit = async fn(
    interaction : String,
    ctx : @runtime.ConditionCheckContext,
  ) -> Bool {
    let order = ctx.interaction_ctx.payload.get("order").unwrap()
    if order == css_text("busy") {
      looks = looks + 1
      if looks == 2 {
        raise @runtime.RuntimeError::RetryableWriteConflict(reason="busy")
      }
      return true
    }
    if ctx.count(
        "Order",
        match_exp=And(Eq("id", order), Eq("status", css_text("open"))),
      ) >
      0L {
      return true
    }
    match order {
      Text("denied") =>
        raise @runtime.RuntimeError::admission_denied(
          interaction~,
          condition="open",
          reason="closed",
        )
      Text("rejected") =>
        raise @runtime.RuntimeError::action_rejected(
          interaction~,
          code="CLOSED",
          message="closed",
        )
      Text("rejected for now") =>
        raise @runtime.RuntimeError::action_rejected(
          interaction~,
          code="CLOSED",
          message="closed",
          retryable=true,
        )
      Text("conflict") =>
        raise @runtime.RuntimeError::ConcurrencyConflict(
          kind=VersionConflict,
          entity="Order",
          record_id="conflict",
          detail="closed",
        )
      Text("invalid") =>
        raise @runtime.RuntimeError::Storage(InvalidQuery("closed"))
      Text("driver") =>
        raise @runtime.RuntimeError::Driver(
          QueryFailed(sqlstate=None, message="closed"),
        )
      Text("bare driver") =>
        raise @driver.DriverError::QueryFailed(sqlstate=None, message="closed")
      Text("bare invalid") =>
        raise @storage.StorageError::InvalidQuery("closed")
      Text("unsupported") => raise @runtime.RuntimeError::Unsupported("closed")
      Text("failed") => fail("closed")
      Text("not found") =>
        raise @storage.ExternalBlobReadError::NotFound(uri="closed")
      _ => false
    }
  }
  if registered {
    ctrl.register_condition("look", _ctx => true)
    ctrl.register_condition("close", async fn(ctx) { admit("close", ctx) })
    ctrl.register_policy_condition("close_by_policy", async fn(ctx) {
      if admit("close_by_policy", ctx) {
        Allow
      } else {
        @runtime.PolicyDecision::deny()
      }
    })
  }
  for name in ["close", "close_by_policy"] {
    ctrl.register_action(name, async fn(writer, ctx) {
      let order = ctx.payload.get("order").unwrap()
      if order == css_text("never") {
        raise @runtime.RuntimeError::action_rejected(
          interaction=name,
          code="NEVER",
          message="never",
        )
      }
      let _ = writer.update_fact(
        "Order",
        Eq("id", order),
        Map([("status", css_text("closed"))]),
      )
    })
  }
  // It would refuse here what lacks a handler.
  if registered {
    ctrl.setup()
  }
  ctrl
}

///|
/// Has `ann` and then somebody without a name close `order`, and each of them ask for it once more.
/// Gives what the second time tells them, and what it tells `bob`, who has not closed it.
async fn ikw_closed_twice(
  ctrl : @runtime.Controller,
  name : String,
  order : String,
) -> Array[String] {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let send = async fn(who : String?) -> String {
    let ctx = @runtime.InteractionContext::new(
      user_id=who,
      payload=Map([("key", css_text(order)), ("order", css_text(order))]),
    )
    try {
      let res = ctrl.dispatch(name, ctx)
      Debug::to_repr(res.outcome).to_string()
    } catch {
      Idempotency(code~, ..) => Debug::to_repr(code).to_string()
      AdmissionDenied(..) => "AdmissionDenied"
      ActionRejected(code~, ..) => "ActionRejected \{code}"
      ConcurrencyConflict(..) => "ConcurrencyConflict"
      Storage(InvalidQuery(_)) => "Storage"
      Driver(QueryFailed(..)) => "Driver"
      Unsupported(_) => "Unsupported"
      ActionFailed(..) => "ActionFailed"
      err => @debug.to_string(err)
    }
  }
  let told : Array[String] = []
  for who in [Some("ann"), None] {
    let _ = writer.delete_fact("Order", Eq("id", css_text(order)))
    let _ = writer.create_fact(
      "Order",
      Map([("id", css_text(order)), ("status", css_text("open"))]),
    )
    let first = send(who)
    if order != "never" {
      assert_eq((order, first), (order, "Some(Applied)"))
    }
    told.push(send(who))
  }
  told.push(send(Some("bob")))
  told
}

///|
/// A caller that is told no does not send again, whatever word it was told it by; but the dispatch
/// was made. Whoever has not made it, or may be anybody, is told no more than before.
async test "idempotency key: a dispatch that is done is told so, in whatever words it is refused" {
  css_on_both("ikw_words", async fn(db) {
    let ctrl = ikw_refusing(db)
    for name in ["close", "close_by_policy"] {
      for
        refusal in [
          ("false", "AdmissionDenied"),
          ("denied", "AdmissionDenied"),
          ("rejected", "ActionRejected CLOSED"),
          ("rejected for now", "ActionRejected CLOSED"),
        ] {
        let (order, word) = refusal
        assert_eq(
          (name, order, ikw_closed_twice(ctrl, name, order)),
          (name, order, ["AlreadyDone", word, word]),
        )
      }
    }
    // The action itself rejects it: it was never done.
    let word = "ActionRejected NEVER"
    assert_eq(ikw_closed_twice(ctrl, "close", "never"), [word, word, word])
  })
}

///|
/// It is not known then whether the dispatch would be admitted. The caller, or the kernel, is to try
/// again.
async test "idempotency key: a failure to find out whether a dispatch is admitted is told as it is" {
  css_on_both("ikw_failures", async fn(db) {
    let ctrl = ikw_refusing(db)
    for name in ["close", "close_by_policy"] {
      for
        failure in [
          ("driver", "Driver"),
          ("invalid", "Storage"),
          ("conflict", "ConcurrencyConflict"),
          ("bare driver", "Driver"),
          ("bare invalid", "Storage"),
          ("unsupported", "Unsupported"),
          ("failed", "ActionFailed"),
          ("not found", "ActionFailed"),
        ] {
        let (order, word) = failure
        assert_eq(
          (name, order, ikw_closed_twice(ctrl, name, order)),
          (name, order, [word, word, word]),
        )
      }
    }
    // The kernel tries again by itself, and it is admitted.
    assert_eq(ikw_closed_twice(ctrl, "close", "busy"), [
      "Some(Replayed)", "Some(Replayed)", "Some(Applied)",
    ])
  })
}

///|
/// Nobody has said no: the application has not been put together. Neither is it told as done. What
/// would write asks for every handler first, and names all that are missing; what only reads does
/// not ask, and comes to the condition itself.
async test "idempotency key: a condition whose handler is not registered is no refusal" {
  css_on_both("ikw_unregistered", async fn(db) {
    let ctrl = ikw_refusing(db)
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Order",
      Map([("id", css_text("o")), ("status", css_text("open"))]),
    )
    let send = async fn(
      ctrl : @runtime.Controller,
      name : String,
      key : String,
    ) {
      ctrl.dispatch(
        name,
        @runtime.InteractionContext::new(
          user_id=Some("ann"),
          payload=Map([("key", css_text(key)), ("order", css_text("o"))]),
        ),
      )
    }
    let _ = send(ctrl, "close", "done")
    let bare = ikw_refusing(db, registered=false)
    for name in ["close", "close_by_policy", "look"] {
      for key in ["done", "new"] {
        let told = try {
          let _ = send(bare, name, key)
          "admitted"
        } catch {
          @runtime.RuntimeError::Unsupported(why) => why
          @runtime.RuntimeError::HandlersMissing(needed_by~, missing~) => {
            let names = missing.map(it => {
              "\{@debug.to_string(it.kind)} \{it.name}"
            })
            "\{needed_by} lacks \{names.join(", ")}"
          }
          err => @debug.to_string(err)
        }
        let wanted = if name == "look" {
          "condition 'look' of interaction 'look': no handler is registered as 'look'"
        } else {
          "dispatch lacks Condition close, Condition close_by_policy, Condition look"
        }
        assert_eq((name, key, told), (name, key, wanted))
      }
    }
  })
}
