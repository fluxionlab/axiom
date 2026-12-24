// A `Transform` of data whose sources trade rows between two versions makes
// what it makes in an empty database, also when rows it made earlier are gone.
//
// Every scenario runs on SQLite and on PostgreSQL, in one transaction and in
// batches.

///|
/// Deletes the rows of `target` that were made of `sources`, and nothing else:
/// the Transform's account of them stays.
async fn trt_delete(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  target : @core.BindingTarget,
  sources : Array[String],
) -> Unit raise Error {
  let cap = @kernel.Cap::mint()
  let storage = ctrl.storage(cap)
  @driver.with_transaction(cap, driver, async fn(tx) -> Unit {
    for source in sources {
      match target {
        Entity(name) => {
          let row = @storage.MatchExp::Eq("name", Text(source))
          let _ = storage.delete_in_tx(cap, tx, name, row, [])
        }
        Relation(name) => {
          let _ = storage.delete_relation_in_tx(cap, tx, name, source, source, [])
        }
        _ => ()
      }
    }
  })
}

///|
/// The contents of `target`, for an entity with the id where the Transform gives
/// it.
async fn trt_contents(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  target : @core.BindingTarget,
  named : Bool,
) -> Array[String] raise Error {
  guard target is Entity(entity) && named else {
    crp_contents(driver, ctrl, target)
  }
  ctrl
  .find_records(entity)
  .map(row => {
    row.id().unwrap_or("?") +
    "=" +
    row.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?")
  })
  ..sort()
}

///|
async test "sources that trade rows in a new version get them, whichever rows are gone" {
  let shapes : Array[(@core.BindingTarget, Bool)] = [
    (Entity("E1"), true),
    (Entity("E1"), false),
    (Relation("L1"), false),
  ]
  let wrong : Array[String] = []
  for shape in shapes {
    let (target, named) = shape
    for gone in ([[], ["s1"], ["s2"], ["s1", "s2"]] : Array[Array[String]]) {
      for batch_size in rwa_batch_sizes {
        iskm_on_both("trt_traded", async fn(driver) {
          let version = (version : String, traded : Bool) => {
            crp_controller(
              driver,
              [crp_bind("t", target, crp_rows_of_src(), version~)],
              rows=crp_row(target, traded, named),
            )
          }
          let engine = MigrationEngine::new()
          let first = version("1", false)
          let _ = engine.setup(first, options=SetupMigrationOptions::install())
          crp_add_sources(first)
          let made = trt_contents(driver, first, target, named)
          trt_delete(driver, first, target, gone)
          let second = version("2", true)
          let outcome = crp_migrate(engine, second, batch_size?)
          let label = "\{@debug.to_string(target)}, named \{named}, gone \{@debug.to_string(gone)}, batches \{batch_size is Some(_)}, \{@debug.to_string(driver.dialect())}"
          let found = trt_contents(driver, second, target, named)
          if (outcome, found) != ("ok", made) {
            wrong.push("\{label}: \{outcome} \{@debug.to_string(found)}")
            return
          }
          // Each row is the row of the source that makes it now.
          let _ = second
            .test_writer(@test_support.TestCap::mint())
            .delete_fact("Src", Eq("id", Text("s1")))
          let left = crp_contents(driver, second, target)
          let expected = if target is Relation(_) { ["s1-s1"] } else { ["s1"] }
          if left != expected {
            wrong.push("\{label}: without s1 \{@debug.to_string(left)}")
          }
        })
      }
    }
  }
  assert_eq(wrong, [])
}

///|
/// `Out`, a row for each `Src` with the id `row_` and the name the source gives
/// it; a `Drop` deletes the row it names.
fn trt_dropping_controller(
  driver : &@driver.DatabaseDriver,
  version : String,
  name_of : (String) -> String,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "trt",
      entities=[
        @core.Entity::new("Src", properties=[]),
        @core.Entity::new("Drop", properties=[@core.Property::string("row")]),
        @core.Entity::new("Out", properties=[
          @core.Property::string("name", nullable=true),
          @core.Property::boolean("_isDeleted_", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rows"),
          target=Entity("Out"),
          version=Some(version),
          spec=Transform(
            @core.TransformSpec::new(
              track=DataTrack(record_name="Src", attribute_query=["id"]),
              callback_name="rows",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("dropped"),
          target=Property(record="Out", property="_isDeleted_"),
          spec=Transform(
            @core.TransformSpec::new(
              track=EventTrack(event_deps=[
                @core.EventDepSpec::new("drop", "Drop"),
              ]),
              callback_name="dropped",
            ),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("rows", fn(_ctx, source) {
    let name = name_of(source.id().unwrap_or(""))
    [EntityRow(Map([("id", Text("row_" + name)), ("name", Text(name))]))]
  })
  callbacks.register_transform_event_target("dropped", fn(_ctx, event) {
    match event.record.bind(row => row.get("row")) {
      Some(Text(row)) => [row]
      _ => []
    }
  })
  callbacks.register_transform_event_property("dropped", (_, _, _, _) => {
    Some(Bool(true))
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
async test "rows deleted as the schema declares are made again for the sources that make them now" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("trt_dropped", async fn(driver) {
      let engine = MigrationEngine::new()
      let first = trt_dropping_controller(driver, "1", source => source)
      let _ = engine.setup(first, options=SetupMigrationOptions::install())
      let writer = first.test_writer(@test_support.TestCap::mint())
      for id in ["s1", "s2"] {
        let _ = writer.create_fact("Src", Map([("id", Text(id))]))
      }
      for id in ["s1", "s2"] {
        let _ = writer.create_fact("Drop", Map([("row", Text("row_" + id))]))
      }
      let out : @core.BindingTarget = Entity("Out")
      assert_eq(trt_contents(driver, first, out, true), [])
      let second = trt_dropping_controller(driver, "2", source => {
        if source == "s1" {
          "s2"
        } else {
          "s1"
        }
      })
      assert_eq(crp_migrate(engine, second, batch_size?), "ok")
      assert_eq(trt_contents(driver, second, out, true), [
        "row_s1=s1", "row_s2=s2",
      ])
    })
  }
}

///|
async test "a row lost to another source's account is made again by the next rebuild" {
  for batch_size in rwa_batch_sizes {
    iskm_on_both("trt_lost", async fn(driver) {
      let engine = MigrationEngine::new()
      let first = trt_dropping_controller(driver, "1", source => source)
      let _ = engine.setup(first, options=SetupMigrationOptions::install())
      let writer = first.test_writer(@test_support.TestCap::mint())
      for id in ["s1", "s2"] {
        let _ = writer.create_fact("Src", Map([("id", Text(id))]))
      }
      // What an earlier version left: one row that both sources have on record.
      for
        sql in [
          "DELETE FROM \"Out\" WHERE \"id\" = 'row_s1'", "UPDATE \"_RealDictionary_\" SET \"value_text\" = REPLACE(\"value_text\", 'row_s1', 'row_s2') WHERE \"key\" LIKE '%s1'",
        ] {
        let _ = driver.execute(sql, [])
      }
      let second = trt_dropping_controller(driver, "2", source => source)
      assert_eq(crp_migrate(engine, second, batch_size?), "ok")
      assert_eq(trt_contents(driver, second, Entity("Out"), true), [
        "row_s1=s1", "row_s2=s2",
      ])
    })
  }
}

///|
/// `Out`, whose rows are what their name is, made by the sources as `names` says.
fn trt_keyed_controller(
  driver : &@driver.DatabaseDriver,
  version : String,
  names : Map[String, Array[String]],
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "trt_keyed",
      entities=[
        @core.Entity::new("Src", properties=[]),
        @core.Entity::new(
          "Out",
          properties=[
            @core.Property::string("name"),
            @core.Property::string("made_by", nullable=true),
          ],
          identity=Some(@core.EntityIdentity::new("by_name", ["name"])),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rows"),
          target=Entity("Out"),
          version=Some(version),
          spec=Transform(
            @core.TransformSpec::new(
              track=DataTrack(record_name="Src", attribute_query=["id"]),
              callback_name="rows",
            ),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("rows", fn(_ctx, source) {
    names
    .get(source.id().unwrap_or(""))
    .unwrap_or([])
    .map(name => {
      @computations.TransformRowOutput::EntityRow(
        Map([("name", Text(name)), ("made_by", Text("version " + version))]),
      )
    })
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
async test "a row with another natural key is another row, and one with the same stays" {
  // what the sources make before and after, and whether the row 'a' stays
  let cases : Array[
    (Map[String, Array[String]], Map[String, Array[String]], Bool),
  ] = [
    ({ "s1": ["a"] }, { "s1": ["b"] }, false),
    // One row for both, which one of them does not want any more, or neither.
    ({ "s1": ["a"], "s2": ["a"] }, { "s2": ["b"] }, false),
    ({ "s1": ["a"], "s2": ["a"] }, { "s1": ["a"], "s2": ["b"] }, true),
    ({ "s1": ["a"], "s2": ["a"] }, { "s1": ["b"], "s2": ["b"] }, false),
    ({ "s1": ["a"], "s2": ["b"] }, { "s1": ["b"], "s2": ["a"] }, true),
    ({ "s1": ["b", "a"] }, { "s1": ["a", "c"] }, true),
  ]
  for i, case in cases {
    let (first, second, stays) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("trt_keyed", async fn(driver) {
        let engine = MigrationEngine::new()
        let ctrl = trt_keyed_controller(driver, "1", first)
        let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
        let writer = ctrl.test_writer(@test_support.TestCap::mint())
        for id in ["s1", "s2"] {
          let _ = writer.create_fact("Src", Map([("id", Text(id))]))
        }
        let of_a = "SELECT \"id\" FROM \"Out\" WHERE \"name\" = 'a'"
        let a = upk_first(driver, of_a)
        let ctrl = trt_keyed_controller(driver, "2", second)
        if !stays {
          // Its deletion has to be approved.
          let outcome = crp_migrate(engine, ctrl, batch_size?, deletions=[])
          assert_eq((i, outcome == "ok"), (i, false))
          assert_eq((i, upk_first(driver, of_a)), (i, a))
        }
        assert_eq((i, crp_migrate(engine, ctrl, batch_size?)), (i, "ok"))
        let wanted : Array[String] = []
        for _, names in second {
          for name in names {
            if !wanted.contains(name) {
              wanted.push(name)
            }
          }
        }
        wanted.sort()
        let found = ctrl
          .find_records("Out")
          .map(row => {
            row.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?") +
            ", " +
            row.get("made_by").bind(@driver.SqlValue::as_text).unwrap_or("?")
          })
        found.sort()
        assert_eq((i, found), (i, wanted.map(name => name + ", version 2")))
        assert_eq((i, upk_first(driver, of_a) == a), (i, stays))
      })
    }
  }
}
