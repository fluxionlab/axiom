///|
/// Experiments added after the second adversarial review of the design note. They leave the
/// models, pairs and tests of the earlier evidence untouched: every variant is derived here from
/// `ext_rules` / `ext_interactions`.

///|
/// A guard-only rule on the account, fired by a request the decision appended in the birth state
/// 'rejected'. It re-asserts, under the lock on the account, the comparison the decision made
/// when it chose that state. It has no patch; like every rule that fires on a row, it still
/// bumps the version of its host row (the re-assertion leaves a trace).
fn confirm_rejection_rule() -> Rule {
  Rule::new(
    "confirm_rejection",
    host="Account",
    trigger="WithdrawalRequest",
    when_=Some(eq(c("event.status"), lit_s("rejected"))),
    target=ById(event_col="account_id", birth=false),
    missing_code="account_not_found",
    guards=[
      {
        cond: @core.ScalarExpr::if_(
          cond=eq(c("event.reject_reason"), lit_s("insufficient")),
          then_expr=@core.ScalarExpr::and_(
            eq(c("host.frozen"), lit_b(false)),
            @core.ScalarExpr::lt(c("host.balance"), c("event.requested_amount")),
          ),
          else_expr=eq(c("host.frozen"), lit_b(true)),
        ),
        code: "rejection_not_justified",
      },
    ],
  )
}

///|
/// Variants of the extended model:
/// - `lean`: the rule that marks a request debited changes the state only; the request row
///   carries no copy of the amount, balance and sequence of the ledger entry a rule gave birth to;
/// - `confirm_rejection`: adds `confirm_rejection_rule`, declared by both withdrawals;
/// - `advisory`: the partial withdrawal declares its read of the account advisory.
fn review_model(
  style : Style,
  lean~ : Bool = false,
  confirm_rejection~ : Bool = false,
  advisory~ : Bool = false,
) -> Model {
  let rules : Array[Rule] = []
  for r in ext_rules(style) {
    if lean && r.name == "mark_request_debited" {
      rules.push({ ..r, patch: [("status", lit_s("debited"))], })
    } else {
      rules.push(r)
    }
  }
  if confirm_rejection {
    rules.push(confirm_rejection_rule())
  }
  let interactions : Array[InteractionDecl] = []
  for i in ext_interactions(style, balance_read_advisory=advisory) {
    if confirm_rejection && i.appends.contains("WithdrawalRequest") {
      let aborts = i.rule_aborts.copy()
      aborts.push("rejection_not_justified")
      interactions.push({ ..i, rule_aborts: aborts, })
    } else {
      interactions.push(i)
    }
  }
  let entities : Array[EntityDecl] = []
  for e in ext_entities(style) {
    if lean && e.name == "WithdrawalRequest" {
      // The request row has no column for the copied values at all.
      entities.push({
        ..e,
        cols: e.cols.filter(col => {
          !["amount", "balance_after", "seq"].contains(col.name)
        }),
      })
    } else {
      entities.push(e)
    }
  }
  { entities, rules, interactions, }
}

///|
/// A decision whose comparison is too strict: it also rejects a request equal to the balance.
async fn decide_withdraw_partial_too_strict_returning(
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
  if row_int(account, "balance") <= row_int(payload, "amount") {
    return {
      outcome: "insufficient_funds",
      rows: partial_request(payload, Some("insufficient")),
    }
  }
  { outcome: "withdrawn", rows: partial_request(payload, None), }
}

///|
/// Transaction function with the same too strict comparison.
async fn tx_withdraw_partial_too_strict(tx : TxCtx, payload : Row) -> String {
  let account_id = row_text(payload, "account_id")
  let account = match tx.read_fenced("Account", account_id) {
    Some(a) => a
    None => raise BusinessAbort("account_not_found")
  }
  let amount = row_int(payload, "amount")
  if !row_bool(account, "frozen") && row_int(account, "balance") <= amount {
    let _ = tx.create(
      "WithdrawalRequest",
      row_of([
        ("id", pay(payload, "request_id")),
        ("account_id", vtext(account_id)),
        ("requested_amount", vint(amount)),
        ("status", vtext("rejected")),
        ("reject_reason", vtext("insufficient")),
      ]),
    )
    return "insufficient_funds"
  }
  tx_withdraw_partial(tx, payload)
}

///|
fn print_birth_state_check(label : String, model : Model) -> Int32 {
  let errs = model.compile(reassert_birth_states=true)
  println(
    "MODEL \{label}, with the check that every birth state is re-asserted: \{errs.length()} compile error(s)",
  )
  for e in errs {
    println("  - " + e)
  }
  errs.length()
}

///|
/// Compile evidence for the variants.
test "slice1 review: compile evidence" {
  for style in [WriteBack, BirthsOnly] {
    let tag = style.tag()
    let n0 = print_compile_with("\{tag}: baseline", ext_model(style))
    assert_eq(n0, 0)
    let n1 = print_birth_state_check("\{tag}: baseline", ext_model(style))
    assert_true(n1 > 0)
    let confirmed = review_model(style, confirm_rejection=true)
    let n2 = print_compile_with(
      "\{tag}: rejection confirmed by a guard-only rule",
      confirmed,
    )
    assert_eq(n2, 0)
    let n3 = print_birth_state_check(
      "\{tag}: rejection confirmed by a guard-only rule",
      confirmed,
    )
    assert_eq(n3, 0)
    // The confirming rule without its declaration by the interactions.
    let undeclared : Model = {
      entities: ext_entities(style),
      rules: confirmed.rules,
      interactions: ext_interactions(style),
    }
    let n4 = print_compile_with(
      "\{tag}: rejection confirmed by a rule, abort code not declared by the withdrawals",
      undeclared,
    )
    assert_true(n4 > 0)
  }
  let lean = review_model(BirthsOnly, lean=true)
  let n5 = print_compile_with(
    "births-only without copied columns: baseline", lean,
  )
  assert_eq(n5, 0)
  for r in lean.rules {
    if r.name == "mark_request_debited" {
      let cols : Array[String] = []
      for p in r.patch {
        cols.push(p.0)
      }
      println(
        "  rule mark_request_debited patches: \{cols.join(", ")}; rules with write-back in this model: \{count_write_backs(lean)}",
      )
      for e in lean.entities {
        if e.name == "WithdrawalRequest" {
          println(
            "  columns of WithdrawalRequest: \{e.cols.map(col => col.name).join(", ")}",
          )
        }
      }
    }
  }
}

///|
/// The rejection path: who checks a rejection the decision chose on the basis of the balance.
async test "slice1 review: rejection path controls" {
  let alone : Array[(Int32, String)] = [(0, "end")]
  let one_then_other : Array[(Int32, String)] = [
    (1, "decided"),
    (0, "end"),
    (1, "end"),
  ]
  for style in [WriteBack, BirthsOnly] {
    let suite = match style {
      WriteBack => "wm_rv_rej_w"
      BirthsOnly => "wm_rv_rej_b"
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
      let confirmed = review_model(style, confirm_rejection=true)
      assert_eq(confirmed.compile().length(), 0)
      // The variants add no table, so one set of tables serves all of them.
      create_tables(admin, model)
      // The account holds 100; the request is for exactly 100.
      let whole_balance : Array[Turn] = [
        { op: OpWithdrawPartial(100L), isolation: RC, conn: 0, },
      ]

      // 0. Reference: the correct decision.
      let r0 = multi_case(
        admin,
        drivers,
        model,
        style,
        "rejection",
        "\{tag} | correct decision, request equal to the balance | alone",
        whole_balance,
        alone,
        async fn(m, db, iso, actor, op) {
          run_op(LifecycleReturning, m, db, iso, actor, op, style~)
        },
      )
      assert_eq(r0.reports[0].status, "committed:withdrawn")
      assert_eq(r0.serial, "A")

      // 1. The decision is too strict; the rules are the ones of the note. Nothing fires on a
      //    request born 'rejected', so nothing checks the rejection.
      let r1 = multi_case(
        admin,
        drivers,
        model,
        style,
        "rejection",
        "\{tag} | decision too strict (rejects a request equal to the balance), rules unchanged | alone",
        whole_balance,
        alone,
        async fn(m, db, iso, actor, op) {
          dispatch_returning(
            m,
            db,
            iso,
            actor,
            "withdraw_partial",
            op_payload(op, actor.name),
            decide_withdraw_partial_too_strict_returning,
          )
        },
      )
      assert_eq(r1.reports[0].status, "committed:insufficient_funds")
      assert_eq(r1.violations.length(), 0)
      assert_eq(r1.serial, "NONE")

      // 2. The same mistake in a transaction function.
      if style is WriteBack {
        let r2 = multi_case(
          admin,
          drivers,
          model,
          style,
          "rejection",
          "tx-function | body too strict (rejects a request equal to the balance) | alone",
          whole_balance,
          alone,
          async fn(m, db, iso, actor, op) {
            dispatch_tx(
              m,
              db,
              iso,
              actor,
              ext_tx_decl("withdraw_partial"),
              op_payload(op, actor.name),
              tx_withdraw_partial_too_strict,
            )
          },
        )
        assert_eq(r2.reports[0].status, "committed:insufficient_funds")
        assert_eq(r2.serial, "NONE")
      }

      // 3. The same too strict decision, with the rule that confirms a rejection.
      let r3 = multi_case(
        admin,
        drivers,
        confirmed,
        style,
        "rejection",
        "\{tag} | decision too strict, rejection confirmed by a rule | alone",
        whole_balance,
        alone,
        async fn(m, db, iso, actor, op) {
          dispatch_returning(
            m,
            db,
            iso,
            actor,
            "withdraw_partial",
            op_payload(op, actor.name),
            decide_withdraw_partial_too_strict_returning,
          )
        },
        check_serial=false,
      )
      assert_eq(r3.reports[0].status, "aborted:rejection_not_justified")
      assert_eq(r3.violations.length(), 0)

      // 4. The correct decision with the confirming rule, on the same request.
      let r4 = multi_case(
        admin,
        drivers,
        confirmed,
        style,
        "rejection",
        "\{tag} | correct decision, rejection confirmed by a rule, request equal to the balance | alone",
        whole_balance,
        alone,
        async fn(m, db, iso, actor, op) {
          run_op(LifecycleReturning, m, db, iso, actor, op, style~)
        },
      )
      assert_eq(r4.reports[0].status, "committed:withdrawn")

      // 5. A rejection that goes stale: the credit that covers the request commits after the
      //    decision. Correct declarations: the decision is run again and the request is debited.
      let racing : Array[Turn] = [
        { op: OpCredit(40L, "k-A"), isolation: RC, conn: 0, },
        { op: OpWithdrawPartial(120L), isolation: RC, conn: 1, },
      ]
      let r5 = multi_case(
        admin,
        drivers,
        confirmed,
        style,
        "rejection",
        "\{tag} | correct declarations, rejection confirmed by a rule | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          run_op(LifecycleReturning, m, db, iso, actor, op, style~)
        },
      )
      assert_eq(r5.reports[1].status, "committed:withdrawn")
      assert_eq(r5.violations.length(), 0)

      // 6. The same race with the read of the account declared advisory: without the
      //    confirming rule the stale rejection commits; with it the transaction aborts.
      let advisory_plain = review_model(style, advisory=true)
      assert_eq(advisory_plain.compile().length(), 0)
      let r6 = multi_case(
        admin,
        drivers,
        advisory_plain,
        style,
        "rejection",
        "\{tag} | balance read declared advisory, rules unchanged | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          match op {
            OpWithdrawPartial(_) =>
              dispatch_returning(
                m,
                db,
                iso,
                actor,
                "withdraw_partial",
                op_payload(op, actor.name),
                decide_withdraw_partial_advisory_returning,
              )
            _ => run_op(LifecycleReturning, m, db, iso, actor, op, style~)
          }
        },
      )
      assert_eq(r6.reports[1].status, "committed:insufficient_funds")
      let advisory_confirmed = review_model(
        style,
        advisory=true,
        confirm_rejection=true,
      )
      assert_eq(advisory_confirmed.compile().length(), 0)
      let r7 = multi_case(
        admin,
        drivers,
        advisory_confirmed,
        style,
        "rejection",
        "\{tag} | balance read declared advisory, rejection confirmed by a rule | B decides; A runs to commit; B continues",
        racing,
        one_then_other,
        async fn(m, db, iso, actor, op) {
          match op {
            OpWithdrawPartial(_) =>
              dispatch_returning(
                m,
                db,
                iso,
                actor,
                "withdraw_partial",
                op_payload(op, actor.name),
                decide_withdraw_partial_advisory_returning,
              )
            _ => run_op(LifecycleReturning, m, db, iso, actor, op, style~)
          }
        },
      )
      assert_eq(r7.reports[1].status, "aborted:rejection_not_justified")
      assert_eq(r7.violations.length(), 0)
    })
  }
}

///|
/// The 448-case matrix on the model whose rejections are confirmed by a rule.
async test "slice1 review: matrix with the rejection confirmed by a rule / return rows and outcome" {
  let t = slice1_matrix(
    LifecycleReturning,
    "wm_rv_conf",
    style=BirthsOnly,
    extended=true,
    variant=" [rejection confirmed by a rule]",
    model_override=Some(review_model(BirthsOnly, confirm_rejection=true)),
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
fn lean_matrix_model() -> Model {
  review_model(BirthsOnly, lean=true)
}

///|
async test "slice1 review: births-only without copied columns / return rows and outcome" {
  let t = slice1_matrix(
    LifecycleReturning,
    "wm_rv_lean_ret",
    style=BirthsOnly,
    extended=true,
    lean=true,
    variant=" [no copied columns]",
    model_override=Some(lean_matrix_model()),
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 review: births-only without copied columns / restricted write context (optimistic reads)" {
  let t = slice1_matrix(
    LifecycleContextOptimistic,
    "wm_rv_lean_ctxo",
    style=BirthsOnly,
    extended=true,
    lean=true,
    variant=" [no copied columns]",
    model_override=Some(lean_matrix_model()),
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
async test "slice1 review: births-only without copied columns / restricted write context (locking reads)" {
  let t = slice1_matrix(
    LifecycleContextLocking,
    "wm_rv_lean_ctxl",
    style=BirthsOnly,
    extended=true,
    lean=true,
    variant=" [no copied columns]",
    model_override=Some(lean_matrix_model()),
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
/// Pairs in which a requested amount equals the balance at some point. The account starts at
/// 100.
fn boundary_pairs() -> Array[Pair] {
  [
    {
      name: "credit||withdraw_partial(exactly covered only after the credit)",
      seeded: true,
      a: OpCredit(40L, "k-A"),
      b: OpWithdrawPartial(140L),
    },
    {
      name: "credit||withdraw_partial(exactly covered before the credit)",
      seeded: true,
      a: OpCredit(40L, "k-A"),
      b: OpWithdrawPartial(100L),
    },
    {
      name: "withdraw_partial||withdraw_partial(the first takes the whole balance)",
      seeded: true,
      a: OpWithdrawPartial(100L),
      b: OpWithdrawPartial(60L),
    },
    {
      name: "withdraw_partial||withdraw_partial(together they take the whole balance)",
      seeded: true,
      a: OpWithdrawPartial(60L),
      b: OpWithdrawPartial(40L),
    },
  ]
}

///|
async test "slice1 review: amounts equal to the balance" {
  let runs : Array[(Impl, Style, String)] = [
    (LifecycleReturning, WriteBack, "wm_rv_bnd_1"),
    (LifecycleReturning, BirthsOnly, "wm_rv_bnd_2"),
    (LifecycleContextOptimistic, BirthsOnly, "wm_rv_bnd_3"),
    (LifecycleContextLocking, BirthsOnly, "wm_rv_bnd_4"),
    (TxFunctionOptimistic, WriteBack, "wm_rv_bnd_5"),
    (TxFunctionLocking, WriteBack, "wm_rv_bnd_6"),
  ]
  for run in runs {
    let t = slice1_matrix(
      run.0,
      run.2,
      style=run.1,
      extended=true,
      variant=" [amounts equal to the balance]",
      pairs_override=Some(boundary_pairs()),
    )
    assert_eq(t.violations + t.non_serial + t.failed, 0)
  }
}

///|
/// The 448-case matrix with the fenced reads of the return-rows convention taking their lock
/// when the decision first reads (lock strength from the declaration).
async test "slice1 review: matrix with fenced reads locking when first read / return rows and outcome" {
  let t = slice1_matrix(
    LifecycleReturning,
    "wm_rv_lockfirst",
    style=BirthsOnly,
    extended=true,
    static_lock=true,
    lock_reads_first=true,
    variant=" [fenced reads lock when first read]",
  )
  assert_eq(t.violations + t.non_serial + t.failed, 0)
}

///|
/// The pieces the note recommends, as one model: births-only without copied columns, every
/// rejection confirmed by a rule, the lock on a fenced row taken from the declaration. Run once
/// with the lock taken after the decision and once with the lock taken when first read.
async test "slice1 review: the recommended pieces as one model / return rows and outcome" {
  let model = review_model(BirthsOnly, lean=true, confirm_rejection=true)
  assert_eq(model.compile(reassert_birth_states=true).length(), 0)
  let t1 = slice1_matrix(
    LifecycleReturning,
    "wm_rv_all_1",
    style=BirthsOnly,
    extended=true,
    lean=true,
    static_lock=true,
    variant=" [no copied columns, rejection confirmed by a rule]",
    model_override=Some(model),
  )
  assert_eq(t1.violations + t1.non_serial + t1.failed, 0)
  let t2 = slice1_matrix(
    LifecycleReturning,
    "wm_rv_all_2",
    style=BirthsOnly,
    extended=true,
    lean=true,
    static_lock=true,
    lock_reads_first=true,
    variant=" [no copied columns, rejection confirmed by a rule, fenced reads lock when first read]",
    model_override=Some(model),
  )
  assert_eq(t2.violations + t2.non_serial + t2.failed, 0)
}
