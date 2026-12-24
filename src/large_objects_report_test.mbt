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
      #|away: 0 given, 0 deleted, 1 left, give: fluxionlab/axiom/storage.StorageError.InvalidRecord
      #|there: 1 given, 0 deleted, 0 left
      #|erased: 1 left
      #|away: 0 given, 0 deleted, 1 left, delete: fluxionlab/axiom/storage.StorageError.InvalidRecord
      #|there: 0 given, 1 deleted, 0 left
    ),
  )
}
