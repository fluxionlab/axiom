// What an application hands to a function of the framework is settled when it
// is handed over. The application may keep the maps, the arrays, the JSON and
// the conditions and change them while the framework is still checking, reading
// or writing; what is checked, found and stored is what was given.
//
// The driver of `returned_output_changed_later_test.mbt` makes the change right
// before the next statement, so that no case depends on timing.
// Every case runs on SQLite and on PostgreSQL.

///|
/// `Src.own` and `Lk.tagged` belong to computations that never write them.
fn gcl_schema() -> @core.Schema raise Error {
  let never = fn(id : String, record : String, property : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=Property(record~, property~),
      spec=Custom(@core.CustomComputationSpec::new(name="t")),
    )
  }
  let interaction = fn(name : String, kind : @core.ActionKind) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind~),
      data=if kind is Get { Some(@core.Data::new("Src")) } else { None },
      idempotency=if kind is Get {
        None
      } else {
        Some(@core.IdempotencySpec::new("key"))
      },
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "gcl",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("peer"),
          @core.Property::string("own", nullable=true),
        ]),
        @core.Entity::new("Peer", properties=[
          @core.Property::string("label"),
          @core.Property::string("other", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Lk"),
          source="Src",
          source_property="peers",
          target="Peer",
          target_property="sources",
          cardinality=ManyToMany,
          properties=[
            @core.Property::string("code", nullable=true),
            @core.Property::string("tagged", nullable=true),
          ],
        ),
      ],
      interactions=[interaction("Act", Custom("Act")), interaction("List", Get)],
      event_sources=[
        @core.EventSource::new(
          "Told",
          "Src",
          idempotency=Some(@core.IdempotencySpec::new("key")),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="src_told",
          topic="src",
          source_record="Src",
          payload_fields=["peer"],
          mutation_types=[Create, Update, Delete],
          include_old_record=true,
        ),
      ],
      computation_bindings=[
        never("own", "Src", "own"),
        never("tagged", "Lk", "tagged"),
      ],
    ),
  ])
}

///|
/// Rows `a` and `b` of `Src` and of `Peer`, each `Src` linked to the `Peer` of
/// its name. With the outbox attached an update and a deletion read the rows
/// as they were first.
async fn gcl_controller(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let schema = gcl_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(rcl_callbacks()),
    ),
  )
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for given in [("a", "b"), ("b", "a")] {
    let (id, other) = given
    let _ = tw.create_fact(
      "Src",
      Map([("id", rcl_text(id)), ("peer", rcl_text(id))]),
    )
    let _ = tw.create_fact(
      "Peer",
      Map([
        ("id", rcl_text(id)),
        ("label", rcl_text(id)),
        ("other", rcl_text(other)),
      ]),
    )
  }
  for id in ["a", "b"] {
    let _ = tw.create_relation(
      "Lk",
      id,
      id,
      properties=Map([("code", rcl_text(id))]),
    )
  }
  ctrl
}

///|
/// `peer/own` of the rows, then `code/tagged` of the links.
async fn gcl_left(ctrl : @runtime.Controller) -> String raise Error {
  let show = fn(records : Array[@storage.Record], columns : Array[String]) {
    let shown = records.map(r => {
      columns
      .map(c => r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-"))
      .join("/")
    })
    shown.sort()
    shown.join(" ")
  }
  show(ctrl.find_records("Src"), ["peer", "own"]) +
  " | " +
  show(ctrl.find_relations("Lk"), ["code", "tagged"])
}

///|
/// Runs `write` as the action of `Act` and shows what is left. `write` says
/// what the application changes at the next statement.
async fn gcl_act(
  inner : &@driver.DatabaseDriver,
  write : async (@runtime.ActionWriteContext, RclLater) -> Unit raise Error,
) -> String raise Error {
  let later : RclLater = { change: None, }
  let ctrl = gcl_controller(({ inner, later, } : RclDriver))
  ctrl.register_action("Act", async fn(w, _ctx) { write(w, later) })
  let ctx = @runtime.InteractionContext::new(
    payload=Map([("key", rcl_text("k"))]),
  )
  let outcome = try {
    let _ = ctrl.dispatch("Act", ctx)
    ""
  } catch {
    err => @debug.to_string(err) + " "
  }
  let changed = if later.change is None { "" } else { "NOT CHANGED " }
  later.change = None
  outcome + changed + gcl_left(ctrl)
}

///|
/// Each method of `ActionWriteContext` that takes columns, with columns the
/// rule allows. At the next statement the application gives the column it was
/// allowed another value and adds one that belongs to a computation; for a
/// batch it also adds a row.
async test "columns and rows an action adds after handing them over are not written" {
  let columns = fn(
    later : RclLater,
    given : String,
    owned : String,
  ) -> Map[String, @driver.SqlValue] {
    let own = Map([(given, rcl_text("given"))])
    later.change = Some(() => {
      own[given] = rcl_text("later")
      own[owned] = rcl_text("later")
    })
    own
  }
  let ways : Array[
    (
      String,
      async (@runtime.ActionWriteContext, RclLater) -> Unit raise Error,
      String,
    ),
  ] = [
    (
      "create_fact",
      async fn(w, later) {
        let _ = w.create_fact("Src", columns(later, "peer", "own"))
      },
      "a/- b/- given/- | a/- b/-",
    ),
    (
      "create_facts_batch",
      async fn(w, later) {
        let _ = w.create_facts_batch("Src", [columns(later, "peer", "own")])
      },
      "a/- b/- given/- | a/- b/-",
    ),
    (
      "create_facts_batch, a row more",
      async fn(w, later) {
        let rows = [
          Map([("peer", rcl_text("given"))]),
          Map([("id", rcl_text("c")), ("peer", rcl_text("given"))]),
        ]
        later.change = Some(() => {
          rows[1] = Map([("id", rcl_text("c")), ("peer", rcl_text("later"))])
          rows.push(
            Map([("peer", rcl_text("later")), ("own", rcl_text("later"))]),
          )
        })
        let _ = w.create_facts_batch("Src", rows)
      },
      "a/- b/- given/- given/- | a/- b/-",
    ),
    (
      "update_fact",
      async fn(w, later) {
        let _ = w.update_fact(
          "Src",
          Eq("id", rcl_text("a")),
          columns(later, "peer", "own"),
        )
      },
      "b/- given/- | a/- b/-",
    ),
    (
      "create_relation",
      async fn(w, later) {
        let _ = w.create_relation(
          "Lk",
          "a",
          "b",
          properties=columns(later, "code", "tagged"),
        )
      },
      "a/- b/- | a/- b/- given/-",
    ),
    (
      "update_relation",
      async fn(w, later) {
        let link = w.find_relations("Lk", source_id=Some("a"))[0]
        let _ = w.update_relation(
          "Lk",
          link.id().unwrap_or(""),
          columns(later, "code", "tagged"),
        )
      },
      "a/- b/- | b/- given/-",
    ),
  ]
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for way in ways {
    let (name, write, left) = way
    actual.push(name + ": " + rcl_on_both("gcl_rule", db => gcl_act(db, write)))
    wanted.push(name + ": " + left)
  }
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
/// Every kind of condition that holds an array, by itself or inside another,
/// with the change the application makes: each finds one row, and the other one
/// after the change. Also the row it finds as given.
fn gcl_conditions() -> Array[
  (String, () -> (@storage.MatchExp, () -> Unit), String),
] {
  let values = fn(
    make : (Array[@driver.SqlValue]) -> @storage.MatchExp,
  ) -> () -> (@storage.MatchExp, () -> Unit) {
    () => {
      let given = [rcl_text("a")]
      (make(given), () => given[0] = rcl_text("b"))
    }
  }
  let pairs = fn(
    make : (Array[@core.KeyEquiJoinPair]) -> @storage.MatchExp,
  ) -> () -> (@storage.MatchExp, () -> Unit) {
    () => {
      let given = [
        @core.KeyEquiJoinPair::new(
          host_property="peer",
          source_property="label",
        ),
      ]
      (
        make(given),
        () => {
          given[0] = @core.KeyEquiJoinPair::new(
            host_property="peer",
            source_property="other",
          )
        },
      )
    }
  }
  let same = [
    @core.KeyEquiJoinPair::new(host_property="peer", source_property="label"),
  ]
  [
    ("In", values(v => In("peer", v)), "a"),
    ("NotIn", values(v => NotIn("peer", v)), "b"),
    ("And, left", values(v => And(In("peer", v), All)), "a"),
    ("And, right", values(v => And(All, In("peer", v))), "a"),
    ("Or, left", values(v => Or(In("peer", v), IsNull("peer"))), "a"),
    ("Or, right", values(v => Or(IsNull("peer"), In("peer", v))), "a"),
    ("Not", values(v => Not(In("peer", v))), "b"),
    ("RelationMatch", values(v => RelationMatch("peers", In("label", v))), "a"),
    (
      "RelationLinkMatch, link",
      values(v => RelationLinkMatch("peers", In("code", v), All)),
      "a",
    ),
    (
      "RelationLinkMatch, target",
      values(v => RelationLinkMatch("peers", All, In("label", v))),
      "a",
    ),
    (
      "Exists, filter",
      values(v => {
        Exists(target_entity="Peer", join_pairs=same, filter=In("label", v))
      }),
      "a",
    ),
    (
      "Exists, pairs",
      pairs(p => {
        Exists(
          target_entity="Peer",
          join_pairs=p,
          filter=Eq("label", rcl_text("a")),
        )
      }),
      "a",
    ),
    (
      "NotExists, filter",
      values(v => {
        NotExists(target_entity="Peer", join_pairs=same, filter=In("label", v))
      }),
      "b",
    ),
    (
      "NotExists, pairs",
      pairs(p => {
        NotExists(
          target_entity="Peer",
          join_pairs=p,
          filter=Eq("label", rcl_text("a")),
        )
      }),
      "b",
    ),
  ]
}

///|
async test "a condition an action changes after handing it over finds what it found as given" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for given in gcl_conditions() {
    let (name, condition, found) = given
    actual.push(
      "update_fact, " +
      name +
      ": " +
      rcl_on_both("gcl_update", db => {
        gcl_act(db, async fn(w, later) {
          let (match_exp, change) = condition()
          later.change = Some(change)
          let _ = w.update_fact(
            "Src",
            match_exp,
            Map([("peer", rcl_text("found"))]),
          )
        })
      }),
    )
    let other = if found == "a" { "b" } else { "a" }
    wanted.push("update_fact, " + name + ": \{other}/- found/- | a/- b/-")
  }
  actual.push(
    "delete_fact: " +
    rcl_on_both("gcl_delete", db => {
      gcl_act(db, async fn(w, later) {
        let ids = [rcl_text("a")]
        later.change = Some(() => ids[0] = rcl_text("b"))
        let _ = w.delete_fact("Src", In("id", ids))
      })
    }),
  )
  wanted.push("delete_fact: b/- | b/-")
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
/// The same for the two methods of `ComputationContext` that take a condition;
/// `w` makes the rows `a` and `b` of `Out` first.
async test "a condition a computation changes after handing it over finds what it found as given" {
  let actual : Array[String] = []
  for deletes in [false, true] {
    actual.push(
      rcl_on_both("gcl_owned", async fn(inner) {
        let later : RclLater = { change: None, }
        let schema = rcl_schema(EventTrack, false, @core.AsyncConfig::new())
        let cbs = rcl_callbacks()
        cbs.register_transform_event("rows", async fn(
          ctx,
          _event,
        ) -> Array[@computations.TransformRowOutput] raise @runtime.RuntimeError {
          for code in ["a", "b"] {
            let _ = ctx.create_owned_entity(
              "Out",
              Map([("code", rcl_text(code))]),
              [],
            )
          }
          let codes = [rcl_text("a")]
          later.change = Some(() => codes[0] = rcl_text("b"))
          if deletes {
            let _ = ctx.delete_owned_entity("Out", In("code", codes), [])
          } else {
            let _ = ctx.update_owned_entity(
              "Out",
              In("code", codes),
              Map([("note", rcl_text("found"))]),
              [],
              old_record_policy=FullSnapshot,
            )
          }
          []
        })
        let ctrl = @runtime.Controller::new(
          schema,
          ({ inner, later, } : RclDriver),
          registry=@computations.builtin_computation_registry(
            schema,
            callbacks=Some(cbs),
          ),
        )
        ctrl.setup()
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact("Src", Map([("peer", rcl_text("p"))]))
        let changed = if later.change is None { "" } else { "NOT CHANGED " }
        changed + rcl_left(ctrl, false)
      }),
    )
  }
  assert_eq(actual.join("\n"), "b/-/- a/found/-\nb/-/-")
}

///|
/// One attempt of an external process on the row `j`, settled as `completed`
/// or failed, by the handler of a worker or by a direct call. At the next
/// statement the application changes the outcome, at the top and inside.
async fn gcl_settle(
  inner : &@driver.DatabaseDriver,
  by_worker : Bool,
  completed : Bool,
) -> String raise Error {
  let later : RclLater = { change: None, }
  let patches = [
    @core.FieldPatchSpec::new(property="status", expr=OutcomePath("status")),
    @core.FieldPatchSpec::new(property="uri", expr=OutcomePath("deep.uri")),
    @core.FieldPatchSpec::new(property="list", expr=OutcomePath("list")),
  ]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "gcl_settle",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::string("uri", nullable=true),
          @core.Property::json("list", nullable=true),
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
          name="render",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="render",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=patches,
          on_failed=patches,
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="job_told",
          topic="job",
          source_record="Job",
          mutation_types=[Update],
          payload_fields=["status", "uri", "list"],
        ),
      ],
    ),
  ])
  let managed = @axiom.new_managed_controller(
    schema,
    ({ inner, later, } : RclDriver),
  )
  managed.setup()
  let ctrl = managed.controller
  ctrl.register_action("Queue", async fn(w, _ctx) {
    let _ = w.create_fact("Job", Map([("id", rcl_text("j"))]))
    let _ = w.update_fact(
      "Job",
      And(Eq("id", rcl_text("j")), Eq("fence", Int(0L))),
      Map([("status", rcl_text("queued"))]),
    )
  })
  let _ = managed.dispatch_internal("Queue", @runtime.InteractionContext::new())
  let outcome = fn() -> @async_computations.ExternalProcessOutcome {
    let deep = Map([("uri", Json::string("given"))])
    let inner = Map([("w", Json::string("given"))])
    let item = Map([("v", Json::object(inner))])
    let list = [Json::object(item)]
    let own = Map([
      ("status", Json::string("given")),
      ("deep", Json::object(deep)),
      ("list", Json::array(list)),
    ])
    later.change = Some(() => {
      own["status"] = Json::string("later")
      deep["uri"] = Json::string("later")
      inner["w"] = Json::string("later")
      item["later"] = Json::string("later")
      list.push(Json::string("later"))
    })
    if completed {
      Completed(own)
    } else {
      Failed(own)
    }
  }
  if by_worker {
    let worker = managed.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    )
    worker.register_outbox_handler("job", _entry => ())
    worker.register_external_process_handler("render", _command => outcome())
    let _ = worker.poll_outbox_once()
  } else {
    let _ = managed.settle_external_process("render", "j", 1L, outcome())
  }
  let changed = if later.change is None { "" } else { "NOT CHANGED " }
  let job = ctrl.find_records("Job")[0]
  let row = ["status", "uri", "list"]
    .map(c => {
      match job.get(c) {
        // PostgreSQL gives JSON back with a space after each colon.
        Some(Text(s)) => s.replace_all(old=" ", new="")
        other => @debug.to_string(other)
      }
    })
    .join("/")
  let told = @async_computations.OutboxEngine::new(schema)
    .list_entries(inner, topic=Some("job"))
    .map(entry => entry.payload.stringify())
  "\{changed}\{row}, told later \{told.iter().any(p => p.contains("later"))}"
}

///|
async test "an outcome of an external process changed after it was handed over is settled as given" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for by_worker in [true, false] {
    for completed in [true, false] {
      let name = "worker \{by_worker}, completed \{completed}: "
      actual.push(
        name +
        rcl_on_both("gcl_settle", db => gcl_settle(db, by_worker, completed)),
      )
      wanted.push(
        name + "given/given/[{\"v\":{\"w\":\"given\"}}], told later false",
      )
    }
  }
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
/// Of two `after_dispatch` handlers the second changes the object and the array
/// the first handed over. On each of the three ways that run them, what the
/// call returns, what is kept with the idempotency key and what the same key
/// returns again.
async test "what an after_dispatch handler hands over is not changed by the next one" {
  let actual : Array[String] = []
  for name in ["List", "Act", "Told"] {
    actual.push(
      name +
      ": " +
      rcl_on_both("gcl_after", async fn(driver) {
        let ctrl = gcl_controller(driver)
        ctrl.register_action("Act", (_w, _ctx) => ())
        let inside = Map([("v", Json::string("given"))])
        let list = [Json::string("given")]
        ctrl.register_after_dispatch(name, _ctx => {
          Map([("object", Json::object(inside)), ("array", Json::array(list))])
        })
        ctrl.register_after_dispatch(name, _ctx => {
          inside["v"] = Json::string("later")
          list.push(Json::string("later"))
          Map([])
        })
        let run = async fn() {
          let ctx = @runtime.InteractionContext::new(
            payload=Map([("key", rcl_text("k")), ("peer", rcl_text("told"))]),
          )
          let result = if name == "Told" {
            ctrl.dispatch_event_source(name, ctx)
          } else {
            ctrl.dispatch(name, ctx)
          }
          Json::object(result.after_dispatch_context).stringify()
        }
        let first = run()
        let kept = driver
          .query(
            "SELECT \"context_json\" FROM \"" +
            @storage.dispatch_idempotency_table_name +
            "\"",
            [],
          )
          .map(r => {
            r.get("context_json").bind(@driver.SqlValue::as_text).unwrap_or("-")
          })
        if name == "List" {
          return first
        }
        // Each run of the handlers hands `later` over from the start.
        "\{first} kept \{kept.join(" ")} again \{run()}"
      }),
    )
  }
  let given = "{\"object\":{\"v\":\"given\"},\"array\":[\"given\"]}"
  assert_eq(
    actual.join("\n"),
    "List: \{given}\nAct: \{given} kept \{given} again \{given}\nTold: \{given} kept \{given} again \{given}",
  )
}

///|
fn gcl_scope() -> Array[@core.ScopedSequenceScopeItem] {
  [ScalarScope(name="shop", scalar_type=String, path="shop")]
}

///|
fn gcl_sequence(
  scope : Array[@core.ScopedSequenceScopeItem],
) -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(
    name="no",
    scope~,
    initialize_from=Some(
      @core.ScopedSequenceInitializer::new(record_name="Old", value_path="no", scope_paths=[
        ("shop", "shop"),
      ]),
    ),
  )
}

///|
/// The numbers of a shop go on from the highest one in `Old`, by the scope the
/// schema declares. After the sequence reserved from was compared with the
/// declared one, the application takes the scope out of the list it wrote its own with.
async test "a sequence changed after it was compared with the declared one numbers as declared" {
  let actual : Array[String] = []
  for by_handle in [false, true] {
    actual.push(
      rcl_on_both("gcl_sequence", async fn(inner) {
        let later : RclLater = { change: None, }
        let driver : RclDriver = { inner, later, }
        let columns = fn(
          sequence : @core.ScopedSequenceSpec?,
        ) -> Array[@core.Property] {
          [
            @core.Property::string("shop", nullable=true),
            @core.Property::int(
              "no",
              nullable=true,
              computation=sequence.map(s => {
                @core.ComputationSpec::ScopedSequence(s)
              }),
            ),
          ]
        }
        let schema = @core.Schema::compile([
          @core.SchemaModule::new("gcl_sequence", entities=[
            @core.Entity::new("Old", properties=columns(None)),
            @core.Entity::new(
              "New",
              properties=columns(Some(gcl_sequence(gcl_scope()))),
            ),
          ]),
        ])
        let ctrl = @runtime.Controller::new(
          schema,
          driver,
          registry=@computations.builtin_computation_registry(schema),
        )
        ctrl.setup()
        for old in [("a", 41L), ("b", 7L)] {
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "Old",
              Map([("shop", rcl_text(old.0)), ("no", Int(old.1))]),
            )
        }
        let kept = gcl_scope()
        let given = gcl_sequence(kept)
        let scope = @computations.encode_scoped_sequence_key(
          given,
          Map([("shop", rcl_text("a"))]),
        )
        later.change = Some(() => kept.clear())
        let range = if by_handle {
          @computations.ScopedSequenceHandle::new(
            "New.no",
            Property(entity="New", property="no"),
            given,
            schema=Some(schema),
          ).reserve_sequence_range(
            @storage.ERStorage::new(schema, inner.dialect()),
            driver,
            scope,
            1,
          )
        } else {
          @computations.reserve_sequence_range(ctrl, given, scope, 1)
        }
        let changed = if later.change is None { "" } else { "NOT CHANGED " }
        changed + range.values().map(n => n.to_string()).join(",")
      }),
    )
  }
  assert_eq(actual.join("\n"), "42\n42")
}

///|
async test "a secret taken from the list after a failure was reported is not stored" {
  let actual = rcl_on_both("gcl_secret", async fn(inner) {
    let later : RclLater = { change: None, }
    let driver : RclDriver = { inner, later, }
    let ctrl = gcl_controller(driver)
    let engine = @async_computations.OutboxEngine::new(ctrl.schema)
    engine.attach(ctrl)
    let id = engine.claim_outbox_batch(driver, "w")[0].id
    let secrets = ["TOKEN-1"]
    later.change = Some(() => secrets.clear())
    let _ = engine.fail_outbox(
      driver,
      id,
      "w",
      "refused TOKEN-1",
      error_code=Some("TOKEN-1"),
      secret_values=secrets,
    )
    let changed = if later.change is None { "" } else { "NOT CHANGED " }
    let kept = engine.find_entry(driver, id).unwrap().last_error.unwrap_or("-")
    "\{changed}reported \{kept.contains("refused")}, secret \{kept.contains("TOKEN-1")}"
  })
  assert_eq(actual, "reported true, secret false")
}
