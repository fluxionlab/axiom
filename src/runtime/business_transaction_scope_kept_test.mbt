///|
/// The scope of a business transaction is lent to the body: code that kept it can do nothing
/// with it once the body has returned (an audit callback, a task of the application, a hook
/// after the commit), nor from inside a dispatch of the transaction (an action, a condition, an
/// `after_dispatch` handler, a hook). A transaction does not commit while a dispatch or a
/// savepoint its body left behind is still running, nor after a dispatch that failed under
/// `Abort`, wherever its error was caught.

///|
/// Where the kept scope is used.
#derive(Eq)
priv enum KeptSite {
  Action
  Condition
  PhaseOne
  AfterDispatch
  BeforeCommit
  Audit
  AfterCommit
}

///|
fn KeptSite::text(self : KeptSite) -> String {
  match self {
    Action => "action"
    Condition => "condition"
    PhaseOne => "phase 1"
    AfterDispatch => "after_dispatch"
    BeforeCommit => "before_commit"
    Audit => "audit"
    AfterCommit => "after_commit"
  }
}

///|
/// The sites that run while a dispatch of the transaction does.
let kept_sites_of_a_dispatch : Array[KeptSite] = [
  Action,
  Condition,
  PhaseOne,
  AfterDispatch,
  BeforeCommit,
]

///|
/// What is done with the kept scope.
priv enum KeptUse {
  Dispatch
  FailingDispatch
  Savepoint
  Read
  RerunPostCommit
  RerunSideEffects
}

///|
fn KeptUse::text(self : KeptUse) -> String {
  match self {
    Dispatch => "dispatch"
    FailingDispatch => "failing dispatch"
    Savepoint => "savepoint"
    Read => "read"
    RerunPostCommit => "rerun_post_commit"
    RerunSideEffects => "rerun_create_mutation_side_effects"
  }
}

///|
let kept_uses : Array[KeptUse] = [
  Dispatch,
  FailingDispatch,
  Savepoint,
  Read,
  RerunPostCommit,
  RerunSideEffects,
]

///|
/// What the code that kept the scope got, or how the transaction ended.
async fn kept_said(f : async () -> String) -> String {
  f() catch {
    @runtime.RuntimeError::BusinessTransactionBoundary(code~, ..) =>
      match code {
        @runtime.BusinessTransactionBoundaryCode::Aborted => "closed"
        @runtime.BusinessTransactionBoundaryCode::Reentrant => "re-entered"
        _ => "another boundary"
      }
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::InBusinessTransaction,
      ..
    ) => "not in a transaction"
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    @runtime.RuntimeError::Unsupported(_) => "unsupported"
    err => raise err
  }
}

///|
async fn KeptUse::by(
  self : KeptUse,
  bt : @runtime.BusinessTransactionScope,
) -> String {
  let none = @runtime.InteractionContext::new()
  kept_said(async fn() {
    match self {
      Dispatch => {
        let _ = bt.dispatch("PutLate", none)
        "dispatched"
      }
      FailingDispatch => {
        let _ = bt.dispatch("FailLate", none)
        "dispatched"
      }
      Savepoint => {
        bt.with_savepoint(_ => ())
        "opened"
      }
      Read => {
        let _ = bt.find_records("KeptBox")
        "read"
      }
      RerunPostCommit => {
        let _ = bt.rerun_post_commit("PutBox", none)
        "ran"
      }
      RerunSideEffects => {
        let _ = bt.rerun_create_mutation_side_effects("KeptBox", "x")
        "ran"
      }
    }
  })
}

///|
/// Goes on once `reached`, however long that takes. Where it never is, this fails after a
/// minute: no test here goes on without it.
#callsite(autofill(loc))
async fn kept_until(reached : () -> Bool, loc~ : SourceLoc) -> Unit {
  let never = @runtime.RuntimeError::Unsupported("never reached: \{loc}")
  @async.with_timeout(60000, error=never, async fn() {
    while !reached() {
      @async.sleep(1)
    }
  })
}

///|
/// Where a callback or a statement waits until the test lets it go on.
priv struct Hold {
  mut waiting : Bool
  mut go : Bool
  /// It was neither let go on nor cancelled in a minute: what became of the case says nothing.
  mut overdue : Bool
}

///|
fn Hold::new() -> Hold {
  { waiting: false, go: false, overdue: false, }
}

///|
async fn Hold::wait(self : Hold) -> Unit {
  self.waiting = true
  errdefer (if !@async.is_being_cancelled() { self.overdue = true })
  kept_until(() => self.go)
}

///|
/// Cancels `f` as `@async.with_timeout_opt` does, not after a time but once `when` has returned.
/// `None` where `f` was cancelled.
async fn[X] cancelled_after(when : async () -> Unit, f : async () -> X) -> X? {
  let mut result : X? = None
  @async.with_task_group(async fn(group) {
    group.spawn_bg(no_wait=true, async fn() {
      when()
      group.return_immediately()
    })
    result = Some(f())
  })
  result
}

///|
/// Uses the kept scope, once, at the site it is told of.
priv struct Keeper {
  site : KeptSite
  use_ : KeptUse
  mut scope : @runtime.BusinessTransactionScope?
  mut used : Bool
  mut got : String
  audited : Array[String]
  announced : Array[String]
  /// Where the slow actions wait
  hold : Hold
}

///|
fn Keeper::new(
  site : KeptSite,
  use_ : KeptUse,
  hold~ : Hold = Hold::new(),
) -> Keeper {
  {
    site,
    use_,
    scope: None,
    used: false,
    got: "",
    audited: [],
    announced: [],
    hold,
  }
}

///|
async fn Keeper::at(
  self : Keeper,
  site : KeptSite,
) -> Unit raise @runtime.RuntimeError {
  if site == self.site && !self.used && self.scope is Some(bt) {
    self.used = true
    self.got = self.use_.by(bt) catch {
      err =>
        raise @runtime.RuntimeError::ActionFailed(
          interaction="keeper",
          message=err.to_string(),
        )
    }
  }
}

///|
impl @runtime.RuntimeHook for Keeper with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl @runtime.RuntimeHook for Keeper with fn after_propagation_before_finalize(
  self,
  _ctx,
  _events,
) {
  self.at(PhaseOne)
  []
}

///|
impl @runtime.RuntimeHook for Keeper with fn before_commit(self, _tx, _events) {
  self.at(BeforeCommit)
}

///|
impl @runtime.RuntimeHook for Keeper with fn after_commit(self, _id, _events) {
  self.at(AfterCommit)
}

///|
impl @runtime.RuntimeHook for Keeper with fn on_async_scheduled(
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
fn kept_schema() -> @core.Schema raise @core.SchemaError {
  let interaction = fn(
    name : String,
    conditions : @core.Conditions?,
    visibility : @core.InteractionVisibility,
  ) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      conditions~,
      visibility~,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=None,
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "kept_scope",
      entities=[
        @core.Entity::new("KeptBox", properties=[@core.Property::string("name")]),
      ],
      interactions=[
        interaction(
          "PutBox",
          Some(
            @core.Conditions::single(
              @core.Condition::new("keeps", handler_name=Some("keeps")),
            ),
          ),
          Protected,
        ),
        interaction("PutLate", None, Public),
        interaction("FailLate", None, Public),
        interaction("PutSlow", None, Public),
        interaction("FailSlow", None, Public),
      ],
    ),
  ])
}

///|
/// A controller whose callbacks all go through `keeper`. `PutBox`, `PutLate` and `PutSlow`
/// write a row named after them; `FailLate` and `FailSlow` do and fail. The slow ones wait at
/// the `hold` of `keeper` before they write.
async fn kept_controller(
  driver : &@driver.DatabaseDriver,
  keeper : Keeper,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    kept_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  for name in ["PutBox", "PutLate", "FailLate", "PutSlow", "FailSlow"] {
    ctrl.register_action(name, async fn(write, _ctx) {
      if name.has_suffix("Slow") {
        keeper.hold.wait()
      }
      let _ = write.create_fact(
        "KeptBox",
        Map([("name", @driver.SqlValue::Text(name))]),
      )
      if name.has_prefix("Fail") {
        raise @runtime.RuntimeError::ActionFailed(
          interaction=name,
          message="failed",
        )
      }
      if name == "PutBox" {
        keeper.at(Action)
      }
    })
    ctrl.register_post_commit(name, fn(_ctx) {
      keeper.announced.push(name)
      None
    })
  }
  ctrl.register_condition("keeps", async fn(_ctx) {
    keeper.at(Condition)
    true
  })
  ctrl.register_after_dispatch("PutBox", async fn(_ctx) {
    keeper.at(AfterDispatch)
    Map([])
  })
  ctrl.register_transactional_audit_callback(async fn(audit) {
    keeper.audited.append(audit.interaction_names)
    keeper.at(Audit)
  })
  ctrl.register_hook(keeper)
  ctrl.setup()
  ctrl
}

///|
/// The rows, and the interactions with an event, with an audit, with a post-commit phase.
async fn kept_state(ctrl : @runtime.Controller, keeper : Keeper) -> String {
  let names = async fn(record : String, column : String) -> String {
    let found = ctrl
      .find_records(record)
      .map(r => {
        match r.get(column) {
          Some(@driver.SqlValue::Text(name)) => name
          _ => "?"
        }
      })
    found.sort()
    found.join(",")
  }
  "rows [\{names("KeptBox", "name")}] events [\{names(@core.interaction_event_entity_name, "interaction_name")}] audited [\{keeper.audited.join(",")}] announced [\{keeper.announced.join(",")}]"
}

///|
let kept_only_box : String = "rows [PutBox] events [PutBox] audited [PutBox] announced [PutBox]"

///|
let kept_nothing : String = "rows [] events [] audited [] announced []"

///|
fn kept_mode(mode : @runtime.BusinessTransactionOnDispatchError) -> String {
  match mode {
    Abort => "Abort"
    Continue => "Continue"
  }
}

///|
async fn on_both_dbs(
  name : String,
  f : async (&@driver.DatabaseDriver, String) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(db, "SQLite")
  db.close()
  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })
}

///|
/// Runs `PutBox` in a transaction whose scope `keeper` uses at its site.
async fn kept_run(
  driver : &@driver.DatabaseDriver,
  keeper : Keeper,
  mode : @runtime.BusinessTransactionOnDispatchError,
) -> String {
  let ctrl = kept_controller(driver, keeper)
  let ended = kept_said(async fn() {
    let done = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="kept",
        on_dispatch_error=mode,
      ),
      async fn(bt) {
        keeper.scope = Some(bt)
        let _ = bt.dispatch("PutBox", @runtime.InteractionContext::new())
      },
    )
    "committed [" +
    done.dispatch_results.map(r => r.interaction_name).join(",") +
    "]"
  })
  assert_true(keeper.used)
  keeper.got + "; " + ended + "; " + kept_state(ctrl, keeper)
}

///|
async test "kept scope: closed for an audit callback and after the commit" {
  for site in [KeptSite::Audit, AfterCommit] {
    for use_ in kept_uses {
      for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
        on_both_dbs("kept_closed", async fn(db, on) {
          let cell = [on, site.text(), use_.text(), kept_mode(mode)].join(", ")
          assert_eq(
            cell + ": " + kept_run(db, Keeper::new(site, use_), mode),
            cell + ": closed; committed [PutBox]; " + kept_only_box,
          )
        })
      }
    }
  }
}

///|
async test "kept scope: refused from inside a dispatch of the transaction" {
  for site in kept_sites_of_a_dispatch {
    for use_ in kept_uses {
      for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
        on_both_dbs("kept_inside", async fn(db, on) {
          let cell = [on, site.text(), use_.text(), kept_mode(mode)].join(", ")
          let got = match use_ {
            RerunPostCommit | RerunSideEffects => "not in a transaction"
            _ => "re-entered"
          }
          // The refused dispatch is a failed one: under `Abort` nothing commits
          let after = match (use_, mode) {
            (Dispatch | FailingDispatch, Abort) => "closed; " + kept_nothing
            _ => "committed [PutBox]; " + kept_only_box
          }
          assert_eq(
            cell + ": " + kept_run(db, Keeper::new(site, use_), mode),
            cell + ": " + got + "; " + after,
          )
        })
      }
    }
  }
}

///|
async test "kept scope: a dispatch that is rolled back takes nothing announced with it" {
  on_both_dbs("kept_rolled_back", async fn(db, on) {
    let keeper = Keeper::new(PhaseOne, Dispatch)
    let ctrl = kept_controller(db, keeper)
    // The dispatch fails after its hook has used the scope
    ctrl.register_after_dispatch("PutBox", _ => {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="PutBox",
        message="failed",
      )
    })
    let done = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="kept",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      ),
      async fn(bt) {
        keeper.scope = Some(bt)
        bt.dispatch("PutBox", @runtime.InteractionContext::new()).error is None
      },
    )
    assert_true(keeper.used)
    assert_false(done.value)
    assert_eq(done.dispatch_results.map(r => r.interaction_name), [])
    assert_eq(on + ": " + kept_state(ctrl, keeper), on + ": " + kept_nothing)
  })
}

///|
/// What a task that the body started, and did not wait for, does with the scope.
priv enum KeptTask {
  StartsLater
  Dispatching(String)
  InSavepoint
}

///|
fn KeptTask::text(self : KeptTask) -> String {
  match self {
    StartsLater => "a dispatch started after the return"
    Dispatching(name) => "a running dispatch of " + name
    InSavepoint => "a running savepoint"
  }
}

///|
async test "kept scope: a task the body left behind" {
  for
    task in [
      KeptTask::StartsLater,
      Dispatching("PutSlow"),
      Dispatching("FailSlow"),
      InSavepoint,
    ] {
    for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
      on_both_dbs("kept_task", async fn(db, on) {
        let hold = Hold::new()
        let keeper = Keeper::new(AfterCommit, Read, hold~)
        let ctrl = kept_controller(db, keeper)
        let task_ended = Ref(false)
        // The body has returned and the transaction is still open: the task goes on here, and
        // has ended before anything is committed
        ctrl.register_transactional_audit_callback(async fn(_ctx) {
          hold.go = true
          kept_until(() => task_ended.val) catch {
            err => raise @runtime.RuntimeError::Unsupported(err.to_string())
          }
        })
        let none = @runtime.InteractionContext::new()
        let task_got = Ref("")
        let ended = Ref("")
        @async.with_task_group(async fn(group) {
          ended.val = kept_said(async fn() {
            let _ = ctrl.run_in_business_transaction(
              @runtime.BusinessTransactionOptions::new(
                name="kept",
                on_dispatch_error=mode,
              ),
              async fn(bt) {
                let _ = bt.dispatch("PutBox", none)
                group.spawn_bg(async fn() {
                  defer {
                    task_ended.val = true
                  }
                  match task {
                    StartsLater => {
                      hold.wait()
                      task_got.val = KeptUse::Dispatch.by(bt)
                    }
                    Dispatching(name) =>
                      try {
                        let _ = bt.dispatch(name, none)
                      } catch {
                        _ => ()
                      }
                    InSavepoint =>
                      bt.with_savepoint(async fn(inner) {
                        hold.wait()
                        let _ = inner.dispatch("PutLate", none)
                      }) catch {
                        _ => ()
                      }
                  }
                })
                kept_until(() => hold.waiting)
              },
            )
            "committed"
          })
          // Where the transaction was refused, nothing has let the task go on yet
          hold.go = true
        })
        assert_eq((hold.waiting, hold.overdue), (true, false))
        let cell = [on, task.text(), kept_mode(mode)].join(", ")
        let (got, end, state) = match task {
          StartsLater => ("closed", "committed", kept_only_box)
          _ => ("", "closed", kept_nothing)
        }
        assert_eq(
          cell +
          ": " +
          [task_got.val, ended.val, kept_state(ctrl, keeper)].join("; "),
          cell + ": " + [got, end, state].join("; "),
        )
      })
    }
  }
}

///|
async test "kept scope: a dispatch refused for its options fails as any other" {
  on_both_dbs("kept_options", async fn(db, on) {
    let keeper = Keeper::new(AfterCommit, Read)
    let ctrl = kept_controller(db, keeper)
    let none = @runtime.InteractionContext::new()
    let got = Ref("")
    let ended = kept_said(async fn() {
      let _ = ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::new(name="kept"),
        async fn(bt) {
          let _ = bt.dispatch("PutBox", none)
          got.val = kept_said(async fn() {
            let _ = bt.dispatch("PutLate", none, max_retries=Some(-1))
            "dispatched"
          })
        },
      )
      "committed"
    })
    assert_eq(
      on + ": " + [got.val, ended, kept_state(ctrl, keeper)].join("; "),
      on + ": unsupported; closed; " + kept_nothing,
    )
    let continued = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="kept",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      ),
      async fn(bt) {
        bt.dispatch("PutLate", none, max_retries=Some(-1)).error
        is Some(@runtime.RuntimeError::Unsupported(_))
      },
    )
    assert_true(continued.value)
  })
}
