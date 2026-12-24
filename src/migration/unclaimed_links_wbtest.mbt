// A relation, an end of one or an input of a merged one has another name in the next
// version. The links stay in the database, and would not be read any more. On SQLite and on
// PostgreSQL.

///|
/// One thing that is renamed. `relations` are those before it and after it, in the same
/// order; `counted` is the place of the one Person.n counts.
priv struct UclCase {
  label : String
  relations : (Bool) -> Array[@core.Relation]
  /// What is asked for, and what can take the links. `None`: nothing is asked for.
  asked : (String, String)?
  counted : Int32
  entries : Int64
}

///|
fn ucl_rel(
  name : String?,
  source_property : String,
  target_property : String,
  cardinality : @core.Cardinality,
  source~ : String = "Doc",
  noted~ : Bool = false,
  is_symmetric~ : Bool = false,
) -> @core.Relation {
  @core.Relation::new(
    name~,
    source~,
    source_property~,
    target="Person",
    target_property~,
    cardinality~,
    is_symmetric~,
    properties=if noted {
      [@core.Property::string("note", nullable=true)]
    } else {
      []
    },
  )
}

///|
fn ucl_merged(
  name : String,
  input_relations : Array[String],
  end~ : String = "all",
) -> @core.Relation {
  @core.Relation::merged(
    name~,
    input_relations~,
    source="Doc",
    source_property="\{end}_of",
    target="Person",
    target_property="\{end}_by",
    cardinality=ManyToMany,
    common_properties=[@core.Property::string("note", nullable=true)],
  )
}

///|
fn ucl_cases() -> Array[UclCase] {
  let one = (label, asked, before, after) => {
    label,
    relations: new => [if new { after } else { before }],
    asked,
    counted: 0,
    entries: 2L,
  }
  let input = (name, noted) => {
    ucl_rel(Some(name), "\{name}_a", "\{name}_b", ManyToMany, noted~)
  }
  let filtered = name => {
    @core.Relation::filtered(
      name~,
      base_relation="RelA",
      source="Doc",
      source_property="f_a",
      target="Person",
      target_property="f_b",
      cardinality=ManyToMany,
      match_exp=@core.BoolExp::atom("note", IsNotNull),
    )
  }
  let named = (new, before, after) => if new { after } else { before }
  [
    one(
      "an end of n:n",
      Some(("Doc_keeper_docs_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", ManyToMany),
      ucl_rel(None, "owner", "docs", ManyToMany),
    ),
    one(
      "the name of n:n",
      Some(("Old", "New")),
      ucl_rel(Some("Old"), "owner", "docs", ManyToMany),
      ucl_rel(Some("New"), "owner", "docs", ManyToMany),
    ),
    one(
      "an end of n:1 with properties",
      Some(("Doc_keeper_docs_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", ManyToOne, noted=true),
      ucl_rel(None, "owner", "docs", ManyToOne, noted=true),
    ),
    one(
      "an end of a relation of a filtered entity",
      Some(("OpenDoc_keeper_docs_Person", "OpenDoc_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", ManyToMany, source="OpenDoc"),
      ucl_rel(None, "owner", "docs", ManyToMany, source="OpenDoc"),
    ),
    one(
      "an end of a symmetric relation",
      Some(("Person_keeper_keeper_Person", "Person_friends_friends_Person")),
      ucl_rel(
        None,
        "keeper",
        "keeper",
        ManyToMany,
        source="Person",
        is_symmetric=true,
      ),
      ucl_rel(
        None,
        "friends",
        "friends",
        ManyToMany,
        source="Person",
        is_symmetric=true,
      ),
    ),
    one(
      "an end of n:1",
      Some(("Doc_keeper_docs_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", ManyToOne),
      ucl_rel(None, "owner", "docs", ManyToOne),
    ),
    one(
      "an end of n:1 that has a name",
      Some(("Owns", "Owns")),
      ucl_rel(Some("Owns"), "keeper", "docs", ManyToOne),
      ucl_rel(Some("Owns"), "owner", "docs", ManyToOne),
    ),
    one(
      "the other end of n:1",
      Some(("Doc_owner_keeper_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "owner", "keeper", ManyToOne),
      ucl_rel(None, "owner", "docs", ManyToOne),
    ),
    one(
      "an end of 1:1",
      Some(("Doc_keeper_docs_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", OneToOne),
      ucl_rel(None, "owner", "docs", OneToOne),
    ),
    one(
      "the end of 1:n that has the column",
      Some(("Doc_owner_keeper_Person", "Doc_owner_docs_Person")),
      ucl_rel(None, "owner", "keeper", OneToMany),
      ucl_rel(None, "owner", "docs", OneToMany),
    ),
    one(
      "an end of n:1 of a merged entity",
      Some(("Paper_keeper_docs_Person", "Paper_owner_docs_Person")),
      ucl_rel(None, "keeper", "docs", ManyToOne, source="Paper"),
      ucl_rel(None, "owner", "docs", ManyToOne, source="Paper"),
    ),
    {
      label: "an input, where the merged one is counted",
      relations: new => {
        let a = input(named(new, "RelA", "RelZ"), true)
        [a, input("RelB", false), ucl_merged("Links", [a.name, "RelB"])]
      },
      asked: Some(("RelA", "RelZ")),
      counted: 2,
      entries: 2L,
    },
    {
      label: "an end of an input, where the input is counted",
      relations: new => {
        let a = ucl_rel(
          None,
          named(new, "keeper", "owner"),
          "docs",
          ManyToMany,
          noted=true,
        )
        [a, input("RelB", false), ucl_merged("Links", [a.name, "RelB"])]
      },
      asked: Some(("Doc_keeper_docs_Person", "Doc_owner_docs_Person")),
      counted: 0,
      entries: 2L,
    },
    {
      label: "an input of an input",
      relations: new => {
        let a = input(named(new, "RelA", "RelZ"), true)
        [
          a,
          input("RelB", false),
          input("RelC", false),
          ucl_merged("Links", [a.name, "RelB"]),
          ucl_merged("AllLinks", ["Links", "RelC"], end="more"),
        ]
      },
      asked: Some(("RelA", "RelZ")),
      counted: 4,
      entries: 2L,
    },
    {
      label: "what a filtered input is of",
      relations: new => {
        let a = input(named(new, "RelA", "RelZ"), true)
        let f = @core.Relation::filtered(
          name="RelF",
          base_relation=a.name,
          source="Doc",
          source_property="f_a",
          target="Person",
          target_property="f_b",
          cardinality=ManyToMany,
          match_exp=@core.BoolExp::atom("note", IsNotNull),
        )
        [a, input("RelB", false), f, ucl_merged("Links", ["RelF", "RelB"])]
      },
      asked: Some(("RelA", "RelZ")),
      counted: 3,
      entries: 2L,
    },
    {
      label: "a filtered input",
      relations: new => {
        let f = filtered(named(new, "RelF", "RelG"))
        [
          input("RelA", true),
          input("RelB", false),
          f,
          ucl_merged("Links", [f.name, "RelB"]),
        ]
      },
      asked: None,
      counted: 3,
      entries: 0L,
    },
    {
      label: "a merged relation",
      relations: new => {
        [
          input("RelA", true),
          input("RelB", false),
          ucl_merged(named(new, "Links", "Bonds"), ["RelA", "RelB"]),
        ]
      },
      asked: Some(("Links", "Bonds")),
      counted: 0,
      entries: 4L,
    },
    {
      label: "a merged relation of a filtered one",
      relations: new => {
        [
          input("RelA", true),
          input("RelB", false),
          filtered("RelF"),
          ucl_merged(named(new, "Links", "Bonds"), ["RelF", "RelB"]),
        ]
      },
      asked: Some(("Links", "Bonds")),
      counted: 3,
      entries: 4L,
    },
  ]
}

///|
fn ucl_controller(
  driver : &@driver.DatabaseDriver,
  of : UclCase,
  new : Bool,
) -> @runtime.Controller raise Error {
  let who = @core.Property::string("who", nullable=true)
  let relations = (of.relations)(new)
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ucl",
      entities=[
        @core.Entity::new("Doc", properties=[who]),
        @core.Entity::filtered(
          "OpenDoc",
          base_entity="Doc",
          match_exp=@core.BoolExp::atom("who", IsNotNull),
        ),
        @core.Entity::new("Note", properties=[who]),
        @core.Entity::new("Memo", properties=[who]),
        @core.Entity::merged("Paper", input_entities=["Note", "Memo"], common_properties=[
          who,
        ]),
        @core.Entity::new("Person", properties=[
          who,
          @core.Property::int("n", nullable=true),
          @core.Property::int("mine", nullable=true),
        ]),
      ],
      relations~,
      computation_bindings=[
        @core.ComputationBinding::new(
          target=Property(record="Person", property="n"),
          spec=Count(
            @core.CountSpec::new(record_name=relations[of.counted].name),
          ),
        ),
        // By the end the person has, whatever the relation and its other end are called.
        @core.ComputationBinding::new(
          target=Property(record="Person", property="mine"),
          spec=Count(
            @core.CountSpec::new(
              record_name=relations[0].source,
              property_name=Some(relations[0].target_property),
            ),
          ),
        ),
      ],
    ),
  ])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(@computations.ComputationCallbacks::new()),
    ),
  )
}

///|
/// Links of each relation that has some of its own: d1 to p1 and d2 to p2.
async fn ucl_fill(
  controller : @runtime.Controller,
  of : UclCase,
) -> Unit raise Error {
  let writer = controller.test_writer(@test_support.TestCap::mint())
  for i in ["1", "2"] {
    for entity in ["Doc", "Note", "Person"] {
      let _ = writer.create_fact(
        entity,
        Map([("id", Text(entity + i)), ("who", Text("w"))]),
      )
    }
  }
  for relation in (of.relations)(false) {
    guard relation.merged is None && relation.filtered is None else { continue }
    for i in [("1", "1"), ("2", "2")] {
      let source = match relation.source {
        "OpenDoc" => "Doc" + i.0
        "Paper" => "Note" + i.0
        "Person" => "Person1"
        entity => entity + i.0
      }
      // Of the symmetric one there is one link of a person with itself.
      let _ = writer.create_relation(
        relation.name,
        source,
        "Person" + i.1,
        properties=if relation.properties.is_empty() {
          Map([])
        } else {
          Map([("note", Text("kept"))])
        },
      )
    }
  }
}

///|
/// The links of all relations, by their place in the schema, as they are read from
/// themselves and from both ends, and what is counted.
async fn ucl_read(
  controller : @runtime.Controller,
  of : UclCase,
  new : Bool,
) -> Array[String] raise Error {
  let out = []
  for at, relation in (of.relations)(new) {
    let links = controller
      .find_relations(relation.name)
      .map(l => {
        "\{@debug.to_string(l.get("source_id"))}>\{@debug.to_string(l.get("target_id"))} \{@debug.to_string(l.get("note"))}"
      })
    links.sort()
    let mut far = 0
    for
      end in [
        (relation.source, relation.source_property),
        (relation.target, relation.target_property),
      ] {
      for
        row in controller.find_records(
          end.0,
          query=Tree(fields=["id"], relations=[
            @storage.RelationQuery::new(end.1, fields=["id"]),
          ]),
        ) {
        far += match row.relations.get(end.1) {
          Some(One(Some(_))) => 1
          Some(Many(list)) => list.length()
          _ => 0
        }
      }
    }
    out.push("\{at}: \{links.length()} \{far} \{links.join(", ")}")
  }
  let n = controller
    .find_records("Person")
    .map(p => {
      "\{@debug.to_string(p.get("id"))} \{@debug.to_string(p.get("n"))} \{@debug.to_string(p.get("mine"))}"
    })
  n.sort()
  out..append(n)
}

///|
async fn ucl_migrate(
  next : @runtime.Controller,
  decide : (String, Array[String], Int64) -> UnclaimedLinksDecision?,
  batch_size? : Int32,
) -> MigrationPlan raise MigrationError {
  let engine = MigrationEngine::new()
  let diff = engine.generate_migration_diff(next)
  let decisions = exec_test_build_decisions(diff)
  for requirement in diff.required_decisions {
    if requirement
      is UnclaimedLinks(relation~, rename_to~, entries~, reason~, ..) &&
      decide(relation, rename_to, entries) is Some(decision) {
      decisions.push(UnclaimedLinks(relation~, decision~, reason~))
    }
  }
  engine.migrate(
    next,
    options=MigrationOptions::new(
      approved_diff=Some(approve_migration_diff(diff, decisions)),
      batch_size~,
    ),
  )
}

///|
async fn ucl_empty(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  if driver.dialect() is Postgres {
    rrk_empty(driver)
    return
  }
  let _ = driver.execute("PRAGMA foreign_keys = OFF", [])
  for table in introspect_database_catalog(driver).tables.keys() {
    let _ = driver.execute("DROP TABLE \"\{table}\"", [])
  }
  let _ = driver.execute("PRAGMA foreign_keys = ON", [])
}

///|
/// Installs the version before with its links, and gives what is read of them.
async fn ucl_begin(
  driver : &@driver.DatabaseDriver,
  of : UclCase,
) -> Array[String] raise Error {
  ucl_empty(driver)
  let before = ucl_controller(driver, of, false)
  let _ = MigrationEngine::new().setup(
    before,
    options=SetupMigrationOptions::install(),
  )
  ucl_fill(before, of)
  ucl_read(before, of, false)
}

///|
async test "links under another name are asked for, and go over to it" {
  iskm_on_both("ucl_renamed", async fn(driver) {
    for of in ucl_cases() {
      for batch_size in ([None, Some(1)] : Array[Int32?]) {
        let read = ucl_begin(driver, of)
        let next = ucl_controller(driver, of, true)
        let asked = []
        let plan = ucl_migrate(next, batch_size?, (relation, to, entries) => {
          asked.push((relation, to, entries))
          Some(RenameTo(to=to[0]))
        }) catch {
          err => fail("\{of.label}: \{@debug.to_string(err)}")
        }
        let (expected, settled) : (
          Array[(String, Array[String], Int64)],
          Array[SettledUnclaimedLinks],
        ) = match of.asked {
          Some((relation, to)) =>
            (
              [(relation, [to], of.entries)],
              [{ relation, decision: RenameTo(to~), entries: of.entries, }],
            )
          None => ([], [])
        }
        assert_eq((of.label, asked), (of.label, expected))
        assert_eq((of.label, plan.unclaimed_links), (of.label, settled))
        assert_eq((of.label, ucl_read(next, of, true)), (of.label, read))
        // What is new is as if it had always been there.
        let _ = MigrationEngine::new().setup(ucl_controller(driver, of, true))
        assert_eq(
          (
            of.label,
            @unclaimed_rows.left_behind(
              driver.dialect(),
              (sql, params) => driver.query(sql, params),
              next.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
            ),
          ),
          (of.label, []),
        )
      }
    }
  })
}

///|
/// What a refusal says of the links, or that there is none.
async fn ucl_refused(work : async () -> Unit raise Error) -> String {
  work() catch {
    MigrationError::UnclaimedLinks(found~, ..) =>
      return found.map(l => "\{l.relation} \{l.entries}").join("; ")
    @runtime.RuntimeError::UnclaimedRows(found~, ..) => return found.join("; ")
    err => return @debug.to_string(err)
  }
  "ok"
}

///|
async test "links that nobody has decided on stop the migration, and those discarded are gone" {
  iskm_on_both("ucl_discarded", async fn(driver) {
    for of in ucl_cases() {
      guard of.asked is Some((relation, to)) else { continue }
      for batch_size in ([None, Some(1)] : Array[Int32?]) {
        let read = ucl_begin(driver, of)
        let next = ucl_controller(driver, of, true)
        assert_eq(
          (
            of.label,
            ucl_refused(() => {
              let _ = ucl_migrate(next, batch_size?, (_, _, _) => None)
            }),
          ),
          (of.label, "\{relation} \{of.entries}"),
        )
        // Nothing has begun: the version before goes on, and reads what it read.
        assert_true(load_unfinished_migration_run(driver) is None)
        let before = ucl_controller(driver, of, false)
        let _ = MigrationEngine::new().setup(before)
        assert_eq((of.label, ucl_read(before, of, false)), (of.label, read))
        // Neither do they go to a relation that cannot take them, nor other than counted.
        for
          wrong in (
            [RenameTo(to="Nobody"), Discard(entries=1L)] :
            Array[UnclaimedLinksDecision]) {
          assert_true(
            ucl_refused(() => {
              let _ = ucl_migrate(next, batch_size?, (_, _, _) => Some(wrong))
            }).contains("InvalidApprovedDiff"),
          )
        }
        let plan = ucl_migrate(next, batch_size?, (_, _, entries) => {
          Some(Discard(entries~))
        }) catch {
          err => fail("\{of.label}: \{@debug.to_string(err)}")
        }
        assert_eq(
          (of.label, plan.unclaimed_links),
          (
            of.label,
            [
              {
                relation,
                decision: Discard(entries=of.entries),
                entries: of.entries,
              },
            ],
          ),
        )
        let left = ucl_read(next, of, true)
        let at = (of.relations)(true).search_by(r => r.name == to).unwrap()
        assert_eq((of.label, left[at]), (of.label, "\{at}: 0 0 "))
        // What was counted is counted anew.
        let counted = next
          .find_relations((of.relations)(true)[of.counted].name)
          .length()
        for person in next.find_records("Person") {
          assert_eq(
            (of.label, person.get("n")),
            (of.label, Some(Int(counted.to_int64()))),
          )
          assert_eq((of.label, person.get("mine")), (of.label, Some(Int(0L))))
        }
        for entity in ["Doc", "Note", "Person"] {
          assert_eq(next.find_records(entity).length(), 2)
        }
        assert_eq(
          (
            of.label,
            @unclaimed_rows.left_behind(
              driver.dialect(),
              (sql, params) => driver.query(sql, params),
              next.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
            ),
          ),
          (of.label, []),
        )
      }
    }
  })
}

///|
async test "a database without a manifest is not taken for one of a schema that would not read its links" {
  iskm_on_both("ucl_no_manifest", async fn(driver) {
    for of in ucl_cases() {
      ucl_empty(driver)
      let before = ucl_controller(driver, of, false)
      before.setup()
      ucl_fill(before, of)
      let read = ucl_read(before, of, false)
      // The other table of the framework there is no work for yet.
      ensure_framework_tables(before.storage(@kernel.Cap::mint()), driver)
      // It starts again as it is.
      before.setup()
      let next = ucl_controller(driver, of, true)
      let set_up = ucl_refused(() => next.setup())
      let attached = ucl_refused(() => next.setup_with_mode(Attach))
      let recorded = ucl_refused(() => {
        let _ = MigrationEngine::new().create_migration_baseline(next)
      })
      // Another name of the other end leaves the column as it is.
      if of.asked is None || of.label == "the other end of n:1" {
        assert_eq(
          (of.label, set_up, attached, recorded),
          (of.label, "ok", "ok", "ok"),
        )
        assert_eq(ucl_read(next, of, true), read)
        continue
      }
      let found = @unclaimed_rows.left_behind(
        driver.dialect(),
        (sql, params) => driver.query(sql, params),
        next.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
      )
      assert_eq(found.map(r => r.entries), [of.entries])
      assert_eq((of.label, set_up), (of.label, found[0].text()))
      assert_eq((of.label, attached), (of.label, found[0].text()))
      assert_true(recorded.has_suffix(" \{of.entries}"))
      assert_true(load_migration_manifest(driver) is None)
      // The way it tells of is open.
      let _ = MigrationEngine::new().create_migration_baseline(before)
      let _ = ucl_migrate(next, (_, to, _) => Some(RenameTo(to=to[0])))
      assert_eq((of.label, ucl_read(next, of, true)), (of.label, read))
    }
  })
}

///|
async test "rows of an input of a merged entity are not left under a name nothing has" {
  iskm_on_both("ucl_entities", async fn(driver) {
    let version = (name : String) => {
      let who = @core.Property::string("who", nullable=true)
      @runtime.Controller::new(
        @core.Schema::compile([
          @core.SchemaModule::new("ucl", entities=[
            @core.Entity::new(name, properties=[who]),
            @core.Entity::new("Memo", properties=[who]),
            @core.Entity::merged("Paper", input_entities=[name, "Memo"], common_properties=[
              who,
            ]),
          ]),
        ]),
        driver,
      )
    }
    let before = version("Note")
    before.setup()
    let writer = before.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact("Note", Map([("id", Text("a"))]))
    let next = version("Remark")
    let text = "1 row of 'Note' in the table '\{before.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()).get_entity("Paper").unwrap().table_name}'"
    assert_eq(ucl_refused(() => next.setup()), text)
    assert_eq(
      ucl_refused(() => {
        let _ = MigrationEngine::new().create_migration_baseline(next)
      }),
      "Note 1",
    )
    let _ = MigrationEngine::new().create_migration_baseline(before)
    assert_true(
      ucl_refused(() => {
        let _ = ucl_migrate(next, (_, _, _) => None)
      }).contains("PhysicalLayoutChange"),
    )
    assert_eq(before.find_records("Note").length(), 1)
  })
}

///|
/// What a relation is made of changes, not its name.
fn ucl_other_kinds() -> Array[(String, (Bool) -> Array[@core.Relation], String)] {
  let input = name => {
    ucl_rel(Some(name), "\{name}_a", "\{name}_b", ManyToMany, noted=true)
  }
  let three = [input("RelA"), input("RelB"), input("RelC")]
  let plain = ucl_rel(Some("Links"), "all_of", "all_by", ManyToMany, noted=true)
  let merged = ucl_merged("Links", ["RelA", "RelB"])
  let two = ["RelB", "RelC"]
  let all = ["RelA", "RelB", "RelC"]
  [
    (
      "an input that is none any more",
      new => [..three, ucl_merged("Links", if new { two } else { all })],
      "RelA 2",
    ),
    (
      "one that becomes an input",
      new => [..three, ucl_merged("Links", if new { all } else { two })],
      "RelA 2",
    ),
    (
      "a merged one that is plain",
      new => [..three, if new { plain } else { merged }],
      "PhysicalLayoutChange",
    ),
    (
      "a plain one that is merged",
      new => [..three, if new { merged } else { plain }],
      "PhysicalLayoutChange",
    ),
    (
      "n:n that is n:1",
      new => {
        [
          ucl_rel(
            Some("Owns"),
            "owner",
            "docs",
            if new {
              ManyToOne
            } else {
              ManyToMany
            },
          ),
        ]
      },
      "PhysicalLayoutChange",
    ),
  ]
}

///|
async test "links are not lost where a relation of the same name is made of others" {
  iskm_on_both("ucl_other_kinds", async fn(driver) {
    for kind in ucl_other_kinds() {
      let (label, relations, refused) = kind
      let of : UclCase = {
        label,
        relations,
        asked: None,
        counted: 0,
        entries: 2L,
      }
      let read = ucl_begin(driver, of)
      let next = ucl_controller(driver, of, true)
      let outcome = ucl_refused(() => {
        let _ = ucl_migrate(next, (_, _, _) => None)
      })
      assert_true(outcome.has_prefix(refused), msg="\{label}: \{outcome}")
      let before = ucl_controller(driver, of, false)
      let _ = MigrationEngine::new().setup(before)
      assert_eq((label, ucl_read(before, of, false)), (label, read))
    }
  })
}

///|
async test "links that come while a migration has stopped go over too, or stop it" {
  iskm_on_both("ucl_meanwhile", async fn(driver) {
    for of in ucl_cases() {
      guard of.asked is Some((relation, to)) && of.entries == 2L else {
        continue
      }
      let _ = ucl_begin(driver, of)
      let next = ucl_controller(driver, of, true)
      let engine = MigrationEngine::new()
      let diff = engine.generate_migration_diff(next)
      let approve = (decision : UnclaimedLinksDecision?) => {
        let decisions = exec_test_build_decisions(diff)
        if decision is Some(decision) {
          decisions.push(UnclaimedLinks(relation~, decision~, reason="test"))
        }
        approve_migration_diff(diff, decisions)
      }
      // One fewer than there are, as if it had come after the diff was approved.
      for
        decision in (
          [None, Some(Discard(entries=1L))] : Array[UnclaimedLinksDecision?]) {
        let previous = load_migration_manifest(driver).unwrap()
        assert_eq(
          (
            of.label,
            ucl_refused(() => {
              @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
                tx,
              ) {
                let _ = settle_links_in_tx(
                  tx,
                  next.storage(@kernel.Cap::mint()),
                  previous,
                  engine.build_manifest(next.schema),
                  approve(decision),
                )
              })
            }),
          ),
          (of.label, "\{relation} 2"),
        )
      }
      let approved_diff = Some(approve(Some(RenameTo(to~))))
      let stopped = ucl_refused(() => {
        let _ = engine.migrate(
          next,
          options=MigrationOptions::new(
            approved_diff~,
            fault_injector=Some(
              MigrationFaultInjector::at_point(AfterSchemaApplied),
            ),
          ),
        )
      })
      assert_true(stopped.contains("FaultInjected"))
      // The version before still gets in, and links a third pair.
      let before = ucl_controller(driver, of, false)
      let _ = engine.setup(before)
      let writer = before.test_writer(@test_support.TestCap::mint())
      for entity in ["Doc", "Note", "Person"] {
        let _ = writer.create_fact(
          entity,
          Map([("id", Text(entity + "3")), ("who", Text("w"))]),
        )
      }
      let declared = (of.relations)(false)
        .iter()
        .find_first(r => r.name == relation)
        .unwrap()
      let source = match declared.source {
        "OpenDoc" => "Doc3"
        "Paper" => "Note3"
        entity => entity + "3"
      }
      let _ = writer.create_relation(relation, source, "Person3")
      let read = ucl_read(before, of, false)
      let plan = engine.migrate(
        next,
        options=MigrationOptions::new(approved_diff~),
      )
      assert_eq(
        (of.label, plan.unclaimed_links),
        (of.label, [{ relation, decision: RenameTo(to~), entries: 3L, }]),
      )
      assert_eq((of.label, ucl_read(next, of, true)), (of.label, read))
    }
  })
}

///|
async test "links of another model that is kept in the same database are not asked about" {
  iskm_on_both("ucl_beside", async fn(driver) {
    let version = (left : String, right : String) => {
      let who = @core.Property::string("who", nullable=true)
      @runtime.Controller::new(
        @core.Schema::compile([
          @core.SchemaModule::new(
            "ucl",
            entities=[
              @core.Entity::new(left, properties=[who]),
              @core.Entity::new(right, properties=[who]),
            ],
            relations=[
              @core.Relation::new(
                source=left,
                source_property="to",
                target=right,
                target_property="from",
                cardinality=ManyToMany,
              ),
              @core.Relation::new(
                source=left,
                source_property="one",
                target=right,
                target_property="many",
                cardinality=ManyToOne,
              ),
            ],
          ),
        ]),
        driver,
      )
    }
    let first = version("Doc", "Person")
    first.setup()
    let writer = first.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact("Doc", Map([("id", Text("d"))]))
    let _ = writer.create_fact("Person", Map([("id", Text("p"))]))
    for name in ["Doc_to_from_Person", "Doc_one_many_Person"] {
      let _ = writer.create_relation(name, "d", "p")
    }
    version("Ship", "Port").setup()
    first.setup()
    // One end that is of the schema, and they may be links it had.
    assert_eq(
      ucl_refused(() => version("Paper", "Person").setup()),
      "1 link in the table 'rel_Doc_to_from_Person'",
    )
  })
}
