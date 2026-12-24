// A name in the database has one owner. `setup` and a migration refuse a schema
// of which two things would have one name before they make anything, and a
// migration refuses to put a new record's rows into a table that was there
// before and is somebody else's.

///|
/// `Item`, whose number has two digits after the point when `finer`, and the
/// entities and relations of a later version.
fn oon_controller(
  driver : &@driver.DatabaseDriver,
  entities~ : Array[@core.Entity] = [],
  relations~ : Array[@core.Relation] = [],
  finer~ : Bool = false,
) -> @runtime.Controller raise Error {
  let number = if finer {
    @core.Property::decimal("n", precision=12, scale=2, nullable=true)
  } else {
    @core.Property::int("n", nullable=true)
  }
  @computations.new_controller(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "oon",
        entities=[@core.Entity::new("Item", properties=[number]), ..entities],
        relations~,
      ),
    ]),
    driver,
  )
}

///|
async fn oon_install(ctrl : @runtime.Controller) -> Unit raise Error {
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
}

///|
fn oon_entity(
  name : String,
  constraints~ : Array[@core.UniqueConstraint] = [],
) -> @core.Entity {
  @core.Entity::new(
    name,
    properties=[@core.Property::string("label", nullable=true)],
    constraints~,
  )
}

///|
/// "done", or what the error says.
async fn oon_outcome(run : async () -> Unit raise Error) -> String {
  try {
    run()
    "done"
  } catch {
    MigrationError::Storage(Unsupported(reason)) => "refused: " + reason
    @runtime.RuntimeError::Storage(Unsupported(reason)) => "refused: " + reason
    MigrationError::DialectCapability(reason~, ..) => "refused: " + reason
    err => "failed: " + @debug.to_string(err)
  }
}

///|
/// The names of the tables, views and indexes in the database.
async fn oon_names(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let sql = match driver.dialect() {
    Sqlite => "SELECT name FROM sqlite_master ORDER BY name"
    Postgres =>
      "SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' ORDER BY c.relname"
  }
  driver
  .query(sql, [])
  .map(row => {
    match row.get_at(0) {
      Some(Text(name)) => name
      other => @debug.to_string(other)
    }
  })
}

///|
async test "two things of a schema with one name in the database are refused before anything is made" {
  let unique = @core.UniqueConstraint::new("by_label", ["label"])
  let index = @storage.managed_unique_index_name("Foo", "by_label", ["label"])
  let owner = @core.Relation::new(
    name=Some("Owns"),
    source="Foo",
    source_property="owner",
    target="Item",
    target_property="foos",
    cardinality=ManyToOne,
  )
  let pairs = @core.Relation::new(
    name=Some("Pair"),
    source="Foo",
    source_property="items",
    target="Item",
    target_property="foos",
    cardinality=ManyToMany,
  )
  let with_column = @core.Entity::new("Foo", properties=[
    @core.Property::string("fk_owner_id", nullable=true),
  ])
  let with_cases = @core.Entity::new("Foo", properties=[
    @core.Property::string("label", nullable=true),
    @core.Property::string("Label", nullable=true),
  ])
  // what it is, the declarations, what the error has to name
  let cases = [
    (
      "a table and a unique index",
      [oon_entity("Foo", constraints=[unique]), oon_entity(index)],
      [],
      ["'\{index}'", "entity 'Foo'", "entity '\{index}'"],
    ),
    (
      // A number SQLite does not have: that table cannot be made there, and
      // still the names are looked at first.
      "a unique index of a table with a number the database may not have",
      [
        @core.Entity::new(
          "Foo",
          properties=[
            @core.Property::string("label", nullable=true),
            @core.Property::decimal(
              "wide",
              precision=20,
              scale=2,
              nullable=true,
            ),
          ],
          constraints=[unique],
        ),
        oon_entity(index),
      ],
      [],
      ["'\{index}'", "entity 'Foo'", "entity '\{index}'"],
    ),
    (
      "a table and a primary key",
      [oon_entity("Foo"), oon_entity("Foo_pkey")],
      [],
      ["entity 'Foo'", "entity 'Foo_pkey'"],
    ),
    (
      "a table and the unique ends of links",
      [oon_entity("Foo"), oon_entity("rel_Pair_source_id_target_id_key")],
      [pairs],
      ["relation 'Pair'", "entity 'rel_Pair_source_id_target_id_key'"],
    ),
    (
      "a column and a foreign key",
      [with_column],
      [owner],
      ["'fk_owner_id'", "'owner'", "entity 'Foo'"],
    ),
    (
      "two columns",
      [with_cases],
      [],
      ["column of 'label'", "column of 'Label'", "entity 'Foo'"],
    ),
  ]
  iskm_on_both("one_owner_setup", async fn(driver) {
    let before = oon_names(driver)
    for case in cases {
      let (what, entities, relations, named) = case
      let ctrl = oon_controller(driver, entities~, relations~)
      for
        run in [
          async fn() raise Error { ctrl.setup() },
          async fn() raise Error { oon_install(ctrl) },
        ] {
        let outcome = oon_outcome(run)
        assert_eq(
          (
            what,
            outcome.has_prefix("refused: "),
            named.filter(part => !outcome.contains(part)),
          ),
          (what, true, []),
        )
        assert_eq((what, oon_names(driver)), (what, before))
      }
    }
  })
  iskm_on_both("one_owner_migrate", async fn(driver) {
    oon_install(oon_controller(driver))
    let before = oon_names(driver)
    for case in cases {
      let (what, entities, relations, named) = case
      let ctrl = oon_controller(driver, entities~, relations~)
      let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
      assert_eq(
        (
          what,
          outcome.has_prefix("refused: "),
          named.filter(part => !outcome.contains(part)),
        ),
        (what, true, []),
      )
      assert_eq((what, oon_names(driver)), (what, before))
    }
  })
}

///|
async test "a declaration without a table of its own takes no name" {
  let filtered = (name : String) => {
    @core.Entity::new(
      name,
      filtered=Some(
        @core.FilteredEntitySpec::new(
          base_entity="Item",
          match_exp=@core.BoolExp::atom("n", IsNotNull),
        ),
      ),
    )
  }
  let relation = (
    name : String,
    source : String,
    source_property : String,
    cardinality : @core.Cardinality,
  ) => {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property~,
      target="Item",
      target_property="of_\{source_property}",
      cardinality~,
    )
  }
  let cases = [
    (
      "a foreign key beside a table",
      [oon_entity("rel_owner")],
      [relation("owner", "rel_owner", "a", ManyToOne)],
    ),
    (
      "two foreign keys",
      [oon_entity("Foo")],
      [
        relation("Owner", "Foo", "a", ManyToOne),
        relation("owner", "Foo", "b", ManyToOne),
      ],
    ),
    ("a filtered entity beside its base", [filtered("item")], []),
    (
      "a filtered entity beside links",
      [filtered("rel_Pair")],
      [relation("Pair", "Item", "a", ManyToMany)],
    ),
  ]
  for case in cases {
    let (what, entities, relations) = case
    for from_the_start in [true, false] {
      iskm_on_both("one_owner_no_table", async fn(driver) {
        let ctrl = oon_controller(driver, entities~, relations~)
        let outcome = oon_outcome(async fn() raise Error {
          if from_the_start {
            oon_install(ctrl)
          } else {
            oon_install(oon_controller(driver))
            upk_migrate(ctrl)
          }
          let writer = ctrl.test_writer(@test_support.TestCap::mint())
          let _ = writer.create_fact("Item", Map([("n", Int(1L))]))
        })
        assert_eq((what, outcome), (what, "done"))
      })
    }
  }
}

///|
async test "no entity can have the name of anything setup makes" {
  let friends = @core.Relation::new(
    name=Some("Knows"),
    source="Foo",
    source_property="friends",
    target="Foo",
    target_property="friends",
    cardinality=ManyToMany,
    is_symmetric=true,
  )
  let ranked = @core.Relation::new(
    name=Some("P".repeat(56)),
    source="Foo",
    source_property="item",
    target="Item",
    target_property="foos",
    cardinality=ManyToOne,
    properties=[@core.Property::int("rank", nullable=true)],
  )
  let owner = @core.Relation::new(
    name=Some("Owns"),
    source="Foo",
    source_property="owner",
    target="Item",
    target_property="owned",
    cardinality=OneToOne,
  )
  let entities = [
    oon_entity("Foo", constraints=[
      @core.UniqueConstraint::new("by_label", ["label"]),
    ]),
    oon_entity("E".repeat(61)),
  ]
  let relations = [friends, ranked, owner]
  iskm_on_both("one_owner_all_names", async fn(driver) {
    oon_controller(driver, entities~, relations~).setup()
    let names = oon_names(driver)
    let free : Array[String] = []
    for name in names {
      // SQLite's own names for unnamed indexes, and what comes with a table of
      // the framework's, which has the table's name in front.
      if name.has_prefix("sqlite_") ||
        (name.has_prefix("_") && name.has_suffix("_pkey")) {
        continue
      }
      let taken = try {
        oon_controller(
          driver,
          entities=[..entities, @core.Entity::new(name, properties=[])],
          relations~,
        ).setup()
        false
      } catch {
        @core.SchemaError::DuplicateName(..)
        | @core.SchemaError::ConflictingDeclaration(..)
        | @runtime.RuntimeError::Storage(Unsupported(_)) => true
        err => fail("\{name}: \{@debug.to_string(err)}")
      }
      // The event entity is the application's to declare.
      if !taken && name != @core.interaction_event_entity_name {
        free.push(name)
      }
    }
    assert_eq(free, [])
    assert_true(names.length() > 15)
  })
  // Nor of anything a migration makes, or a migration of an earlier version made.
  iskm_on_both("one_owner_all_names_migrated", async fn(driver) {
    oon_install(oon_controller(driver))
    upk_migrate(oon_controller(driver, entities~, relations~))
    let names = [..oon_names(driver), "rel_Knows_src_idx", "rel_Knows_tgt_idx"]
    let free : Array[String] = []
    for name in names {
      // An entity's table has a shorter name than its own from 64 on.
      if name.has_prefix("sqlite_") ||
        name.length() > 63 ||
        (name.has_prefix("_") && name.has_suffix("_pkey")) ||
        name == @core.interaction_event_entity_name {
        continue
      }
      let taken = try {
        require_distinct_physical_names(
          oon_controller(
            driver,
            entities=[..entities, @core.Entity::new(name, properties=[])],
            relations~,
          ).storage(@kernel.Cap::mint()),
        )
        false
      } catch {
        @core.SchemaError::DuplicateName(..)
        | @core.SchemaError::ConflictingDeclaration(..)
        | MigrationError::Storage(Unsupported(_)) => true
        err => fail("\{name}: \{@debug.to_string(err)}")
      }
      if !taken {
        free.push(name)
      }
    }
    assert_eq(free, [])
    assert_true(names.contains("uq_sym_rel_Knows"))
    // The names of its indexes are alike up to the 63rd byte.
    require_distinct_physical_names(
      oon_controller(driver, entities~, relations=[
        @core.Relation::new(
          name=Some("L".repeat(59)),
          source="Foo",
          source_property="items",
          target="Item",
          target_property="foos",
          cardinality=ManyToMany,
        ),
      ]).storage(@kernel.Cap::mint()),
    )
  })
}

///|
test "no entity can have the name of a table the framework makes" {
  let free = [
    @storage.postgres_id_sequence_name,
    @storage.real_dictionary_table_name,
    @storage.dispatch_idempotency_table_name,
    @async_computations.outbox_table_name,
    @async_computations.scheduled_trigger_table_name,
    migration_lock_table_name,
    migration_manifest_table_name,
    migration_op_log_table_name,
    migration_run_state_table_name,
    migration_shadow_table_prefix + "Item",
  ].filter(name => {
    try {
      let _ = @core.Schema::new(entities=[
        @core.Entity::new(name, properties=[]),
      ])
      true
    } catch {
      @core.SchemaError::ConflictingDeclaration(..)
      | @core.SchemaError::InvalidIdentifier(..) => false
      _ => true
    }
  })
  assert_eq(free, [])
}
