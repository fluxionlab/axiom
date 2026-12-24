// What a due trigger dispatches takes effect once, and not at all once the trigger is taken from
// the worker that fires it: the lease and the row the trigger is for are looked at in the
// transaction that writes the effect.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// Runs at the first `begin_transaction` for which it says it is done.
priv struct TroMeanwhile {
  mut at_begin : (async () -> Bool raise Error)?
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
  self.inner.begin_transaction(isolation)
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
priv struct TroApp {
  db : &@driver.DatabaseDriver
  meanwhile : TroMeanwhile
  ctrl : @runtime.Controller
  engine : @axiom.ScheduledTriggerEngine
}

///|
async fn tro_app(
  db : &@driver.DatabaseDriver,
  targets : TroTargets,
) -> TroApp raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tro",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at"),
          @core.Property::int("fence"),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Ring", properties=[
          @core.Property::string("event_source_name", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="expire",
          action=@core.Action::new("expire"),
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "rang",
          "Ring",
          persistence=TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=None,
          ),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=Some("fence"),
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
  let meanwhile : TroMeanwhile = { at_begin: None, }
  let driver : TroDriver = { inner: db, meanwhile, }
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  ctrl.register_action("expire", async fn(writer, _ctx) {
    let _ = writer.create_fact("Note", Map([("text", css_text("expired"))]))
  })
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("id", css_text("j1")),
        ("due_at", css_int(500L)),
        ("fence", css_int(1L)),
      ]),
    )
  { db, meanwhile, ctrl, engine, }
}

///|
async fn TroApp::rows(self : TroApp, table : String) -> Int32 raise Error {
  self.db.query("SELECT \"id\" FROM \"" + table + "\"", []).length()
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
