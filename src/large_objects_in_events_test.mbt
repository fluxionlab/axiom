// Large objects that the payload of an event refers to, and the places that refer to none.
// What is used here is in `large_objects_test.mbt`.

///|
/// The reference in the payload of the only event.
async fn lob_in_event(db : &@driver.DatabaseDriver) -> @driver.SqlValue {
  guard db.query("SELECT * FROM \"_InteractionEvent_\"", []) is [row] else {
    fail("not one event")
  }
  for value in row.values {
    if value is Text(text) && text.contains("axiom-blob://") {
      guard @json.parse(text) is { "text": kept, .. } else {
        fail("no text in \{text}")
      }
      return Text(kept.stringify())
    }
  }
  fail("no reference")
}

///|
async test "large objects: the payload of an event keeps it when a row has let go of it" {
  inspect(
    rcl_on_both("lob_in_event", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      ignore(
        ctrl.dispatch(
          "Send",
          @runtime.InteractionContext::new(payload={
            "about": Text("p"),
            "text": Text(lob_long),
          }),
        ),
      )
      let kept = lob_in_event(db)
      let sent = lob_end(ctrl, db, store)
      lob_write(ctrl, db, t => ignore(t.create("Part", "p", { "text": kept })))
      lob_write(ctrl, db, t => t.delete("Part", "p"))
      "\{sent}; \{lob_end(ctrl, db, store)}"
    }),
    content="1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone",
  )
}

///|
/// The events of an interaction may be rows of an entity of the application, with a retention.
async test "large objects: events past the number retained let go of theirs" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "lob_log",
      entities=[
        @core.Entity::new(
          "Log",
          retention=Some(
            Cap(
              partition_by=[],
              retain_latest=1,
              order_by=["created_at"],
              ttl=None,
            ),
          ),
          properties=[
            @core.Property::string("interaction_name"),
            @core.Property::string("user_id"),
            @core.Property::string("payload_json"),
            @core.Property::int("created_at"),
          ],
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Send",
          action=@core.Action::new("Send", kind=Custom("Send")),
          event_entity_name="Log",
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "text",
                Scalar(String),
                storage_mode=ExternalBlobRef(max_inline_bytes=8),
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  inspect(
    rcl_on_both("lob_log", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(schema, db, store)
      ctrl.setup()
      for _ in 0..<3 {
        ignore(
          ctrl.dispatch(
            "Send",
            @runtime.InteractionContext::new(payload={ "text": Text(lob_long) }),
          ),
        )
      }
      let sent = lob_end(ctrl, db, store, tables=["Log"])
      ignore(ctrl.maintain_entity_retention())
      "\{sent}; \{lob_end(ctrl, db, store, tables=["Log"])}"
    }),
    content="3 held, 0 left, 0 gone; 1 held, 0 left, 0 gone",
  )
}

///|
/// The database has no row for the entry yet: it is compared with its default, and a row is only made
/// for a value that may be stored.
async test "large objects: an entry of the dictionary that has no row yet refers to none" {
  inspect(
    rcl_on_both("lob_dictionary_unset", async fn(db) {
      let store = LobStore::new()
      let schema = @core.Schema::compile([
        @core.SchemaModule::new(
          "lob_unset",
          entities=[@core.Entity::new("Doc", properties=[lob_away("text")])],
          dictionaries=[@core.RealDictionary::new("last", String)],
        ),
      ])
      let ctrl = lob_app(schema, db, store)
      ctrl.setup()
      lob_write(ctrl, db, t => {
        ignore(t.create("Doc", "d", { "text": Text(lob_long) }))
      })
      let kept = lob_text(ctrl, db, "Doc", "d")
      let storage = ctrl.storage(@kernel.Cap::mint())
      let told : Array[String] = []
      for
        value in [
          kept,
          kept.replace_all(old="/", new="\\/"),
          "[\{kept}]",
          "short",
        ] {
        let end = try {
          let set = storage.atomic_compare_and_set_global(
            @kernel.Cap::mint(),
            db,
            "last",
            Text("x"),
            Text(value),
            default_value=Some(Text("x")),
          )
          if set {
            "written"
          } else {
            "not as expected"
          }
        } catch {
          @storage.StorageError::InvalidRecord(_) => "refused"
          err => @debug.to_string(err)
        }
        let rows = db.query(
          "SELECT 1 FROM \"_RealDictionary_\" WHERE \"key\" = 'last'",
          [],
        )
        told.push("\{end}, \{rows.length()} rows")
      }
      told.join("; ")
    }),
    content="refused, 0 rows; refused, 0 rows; refused, 0 rows; written, 1 rows",
  )
}

///|
async test "large objects: an entry of the dictionary refers to none" {
  inspect(
    rcl_on_both("lob_dictionary", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      let storage = ctrl.storage(@kernel.Cap::mint())
      let cap = @kernel.Cap::mint()
      let kept = lob_write(ctrl, db, t => lob_stored(t, "Doc", "d", "text"))
      guard kept is Text(text) else { fail("no text") }
      let told : Array[String] = []
      let write = async fn(what : String, put : async () -> Unit) {
        let end = try {
          put()
          "written"
        } catch {
          @storage.StorageError::InvalidRecord(_) => "refused"
          err => err.to_string()
        }
        told.push("\{what} \{end}")
      }
      write("set", () => storage.set_global_value(cap, db, "last", kept))
      write("in a list", () => {
        storage.set_global_value(cap, db, "last", Text("[\{text}]"))
      })
      storage.set_global_value(cap, db, "last", Text("short"))
      write("compared and set", () => {
        ignore(
          storage.atomic_compare_and_set_global(
            cap,
            db,
            "last",
            Text("short"),
            kept,
          ),
        )
      })
      lob_write(ctrl, db, t => t.delete("Doc", "d"))
      let last = storage.get_global_value(db, "last")
      told.push(if last == Some(Text("short")) { "short" } else { "changed" })
      told.push(lob_end(ctrl, db, store))
      told.join(", ")
    }),
    content="set refused, in a list refused, compared and set refused, short, 0 held, 0 left, 0 gone",
  )
}
