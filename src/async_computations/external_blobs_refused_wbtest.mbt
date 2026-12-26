///|
/// What becomes of `texts` as the arguments and then the result of a task: refused, or stored.
async fn blob_uri_in_a_task(args : String, result : String) -> String {
  let sqlite = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = sqlite
  let config = @core.AsyncConfig::new(task_record_name="_AsyncTask_seen")
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "uri_in_a_task",
      dictionaries=[@core.RealDictionary::new("seen", String)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("seen"),
          target=Global("seen"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="seen",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let engine = AsyncComputationEngine::new()
  engine.register(
    AsyncComputationDef::new(
      "seen",
      Global("seen"),
      config~,
      skip_setup_init=Some(false),
      compute=(_ctx, _id) => Async(args=Json::string(args), freshness_key=None),
      async_return=(_ctx, _args, _result) => Value(Text("seen")),
    ),
  )
  engine.attach(ctrl)
  let end = try {
    ctrl.setup()
    let task = engine.list_tasks(driver, "seen")[0].id
    ignore(
      engine.complete_task_as_worker(driver, "seen", task, Json::string(result)),
    )
  } catch {
    err => blob_uri_refused(err)
  } noraise {
    _ => "stored"
  }
  driver.close()
  end
}

///|
fn blob_uri_refused(err : Error) -> String {
  let told = @debug.to_string(err)
  if told.contains("InvalidRecord") && told.contains("escapes in the URI") {
    "refused"
  } else {
    told
  }
}

///|
/// In what goes into a queue a reference may be within a JSON text. An entry is found by the URI, so
/// the URI has to be written out in it: with an escape in it, the entry is refused wherever it is
/// made or changed.
async test "external contents: an entry of a queue has the URI written out, or is refused" {
  let uri = "axiom-blob://\{"0123456789abcdef".repeat(2)}"
  let written_out = Json::string("{\"uri\":\"\{uri}\"}").stringify()
  let escaped = Json::string(
    "{\"uri\":\"\{uri.replace_all(old="/", new="\\/")}\"}",
  ).stringify()
  let sqlite = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = sqlite
  setup_outbox_table(@storage.SchemaDialect::from_dialect(Sqlite), driver)
  setup_scheduled_trigger_table(
    @storage.SchemaDialect::from_dialect(Sqlite),
    driver,
  )
  let mut entries = 0
  let outbox = async fn(tx : &@driver.TransactionConn, now, old) {
    entries += 1
    insert_outbox_entry_in_tx(
      tx,
      spec_name="docs",
      topic="docs",
      source_record="Doc",
      record_id="d\{entries}",
      mutation_kind="create",
      interaction_name=None,
      payload_json=now,
      old_record_json=Some(old),
      subject_refs_json="[]",
      max_retries=1,
      retry_backoff_ms=1L,
      lease_timeout_ms=1L,
      now_ms=1L,
    )
  }
  let trigger = async fn(tx : &@driver.TransactionConn, payload_json) {
    upsert_scheduled_trigger_in_tx(
      tx,
      trigger_key="t",
      trigger_kind=RealTime,
      spec_name="remind",
      host_entity="Doc",
      record_id="d",
      generation_fence=0L,
      due_at_ms=1L,
      payload_json~,
      now_ms=1L,
    )
  }
  let refresh = async fn(tx : &@driver.TransactionConn, payload_json) {
    refresh_pending_trigger_payload_in_tx(tx, "t", payload_json, 1L)
  }
  let try_it = async fn(
    write : async (&@driver.TransactionConn) -> Unit raise Error,
  ) {
    try @driver.with_transaction(@kernel.Cap::mint(), driver, write) catch {
      err => blob_uri_refused(err)
    } noraise {
      _ => "stored"
    }
  }
  let told = [
    "payload of the outbox: \{try_it(tx => outbox(tx, written_out, "{}"))}, \{try_it(tx => outbox(tx, escaped, "{}"))}",
    "old record of the outbox: \{try_it(tx => outbox(tx, "{}", written_out))}, \{try_it(tx => outbox(tx, "{}", escaped))}",
    "trigger: \{try_it(tx => trigger(tx, written_out))}, \{try_it(tx => trigger(tx, escaped))}",
    "trigger that is there: \{try_it(tx => refresh(tx, written_out))}, \{try_it(tx => refresh(tx, escaped))}",
  ]
  driver.close()
  let nested = "{\"uri\":\"\{uri}\"}"
  let otherwise = nested.replace_all(old="/", new="\\u002f")
  told.push(
    "arguments of a task: \{blob_uri_in_a_task(nested, "")}, \{blob_uri_in_a_task(otherwise, "")}",
  )
  told.push(
    "result of a task: \{blob_uri_in_a_task("", nested)}, \{blob_uri_in_a_task("", otherwise)}",
  )
  inspect(
    told.join("\n"),
    content=(
      #|payload of the outbox: stored, refused
      #|old record of the outbox: stored, refused
      #|trigger: stored, refused
      #|trigger that is there: stored, refused
      #|arguments of a task: stored, refused
      #|result of a task: stored, refused
    ),
  )
}
