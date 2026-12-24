// What stands for a large object is JSON, which can be written in many ways. Whoever reads a value
// that is stored finds the content it stands for, however it was written; or the value is refused.
// What is used here is in `large_objects_test.mbt`.

///|
fn low_schema() -> @core.Schema raise Error {
  let mode = (bytes : Int32) => {
    @core.StorageMode::ExternalBlobRef(max_inline_bytes=bytes)
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "low",
      entities=[
        @core.Entity::new("Src", properties=[lob_away("text")]),
        @core.Entity::new("Dst", properties=[
          lob_away("text"),
          @core.Property::string(
            "wide",
            nullable=true,
            storage_mode=mode(100000),
          ),
          @core.Property::bytes("raw", nullable=true, storage_mode=mode(100000)),
          @core.Property::json("body", nullable=true, storage_mode=mode(100000)),
          @core.Property::string("plain", nullable=true),
          @core.Property::json("plain_json", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Send",
          action=@core.Action::new("Send", kind=Custom("Send")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("plain", Scalar(String), required=false),
              @core.PayloadItem::new(
                "text",
                Scalar(String),
                required=false,
                storage_mode=mode(100000),
              ),
            ]),
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="dst", topic="dst", source_record="Dst"),
      ],
    ),
  ])
}

///|
/// `text` with every "/" as `slash`.
fn low_slashes(text : String, slash : String) -> String {
  text.replace_all(old="/", new=slash)
}

///|
/// Writes `value`, which refers to the contents of the rows `a` and `b` of `Src`, into `field` of a
/// row, or into a payload; has both rows deleted, and says what became of it: that it was refused,
/// or whether what it refers to can be read.
async fn low_try(
  db : &@driver.DatabaseDriver,
  field : String,
  value : (String, String) -> String,
) -> String raise Error {
  let store = LobStore::new()
  let ctrl = lob_app(low_schema(), db, store)
  @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
  ctrl.setup()
  for id in ["a", "b"] {
    lob_write(ctrl, db, t => {
      ignore(t.create("Src", id, { "text": Text(lob_long + id) }))
    })
  }
  let of = async fn(id) {
    match lob_write(ctrl, db, t => lob_stored(t, "Src", id, "text")) {
      Text(text) => text
      _ => fail("no text")
    }
  }
  let value = value(of("a"), of("b"))
  try low_write(ctrl, db, field, value) catch {
    err =>
      return if @debug.to_string(err).contains("InvalidRecord") {
        "refused"
      } else {
        @debug.to_string(err)
      }
  } noraise {
    _ => ()
  }
  lob_write(ctrl, db, t => {
    t.delete("Src", "a")
    t.delete("Src", "b")
  })
  lob_rounds(ctrl, store)
  let lost = low_lost(db, store)
  if lost.is_empty() {
    "read"
  } else {
    "\{lost.length()} lost"
  }
}

///|
async fn low_write(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  field : String,
  value : String,
  id~ : String = "d",
) -> Unit {
  if field.strip_prefix("payload ") is Some(item) {
    ignore(
      ctrl.dispatch(
        "Send",
        @runtime.InteractionContext::new(
          payload=Map([(item.to_owned(), Text(value))]),
        ),
      ),
    )
    return
  }
  let value = if field == "raw" {
    @driver.SqlValue::Bytes(@storage.utf8_encode_string(value))
  } else {
    Text(value)
  }
  lob_write(ctrl, db, t => ignore(t.create("Dst", id, Map([(field, value)]))))
}

///|
/// The contents that whoever reads the rows, the payloads and what is in the outbox finds a
/// reference to, and the store does not have. It reads as an application does: JSON, the JSON texts
/// in it, and bytes written as numbers.
async fn low_lost(
  db : &@driver.DatabaseDriver,
  store : LobStore,
) -> Array[String] {
  let found : Array[String] = []
  for table in ["Dst", "_InteractionEvent_", "_Outbox_"] {
    for row in db.query("SELECT * FROM \"\{table}\"", []) {
      for value in row.values {
        match value {
          Text(text) => low_read(text, found)
          Bytes(bytes) =>
            low_read(@storage.utf8_decode_bytes(bytes).unwrap_or(""), found)
          _ => ()
        }
      }
    }
  }
  found.filter(uri => !store.kept.contains(uri))
}

///|
fn low_read(text : String, found : Array[String]) -> Unit {
  let json = @json.parse(text) catch {
    _ => {
      // Words around it
      if text.find("{") is Some(at) && at > 0 {
        low_read(text[at:].to_owned(), found)
      }
      return
    }
  }
  low_walk(json, found)
}

///|
fn low_walk(json : Json, found : Array[String]) -> Unit {
  match json {
    String(text) =>
      if text.has_prefix("axiom-blob://") {
        if !found.contains(text) {
          found.push(text)
        }
      } else if text.contains("{") {
        low_read(text, found)
      }
    Array([Number(_), ..] as numbers) => {
      let bytes = numbers.map(number => {
        if number is Number(n, ..) {
          n.to_int().to_byte()
        } else {
          b' '
        }
      })
      low_read(
        @storage.utf8_decode_bytes(Bytes::from_array(bytes)).unwrap_or(""),
        found,
      )
    }
    Array(items) =>
      for item in items {
        low_walk(item, found)
      }
    Object(fields) =>
      for _, item in fields {
        low_walk(item, found)
      }
    _ => ()
  }
}

///|
async test "written otherwise: a reference is found before its content is deleted, or refused" {
  let string = (text : String) => Json::string(text).stringify()
  let ways : Array[(String, (String, String) -> String)] = [
    ("as it was read", (a, _) => a),
    (
      "with spaces",
      (a, _) => {
        " " +
        a
        .replace_all(old=":", new=" : ")
        .replace(old="axiom-blob : ", new="axiom-blob:")
      },
    ),
    ("\\/", (a, _) => low_slashes(a, "\\/")),
    ("\\u002f", (a, _) => low_slashes(a, "\\u002f")),
    (
      "\\u002F and a letter",
      (a, _) => {
        low_slashes(a, "\\u002F").replace(
          old="axiom-blob",
          new="\\u0061xiom-blob",
        )
      },
    ),
    (
      "the uri twice",
      (a, b) => {
        let uri = lob_uris(b)[0]
        a.replace(old="{", new="{\"uri\":\"\{uri}\",")
      },
    ),
    ("two in an object", (a, b) => "{\"a\":\{a},\"b\":\{b}}"),
    ("in a list, \\/", (a, _) => "[\{low_slashes(a, "\\/")}]"),
    ("a JSON text in it", (a, _) => "{\"a\":\{string(a)}}"),
    (
      "a JSON text in it, \\/",
      (a, _) => "{\"a\":\{string(low_slashes(a, "\\/"))}}",
    ),
    (
      "two JSON texts deep, \\u002f",
      (a, _) => "[\{string("[\{string(low_slashes(a, "\\u002f"))}]")}]",
    ),
    ("words before it", (a, _) => "see \{a}"),
  ]
  let told : Array[String] = []
  for i, way in ways {
    let (name, value) = way
    let ends : Array[String] = []
    for
      field in [
        "text", "wide", "raw", "body", "plain", "payload text", "payload plain",
      ] {
      let end = rcl_on_both("low_\{i}_\{ends.length()}", db => {
        low_try(db, field, value)
      })
      ends.push("\{field} \{end}")
    }
    told.push("\{name}: \{ends.join(", ")}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|as it was read: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|with spaces: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|\/: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|\u002f: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|\u002F and a letter: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|the uri twice: text read, wide read, raw read, body read, plain refused, payload text read, payload plain refused
      #|two in an object: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
      #|in a list, \/: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
      #|a JSON text in it: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
      #|a JSON text in it, \/: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
      #|two JSON texts deep, \u002f: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
      #|words before it: text refused, wide refused, raw refused, body refused, plain refused, payload text refused, payload plain refused
    ),
  )
}

///|
/// Numbers that are the same in every run.
priv struct LowChance {
  mut last : UInt32
}

///|
fn LowChance::below(self : LowChance, limit : Int32) -> Int32 {
  self.last = self.last * 1664525U + 1013904223U
  ((self.last >> 8) % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// `text`, the JSON of something, with some of the characters in its strings as escapes.
fn LowChance::spelled(self : LowChance, text : String) -> String {
  let out = StringBuilder()
  let often = [2, 10, 1000][self.below(3)]
  for c in text {
    match c {
      '/' => out.write_string(["/", "\\/", "\\u002f", "\\u002F"][self.below(4)])
      'a'..<='z' if self.below(often) == 0 && !"truefalsn".contains_char(c) => {
        let hex = c.to_int().to_string(radix=16)
        out.write_string("\\u00\{hex}")
      }
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn LowChance::value(
  self : LowChance,
  a : String,
  b : String,
  depth : Int32,
) -> String {
  if depth == 0 {
    return self.spelled(if self.below(2) == 0 { a } else { b })
  }
  let inner = self.value(a, b, depth - 1)
  match self.below(5) {
    0 => "[\{inner}, \{self.value(a, b, 0)}]"
    1 => "{\"in\": \{inner}}"
    2 => "{\"in\": \{Json::string(inner).stringify()}}"
    3 => Json::string(inner).stringify()
    _ => "note: \{inner}"
  }
}

///|
/// As above, with values made by chance. Whatever is stored of them can be read after the rows they
/// were read from are gone.
async test "written otherwise: whatever is stored can be read, 240 values made by chance" {
  let end = rcl_on_both("low_chance", async fn(db) {
    let store = LobStore::new()
    let ctrl = lob_app(low_schema(), db, store)
    @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
    ctrl.setup()
    let chance = LowChance::{ last: 20261225U, }
    let fields = [
      "text", "wide", "raw", "body", "plain", "plain_json", "payload text", "payload plain",
    ]
    let mut kept = 0
    let mut refused = 0
    for i in 0..<240 {
      let text = async fn(id : String) {
        lob_write(ctrl, db, t => {
          ignore(t.create("Src", id, { "text": Text(lob_long + id) }))
        })
        match lob_write(ctrl, db, t => lob_stored(t, "Src", id, "text")) {
          Text(text) => text
          _ => fail("no text")
        }
      }
      let a = text("a\{i}")
      let b = text("b\{i}")
      let value = chance.value(a, b, [0, 0, 1, 2, 3][chance.below(5)])
      try
        low_write(
          ctrl,
          db,
          fields[chance.below(fields.length())],
          value,
          id="d\{i}",
        )
      catch {
        _ => refused += 1
      } noraise {
        _ => kept += 1
      }
      lob_write(ctrl, db, t => {
        t.delete("Src", "a\{i}")
        t.delete("Src", "b\{i}")
      })
    }
    for _ in 0..<8 {
      lob_rounds(ctrl, store)
    }
    let lost = low_lost(db, store)
    let left = store.kept.length() <= kept
    "some kept: \{kept > 20}, some refused: \{refused > 20}, lost: \{lost.length()}, no others left: \{left}"
  })
  inspect(
    end,
    content="some kept: true, some refused: true, lost: 0, no others left: true",
  )
}

///|
/// What a queue tells of a column of bytes is a list of numbers. A reference in it is a text there.
async test "written otherwise: an entry of the outbox keeps what a column of bytes refers to" {
  let end = rcl_on_both("low_bytes", async fn(db) {
    let store = LobStore::new()
    let ctrl = lob_app(low_schema(), db, store)
    @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
    ctrl.setup()
    lob_write(ctrl, db, t => {
      ignore(t.create("Src", "a", { "text": Text(lob_long) }))
    })
    let text = lob_text(ctrl, db, "Src", "a")
    low_write(ctrl, db, "raw", text)
    lob_write(ctrl, db, t => {
      t.delete("Src", "a")
      t.delete("Dst", "d")
    })
    lob_rounds(ctrl, store)
    let while_queued = "\{store.kept.length()} kept, \{low_lost(db, store).length()} lost"
    ignore(db.execute("UPDATE \"_Outbox_\" SET \"status\" = 'acked'", []))
    lob_rounds(ctrl, store)
    "\{while_queued}; acknowledged: \{store.kept.length()} kept"
  })
  inspect(end, content="1 kept, 0 lost; acknowledged: 0 kept")
}
