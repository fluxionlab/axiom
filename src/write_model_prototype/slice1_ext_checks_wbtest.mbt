///|
/// One transaction of a schedule with any number of transactions.
priv struct Turn {
  op : Op
  isolation : Isolation
  /// Index of the connection the transaction runs on.
  conn : Int32
}

///|
fn permutations(n : Int32) -> Array[Array[Int32]] {
  if n == 0 {
    return [[]]
  }
  let out : Array[Array[Int32]] = []
  for shorter in permutations(n - 1) {
    for at = 0; at <= shorter.length(); at = at + 1 {
      let p : Array[Int32] = []
      for i = 0; i < shorter.length(); i = i + 1 {
        if i == at {
          p.push(n - 1)
        }
        p.push(shorter[i])
      }
      if at == shorter.length() {
        p.push(n - 1)
      }
      out.push(p)
    }
  }
  out
}

///|
const ACTOR_NAMES : String = "ABCDEFGH"

///|
fn actor_name(i : Int32) -> String {
  ACTOR_NAMES.to_array()[i].to_string()
}

///|
/// Number of steps that asked a transaction to stop at a point before its end and did not get
/// that: the transaction finished instead (it never passed that point again), or had already
/// finished. The situation such a step was written for was not reached.
fn ran_past(olog : Array[String]) -> Int32 {
  let mut n = 0
  let mut open = false
  for line in olog {
    if line.has_prefix("step ") {
      let stops_early = line.contains(" -> '") && !line.contains(" -> 'end'")
      if stops_early && line.contains("skipped") {
        n = n + 1
      }
      open = stops_early && !line.contains("skipped")
    } else if open && line.has_suffix(" finished") {
      n = n + 1
      open = false
    }
  }
  n
}

///|
priv struct MultiResult {
  reports : Array[Report]
  violations : Array[String]
  /// Every serial order the observed result equals, or `NONE`; empty when not checked.
  serial : String
  lock_wait : Bool
  /// Transactions PostgreSQL aborted as deadlock victims (each was retried).
  deadlocks : Int32
  /// See `ran_past`.
  ran_past : Int32
}

///|
/// Runs one schedule of any number of transactions against the extended domain, checks the
/// invariants and the per-caller consistency, and compares the observed result with the serial
/// result of every order of the transactions. Prints a `CASE` log and one `RESULT` line.
async fn multi_case(
  admin : &@driver.DatabaseDriver,
  drivers : Array[&@driver.DatabaseDriver],
  model : Model,
  style : Style,
  kind : String,
  label : String,
  turns : Array[Turn],
  steps : Array[(Int32, String)],
  runner : async (Model, &@driver.DatabaseDriver, Isolation, Actor, Op) -> Report,
  check_serial~ : Bool = true,
  allow_failed~ : Bool = false,
  lean~ : Bool = false,
  yield_on_rerun~ : Bool = false,
  mark_ran_past~ : Bool = false,
) -> MultiResult {
  truncate_tables(admin, model)
  seed_account(admin, 100L)
  let traces : Array[Array[String]] = []
  let actors : Array[Actor] = []
  let reports : Array[Report] = []
  let bodies : Array[async () -> Unit] = []
  for i = 0; i < turns.length(); i = i + 1 {
    let trace : Array[String] = []
    traces.push(trace)
    let actor = Actor::new(actor_name(i), trace)
    actor.park_on_retry = true
    actor.yield_on_rerun = yield_on_rerun
    actors.push(actor)
    reports.push(Report::new())
  }
  for i = 0; i < turns.length(); i = i + 1 {
    let turn = turns[i]
    let actor = actors[i]
    bodies.push(async fn() {
      reports[i] = runner(
        model,
        drivers[turn.conn],
        turn.isolation,
        actor,
        turn.op,
      )
    })
  }
  let olog : Array[String] = []
  run_schedule(admin, actors, bodies, steps, olog, ordered_drain=true)
  let violations = slice1_invariants(admin, lean~)
  if style is BirthsOnly {
    for x in births_only_invariants(admin) {
      violations.push(x)
    }
  }
  let ops : Array[Op] = []
  for i = 0; i < turns.length(); i = i + 1 {
    ops.push(turns[i].op)
    for
      x in slice1_outcome_consistency(
        admin,
        turns[i].op,
        actor_name(i),
        reports[i].status,
      ) {
      // A schedule built to exhaust the retry budget reports that failure in its statuses.
      if !(allow_failed && x.contains("did not end in a business result")) {
        violations.push(x)
      }
    }
  }
  let accounts = db_rows(admin, "SELECT * FROM account WHERE id = $1", [
    vtext(ACCOUNT_ID),
  ])
  let mut observed = if accounts.length() == 0 {
    "exists=false balance=0 frozen=false withdrawn=0"
  } else {
    let a = accounts[0]
    "exists=true balance=\{row_int(a, "balance")} frozen=\{row_bool(a, "frozen")} withdrawn=\{row_int(a, "withdrawn_total")}"
  }
  for i = 0; i < turns.length(); i = i + 1 {
    observed = observed + " \{actor_name(i)}=\{reports[i].status}"
  }
  let mut serial = ""
  if check_serial {
    let matching : Array[String] = []
    for order in permutations(turns.length()) {
      if ref_run(true, ops, order) == observed {
        matching.push(order.map(actor_name).join(","))
      }
    }
    matching.sort()
    serial = if matching.length() == 0 { "NONE" } else { matching.join("=") }
  }
  let mut lock_wait = false
  for line in olog {
    if line.contains("is blocked") {
      lock_wait = true
    }
  }
  let mut deadlocks = 0
  for t in traces {
    for line in t {
      if line.contains("sqlstate=40P01") {
        deadlocks = deadlocks + 1
      }
    }
  }
  println("CASE \{kind} | \{label}")
  for i = 0; i < turns.length(); i = i + 1 {
    println(
      "  \{actor_name(i)} = \{turns[i].op.label()} at \{turns[i].isolation.tag()}",
    )
  }
  for line in olog {
    println("  " + line)
  }
  for t in traces {
    for line in t {
      println("    " + line)
    }
  }
  println("  observed: " + observed)
  println("  final rows: " + final_rows(admin))
  for x in violations {
    println("  VIOLATION: " + x)
  }
  let parts : Array[String] = []
  for i = 0; i < turns.length(); i = i + 1 {
    parts.push("\{actor_name(i)}: \{reports[i].show()}")
  }
  println(
    "RESULT \{kind} | \{label} | \{parts.join(" | ")} | lock-wait=\{lock_wait} | invariants=\{if violations.length() == 0 { "OK" } else { "VIOLATED" }} | equals-serial=\{if check_serial { serial } else { "not-checked" }} | deadlock-victims=\{deadlocks}\{if mark_ran_past { " | steps-that-ran-past-their-stop=\{ran_past(olog)}" } else { "" }}",
  )
  {
    reports,
    violations,
    serial,
    lock_wait,
    deadlocks,
    ran_past: ran_past(olog),
  }
}

///|
fn print_compile_with(
  label : String,
  model : Model,
  literal_aware~ : Bool = true,
  reassert_every~ : Bool = true,
) -> Int32 {
  let errs = model.compile(literal_aware~, reassert_every~)
  println("MODEL \{label}: \{errs.length()} compile error(s)")
  for e in errs {
    println("  - " + e)
  }
  errs.length()
}

///|
fn count_write_backs(model : Model) -> Int32 {
  let mut n = 0
  for r in model.rules {
    if r.write_back.length() > 0 {
      n = n + 1
    }
  }
  n
}

///|
/// Compile evidence for the extended domain: the balance guard of the partial withdrawal, and
/// the checks the births-only style needs.
test "slice1 extended compile evidence" {
  let mut total = 0
  for style in [WriteBack, BirthsOnly] {
    let tag = style.tag()
    let base = ext_model(style)
    let n0 = print_compile_with("\{tag}: baseline", base)
    println(
      "  rules=\{base.rules.length()} rules with a write-back=\{count_write_backs(base)} entities=\{base.entities.length()}",
    )
    assert_eq(n0, 0)
    let no_guard : Model = {
      entities: ext_entities(style),
      rules: ext_rules(style, balance_guard=Absent),
      interactions: ext_interactions(style),
    }
    total = total +
      print_compile_with(
        "\{tag}: balance guard removed from the partial-debit rule",
        no_guard,
      )
    let no_guard_no_abort : Model = {
      entities: ext_entities(style),
      rules: ext_rules(style, balance_guard=Absent),
      interactions: ext_interactions(style, with_insufficient_abort=false),
    }
    let strict = print_compile_with(
      "\{tag}: + interaction no longer declares the abort",
      no_guard_no_abort,
    )
    let loose = print_compile_with(
      "\{tag}: the same model, a fenced read accepted when any one fired rule mentions the column",
      no_guard_no_abort,
      reassert_every=false,
    )
    assert_true(strict > 0)
    assert_eq(loose, 0)
    let no_read : Model = {
      entities: ext_entities(style),
      rules: ext_rules(style, balance_guard=Absent),
      interactions: ext_interactions(
        style,
        with_insufficient_abort=false,
        balance_read=false,
      ),
    }
    let stripped = print_compile_with(
      "\{tag}: + fenced read of the balance no longer declared",
      no_read,
    )
    assert_eq(stripped, 0)
    let weak : Model = {
      entities: ext_entities(style),
      rules: ext_rules(style, balance_guard=PositiveOnly),
      interactions: ext_interactions(style),
    }
    let weak_n = print_compile_with(
      "\{tag}: balance guard weakened to 'host.balance > 0' (mentions the column, not the comparison)",
      weak,
    )
    assert_eq(weak_n, 0)
    let advisory : Model = {
      entities: ext_entities(style),
      rules: ext_rules(style),
      interactions: ext_interactions(style, balance_read_advisory=true),
    }
    let adv_n = print_compile_with(
      "\{tag}: read of the account declared advisory, guard kept",
      advisory,
    )
    assert_eq(adv_n, 0)
  }
  assert_true(total > 0)
  // Births-only style: what the cascade checks buy.
  let births = ext_model(BirthsOnly)
  let blind = print_compile_with(
    "births-only: baseline, cascade followed without looking at the literals a birth assigns",
    births,
    literal_aware=false,
  )
  assert_true(blind > 0)
  let undeclared : Model = {
    entities: ext_entities(BirthsOnly),
    rules: ext_rules(BirthsOnly),
    interactions: ext_interactions(BirthsOnly, with_request_rule_aborts=false),
  }
  let n_undeclared = print_compile_with(
    "births-only: withdrawals do not declare the aborts of the rule that marks the request debited",
    undeclared,
  )
  assert_true(n_undeclared > 0)
  let cyclic : Model = {
    entities: ext_entities(BirthsOnly),
    rules: ext_rules(BirthsOnly, cyclic=true),
    interactions: ext_interactions(BirthsOnly),
  }
  let n_cyclic = print_compile_with(
    "births-only: the rule that marks the request debited gives birth to another ledger entry",
    cyclic,
  )
  assert_true(n_cyclic > 0)
}

///|
/// Advisory read of the account: full row, no lock, no re-assertion.
async fn decide_withdraw_partial_advisory_returning(
  ctx : Ctx,
  payload : Row,
) -> Decision {
  let account_id = row_text(payload, "account_id")
  let account = match ctx.read_advisory("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  if row_bool(account, "frozen") {
    return {
      outcome: "balance_frozen",
      rows: partial_request(payload, Some("frozen")),
    }
  }
  if row_int(account, "balance") < row_int(payload, "amount") {
    return {
      outcome: "insufficient_funds",
      rows: partial_request(payload, Some("insufficient")),
    }
  }
  { outcome: "withdrawn", rows: partial_request(payload, None), }
}

///|
/// A decision whose comparison is wrong: it never rejects for the balance.
async fn decide_withdraw_partial_never_short_returning(
  ctx : Ctx,
  payload : Row,
) -> Decision {
  let account_id = row_text(payload, "account_id")
  let account = match ctx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  if row_bool(account, "frozen") {
    return {
      outcome: "balance_frozen",
      rows: partial_request(payload, Some("frozen")),
    }
  }
  { outcome: "withdrawn", rows: partial_request(payload, None), }
}

///|
/// Transaction function whose body omits the balance comparison. Its declaration is unchanged.
async fn tx_withdraw_partial_without_balance_check(
  tx : TxCtx,
  payload : Row,
) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let amount = row_int(payload, "amount")
  let balance_after = row_int(account, "balance") - amount
  let seq = row_int(account, "seq") + 1L
  tx.update(
    "Account",
    account_id,
    row_of([
      ("balance", vint(balance_after)),
      ("withdrawn_total", vint(row_int(account, "withdrawn_total") + amount)),
      ("seq", vint(seq)),
    ]),
  )
  let _ = tx.create(
    "WithdrawalRequest",
    row_of([
      ("id", pay(payload, "request_id")),
      ("account_id", vtext(account_id)),
      ("requested_amount", vint(amount)),
      ("status", vtext("debited")),
      ("amount", vint(amount)),
      ("balance_after", vint(balance_after)),
      ("seq", vint(seq)),
    ]),
  )
  let _ = tx.create(
    "LedgerEntry",
    row_of([
      ("id", pay(payload, "request_id")),
      ("account_id", vtext(account_id)),
      ("kind", vtext("debit")),
      ("amount", vint(amount)),
      ("entry_key", pay(payload, "request_id")),
      ("request_id", pay(payload, "request_id")),
      ("balance_after", vint(balance_after)),
      ("seq", vint(seq)),
    ]),
  )
  "withdrawn"
}

///|
/// Negative controls for the balance-dependent committed failure, in both styles: the same
/// harness and the same invariant checks, with one protection removed at a time.
async test "slice1 extended negative controls" {
  let one_then_other : Array[(Int32, String)] = [
    (1, "decided"),
    (0, "end"),
    (1, "end"),
  ]
  let serial : Array[(Int32, String)] = [(0, "end"), (1, "end")]
  for style in [WriteBack, BirthsOnly] {
    let suite = match style {
      WriteBack => "wm_x_neg_w"
      BirthsOnly => "wm_x_neg_b"
    }
    @driver.with_isolated_pg_db(suite, max_connections=2, async fn(pg) {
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
      let drivers = [da, dbb]
      let tag = style.tag()
      let model = ext_model(style)
      create_tables(admin, model)
      let racing : Array[Turn] = [
        { op: OpWithdrawPartial(70L), isolation: RC, conn: 0, },
        { op: OpWithdrawPartial(60L), isolation: RC, conn: 1, },
      ]

      // 0. Reference: the correct model on the schedule the controls use.
      let r0 = multi_case(
        admin,
        drivers,
        model,
        style,
        "control",
        "\{tag} | correct declarations | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          run_op(LifecycleReturning, m, db, iso, actor, op, style~)
        },
      )
      assert_eq(r0.violations.length(), 0)
      assert_eq(r0.reports[1].status, "committed:insufficient_funds")

      // 1. The read of the balance is declared advisory; the rule guard is kept.
      let advisory : Model = {
        entities: ext_entities(style),
        rules: ext_rules(style),
        interactions: ext_interactions(style, balance_read_advisory=true),
      }
      assert_eq(advisory.compile().length(), 0)
      let r1 = multi_case(
        admin,
        drivers,
        advisory,
        style,
        "control",
        "\{tag} | balance read declared advisory, guard kept | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          dispatch_returning(
            m,
            db,
            iso,
            actor,
            "withdraw_partial",
            op_payload(op, actor.name),
            decide_withdraw_partial_advisory_returning,
          )
        },
      )
      assert_eq(r1.violations.length(), 0)
      assert_eq(r1.reports[1].status, "aborted:insufficient_balance")

      // 2. Advisory read and no guard: nothing re-asserts the comparison.
      let unguarded : Model = {
        entities: ext_entities(style),
        rules: ext_rules(style, balance_guard=Absent),
        interactions: ext_interactions(
          style,
          balance_read_advisory=true,
          with_insufficient_abort=false,
        ),
      }
      assert_eq(unguarded.compile().length(), 0)
      let r2 = multi_case(
        admin,
        drivers,
        unguarded,
        style,
        "control",
        "\{tag} | balance read declared advisory, guard removed | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          dispatch_returning(
            m,
            db,
            iso,
            actor,
            "withdraw_partial",
            op_payload(op, actor.name),
            decide_withdraw_partial_advisory_returning,
          )
        },
      )
      assert_true(r2.violations.length() > 0)

      // 3. The decision's comparison is wrong; declarations and guard are correct.
      let r3 = multi_case(
        admin,
        drivers,
        model,
        style,
        "control",
        "\{tag} | decision never rejects for the balance, guard kept | serial A,B",
        racing,
        serial,
        async fn(m, db, iso, actor, op) {
          dispatch_returning(
            m,
            db,
            iso,
            actor,
            "withdraw_partial",
            op_payload(op, actor.name),
            decide_withdraw_partial_never_short_returning,
          )
        },
      )
      assert_eq(r3.violations.length(), 0)
      assert_eq(r3.reports[1].status, "aborted:insufficient_balance")

      // 4. Transaction function whose body omits the comparison (write-back tables only).
      if style is WriteBack {
        let r4 = multi_case(
          admin,
          drivers,
          model,
          style,
          "control",
          "tx-function | body omits the balance comparison (declaration unchanged) | serial A,B",
          racing,
          serial,
          async fn(m, db, iso, actor, op) {
            dispatch_tx(
              m,
              db,
              iso,
              actor,
              ext_tx_decl("withdraw_partial"),
              op_payload(op, actor.name),
              tx_withdraw_partial_without_balance_check,
            )
          },
        )
        assert_true(r4.violations.length() > 0)
      }
    })
  }
}
