// The built-in integer aggregates turn a wave of `Create` events into one
// delta per host row (`compute_batch_incremental` of `Count` and `Summation`).
// Asynchronous hooks are notified once per written host row, right before its
// event is propagated, and downstream computations see one update per host row.

///|
/// Records every synchronous-output notification and every propagated event.
priv struct BatchNoticeHook {
  log : Array[String]
}

///|
impl @runtime.AsyncTaskLifecycleHook for BatchNoticeHook with fn on_setup(
  _self,
  _s,
  _d,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for BatchNoticeHook with fn should_skip_setup_init(
  _self,
  _id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for BatchNoticeHook with fn on_sync_output_produced(
  self,
  _tx,
  id,
  _target,
  host_id,
) {
  self.log.push("notice " + id + "/" + host_id.unwrap_or("-"))
}

///|
impl @runtime.AsyncTaskLifecycleHook for BatchNoticeHook with fn on_async_scheduled(
  _self,
  _tx,
  _id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for BatchNoticeHook with fn on_mutations_propagated(
  self,
  _tx,
  events,
) {
  for ev in events {
    self.log.push(
      @debug.to_string(ev.kind) +
      " " +
      ev.record_name +
      "/" +
      ev.record_id +
      " " +
      ev.changed_keys.join("+"),
    )
  }
}

///|
async fn batch_notice_run(
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  let join = Some(
    @core.JoinKeySpec::KeyEquiJoin(pairs=[
      @core.KeyEquiJoinPair::new(host_property="code", source_property="code"),
    ]),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "batch_notice",
      entities=[
        @core.Entity::new("Entry", properties=[
          @core.Property::string("code"),
          @core.Property::int("amount"),
        ]),
        @core.Entity::new("Group", properties=[
          @core.Property::string("code"),
          @core.Property::int("entries", nullable=true),
          @core.Property::int("total", nullable=true),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("grand_total", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("entries"),
          target=@core.BindingTarget::Property(
            record="Group",
            property="entries",
          ),
          join_key=join,
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Entry"),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("total"),
          target=@core.BindingTarget::Property(record="Group", property="total"),
          join_key=join,
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(record_name="Entry", value_field="amount"),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("grand_total"),
          target=@core.BindingTarget::Global("grand_total"),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(record_name="Group", value_field="total"),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let hook = BatchNoticeHook::{ log: [], }
  ctrl.register_async_hook(hook)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let ids : Map[String, String] = Map([])
  for code in ["g1", "g2", "g3"] {
    let row = tw.create_fact(
      "Group",
      Map([("code", @driver.SqlValue::Text(code))]),
    )
    ids.set(row.id().unwrap_or(""), code)
  }
  hook.log.clear()
  let entry = fn(
    code : String,
    amount : Int64,
  ) -> Map[String, @driver.SqlValue] {
    Map([
      ("code", @driver.SqlValue::Text(code)),
      ("amount", @driver.SqlValue::Int(amount)),
    ])
  }
  let _ = tw.create_facts_batch("Entry", [
    entry("g1", 1L),
    entry("g2", 2L),
    entry("g1", 3L),
    entry("none", 4L),
  ])
  let named = hook.log
    .filter(fn(line) { !line.contains(" Entry/") })
    .map(fn(line) {
      let mut out = line
      ids.each(fn(id, code) { out = out.replace(old="/" + id, new="/" + code) })
      out
    })
  let groups = ctrl
    .find_records("Group")
    .map(fn(r) {
      r.get("code").bind(@driver.SqlValue::as_text).unwrap_or("?") +
      "=" +
      @debug.to_string(r.get("entries").bind(@driver.SqlValue::as_int)) +
      "/" +
      @debug.to_string(r.get("total").bind(@driver.SqlValue::as_int))
    })
  groups.join(",") +
  " all=" +
  @debug.to_string(ctrl.get_global_value("grand_total")) +
  " | " +
  named.join(" | ")
}

///|
async test "batched integer aggregates notify and propagate once per host row" {
  let expected = "g1=Some(2)/Some(4),g2=Some(1)/Some(2),g3=Some(0)/Some(0) all=Some(Float(6)) | " +
    "notice entries/g1 | notice entries/g2 | notice total/g1 | notice total/g2 | " +
    "notice grand_total/- | notice grand_total/- | " +
    "Update Group/g1 entries | Update Group/g2 entries | " +
    "Update Group/g1 total | Update Group/g2 total | " +
    "Update _RealDictionary_/grand_total value | Update _RealDictionary_/grand_total value"
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = batch_notice_run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("batch_notice", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    batch_notice_run(db)
  })
  assert_eq(
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres,
    "sqlite: " + expected + "\npostgres: " + expected,
  )
}
