// The contents that an earlier version has kept: their URIs are made of the content, so that rows with
// the same content have the same one, and `_ExternalBlob_` does not have them. They are read as
// before, and never deleted.
// What is used here is in `large_objects_test.mbt`.

///|
/// Gives the store `content` as an earlier version did. Returns its URI and what a row has of it.
fn LobStore::keep_as_before(
  self : LobStore,
  content : String,
) -> (String, String) {
  let content = @storage.utf8_encode_string(content)
  let sha256 = @storage.sha256_bytes_hex(content)
  let uri = "axiom-blob://sha256/\{sha256}"
  self.kept[uri] = content
  let kept = @storage.ExternalBlobDescriptor::new(
    uri~,
    sha256~,
    byte_length=content.length(),
  )
  (uri, kept.to_json_string())
}

///|
async test "an earlier version: a row is written back as it was read" {
  inspect(
    rcl_on_both("lob_earlier_back", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      let (uri, old) = store.keep_as_before(lob_long)
      let (_, other) = store.keep_as_before("another text of some length")
      lob_write(ctrl, db, t => {
        ignore(t.create("Doc", "d", { "key": Text("d") }))
      })
      let bytes = @storage.utf8_encode_string(old)
      ignore(db.execute("UPDATE \"Doc\" SET \"text\" = '\{old}'", []))
      ignore(db.execute("UPDATE \"Doc\" SET \"body\" = '\{old}'", []))
      ignore(
        db.execute(
          "UPDATE \"Doc\" SET \"raw\" = \{db.dialect().placeholder(1)}",
          [Bytes(bytes)],
        ),
      )
      let told : Array[String] = []
      let write = async fn(what : String, put : async (LobTx) -> Unit) {
        let end = try {
          lob_write(ctrl, db, put)
          "written"
        } catch {
          @storage.StorageError::InvalidRecord(_) => "refused"
          err => err.to_string()
        }
        told.push("\{what}: \{end}")
      }
      for field in ["text", "raw", "body"] {
        write("\{field}, as it was read", t => {
          let read = lob_stored(t, "Doc", "d", field)
          t.update("Doc", ["d"], Map([(field, read), ("plain", Text("x"))]))
        })
      }
      write("another content", t => {
        t.update("Doc", ["d"], { "text": Text(other) })
      })
      let (_, same) = store.keep_as_before("a third text of some length")
      write("another digest at the same address", t => {
        guard @json.parse(old) is Object(fields) &&
          @json.parse(same) is { "sha256": digest, .. } else {
          fail("no descriptor")
        }
        let fields = fields.copy()
        fields["sha256"] = digest
        t.update("Doc", ["d"], {
          "text": Text(Json::object(fields).stringify()),
        })
      })
      write("in another column", t => {
        ignore(t.create("Part", "p", { "text": Text(old) }))
      })
      lob_write(ctrl, db, t => {
        for field in ["text", "raw", "body"] {
          guard lob_stored(t, "Doc", "d", field) is (Text(_) | Bytes(_)) else {
            fail("\{field} is empty")
          }
        }
      })
      ignore(lob_end(ctrl, db, store))
      told.push("in the store: \{store.kept.contains(uri)}")
      told.join("\n")
    }),
    content=(
      #|text, as it was read: written
      #|raw, as it was read: written
      #|body, as it was read: written
      #|another content: refused
      #|another digest at the same address: refused
      #|in another column: refused
      #|in the store: true
    ),
  )
}

///|
async test "an earlier version: an erasure tells of what it leaves in the store" {
  inspect(
    rcl_on_both("lob_earlier_erased", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      let (uri, old) = store.keep_as_before(lob_long)
      lob_write(ctrl, db, t => {
        ignore(t.create("Letter", "l", { "about": Text("p") }))
        ignore(t.create("Letter", "same", { "about": Text("p") }))
        ignore(
          t.create("Letter", "m", {
            "about": Text("p"),
            "text": Text("one that is kept by this version"),
          }),
        )
      })
      ignore(
        db.execute(
          "UPDATE \"Letter\" SET \"text\" = '\{old}' WHERE \"id\" IN ('l', 'same')",
          [],
        ),
      )
      let report = ctrl.erase_subject("Person", "p", Erase)
      let told = report.post_commit_failures.map(failure => {
        failure.message.replace(old=uri, new="URI")
      })
      "\{report.external_blobs_left} left, \{store.kept.length()} in the store: \{told.join("; ")}"
    }),
    content="1 left, 1 in the store: 'URI' was not deleted from the external store: an earlier version has kept it, and the framework does not know who else refers to it. Delete it there yourself",
  )
}
