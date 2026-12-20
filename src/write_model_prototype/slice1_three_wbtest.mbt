///|
/// Schedules with three transactions for slice 1 (not exhaustive): each is written to reach a
/// situation two transactions cannot produce.
fn three_schedules() -> Array[(String, Array[Op], Array[(Int32, String)])] {
  [
    (
      "two short withdrawals decide; a credit commits; both lock; both continue",
      [OpWithdrawPartial(120L), OpWithdrawPartial(130L), OpCredit(40L, "k-C")],
      [
        (0, "decided"),
        (1, "decided"),
        (2, "end"),
        (0, "locked"),
        (1, "locked"),
        (0, "end"),
        (1, "end"),
      ],
    ),
    (
      "a withdrawal decides; two credits commit in turn; it continues",
      [OpWithdrawPartial(170L), OpCredit(40L, "k-B"), OpCredit(40L, "k-C")],
      [(0, "decided"), (1, "end"), (2, "end"), (0, "end")],
    ),
    (
      "a withdrawal decides; a credit commits; it runs to its next decision; another credit commits; it continues",
      [OpWithdrawPartial(170L), OpCredit(40L, "k-B"), OpCredit(40L, "k-C")],
      [(0, "decided"), (1, "end"), (0, "decided"), (2, "end"), (0, "end")],
    ),
    (
      "withdrawal, freeze and credit all decide; credit, freeze, withdrawal continue in that order",
      [OpWithdrawPartial(60L), OpFreeze, OpCredit(40L, "k-C")],
      [
        (0, "decided"),
        (1, "decided"),
        (2, "decided"),
        (2, "end"),
        (1, "end"),
        (0, "end"),
      ],
    ),
    (
      "a full withdrawal writes (uncommitted); two partial withdrawals run; it commits",
      [OpWithdrawPartial(70L), OpWithdrawPartial(60L), OpWithdraw],
      [(2, "written"), (0, "end"), (1, "end"), (2, "end")],
    ),
    (
      "two withdrawals of which one fits decide; a credit that makes both fit commits; both continue",
      [OpWithdrawPartial(70L), OpWithdrawPartial(60L), OpCredit(40L, "k-C")],
      [(0, "decided"), (1, "decided"), (2, "end"), (0, "end"), (1, "end")],
    ),
  ]
}

///|
priv enum ThreeImpl {
  /// Return-rows convention, births-only style; a fenced row is locked as strongly as the rows
  /// this run of the decision returned require (the behaviour of the two-transaction matrix).
  ReturningLockByRun
  /// The same, with the lock strength taken from what the interaction is declared to write.
  ReturningLockByDeclaration
  TxOptimistic
  /// Probes only: the two implementations whose reads take the lock.
  ContextLocking
  TxLocking
  /// Probes only: the return-rows convention with the fenced reads locking when first read.
  ReturningLockOnRead
}

///|
fn ThreeImpl::tag(self : ThreeImpl) -> String {
  match self {
    ReturningLockByRun =>
      "lifecycle/return-rows [births-only], fenced-row lock chosen from this run's rows"
    ReturningLockByDeclaration =>
      "lifecycle/return-rows [births-only], fenced-row lock chosen from the declaration"
    TxOptimistic => "tx-function(optimistic)"
    ContextLocking => "lifecycle/write-context(locking-reads) [births-only]"
    TxLocking => "tx-function(locking-reads)"
    ReturningLockOnRead =>
      "lifecycle/return-rows [births-only], fenced reads lock when first read"
  }
}

///|
fn ThreeImpl::style(self : ThreeImpl) -> Style {
  match self {
    TxOptimistic | TxLocking => WriteBack
    _ => BirthsOnly
  }
}

///|
async fn three_runner(
  impl_ : ThreeImpl,
  model : Model,
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  op : Op,
) -> Report {
  match impl_ {
    ReturningLockByRun =>
      run_op(
        LifecycleReturning,
        model,
        db,
        isolation,
        actor,
        op,
        style=BirthsOnly,
      )
    ReturningLockByDeclaration =>
      run_op(
        LifecycleReturning,
        model,
        db,
        isolation,
        actor,
        op,
        style=BirthsOnly,
        static_lock=true,
      )
    TxOptimistic =>
      run_op(TxFunctionOptimistic, model, db, isolation, actor, op)
    ContextLocking =>
      run_op(
        LifecycleContextLocking,
        model,
        db,
        isolation,
        actor,
        op,
        style=BirthsOnly,
      )
    TxLocking => run_op(TxFunctionLocking, model, db, isolation, actor, op)
    ReturningLockOnRead =>
      run_op(
        LifecycleReturning,
        model,
        db,
        isolation,
        actor,
        op,
        style=BirthsOnly,
        static_lock=true,
        lock_reads_first=true,
      )
  }
}

///|
async test "slice1 three transactions" {
  let impls = [
    ReturningLockByRun,
    ReturningLockByDeclaration,
    TxOptimistic,
    ContextLocking,
    TxLocking,
    ReturningLockOnRead,
  ]
  let suites = [
    "wm_x3_run", "wm_x3_decl", "wm_x3_tx", "wm_x3_ctxl", "wm_x3_txl", "wm_x3_lr",
  ]
  let isolations : Array[(String, Array[Isolation])] = [
    ("A=RC B=RC C=RC", [RC, RC, RC]),
    ("A=SER B=SER C=SER", [SER, SER, SER]),
    ("A=RC B=RC C=SER", [RC, RC, SER]),
    ("A=SER B=SER C=RC", [SER, SER, RC]),
  ]
  for n = 0; n < impls.length(); n = n + 1 {
    let impl_ = impls[n]
    let style = impl_.style()
    let mut cases = 0
    let mut violated = 0
    let mut non_serial = 0
    let mut failed = 0
    let mut waits = 0
    let mut retries = 0
    let mut reruns = 0
    let mut deadlocks = 0
    let mut max_attempts = 0
    let mut max_runs = 0
    let mut not_reached = 0
    let probes_only = impl_
      is (ContextLocking | TxLocking | ReturningLockOnRead)
    @driver.with_isolated_pg_db(suites[n], max_connections=2, async fn(pg) {
      let admin : &@driver.DatabaseDriver = pg
      let p0 = @driver.PostgresDriver::open(pg.url(), max_connections=1)
      let p1 = @driver.PostgresDriver::open(pg.url(), max_connections=1)
      let p2 = @driver.PostgresDriver::open(pg.url(), max_connections=1)
      let d0 : &@driver.DatabaseDriver = p0
      let d1 : &@driver.DatabaseDriver = p1
      let d2 : &@driver.DatabaseDriver = p2
      defer @async.protect_from_cancel(async fn() {
        for d in [d0, d1, d2] {
          d.close() catch {
            _ => ()
          }
        }
      })
      // PostgreSQL aborts whichever backend runs its deadlock check first. Session-local
      // timeouts fix who that is, so that the logs are reproducible.
      let _ = d0.execute("SET deadlock_timeout = '10s'", [])
      let _ = d1.execute("SET deadlock_timeout = '250ms'", [])
      let _ = d2.execute("SET deadlock_timeout = '3s'", [])
      let drivers = [d0, d1, d2]
      let model = ext_model(style)
      assert_eq(model.compile().length(), 0)
      create_tables(admin, model)
      for iso in isolations {
        if probes_only {
          break
        }
        for schedule in three_schedules() {
          let turns : Array[Turn] = []
          for i = 0; i < 3; i = i + 1 {
            turns.push({ op: schedule.1[i], isolation: iso.1[i], conn: i, })
          }
          let r = multi_case(
            admin,
            drivers,
            model,
            style,
            "three",
            "\{impl_.tag()} | \{iso.0} | \{schedule.0}",
            turns,
            schedule.2,
            async fn(m, db, isolation, actor, op) {
              three_runner(impl_, m, db, isolation, actor, op)
            },
            yield_on_rerun=true,
            mark_ran_past=true,
          )
          cases = cases + 1
          if r.ran_past > 0 {
            not_reached = not_reached + 1
          }
          if r.violations.length() > 0 {
            violated = violated + 1
          }
          if r.serial == "NONE" {
            non_serial = non_serial + 1
          }
          if r.lock_wait {
            waits = waits + 1
          }
          deadlocks = deadlocks + r.deadlocks
          for rep in r.reports {
            if rep.status.has_prefix("failed") {
              failed = failed + 1
            }
            retries = retries + (rep.attempts - 1)
            reruns = reruns + (rep.decision_runs - rep.attempts)
            if rep.attempts > max_attempts {
              max_attempts = rep.attempts
            }
            if rep.decision_runs > max_runs {
              max_runs = rep.decision_runs
            }
          }
        }
      }

      // Starvation probes: one withdrawal and six credits that are each released between two
      // runs of its decision. The balance either covers the withdrawal throughout (60) or never
      // does (500).
      for probe in [(RC, 60L), (SER, 60L), (RC, 500L), (SER, 500L)] {
        let (probe_iso, probe_amount) = probe
        let covered = if probe_amount == 60L {
          "covered throughout"
        } else {
          "never covered"
        }
        let turns : Array[Turn] = [
          {
            op: OpWithdrawPartial(probe_amount),
            isolation: probe_iso,
            conn: 0,
          },
        ]
        let steps : Array[(Int32, String)] = [(0, "decided")]
        for k = 1; k <= 6; k = k + 1 {
          turns.push({ op: OpCredit(10L, "k-\{k}"), isolation: RC, conn: 1, })
          steps.push((k, "end"))
          steps.push((0, "decided"))
        }
        steps.push((0, "end"))
        let r = multi_case(
          admin,
          drivers,
          model,
          style,
          "starvation",
          "\{impl_.tag()} | withdrawal (\{covered}) at \{probe_iso.tag()}, six credits at RC | each credit is released between two runs of the withdrawal's decision",
          turns,
          steps,
          async fn(m, db, isolation, actor, op) {
            three_runner(impl_, m, db, isolation, actor, op)
          },
          check_serial=false,
          allow_failed=true,
          yield_on_rerun=true,
          mark_ran_past=true,
        )
        assert_eq(r.violations.length(), 0)
      }
    })
    if probes_only {
      continue
    }
    println(
      "SUMMARY three | \{impl_.tag()}: cases=\{cases} invariant-violations=\{violated} not-equal-to-any-serial-order=\{non_serial} failed=\{failed} cases-with-lock-wait=\{waits} transaction-retries=\{retries} decision-reruns=\{reruns} max-attempts-of-one-transaction=\{max_attempts} max-decision-runs-of-one-transaction=\{max_runs} deadlock-victims=\{deadlocks} cases-with-a-step-that-ran-past-its-stop=\{not_reached}",
    )
    assert_eq(violated + non_serial + failed, 0)
  }
}
