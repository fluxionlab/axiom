// The writes a rebuilt computation makes through its context are reported
// before the write the migration makes for the output it returns, whether that
// output is a value or a patch of several columns.

///|
/// `Doc(a, b)` has one row, whose computation is bound to `target`. The
/// computation writes `a` = 1 through its context and returns `output`; returns
/// the reported updates in order, as the changed columns and the values of `a`
/// and `b` afterwards.
async fn cowm_run(
  db : &@driver.DatabaseDriver,
  target : @runtime.ComputationTarget,
  output : @runtime.ComputationOutput,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("computation_output_window", entities=[
      @core.Entity::new("Doc", properties=[
        @core.Property::int("a", nullable=true),
        @core.Property::int("b", nullable=true),
      ]),
    ]),
  ])
  let storage = @storage.ERStorage::new(schema, db.dialect())
  storage.setup(db)
  let cap = @kernel.Cap::mint()
  let doc = storage.create(cap, db, "Doc", Map([]), [])
  let id = doc.id().unwrap_or("")
  let reported : Array[@storage.RecordMutationEvent] = []
  @driver.with_transaction(cap, db, async fn(tx) {
    let ctx = @runtime.ComputationContext::new(
      cap,
      storage~,
      tx~,
      now_ms=0L,
      active_owner=Some({ id: "doc_calc", target, }),
    )
    ctx.update_owned_property("Doc", id, "a", @driver.SqlValue::Int(1L), [])
    apply_migration_computation_output_in_tx(
      ctx,
      storage,
      tx,
      target.source_key(),
      { id: "doc_calc", target, },
      Some(id),
      output,
      false,
      reported,
    )
  })
  reported
  .map(fn(ev) {
    let value = fn(column : String) -> String {
      match ev.record.bind(fn(r) { r.get(column) }) {
        Some(@driver.SqlValue::Int(n)) => n.to_string()
        _ => "-"
      }
    }
    ev.changed_keys.join(",") + "=" + value("a") + "/" + value("b")
  })
  .join(" then ")
}

///|
async fn cowm_on_both(
  label : String,
  target : @runtime.ComputationTarget,
  output : @runtime.ComputationOutput,
  expected : String,
) -> Unit raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = cowm_run(sqlite, target, output)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("cowm_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    cowm_run(db, target, output)
  })
  assert_eq(
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres,
    "sqlite: " + expected + "\npostgres: " + expected,
  )
}

///|
async test "computation output window migration: a write through the context is reported before the returned Value" {
  cowm_on_both(
    "value",
    @runtime.ComputationTarget::Property(entity="Doc", property="a"),
    @runtime.ComputationOutput::Value(@driver.SqlValue::Int(2L)),
    "a=1/- then a=2/-",
  )
}

///|
async test "computation output window migration: a write through the context is reported before the returned RecordPatch" {
  cowm_on_both(
    "patch",
    @runtime.ComputationTarget::Properties(record="Doc", properties=["a", "b"]),
    @runtime.ComputationOutput::RecordPatch(
      Map([("b", @driver.SqlValue::Int(3L))]),
    ),
    "a=1/- then b=1/3",
  )
}

///|
/// `up` is computed from `Src`, `down` is ten times `up`. A rebuild of `up`
/// gives the dictionary entry `written` through its context, if there is one,
/// and returns `output`; `downs` counts the runs of `down`.
fn cowm_global_controller(
  db : &@driver.DatabaseDriver,
  version : String,
  written : Int64?,
  output : @runtime.ComputationOutput,
  downs : Ref[Int32],
) -> @runtime.Controller raise Error {
  let bind = fn(name : String, kind : @core.DataDepKind, version : String?) {
    @core.ComputationBinding::new(
      id=Some(name),
      version~,
      target=Global(name),
      spec=Custom(
        @core.CustomComputationSpec::new(name~, data_deps=[
          @core.DataDepSpec::new("dep", kind),
        ]),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "computation_output_window_global",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::int("base")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("up", @core.ScalarType::Int),
        @core.RealDictionary::new("down", @core.ScalarType::Int),
      ],
      computation_bindings=[
        bind(
          "up",
          RecordDep(record_name="Src", attribute_query=["base"], match_exp=None),
          Some(version),
        ),
        bind("down", DictionaryDep(dictionary_name="up"), None),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "up",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) raise @runtime.RuntimeError {
        if written is Some(n) {
          ctx.set_owned_global_value("up", Int(n))
        }
        output
      }),
    ),
  )
  cbs.register_custom_handlers(
    "down",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) raise @runtime.RuntimeError {
        downs.val += 1
        match ctx.get_global_value("up") {
          Some(Int(n)) => Value(Int(n * 10L))
          _ => Skip
        }
      }),
    ),
  )
  @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
async test "computation output window migration: each change of a dictionary entry is one event, and no change is none" {
  let int = fn(n : Int64) { @driver.SqlValue::Int(n) }
  // What the entry is before, what the computation writes through its context
  // and what it returns; then the changes reported.
  let cases : Array[
    (Int64?, Int64?, @runtime.ComputationOutput, Array[(Int64?, Int64)]),
  ] = [
    (None, Some(1L), Mutations, [(None, 1L)]),
    (None, None, Value(int(1L)), [(None, 1L)]),
    (None, Some(1L), Value(int(1L)), [(None, 1L)]),
    (Some(1L), Some(1L), Value(int(1L)), []),
    (Some(1L), Some(1L), Mutations, []),
    (Some(1L), None, Value(int(1L)), []),
    (Some(1L), Some(2L), Value(int(3L)), [(Some(1L), 2L), (Some(2L), 3L)]),
  ]
  for case in cases {
    let (before, written, output, expected) = case
    iskm_on_both("cowm_global", async fn(db) {
      let ctrl = cowm_global_controller(db, "1", written, output, Ref(0))
      let cap = @kernel.Cap::mint()
      let storage = ctrl.storage(cap)
      storage.setup(db)
      if before is Some(n) {
        storage.set_global_value(cap, db, "up", int(n))
      }
      let owner : @runtime.ComputationOwner = {
        id: "up",
        target: Global("up"),
      }
      let handle = ctrl.resolved_handles().filter(h => h.id() == "up")[0]
      let reported : Array[@storage.RecordMutationEvent] = []
      @driver.with_transaction(cap, db, async fn(tx) {
        let ctx = @runtime.ComputationContext::new(
          cap,
          storage~,
          tx~,
          now_ms=0L,
          active_owner=Some(owner),
        )
        apply_migration_computation_output_in_tx(
          ctx,
          storage,
          tx,
          "global:up",
          owner,
          None,
          handle.compute_full(ctx, None),
          false,
          reported,
        )
      })
      let value = fn(record : @storage.Record?) -> Int64? {
        match record.bind(r => r.get("value")) {
          Some(Int(n)) => Some(n)
          _ => None
        }
      }
      assert_eq(
        reported.map(ev => (value(ev.old_record), value(ev.record))),
        expected.map(change => (change.0, Some(change.1))),
      )
    })
  }
}

///|
async test "computation output window migration: what reads a rebuilt dictionary entry is computed once" {
  for batch_size in iskm_batch_sizes {
    for
      case in (
        [(Some(5L), Mutations), (Some(5L), Value(Int(5L)))] :
        Array[(Int64?, @runtime.ComputationOutput)]) {
      iskm_on_both("cowm_reader", async fn(db) {
        let engine = MigrationEngine::new()
        let downs = Ref(0)
        let c1 = cowm_global_controller(db, "1", None, Value(Int(1L)), downs)
        let _ = engine.setup(c1, options=SetupMigrationOptions::install())
        let c2 = cowm_global_controller(db, "2", case.0, case.1, downs)
        downs.val = 0
        assert_eq(iskm_migrate(engine, c2, batch_size~), "accepted")
        assert_eq(downs.val, 1)
        assert_eq(c2.get_global_value("up"), Some(Int(5L)))
        assert_eq(c2.get_global_value("down"), Some(Int(50L)))
      })
    }
  }
}

///|
async test "computation output window migration: a value the row has already is not reported" {
  cowm_on_both(
    "same_value",
    @runtime.ComputationTarget::Property(entity="Doc", property="a"),
    @runtime.ComputationOutput::Value(@driver.SqlValue::Int(1L)),
    "a=1/-",
  )
  cowm_on_both(
    "same_patch",
    @runtime.ComputationTarget::Properties(record="Doc", properties=["a", "b"]),
    @runtime.ComputationOutput::RecordPatch(
      Map([("a", @driver.SqlValue::Int(1L)), ("b", @driver.SqlValue::Int(3L))]),
    ),
    "a=1/- then b=1/3",
  )
}
