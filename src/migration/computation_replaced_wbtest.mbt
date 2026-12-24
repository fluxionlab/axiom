// The state kept under the id of a computation belongs to that id together with
// its target. A computation the installed version did not declare on the same
// target starts from empty state, whatever is stored under its id; and the rows
// of an entity or a relation go from the computation that made them to the one
// that replaces it only by being deleted and made anew.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `Src` is the source; `H1`, `H2` have a column of each sort of computation,
/// `E1`, `E2` and `L1`, `L2` are for what computes rows and links. `Q` starts
/// the transfers of a state machine. The entity or relation `without` is not
/// declared.
fn crp_controller(
  driver : &@driver.DatabaseDriver,
  bindings : Array[@core.ComputationBinding],
  rows~ : (String) -> Array[@computations.TransformRowOutput] = _ => [],
  without? : @core.BindingTarget,
  identity? : Array[String],
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let host = fn(name : String) {
    @core.Entity::new(name, properties=[
      text("name"),
      @core.Property::float("mean", nullable=true),
      text("a"),
      text("b"),
      text("stage"),
      text("answer"),
    ])
  }
  let link = fn(name : String) {
    @core.Relation::new(
      name=Some(name),
      source="H1",
      source_property="to_" + name,
      target="H2",
      target_property="from_" + name,
      cardinality=ManyToMany,
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "crp",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        @core.Entity::new("Q", properties=[text("host")]),
        host("H1"),
        host("H2"),
        @core.Entity::new(
          "E1",
          properties=[text("name")],
          identity=identity.map(properties => {
            @core.EntityIdentity::new("e1", properties)
          }),
        ),
        @core.Entity::new("E2", properties=[text("name")]),
      ].filter(e => !(without is Some(Entity(name)) && name == e.name)),
      relations=[link("L1"), link("L2")].filter(r => {
        !(without is Some(Relation(name)) && r.name == name)
      }),
      dictionaries=[
        @core.RealDictionary::new("g1", @core.ScalarType::Float),
        @core.RealDictionary::new("g2", @core.ScalarType::Float),
      ],
      computation_bindings=bindings,
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("rows", fn(_ctx, rec) {
    rows(rec.id().unwrap_or(""))
  })
  cbs.register_transform_event("row", fn(_ctx, event) { rows(event.record_id) })
  cbs.register_keyed_projection("keyed", fn(_ctx, _alias, rec, _deps) {
    rows(rec.id().unwrap_or(""))
  })
  // Whatever is in `E1` is of this one, which makes it anew each time.
  cbs.register_custom_handlers(
    "anew",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((ctx, _host, _deps) => {
        let _ = ctx.delete_owned_entity("E1", All, [])
        for source in ctx.find_records("Src") {
          for row in rows(source.id().unwrap_or("")) {
            if row is EntityRow(fields) {
              let _ = ctx.create_owned_entity("E1", fields, [])
            }
          }
        }
        @runtime.ComputationOutput::Mutations
      }),
    ),
  )
  cbs.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host, _deps) {
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @computations.new_controller(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
    callbacks=Some(cbs),
  )
  crp_define_async(ctrl, bindings)
  ctrl
}

///|
/// Gives each asynchronous one of `bindings` its definition, which `setup` asks for. No worker runs
/// here, so none of them computes anything.
fn crp_define_async(
  ctrl : @runtime.Controller,
  bindings : Array[@core.ComputationBinding],
) -> Unit raise Error {
  let engine = @async_computations.AsyncComputationEngine::new()
  for binding in bindings {
    guard binding.spec.async_config() is Some(config) else { continue }
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "def",
        match binding.target {
          Global(name) => Global(name)
          Entity(name) => Entity(name)
          Relation(name) => Relation(name)
          Property(record~, property~) => Property(entity=record, property~)
          Properties(record~, properties~) => Properties(record~, properties~)
        },
        config~,
        skip_setup_init=Some(true),
        compute=(_ctx, _id) => Skip,
        async_return=(_ctx, _args, _result) => NoOp,
      ),
    )
  }
  engine.attach(ctrl)
}

///|
fn crp_bind(
  id : String,
  target : @core.BindingTarget,
  spec : @core.ComputationSpec,
  version? : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(id=Some(id), target~, spec~, version~)
}

///|
fn crp_rows_of_src(async_table? : String) -> @core.ComputationSpec {
  Transform(
    @core.TransformSpec::new(
      track=DataTrack(record_name="Src", attribute_query=["v"]),
      callback_name="rows",
      async_config=async_table.map(table => {
        @core.AsyncConfig::new(task_record_name=table)
      }),
    ),
  )
}

///|
fn crp_own(
  async_table? : String,
  record~ : String = "Src",
  column~ : String = "v",
  name~ : String = "own",
) -> @core.ComputationSpec {
  Custom(
    @core.CustomComputationSpec::new(
      name~,
      data_deps=[
        @core.DataDepSpec::new(
          "src",
          RecordDep(
            record_name=record,
            attribute_query=[column],
            match_exp=None,
          ),
        ),
      ],
      async_config=async_table.map(table => {
        @core.AsyncConfig::new(task_record_name=table)
      }),
    ),
  )
}

///|
fn crp_machine() -> @core.ComputationSpec {
  StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("open"),
        @core.StateNodeSpec::new("over"),
      ],
      initial_state="open",
      transfers=[
        @core.StateTransferSpec::new(
          current="open",
          next="over",
          trigger_record="Q",
          trigger_mutation=Create,
          target_id_path="record.host",
        ),
      ],
    ),
  )
}

///|
/// Migrates with every decision asked for approved, except that of deletions
/// only those of `deletions`, all of them if it is not given; `decided` says
/// what is decided of a computation, by id, other than what is recommended.
async fn crp_migrate(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  batch_size? : Int32,
  deletions? : Array[MigrationDecision],
  decided? : Map[String, ComputationDecisionKind],
  seen~ : Array[String?] = [],
) -> String {
  let handler : EventRebuildHandlerFn = ctx => {
    if ctx.record is Some(_) {
      seen.push(ctx.persisted_state)
    }
    None
  }
  let event_rebuild = Map([("default_event_handler", handler)])
  try {
    // The diff finds the deletions with the handler under the target's name.
    for c in engine.build_manifest(ctrl.schema).computations {
      event_rebuild[c.data_context] = handler
    }
    let handlers = MigrationHandlers::new(
      event_rebuild~,
      async_completion=Map([("default_async_handler", _ => None)]),
    )
    let diff = engine.generate_migration_diff(ctrl, handlers~)
    let decisions = exec_test_build_decisions(diff, comp_overrides?=decided).filter(d => {
        deletions is None || !(d is MigrationDecision::DestructiveScope(..))
      },
    )
    decisions.append(deletions.unwrap_or([]))
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff, decisions)),
        batch_size~,
        handlers~,
      ),
    )
    "ok"
  } catch {
    e => @debug.to_string(e)
  }
}

///|
/// The keys of the state planted that is still as it was planted.
async fn crp_planted_keys(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let keys = driver
    .query(
      "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \"value_text\" = 'x'",
      [],
    )
    .map(r => r.get("key").bind(@driver.SqlValue::as_text).unwrap())
  keys.sort()
  keys
}

///|
/// Every kind of state, one slot of each, for no row there is.
let crp_kinds : Array[@storage.InternalStateSlot] = [
  ..iskm_rebuilt_kinds, ..iskm_kept_kinds,
]

///|
async test "a computation that moves to another target leaves behind all state kept under its id" {
  let on = fn(record : String, column : String) -> @core.BindingTarget {
    Property(record~, property=column)
  }
  // One of each way a rebuild goes, on the earlier and on the later target.
  let moves : Array[
    (String, @core.ComputationSpec, @core.BindingTarget, @core.BindingTarget),
  ] = [
    ("entry", crp_own(), Global("g1"), Global("g2")),
    ("column", crp_own(), on("H1", "a"), on("H2", "a")),
    ("column of one record", crp_own(), on("H1", "a"), on("H1", "b")),
    (
      "columns",
      crp_own(),
      Properties(record="H1", properties=["a", "b"]),
      Properties(record="H2", properties=["a", "b"]),
    ),
    (
      "one column more",
      crp_own(),
      Properties(record="H1", properties=["a", "b"]),
      Properties(record="H1", properties=["a", "b", "answer"]),
    ),
    ("machine", crp_machine(), on("H1", "stage"), on("H2", "stage")),
    (
      "task",
      crp_own(async_table="AnswerTasks"),
      on("H1", "answer"),
      on("H2", "answer"),
    ),
    ("rows", crp_rows_of_src(), Entity("E1"), Entity("E2")),
    ("links", crp_rows_of_src(), Relation("L1"), Relation("L2")),
  ]
  let wrong : Array[String] = []
  for case in moves {
    let (what, spec, earlier, later) = case
    for batch_size in rwa_batch_sizes {
      for absent in [false, true] {
        // The task table of a computation passes to no other target at once.
        if what == "task" && !absent {
          continue
        }
        iskm_on_both("crp_moved", async fn(driver) {
          let engine = MigrationEngine::new()
          let _ = engine.setup(
            crp_controller(
              driver,
              [crp_bind("t", earlier, spec)],
              without=later,
            ),
            options=SetupMigrationOptions::install(),
          )
          let kept = []
          for owner in ["t", "t:", "T"] {
            for slot in crp_kinds {
              let key = iskm_plant(driver, owner, slot)
              // The counters of a sequence are kept under its name.
              if owner != "t" || slot is SequenceCounter(..) {
                kept.push(key)
              }
            }
          }
          kept.sort()
          if absent {
            assert_eq(
              crp_migrate(
                engine,
                crp_controller(driver, [], without=later),
                batch_size?,
              ),
              "ok",
            )
            // It is gone, and what it kept with it.
            assert_eq((what, crp_planted_keys(driver)), (what, kept))
          }
          let moved = crp_migrate(
            engine,
            crp_controller(driver, [crp_bind("t", later, spec)]),
            batch_size?,
          )
          let left = crp_planted_keys(driver)
          if moved != "ok" || left != kept {
            wrong.push(
              "\{what}, absent between \{absent}: \{moved}, \{left.filter(key => !kept.contains(key)).join(" ")} not cleared, \{kept.filter(key => !left.contains(key)).join(" ")} gone",
            )
          }
        })
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a computation that moves to another target leaves its state behind also when nothing is rebuilt" {
  // The targets that can be moved to with nothing rebuilt; the others ask for
  // a rebuild. The later one is there before, or is new.
  let moves : Array[
    (
      String,
      @core.ComputationSpec,
      @core.BindingTarget,
      @core.BindingTarget,
      Bool,
    ),
  ] = [
    ("entry", crp_own(), Global("g1"), Global("g2"), true),
    ("rows", crp_rows_of_src(), Entity("E1"), Entity("E2"), false),
    ("links", crp_rows_of_src(), Relation("L1"), Relation("L2"), false),
  ]
  for case in moves {
    let (what, spec, earlier, later, there) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("crp_unchanged", async fn(driver) {
        let engine = MigrationEngine::new()
        let _ = engine.setup(
          crp_controller(
            driver,
            [crp_bind("t", earlier, spec)],
            without?=if there { None } else { Some(later) },
          ),
          options=SetupMigrationOptions::install(),
        )
        let kept = []
        for owner in ["t", "t:"] {
          for slot in crp_kinds {
            let key = iskm_plant(driver, owner, slot)
            // The counters of a sequence are kept under its name.
            if owner != "t" || slot is SequenceCounter(..) {
              kept.push(key)
            }
          }
        }
        kept.sort()
        let c2 = crp_controller(driver, [crp_bind("t", later, spec)])
        assert_eq(
          (
            what,
            crp_migrate(
              engine,
              c2,
              batch_size?,
              decided=Map([("t", Unchanged)]),
            ),
          ),
          (what, "ok"),
        )
        assert_eq((what, crp_planted_keys(driver)), (what, kept))
      })
    }
  }
}

///|
async test "a computation on the same target keeps what is no function of the facts, however its columns are listed" {
  let target = fn(properties : Array[String]) -> @core.BindingTarget {
    Properties(record="H1", properties=ReadOnlyArray::from_array(properties))
  }
  for batch_size in rwa_batch_sizes {
    iskm_on_both("crp_same", async fn(driver) {
      let engine = MigrationEngine::new()
      let _ = engine.setup(
        crp_controller(driver, [
          crp_bind("t", target(["a", "b"]), crp_own(), version="1"),
        ]),
        options=SetupMigrationOptions::install(),
      )
      let kept = []
      for slot in iskm_kept_kinds {
        kept.push(iskm_plant(driver, "t", slot))
      }
      kept.sort()
      let c2 = crp_controller(driver, [
        crp_bind("t", target(["b", "a"]), crp_own(), version="2"),
      ])
      assert_eq(crp_migrate(engine, c2, batch_size?), "ok")
      assert_eq(iskm_state_keys(driver), kept)
    })
  }
}

///|
async test "a state machine that moves to another record is in no state there" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("crp_machine", async fn(driver) {
      let engine = MigrationEngine::new()
      let machine = fn(record : String) raise Error {
        crp_controller(driver, [
          crp_bind("t", Property(record~, property="stage"), crp_machine()),
        ])
      }
      let c1 = machine("H1")
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let writer = c1.test_writer(@test_support.TestCap::mint())
      for record in ["H1", "H2"] {
        let _ = writer.create_fact(record, Map([("id", Text("h"))]))
      }
      let _ = writer.create_fact("Q", Map([("host", Text("h"))]))
      assert_eq(read_sm_persisted_state(c1, "t", Some("h")), Some("over"))
      let seen : Array[String?] = []
      let c2 = machine("H2")
      assert_eq(crp_migrate(engine, c2, batch_size?, seen~), "ok")
      assert_true(seen.length() > 0)
      assert_eq(seen.filter(state => state is Some(_)), [])
      assert_eq(read_sm_persisted_state(c2, "t", Some("h")), None)
      // The first transfer leaves the initial state.
      let _ = c2
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Q", Map([("host", Text("h"))]))
      assert_eq(c2.find_records("H2").map(r => r.get("stage")), [
        Some(Text("over")),
      ])
    })
  }
}

///|
/// The row or link a Transform makes for the source `src`: `n` is `src`, or the
/// other source if `swapped`; a row gets an id of its own if `named`.
fn crp_row(
  target : @core.BindingTarget,
  swapped : Bool,
  named : Bool,
) -> (String) -> Array[@computations.TransformRowOutput] {
  src => {
    let n = if swapped { if src == "s1" { "s2" } else { "s1" } } else { src }
    if target is Relation(_) {
      [RelationLink(source_id=n, target_id=n, properties=Map([]))]
    } else {
      let fields : Map[String, @driver.SqlValue] = Map([("name", Text(n))])
      if named {
        fields["id"] = Text("row_" + n)
      }
      [EntityRow(fields)]
    }
  }
}

///|
/// What is in the record of `target`, a line for each row or link.
async fn crp_contents(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  target : @core.BindingTarget,
) -> Array[String] raise Error {
  let out = match target {
    Relation(name) =>
      ctrl
      .storage(@kernel.Cap::mint())
      .find_relations(driver, name)
      .map(r => {
        r.get("source_id").bind(@driver.SqlValue::as_text).unwrap_or("?") +
        "-" +
        r.get("target_id").bind(@driver.SqlValue::as_text).unwrap_or("?")
      })
    Entity(name) =>
      ctrl
      .find_records(name)
      .map(r => r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?"))
    _ => fail("not a record")
  }
  out.sort()
  out
}

///|
/// `Src` s1, s2 and the rows a link needs at its ends.
async fn crp_add_sources(ctrl : @runtime.Controller) -> Unit raise Error {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["s1", "s2", "s3"] {
    for record in ["H1", "H2"] {
      let _ = writer.create_fact(record, Map([("id", Text(id))]))
    }
  }
  for id in ["s1", "s2"] {
    let _ = writer.create_fact("Src", Map([("id", Text(id))]))
  }
}

///|
/// The ways a Transform makes rows: links, rows named by it, rows named for it.
let crp_shapes : Array[(@core.BindingTarget, @core.BindingTarget, Bool)] = [
  (Relation("L1"), Relation("L2"), false),
  (Entity("E1"), Entity("E2"), true),
  (Entity("E1"), Entity("E2"), false),
]

///|
async test "a Transform that moves to another record makes there what it makes in an empty database" {
  for shape in crp_shapes {
    let (earlier, later, named) = shape
    for how in [(false, false), (true, false), (false, true), (true, true)] {
      // Whether a version without the computation comes between, and whether
      // the later record is there before it is computed.
      let (absent, there) = how
      let without = if there { None } else { Some(later) }
      iskm_on_both("crp_transform", async fn(driver) {
        let engine = MigrationEngine::new()
        let spec = crp_rows_of_src()
        let c1 = crp_controller(
          driver,
          [crp_bind("t", earlier, spec)],
          rows=crp_row(earlier, false, named),
          without?,
        )
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        crp_add_sources(c1)
        let made = crp_contents(driver, c1, earlier)
        assert_eq(made.length(), 2)
        if absent {
          let c = crp_controller(driver, [], without?)
          assert_eq(crp_migrate(engine, c), "ok")
        }
        let c2 = crp_controller(
          driver,
          [crp_bind("t", later, spec)],
          rows=crp_row(later, true, named),
        )
        assert_eq(crp_migrate(engine, c2), "ok")
        assert_eq(crp_contents(driver, c2, later), made)
        // What it made before is of the application now.
        assert_eq(crp_contents(driver, c2, earlier), made)
      })
    }
  }
}

///|
async test "two Transforms that trade their records make there what they make in an empty database" {
  for shape in crp_shapes {
    let (one, other, named) = shape
    iskm_on_both("crp_traded", async fn(driver) {
      let engine = MigrationEngine::new()
      let spec = crp_rows_of_src()
      let controller = fn(
        t : @core.BindingTarget,
        u : @core.BindingTarget,
        swapped : Bool,
      ) raise Error {
        crp_controller(
          driver,
          [crp_bind("t", t, spec), crp_bind("u", u, spec)],
          rows=crp_row(one, swapped, named),
        )
      }
      let c1 = controller(one, other, false)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      crp_add_sources(c1)
      let made = crp_contents(driver, c1, one)
      let c2 = controller(other, one, true)
      assert_eq(crp_migrate(engine, c2), "ok")
      assert_eq(crp_contents(driver, c2, one), made)
      assert_eq(crp_contents(driver, c2, other), made)
      for id in ["t", "u"] {
        assert_eq(
          iskm_state_keys(driver)
          .filter(key => key == @storage.internal_state_key(id, TransformIndex))
          .length(),
          1,
        )
      }
    })
  }
}

///|
/// `t` makes the rows of `target` on the installed schema, and `u` on the next.
async fn crp_renamed(
  driver : &@driver.DatabaseDriver,
  engine : MigrationEngine,
  target : @core.BindingTarget,
  named : Bool,
) -> (@runtime.Controller, @runtime.Controller) raise Error {
  let controller = fn(id : String, swapped : Bool) raise Error {
    crp_controller(
      driver,
      [crp_bind(id, target, crp_rows_of_src())],
      rows=crp_row(target, swapped, named),
    )
  }
  let c1 = controller("t", false)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  crp_add_sources(c1)
  // A row the computation did not make.
  let storage = c1.storage(@kernel.Cap::mint())
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) -> Unit {
    if target is Relation(name) {
      let _ = storage.create_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        name,
        "s3",
        "s3",
        [],
      )
    } else if target is Entity(name) {
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        name,
        Map([("name", @driver.SqlValue::Text("s3"))]),
        [],
      )
    }
  })
  (c1, controller("u", true))
}

///|
async test "a Transform declared in place of another makes its rows anew, and keeps those neither made" {
  for shape in crp_shapes {
    let (target, _, named) = shape
    iskm_on_both("crp_renamed", async fn(driver) {
      let engine = MigrationEngine::new()
      let (c1, c2) = crp_renamed(driver, engine, target, named)
      let before = crp_contents(driver, c1, target)
      assert_eq(before.length(), 3)
      assert_eq(crp_migrate(engine, c2), "ok")
      assert_eq(crp_contents(driver, c2, target), before)
      // A source that goes takes its row with it, and only that one.
      let _ = c2
        .test_writer(@test_support.TestCap::mint())
        .delete_fact("Src", Eq("id", Text("s1")))
      assert_eq(
        crp_contents(driver, c2, target),
        before.filter(line => !line.contains("s2")),
      )
    })
  }
}

///|
async test "a Transform declared in place of another deletes no row that was not approved" {
  for shape in crp_shapes {
    let (target, _, named) = shape
    for approved in [0, 1] {
      iskm_on_both("crp_unapproved", async fn(driver) {
        let engine = MigrationEngine::new()
        let (c1, c2) = crp_renamed(driver, engine, target, named)
        let rows = crp_contents(driver, c1, target)
        let state = iskm_state_keys(driver)
        let scopes = exec_test_build_decisions(
          engine.generate_migration_diff(c2),
        ).filter(d => d is MigrationDecision::DestructiveScope(..))
        guard scopes
          is [DestructiveScope(data_context~, record_name~, ids~, reason~)] else {
          fail("one approval is to be asked for: \{@debug.to_string(scopes)}")
        }
        assert_eq(ids.length(), 2)
        let deletions = if approved == 0 {
          []
        } else {
          [
            MigrationDecision::DestructiveScope(
              data_context~,
              record_name~,
              ids=[ids[0]],
              reason~,
            ),
          ]
        }
        assert_true(
          crp_migrate(engine, c2, deletions~).contains(
            "DestructiveComputedOutput",
          ),
        )
        assert_eq(crp_contents(driver, c1, target), rows)
        assert_eq(iskm_state_keys(driver), state)
      })
    }
  }
}

///|
async test "a Transform declared in place of another whose account cannot be read makes no row" {
  for target in crp_records {
    for
      stored in [
        "not json", "{}", "[1]", "[{\"id\":7}]", "[{\"source_id\":\"s1\"}]",
      ] {
      iskm_on_both("crp_unreadable", async fn(driver) {
        let engine = MigrationEngine::new()
        let controller = fn(id : String) raise Error {
          crp_controller(
            driver,
            [crp_bind(id, target, crp_rows_of_src())],
            rows=crp_row(target, false, false),
          )
        }
        let c1 = controller("t")
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        crp_add_sources(c1)
        // The entry of the one source; that of `s2` stays as it was kept.
        iskm_store_row(
          driver,
          @storage.internal_state_key("t", TransformSource(source_id="s1")),
          "value_text",
          Text(stored),
        )
        let made = crp_contents(driver, c1, target)
        assert_eq(made.length(), 2)
        let state = iskm_state_rows(driver)
        let refused = crp_migrate(engine, controller("u"))
        assert_eq(
          (stored, refused.contains("'t' kept no account")),
          (stored, true),
        )
        assert_eq(crp_contents(driver, c1, target), made)
        assert_eq(iskm_state_rows(driver), state)
      })
    }
  }
}

///|
async test "a Transform declared in place of another deletes no row that a third one has an account of" {
  // Ids that begin alike, and one that has nothing in common.
  for third in ["t:", "tt", "w"] {
    iskm_on_both("crp_third", async fn(driver) {
      let target : @core.BindingTarget = Entity("E1")
      let engine = MigrationEngine::new()
      let controller = fn(id : String) raise Error {
        crp_controller(
          driver,
          [
            crp_bind(id, target, crp_rows_of_src()),
            crp_bind(third, Entity("E2"), crp_rows_of_src()),
          ],
          rows=crp_row(target, false, false),
        )
      }
      let c1 = controller("t")
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      crp_add_sources(c1)
      // A row of the application in `E1`, with the id of one of `E2` that the
      // third one says it made.
      let _ = driver.execute(
        "INSERT INTO \"E1\" (\"id\",\"name\") VALUES ('app','app')",
        [],
      )
      iskm_store_row(
        driver,
        @storage.internal_state_key(third, TransformSource(source_id="s9")),
        "value_text",
        Text("[{\"id\":\"app\"}]"),
      )
      let c2 = controller("u")
      assert_eq((third, crp_migrate(engine, c2)), (third, "ok"))
      assert_eq(
        (third, crp_contents(driver, c2, target)),
        (third, ["s1", "s2", "app"]),
      )
    })
  }
}

///|
/// A Transform that makes a row or link when a source is created. It keeps no
/// account of which it made.
fn crp_rows_on_create() -> @core.ComputationSpec {
  Transform(
    @core.TransformSpec::new(
      track=EventTrack(event_deps=[
        @core.EventDepSpec::new("made", "Src", mutation_type=Create),
      ]),
      callback_name="row",
    ),
  )
}

///|
/// `Src` `id` is created, with the row or link of it.
async fn crp_add_source(
  ctrl : @runtime.Controller,
  id : String,
) -> Unit raise Error {
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Src", Map([("id", Text(id))]))
}

///|
let crp_records : Array[@core.BindingTarget] = [Entity("E1"), Relation("L1")]

///|
fn crp_keyed(target : @core.BindingTarget) -> @core.ComputationSpec {
  KeyedProjection(
    @core.KeyedProjectionSpec::single_source(
      record_name="Src",
      attribute_query=["v"],
      key_properties=if target is Relation(_) {
        ["source", "target"]
      } else {
        ["name"]
      },
      callback_name="keyed",
    ),
  )
}

///|
async test "rows of an earlier computation that kept no account of them are for an operator to decide on" {
  let e1 = @core.BindingTarget::Entity("E1")
  let l1 = @core.BindingTarget::Relation("L1")
  // Each sort of computation that makes rows, but a Transform of data that
  // makes them in the transaction of the source. `planted` ones get theirs
  // from a worker, which there is none of here.
  let cases : Array[(@core.BindingTarget, @core.ComputationSpec, Bool)] = [
    (e1, crp_rows_on_create(), false),
    (l1, crp_rows_on_create(), false),
    (e1, crp_own(name="anew"), false),
    (e1, crp_keyed(e1), false),
    (l1, crp_keyed(l1), false),
    (e1, crp_rows_of_src(async_table="RowTasks"), true),
    (l1, crp_rows_of_src(async_table="RowTasks"), true),
  ]
  for case in cases {
    let (target, earlier, planted) = case
    // Under the id of the earlier computation, and under an id of its own.
    for id in ["t", "u"] {
      iskm_on_both("crp_unknown", async fn(driver) {
        let engine = MigrationEngine::new()
        let rows = crp_row(target, false, false)
        let c1 = crp_controller(driver, [crp_bind("t", target, earlier)], rows~)
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        crp_add_sources(
          if planted {
            crp_controller(
              driver,
              [crp_bind("t", target, crp_rows_on_create())],
              rows~,
            )
          } else {
            c1
          },
        )
        let made = crp_contents(driver, c1, target)
        assert_eq(made.length(), 2)
        let state = iskm_state_keys(driver)
        let c2 = crp_controller(
          driver,
          [crp_bind(id, target, crp_rows_of_src())],
          rows~,
        )
        let refused = crp_migrate(engine, c2)
        let place = if target is Relation(_) {
          "relation:L1"
        } else {
          "entity:E1"
        }
        for
          part in [
            "UnrebuildableComputation",
            "'\{id}' is to make the rows of '\{place}' anew",
            "'t' kept no account",
            "Remove 't' in a migration of its own",
          ] {
          assert_eq((part, refused.contains(part)), (part, true))
        }
        assert_eq(crp_contents(driver, c1, target), made)
        assert_eq(iskm_state_keys(driver), state)
        // The way the refusal names: without the earlier computation the rows
        // are of the application, and what takes them over asks to delete them.
        assert_eq(crp_migrate(engine, crp_controller(driver, [])), "ok")
        assert_eq(crp_contents(driver, c1, target), made)
        assert_true(
          crp_migrate(engine, c2, deletions=[]).contains(
            "DestructiveComputedOutput",
          ),
        )
        assert_eq(crp_contents(driver, c1, target), made)
        assert_eq(crp_migrate(engine, c2), "ok")
        assert_eq(crp_contents(driver, c2, target), made)
        crp_add_source(c2, "s3")
        assert_eq(crp_contents(driver, c2, target).length(), 3)
      })
    }
  }
}

///|
async test "a Transform declared in place of a computation that made no row asks for nothing" {
  for target in crp_records {
    for id in ["u", "t"] {
      iskm_on_both("crp_no_rows", async fn(driver) {
        let engine = MigrationEngine::new()
        let rows = crp_row(target, false, false)
        let c1 = crp_controller(
          driver,
          [crp_bind("t", target, crp_rows_on_create())],
          rows~,
        )
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        let c2 = crp_controller(
          driver,
          [crp_bind(id, target, crp_rows_of_src())],
          rows~,
        )
        assert_eq(crp_migrate(engine, c2, deletions=[]), "ok")
        crp_add_sources(c2)
        assert_eq(crp_contents(driver, c2, target).length(), 2)
      })
    }
  }
}

///|
async test "a computation that keeps no account of its rows stops no migration that need not know them" {
  let e1 = @core.BindingTarget::Entity("E1")
  let l1 = @core.BindingTarget::Relation("L1")
  let made = crp_rows_on_create()
  let anew = crp_own(name="anew")
  // The computation, what it is after the migration, the identity its record
  // gets, and what is decided of the computation.
  let cases : Array[
    (
      @core.BindingTarget,
      @core.ComputationSpec,
      @core.ComputationSpec,
      String,
      Array[String]?,
      ComputationDecisionKind?,
    ),
  ] = [
    // It is as it was, and another one is new.
    (e1, made, made, "1", None, None),
    (l1, made, made, "1", None, None),
    (e1, anew, anew, "1", None, None),
    (e1, crp_keyed(e1), crp_keyed(e1), "1", None, None),
    // The handler of the operator rebuilds what follows events.
    (e1, made, made, "2", None, None),
    (l1, made, made, "2", None, None),
    // All rows go when their identity changes.
    (e1, made, crp_rows_of_src(), "1", Some(["name"]), None),
    // The operator leaves the rows as they are.
    (e1, made, crp_rows_of_src(), "1", None, Some(StateOnly)),
    (l1, made, crp_rows_of_src(), "1", None, Some(StateOnly)),
  ]
  for case in cases {
    let (target, earlier, later, version, identity, decision) = case
    iskm_on_both("crp_not_asked", async fn(driver) {
      let engine = MigrationEngine::new()
      let rows = crp_row(target, false, false)
      let c1 = crp_controller(
        driver,
        [crp_bind("t", target, earlier, version="1")],
        rows~,
      )
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      crp_add_sources(c1)
      let before = crp_contents(driver, c1, target)
      assert_eq(before.length(), 2)
      let c2 = crp_controller(
        driver,
        [
          crp_bind("t", target, later, version~),
          crp_bind("x", Global("g1"), crp_own()),
        ],
        rows~,
        identity?,
      )
      let what = "\{@debug.to_string(later)} \{version}"
      let outcome = match decision {
        None => crp_migrate(engine, c2)
        Some(kind) =>
          crp_migrate(engine, c2, decided=Map([("t", kind)]), deletions=[])
      }
      assert_eq((what, outcome), (what, "ok"))
      assert_eq((what, crp_contents(driver, c2, target)), (what, before))
      crp_add_source(c2, "s3")
      assert_eq((what, crp_contents(driver, c2, target).length()), (what, 3))
    })
  }
}

///|
async test "a Transform that follows events from now on takes no notice of the account it kept" {
  for target in crp_records {
    let rows = crp_row(target, false, false)
    let made = crp_rows_on_create()
    // What events make of the rows of a Transform that always followed them,
    // and of one that kept an account before.
    let seen : Array[Array[Array[String]]] = []
    for earlier in [made, crp_rows_of_src()] {
      iskm_on_both("crp_to_events", async fn(driver) {
        let engine = MigrationEngine::new()
        let c1 = crp_controller(driver, [crp_bind("t", target, earlier)], rows~)
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        crp_add_sources(c1)
        let c2 = crp_controller(
          driver,
          [crp_bind("t", target, made, version="2")],
          rows~,
        )
        assert_eq(crp_migrate(engine, c2), "ok")
        let steps = [crp_contents(driver, c2, target)]
        let writer = c2.test_writer(@test_support.TestCap::mint())
        let _ = writer.update_fact(
          "Src",
          Eq("id", Text("s1")),
          Map([("v", Float(1.0))]),
        )
        steps.push(crp_contents(driver, c2, target))
        let _ = writer.delete_fact("Src", Eq("id", Text("s1")))
        steps.push(crp_contents(driver, c2, target))
        crp_add_source(c2, "s3")
        steps.push(crp_contents(driver, c2, target))
        seen.push(steps)
        // Back to data: the account it kept says nothing of the row of `s3`.
        let c3 = crp_controller(
          driver,
          [crp_bind("t", target, crp_rows_of_src(), version="3")],
          rows~,
        )
        assert_true(crp_migrate(engine, c3).contains("kept no account"))
        assert_eq(crp_contents(driver, c2, target), steps[3])
        assert_eq(crp_migrate(engine, crp_controller(driver, [])), "ok")
        assert_eq(crp_migrate(engine, c3), "ok")
        assert_eq(
          crp_contents(driver, c3, target),
          steps[3].filter(line => !line.contains("s1")),
        )
      })
    }
    assert_eq(seen.length(), 4)
    for steps in seen {
      assert_eq(steps, seen[0])
    }
    assert_eq(seen[0].map(lines => lines.length()), [2, 2, 2, 3])
  }
}
