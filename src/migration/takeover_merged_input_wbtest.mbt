// A computation that takes over a record deletes the rows applications gave it,
// each approved by its id. An input of a merged record shares its table with
// the other inputs, whose rows are neither asked for nor touched.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// What is taken over, and what the other inputs have in the table. `M` is
/// `In1` and `N`, and `N` is `In2` and `In3`.
priv enum TmiShape {
  /// The entity `In2`.
  Rows
  /// The relation `Lk`, whose foreign key `p` is on `end`, that is its target if
  /// `one_to_many`; `In1` has a property `q`.
  LinksByProperty(end~ : String, one_to_many~ : Bool)
  /// The same; `In1` has the foreign key `q` of the relation `Rk`.
  LinksByRelation
  /// The relation `Lk`, merged with `Rk` into one table of links.
  MergedLinks
}

///|
/// The next version, with `computed`, has a computation in place of what
/// applications wrote, and it makes nothing.
fn tmi_controller(
  driver : &@driver.DatabaseDriver,
  shape : TmiShape,
  computed : Bool,
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let relation = fn(
    name : String,
    source : String,
    source_property : String,
    cardinality : @core.Cardinality,
  ) {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property~,
      target="Peer",
      target_property="of_" + name,
      cardinality~,
    )
  }
  let relations = match shape {
    Rows => []
    LinksByProperty(end~, one_to_many=false) =>
      [relation("Lk", end, "p", ManyToOne)]
    LinksByProperty(end~, one_to_many=true) =>
      [
        @core.Relation::new(
          name=Some("Lk"),
          source="Peer",
          source_property="of_Lk",
          target=end,
          target_property="p",
          cardinality=OneToMany,
        ),
      ]
    LinksByRelation =>
      [
        relation("Lk", "In2", "p", ManyToOne),
        relation("Rk", "In1", "q", ManyToOne),
      ]
    MergedLinks =>
      [
        relation("Lk", "In2", "to_Lk", ManyToMany),
        relation("Rk", "In2", "to_Rk", ManyToMany),
        @core.Relation::merged(
          name="Ls",
          input_relations=["Lk", "Rk"],
          source="In2",
          source_property="to_Ls",
          target="Peer",
          target_property="of_Ls",
          cardinality=ManyToMany,
        ),
      ]
  }
  let target : @core.BindingTarget = if shape is Rows {
    Entity("In2")
  } else {
    Relation("Lk")
  }
  let input = fn(name : String) {
    @core.Entity::new(name, properties=[text("name")])
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tmi",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        @core.Entity::new("Peer", properties=[text("label")]),
        if shape is LinksByProperty(_) {
          @core.Entity::new("In1", properties=[text("name"), text("q")])
        } else {
          input("In1")
        },
        input("In2"),
        input("In3"),
        @core.Entity::filtered(
          "V2",
          base_entity="In2",
          match_exp=@core.BoolExp::atom("name", @core.MatchOp::eq("b")),
        ),
        @core.Entity::merged("N", input_entities=["In2", "In3"], common_properties=[
          text("name"),
        ]),
        @core.Entity::merged("M", input_entities=["In1", "N"], common_properties=[
          text("name"),
        ]),
      ],
      relations~,
      computation_bindings=if computed {
        [crp_bind("taker", target, crp_rows_of_src())]
      } else {
        []
      },
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("rows", (_ctx, _source) => [])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
}

///|
/// The rows of the inputs, each with what is in its columns `p` and `q`, and the
/// links of the merged relation.
async fn tmi_contents(
  ctrl : @runtime.Controller,
  shape : TmiShape,
) -> Map[String, String] raise Error {
  let out : Map[String, String] = Map([])
  for input in ["In1", "In2", "In3"] {
    for row in ctrl.find_records(input) {
      out[row.id().unwrap()] = @debug.to_string(
        (input, row.get("p"), row.get("q")),
      )
    }
  }
  if shape is MergedLinks {
    for name in ["Lk", "Rk"] {
      for link in ctrl.find_relations(name) {
        out[link.id().unwrap()] = name
      }
    }
  }
  out
}

///|
async test "a computation that takes over an input of a merged record is to delete the rows it asks for, and no other" {
  let shapes : Array[(String, TmiShape)] = [
    ("rows", Rows),
    ("key and a property", LinksByProperty(end="In2", one_to_many=false)),
    ("key on a view", LinksByProperty(end="V2", one_to_many=false)),
    ("key on two inputs", LinksByProperty(end="N", one_to_many=false)),
    ("key on the target", LinksByProperty(end="In2", one_to_many=true)),
    ("key and another key", LinksByRelation),
    ("links of a merged relation", MergedLinks),
  ]
  let actual : Array[(String, Array[Array[String]], Array[String], String)] = []
  let wanted : Array[(String, Array[Array[String]], Array[String], String)] = []
  for entry in shapes {
    let (label, shape) = entry
    iskm_on_both("tmi", async fn(driver) {
      let engine = MigrationEngine::new()
      let c1 = tmi_controller(driver, shape, false)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let tw = c1.test_writer(@test_support.TestCap::mint())
      let create = async fn(
        record : String,
        fields : Map[String, @driver.SqlValue],
      ) raise Error {
        tw.create_fact(record, fields).id().unwrap()
      }
      let _ = create("Src", Map([]))
      let peer = create("Peer", Map([]))
      let other = create(
        "In1",
        if shape is LinksByProperty(_) {
          Map([("q", Text("mine"))])
        } else {
          Map([])
        },
      )
      let own : Array[String] = []
      for name in ["b", "b", "c"] {
        own.push(create("In2", Map([("name", Text(name))])))
      }
      let third = create("In3", Map([]))
      let expected = match shape {
        // Every row of the entity.
        Rows => own
        // The rows that have a link: the last one of `own` has none.
        LinksByProperty(end~, one_to_many~) => {
          let hosts = [own[0], own[1]]
          if end == "N" {
            hosts.push(third)
          }
          for host in hosts {
            let _ = if one_to_many {
              tw.create_relation("Lk", peer, host)
            } else {
              tw.create_relation("Lk", host, peer)
            }
          }
          hosts
        }
        LinksByRelation => {
          let _ = tw.create_relation("Rk", other, peer)
          let _ = tw.create_relation("Lk", own[0], peer)
          [own[0]]
        }
        MergedLinks => {
          let _ = tw.create_relation("Rk", own[0], peer)
          let _ = tw.create_relation("Lk", own[0], peer)
          c1.find_relations("Lk").map(link => link.id().unwrap())
        }
      }
      let before = tmi_contents(c1, shape)
      let c2 = tmi_controller(driver, shape, true)
      let asked = try {
        let scopes : Array[Array[String]] = []
        for
          decision in exec_test_build_decisions(
            engine.generate_migration_diff(c2),
          ) {
          if decision is DestructiveScope(ids~, ..) {
            scopes.push(ids)
          }
        }
        scopes
      } catch {
        err => [[@debug.to_string(err).replace_all(old="\n", new=" ")]]
      }
      let outcome = crp_migrate(engine, c2)
      let after = tmi_contents(c2, shape)
      let changed = before
        .keys()
        .filter(id => after.get(id) != before.get(id))
        .collect()
      changed.sort()
      actual.push((label, asked, changed, outcome))
      wanted.push((label, [expected], expected, "ok"))
    })
  }
  assert_eq(actual, wanted)
}
