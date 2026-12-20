///|
/// Slice 1 domain: an account with a running balance.
///
/// Entities: Account (state), LedgerEntry (append-only movements), WithdrawalRequest, Freeze.
/// Interactions: credit, withdraw_all (full balance), freeze.
///
/// Business semantics fixed before any run:
/// - credit creates the account when it does not exist; credits are still accepted while frozen;
///   a credit whose `ledger_key` already exists is a replay and changes nothing.
/// - withdraw_all on a frozen account commits a rejected WithdrawalRequest with the typed outcome
///   `balance_frozen`; on a zero balance it aborts with `nothing_to_withdraw`; on a missing
///   account it aborts with `account_not_found`; otherwise it moves the whole balance out.
/// - freeze aborts with `already_frozen` on a frozen account and with `account_not_found` on a
///   missing one; it records the balance at the moment of freezing.
/// - every applied movement or freeze takes the next `seq` of the account and stamps it on the
///   row that caused it, so the history can be replayed in order.
fn slice1_entities(with_gate~ : Bool = true) -> Array[EntityDecl] {
  let null = @driver.SqlValue::Null
  [
    EntityDecl::new(
      "Account",
      "account",
      [
        col_ruled("balance", TInt, vint(0L)),
        col_ruled("withdrawn_total", TInt, vint(0L)),
        col_ruled("frozen", TBool, vbool(false)),
        col_ruled("seq", TInt, vint(0L)),
      ],
      gates=if with_gate {
        [{ column: "frozen", triggers: ["WithdrawalRequest"], }]
      } else {
        []
      },
    ),
    EntityDecl::new(
      "LedgerEntry",
      "ledger_entry",
      [
        col_decided("account_id", TText),
        col_decided("kind", TText),
        col_decided("amount", TInt),
        col_decided("ledger_key", TText),
        col_decided("request_id", TText, nullable=true),
        col_ruled("balance_after", TInt, null, nullable=true),
        col_ruled("seq", TInt, null, nullable=true),
      ],
      unique_key=["ledger_key"],
    ),
    EntityDecl::new(
      "WithdrawalRequest",
      "withdrawal_request",
      [
        col_decided("account_id", TText),
        col_ruled("status", TText, vtext("requested")),
        col_ruled("amount", TInt, null, nullable=true),
        col_ruled("balance_after", TInt, null, nullable=true),
        col_ruled("seq", TInt, null, nullable=true),
      ],
      state_graph=Some({
        column: "status",
        states: ["requested", "debited", "rejected"],
        birth_states: ["requested", "rejected"],
      }),
    ),
    EntityDecl::new("Freeze", "account_freeze", [
      col_decided("account_id", TText),
      col_decided("reason", TText),
      col_ruled("balance_at_freeze", TInt, null, nullable=true),
      col_ruled("seq", TInt, null, nullable=true),
    ]),
  ]
}

///|
fn eq(a : @core.ScalarExpr, b : @core.ScalarExpr) -> @core.ScalarExpr {
  @core.ScalarExpr::eq(a, b)
}

///|
/// The white-box rules of the lifecycle shape. Every change of an Account row is here, and the
/// balance arithmetic appears nowhere else.
fn slice1_rules(with_freeze_guard~ : Bool = true) -> Array[Rule] {
  let next_seq = @core.ScalarExpr::add(c("host.seq"), lit_i(1L))
  let debit_guards : Array[Guard] = []
  if with_freeze_guard {
    debit_guards.push({
      cond: eq(c("host.frozen"), lit_b(false)),
      code: "account_frozen",
    })
  }
  debit_guards.push({
    cond: @core.ScalarExpr::gt(c("host.balance"), lit_i(0L)),
    code: "nothing_to_withdraw",
  })
  [
    Rule::new(
      "apply_credit",
      host="Account",
      trigger="LedgerEntry",
      when_=Some(eq(c("event.kind"), lit_s("credit"))),
      target=ById(event_col="account_id", birth=true),
      patch=[
        ("balance", @core.ScalarExpr::add(c("host.balance"), c("event.amount"))),
        ("seq", next_seq),
      ],
      write_back=[
        ("balance_after", c("host_after.balance")),
        ("seq", c("host_after.seq")),
      ],
    ),
    Rule::new(
      "debit_on_withdrawal",
      host="Account",
      trigger="WithdrawalRequest",
      when_=Some(eq(c("event.status"), lit_s("requested"))),
      target=ById(event_col="account_id", birth=false),
      missing_code="account_not_found",
      guards=debit_guards,
      patch=[
        ("balance", lit_i(0L)),
        (
          "withdrawn_total",
          @core.ScalarExpr::add(c("host.withdrawn_total"), c("host.balance")),
        ),
        ("seq", next_seq),
      ],
      write_back=[
        ("status", lit_s("debited")),
        ("amount", c("host.balance")),
        ("balance_after", c("host_after.balance")),
        ("seq", c("host_after.seq")),
      ],
      births=[
        {
          entity: "LedgerEntry",
          id: c("event.id"),
          values: [
            ("account_id", c("event.account_id")),
            ("kind", lit_s("debit")),
            ("amount", c("host.balance")),
            ("ledger_key", c("event.id")),
            ("request_id", c("event.id")),
            ("balance_after", c("host_after.balance")),
            ("seq", c("host_after.seq")),
          ],
        },
      ],
    ),
    Rule::new(
      "freeze_account",
      host="Account",
      trigger="Freeze",
      target=ById(event_col="account_id", birth=false),
      missing_code="account_not_found",
      guards=[
        { cond: eq(c("host.frozen"), lit_b(false)), code: "already_frozen", },
      ],
      patch=[("frozen", lit_b(true)), ("seq", next_seq)],
      write_back=[
        ("balance_at_freeze", c("host.balance")),
        ("seq", c("host_after.seq")),
      ],
    ),
  ]
}

///|
fn slice1_interactions(
  with_frozen_read~ : Bool = true,
  with_frozen_abort~ : Bool = true,
  frozen_read_advisory~ : Bool = false,
) -> Array[InteractionDecl] {
  let withdraw_aborts = ["account_not_found", "nothing_to_withdraw"]
  if with_frozen_abort {
    withdraw_aborts.push("account_frozen")
  }
  [
    {
      name: "credit",
      appends: ["LedgerEntry"],
      guard_reads: [],
      outcomes: ["credited"],
      decision_aborts: [],
      rule_aborts: [],
    },
    {
      name: "credit_pair",
      appends: ["LedgerEntry"],
      guard_reads: [],
      outcomes: ["credited"],
      decision_aborts: [],
      rule_aborts: [],
    },
    {
      name: "withdraw_all",
      appends: ["WithdrawalRequest"],
      guard_reads: if frozen_read_advisory {
        [Advisory(entity="Account")]
      } else if with_frozen_read {
        [Fenced(entity="Account", columns=["frozen"])]
      } else {
        []
      },
      outcomes: ["withdrawn", "balance_frozen"],
      decision_aborts: ["account_not_found"],
      rule_aborts: withdraw_aborts,
    },
    {
      name: "freeze",
      appends: ["Freeze"],
      guard_reads: [],
      outcomes: ["frozen"],
      decision_aborts: [],
      rule_aborts: ["account_not_found", "already_frozen"],
    },
  ]
}

///|
fn slice1_model() -> Model {
  {
    entities: slice1_entities(),
    rules: slice1_rules(),
    interactions: slice1_interactions(),
  }
}

// ---------------------------------------------------------------------------------------------
// Decisions, "return rows and outcome" convention. No lock, no compare-and-set, no arithmetic.
// ---------------------------------------------------------------------------------------------

///|
fn new_row(
  entity : String,
  pairs : Array[(String, @driver.SqlValue)],
) -> NewRow {
  let values : Row = Map([])
  for p in pairs {
    values[p.0] = p.1
  }
  { entity, values, }
}

///|
fn pay(payload : Row, key : String) -> @driver.SqlValue {
  payload.get(key).unwrap_or(@driver.SqlValue::Null)
}

///|
async fn decide_credit_returning(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  {
    outcome: "credited",
    rows: [
      new_row("LedgerEntry", [
        ("id", pay(payload, "entry_id")),
        ("account_id", pay(payload, "account_id")),
        ("kind", vtext("credit")),
        ("amount", pay(payload, "amount")),
        ("ledger_key", pay(payload, "ledger_key")),
      ]),
    ],
  }
}

///|
async fn decide_withdraw_returning(ctx : Ctx, payload : Row) -> Decision {
  let account_id = row_text(payload, "account_id")
  let account = match ctx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  if row_bool(account, "frozen") {
    // A business failure that still commits a fact: the rejected request.
    return {
      outcome: "balance_frozen",
      rows: [
        new_row("WithdrawalRequest", [
          ("id", pay(payload, "request_id")),
          ("account_id", vtext(account_id)),
          ("status", vtext("rejected")),
        ]),
      ],
    }
  }
  {
    outcome: "withdrawn",
    rows: [
      new_row("WithdrawalRequest", [
        ("id", pay(payload, "request_id")),
        ("account_id", vtext(account_id)),
      ]),
    ],
  }
}

///|
async fn decide_freeze_returning(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  {
    outcome: "frozen",
    rows: [
      new_row("Freeze", [
        ("id", pay(payload, "freeze_id")),
        ("account_id", pay(payload, "account_id")),
        ("reason", vtext("manual")),
      ]),
    ],
  }
}

// ---------------------------------------------------------------------------------------------
// Decisions, "restricted write context" convention. Same logic; appends happen immediately.
// ---------------------------------------------------------------------------------------------

///|
async fn decide_credit_context(ctx : Ctx, payload : Row) -> String {
  let d = decide_credit_returning(ctx, payload)
  let _ = ctx.append(d.rows[0].entity, d.rows[0].values)
  "credited"
}

///|
async fn decide_withdraw_context(ctx : Ctx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match ctx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let values : Row = Map([])
  values["id"] = pay(payload, "request_id")
  values["account_id"] = vtext(account_id)
  if row_bool(account, "frozen") {
    values["status"] = vtext("rejected")
    let _ = ctx.append("WithdrawalRequest", values)
    return "balance_frozen"
  }
  let _ = ctx.append("WithdrawalRequest", values)
  "withdrawn"
}

///|
async fn decide_freeze_context(ctx : Ctx, payload : Row) -> String {
  let d = decide_freeze_returning(ctx, payload)
  let _ = ctx.append(d.rows[0].entity, d.rows[0].values)
  "frozen"
}

// ---------------------------------------------------------------------------------------------
// Transaction-function shape: the same domain with every write performed by the function body.
// ---------------------------------------------------------------------------------------------

///|
fn slice1_tx_decl(name : String) -> TxDecl {
  match name {
    "credit" =>
      {
        name,
        footprint: [
          ("Account", "create"),
          ("Account", "update"),
          ("LedgerEntry", "create"),
        ],
        fenced_entities: ["Account"],
        outcomes: ["credited"],
        aborts: [],
      }
    "withdraw_all" =>
      {
        name,
        footprint: [
          ("Account", "update"),
          ("WithdrawalRequest", "create"),
          ("LedgerEntry", "create"),
        ],
        fenced_entities: ["Account"],
        outcomes: ["withdrawn", "balance_frozen"],
        aborts: ["account_not_found", "nothing_to_withdraw"],
      }
    _ =>
      {
        name,
        footprint: [("Account", "update"), ("Freeze", "create")],
        fenced_entities: ["Account"],
        outcomes: ["frozen"],
        aborts: ["account_not_found", "already_frozen"],
      }
  }
}

///|
fn row_of(pairs : Array[(String, @driver.SqlValue)]) -> Row {
  let values : Row = Map([])
  for p in pairs {
    values[p.0] = p.1
  }
  values
}

///|
async fn tx_credit(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let amount = row_int(payload, "amount")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => {
      let _ = tx.create("Account", row_of([("id", vtext(account_id))]))
      match tx.read_fenced("Account", account_id) {
        Some(a) => a
        None => raise Internal("account vanished after creation")
      }
    }
  }
  let balance_after = row_int(account, "balance") + amount
  let seq = row_int(account, "seq") + 1L
  let created = tx.create(
    "LedgerEntry",
    row_of([
      ("id", pay(payload, "entry_id")),
      ("account_id", vtext(account_id)),
      ("kind", vtext("credit")),
      ("amount", vint(amount)),
      ("ledger_key", pay(payload, "ledger_key")),
      ("balance_after", vint(balance_after)),
      ("seq", vint(seq)),
    ]),
  )
  if !created {
    return "replayed"
  }
  tx.update(
    "Account",
    account_id,
    row_of([("balance", vint(balance_after)), ("seq", vint(seq))]),
  )
  "credited"
}

///|
async fn tx_withdraw(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  if row_bool(account, "frozen") {
    let _ = tx.create(
      "WithdrawalRequest",
      row_of([
        ("id", pay(payload, "request_id")),
        ("account_id", vtext(account_id)),
        ("status", vtext("rejected")),
      ]),
    )
    return "balance_frozen"
  }
  let amount = row_int(account, "balance")
  if amount <= 0L {
    raise BusinessAbort("nothing_to_withdraw")
  }
  let seq = row_int(account, "seq") + 1L
  tx.update(
    "Account",
    account_id,
    row_of([
      ("balance", vint(0L)),
      ("withdrawn_total", vint(row_int(account, "withdrawn_total") + amount)),
      ("seq", vint(seq)),
    ]),
  )
  let _ = tx.create(
    "WithdrawalRequest",
    row_of([
      ("id", pay(payload, "request_id")),
      ("account_id", vtext(account_id)),
      ("status", vtext("debited")),
      ("amount", vint(amount)),
      ("balance_after", vint(0L)),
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
      ("ledger_key", pay(payload, "request_id")),
      ("request_id", pay(payload, "request_id")),
      ("balance_after", vint(0L)),
      ("seq", vint(seq)),
    ]),
  )
  "withdrawn"
}

///|
/// `skip_frozen_check=true` is the negative control: the function body simply omits the check.
/// Nothing in the declaration changes, so no closed-world check can notice.
async fn tx_withdraw_without_freeze_check(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let amount = row_int(account, "balance")
  if amount <= 0L {
    raise BusinessAbort("nothing_to_withdraw")
  }
  let seq = row_int(account, "seq") + 1L
  tx.update(
    "Account",
    account_id,
    row_of([
      ("balance", vint(0L)),
      ("withdrawn_total", vint(row_int(account, "withdrawn_total") + amount)),
      ("seq", vint(seq)),
    ]),
  )
  let _ = tx.create(
    "WithdrawalRequest",
    row_of([
      ("id", pay(payload, "request_id")),
      ("account_id", vtext(account_id)),
      ("status", vtext("debited")),
      ("amount", vint(amount)),
      ("balance_after", vint(0L)),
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
      ("ledger_key", pay(payload, "request_id")),
      ("request_id", pay(payload, "request_id")),
      ("balance_after", vint(0L)),
      ("seq", vint(seq)),
    ]),
  )
  "withdrawn"
}

///|
async fn tx_freeze(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  if row_bool(account, "frozen") {
    raise BusinessAbort("already_frozen")
  }
  let seq = row_int(account, "seq") + 1L
  tx.update(
    "Account",
    account_id,
    row_of([("frozen", vbool(true)), ("seq", vint(seq))]),
  )
  let _ = tx.create(
    "Freeze",
    row_of([
      ("id", pay(payload, "freeze_id")),
      ("account_id", vtext(account_id)),
      ("reason", vtext("manual")),
      ("balance_at_freeze", vint(row_int(account, "balance"))),
      ("seq", vint(seq)),
    ]),
  )
  "frozen"
}
