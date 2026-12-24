// What a handler of the application answers during a migration is written, or
// the migration does not succeed. It is never thrown away.
//
// Every scenario runs on SQLite and on PostgreSQL, in one transaction and in
// batches.

///|
/// Installs `H1` with two rows and the computation `before`, and migrates to
/// `after` with everything approved as recommended.
async fn hvw_migrate(
  driver : &@driver.DatabaseDriver,
  before : Array[@core.ComputationBinding],
  after : @core.ComputationBinding,
  handler : (MigrationHandlerContext) -> @driver.SqlValue?,
  batch_size? : Int32,
) -> String raise Error {
  let engine = MigrationEngine::new()
  let _ = engine.setup(
    crp_controller(driver, before),
    options=SetupMigrationOptions::install(),
  )
  for id in ["h1", "h2", "h3"] {
    let _ = driver.execute(
      "INSERT INTO \"H1\" (\"id\", \"name\", \"a\", \"b\") VALUES ('\{id}', 'of \{id}', 'old', 'old')",
      [],
    )
  }
  let ctrl = crp_controller(driver, [after])
  let handlers = MigrationHandlers::new(
    async_completion=Map([("default_async_handler", ctx => handler(ctx))]),
    event_rebuild=Map([("default_event_handler", ctx => handler(ctx))]),
  )
  try {
    let diff = engine.generate_migration_diff(ctrl, handlers~)
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        batch_size~,
        handlers~,
      ),
    )
    "ok"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
async fn hvw_rows(driver : &@driver.DatabaseDriver) -> String raise Error {
  driver
  .query("SELECT \"a\", \"b\" FROM \"H1\" ORDER BY \"id\"", [])
  .map(row => {
    [row.get_at(0), row.get_at(1)]
    .map(value => if value is Some(Text(text)) { text } else { "-" })
    .join("+")
  })
  .join(" ")
}

///|
async test "each row of an asynchronous computation of several columns gets what the handler answers for it" {
  let spec = crp_own(async_table="_AsyncTask_hvw")
  let both : @core.BindingTarget = Properties(record="H1", properties=["a", "b"])
  let one : @core.BindingTarget = Properties(record="H1", properties=["a"])
  let answer = fn(ctx : MigrationHandlerContext) -> @driver.SqlValue? {
    match ctx.record.bind(row => row.id()) {
      Some("h1") => Some(Text("{\"a\": \"a of h1\", \"b\": \"b of h1\"}"))
      Some("h2") => Some(Text("{\"b\": \"b of h2\"}"))
      _ => None
    }
  }
  let cases = [
    // What is not answered stays as it is.
    (
      "another version",
      [crp_bind("t", both, spec)],
      crp_bind("t", both, spec, version="2"),
      answer,
      "a of h1+b of h1 old+b of h2 old+old",
    ),
    // The columns were nobody's: what is not answered has no value.
    (
      "a takeover",
      [],
      crp_bind("t", both, spec),
      answer,
      "a of h1+b of h1 -+b of h2 -+-",
    ),
    (
      "one column",
      [crp_bind("t", one, spec)],
      crp_bind("t", one, spec, version="2"),
      ctx => ctx.record.bind(row => row.id()).map(id => Text("a of " + id)),
      "a of h1+old a of h2+old a of h3+old",
    ),
  ]
  for case in cases {
    let (what, before, after, handler, expected) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("hvw", async fn(driver) {
        let outcome = hvw_migrate(driver, before, after, handler, batch_size?)
        assert_eq((what, outcome), (what, "ok"))
        assert_eq((what, hvw_rows(driver)), (what, expected))
      })
    }
  }
}

///|
async test "a migration whose handler answers what cannot be written does not succeed" {
  let spec = crp_own(async_table="_AsyncTask_hvw")
  let both : @core.BindingTarget = Properties(record="H1", properties=["a", "b"])
  let rows = crp_rows_of_src(async_table="_AsyncTask_hvw")
  let by_event : @core.ComputationSpec = Transform(
    @core.TransformSpec::new(
      track=EventTrack(event_deps=[@core.EventDepSpec::new("q", "Q")]),
      callback_name="row",
    ),
  )
  let cases : Array[(String, @core.BindingTarget, @core.ComputationSpec)] = [
    ("no object for two columns", both, spec),
    ("rows of a worker", Entity("E1"), rows),
    ("links of a worker", Relation("L1"), rows),
    ("rows by event", Entity("E1"), by_event),
    ("links by event", Relation("L1"), by_event),
  ]
  for case in cases {
    let (what, target, spec) = case
    for batch_size in rwa_batch_sizes {
      iskm_on_both("hvw_refused", async fn(driver) {
        let outcome = hvw_migrate(
          driver,
          [crp_bind("t", target, spec)],
          crp_bind("t", target, spec, version="2"),
          _ => Some(Text("a value")),
          batch_size?,
        )
        assert_eq((what, outcome.contains("InvalidApprovedDiff")), (what, true))
        assert_eq((what, hvw_rows(driver)), (what, "old+old old+old old+old"))
      })
    }
  }
}
