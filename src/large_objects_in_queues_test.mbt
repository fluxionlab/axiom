// Large objects that an entry of a queue refers to, and who does the work on them: it may be a
// process that has not attached the engine of the queue, or whose model does not declare it.
// What is used here is in `large_objects_test.mbt`.

///|
/// `Doc` and `Letter` as they are in `lob_schema`, and no queue.
fn lob_schema_without_queues() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new("lob", entities=[
      @core.Entity::new("Person", properties=[@core.Property::string("name")]),
      @core.Entity::new("Part", properties=[
        lob_away("text"),
        @core.Property::int("due_at", nullable=true),
      ]),
      @core.Entity::new("Letter", properties=[
        @core.Property::string("about"),
        lob_away("text", sensitivity=lob_of_person),
      ]),
    ]),
  ])
}

///|
/// Several rounds of the work on the contents.
async fn lob_rounds(ctrl : @runtime.Controller, store : LobStore) -> Unit {
  for _ in 0..<5 {
    store.now += 10_000_000L
    let report = ctrl.maintain_external_blobs(now_ms=Some(store.now))
    guard report.errors.is_empty() else {
      fail(@debug.to_string(report.errors))
    }
  }
}

///|
/// How many contents the store still has when no row refers to them any more, and an entry of one
/// queue does; and then, when that entry is finished. The work is done by a process of its own.
async test "in a queue: who works on the contents need not know the queue" {
  let ways : Array[(String, (@runtime.Controller) -> Unit raise Error, Bool)] = [
    (
      "both engines",
      ctrl => {
        @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
        @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl)
      },
      true,
    ),
    (
      "the outbox alone",
      ctrl => @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl),
      true,
    ),
    (
      "the triggers alone",
      ctrl => @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl),
      true,
    ),
    ("no engine", _ctrl => (), true),
    ("a model without queues", _ctrl => (), false),
  ]
  let told : Array[String] = []
  for way in ways {
    let (name, attach, declared) = way
    for
      queue in [
        ("_Outbox_", "_ScheduledTrigger_", "acked"),
        ("_ScheduledTrigger_", "_Outbox_", "fired"),
      ] {
      let (table, other, finished) = queue
      let end = rcl_on_both("lob_known_\{told.length()}", async fn(db) {
        let store = LobStore::new()
        let (writer, _) = lob_with_queues(db, store)
        writer.setup()
        lob_write(writer, db, lob_letter)
        lob_rounds(writer, store)
        ignore(db.execute("DELETE FROM \"\{other}\"", []))
        // One that is pending would be cancelled together with its host.
        ignore(db.execute("UPDATE \"\{table}\" SET \"status\" = 'leased'", []))
        let schema = if declared {
          lob_schema()
        } else {
          lob_schema_without_queues()
        }
        let ctrl = lob_app(schema, db, store)
        attach(ctrl)
        lob_write(ctrl, db, t => {
          t.delete("Part", "a")
          t.delete("Letter", "l")
        })
        lob_rounds(ctrl, store)
        let while_queued = store.kept.length()
        ignore(
          db.execute("UPDATE \"\{table}\" SET \"status\" = '\{finished}'", []),
        )
        lob_rounds(ctrl, store)
        "\{while_queued}, then \{store.kept.length()}"
      })
      told.push("\{name}, in \{table}: \{end}")
    }
  }
  inspect(
    told.join("\n"),
    content=(
      #|both engines, in _Outbox_: 1, then 0
      #|both engines, in _ScheduledTrigger_: 1, then 0
      #|the outbox alone, in _Outbox_: 1, then 0
      #|the outbox alone, in _ScheduledTrigger_: 1, then 0
      #|the triggers alone, in _Outbox_: 1, then 0
      #|the triggers alone, in _ScheduledTrigger_: 1, then 0
      #|no engine, in _Outbox_: 1, then 0
      #|no engine, in _ScheduledTrigger_: 1, then 0
      #|a model without queues, in _Outbox_: 1, then 0
      #|a model without queues, in _ScheduledTrigger_: 1, then 0
    ),
  )
}

///|
/// The next version of an application need not declare an outbox any more; what it had to do is still
/// in the database.
async test "in a queue: the next version has no outbox, and the entry is still there" {
  let version = (outbox : Bool) => {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "lob_next",
        entities=[@core.Entity::new("Doc", properties=[lob_away("text")])],
        outboxes=if outbox {
          [
            @core.OutboxSpec::new(
              name="docs",
              topic="docs",
              source_record="Doc",
              mutation_types=[Delete],
            ),
          ]
        } else {
          []
        },
      ),
    ])
  }
  inspect(
    rcl_on_both("lob_next", async fn(db) {
      let store = LobStore::new()
      let first = lob_app(version(true), db, store)
      @axiom.OutboxEngine::new(first.schema).attach(first)
      first.setup()
      lob_write(first, db, t => {
        ignore(t.create("Doc", "d", { "text": Text(lob_long) }))
      })
      lob_rounds(first, store)
      lob_write(first, db, t => t.delete("Doc", "d"))
      let next = lob_app(version(false), db, store)
      lob_rounds(next, store)
      let entries = db.query("SELECT * FROM \"_Outbox_\"", []).length()
      let waiting = store.kept.length()
      ignore(db.execute("UPDATE \"_Outbox_\" SET \"status\" = 'acked'", []))
      lob_rounds(next, store)
      "\{entries} entry, \{waiting} in the store; done: \{store.kept.length()} in the store"
    }),
    content="1 entry, 1 in the store; done: 0 in the store",
  )
}

///|
/// An erasure deletes what no other row refers to, whatever is in a queue, and says what is left.
/// It is so in a process without the engines too.
async test "in a queue: an erasure does not wait for it, and tells what is left" {
  inspect(
    rcl_on_both("lob_known_erased", async fn(db) {
      let store = LobStore::new()
      let (writer, _) = lob_with_queues(db, store)
      writer.setup()
      lob_write(writer, db, lob_letter)
      lob_rounds(writer, store)
      let ctrl = lob_app(lob_schema(), db, store)
      lob_write(ctrl, db, t => t.delete("Part", "a"))
      store.away = true
      let report = ctrl.erase_subject("Person", "p", Erase)
      let told = "\{report.external_blobs_left} left, \{report.post_commit_failures.length()} failure, \{store.kept.length()} in the store"
      store.away = false
      lob_rounds(ctrl, store)
      "\{told}, then \{store.kept.length()}"
    }),
    content="1 left, 1 failure, 1 in the store, then 0",
  )
}

///|
/// The rounds of `ctrl` on a letter and a part that have gone, whose content an entry of each queue
/// refers to, and on a text that is still to be given to the store: how many contents the store has,
/// and what the report says of the queues.
async fn lob_queues_told(
  ctrl : @runtime.Controller,
  db : &@driver.DatabaseDriver,
  store : LobStore,
) -> String {
  store.away = true
  lob_write(ctrl, db, t => {
    t.delete("Part", "a")
    t.delete("Letter", "l")
    ignore(
      t.create("Letter", "other", {
        "about": Text("q"),
        "text": Text(lob_long + " and more"),
      }),
    )
  })
  store.now += 10_000_000L
  ignore(ctrl.maintain_external_blobs(now_ms=Some(store.now)))
  store.away = false
  let mut report = ""
  for _ in 0..<5 {
    store.now += 10_000_000L
    report = @debug.to_string(
      ctrl.maintain_external_blobs(now_ms=Some(store.now)),
    )
  }
  let told : Array[String] = []
  for table in ["_Outbox_", "_ScheduledTrigger_"] {
    // As often as it is told of
    for _ in 1..<report.split("the queue in the table '\{table}'").count() {
      told.push(table)
    }
  }
  "\{store.kept.length()} in the store, not known: \{told.join(" ")}"
}

///|
/// The tables of the queues are there from an earlier version, which noted nothing of them, and the
/// first process of this version has no engine. It deletes nothing that they may refer to, says so,
/// and does the rest. Once an engine has been set up, it is known.
async test "in a queue: the queues of an earlier version" {
  inspect(
    rcl_on_both("lob_known_upgraded", async fn(db) {
      let store = LobStore::new()
      let (earlier, _) = lob_with_queues(db, store)
      earlier.setup()
      for table in ["_ExternalBlob_", "_ExternalBlobPlace_"] {
        ignore(db.execute("DROP TABLE \"\{table}\"", []))
      }
      let ctrl = lob_app(lob_schema(), db, store)
      ctrl.setup()
      // It writes the entries, and has not been set up.
      let (writer, _) = lob_with_queues(db, store)
      lob_write(writer, db, lob_letter)
      ignore(
        db.execute("UPDATE \"_ScheduledTrigger_\" SET \"status\" = 'leased'", []),
      )
      let before = lob_queues_told(ctrl, db, store)
      writer.setup()
      lob_rounds(ctrl, store)
      let known = store.kept.length()
      for entry in [("_Outbox_", "acked"), ("_ScheduledTrigger_", "fired")] {
        let (table, status) = entry
        ignore(
          db.execute("UPDATE \"\{table}\" SET \"status\" = '\{status}'", []),
        )
      }
      lob_rounds(ctrl, store)
      "\{before}; set up: \{known}; finished: \{store.kept.length()}"
    }),
    content="2 in the store, not known: _Outbox_ _ScheduledTrigger_; set up: 2; finished: 1",
  )
}

///|
/// What is noted of a queue is not what its table is: the table lacks a column, as one of another
/// version may, or it is gone (nobody has said that it is for good), or it has got a column since it was noted.
async test "in a queue: a table that is not as it is noted" {
  let told : Array[String] = []
  for
    change in [
      "ALTER TABLE \"_Outbox_\" RENAME COLUMN \"old_record_json\" TO \"before_json\"",
      "DROP TABLE \"_Outbox_\"", "DELETE FROM \"_ExternalBlobPlace_\" WHERE \"table_name\" = '_Outbox_' AND \"column_name\" = 'old_record_json'",
    ] {
    told.push(
      rcl_on_both("lob_known_changed_\{told.length()}", async fn(db) {
        let store = LobStore::new()
        let (writer, _) = lob_with_queues(db, store)
        writer.setup()
        lob_write(writer, db, lob_letter)
        ignore(db.execute("DELETE FROM \"_ScheduledTrigger_\"", []))
        ignore(db.execute(change, []))
        lob_queues_told(lob_app(lob_schema(), db, store), db, store)
      }),
    )
  }
  inspect(
    told.join("\n"),
    content=(
      #|2 in the store, not known: _Outbox_
      #|2 in the store, not known: _Outbox_
      #|2 in the store, not known: _Outbox_
    ),
  )
}

///|
/// A queue of the application, with `columns`, has one entry, `values`, for a letter that has gone:
/// how many contents the store has, what the report says of the queue, how many there are when the
/// queue is gone, and when it is no longer noted either, as the report asks for. `values` is given what
/// the letter has in the place of its text. With `view` the entries are in another table, and the queue
/// is a view of it.
async fn lob_own_queue(
  db : &@driver.DatabaseDriver,
  columns : String,
  values : (String) -> String,
  view~ : Bool = false,
) -> String {
  let (table, made, dropped) = if view {
    ("base", ["CREATE VIEW \"own\" AS SELECT * FROM \"base\""], "VIEW")
  } else {
    ("own", [], "TABLE")
  }
  let store = LobStore::new()
  let ctrl = lob_app(lob_schema_without_queues(), db, store)
  ctrl.setup()
  for
    sql in [
      "CREATE TABLE \"\{table}\" (\{columns})",
      ..made,
      ..@axiom.external_blob_queue_statements(db.dialect(), "own", ["load"], finished=[
        "done",
      ]),
    ] {
    ignore(db.execute(sql, []))
  }
  lob_write(ctrl, db, t => {
    ignore(t.create("Part", "a", { "text": Text(lob_long + " of a part") }))
    ignore(
      t.create("Letter", "l", { "about": Text("q"), "text": Text(lob_long) }),
    )
  })
  lob_rounds(ctrl, store)
  let text = lob_text(ctrl, db, "Letter", "l")
  ignore(
    db.execute(
      "INSERT INTO \"\{table}\" (\"status\", \"load\") VALUES (\{values(text)})",
      [],
    ),
  )
  lob_write(ctrl, db, t => {
    t.delete("Part", "a")
    t.delete("Letter", "l")
    ignore(
      t.create("Letter", "other", {
        "about": Text("q"),
        "text": Text(lob_long + " and more"),
      }),
    )
  })
  let remedies : Array[String] = []
  let rounds = async fn() {
    let mut told = ""
    for _ in 0..<5 {
      store.now += 10_000_000L
      let report = ctrl.maintain_external_blobs(now_ms=Some(store.now))
      guard report.errors.is_empty() else {
        fail(@debug.to_string(report.errors))
      }
      told = report.queues_not_known
        .map(told => {
          if told.split(", execute ").collect() is [_, remedy] {
            remedies.push(remedy.to_owned())
          }
          if told.contains("'own' cannot be searched, its column 'load'") {
            ", cannot be searched"
          } else if told.contains("'own' is noted and cannot be read") {
            ", cannot be read"
          } else {
            told
          }
        })
        .join("")
    }
    "\{store.kept.length()}\{told}"
  }
  let before = rounds()
  ignore(db.execute("DROP \{dropped} \"own\"", []))
  let without = rounds()
  if remedies is [.., remedy] {
    ignore(db.execute(remedy, []))
  }
  "\{before}; dropped: \{without}; not noted: \{rounds()}"
}

///|
/// An entry has no status: nothing says that it is finished.
async test "in a queue: an entry without a status" {
  inspect(
    rcl_on_both("lob_known_null", async fn(db) {
      lob_own_queue(db, "\"status\" TEXT, \"load\" TEXT", text => {
        "NULL, '\{text}'"
      })
    }),
    content="2; dropped: 2, cannot be read; not noted: 1",
  )
}

///|
/// The entries of a queue are not text, or their status is not. Nothing is deleted that they may
/// refer to, which is told, and the rest of the work is done: a text written since is given to the
/// store. SQLite keeps bytes in a column that is declared as text, too, and finds a text in them.
async test "in a queue: a table that cannot be searched" {
  let bytes = (text : String) => "'todo', CAST('\{text}' AS BLOB)"
  let shapes : Array[
    ((String, (String) -> String), (String, (String) -> String)),
  ] = [
    (
      ("\"status\" TEXT, \"load\" BLOB", bytes),
      ("\"status\" TEXT, \"load\" JSONB", text => "'todo', '\{text}'"),
    ),
    (
      ("\"status\" TEXT, \"load\" TEXT", bytes),
      ("\"status\" BIGINT, \"load\" TEXT", text => "0, '\{text}'"),
    ),
  ]
  for i, shape in shapes {
    inspect(
      rcl_on_both("lob_known_bytes_\{i}", async fn(db) {
        let (columns, values) = if db.dialect() is Sqlite {
          shape.0
        } else {
          shape.1
        }
        lob_own_queue(db, columns, values)
      }),
      content=if i == 0 {
        "3, cannot be searched; dropped: 3, cannot be read; not noted: 1"
      } else {
        "sqlite: 2; dropped: 2, cannot be read; not noted: 1; postgres: 3, cannot be searched; dropped: 3, cannot be read; not noted: 1"
      },
    )
  }
}

///|
/// Who writes the entries is not the framework, and may write a URI in another way than it does. An
/// entry with another URI keeps nothing, however like it is.
async test "in a queue: a URI that is written in another way" {
  let ways : Array[(String, (String) -> String)] = [
    ("\\/", uri => uri.replace_all(old="/", new="\\/")),
    ("\\u002f", uri => uri.replace_all(old="/", new="\\u002f")),
    (
      "%2f",
      uri => uri.replace_all(old=":", new="%3a").replace_all(old="/", new="%2f"),
    ),
    ("digits", uri => uri[uri.length() - 32:].to_owned()),
    ("another", uri => uri[:uri.length() - 32].to_owned() + "0".repeat(32)),
  ]
  let told : Array[String] = []
  for i, way in ways {
    let (name, written) = way
    let end = rcl_on_both("lob_known_way_\{i}", async fn(db) {
      lob_own_queue(db, "\"status\" TEXT, \"load\" TEXT", text => {
        let uri = @storage.external_blob_uris_in(text)[0]
        "'todo', '\{text.replace_all(old=uri, new=written(uri))}'"
      })
    })
    told.push("\{name}: \{end}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|\/: 2; dropped: 2, cannot be read; not noted: 1
      #|\u002f: 2; dropped: 2, cannot be read; not noted: 1
      #|%2f: 2; dropped: 2, cannot be read; not noted: 1
      #|digits: 2; dropped: 2, cannot be read; not noted: 1
      #|another: 1; dropped: 1; not noted: 1
    ),
  )
}

///|
/// SQLite may have a NUL in a text, at which many of its functions stop reading.
async test "in a queue: a URI after a NUL" {
  inspect(
    rcl_on_both("lob_known_nul", async fn(db) {
      lob_own_queue(db, "\"status\" TEXT, \"load\" TEXT", text => {
        if db.dialect() is Sqlite {
          "'todo', 'before' || char(0) || '\{text}'"
        } else {
          "'todo', '\{text}'"
        }
      })
    }),
    content="2; dropped: 2, cannot be read; not noted: 1",
  )
}

///|
/// The table of a queue of the application, or its column, has another name than it was noted with.
/// Who does what the report says, in its order, loses no content that an entry refers to which is not
/// finished: how many there are before, after that, and when the entry is finished.
async test "in a queue: what the report says to do keeps what is not finished" {
  let changes = [
    ("ALTER TABLE \"own\" RENAME TO \"new\"", "new", "load"),
    ("ALTER TABLE \"own\" RENAME COLUMN \"load\" TO \"new\"", "own", "new"),
  ]
  for i, change in changes {
    let (sql, table, column) = change
    let told = rcl_on_both("lob_known_renamed_\{i}", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema_without_queues(), db, store)
      ctrl.setup()
      let note = (table : String, column : String) => {
        @axiom.external_blob_queue_statements(db.dialect(), table, [column], finished=[
          "done",
        ])
      }
      for
        sql in [
          "CREATE TABLE \"own\" (\"status\" TEXT, \"load\" TEXT)",
          ..note("own", "load"),
        ] {
        ignore(db.execute(sql, []))
      }
      lob_write(ctrl, db, t => {
        ignore(t.create("Part", "a", { "text": Text(lob_long) }))
      })
      ignore(
        db.execute(
          "INSERT INTO \"own\" VALUES ('todo', '\{lob_text(ctrl, db, "Part", "a")}')",
          [],
        ),
      )
      lob_write(ctrl, db, t => t.delete("Part", "a"))
      ignore(db.execute(sql, []))
      lob_rounds(ctrl, store)
      let before = store.kept.length()
      store.now += 10_000_000L
      let report = ctrl.maintain_external_blobs(now_ms=Some(store.now))
      guard report.queues_not_known is [told] &&
        told
        .split("first execute what `external_blob_queue_statements` gives")
        .collect()
        is [_, rest] &&
        rest.to_owned().split(", execute ").collect() is [_, forget] else {
        fail(@debug.to_string(report.queues_not_known))
      }
      for sql in [..note(table, column), forget.to_owned()] {
        ignore(db.execute(sql, []))
      }
      lob_rounds(ctrl, store)
      let followed = store.kept.length()
      ignore(db.execute("UPDATE \"\{table}\" SET \"status\" = 'done'", []))
      lob_rounds(ctrl, store)
      "\{before}, \{followed}, then \{store.kept.length()}"
    })
    assert_eq("\{sql}: \{told}", "\{sql}: 1, 1, then 0")
  }
}

///|
async test "in a queue: it is a view" {
  inspect(
    rcl_on_both("lob_known_view", async fn(db) {
      lob_own_queue(
        db,
        "\"status\" TEXT, \"load\" TEXT",
        text => "'todo', '\{text}'",
        view=true,
      )
    }),
    content="2; dropped: 2, cannot be read; not noted: 1",
  )
}

///|
/// The names given for a queue are wrong: that is told when it is noted, and it is not.
async test "in a queue: it is noted with a name that is not there" {
  inspect(
    rcl_on_both("lob_known_misnamed", async fn(db) {
      ignore(
        db.execute("CREATE TABLE \"own\" (\"status\" TEXT, \"load\" TEXT)", []),
      )
      ignore(db.execute("CREATE TABLE \"bare\" (\"load\" TEXT)", []))
      let told : Array[String] = []
      for
        queue in [
          ("own", "load"),
          ("owm", "load"),
          ("own", "laod"),
          ("bare", "load"),
        ] {
        let (table, column) = queue
        let end = try {
          for
            sql in @axiom.external_blob_queue_statements(
              db.dialect(),
              table,
              [column],
              finished=["done"],
            ) {
            ignore(db.execute(sql, []))
          }
          "noted"
        } catch {
          QueryFailed(..) => "refused"
          err => @debug.to_string(err)
        }
        told.push("\{table}.\{column} \{end}")
      }
      let rows = db.query("SELECT * FROM \"_ExternalBlobPlace_\"", [])
      "\{told.join(", ")}; \{rows.length()} noted"
    }),
    content="own.load noted, owm.load refused, own.laod refused, bare.load refused; 1 noted",
  )
}

///|
/// An entry refers to several contents, some in a JSON text that is a value in another one.
async test "in a queue: several contents in one entry" {
  inspect(
    rcl_on_both("lob_known_several", async fn(db) {
      let store = LobStore::new()
      let ctrl = lob_app(lob_schema_without_queues(), db, store)
      ctrl.setup()
      for
        sql in [
          "CREATE TABLE \"own\" (\"status\" TEXT, \"load\" TEXT)",
          ..@axiom.external_blob_queue_statements(
            db.dialect(),
            "own",
            ["load"],
            finished=["done"],
          ),
        ] {
        ignore(db.execute(sql, []))
      }
      let texts : Array[String] = []
      for id in ["a", "b", "c", "d"] {
        lob_write(ctrl, db, t => {
          ignore(t.create("Part", id, { "text": Text(lob_long + id) }))
        })
        texts.push(lob_text(ctrl, db, "Part", id))
      }
      let quoted = (text : String) => Json::string(text).stringify()
      let load = "{\"a\":\{texts[0]},\"b\":\{quoted(texts[1])},\"c\":\{quoted("[" + quoted(texts[2]) + "]")},\"d\":\{quoted(quoted(quoted(texts[3])))}}"
      ignore(
        db.execute(
          "INSERT INTO \"own\" VALUES ('todo', \{db.dialect().placeholder(1)})",
          [Text(load)],
        ),
      )
      lob_write(ctrl, db, t => {
        for id in ["a", "b", "c", "d"] {
          t.delete("Part", id)
        }
      })
      lob_rounds(ctrl, store)
      let before = store.kept.length()
      ignore(db.execute("UPDATE \"own\" SET \"status\" = 'done'", []))
      lob_rounds(ctrl, store)
      "\{before}, then \{store.kept.length()}"
    }),
    content="4, then 0",
  )
}

///|
/// The tables are in a schema of their own, which the sessions of the application look in, and there
/// is a table of the same name in another one.
async test "in a queue: tables in a schema of their own (PostgreSQL)" {
  @driver.with_isolated_pg_db("lob_known_schema", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    guard db.query("SELECT current_database() AS n", [])[0].get("n")
      is Some(Text(name)) else {
      fail("no name")
    }
    for
      sql in [
        "CREATE TABLE \"_Outbox_\" (\"status\" TEXT COLLATE \"C\")",
        "CREATE SCHEMA app",
        "ALTER DATABASE \"\{name}\" SET search_path = app",
        "SET search_path = app",
      ] {
      ignore(db.execute(sql, []))
    }
    let store = LobStore::new()
    let (writer, _) = lob_with_queues(db, store)
    writer.setup()
    lob_write(writer, db, lob_letter)
    ignore(db.execute("DELETE FROM \"_ScheduledTrigger_\"", []))
    let ctrl = lob_app(lob_schema(), db, store)
    let queued = lob_queues_told(ctrl, db, store)
    ignore(db.execute("UPDATE app.\"_Outbox_\" SET \"status\" = 'acked'", []))
    lob_rounds(ctrl, store)
    inspect(
      "\{queued}; acknowledged: \{store.kept.length()}",
      content="2 in the store, not known: ; acknowledged: 1",
    )
  })
}
