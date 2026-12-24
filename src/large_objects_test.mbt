// The contents that `@storageMode(ExternalBlobRef)` keeps in the external store. Whatever is written
// to the rows, and wherever a process ends, the store has in the end just the contents that a row
// refers to: none is left behind, and none is gone that a row still refers to.

///|
/// An external store that can be away. It does what `on_put` says when it has half of a content, what
/// `on_delete` says before it deletes one, and what `on_deleted` says after that.
priv struct LobStore {
  kept : Map[String, Bytes]
  mut away : Bool
  /// The time of the last round of work
  mut now : Int64
  mut on_put : async () -> Unit
  mut on_delete : async () -> Unit
  mut on_deleted : async () -> Unit
}

///|
fn LobStore::new() -> LobStore {
  let nothing : async () -> Unit = () => ()
  {
    kept: Map([]),
    away: false,
    now: 1000L,
    on_put: nothing,
    on_delete: nothing,
    on_deleted: nothing,
  }
}

///|
fn LobStore::ask(self : LobStore) -> Unit raise @storage.StorageError {
  if self.away {
    raise @storage.StorageError::InvalidRecord("the store is away")
  }
}

///|
impl @storage.ExternalBlobStore for LobStore with fn put(self, uri, content) {
  self.ask()
  self.kept[uri] = content[:content.length() / 2].to_owned()
  let then = self.on_put
  then() catch {
    err => raise @storage.StorageError::InvalidRecord(@debug.to_string(err))
  }
  self.kept[uri] = content
}

///|
impl @storage.ExternalBlobStore for LobStore with fn get(self, uri) {
  self.ask()
  self.kept.get(uri)
}

///|
impl @storage.ExternalBlobStore for LobStore with fn delete(self, uri) {
  self.ask()
  let then = self.on_delete
  then() catch {
    err => raise @storage.StorageError::InvalidRecord(@debug.to_string(err))
  }
  let there = self.kept.contains(uri)
  self.kept.remove(uri)
  let then = self.on_deleted
  then() catch {
    err => raise @storage.StorageError::InvalidRecord(@debug.to_string(err))
  }
  there
}

///|
fn lob_away(
  name : String,
  sensitivity~ : @core.FieldSensitivity = Public,
) -> @core.Property {
  @core.Property::string(
    name,
    nullable=true,
    storage_mode=ExternalBlobRef(max_inline_bytes=8),
    sensitivity~,
  )
}

///|
let lob_of_person : @core.FieldSensitivity = Pii(
  subject_kind="Person",
  subject_key_path="about",
)

///|
fn lob_schema() -> @core.Schema raise Error {
  let retained = (name, retention) => {
    @core.Entity::new(name, retention=Some(retention), properties=[
      @core.Property::int("at"),
      lob_away("text"),
    ])
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "lob",
      entities=[
        @core.Entity::new("Person", properties=[@core.Property::string("name")]),
        @core.Entity::new(
          "Doc",
          identity=Some(@core.EntityIdentity::new("doc_key", ["key"])),
          properties=[
            @core.Property::string("key"),
            @core.Property::string("plain", nullable=true),
            @core.Property::json("plain_json", nullable=true),
            lob_away("text"),
            @core.Property::bytes(
              "raw",
              nullable=true,
              storage_mode=ExternalBlobRef(max_inline_bytes=8),
            ),
            @core.Property::json(
              "body",
              nullable=true,
              storage_mode=ExternalBlobRef(max_inline_bytes=8),
            ),
          ],
        ),
        @core.Entity::new("Part", properties=[
          lob_away("text"),
          @core.Property::int("due_at", nullable=true),
        ]),
        @core.Entity::new("Tag", properties=[@core.Property::string("name")]),
        @core.Entity::new("Cat", properties=[lob_away("text")]),
        @core.Entity::new("Dog", properties=[lob_away("text")]),
        @core.Entity::merged("Pet", input_entities=["Cat", "Dog"]),
        @core.Entity::new("Letter", properties=[
          @core.Property::string("about"),
          lob_away("text", sensitivity=lob_of_person),
        ]),
        @core.Entity::new("Copy", properties=[
          @core.Property::string("of", nullable=true),
          lob_away("got"),
        ]),
        retained(
          "Latest",
          Cap(partition_by=[], retain_latest=1, order_by=["at"], ttl=None),
        ),
        retained(
          "Aging",
          Ttl(
            partition_by=[],
            ttl=@core.RetentionTtl::new(
              timestamp_property="at",
              max_age_ms=100L,
            ),
          ),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("DocParts"),
          source="Doc",
          source_property="parts",
          target="Part",
          target_property="doc",
          cardinality=OneToMany,
          is_target_reliance=true,
        ),
        @core.Relation::new(
          name=Some("DocTags"),
          source="Doc",
          source_property="tags",
          target="Tag",
          target_property="docs",
          cardinality=ManyToMany,
          properties=[lob_away("text")],
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Send",
          action=@core.Action::new("Send", kind=Custom("Send")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("about", Scalar(String)),
              @core.PayloadItem::new(
                "text",
                Scalar(String),
                storage_mode=ExternalBlobRef(max_inline_bytes=8),
              ),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="Say",
          action=@core.Action::new("Say", kind=Custom("Say")),
          persistence=TelemetryStream,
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
      outboxes=[
        @core.OutboxSpec::new(name="docs", topic="docs", source_record="Doc", mutation_types=[
          Create,
          Delete,
        ]),
        @core.OutboxSpec::new(
          name="parts",
          topic="parts",
          source_record="Part",
          max_retries=0,
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="remind",
          host_entity="Part",
          due_at_property="due_at",
          target_interaction=Some("Send"),
          payload_fields=["text"],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("got"),
          target=Property(record="Copy", property="got"),
          spec=Lookup(
            @core.LookupSpec::new(pointer_property="of", target_entity="Doc", projections=[
              @core.LookupProjectionField::new(
                host_property="got",
                target_property="text",
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
fn lob_app(
  schema : @core.Schema,
  db : &@driver.DatabaseDriver,
  store : LobStore,
  sink? : &@runtime.TelemetrySink,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    blob_store=Some(store),
    telemetry_sink=sink,
  )
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl
}

///|
/// One transaction of the application.
priv struct LobTx {
  storage : @storage.ERStorage
  tx : &@driver.TransactionConn
  events : Array[@storage.RecordMutationEvent]
}

///|
async fn[T] lob_write(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  write : async (LobTx) -> T,
) -> T {
  @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    let written = write({
      storage: ctrl.storage(@kernel.Cap::mint()),
      tx,
      events,
    })
    ctrl.propagate_mutations_in_tx(@kernel.Cap::mint(), tx, events)
    written
  })
}

///|
async fn LobTx::create(
  self : LobTx,
  entity : String,
  id : String,
  fields : Map[String, @driver.SqlValue],
) -> @storage.Record {
  let fields = fields.copy()
  fields["id"] = Text(id)
  self.storage.create_in_tx(
    @kernel.Cap::mint(),
    self.tx,
    entity,
    fields,
    self.events,
  )
}

///|
async fn LobTx::update(
  self : LobTx,
  entity : String,
  ids : Array[String],
  patch : Map[String, @driver.SqlValue],
) -> Unit {
  ignore(
    self.storage.update_in_tx(
      @kernel.Cap::mint(),
      self.tx,
      entity,
      In("id", ids.map(id => Text(id))),
      patch,
      self.events,
      old_record_policy=PlanDriven,
    ),
  )
}

///|
async fn LobTx::delete(self : LobTx, entity : String, id : String) -> Unit {
  ignore(
    self.storage.delete_in_tx(
      @kernel.Cap::mint(),
      self.tx,
      entity,
      Eq("id", Text(id)),
      self.events,
    ),
  )
}

///|
async fn LobTx::link(self : LobTx, text : String) -> @storage.Record {
  self.storage.create_relation_in_tx(
    @kernel.Cap::mint(),
    self.tx,
    "DocTags",
    "d",
    "t",
    self.events,
    properties={ "text": Text(text) },
  )
}

///|
/// The keys of contents that stand in `text`.
fn lob_uris(text : String) -> Array[String] {
  let found : Array[String] = []
  let mut rest = text[:]
  while rest.find("axiom-blob://") is Some(at) {
    rest = rest[at + 13:]
    let uri = StringBuilder()
    uri.write_string("axiom-blob://")
    for c in rest {
      guard c is ('0'..<='9' | 'a'..<='z' | '/') else { break }
      uri.write_char(c)
    }
    found.push(uri.to_string())
  }
  found
}

///|
/// Has the framework do its work until there is no more, and says how many contents rows of the
/// application refer to, and what the store has that is not one of them, or lacks.
async fn lob_end(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  store : LobStore,
  tables~ : Array[String] = [
    "Doc", "Part", "DocTags", "Pet", "Letter", "Copy", "Latest", "Aging", "_InteractionEvent_",
  ],
) -> String {
  for _ in 0..<5 {
    store.now += 10_000_000L
    let report = ctrl.maintain_external_blobs(now_ms=Some(store.now))
    if !report.errors.is_empty() {
      return @debug.to_string(report.errors)
    }
    if report.left == 0L {
      break
    }
  }
  let held : Array[String] = []
  for table in tables {
    let table = match table {
      "DocTags" =>
        match
          ctrl
          .storage(@kernel.Cap::mint())
          .table_map(@kernel.Cap::mint())
          .get_relation(table) {
          Some({ layout: JoinTable(table_name~, ..), .. }) => table_name
          _ => fail("DocTags has no table")
        }
      _ =>
        match
          ctrl
          .storage(@kernel.Cap::mint())
          .table_map(@kernel.Cap::mint())
          .get_entity(table) {
          Some(mapping) => mapping.table_name
          None => fail("\{table} has no table")
        }
    }
    for row in db.query("SELECT * FROM \"\{table}\"", []) {
      for value in row.values {
        let text = match value {
          Text(text) => text
          Bytes(bytes) => @storage.utf8_decode_bytes(bytes).unwrap_or("")
          _ => continue
        }
        for uri in lob_uris(text) {
          if !held.contains(uri) {
            held.push(uri)
          }
        }
      }
    }
  }
  let left = store.kept.keys().filter(uri => !held.contains(uri)).count()
  let gone = held.iter().filter(uri => !store.kept.contains(uri)).count()
  "\{held.length()} held, \{left} left, \{gone} gone"
}

///|
let lob_long = "more than eight bytes"

///|
/// A way for a row to stop referring to a content, or for a content to be kept and then not be
/// referred to: what is there before, and what is then done.
priv struct LobWay {
  name : String
  before : async (LobTx) -> Unit
  then : async (@runtime.Controller, &@driver.DatabaseDriver) -> Unit
}

///|
fn LobWay::written(
  name : String,
  before : async (LobTx) -> Unit,
  then : async (LobTx) -> Unit,
) -> LobWay {
  { name, before, then: (ctrl, db) => lob_write(ctrl, db, then), }
}

///|
async fn lob_doc(t : LobTx) -> Unit {
  ignore(t.create("Doc", "d", { "key": Text("d"), "text": Text(lob_long) }))
}

///|
async fn lob_check(ways : Array[LobWay]) -> String raise Error {
  let told : Array[String] = []
  for i, way in ways {
    let end = rcl_on_both("lob_\{i}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, way.before)
      let before = lob_end(ctrl, db, store)
      (way.then)(ctrl, db)
      "\{before}; \{lob_end(ctrl, db, store)}"
    })
    told.push("\{way.name}: \{end}")
  }
  told.join("\n")
}

///|
async test "large objects: a row that stops referring to one has it deleted" {
  let other = "another text of some length"
  let ways : Array[LobWay] = [
    LobWay::written("deleted", lob_doc, t => t.delete("Doc", "d")),
    LobWay::written("replaced", lob_doc, t => {
      t.update("Doc", ["d"], { "text": Text(other) })
    }),
    LobWay::written("made null", lob_doc, t => {
      t.update("Doc", ["d"], { "text": Null })
    }),
    LobWay::written("made short", lob_doc, t => {
      t.update("Doc", ["d"], { "text": Text("short") })
    }),
    LobWay::written("compared and set", lob_doc, t => {
      ignore(
        t.storage.compare_and_set_record_in_tx(
          @kernel.Cap::mint(),
          t.tx,
          "Doc",
          "d",
          { "text": Text(other) },
          t.events,
          expected_state=Some(("key", Text("d"))),
        ),
      )
    }),
    LobWay::written(
      "of a part",
      t => {
        lob_doc(t)
        ignore(t.create("Part", "p", { "text": Text(lob_long) }))
        ignore(
          t.storage.create_relation_in_tx(
            @kernel.Cap::mint(),
            t.tx,
            "DocParts",
            "d",
            "p",
            t.events,
          ),
        )
      },
      t => t.delete("Doc", "d"),
    ),
    LobWay::written(
      "of a link, replaced",
      t => {
        lob_doc(t)
        ignore(t.create("Tag", "t", { "name": Text("t") }))
        ignore(t.link(lob_long))
      },
      t => {
        ignore(
          t.storage.update_relation_in_tx(
            @kernel.Cap::mint(),
            t.tx,
            "DocTags",
            All,
            { "text": Text(other) },
            t.events,
          ),
        )
      },
    ),
    LobWay::written(
      "of a link, deleted",
      t => {
        lob_doc(t)
        ignore(t.create("Tag", "t", { "name": Text("t") }))
        ignore(t.link(lob_long))
      },
      t => {
        ignore(
          t.storage.delete_relation_in_tx(
            @kernel.Cap::mint(),
            t.tx,
            "DocTags",
            "d",
            "t",
            t.events,
          ),
        )
      },
    ),
    LobWay::written(
      "of a link, deleted with its end",
      t => {
        lob_doc(t)
        ignore(t.create("Tag", "t", { "name": Text("t") }))
        ignore(t.link(lob_long))
      },
      t => t.delete("Tag", "t"),
    ),
    LobWay::written(
      "of one of several entities in a table",
      t => {
        ignore(t.create("Cat", "c", { "text": Text(lob_long) }))
        ignore(t.create("Dog", "d", { "text": Text(lob_long) }))
      },
      t => t.delete("Cat", "c"),
    ),
    {
      name: "of rows past the number retained",
      before: t => {
        for i in 0..<3 {
          ignore(
            t.create("Latest", "l\{i}", {
              "at": Int(i.to_int64()),
              "text": Text(lob_long),
            }),
          )
        }
      },
      then: (ctrl, _) => ignore(ctrl.maintain_entity_retention()),
    },
    {
      name: "of rows past their time",
      before: t => {
        for i in 0..<2 {
          ignore(
            t.create("Aging", "a\{i}", {
              "at": Int(i.to_int64() * 1000L),
              "text": Text(lob_long),
            }),
          )
        }
      },
      then: (ctrl, _) => ignore(ctrl.maintain_entity_retention()),
    },
    LobWay::written(
      "copied by a computation, then the copy is of nothing",
      t => {
        lob_doc(t)
        ignore(t.create("Copy", "c", { "of": Text("d") }))
      },
      t => {
        t.delete("Doc", "d")
        t.update("Copy", ["c"], { "of": Null })
      },
    ),
  ]
  inspect(
    lob_check(ways),
    content=(
      #|deleted: 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|replaced: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|made null: 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|made short: 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|compared and set: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|of a part: 2 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|of a link, replaced: 2 held, 0 left, 0 gone; 2 held, 0 left, 0 gone
      #|of a link, deleted: 2 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|of a link, deleted with its end: 2 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|of one of several entities in a table: 2 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|of rows past the number retained: 3 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|of rows past their time: 2 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|copied by a computation, then the copy is of nothing: 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: one that was written for nothing does not stay" {
  let other : Map[String, @driver.SqlValue] = {
    "key": Text("d"),
    "text": Text("another text of some length"),
  }
  let ways : Array[LobWay] = [
    LobWay::written("the row was there", lob_doc, t => {
      ignore(
        t.storage.ensure_record_by_key_in_tx(
          @kernel.Cap::mint(),
          t.tx,
          "Doc",
          ["key"],
          other,
          t.events,
        ),
      )
    }),
    LobWay::written("the row was not as expected", lob_doc, t => {
      ignore(
        t.storage.compare_and_set_record_in_tx(
          @kernel.Cap::mint(),
          t.tx,
          "Doc",
          "d",
          { "text": Text("another text of some length") },
          t.events,
          expected_state=Some(("key", Text("e"))),
        ),
      )
    }),
    LobWay::written("no row matched", lob_doc, t => {
      t.update("Doc", ["e"], { "text": Text("another text of some length") })
    }),
    LobWay::written("only for a new row", lob_doc, t => {
      ignore(
        t.storage.upsert_by_key_in_tx(
          @kernel.Cap::mint(),
          t.tx,
          "Doc",
          ["key"],
          { "key": Text("d") },
          t.events,
          insert_only_fields={ "text": Text("another text of some length") },
        ),
      )
    }),
    LobWay::written("in the row that was there", lob_doc, t => {
      ignore(
        t.storage.upsert_by_key_in_tx(
          @kernel.Cap::mint(),
          t.tx,
          "Doc",
          ["key"],
          other,
          t.events,
        ),
      )
    }),
    {
      name: "the transaction was taken back",
      before: lob_doc,
      then: (ctrl, db) => {
        lob_write(ctrl, db, t => {
          ignore(
            t.create("Doc", "e", {
              "key": Text("e"),
              "text": Text("a text nobody is to have"),
            }),
          )
          fail("taken back")
        }) catch {
          _ => ()
        }
      },
    },
  ]
  inspect(
    lob_check(ways),
    content=(
      #|the row was there: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|the row was not as expected: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|no row matched: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|only for a new row: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|in the row that was there: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|the transaction was taken back: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
    ),
  )
}

///|
/// The field of the row `id` as it is in the table.
async fn lob_stored(
  t : LobTx,
  entity : String,
  id : String,
  field : String,
) -> @driver.SqlValue {
  t.storage
  .find_one_in_tx(t.tx, entity, Eq("id", Text(id)))
  .unwrap()
  .get(field)
  .unwrap()
}

///|
async test "large objects: one that several rows refer to stays until the last of them" {
  let values : Array[(String, @driver.SqlValue)] = [
    ("text", Text(lob_long)),
    ("raw", Bytes(b"\xff\x00 more than eight bytes")),
    ("body", Text("{\"text\":\"more than eight bytes\"}")),
  ]
  let told : Array[String] = []
  for value in values {
    let (field, content) = value
    let end = rcl_on_both("lob_several_\{field}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      let seen : Array[String] = []
      let then = async fn(write : async (LobTx) -> Unit) {
        lob_write(ctrl, db, write)
        seen.push(lob_end(ctrl, db, store))
      }
      // By one statement
      then(t => {
        for id in ["a", "b"] {
          ignore(t.create("Doc", id, { "key": Text(id) }))
        }
        t.update("Doc", ["a", "b"], Map([(field, content)]))
      })
      then(t => t.delete("Doc", "a"))
      // By what stands for it in another row
      then(t => {
        let kept = lob_stored(t, "Doc", "b", field)
        ignore(
          t.create(
            "Doc",
            "c",
            Map([("key", @driver.SqlValue::Text("c")), (field, kept)]),
          ),
        )
      })
      then(t => t.delete("Doc", "b"))
      then(t => t.delete("Doc", "c"))
      seen.join("; ")
    })
    told.push("\{field}: \{end}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|text: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|raw: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
      #|body: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone; 0 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: a copy keeps it, in whatever kind of table the copy is" {
  let copies : Array[(String, async (LobTx, @driver.SqlValue) -> Unit)] = [
    (
      "another entity",
      (t, kept) => ignore(t.create("Part", "p", { "text": kept })),
    ),
    (
      "one of several entities in a table",
      (t, kept) => ignore(t.create("Dog", "g", { "text": kept })),
    ),
    (
      "a link",
      (t, kept) => {
        ignore(t.create("Tag", "t", { "name": Text("t") }))
        ignore(t.create("Doc", "e", { "key": Text("e") }))
        ignore(
          t.storage.create_relation_in_tx(
            @kernel.Cap::mint(),
            t.tx,
            "DocTags",
            "e",
            "t",
            t.events,
            properties={ "text": kept },
          ),
        )
      },
    ),
    (
      "a computation",
      (t, _) => ignore(t.create("Copy", "c", { "of": Text("d") })),
    ),
  ]
  let told : Array[String] = []
  for i, copy in copies {
    let (name, write) = copy
    let end = rcl_on_both("lob_copy_\{i}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      let before = lob_end(ctrl, db, store)
      lob_write(ctrl, db, t => write(t, lob_stored(t, "Doc", "d", "text")))
      // The computation would let go of it too.
      @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
        LobTx::{ storage: ctrl.storage(@kernel.Cap::mint()), tx, events: [], }.delete(
          "Doc", "d",
        )
      })
      "\{before}; \{lob_end(ctrl, db, store)}"
    })
    told.push("\{name}: \{end}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|another entity: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|one of several entities in a table: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|a link: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
      #|a computation: 1 held, 0 left, 0 gone; 1 held, 0 left, 0 gone
    ),
  )
}

///|
/// `Send` with a large `text` about the person `p`, a `Letter` about them, and one about another
/// person that says the same.
async fn lob_send(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
) -> Unit {
  lob_write(ctrl, db, t => {
    ignore(t.create("Person", "p", { "name": Text("p") }))
    ignore(
      t.create("Letter", "l", { "about": Text("p"), "text": Text(lob_long) }),
    )
    ignore(
      t.create("Letter", "m", { "about": Text("q"), "text": Text(lob_long) }),
    )
  })
  ignore(
    ctrl.dispatch(
      "Send",
      @runtime.InteractionContext::new(payload={
        "about": Text("p"),
        "text": Text(lob_long),
      }),
    ),
  )
}

///|
async test "large objects: an erasure has them deleted, at once or when the store is there again" {
  let told : Array[String] = []
  for
    mode in ([Erase, Pseudonymize("someone")] : Array[@runtime.PiiErasureMode]) {
    for away in [false, true] {
      let end = rcl_on_both("lob_erase_\{told.length()}", async fn(db) {
        let store = LobStore::new()
        let ctrl = lob_app(lob_schema(), db, store)
        ctrl.setup()
        lob_send(ctrl, db)
        let before = lob_end(ctrl, db, store)
        store.away = away
        ignore(ctrl.erase_subject("Person", "p", mode))
        let after = store.kept.length()
        store.away = false
        // Of another process
        let ctrl = lob_app(lob_schema(), db, store)
        "\{before}; \{after} in the store; \{lob_end(ctrl, db, store)}"
      })
      let there = if away { "away" } else { "there" }
      told.push(
        "\{if mode is Erase { "erased" } else { "renamed" }}, \{there}: \{end}",
      )
    }
  }
  inspect(
    told.join("\n"),
    content=(
      #|erased, there: 3 held, 0 left, 0 gone; 1 in the store; 1 held, 0 left, 0 gone
      #|erased, away: 3 held, 0 left, 0 gone; 3 in the store; 1 held, 0 left, 0 gone
      #|renamed, there: 3 held, 0 left, 0 gone; 1 in the store; 1 held, 0 left, 0 gone
      #|renamed, away: 3 held, 0 left, 0 gone; 3 in the store; 1 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: a write does not need the store" {
  inspect(
    rcl_on_both("lob_write_away", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      store.away = true
      lob_send(ctrl, db)
      // It can be read, by another process too, before the store has it.
      let ctrl = lob_app(lob_schema(), db, store)
      let letter = ctrl.find_records("Letter")[0].get("text")
      let read = if letter is Some(Text(text)) &&
        @storage.ExternalBlobDescriptor::parse(text) is Some(descriptor) {
        @storage.utf8_decode_bytes(ctrl.read_external_blob(descriptor))
      } else {
        None
      }
      store.away = false
      "\{store.kept.length()} in the store, read \{@debug.to_string(read)}; \{lob_end(ctrl, db, store)}"
    }),
    content="0 in the store, read Some(\"more than eight bytes\"); 3 held, 0 left, 0 gone",
  )
}

///|
async test "large objects: nothing goes wrong between a try and what is written during it" {
  let told : Array[String] = []
  let told_of = async fn(
    name : String,
    during : async (@runtime.Controller, &@driver.DatabaseDriver, LobStore) -> String,
  ) {
    let end = rcl_on_both("lob_race_\{told.length()}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      let during = during(ctrl, db, store)
      "\{during}; \{lob_end(ctrl, db, store)}"
    })
    told.push("\{name}: \{end}")
  }
  let nothing : async () -> Unit = () => ()
  told_of("deleted while it is given to the store", (ctrl, db, store) => {
    lob_write(ctrl, db, lob_doc)
    store.on_put = () => {
      store.on_put = nothing
      lob_write(ctrl, db, t => t.delete("Doc", "d"))
      // The other try is of a time when this one is taken for dead.
      ignore(ctrl.maintain_external_blobs(now_ms=Some(1_000_000L)))
    }
    ignore(ctrl.maintain_external_blobs())
    "\{store.kept.length()} in the store"
  })
  told_of("given twice", (ctrl, db, store) => {
    lob_write(ctrl, db, lob_doc)
    store.on_put = () => {
      store.on_put = nothing
      ignore(ctrl.maintain_external_blobs(now_ms=Some(1_000_000L)))
    }
    ignore(ctrl.maintain_external_blobs())
    "\{store.kept.length()} in the store"
  })
  told_of("copied while it is deleted from the store", (ctrl, db, store) => {
    lob_write(ctrl, db, lob_doc)
    ignore(ctrl.maintain_external_blobs())
    let kept = lob_write(ctrl, db, t => lob_stored(t, "Doc", "d", "text"))
    lob_write(ctrl, db, t => t.delete("Doc", "d"))
    let mut copied = "not deleted"
    store.on_delete = () => {
      copied = try {
        lob_write(ctrl, db, t => {
          ignore(t.create("Doc", "e", { "key": Text("e"), "text": kept }))
        })
        "copied"
      } catch {
        _ => "refused"
      }
    }
    ignore(ctrl.maintain_external_blobs(now_ms=Some(1_000_000L)))
    copied
  })
  told_of("copied after it was deleted", (ctrl, db, store) => {
    lob_write(ctrl, db, lob_doc)
    let kept = lob_write(ctrl, db, t => lob_stored(t, "Doc", "d", "text"))
    lob_write(ctrl, db, t => t.delete("Doc", "d"))
    ignore(lob_end(ctrl, db, store))
    try {
      lob_write(ctrl, db, t => {
        ignore(t.create("Doc", "e", { "key": Text("e"), "text": kept }))
      })
      "copied"
    } catch {
      _ => "refused"
    }
  })
  inspect(
    told.join("\n"),
    content=(
      #|deleted while it is given to the store: 0 in the store; 0 held, 0 left, 0 gone
      #|given twice: 1 in the store; 1 held, 0 left, 0 gone
      #|copied while it is deleted from the store: refused; 0 held, 0 left, 0 gone
      #|copied after it was deleted: refused; 0 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: a field that is not declared for it refers to none" {
  let write = async fn(
    field : String,
    of : (String) -> @driver.SqlValue,
  ) -> String {
    rcl_on_both("lob_undeclared_\{field}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      let written = try {
        lob_write(ctrl, db, t => {
          guard lob_stored(t, "Doc", "d", "text") is Text(kept) else {
            fail("no text")
          }
          t.update("Doc", ["d"], Map([(field, of(kept))]))
        })
        "written"
      } catch {
        _ => "refused"
      }
      "\{written}; \{lob_end(ctrl, db, store)}"
    })
  }
  inspect(
    [
      write("plain", kept => Text(kept)),
      write("plain_json", kept => Text("{\"in\":[\{kept}]}")),
    ].join("\n"),
    content=(
      #|refused; 1 held, 0 left, 0 gone
      #|refused; 1 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: an entry of the outbox keeps it until it is done" {
  inspect(
    rcl_on_both("lob_outbox", async fn(db) {
      let store = LobStore::new()
      let schema = lob_schema()
      let ctrl = lob_app(schema, db, store)
      let engine = @axiom.OutboxEngine::new(
        schema,
        clock=@runtime.ManualClock::new(initial_ms=1000L),
      )
      engine.attach(ctrl)
      ctrl.setup()
      let seen : Array[String] = []
      let round = async fn(what : String) {
        ignore(lob_end(ctrl, db, store))
        seen.push("\{what}: \{store.kept.length()}")
      }
      lob_write(ctrl, db, t => lob_doc(t))
      round("written")
      lob_write(ctrl, db, t => t.delete("Doc", "d"))
      round("deleted")
      for entry in engine.claim_outbox_batch(db, "w", now_ms=Some(2000L)) {
        round("claimed")
        ignore(engine.ack_outbox(db, entry.id, "w", now_ms=Some(2000L)))
      }
      round("done")
      seen.join(", ")
    }),
    content="written: 1, deleted: 1, claimed: 1, claimed: 1, done: 0",
  )
}

///|
priv struct LobSink {
  told : Array[String]
}

///|
impl @runtime.TelemetrySink for LobSink with fn emit(self, event) {
  self.told.push(event.payload_json)
}

///|
async test "large objects: what is told to the telemetry is not kept" {
  inspect(
    rcl_on_both("lob_telemetry", async fn(db) {
      let store = LobStore::new()
      let sink : LobSink = { told: [], }
      let ctrl = lob_app(lob_schema(), db, store, sink~)
      ctrl.setup()
      ignore(
        ctrl.dispatch(
          "Say",
          @runtime.InteractionContext::new(payload={ "text": Text(lob_long) }),
        ),
      )
      let told = sink.told.map(text => text.contains(lob_long))
      "\{@debug.to_string(told)}; \{lob_end(ctrl, db, store)}"
    }),
    content="[false]; 0 held, 0 left, 0 gone",
  )
}

///|
/// What a callback copies is not known to the compiler.
async test "large objects: a computation copies a reference only into a field that is declared for it" {
  let run = async fn(field : String) -> String {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "lob_copied",
        entities=[
          @core.Entity::new("Src", properties=[lob_away("text")]),
          @core.Entity::new("Made", properties=[
            lob_away("kept"),
            @core.Property::string("plain", nullable=true),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=Entity("Made"),
            spec=Transform(
              @core.TransformSpec::new(
                track=DataTrack(record_name="Src", attribute_query=["text"]),
                callback_name="copy",
              ),
            ),
          ),
        ],
      ),
    ])
    let callbacks = rcl_callbacks()
    callbacks.register_transform_data("copy", (_ctx, row) => {
      [EntityRow(Map([(field, row.get("text").unwrap_or(Null))]))]
    })
    rcl_on_both("lob_copied_\{field}", async fn(db) {
      let store = LobStore::new()
      let ctrl = @runtime.Controller::new(
        schema,
        db,
        clock=@runtime.ManualClock::new(initial_ms=1000L),
        blob_store=Some(store),
        registry=@computations.builtin_computation_registry(
          schema,
          callbacks=Some(callbacks),
        ),
      )
      ctrl.setup()
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let written = try {
        ignore(writer.create_fact("Src", { "text": Text(lob_long) }))
        "written"
      } catch {
        err =>
          if @debug.to_string(err).contains("is not declared ExternalBlobRef") {
            "refused"
          } else {
            "another error: \{@debug.to_string(err)}"
          }
      }
      let rows = ctrl.storage(@kernel.Cap::mint()).count(db, "Made")
      "\{written}; \{rows} made; \{lob_end(ctrl, db, store, tables=["Src", "Made"])}"
    })
  }
  inspect(
    [run("kept"), run("plain")].join("\n"),
    content=(
      #|written; 1 made; 1 held, 0 left, 0 gone
      #|refused; 0 made; 0 held, 0 left, 0 gone
    ),
  )
}
