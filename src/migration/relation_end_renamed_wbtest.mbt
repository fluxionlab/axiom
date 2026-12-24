// An end of a relation gets another name, as one that was called `link` has to. The column of the
// foreign key has the name of the end that holds it, and a relation without a name of its own is
// called after both of its ends, as its table is. A migration does not guess that one is the other:
// it refuses. With the column or the table renamed by hand and a new baseline, the links are there.

///|
fn rer_schema(
  cardinality : @core.Cardinality,
  noted : Bool,
  name : String?,
  source_property : String,
  target_property : String,
) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ends",
      entities=[@core.Entity::new("Doc"), @core.Entity::new("Person")],
      relations=[
        @core.Relation::new(
          name~,
          source="Doc",
          source_property~,
          target="Person",
          target_property~,
          cardinality~,
          properties=if noted {
            [@core.Property::string("note", nullable=true)]
          } else {
            []
          },
        ),
      ],
    ),
  ])
}

///|
/// How many links `schema` reads, or what is in the way.
async fn rer_links(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> String {
  @computations.new_controller(schema, db)
  .storage(@kernel.Cap::mint())
  .find_relations(db, schema.relations[0].name)
  .length()
  .to_string() catch {
    _ => "unreadable"
  }
}

///|
async fn rer_told(run : async () -> Unit raise Error) -> String {
  try {
    run()
    "taken"
  } catch {
    MigrationError::PhysicalLayoutChange(..) => "refused"
    err => {
      let told = @debug.to_string(err)
      if told.contains("column") && told.contains("fk_") {
        "no column"
      } else {
        told
      }
    }
  }
}

///|
/// What becomes of the links with each relation, each way to call it, and each end that is renamed.
/// Each time on an empty database: `pg`, or one of SQLite.
async fn rer_run(pg? : &@driver.DatabaseDriver) -> Unit raise Error {
  let wrong : Array[String] = []
  let empty = async fn() -> &@driver.DatabaseDriver raise Error {
    guard pg is Some(db) else { @driver.SqliteDriver::open_memory() }
    let _ = db.execute("DROP SCHEMA public CASCADE", [])
    let _ = db.execute("CREATE SCHEMA public", [])
    db
  }
  let close = (db : &@driver.DatabaseDriver) => if pg is None { db.close() }
  let engine = MigrationEngine::new()
  let writer = (ctrl : @runtime.Controller) => {
    ctrl.test_writer(@test_support.TestCap::mint())
  }
  for
    kind in [
      ("a key", @core.Cardinality::ManyToOne, false),
      ("a key of one", OneToOne, false),
      ("a key on the other side", OneToMany, false),
      ("a table", ManyToMany, false),
      ("a table for a note", ManyToOne, true),
    ] {
    let (what, cardinality, noted) = kind
    let has_key = what.has_prefix("a key")
    for named in [true, false] {
      for ends in [("mine", "docs"), ("owner", "papers")] {
        let old = rer_schema(cardinality, noted, None, "owner", "docs")
        let old_name = old.relations[0].name
        let new = rer_schema(
          cardinality,
          noted,
          if named {
            Some(old_name)
          } else {
            None
          },
          ends.0,
          ends.1,
        )
        let new_name = new.relations[0].name
        let install = async fn() raise Error {
          let db = empty()
          let ctrl = @computations.new_controller(old, db)
          let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
          for one in [("Doc", "d1"), ("Person", "p1")] {
            let _ = writer(ctrl).create_fact(one.0, Map([("id", Text(one.1))]))
          }
          let _ = writer(ctrl).create_relation(old_name, "d1", "p1")
          db
        }
        // As it is.
        let db = install()
        let migrated = rer_told(async fn() raise Error {
          upk_migrate(@computations.new_controller(new, db))
        })
        let after_migration = rer_links(db, new)
        close(db)
        // Without the engine.
        let db = install()
        let alone = rer_told(async fn() raise Error {
          @computations.new_controller(new, db).setup()
        })
        let after_setup = rer_links(db, new)
        close(db)
        // With the names changed by hand.
        let db = install()
        let (table, old_end, new_end) = if cardinality is OneToMany {
          ("Person", "docs", ends.1)
        } else {
          ("Doc", "owner", ends.0)
        }
        let statement = if has_key && old_end != new_end {
          "ALTER TABLE \"\{table}\" RENAME COLUMN \"fk_\{old_end}_id\" TO \"fk_\{new_end}_id\""
        } else if !has_key && old_name != new_name {
          "ALTER TABLE \"rel_\{old_name}\" RENAME TO \"rel_\{new_name}\""
        } else {
          ""
        }
        if statement != "" {
          let _ = db.execute(statement, [])
        }
        let ctrl = @computations.new_controller(new, db)
        if statement != "" {
          // The baseline is still the old one, and nothing is changed by what refuses.
          let refused = rer_told(async fn() raise Error { upk_migrate(ctrl) })
          if refused != "refused" && !refused.contains("cannot be made") {
            wrong.push("\{what}, without a new baseline: \{refused}")
          }
        }
        @storage.ERStorage::new(new, db.dialect()).setup(db)
        let _ = engine.create_migration_baseline(ctrl)
        let outcome = engine.setup(
          ctrl,
          options=SetupMigrationOptions::attach(),
        )
        assert_eq(outcome.mode, Some(Exact))
        assert_eq(engine.generate_migration_diff(ctrl).changes, [])
        let before = rer_links(db, new)
        for one in [("Doc", "d2"), ("Person", "p2")] {
          let _ = writer(ctrl).create_fact(one.0, Map([("id", Text(one.1))]))
        }
        let _ = writer(ctrl).create_relation(new_name, "d2", "p2")
        let by_hand = "\{before}, then \{rer_links(db, new)}"
        close(db)
        // A migration refuses another name of the relation too. A controller alone does not look: it
        // makes an empty table, or fails at the index of the column. The SQLite of the system makes
        // that index, of the text that the name is, and only what reads the column fails.
        let alone = if has_key && statement != "" && alone == "no column" {
          "taken"
        } else {
          alone
        }
        let expected = if statement == "" {
          "\{if named { "taken" } else { "refused" }} 1; alone taken 1; by hand 1, then 2"
        } else {
          "refused unreadable; alone taken \{if has_key { "unreadable" } else { "0" }}; by hand 1, then 2"
        }
        let told = "\{migrated} \{after_migration}; alone \{alone} \{after_setup}; by hand \{by_hand}"
        if told != expected {
          wrong.push(
            "\{what}, \{if named { "named" } else { "not named" }}, \{ends.0}/\{ends.1}: \{told}",
          )
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
/// Each row of a merged relation has the name of the relation it came in by. With `named`, that one
/// keeps the name it had before its end was called something else.
fn rer_merged(end : String, named : Bool) -> @core.Schema raise Error {
  let relation = (
    of : String?,
    target : String,
    merged : @core.MergedRelationSpec?,
    ends : (String, String),
  ) => {
    @core.Relation::new(
      name=of,
      source="Doc",
      source_property=ends.0,
      target~,
      target_property=ends.1,
      cardinality=ManyToMany,
      merged~,
    )
  }
  let input = relation(
    if named {
      Some("Doc_owner_docs_Person")
    } else {
      None
    },
    "Person",
    None,
    (end, "docs"),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ends",
      entities=[@core.Entity::new("Doc"), @core.Entity::new("Person")],
      relations=[
        relation(
          Some("Held"),
          "Person",
          Some(@core.MergedRelationSpec::new(input_relations=[input.name])),
          ("all_" + end, "all_docs"),
        ),
        input,
      ],
    ),
  ])
}

///|
async fn rer_run_merged(pg? : &@driver.DatabaseDriver) -> Unit raise Error {
  let told : Array[String] = []
  for named in [true, false] {
    for by_engine in [true, false] {
      let db : &@driver.DatabaseDriver = if pg is Some(db) {
        let _ = db.execute("DROP SCHEMA public CASCADE", [])
        let _ = db.execute("CREATE SCHEMA public", [])
        db
      } else {
        @driver.SqliteDriver::open_memory()
      }
      let old = @computations.new_controller(rer_merged("owner", true), db)
      let _ = MigrationEngine::new().setup(
        old,
        options=SetupMigrationOptions::install(),
      )
      let writer = old.test_writer(@test_support.TestCap::mint())
      for one in [("Doc", "d1"), ("Person", "p1")] {
        let _ = writer.create_fact(one.0, Map([("id", Text(one.1))]))
      }
      let _ = writer.create_relation("Doc_owner_docs_Person", "d1", "p1")
      let schema = rer_merged("mine", named)
      let next = @computations.new_controller(schema, db)
      let how = rer_told(async fn() raise Error {
        if by_engine {
          upk_migrate(next)
        } else {
          next.setup()
        }
      })
      let links : Array[String] = []
      for relation in schema.relations {
        let count = next
          .storage(@kernel.Cap::mint())
          .find_relations(db, relation.name)
          .length()
          .to_string() catch {
            _ => "unreadable"
          }
        links.push(count)
      }
      told.push(
        "\{if named { "named" } else { "not named" }}, \{if by_engine { "migrated" } else { "alone" }}: \{how} \{links.join(" ")}",
      )
      if pg is None {
        db.close()
      }
    }
  }
  // Without the old name the rows stay in the merged relation, and are of an input that is no more:
  // nothing tells of it.
  assert_eq(told, [
    "named, migrated: taken 1 1", "named, alone: taken 1 1", "not named, migrated: taken 1 0",
    "not named, alone: taken 1 0",
  ])
}

///|
async test "a renamed end of a merged relation: the links are there under the old name (SQLite)" {
  rer_run_merged()
}

///|
async test "a renamed end of a merged relation: the links are there under the old name (PostgreSQL)" {
  let _ : Unit = @driver.with_isolated_pg_db("merged_end_renamed", async fn(
    pg,
  ) {
    rer_run_merged(pg~)
  })
}

///|
async test "a renamed end of a relation: what is kept, and by which statement (SQLite)" {
  rer_run()
}

///|
async test "a renamed end of a relation: what is kept, and by which statement (PostgreSQL)" {
  let _ : Unit = @driver.with_isolated_pg_db("relation_end_renamed", async fn(
    pg,
  ) {
    rer_run(pg~)
  })
}
