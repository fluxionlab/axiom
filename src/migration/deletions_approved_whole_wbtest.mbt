// The deletions a migration asks to approve are all the rows it deletes: those of
// the record a computation is given to, and those that go with them.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `Src` is the source. `Out` is what is computed; `Part` goes with its `Out`,
/// `Bit` with its `Part`, a `Note` is linked to an `Out` by a column of its own,
/// `Tag`s by rows of `Tagged`. `Seen` shows some of the parts, `Any` bits and tags,
/// which have one table.
fn daw_controller(
  driver : &@driver.DatabaseDriver,
  target : @core.BindingTarget?,
  version~ : String = "1",
  rows~ : (String) -> Array[@computations.TransformRowOutput] = _ => [],
  doomed~ : (String) -> Bool raise @runtime.RuntimeError = _ => false,
  by_events~ : Bool = false,
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let relation = fn(
    name : String,
    source : String,
    to : String,
    cardinality : @core.Cardinality,
    reliance : Bool,
  ) {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property="to_" + name,
      target=to,
      target_property="of_" + name,
      cardinality~,
      is_target_reliance=reliance,
      properties=if cardinality is ManyToMany { [text("why")] } else { [] },
    )
  }
  let spec : @core.ComputationSpec = match target {
    Some(Property(..)) => crp_own()
    _ => if by_events { crp_rows_on_create() } else { crp_rows_of_src() }
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "daw",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        @core.Entity::new("Out", properties=[
          text("name"),
          @core.Property::boolean("_isDeleted_", nullable=true),
        ]),
        @core.Entity::new("Part", properties=[text("name")]),
        @core.Entity::new("Bit", properties=[text("name")]),
        @core.Entity::new("Note", properties=[text("name")]),
        @core.Entity::new("Tag", properties=[text("name")]),
        @core.Entity::filtered(
          "Seen",
          base_entity="Part",
          match_exp=@core.BoolExp::atom(
            "name",
            Eq(@core.JsonLiteral::new("part of a")),
          ),
        ),
        @core.Entity::merged("Any", input_entities=["Bit", "Tag"], common_properties=[
          text("name"),
        ]),
      ],
      relations=[
        relation("Parts", "Out", "Part", OneToMany, true),
        relation("Bits", "Part", "Bit", OneToOne, true),
        relation("Notes", "Note", "Out", ManyToOne, false),
        relation("Tagged", "Out", "Tag", ManyToMany, false),
      ],
      computation_bindings=match target {
        Some(target) => [crp_bind("w", target, spec, version~)]
        None => []
      },
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("rows", (_ctx, rec) => {
    rows(rec.id().unwrap_or(""))
  })
  cbs.register_transform_event("row", (_ctx, event) => rows(event.record_id))
  cbs.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, host, _deps) => {
        Value(Bool(doomed(host.unwrap_or(""))))
      }),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
/// The rows there are, by record. A link kept in a column goes with the column's row.
async fn daw_there(
  ctrl : @runtime.Controller,
) -> Map[String, Array[String]] raise Error {
  let out : Map[String, Array[String]] = Map([])
  for record in ["Src", "Out", "Part", "Bit", "Note", "Tag"] {
    out[record] = ctrl.find_records(record).map(row => row.id().unwrap_or("?"))
  }
  out["Tagged"] = ctrl
    .find_relations("Tagged")
    .map(row => row.id().unwrap_or("?"))
  for ids in out.values() {
    ids.sort()
  }
  out
}

///|
/// `a` and `b`, if `Out` is written by hand, each with all that can hang on it.
async fn daw_fill(
  ctrl : @runtime.Controller,
  by_hand : Bool,
) -> Unit raise Error {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let add = async fn(record : String, id : String, name : String) {
    let _ = writer.create_fact(
      record,
      Map([("id", @driver.SqlValue::Text(id)), ("name", Text(name))]),
    )
  }
  let _ = writer.create_fact(
    "Src",
    Map([("id", Text("s1")), ("v", Float(1.0))]),
  )
  let _ = writer.create_fact(
    "Src",
    Map([("id", Text("s2")), ("v", Float(2.0))]),
  )
  if by_hand {
    add("Out", "a", "a")
    add("Out", "b", "b")
  }
  for out in daw_there(ctrl)["Out"] {
    add("Part", "part_" + out, "part of " + out)
    add("Bit", "bit_" + out, "bit")
    add("Note", "note_" + out, "note")
    add("Tag", "tag_" + out, "tag")
    let _ = writer.create_relation("Parts", out, "part_" + out)
    let _ = writer.create_relation("Bits", "part_" + out, "bit_" + out)
    let _ = writer.create_relation("Notes", "note_" + out, out)
    let _ = writer.create_relation("Tagged", out, "tag_" + out)
  }
}

///|
/// What a diff asks to approve the deletion of, a line for each record.
fn daw_asked(diff : MigrationDiff) -> Array[String] {
  let out = hdo_asked(diff).map(pair => "\{pair.0}: \{pair.1.join(",")}")
  out.sort()
  out
}

///|
/// Installs `before`, fills it, migrates to `after` with all that is asked
/// approved. What was asked, what has gone, and how the migration ended.
async fn daw_run(
  before : @runtime.Controller,
  after : @runtime.Controller,
  by_hand : Bool,
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
) -> (Array[String], Array[String], String) raise Error {
  let engine = MigrationEngine::new()
  let _ = engine.setup(before, options=SetupMigrationOptions::install())
  daw_fill(before, by_hand)
  let there = daw_there(before)
  let diff = engine.generate_migration_diff(after, handlers~)
  let outcome = try {
    let _ = engine.migrate(
      after,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        handlers=MigrationHandlers::new(
          event_rebuild=Map([("default_event_handler", _ => None)]),
        ),
      ),
    )
    "ok"
  } catch {
    err => @debug.to_string(err)
  }
  let left = daw_there(if outcome == "ok" { after } else { before })
  let gone = []
  for record, ids in there {
    let ids = ids.filter(id => !left[record].contains(id))
    if !ids.is_empty() {
      gone.push("\{record}: \{ids.join(",")}")
    }
  }
  gone.sort()
  (daw_asked(diff), gone, outcome)
}

///|
async test "the deletions asked for are all the rows that go" {
  let rows = fn(less : String) {
    (src : String) => {
      if src == less {
        return []
      }
      let fields : Map[String, @driver.SqlValue] = Map([
        ("id", Text("out_" + src)),
        ("name", Text(src)),
      ])
      [@computations.TransformRowOutput::EntityRow(fields)]
    }
  }
  let wrong : Array[String] = []
  for what in ["taken over", "made anew", "_isDeleted_"] {
    iskm_on_both("daw_whole", async fn(driver) {
      let (before, after) = match what {
        "taken over" =>
          (
            daw_controller(driver, None),
            daw_controller(driver, Some(Entity("Out")), rows=rows("")),
          )
        "made anew" =>
          (
            daw_controller(driver, Some(Entity("Out")), rows=rows("")),
            daw_controller(
              driver,
              Some(Entity("Out")),
              rows=rows("s2"),
              version="2",
            ),
          )
        _ => {
          let target : @core.BindingTarget = Property(
            record="Out",
            property="_isDeleted_",
          )
          (
            daw_controller(driver, Some(target)),
            daw_controller(
              driver,
              Some(target),
              doomed=id => id == "a",
              version="2",
            ),
          )
        }
      }
      let (asked, gone, outcome) = daw_run(before, after, what != "made anew")
      let label = "\{what}, \{@debug.to_string(driver.dialect())}"
      if gone.length() < 4 {
        wrong.push("\{label}: only \{gone.join(" ")} went, \{outcome}")
      }
      if asked != gone || outcome != "ok" {
        wrong.push(
          "\{label}: asked \{asked.join(" ")}, gone \{gone.join(" ")}, \{outcome}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
async test "what is asked for when the migration cannot be tried can be approved" {
  let wrong : Array[String] = []
  for registered in ["nothing", "another name"] {
    iskm_on_both("daw_untried", async fn(driver) {
      let made = fn(src : String) {
        [
          @computations.TransformRowOutput::EntityRow(
            Map([("id", @driver.SqlValue::Text("out_" + src))]),
          ),
        ]
      }
      let target = Some(@core.BindingTarget::Entity("Out"))
      let (asked, gone, outcome) = daw_run(
        daw_controller(driver, target, rows=made, by_events=true),
        daw_controller(driver, target, rows=made, by_events=true, version="2"),
        false,
        handlers=if registered == "nothing" {
          MigrationHandlers::empty()
        } else {
          MigrationHandlers::new(event_rebuild=Map([("mine", _ => None)]))
        },
      )
      // No row is named that stays.
      if outcome != "ok" || asked != ["Out: "] || !gone.is_empty() {
        wrong.push(
          "\{registered}, \{@debug.to_string(driver.dialect())}: asked \{asked.join(" ")}, gone \{gone.join(" ")}, \{outcome}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a rebuild that cannot be done is refused before the migration begins" {
  let target : @core.BindingTarget = Property(
    record="Out",
    property="_isDeleted_",
  )
  iskm_on_both("daw_infeasible", async fn(driver) {
    let before = daw_controller(driver, Some(target))
    let (_, gone, outcome) = daw_run(
      before,
      daw_controller(
        driver,
        Some(target),
        doomed=_ => {
          raise ComputationFailed(
            computation="own",
            message="the rebuild fails",
          )
        },
        version="2",
      ),
      true,
    )
    assert_true(outcome.contains("the rebuild fails"), msg=outcome)
    assert_eq(gone, [])
    // The version before still starts: no migration has begun.
    let _ = MigrationEngine::new().setup(before)
  })
}
