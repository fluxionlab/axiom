// `Entity.retention` on event-folded entities whose binding spec carries an
// `async_config`.
//
// - With the builtin registry only, the binding's handle is the builtin
//   `Transform` handle: rows are folded in the dispatch transaction and
//   retention must prune them exactly like the fact control.
// - With an `AsyncComputationEngine` definition registered under the binding id,
//   rows are written when a worker result is applied. Retention prunes the rows
//   that exist when it runs exactly like the fact control. A task still in
//   flight at that moment writes its result afterwards; these tests record what
//   the target holds after such a late return for both result shapes
//   (`Mutations`: appends; `EntityRecords`: replaces every row of the target).

///|
fn efa_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn efa_ttl() -> @core.EntityRetention {
  @core.EntityRetention::Ttl(
    partition_by=[],
    ttl=@core.RetentionTtl::new(
      timestamp_property="created_at",
      max_age_ms=1_000L,
    ),
  )
}

///|
/// `Doc` is folded from the events of `interactions`, or of all when there are none.
fn efa_schema(
  interactions : Array[String],
) -> @core.Schema raise @core.SchemaError {
  let props = [
    @core.Property::string("title"),
    @core.Property::int("created_at"),
  ]
  let doc = @core.Entity::new(
    "Doc",
    properties=props,
    retention=Some(efa_ttl()),
  )
  let fact_doc = @core.Entity::new(
    "FactDoc",
    properties=props,
    retention=Some(efa_ttl()),
  )
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "title",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "efa_mod",
      entities=[doc, fact_doc],
      interactions=[
        @core.Interaction::public(
          name="CreateDoc",
          action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
          payload=Some(payload),
        ),
        @core.Interaction::public(
          name="CreateFactDoc",
          action=@core.Action::new(
            "createFactDoc",
            kind=@core.ActionKind::Create,
          ),
          payload=Some(payload),
          data=Some(@core.Data::new("FactDoc")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("efa_doc_folder"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", interactions),
              ]),
              callback_name="efa_make_doc",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn efa_payload_title(ev : @storage.RecordMutationEvent) -> String {
  let rec = match ev.record {
    Some(r) => r
    None => return "<none>"
  }
  let raw = match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return "<none>"
  }
  let j = @json.parse(raw) catch { _ => return "<none>" }
  match j {
    Object(m) =>
      match m.get("title") {
        Some(String(s)) => s
        _ => "<none>"
      }
    _ => "<none>"
  }
}

///|
fn efa_controller(
  schema : @core.Schema,
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller raise {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("efa_make_doc", fn(_ctx, ev) {
    let created_at = match ev.record {
      Some(r) => r.get("created_at").unwrap_or(@driver.SqlValue::Null)
      None => @driver.SqlValue::Null
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("title", efa_text(efa_payload_title(ev))),
          ("created_at", created_at),
        ]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_action("CreateFactDoc", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "FactDoc",
      Map([
        ("title", ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)),
        ("created_at", @driver.SqlValue::Int(wctx.now_ms())),
      ]),
    )
  })
  ctrl
}

///|
fn efa_ictx(title : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    user_id=Some("u1"),
    payload=Map([("title", efa_text(title))]),
  )
}

///|
fn efa_titles(rows : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    match r.get("title") {
      Some(@driver.SqlValue::Text(s)) => out.push(s)
      _ => out.push("<missing>")
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
/// Builtin registry only: the `async_config` binding is folded synchronously.
async fn efa_builtin_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = efa_schema(["CreateDoc"])
  assert_true(schema.is_derived_entity("Doc"))
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = efa_controller(schema, drv, clock)
  ctrl.setup()
  for title in ["old-1", "old-2"] {
    let _ = ctrl.dispatch("CreateDoc", efa_ictx(title))
    let _ = ctrl.dispatch("CreateFactDoc", efa_ictx(title))
  }
  clock.set(1_000_000L)
  let _ = ctrl.dispatch("CreateDoc", efa_ictx("fresh"))
  let _ = ctrl.dispatch("CreateFactDoc", efa_ictx("fresh"))
  // Rows exist right after dispatch: no worker was involved.
  assert_eq(ctrl.count("Doc"), 3)
  let report = ctrl.maintain_entity_retention()
  assert_eq(efa_titles(ctrl.find_records("FactDoc")), ["fresh"])
  assert_eq(efa_titles(ctrl.find_records("Doc")), ["fresh"])
  assert_eq(report.removed, 4)
}

///|
/// Shape of the async return applied by the engine definition.
priv enum EfaReturnShape {
  AppendMutations
  ReplaceEntityRecords
}

///|
/// Decodes the worker result `{"rows": [{"title", "created_at"}, ...]}`.
fn efa_rows_from_result(result : Json?) -> Array[Map[String, @driver.SqlValue]] {
  let out : Array[Map[String, @driver.SqlValue]] = []
  let rows = match result {
    Some(Object(m)) =>
      match m.get("rows") {
        Some(Array(rs)) => rs
        _ => []
      }
    _ => []
  }
  for r in rows {
    match r {
      Object(m) => {
        let t = match m.get("title") {
          Some(String(s)) => s
          _ => "<none>"
        }
        let c = match m.get("created_at") {
          Some(Number(n, ..)) => n.to_int64()
          _ => 0L
        }
        out.push(
          Map([("title", efa_text(t)), ("created_at", @driver.SqlValue::Int(c))]),
        )
      }
      _ => ()
    }
  }
  out
}

///|
fn efa_engine(
  shape : EfaReturnShape,
) -> @async_computations.AsyncComputationEngine raise {
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "efa_doc_folder",
      @runtime.ComputationTarget::Entity("Doc"),
      data_dep_sources=[@core.interaction_event_entity_name],
      compute=fn(_ctx, _host_id) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=async fn(rctx, result, _args) {
        let rows = efa_rows_from_result(result)
        match shape {
          AppendMutations => {
            let emitted : Array[@storage.RecordMutationEvent] = []
            for row in rows {
              let _ = rctx.comp_ctx.create_owned_entity("Doc", row, emitted)
            }
            @async_computations.AsyncReturnApplyResult::Mutations
          }
          ReplaceEntityRecords =>
            @async_computations.AsyncReturnApplyResult::EntityRecords(rows)
        }
      },
    ),
  )
  engine
}

///|
/// Worker result carrying the rows the async return writes. An `EntityRecords`
/// return is the callback's view of the whole target, so it lists every row it
/// knows about; a `Mutations` return lists only the rows it adds.
fn efa_result(rows : Array[(String, Int64)]) -> Json {
  let items : Array[Json] = []
  for row in rows {
    let (title, created_at) = row
    items.push(
      Json::object(
        Map([
          ("title", Json::string(title)),
          ("created_at", Json::number(created_at.to_double())),
        ]),
      ),
    )
  }
  Json::object(Map([("rows", Json::array(items))]))
}

///|
/// Rows a return writes: only the new rows for `Mutations`, the callback's whole
/// view (all rows it has produced so far) for `EntityRecords`.
fn efa_return_rows(
  shape : EfaReturnShape,
  produced : Array[(String, Int64)],
) -> Array[(String, Int64)] {
  match shape {
    AppendMutations => [produced[produced.length() - 1]]
    ReplaceEntityRecords => produced.copy()
  }
}

///|
async fn efa_latest_task_id(
  engine : @async_computations.AsyncComputationEngine,
  drv : &@driver.DatabaseDriver,
) -> Int64 {
  let tasks = engine.list_tasks(drv, "efa_doc_folder")
  tasks[tasks.length() - 1].id
}

///|
async fn efa_apply(
  engine : @async_computations.AsyncComputationEngine,
  ctrl : @runtime.Controller,
  drv : &@driver.DatabaseDriver,
  task_id : Int64,
  result : Json,
) -> @async_computations.AsyncReturnOutcome {
  let _ = engine.complete_task_as_worker(drv, "efa_doc_folder", task_id, result)
  engine.handle_async_return(ctrl, "efa_doc_folder", task_id)
}

///|
/// Engine-backed async folding: returns observed facts as
/// `(rows_before_retention, rows_after_retention, late_return_outcome, rows_after_late_return)`.
async fn efa_engine_run(
  drv : &@driver.DatabaseDriver,
  shape : EfaReturnShape,
) -> (
  Array[String],
  Array[String],
  @async_computations.AsyncReturnOutcome,
  Array[String],
) {
  // A definition of an engine has a task made for every interaction.
  let schema = efa_schema([])
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = efa_controller(schema, drv, clock)
  let engine = efa_engine(shape)
  engine.attach(ctrl)
  ctrl.setup()
  // An expired row of each kind at t=1000.
  let produced : Array[(String, Int64)] = [("old", 1_000L)]
  let _ = ctrl.dispatch("CreateDoc", efa_ictx("old"))
  let t_old = efa_latest_task_id(engine, drv)
  assert_true(
    efa_apply(
      engine,
      ctrl,
      drv,
      t_old,
      efa_result(efa_return_rows(shape, produced)),
    )
    is @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let _ = ctrl.dispatch("CreateFactDoc", efa_ictx("old"))
  clock.set(1_000_000L)
  // A fresh row of each kind.
  produced.push(("fresh", 1_000_000L))
  let _ = ctrl.dispatch("CreateDoc", efa_ictx("fresh"))
  let t_fresh = efa_latest_task_id(engine, drv)
  assert_true(
    efa_apply(
      engine,
      ctrl,
      drv,
      t_fresh,
      efa_result(efa_return_rows(shape, produced)),
    )
    is @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let _ = ctrl.dispatch("CreateFactDoc", efa_ictx("fresh"))
  // A task still in flight when retention runs.
  let _ = ctrl.dispatch("CreateDoc", efa_ictx("late"))
  let t_late = efa_latest_task_id(engine, drv)
  let before = efa_titles(ctrl.find_records("Doc"))
  let _ = ctrl.maintain_entity_retention()
  // At the moment retention runs, the event-folded rows are pruned exactly like
  // the fact control.
  assert_eq(efa_titles(ctrl.find_records("FactDoc")), ["fresh"])
  let after = efa_titles(ctrl.find_records("Doc"))
  // The in-flight task returns a row carrying an already-expired timestamp.
  produced.push(("late", 1_000L))
  let late = efa_apply(
    engine,
    ctrl,
    drv,
    t_late,
    efa_result(efa_return_rows(shape, produced)),
  )
  (before, after, late, efa_titles(ctrl.find_records("Doc")))
}

///|
async fn efa_on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(drv)
  drv.close()
}

///|
async fn efa_on_pg(
  label : String,
  f : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(label, max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    f(drv)
  })
}

///|
async fn efa_engine_assert(
  drv : &@driver.DatabaseDriver,
  shape : EfaReturnShape,
) -> Unit {
  let (before, after, late, after_late) = efa_engine_run(drv, shape)
  assert_eq(before, efa_sorted(["old", "fresh"]))
  assert_eq(after, ["fresh"])
  assert_true(
    late
    is @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  match shape {
    // The late row is appended after retention ran; it stays until the next run.
    AppendMutations => assert_eq(after_late, efa_sorted(["fresh", "late"]))
    // The late return replaces every row of the target with the callback's view,
    // which still contains the row retention pruned: that row is written again.
    ReplaceEntityRecords =>
      assert_eq(after_late, efa_sorted(["fresh", "late", "old"]))
  }
}

///|
fn efa_sorted(xs : Array[String]) -> Array[String] {
  let out = xs.copy()
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
async test "event-folded async retention sqlite: builtin registry folds an async_config Transform synchronously and retention prunes it like a fact entity" {
  efa_on_sqlite(async fn(drv) { efa_builtin_run(drv) })
}

///|
async test "event-folded async retention pg: builtin registry folds an async_config Transform synchronously and retention prunes it like a fact entity" {
  efa_on_pg("efa_builtin", async fn(drv) { efa_builtin_run(drv) })
}

///|
async test "event-folded async retention sqlite: engine-applied rows are pruned like a fact entity; a late Mutations return appends" {
  efa_on_sqlite(async fn(drv) {
    efa_engine_assert(drv, EfaReturnShape::AppendMutations)
  })
}

///|
async test "event-folded async retention pg: engine-applied rows are pruned like a fact entity; a late Mutations return appends" {
  efa_on_pg("efa_append", async fn(drv) {
    efa_engine_assert(drv, EfaReturnShape::AppendMutations)
  })
}

///|
async test "event-folded async retention sqlite: engine-applied rows are pruned like a fact entity; a late EntityRecords return replaces all rows" {
  efa_on_sqlite(async fn(drv) {
    efa_engine_assert(drv, EfaReturnShape::ReplaceEntityRecords)
  })
}

///|
async test "event-folded async retention pg: engine-applied rows are pruned like a fact entity; a late EntityRecords return replaces all rows" {
  efa_on_pg("efa_replace", async fn(drv) {
    efa_engine_assert(drv, EfaReturnShape::ReplaceEntityRecords)
  })
}
