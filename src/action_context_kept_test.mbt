// The write context of an action is lent to it. Code that kept it can do nothing with it once
// the action has returned, failed or been cancelled: what is written then is propagated to
// nothing, so a derived value no longer agrees with its rows. An action that ends while a task
// it started is still using the context leaves nothing to commit.
//
// Every case runs on SQLite and on PostgreSQL, as a dispatch of its own and inside a business
// transaction. What holds back a statement, and what cancels, is in
// `computation_context_kept_test.mbt`.

///|
fn akc_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
/// Where the kept context is used.
#derive(Eq)
priv enum AkcSite {
  PhaseOne
  AfterDispatch
  BeforeCommit
  Audit
  Body
}

///|
fn AkcSite::text(self : AkcSite) -> String {
  match self {
    PhaseOne => "phase 1"
    AfterDispatch => "after_dispatch"
    BeforeCommit => "before_commit"
    Audit => "audit"
    Body => "the body of the business transaction"
  }
}

///|
priv struct AkcKeeper {
  site : AkcSite
  use_ : async (@runtime.ActionWriteContext) -> Unit
  mut kept : @runtime.ActionWriteContext?
  mut got : String
}

///|
/// Uses the kept context, once; `got` is `closed` when it is refused as such.
async fn AkcKeeper::at(self : AkcKeeper, site : AkcSite) -> Unit noraise {
  if site == self.site && self.got == "" && self.kept is Some(write) {
    self.got = try {
      (self.use_)(write)
      "done"
    } catch {
      @runtime.RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(message),
      ) if message.contains("the action has ended") => "closed"
      err => err.to_string()
    }
  }
}

///|
impl @runtime.RuntimeHook for AkcKeeper with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for AkcKeeper with fn after_propagation_before_finalize(
  self,
  _ctx,
  _events,
) {
  self.at(PhaseOne)
  []
}

///|
impl @runtime.RuntimeHook for AkcKeeper with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.at(BeforeCommit)
}

///|
impl @runtime.RuntimeHook for AkcKeeper with fn after_commit(
  _self,
  _id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for AkcKeeper with fn on_async_scheduled(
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
/// `Shelf.boxes` counts the rows of `Box` with its code.
fn akc_schema() -> @core.Schema raise @core.SchemaError {
  let interaction = fn(name : String) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=None,
      ),
    )
  }
  let box = @core.Entity::new("Box", properties=[
    @core.Property::string("name"),
    @core.Property::string("code"),
    @core.Property::int("uses", nullable=true),
  ])
  let shelf = @core.Entity::new("Shelf", properties=[
    @core.Property::string("code"),
    @core.Property::int("boxes", nullable=true),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "akc",
      entities=[box, shelf],
      relations=[
        @core.Relation::new(
          name=Some("StandsOn"),
          source="Box",
          target="Shelf",
          cardinality=@core.Cardinality::ManyToMany,
          source_property="shelves",
          target_property="standing",
          properties=[@core.Property::string("note", nullable=true)],
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("akc_total", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("boxes"),
          target=@core.BindingTarget::Property(record="Shelf", property="boxes"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Box"),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="code",
              ),
            ]),
          ),
        ),
      ],
      interactions=[
        interaction("PutShelf"),
        interaction("PutBox"),
        interaction("PutOther"),
      ],
    ),
  ])
}

///|
fn akc_box(name : String) -> Map[String, @driver.SqlValue] {
  Map([("name", akc_text(name)), ("code", akc_text("s"))])
}

///|
/// `PutShelf` has been dispatched, `PutBox` keeps its context.
async fn akc_controller(
  driver : &@driver.DatabaseDriver,
  keeper : AkcKeeper,
) -> @runtime.Controller {
  let schema = akc_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_action("PutShelf", async fn(write, _ctx) {
    let _ = write.create_fact("Shelf", Map([("code", akc_text("s"))]))
  })
  ctrl.register_action("PutBox", async fn(write, _ctx) {
    let _ = write.create_fact("Box", akc_box("box"))
    keeper.kept = Some(write)
  })
  ctrl.register_action("PutOther", async fn(write, _ctx) {
    let _ = write.create_fact("Box", akc_box("other"))
  })
  ctrl.register_after_dispatch("PutBox", async fn(_ctx) {
    keeper.at(AfterDispatch)
    Map([])
  })
  ctrl.register_transactional_audit_callback(async fn(_ctx) { keeper.at(Audit) })
  ctrl.register_hook(keeper)
  ctrl.setup()
  let _ = ctrl.dispatch("PutShelf", @runtime.InteractionContext::new())
  ctrl
}

///|
/// The rows of `Box`, their count as derived, and the interactions with an event.
async fn akc_state(ctrl : @runtime.Controller) -> String {
  let names = async fn(record : String, column : String) -> String {
    let found = ctrl
      .find_records(record)
      .map(r => {
        match r.get(column) {
          Some(@driver.SqlValue::Text(name)) => name
          Some(@driver.SqlValue::Int(n)) => n.to_string()
          _ => "-"
        }
      })
    found.sort()
    found.join(",")
  }
  "rows [\{names("Box", "name")}] counted \{names("Shelf", "boxes")} events [\{names(@core.interaction_event_entity_name, "interaction_name")}]"
}

///|
async fn akc_on_both(
  name : String,
  f : async (&@driver.DatabaseDriver, String) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(db, "SQLite")
  db.close()
  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })
}

///|
fn akc_options(
  mode : @runtime.BusinessTransactionOnDispatchError,
) -> @runtime.BusinessTransactionOptions {
  @runtime.BusinessTransactionOptions::new(
    name="akc",
    isolation=@driver.IsolationLevel::Serializable,
    on_dispatch_error=mode,
  )
}

///|
/// Every method of the context that reaches the transaction or leaves something to be done.
fn akc_uses() -> Array[(String, async (@runtime.ActionWriteContext) -> Unit)] {
  let one = @storage.MatchExp::Eq("name", akc_text("box"))
  let uses = @storage.AtomicTarget::RecordField(
    entity="Box",
    record_id="x",
    property="uses",
  )
  let zero = @driver.SqlValue::Int(0L)
  [
    (
      "create_fact",
      async fn(w) { let _ = w.create_fact("Box", akc_box("late")) },
    ),
    (
      "create_facts_batch",
      async fn(w) { let _ = w.create_facts_batch("Box", [akc_box("late")]) },
    ),
    (
      "update_fact",
      async fn(w) {
        let _ = w.update_fact("Box", one, Map([("name", akc_text("late"))]))
      },
    ),
    ("delete_fact", async fn(w) { let _ = w.delete_fact("Box", one) }),
    (
      "create_relation",
      async fn(w) { let _ = w.create_relation("StandsOn", "x", "y") },
    ),
    (
      "update_relation",
      async fn(w) { let _ = w.update_relation("StandsOn", "x", Map([])) },
    ),
    (
      "delete_relation",
      async fn(w) { let _ = w.delete_relation("StandsOn", "x", "y") },
    ),
    ("atomic_increment", async fn(w) { let _ = w.atomic_increment(uses, zero) }),
    (
      "atomic_compare_and_set",
      async fn(w) { let _ = w.atomic_compare_and_set(uses, zero, zero) },
    ),
    (
      "lock_records",
      async fn(w) {
        let _ = w.lock_records([@runtime.LockRecordTarget::new("Box", "x")])
      },
    ),
    ("find_records", async fn(w) { let _ = w.find_records("Box") }),
    ("find_one", async fn(w) { let _ = w.find_one("Box", one) }),
    (
      "find_page",
      async fn(w) {
        let _ = w.find_page(
          "Box",
          page=@storage.PageRequest::Offset(limit=1, offset=0),
        )
      },
    ),
    ("find_relations", async fn(w) { let _ = w.find_relations("StandsOn") }),
    ("count", async fn(w) { let _ = w.count("Box") }),
    (
      "aggregate",
      async fn(w) {
        let _ = w.aggregate("Box", @storage.AggregateRequest::new(metrics=[]))
      },
    ),
    (
      "get_global_value",
      async fn(w) { let _ = w.get_global_value("akc_total") },
    ),
    ("hydrate_lookups", async fn(w) { let _ = w.hydrate_lookups([], []) }),
    (
      "schedule_erase_subject",
      w => w.schedule_erase_subject("Box", "x", @runtime.PiiErasureMode::Erase),
    ),
    ("defer_scheduled_trigger", w => w.defer_scheduled_trigger(1L)),
  ]
}

///|
/// A dispatch of `PutBox` whose context is used at the site of `keeper`: on its own, or in a
/// business transaction.
async fn akc_run(
  driver : &@driver.DatabaseDriver,
  keeper : AkcKeeper,
  in_business : Bool,
) -> String {
  let ctrl = akc_controller(driver, keeper)
  let none = @runtime.InteractionContext::new()
  if in_business {
    let _ = ctrl.run_in_business_transaction(akc_options(Abort), async fn(bt) {
      let _ = bt.dispatch("PutBox", none)
      keeper.at(Body)
    })
  } else {
    let _ = ctrl.dispatch("PutBox", none)
  }
  keeper.got + "; " + akc_state(ctrl)
}

///|
let akc_only_box : String = "closed; rows [box] counted 1 events [PutBox,PutShelf]"

///|
async test "kept action context: closed for what runs after the action in its transaction" {
  let late : async (@runtime.ActionWriteContext) -> Unit = async fn(write) {
    let _ = write.create_fact("Box", akc_box("late"))
  }
  for site in [AkcSite::PhaseOne, AfterDispatch, BeforeCommit, Audit, Body] {
    for in_business in [false, true] {
      if site == Body && !in_business {
        continue
      }
      akc_on_both("akc_sites", async fn(db, on) {
        let cell = "\{on}, \{site.text()}, in a business transaction \{in_business}: "
        let keeper : AkcKeeper = { site, use_: late, kept: None, got: "", }
        assert_eq(cell + akc_run(db, keeper, in_business), cell + akc_only_box)
      })
    }
  }
}

///|
async test "kept action context: every method is closed" {
  for item in akc_uses() {
    let (name, use_) = item
    akc_on_both("akc_methods", async fn(db, on) {
      let cell = on + ", " + name + ": "
      let keeper : AkcKeeper = {
        site: BeforeCommit,
        use_,
        kept: None,
        got: "",
      }
      assert_eq(cell + akc_run(db, keeper, false), cell + akc_only_box)
    })
  }
}

///|
/// How the action ends while a task it started is writing.
priv enum AkcEnd {
  Returns
  Fails
  Cancelled
}

///|
fn AkcEnd::text(self : AkcEnd) -> String {
  match self {
    Returns => "returns"
    Fails => "fails"
    Cancelled => "is cancelled"
  }
}

///|
async test "kept action context: a write is running when the action ends" {
  for end in [AkcEnd::Returns, Fails, Cancelled] {
    for in_business in [false, true] {
      akc_on_both("akc_running", async fn(inner, on) {
        let driver = CckDriver::new(inner)
        let gate = driver.gate
        let keeper : AkcKeeper = {
          site: Body,
          use_: _ => (),
          kept: None,
          got: "",
        }
        let ctrl = akc_controller(driver, keeper)
        let none = @runtime.InteractionContext::new()
        let ended = Ref("")
        @async.with_task_group(async fn(group) {
          ctrl.register_action("PutBox", async fn(write, _ctx) {
            let _ = write.create_fact("Box", akc_box("box"))
            gate.leaves_running(group, end, async fn() {
              let _ = write.create_fact("Box", akc_box("late"))
            })
          })
          ended.val = try {
            let committed = if in_business {
              // Under `Continue` too: the write lands wherever the transaction is by then
              let _ = ctrl.run_in_business_transaction(akc_options(Continue), async fn(
                bt,
              ) {
                let _ = bt.dispatch("PutOther", none)
                let _ = cck_cancelled_once(() => gate.cancel, async fn() {
                  bt.dispatch("PutBox", none)
                })
                gate.let_through()
              })
              true
            } else {
              cck_cancelled_once(() => gate.cancel, async fn() {
                ctrl.dispatch("PutBox", none)
              })
              is Some(_)
            }
            if committed {
              "committed"
            } else {
              "failed"
            }
          } catch {
            _ => "failed"
          }
          gate.let_through()
          // A write was running when the action ended.
          assert_eq(
            (gate.waiting, gate.cancel, gate.overdue),
            (true, end is Cancelled, false),
          )
        })
        let cell = "\{on}, the action \{end.text()}, in a business transaction \{in_business}: "
        assert_eq(
          cell + ended.val + "; " + akc_state(ctrl),
          cell + "failed; rows [] counted 0 events [PutShelf]",
        )
      })
    }
  }
}

///|
async test "kept action context: closed when the action failed or was cancelled" {
  for end in [AkcEnd::Fails, Cancelled] {
    akc_on_both("akc_ended", async fn(db, on) {
      let keeper : AkcKeeper = {
        site: Body,
        use_: async fn(write) {
          let _ = write.create_fact("Box", akc_box("late"))
        },
        kept: None,
        got: "",
      }
      let ctrl = akc_controller(db, keeper)
      let none = @runtime.InteractionContext::new()
      let waits = Ref(false)
      ctrl.register_action("PutBox", async fn(write, _ctx) {
        keeper.kept = Some(write)
        let _ = write.create_fact("Box", akc_box("box"))
        match end {
          Cancelled => {
            waits.val = true
            cck_until(() => false)
          }
          _ => fail("the action fails")
        }
      })
      let _ = ctrl.run_in_business_transaction(akc_options(Continue), async fn(
        bt,
      ) {
        // Cancelled in the action and nowhere before
        let done = cck_cancelled_once(() => waits.val, async fn() {
          bt.dispatch("PutBox", none)
        })
        assert_eq(done is None, end is Cancelled)
        keeper.at(Body)
        let _ = bt.dispatch("PutOther", none)
      })
      let cell = "\{on}, the action \{end.text()}: "
      assert_eq(
        cell + keeper.got + "; " + akc_state(ctrl),
        cell + "closed; rows [other] counted 1 events [PutOther,PutShelf]",
      )
    })
  }
}
