///|
priv enum Scenario {
  /// B appends a new pending child under the parent that A closes.
  AddUnderSameParent
  /// Control: B appends a child under a different parent.
  AddUnderOtherParent
  /// The same control with 5000 parent rows, so that a parent is found through its index.
  AddUnderOtherParentLargeTable
  /// B moves an existing cancelled child of the parent back to pending.
  ReopenAnchored
  ReopenAdvisory
  /// B moves an existing pending child of the parent to done (a row leaving the set).
  CompleteLeavesSet
}

///|
fn Scenario::tag(self : Scenario) -> String {
  match self {
    AddUnderSameParent => "insert enters set"
    AddUnderOtherParent => "control: insert under another parent"
    AddUnderOtherParentLargeTable =>
      "control: insert under another parent (5000 parent rows)"
    ReopenAnchored => "update enters set (reopen: anchor rule re-asserts)"
    ReopenAdvisory => "update enters set (reopen: advisory reads only)"
    CompleteLeavesSet => "update leaves set (complete: no anchor involvement)"
  }
}

///|
async fn seed_slice2(
  admin : &@driver.DatabaseDriver,
  model : Model,
  first_child_state : String,
  filler_parents~ : Int32 = 50,
) -> Unit {
  truncate_tables(admin, model)
  let has_count = match model.entity("Parent") {
    Some(p) => !(p.col("child_count") is None)
    None => false
  }
  let parent_cols = if has_count {
    "id, version, state, child_count"
  } else {
    "id, version, state"
  }
  let parent_vals = if has_count { ", 0, 'open', 0" } else { ", 0, 'open'" }
  ddl(
    admin,
    "INSERT INTO parent (" +
    parent_cols +
    ") SELECT 'filler-' || g" +
    parent_vals +
    " FROM generate_series(1, " +
    filler_parents.to_string() +
    ") AS g",
  )
  ddl(
    admin,
    "INSERT INTO parent (" +
    parent_cols +
    ") VALUES ('" +
    PARENT_ID +
    "'" +
    parent_vals +
    ")",
  )
  ddl(
    admin, "INSERT INTO child (id, version, parent_id, state) SELECT 'filler-' || p || '-' || k, 0, 'filler-' || p, CASE WHEN k % 2 = 0 THEN 'pending' ELSE 'done' END FROM generate_series(1, 50) AS p, generate_series(1, 20) AS k",
  )
  ddl(
    admin,
    "INSERT INTO child (id, version, parent_id, state) VALUES ('child-0', 0, '" +
    PARENT_ID +
    "', '" +
    first_child_state +
    "')",
  )
  ddl(admin, "ANALYZE parent")
  ddl(admin, "ANALYZE child")
}

///|
priv struct Slice2Tally {
  mut cases : Int32
  mut missed : Int32
  mut non_serial : Int32
  mut failed : Int32
  mut retries : Int32
  mut not_reachable : Int32
}

///|
fn slice2_schedules(
  first_close_rule : String,
) -> Array[(String, Array[(Int32, String)])] {
  [
    ("serial close,other", [(0, "end"), (1, "end")]),
    ("serial other,close", [(1, "end"), (0, "end")]),
    (
      "other decides; close runs to commit; other continues",
      [(1, "decided"), (0, "end"), (1, "end")],
    ),
    (
      "other writes (uncommitted); close runs; other commits",
      [(1, "written"), (0, "end"), (1, "end")],
    ),
    (
      "close writes (uncommitted); other runs; close commits",
      [(0, "written"), (1, "end"), (0, "end")],
    ),
    (
      "close applies its first step; other runs to commit; close continues",
      [(0, first_close_rule), (1, "end"), (0, "end")],
    ),
    (
      "close begins and decides (snapshot taken, nothing locked); other runs to commit; close continues",
      [(0, "decided"), (1, "end"), (0, "end")],
    ),
    (
      "both decide; close commits first",
      [(0, "decided"), (1, "decided"), (0, "end"), (1, "end")],
    ),
    (
      "both decide; other commits first",
      [(0, "decided"), (1, "decided"), (1, "end"), (0, "end")],
    ),
  ]
}

///|
async fn slice2_case(
  admin : &@driver.DatabaseDriver,
  da : &@driver.DatabaseDriver,
  dbb : &@driver.DatabaseDriver,
  scenario : Scenario,
  add : AddGuard,
  close : CloseShape,
  iso_close : Isolation,
  iso_other : Isolation,
  schedule : (String, Array[(Int32, String)]),
  tally : Slice2Tally,
) -> Unit {
  let reopen_anchor = !(scenario is ReopenAdvisory)
  let model = slice2_model(add, close, reopen_anchor~)
  let compiles = match close {
    SingleStatement => "n/a (hand-written SQL, not rules)"
    _ => if model.compile().length() == 0 { "true" } else { "false" }
  }
  let reopening = scenario is ReopenAnchored || scenario is ReopenAdvisory
  seed_slice2(
    admin,
    model,
    if reopening {
      "cancelled"
    } else {
      "pending"
    },
    filler_parents=if scenario is AddUnderOtherParentLargeTable {
      5000
    } else {
      50
    },
  )
  let ta : Array[String] = []
  let tb : Array[String] = []
  let a = Actor::new("close", ta)
  let b = Actor::new("other", tb)
  let reports : Array[Report] = [Report::new(), Report::new()]
  let olog : Array[String] = []
  let close_payload : Row = Map([])
  close_payload["closure_id"] = vtext("closure-1")
  close_payload["parent_id"] = vtext(PARENT_ID)
  let other_payload : Row = Map([])
  other_payload["child_id"] = vtext(
    if reopening || scenario is CompleteLeavesSet {
      "child-0"
    } else {
      "child-new"
    },
  )
  other_payload["reopen_id"] = vtext("reopen-1")
  other_payload["parent_id"] = vtext(
    if scenario is AddUnderOtherParent ||
      scenario is AddUnderOtherParentLargeTable {
      "filler-1"
    } else {
      PARENT_ID
    },
  )
  run_schedule(
    admin,
    [a, b],
    [
      async fn() {
        reports[0] = match close {
          AnchorFirst | SetFirstPrelocked =>
            dispatch_returning(
              model, da, iso_close, a, "close_parent", close_payload, decide_close,
            )
          SetFirst =>
            dispatch_returning(
              model,
              da,
              iso_close,
              a,
              "close_parent",
              close_payload,
              decide_close,
              prelock=false,
            )
          SingleStatement => close_single_statement(da, iso_close, a, PARENT_ID)
        }
      },
      async fn() {
        reports[1] = match scenario {
          ReopenAnchored =>
            dispatch_returning(
              model, dbb, iso_other, b, "reopen_child", other_payload, decide_reopen_anchored,
            )
          ReopenAdvisory =>
            dispatch_returning(
              model, dbb, iso_other, b, "reopen_child", other_payload, decide_reopen_advisory,
            )
          CompleteLeavesSet =>
            dispatch_returning(
              model, dbb, iso_other, b, "complete_child", other_payload, decide_complete,
            )
          _ =>
            match add {
              AdvisoryRead | AdvisoryReadWithForeignKey =>
                dispatch_returning(
                  model, dbb, iso_other, b, "add_child", other_payload, decide_add_advisory,
                )
              FencedAnchorRead =>
                dispatch_returning(
                  model, dbb, iso_other, b, "add_child", other_payload, decide_add_fenced,
                )
              FencedAnchorReadWritten =>
                dispatch_returning(
                  model,
                  dbb,
                  iso_other,
                  b,
                  "add_child",
                  other_payload,
                  decide_add_fenced,
                  fenced_write=true,
                )
              AnchorWriteRule | AnchorWriteRuleWithoutGuard =>
                dispatch_returning(
                  model, dbb, iso_other, b, "add_child", other_payload, decide_add_no_read,
                )
            }
        }
      },
    ],
    schedule.1,
    olog,
  )
  let missed_rows = db_rows(
    admin,
    "SELECT count(*) AS n FROM child c JOIN parent p ON p.id = c.parent_id WHERE p.state = 'closed' AND c.state = 'pending'",
    [],
  )
  let missed = row_int(missed_rows[0], "n")
  let parent = db_rows(admin, "SELECT state FROM parent WHERE id = $1", [
    vtext(PARENT_ID),
  ])
  let first = db_rows(admin, "SELECT state FROM child WHERE id = 'child-0'", [])
  let added = db_rows(admin, "SELECT state FROM child WHERE id = 'child-new'", [])
  let observed = "parent=\{row_text(parent[0], "state")} child-0=\{row_text(first[0], "state")} child-new=\{if added.length() == 0 { "absent" } else { row_text(added[0], "state") }} close=\{reports[0].status} other=\{reports[1].status}"
  let (serial_close_first, serial_other_first) = match scenario {
    AddUnderSameParent =>
      (
        "parent=closed child-0=cancelled child-new=absent close=committed:closed other=aborted:parent_closed",
        "parent=closed child-0=cancelled child-new=cancelled close=committed:closed other=committed:added",
      )
    AddUnderOtherParent | AddUnderOtherParentLargeTable =>
      (
        "parent=closed child-0=cancelled child-new=pending close=committed:closed other=committed:added",
        "parent=closed child-0=cancelled child-new=pending close=committed:closed other=committed:added",
      )
    CompleteLeavesSet =>
      (
        "parent=closed child-0=cancelled child-new=absent close=committed:closed other=aborted:child_not_pending",
        "parent=closed child-0=done child-new=absent close=committed:closed other=committed:completed",
      )
    _ =>
      (
        "parent=closed child-0=cancelled child-new=absent close=committed:closed other=aborted:parent_closed",
        "parent=closed child-0=cancelled child-new=absent close=committed:closed other=committed:reopened",
      )
  }
  let serial = if observed == serial_close_first &&
    observed == serial_other_first {
    "either"
  } else if observed == serial_close_first {
    "close,other"
  } else if observed == serial_other_first {
    "other,close"
  } else {
    "NONE"
  }
  let mut blocked = false
  let mut not_reachable = false
  for line in olog {
    if line.contains("is blocked") {
      blocked = true
    }
    if line.contains("ORDER NOT REACHABLE") {
      not_reachable = true
    }
  }
  tally.cases = tally.cases + 1
  if missed > 0L {
    tally.missed = tally.missed + 1
  }
  if serial == "NONE" {
    tally.non_serial = tally.non_serial + 1
  }
  if reports[0].status.has_prefix("failed") ||
    reports[1].status.has_prefix("failed") {
    tally.failed = tally.failed + 1
  }
  if not_reachable {
    tally.not_reachable = tally.not_reachable + 1
  }
  tally.retries = tally.retries +
    (reports[0].attempts - 1) +
    (reports[1].attempts - 1)
  let guard_tag = match scenario {
    ReopenAnchored | ReopenAdvisory | CompleteLeavesSet => "-"
    _ => add.tag()
  }
  let head = "\{scenario.tag()} | \{guard_tag} | \{close.tag()} | close=\{iso_close.tag()} other=\{iso_other.tag()} | \{schedule.0}"
  println("CASE \{head}")
  for line in olog {
    println("  " + line)
  }
  for line in ta {
    println("    " + line)
  }
  for line in tb {
    println("    " + line)
  }
  println("  observed: " + observed)
  println(
    "RESULT \{head} | close: \{reports[0].show()} | other: \{reports[1].show()} | lock-wait=\{blocked} | order-as-written-reachable=\{!not_reachable} | model-compiles=\{compiles} | pending-children-under-closed-parent=\{missed} | equals-serial=\{serial}",
  )
}

///|
async fn slice2_group(
  admin : &@driver.DatabaseDriver,
  da : &@driver.DatabaseDriver,
  dbb : &@driver.DatabaseDriver,
  scenario : Scenario,
  add : AddGuard,
  close : CloseShape,
  iso_close : Isolation,
  iso_other : Isolation,
) -> Slice2Tally {
  let tally : Slice2Tally = {
    cases: 0,
    missed: 0,
    non_serial: 0,
    failed: 0,
    retries: 0,
    not_reachable: 0,
  }
  let first = match close {
    AnchorFirst => "rule:close_parent"
    SetFirst | SetFirstPrelocked => "rule:cancel_pending_children"
    SingleStatement => "decided"
  }
  for schedule in slice2_schedules(first) {
    slice2_case(
      admin, da, dbb, scenario, add, close, iso_close, iso_other, schedule, tally,
    )
  }
  let guard_tag = match scenario {
    ReopenAnchored | ReopenAdvisory | CompleteLeavesSet => "-"
    _ => add.tag()
  }
  let compiles = match close {
    SingleStatement => "n/a (hand-written SQL, not rules)"
    _ =>
      if slice2_model(add, close, reopen_anchor=!(scenario is ReopenAdvisory))
        .compile()
        .length() ==
        0 {
        "true"
      } else {
        "false"
      }
  }
  println(
    "SUMMARY \{scenario.tag()} | \{guard_tag} | \{close.tag()} | close=\{iso_close.tag()} other=\{iso_other.tag()} | model-compiles=\{compiles} | schedules=\{tally.cases} schedules-with-missed-row=\{tally.missed} not-equal-to-any-serial-order=\{tally.non_serial} failed=\{tally.failed} transaction-retries=\{tally.retries} orders-not-reachable=\{tally.not_reachable}",
  )
  tally
}

///|
test "slice2 compile evidence: set-target rule and its anchor" {
  // The reopen rule without the guard that ties the child's own parent to the locked anchor.
  let untied = slice2_model(AnchorWriteRule, AnchorFirst)
  let untied_rules : Array[Rule] = []
  for r in untied.rules {
    if r.name == "reopen_child" {
      untied_rules.push({ ..r, guards: [r.guards[0]], })
    } else {
      untied_rules.push(r)
    }
  }
  let untied_interactions : Array[InteractionDecl] = []
  for i in untied.interactions {
    if i.name == "reopen_child" {
      untied_interactions.push({
        ..i,
        rule_aborts: i.rule_aborts.filter(fn(code) { code != "child_moved" }),
      })
    } else {
      untied_interactions.push(i)
    }
  }
  let variants : Array[(String, Model)] = [
    (
      "new row writes the anchor (rule) + anchor first",
      slice2_model(AnchorWriteRule, AnchorFirst),
    ),
    (
      "new row only reads the anchor under a share lock (fenced read) + anchor first",
      slice2_model(FencedAnchorRead, AnchorFirst),
    ),
    ("advisory read + anchor first", slice2_model(AdvisoryRead, AnchorFirst)),
    (
      "advisory read + foreign key + anchor first",
      slice2_model(AdvisoryReadWithForeignKey, AnchorFirst),
    ),
    (
      "new row writes the anchor, but the rule has no guard re-asserting the anchor state",
      slice2_model(AnchorWriteRuleWithoutGuard, AnchorFirst),
    ),
    (
      "new row writes the anchor + set update before anchor",
      slice2_model(AnchorWriteRule, SetFirst),
    ),
    (
      "new row writes the anchor + reopen without anchor rule",
      slice2_model(AnchorWriteRule, AnchorFirst, reopen_anchor=false),
    ),
    (
      "new row writes the anchor + reopen whose guard does not tie the child to the anchor",
      { ..untied, rules: untied_rules, interactions: untied_interactions, },
    ),
  ]
  let counts : Array[Int32] = []
  for v in variants {
    counts.push(print_compile(v.0, v.1))
  }
  assert_eq(counts[0], 0)
  for idx = 1; idx < counts.length(); idx = idx + 1 {
    assert_true(counts[idx] > 0)
  }
}

///|
async test "slice2 matrix: set-target transfer raced against a row entering the set" {
  @driver.with_isolated_pg_db("wm_s2", max_connections=2, async fn(pg) {
    let admin : &@driver.DatabaseDriver = pg
    let pa = @driver.PostgresDriver::open(pg.url(), max_connections=1)
    let pb = @driver.PostgresDriver::open(pg.url(), max_connections=1)
    let da : &@driver.DatabaseDriver = pa
    let dbb : &@driver.DatabaseDriver = pb
    defer @async.protect_from_cancel(async fn() {
      da.close() catch {
        _ => ()
      }
      dbb.close() catch {
        _ => ()
      }
    })
    let combos : Array[(Isolation, Isolation)] = [
      (RC, RC),
      (SER, SER),
      (SER, RC),
      (RC, SER),
    ]
    let shapes : Array[(AddGuard, CloseShape)] = [
      (AdvisoryRead, AnchorFirst),
      (AdvisoryReadWithForeignKey, AnchorFirst),
      (FencedAnchorRead, AnchorFirst),
      (FencedAnchorReadWritten, AnchorFirst),
      (AnchorWriteRule, AnchorFirst),
      (AnchorWriteRuleWithoutGuard, AnchorFirst),
      (FencedAnchorRead, SetFirst),
      (AnchorWriteRule, SetFirst),
      (AnchorWriteRule, SetFirstPrelocked),
      (FencedAnchorRead, SingleStatement),
      (AnchorWriteRule, SingleStatement),
    ]
    let mut current = ""
    for shape in shapes {
      for combo in combos {
        // Tables differ between model variants (foreign key, counter column): recreate them.
        let key = shape.0.tag()
        if key != current {
          ddl(
            admin, "DROP TABLE IF EXISTS child_completion, child_reopen, parent_closure, child, parent CASCADE",
          )
          create_tables(admin, slice2_model(shape.0, shape.1))
          current = key
        }
        let _ = slice2_group(
          admin,
          da,
          dbb,
          AddUnderSameParent,
          shape.0,
          shape.1,
          combo.0,
          combo.1,
        )
      }
    }
    // Control for predicate-lock granularity under Serializable.
    ddl(
      admin, "DROP TABLE IF EXISTS child_completion, child_reopen, parent_closure, child, parent CASCADE",
    )
    create_tables(admin, slice2_model(AdvisoryRead, AnchorFirst))
    let _ = slice2_group(
      admin,
      da,
      dbb,
      AddUnderOtherParent,
      AdvisoryRead,
      AnchorFirst,
      SER,
      SER,
    )
    // The same control for the recommended configuration, in which the appender also writes
    // its own (other) parent row.
    ddl(
      admin, "DROP TABLE IF EXISTS child_completion, child_reopen, parent_closure, child, parent CASCADE",
    )
    create_tables(admin, slice2_model(AnchorWriteRule, AnchorFirst))
    for combo in combos {
      let _ = slice2_group(
        admin,
        da,
        dbb,
        AddUnderOtherParent,
        AnchorWriteRule,
        AnchorFirst,
        combo.0,
        combo.1,
      )
    }
    let plan = db_rows(
      admin,
      "EXPLAIN SELECT * FROM parent WHERE id = 'parent-1' FOR NO KEY UPDATE",
      [],
    )
    println("PLAN parent lookup with 51 parent rows:")
    for line in plan {
      println("  " + row_text(line, "QUERY PLAN"))
    }
    let _ = slice2_group(
      admin,
      da,
      dbb,
      AddUnderOtherParentLargeTable,
      AnchorWriteRule,
      AnchorFirst,
      SER,
      SER,
    )
    let plan_large = db_rows(
      admin,
      "EXPLAIN SELECT * FROM parent WHERE id = 'parent-1' FOR NO KEY UPDATE",
      [],
    )
    println("PLAN parent lookup with 5001 parent rows:")
    for line in plan_large {
      println("  " + row_text(line, "QUERY PLAN"))
    }
    // Rows entering the set by update.
    ddl(
      admin, "DROP TABLE IF EXISTS child_completion, child_reopen, parent_closure, child, parent CASCADE",
    )
    create_tables(admin, slice2_model(AnchorWriteRule, AnchorFirst))
    for scenario in [ReopenAdvisory, ReopenAnchored, CompleteLeavesSet] {
      for combo in combos {
        let _ = slice2_group(
          admin,
          da,
          dbb,
          scenario,
          AnchorWriteRule,
          AnchorFirst,
          combo.0,
          combo.1,
        )
      }
    }
  })
}
