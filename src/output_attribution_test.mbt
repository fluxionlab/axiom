// Rows and links a computation returns are written by the framework. One that
// carries a column the computation may not write is the failure of that
// computation, named by its id with the record and the column: whoever caused
// it to run wrote only columns of their own. A computation that asks for the
// write itself, through its context, gets the refusal of the write.
//
// `w` writes `Out` rows or `Lk` links from `Src`; their column `tagged` belongs
// to another computation, `t`. Every case runs on SQLite and on PostgreSQL.

///|
fn oat_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
#derive(Debug)
priv enum OatVia {
  DataTrack
  EventTrack
  Projection
  AsyncAtOnce
  AsyncResolved
  AsyncDelivered
}

///|
fn OatVia::is_async(self : OatVia) -> Bool {
  self is (AsyncAtOnce | AsyncResolved | AsyncDelivered)
}

///|
/// The columns of a returned row: those of `w`, and `extra` when the source
/// row says so.
fn oat_columns(
  source : @storage.Record,
  extra : String,
) -> Map[String, @driver.SqlValue] {
  let out = Map([("code", oat_text("c"))])
  match source.get("mode") {
    Some(Text("own")) => out.set("note", oat_text("first"))
    Some(Text("extra")) => out.set(extra, oat_text("forged"))
    _ => ()
  }
  out
}

///|
fn oat_ends(source : @storage.Record) -> (String, String) {
  (
    source.id().unwrap_or(""),
    source.get("peer").bind(@driver.SqlValue::as_text).unwrap_or(""),
  )
}

///|
fn oat_schema(
  via : OatVia,
  relation : Bool,
  config : @core.AsyncConfig,
) -> @core.Schema raise Error {
  let columns = fn() {
    [
      @core.Property::string("code", nullable=true),
      @core.Property::string("note", nullable=true),
      @core.Property::string("tagged", nullable=true),
    ]
  }
  let transform = fn(track : @core.TransformTrack) {
    @core.ComputationSpec::Transform({
      track,
      callback_name: "rows",
      async_config: None,
    })
  }
  let spec = match via {
    DataTrack =>
      transform(
        @core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
          "peer", "mode",
        ]),
      )
    EventTrack =>
      transform(
        @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "e",
            "Src",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      )
    Projection =>
      @core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="Src",
          key_properties=["code"],
          callback_name="rows",
        ),
      )
    AsyncAtOnce | AsyncResolved | AsyncDelivered =>
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name="w",
          data_deps=[
            @core.DataDepSpec::new(
              "s",
              @core.DataDepKind::RecordDep(
                record_name="Src",
                attribute_query=["peer", "mode"],
                match_exp=None,
              ),
            ),
          ],
          async_config=Some(config),
        ),
      )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "oat",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("peer"),
          @core.Property::string("mode"),
        ]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new("Out", properties=columns()),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Lk"),
          source="Src",
          source_property="peers",
          target="Peer",
          target_property="sources",
          cardinality=@core.Cardinality::ManyToMany,
          properties=columns(),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("w"),
          target=if relation {
            @core.BindingTarget::Relation("Lk")
          } else {
            @core.BindingTarget::Entity("Out")
          },
          spec~,
        ),
        @core.ComputationBinding::new(
          id=Some("t"),
          target=@core.BindingTarget::Property(
            record=if relation { "Lk" } else { "Out" },
            property="tagged",
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="t"),
          ),
        ),
      ],
    ),
  ])
}

///|
/// When the source row of the mode `extra` comes to `w`.
priv enum OatWhen {
  /// It is created so.
  Created
  /// It was created in the mode `own` and is changed; the row `w` has for it is
  /// kept.
  Changed
  /// The same, and its peer changes too: a link of `w` gets another end.
  Moved
  /// It was changed so while `w` did not look, and `w` computes in full at the
  /// next `setup`.
  SetUp
}

///|
/// Creates a source row and does with it what `at` says. Returns what each step
/// came to and the rows `w` has afterwards. With `itself`, an asynchronous `w` writes the row
/// through its context and does not return it.
async fn oat_run(
  driver : &@driver.DatabaseDriver,
  via : OatVia,
  relation : Bool,
  at : OatWhen,
  extra : String,
  itself : Bool,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = oat_schema(via, relation, config)
  let blind : Ref[Bool] = Ref(false)
  let row = fn(source : @storage.Record) {
    let extra = if blind.val { "note" } else { extra }
    if relation {
      let (s, t) = oat_ends(source)
      @computations.TransformRowOutput::relation(
        source_id=s,
        target_id=t,
        properties=oat_columns(source, extra),
      )
    } else {
      @computations.TransformRowOutput::entity(oat_columns(source, extra))
    }
  }
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "t",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  match via {
    DataTrack => cbs.register_transform_data("rows", fn(_ctx, r) { [row(r)] })
    EventTrack =>
      cbs.register_transform_event("rows", fn(_ctx, ev) {
        match ev.record {
          Some(r) => [row(r)]
          None => []
        }
      })
    Projection =>
      cbs.register_keyed_projection("rows", fn(_ctx, _alias, r, _deps) {
        [row(r)]
      })
    _ => ()
  }
  let controller = fn() {
    @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
  }
  let ctrl = controller()
  let engine = @async_computations.AsyncComputationEngine::new()
  if via.is_async() {
    let write_itself = async fn(
      ctx : @runtime.ComputationContext,
    ) -> Unit raise @runtime.RuntimeError {
      for source in ctx.find_records("Src") {
        if relation {
          let (s, t) = oat_ends(source)
          let _ = ctx.create_owned_relation(
            "Lk",
            s,
            t,
            [],
            properties=oat_columns(source, extra),
          )
        } else {
          let _ = ctx.create_owned_entity("Out", oat_columns(source, extra), [])
        }
      }
    }
    let links = async fn(
      ctx : @runtime.ComputationContext,
    ) -> Array[@async_computations.AsyncRelationLink] raise @runtime.RuntimeError {
      ctx
      .find_records("Src")
      .map(fn(source) {
        let (s, t) = oat_ends(source)
        @async_computations.AsyncRelationLink::new(
          s,
          t,
          properties=oat_columns(source, extra),
        )
      })
    }
    let rows = async fn(
      ctx : @runtime.ComputationContext,
    ) -> Array[Map[String, @driver.SqlValue]] raise @runtime.RuntimeError {
      ctx.find_records("Src").map(fn(source) { oat_columns(source, extra) })
    }
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "w",
        if relation {
          @runtime.ComputationTarget::Relation("Lk")
        } else {
          @runtime.ComputationTarget::Entity("Out")
        },
        data_dep_sources=["Src"],
        watched_properties=Map([("Src", ["mode"])]),
        config~,
        skip_setup_init=Some(true),
        compute=async fn(ctx, _hid) {
          if via is AsyncDelivered {
            @async_computations.AsyncComputeOutcome::Async(
              args=Json::null(),
              freshness_key=None,
            )
          } else if via is AsyncResolved {
            @async_computations.AsyncComputeOutcome::Resolved(
              result=Json::null(),
              args=Json::null(),
            )
          } else if itself {
            write_itself(ctx)
            @async_computations.AsyncComputeOutcome::SyncMutations
          } else if relation {
            @async_computations.AsyncComputeOutcome::SyncRelationLinks(
              links(ctx),
            )
          } else {
            @async_computations.AsyncComputeOutcome::SyncEntityRecords(
              rows(ctx),
            )
          }
        },
        async_return=async fn(rctx, _result, _args) {
          if itself {
            write_itself(rctx.comp_ctx)
            @async_computations.AsyncReturnApplyResult::Mutations
          } else if relation {
            @async_computations.AsyncReturnApplyResult::RelationLinks(
              links(rctx.comp_ctx),
            )
          } else {
            @async_computations.AsyncReturnApplyResult::EntityRecords(
              rows(rctx.comp_ctx),
            )
          }
        },
      ),
    )
    engine.attach(ctrl)
  }
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let peer = tw.create_fact("Peer", Map([("label", oat_text("p"))])).id()
  let step = async fn(write : async () -> Unit raise Error) -> String {
    try {
      write()
      if via.is_async() {
        for task in engine.list_tasks(driver, "w") {
          if task.status is @async_computations.AsyncTaskStatus::Pending {
            let _ = engine.complete_task_as_worker(
              driver,
              "w",
              task.id,
              Json::string("done"),
            )
            let _ = engine.handle_async_return(ctrl, "w", task.id)
          }
        }
      }
      "written"
    } catch {
      err => oat_outcome(err)
    }
  }
  let create = async fn(mode : String) raise Error {
    let _ = tw.create_fact(
      "Src",
      Map([("peer", oat_text(peer.unwrap_or(""))), ("mode", oat_text(mode))]),
    )
  }
  let change = async fn(patch : Map[String, @driver.SqlValue]) raise Error {
    let _ = tw.update_fact("Src", @storage.MatchExp::All, patch)
  }
  let outcomes = match at {
    Created => [step(() => create("extra"))]
    Changed =>
      [
        step(() => create("own")),
        step(() => change(Map([("mode", oat_text("extra"))]))),
      ]
    Moved => {
      let other = tw.create_fact("Peer", Map([("label", oat_text("q"))])).id()
      [
        step(() => create("own")),
        step(() => {
          change(
            Map([
              ("mode", oat_text("extra")),
              ("peer", oat_text(other.unwrap_or(""))),
            ]),
          )
        }),
      ]
    }
    SetUp => {
      blind.val = true
      let created = step(() => create("extra"))
      blind.val = false
      [created, step(() => controller().setup())]
    }
  }
  let left = if relation {
    ctrl.find_relations("Lk")
  } else {
    ctrl.find_records("Out")
  }
  let shown = left.map(fn(r) {
    ["code", "note", "tagged"]
    .map(fn(c) { r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-") })
    .join("/")
  })
  outcomes.join(", ") + " [" + shown.join(" ") + "]"
}

///|
fn oat_outcome(err : Error) -> String {
  match err {
    @async_computations.AsyncError::Runtime(inner) => oat_outcome(inner)
    @runtime.RuntimeError::ComputationFailed(computation~, message~) =>
      computation + " failed (" + message + ")"
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      "refused(" + entity + "." + field + ")"
    other => @debug.to_string(other)
  }
}

///|
async fn oat_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("oat_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  if on_sqlite == on_postgres {
    on_sqlite
  } else {
    "sqlite: " + on_sqlite + "; postgres: " + on_postgres
  }
}

///|
let oat_all : Array[OatVia] = [
  DataTrack,
  EventTrack,
  Projection,
  AsyncAtOnce,
  AsyncResolved,
  AsyncDelivered,
]

///|
/// Runs every way of returning rows, as rows and as links.
async fn oat_check(
  label : String,
  vias : Array[OatVia],
  at : OatWhen,
  extra : String,
  itself : Bool,
  expected : (String) -> String,
) -> Unit raise Error {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for i, via in vias {
    for relation in [false, true] {
      let record = if relation { "Lk" } else { "Out" }
      let name = @debug.to_string(via) + " " + record + ": "
      actual.push(
        name +
        oat_on_both("\{label}_\{i}_\{record.to_lower()}", async fn(driver) {
          oat_run(driver, via, relation, at, extra, itself)
        }),
      )
      wanted.push(name + expected(record))
    }
  }
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
async test "output attribution: a returned row with a column of another computation is the failure of the one that returned it" {
  oat_check("made", oat_all, Created, "tagged", false, fn(record) {
    "w failed (output attempted to write unowned property 'tagged' on '\{record}') []"
  })
}

///|
async test "output attribution: the same for a row that exists already" {
  oat_check(
    "kept",
    // An event track only adds rows.
    [DataTrack, Projection, AsyncAtOnce, AsyncResolved, AsyncDelivered],
    Changed,
    "tagged",
    false,
    fn(record) {
      "written, w failed (output attempted to write unowned property 'tagged' on '\{record}') [c/first/-]"
    },
  )
}

///|
async test "output attribution: the same for a link that gets another end" {
  oat_check(
    "moved",
    [DataTrack, Projection, AsyncAtOnce, AsyncResolved, AsyncDelivered],
    Moved,
    "tagged",
    false,
    fn(record) {
      "written, w failed (output attempted to write unowned property 'tagged' on '\{record}') [c/first/-]"
    },
  )
}

///|
async test "output attribution: the same when setup computes in full" {
  oat_check("setup", [DataTrack, Projection], SetUp, "tagged", false, fn(
    record,
  ) {
    "written, w failed (output attempted to write unowned property 'tagged' on '\{record}') [c/forged/-]"
  })
}

///|
async test "output attribution: a returned row with a column nothing declares" {
  oat_check("none", oat_all, Created, "absent", false, fn(record) {
    "w failed (output attempted to write unknown property 'absent' on '\{record}') []"
  })
}

///|
async test "output attribution: a write the computation asks for itself is refused as that write" {
  oat_check(
    "self",
    [AsyncAtOnce, AsyncResolved, AsyncDelivered],
    Created,
    "tagged",
    true,
    fn(record) { "refused(\{record}.tagged) []" },
  )
}

///|
async test "output attribution: a returned row with the columns of the computation is written" {
  oat_check("fine", oat_all, Created, "note", false, fn(_record) {
    "written [c/forged/-]"
  })
}
