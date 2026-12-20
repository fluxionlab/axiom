///|
/// What a transaction other than the close does in a three-transaction schedule of slice 2.
priv enum Other3 {
  /// Appends a new pending child with this id under the parent being closed.
  AddChild(String)
  /// Moves the existing cancelled child `child-0` back to pending (anchor protocol).
  ReopenChild
}

///|
fn Other3::label(self : Other3) -> String {
  match self {
    AddChild(id) => "add(\{id})"
    ReopenChild => "reopen(child-0)"
  }
}

///|
/// Serial reference for slice 2 with three transactions. Transaction 0 is the close.
fn slice2_ref(others : Array[Other3], order : Array[Int32]) -> String {
  let mut reopens = false
  for o in others {
    if o is ReopenChild {
      reopens = true
    }
  }
  let mut parent = "open"
  let mut first = if reopens { "cancelled" } else { "pending" }
  let added : Map[String, String] = Map([])
  let statuses = ["", "", ""]
  for i in order {
    if i == 0 {
      parent = "closed"
      if first == "pending" {
        first = "cancelled"
      }
      for id, state in added {
        if state == "pending" {
          added[id] = "cancelled"
        }
      }
      statuses[0] = "committed:closed"
    } else {
      match others[i - 1] {
        AddChild(id) =>
          if parent == "closed" {
            statuses[i] = "aborted:parent_closed"
          } else {
            added[id] = "pending"
            statuses[i] = "committed:added"
          }
        ReopenChild =>
          if parent == "closed" {
            statuses[i] = "aborted:parent_closed"
          } else {
            first = "pending"
            statuses[i] = "committed:reopened"
          }
      }
    }
  }
  let mut text = "parent=\{parent} child-0=\{first}"
  for id in ["child-new-1", "child-new-2"] {
    text = text + " \{id}=\{added.get(id).unwrap_or("absent")}"
  }
  text + " A=\{statuses[0]} B=\{statuses[1]} C=\{statuses[2]}"
}

///|
fn slice2_three_schedules() -> Array[(String, Array[(Int32, String)])] {
  [
    (
      "B writes (uncommitted); the close and C queue behind it; B commits",
      [(1, "written"), (0, "end"), (2, "end"), (1, "end")],
    ),
    (
      "B and C decide; the close runs to commit; B and C continue",
      [(1, "decided"), (2, "decided"), (0, "end"), (1, "end"), (2, "end")],
    ),
    (
      "the close applies its first step (the anchor row); B and C run; the close continues",
      [(0, "rule:close_parent"), (1, "end"), (2, "end"), (0, "end")],
    ),
    (
      "the close decides (snapshot taken, nothing locked); B commits; the close continues; C runs",
      [(0, "decided"), (1, "end"), (0, "end"), (2, "end")],
    ),
    (
      "B commits; the close decides; C commits; the close continues",
      [(1, "end"), (0, "decided"), (2, "end"), (0, "end")],
    ),
    (
      "all three decide; B, the close and C continue in that order",
      [
        (0, "decided"),
        (1, "decided"),
        (2, "decided"),
        (1, "end"),
        (0, "end"),
        (2, "end"),
      ],
    ),
  ]
}

///|
async fn slice2_three_case(
  admin : &@driver.DatabaseDriver,
  drivers : Array[&@driver.DatabaseDriver],
  model : Model,
  add : AddGuard,
  others : Array[Other3],
  isolations : (String, Array[Isolation]),
  schedule : (String, Array[(Int32, String)]),
) -> (Int64, String, Array[Report]) {
  let mut reopens = false
  for o in others {
    if o is ReopenChild {
      reopens = true
    }
  }
  seed_slice2(admin, model, if reopens { "cancelled" } else { "pending" })
  let traces : Array[Array[String]] = [[], [], []]
  let actors = [
    Actor::new("A", traces[0]),
    Actor::new("B", traces[1]),
    Actor::new("C", traces[2]),
  ]
  for actor in actors {
    actor.park_on_retry = true
  }
  let reports = [Report::new(), Report::new(), Report::new()]
  let bodies : Array[async () -> Unit] = [
    async fn() {
      let payload : Row = Map([])
      payload["closure_id"] = vtext("closure-1")
      payload["parent_id"] = vtext(PARENT_ID)
      reports[0] = dispatch_returning(
        model,
        drivers[0],
        isolations.1[0],
        actors[0],
        "close_parent",
        payload,
        decide_close,
      )
    },
  ]
  for i = 1; i <= 2; i = i + 1 {
    let other = others[i - 1]
    let actor = actors[i]
    let db = drivers[i]
    let iso = isolations.1[i]
    bodies.push(async fn() {
      let payload : Row = Map([])
      payload["parent_id"] = vtext(PARENT_ID)
      payload["reopen_id"] = vtext("reopen-\{actor.name}")
      reports[i] = match other {
        ReopenChild => {
          payload["child_id"] = vtext("child-0")
          dispatch_returning(
            model, db, iso, actor, "reopen_child", payload, decide_reopen_anchored,
          )
        }
        AddChild(id) => {
          payload["child_id"] = vtext(id)
          match add {
            AdvisoryRead | AdvisoryReadWithForeignKey =>
              dispatch_returning(
                model, db, iso, actor, "add_child", payload, decide_add_advisory,
              )
            FencedAnchorRead =>
              dispatch_returning(
                model, db, iso, actor, "add_child", payload, decide_add_fenced,
              )
            FencedAnchorReadWritten =>
              dispatch_returning(
                model,
                db,
                iso,
                actor,
                "add_child",
                payload,
                decide_add_fenced,
                fenced_write=true,
              )
            AnchorWriteRule | AnchorWriteRuleWithoutGuard =>
              dispatch_returning(
                model, db, iso, actor, "add_child", payload, decide_add_no_read,
              )
          }
        }
      }
    })
  }
  let olog : Array[String] = []
  run_schedule(admin, actors, bodies, schedule.1, olog, ordered_drain=true)
  let missed_rows = db_rows(
    admin,
    "SELECT count(*) AS n FROM child c JOIN parent p ON p.id = c.parent_id WHERE p.state = 'closed' AND c.state = 'pending'",
    [],
  )
  let missed = row_int(missed_rows[0], "n")
  let parent = db_rows(admin, "SELECT state FROM parent WHERE id = $1", [
    vtext(PARENT_ID),
  ])
  let mut observed = "parent=\{row_text(parent[0], "state")}"
  for id in ["child-0", "child-new-1", "child-new-2"] {
    let rows = db_rows(admin, "SELECT state FROM child WHERE id = $1", [
      vtext(id),
    ])
    observed = observed +
      " \{id}=\{if rows.length() == 0 { "absent" } else { row_text(rows[0], "state") }}"
  }
  observed = observed +
    " A=\{reports[0].status} B=\{reports[1].status} C=\{reports[2].status}"
  let matching : Array[String] = []
  for order in permutations(3) {
    if slice2_ref(others, order) == observed {
      matching.push(order.map(actor_name).join(","))
    }
  }
  matching.sort()
  let serial = if matching.length() == 0 { "NONE" } else { matching.join("=") }
  let mut blocked = false
  for line in olog {
    if line.contains("is blocked") {
      blocked = true
    }
  }
  let head = "\{add.tag()} | A=close B=\{others[0].label()} C=\{others[1].label()} | \{isolations.0} | \{schedule.0}"
  println("CASE three | \{head}")
  for line in olog {
    println("  " + line)
  }
  for t in traces {
    for line in t {
      println("    " + line)
    }
  }
  println("  observed: " + observed)
  println(
    "RESULT three | \{head} | A: \{reports[0].show()} | B: \{reports[1].show()} | C: \{reports[2].show()} | lock-wait=\{blocked} | pending-children-under-closed-parent=\{missed} | equals-serial=\{serial} | steps-that-ran-past-their-stop=\{ran_past(olog)}",
  )
  (missed, serial, reports)
}

///|
/// Slice 2 with three transactions (not exhaustive): one close raced against two transactions
/// that each move a row into the set the close transfers.
async test "slice2 three transactions" {
  @driver.with_isolated_pg_db("wm_s2x3", max_connections=2, async fn(pg) {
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
    let _ = d0.execute("SET deadlock_timeout = '10s'", [])
    let _ = d1.execute("SET deadlock_timeout = '250ms'", [])
    let _ = d2.execute("SET deadlock_timeout = '3s'", [])
    let drivers = [d0, d1, d2]
    let isolations : Array[(String, Array[Isolation])] = [
      ("A=RC B=RC C=RC", [RC, RC, RC]),
      ("A=SER B=SER C=SER", [SER, SER, SER]),
      ("A=SER B=RC C=RC", [SER, RC, RC]),
      ("A=RC B=SER C=SER", [RC, SER, SER]),
      ("A=RC B=SER C=RC", [RC, SER, RC]),
    ]
    let guards = [
      AnchorWriteRule,
      FencedAnchorReadWritten,
      FencedAnchorRead,
      AdvisoryRead,
    ]
    let pairs : Array[Array[Other3]] = [
      [AddChild("child-new-1"), AddChild("child-new-2")],
      [AddChild("child-new-1"), ReopenChild],
    ]
    for add in guards {
      ddl(
        admin, "DROP TABLE IF EXISTS child_completion, child_reopen, parent_closure, child, parent CASCADE",
      )
      let model = slice2_model(add, AnchorFirst)
      let compiles = model.compile().length() == 0
      create_tables(admin, model)
      for others in pairs {
        for iso in isolations {
          let mut cases = 0
          let mut with_missed = 0
          let mut non_serial = 0
          let mut failed = 0
          let mut retries = 0
          for schedule in slice2_three_schedules() {
            let (missed, serial, reports) = slice2_three_case(
              admin, drivers, model, add, others, iso, schedule,
            )
            cases = cases + 1
            if missed > 0L {
              with_missed = with_missed + 1
            }
            if serial == "NONE" {
              non_serial = non_serial + 1
            }
            for r in reports {
              if r.status.has_prefix("failed") {
                failed = failed + 1
              }
              retries = retries + (r.attempts - 1)
            }
          }
          println(
            "SUMMARY three | \{add.tag()} | A=close B=\{others[0].label()} C=\{others[1].label()} | \{iso.0} | model-compiles=\{compiles} | schedules=\{cases} schedules-with-missed-row=\{with_missed} not-equal-to-any-serial-order=\{non_serial} failed=\{failed} transaction-retries=\{retries}",
          )
          if add is AnchorWriteRule {
            assert_eq(with_missed + non_serial + failed, 0)
          }
        }
      }
    }
  })
}
