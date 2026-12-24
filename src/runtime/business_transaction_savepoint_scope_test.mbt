///|
/// The callback of `with_savepoint` is lent a scope of its own. While it runs, the scope the
/// savepoint was opened on is refused to everybody: what another task wrote there would be
/// taken back with the savepoint, though that task was told it had succeeded. Once it has ended,
/// however it did, the scope it was given is refused. What cannot be kept is refused, or the
/// transaction cannot commit.
///
/// The schema, the controller and `kept_said` are those of
/// `business_transaction_scope_kept_test.mbt`: `PutBox`, `PutLate` and `PutSlow` write a row
/// named after them, the `Fail` ones do and then fail, the slow ones wait at a `Hold` before
/// they write.

///|
/// How the callback of a savepoint ends.
#derive(Eq)
priv enum SpEnd {
  Returns
  Fails
  Cancelled
}

///|
let sp_ends : Array[SpEnd] = [Returns, Fails, Cancelled]

///|
let sp_modes : Array[@runtime.BusinessTransactionOnDispatchError] = [
  Abort,
  Continue,
]

///|
fn SpEnd::text(self : SpEnd) -> String {
  match self {
    Returns => "returns"
    Fails => "fails"
    Cancelled => "is cancelled"
  }
}

///|
async fn sp_until(flag : Ref[Bool]) -> Unit {
  kept_until(() => flag.val)
}

///|
/// A savepoint on `bt` whose callback runs `body` and then ends as told. What it raises is
/// caught: "kept" where the savepoint succeeded, "taken back" where it did not.
async fn sp_savepoint(
  bt : @runtime.BusinessTransactionScope,
  end : SpEnd,
  body : async (@runtime.BusinessTransactionScope) -> Unit,
) -> String {
  let got = Ref("taken back")
  @async.with_task_group(async fn(group) {
    let ready = Ref(false)
    let task = group.spawn(allow_failure=true, async fn() {
      defer {
        ready.val = true
      }
      bt.with_savepoint(async fn(sp) {
        body(sp)
        match end {
          Returns => ()
          Fails => fail("the callback fails")
          Cancelled => {
            ready.val = true
            @async.sleep(60000)
          }
        }
      })
      got.val = "kept"
    })
    sp_until(ready)
    if end == Cancelled {
      task.cancel()
    }
  })
  got.val
}

///|
/// What is done with a scope that may be refused.
priv enum SpUse {
  Dispatch
  Savepoint
  Read
}

///|
let sp_uses : Array[SpUse] = [Dispatch, Savepoint, Read]

///|
fn SpUse::text(self : SpUse) -> String {
  match self {
    Dispatch => "a dispatch"
    Savepoint => "a savepoint with a dispatch"
    Read => "a read"
  }
}

///|
/// Under `Continue` a dispatch that fails returns its error; one that is refused raises.
async fn SpUse::by(
  self : SpUse,
  bt : @runtime.BusinessTransactionScope,
) -> String {
  kept_said(async fn() {
    match self {
      Dispatch => sp_put(bt, "PutLate")
      Savepoint => bt.with_savepoint(async fn(sp) { sp_put(sp, "PutLate") })
      Read => {
        let _ = bt.find_records("KeptBox")
      }
    }
    "ok"
  })
}

///|
async fn sp_put(bt : @runtime.BusinessTransactionScope, name : String) -> Unit {
  if bt.dispatch(name, @runtime.InteractionContext::new()).error is Some(err) {
    raise err
  }
}

///|
/// Runs `body` in a transaction of a new controller on `driver`: how it ended, and what it left.
async fn sp_run(
  driver : &@driver.DatabaseDriver,
  mode : @runtime.BusinessTransactionOnDispatchError,
  body : async (@runtime.BusinessTransactionScope) -> Unit,
  hold~ : Hold = Hold::new(),
) -> String {
  let keeper = Keeper::new(AfterCommit, Read, hold~)
  let ctrl = kept_controller(driver, keeper)
  let ended = kept_said(async fn() {
    let done = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="savepoints",
        on_dispatch_error=mode,
      ),
      body,
    )
    "committed [" +
    done.dispatch_results.map(r => r.interaction_name).join(",") +
    "]"
  })
  ended + "; " + kept_state(ctrl, keeper)
}

///|
/// How a transaction ended that committed the dispatches `names`, in their order.
fn sp_committed(names : Array[String]) -> String {
  let sorted = names.copy()
  sorted.sort()
  let rows = sorted.join(",")
  let told = names.join(",")
  "committed [\{told}]; rows [\{rows}] events [\{rows}] audited [\{told}] announced [\{told}]"
}

///|
let sp_refused : String = "closed; " + kept_nothing

///|
/// The cells that are not as expected, so that a failure shows all of them.
priv struct SpCells {
  wrong : Array[String]
}

///|
fn SpCells::check(
  self : SpCells,
  cell : Array[String],
  got : String,
  want : String,
) -> Unit {
  if got != want {
    self.wrong.push(cell.join(", ") + ": " + got + " (want " + want + ")")
  }
}

///|
fn SpCells::none_wrong(self : SpCells) -> Unit raise {
  assert_eq(self.wrong.join("\n"), "")
}

///|
async test "savepoint scope: another task uses the scope a savepoint is open on" {
  let cells : SpCells = { wrong: [], }
  for mode in sp_modes {
    for use_ in sp_uses {
      for end in sp_ends {
        on_both_dbs("sp_beside", async fn(db, on) {
          let beside = Ref("")
          let savepoint = Ref("")
          let after = sp_run(db, mode, async fn(bt) {
            let opened = Ref(false)
            let used = Ref(false)
            @async.with_task_group(fn(group) {
              group.spawn_bg(async fn() {
                savepoint.val = sp_savepoint(bt, end, async fn(sp) {
                  sp_put(sp, "PutBox")
                  opened.val = true
                  sp_until(used)
                })
              })
              group.spawn_bg(async fn() {
                sp_until(opened)
                beside.val = use_.by(bt)
                used.val = true
              })
            })
            // The savepoint has ended: its scope is free again
            sp_put(bt, "PutLate")
          })
          let want = match (use_, mode) {
            // A dispatch that did not succeed: under `Abort` nothing commits
            (Dispatch, Abort) => sp_refused
            _ =>
              sp_committed(
                if end == Returns {
                  ["PutBox", "PutLate"]
                } else {
                  ["PutLate"]
                },
              )
          }
          cells.check(
            [on, kept_mode(mode), use_.text(), "the savepoint " + end.text()],
            [beside.val, savepoint.val, after].join("; "),
            [
              "re-entered",
              if end == Returns {
                "kept"
              } else {
                "taken back"
              },
              want,
            ].join("; "),
          )
        })
      }
    }
  }
  cells.none_wrong()
}

///|
async test "savepoint scope: two tasks, each with a savepoint, the later one fails first" {
  let cells : SpCells = { wrong: [], }
  for mode in sp_modes {
    for end in [SpEnd::Fails, Cancelled] {
      on_both_dbs("sp_two", async fn(db, on) {
        let earlier = Ref("")
        let later = Ref("")
        let after = sp_run(db, mode, async fn(bt) {
          let first_open = Ref(false)
          let second_open = Ref(false)
          let written = Ref(false)
          let second_ended = Ref(false)
          @async.with_task_group(fn(group) {
            group.spawn_bg(async fn() {
              earlier.val = sp_savepoint(bt, Returns, async fn(sp) {
                first_open.val = true
                sp_until(second_open)
                sp_put(sp, "PutBox")
                written.val = true
                sp_until(second_ended)
              })
            })
            group.spawn_bg(async fn() {
              sp_until(first_open)
              later.val = kept_said(async fn() {
                let _ : Unit = bt.with_savepoint(async fn(_sp) {
                  second_open.val = true
                  sp_until(written)
                  match end {
                    Cancelled =>
                      @async.with_timeout(20, () => @async.sleep(60000))
                    _ => fail("the callback fails")
                  }
                })
                "kept"
              }) catch {
                _ => "taken back"
              }
              second_open.val = true
              second_ended.val = true
            })
          })
        })
        cells.check(
          [on, kept_mode(mode), "the later one " + end.text()],
          [earlier.val, later.val, after].join("; "),
          ["kept", "re-entered", sp_committed(["PutBox"])].join("; "),
        )
      })
    }
  }
  cells.none_wrong()
}

///|
async test "savepoint scope: closed once its savepoint has ended" {
  let cells : SpCells = { wrong: [], }
  for mode in sp_modes {
    for use_ in sp_uses {
      for end in sp_ends {
        for nested in [false, true] {
          on_both_dbs("sp_kept", async fn(db, on) {
            let got = Ref("")
            let after = sp_run(db, mode, async fn(bt) {
              let kept : Ref[@runtime.BusinessTransactionScope?] = Ref(None)
              let on_scope = async fn(
                scope : @runtime.BusinessTransactionScope,
              ) {
                let _ = sp_savepoint(scope, end, fn(sp) { kept.val = Some(sp) })
                let sp = kept.val.unwrap()
                got.val = use_.by(sp) +
                  (if sp.is_active() { ", active" } else { ", not active" })
                // What it was opened on still works
                if !(use_ is Dispatch && mode == Abort) {
                  sp_put(scope, "PutBox")
                }
              }
              if nested {
                bt.with_savepoint(on_scope)
              } else {
                on_scope(bt)
              }
            })
            cells.check(
              [
                on,
                kept_mode(mode),
                use_.text(),
                "the savepoint " + end.text(),
                if nested {
                  "nested"
                } else {
                  "not nested"
                },
              ],
              got.val + "; " + after,
              "closed, not active; " +
              (if use_ is Dispatch && mode == Abort {
                sp_refused
              } else {
                sp_committed(["PutBox"])
              }),
            )
          })
        }
      }
    }
  }
  cells.none_wrong()
}

///|
/// While the innermost of three scopes is open, the two around it are refused. As each
/// savepoint ends, the one around it, and only that one, can be used again.
async test "savepoint scope: nested, every scope around the innermost is refused" {
  let cells : SpCells = { wrong: [], }
  for use_ in sp_uses {
    for inner_end in sp_ends {
      for outer_end in sp_ends {
        on_both_dbs("sp_nested", async fn(db, on) {
          let got : Array[String] = []
          let after = sp_run(db, Continue, async fn(bt) {
            sp_put(bt, "PutLate")
            let _ = sp_savepoint(bt, outer_end, async fn(one) {
              sp_put(one, "PutBox")
              let _ = sp_savepoint(one, inner_end, async fn(two) {
                got.push("bt " + use_.by(bt))
                got.push("one " + use_.by(one))
                got.push("two " + SpUse::Read.by(two))
                sp_put(two, "PutLate")
              })
              got.push("bt " + use_.by(bt))
              got.push("one " + SpUse::Read.by(one))
            })
            got.push("bt " + SpUse::Read.by(bt))
          })
          let kept = ["PutLate"]
          if outer_end == Returns {
            kept.push("PutBox")
            if inner_end == Returns {
              kept.push("PutLate")
            }
          }
          cells.check(
            [
              on,
              use_.text(),
              "the inner one " + inner_end.text(),
              "the outer one " + outer_end.text(),
            ],
            got.join(", ") + "; " + after,
            "bt re-entered, one re-entered, two ok, bt re-entered, one ok, bt ok; " +
            sp_committed(kept),
          )
        })
      }
    }
  }
  cells.none_wrong()
}

///|
/// Every method that goes to the database, on a scope around an open savepoint and on the scope
/// of one that has ended.
async test "savepoint scope: every method is refused" {
  let every : Array[(String, async (@runtime.BusinessTransactionScope) -> Unit)] = [
    ("find_records", async fn(bt) { let _ = bt.find_records("KeptBox") }),
    ("find_one", async fn(bt) { let _ = bt.find_one("KeptBox", All) }),
    ("lock_records", async fn(bt) { let _ = bt.lock_records([]) }),
    ("find_relations", async fn(bt) { let _ = bt.find_relations("none") }),
    ("get_global_value", async fn(bt) { let _ = bt.get_global_value("none") }),
    ("count", async fn(bt) { let _ = bt.count("KeptBox") }),
    (
      "aggregate",
      async fn(bt) {
        let _ = bt.aggregate(
          "KeptBox",
          @storage.AggregateRequest::new(metrics=[
            @storage.AggregateMetric::count_all(),
          ]),
        )
      },
    ),
    (
      "find_page",
      async fn(bt) {
        let _ = bt.find_page(
          "KeptBox",
          page=@storage.PageRequest::Offset(limit=1, offset=0),
        )
      },
    ),
    ("hydrate_lookups", async fn(bt) { let _ = bt.hydrate_lookups([], []) }),
    ("with_savepoint", async fn(bt) { bt.with_savepoint(_ => ()) }),
    ("dispatch", async fn(bt) { sp_put(bt, "PutLate") }),
    (
      "dispatch_internal",
      async fn(bt) {
        let _ = bt.dispatch_internal(
          "PutLate",
          @runtime.InteractionContext::new(),
        )
      },
    ),
  ]
  let cells : SpCells = { wrong: [], }
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let after = sp_run(db, Continue, async fn(bt) {
    let kept : Ref[@runtime.BusinessTransactionScope?] = Ref(None)
    let on_each = async fn(
      scope : @runtime.BusinessTransactionScope,
      where_ : String,
      want : String,
    ) {
      for method_ in every {
        let (name, call) = method_
        let got = kept_said(async fn() {
          call(scope)
          "ok"
        }) catch {
          _ => "another error"
        }
        cells.check([where_, name], got, want)
      }
    }
    bt.with_savepoint(async fn(sp) {
      kept.val = Some(sp)
      on_each(bt, "around", "re-entered")
    })
    on_each(kept.val.unwrap(), "ended", "closed")
  })
  db.close()
  cells.check(["after"], after, sp_committed([]))
  cells.none_wrong()
}

///|
/// The callback has started a task it does not wait for. What that task is doing when the
/// savepoint ends is in it or not depending on the moment, so the transaction cannot commit.
async test "savepoint scope: a task its callback left behind" {
  let cells : SpCells = { wrong: [], }
  for mode in sp_modes {
    for what in ["PutSlow", "FailSlow", "a savepoint"] {
      for end in sp_ends {
        on_both_dbs("sp_left", async fn(db, on) {
          let savepoint = Ref("")
          let hold = Hold::new()
          let after = sp_run(db, mode, hold~, async fn(bt) {
            @async.with_task_group(async fn(group) {
              savepoint.val = sp_savepoint(bt, end, async fn(sp) {
                group.spawn_bg(allow_failure=true, async fn() {
                  if what == "a savepoint" {
                    sp.with_savepoint(async fn(_inner) { hold.wait() })
                  } else {
                    sp_put(sp, what)
                  }
                })
                kept_until(() => hold.waiting)
              })
              // The savepoint has ended, and only now does the task go on
              hold.go = true
            })
          })
          // The task was at its place when the savepoint ended
          assert_eq((hold.waiting, hold.overdue), (true, false))
          cells.check(
            [on, kept_mode(mode), what, "the savepoint " + end.text()],
            savepoint.val + "; " + after,
            "taken back; " + sp_refused,
          )
        })
      }
    }
  }
  cells.none_wrong()
}

///|
/// The transaction is one: what ends it in the innermost scope ends it in every other.
async test "savepoint scope: a transaction that cannot commit is so in every scope" {
  let cells : SpCells = { wrong: [], }
  for by_rollback in [false, true] {
    on_both_dbs("sp_aborted", async fn(db, on) {
      let fault : SavepointFault = { armed: false, hit: false, }
      let faulty : SavepointFaultDriver = { inner: db, fault, }
      let got : Array[String] = []
      let mode : @runtime.BusinessTransactionOnDispatchError = if by_rollback {
        Continue
      } else {
        Abort
      }
      let after = sp_run(faulty, mode, async fn(bt) {
        let each = async fn(
          scopes : Array[(String, @runtime.BusinessTransactionScope)],
        ) {
          for item in scopes {
            let (name, scope) = item
            assert_true(scope.is_aborted())
            for use_ in sp_uses {
              got.push(name + " " + use_.by(scope))
            }
          }
        }
        bt.with_savepoint(async fn(one) {
          one.with_savepoint(async fn(two) {
            fault.armed = by_rollback
            sp_put(two, "FailLate") catch {
              _ => ()
            }
            each([("two", two), ("one", one), ("bt", bt)])
          }) catch {
            _ => ()
          }
          each([("one", one), ("bt", bt)])
        }) catch {
          _ => ()
        }
        each([("bt", bt)])
      })
      let refused = []
      for name in ["two", "one", "bt", "one", "bt", "bt"] {
        for _ in sp_uses {
          refused.push(name + " closed")
        }
      }
      assert_eq(fault.hit, by_rollback)
      cells.check(
        [on, "by a rollback that failed: " + by_rollback.to_string()],
        got.join(", ") + "; " + after,
        refused.join(", ") + "; " + sp_refused,
      )
    })
  }
  cells.none_wrong()
}

///|
/// Keeps the names the transaction gives its savepoints.
priv struct SpNamesTx {
  inner : &@driver.TransactionConn
  names : Array[String]
}

///|
impl @driver.TransactionConn for SpNamesTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SpNamesTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SpNamesTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SpNamesTx with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SpNamesTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SpNamesTx with fn savepoint(self, name) {
  // A write has one of its own name; `write_takes_effect_whole_test.mbt` is about those.
  if !name.has_prefix("axiom_write") {
    self.names.push(name)
  }
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SpNamesTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SpNamesTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SpNamesDriver {
  inner : &@driver.DatabaseDriver
  names : Array[String]
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : SpNamesTx = {
    inner: self.inner.begin_transaction(isolation),
    names: self.names,
  }
  tx
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SpNamesDriver with fn close(self) {
  self.inner.close()
}

///|
/// Stops the statement that ends a savepoint, once, when told to: `ROLLBACK TO`, or `RELEASE`
/// where nothing was rolled back.
priv struct SpEnding {
  mut armed : Bool
  hold : Hold
}

///|
async fn SpEnding::pass(self : SpEnding) -> Unit raise @driver.DriverError {
  if self.armed {
    self.armed = false
    self.hold.wait() catch {
      err =>
        raise @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=err.to_string(),
        )
    }
  }
}

///|
priv struct SpEndingTx {
  inner : &@driver.TransactionConn
  ending : SpEnding
}

///|
impl @driver.TransactionConn for SpEndingTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SpEndingTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SpEndingTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SpEndingTx with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SpEndingTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SpEndingTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SpEndingTx with fn release_savepoint(
  self,
  name,
) {
  self.ending.pass()
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SpEndingTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.ending.pass()
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SpEndingDriver {
  inner : &@driver.DatabaseDriver
  ending : SpEnding
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : SpEndingTx = {
    inner: self.inner.begin_transaction(isolation),
    ending: self.ending,
  }
  tx
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SpEndingDriver with fn close(self) {
  self.inner.close()
}

///|
/// The callback has ended, and the database has yet to be told to roll back or to release: what
/// another task reads now may be taken back, what it writes would be.
async test "savepoint scope: while the savepoint is being ended, neither its scope nor the one around it can be used" {
  let cells : SpCells = { wrong: [], }
  for use_ in sp_uses {
    for end in sp_ends {
      on_both_dbs("sp_ending", async fn(db, on) {
        let ending : SpEnding = { armed: false, hold: Hold::new(), }
        let driver : SpEndingDriver = { inner: db, ending, }
        let around = Ref("")
        let inside = Ref("")
        let savepoint = Ref("")
        let after = sp_run(driver, Continue, async fn(bt) {
          let kept : Ref[@runtime.BusinessTransactionScope?] = Ref(None)
          @async.with_task_group(fn(group) {
            group.spawn_bg(async fn() {
              savepoint.val = sp_savepoint(bt, end, async fn(sp) {
                kept.val = Some(sp)
                sp_put(sp, "PutBox")
                ending.armed = true
              })
            })
            group.spawn_bg(async fn() {
              kept_until(() => ending.hold.waiting)
              around.val = use_.by(bt)
              inside.val = use_.by(kept.val.unwrap())
              ending.hold.go = true
            })
          })
          sp_put(bt, "PutLate")
        })
        let (told, kept) = if end == Returns {
          ("kept", ["PutBox", "PutLate"])
        } else {
          ("taken back", ["PutLate"])
        }
        assert_eq((ending.hold.waiting, ending.hold.overdue), (true, false))
        cells.check(
          [on, use_.text(), "the savepoint " + end.text()],
          [around.val, inside.val, savepoint.val, after].join("; "),
          ["re-entered", "closed", told, sp_committed(kept)].join("; "),
        )
      })
    }
  }
  cells.none_wrong()
}

///|
/// Two savepoints of one name: where the inner one is left in place after its rollback, going
/// back to the outer one would go back to the inner one only.
async test "savepoint scope: no name is given twice in a transaction" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let names : Array[String] = []
  let naming : SpNamesDriver = { inner: db, names, }
  let _ = sp_run(naming, Continue, async fn(bt) {
    names.clear()
    sp_put(bt, "PutBox")
    for end in sp_ends {
      let _ = sp_savepoint(bt, end, async fn(one) {
        sp_put(one, "PutLate")
        for inner_end in sp_ends {
          let _ = sp_savepoint(one, inner_end, async fn(two) {
            sp_put(two, "PutLate")
          })
        }
        sp_put(one, "PutLate")
      })
      sp_put(bt, "PutLate")
    }
  })
  db.close()
  // One of its own for the first dispatch; for each `end`, the savepoint, three inside it with a
  // dispatch each, two dispatches beside them, and one after it
  assert_eq(names.length(), 1 + 3 * (1 + 3 * 2 + 2 + 1))
  let seen : Map[String, Bool] = Map([])
  for name in names {
    assert_false(seen.contains(name))
    seen.set(name, true)
  }
}
