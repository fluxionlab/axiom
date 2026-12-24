// What the framework gives to a function of the application, the function may keep and change:
// its hooks, its handlers and whoever called share nothing with one another, nor with what the
// framework goes on to read. A payload is what the caller gave when the dispatch began.
//
// Every case runs on SQLite and on PostgreSQL (`rcl_on_both`).

///|
/// A hook of the application, for a transaction that ends and for an erasure.
priv struct GtaHook {
  mut before_commit : (() -> Unit raise @runtime.RuntimeError)?
  after_commit : (String, Array[@storage.RecordMutationEvent]) -> Unit
  erased : (@runtime.PiiErasureHookContext) -> Unit
}

///|
fn GtaHook::new(
  after_commit~ : (String, Array[@storage.RecordMutationEvent]) -> Unit = (
    _op,
    _events,
  ) => (),
  erased~ : (@runtime.PiiErasureHookContext) -> Unit = _ => (),
) -> GtaHook {
  { before_commit: None, after_commit, erased, }
}

///|
impl @runtime.RuntimeHook for GtaHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for GtaHook with fn before_commit(self, _tx, _events) {
  if self.before_commit is Some(run) {
    self.before_commit = None
    run()
  }
}

///|
impl @runtime.RuntimeHook for GtaHook with fn after_commit(self, op, events) {
  (self.after_commit)(op, events)
}

///|
impl @runtime.RuntimeHook for GtaHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.PiiErasureHook for GtaHook with fn on_erase_subject(
  _self,
  _tx,
  _kind,
  _id,
  _mode,
) {
  0
}

///|
impl @runtime.PiiErasureHook for GtaHook with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  (self.erased)(ctx)
  0
}

///|
/// `Item.token` is secret. Items expire by `at`.
fn gta_schema() -> @core.Schema raise Error {
  let item = fn(name : String) { @core.PayloadItem::new(name, Scalar(String)) }
  let payload = @core.Payload::new([item("item"), item("title"), item("who")])
  let audited = @core.EventPersistence::TransactionalAudit(
    capture_result_ids=false,
    retention_ttl_ms=Some(1000L),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "gta",
      entities=[
        @core.Entity::new("Person", properties=[
          @core.Property::string(
            "name",
            nullable=true,
            sensitivity=Pii(subject_kind="Person", subject_key_path="id"),
          ),
        ]),
        @core.Entity::new(
          "Item",
          properties=[
            @core.Property::string("owner"),
            @core.Property::string("title"),
            @core.Property::string("token", nullable=true, sensitivity=Secret),
            @core.Property::int("at"),
          ],
          retention=Some(
            Ttl(
              partition_by=[],
              ttl=@core.RetentionTtl::new(
                timestamp_property="at",
                max_age_ms=1000L,
              ),
            ),
          ),
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Rename",
          action=@core.Action::new("rename"),
          payload=Some(payload),
          persistence=audited,
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("owns", handler_name=Some("owns")),
            ),
          ),
          auto_erase_subject=Some(
            @core.AutoEraseSubjectSpec::new(
              subject_kind="Person",
              subject_id_path="payload.who",
            ),
          ),
        ),
        @core.Interaction::public(
          name="Retitle",
          action=@core.Action::new("retitle"),
          payload=Some(payload),
          persistence=audited,
        ),
      ],
      event_sources=[
        @core.EventSource::new("Rang", @core.interaction_event_entity_name),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="first",
          record_name="Item",
          mutation_types=[Update],
          handler_name="first",
        ),
        @core.RecordMutationSideEffect::new(
          name="second",
          record_name="Item",
          mutation_types=[Update],
          handler_name="second",
        ),
      ],
    ),
  ])
}

///|
priv struct GtaApp {
  ctrl : @runtime.Controller
  clock : @runtime.ManualClock
  effects : Array[String]
}

///|
fn gta_row(event : @storage.RecordMutationEvent) -> String {
  let row = match (event.record, event.old_record) {
    (Some(row), _) | (None, Some(row)) => row
    _ => return event.record_name + " without a row"
  }
  let secret = if row.get("token") is Some(_) { "+token" } else { "" }
  let changed = if event.changed_keys.is_empty() { "" } else { " changed" }
  "\{event.record_name}\{secret}/\{row.fields.length()}\{changed}"
}

///|
fn gta_rows(events : Array[@storage.RecordMutationEvent]) -> String {
  events.map(gta_row).join(",")
}

///|
/// What an application may do with events it was given.
fn gta_spoil(events : Array[@storage.RecordMutationEvent]) -> Unit {
  for event in events {
    event.changed_keys.clear()
    for row in [event.record, event.old_record] {
      if row is Some(row) {
        row.fields.clear()
      }
    }
  }
  events.clear()
}

///|
fn gta_given(
  ctx : @runtime.InteractionContext,
  name : String,
) -> @driver.SqlValue {
  ctx.payload.get(name).unwrap_or(rcl_text("<none>"))
}

///|
/// Two persons and an item of each. The side effects write down what they are given, and the first
/// spoils it.
async fn gta_app(driver : &@driver.DatabaseDriver) -> GtaApp raise Error {
  let clock = @runtime.ManualClock::new(initial_ms=100L)
  let ctrl = @computations.new_controller(gta_schema(), driver, clock~)
  let effects : Array[String] = []
  for name in ["first", "second"] {
    ctrl.register_side_effect_handler(name, (_c, event) => {
      effects.push("\{name}:\{gta_row(event)}")
      if event.record is Some(row) {
        row.fields.clear()
      }
      None
    })
  }
  ctrl.register_condition("owns", _c => true)
  for name in ["Rename", "Retitle"] {
    ctrl.register_action(name, async fn(writer, ctx) {
      let _ = writer.update_fact(
        "Item",
        Eq("id", gta_given(ctx, "item")),
        Map([("title", gta_given(ctx, "title"))]),
      )
    })
  }
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for who in ["ann", "bob"] {
    let _ = writer.create_fact(
      "Person",
      Map([("id", rcl_text(who)), ("name", rcl_text(who))]),
    )
    let _ = writer.create_fact(
      "Item",
      Map([
        ("id", rcl_text(who)),
        ("owner", rcl_text(who)),
        ("title", rcl_text("old")),
        ("token", rcl_text("hidden")),
        ("at", @driver.SqlValue::Int(100L)),
      ]),
    )
  }
  { ctrl, clock, effects, }
}

///|
/// The titles of the items, the names of the persons and the payload the event rows keep.
async fn GtaApp::left(
  self : GtaApp,
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  let shown : Array[String] = []
  for asked in [("Item", "title"), ("Person", "name")] {
    for row in self.ctrl.find_records(asked.0) {
      let value = row
        .get(asked.1)
        .bind(@driver.SqlValue::as_text)
        .unwrap_or("-")
      shown.push("\{row.id().unwrap()}.\{asked.1}=\{value}")
    }
  }
  shown.sort()
  for row in driver.query("SELECT payload_json FROM \"_InteractionEvent_\"", []) {
    shown.push(row.get_at(0).unwrap().as_text().unwrap_or("-"))
  }
  shown.join(" ")
}

///|
fn gta_payload() -> Map[String, @driver.SqlValue] {
  Map([
    ("item", rcl_text("ann")),
    ("title", rcl_text("new")),
    ("who", rcl_text("ann")),
  ])
}

///|
/// Who changes the payload while the dispatch is under way. The caller still has the map it made
/// the payload of, and so have its handlers here.
#derive(Debug)
priv enum GtaChanger {
  Nobody
  InCondition
  InAction
  InAfterDispatch
  InAudit
}

///|
/// One `Rename` by which the item of ann gets a new title and ann is erased. Where the condition
/// changes the payload, what follows it is looked at in the same attempt; elsewhere the first
/// attempt fails when it is about to commit.
async fn gta_payload_run(
  driver : &@driver.DatabaseDriver,
  changer : GtaChanger,
) -> String raise Error {
  let app = gta_app(driver)
  let given = gta_payload()
  let change = () => {
    given.set("item", rcl_text("bob"))
    given.set("who", rcl_text("bob"))
    given.remove("title")
  }
  match changer {
    Nobody => ()
    InCondition =>
      app.ctrl.register_condition("owns", c => {
        let asked = c.interaction_ctx.payload.get("item")
        change()
        asked == Some(rcl_text("ann"))
      })
    InAction =>
      app.ctrl.register_action("Rename", async fn(writer, ctx) {
        let _ = writer.update_fact(
          "Item",
          Eq("id", gta_given(ctx, "item")),
          Map([("title", gta_given(ctx, "title"))]),
        )
        change()
      })
    InAfterDispatch =>
      app.ctrl.register_after_dispatch("Rename", _c => {
        change()
        Map([])
      })
    InAudit => app.ctrl.register_transactional_audit_callback(_c => change())
  }
  let hook = GtaHook::new()
  if !(changer is InCondition) {
    hook.before_commit = Some(() => {
      raise @runtime.RuntimeError::Driver(
        RetryableConflict(sqlstate=Some("40001"), message="once"),
      )
    })
  }
  app.ctrl.register_hook(hook)
  let done = app.ctrl.dispatch(
    "Rename",
    @runtime.InteractionContext::new(payload=given),
  )
  "\{done.attempts}: " + app.left(driver)
}

///|
async test "given: a payload stays what the caller gave, whoever changes the map it was made of" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for changer in [Nobody, InCondition, InAction, InAfterDispatch, InAudit] {
    let name = @debug.to_string(changer)
    actual.push(
      name +
      " " +
      rcl_on_both("gta_payload", async fn(driver) {
        gta_payload_run(driver, changer)
      }),
    )
    wanted.push(
      name +
      (if changer is InCondition { " 1" } else { " 2" }) +
      ": bob.name=bob ann.title=new bob.title=old " +
      "{\"item\":\"ann\",\"title\":\"new\",\"who\":\"ann\"}",
    )
  }
  assert_eq(actual, wanted)
}

///|
/// The second attempt after a conflict PostgreSQL has found itself: another transaction has written
/// the row after the first one has read it.
async test "given: a payload stays what the caller gave when the database has a transaction run again" {
  let left = @driver.with_isolated_pg_db("gta_conflict", async fn(pg) {
    let app = gta_app(pg)
    let given = gta_payload()
    let mut calls = 0
    app.ctrl.register_action("Retitle", async fn(writer, ctx) {
      calls += 1
      let _ = writer.find_records("Item")
      if calls == 1 {
        let _ = (pg : &@driver.DatabaseDriver).execute(
          "UPDATE \"Item\" SET \"owner\" = 'zoe' WHERE \"id\" = 'ann'",
          [],
        )
      }
      let title = gta_given(ctx, "title")
      let item = gta_given(ctx, "item")
      given.set("item", rcl_text("bob"))
      given.remove("title")
      let _ = writer.update_fact(
        "Item",
        Eq("id", item),
        Map([("title", title)]),
      )
    })
    let done = app.ctrl.dispatch(
      "Retitle",
      @runtime.InteractionContext::new(payload=given),
      options=@runtime.DispatchOptions::new(isolation=Serializable),
    )
    "\{calls} \{done.attempts}: " + app.left(pg)
  })
  assert_eq(
    left,
    "2 2: ann.name=ann bob.name=bob ann.title=new bob.title=old " +
    "{\"item\":\"ann\",\"title\":\"new\",\"who\":\"ann\"}",
  )
}

///|
/// Every function that is given something spoils it, and writes down what it was given.
async fn gta_all_spoil(
  driver : &@driver.DatabaseDriver,
  in_business_transaction : Bool,
) -> String raise Error {
  let app = gta_app(driver)
  let seen : Array[String] = []
  for n in 1..<=2 {
    app.ctrl.register_after_dispatch("Retitle", c => {
      seen.push("after_dispatch\{n} \{gta_rows(c.mutations)}")
      gta_spoil(c.mutations)
      Map([("told\{n}", Json::string("yes"))])
    })
    app.ctrl.register_transactional_audit_callback(name="audit\{n}", c => {
      let rows = c.deltas.map(delta => {
        delta.record.map(row => row.fields.length()).unwrap_or(-1).to_string()
      })
      seen.push(
        "audit\{n} \{rows.join(",")} \{c.interaction_names.length()} \{c.event_ids.length()}",
      )
      for delta in c.deltas {
        if delta.record is Some(row) {
          row.fields.clear()
        }
      }
      c.deltas.clear()
      c.interaction_names.clear()
      c.event_ids.clear()
    })
    app.ctrl.register_post_commit("Retitle", name="post_commit\{n}", c => {
      seen.push(
        "post_commit\{n} \{gta_rows(c.mutations)} \{c.after_dispatch_context.length()}",
      )
      gta_spoil(c.mutations)
      c.after_dispatch_context.clear()
      None
    })
    app.ctrl.register_hook(
      GtaHook::new(after_commit=(_op, events) => {
        seen.push("after_commit\{n} \{gta_rows(events)}")
        gta_spoil(events)
      }),
    )
  }
  app.effects.clear()
  let ctx = @runtime.InteractionContext::new(payload=gta_payload())
  let result = if in_business_transaction {
    app.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::default(),
      async fn(bt) {
        let result = bt.dispatch("Retitle", ctx)
        gta_spoil(result.mutations)
        result.after_dispatch_context.clear()
      },
    ).dispatch_results[0]
  } else {
    app.ctrl.dispatch("Retitle", ctx)
  }
  seen.append(app.effects)
  seen.push(
    "result \{gta_rows(result.mutations)} \{result.after_dispatch_context.length()}",
  )
  seen.join("\n")
}

///|
async test "given: each function of the application is given its own of what a dispatch wrote" {
  let wanted =
    #|after_dispatch1 _InteractionEvent_/6 changed,Item+token/5 changed
    #|after_dispatch2 _InteractionEvent_/6 changed,Item+token/5 changed
    #|audit1 4 1 1
    #|audit2 4 1 1
    #|post_commit1 _InteractionEvent_/6 changed,Item/4 changed 2
    #|post_commit2 _InteractionEvent_/6 changed,Item/4 changed 2
    #|after_commit1 _InteractionEvent_/6 changed,Item/4 changed
    #|after_commit2 _InteractionEvent_/6 changed,Item/4 changed
    #|first:Item/4 changed
    #|second:Item/4 changed
    #|result _InteractionEvent_/6 changed,Item/4 changed 2
  for in_business_transaction in [false, true] {
    let actual = rcl_on_both("gta_dispatch", async fn(driver) {
      gta_all_spoil(driver, in_business_transaction)
    })
    assert_eq(actual, wanted)
  }
}

///|
/// The commits of the framework outside a dispatch, each told to two hooks that spoil what they
/// are given.
async test "given: each hook is given its own of what the framework wrote outside a dispatch" {
  let actual = rcl_on_both("gta_others", async fn(driver) {
    let app = gta_app(driver)
    let _ = app.ctrl.dispatch(
      "Retitle",
      @runtime.InteractionContext::new(payload=gta_payload()),
    )
    let seen : Array[String] = []
    for n in 1..<=2 {
      let hook = GtaHook::new(
        after_commit=(op, events) => {
          seen.push("\{op}\{n} \{gta_rows(events)}")
          gta_spoil(events)
        },
        erased=ctx => {
          let rows = ctx.before_snapshots.map(snapshot => {
            "\{snapshot.record.fields.length()}/\{snapshot.affected_columns.length()}"
          })
          seen.push("erasure\{n} \{rows.join(",")}")
          for snapshot in ctx.before_snapshots {
            snapshot.record.fields.clear()
            snapshot.affected_columns.clear()
          }
          ctx.before_snapshots.clear()
        },
      )
      app.ctrl.register_hook(hook)
      app.ctrl.register_pii_erasure_hook(hook)
    }
    let _ = app.ctrl.erase_subject("Person", "bob", Erase)
    let _ = app.ctrl.dispatch_event_source(
      "Rang",
      @runtime.InteractionContext::new(),
    )
    app.clock.set(1000000L)
    let _ = app.ctrl.maintain_entity_retention()
    seen
    .map(line => {
      if line.has_prefix("rec_") {
        "event source" +
        line.unsafe_substring(
          start=line.find(" ").unwrap() - 1,
          end=line.length(),
        )
      } else {
        line
      }
    })
    .join("\n")
  })
  assert_eq(
    actual,
    (
      #|erasure1 2/1
      #|erasure2 2/1
      #|erase_subject1 Person/2
      #|erase_subject2 Person/2
      #|event source1 _InteractionEvent_/6 changed
      #|event source2 _InteractionEvent_/6 changed
      #|maintain_entity_retention:Item1 Item/4,Item/4
      #|maintain_entity_retention:Item2 Item/4,Item/4
      #|maintain_audit_retention:Retitle1 _InteractionEvent_/6
      #|maintain_audit_retention:Retitle2 _InteractionEvent_/6
    ),
  )
}
