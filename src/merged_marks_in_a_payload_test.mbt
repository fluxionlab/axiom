// A record in a payload is as secret as its table: `Secret` on a column of what
// is merged holds for a record of every input, wherever it is declared. The
// secret is not in the row of the event, nor in an error of what is run with
// the payload, and a dispatch that differs in it alone has the same digest.
//
// The schemas are those of `merged_column_marks_test.mbt`.

///|
/// `Send` takes a record of each kind, and for relations a person with links.
fn mmp_schema(
  marks : McmMarks,
  relations~ : Bool,
  with_view~ : Bool,
) -> @core.Schema raise Error {
  let items = ["One", "OneSeen", "Two", "Any"].map(name => {
    @core.PayloadItem::new(
      name,
      if relations {
        RelationRef(name)
      } else {
        EntityRef(name)
      },
      required=false,
    )
  })
  items.push(
    @core.PayloadItem::new("Person", EntityRef("Person"), required=false),
  )
  items.push(@core.PayloadItem::new("key", Scalar(String), required=false))
  mcm_schema(marks, relations~, with_view~, more=[
    @core.Interaction::public(
      name="Send",
      action=@core.Action::new("send"),
      payload=Some(@core.Payload::new(items)),
      idempotency=Some(@core.IdempotencySpec::new("payload.key")),
      persistence=TransactionalAudit(
        capture_result_ids=false,
        retention_ttl_ms=None,
      ),
    ),
  ])
}

///|
/// What is wrong with how the records are treated that are sent.
async fn mmp_faults(
  driver : &@driver.DatabaseDriver,
  marks : McmMarks,
  relations~ : Bool,
  with_view~ : Bool,
) -> Array[String] {
  let faults : Array[String] = []
  let ctrl = @axiom.new_managed_controller(
      mmp_schema(marks, relations~, with_view~),
      driver,
    ).controller
  // Who fails, and says all that it was given
  let failing : Ref[String] = Ref("")
  let fail_in = (place : String, said : String) => {
    if failing.val == place {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="Send",
        message=said,
      )
    }
  }
  let said : Ref[String] = Ref("")
  ctrl.register_action("Send", (_writer, _ctx) => fail_in("action", said.val))
  ctrl.register_post_commit("Send", _ctx => {
    fail_in("handler", said.val)
    None
  })
  ctrl.setup()
  let record = (token : String, who : String) => {
    let row : Json = { "id": "r", "token": token, "who": who }
    row
  }
  let ways : Array[(String, String, (Json) -> Json)] = [
    for name in ["One", "OneSeen", "Two", "Any"] => (name, name, row => row)
  ]
  if relations {
    for name in ["one", "seen", "two", "any"] {
      ways.push(
        (
          "a person with \{name}",
          "Person",
          row => {
            let person : Map[String, Json] = Map([
              ("id", Json::string("p")),
              ("to_" + name, Json::array([row])),
            ])
            Json::object(person)
          },
        ),
      )
    }
  }
  for way in ways {
    let (what, item, wrap) = way
    let send = async fn(key : String?, token : String, who : String) {
      said.val = wrap(record(token, who)).stringify()
      let payload = Map([(item, @driver.SqlValue::Text(said.val))])
      if key is Some(key) {
        payload["key"] = Text(key)
      }
      ctrl.dispatch("Send", @runtime.InteractionContext::new(payload~))
    }
    let _ = driver.execute("DELETE FROM \"_InteractionEvent_\"", [])
    let _ = send(None, "hushhush", "OPEN")
    let stored = @debug.to_string(
      driver.query("SELECT \"payload_json\" FROM \"_InteractionEvent_\"", []),
    )
    let told = {
      "the row of the event": stored,
      "the error of the action": {
        failing.val = "action"
        try {
          let _ = send(None, "hushhush", "OPEN")
          "no error"
        } catch {
          err => @debug.to_string(err)
        }
      },
      "the error of the handler": {
        failing.val = "handler"
        @debug.to_string(
          send(None, "hushhush", "OPEN").post_commit_phase.failures,
        )
      },
    }
    failing.val = ""
    for place, text in told {
      if !text.contains("OPEN") {
        faults.push("\{what}: \{place} has not what is no secret: \{text}")
      }
      if text.contains("hushhush") {
        faults.push("\{what}: \{place} has the secret")
      }
    }
    let again = async fn(token : String, who : String) {
      try {
        let _ = send(Some(what), token, who)
        "the same"
      } catch {
        @runtime.RuntimeError::Idempotency(code=PayloadMismatch, ..) =>
          "another"
        err => @debug.to_string(err)
      }
    }
    let of_key = [
      again("hushhush", "OPEN"),
      again("another secret", "OPEN"),
      again("hushhush", "SHUT"),
    ]
    if of_key != ["the same", "the same", "another"] {
      faults.push("\{what}: dispatches with one key are \{of_key.join(", ")}")
    }
  }
  faults
}

///|
async fn mmp_check(
  run : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  let found : Array[String] = []
  for relations in [false, true] {
    for
      marks in [
        (Common, "in common"),
        (Merging, "on what merges"),
        (Input, "on an input"),
      ] {
      for with_view in [false, true] {
        run(async fn(driver) {
          for fault in mmp_faults(driver, marks.0, relations~, with_view~) {
            found.push(
              "relations \{relations}, marked \{marks.1}, with a view \{with_view}, \{fault}",
            )
          }
        })
      }
    }
  }
  assert_eq(found, [])
}

///|
async test "a mark on a column of what is merged holds for a record in a payload (SQLite)" {
  mmp_check(async fn(run) {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    run(driver)
    driver.close()
  })
}

///|
async test "a mark on a column of what is merged holds for a record in a payload (PostgreSQL)" {
  mmp_check(async fn(run) {
    @driver.with_isolated_pg_db("merged_marks_payload", async fn(driver) {
      run(driver)
    })
  })
}
