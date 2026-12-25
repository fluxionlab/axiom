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
          @core.Entity::new("Note", properties=[who]),
          @core.Entity::new("Memo", properties=[who]),
          @core.Entity::merged("Paper", input_entities=["Note", "Memo"], common_properties=[
            who,
          ]),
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
  // Relations from Doc to Person, each by its name and those of its ends.
  let two = (label, without, cardinality, before, after) => {
    let all = (relations : Array[(String, String, String)]) => {
      relations.map(r => {
        rea_rel(Some(r.0), ("Doc", r.1), ("Person", r.2), cardinality)
      })
    }
    {
      label,
      relations: new => all(if new { after } else { before }),
      outcome: Blocked,
      without,
    }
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
      "1 link in the column 'rel_Owns.source_id' to rows of the table 'Doc' | rel_Owns.source_id 1",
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
    // Which of the two new names is that of which end, nothing tells.
    one(
      "self n:n with a name, both ends renamed",
      Blocked,
      "read as Person2.elder=Person1 Person1.younger=Person2",
      rea_rel(Some("Kin"), p("parent"), p("child"), ManyToMany),
      rea_rel(Some("Kin"), p("younger"), p("elder"), ManyToMany),
    ),
    two(
      "two n:n with names, each with the name of the other",
      "read as Person1.docs=Doc2 Doc2.owner=Person1 Person2.edits=Doc1 Doc1.editor=Person2",
      ManyToMany,
      [("X", "owner", "docs"), ("Y", "editor", "edits")],
      [("Y", "owner", "docs"), ("X", "editor", "edits")],
    ),
    two(
      "two n:1 with names, each with the name of the other",
      "read as before",
      ManyToOne,
      [("X", "owner", "docs"), ("Y", "editor", "edits")],
      [("Y", "owner", "docs"), ("X", "editor", "edits")],
    ),
    two(
      "two n:n with names, each with an end of the other",
      "read as Person2.docs=Doc1 Doc2.owner=Person1 Person1.edits=Doc2 Doc1.editor=Person2",
      ManyToMany,
      [("X", "owner", "docs"), ("Y", "editor", "edits")],
      [("X", "editor", "docs"), ("Y", "owner", "edits")],
    ),
    two(
      "n:n with a name, that of another which is gone",
      "1 link in the table 'rel_Y' | rel_Y 1",
      ManyToMany,
      [("X", "owner", "docs"), ("Y", "editor", "edits")],
      [("X", "editor", "edits")],
    ),
    two(
      "n:1 with a name, that of another which has a new one",
      "read as before",
      ManyToOne,
      [("X", "owner", "docs"), ("Y", "editor", "edits")],
      [("X", "editor", "edits"), ("Z", "owner", "docs")],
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
      without: "read as Person2.a=Person1 Person2.b=Person1 Person1.all=Person2 Person1.ofa=Person2 Person1.ofb=Person2 Person2.all=Person1 Person1.ofall=Person2 Person2.ofall=Person1",
    },
  ]
}

///|
/// One link of each relation that has its own: that of the first relation from the first record to
/// the second, and those of the others from the second to the first.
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
  for entity in ["Doc", "Person", "Team", "Note", "Memo"] {
    for i in ["1", "2"] {
      let _ = writer.create_fact(
        entity,
        Map([("id", Text(entity + i)), ("who", Text("w"))]),
      )
    }
  }
  for i, relation in (of.relations)(false) {
    if linked && relation.merged is None {
      let (from, to) = if i == 0 { ("1", "2") } else { ("2", "1") }
      let _ = writer.create_relation(
        relation.name,
        rea_id(relation.source, from),
        rea_id(relation.target, to),
      )
    }
  }
}

///|
/// The record `n` of an entity, as which a view and a merged entity have it too.
fn rea_id(entity : String, n : String) -> String {
  match entity {
    "Known" => "Person" + n
    "Paper" => "Note" + n
    _ => entity + n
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
      rea_id(relation.source, "2"),
      rea_id(relation.target, "1"),
    )
}

///|
/// Whether both sides are rows of the tables they were, and only which is which is in doubt.
fn ReaCase::is_turned(self : ReaCase) -> Bool {
  !(self.label.contains("another target") ||
  self.label.contains("another source"))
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
            if decided == undecided &&
              undecided.contains("Declare it as it was: source") ==
              of.is_turned() &&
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
      if of.outcome is GivenUp || (of.outcome is Blocked && of.is_turned()) {
        // Without links nothing is asked for, and new ones are of the relation there is now.
        rea_begin(driver, of, linked=false)
        let next = rea_controller(driver, of, true)
        let done = ucl_refused(() => {
          let _ = ucl_migrate(next, (_, _, _) => None)
          rea_write(next, of)
        })
        // Its column would be in the table of the other end, and none is moved to another table.
        let moves = of.label == "1:1 with a name, declared from the other end"
        if (if moves {
            !done.contains("record physical table changed")
          } else {
            done != "ok"
          }) {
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

///|
/// A relation that keeps its name and has another column leaves the one it had to a new relation:
/// the links are then of the one they were given to, and of no other.
async test "links in a column are of one relation where another has the column now" {
  let told : Array[String] = []
  iskm_on_both("rea_column", async fn(driver) {
    for cardinality in ([ManyToOne, OneToOne] : Array[@core.Cardinality]) {
      let of = {
        label: "",
        relations: new => {
          let on = (name, own, far) => {
            rea_rel(Some(name), ("Doc", own), ("Person", far), cardinality)
          }
          if new {
            [on("Y", "reviewer", "reviews"), on("Z", "editor", "edits")]
          } else {
            [on("Y", "editor", "edits")]
          }
        },
        outcome: Kept,
        without: "",
      }
      for to in ["Y", "Z", ""] {
        rea_begin(driver, of)
        let next = rea_controller(driver, of, true)
        let choices = []
        let done = ucl_refused(() => {
          let _ = ucl_migrate(next, (_, to_any, entries) => {
            choices.append(to_any)
            Some(if to == "" { Discard(entries~) } else { RenameTo(to~) })
          })
        })
        told.push(
          "'\{to}' of \{choices.join(" ")}: \{done}, \{rea_read(next, of, true)}",
        )
      }
    }
  })
  let once = [
    "'Y' of Y Z: ok, Person2.reviews=Doc1 Doc1.reviewer=Person2", "'Z' of Y Z: ok, Person2.edits=Doc1 Doc1.editor=Person2",
    "'' of Y Z: ok, ",
  ]
  assert_eq(told.length() % 6, 0)
  for i, line in told {
    assert_eq(line, once[i % 3])
  }
}

///|
/// A new relation with an end that another one had is no other name of a third: its links would be
/// read where those of the other were.
async test "links do not go to a relation with an end of another" {
  iskm_on_both("rea_third", async fn(driver) {
    for cardinality in ([ManyToOne, ManyToMany] : Array[@core.Cardinality]) {
      let of = {
        label: "",
        relations: new => {
          let on = (name, own, far) => {
            rea_rel(Some(name), ("Doc", own), ("Person", far), cardinality)
          }
          if new {
            [on("Y", "reviewer", "reviews"), on("Z", "editor", "edits")]
          } else {
            [on("X", "owner", "docs"), on("Y", "editor", "edits")]
          }
        },
        outcome: Kept,
        without: "",
      }
      rea_begin(driver, of)
      let next = rea_controller(driver, of, true)
      let choices : Map[String, Array[String]] = Map([])
      let _ = ucl_migrate(next, (relation, to, entries) => {
        choices[relation] = to
        Some(if to.is_empty() { Discard(entries~) } else { RenameTo(to=to[0]) })
      })
      assert_eq(choices.get("X"), Some([]))
      assert_eq(
        rea_read(next, of, true),
        "Person1.reviews=Doc2 Doc2.reviewer=Person1",
      )
    }
  })
}

///|
/// Where the ends of a relation between rows of one table both have new names, who decides is told
/// which is which.
async test "a relation between the rows of one table tells which end is which" {
  iskm_on_both("rea_which", async fn(driver) {
    let of = {
      label: "",
      relations: new => {
        let on = (a, b) => {
          rea_rel(None, ("Person", a), ("Person", b), ManyToMany)
        }
        [if new { on("younger", "elder") } else { on("parent", "child") }]
      },
      outcome: Kept,
      without: "",
    }
    rea_begin(driver, of)
    let diff = MigrationEngine::new().generate_migration_diff(
      rea_controller(driver, of, true),
    )
    let reasons = diff.required_decisions.filter_map(r => {
      if r is UnclaimedLinks(reason~, ..) {
        Some(reason)
      } else {
        None
      }
    })
    assert_eq(reasons.length(), 1)
    assert_true(
      reasons[0].contains(
        "a link from 'Person.parent' to 'Person.child' is one from 'Person.younger' to 'Person.elder' then",
      ),
      msg=reasons[0],
    )
  })
}

///|
/// Another relation that is new does not make one that is there the other way round.
async test "a new relation may have the name of an end that another gave up" {
  iskm_on_both("rea_given_up", async fn(driver) {
    let person = (a, b) => (("Person", a), ("Person", b))
    let told : Array[String] = []
    let wanted : Array[String] = []
    for
      cardinality in (
        [ManyToMany, ManyToOne, OneToOne] : Array[@core.Cardinality]) {
      let kin = person("parent", "child")
      let now = person("parent", "kid")
      let two = person("child", "of")
      let of = {
        label: "",
        relations: new => {
          if new {
            [
              rea_rel(Some("Kin"), now.0, now.1, cardinality),
              rea_rel(Some("Two"), two.0, two.1, cardinality),
            ]
          } else {
            [rea_rel(Some("Kin"), kin.0, kin.1, cardinality)]
          }
        },
        outcome: Kept,
        without: "",
      }
      rea_begin(driver, of)
      let next = rea_controller(driver, of, true)
      let done = ucl_refused(() => {
        let _ = ucl_migrate(next, (_, _, _) => None)
      })
      told.push("\{done}, \{rea_read(next, of, true)}")
      wanted.push("ok, Person2.kid=Person1 Person1.parent=Person2")
    }
    assert_eq(told, wanted)
  })
}

///|
/// The links that are there are refused with a way out, and it is one.
async test "the place of a relation that is gone may be taken from the other side" {
  iskm_on_both("rea_other_side", async fn(driver) {
    for
      cardinality in (
        [ManyToMany, ManyToOne, OneToOne] : Array[@core.Cardinality]) {
      let reviewer = rea_rel(
        None,
        ("Doc", "reviewer"),
        ("Person", "reviews"),
        cardinality,
      )
      let assessor = rea_rel(
        None,
        ("Person", "reviews"),
        ("Doc", "assessor"),
        cardinality,
      )
      let of = {
        label: "",
        relations: new => [if new { assessor } else { reviewer }],
        outcome: Kept,
        without: "",
      }
      let migrate = (of : ReaCase) => {
        ucl_refused(() => {
          let next = rea_controller(driver, of, true)
          let _ = ucl_migrate(next, (_, _, entries) => Some(Discard(entries~)))
        })
      }
      rea_begin(driver, of, linked=false)
      assert_eq(migrate(of), "ok")
      rea_write(rea_controller(driver, of, true), of)
      assert_eq(
        rea_read(rea_controller(driver, of, true), of, true),
        "Person2.reviews=Doc1 Doc1.assessor=Person2",
      )
      rea_begin(driver, of)
      let told = migrate(of)
      assert_true(
        told.contains("PhysicalLayoutChange") &&
        told.contains("or migrate twice"),
        msg=told,
      )
      let none = { ..of, relations: _ => [], }
      assert_eq([migrate(none), migrate(of)], ["ok", "ok"])
      assert_eq(rea_read(rea_controller(driver, of, true), of, true), "")
    }
  })
}

///|
/// A link that the version before writes after the approval is not read from the wrong end either.
async test "a link that comes after the approval is not read as another" {
  iskm_on_both("rea_later", async fn(driver) {
    for name in [Some("Kin"), None] {
      for batch_size in ([None, Some(1)] : Array[Int32?]) {
        let of = {
          label: "",
          relations: new => {
            let (a, b) = (("Person", "parent"), ("Person", "child"))
            [
              if new {
                rea_rel(name, b, a, ManyToMany)
              } else {
                rea_rel(name, a, b, ManyToMany)
              },
            ]
          },
          outcome: Kept,
          without: "",
        }
        rea_begin(driver, of, linked=false)
        let next = rea_controller(driver, of, true)
        let engine = MigrationEngine::new()
        let diff = engine.generate_migration_diff(next)
        let approved = approve_migration_diff(
          diff,
          exec_test_build_decisions(diff),
        )
        let before = rea_controller(driver, of, false)
        let _ = before
          .test_writer(@test_support.TestCap::mint())
          .create_relation((of.relations)(false)[0].name, "Person1", "Person2")
        let told = ucl_refused(() => {
          let _ = engine.migrate(
            next,
            options=MigrationOptions::new(
              approved_diff=Some(approved),
              batch_size~,
            ),
          )
        })
        assert_true(told != "ok", msg=told)
        assert_eq(
          rea_read(before, of, false),
          "Person2.child=Person1 Person1.parent=Person2",
        )
      }
    }
  })
}

///|
/// Two relations exchange the names of an end each. An end on a view, or on what is merged of
/// others, is one on the rows of these. Two inputs have no row in common, but they have the columns
/// of one table. Two tables have neither.
async test "the names of ends are exchanged on the same rows, whatever they are declared on" {
  let wrong : Array[String] = []
  iskm_on_both("rea_same_rows", async fn(driver) {
    for
      pair in [
        ("Person", "Person", Some(true)),
        ("Person", "Known", Some(true)),
        ("Known", "Person", Some(true)),
        ("Note", "Paper", Some(true)),
        ("Paper", "Note", Some(true)),
        ("Note", "Memo", None),
        ("Person", "Team", Some(false)),
      ] {
      let (one, other, refused) = pair
      for
        cardinality in (
          [ManyToMany, ManyToOne, OneToOne] : Array[@core.Cardinality]) {
        let of = {
          label: "",
          relations: new => {
            let (a, b) = if new {
              ("likes", "reads")
            } else {
              ("reads", "likes")
            }
            [
              rea_rel(Some("L"), (one, a), ("Doc", "l"), cardinality),
              rea_rel(Some("M"), (other, b), ("Doc", "m"), cardinality),
            ]
          },
          outcome: Kept,
          without: "",
        }
        rea_begin(driver, of)
        let next = rea_controller(driver, of, true)
        let told = ucl_refused(() => {
          let _ = ucl_migrate(next, (relation, to, entries) => {
            Some(
              if to.contains(relation) {
                RenameTo(to=relation)
              } else {
                Discard(entries~)
              },
            )
          })
        })
        let refused = refused.unwrap_or(!(cardinality is ManyToMany))
        let l = rea_id(one, "1")
        let m = rea_id(other, "2")
        let links = [
          "\{l}.likes=Doc2",
          "\{m}.reads=Doc1",
          "Doc2.l=\{l}",
          "Doc1.m=\{m}",
        ]
        let read = if told == "ok" {
          rea_read(next, of, true).split(" ").map(x => x.to_owned()).collect()
        } else {
          []
        }
        links.sort()
        read.sort()
        let as_expected = if refused {
          told.contains("PhysicalLayoutChange") &&
          told.contains("Declare it as it was: source")
        } else {
          told == "ok" && read == links
        }
        if !as_expected {
          wrong.push(
            "\{one}, \{other}, \{cardinality is ManyToMany}: \{told}, \{read.join(" ")}",
          )
        }
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
/// The way out that a refusal tells of: one of the two names at a time.
async test "both ends of a relation between the rows of one table get other names in two steps" {
  iskm_on_both("rea_steps", async fn(driver) {
    let of = (a, b) => {
      label: "",
      relations: _ => {
        [rea_rel(Some("Kin"), ("Person", a), ("Person", b), ManyToMany)]
      },
      outcome: Kept,
      without: "",
    }
    rea_begin(driver, of("parent", "child"))
    for ends in [("elder", "child"), ("elder", "younger")] {
      let _ = ucl_migrate(rea_controller(driver, of(ends.0, ends.1), true), (
        _,
        _,
        _,
      ) => None)
    }
    let last = of("elder", "younger")
    assert_eq(
      rea_read(rea_controller(driver, last, true), last, true),
      "Person1.elder=Person2 Person2.younger=Person1",
    )
  })
}
