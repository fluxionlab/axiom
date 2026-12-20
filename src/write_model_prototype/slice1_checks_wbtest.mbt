///|
fn print_compile(label : String, model : Model) -> Int32 {
  let errs = model.compile()
  println("MODEL \{label}: \{errs.length()} compile error(s)")
  for e in errs {
    println("  - " + e)
  }
  errs.length()
}

///|
/// Compile evidence for slice 1: what the closed-world check says when the freeze guard is
/// removed from the Account rules, and how far the declarations have to be stripped before the
/// model compiles again.
test "slice1 compile evidence: removing the freeze guard" {
  let baseline = print_compile("baseline", slice1_model())
  let guard_removed = print_compile(
    "freeze guard removed from rule debit_on_withdrawal",
    {
      entities: slice1_entities(),
      rules: slice1_rules(with_freeze_guard=false),
      interactions: slice1_interactions(),
    },
  )
  let also_abort = print_compile(
    "freeze guard removed + interaction no longer declares abort 'account_frozen'",
    {
      entities: slice1_entities(),
      rules: slice1_rules(with_freeze_guard=false),
      interactions: slice1_interactions(with_frozen_abort=false),
    },
  )
  let also_read = print_compile(
    "freeze guard removed + abort undeclared + decision no longer declares the fenced read",
    {
      entities: slice1_entities(),
      rules: slice1_rules(with_freeze_guard=false),
      interactions: slice1_interactions(
        with_frozen_abort=false,
        with_frozen_read=false,
      ),
    },
  )
  let everything = print_compile(
    "freeze guard removed + abort undeclared + read undeclared + gate declaration removed from Account",
    {
      entities: slice1_entities(with_gate=false),
      rules: slice1_rules(with_freeze_guard=false),
      interactions: slice1_interactions(
        with_frozen_abort=false,
        with_frozen_read=false,
      ),
    },
  )
  // Two unrelated declarations the closed-world check also refuses.
  let rules_bad_owner = slice1_rules()
  rules_bad_owner.push(
    Rule::new(
      "rewrite_amount",
      host="LedgerEntry",
      trigger="Freeze",
      target=ById(event_col="id", birth=false),
      missing_code="entry_missing",
      patch=[("amount", lit_i(0L))],
    ),
  )
  let bad_owner = print_compile("a rule patches a decision-owned column", {
    entities: slice1_entities(),
    rules: rules_bad_owner,
    interactions: slice1_interactions(),
  })
  let rules_bad_state = slice1_rules()
  rules_bad_state.push(
    Rule::new(
      "settle_request",
      host="WithdrawalRequest",
      trigger="Freeze",
      target=ById(event_col="id", birth=false),
      missing_code="request_missing",
      patch=[("status", lit_s("paid_out"))],
    ),
  )
  let bad_state = print_compile(
    "a rule moves a request to a state its entity does not declare",
    {
      entities: slice1_entities(),
      rules: rules_bad_state,
      interactions: slice1_interactions(),
    },
  )
  assert_eq(baseline, 0)
  assert_true(guard_removed > 0)
  assert_true(also_abort > 0)
  assert_true(also_read > 0)
  assert_eq(everything, 0)
  assert_true(bad_owner > 0)
  assert_true(bad_state > 0)
}

///|
async fn decide_withdraw_unguarded_returning(
  _ctx : Ctx,
  payload : Row,
) -> Decision {
  no_reads()
  {
    outcome: "withdrawn",
    rows: [
      new_row("WithdrawalRequest", [
        ("id", pay(payload, "request_id")),
        ("account_id", pay(payload, "account_id")),
      ]),
    ],
  }
}

///|
async fn decide_withdraw_advisory_returning(
  ctx : Ctx,
  payload : Row,
) -> Decision {
  let account_id = row_text(payload, "account_id")
  let account = match ctx.read_advisory("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let status = if row_bool(account, "frozen") {
    "rejected"
  } else {
    "requested"
  }
  {
    outcome: if status == "rejected" {
      "balance_frozen"
    } else {
      "withdrawn"
    },
    rows: [
      new_row("WithdrawalRequest", [
        ("id", pay(payload, "request_id")),
        ("account_id", vtext(account_id)),
        ("status", vtext(status)),
      ]),
    ],
  }
}

///|
async fn tx_credit_without_expectation(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let amount = row_int(payload, "amount")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise Internal("negative control expects a seeded account")
  }
  let balance_after = row_int(account, "balance") + amount
  let seq = row_int(account, "seq") + 1L
  let _ = tx.create(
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
  tx.update_without_expectation(
    "Account",
    account_id,
    row_of([("balance", vint(balance_after)), ("seq", vint(seq))]),
  )
  "credited"
}

///|
async fn print_control(
  admin : &@driver.DatabaseDriver,
  label : String,
  olog : Array[String],
  traces : Array[Array[String]],
  reports : Array[Report],
) -> Int32 {
  let violations = slice1_invariants(admin)
  println("CONTROL \{label}")
  for line in olog {
    println("  " + line)
  }
  for t in traces {
    for line in t {
      println("    " + line)
    }
  }
  println("  A: \{reports[0].show()}")
  println("  B: \{reports[1].show()}")
  for x in violations {
    println("  VIOLATION: " + x)
  }
  println(
    "RESULT control | \{label} | invariants=\{if violations.length() == 0 { "OK" } else { "VIOLATED" }}",
  )
  violations.length()
}

///|
/// Negative controls: the same interleavings and the same invariant checks, run against
/// variants with a protection removed. They show the harness detects what it claims to detect.
async test "slice1 negative controls" {
  @driver.with_isolated_pg_db("wm_s1_neg", max_connections=2, async fn(pg) {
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
    let model = slice1_model()
    create_tables(admin, model)
    let stripped : Model = {
      entities: slice1_entities(with_gate=false),
      rules: slice1_rules(with_freeze_guard=false),
      interactions: slice1_interactions(
        with_frozen_abort=false,
        with_frozen_read=false,
      ),
    }
    assert_eq(stripped.compile().length(), 0)
    let serial : Array[(Int32, String)] = [(0, "end"), (1, "end")]
    let both_decide : Array[(Int32, String)] = [
      (0, "decided"),
      (1, "decided"),
      (0, "end"),
      (1, "end"),
    ]

    // 1. Lifecycle shape with every freeze declaration stripped (the model that compiles).
    truncate_tables(admin, model)
    seed_account(admin, 100L)
    let t1 : Array[Array[String]] = [[], []]
    let a1 = Actor::new("A", t1[0])
    let b1 = Actor::new("B", t1[1])
    let r1 : Array[Report] = [Report::new(), Report::new()]
    let o1 : Array[String] = []
    run_schedule(
      admin,
      [a1, b1],
      [
        async fn() {
          r1[0] = dispatch_returning(
            stripped,
            da,
            RC,
            a1,
            "freeze",
            op_payload(OpFreeze, "A"),
            decide_freeze_returning,
          )
        },
        async fn() {
          r1[1] = dispatch_returning(
            stripped,
            dbb,
            RC,
            b1,
            "withdraw_all",
            op_payload(OpWithdraw, "B"),
            decide_withdraw_unguarded_returning,
          )
        },
      ],
      serial,
      o1,
    )
    let n1 = print_control(
      admin, "lifecycle, all freeze declarations stripped, RC, freeze then withdraw_all (serial)",
      o1, t1, r1,
    )

    // 2. Transaction function whose body omits the freeze check. Its declaration is unchanged.
    truncate_tables(admin, model)
    seed_account(admin, 100L)
    let t2 : Array[Array[String]] = [[], []]
    let a2 = Actor::new("A", t2[0])
    let b2 = Actor::new("B", t2[1])
    let r2 : Array[Report] = [Report::new(), Report::new()]
    let o2 : Array[String] = []
    run_schedule(
      admin,
      [a2, b2],
      [
        async fn() {
          r2[0] = dispatch_tx(
            model,
            da,
            RC,
            a2,
            slice1_tx_decl("freeze"),
            op_payload(OpFreeze, "A"),
            tx_freeze,
          )
        },
        async fn() {
          r2[1] = dispatch_tx(
            model,
            dbb,
            RC,
            b2,
            slice1_tx_decl("withdraw_all"),
            op_payload(OpWithdraw, "B"),
            tx_withdraw_without_freeze_check,
          )
        },
      ],
      serial,
      o2,
    )
    let n2 = print_control(
      admin, "tx-function, body omits the freeze check (declaration unchanged), RC, freeze then withdraw_all (serial)",
      o2, t2, r2,
    )

    // 3. Transaction function that updates without an expectation: lost update at RC ...
    let lost : Array[Int32] = []
    for iso in [RC, SER] {
      truncate_tables(admin, model)
      seed_account(admin, 100L)
      let t3 : Array[Array[String]] = [[], []]
      let a3 = Actor::new("A", t3[0])
      let b3 = Actor::new("B", t3[1])
      let r3 : Array[Report] = [Report::new(), Report::new()]
      let o3 : Array[String] = []
      run_schedule(
        admin,
        [a3, b3],
        [
          async fn() {
            r3[0] = dispatch_tx(
              model,
              da,
              iso,
              a3,
              slice1_tx_decl("credit"),
              op_payload(OpCredit(30L, "k-A"), "A"),
              tx_credit_without_expectation,
            )
          },
          async fn() {
            r3[1] = dispatch_tx(
              model,
              dbb,
              iso,
              b3,
              slice1_tx_decl("credit"),
              op_payload(OpCredit(50L, "k-B"), "B"),
              tx_credit_without_expectation,
            )
          },
        ],
        both_decide,
        o3,
      )
      lost.push(
        print_control(
          admin,
          "tx-function, update without expectation, \{iso.tag()}, credit||credit, both decide then A commits first",
          o3,
          t3,
          r3,
        ),
      )
    }
    // 4. Lifecycle shape, but the decision's read of `frozen` is declared advisory although the
    //    decision branches on it. The model compiles (the compiler cannot tell). The rule guard
    //    still protects the account; what is lost is the committed `balance_frozen` outcome.
    let advisory : Model = {
      entities: slice1_entities(),
      rules: slice1_rules(),
      interactions: slice1_interactions(frozen_read_advisory=true),
    }
    println(
      "MODEL read of Account.frozen declared advisory: \{advisory.compile().length()} compile error(s)",
    )
    truncate_tables(admin, model)
    seed_account(admin, 100L)
    let t4 : Array[Array[String]] = [[], []]
    let a4 = Actor::new("A", t4[0])
    let b4 = Actor::new("B", t4[1])
    let r4 : Array[Report] = [Report::new(), Report::new()]
    let o4 : Array[String] = []
    run_schedule(
      admin,
      [a4, b4],
      [
        async fn() {
          r4[0] = dispatch_returning(
            advisory,
            da,
            RC,
            a4,
            "freeze",
            op_payload(OpFreeze, "A"),
            decide_freeze_returning,
          )
        },
        async fn() {
          r4[1] = dispatch_returning(
            advisory,
            dbb,
            RC,
            b4,
            "withdraw_all",
            op_payload(OpWithdraw, "B"),
            decide_withdraw_advisory_returning,
          )
        },
      ],
      [(1, "decided"), (0, "end"), (1, "end")],
      o4,
    )
    let n4 = print_control(
      admin, "lifecycle, read of frozen misdeclared as advisory, RC, withdraw decides; freeze commits; withdraw continues",
      o4, t4, r4,
    )
    println(
      "RESULT control | misdeclared advisory read | withdraw status=\{r4[1].status} (a serial execution after the freeze would be committed:balance_frozen)",
    )
    assert_eq(advisory.compile().length(), 0)
    assert_eq(n4, 0)
    assert_eq(r4[1].status, "aborted:account_frozen")

    // 5. Residual opening: a decision closure that captured a database handle of its own writes
    //    outside the interaction's transaction. The framework has no way to see it, and the
    //    write survives the interaction's abort.
    truncate_tables(admin, model)
    seed_account(admin, 0L)
    let t5 : Array[String] = []
    let a5 = Actor::new("A", t5)
    a5.target = "end"
    let captured : &@driver.DatabaseDriver = dbb
    let r5 = dispatch_returning(
      model,
      da,
      RC,
      a5,
      "withdraw_all",
      op_payload(OpWithdraw, "A"),
      async fn(ctx, payload) {
        let _ = captured.execute(
          "INSERT INTO account_freeze (id, version, account_id, reason) VALUES ('side-door', 0, $1, 'written through a captured handle')",
          [pay(payload, "account_id")],
        )
        decide_withdraw_returning(ctx, payload)
      },
    )
    let side = db_rows(
      admin,
      "SELECT count(*) AS n FROM account_freeze WHERE id = 'side-door'",
      [],
    )
    println(
      "RESULT control | captured handle | interaction status=\{r5.status} | rows written outside the declared footprint that survived=\{row_int(side[0], "n")}",
    )
    assert_eq(r5.status, "aborted:nothing_to_withdraw")
    assert_eq(row_int(side[0], "n"), 1L)

    assert_true(n1 > 0)
    assert_true(n2 > 0)
    assert_true(lost[0] > 0)
    assert_eq(lost[1], 0)
  })
}
