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
  @runtime.Controller::new(schema, db)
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
          let ctrl = @runtime.Controller::new(old, db)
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
          upk_migrate(@runtime.Controller::new(new, db))
        })
        let after_migration = rer_links(db, new)
        close(db)
        // Without the engine.
        let db = install()
        let alone = rer_told(async fn() raise Error {
          @runtime.Controller::new(new, db).setup()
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
        let ctrl = @runtime.Controller::new(new, db)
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
