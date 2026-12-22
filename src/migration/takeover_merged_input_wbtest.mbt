// A computation that takes over a record deletes the rows applications gave it,
// each approved by its id. An input of a merged record shares its table with
// the other inputs, whose rows are neither asked for nor touched.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// What is taken over, and what the other input has in the table.
priv enum TmiShape {
  /// The entity `In2`; rows of `In1`.
  Rows
  /// The relation `Lk`, whose foreign key `p` is on `end`; a property `p` of
  /// `In1`.
  LinksByProperty(end~ : String)
  /// The same; the foreign key `p` of the relation `Rk` on `In1`.
  LinksByRelation
  /// The relation `Lk`, merged with `Rk` into one table of links.
  MergedLinks
}

///|
fn tmi_controller(
  driver : &@driver.DatabaseDriver,
  shape : TmiShape,
  computed : Bool,
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let merged_links = shape is MergedLinks
  let relation = fn(name : String, source : String) {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property=if merged_links { "to_" + name } else { "p" },
      target="Peer",
      target_property="of_" + name,
      cardinality=if merged_links { ManyToMany } else { ManyToOne },
    )
  }
  let relations = match shape {
    Rows => []
    LinksByProperty(end~) => [relation("Lk", end)]
    LinksByRelation => [relation("Lk", "In2"), relation("Rk", "In1")]
    MergedLinks =>
      [
        relation("Lk", "In2"),
        relation("Rk", "In2"),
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
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tmi",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        @core.Entity::new("Peer", properties=[text("label")]),
        @core.Entity::new(
          "In1",
          properties=if shape is LinksByProperty(_) {
            [text("name"), text("p")]
          } else {
            [text("name")]
          },
        ),
        @core.Entity::new("In2", properties=[text("name")]),
        @core.Entity::filtered(
          "V2",
          base_entity="In2",
          match_exp=@core.BoolExp::atom("name", Eq("b")),
        ),
        @core.Entity::merged("M", input_entities=["In1", "In2"], common_properties=[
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
  cbs.register_transform_data("rows", async fn(
    ctx,
    _source,
  ) -> Array[@computations.TransformRowOutput] raise @runtime.RuntimeError {
    if shape is Rows {
      return [EntityRow(Map([("name", Text("made"))]))]
    }
    let ids = record => {
      ctx.find_records(record).map(row => row.id().unwrap_or(""))
    }
    [
      @computations.TransformRowOutput::relation(
        source_id=ids("In2")[0],
        target_id=ids("Peer")[0],
      ),
    ]
  })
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
async test "a computation that takes over an input of a merged record deletes no row of another input" {
  let shapes : Array[(String, TmiShape)] = [
    ("rows", Rows),
    ("links, property", LinksByProperty(end="In2")),
    ("links on a view, property", LinksByProperty(end="V2")),
    ("links, relation", LinksByRelation),
    ("links of a merged relation", MergedLinks),
  ]
  let actual : Array[(String, Bool, Bool, Bool, Bool)] = []
  let wanted : Array[(String, Bool, Bool, Bool, Bool)] = []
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
      let peer = create("Peer", Map([]))
      let _ = create("Src", Map([]))
      let other = create(
        "In1",
        if shape is LinksByProperty(_) {
          Map([("p", Text("mine"))])
        } else {
          Map([])
        },
      )
      let own = create("In2", Map([("name", Text("b"))]))
      if !(shape is Rows) {
        let _ = tw.create_relation("Lk", own, peer)
      }
      if shape is LinksByRelation {
        let _ = tw.create_relation("Rk", other, peer)
      }
      if shape is MergedLinks {
        let _ = tw.create_relation("Rk", own, peer)
      }
      let others = async fn(ctrl : @runtime.Controller) raise Error {
        let rows = ctrl.find_records("In1").map(row => (row.id(), row.get("p")))
        let links = if shape is MergedLinks {
          ctrl.find_relations("Rk").map(link => link.id())
        } else {
          []
        }
        (rows, links)
      }
      let before = others(c1)
      let c2 = tmi_controller(driver, shape, true)
      let expected = if shape is MergedLinks {
        c1.find_relations("Lk")[0].id().unwrap()
      } else {
        own
      }
      let asked = try {
        let diff = engine.generate_migration_diff(c2)
        let scopes : Array[Array[String]] = []
        for decision in exec_test_build_decisions(diff) {
          if decision is DestructiveScope(ids~, ..) {
            scopes.push(ids)
          }
        }
        scopes
      } catch {
        err => [[@debug.to_string(err)]]
      }
      let outcome = crp_migrate(engine, c2)
      let made = if shape is Rows {
        c2.find_records("In2").map(row => row.get("name")) ==
        [Some(Text("made"))]
      } else {
        c2
        .find_relations("Lk", source_id=Some(own))
        .map(link => link.get("target_id")) ==
        [Some(Text(peer))]
      }
      actual.push(
        (
          label,
          asked == [[expected]],
          outcome == "ok",
          others(c2) == before,
          made,
        ),
      )
    })
    wanted.push((label, true, true, true, true))
    wanted.push((label, true, true, true, true))
  }
  // Of each on both databases: only its own row is asked for, the approved
  // migration runs, the other input is as it was, the computation has made its.
  assert_eq(actual, wanted)
}
