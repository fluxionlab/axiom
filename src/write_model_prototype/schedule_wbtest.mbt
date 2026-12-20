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
  steps : Array[(Int, String)],
  olog : Array[String],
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
    for _a in actors {
      pending.push("")
      ended.push(false)
    }
    async fn settle(i : Int, point : String) -> Unit {
      let state = wait_actor(monitor, actors[i], point)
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
          olog.push("  \{actors[i].name} is blocked on a lock (PostgreSQL pg_blocking_pids)")
        }
      }
    }

    for step in steps {
      let (i, point) = step
      if ended[i] {
        olog.push("step \{actors[i].name} -> '\{point}' skipped: already finished")
        continue
      }
      if pending[i] != "" {
        let earlier = pending[i]
        olog.push("step \{actors[i].name}: collecting earlier run towards '\{earlier}'")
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
    // Drain: release every actor that has not finished, lock holders first.
    let mut rounds = 0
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
      if rounds > 8 {
        raise HarnessError("drain did not converge")
      }
      for i = 0; i < actors.length(); i = i + 1 {
        if ended[i] {
          continue
        }
        if pending[i] != "" {
          let earlier = pending[i]
          settle(i, earlier)
          if pending[i] != "" || ended[i] || earlier == "end" {
            continue
          }
        }
        olog.push("drain \{actors[i].name} -> 'end'")
        actors[i].cmds.put("end")
        settle(i, "end")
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
        if p == point && point != "end" {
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
      ) catch {
        e => {
          println("MONITOR QUERY FAILED: " + err_text(e))
          raise e
        }
      }
      let n = match rows[0].get("n") {
        Some(v) => v.as_int().unwrap_or(0L)
        None => 0L
      }
      if n > 0L {
        // Re-check the report queue once: the actor may have been unblocked in between.
        match actor.reports.try_get() {
          Some(p) =>
            if p == point && point != "end" {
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
  raise HarnessError("actor \{actor.name} neither progressed nor blocked within 30s")
}

