///|
/// Slice 1, extended domain: the same account, plus
///
/// - `withdraw_partial`: withdraws a requested amount. On a frozen account it commits a rejected
///   WithdrawalRequest with outcome `balance_frozen` (checked first); when the balance is smaller
///   than the requested amount it commits a rejected WithdrawalRequest with outcome
///   `insufficient_funds`; on a missing account it aborts with `account_not_found`.
/// - two styles of carrying rule-derived values to rows:
///   - `WriteBack`: the rule that changes the Account writes derived values back to the row that
///     triggered it (the style of the original slice);
///   - `BirthsOnly`: decisions append instruction rows only; every row carrying a derived value is
///     given birth by a rule, and the request's state transition is triggered by the birth of the
///     debit ledger entry. No rule writes back.
///
/// The requested amount is a fact supplied by the caller and owned by the decision. A rejected
/// request carries the reason the decision chose and nothing computed from the balance.
priv enum Style {
  WriteBack
  BirthsOnly
}

///|
fn Style::tag(self : Style) -> String {
  match self {
    WriteBack => "write-back"
    BirthsOnly => "births-only"
  }
}

///|
/// How the partial-debit rule re-asserts the balance comparison of the decision.
priv enum BalanceGuard {
  /// `host.balance >= event.requested_amount`.
  Sufficient
  /// `host.balance > 0`: mentions the column but does not state the comparison.
  PositiveOnly
  /// No guard over the balance.
  Absent
}

///|
fn ext_entities(style : Style) -> Array[EntityDecl] {
  let null = @driver.SqlValue::Null
  let out : Array[EntityDecl] = [
    EntityDecl::new(
      "Account",
      "account",
      [
        col_ruled("balance", TInt, vint(0L)),
        col_ruled("withdrawn_total", TInt, vint(0L)),
        col_ruled("frozen", TBool, vbool(false)),
        col_ruled("seq", TInt, vint(0L)),
      ],
      gates=[{ column: "frozen", triggers: ["WithdrawalRequest"], }],
    ),
  ]
  match style {
    WriteBack =>
      out.push(
        EntityDecl::new(
          "LedgerEntry",
          "ledger_entry",
          [
            col_decided("account_id", TText),
            col_decided("kind", TText),
            col_decided("amount", TInt),
            col_decided("entry_key", TText),
            col_decided("request_id", TText, nullable=true),
            col_ruled("balance_after", TInt, null, nullable=true),
            col_ruled("seq", TInt, null, nullable=true),
          ],
          unique_key=["entry_key"],
        ),
      )
    BirthsOnly =>
      // Never appended by a decision: every column is set by the rule that gives birth to it.
      out.push(
        EntityDecl::new("LedgerEntry", "ledger_entry", [
          col_ruled("account_id", TText, null, nullable=true),
          col_ruled("kind", TText, null, nullable=true),
          col_ruled("amount", TInt, null, nullable=true),
          col_ruled("entry_key", TText, null, nullable=true),
          col_ruled("request_id", TText, null, nullable=true),
          col_ruled("balance_after", TInt, null, nullable=true),
          col_ruled("seq", TInt, null, nullable=true),
        ]),
      )
  }
  out.push(
    EntityDecl::new(
      "WithdrawalRequest",
      "withdrawal_request",
      [
        col_decided("account_id", TText),
        col_decided("requested_amount", TInt, nullable=true),
        col_decided("reject_reason", TText, nullable=true),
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
  )
  match style {
    WriteBack =>
      out.push(
        EntityDecl::new("Freeze", "account_freeze", [
          col_decided("account_id", TText),
          col_decided("reason", TText),
          col_ruled("balance_at_freeze", TInt, null, nullable=true),
          col_ruled("seq", TInt, null, nullable=true),
        ]),
      )
    BirthsOnly => {
      out.push(
        EntityDecl::new("Freeze", "account_freeze", [
          col_ruled("account_id", TText, null, nullable=true),
          col_ruled("reason", TText, null, nullable=true),
          col_ruled("balance_at_freeze", TInt, null, nullable=true),
          col_ruled("seq", TInt, null, nullable=true),
        ]),
      )
      // Instruction rows: facts supplied by the decision, no rule-owned column.
      out.push(
        EntityDecl::new(
          "CreditInstruction",
          "credit_instruction",
          [
            col_decided("account_id", TText),
            col_decided("amount", TInt),
            col_decided("entry_key", TText),
          ],
          unique_key=["entry_key"],
        ),
      )
      out.push(
        EntityDecl::new("FreezeOrder", "freeze_order", [
          col_decided("account_id", TText),
          col_decided("reason", TText),
        ]),
      )
    }
  }
  out
}

///|
fn debit_birth(amount : @core.ScalarExpr) -> Birth {
  {
    entity: "LedgerEntry",
    id: c("event.id"),
    values: [
      ("account_id", c("event.account_id")),
      ("kind", lit_s("debit")),
      ("amount", amount),
      ("entry_key", c("event.id")),
      ("request_id", c("event.id")),
      ("balance_after", c("host_after.balance")),
      ("seq", c("host_after.seq")),
    ],
  }
}

///|
/// The white-box rules of the extended domain. Every change of an Account row is here; the
/// balance arithmetic (addition for credits, subtraction for debits) appears nowhere else.
fn ext_rules(
  style : Style,
  balance_guard~ : BalanceGuard = Sufficient,
  cyclic~ : Bool = false,
) -> Array[Rule] {
  let next_seq = @core.ScalarExpr::add(c("host.seq"), lit_i(1L))
  let requested = eq(c("event.status"), lit_s("requested"))
  let whole = @core.ScalarExpr::And(
    requested,
    @core.ScalarExpr::IsNull(c("event.requested_amount")),
  )
  let partial = @core.ScalarExpr::And(
    requested,
    @core.ScalarExpr::IsNotNull(c("event.requested_amount")),
  )
  let not_frozen : Guard = {
    cond: eq(c("host.frozen"), lit_b(false)),
    code: "account_frozen",
  }
  let partial_guards : Array[Guard] = [not_frozen]
  match balance_guard {
    Sufficient =>
      partial_guards.push({
        cond: @core.ScalarExpr::gte(
          c("host.balance"),
          c("event.requested_amount"),
        ),
        code: "insufficient_balance",
      })
    PositiveOnly =>
      partial_guards.push({
        cond: @core.ScalarExpr::gt(c("host.balance"), lit_i(0L)),
        code: "insufficient_balance",
      })
    Absent => ()
  }
  let derived_on_trigger : Array[(String, @core.ScalarExpr)] = [
    ("balance_after", c("host_after.balance")),
    ("seq", c("host_after.seq")),
  ]
  let rules : Array[Rule] = []
  // Credit.
  match style {
    WriteBack =>
      rules.push(
        Rule::new(
          "apply_credit",
          host="Account",
          trigger="LedgerEntry",
          when_=Some(eq(c("event.kind"), lit_s("credit"))),
          target=ById(event_col="account_id", birth=true),
          patch=[
            (
              "balance",
              @core.ScalarExpr::add(c("host.balance"), c("event.amount")),
            ),
            ("seq", next_seq),
          ],
          write_back=derived_on_trigger,
        ),
      )
    BirthsOnly =>
      rules.push(
        Rule::new(
          "apply_credit",
          host="Account",
          trigger="CreditInstruction",
          target=ById(event_col="account_id", birth=true),
          patch=[
            (
              "balance",
              @core.ScalarExpr::add(c("host.balance"), c("event.amount")),
            ),
            ("seq", next_seq),
          ],
          births=[
            {
              entity: "LedgerEntry",
              id: c("event.id"),
              values: [
                ("account_id", c("event.account_id")),
                ("kind", lit_s("credit")),
                ("amount", c("event.amount")),
                ("entry_key", c("event.entry_key")),
                ("balance_after", c("host_after.balance")),
                ("seq", c("host_after.seq")),
              ],
            },
          ],
        ),
      )
  }
  // Withdrawal of the whole balance.
  rules.push(
    Rule::new(
      "debit_on_withdrawal",
      host="Account",
      trigger="WithdrawalRequest",
      when_=Some(whole),
      target=ById(event_col="account_id", birth=false),
      missing_code="account_not_found",
      guards=[
        not_frozen,
        {
          cond: @core.ScalarExpr::gt(c("host.balance"), lit_i(0L)),
          code: "nothing_to_withdraw",
        },
      ],
      patch=[
        ("balance", lit_i(0L)),
        (
          "withdrawn_total",
          @core.ScalarExpr::add(c("host.withdrawn_total"), c("host.balance")),
        ),
        ("seq", next_seq),
      ],
      write_back=match style {
        WriteBack =>
          [
            ("status", lit_s("debited")),
            ("amount", c("host.balance")),
            ("balance_after", c("host_after.balance")),
            ("seq", c("host_after.seq")),
          ]
        BirthsOnly => []
      },
      births=[debit_birth(c("host.balance"))],
    ),
  )
  // Withdrawal of a requested amount.
  rules.push(
    Rule::new(
      "debit_on_partial_withdrawal",
      host="Account",
      trigger="WithdrawalRequest",
      when_=Some(partial),
      target=ById(event_col="account_id", birth=false),
      missing_code="account_not_found",
      guards=partial_guards,
      patch=[
        (
          "balance",
          @core.ScalarExpr::sub(c("host.balance"), c("event.requested_amount")),
        ),
        (
          "withdrawn_total",
          @core.ScalarExpr::add(
            c("host.withdrawn_total"),
            c("event.requested_amount"),
          ),
        ),
        ("seq", next_seq),
      ],
      write_back=match style {
        WriteBack =>
          [
            ("status", lit_s("debited")),
            ("amount", c("event.requested_amount")),
            ("balance_after", c("host_after.balance")),
            ("seq", c("host_after.seq")),
          ]
        BirthsOnly => []
      },
      births=[debit_birth(c("event.requested_amount"))],
    ),
  )
  // Freeze.
  let freeze_guards : Array[Guard] = [
    { cond: eq(c("host.frozen"), lit_b(false)), code: "already_frozen", },
  ]
  match style {
    WriteBack =>
      rules.push(
        Rule::new(
          "freeze_account",
          host="Account",
          trigger="Freeze",
          target=ById(event_col="account_id", birth=false),
          missing_code="account_not_found",
          guards=freeze_guards,
          patch=[("frozen", lit_b(true)), ("seq", next_seq)],
          write_back=[
            ("balance_at_freeze", c("host.balance")),
            ("seq", c("host_after.seq")),
          ],
        ),
      )
    BirthsOnly => {
      rules.push(
        Rule::new(
          "freeze_account",
          host="Account",
          trigger="FreezeOrder",
          target=ById(event_col="account_id", birth=false),
          missing_code="account_not_found",
          guards=freeze_guards,
          patch=[("frozen", lit_b(true)), ("seq", next_seq)],
          births=[
            {
              entity: "Freeze",
              id: c("event.id"),
              values: [
                ("account_id", c("event.account_id")),
                ("reason", c("event.reason")),
                ("balance_at_freeze", c("host.balance")),
                ("seq", c("host_after.seq")),
              ],
            },
          ],
        ),
      )
      // The request's transition is triggered by the birth of the debit ledger entry. Its patch
      // reads the born row (`event.*`), which a rule computed; it copies nothing a decision
      // computed.
      rules.push(
        Rule::new(
          "mark_request_debited",
          host="WithdrawalRequest",
          trigger="LedgerEntry",
          when_=Some(eq(c("event.kind"), lit_s("debit"))),
          target=ById(event_col="request_id", birth=false),
          missing_code="request_not_found",
          guards=[
            {
              cond: eq(c("host.status"), lit_s("requested")),
              code: "request_not_open",
            },
          ],
          patch=[
            ("status", lit_s("debited")),
            ("amount", c("event.amount")),
            ("balance_after", c("event.balance_after")),
            ("seq", c("event.seq")),
          ],
          births=if cyclic {
            // Compile-evidence control only: a debited request gives birth to another ledger
            // entry, which would mark a request again.
            [
              {
                entity: "LedgerEntry",
                id: c("host.id"),
                values: [
                  ("account_id", c("event.account_id")),
                  ("kind", lit_s("debit")),
                  ("amount", c("event.amount")),
                  ("request_id", c("host.id")),
                ],
              },
            ]
          } else {
            []
          },
        ),
      )
    }
  }
  rules
}

///|
fn ext_interactions(
  style : Style,
  balance_read~ : Bool = true,
  balance_read_advisory~ : Bool = false,
  with_insufficient_abort~ : Bool = true,
  with_request_rule_aborts~ : Bool = true,
) -> Array[InteractionDecl] {
  let credit_appends = match style {
    WriteBack => "LedgerEntry"
    BirthsOnly => "CreditInstruction"
  }
  let freeze_appends = match style {
    WriteBack => "Freeze"
    BirthsOnly => "FreezeOrder"
  }
  // Both withdrawal interactions append the same entity, so each must declare every abort a
  // rule fired by that entity can raise (the closure is per entity, not per row value).
  let withdraw_aborts = [
    "account_not_found", "account_frozen", "nothing_to_withdraw",
  ]
  if with_insufficient_abort {
    withdraw_aborts.push("insufficient_balance")
  }
  if style is BirthsOnly && with_request_rule_aborts {
    withdraw_aborts.push("request_not_found")
    withdraw_aborts.push("request_not_open")
  }
  [
    {
      name: "credit",
      appends: [credit_appends],
      guard_reads: [],
      outcomes: ["credited"],
      decision_aborts: [],
      rule_aborts: [],
    },
    {
      name: "withdraw_all",
      appends: ["WithdrawalRequest"],
      guard_reads: [Fenced(entity="Account", columns=["frozen"])],
      outcomes: ["withdrawn", "balance_frozen"],
      decision_aborts: ["account_not_found"],
      rule_aborts: withdraw_aborts,
    },
    {
      name: "withdraw_partial",
      appends: ["WithdrawalRequest"],
      guard_reads: if balance_read_advisory {
        [Advisory(entity="Account")]
      } else if balance_read {
        [Fenced(entity="Account", columns=["frozen", "balance"])]
      } else {
        [Fenced(entity="Account", columns=["frozen"])]
      },
      outcomes: ["withdrawn", "balance_frozen", "insufficient_funds"],
      decision_aborts: ["account_not_found"],
      rule_aborts: withdraw_aborts,
    },
    {
      name: "freeze",
      appends: [freeze_appends],
      guard_reads: [],
      outcomes: ["frozen"],
      decision_aborts: [],
      rule_aborts: ["account_not_found", "already_frozen"],
    },
  ]
}

///|
fn ext_model(style : Style) -> Model {
  {
    entities: ext_entities(style),
    rules: ext_rules(style),
    interactions: ext_interactions(style),
  }
}

// ---------------------------------------------------------------------------------------------
// Extended decisions, "return rows and outcome" convention. A comparison, no arithmetic.
// ---------------------------------------------------------------------------------------------

///|
fn partial_request(payload : Row, rejected_because : String?) -> Array[NewRow] {
  let pairs : Array[(String, @driver.SqlValue)] = [
    ("id", pay(payload, "request_id")),
    ("account_id", pay(payload, "account_id")),
    ("requested_amount", pay(payload, "amount")),
  ]
  match rejected_because {
    Some(reason) => {
      pairs.push(("status", vtext("rejected")))
      pairs.push(("reject_reason", vtext(reason)))
    }
    None => ()
  }
  [new_row("WithdrawalRequest", pairs)]
}

///|
async fn decide_withdraw_partial_returning(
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
  if row_int(account, "balance") < row_int(payload, "amount") {
    // A business failure that depends on the balance and still commits a fact.
    return {
      outcome: "insufficient_funds",
      rows: partial_request(payload, Some("insufficient")),
    }
  }
  { outcome: "withdrawn", rows: partial_request(payload, None), }
}

///|
/// Births-only style: the decision appends an instruction; the ledger entry is born by a rule.
async fn decide_credit_instruction_returning(
  _ctx : Ctx,
  payload : Row,
) -> Decision {
  no_reads()
  {
    outcome: "credited",
    rows: [
      new_row("CreditInstruction", [
        ("id", pay(payload, "entry_id")),
        ("account_id", pay(payload, "account_id")),
        ("amount", pay(payload, "amount")),
        ("entry_key", pay(payload, "entry_key")),
      ]),
    ],
  }
}

///|
async fn decide_freeze_order_returning(_ctx : Ctx, payload : Row) -> Decision {
  no_reads()
  {
    outcome: "frozen",
    rows: [
      new_row("FreezeOrder", [
        ("id", pay(payload, "freeze_id")),
        ("account_id", pay(payload, "account_id")),
        ("reason", vtext("manual")),
      ]),
    ],
  }
}

// ---------------------------------------------------------------------------------------------
// Extended decisions, "restricted write context" convention: the same decisions, with the rows
// appended immediately.
// ---------------------------------------------------------------------------------------------

///|
async fn append_decided(ctx : Ctx, d : Decision) -> String {
  for nr in d.rows {
    let _ = ctx.append(nr.entity, nr.values)
  }
  d.outcome
}

///|
async fn decide_withdraw_partial_context(ctx : Ctx, payload : Row) -> String {
  append_decided(ctx, decide_withdraw_partial_returning(ctx, payload))
}

///|
async fn decide_credit_instruction_context(ctx : Ctx, payload : Row) -> String {
  append_decided(ctx, decide_credit_instruction_returning(ctx, payload))
}

///|
async fn decide_freeze_order_context(ctx : Ctx, payload : Row) -> String {
  append_decided(ctx, decide_freeze_order_returning(ctx, payload))
}

// ---------------------------------------------------------------------------------------------
// Extended transaction-function shape: the partial withdrawal written as one function body.
// ---------------------------------------------------------------------------------------------

///|
fn ext_tx_decl(name : String) -> TxDecl {
  if name == "withdraw_partial" {
    {
      name,
      footprint: [
        ("Account", "update"),
        ("WithdrawalRequest", "create"),
        ("LedgerEntry", "create"),
      ],
      fenced_entities: ["Account"],
      outcomes: ["withdrawn", "balance_frozen", "insufficient_funds"],
      aborts: ["account_not_found"],
    }
  } else {
    slice1_tx_decl(name)
  }
}

///|
async fn tx_withdraw_partial(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let amount = row_int(payload, "amount")
  let rejected_because : String? = if row_bool(account, "frozen") {
    Some("frozen")
  } else if row_int(account, "balance") < amount {
    Some("insufficient")
  } else {
    None
  }
  match rejected_because {
    Some(reason) => {
      let _ = tx.create(
        "WithdrawalRequest",
        row_of([
          ("id", pay(payload, "request_id")),
          ("account_id", vtext(account_id)),
          ("requested_amount", vint(amount)),
          ("status", vtext("rejected")),
          ("reject_reason", vtext(reason)),
        ]),
      )
      return if reason == "frozen" {
        "balance_frozen"
      } else {
        "insufficient_funds"
      }
    }
    None => ()
  }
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
