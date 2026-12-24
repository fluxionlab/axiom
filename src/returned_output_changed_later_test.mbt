// What a computation, an asynchronous definition or a runtime hook returned is
// settled when it is returned. The application may keep the maps, the arrays
// and the JSON it returned and change them while the framework is still
// writing; what is written, scheduled or propagated is what was returned.
//
// The change is made by the driver of the test, right before the first
// statement that runs after the return, so that no case depends on timing.
// The other way round, a row the framework gave to a callback and the callback
// changed is not what the framework goes on from.
// Every case runs on SQLite and on PostgreSQL.

///|
fn rcl_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
/// A change the application makes at the next statement, once.
priv struct RclLater {
  mut change : (() -> Unit)?
}

///|
fn RclLater::fire(self : RclLater) -> Unit {
  if self.change is Some(change) {
    self.change = None
    change()
  }
}

///|
priv struct RclTx {
  inner : &@driver.TransactionConn
  later : RclLater
}

///|
impl @driver.TransactionConn for RclTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for RclTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for RclTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for RclTx with fn query(self, sql, params) {
  self.later.fire()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for RclTx with fn execute(self, sql, params) {
  self.later.fire()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for RclTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for RclTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for RclTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct RclDriver {
  inner : &@driver.DatabaseDriver
  later : RclLater
}

///|
impl @driver.DatabaseDriver for RclDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RclDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RclDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RclDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RclDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : RclTx = {
    inner: self.inner.begin_transaction(isolation),
    later: self.later,
  }
  tx
}

///|
impl @driver.DatabaseDriver for RclDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RclDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RclDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for RclDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// How `w` hands what it wants written to the framework.
#derive(Debug)
priv enum RclVia {
  Patch
  PatchStep
  PatchEvent
  DataTrack
  EventTrack
  Projection
  AsyncAtOnce
  AsyncResolved
  AsyncDelivered
}

///|
/// `w` writes `Out` rows, or `Lk` links, from `Src`; for `Patch` it computes
/// the columns `code`, `note` and `size` of the rows, or links, that others
/// create. `tagged` belongs to `t`.
fn rcl_schema(
  via : RclVia,
  relation : Bool,
  config : @core.AsyncConfig,
  unique_code~ : Bool = false,
) -> @core.Schema raise Error {
  let columns = fn() {
    [
      @core.Property::string("code", nullable=true),
      @core.Property::string("note", nullable=true),
      @core.Property::int("size", nullable=true),
      @core.Property::string("tagged", nullable=true),
    ]
  }
  let source : @core.DataDepSpec = @core.DataDepSpec::new(
    "s",
    @core.DataDepKind::RecordDep(
      record_name="Src",
      attribute_query=["peer"],
      match_exp=None,
    ),
  )
  let transform = fn(track : @core.TransformTrack) {
    @core.ComputationSpec::Transform({
      track,
      callback_name: "rows",
      async_config: None,
    })
  }
  let spec = match via {
    PatchEvent =>
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="w", event_deps=[
          @core.EventDepSpec::new(
            "e",
            "Src",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      )
    Patch | PatchStep =>
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="w", data_deps=[source]),
      )
    DataTrack =>
      transform(
        @core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
          "peer",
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
          data_deps=[source],
          async_config=Some(config),
        ),
      )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rcl",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("peer")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "Out",
          properties=columns(),
          constraints=if unique_code {
            [@core.UniqueConstraint::new("out_code", ["code"])]
          } else {
            []
          },
        ),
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
      interactions=[
        @core.Interaction::public(
          name="AddSrc",
          action=@core.Action::new(
            "AddSrc",
            kind=@core.ActionKind::Custom("AddSrc"),
          ),
        ),
      ],
      event_sources=[@core.EventSource::new("src_added", "Src")],
      outboxes=[
        @core.OutboxSpec::new(
          name="src_created",
          topic="src.created",
          source_record="Src",
          payload_fields=["peer"],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("w"),
          target=match via {
            // A custom computation finds the rows of an event itself only if
            // it computes one column.
            PatchStep | PatchEvent =>
              @core.BindingTarget::Property(
                record=if relation { "Lk" } else { "Out" },
                property="code",
              )
            Patch =>
              @core.BindingTarget::Properties(
                record=if relation { "Lk" } else { "Out" },
                properties=["code", "note", "size"],
              )
            _ if relation => @core.BindingTarget::Relation("Lk")
            _ => @core.BindingTarget::Entity("Out")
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
fn rcl_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "t",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  cbs
}

///|
/// Gives `columns` another value for `code`, and `note`, that it did not have.
fn rcl_change_columns(columns : Map[String, @driver.SqlValue]) -> Unit {
  columns["code"] = rcl_text("later")
  columns["note"] = rcl_text("later")
}

///|
async fn rcl_left(
  ctrl : @runtime.Controller,
  relation : Bool,
) -> String raise Error {
  let left = if relation {
    ctrl.find_relations("Lk")
  } else {
    ctrl.find_records("Out")
  }
  let shown = left.map(fn(r) {
    let shown = ["code", "note", "tagged"].map(fn(c) {
      r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-")
    })
    if r.get("size") is Some(Int(size)) {
      shown.push(size.to_string())
    }
    shown.join("/")
  })
  shown.sort()
  shown.join(" ")
}

///|
/// Three peers and one source row; if `w` returns a patch, also the row, or the
/// link, whose columns it computes, and a source row after it.
async fn rcl_facts(
  tw : @runtime.TestWriter,
  via : RclVia,
  relation : Bool,
) -> Unit raise Error {
  let is_patch = via is (Patch | PatchStep | PatchEvent)
  if is_patch && !relation {
    let _ = tw.create_fact("Out", Map([]))
  } else {
    for id in ["one", "two", "pushed"] {
      let _ = tw.create_fact(
        "Peer",
        Map([("id", rcl_text(id)), ("label", rcl_text(id))]),
      )
    }
    let source = tw.create_fact("Src", Map([("peer", rcl_text("one"))]))
    if is_patch {
      let _ = tw.create_relation("Lk", source.id().unwrap_or(""), "one")
    }
  }
  if via is (PatchStep | PatchEvent) {
    let _ = tw.create_fact("Src", Map([("peer", rcl_text("two"))]))
  }
}

///|
/// One source row makes `w` return two rows, with the `code` `one` and `two`
/// (`Patch`: the columns of one row); then the application changes the columns
/// of both and adds a row to the array. Returns the rows `w` has.
async fn rcl_rows_run(
  inner : &@driver.DatabaseDriver,
  via : RclVia,
  relation : Bool,
) -> String raise Error {
  let later : RclLater = { change: None, }
  let driver : RclDriver = { inner, later, }
  let config = @core.AsyncConfig::new()
  let schema = rcl_schema(via, relation, config)
  let columns = fn(code : String) -> Map[String, @driver.SqlValue] {
    Map([("code", rcl_text(code))])
  }
  // The link with `code` = `code` goes from the source row to the peer `code`.
  let row = fn(
    source : @storage.Record,
    code : String,
    own : Map[String, @driver.SqlValue],
  ) {
    if relation {
      let source_id = source.id().unwrap_or("")
      let target_id = code
      @computations.TransformRowOutput::relation(
        source_id~,
        target_id~,
        properties=own,
      )
    } else {
      @computations.TransformRowOutput::entity(own)
    }
  }
  let rows = fn(source : @storage.Record) {
    let (one, two) = (columns("one"), columns("two"))
    let out = [row(source, "one", one), row(source, "two", two)]
    later.change = Some(fn() {
      rcl_change_columns(one)
      rcl_change_columns(two)
      out.push(row(source, "pushed", columns("pushed")))
    })
    out
  }
  let cbs = rcl_callbacks()
  match via {
    Patch | PatchStep | PatchEvent => {
      let patch = fn() {
        let own = columns("one")
        later.change = Some(fn() {
          rcl_change_columns(own)
          own["tagged"] = rcl_text("later")
        })
        @runtime.ComputationOutput::RecordPatch(own)
      }
      cbs.register_custom_handlers(
        "w",
        @computations.CustomComputationHandlers::new(
          plan_incremental=if via is PatchStep {
            Some(fn(_ev) { @runtime.IncrementalPlan::Incremental([], false) })
          } else {
            None
          },
          compute_full=Some(fn(_ctx, _hid, _deps) {
            if via is Patch {
              patch()
            } else {
              @runtime.ComputationOutput::Skip
            }
          }),
          compute_incremental=Some(fn(_ctx, _ev, _hid, _last, _deps) { patch() }),
          apply_event=Some(fn(_ctx, _ev, _hid, _last) { patch() }),
          resolve_target_ids=Some(async fn(
            ctx,
            _ev,
          ) raise @runtime.RuntimeError {
            let hosts = if relation {
              ctx.find_relations("Lk")
            } else {
              ctx.find_records("Out")
            }
            hosts.map(fn(host) { host.id().unwrap_or("") })
          }),
        ),
      )
    }
    DataTrack => cbs.register_transform_data("rows", fn(_ctx, r) { rows(r) })
    EventTrack =>
      cbs.register_transform_event("rows", fn(_ctx, ev) {
        match ev.record {
          Some(r) => rows(r)
          None => []
        }
      })
    Projection =>
      cbs.register_keyed_projection("rows", fn(_ctx, _alias, r, _deps) {
        rows(r)
      })
    AsyncAtOnce | AsyncResolved | AsyncDelivered => ()
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  let is_async = via is (AsyncAtOnce | AsyncResolved | AsyncDelivered)
  if is_async {
    let own_rows = fn() {
      let (one, two) = (columns("one"), columns("two"))
      let out = [one, two]
      later.change = Some(fn() {
        rcl_change_columns(one)
        rcl_change_columns(two)
        out.push(columns("pushed"))
      })
      out
    }
    let own_links = fn(source : @storage.Record) {
      let (one, two) = (columns("one"), columns("two"))
      let link = fn(code : String, own : Map[String, @driver.SqlValue]) {
        @async_computations.AsyncRelationLink::new(
          source.id().unwrap_or(""),
          code,
          properties=own,
        )
      }
      let out = [link("one", one), link("two", two)]
      later.change = Some(fn() {
        rcl_change_columns(one)
        rcl_change_columns(two)
        out.push(link("pushed", columns("pushed")))
      })
      out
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
        config~,
        skip_setup_init=Some(true),
        compute=async fn(ctx, _hid) {
          match via {
            AsyncDelivered =>
              @async_computations.AsyncComputeOutcome::Async(
                args=Json::null(),
                freshness_key=None,
              )
            AsyncResolved =>
              @async_computations.AsyncComputeOutcome::Resolved(
                result=Json::null(),
                args=Json::null(),
              )
            _ => {
              let source = ctx.find_records("Src")[0]
              if relation {
                @async_computations.AsyncComputeOutcome::SyncRelationLinks(
                  own_links(source),
                )
              } else {
                @async_computations.AsyncComputeOutcome::SyncEntityRecords(
                  own_rows(),
                )
              }
            }
          }
        },
        async_return=async fn(rctx, _result, _args) {
          let source = rctx.comp_ctx.find_records("Src")[0]
          if relation {
            @async_computations.AsyncReturnApplyResult::RelationLinks(
              own_links(source),
            )
          } else {
            @async_computations.AsyncReturnApplyResult::EntityRecords(
              own_rows(),
            )
          }
        },
      ),
    )
    engine.attach(ctrl)
  }
  ctrl.setup()
  later.change = None
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  rcl_facts(tw, via, relation)
  if is_async {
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
  // The application did change what it had returned.
  let changed = if later.change is None { "" } else { "NOT CHANGED " }
  changed + rcl_left(ctrl, relation)
}

///|
async fn rcl_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let run = async fn(db : &@driver.DatabaseDriver) -> String {
    run(db) catch {
      err => @debug.to_string(err)
    }
  }
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("rcl_" + label, async fn(pg) {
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
/// Runs every way of `vias` and compares all of them at once.
async fn rcl_check(
  label : String,
  vias : Array[(RclVia, Bool)],
) -> Unit raise Error {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for i, given in vias {
    let (via, relation) = given
    let name = @debug.to_string(via) + (if relation { " link: " } else { ": " })
    actual.push(
      name +
      rcl_on_both("\{label}_\{i}", async fn(driver) {
        rcl_rows_run(driver, via, relation)
      }),
    )
    wanted.push(
      name +
      (if via is (Patch | PatchStep | PatchEvent) {
        "one/-/-"
      } else {
        "one/-/- two/-/-"
      }),
    )
  }
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
async test "returned output: a patch changed after it was returned is written as returned" {
  rcl_check("patch", [
    (Patch, false),
    (Patch, true),
    (PatchStep, false),
    (PatchStep, true),
    (PatchEvent, false),
    (PatchEvent, true),
  ])
}

///|
async test "returned output: rows and links changed after a transform or a projection returned them are written as returned" {
  rcl_check("rows", [
    (DataTrack, false),
    (DataTrack, true),
    (EventTrack, false),
    (EventTrack, true),
    (Projection, false),
    (Projection, true),
  ])
}

///|
async test "returned output: rows and links changed after an asynchronous definition returned them are written as returned" {
  rcl_check("async", [
    (AsyncAtOnce, false),
    (AsyncAtOnce, true),
    (AsyncResolved, false),
    (AsyncResolved, true),
    (AsyncDelivered, false),
    (AsyncDelivered, true),
  ])
}

///|
/// Changes `args` when the framework announces the task, and returns `event`
/// once from the hook that may add events.
priv struct RclHook {
  later : RclLater
  mut event : @storage.RecordMutationEvent?
}

///|
impl @runtime.RuntimeHook for RclHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for RclHook with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclHook with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclHook with fn on_async_scheduled(
  self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  self.later.fire()
}

///|
impl @runtime.RuntimeHook for RclHook with fn after_propagation_before_finalize(
  self,
  _ctx,
  _events,
) {
  match self.event {
    Some(event) => {
      self.event = None
      let events = [event]
      self.later.change = Some(fn() {
        if event.record is Some(record) {
          record.fields["peer"] = rcl_text("later")
        }
      })
      events
    }
    None => []
  }
}

///|
async test "returned output: arguments changed after a definition scheduled a task are stored as returned" {
  let actual = rcl_on_both("args", async fn(inner) {
    let later : RclLater = { change: None, }
    let driver : RclDriver = { inner, later, }
    let config = @core.AsyncConfig::new()
    let schema = rcl_schema(AsyncDelivered, false, config)
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(rcl_callbacks()),
      ),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "w",
        @runtime.ComputationTarget::Entity("Out"),
        data_dep_sources=["Src"],
        config~,
        skip_setup_init=Some(true),
        compute=fn(_ctx, _hid) {
          let nested : Map[String, Json] = Map([
            ("value", Json::string("returned")),
          ])
          let list = [Json::object(nested)]
          let args : Map[String, Json] = Map([("list", Json::array(list))])
          later.change = Some(fn() {
            nested["value"] = Json::string("later")
            list.push(Json::string("later"))
            args["more"] = Json::string("later")
          })
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(args),
            freshness_key=Some("one"),
          )
        },
        async_return=fn(_rctx, _result, _args) {
          @async_computations.AsyncReturnApplyResult::NoOp
        },
      ),
    )
    engine.attach(ctrl)
    ctrl.register_hook(RclHook::{ later, event: None, })
    ctrl.setup()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Src", Map([("peer", rcl_text("p"))]))
    let changed = if later.change is None { "" } else { "NOT CHANGED " }
    changed +
    engine.list_tasks(driver, "w").map(fn(t) { t.args.stringify() }).join(" ")
  })
  assert_eq(actual, "{\"list\":[{\"value\":\"returned\"}]}")
}

///|
async fn rcl_hook_run(
  inner : &@driver.DatabaseDriver,
  settlement : Bool,
) -> String raise Error {
  let later : RclLater = { change: None, }
  let driver : RclDriver = { inner, later, }
  let schema = rcl_schema(EventTrack, false, @core.AsyncConfig::new())
  let cbs = rcl_callbacks()
  cbs.register_transform_event("rows", fn(_ctx, _ev) {
    [
      @computations.TransformRowOutput::entity(
        Map([("code", rcl_text("returned"))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  let hook : RclHook = { later, event: None, }
  ctrl.register_hook(hook)
  ctrl.setup()
  hook.event = Some(rcl_added("returned"))
  if settlement {
    rcl_settle(ctrl, driver, rcl_added("p"))
  } else {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Src", Map([("peer", rcl_text("p"))]))
  }
  let changed = if later.change is None { "" } else { "NOT CHANGED " }
  let payloads = outbox
    .list_entries(driver, topic=Some("src.created"))
    .map(fn(e) { e.payload.stringify() })
  payloads.sort()
  changed + payloads.join(" ")
}

///|
async test "returned output: an event changed after a hook returned it is propagated as returned" {
  let wrong : Array[String] = []
  for settlement in [false, true] {
    let actual = rcl_on_both("event", driver => rcl_hook_run(driver, settlement))
    if actual != "{\"peer\":\"p\"} {\"peer\":\"returned\"}" {
      wrong.push("settlement \{settlement}: \{actual}")
    }
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// The write methods of the context, each called with a map (and an array)
/// that the application changes at the first statement of the call: other
/// values, and the column `tagged`, which `w` may not write.
async fn rcl_context_run(
  inner : &@driver.DatabaseDriver,
  via : RclVia,
  relation : Bool,
  write : async (
    @runtime.ComputationContext,
    String,
    (Map[String, @driver.SqlValue]) -> Map[String, @driver.SqlValue],
  ) -> Unit raise @runtime.RuntimeError,
) -> String raise Error {
  let later : RclLater = { change: None, }
  let driver : RclDriver = { inner, later, }
  let schema = rcl_schema(
    via,
    relation,
    @core.AsyncConfig::new(),
    unique_code=true,
  )
  let cbs = rcl_callbacks()
  let given = fn(columns : Map[String, @driver.SqlValue]) {
    later.change = Some(fn() {
      for column in columns.keys().collect() {
        columns[column] = if column == "size" {
          @driver.SqlValue::Int(100L)
        } else {
          rcl_text("later")
        }
      }
      columns["note"] = rcl_text("later")
      columns["tagged"] = rcl_text("later")
    })
    columns
  }
  cbs.register_transform_event("rows", async fn(
    ctx,
    ev,
  ) -> Array[@computations.TransformRowOutput] raise @runtime.RuntimeError {
    write(ctx, ev.record_id, given)
    []
  })
  cbs.register_custom_handlers(
    "w",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        host,
        _deps,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        write(ctx, host.unwrap_or(""), given)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  rcl_facts(ctrl.test_writer(@test_support.TestCap::mint()), via, relation)
  let changed = if later.change is None { "" } else { "NOT CHANGED " }
  changed + rcl_left(ctrl, relation)
}

///|
async test "returned output: columns changed while a write method of the context runs are written as given" {
  let one = fn(code : String) -> Map[String, @driver.SqlValue] {
    Map([("code", rcl_text(code))])
  }
  let actual : Array[String] = []
  let run = async fn(
    name : String,
    via : RclVia,
    relation : Bool,
    write : async (
      @runtime.ComputationContext,
      String,
      (Map[String, @driver.SqlValue]) -> Map[String, @driver.SqlValue],
    ) -> Unit raise @runtime.RuntimeError,
  ) -> Unit raise Error {
    actual.push(
      name +
      ": " +
      rcl_on_both("ctx_" + actual.length().to_string(), async fn(driver) {
        rcl_context_run(driver, via, relation, write)
      }),
    )
  }
  run("create", EventTrack, false, async fn(
    ctx,
    _id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.create_owned_entity("Out", given(one("given")), [])
  })
  run("update", EventTrack, false, async fn(
    ctx,
    _id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.create_owned_entity("Out", one("first"), [])
    let _ = ctx.update_owned_entity(
      "Out",
      @storage.MatchExp::All,
      given(one("given")),
      [],
    )
  })
  run("upsert", EventTrack, false, async fn(
    ctx,
    _id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.upsert_owned_entity_by_key(
      "Out",
      ["code"],
      given(one("given")),
      [],
    )
  })
  run("create link", EventTrack, true, async fn(
    ctx,
    id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.create_owned_relation(
      "Lk",
      id,
      "one",
      [],
      properties=given(one("given")),
    )
  })
  run("update link", EventTrack, true, async fn(
    ctx,
    id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let link = ctx.create_owned_relation(
      "Lk",
      id,
      "one",
      [],
      properties=one("first"),
    )
    let _ = ctx.update_owned_relation_by_id(
      "Lk",
      link.id().unwrap_or(""),
      given(one("given")),
      [],
    )
  })
  run("compare and set", Patch, false, async fn(
    ctx,
    id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.compare_and_set_owned("Out", id, given(one("given")), [])
  })
  run("compare and set link", Patch, true, async fn(
    ctx,
    id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.compare_and_set_relation_owned("Lk", id, given(one("given")), [])
  })
  run("delta", Patch, false, async fn(
    ctx,
    id,
    given,
  ) -> Unit raise @runtime.RuntimeError {
    let _ = ctx.atomic_delta_owned(
      "Out",
      id,
      given(Map([("size", @driver.SqlValue::Int(1L))])),
      [],
    )
  })
  assert_eq(
    actual.join("\n"),
    [
      "create: given/-/-", "update: given/-/-", "upsert: given/-/-", "create link: given/-/-",
      "update link: given/-/-", "compare and set: given/-/-", "compare and set link: given/-/-",
      "delta: -/-/-/1",
    ].join("\n"),
  )
}

///|
async test "returned output: a host row changed by the callback of a state machine is not what the machine goes on from" {
  let actual = rcl_on_both("host_row", async fn(driver) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rcl_state",
        entities=[
          @core.Entity::new("Step", properties=[@core.Property::string("item")]),
          @core.Entity::new("Item", properties=[
            @core.Property::string("phase", nullable=true),
            @core.Property::string("remark", nullable=true),
            @core.Property::int("ver", nullable=true),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("phase"),
            target=@core.BindingTarget::Properties(record="Item", properties=[
              "phase", "remark", "ver",
            ]),
            spec=@core.ComputationSpec::RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="phase",
                owned_properties=["remark"],
                version_property=Some("ver"),
                states=[
                  @core.StateNodeSpec::new("new"),
                  @core.StateNodeSpec::new("done"),
                ],
                initial_state="new",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="new",
                    next="done",
                    trigger_record="Step",
                    target_id_path="item",
                    compute_patch_name=Some("remark"),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_record_state_patch("remark", fn(_ctx, host, _ev) {
      host.fields["ver"] = @driver.SqlValue::Int(70L)
      Map([("remark", rcl_text("patched"))])
    })
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = tw.create_fact("Item", Map([("id", rcl_text("i"))]))
    let version = async fn() -> Int64 raise Error {
      ctrl.find_records("Item")[0]
      .get("ver")
      .bind(@driver.SqlValue::as_int)
      .unwrap_or(-1L)
    }
    let before = version()
    let _ = tw.create_fact("Step", Map([("item", rcl_text("i"))]))
    let item = ctrl.find_records("Item")[0]
    let shown = ["phase", "remark"].map(fn(c) {
      item.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-")
    })
    shown.join("/") + " +" + (version() - before).to_string()
  })
  assert_eq(actual, "done/patched +1")
}

///|
/// Changes what the application is told of without being given a transaction:
/// the events, or the arguments of the task about to be stored.
priv struct RclMeddler {
  mut at : RclTold
}

///|
#derive(Debug)
priv enum RclTold {
  Nothing
  AfterPropagation
  AfterDispatch
  TaskScheduled
}

///|
#derive(Debug)
priv enum RclFrom {
  Action
  Source
  Write
  Settlement
}

///|
fn rcl_added(peer : String) -> @storage.RecordMutationEvent {
  @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="Src",
    record_id="added",
    record=Some(
      @storage.Record::new(
        fields=Map([("id", rcl_text("added")), ("peer", rcl_text(peer))]),
      ),
    ),
    old_record=None,
    changed_keys=[],
  )
}

///|
/// Propagates `event` as the settlement of a timer or an external process
/// does with what it wrote.
async fn rcl_settle(
  ctrl : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  event : @storage.RecordMutationEvent,
) -> Unit raise Error {
  let tx = driver.begin_transaction(ReadCommitted)
  ctrl.propagate_mutations_with_phase1_in_tx(@kernel.Cap::mint(), tx, [event])
  driver.commit(tx)
}

///|
fn rcl_meddle(events : Array[@storage.RecordMutationEvent]) -> Unit {
  for event in events {
    if event.record is Some(record) {
      record.fields["peer"] = rcl_text("changed")
    }
  }
}

///|
impl @runtime.RuntimeHook for RclMeddler with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for RclMeddler with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclMeddler with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclMeddler with fn after_propagation_before_finalize(
  self,
  _ctx,
  events,
) {
  if self.at is AfterPropagation {
    rcl_meddle(events)
  }
  []
}

///|
impl @runtime.RuntimeHook for RclMeddler with fn on_async_scheduled(
  self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  payload,
) {
  if self.at is TaskScheduled &&
    payload is Object(envelope) &&
    envelope.get("args") is Some(Object(args)) {
    args["value"] = Json::string("changed")
  }
}

///|
async fn rcl_meddler_run(
  driver : &@driver.DatabaseDriver,
  at : RclTold,
  from : RclFrom,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = rcl_schema(AsyncDelivered, false, config)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(rcl_callbacks()),
    ),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "w",
      @runtime.ComputationTarget::Entity("Out"),
      data_dep_sources=["Src"],
      config~,
      skip_setup_init=Some(true),
      compute=fn(_ctx, _hid) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([("value", Json::string("given"))])),
          freshness_key=Some("one"),
        )
      },
      async_return=fn(_rctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  )
  let meddler : RclMeddler = { at: Nothing, }
  ctrl.register_hook(meddler)
  engine.attach(ctrl)
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  ctrl.register_action("AddSrc", async fn(writer, _ictx) {
    let _ = writer.create_fact("Src", Map([("peer", rcl_text("given"))]))
  })
  for name in ["AddSrc", "src_added"] {
    ctrl.register_after_dispatch(name, fn(told) {
      if at is AfterDispatch {
        rcl_meddle(told.mutations)
      }
      Map([])
    })
  }
  ctrl.setup()
  meddler.at = at
  let ictx = @runtime.InteractionContext::new(
    user_id=Some("u"),
    payload=Map([("peer", rcl_text("given"))]),
  )
  match from {
    Action => ignore(ctrl.dispatch("AddSrc", ictx))
    Source => ignore(ctrl.dispatch_event_source("src_added", ictx))
    Write =>
      ignore(
        ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Src", Map([("peer", rcl_text("given"))])),
      )
    Settlement => rcl_settle(ctrl, driver, rcl_added("given"))
  }
  outbox
  .list_entries(driver, topic=Some("src.created"))
  .map(fn(e) { e.payload.stringify() })
  .join(" ") +
  " " +
  engine.list_tasks(driver, "w").map(fn(t) { t.args.stringify() }).join(" ")
}

///|
async test "returned output: what the application is told of without a transaction is not what the framework goes on from" {
  let wrong : Array[String] = []
  for at in [Nothing, AfterPropagation, AfterDispatch, TaskScheduled] {
    for from in [Action, Source, Write, Settlement] {
      let actual = rcl_on_both("told", driver => {
        rcl_meddler_run(driver, at, from)
      })
      if actual != "{\"peer\":\"given\"} {\"value\":\"given\"}" {
        wrong.push(
          "\{@debug.to_string(at)}, \{@debug.to_string(from)}: \{actual}",
        )
      }
    }
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// Notes the payload it is given, changes it, and runs a statement.
priv struct RclNoter {
  noted : Array[String]
  /// One of them keeps the tasks; the other only looks on.
  keeper : Bool
}

///|
impl @runtime.RuntimeHook for RclNoter with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for RclNoter with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclNoter with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for RclNoter with fn keeps_tasks_of(self, _target) {
  self.keeper
}

///|
impl @runtime.RuntimeHook for RclNoter with fn on_async_scheduled(
  self,
  ctx,
  _comp_id,
  _target,
  _host_id,
  payload,
) {
  self.noted.push(payload.stringify())
  if payload is Object(fields) {
    fields["changed"] = Json::boolean(true)
  }
  let _ = ctx.count("Src")
}

///|
async test "returned output: a payload changed after a plan returned it is announced as returned" {
  let actual = rcl_on_both("plan", async fn(inner) {
    let later : RclLater = { change: None, }
    let driver : RclDriver = { inner, later, }
    let schema = rcl_schema(PatchStep, false, @core.AsyncConfig::new())
    let cbs = rcl_callbacks()
    cbs.register_custom_handlers(
      "w",
      @computations.CustomComputationHandlers::new(
        plan_incremental=Some(fn(_ev) {
          let nested : Map[String, Json] = Map([
            ("value", Json::string("returned")),
          ])
          later.change = Some(fn() { nested["value"] = Json::string("later") })
          @runtime.IncrementalPlan::Async(
            Json::object(Map([("nested", Json::object(nested))])),
          )
        }),
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        resolve_target_ids=Some(fn(_ctx, _ev) { ["h"] }),
      ),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    let noter : RclNoter = { noted: [], keeper: true, }
    ctrl.register_hook(noter)
    ctrl.register_hook(RclNoter::{ ..noter, keeper: false, })
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = tw.create_fact("Out", Map([("id", rcl_text("h"))]))
    noter.noted.clear()
    let _ = tw.create_fact("Src", Map([("peer", rcl_text("p"))]))
    noter.noted.join(" ")
  })
  let returned = "{\"nested\":{\"value\":\"returned\"}}"
  assert_eq(actual, "\{returned} \{returned}")
}
