///|
/// A dispatch or a savepoint of a business transaction that is cancelled (`@async.with_timeout`
/// around it) is rolled back as one that fails: `catch` does not see a cancellation, so the
/// rollback may not depend on it. Where the rollback of the savepoint does not succeed, the
/// transaction cannot commit.

///|
/// Fails the next `ROLLBACK TO SAVEPOINT`, once, when told to.
priv struct SavepointFault {
  mut armed : Bool
  mut hit : Bool
}

///|
priv struct SavepointFaultTx {
  inner : &@driver.TransactionConn
  fault : SavepointFault
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SavepointFaultTx with fn rollback_to_savepoint(
  self,
  name,
) {
  if self.fault.armed {
    self.fault.armed = false
    self.fault.hit = true
    raise @driver.DriverError::QueryFailed(sqlstate=None, message="not now")
  }
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SavepointFaultDriver {
  inner : &@driver.DatabaseDriver
  fault : SavepointFault
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : SavepointFaultTx = {
    inner: self.inner.begin_transaction(isolation),
    fault: self.fault,
  }
  tx
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SavepointFaultDriver with fn close(self) {
  self.inner.close()
}

///|
/// `Put*` writes a row and `List*` reads; the slow ones then wait at a `Hold`, which only a
/// cancellation ends, the failing ones then fail.
fn cancelled_schema() -> @core.Schema raise @core.SchemaError {
  let put = fn(name : String) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
    )
  }
  let list = fn(name : String) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("CancelBox")),
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(name, handler_name=Some(name)),
        ),
      ),
      visibility=@core.InteractionVisibility::Protected,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cancelled_mod",
      entities=[
        @core.Entity::new("CancelBox", properties=[
          @core.Property::string("name"),
        ]),
      ],
      interactions=[
        put("PutBefore"),
        put("PutSlow"),
        put("PutFailing"),
        put("PutLocked"),
        put("PutAfter"),
        list("ListSlow"),
        list("ListFailing"),
      ],
    ),
  ])
}

///|
async fn cancelled_controller(
  driver : &@driver.DatabaseDriver,
  announced : Array[String],
  hold~ : Hold = Hold::new(),
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    cancelled_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  let then = async fn(name : String) {
    if name.has_suffix("Slow") {
      hold.wait()
    }
    if name.has_suffix("Failing") {
      raise @runtime.RuntimeError::ActionFailed(
        interaction=name,
        message="failed",
      )
    }
  }
  for name in ["PutBefore", "PutSlow", "PutFailing", "PutLocked", "PutAfter"] {
    ctrl.register_action(name, async fn(write, _ctx) {
      let _ = write.create_fact(
        "CancelBox",
        Map([("name", @driver.SqlValue::Text(name))]),
      )
      if name == "PutLocked" {
        // Waits for the lock the test holds on this row
        let _ = write.update_fact(
          "CancelBox",
          @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Seed")),
          Map([("name", @driver.SqlValue::Text("Seed"))]),
        )
      }
      then(name)
    })
    ctrl.register_post_commit(name, fn(_ctx) {
      announced.push(name)
      None
    })
  }
  for name in ["ListSlow", "ListFailing"] {
    ctrl.register_condition(name, async fn(_ctx) {
      then(name)
      true
    })
  }
  ctrl.setup()
  ctrl
}

///|
/// What is cancelled, or fails, in the body of the transaction.
priv enum CancelledStep {
  Dispatch(String)
  /// A savepoint around a dispatch that succeeds, and then this one
  Savepoint(String)
}

///|
fn CancelledStep::text(self : CancelledStep) -> String {
  match self {
    Dispatch(name) => name
    Savepoint(name) => "a savepoint with " + name
  }
}

///|
/// Whether the step waits at the `Hold`, and is cancelled there.
fn CancelledStep::is_slow(self : CancelledStep) -> Bool {
  match self {
    Dispatch(name) | Savepoint(name) => name.has_suffix("Slow")
  }
}

///|
/// Runs `step` in the scope, cancels it once it waits at `hold`, and catches what it raises.
async fn CancelledStep::run(
  self : CancelledStep,
  bt : @runtime.BusinessTransactionScope,
  hold : Hold,
) -> Unit {
  let none = @runtime.InteractionContext::new()
  let _ = cancelled_after(() => kept_until(() => hold.waiting), async fn() {
    match self {
      Dispatch(name) => {
        let _ = bt.dispatch(name, none)
      }
      Savepoint(name) =>
        bt.with_savepoint(async fn(inner) {
          let _ = inner.dispatch("PutAfter", none)
          if inner.dispatch(name, none).error is Some(err) {
            raise err
          }
        })
    }
  }) catch {
    _ => None
  }
}

///|
/// How the transaction `PutBefore`, `step`, `PutAfter` ended, and what it left: the rows, the
/// interactions with an event, those announced after the commit.
async fn cancelled_run(
  driver : &@driver.DatabaseDriver,
  step : CancelledStep,
  mode : @runtime.BusinessTransactionOnDispatchError,
  go_on~ : Bool = true,
) -> String {
  let announced : Array[String] = []
  let hold = Hold::new()
  let ctrl = cancelled_controller(driver, announced, hold~)
  let none = @runtime.InteractionContext::new()
  let ended = try {
    let done = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="cancelled",
        on_dispatch_error=mode,
      ),
      async fn(bt) {
        let _ = bt.dispatch("PutBefore", none)
        step.run(bt, hold)
        if go_on {
          let _ = bt.dispatch("PutAfter", none)
        }
      },
    )
    "committed [" +
    done.dispatch_results.map(r => r.interaction_name).join(",") +
    "]"
  } catch {
    @runtime.RuntimeError::BusinessTransactionBoundary(
      code=@runtime.BusinessTransactionBoundaryCode::Aborted,
      ..
    ) => "refused"
    err => raise err
  }
  // It was cancelled where it waits, and nowhere before
  assert_eq((hold.waiting, hold.overdue), (step.is_slow(), false))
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
  "\{ended}; rows [\{names("CancelBox", "name")}] events [\{names(@core.interaction_event_entity_name, "interaction_name")}] announced [\{announced.join(",")}]"
}

///|
async fn cancelled_on_both(
  name : String,
  f : async (&@driver.DatabaseDriver, String) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(db, "SQLite")
  db.close()
  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })
}

///|
let cancelled_kept : String = "committed [PutBefore,PutAfter]; rows [PutAfter,PutBefore] events [PutAfter,PutBefore] announced [PutBefore,PutAfter]"

///|
let cancelled_refused : String = "refused; rows [] events [] announced []"

///|
async test "cancelled in a business transaction: rolled back under Continue, and the transaction goes on" {
  for
    step in [
      CancelledStep::Dispatch("PutSlow"),
      Dispatch("ListSlow"),
      Savepoint("PutSlow"),
      Savepoint("ListSlow"),
    ] {
    cancelled_on_both("cancel_continue", async fn(db, on) {
      assert_eq(
        [on, step.text(), cancelled_run(db, step, Continue)].join(": "),
        [on, step.text(), cancelled_kept].join(": "),
      )
    })
  }
}

///|
async test "cancelled in a business transaction: a dispatch under Abort leaves nothing to commit" {
  for
    step in [
      CancelledStep::Dispatch("PutSlow"),
      Dispatch("ListSlow"),
      Savepoint("PutSlow"),
      Savepoint("ListSlow"),
    ] {
    cancelled_on_both("cancel_abort", async fn(db, on) {
      assert_eq(
        [on, step.text(), cancelled_run(db, step, Abort, go_on=false)].join(
          ": ",
        ),
        [on, step.text(), cancelled_refused].join(": "),
      )
    })
  }
}

///|
async test "cancelled in a business transaction: a savepoint that cannot be rolled back" {
  // The failing ones reach the same rollback without a cancellation
  for
    step in [
      CancelledStep::Dispatch("PutSlow"),
      Dispatch("PutFailing"),
      Dispatch("ListSlow"),
      Dispatch("ListFailing"),
    ] {
    cancelled_on_both("cancel_no_rollback", async fn(db, on) {
      let fault : SavepointFault = { armed: true, hit: false, }
      let faulty : SavepointFaultDriver = { inner: db, fault, }
      let got = cancelled_run(faulty, step, Continue, go_on=false)
      assert_true(fault.hit)
      assert_eq(
        [on, step.text(), got].join(": "),
        [on, step.text(), cancelled_refused].join(": "),
      )
    })
  }
}

///|
async test "cancelled in a business transaction: with_savepoint cannot roll back" {
  let raising = async fn(
    slow : Bool,
    bt : @runtime.BusinessTransactionScope,
    hold : Hold,
  ) {
    let none = @runtime.InteractionContext::new()
    let _ : Unit? = cancelled_after(() => kept_until(() => hold.waiting), async fn() {
      bt.with_savepoint(async fn(inner) {
        let _ = inner.dispatch("PutAfter", none)
        if slow {
          hold.wait()
        }
        fail("the body of the savepoint fails")
      })
    }) catch {
      _ => None
    }
  }
  for slow in [false, true] {
    cancelled_on_both("cancel_user_savepoint", async fn(db, on) {
      let fault : SavepointFault = { armed: true, hit: false, }
      let faulty : SavepointFaultDriver = { inner: db, fault, }
      let ctrl = cancelled_controller(faulty, [])
      let hold = Hold::new()
      let refused = try {
        let _ = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(
            name="cancelled",
            on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
          ),
          async fn(bt) { raising(slow, bt, hold) },
        )
        false
      } catch {
        @runtime.RuntimeError::BusinessTransactionBoundary(
          code=@runtime.BusinessTransactionBoundaryCode::Aborted,
          ..
        ) => true
        err => raise err
      }
      assert_true(fault.hit)
      assert_eq((hold.waiting, hold.overdue), (slow, false))
      assert_eq((on, slow, refused), (on, slow, true))
      assert_eq(ctrl.find_records("CancelBox").length(), 0)
    })
  }
}

///|
/// Whether a cancellation that comes while a statement is on the wire ends the dispatch. On js
/// the wait for PostgreSQL cannot be cancelled.
#cfg(target="native")
let cancelled_on_the_wire : Bool = true

///|
#cfg(target="js")
let cancelled_on_the_wire : Bool = false

///|
/// Goes on once a session of the database of `pg` waits for a lock another one holds.
async fn pg_until_a_lock_is_waited_for(pg : @driver.PostgresDriver) -> Unit {
  let never = @runtime.RuntimeError::Unsupported("no session waits for a lock")
  @async.with_timeout(60000, error=never, async fn() {
    while (pg : &@driver.DatabaseDriver)
          .query(
            "SELECT pid FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
            [],
          )
          .is_empty() {
      @async.sleep(5)
    }
  })
}

///|
/// On native the dispatch is cancelled, and that takes the connection with it: nothing can
/// commit, under `Continue` either. On js the dispatch goes on once the lock is free and its
/// result is returned, as by `@async.with_timeout`; what the caller is told and what is committed
/// agree. The lock is let go of only after the cancellation.
async test "cancelled in a business transaction: while a statement waits for a lock (PostgreSQL)" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    @driver.with_isolated_pg_db("cancel_on_the_wire", async fn(pg) {
      let ctrl = cancelled_controller(pg, [])
      let tw = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = tw.create_fact(
        "CancelBox",
        Map([("name", @driver.SqlValue::Text("Seed"))]),
      )
      let none = @runtime.InteractionContext::new()
      @async.with_task_group(async fn(group) {
        let lock = Hold::new()
        group.spawn_bg(async fn() {
          @driver.with_transaction(@kernel.Cap::mint(), pg, async fn(tx) {
            let _ = tx.query("SELECT * FROM \"CancelBox\" FOR UPDATE", [])
            lock.wait()
          })
        })
        kept_until(() => lock.waiting)
        let told = Ref("")
        let ended = try {
          let done = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(
              name="cancelled",
              on_dispatch_error=mode,
            ),
            async fn(bt) {
              let _ = bt.dispatch("PutBefore", none)
              let at_the_lock = async fn() {
                pg_until_a_lock_is_waited_for(pg)
                lock.go = true
              }
              told.val = match
                cancelled_after(at_the_lock, async fn() {
                  bt.dispatch("PutLocked", none)
                }) {
                None => "cancelled"
                Some({ error: None, .. }) => "done"
                Some(_) => "failed"
              }
            },
          )
          "committed [" +
          done.dispatch_results.map(r => r.interaction_name).join(",") +
          "]"
        } catch {
          @runtime.RuntimeError::BusinessTransactionBoundary(
            code=@runtime.BusinessTransactionBoundaryCode::Aborted,
            ..
          ) => "refused"
          err => raise err
        }
        let rows = ctrl
          .find_records("CancelBox")
          .map(r => {
            match r.get("name") {
              Some(@driver.SqlValue::Text(name)) => name
              _ => "?"
            }
          })
        rows.sort()
        assert_eq(
          [told.val, ended, rows.join(",")],
          if cancelled_on_the_wire {
            ["cancelled", "refused", "Seed"]
          } else {
            [
              "done", "committed [PutBefore,PutLocked]", "Seed,PutBefore,PutLocked",
            ]
          },
        )
      })
      // The connection of the cancelled transaction does not come back unusable
      let _ = ctrl.dispatch("PutAfter", none)
    })
  }
}
