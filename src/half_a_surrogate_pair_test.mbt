// Text with half a surrogate pair, given to the kernel. As a value it is
// refused, by either database and whichever way it would be stored; in an error
// it is told with U+FFFD in its place, so that the error can be written out.
// Each case used to end a native process.

///|
/// `text`, and then the first half of a pair.
fn hsp_half(text : String) -> String {
  let out = StringBuilder()
  out.write_string(text)
  out.write_char((0xD83D).unsafe_to_char())
  out.to_string()
}

///|
fn hsp_is_whole(text : String) -> Bool {
  !text.iter().any(c => c.to_int() is (0xD800..<=0xDFFF))
}

///|
/// An item has a large text (`body`, kept outside the database beyond 8 bytes),
/// is told to an outbox, and is due for `Fire` at `due_at`.
fn hsp_schema() -> @core.Schema raise Error {
  let custom = fn(name : String, payload : @core.Payload?) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload~,
    )
  }
  let large = @core.StorageMode::ExternalBlobRef(max_inline_bytes=8)
  let payload = @core.Payload::new([
    @core.PayloadItem::new("note", Scalar(String)),
    @core.PayloadItem::new("body", Scalar(String), storage_mode=large),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hsp",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::string("name"),
          @core.Property::int("n", nullable=true),
          @core.Property::string("body", nullable=true, storage_mode=large),
          @core.Property::string("pin", nullable=true, sensitivity=Secret),
          @core.Property::timestamp("due_at", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Next"),
          source="Item",
          source_property="next",
          target="Item",
          target_property="prior",
          cardinality=ManyToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("left", Int)],
      interactions=[
        custom("Act", None),
        custom("Told", Some(payload)),
        custom("Fire", None),
      ],
      event_sources=[
        @core.EventSource::new("ping", @core.interaction_event_entity_name),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="made",
          topic="made",
          source_record="Item",
          mutation_types=[Create],
          payload_fields=["n"],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Item",
          due_at_property="due_at",
          target_interaction=Some("Fire"),
        ),
      ],
    ),
  ])
}

///|
/// Runs `body` on both databases, with one item `a` made.
async fn hsp_on_both(
  name : String,
  body : async (
    String,
    @axiom.ManagedRuntime,
    &@driver.DatabaseDriver,
    @storage.InMemoryBlobStore,
  ) -> Unit,
) -> Unit {
  wtw_on_both(name, async fn(db, on) {
    let blobs = @storage.InMemoryBlobStore::new()
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let rt = @axiom.new_managed_controller(
      hsp_schema(),
      db,
      clock~,
      blob_store=Some(blobs),
    )
    rt.setup()
    for name in ["Told", "Fire"] {
      rt.controller.register_action(name, fn(_w, _ctx) { () })
    }
    hsp_act(rt, async fn(w) {
      let item = Map([
        ("id", rcl_text("a")),
        ("name", rcl_text("a")),
        ("n", @driver.SqlValue::Int(1L)),
        ("due_at", @driver.SqlValue::Int(500L)),
      ])
      ignore(w.create_fact("Item", item))
      ignore(w.atomic_increment(GlobalKey("left"), Int(1L)))
    })
    body(on, rt, db, blobs)
  })
}

///|
/// Runs `write` as the action of a dispatch.
async fn hsp_act(
  rt : @axiom.ManagedRuntime,
  write : async (@runtime.ActionWriteContext) -> Unit raise Error,
) -> Unit {
  rt.controller.register_action("Act", async fn(w, _ctx) { write(w) })
  ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
}

///|
/// All that a refused write must leave as it is.
async fn hsp_state(
  rt : @axiom.ManagedRuntime,
  db : &@driver.DatabaseDriver,
) -> String {
  let items = @debug.to_string(rt.controller.find_records("Item"))
  let links = @debug.to_string(rt.controller.find_relations("Next"))
  let left = @debug.to_string(rt.controller.get_global_value("left"))
  let events = rt.controller.count(@core.interaction_event_entity_name)
  let entries = rt.outbox.unwrap().list_entries(db).length()
  "\{items} \{links} \{left} \{events} \{entries}"
}

///|
/// Whether `run` is refused for its text, and by an error without a half.
async fn hsp_told(run : async () -> Unit raise Error) -> String {
  run() catch {
    err => {
      let told = @debug.to_string(err)
      let refused = told.contains("22021") ||
        told.contains("half a surrogate pair")
      return "\{if refused { "refused" } else { "another error" }}, whole: \{hsp_is_whole(told)}"
    }
  }
  "done"
}

///|
/// Reads and writes that have `id` where a value goes.
fn hsp_writes(
  id : String,
) -> Array[(String, async (@runtime.ActionWriteContext) -> Unit raise Error)] {
  let of_id = @storage.MatchExp::Eq("id", rcl_text(id))
  let of_name = @storage.MatchExp::Eq("name", rcl_text(id))
  let n = @storage.AtomicTarget::RecordField(
    entity="Item",
    record_id=id,
    property="n",
  )
  let item = fn(id : String, name : String) {
    Map([("id", rcl_text(id)), ("name", rcl_text(name))])
  }
  [
    ("id", async fn(w) { ignore(w.create_fact("Item", item(id, "b"))) }),
    ("column", async fn(w) { ignore(w.create_fact("Item", item("b", id))) }),
    (
      "batch",
      async fn(w) {
        let rows = [item("b", "b"), item("c", id)]
        ignore(w.create_facts_batch("Item", rows))
      },
    ),
    (
      "patch",
      async fn(w) {
        let patch = Map([("name", rcl_text(id))])
        ignore(w.update_fact("Item", Eq("id", rcl_text("a")), patch))
      },
    ),
    (
      "row to update",
      async fn(w) {
        ignore(w.update_fact("Item", of_name, Map([("n", Int(2L))])))
      },
    ),
    ("row to delete", async fn(w) { ignore(w.delete_fact("Item", of_id)) }),
    ("row to read", async fn(w) { ignore(w.find_one("Item", of_id)) }),
    ("link", async fn(w) { ignore(w.create_relation("Next", "a", id)) }),
    ("increment", async fn(w) { ignore(w.atomic_increment(n, Int(1L))) }),
    (
      "compare and set",
      async fn(w) { ignore(w.atomic_compare_and_set(n, Int(1L), Int(2L))) },
    ),
    ("key", async fn(w) { ignore(w.atomic_increment(GlobalKey(id), Int(1L))) }),
  ]
}

///|
async test "a write with half a surrogate pair is refused, wherever the half is" {
  let item = fn(id : String, name : String) {
    Map([("id", rcl_text(id)), ("name", rcl_text(name))])
  }
  let writes = hsj_broken().map(hsp_writes).flatten()
  hsp_on_both("hsp_writes", async fn(on, rt, db, _blobs) {
    let before = hsp_state(rt, db)
    for write in writes {
      let (name, body) = write
      let told = hsp_told(async fn() { hsp_act(rt, body) })
      assert_eq((on, name, told), (on, name, "refused, whole: true"))
      assert_eq((on, name, hsp_state(rt, db)), (on, name, before))
    }
    // An action that handles the refusal goes on in the same transaction.
    hsp_act(rt, async fn(w) {
      for write in writes {
        assert_eq(
          (write.0, hsp_told(async fn() { (write.1)(w) })),
          (write.0, "refused, whole: true"),
        )
      }
      ignore(w.create_fact("Item", item("b", "😀")))
    })
    let made = rt.controller.find_one("Item", Eq("id", rcl_text("b")))
    assert_eq((on, made.unwrap().get("name")), (on, Some(rcl_text("😀"))))
  })
}

///|
async test "a request with half a surrogate pair is refused, and leaves nothing" {
  let requests : Array[(String, @runtime.InteractionContext)] = []
  for text in hsj_broken() {
    let of = fn(name : String, value : String) {
      Map([(name, rcl_text(value))])
    }
    requests.push(
      ("payload", @runtime.InteractionContext::new(payload=of("note", text))),
    )
    requests.push(
      ("item", @runtime.InteractionContext::new(payload=of(text, "a"))),
    )
    requests.push(
      ("user", @runtime.InteractionContext::new(user_id=Some(text))),
    )
  }
  hsp_on_both("hsp_requests", async fn(on, rt, db, _blobs) {
    let before = hsp_state(rt, db)
    for request in requests {
      let (name, ctx) = request
      let told = [
        hsp_told(async fn() { ignore(rt.dispatch("Told", ctx)) }),
        hsp_told(async fn() {
          ignore(rt.controller.dispatch_event_source("ping", ctx))
        }),
      ]
      let refused = "refused, whole: true"
      assert_eq((on, name, told), (on, name, [refused, refused]))
      assert_eq((on, name, hsp_state(rt, db)), (on, name, before))
    }
  })
}

///|
/// It would not reach the database, which has only where the text is kept.
async test "a large text with half a surrogate pair is not kept outside the database" {
  let large = "a text of more than eight bytes "
  hsp_on_both("hsp_large", async fn(on, rt, db, blobs) {
    let of = fn(body : String) { Map([("body", rcl_text(body))]) }
    let asked = async fn(body : String) {
      let ctx = @runtime.InteractionContext::new(payload=of(body))
      ignore(rt.dispatch("Told", ctx))
    }
    let written = async fn(body : String) {
      hsp_act(rt, async fn(w) {
        ignore(w.update_fact("Item", Eq("id", rcl_text("a")), of(body)))
      })
    }
    for run in [asked, written] {
      let before = (hsp_state(rt, db), blobs.put_count())
      for body in [hsp_half("a"), hsp_half(large)] {
        let told = hsp_told(async fn() { run(body) })
        assert_eq((on, told), (on, "refused, whole: true"))
        let after = (hsp_state(rt, db), blobs.put_count())
        assert_eq((on, after), (on, before))
      }
      run(large + "😀")
      assert_eq((on, blobs.put_count() > before.1), (on, true))
    }
  })
}

///|
/// The report is what happened to the entry, and must be made: an entry whose
/// failure cannot be recorded is handed out again without end.
async test "a failure told with half a surrogate pair is recorded" {
  hsp_on_both("hsp_failures", async fn(on, rt, db, _blobs) {
    let outbox = rt.outbox.unwrap()
    let entry = outbox.claim_outbox_batch(db, "worker")[0]
    let outcome = outbox.fail_outbox(
      db,
      entry.id,
      "worker",
      hsp_half("no answer"),
      error_code=Some(hsp_half("E")),
    )
    assert_true(
      outcome is @async_computations.OutboxFailOutcome::ScheduledRetry(..),
    )
    let failed = outbox.list_entries(db)[0]
    assert_eq((on, failed.attempts, failed.lease_owner), (on, 1, None))
    assert_true(failed.last_error.unwrap().contains("no answer\u{FFFD}"))
    rt.controller.register_action("Fire", fn(w, _ctx) raise {
      w.reject(code="E", message=hsp_half("not now"))
    })
    let fired = rt.drain_due_triggers()
    assert_true(
      fired is [@async_computations.DrainTriggerOutcome::FailedRetry(..)],
    )
    let trigger = rt.triggers.unwrap().list_triggers(db)[0]
    assert_eq((on, trigger.attempts, trigger.lease_owner), (on, 1, None))
    assert_true(trigger.last_error.unwrap().contains("not now\u{FFFD}"))
  })
}

///|
/// An error quotes the names and ids it is given. Whatever is asked with a half
/// in them, and whatever an application says in its own errors, the error that
/// comes back can be written out.
async test "no error that leaves the kernel has half a surrogate pair" {
  let half = hsp_half("x")
  let value = rcl_text(half)
  let all = @storage.MatchExp::All
  let none = @runtime.InteractionContext::new()
  let metrics = [@storage.AggregateMetric::count_all()]
  let lookup = fn(alias_name : String, target_entity : String) {
    let pair = @core.KeyEquiJoinPair::new(
      host_property="name",
      source_property="name",
    )
    @storage.EquiJoinLookupSpec::new(alias_name~, target_entity~, join_pairs=[
      pair,
    ])
  }
  let json = Json::object(Map([(half, Json::string(half))]))
  hsp_on_both("hsp_errors", async fn(on, rt, db, _blobs) {
    let ctrl = rt.controller
    let rows = ctrl.find_records("Item")
    let storage = @storage.ERStorage::new(ctrl.schema, db.dialect())
    let in_scope = async fn(
      run : async (@runtime.BusinessTransactionScope) -> Unit raise Error,
    ) {
      let options = @runtime.BusinessTransactionOptions::new(name=half)
      ignore(ctrl.run_in_business_transaction(options, run))
    }
    let asked : Array[(String, async () -> Unit raise Error)] = [
      ("dispatch", async fn() { ignore(ctrl.dispatch(half, none)) }),
      (
        "event source",
        async fn() { ignore(ctrl.dispatch_event_source(half, none)) },
      ),
      (
        "payload item",
        async fn() {
          let ctx = @runtime.InteractionContext::new(
            payload=Map([(half, value)]),
          )
          ignore(ctrl.dispatch("Told", ctx))
        },
      ),
      ("entity", async fn() { ignore(ctrl.find_records(half)) }),
      (
        "property",
        async fn() {
          ignore(ctrl.find_records("Item", match_exp=Eq(half, value)))
        },
      ),
      (
        "field",
        async fn() { ignore(ctrl.find_records("Item", query=Fields([half]))) },
      ),
      (
        "order",
        async fn() {
          let modifier = @storage.Modifier::new(order_by=[
            @storage.OrderBy::asc(half),
          ])
          ignore(ctrl.find_one("Item", all, modifier=Some(modifier)))
        },
      ),
      (
        "operator",
        async fn() {
          let match_exp = @storage.MatchExp::CustomOp("name", half, value)
          ignore(ctrl.count("Item", match_exp~))
        },
      ),
      ("count", async fn() { ignore(ctrl.count(half)) }),
      (
        "group",
        async fn() {
          let request = @storage.AggregateRequest::new(metrics~, group_by=[half])
          ignore(ctrl.aggregate("Item", request))
        },
      ),
      (
        "cursor",
        async fn() {
          let page = @storage.PageRequest::Keyset(limit=1, cursor=Some(half))
          ignore(ctrl.find_page("Item", page~))
        },
      ),
      (
        "page",
        async fn() {
          let page = @storage.PageRequest::Offset(limit=1, offset=0)
          ignore(ctrl.find_page(half, page~))
        },
      ),
      (
        "lookup",
        async fn() { ignore(ctrl.hydrate_lookups(rows, [lookup("l", half)])) },
      ),
      ("relation", async fn() { ignore(ctrl.find_relations(half)) }),
      (
        "relation end",
        async fn() { ignore(ctrl.find_relations("Next", source_id=Some(half))) },
      ),
      ("key", async fn() { ignore(ctrl.get_global_value(half)) }),
      ("subject", async fn() { ignore(ctrl.erase_subject(half, half, Erase)) }),
      (
        "effects of a row",
        async fn() {
          ignore(ctrl.rerun_create_mutation_side_effects("Item", half))
        },
      ),
      (
        "effects of an entity",
        async fn() {
          ignore(ctrl.rerun_create_mutation_side_effects(half, "a"))
        },
      ),
      (
        "after the commit",
        async fn() { ignore(ctrl.rerun_post_commit(half, none)) },
      ),
      (
        "retention",
        async fn() {
          ignore(ctrl.maintain_entity_retention(entity_names=Some([half])))
        },
      ),
      (
        "json of a request",
        fn() raise {
          ignore(ctrl.decode_interaction_payload_json("Told", json))
        },
      ),
      (
        "json of an entity",
        fn() raise { ignore(ctrl.decode_entity_patch_json(half, json)) },
      ),
      (
        "json of a patch",
        fn() raise { ignore(ctrl.decode_entity_patch_json("Item", json)) },
      ),
      (
        "json fields of a request",
        fn() raise {
          ignore(
            @axiom.decode_interaction_payload_fields_json(
              ctrl.schema,
              half,
              json,
            ),
          )
        },
      ),
      (
        "json fields of an entity",
        fn() raise {
          ignore(@axiom.decode_entity_fields_json(ctrl.schema, "Item", json))
        },
      ),
      (
        "json of a command",
        fn() raise {
          let command = Map([
            ("process_name", Json::string("p")),
            ("host_entity", Json::string("Item")),
            ("record_id", Json::string("a")),
            ("attempt_fence", Json::string(half)),
          ])
          ignore(@axiom.parse_external_process_command(Json::object(command)))
        },
      ),
      (
        "task",
        async fn() {
          let engine = @async_computations.AsyncComputationEngine::new()
          ignore(engine.find_task(db, half, 1L))
        },
      ),
      (
        "settled process",
        async fn() {
          ignore(rt.settle_external_process(half, half, 1L, Cancelled))
        },
      ),
      ("storage, entity", async fn() { ignore(storage.find(db, half)) }),
      ("storage, count", async fn() { ignore(storage.count(db, half)) }),
      (
        "storage, relation",
        async fn() { ignore(storage.find_relation_by_id(db, half, "a")) },
      ),
      (
        "own error",
        async fn() {
          hsp_act(rt, fn(w) raise {
            w.reject(code=half, message=half, params=Some(Map([(half, json)])))
          })
        },
      ),
      (
        "write to an entity",
        async fn() {
          hsp_act(rt, async fn(w) {
            ignore(w.create_fact(half, Map([("name", value)])))
          })
        },
      ),
      (
        "write to a property",
        async fn() {
          hsp_act(rt, async fn(w) {
            ignore(w.create_fact("Item", Map([(half, value)])))
          })
        },
      ),
      (
        "link to change",
        async fn() {
          hsp_act(rt, async fn(w) {
            ignore(w.update_relation("Next", half, Map([])))
          })
        },
      ),
      (
        "read in a transaction",
        async fn() {
          in_scope(async fn(tx) {
            let told = hsp_told(async fn() { ignore(tx.find_records(half)) })
            assert_eq((on, told), (on, "another error, whole: true"))
            ignore(tx.find_records(half))
          })
        },
      ),
      (
        "dispatch in a transaction",
        async fn() {
          in_scope(async fn(tx) { ignore(tx.dispatch(half, none)) })
        },
      ),
    ]
    let in_tx : Array[
      (String, async (&@driver.TransactionConn) -> Unit raise Error),
    ] = [
      ("savepoint", async fn(tx) { tx.savepoint(half) }),
      ("savepoint released", async fn(tx) { tx.release_savepoint(half) }),
      ("savepoint undone", async fn(tx) { tx.rollback_to_savepoint(half) }),
      (
        "rows beyond a cap, entity",
        async fn(tx) {
          ignore(storage.find_beyond_cap_ids_in_tx(tx, half, ["name"], 1, []))
        },
      ),
      (
        "rows beyond a cap, group",
        async fn(tx) {
          ignore(storage.find_beyond_cap_ids_in_tx(tx, "Item", [half], 1, []))
        },
      ),
      (
        "rows beyond a cap, order",
        async fn(tx) {
          ignore(
            storage.find_beyond_cap_ids_in_tx(tx, "Item", ["name"], 1, [half]),
          )
        },
      ),
      (
        "first link, relation",
        async fn(tx) {
          let by = [("source", value)]
          ignore(storage.find_first_relation_by_fields_in_tx(tx, half, by))
        },
      ),
      (
        "first link, field",
        async fn(tx) {
          let by = [(half, value)]
          ignore(storage.find_first_relation_by_fields_in_tx(tx, "Next", by))
        },
      ),
    ]
    for ask in in_tx {
      let (name, run) = ask
      asked.push(
        (
          name,
          async fn() {
            let tx = db.begin_transaction(ReadCommitted)
            let failure : Error? = try {
              run(tx)
              None
            } catch {
              err => Some(err)
            }
            db.rollback(tx)
            if failure is Some(err) {
              raise err
            }
          },
        ),
      )
    }
    let violation = fn(entity : String) -> @storage.StorageError {
      UniqueConstraintViolation(
        entity~,
        constraint=half,
        violation_code=Some(half),
        message=half,
      )
    }
    let own : Array[(String, Error)] = [
      (
        "own, not found",
        @storage.StorageError::RecordNotFound(entity=half, id=half),
      ),
      ("own, unique", violation(half)),
      (
        "own, driver",
        @driver.DriverError::UniqueViolation(
          constraint=Some(half),
          message=half,
        ),
      ),
      ("own, computation", @runtime.RuntimeError::DuplicateComputation(half)),
      (
        "own, computation failed",
        @runtime.RuntimeError::ComputationFailed(computation=half, message=half),
      ),
      (
        "own, derived field",
        @runtime.RuntimeError::DerivedFieldWriteForbidden(
          entity=half,
          field=half,
        ),
      ),
      (
        "own, refusal",
        @runtime.RuntimeError::action_rejected(
          interaction=half,
          code=half,
          message=half,
        ),
      ),
    ]
    for case in own {
      let (name, err) = case
      asked.push((name, async fn() { hsp_act(rt, fn(_w) raise { raise err }) }))
    }
    asked.append([
      (
        "sql of an entity",
        fn() raise { ignore(storage.compile_find_sql(half)) },
      ),
      (
        "sql of a property",
        fn() raise {
          ignore(storage.compile_find_sql("Item", match_exp=Eq(half, value)))
        },
      ),
      (
        "sql of a distance",
        fn() raise {
          ignore(
            storage.compile_find_sql("Item", include_distance_as=Some(half)),
          )
        },
      ),
      (
        "handler of a process",
        fn() raise {
          rt
          .new_worker()
          .register_external_process_handler(half, _command => Started)
        },
      ),
      (
        "topic left out",
        fn() raise {
          let worker = rt.new_worker()
          worker.register_outbox_handler(half, _entry => ())
          worker.ignore_topic(half)
        },
      ),
      (
        "phase of a migration",
        fn() raise {
          ignore(@migration.MigrationFaultInjector::at_phase_name(half))
        },
      ),
      (
        "manifest",
        fn() raise {
          let json = "{\"generator_version\":\"\{half}\"}"
          ignore(@migration.MigrationManifest::from_json_string(json))
        },
      ),
    ])
    let left = []
    for ask in asked {
      let (name, run) = ask
      if !hsp_told(run).has_suffix("whole: true") {
        left.push(name)
      }
    }
    assert_eq((on, left), (on, []))
  })
}

///|
/// An error that quoted the value has U+FFFD in it by the time the value is
/// known to be secret.
async test "a secret with half a surrogate pair is taken out of an error" {
  let pin = hsp_half("the-pin-of-a")
  let told = @runtime.sanitize_runtime_error(
    ActionFailed(
      interaction="Act",
      message="refused the-pin-of-a\u{FFFD}, again",
    ),
    [pin],
  )
  let raw = @runtime.sanitize_runtime_error(
    ActionFailed(interaction="Act", message="refused " + pin),
    [pin],
  )
  for err in [told, raw] {
    assert_false(@debug.to_string(err).contains("the-pin"))
  }
}

///|
async test "an outbox handler's error with half a surrogate pair is recorded and reported" {
  hsp_on_both("hsp_worker", async fn(on, rt, db, _blobs) {
    let worker = rt.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    )
    worker.register_outbox_handler("made", _entry => {
      raise Failure::Failure(hsp_half("no answer"))
    })
    let report = worker.poll_outbox_once()
    assert_eq((on, report.outbox_failed), (on, 1))
    assert_true(report.outbox_errors.iter().all(hsp_is_whole))
    let failed = rt.outbox.unwrap().list_entries(db)[0]
    assert_eq((on, failed.attempts, failed.lease_owner), (on, 1, None))
    assert_true(failed.last_error.unwrap().contains("no answer"))
  })
}

///|
/// What an external process answers is refused before the declared patches read
/// it, one of which would quote it.
async test "an answer with half a surrogate pair that cannot be read is told without it" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "hsp_settle",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::float("score", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Queue",
          action=@core.Action::new("Queue", kind=Custom("Queue")),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="rate",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="rate",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="score",
              expr=OutcomePath("score"),
            ),
          ],
        ),
      ],
    ),
  ])
  wtw_on_both("hsp_settle", async fn(db, on) {
    let rt = @axiom.new_managed_controller(schema, db)
    rt.setup()
    rt.controller.register_action("Queue", async fn(w, _ctx) {
      ignore(w.create_fact("Job", Map([("id", rcl_text("j"))])))
      let queued = Map([("status", rcl_text("queued"))])
      let row = @storage.MatchExp::And(
        Eq("id", rcl_text("j")),
        Eq("fence", Int(0L)),
      )
      ignore(w.update_fact("Job", row, queued))
    })
    ignore(rt.dispatch_internal("Queue", @runtime.InteractionContext::new()))
    let answer = Map([("score", Json::string(hsp_half("9")))])
    let told = hsp_told(async fn() {
      ignore(rt.settle_external_process("rate", "j", 1L, Completed(answer)))
    })
    assert_eq((on, told), (on, "refused, whole: true"))
  })
}
