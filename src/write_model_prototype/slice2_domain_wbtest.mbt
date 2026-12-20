///|
/// Slice 2 domain: a parent record and its child records.
///
/// - `close_parent` moves the parent from `open` to `closed` and, in the same interaction, moves
///   every `pending` child of that parent to `cancelled` (a set-target transfer chosen by a
///   predicate over the child rows).
/// - `add_child` appends a `pending` child under a parent that must be `open`.
/// - `reopen_child` moves a `cancelled` child back to `pending` (a row entering the set by
///   update instead of by insert); the parent must be `open`.
///
/// Invariant under test: after both interactions commit, no child is `pending` under a `closed`
/// parent. A violation means the set transfer missed a row.
priv enum AddGuard {
  /// The decision reads the parent with a read declared advisory: no lock, no re-assertion.
  AdvisoryRead
  /// Advisory read, plus a foreign key from child to parent (PostgreSQL then takes
  /// `FOR KEY SHARE` on the parent row when the child is inserted).
  AdvisoryReadWithForeignKey
  /// The decision's read of the parent is a declared fenced read: the framework share-locks the
  /// anchor row and re-asserts the read before the child is inserted.
  FencedAnchorRead
  /// Same declared fenced read, but the framework re-asserts it by writing the anchor row
  /// (write lock and version bump) instead of share-locking it.
  FencedAnchorReadWritten
  /// No decision read. A rule fired by the new child writes the anchor row (a derived counter)
  /// and re-asserts `state = open` in its guard.
  AnchorWriteRule
  /// Negative control: the rule writes the anchor row but has no guard re-asserting its state.
  AnchorWriteRuleWithoutGuard
}

///|
fn AddGuard::tag(self : AddGuard) -> String {
  match self {
    AdvisoryRead => "add: advisory read"
    AdvisoryReadWithForeignKey => "add: advisory read + FK (FOR KEY SHARE)"
    FencedAnchorRead => "add: fenced read of anchor (FOR SHARE)"
    FencedAnchorReadWritten =>
      "add: fenced read of anchor re-asserted by writing it"
    AnchorWriteRule => "add: rule writes anchor + re-asserts"
    AnchorWriteRuleWithoutGuard =>
      "add: rule writes anchor, no re-asserting guard"
  }
}

///|
priv enum CloseShape {
  /// Anchor rule first (its row lock is a separate, earlier statement), then the set update.
  AnchorFirst
  /// Set update first, anchor rule second.
  SetFirst
  /// Rules in the same order as `SetFirst`, but the framework locks every rule target before
  /// the first write, so the anchor row is locked before the set statement anyway.
  SetFirstPrelocked
  /// Anchor update and set update folded into one SQL statement.
  SingleStatement
}

///|
fn CloseShape::tag(self : CloseShape) -> String {
  match self {
    AnchorFirst => "close: anchor lock, then set update"
    SetFirst => "close: set update, then anchor lock"
    SetFirstPrelocked =>
      "close: set rule before anchor rule, anchor pre-locked by the framework"
    SingleStatement => "close: anchor and set in one statement"
  }
}

///|
fn slice2_model(
  add : AddGuard,
  close : CloseShape,
  reopen_anchor~ : Bool = true,
) -> Model {
  let parent_cols = [col_ruled("state", TText, vtext("open"))]
  if add is AnchorWriteRule || add is AnchorWriteRuleWithoutGuard {
    parent_cols.push(col_ruled("child_count", TInt, vint(0L)))
  }
  let entities = [
    EntityDecl::new(
      "Parent",
      "parent",
      parent_cols,
      state_graph=Some({
        column: "state",
        states: ["open", "closed"],
        birth_states: ["open"],
      }),
    ),
    EntityDecl::new(
      "Child",
      "child",
      [
        col_decided("parent_id", TText),
        col_ruled("state", TText, vtext("pending")),
      ],
      state_graph=Some({
        column: "state",
        states: ["pending", "cancelled", "done"],
        birth_states: ["pending"],
      }),
      references=if add is AdvisoryReadWithForeignKey {
        [("parent_id", "Parent")]
      } else {
        []
      },
      indexes=[["parent_id", "state"]],
    ),
    EntityDecl::new("ParentClosure", "parent_closure", [
      col_decided("parent_id", TText),
    ]),
    EntityDecl::new("ChildCompletion", "child_completion", [
      col_decided("child_id", TText),
    ]),
    EntityDecl::new("ChildReopen", "child_reopen", [
      col_decided("child_id", TText),
      col_decided("parent_id", TText),
    ]),
  ]
  let open_guard : Guard = {
    cond: eq(c("host.state"), lit_s("open")),
    code: "parent_closed",
  }
  let close_rule = Rule::new(
    "close_parent",
    host="Parent",
    trigger="ParentClosure",
    target=ById(event_col="parent_id", birth=false),
    missing_code="parent_not_found",
    guards=[
      { cond: eq(c("host.state"), lit_s("open")), code: "parent_not_open", },
    ],
    patch=[("state", lit_s("closed"))],
  )
  let cancel_rule = Rule::new(
    "cancel_pending_children",
    host="Child",
    trigger="ParentClosure",
    target=SetWhere(
      host_fk="parent_id",
      event_key="parent_id",
      where_=eq(c("host.state"), lit_s("pending")),
      anchor="Parent",
    ),
    patch=[("state", lit_s("cancelled"))],
  )
  let rules : Array[Rule] = match close {
    SetFirst | SetFirstPrelocked => [cancel_rule, close_rule]
    _ => [close_rule, cancel_rule]
  }
  if add is AnchorWriteRule || add is AnchorWriteRuleWithoutGuard {
    rules.push(
      Rule::new(
        "count_child",
        host="Parent",
        trigger="Child",
        target=ById(event_col="parent_id", birth=false),
        missing_code="parent_not_found",
        guards=if add is AnchorWriteRule { [open_guard] } else { [] },
        patch=[
          (
            "child_count",
            @core.ScalarExpr::add(c("host.child_count"), lit_i(1L)),
          ),
        ],
      ),
    )
  }
  if reopen_anchor {
    // Fires first: it locks and re-asserts the anchor before the child row changes.
    rules.push(
      Rule::new(
        "reopen_checks_parent",
        host="Parent",
        trigger="ChildReopen",
        target=ById(event_col="parent_id", birth=false),
        missing_code="parent_not_found",
        guards=[open_guard],
      ),
    )
  }
  rules.push(
    Rule::new(
      "reopen_child",
      host="Child",
      trigger="ChildReopen",
      target=ById(event_col="child_id", birth=false),
      missing_code="child_not_found",
      guards=[
        {
          cond: eq(c("host.state"), lit_s("cancelled")),
          code: "child_not_cancelled",
        },
        {
          cond: eq(c("host.parent_id"), c("event.parent_id")),
          code: "child_moved",
        },
      ],
      patch=[("state", lit_s("pending"))],
    ),
  )
  // A row leaving the set: `pending -> done`. It carries no anchor rule; the closed-world check
  // accepts that because its patch provably makes the set predicate false.
  rules.push(
    Rule::new(
      "complete_child",
      host="Child",
      trigger="ChildCompletion",
      target=ById(event_col="child_id", birth=false),
      missing_code="child_not_found",
      guards=[
        {
          cond: eq(c("host.state"), lit_s("pending")),
          code: "child_not_pending",
        },
      ],
      patch=[("state", lit_s("done"))],
    ),
  )
  let add_reads : Array[GuardRead] = match add {
    AdvisoryRead | AdvisoryReadWithForeignKey => [Advisory(entity="Parent")]
    FencedAnchorRead | FencedAnchorReadWritten =>
      [Fenced(entity="Parent", columns=["state"])]
    AnchorWriteRule | AnchorWriteRuleWithoutGuard => []
  }
  let reopen_aborts = ["child_not_found", "child_not_cancelled", "child_moved"]
  if reopen_anchor {
    reopen_aborts.push("parent_not_found")
    reopen_aborts.push("parent_closed")
  }
  let interactions : Array[InteractionDecl] = [
    {
      name: "close_parent",
      appends: ["ParentClosure"],
      guard_reads: [],
      outcomes: ["closed"],
      decision_aborts: [],
      rule_aborts: ["parent_not_found", "parent_not_open"],
    },
    {
      name: "add_child",
      appends: ["Child"],
      guard_reads: add_reads,
      outcomes: ["added"],
      decision_aborts: match add {
        AnchorWriteRule | AnchorWriteRuleWithoutGuard => []
        _ => ["parent_not_found", "parent_closed"]
      },
      rule_aborts: match add {
        AnchorWriteRule => ["parent_not_found", "parent_closed"]
        AnchorWriteRuleWithoutGuard => ["parent_not_found"]
        _ => []
      },
    },
    {
      name: "complete_child",
      appends: ["ChildCompletion"],
      guard_reads: [],
      outcomes: ["completed"],
      decision_aborts: [],
      rule_aborts: ["child_not_found", "child_not_pending"],
    },
    {
      name: "reopen_child",
      appends: ["ChildReopen"],
      guard_reads: if reopen_anchor {
        [Fenced(entity="Child", columns=["parent_id"])]
      } else {
        [Advisory(entity="Child"), Advisory(entity="Parent")]
      },
      outcomes: ["reopened"],
      decision_aborts: ["child_not_found", "parent_closed"],
      rule_aborts: reopen_aborts,
    },
  ]
  { entities, rules, interactions, }
}

///|
const PARENT_ID : String = "parent-1"

///|
async fn decide_close(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  {
    outcome: "closed",
    rows: [
      new_row("ParentClosure", [
        ("id", pay(payload, "closure_id")),
        ("parent_id", pay(payload, "parent_id")),
      ]),
    ],
  }
}

///|
fn child_row(payload : Row) -> NewRow {
  new_row("Child", [
    ("id", pay(payload, "child_id")),
    ("parent_id", pay(payload, "parent_id")),
  ])
}

///|
async fn decide_add_advisory(ctx : Ctx, payload : Row) -> Decision {
  let parent = match
    ctx.read_advisory("Parent", row_text(payload, "parent_id")) {
    Some(p) => p
    None => raise BusinessAbort("parent_not_found")
  }
  if row_text(parent, "state") != "open" {
    raise BusinessAbort("parent_closed")
  }
  { outcome: "added", rows: [child_row(payload)], }
}

///|
async fn decide_add_fenced(ctx : Ctx, payload : Row) -> Decision {
  let parent = match ctx.read_fenced("Parent", row_text(payload, "parent_id")) {
    Some(p) => p
    None => raise BusinessAbort("parent_not_found")
  }
  if row_text(parent, "state") != "open" {
    raise BusinessAbort("parent_closed")
  }
  { outcome: "added", rows: [child_row(payload)], }
}

///|
async fn decide_add_no_read(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  { outcome: "added", rows: [child_row(payload)], }
}

///|
async fn decide_complete(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  {
    outcome: "completed",
    rows: [
      new_row("ChildCompletion", [
        ("id", pay(payload, "reopen_id")),
        ("child_id", pay(payload, "child_id")),
      ]),
    ],
  }
}

///|
/// Reopen with the anchor protocol: the child's `parent_id` is a fenced read (re-asserted by the
/// rule on the child), and the parent state is checked by the rule on the anchor row.
async fn decide_reopen_anchored(ctx : Ctx, payload : Row) -> Decision {
  let child_id = row_text(payload, "child_id")
  let child = match ctx.read_fenced("Child", child_id) {
    Some(ch) => ch
    None => raise BusinessAbort("child_not_found")
  }
  {
    outcome: "reopened",
    rows: [
      new_row("ChildReopen", [
        ("id", pay(payload, "reopen_id")),
        ("child_id", vtext(child_id)),
        ("parent_id", child.get("parent_id").unwrap_or(@driver.SqlValue::Null)),
      ]),
    ],
  }
}

///|
/// Reopen with advisory reads only: checks the parent state in the decision and nowhere else.
async fn decide_reopen_advisory(ctx : Ctx, payload : Row) -> Decision {
  let child_id = row_text(payload, "child_id")
  let child = match ctx.read_advisory("Child", child_id) {
    Some(ch) => ch
    None => raise BusinessAbort("child_not_found")
  }
  let parent_id = row_text(child, "parent_id")
  match ctx.read_advisory("Parent", parent_id) {
    Some(p) =>
      if row_text(p, "state") != "open" {
        raise BusinessAbort("parent_closed")
      }
    None => raise BusinessAbort("parent_closed")
  }
  {
    outcome: "reopened",
    rows: [
      new_row("ChildReopen", [
        ("id", pay(payload, "reopen_id")),
        ("child_id", vtext(child_id)),
        ("parent_id", vtext(parent_id)),
      ]),
    ],
  }
}

///|
/// Close as one SQL statement (not expressible as two rules; written by hand for the experiment).
async fn close_single_statement(
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  parent_id : String,
) -> Report {
  let report = Report::new()
  run_transaction(db, isolation, actor, report, ["parent_not_open"], async fn(
    sql,
  ) {
    report.decision_runs = report.decision_runs + 1
    actor.at("decided")
    let rows = sql.q(
      "WITH p AS (UPDATE parent SET state = 'closed', version = version + 1 WHERE id = $1 AND state = 'open' RETURNING id), moved AS (UPDATE child SET state = 'cancelled', version = version + 1 FROM p WHERE child.parent_id = p.id AND child.state = 'pending' RETURNING child.id) SELECT (SELECT count(*) FROM p) AS closed, (SELECT count(*) FROM moved) AS moved",
      [vtext(parent_id)],
    )
    if row_int(rows[0], "closed") == 0L {
      raise BusinessAbort("parent_not_open")
    }
    actor.note("single statement moved \{row_int(rows[0], "moved")} row(s)")
    "closed"
  })
  actor.finish(report.show())
  report
}
