// Large objects that a queue refers to, and work on them that is broken off, or that others do at the
// same time. What is used here is in `large_objects_test.mbt`.

///|
/// `lob_app` with the queues of the schema.
fn lob_with_queues(
  db : &@driver.DatabaseDriver,
  store : LobStore,
) -> (@runtime.Controller, @axiom.OutboxEngine) raise Error {
  let schema = lob_schema()
  let ctrl = lob_app(schema, db, store)
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let outbox = @axiom.OutboxEngine::new(schema, clock~)
  outbox.attach(ctrl)
  @axiom.ScheduledTriggerEngine::new(schema, clock~).attach(ctrl)
  (ctrl, outbox)
}

///|
/// A letter about `p`, and a part, which is about nobody, that refers to the same content. Both queues
/// have an entry of the part.
async fn lob_letter(t : LobTx) -> Unit {
  ignore(
    t.create("Letter", "l", { "about": Text("p"), "text": Text(lob_long) }),
  )
  ignore(
    t.create("Part", "a", {
      "text": lob_stored(t, "Letter", "l", "text"),
      "due_at": Int(9_000_000_000_000L),
    }),
  )
}

///|
/// Deletes the part, and then deletes or erases the letter.
async fn lob_let_go(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  store : LobStore,
  erased : Bool,
) -> Unit {
  lob_write(ctrl, db, t => t.delete("Part", "a"))
  ignore(lob_end(ctrl, db, store))
  if erased {
    ignore(ctrl.erase_subject("Person", "p", Erase))
  } else {
    lob_write(ctrl, db, t => t.delete("Letter", "l"))
    ignore(lob_end(ctrl, db, store))
  }
}

///|
/// What stands for a content in `text`, read: the content, or in one word why not.
async fn lob_read(ctrl : @runtime.Controller, text : String) -> String {
  guard @storage.ExternalBlobDescriptor::parse(text) is Some(descriptor) else {
    fail("no content is referred to")
  }
  try ctrl.read_external_blob(descriptor) catch {
    NotFound(..) => "not found"
    err => @debug.to_string(err)
  } noraise {
    bytes =>
      if bytes == @storage.utf8_encode_string(lob_long) {
        "read"
      } else {
        "wrong"
      }
  }
}

///|
async fn lob_text(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  entity : String,
  id : String,
) -> String {
  guard lob_write(ctrl, db, t => lob_stored(t, entity, id, "text"))
    is Text(text) else {
    fail("no text")
  }
  text
}

///|
/// An entry that may still be worked on keeps what it refers to when the last row is deleted, a dead
/// letter as well. When that row is erased, nothing does.
async test "large objects: which entries of a queue keep one" {
  let told : Array[String] = []
  for
    queue in [
      ("_Outbox_", ["pending", "leased", "acked", "dead_letter"]),
      (
        "_ScheduledTrigger_",
        ["leased", "fired", "cancelled", "stale_fence_skipped", "dead_letter"],
      ),
    ] {
    let (table, statuses) = queue
    for status in statuses {
      let left : Array[String] = []
      for erased in [false, true] {
        left.push(
          rcl_on_both("lob_queue_\{told.length()}_\{left.length()}", async fn(
            db,
          ) {
            let store = LobStore::new()
            let (ctrl, _) = lob_with_queues(db, store)
            ctrl.setup()
            lob_write(ctrl, db, lob_letter)
            ignore(lob_end(ctrl, db, store))
            // Of the other queue there is nothing.
            for other in ["_Outbox_", "_ScheduledTrigger_"] {
              let sql = if other == table {
                "UPDATE \"\{other}\" SET \"status\" = '\{status}'"
              } else {
                "DELETE FROM \"\{other}\""
              }
              if db.execute(sql, []).rows_affected != 1L {
                fail("not one entry in \{other}")
              }
            }
            lob_let_go(ctrl, db, store, erased)
            "\{store.kept.length()}"
          }),
        )
      }
      told.push("\{table} \{status}: deleted \{left[0]}, erased \{left[1]}")
    }
  }
  inspect(
    told.join("\n"),
    content=(
      #|_Outbox_ pending: deleted 1, erased 0
      #|_Outbox_ leased: deleted 1, erased 0
      #|_Outbox_ acked: deleted 0, erased 0
      #|_Outbox_ dead_letter: deleted 1, erased 0
      #|_ScheduledTrigger_ leased: deleted 1, erased 0
      #|_ScheduledTrigger_ fired: deleted 0, erased 0
      #|_ScheduledTrigger_ cancelled: deleted 0, erased 0
      #|_ScheduledTrigger_ stale_fence_skipped: deleted 0, erased 0
      #|_ScheduledTrigger_ dead_letter: deleted 1, erased 0
    ),
  )
}

///|
async test "large objects: a dead letter sent again finds what was deleted, and not what was erased" {
  let told : Array[String] = []
  for erased in [false, true] {
    let end = rcl_on_both("lob_dead_\{erased}", async fn(db) {
      let store = LobStore::new()
      let (ctrl, outbox) = lob_with_queues(db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_letter)
      let seen : Array[String] = []
      // Reads what the entry refers to, and fails.
      let send = async fn(now : Int64) {
        let entries = outbox.claim_outbox_batch(
          db,
          "w",
          topic=Some("parts"),
          now_ms=Some(now),
        )
        guard entries is [entry] &&
          entry.payload is { "text": String(text), .. } else {
          fail("not one entry with a text")
        }
        seen.push(lob_read(ctrl, text))
        let outcome = outbox.fail_outbox(
          db,
          entry.id,
          "w",
          Failure("no"),
          now_ms=Some(now),
        )
        seen.push(
          if outcome is MovedToDeadLetter(..) {
            "dead"
          } else {
            "again"
          },
        )
      }
      send(2000L)
      lob_let_go(ctrl, db, store, erased)
      ignore(outbox.replay_dead_letter(db, now_ms=Some(3000L)))
      send(4000L)
      ignore(
        outbox.cleanup_terminal_entries(
          db,
          statuses=[DeadLetter],
          now_ms=Some(5000L),
        ),
      )
      "\{seen.join(", ")}; \{lob_end(ctrl, db, store)}"
    })
    told.push("\{if erased { "erased" } else { "deleted" }}: \{end}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|deleted: read, dead, read, dead; 0 held, 0 left, 0 gone
      #|erased: read, dead, not found, dead; 0 held, 0 left, 0 gone
    ),
  )
}

///|
async test "large objects: an erasure leaves what another row refers to" {
  inspect(
    rcl_on_both("lob_erase_shared", async fn(db) {
      let store = LobStore::new()
      let (ctrl, _) = lob_with_queues(db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_letter)
      let text = lob_text(ctrl, db, "Letter", "l")
      ignore(ctrl.erase_subject("Person", "p", Erase))
      let read = lob_read(ctrl, text)
      let shared = lob_end(ctrl, db, store)
      lob_write(ctrl, db, t => t.delete("Part", "a"))
      ignore(lob_end(ctrl, db, store))
      // The entries of the queues, which are still to be done
      "\{read}; \{shared}; \{store.kept.length()}"
    }),
    content="read; 1 held, 0 left, 0 gone; 1",
  )
}

///|
/// The store refuses to delete, and can still be read.
async test "large objects: what is to be deleted is not read, even if the store has it" {
  inspect(
    rcl_on_both("lob_refuses", async fn(db) {
      let store = LobStore::new()
      let (ctrl, _) = lob_with_queues(db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_letter)
      ignore(lob_end(ctrl, db, store))
      let text = lob_text(ctrl, db, "Letter", "l")
      lob_write(ctrl, db, t => t.delete("Part", "a"))
      store.on_delete = () => fail("not now")
      let report = ctrl.erase_subject("Person", "p", Erase)
      let kept = store.kept.length()
      let read = lob_read(ctrl, text)
      store.on_delete = () => ()
      "\{report.post_commit_failures.length()} told, \{kept} in the store, \{read}; \{lob_end(ctrl, db, store)}"
    }),
    content="1 told, 1 in the store, not found; 0 held, 0 left, 0 gone",
  )
}

///|
/// The work is broken off in the middle, as when the process ends: not after a time, but once it is
/// where the store stops it. Another process then goes on.
async test "large objects: work on one that is broken off is done by another process" {
  let told : Array[String] = []
  let broken = async fn(
    name : String,
    deleted : Bool,
    stop : (LobStore, async () -> Unit) -> Unit,
  ) {
    let end = rcl_on_both("lob_broken_\{told.length()}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      let text = lob_text(ctrl, db, "Doc", "d")
      if deleted {
        ignore(lob_end(ctrl, db, store))
        lob_write(ctrl, db, t => t.delete("Doc", "d"))
      }
      let mut reached = false
      stop(store, () => {
        reached = true
        @async.sleep(3_600_000)
      })
      store.now += 1_000L
      let ended = match
        @async.with_timeout_opt(60_000, () => {
          cck_cancelled_once(() => reached, () => {
            ignore(ctrl.maintain_external_blobs(now_ms=Some(store.now)))
          })
        }) {
        Some(None) => "broken off"
        Some(Some(_)) => "not broken off"
        None => "never got there"
      }
      let nothing : async () -> Unit = () => ()
      store.on_put = nothing
      store.on_delete = nothing
      store.on_deleted = nothing
      let ctrl = lob_app(lob_schema(), db, store)
      let read = lob_read(ctrl, text)
      let copied = try {
        lob_write(ctrl, db, t => {
          ignore(t.create("Part", "a", { "text": Text(text) }))
        })
        "copied"
      } catch {
        _ => "not copied"
      }
      let then = lob_end(ctrl, db, store)
      "\{ended}, \{read}, \{copied}; \{then}, \{lob_read(ctrl, text)}"
    })
    told.push("\{name}: \{end}")
  }
  broken("half of it given", false, (store, stay) => store.on_put = stay)
  broken("not deleted yet", true, (store, stay) => store.on_delete = stay)
  broken("deleted, not noted", true, (store, stay) => store.on_deleted = stay)
  inspect(
    told.join("\n"),
    content=(
      #|half of it given: broken off, read, copied; 1 held, 0 left, 0 gone, read
      #|not deleted yet: broken off, not found, not copied; 0 held, 0 left, 0 gone, not found
      #|deleted, not noted: broken off, not found, not copied; 0 held, 0 left, 0 gone, not found
    ),
  )
}

///|
/// Somebody else has emptied the store.
async test "large objects: one that the store has lost is not found, and is in nobody's way" {
  inspect(
    rcl_on_both("lob_lost", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      lob_write(ctrl, db, lob_doc)
      ignore(lob_end(ctrl, db, store))
      store.kept.clear()
      let read = lob_read(ctrl, lob_text(ctrl, db, "Doc", "d"))
      let before = lob_end(ctrl, db, store)
      lob_write(ctrl, db, t => t.delete("Doc", "d"))
      "\{read}; \{before}; \{lob_end(ctrl, db, store)}"
    }),
    content="not found; 1 held, 0 left, 1 gone; 0 held, 0 left, 0 gone",
  )
}

///|
/// One lets go of the last reference and has it deleted while another writes a new one, and a third
/// works on what is left to do. Whoever comes first, no row refers to what is gone, and nothing stays.
async test "large objects: a new reference and a deletion at the same time" {
  inspect(
    rcl_on_both("lob_same_time", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      let mut copied = 0
      for i in 0..<20 {
        let id = "d\{i}"
        lob_write(ctrl, db, t => {
          ignore(
            t.create("Doc", id, { "key": Text(id), "text": Text(lob_long) }),
          )
        })
        let text = lob_text(ctrl, db, "Doc", id)
        if i % 2 == 0 {
          ignore(ctrl.maintain_external_blobs(now_ms=Some(store.now)))
        }
        @async.with_task_group(group => {
          group.spawn_bg(() => {
            lob_write(ctrl, db, t => t.delete("Doc", id))
            ignore(ctrl.maintain_external_blobs(now_ms=Some(store.now)))
          })
          group.spawn_bg(() => {
            for _ in 0..<(i % 5) {
              @async.pause()
            }
            try {
              lob_write(ctrl, db, t => {
                ignore(t.create("Part", id, { "text": Text(text) }))
              })
              copied += 1
            } catch {
              _ => ()
            }
          })
          group.spawn_bg(() => {
            ignore(ctrl.maintain_external_blobs(now_ms=Some(store.now)))
          })
        })
      }
      let end = lob_end(ctrl, db, store)
      if end == "\{copied} held, 0 left, 0 gone" {
        "right"
      } else {
        "\{copied} copied: \{end}"
      }
    }),
    content="right",
  )
}
