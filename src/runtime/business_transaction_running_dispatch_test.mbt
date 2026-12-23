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
/// waits and then fails with the value `Tells` was given in its error. Counts the attempts of
/// `Conflicts`.
async fn running_controller(
  driver : &@driver.DatabaseDriver,
  attempts : Ref[Int32],
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(running_schema(), driver)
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
    @async.sleep(80)
    raise @runtime.RuntimeError::ActionFailed(
      interaction="Leaks",
      message="leaked PLAIN-TOKEN",
    )
  })
  ctrl.setup()
  ctrl
}

///|
/// A task that finds nothing running between two attempts could otherwise write there, and
/// have that committed from the middle of the dispatch.
async test "running dispatch: its scope is refused while it waits for the next attempt" {
  let none = @runtime.InteractionContext::new()
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    for what in ["a dispatch", "a savepoint", "a read"] {
      for in_savepoint in [false, true] {
        on_both_dbs("running_backoff", async fn(db, on) {
          let attempts = Ref(0)
          let ctrl = running_controller(db, attempts)
          let got = Ref("")
          let ended = kept_said(async fn() {
            let done = ctrl.run_in_business_transaction(
              @runtime.BusinessTransactionOptions::new(
                name="running",
                on_dispatch_error=mode,
                retry_backoff_ms=[400],
              ),
              async fn(bt) {
                let both = async fn(scope : @runtime.BusinessTransactionScope) {
                  @async.with_task_group(fn(group) {
                    group.spawn_bg(async fn() {
                      let _ = scope.dispatch("Conflicts", none)
                    })
                    group.spawn_bg(async fn() {
                      while attempts.val == 0 {
                        @async.sleep(2)
                      }
                      // The rollback of the first attempt is over well before the second
                      @async.sleep(150)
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
                      got.val = got.val +
                        " at attempt " +
                        attempts.val.to_string()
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
          let refused = what == "a dispatch" && mode == Abort
          assert_eq(
            (
              on,
              what,
              in_savepoint,
              got.val,
              ended,
              ctrl.find_records("RunBox").length(),
            ),
            (
              on,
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
      let ctrl = running_controller(db, Ref(0))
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
                @async.sleep(20)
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
      })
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
      on_both_dbs("running_left_backoff", async fn(db, on) {
        let attempts = Ref(0)
        let ctrl = running_controller(db, attempts)
        let savepoint = Ref("kept")
        let ended = kept_said(async fn() {
          let _ = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(
              name="running",
              on_dispatch_error=mode,
              retry_backoff_ms=[200],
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
                  while attempts.val == 0 {
                    @async.sleep(2)
                  }
                  // The rollback of the first attempt is over
                  @async.sleep(80)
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
        assert_eq(
          (
            on,
            fails,
            savepoint.val,
            ended,
            ctrl.find_records("RunBox").length(),
          ),
          (on, fails, "taken back", "closed", 0),
        )
      })
    }
  }
}
