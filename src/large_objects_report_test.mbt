// What is left to do on the contents outside the database is told to those who can see to it.

///|
async test "large objects: a worker and an erasure tell what the store has not done" {
  inspect(
    rcl_on_both("lob_report", async fn(db) {
      let store = LobStore::new()
      let (ctrl, outbox) = lob_with_queues(db, store)
      let worker = @async_computations.ManagedWorker::new(
        ctrl,
        outbox=Some(outbox),
      )
      worker.ignore_topic("docs")
      worker.ignore_topic("parts")
      ctrl.setup()
      let told : Array[String] = []
      let round = async fn(what : String) {
        store.now += 10_000_000L
        let report = worker.tick_once(now_ms=Some(store.now))
        let blobs = report.external_blobs
        let failed = blobs.errors.map(one => {
          ", \{if one.deleting { "delete" } else { "give" }}: \{one.message}"
        })
        told.push(
          "\{what}: \{blobs.uploaded} given, \{blobs.deleted} deleted, \{blobs.left} left\{failed.join("")}\{report.external_blob_errors.join("")}",
        )
      }
      store.away = true
      lob_write(ctrl, db, t => {
        ignore(
          t.create("Letter", "l", { "about": Text("p"), "text": Text(lob_long) }),
        )
      })
      round("away")
      store.away = false
      round("there")
      store.away = true
      let report = ctrl.erase_subject("Person", "p", Erase)
      told.push("erased: \{report.external_blobs_left} left")
      round("away")
      store.away = false
      round("there")
      told.join("\n")
    }),
    content=(
      #|away: 0 given, 0 deleted, 1 left, give: InvalidRecord: the store is away
      #|there: 1 given, 0 deleted, 0 left
      #|erased: 1 left
      #|away: 0 given, 0 deleted, 1 left, delete: InvalidRecord: the store is away
      #|there: 0 given, 1 deleted, 0 left
    ),
  )
}

///|
/// A store that says what it was given when it refuses it.
priv struct LobTalking {}

///|
impl @storage.ExternalBlobStore for LobTalking with fn put(_, _uri, content) {
  let text = @storage.utf8_decode_bytes(content).unwrap()
  raise @storage.StorageError::Unsupported("403 for '\{text}'")
}

///|
impl @storage.ExternalBlobStore for LobTalking with fn get(_, _uri) {
  None
}

///|
impl @storage.ExternalBlobStore for LobTalking with fn delete(_, _uri) {
  false
}

///|
async test "large objects: what the store says is told without the content" {
  inspect(
    rcl_on_both("lob_talking", async fn(db) {
      let ctrl = @computations.new_controller(
        lob_schema(),
        db,
        clock=@runtime.ManualClock::new(initial_ms=1000L),
        blob_store=Some(LobTalking::{ }),
      )
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      let report = ctrl.maintain_external_blobs(now_ms=Some(10_000_000L))
      report.errors.map(error => error.message).join(", ")
    }),
    content="Unsupported: 403 for '[REDACTED]'",
  )
}

///|
/// Why nothing is deleted is among the errors of the round of a worker, once for each queue, until
/// the queue is noted.
async test "large objects: a worker tells which queue is not known" {
  inspect(
    rcl_on_both("lob_report_queue", async fn(db) {
      let store = LobStore::new()
      let (ctrl, outbox) = lob_with_queues(db, store)
      let worker = @async_computations.ManagedWorker::new(
        ctrl,
        outbox=Some(outbox),
      )
      worker.ignore_topic("docs")
      worker.ignore_topic("parts")
      ctrl.setup()
      lob_write(ctrl, db, t => {
        ignore(
          t.create("Letter", "l", { "about": Text("p"), "text": Text(lob_long) }),
        )
      })
      ignore(
        db.execute(
          "DELETE FROM \"_ExternalBlobPlace_\" WHERE \"table_name\" = '_Outbox_'",
          [],
        ),
      )
      lob_write(ctrl, db, t => t.delete("Letter", "l"))
      let told : Array[String] = []
      let rounds = async fn(what : String) {
        let mut errors : Array[String] = []
        for _ in 0..<3 {
          store.now += 10_000_000L
          errors = worker.tick_once(now_ms=Some(store.now)).external_blob_errors
        }
        let of_queue = errors.filter(error => {
          error.contains("the queue in the table '_Outbox_'")
        })
        told.push(
          "\{what}: \{store.kept.length()} in the store, \{errors.length()} told, \{of_queue.length()} of the queue",
        )
      }
      rounds("not noted")
      for
        sql in @axiom.outbox_setup_statements(
          @storage.SchemaDialect::from_dialect(db.dialect()),
        ) {
        ignore(db.execute(sql, []))
      }
      rounds("noted")
      told.join("\n")
    }),
    content=(
      #|not noted: 1 in the store, 1 told, 1 of the queue
      #|noted: 0 in the store, 0 told, 0 of the queue
    ),
  )
}
