///|
priv enum Op {
  OpCredit(Int64, String)
  OpWithdraw
  OpFreeze
  /// Withdraws the given amount; commits a rejected request when the balance is too small.
  OpWithdrawPartial(Int64)
}

///|
fn Op::label(self : Op) -> String {
  match self {
    OpCredit(a, k) => "credit(\{a},key=\{k})"
    OpWithdraw => "withdraw_all"
    OpFreeze => "freeze"
    OpWithdrawPartial(a) => "withdraw_partial(\{a})"
  }
}

///|
priv enum Impl {
  LifecycleReturning
  LifecycleContextOptimistic
  LifecycleContextLocking
  TxFunctionOptimistic
  TxFunctionLocking
}

///|
fn Impl::tag(self : Impl) -> String {
  match self {
    LifecycleReturning => "lifecycle/return-rows"
    LifecycleContextOptimistic => "lifecycle/write-context(optimistic)"
    LifecycleContextLocking => "lifecycle/write-context(locking-reads)"
    TxFunctionOptimistic => "tx-function(optimistic)"
    TxFunctionLocking => "tx-function(locking-reads)"
  }
}

///|
const ACCOUNT_ID : String = "acct-1"

///|
fn op_payload(op : Op, who : String) -> Row {
  let p : Row = Map([])
  p["account_id"] = vtext(ACCOUNT_ID)
  match op {
    OpCredit(amount, key) => {
      p["entry_id"] = vtext("entry-" + who)
      p["amount"] = vint(amount)
      p["entry_key"] = vtext(key)
    }
    OpWithdraw => p["request_id"] = vtext("request-" + who)
    OpFreeze => p["freeze_id"] = vtext("freeze-" + who)
    OpWithdrawPartial(amount) => {
      p["request_id"] = vtext("request-" + who)
      p["amount"] = vint(amount)
    }
  }
  p
}

///|
/// Runs one interaction in the given implementation. `style` selects which rows the lifecycle
/// decisions append (see `Style`); transaction functions ignore it.
async fn run_op(
  impl_ : Impl,
  model : Model,
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  op : Op,
  style~ : Style = WriteBack,
  static_lock~ : Bool = false,
  lock_reads_first~ : Bool = false,
) -> Report {
  let payload = op_payload(op, actor.name)
  let name = match op {
    OpCredit(_, _) => "credit"
    OpWithdraw => "withdraw_all"
    OpFreeze => "freeze"
    OpWithdrawPartial(_) => "withdraw_partial"
  }
  match impl_ {
    LifecycleReturning => {
      let decision : async (Ctx, Row) -> Decision = match (op, style) {
        (OpCredit(_, _), WriteBack) => decide_credit_returning
        (OpCredit(_, _), BirthsOnly) => decide_credit_instruction_returning
        (OpWithdraw, _) => decide_withdraw_returning
        (OpFreeze, WriteBack) => decide_freeze_returning
        (OpFreeze, BirthsOnly) => decide_freeze_order_returning
        (OpWithdrawPartial(_), _) => decide_withdraw_partial_returning
      }
      dispatch_returning(
        model,
        db,
        isolation,
        actor,
        name,
        payload,
        decision,
        static_lock~,
        lock_reads_first~,
      )
    }
    LifecycleContextOptimistic | LifecycleContextLocking => {
      let decision : async (Ctx, Row) -> String = match (op, style) {
        (OpCredit(_, _), WriteBack) => decide_credit_context
        (OpCredit(_, _), BirthsOnly) => decide_credit_instruction_context
        (OpWithdraw, _) => decide_withdraw_context
        (OpFreeze, WriteBack) => decide_freeze_context
        (OpFreeze, BirthsOnly) => decide_freeze_order_context
        (OpWithdrawPartial(_), _) => decide_withdraw_partial_context
      }
      dispatch_context(
        model,
        db,
        isolation,
        actor,
        name,
        payload,
        decision,
        pessimistic=impl_ is LifecycleContextLocking,
      )
    }
    TxFunctionOptimistic | TxFunctionLocking => {
      let body : async (TxCtx, Row) -> String = match op {
        OpCredit(_, _) => tx_credit
        OpWithdraw => tx_withdraw
        OpFreeze => tx_freeze
        OpWithdrawPartial(_) => tx_withdraw_partial
      }
      dispatch_tx(
        model,
        db,
        isolation,
        actor,
        ext_tx_decl(name),
        payload,
        body,
        pessimistic=impl_ is TxFunctionLocking,
      )
    }
  }
}

///|
async fn seed_account(db : &@driver.DatabaseDriver, balance : Int64) -> Unit {
  let _ = db.execute(
    "INSERT INTO account (id, version, balance, withdrawn_total, frozen, seq) VALUES ($1, 1, $2, 0, FALSE, 1)",
    [vtext(ACCOUNT_ID), vint(balance)],
  )
  let _ = db.execute(
    "INSERT INTO ledger_entry (id, version, account_id, kind, amount, entry_key, request_id, balance_after, seq) VALUES ('seed', 1, $1, 'credit', $2, 'seed', NULL, $3, 1)",
    [vtext(ACCOUNT_ID), vint(balance), vint(balance)],
  )
}

///|
async fn db_rows(
  db : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[Row] {
  let out : Array[Row] = []
  let rows = db.query(sql, params)
  for r in rows {
    out.push(to_row(r))
  }
  out
}

///|
/// Replays the committed history of the account in `seq` order and checks it against the
/// account row and the request rows. Returns every violation found.
async fn slice1_invariants(
  db : &@driver.DatabaseDriver,
  lean~ : Bool = false,
) -> Array[String] {
  let v : Array[String] = []
  let accounts = db_rows(db, "SELECT * FROM account WHERE id = $1", [
    vtext(ACCOUNT_ID),
  ])
  let entries = db_rows(
    db,
    "SELECT * FROM ledger_entry WHERE account_id = $1 ORDER BY seq NULLS FIRST, id",
    [vtext(ACCOUNT_ID)],
  )
  let freezes = db_rows(
    db,
    "SELECT * FROM account_freeze WHERE account_id = $1 ORDER BY seq NULLS FIRST, id",
    [vtext(ACCOUNT_ID)],
  )
  let requests = db_rows(
    db,
    "SELECT * FROM withdrawal_request WHERE account_id = $1 ORDER BY id",
    [vtext(ACCOUNT_ID)],
  )
  if accounts.length() == 0 {
    if entries.length() + freezes.length() + requests.length() > 0 {
      v.push("rows exist for an account that does not exist")
    }
    return v
  }
  let account = accounts[0]
  let last_seq = row_int(account, "seq")
  let mut running = 0L
  let mut debits = 0L
  let mut frozen_at = 0L
  for s = 1L; s <= last_seq; s = s + 1L {
    let mut hits = 0
    for e in entries {
      if e.get("seq") is Some(@driver.SqlValue::Int(es)) && es == s {
        hits = hits + 1
        let amount = row_int(e, "amount")
        if row_text(e, "kind") == "credit" {
          running = running + amount
        } else {
          if frozen_at != 0L {
            v.push(
              "debit at seq \{s} after the account was frozen at seq \{frozen_at}",
            )
          }
          // A debit for a request that names an amount moves exactly that amount and never
          // more than the balance; a debit for any other request moves the whole balance.
          let mut named : Int64? = None
          for r in requests {
            if row_text(r, "id") == row_text(e, "request_id") {
              match r.get("requested_amount") {
                Some(@driver.SqlValue::Int(n)) => named = Some(n)
                _ => ()
              }
            }
          }
          let sound = match named {
            Some(n) => amount == n && amount <= running && amount > 0L
            None => amount == running && amount > 0L
          }
          if !sound {
            v.push(
              "debit at seq \{s} moved \{amount} while the balance was \{running}",
            )
          }
          running = running - amount
          debits = debits + amount
        }
        if row_int(e, "balance_after") != running {
          v.push(
            "ledger entry at seq \{s} records balance_after=\{row_int(e, "balance_after")} but the replayed balance is \{running}",
          )
        }
      }
    }
    for f in freezes {
      if f.get("seq") is Some(@driver.SqlValue::Int(fs)) && fs == s {
        hits = hits + 1
        if frozen_at != 0L {
          v.push("second freeze applied at seq \{s}")
        }
        frozen_at = s
        if row_int(f, "balance_at_freeze") != running {
          v.push(
            "freeze at seq \{s} records balance \{row_int(f, "balance_at_freeze")} but the replayed balance is \{running}",
          )
        }
      }
    }
    if hits != 1 {
      v.push("seq \{s} is stamped on \{hits} rows (expected exactly 1)")
    }
  }
  for e in entries {
    match e.get("seq") {
      Some(@driver.SqlValue::Int(es)) =>
        if es > last_seq {
          v.push(
            "ledger entry with seq \{es} beyond the account seq \{last_seq}",
          )
        }
      _ =>
        v.push(
          "ledger entry '\{row_text(e, "id")}' was committed without being applied",
        )
    }
  }
  for f in freezes {
    if !(f.get("seq") is Some(@driver.SqlValue::Int(_))) {
      v.push(
        "freeze '\{row_text(f, "id")}' was committed without being applied",
      )
    }
  }
  if running != row_int(account, "balance") {
    v.push(
      "account balance \{row_int(account, "balance")} differs from the replayed ledger balance \{running}",
    )
  }
  if debits != row_int(account, "withdrawn_total") {
    v.push(
      "account withdrawn_total \{row_int(account, "withdrawn_total")} differs from the sum of debits \{debits}",
    )
  }
  if row_bool(account, "frozen") != (frozen_at != 0L) {
    v.push("account frozen flag disagrees with the applied freeze rows")
  }
  for r in requests {
    let id = row_text(r, "id")
    match row_text(r, "status") {
      "debited" => {
        let mut matched = false
        for e in entries {
          if row_text(e, "request_id") == id && row_text(e, "kind") == "debit" {
            // `lean`: the request row carries no copy of the derived values.
            if lean ||
              (
                row_int(e, "amount") == row_int(r, "amount") &&
                row_int(e, "seq") == row_int(r, "seq")
              ) {
              matched = true
            }
          }
        }
        if !matched {
          v.push("debited request '\{id}' has no matching debit ledger entry")
        }
      }
      "rejected" =>
        // A request rejected for an insufficient balance says nothing about the final state:
        // only the comparison with the two serial orders judges it.
        if row_text(r, "reject_reason") != "insufficient" &&
          !row_bool(account, "frozen") {
          v.push(
            "request '\{id}' was rejected as frozen but the account is not frozen",
          )
        }
      other => v.push("request '\{id}' was committed in state '\{other}'")
    }
  }
  for e in entries {
    if row_text(e, "kind") == "debit" {
      let mut matched = false
      for r in requests {
        if row_text(r, "id") == row_text(e, "request_id") &&
          row_text(r, "status") == "debited" {
          matched = true
        }
      }
      if !matched {
        v.push(
          "debit ledger entry '\{row_text(e, "id")}' has no debited request",
        )
      }
    }
  }
  v
}

///|
/// Checks that what the caller was told matches what was committed for that caller.
async fn slice1_outcome_consistency(
  db : &@driver.DatabaseDriver,
  op : Op,
  who : String,
  status : String,
) -> Array[String] {
  let v : Array[String] = []
  match op {
    OpCredit(_, _) => {
      let rows = db_rows(db, "SELECT seq FROM ledger_entry WHERE id = $1", [
        vtext("entry-" + who),
      ])
      let applied = rows.length() == 1 &&
        rows[0].get("seq") is Some(@driver.SqlValue::Int(_))
      if (status == "committed:credited") != applied {
        v.push("\{who}: status '\{status}' but entry applied=\{applied}")
      }
    }
    OpWithdraw => {
      let rows = db_rows(
        db,
        "SELECT status FROM withdrawal_request WHERE id = $1",
        [vtext("request-" + who)],
      )
      let state = if rows.length() == 1 {
        row_text(rows[0], "status")
      } else {
        "absent"
      }
      let expected = match status {
        "committed:withdrawn" => "debited"
        "committed:balance_frozen" => "rejected"
        _ => "absent"
      }
      if state != expected {
        v.push("\{who}: status '\{status}' but request row is '\{state}'")
      }
    }
    OpWithdrawPartial(_) => {
      let rows = db_rows(
        db,
        "SELECT status, reject_reason FROM withdrawal_request WHERE id = $1",
        [vtext("request-" + who)],
      )
      let state = if rows.length() == 1 {
        row_text(rows[0], "status") + "/" + row_text(rows[0], "reject_reason")
      } else {
        "absent"
      }
      let expected = match status {
        "committed:withdrawn" => "debited/"
        "committed:balance_frozen" => "rejected/frozen"
        "committed:insufficient_funds" => "rejected/insufficient"
        _ => "absent"
      }
      if state != expected {
        v.push("\{who}: status '\{status}' but request row is '\{state}'")
      }
    }
    OpFreeze => {
      let rows = db_rows(db, "SELECT seq FROM account_freeze WHERE id = $1", [
        vtext("freeze-" + who),
      ])
      if (status == "committed:frozen") != (rows.length() == 1) {
        v.push(
          "\{who}: status '\{status}' but freeze row count is \{rows.length()}",
        )
      }
    }
  }
  if status.has_prefix("failed:") || status == "pending" {
    v.push("\{who}: did not end in a business result: \{status}")
  }
  v
}

///|
/// In-memory reference of the fixed business semantics, used to compute the two serial results.
priv struct RefState {
  mut exists : Bool
  mut balance : Int64
  mut frozen : Bool
  mut withdrawn : Int64
  keys : Array[String]
}

///|
fn ref_apply(st : RefState, op : Op) -> String {
  match op {
    OpCredit(amount, key) => {
      if st.keys.contains(key) {
        return "committed:replayed"
      }
      st.keys.push(key)
      st.exists = true
      st.balance = st.balance + amount
      "committed:credited"
    }
    OpWithdraw => {
      if !st.exists {
        return "aborted:account_not_found"
      }
      if st.frozen {
        return "committed:balance_frozen"
      }
      if st.balance <= 0L {
        return "aborted:nothing_to_withdraw"
      }
      st.withdrawn = st.withdrawn + st.balance
      st.balance = 0L
      "committed:withdrawn"
    }
    OpFreeze => {
      if !st.exists {
        return "aborted:account_not_found"
      }
      if st.frozen {
        return "aborted:already_frozen"
      }
      st.frozen = true
      "committed:frozen"
    }
    OpWithdrawPartial(amount) => {
      if !st.exists {
        return "aborted:account_not_found"
      }
      if st.frozen {
        return "committed:balance_frozen"
      }
      if st.balance < amount {
        return "committed:insufficient_funds"
      }
      st.withdrawn = st.withdrawn + amount
      st.balance = st.balance - amount
      "committed:withdrawn"
    }
  }
}

///|
/// The serial result of running `ops` in the given order (a permutation of their indexes),
/// written like `observed_summary_of`: statuses are listed by actor, not by position.
fn ref_run(seeded : Bool, ops : Array[Op], order : Array[Int32]) -> String {
  let st : RefState = {
    exists: seeded,
    balance: if seeded {
      100L
    } else {
      0L
    },
    frozen: false,
    withdrawn: 0L,
    keys: [],
  }
  let statuses : Array[String] = []
  for _op in ops {
    statuses.push("")
  }
  for i in order {
    statuses[i] = ref_apply(st, ops[i])
  }
  let names = ["A", "B", "C", "D", "E", "F", "G", "H"]
  let mut text = "exists=\{st.exists} balance=\{st.balance} frozen=\{st.frozen} withdrawn=\{st.withdrawn}"
  for i = 0; i < ops.length(); i = i + 1 {
    text = text + " \{names[i]}=\{statuses[i]}"
  }
  text
}

///|
fn ref_serial(seeded : Bool, first : Op, second : Op, swap : Bool) -> String {
  let st : RefState = {
    exists: seeded,
    balance: if seeded {
      100L
    } else {
      0L
    },
    frozen: false,
    withdrawn: 0L,
    keys: [],
  }
  let s1 = ref_apply(st, first)
  let s2 = ref_apply(st, second)
  let (sa, sb) = if swap { (s2, s1) } else { (s1, s2) }
  "exists=\{st.exists} balance=\{st.balance} frozen=\{st.frozen} withdrawn=\{st.withdrawn} A=\{sa} B=\{sb}"
}

///|
async fn observed_summary(
  db : &@driver.DatabaseDriver,
  status_a : String,
  status_b : String,
) -> String {
  let accounts = db_rows(db, "SELECT * FROM account WHERE id = $1", [
    vtext(ACCOUNT_ID),
  ])
  if accounts.length() == 0 {
    return "exists=false balance=0 frozen=false withdrawn=0 A=\{status_a} B=\{status_b}"
  }
  let a = accounts[0]
  "exists=true balance=\{row_int(a, "balance")} frozen=\{row_bool(a, "frozen")} withdrawn=\{row_int(a, "withdrawn_total")} A=\{status_a} B=\{status_b}"
}

///|
priv struct Pair {
  name : String
  seeded : Bool
  a : Op
  b : Op
}

///|
fn slice1_pairs() -> Array[Pair] {
  [
    {
      name: "credit||credit",
      seeded: true,
      a: OpCredit(30L, "k-A"),
      b: OpCredit(50L, "k-B"),
    },
    {
      name: "credit||withdraw_all",
      seeded: true,
      a: OpCredit(40L, "k-A"),
      b: OpWithdraw,
    },
    {
      name: "withdraw_all||withdraw_all",
      seeded: true,
      a: OpWithdraw,
      b: OpWithdraw,
    },
    { name: "freeze||withdraw_all", seeded: true, a: OpFreeze, b: OpWithdraw, },
    {
      name: "freeze||credit",
      seeded: true,
      a: OpFreeze,
      b: OpCredit(40L, "k-B"),
    },
    {
      name: "first-credit||first-credit(no account yet)",
      seeded: false,
      a: OpCredit(30L, "k-A"),
      b: OpCredit(50L, "k-B"),
    },
    {
      name: "credit||same-credit-redelivered",
      seeded: true,
      a: OpCredit(30L, "k-same"),
      b: OpCredit(30L, "k-same"),
    },
  ]
}

///|
fn schedules() -> Array[(String, Array[(Int32, String)])] {
  [
    ("serial A,B", [(0, "end"), (1, "end")]),
    ("serial B,A", [(1, "end"), (0, "end")]),
    (
      "A decides; B runs to commit; A continues",
      [(0, "decided"), (1, "end"), (0, "end")],
    ),
    (
      "B decides; A runs to commit; B continues",
      [(1, "decided"), (0, "end"), (1, "end")],
    ),
    (
      "A writes (uncommitted); B runs; A commits",
      [(0, "written"), (1, "end"), (0, "end")],
    ),
    (
      "B writes (uncommitted); A runs; B commits",
      [(1, "written"), (0, "end"), (1, "end")],
    ),
    (
      "both decide; A commits first",
      [(0, "decided"), (1, "decided"), (0, "end"), (1, "end")],
    ),
    (
      "both decide; B commits first",
      [(0, "decided"), (1, "decided"), (1, "end"), (0, "end")],
    ),
  ]
}

///|
priv struct Tally {
  mut cases : Int32
  mut violations : Int32
  mut non_serial : Int32
  mut failed : Int32
  mut blocked_cases : Int32
  mut retries : Int32
  mut reruns : Int32
  mut rollbacks : Int32
}

///|
/// Runs one case and prints its full deterministic log followed by a single RESULT line.
async fn slice1_case(
  admin : &@driver.DatabaseDriver,
  da : &@driver.DatabaseDriver,
  dbb : &@driver.DatabaseDriver,
  model : Model,
  impl_ : Impl,
  iso_a : Isolation,
  iso_b : Isolation,
  pair : Pair,
  schedule : (String, Array[(Int32, String)]),
  tally : Tally,
  verbose : Bool,
  style~ : Style = WriteBack,
  extended~ : Bool = false,
  static_lock~ : Bool = false,
  lean~ : Bool = false,
  variant~ : String = "",
  lock_reads_first~ : Bool = false,
) -> Unit {
  truncate_tables(admin, model)
  if pair.seeded {
    seed_account(admin, 100L)
  }
  let trace_a : Array[String] = []
  let trace_b : Array[String] = []
  let a = Actor::new("A", trace_a)
  let b = Actor::new("B", trace_b)
  let reports : Array[Report] = [Report::new(), Report::new()]
  let olog : Array[String] = []
  run_schedule(
    admin,
    [a, b],
    [
      async fn() {
        reports[0] = run_op(
          impl_,
          model,
          da,
          iso_a,
          a,
          pair.a,
          style~,
          static_lock~,
          lock_reads_first~,
        )
      },
      async fn() {
        reports[1] = run_op(
          impl_,
          model,
          dbb,
          iso_b,
          b,
          pair.b,
          style~,
          static_lock~,
          lock_reads_first~,
        )
      },
    ],
    schedule.1,
    olog,
  )
  let violations = slice1_invariants(admin, lean~)
  if style is BirthsOnly {
    for x in births_only_invariants(admin) {
      violations.push(x)
    }
  }
  for x in slice1_outcome_consistency(admin, pair.a, "A", reports[0].status) {
    violations.push(x)
  }
  for x in slice1_outcome_consistency(admin, pair.b, "B", reports[1].status) {
    violations.push(x)
  }
  let observed = observed_summary(admin, reports[0].status, reports[1].status)
  let serial_ab = ref_serial(pair.seeded, pair.a, pair.b, false)
  let serial_ba = ref_serial(pair.seeded, pair.b, pair.a, true)
  let serial = if observed == serial_ab && observed == serial_ba {
    "A,B=B,A"
  } else if observed == serial_ab {
    "A,B"
  } else if observed == serial_ba {
    "B,A"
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
  if violations.length() > 0 {
    tally.violations = tally.violations + 1
  }
  if serial == "NONE" {
    tally.non_serial = tally.non_serial + 1
  }
  if reports[0].status.has_prefix("failed") ||
    reports[1].status.has_prefix("failed") {
    tally.failed = tally.failed + 1
  }
  if blocked {
    tally.blocked_cases = tally.blocked_cases + 1
  }
  tally.retries = tally.retries +
    (reports[0].attempts - 1) +
    (reports[1].attempts - 1)
  tally.reruns = tally.reruns +
    (reports[0].decision_runs - reports[0].attempts) +
    (reports[1].decision_runs - reports[1].attempts)
  tally.rollbacks = tally.rollbacks +
    reports[0].savepoint_rollbacks +
    reports[1].savepoint_rollbacks
  let shape = shape_tag(impl_, style, extended, static_lock) + variant
  let head = "\{shape} | A=\{iso_a.tag()} B=\{iso_b.tag()} | \{pair.name} | \{schedule.0}"
  if verbose {
    println("CASE \{head}")
    println("  A = \{pair.a.label()}   B = \{pair.b.label()}")
    for line in olog {
      println("  " + line)
    }
    for line in trace_a {
      println("    " + line)
    }
    for line in trace_b {
      println("    " + line)
    }
    println("  observed: " + observed)
    if extended {
      println("  final rows: " + final_rows(admin))
    }
    for who in [0, 1] {
      // Births-only style: the derived values are on rows a rule gave birth to, so those are
      // what the caller is handed.
      for born in reports[who].born {
        if style is BirthsOnly && born.entity == "LedgerEntry" {
          let image = born.values
          println(
            "  returned to caller \{if who == 0 { "A" } else { "B" }}: born row '\{row_text(image, "id")}': amount=\{row_int(image, "amount")} balance_after=\{row_int(image, "balance_after")} seq=\{row_int(image, "seq")}",
          )
        }
      }
      if style is BirthsOnly {
        continue
      }
      for image in reports[who].appended {
        match image.get("amount") {
          Some(@driver.SqlValue::Int(amount)) =>
            println(
              "  returned to caller \{if who == 0 { "A" } else { "B" }}: appended row '\{row_text(image, "id")}' after rules: amount=\{amount} balance_after=\{row_int(image, "balance_after")} seq=\{row_int(image, "seq")}",
            )
          _ => ()
        }
      }
    }
    for x in violations {
      println("  VIOLATION: " + x)
    }
  }
  let inv = if violations.length() == 0 { "OK" } else { "VIOLATED" }
  let tail = if extended {
    " | outcome-changing-reruns=\{reports[0].outcome_changes + reports[1].outcome_changes}"
  } else {
    ""
  }
  println(
    "RESULT \{head} | A: \{reports[0].show()} | B: \{reports[1].show()} | lock-wait=\{blocked} | order-as-written-reachable=\{!not_reachable} | invariants=\{inv} | equals-serial=\{serial}\{tail}",
  )
}

///|
fn shape_tag(
  impl_ : Impl,
  style : Style,
  extended : Bool,
  static_lock : Bool,
) -> String {
  if !extended {
    impl_.tag()
  } else if impl_ is (TxFunctionOptimistic | TxFunctionLocking) {
    impl_.tag() + " [extended domain]"
  } else if static_lock {
    impl_.tag() + " [" + style.tag() + ", fenced-row lock from the declaration]"
  } else {
    impl_.tag() + " [" + style.tag() + "]"
  }
}

///|
/// Canonical text of every committed row of the shared tables, ordered by id. The two styles of
/// the extended domain have the same tables, so their final rows can be compared as text.
async fn final_rows(db : &@driver.DatabaseDriver) -> String {
  let tables : Array[(String, Array[String])] = [
    ("account", ["balance", "withdrawn_total", "frozen", "seq"]),
    (
      "ledger_entry",
      [
        "account_id", "kind", "amount", "entry_key", "request_id", "balance_after",
        "seq",
      ],
    ),
    (
      "withdrawal_request",
      [
        "account_id", "requested_amount", "reject_reason", "status", "amount", "balance_after",
        "seq",
      ],
    ),
    ("account_freeze", ["account_id", "reason", "balance_at_freeze", "seq"]),
  ]
  let parts : Array[String] = []
  for t in tables {
    let rows = db_rows(db, "SELECT * FROM " + qi(t.0) + " ORDER BY id", [])
    let texts : Array[String] = []
    for r in rows {
      let cells : Array[String] = [row_text(r, "id")]
      for col in t.1 {
        cells.push(
          col + "=" + show_value(r.get(col).unwrap_or(@driver.SqlValue::Null)),
        )
      }
      texts.push(cells.join(" "))
    }
    parts.push(t.0 + "[" + texts.join("; ") + "]")
  }
  parts.join(" ")
}

///|
/// Births-only style: every committed instruction has the row a rule gives birth to for it.
async fn births_only_invariants(db : &@driver.DatabaseDriver) -> Array[String] {
  let v : Array[String] = []
  let orphans = db_rows(
    db,
    "SELECT i.id FROM credit_instruction i LEFT JOIN ledger_entry e ON e.id = i.id AND e.kind = 'credit' AND e.amount = i.amount AND e.entry_key = i.entry_key WHERE e.id IS NULL ORDER BY i.id",
    [],
  )
  for r in orphans {
    v.push(
      "credit instruction '\{row_text(r, "id")}' was committed without the ledger entry a rule gives birth to",
    )
  }
  let unordered = db_rows(
    db,
    "SELECT e.id FROM ledger_entry e LEFT JOIN credit_instruction i ON i.id = e.id WHERE e.kind = 'credit' AND e.id <> 'seed' AND i.id IS NULL ORDER BY e.id",
    [],
  )
  for r in unordered {
    v.push(
      "credit ledger entry '\{row_text(r, "id")}' exists without an instruction",
    )
  }
  let freezes = db_rows(
    db,
    "SELECT o.id FROM freeze_order o LEFT JOIN account_freeze f ON f.id = o.id WHERE f.id IS NULL ORDER BY o.id",
    [],
  )
  for r in freezes {
    v.push(
      "freeze order '\{row_text(r, "id")}' was committed without the freeze row a rule gives birth to",
    )
  }
  v
}

///|
/// Pairs that exercise the balance-dependent committed failure. The account starts at 100.
fn partial_pairs() -> Array[Pair] {
  [
    {
      name: "credit||withdraw_partial(covered only after the credit)",
      seeded: true,
      a: OpCredit(40L, "k-A"),
      b: OpWithdrawPartial(120L),
    },
    {
      name: "credit||withdraw_partial(covered either way)",
      seeded: true,
      a: OpCredit(40L, "k-A"),
      b: OpWithdrawPartial(60L),
    },
    {
      name: "withdraw_partial||withdraw_partial(only one fits)",
      seeded: true,
      a: OpWithdrawPartial(70L),
      b: OpWithdrawPartial(60L),
    },
    {
      name: "withdraw_partial||withdraw_partial(both fit)",
      seeded: true,
      a: OpWithdrawPartial(30L),
      b: OpWithdrawPartial(40L),
    },
    {
      name: "withdraw_partial||withdraw_partial(neither fits)",
      seeded: true,
      a: OpWithdrawPartial(120L),
      b: OpWithdrawPartial(130L),
    },
    {
      name: "withdraw_partial||withdraw_all",
      seeded: true,
      a: OpWithdrawPartial(60L),
      b: OpWithdraw,
    },
    {
      name: "freeze||withdraw_partial",
      seeded: true,
      a: OpFreeze,
      b: OpWithdrawPartial(60L),
    },
  ]
}

///|
async fn slice1_matrix(
  impl_ : Impl,
  suite : String,
  style~ : Style = WriteBack,
  extended~ : Bool = false,
  static_lock~ : Bool = false,
  lean~ : Bool = false,
  variant~ : String = "",
  model_override~ : Model? = None,
  pairs_override~ : Array[Pair]? = None,
  lock_reads_first~ : Bool = false,
) -> Tally {
  let tally : Tally = {
    cases: 0,
    violations: 0,
    non_serial: 0,
    failed: 0,
    blocked_cases: 0,
    retries: 0,
    reruns: 0,
    rollbacks: 0,
  }
  @driver.with_isolated_pg_db(suite, max_connections=2, async fn(pg) {
    let admin : &@driver.DatabaseDriver = pg
    let model = match model_override {
      Some(m) => m
      None => if extended { ext_model(style) } else { slice1_model() }
    }
    let errs = model.compile()
    for e in errs {
      println("COMPILE ERROR: " + e)
    }
    assert_eq(errs.length(), 0)
    create_tables(admin, model)
    let pairs = match pairs_override {
      Some(ps) => ps
      None => {
        let ps = slice1_pairs()
        if extended {
          for extra in partial_pairs() {
            ps.push(extra)
          }
        }
        ps
      }
    }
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
    let combos : Array[(Isolation, Isolation, Bool)] = [
      (RC, RC, true),
      (SER, SER, true),
      (RC, SER, true),
      (SER, RC, true),
    ]
    for combo in combos {
      for pair in pairs {
        for schedule in schedules() {
          slice1_case(
            admin,
            da,
            dbb,
            model,
            impl_,
            combo.0,
            combo.1,
            pair,
            schedule,
            tally,
            combo.2,
            style~,
            extended~,
            static_lock~,
            lean~,
            variant~,
            lock_reads_first~,
          )
        }
      }
    }
  })
  let shape = shape_tag(impl_, style, extended, static_lock) + variant
  println(
    "SUMMARY \{shape}: cases=\{tally.cases} invariant-violations=\{tally.violations} not-equal-to-any-serial-order=\{tally.non_serial} failed=\{tally.failed} cases-with-lock-wait=\{tally.blocked_cases} transaction-retries=\{tally.retries} in-place-decision-reruns-or-savepoint-reruns=\{tally.reruns} savepoint-rollbacks=\{tally.rollbacks}",
  )
  tally
}

///|
async test "slice1 matrix: lifecycle / return rows and outcome" {
  let t = slice1_matrix(LifecycleReturning, "wm_s1_ret")
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 matrix: lifecycle / restricted write context (optimistic reads)" {
  let t = slice1_matrix(LifecycleContextOptimistic, "wm_s1_ctxo")
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 matrix: lifecycle / restricted write context (locking reads)" {
  let t = slice1_matrix(LifecycleContextLocking, "wm_s1_ctxl")
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 matrix: transaction function (optimistic reads)" {
  let t = slice1_matrix(TxFunctionOptimistic, "wm_s1_txo")
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 matrix: transaction function (locking reads)" {
  let t = slice1_matrix(TxFunctionLocking, "wm_s1_txl")
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: write-back / lifecycle / return rows and outcome" {
  let t = slice1_matrix(LifecycleReturning, "wm_x_w_ret", extended=true)
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: write-back / lifecycle / restricted write context (optimistic reads)" {
  let t = slice1_matrix(
    LifecycleContextOptimistic,
    "wm_x_w_ctxo",
    extended=true,
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: write-back / lifecycle / restricted write context (locking reads)" {
  let t = slice1_matrix(LifecycleContextLocking, "wm_x_w_ctxl", extended=true)
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: transaction function (optimistic reads)" {
  let t = slice1_matrix(TxFunctionOptimistic, "wm_x_txo", extended=true)
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: transaction function (locking reads)" {
  let t = slice1_matrix(TxFunctionLocking, "wm_x_txl", extended=true)
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: births-only / lifecycle / return rows and outcome" {
  let t = slice1_matrix(
    LifecycleReturning,
    "wm_x_b_ret",
    style=BirthsOnly,
    extended=true,
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: births-only / lifecycle / restricted write context (optimistic reads)" {
  let t = slice1_matrix(
    LifecycleContextOptimistic,
    "wm_x_b_ctxo",
    style=BirthsOnly,
    extended=true,
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 extended matrix: births-only / lifecycle / restricted write context (locking reads)" {
  let t = slice1_matrix(
    LifecycleContextLocking,
    "wm_x_b_ctxl",
    style=BirthsOnly,
    extended=true,
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
/// The return-rows convention with the lock on a fenced row chosen from what the interaction is
/// declared to write, instead of from the rows this run of the decision returned.
async test "slice1 extended matrix: births-only / lifecycle / return rows, fenced-row lock from the declaration" {
  let t = slice1_matrix(
    LifecycleReturning,
    "wm_x_b_decl",
    style=BirthsOnly,
    extended=true,
    static_lock=true,
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}
