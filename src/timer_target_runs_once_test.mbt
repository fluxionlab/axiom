// What a due trigger dispatches takes effect once, and not at all once the trigger is taken from
// the worker that fires it: the lease and the row the trigger is for are looked at in the
// transaction that writes the effect. A trigger that is not to be fired any more leaves nothing at
// all, and does not count as a failure.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// Runs at the first `begin_transaction` for which it says it is done.
priv struct TroMeanwhile {
  mut at_begin : (async () -> Bool raise Error)?
  conflicts : Array[String]
}

///|
/// A transaction that writes down each statement the database ended for the sake of another
/// transaction, whatever becomes of the error afterwards.
priv struct TroConn {
  inner : &@driver.TransactionConn
  conflicts : Array[String]
}

///|
fn TroConn::noted(
  self : TroConn,
  error : @driver.DriverError,
) -> @driver.DriverError {
  if error is RetryableConflict(message~, ..) {
    self.conflicts.push(message)
  }
  error
}

///|
impl @driver.TransactionConn for TroConn with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for TroConn with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for TroConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for TroConn with fn query(self, sql, params) {
  self.inner.query(sql, params) catch {
    err => raise self.noted(err)
  }
}

///|
impl @driver.TransactionConn for TroConn with fn execute(self, sql, params) {
  self.inner.execute(sql, params) catch {
    err => raise self.noted(err)
  }
}

///|
impl @driver.TransactionConn for TroConn with fn savepoint(self, name) {
  self.inner.savepoint(name) catch {
    err => raise self.noted(err)
  }
}

///|
impl @driver.TransactionConn for TroConn with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name) catch {
    err => raise self.noted(err)
  }
}

///|
impl @driver.TransactionConn for TroConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name) catch {
    err => raise self.noted(err)
  }
}

///|
priv struct TroDriver {
  inner : &@driver.DatabaseDriver
  meanwhile : TroMeanwhile
}

///|
impl @driver.DatabaseDriver for TroDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for TroDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for TroDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for TroDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for TroDriver with fn begin_transaction(
  self,
  isolation,
) {
  if self.meanwhile.at_begin is Some(act) {
    let done = act() catch {
      err =>
        raise @driver.DriverError::Unsupported(
          "the test could not interfere: " + err.to_string(),
        )
    }
    if done {
      self.meanwhile.at_begin = None
    }
  }
  let conn : TroConn = {
    inner: self.inner.begin_transaction(isolation),
    conflicts: self.meanwhile.conflicts,
  }
  conn
}

///|
impl @driver.DatabaseDriver for TroDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for TroDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for TroDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for TroDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// What the trigger of the only row of `Job` dispatches: `expire` writes a row of `Note`, the
/// event source `rang` one of `Ring`.
priv struct TroTargets {
  interaction : Bool
  event_source : Bool
}

///|
let tro_targets : Array[TroTargets] = [
  { interaction: true, event_source: false, },
  { interaction: false, event_source: true, },
  { interaction: true, event_source: true, },
]

///|
/// What the handler of `expire` does besides counting its calls and writing its row of `Note`.
priv struct TroExpire {
  mut calls : Int32
  mut also : (async (@runtime.ActionWriteContext) -> Unit raise Error)?
}

///|
priv struct TroApp {
  expire : TroExpire
  db : &@driver.DatabaseDriver
  meanwhile : TroMeanwhile
  ctrl : @runtime.Controller
  engine : @axiom.ScheduledTriggerEngine
}

///|
/// Owns the fence of `Job`: a `Move` of a job adds 1 to it, in the transaction that writes the
/// `Move`. An action does not write the fence itself.
fn tro_fence_binding() -> @core.ComputationBinding {
  let moves = @core.RecordStateMachineSpec::new(
    state_property="turn",
    version_property=Some("fence"),
    states=[@core.StateNodeSpec::new("taken")],
    initial_state="taken",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="taken",
        next="taken",
        trigger_record="Move",
        target_id_path="job",
      ),
    ],
  )
  @core.ComputationBinding::new(
    id=Some("moves"),
    target=Properties(
      record="Job",
      properties=ReadOnlyArray::from_array(moves.all_owned_properties()),
    ),
    spec=RecordStateMachine(moves),
  )
}

///|
/// The columns that `tro_fence_binding` writes. The first fence is 1.
fn tro_fence_columns() -> Array[@core.Property] {
  [
    @core.Property::int(
      "fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
    @core.Property::string("turn", nullable=true),
  ]
}

///|
/// One open `Job`, due. Where `keyed`, both targets are idempotent by the id of the row, which their
/// firings have no need of, and what they record is also written to the outbox. `patched` adds a patch to what the trigger does.
/// Without `job` the application is another version that comes to the database of an earlier one.
async fn tro_app(
  db : &@driver.DatabaseDriver,
  targets : TroTargets,
  keyed~ : Bool = false,
  patched~ : Bool = false,
  job~ : Bool = true,
) -> TroApp raise Error {
  let idempotency = if keyed {
    Some(@core.IdempotencySpec::new("record_id"))
  } else {
    None
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tro",
      entities=[
        @core.Entity::new(
          "Job",
          properties=[
            @core.Property::int("due_at", nullable=true),
            @core.Property::string("status"),
            @core.Property::string("mark", nullable=true),
            ..tro_fence_columns(),
          ],
        ),
        @core.Entity::new("Move", properties=[@core.Property::string("job")]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Ring", properties=[
          @core.Property::string("event_source_name", nullable=true),
          @core.Property::string("record_id", nullable=true),
        ]),
      ],
      computation_bindings=[tro_fence_binding()],
      interactions=[
        @core.Interaction::internal(
          name="expire",
          action=@core.Action::new("expire"),
          idempotency~,
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "rang",
          "Ring",
          idempotency~,
          persistence=TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=None,
          ),
        ),
      ],
      outboxes=if keyed {
        [
          @core.OutboxSpec::new(
            name="expired",
            topic="expired",
            source_record=@core.interaction_event_entity_name,
            mutation_types=[Create],
          ),
          @core.OutboxSpec::new(
            name="rung",
            topic="rung",
            source_record="Ring",
            mutation_types=[Create],
          ),
        ]
      } else {
        []
      },
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=Some("fence"),
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("open")),
            ),
          ),
          on_due_patches=if patched {
            [
              @core.FieldPatchSpec::new(
                property="mark",
                expr=Literal(@core.JsonLiteral::new(Json::string("patched"))),
              ),
            ]
          } else {
            []
          },
          target_interaction=if targets.interaction {
            Some("expire")
          } else {
            None
          },
          target_event_source=if targets.event_source {
            Some("rang")
          } else {
            None
          },
        ),
      ],
    ),
  ])
  let meanwhile : TroMeanwhile = { at_begin: None, conflicts: [], }
  let driver : TroDriver = { inner: db, meanwhile, }
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @computations.new_controller(schema, driver, clock~)
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  @axiom.OutboxEngine::new(schema, clock~).attach(ctrl)
  let expire : TroExpire = { calls: 0, also: None, }
  ctrl.register_action("expire", async fn(writer, _ctx) {
    expire.calls += 1
    let _ = writer.create_fact("Note", Map([("text", css_text("expired"))]))
    if expire.also is Some(also) {
      also(writer)
    }
  })
  ctrl.setup()
  let app : TroApp = { db, meanwhile, ctrl, engine, expire, }
  if job {
    app.add_job("j1", 500L)
  }
  app
}

///|
async fn TroApp::add_job(
  self : TroApp,
  id : String,
  due_at : Int64,
) -> Unit raise Error {
  let _ = self.ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("id", css_text(id)),
        ("due_at", css_int(due_at)),
        ("status", css_text("open")),
      ]),
    )
}

///|
async fn TroApp::rows(self : TroApp, table : String) -> Int32 raise Error {
  self.db.query("SELECT 1 AS \"one\" FROM \"" + table + "\"", []).length()
}

///|
async fn TroApp::trigger(self : TroApp) -> (String, Bool) raise Error {
  let rows = self.db.query(
    "SELECT \"status\", \"dispatch_progress_json\" FROM \"_ScheduledTrigger_\"",
    [],
  )
  assert_eq(rows.length(), 1)
  (
    rows[0].get("status").bind(@driver.SqlValue::as_text).unwrap_or(""),
    rows[0].get("dispatch_progress_json") is Some(Text(_)),
  )
}

///|
/// Does `act` between the look at the lease and the dispatch of the first target, or, where
/// `second`, between the first target and the second.
fn TroApp::between(
  self : TroApp,
  second : Bool,
  act : async () -> Unit raise Error,
) -> Ref[Bool] {
  let done = Ref(false)
  self.meanwhile.at_begin = Some(async fn() raise Error {
    let (status, progress) = self.trigger()
    if status != "leased" || progress != second {
      return false
    }
    act()
    done.val = true
    true
  })
  done
}

///|
async test "a trigger whose lease is taken back is dispatched by the next worker only" {
  for targets in tro_targets {
    for second in [false, true] {
      if second && !(targets.interaction && targets.event_source) {
        continue
      }
      css_on_both("tro_reclaimed", async fn(db) {
        let app = tro_app(db, targets)
        let taken = app.between(second, async fn() raise Error {
          assert_eq(
            app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L)),
            1L,
          )
        })
        let first = app.engine.drain_due_triggers(app.ctrl, lease_owner="first")
        assert_true(taken.val)
        assert_eq(first.length(), 0)
        assert_eq(app.rows("Note"), if second { 1 } else { 0 })
        assert_eq(app.rows("Ring"), 0)
        assert_eq(app.trigger().0, "pending")
        let next = app.engine.drain_due_triggers(app.ctrl, lease_owner="next")
        assert_true(next is [Fired(..)])
        assert_eq(app.rows("Note"), if targets.interaction { 1 } else { 0 })
        assert_eq(app.rows("Ring"), if targets.event_source { 1 } else { 0 })
        assert_eq(app.trigger().0, "fired")
      })
    }
  }
}

///|
/// The transaction of the next target cannot be begun, after the lease was taken back: that is no
/// failed attempt of the trigger, which another worker has by now.
async test "a worker that fails once its lease is taken back leaves the trigger as it is" {
  for second in [false, true] {
    css_on_both("tro_late_failure", async fn(db) {
      let app = tro_app(db, { interaction: true, event_source: true, })
      let taken = app.between(second, async fn() raise Error {
        let _ = app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L))
        app.meanwhile.at_begin = None
        fail("the connection is gone")
      })
      let first = app.engine.drain_due_triggers(app.ctrl, lease_owner="first")
      assert_false(taken.val)
      assert_eq(first.length(), 0)
      assert_eq(app.trigger(), ("pending", second))
      let next = app.engine.drain_due_triggers(app.ctrl, lease_owner="next")
      assert_true(next is [Fired(..)])
      assert_eq(app.rows("Note"), 1)
      assert_eq(app.rows("Ring"), 1)
    })
  }
}

///|
async test "a trigger that cancel_trigger said it cancelled dispatches nothing more" {
  for targets in tro_targets {
    for second in [false, true] {
      if second && !(targets.interaction && targets.event_source) {
        continue
      }
      css_on_both("tro_cancelled", async fn(db) {
        let app = tro_app(db, targets)
        let cancelled = app.between(second, async fn() raise Error {
          assert_true(app.engine.cancel_trigger(db, "spec:due:j1"))
        })
        let first = app.engine.drain_due_triggers(app.ctrl, lease_owner="first")
        assert_true(cancelled.val)
        assert_eq(first.length(), 0)
        assert_eq(app.rows("Note"), if second { 1 } else { 0 })
        assert_eq(app.rows("Ring"), 0)
        assert_eq(app.trigger().0, "cancelled")
        assert_eq(app.engine.drain_due_triggers(app.ctrl).length(), 0)
      })
    }
  }
}

///|
async test "a trigger whose row has moved on to another fence dispatches nothing" {
  for targets in tro_targets {
    css_on_both("tro_moved_on", async fn(db) {
      let app = tro_app(db, targets)
      let moved = app.between(false, async fn() raise Error {
        let _ = db.execute("UPDATE \"Job\" SET \"fence\" = 2", [])
      })
      let first = app.engine.drain_due_triggers(app.ctrl, lease_owner="first")
      assert_true(moved.val)
      assert_true(first is [StaleFenceSkipped(actual_fence=Some(2L), ..)])
      assert_eq(app.rows("Note"), 0)
      assert_eq(app.rows("Ring"), 0)
      assert_eq(app.trigger().0, "stale_fence_skipped")
    })
  }
}

///|
/// The target has committed; the worker is gone before it writes down that the trigger has fired.
async test "a worker that is gone after the target has committed leaves nothing to dispatch again" {
  for targets in tro_targets {
    css_on_both("tro_gone", async fn(db) {
      let app = tro_app(db, targets)
      let gone = Ref(false)
      app.meanwhile.at_begin = Some(async fn() raise Error {
        let last = if targets.event_source { "Ring" } else { "Note" }
        if gone.val || app.rows(last) == 1 {
          gone.val = true
          raise @driver.DriverError::Closed
        }
        false
      })
      let _ = app.engine.drain_due_triggers(app.ctrl, lease_owner="first") catch {
        _ => []
      }
      app.meanwhile.at_begin = None
      let _ = app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L))
      let _ = app.engine.drain_due_triggers(app.ctrl, lease_owner="next")
      assert_eq(app.rows("Note"), if targets.interaction { 1 } else { 0 })
      assert_eq(app.rows("Ring"), if targets.event_source { 1 } else { 0 })
      assert_eq(app.trigger().0, "fired")
    })
  }
}

///|
/// The targets have committed, and the worker is gone before the patches of the trigger and the
/// mark that it has fired. The firing is sent again later, when the time in its payload is another
/// and the key, the id of the row, is the same.
async test "idempotency key: a firing that is sent again does not run its targets again" {
  for targets in tro_targets {
    css_on_both("tro_again", async fn(db) {
      let app = tro_app(db, targets, keyed=true, patched=true)
      let last = if targets.event_source { "Ring" } else { "Note" }
      app.meanwhile.at_begin = Some(async fn() raise Error {
        if app.rows(last) == 1 {
          raise @driver.DriverError::Closed
        }
        false
      })
      let _ = app.engine.drain_due_triggers(
        app.ctrl,
        lease_owner="first",
        now_ms=Some(1000L),
      ) catch {
        _ => []
      }
      app.meanwhile.at_begin = None
      assert_eq(app.rows(last), 1)
      assert_true(app.trigger().0 != "fired")
      let _ = app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L))
      guard app.engine.drain_due_triggers(
          app.ctrl,
          lease_owner="next",
          now_ms=Some(9_000_000L),
        )
        is [Fired(..)] else {
        fail("not fired")
      }
      let interactions = if targets.interaction { 1 } else { 0 }
      assert_eq(
        (app.expire.calls, app.rows("Note")),
        (interactions, interactions),
      )
      assert_eq(app.rows("Ring"), if targets.event_source { 1 } else { 0 })
      let marks = app.db.query("SELECT \"mark\" FROM \"Job\"", [])
      assert_eq(
        marks.map(row => row.get("mark").bind(@driver.SqlValue::as_text)),
        [Some("patched")],
      )
      assert_eq(app.trigger().0, "fired")
    })
  }
}

///|
/// Ways in which a trigger that a worker has taken stops being one to fire, and what it then is.
let tro_refusals : Array[(String, String)] = [
  ("reclaimed", "pending"),
  ("cancelled", "cancelled"),
  ("UPDATE \"Job\" SET \"fence\" = 2", "stale_fence_skipped"),
  ("UPDATE \"Job\" SET \"due_at\" = 900000", "stale_fence_skipped"),
  ("UPDATE \"Job\" SET \"due_at\" = NULL", "stale_fence_skipped"),
  ("UPDATE \"Job\" SET \"status\" = 'closed'", "stale_fence_skipped"),
  ("DELETE FROM \"Job\"", "stale_fence_skipped"),
]

///|
async test "a trigger that is refused at the last moment leaves nothing and is no failure" {
  for targets in tro_targets {
    css_on_both("tro_refused", async fn(db) {
      for refusal in tro_refusals {
        let (how, status) = refusal
        for
          table in [
            "Job", "Note", "Ring", "_InteractionEvent_", "_DispatchIdempotency_",
            "_Outbox_", "_ScheduledTrigger_",
          ] {
          let _ = db.execute("DROP TABLE IF EXISTS \"" + table + "\"", [])
        }
        let app = tro_app(db, targets, keyed=true)
        let done = app.between(false, async fn() raise Error {
          match how {
            "reclaimed" => {
              let _ = app.engine.reclaim_expired_leases(
                db,
                now_ms=Some(9_000_000L),
              )
            }
            "cancelled" => {
              let _ = app.engine.cancel_trigger(db, "spec:due:j1")
            }
            sql => {
              let _ = db.execute(sql, [])
            }
          }
        })
        let outcomes = app.engine.drain_due_triggers(app.ctrl)
        assert_true(done.val)
        let skipped = outcomes is [StaleFenceSkipped(..)]
        assert_eq(
          (how, outcomes.length(), skipped),
          (
            how,
            if status == "stale_fence_skipped" {
              1
            } else {
              0
            },
            status == "stale_fence_skipped",
          ),
        )
        let rows = db.query(
          "SELECT \"status\", \"attempts\", \"last_error\" FROM \"_ScheduledTrigger_\"",
          [],
        )
        assert_eq(rows.length(), 1)
        assert_eq(
          (how, rows[0].get("status"), rows[0].get("attempts")),
          (how, Some(css_text(status)), Some(css_int(0L))),
        )
        assert_true(rows[0].get("last_error") is (None | Some(Null)))
        assert_eq((how, app.expire.calls), (how, 0))
        for
          table in [
            "Note", "Ring", "_InteractionEvent_", "_DispatchIdempotency_", "_Outbox_",
          ] {
          assert_eq((how, table, app.rows(table)), (how, table, 0))
        }
      }
    })
  }
}

///|
/// The same trigger when nobody comes in between: each of the things counted above is there.
async test "a trigger that is fired leaves its events and its outbox entries, and no idempotency record" {
  css_on_both("tro_fired", async fn(db) {
    let app = tro_app(
      db,
      { interaction: true, event_source: true, },
      keyed=true,
    )
    assert_true(app.engine.drain_due_triggers(app.ctrl) is [Fired(..)])
    assert_eq(app.expire.calls, 1)
    for
      expected in [
        ("Note", 1),
        ("Ring", 1),
        ("_InteractionEvent_", 1),
        ("_DispatchIdempotency_", 0),
        ("_Outbox_", 2),
      ] {
      assert_eq((expected.0, app.rows(expected.0)), expected)
    }
  })
}

///|
/// A worker whose target has failed has lost the trigger to another one by the time it writes the
/// failure down.
async test "a worker that has lost the trigger does not write its failure on it" {
  css_on_both("tro_failure", async fn(db) {
    let app = tro_app(db, { interaction: true, event_source: false, })
    app.expire.also = Some(fn(_writer) raise Error {
      raise Failure::Failure("the target fails")
    })
    let taken = Ref(false)
    app.meanwhile.at_begin = Some(async fn() raise Error {
      if app.expire.calls == 0 {
        return false
      }
      let _ = db.execute(
        "UPDATE \"_ScheduledTrigger_\" SET \"lease_owner\" = 'next', \"dispatch_progress_json\" = '{\"inter_done\":true}'",
        [],
      )
      taken.val = true
      true
    })
    let first = app.engine.drain_due_triggers(app.ctrl, lease_owner="first")
    assert_true(taken.val)
    assert_eq(first.length(), 0)
    let rows = db.query("SELECT * FROM \"_ScheduledTrigger_\"", [])
    assert_eq(rows[0].get("status"), Some(css_text("leased")))
    assert_eq(rows[0].get("lease_owner"), Some(css_text("next")))
    assert_eq(rows[0].get("attempts"), Some(css_int(0L)))
    assert_true(rows[0].get("last_error") is (None | Some(Null)))
    assert_eq(
      rows[0].get("dispatch_progress_json"),
      Some(css_text("{\"inter_done\":true}")),
    )
  })
}

///|
/// The interaction itself closes the job at another fence, or deletes it. That is no reason not to
/// go on with the same firing, whether the same worker does or, after it is gone, the next one.
async test "a target that moves the row of its trigger on does not keep the next target from running" {
  for gone in [false, true] {
    for deletes in [false, true] {
      css_on_both("tro_own_move", async fn(db) {
        // A row that is deleted is not there to be patched.
        let app = tro_app(
          db,
          { interaction: true, event_source: true, },
          patched=!deletes,
        )
        let job = @storage.MatchExp::Eq("id", css_text("j1"))
        app.expire.also = Some(async fn(writer) raise Error {
          if deletes {
            let _ = writer.delete_fact("Job", job)
          } else {
            let _ = writer.update_fact(
              "Job",
              job,
              Map([("status", css_text("closed"))]),
            )
            let _ = writer.create_fact("Move", Map([("job", css_text("j1"))]))
          }
        })
        if gone {
          let reclaimed = app.between(true, async fn() raise Error {
            let _ = app.engine.reclaim_expired_leases(
              db,
              now_ms=Some(9_000_000L),
            )
          })
          assert_eq(app.engine.drain_due_triggers(app.ctrl).length(), 0)
          assert_true(reclaimed.val)
        }
        assert_true(app.engine.drain_due_triggers(app.ctrl) is [Fired(..)])
        assert_eq(app.expire.calls, 1)
        assert_eq(app.rows("Note"), 1)
        assert_eq(app.rows("Ring"), 1)
        assert_eq(app.trigger().0, "fired")
        if !deletes {
          let jobs = db.query("SELECT \"mark\" FROM \"Job\"", [])
          assert_eq(jobs[0].get("mark"), Some(css_text("patched")))
        }
      })
    }
  }
}

///|
/// Somebody else moves the row on between the two targets, without arming the trigger again.
async test "a row that somebody else has moved on is not one to go on for" {
  css_on_both("tro_foreign_move", async fn(db) {
    let app = tro_app(db, { interaction: true, event_source: true, })
    let moved = app.between(true, async fn() raise Error {
      let _ = db.execute("UPDATE \"Job\" SET \"fence\" = 7", [])
    })
    assert_true(
      app.engine.drain_due_triggers(app.ctrl)
      is [StaleFenceSkipped(actual_fence=Some(7L), ..)],
    )
    assert_true(moved.val)
    assert_eq(app.rows("Note"), 1)
    assert_eq(app.rows("Ring"), 0)
  })
}

///|
/// What a worker that is gone after the commit leaves undone: the application runs it again by
/// name, for either kind of target.
async test "the post-commit handlers of what a trigger dispatched can be run again" {
  css_on_both("tro_rerun", async fn(db) {
    let app = tro_app(db, { interaction: true, event_source: true, })
    let ran : Array[String] = []
    for name in ["expire", "rang"] {
      app.ctrl.register_post_commit(name, fn(_ctx) {
        ran.push(name)
        None
      })
    }
    assert_true(app.engine.drain_due_triggers(app.ctrl) is [Fired(..)])
    assert_eq(ran, ["expire", "rang"])
    for name in ["expire", "rang"] {
      let rerun = app.ctrl.rerun_post_commit(
        name,
        @runtime.InteractionContext::new(),
      )
      assert_true(rerun.post_commit_phase.is_complete())
    }
    assert_eq(ran, ["expire", "rang", "expire", "rang"])
    assert_eq(app.rows("Note"), 1)
    assert_eq(app.rows("Ring"), 1)
  })
}

///|
/// Targets that write nothing: a `Get` that only reads, and an event source that keeps nothing.
/// The trigger still comes to its end, and one that was cancelled before is not dispatched.
async test "a trigger whose targets write nothing is fired once and not after it was cancelled" {
  for cancelled in [false, true] {
    css_on_both("tro_silent", async fn(db) {
      let schema = @core.Schema::compile([
        @core.SchemaModule::new(
          "tro_silent",
          entities=[
            @core.Entity::new("Job", properties=[@core.Property::int("due_at")]),
            @core.Entity::new("Ring", properties=[
              @core.Property::string("event_source_name", nullable=true),
            ]),
          ],
          interactions=[
            @core.Interaction::internal(
              name="look",
              action=@core.Action::new("look", kind=Get),
              data=Some(@core.Data::new("Job")),
            ),
          ],
          event_sources=[
            @core.EventSource::new("hum", "Ring", persistence=Ephemeral),
          ],
          scheduled_triggers=[
            @core.ScheduledTriggerSpec::new(
              name="due",
              host_entity="Job",
              due_at_property="due_at",
              target_interaction=Some("look"),
              target_event_source=Some("hum"),
            ),
          ],
        ),
      ])
      let meanwhile : TroMeanwhile = { at_begin: None, conflicts: [], }
      let driver : TroDriver = { inner: db, meanwhile, }
      let clock = @runtime.ManualClock::new(initial_ms=1000L)
      let ctrl = @computations.new_controller(schema, driver, clock~)
      let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
      engine.attach(ctrl)
      ctrl.setup()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Job",
          Map([("id", css_text("j1")), ("due_at", css_int(500L))]),
        )
      let status = async fn() raise Error {
        engine.find_trigger_by_key(db, "spec:due:j1").unwrap().status
      }
      if cancelled {
        meanwhile.at_begin = Some(async fn() raise Error {
          if status() != Leased {
            return false
          }
          engine.cancel_trigger(db, "spec:due:j1")
        })
      }
      let outcomes = engine.drain_due_triggers(ctrl)
      if cancelled {
        assert_eq(outcomes.length(), 0)
        assert_eq(status(), Cancelled)
      } else {
        assert_true(outcomes is [Fired(..)])
        assert_eq(status(), Fired)
      }
      assert_eq(engine.drain_due_triggers(ctrl).length(), 0)
    })
  }
}

///|
/// A worker is gone after some steps of a firing, and the next version of the application no longer
/// declares the ones that are left. Nothing is left to do, so the firing comes to its end: it takes
/// no place of a trigger that is due, and nobody takes it again.
async test "a firing whose remaining steps are no longer declared comes to its end" {
  let both : TroTargets = { interaction: true, event_source: true, }
  let interaction : TroTargets = { interaction: true, event_source: false, }
  let event_source : TroTargets = { interaction: false, event_source: true, }
  let cases : Array[(TroTargets, Bool, TroTargets)] = [
    (both, false, interaction),
    (interaction, true, interaction),
    (event_source, true, event_source),
  ]
  for case in cases {
    let (declared, patched, left) = case
    // With `taken`, somebody takes the lease back just before the end.
    for taken in [false, true] {
      css_on_both("tro_dropped", async fn(db) {
        let before = tro_app(db, declared, patched~)
        let gone = before.between(true, async fn() raise Error {
          let _ = before.engine.reclaim_expired_leases(
            db,
            now_ms=Some(9_000_000L),
          )
        })
        assert_eq(before.engine.drain_due_triggers(before.ctrl).length(), 0)
        assert_true(gone.val)
        assert_eq(before.trigger(), ("pending", true))
        let done = (before.rows("Note"), before.rows("Ring"))
        let after = tro_app(db, left, job=false)
        if taken {
          // The first transaction with the lease finds the target done, the second ends the firing.
          let begun = Ref(0)
          after.meanwhile.at_begin = Some(async fn() raise Error {
            if after.trigger().0 != "leased" {
              return false
            }
            begun.val += 1
            if begun.val < 2 {
              return false
            }
            let _ = after.engine.reclaim_expired_leases(
              db,
              now_ms=Some(9_000_000L),
            )
            true
          })
          assert_eq(after.engine.drain_due_triggers(after.ctrl).length(), 0)
          assert_eq(begun.val, 2)
          assert_eq(after.trigger(), ("pending", true))
        }
        assert_true(
          after.engine.drain_due_triggers(after.ctrl)
          is [Fired(record_id="j1", mutation_count=0, ..)],
        )
        assert_eq(after.trigger(), ("fired", false))
        assert_eq((after.rows("Note"), after.rows("Ring")), done)
        assert_eq(after.expire.calls, 0)
        // Long after any lease has run out, the only place is for the row that is due.
        after.add_job("j2", 600L)
        assert_true(
          after.engine.drain_due_triggers(
            after.ctrl,
            now_ms=Some(9_000_000L),
            limit=1,
          )
          is [Fired(record_id="j2", ..)],
        )
        assert_true(
          after.engine.drain_due_triggers(after.ctrl, now_ms=Some(99_000_000L))
          is [],
        )
      })
    }
  }
}

///|
/// The interaction moves the job on to another fence, where it is due and open as before. That arms
/// the trigger again: the steps after the interaction are not done for this firing, the next one
/// begins with the interaction, and the report of the worker says so.
async test "a firing that a target arms again is reported and begins anew" {
  for patched in [false, true] {
    css_on_both("tro_armed_again", async fn(db) {
      let app = tro_app(
        db,
        { interaction: true, event_source: !patched, },
        patched~,
      )
      app.expire.also = Some(async fn(writer) raise Error {
        let _ = writer.create_fact("Move", Map([("job", css_text("j1"))]))
      })
      for round in 1..<=3 {
        assert_true(
          app.engine.drain_due_triggers(app.ctrl)
          is [Rescheduled(record_id="j1", next_due_at_ms=500L, ..)],
        )
        assert_eq(app.trigger(), ("pending", false))
        assert_eq((app.rows("Note"), app.rows("Ring")), (round, 0))
      }
      app.expire.also = None
      assert_true(
        app.engine.drain_due_triggers(app.ctrl)
        is [Fired(generation_fence=4L, ..)],
      )
      assert_eq(app.trigger(), ("fired", false))
      assert_eq(
        (app.rows("Note"), app.rows("Ring")),
        (4, if patched { 0 } else { 1 }),
      )
      let jobs = db.query("SELECT \"mark\" FROM \"Job\"", [])
      assert_eq(
        jobs[0].get("mark"),
        Some(if patched { css_text("patched") } else { Null }),
      )
    })
  }
}

///|
/// As above, but the interaction then closes the job, which takes it out of the trigger it has just
/// armed again.
async test "a firing that a target arms again and then cancels is reported as skipped" {
  css_on_both("tro_armed_and_cancelled", async fn(db) {
    let app = tro_app(db, { interaction: true, event_source: true, })
    let job = @storage.MatchExp::Eq("id", css_text("j1"))
    app.expire.also = Some(async fn(writer) raise Error {
      let _ = writer.create_fact("Move", Map([("job", css_text("j1"))]))
      let _ = writer.update_fact("Job", job, Map([("due_at", css_int(400L))]))
      let _ = writer.update_fact(
        "Job",
        job,
        Map([("status", css_text("closed"))]),
      )
    })
    assert_true(
      app.engine.drain_due_triggers(app.ctrl)
      is [StaleFenceSkipped(record_id="j1", actual_fence=Some(2L), ..)],
    )
    assert_eq(app.trigger(), ("cancelled", false))
    assert_eq((app.rows("Note"), app.rows("Ring")), (1, 0))
  })
}

///|
/// The key is the id of the row, which is the same at every firing. Each firing takes effect once
/// for what it holds, so the key of an earlier one does not keep it from running.
async test "idempotency key: a target with one runs at the time it was put off to, and when its row is due again" {
  css_on_both("tro_put_off", async fn(db) {
    let app = tro_app(
      db,
      { interaction: true, event_source: true, },
      keyed=true,
    )
    app.expire.also = Some(writer => {
      if app.expire.calls == 1 {
        writer.defer_scheduled_trigger(2000L)
      }
    })
    let drain = async fn(now_ms : Int64) {
      app.engine.drain_due_triggers(app.ctrl, now_ms=Some(now_ms))
    }
    assert_true(drain(1000L) is [Rescheduled(next_due_at_ms=2000L, ..)])
    assert_eq(drain(1500L).length(), 0)
    assert_true(drain(2500L) is [Fired(..)])
    assert_eq((app.expire.calls, app.rows("Note"), app.rows("Ring")), (2, 2, 1))
    assert_eq(app.trigger().0, "fired")
    let writer = app.ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.update_fact(
      "Job",
      Eq("id", css_text("j1")),
      Map([("due_at", css_int(3000L))]),
    )
    let _ = writer.create_fact("Move", Map([("job", css_text("j1"))]))
    assert_true(drain(3500L) is [Fired(..)])
    assert_eq((app.expire.calls, app.rows("Note"), app.rows("Ring")), (3, 3, 2))
    assert_eq(drain(4000L).length(), 0)
  })
}

///|
/// What is sent in the words of the trigger, before it fires and after, has another key than none.
async test "idempotency key: what is sent as the trigger would send it does not keep it from firing" {
  css_on_both("tro_alike", async fn(db) {
    let app = tro_app(
      db,
      { interaction: true, event_source: true, },
      keyed=true,
    )
    let ctx = @runtime.InteractionContext::new(
      payload=Map([("record_id", css_text("j1"))]),
    )
    let send = async fn() {
      let expired = app.ctrl.dispatch_internal(
        "expire",
        ctx,
        credential=@runtime.InternalDispatchCredential::system(
          "scheduled_trigger:due",
        ),
      )
      (expired.outcome, app.ctrl.dispatch_event_source("rang", ctx).outcome)
    }
    assert_true(send() is (Some(Applied), Some(Applied)))
    assert_eq((app.expire.calls, app.rows("Ring")), (1, 1))
    assert_true(app.engine.drain_due_triggers(app.ctrl) is [Fired(..)])
    assert_eq((app.expire.calls, app.rows("Ring")), (2, 2))
    assert_true(send() is (Some(Replayed), Some(Replayed)))
    assert_eq((app.expire.calls, app.rows("Ring")), (2, 2))
    assert_eq(app.rows("_DispatchIdempotency_"), 2)
  })
}
