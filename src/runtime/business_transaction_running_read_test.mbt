///|
/// While a read runs on a scope of a business transaction, no dispatch and no savepoint begins:
/// what the read has yet to do would be done inside of it. A lock it takes there is let go of
/// with the savepoint, though the caller was told it has it; a row it finds there may be taken
/// back. Reads do run beside reads.

///|
/// Stops the reads of a transaction: after `skip` queries the next `hold` wait until `go`, and
/// then go on, or fail. Every other query passes.
priv struct ReadGate {
  mut skip : Int32
  mut hold : Int32
  mut waiting : Int32
  mut go : Bool
  mut fail : Bool
  mut busy : Bool
  /// What was waited for in vain for a minute: what became of the case says nothing.
  mut overdue : String?
  /// Runs before the transaction is committed
  mut before_commit : async () -> Unit raise @driver.DriverError
}

///|
fn ReadGate::new() -> ReadGate {
  {
    skip: 0,
    hold: 0,
    waiting: 0,
    go: false,
    fail: false,
    busy: false,
    overdue: None,
    before_commit: () => (),
  }
}

///|
fn ReadGate::stop(self : ReadGate, hold : Int32, skip~ : Int32 = 0) -> Unit {
  self.skip = skip
  self.hold = hold
  self.go = false
  self.fail = false
}

///|
async fn ReadGate::pass(self : ReadGate) -> Unit raise @driver.DriverError {
  if self.hold == 0 {
    return
  }
  if self.skip > 0 {
    self.skip = self.skip - 1
    return
  }
  self.hold = self.hold - 1
  self.waiting = self.waiting + 1
  defer {
    self.waiting = self.waiting - 1
  }
  self.wait_for("the gate was never opened", () => self.go)
  if self.fail {
    raise @driver.DriverError::QueryFailed(sqlstate=None, message="gate")
  }
}

///|
/// Every wait of a statement ends: where it is in vain, the statement fails and `watched` says so.
async fn ReadGate::wait_for(
  self : ReadGate,
  what : String,
  reached : () -> Bool,
) -> Unit raise @driver.DriverError {
  kept_until(reached) catch {
    _ => {
      self.overdue = Some(what)
      raise @driver.DriverError::QueryFailed(sqlstate=None, message=what)
    }
  }
}

///|
/// Runs `f`, and fails where a statement has waited in vain, whatever `f` made of that. The
/// failure is one of the test, not of the driver: it cannot be taken for a lost connection.
async fn ReadGate::watched(self : ReadGate, f : async () -> Unit) -> Unit {
  let ended = try {
    f()
    "the test went on"
  } catch {
    err => {
      guard self.overdue is Some(_) else { raise err }
      err.to_string()
    }
  }
  if self.overdue is Some(what) {
    fail("\{what}; then: \{ended}")
  }
}

///|
async fn read_on_both_dbs(
  name : String,
  f : async (&@driver.DatabaseDriver, String, ReadGate) -> Unit,
) -> Unit {
  on_both_dbs(name, async fn(db, on) {
    let gate = ReadGate::new()
    gate.watched(async fn() { f(db, on, gate) })
  })
}

///|
async fn read_on_pg(
  name : String,
  f : async (&@driver.DatabaseDriver, ReadGate) -> Unit,
) -> Unit {
  @driver.with_isolated_pg_db(name, async fn(pg) {
    let gate = ReadGate::new()
    gate.watched(async fn() { f(pg, gate) })
  })
}

///|
async fn ReadGate::until_waiting(self : ReadGate, count : Int32) -> Unit {
  @async.with_timeout(20000, async fn() {
    while self.waiting < count {
      @async.sleep(2)
    }
  })
}

///|
priv struct ReadGateTx {
  inner : &@driver.TransactionConn
  gate : ReadGate
}

///|
impl @driver.TransactionConn for ReadGateTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for ReadGateTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for ReadGateTx with fn dialect(self) {
  self.inner.dialect()
}

///|
/// The gate comes before the statement: what waits there has yet to reach the database. One at a
/// time from there on: on native, PostgreSQL takes no statement before it has answered the last.
impl @driver.TransactionConn for ReadGateTx with fn query(self, sql, params) {
  self.gate.pass()
  // Another may have been the first to go on
  while self.gate.busy {
    self.gate.wait_for("the statement before it never ended", () => {
      !self.gate.busy
    })
  }
  self.gate.busy = true
  defer {
    self.gate.busy = false
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for ReadGateTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for ReadGateTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for ReadGateTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for ReadGateTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct ReadGateDriver {
  inner : &@driver.DatabaseDriver
  gate : ReadGate
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : ReadGateTx = {
    inner: self.inner.begin_transaction(isolation),
    gate: self.gate,
  }
  tx
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn commit(self, tx) {
  (self.gate.before_commit)()
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ReadGateDriver with fn close(self) {
  self.inner.close()
}

///|
fn read_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "running_read",
      entities=[
        @core.Entity::new("ReadBox", properties=[@core.Property::string("name")]),
        @core.Entity::new("ReadLid", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          source="ReadBox",
          source_property="lids",
          target="ReadLid",
          target_property="boxes",
          cardinality=ManyToMany,
          name=Some("ReadBoxLid"),
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Put",
          action=@core.Action::new("Put", kind=@core.ActionKind::Create),
        ),
      ],
    ),
  ])
}

///|
/// A controller on `db` through `gate`; `Put` writes a row of each entity, and one is there.
async fn read_controller(
  db : &@driver.DatabaseDriver,
  gate : ReadGate,
) -> @runtime.Controller {
  let gated : ReadGateDriver = { inner: db, gate, }
  let ctrl = @runtime.Controller::new(read_schema(), gated, @kernel.Cap::mint())
  ctrl.register_action("Put", async fn(write, _ctx) {
    for entity in ["ReadBox", "ReadLid"] {
      let _ = write.create_fact(
        entity,
        Map([("name", @driver.SqlValue::Text("put"))]),
      )
    }
  })
  ctrl.setup()
  let _ = ctrl.dispatch("Put", @runtime.InteractionContext::new())
  ctrl
}

///|
async fn read_id(ctrl : @runtime.Controller, entity : String) -> String {
  match ctrl.find_records(entity)[0].get("id") {
    Some(@driver.SqlValue::Text(id)) => id
    _ => fail("no id")
  }
}

///|
/// Every method of a scope that reads, each with a statement to run.
async fn read_methods(
  ctrl : @runtime.Controller,
) -> Array[(String, async (@runtime.BusinessTransactionScope) -> Unit)] {
  let box = read_id(ctrl, "ReadBox")
  let records = ctrl.find_records("ReadBox")
  [
    ("find_records", async fn(bt) { let _ = bt.find_records("ReadBox") }),
    ("find_one", async fn(bt) { let _ = bt.find_one("ReadBox", All) }),
    (
      "lock_records",
      async fn(bt) {
        let _ = bt.lock_records([@runtime.LockRecordTarget::new("ReadBox", box)])
      },
    ),
    ("find_relations", async fn(bt) { let _ = bt.find_relations("ReadBoxLid") }),
    ("get_global_value", async fn(bt) { let _ = bt.get_global_value("none") }),
    ("count", async fn(bt) { let _ = bt.count("ReadBox") }),
    (
      "aggregate",
      async fn(bt) {
        let _ = bt.aggregate(
          "ReadBox",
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
          "ReadBox",
          page=@storage.PageRequest::Offset(limit=1, offset=0),
        )
      },
    ),
    (
      "hydrate_lookups",
      async fn(bt) {
        let _ = bt.hydrate_lookups(records, [
          @storage.EquiJoinLookupSpec::new(
            alias_name="lid",
            target_entity="ReadLid",
            join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="name",
                source_property="name",
              ),
            ],
          ),
        ])
      },
    ),
  ]
}

///|
async fn read_uses(bt : @runtime.BusinessTransactionScope) -> String {
  let dispatch = kept_said(async fn() {
    let done = bt.dispatch("Put", @runtime.InteractionContext::new())
    if done.error is Some(_) {
      "failed"
    } else {
      "ok"
    }
  })
  let savepoint = kept_said(async fn() {
    bt.with_savepoint(_ => ())
    "ok"
  })
  "dispatch \{dispatch}, savepoint \{savepoint}"
}

///|
fn read_options(
  mode : @runtime.BusinessTransactionOnDispatchError,
) -> @runtime.BusinessTransactionOptions {
  @runtime.BusinessTransactionOptions::new(name="reads", on_dispatch_error=mode)
}

///|
async test "running read: no dispatch and no savepoint begins beside it, whichever it is" {
  let wrong : Array[String] = []
  for in_savepoint in [false, true] {
    read_on_both_dbs("read_every", async fn(db, on, gate) {
      let ctrl = read_controller(db, gate)
      for method_ in read_methods(ctrl) {
        let (name, read) = method_
        let got : Array[String] = []
        let _ = ctrl.run_in_business_transaction(read_options(Continue), async fn(
          bt,
        ) {
          let body = async fn(scope : @runtime.BusinessTransactionScope) {
            gate.stop(2)
            @async.with_task_group(fn(group) {
              // Two at a time: a read is not refused beside another
              for _ in 0..<2 {
                group.spawn_bg(async fn() {
                  got.push(
                    kept_said(async fn() {
                      read(scope)
                      "read"
                    }),
                  )
                })
              }
              group.spawn_bg(async fn() {
                gate.until_waiting(2)
                got.push(read_uses(scope))
                gate.go = true
              })
            })
            got.push(read_uses(scope))
          }
          if in_savepoint {
            bt.with_savepoint(body)
          } else {
            body(bt)
          }
        })
        let said = got.join("; ")
        if said !=
          "dispatch re-entered, savepoint re-entered; read; read; dispatch ok, savepoint ok" {
          wrong.push("\{on}, \{name}, in a savepoint \{in_savepoint}: \{said}")
        }
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// As one started beside a dispatch: under `Abort` the transaction cannot commit. A savepoint
/// that is refused has done nothing, and leaves it as it was.
async test "running read: what a dispatch refused beside it leaves" {
  for mode in [@runtime.BusinessTransactionOnDispatchError::Abort, Continue] {
    for dispatches in [false, true] {
      read_on_both_dbs("read_abort", async fn(db, on, gate) {
        let ctrl = read_controller(db, gate)
        let ended = kept_said(async fn() {
          let _ = ctrl.run_in_business_transaction(read_options(mode), async fn(
            bt,
          ) {
            let _ = bt.dispatch("Put", @runtime.InteractionContext::new())
            gate.stop(1)
            @async.with_task_group(fn(group) {
              group.spawn_bg(async fn() { let _ = bt.count("ReadBox") })
              group.spawn_bg(async fn() {
                gate.until_waiting(1)
                let said = kept_said(async fn() {
                  if dispatches {
                    let _ = bt.dispatch(
                      "Put",
                      @runtime.InteractionContext::new(),
                    )
                  } else {
                    bt.with_savepoint(_ => ())
                  }
                  "ok"
                })
                gate.go = true
                assert_eq(said, "re-entered")
              })
            })
          })
          "committed"
        })
        let lost = dispatches && mode == Abort
        assert_eq(
          (on, dispatches, ended, ctrl.count("ReadBox")),
          (
            on,
            dispatches,
            if lost {
              "closed"
            } else {
              "committed"
            },
            if lost {
              1L
            } else {
              2L
            },
          ),
        )
      })
    }
  }
}

///|
async test "running read: once it has failed or was cancelled, the scope is free" {
  for cancelled in [false, true] {
    read_on_both_dbs("read_ended", async fn(db, on, gate) {
      let ctrl = read_controller(db, gate)
      for method_ in read_methods(ctrl) {
        let (name, read) = method_
        let got = Ref("")
        let ended = Ref("")
        let _ = ctrl.run_in_business_transaction(read_options(Continue), async fn(
          bt,
        ) {
          gate.stop(1)
          @async.with_task_group(async fn(group) {
            let task = group.spawn(allow_failure=true, async fn() {
              read(bt)
              ended.val = "read"
            })
            gate.until_waiting(1)
            if cancelled {
              task.cancel()
            } else {
              gate.fail = true
              gate.go = true
            }
            let _ = task.wait() catch { _ => () }
          })
          got.val = read_uses(bt)
        })
        assert_eq(
          (on, name, cancelled, ended.val, got.val),
          (on, name, cancelled, "", "dispatch ok, savepoint ok"),
        )
      }
    })
  }
}

///|
/// The callback of a savepoint has left a read behind. Until it ends nothing begins on the scope
/// around, and what it found is not handed out: the savepoint it was read in is over.
async test "running read: left behind by a savepoint" {
  for fails in [false, true] {
    read_on_both_dbs("read_left", async fn(db, on, gate) {
      let ctrl = read_controller(db, gate)
      // The read was at the gate when the callback ended, and the callback ended as told
      let reached = Ref(false)
      let savepoint = Ref("")
      let left = Ref("")
      let beside = Ref("")
      let after = Ref("")
      let _ = ctrl.run_in_business_transaction(read_options(Continue), async fn(
        bt,
      ) {
        @async.with_task_group(async fn(group) {
          savepoint.val = try {
            bt.with_savepoint(async fn(sp) {
              let _ = sp.dispatch("Put", @runtime.InteractionContext::new())
              gate.stop(1)
              group.spawn_bg(async fn() {
                left.val = kept_said(async fn() {
                  "found " + sp.count("ReadBox").to_string()
                })
              })
              gate.until_waiting(1)
              reached.val = true
              if fails {
                fail("the callback fails")
              }
            })
            "kept"
          } catch {
            _ => "taken back"
          }
          beside.val = read_uses(bt)
          gate.go = true
        })
        after.val = read_uses(bt)
      })
      assert_eq(
        (on, fails, reached.val, savepoint.val, left.val, beside.val, after.val),
        (
          on,
          fails,
          true,
          if fails {
            "taken back"
          } else {
            "kept"
          },
          "closed",
          "dispatch re-entered, savepoint re-entered",
          "dispatch ok, savepoint ok",
        ),
      )
    })
  }
}

///|
/// The body has left a read behind, and it ends before the transaction does. The scope is closed
/// by then, and what the read found is not handed out.
async test "running read: left behind by the body" {
  read_on_both_dbs("read_left_by_body", async fn(db, on, gate) {
    let ctrl = read_controller(db, gate)
    for method_ in read_methods(ctrl) {
      let (name, read) = method_
      let left = Ref("")
      let ended_in_time = Ref(false)
      let ended = Ref("")
      @async.with_task_group(async fn(group) {
        ended.val = kept_said(async fn() {
          let _ = ctrl.run_in_business_transaction(read_options(Continue), async fn(
            bt,
          ) {
            gate.stop(1)
            group.spawn_bg(async fn() {
              left.val = kept_said(async fn() {
                read(bt)
                "handed out"
              }) catch {
                err => err.to_string()
              }
            })
            gate.until_waiting(1)
            gate.before_commit = async fn() raise @driver.DriverError {
              gate.before_commit = () => ()
              gate.go = true
              kept_until(() => left.val != "") catch {
                err =>
                  raise @driver.DriverError::QueryFailed(
                    sqlstate=None,
                    message=err.to_string(),
                  )
              }
              ended_in_time.val = true
            }
          })
          "committed"
        })
        // Where nothing was committed, nothing has let the read go on yet
        gate.go = true
      })
      assert_eq(
        (on, name, ended_in_time.val, left.val, ended.val),
        (on, name, true, "closed", "committed"),
      )
    }
  })
}

///|
/// The rows are locked one entity after the other. A savepoint opened between the two would
/// have the second lock, and let go of it.
async test "running read: every row it says is locked is" {
  read_on_pg("read_locks", async fn(db, gate) {
    let ctrl = read_controller(db, gate)
    let rows = [
      ("ReadBox", read_id(ctrl, "ReadBox")),
      ("ReadLid", read_id(ctrl, "ReadLid")),
    ]
    let told = Ref(0)
    let savepoint = Ref("")
    let held = Ref(0)
    let _ = ctrl.run_in_business_transaction(read_options(Continue), async fn(
      bt,
    ) {
      gate.stop(1, skip=1)
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          told.val = bt
            .lock_records(
              rows.map(row => @runtime.LockRecordTarget::new(row.0, row.1)),
            )
            .length()
        })
        group.spawn_bg(async fn() {
          gate.until_waiting(1)
          savepoint.val = kept_said(async fn() {
            bt.with_savepoint(async fn(_sp) {
              gate.go = true
              kept_until(() => told.val != 0)
              fail("the savepoint fails")
            })
          }) catch {
            _ => "taken back"
          }
          gate.go = true
        })
      })
      // Another connection skips the rows that are locked
      for row in rows {
        let (entity, id) = row
        let free = db.query(
          "SELECT id FROM \"\{entity}\" WHERE id = '\{id}' FOR UPDATE SKIP LOCKED",
          [],
        )
        if free.is_empty() {
          held.val = held.val + 1
        }
      }
    })
    assert_eq((told.val, held.val, savepoint.val), (2, 2, "re-entered"))
  })
}
