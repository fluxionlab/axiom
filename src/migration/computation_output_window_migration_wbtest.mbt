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
