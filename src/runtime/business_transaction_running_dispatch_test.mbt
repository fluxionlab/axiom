///|
/// What holds while a dispatch of a business transaction has not ended, where nothing of it is
/// running (it waits for its next attempt), where its savepoint could not be rolled back, and
/// where the transaction has already failed.

///|
fn running_schema() -> @core.Schema raise @core.SchemaError {
  let interaction = fn(name : String, payload : @core.Payload?) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      payload~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "running_dispatch",
      entities=[
        @core.Entity::new("RunBox", properties=[@core.Property::string("name")]),
      ],
      interactions=[
        interaction("Conflicts", None),
        interaction("Puts", None),
        interaction("Leaks", None),
        interaction(
          "Tells",
          Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "token",
                @core.PayloadItemType::Scalar(@core.ScalarType::String),
                sensitivity=@core.FieldSensitivity::Secret,
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
/// `Conflicts` writes a row and meets a conflict the first time, `Puts` writes a row, `Leaks`
/// waits at `hold` and then fails with the value `Tells` was given in its error. Counts the
/// attempts of `Conflicts`.
async fn running_controller(
  driver : &@driver.DatabaseDriver,
  attempts : Ref[Int32],
  hold~ : Hold = Hold::new(),
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    running_schema(),
    driver,
    @kernel.Cap::mint(),
  )
  for name in ["Conflicts", "Puts"] {
    ctrl.register_action(name, async fn(write, _ctx) {
      let _ = write.create_fact(
        "RunBox",
        Map([("name", @driver.SqlValue::Text(name))]),
      )
      if name == "Conflicts" {
        attempts.val = attempts.val + 1
        if attempts.val == 1 {
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="once",
            ),
          )
        }
      }
    })
  }
  ctrl.register_action("Tells", (_write, _ctx) => ())
  ctrl.register_action("Leaks", async fn(_write, _ctx) {
    hold.wait()
    raise @runtime.RuntimeError::ActionFailed(
      interaction="Leaks",
      message="leaked PLAIN-TOKEN",
    )
  })
  ctrl.setup()
  ctrl
}

///|
/// Notes when a savepoint was last rolled back. A dispatch that is tried again begins its wait
/// after that.
priv struct RollbackClock {
  mut at : Int64?
}

///|
impl @runtime.RuntimeHook for RollbackClock with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackClock with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackClock with fn after_commit(
  _self,
  _id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RollbackClock with fn on_rollback(self, _tx_id) {
  self.at = Some(@async.now())
}

///|
impl @runtime.RuntimeHook for RollbackClock with fn on_async_scheduled(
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
async fn on_one_db(
  name : String,
  on_pg : Bool,
  f : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  if on_pg {
    @driver.with_isolated_pg_db(name, async fn(pg) { f(pg) })
  } else {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    f(db)
    db.close()
  }
}

///|
/// Whether a wait of `backoff` ms that began after the last rollback is certainly not over.
fn RollbackClock::still_waits(self : RollbackClock, backoff : Int32) -> Bool {
  self.at is Some(at) && @async.now() - at < backoff.to_int64() / 2L
}

///|
/// Runs `cell` with a wait before the next attempt that `cell` found long enough for what it
/// does in it. The wait goes by the clock and cannot be held; where the machine was too slow
/// `cell` returns `false`, has asserted nothing, and is run again with a longer one.
async fn in_the_backoff(cell : async (Int32) -> Bool) -> Unit {
  for backoff in [200, 1000, 5000, 25000] {
    if cell(backoff) {
      return
    }
  }
  fail("the dispatch was never found waiting for its next attempt")
}

///|
/// Runs `Conflicts` and, while it waits for its next attempt, does `what` on the same scope: what
/// that got, and how the transaction ended. `in_time` says whether it was done by then.
async fn used_in_the_backoff(
  ctrl : @runtime.Controller,
  mode : @runtime.BusinessTransactionOnDispatchError,
  what : String,
  in_savepoint : Bool,
  backoff : Int32,
  attempts : Ref[Int32],
  clock : RollbackClock,
  in_time : Ref[Bool],
) -> (String, String) {
  let none = @runtime.InteractionContext::new()
  let got = Ref("")
  let ended = kept_said(async fn() {
    let done = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="running",
        on_dispatch_error=mode,
        retry_backoff_ms=[backoff],
      ),
      async fn(bt) {
        let both = async fn(scope : @runtime.BusinessTransactionScope) {
          @async.with_task_group(fn(group) {
            group.spawn_bg(async fn() {
              let _ = scope.dispatch("Conflicts", none)
            })
            group.spawn_bg(async fn() {
              kept_until(() => clock.at is Some(_))
              got.val = kept_said(async fn() {
                match what {
                  "a dispatch" => {
                    let _ = scope.dispatch("Puts", none)
                  }
                  "a savepoint" => scope.with_savepoint(_ => ())
                  _ => {
                    let _ = scope.find_records("RunBox")
                  }
                }
                "went through"
              })
              got.val = got.val + " at attempt " + attempts.val.to_string()
              in_time.val = clock.still_waits(backoff)
            })
          })
        }
        if in_savepoint {
          bt.with_savepoint(both)
        } else {
          both(bt)
        }
      },
    )
    "committed " +
    done.dispatch_results
    .map(r => r.interaction_name + " after " + r.attempts.to_string())
    .join(",")
  })
  (got.val, ended)
}

///|
/// A task that finds nothing running between two attempts could otherwise write there, and
/// have that committed from the middle of the dispatch.
async test "running dispatch: its scope is refused while it waits for the next attempt" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    for what in ["a dispatch", "a savepoint", "a read"] {
      for in_savepoint in [false, true] {
        for on_pg in [false, true] {
          in_the_backoff(async fn(backoff) {
            let in_time = Ref(false)
            on_one_db("running_backoff", on_pg, async fn(db) {
              let attempts = Ref(0)
              let clock : RollbackClock = { at: None, }
              let ctrl = running_controller(db, attempts)
              ctrl.register_hook(clock)
              let (got, ended) = used_in_the_backoff(
                ctrl, mode, what, in_savepoint, backoff, attempts, clock, in_time,
              )
              if !in_time.val {
                return
              }
              let refused = what == "a dispatch" && mode == Abort
              assert_eq(
                (
                  on_pg,
                  what,
                  in_savepoint,
                  got,
                  ended,
                  ctrl.find_records("RunBox").length(),
                ),
                (
                  on_pg,
                  what,
                  in_savepoint,
                  "re-entered at attempt 1",
                  if refused {
                    "closed"
                  } else {
                    "committed Conflicts after 2"
                  },
                  if refused {
                    0
                  } else {
                    1
                  },
                ),
              )
            })
            in_time.val
          })
        }
      }
    }
  }
}

///|
/// What the first attempt wrote is still there: a second one would run on top of it.
async test "running dispatch: not tried again where its savepoint could not be rolled back" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    on_both_dbs("running_no_retry", async fn(db, on) {
      let attempts = Ref(0)
      let fault : SavepointFault = { armed: true, hit: false, }
      let faulty : SavepointFaultDriver = { inner: db, fault, }
      let ctrl = running_controller(faulty, attempts)
      let failed = Ref(false)
      let ended = kept_said(async fn() {
        let _ = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(
            name="running",
            on_dispatch_error=mode,
          ),
          async fn(bt) {
            failed.val = (bt.dispatch(
              "Conflicts",
              @runtime.InteractionContext::new(),
            ).error
            is Some(_)) catch {
              _ => true
            }
          },
        )
        "committed"
      })
      assert_true(fault.hit)
      assert_eq((on, attempts.val, failed.val, ended), (on, 1, true, "closed"))
      assert_eq(ctrl.find_records("RunBox").length(), 0)
    })
  }
}

///|
/// The transaction has failed and has let go of what it knew, all but the secret values: the
/// dispatch that is still running has them to keep out of its own error.
async test "running dispatch: left behind, it keeps the known secret values out of its error" {
  for left_by in ["the body", "a body that fails", "a savepoint"] {
    on_both_dbs("running_secrets", async fn(db, on) {
      let hold = Hold::new()
      let ctrl = running_controller(db, Ref(0), hold~)
      let got = Ref("")
      let ended = Ref("")
      @async.with_task_group(async fn(group) {
        ended.val = try {
          let _ = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(name="running"),
            async fn(bt) {
              let _ = bt.dispatch(
                "Tells",
                @runtime.InteractionContext::new(
                  payload=Map([("token", @driver.SqlValue::Text("PLAIN-TOKEN"))]),
                ),
              )
              let leave = async fn(scope : @runtime.BusinessTransactionScope) {
                group.spawn_bg(async fn() {
                  got.val = kept_said(async fn() {
                    let _ = scope.dispatch(
                      "Leaks",
                      @runtime.InteractionContext::new(),
                    )
                    "dispatched"
                  })
                })
                kept_until(() => hold.waiting)
              }
              match left_by {
                "a savepoint" => bt.with_savepoint(leave)
                _ => leave(bt)
              }
              if left_by == "a body that fails" {
                fail("the body fails")
              }
            },
          )
          "committed"
        } catch {
          _ => "refused"
        }
        // The transaction has let go, and only now does the dispatch fail
        hold.go = true
      })
      assert_eq((hold.waiting, hold.overdue), (true, false))
      assert_eq(
        (on, left_by, ended.val, got.val),
        (on, left_by, "refused", "leaked [REDACTED]"),
      )
    })
  }
}

///|
/// Its next attempt would begin after the savepoint has ended, in what is around it.
async test "running dispatch: left behind by a savepoint while it waits for the next attempt" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    for fails in [false, true] {
      for on_pg in [false, true] {
        in_the_backoff(async fn(backoff) {
          let in_time = Ref(false)
          on_one_db("running_left_backoff", on_pg, async fn(db) {
            let clock : RollbackClock = { at: None, }
            let ctrl = running_controller(db, Ref(0))
            ctrl.register_hook(clock)
            let savepoint = Ref("kept")
            let ended = kept_said(async fn() {
              let _ = ctrl.run_in_business_transaction(
                @runtime.BusinessTransactionOptions::new(
                  name="running",
                  on_dispatch_error=mode,
                  retry_backoff_ms=[backoff],
                ),
                async fn(bt) {
                  @async.with_task_group(async fn(group) {
                    bt.with_savepoint(async fn(sp) {
                      group.spawn_bg(allow_failure=true, async fn() {
                        let _ = sp.dispatch(
                          "Conflicts",
                          @runtime.InteractionContext::new(),
                        )
                      })
                      kept_until(() => clock.at is Some(_))
                      in_time.val = clock.still_waits(backoff)
                      if fails {
                        fail("the callback fails")
                      }
                    }) catch {
                      _ => savepoint.val = "taken back"
                    }
                  })
                },
              )
              "committed"
            })
            if in_time.val {
              assert_eq(
                (
                  on_pg,
                  fails,
                  savepoint.val,
                  ended,
                  ctrl.find_records("RunBox").length(),
                ),
                (on_pg, fails, "taken back", "closed", 0),
              )
            }
          })
          in_time.val
        })
      }
    }
  }
}

///|
/// The same where the callback neither returns nor fails: it is cancelled while the dispatch waits.
async test "running dispatch: left behind by a cancelled savepoint while it waits for the next attempt" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    for on_pg in [false, true] {
      in_the_backoff(async fn(backoff) {
        let in_time = Ref(false)
        on_one_db("running_left_cancelled", on_pg, async fn(db) {
          let clock : RollbackClock = { at: None, }
          let ctrl = running_controller(db, Ref(0))
          ctrl.register_hook(clock)
          let savepoint = Ref("kept")
          let ended = kept_said(async fn() {
            let _ = ctrl.run_in_business_transaction(
              @runtime.BusinessTransactionOptions::new(
                name="running",
                on_dispatch_error=mode,
                retry_backoff_ms=[backoff],
              ),
              async fn(bt) {
                @async.with_task_group(async fn(group) {
                  // When the wait began. What takes the savepoint back may move `clock`
                  let began : RollbackClock = { at: None, }
                  let done = cancelled_after(
                    () => kept_until(() => began.at is Some(_)),
                    async fn() {
                      bt.with_savepoint(async fn(sp) {
                        group.spawn_bg(allow_failure=true, async fn() {
                          let _ = sp.dispatch(
                            "Conflicts",
                            @runtime.InteractionContext::new(),
                          )
                        })
                        kept_until(() => clock.at is Some(_))
                        began.at = clock.at
                        kept_until(() => false)
                      })
                    },
                  )
                  if done is None {
                    savepoint.val = "cancelled"
                  }
                  in_time.val = began.still_waits(backoff)
                })
              },
            )
            "committed"
          })
          if in_time.val {
            assert_eq(
              (
                on_pg,
                savepoint.val,
                ended,
                ctrl.find_records("RunBox").length(),
              ),
              (on_pg, "cancelled", "closed", 0),
            )
          }
        })
        in_time.val
      })
    }
  }
}
