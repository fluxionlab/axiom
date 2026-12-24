///|
/// What a round of a worker tells of entries that were not acknowledged: which of them are done.

///|
async fn dna_round(inner : &@driver.DatabaseDriver) -> String raise Error {
  let driver = SqlRecordingDriver::new(inner)
  let schema = build_multi_topic_outbox_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  for name in ["allow_queue", "allow_cancel"] {
    ctrl.register_condition(name, _c => true)
  }
  ctrl.setup()
  for channel in ["alpha", "beta"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MwMessage",
        Map([("channel", Text(channel)), ("body", Text(channel))]),
      )
  }
  let worker = @async_computations.ManagedWorker::new(
    ctrl,
    outbox=Some(outbox),
    config=@async_computations.ManagedWorkerConfig::new(
      require_topic_closure=false,
    ),
  )
  worker.register_outbox_handler("t.alpha", _entry => ())
  worker.register_outbox_handler("t.beta", _entry => fail("not now"))
  driver.fail_on_substring = Some("\"acked_at_ms\" =")
  let report = worker.tick_once()
  driver.fail_on_substring = None
  let done : Array[String] = []
  for id in report.outbox_unacknowledged {
    done.push(
      outbox.find_entry(inner, id).map(entry => entry.topic).unwrap_or("-"),
    )
  }
  let again = worker.tick_once(now_ms=Some(864000000L))
  "claimed \{report.outbox_claimed}, acked \{report.outbox_acked}, failed \{report.outbox_failed}, errors \{report.outbox_errors.length()}, done \{done.join(",")}; then acked \{again.outbox_acked}, done \{again.outbox_unacknowledged.length()}"
}

///|
async test "a round of a worker tells which entries are done and were not acknowledged" {
  let expected = "claimed 2, acked 0, failed 1, errors 2, done t.alpha; then acked 1, done 0"
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(dna_round(sqlite), expected)
  sqlite.close()
  @driver.with_isolated_pg_db("dna_round", async fn(db) {
    assert_eq(dna_round(db), expected)
  })
}
