// The ends of a relation are declared the other way round in the next version, or are other
// records. The name of the relation says nothing of it, and neither does its table. On SQLite
// and on PostgreSQL.

///|
priv struct ReaCase {
  label : String
  relations : (Bool) -> Array[@core.Relation]
  outcome : ReaOutcome
  /// What a setup and a baseline say where there is no manifest. Or what is read after them:
  /// then nothing in the database tells that the ends were others.
  without : String
}

///|
/// What the migration makes of the links.
priv enum ReaOutcome {
  /// They are read as before.
  Kept
  /// It is refused, whatever is decided.
  Blocked
  /// They are asked for, and given up.
  GivenUp
}

///|
fn rea_rel(
  name : String?,
  source : (String, String),
  target : (String, String),
  cardinality : @core.Cardinality,
) -> @core.Relation {
  @core.Relation::new(
    name~,
    source=source.0,
    source_property=source.1,
    target=target.0,
    target_property=target.1,
    cardinality~,
  )
}

///|
fn rea_controller(
  driver : &@driver.DatabaseDriver,
  of : ReaCase,
  new : Bool,
) -> @runtime.Controller raise Error {
  let who = @core.Property::string("who", nullable=true)
  @computations.new_controller(
    @core.Schema::compile([
      @core.SchemaModule::new(
        "rea",
        entities=[
          @core.Entity::new("Doc", properties=[who]),
          @core.Entity::new("Person", properties=[who]),
          @core.Entity::new("Team", properties=[who]),
          @core.Entity::filtered(
            "Known",
            base_entity="Person",
            match_exp=@core.BoolExp::atom("who", IsNotNull),
          ),
        ],
        relations=(of.relations)(new),
      ),
    ]),
    driver,
  )
}

///|
/// What each record reads at the ends, by the names of these: the same before and after.
async fn rea_read(
  controller : @runtime.Controller,
  of : ReaCase,
  new : Bool,
) -> String raise Error {
  let out = []
  for relation in (of.relations)(new) {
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
        let far = match row.relations.get(end.1) {
          Some(One(Some(one))) => [one]
          Some(Many(list)) => list
          _ => []
        }
        for other in far {
          out.push(
            "\{row.fields.get("id").bind(@driver.SqlValue::as_text).unwrap_or("")}.\{end.1}=\{other.fields.get("id").bind(@driver.SqlValue::as_text).unwrap_or("")}",
          )
        }
      }
    }
  }
  out.sort()
  out.join(" ")
}

///|
fn rea_cases() -> Array[ReaCase] {
  let one = (label, outcome, without, before, after) => {
    label,
    relations: new => [if new { after } else { before }],
    outcome,
    without,
  }
  let p = (property : String) => ("Person", property)
  let d = (property : String) => ("Doc", property)
  let t = (property : String) => ("Team", property)
  [
    one(
      "self n:n, the other way round",
      Blocked,
      "1 link in the table 'rel_Person_parent_child_Person' | rel_Person_parent_child_Person 1",
      rea_rel(None, p("parent"), p("child"), ManyToMany),
      rea_rel(None, p("child"), p("parent"), ManyToMany),
    ),
    one(
      "self n:n with a name, the other way round",
      Blocked,
      "read as Person1.child=Person2 Person2.parent=Person1",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToMany),
      rea_rel(Some("Kin"), p("child"), p("parent"), ManyToMany),
    ),
    one(
      "self n:n with another name, the other way round",
      Blocked,
      "1 link in the table 'rel_Kin' | rel_Kin 1",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToMany),
      rea_rel(Some("Kin2"), p("child"), p("parent"), ManyToMany),
    ),
    one(
      "self n:n, one end on the other side and the other renamed",
      Blocked,
      "read as Person1.child=Person2 Person2.elder=Person1",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToMany),
      rea_rel(Some("Kin"), p("child"), p("elder"), ManyToMany),
    ),
    one(
      "self 1:1, the other way round",
      Blocked,
      "1 link in the column 'Person.fk_parent_id' | fk_parent_id 1",
      rea_rel(None, p("parent"), p("child"), OneToOne),
      rea_rel(None, p("child"), p("parent"), OneToOne),
    ),
    one(
      "self 1:1 with a name, the other way round",
      Blocked,
      "1 link in the column 'Person.fk_parent_id' | fk_parent_id 1",
      rea_rel(Some("Kin"), p("parent"), p("child"), OneToOne),
      rea_rel(Some("Kin"), p("child"), p("parent"), OneToOne),
    ),
    one(
      "self n:1, the other way round",
      Blocked,
      "1 link in the column 'Person.fk_parent_id' | fk_parent_id 1",
      rea_rel(None, p("parent"), p("child"), ManyToOne),
      rea_rel(None, p("child"), p("parent"), ManyToOne),
    ),
    one(
      "self n:1 with a name, the other way round",
      Blocked,
      "1 link in the column 'Person.fk_parent_id' | fk_parent_id 1",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToOne),
      rea_rel(Some("Kin"), p("child"), p("parent"), ManyToOne),
    ),
    one(
      "self n:1 with a name, declared from the other end",
      Kept,
      "read as before",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToOne),
      rea_rel(Some("Kin"), p("child"), p("parent"), OneToMany),
    ),
    one(
      "self n:1, declared from the other end",
      Blocked,
      "read as before",
      rea_rel(None, p("parent"), p("child"), ManyToOne),
      rea_rel(None, p("child"), p("parent"), OneToMany),
    ),
    one(
      "n:n with a name, another target",
      GivenUp,
      "1 link in the column 'rel_Owns.target_id' to rows of the table 'Person' | rel_Owns.target_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToMany),
      rea_rel(Some("Owns"), d("owner"), t("docs"), ManyToMany),
    ),
    one(
      "n:n with a name, another source",
      GivenUp,
      "1 link in the column 'rel_Owns.source_id' to rows of the table 'Doc' | rel_Owns.source_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToMany),
      rea_rel(Some("Owns"), t("owner"), p("docs"), ManyToMany),
    ),
    one(
      "n:n with a name, declared from the other end",
      Blocked,
      "1 link in the column 'rel_Owns.target_id' to rows of the table 'Person' | rel_Owns.target_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToMany),
      rea_rel(Some("Owns"), p("docs"), d("owner"), ManyToMany),
    ),
    one(
      "n:n, declared from the other end",
      Blocked,
      "1 link in the table 'rel_Doc_owner_docs_Person' | rel_Doc_owner_docs_Person 1",
      rea_rel(None, d("owner"), p("docs"), ManyToMany),
      rea_rel(None, p("docs"), d("owner"), ManyToMany),
    ),
    one(
      "n:n with a name, to a view of the target",
      Kept,
      "read as before",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToMany),
      rea_rel(Some("Owns"), d("owner"), ("Known", "docs"), ManyToMany),
    ),
    one(
      "n:1 with a name, another target",
      Blocked,
      "1 link in the column 'Doc.fk_owner_id' to rows of the table 'Person' | Doc.fk_owner_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToOne),
      rea_rel(Some("Owns"), d("owner"), t("docs"), ManyToOne),
    ),
    one(
      "n:1 with a name, another source",
      Blocked,
      "1 link in the column 'Doc.fk_owner_id' | fk_owner_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToOne),
      rea_rel(Some("Owns"), t("owner"), p("docs"), ManyToOne),
    ),
    one(
      "n:1, another target",
      GivenUp,
      "1 link in the column 'Doc.fk_owner_id' to rows of the table 'Person' | Doc.fk_owner_id 1",
      rea_rel(None, d("owner"), p("docs"), ManyToOne),
      rea_rel(None, d("owner"), t("docs"), ManyToOne),
    ),
    one(
      "n:1 with a name, declared from the other end",
      Kept,
      "read as before",
      rea_rel(Some("Owns"), d("owner"), p("docs"), ManyToOne),
      rea_rel(Some("Owns"), p("docs"), d("owner"), OneToMany),
    ),
    one(
      "1:1 with a name, declared from the other end",
      Blocked,
      "1 link in the column 'Doc.fk_owner_id' | fk_owner_id 1",
      rea_rel(Some("Owns"), d("owner"), p("docs"), OneToOne),
      rea_rel(Some("Owns"), p("docs"), d("owner"), OneToOne),
    ),
    one(
      "1:1, declared from the other end",
      Blocked,
      "1 link in the column 'Doc.fk_owner_id' | fk_owner_id 1",
      rea_rel(None, d("owner"), p("docs"), OneToOne),
      rea_rel(None, p("docs"), d("owner"), OneToOne),
    ),
    {
      label: "an input of a merged relation, another target of all",
      relations: new => {
        let far = property => if new { t(property) } else { p(property) }
        [
          rea_rel(Some("RelA"), d("a"), far("ofa"), ManyToMany),
          rea_rel(Some("RelB"), d("b"), far("ofb"), ManyToMany),
          @core.Relation::merged(
            name="Links",
            input_relations=["RelA", "RelB"],
            source="Doc",
            source_property="all",
            target=far("").0,
            target_property="ofall",
            cardinality=ManyToMany,
            common_properties=[],
          ),
        ]
      },
      outcome: Blocked,
      without: "2 links in the column 'rel_Links.target_id' to rows of the table 'Person' | rel_Links.target_id 2",
    },
    {
      label: "an input of a merged relation, self, the other way round",
      relations: new => {
        [
          if new {
            rea_rel(Some("RelA"), p("ofa"), p("a"), ManyToMany)
          } else {
            rea_rel(Some("RelA"), p("a"), p("ofa"), ManyToMany)
          },
          rea_rel(Some("RelB"), p("b"), p("ofb"), ManyToMany),
          @core.Relation::merged(
            name="Links",
            input_relations=["RelA", "RelB"],
            source="Person",
            source_property="all",
            target="Person",
            target_property="ofall",
            cardinality=ManyToMany,
            common_properties=[],
          ),
        ]
      },
      outcome: Blocked,
      without: "read as Person1.b=Person2 Person2.a=Person1 Person1.all=Person2 Person1.ofa=Person2 Person2.ofb=Person1 Person2.ofall=Person1",
    },
  ]
}

///|
/// One link of each relation that has its own, from the first record to the second.
async fn rea_begin(
  driver : &@driver.DatabaseDriver,
  of : ReaCase,
  linked~ : Bool = true,
) -> Unit raise Error {
  ucl_empty(driver)
  let before = rea_controller(driver, of, false)
  let _ = MigrationEngine::new().setup(
    before,
    options=SetupMigrationOptions::install(),
  )
  let writer = before.test_writer(@test_support.TestCap::mint())
  for entity in ["Doc", "Person", "Team"] {
    for i in ["1", "2"] {
      let _ = writer.create_fact(
        entity,
        Map([("id", Text(entity + i)), ("who", Text("w"))]),
      )
    }
  }
  for relation in (of.relations)(false) {
    if linked && relation.merged is None {
      let _ = writer.create_relation(
        relation.name,
        relation.source + "1",
        relation.target + "2",
      )
    }
  }
}

///|
/// Writes a link of the relation there is now, that no relation had.
async fn rea_write(
  controller : @runtime.Controller,
  of : ReaCase,
) -> Unit raise Error {
  let relation = (of.relations)(true)[0]
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      relation.name,
      relation.source + "2",
      relation.target + "1",
    )
}

///|
async test "links are not read as others where the ends of a relation are" {
  let wrong : Array[String] = []
  iskm_on_both("rea_ends", async fn(driver) {
    for of in rea_cases() {
      for batch_size in ([None, Some(1)] : Array[Int32?]) {
        rea_begin(driver, of)
        let read = rea_read(rea_controller(driver, of, false), of, false)
        let next = rea_controller(driver, of, true)
        let undecided = ucl_refused(() => {
          let _ = ucl_migrate(next, batch_size?, (_, _, _) => None)
        })
        let after = () => rea_read(next, of, true)
        let told = match of.outcome {
          Kept =>
            if undecided == "ok" && after() == read {
              None
            } else {
              Some("\{undecided}, \{after()}")
            }
          Blocked if !undecided.contains("PhysicalLayoutChange") =>
            Some(
              "\{undecided}, read as \{if undecided == "ok" { after() } else { "before" }}",
            )
          Blocked => {
            let decided = ucl_refused(() => {
              let _ = ucl_migrate(next, batch_size?, (_, to, entries) => {
                Some(
                  if to.is_empty() {
                    Discard(entries~)
                  } else {
                    RenameTo(to=to[0])
                  },
                )
              })
            })
            let before = rea_controller(driver, of, false)
            let _ = MigrationEngine::new().setup(before)
            // The way out is told where the ends are the other way round, or on other sides.
            let is_turned = !(of.label.contains("another target") ||
              of.label.contains("another source"))
            if decided == undecided &&
              undecided.contains("Declare it as it was: source") == is_turned &&
              rea_read(before, of, false) == read {
              None
            } else {
              Some("\{undecided}, \{decided}")
            }
          }
          GivenUp => {
            let done = ucl_refused(() => {
              let _ = ucl_migrate(next, batch_size?, (_, to, entries) => {
                if to.is_empty() {
                  Some(Discard(entries~))
                } else {
                  None
                }
              })
              rea_write(next, of)
              let _ = MigrationEngine::new().setup(
                rea_controller(driver, of, true),
              )
              upk_migrate(rea_controller(driver, of, true))
            })
            let links = next
              .find_relations((of.relations)(true)[0].name)
              .length()
            if undecided == "\{(of.relations)(false)[0].name} 1" &&
              done == "ok" &&
              links == 1 &&
              after().split(" ").count() == 2 {
              None
            } else {
              Some("\{undecided}, \{done}, \{links}, \{after()}")
            }
          }
        }
        if told is Some(told) {
          wrong.push("\{of.label}: \{told}")
        }
      }
      if of.outcome is GivenUp {
        // Without links nothing is asked for, and new ones go to the other record all the same.
        rea_begin(driver, of, linked=false)
        let next = rea_controller(driver, of, true)
        let done = ucl_refused(() => {
          let _ = ucl_migrate(next, (_, _, _) => None)
          rea_write(next, of)
        })
        if done != "ok" {
          wrong.push("\{of.label}, without links: \{done}")
        }
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a database without a manifest tells links to other records by what they refer to" {
  let wrong : Array[String] = []
  iskm_on_both("rea_without", async fn(driver) {
    for of in rea_cases() {
      rea_begin(driver, of)
      let before = rea_read(rea_controller(driver, of, false), of, false)
      let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
      let told = [
        ucl_refused(() => rea_controller(driver, of, true).setup()),
        ucl_refused(() => {
          let _ = MigrationEngine::new().create_migration_baseline(
            rea_controller(driver, of, true),
          )
        }),
      ]
      let without = if told == ["ok", "ok"] {
        let after = rea_read(rea_controller(driver, of, true), of, true)
        if after == before {
          "read as before"
        } else {
          "read as " + after
        }
      } else {
        told.join(" | ")
      }
      if without != of.without {
        wrong.push("\{of.label}: \{without}")
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
/// The links stay with the record they went to under another relation, and what is counted by
/// the end that has other links now is counted again.
async test "links can go to a new relation where the old one goes between other records" {
  iskm_on_both("rea_both", async fn(driver) {
    let version = (new : Bool) => {
      let owns = (name, own, far, target) => {
        rea_rel(Some(name), ("Doc", own), (target, far), ManyToMany)
      }
      @computations.new_controller(
        @core.Schema::compile([
          @core.SchemaModule::new(
            "rea",
            entities=[
              @core.Entity::new("Doc", properties=[
                @core.Property::int("n", nullable=true),
              ]),
              @core.Entity::new("Person"),
              @core.Entity::new("Team"),
            ],
            relations=if new {
              [
                owns("Owns", "owner", "docs", "Team"),
                owns("Held", "holder", "holds", "Person"),
              ]
            } else {
              [owns("Owns", "owner", "docs", "Person")]
            },
            computation_bindings=[
              @core.ComputationBinding::new(
                target=Property(record="Doc", property="n"),
                spec=Count(
                  @core.CountSpec::new(
                    record_name="Doc",
                    property_name=Some("owner"),
                  ),
                ),
              ),
            ],
          ),
        ]),
        driver,
        callbacks=Some(@computations.ComputationCallbacks::new()),
      )
    }
    for discard in [false, true] {
      ucl_empty(driver)
      let before = version(false)
      let _ = MigrationEngine::new().setup(
        before,
        options=SetupMigrationOptions::install(),
      )
      let writer = before.test_writer(@test_support.TestCap::mint())
      for pair in [("Doc", "d"), ("Person", "p"), ("Team", "t")] {
        let _ = writer.create_fact(pair.0, Map([("id", Text(pair.1))]))
      }
      let _ = writer.create_relation("Owns", "d", "p")
      let count = async fn(controller : @runtime.Controller) {
        controller.find_records("Doc").map(d => d.get("n"))
      }
      assert_eq(count(before), [Some(Int(1L))])
      let next = version(true)
      let plan = ucl_migrate(next, (_, to, entries) => {
        Some(
          if discard {
            Discard(entries~)
          } else {
            RenameTo(to=to.join(" "))
          },
        )
      })
      assert_eq(plan.unclaimed_links.length(), 1)
      assert_eq(count(next), [Some(Int(0L))])
      assert_eq(next.find_relations("Owns").length(), 0)
      assert_eq(
        next.find_relations("Held").map(l => l.get("target_id")),
        if discard {
          []
        } else {
          [Some(Text("p"))]
        },
      )
      let writer = next.test_writer(@test_support.TestCap::mint())
      let _ = writer.create_relation("Owns", "d", "t")
      assert_eq(count(next), [Some(Int(1L))])
    }
  })
}
