///|
/// A decision that stays inside its footprint for the first row and leaves it with the second.
async fn decide_withdraw_then_stray_returning(
  ctx : Ctx,
  payload : Row,
) -> Decision {
  let d = decide_withdraw_returning(ctx, payload)
  {
    outcome: d.outcome,
    rows: [
      d.rows[0],
      new_row("Freeze", [
        ("id", vtext("stray")),
        ("account_id", pay(payload, "account_id")),
        ("reason", vtext("not declared by withdraw_all")),
      ]),
    ],
  }
}

///|
async fn decide_withdraw_then_stray_context(ctx : Ctx, payload : Row) -> String {
  let outcome = decide_withdraw_context(ctx, payload)
  let stray : Row = Map([])
  stray["id"] = vtext("stray")
  stray["account_id"] = pay(payload, "account_id")
  stray["reason"] = vtext("not declared by withdraw_all")
  let _ = ctx.append("Freeze", stray)
  outcome
}

///|
fn pair_rows(payload : Row, who : String) -> Array[NewRow] {
  [
    new_row("LedgerEntry", [
      ("id", vtext("entry-" + who + "-1")),
      ("account_id", pay(payload, "first_account")),
      ("kind", vtext("credit")),
      ("amount", vint(10L)),
      ("ledger_key", vtext("pair-" + who + "-1")),
    ]),
    new_row("LedgerEntry", [
      ("id", vtext("entry-" + who + "-2")),
      ("account_id", pay(payload, "second_account")),
      ("kind", vtext("credit")),
      ("amount", vint(10L)),
      ("ledger_key", vtext("pair-" + who + "-2")),
    ]),
  ]
}

///|
/// Calling-convention comparison on the lifecycle shape.
///
/// (1) Where a footprint violation is detected: before any write, or after rows were written.
/// (2) Lock acquisition order when one interaction touches two rows: canonical order computed
///     from the returned rows, or the order in which the decision happens to append.
async test "slice1 calling conventions: footprint check and lock order" {
  @driver.with_isolated_pg_db("wm_s1_conv", max_connections=2, async fn(pg) {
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
    // PostgreSQL aborts whichever backend runs its deadlock check first. Session-local
    // timeouts make that B in every run, so that the log is reproducible.
    let _ = da.execute("SET deadlock_timeout = '10s'", [])
    let _ = dbb.execute("SET deadlock_timeout = '250ms'", [])
    let model = slice1_model()
    assert_eq(model.compile().length(), 0)
    create_tables(admin, model)

    // (1) Footprint violation.
    for convention in ["return-rows", "write-context"] {
      truncate_tables(admin, model)
      seed_account(admin, 100L)
      let trace : Array[String] = []
      let actor = Actor::new("A", trace)
      actor.target = "end"
      let report = if convention == "return-rows" {
        dispatch_returning(
          model,
          da,
          RC,
          actor,
          "withdraw_all",
          op_payload(OpWithdraw, "A"),
          decide_withdraw_then_stray_returning,
        )
      } else {
        dispatch_context(
          model,
          da,
          RC,
          actor,
          "withdraw_all",
          op_payload(OpWithdraw, "A"),
          decide_withdraw_then_stray_context,
        )
      }
      let rows = db_rows(
        admin,
        "SELECT (SELECT count(*) FROM withdrawal_request) AS requests, (SELECT balance FROM account WHERE id = $1) AS balance",
        [vtext(ACCOUNT_ID)],
      )
      println("FOOTPRINT \{convention}")
      for line in trace {
        println("    " + line)
      }
      println(
        "RESULT footprint | \{convention} | \{report.status} | statements executed before the transaction was rolled back=\{report.stmts} | committed requests=\{row_int(rows[0], "requests")} balance=\{row_int(rows[0], "balance")}",
      )
      assert_true(report.status.has_prefix("failed:footprint violation"))
      assert_eq(row_int(rows[0], "requests"), 0L)
      assert_eq(row_int(rows[0], "balance"), 100L)
    }

    // (2) Lock order with two rows touched in opposite orders.
    let variants : Array[(String, Bool)] = [
      ("return-rows", true),
      ("write-context", true),
      ("return-rows", false),
      ("write-context", false),
    ]
    for variant in variants {
      let (convention, accounts_exist) = variant
      truncate_tables(admin, model)
      let ta : Array[String] = []
      let tb : Array[String] = []
      let a = Actor::new("A", ta)
      let b = Actor::new("B", tb)
      let reports : Array[Report] = [Report::new(), Report::new()]
      let olog : Array[String] = []
      let pay_a : Row = Map([])
      pay_a["first_account"] = vtext("acct-1")
      pay_a["second_account"] = vtext("acct-2")
      let pay_b : Row = Map([])
      pay_b["first_account"] = vtext("acct-2")
      pay_b["second_account"] = vtext("acct-1")
      // With both accounts present only row locks are involved. Without them each account row
      // is created by key by the first credit that reaches it.
      let _ = admin.execute(
        if accounts_exist {
          "INSERT INTO account (id, version, balance, withdrawn_total, frozen, seq) VALUES ('acct-1', 0, 0, 0, FALSE, 0), ('acct-2', 0, 0, 0, FALSE, 0)"
        } else {
          "SELECT 1"
        },
        [],
      )
      run_schedule(
        admin,
        [a, b],
        [
          async fn() {
            reports[0] = if convention == "return-rows" {
              dispatch_returning(model, da, RC, a, "credit_pair", pay_a, async fn(
                _c,
                p,
              ) {
                no_reads()
                { outcome: "credited", rows: pair_rows(p, "A"), }
              })
            } else {
              dispatch_context(model, da, RC, a, "credit_pair", pay_a, async fn(
                c,
                p,
              ) {
                for r in pair_rows(p, "A") {
                  let _ = c.append(r.entity, r.values)
                }
                "credited"
              })
            }
          },
          async fn() {
            reports[1] = if convention == "return-rows" {
              dispatch_returning(model, dbb, RC, b, "credit_pair", pay_b, async fn(
                _c,
                p,
              ) {
                no_reads()
                { outcome: "credited", rows: pair_rows(p, "B"), }
              })
            } else {
              dispatch_context(model, dbb, RC, b, "credit_pair", pay_b, async fn(
                c,
                p,
              ) {
                for r in pair_rows(p, "B") {
                  let _ = c.append(r.entity, r.values)
                }
                "credited"
              })
            }
          },
        ],
        [
          (0, "rule:apply_credit"),
          (1, "rule:apply_credit"),
          (0, "end"),
          (1, "end"),
        ],
        olog,
      )
      let rows = db_rows(admin, "SELECT id, balance FROM account ORDER BY id", [])
      let label = "\{convention} | accounts exist before the race=\{accounts_exist}"
      println("LOCK-ORDER \{label}")
      for line in olog {
        println("  " + line)
      }
      for line in ta {
        println("    " + line)
      }
      for line in tb {
        println("    " + line)
      }
      let balances : Array[String] = []
      for r in rows {
        balances.push("\{row_text(r, "id")}=\{row_int(r, "balance")}")
      }
      println(
        "RESULT lock-order | \{label} | A: \{reports[0].show()} | B: \{reports[1].show()} | balances \{balances.join(" ")}",
      )
      assert_eq(reports[0].status, "committed:credited")
      assert_eq(reports[1].status, "committed:credited")
    }
  })
}
