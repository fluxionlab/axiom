///|
/// Generic deterministic schedule runner.
///
/// A schedule is a list of `(actor index, yield point)` steps. For each step the orchestrator
/// lets that actor run towards the point and waits until one of three observable things
/// happens: the actor parks at the point, the actor finishes, or PostgreSQL reports the actor's
/// backend as blocked on a lock. In the last case the orchestrator moves on and collects the
/// actor's pending report later.
async fn run_schedule(
  monitor : &@driver.DatabaseDriver,
  actors : Array[Actor],
  bodies : Array[async () -> Unit],
  steps : Array[(Int32, String)],
  olog : Array[String],
  ordered_drain~ : Bool = false,
) -> Unit {
  @async.with_task_group(async fn(g) {
    for i = 0; i < actors.length(); i = i + 1 {
      let actor = actors[i]
      let body = bodies[i]
      g.spawn_bg(async fn() {
        actor.arm()
        body()
      })
    }
    let pending : Array[String] = []
    let ended : Array[Bool] = []
    // Actors waiting at their retry gate for the orchestrator.
    let gated : Array[Bool] = []
    for _a in actors {
      pending.push("")
      ended.push(false)
      gated.push(false)
    }
    // Observes actor `i` until it parks at `point`, finishes or blocks. A transaction that was
    // rolled back and waits to retry is released only after every other transaction that is
    // running towards a point has itself parked, finished or blocked.
    async fn observe(i : Int32, point : String) -> String {
      for ;; {
        let state = wait_actor(monitor, actors[i], point)
        if state != "retry" {
          return state
        }
        olog.push(
          "  \{actors[i].name} was rolled back by a retryable conflict; it retries after the other running transactions settle",
        )
        gated[i] = true
        for j = 0; j < actors.length(); j = j + 1 {
          if j == i || ended[j] || gated[j] || pending[j] == "" {
            continue
          }
          let other = observe(j, pending[j])
          if other == "ended" {
            pending[j] = ""
            ended[j] = true
            olog.push("  \{actors[j].name} finished")
          } else if other == "reached" {
            olog.push("  \{actors[j].name} reached '\{pending[j]}'")
            pending[j] = ""
          }
        }
        gated[i] = false
        actors[i].cmds.put("go")
      }
    }

    async fn settle(i : Int32, point : String) -> Unit {
      let state = observe(i, point)
      match state {
        "reached" => {
          pending[i] = ""
          olog.push("  \{actors[i].name} reached '\{point}'")
        }
        "ended" => {
          pending[i] = ""
          ended[i] = true
          olog.push("  \{actors[i].name} finished")
        }
        _ => {
          pending[i] = point
          olog.push(
            "  \{actors[i].name} is blocked on a lock (PostgreSQL pg_blocking_pids)",
          )
        }
      }
    }

    for step in steps {
      let (i, point) = step
      if ended[i] {
        olog.push(
          "step \{actors[i].name} -> '\{point}' skipped: already finished",
        )
        continue
      }
      if pending[i] != "" {
        let earlier = pending[i]
        olog.push(
          "step \{actors[i].name}: collecting earlier run towards '\{earlier}'",
        )
        settle(i, earlier)
        if pending[i] != "" {
          // The actor cannot move before the lock holder does: this order is not reachable.
          olog.push(
            "  ORDER NOT REACHABLE: \{actors[i].name} cannot proceed to '\{point}' while another transaction holds the lock; step deferred",
          )
          continue
        }
        if ended[i] || earlier == point {
          continue
        }
      }
      olog.push("step \{actors[i].name} -> '\{point}'")
      actors[i].cmds.put(point)
      settle(i, point)
    }
    // Ordered drain, used by schedules with more than two transactions: an actor parked at a
    // point is released only when every actor already released towards its end has either
    // finished or is observably blocked, so the order of commits does not depend on timing.
    let mut rounds = 0
    while ordered_drain {
      let mut open = 0
      for i = 0; i < actors.length(); i = i + 1 {
        if !ended[i] {
          open = open + 1
        }
      }
      if open == 0 {
        break
      }
      rounds = rounds + 1
      if rounds > 800 {
        raise HarnessError("drain did not converge")
      }
      let mut progressed = false
      for i = 0; i < actors.length(); i = i + 1 {
        if ended[i] || pending[i] == "" {
          continue
        }
        let earlier = pending[i]
        let state = observe(i, earlier)
        if ended[i] || pending[i] == "" {
          // Settled while another transaction's retry was being ordered.
          progressed = true
          continue
        }
        if state == "blocked" {
          continue
        }
        progressed = true
        if state == "ended" {
          pending[i] = ""
          ended[i] = true
          olog.push("drain: \{actors[i].name} finished")
        } else {
          // Parked at the point it was running to; released below, after the others settle.
          pending[i] = ""
          olog.push("drain: \{actors[i].name} reached '\{earlier}'")
        }
      }
      if progressed {
        continue
      }
      let mut released = false
      for i = 0; i < actors.length(); i = i + 1 {
        if !ended[i] && pending[i] == "" {
          olog.push("drain \{actors[i].name} -> 'end'")
          actors[i].cmds.put("end")
          settle(i, "end")
          released = true
          break
        }
      }
      if !released {
        // Every open actor waits on a lock held by another open actor: wait for PostgreSQL's
        // deadlock detector.
        @async.sleep(50)
      }
    }
    // Drain: release every actor that has not finished, lock holders first.
    rounds = 0
    for ;; {
      let mut open = 0
      for i = 0; i < actors.length(); i = i + 1 {
        if !ended[i] {
          open = open + 1
        }
      }
      if open == 0 {
        break
      }
      rounds = rounds + 1
      if rounds > 400 {
        raise HarnessError("drain did not converge")
      }
      let mut progressed = false
      for i = 0; i < actors.length(); i = i + 1 {
        if ended[i] {
          continue
        }
        if pending[i] != "" {
          let earlier = pending[i]
          let state = wait_actor(monitor, actors[i], earlier)
          if state == "blocked" {
            continue
          }
          progressed = true
          pending[i] = ""
          if state == "ended" {
            ended[i] = true
            olog.push("drain: \{actors[i].name} finished")
            continue
          }
          olog.push("drain: \{actors[i].name} reached '\{earlier}'")
        }
        olog.push("drain \{actors[i].name} -> 'end'")
        actors[i].cmds.put("end")
        settle(i, "end")
        progressed = true
      }
      if !progressed {
        // Every open actor waits on a lock held by another open actor: PostgreSQL resolves
        // this by its deadlock detector. Wait for that observable outcome.
        @async.sleep(50)
      }
    }
  })
}

///|
/// Waits until the actor reports `point`, finishes, or is observed lock-blocked.
async fn wait_actor(
  monitor : &@driver.DatabaseDriver,
  actor : Actor,
  point : String,
) -> String {
  let mut waited = 0
  while waited < 30000 {
    match actor.reports.try_get() {
      Some(p) =>
        if p == "retry" {
          return "retry"
        } else if p == point && point != "end" {
          return "reached"
        } else if p == "end" {
          return "ended"
        } else {
          raise HarnessError(
            "actor \{actor.name} reported '\{p}' while '\{point}' was expected",
          )
        }
      None => ()
    }
    if actor.pid != 0L {
      let rows = monitor.query(
        "SELECT cardinality(pg_blocking_pids($1::int)) AS n",
        [@driver.SqlValue::Int(actor.pid)],
      )
      let n = match rows[0].get("n") {
        Some(v) => v.as_int().unwrap_or(0L)
        None => 0L
      }
      if n > 0L {
        // Re-check the report queue once: the actor may have been unblocked in between.
        match actor.reports.try_get() {
          Some(p) =>
            if p == "retry" {
              return "retry"
            } else if p == point && point != "end" {
              return "reached"
            } else if p == "end" {
              return "ended"
            } else {
              raise HarnessError(
                "actor \{actor.name} reported '\{p}' while '\{point}' was expected",
              )
            }
          None => return "blocked"
        }
      }
    }
    @async.sleep(2)
    waited = waited + 2
  }
  raise HarnessError(
    "actor \{actor.name} neither progressed nor blocked within 30s",
  )
}
