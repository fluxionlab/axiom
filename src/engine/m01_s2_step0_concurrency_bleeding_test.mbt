///|
/// M-01 / S2 Step-0 Concurrency Bleeding Acceptance Suite (Black-Box PostgreSQL 18, native + js).
///
/// Verifies all Step-0 concurrency hardening contracts under default `max_retries=8` and default
/// full-jitter exponential backoff (`retry_base_delay_ms=120`, `retry_max_delay_ms=4000`, tuned per `R-04`):
///   1. Hot-slot SCC-gated normal dispatch (`book_one`, 16 concurrent x 600 requests):
///      strictly 0 failures (0 `RetryExhausted`, 0 `40P01` deadlocks) and 100% exact capacity invariants.
///   2. Lockless (no SCC gate) normal dispatch (`post_ledger_entry`, 16 concurrent x 600 requests
///      on the same hot escrow account AND 16 concurrent x 600 requests across 16 distinct accounts):
///      strictly < 2% failure rate (`failed < 12` / 600) on both workloads, 0 `40P01` deadlocks,
///      and 100% exact balance & entry count invariants.
///   3. Zero-column gate lock tables (`_Gate_Erasure_<id>`, `_Gate_Scc_<id>`):
///      strictly 0 user columns in `pg_attribute`, zero `SELECT COUNT(*)` queries emitted against
///      any `_Gate_*` table by `scan_canary_across_public_schema`, `total_hits == 0` post-erasure;
///      plus concurrent `fire_due_timer` vs `settle_external_receipt` vs `settle_external_process`
///      interleavings preserving global lock order with 0 `40P01` deadlocks and exact terminal state.

///|
priv struct M01S2QuerySpyDriver {
  inner : &@driver.DatabaseDriver
  direct_queries : Array[String]
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn query(
  self,
  sql,
  params,
) {
  self.direct_queries.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn begin_transaction(
  self,
  iso,
) {
  self.inner.begin_transaction(iso)
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for M01S2QuerySpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn m01_s2_find_interaction(
  plan : @plan.CompiledPlan,
  name : String,
) -> @plan.CompiledInteractionPlan {
  for ip in plan.interactions() {
    if ip.name == name {
      return ip
    }
  }
  abort("m01_s2_find_interaction: missing interaction \{name}")
}

///|
priv enum M01S2LockUser {
  Witness
}

///|
priv enum M01S2LockJob {
  Witness
}

///|
priv enum M01S2LockJobItem {
  Witness
}

///|
fn m01_s2_build_erasure_scc_timer_ep_plan() -> @plan.CompiledPlan raise {
  let (auth_u, ent_u, (u_email, u_st)) = @ontology.define_entity(
    M01S2LockUser::Witness,
    "m01_lock_user",
    fn(m) {
      let email = m.registered_personal_string(
        "email",
        subject_entity="m01_lock_user",
        subject_path=["id"],
      )
      let st = m.state_col("state", states=["active", "erased"], initial_states=[
        "active",
      ])
      (email, st)
    },
  )
  let b_user = auth_u.export_birth(
    "create_lock_user",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      @ontology.birth_state(auth_u, u_st, "active"),
    ]),
  )

  let (auth_j, ent_j, (j_owner, j_due, j_note, j_st, j_cnt)) = @ontology.define_entity(
    M01S2LockJob::Witness,
    "m01_lock_job",
    fn(m) {
      let owner = m.fact_ref(ent_u, "owner_id")
      let due = m.registered_timestamp("due_ms", nullable=true)
      let note = m.registered_personal_string(
        "note",
        subject_entity="m01_lock_user",
        subject_path=["owner_id"],
        nullable=true,
      )
      let st = m.state_col("state", states=["pending", "done", "expired"], initial_states=[
        "pending",
      ])
      let cnt = m.derived_int("item_cnt")
      (owner, due, note, st, cnt)
    },
  )
  let (auth_ji, ent_ji, (ji_job, ji_st)) = @ontology.define_entity(
    M01S2LockJobItem::Witness,
    "m01_lock_job_item",
    fn(m) {
      let job = m.fact_ref(ent_j, "job_id")
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      (job, st)
    },
  )

  // Mutual write/derived cycle (`m01_lock_job` <-> `m01_lock_job_item`) creates an SCC gate (`10001+`).
  let d_job_cnt = auth_j.define_derived(
    j_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m01_lock_job_item",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("job_id")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(ji_st),
          @ontology.Expr::LitString("open"),
        ),
      ),
    ),
  )

  let b_job = auth_j.export_birth(
    "create_lock_job",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_j, j_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_j, j_due, @ontology.Expr::Param("due_ms")),
      @ontology.birth_set(
        auth_j,
        j_note,
        @ontology.Expr::LitString("job_personal_note"),
      ),
      @ontology.birth_state(auth_j, j_st, "pending"),
    ]),
  )
  let t_job_done = auth_j.export_transition(
    "complete_lock_job",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_j, j_st, "done")]),
  )
  let t_job_expire = auth_j.export_transition(
    "expire_lock_job",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_j, j_st, "expired")]),
  )
  let b_ji = auth_ji.export_birth(
    "add_lock_job_item",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_ji, ji_job, @ontology.Expr::Param("job_id")),
      @ontology.birth_state(auth_ji, ji_st, "open"),
    ]),
  )
  let t_ji_close = auth_ji.export_transition(
    "close_lock_job_item",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_ji, ji_st, "closed")]),
  )

  let u_spec = auth_u.build_spec()
  let j_spec = auth_j.build_spec(
    foreign_keys=[
      {
        name: "fk_m01_job_owner",
        child_fk_col: "owner_id",
        target_entity: "m01_lock_user",
        parent_ref_col: "id",
      },
    ],
    derived=[d_job_cnt],
  )
  let ji_spec = auth_ji.build_spec(foreign_keys=[
    {
      name: "fk_m01_ji_job",
      child_fk_col: "job_id",
      target_entity: "m01_lock_job",
      parent_ref_col: "id",
    },
  ])

  let mod = @ontology.SchemaModule::new(
    "m_m01_s2_lock_order",
    entities=[u_spec, j_spec, ji_spec],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_lock_user",
        params=[
          {
            name: "id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "email",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cu",
            b_user,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "create_lock_job",
        params=[
          {
            name: "id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "owner_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "due_ms",
            value_type: @ontology.ColumnValueType::TimestampMs,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cj",
            b_job,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "add_lock_job_item",
        params=[
          {
            name: "id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
          {
            name: "job_id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cji",
            b_ji,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "complete_lock_job",
        params=[
          {
            name: "id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "a_complete_job",
            t_job_done,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_close_items_on_done",
        ent_j,
        cause_state="done",
        t_ji_close,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="job_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_close_items_on_expired",
        ent_j,
        cause_state="expired",
        t_ji_close,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="job_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
    timers=[
      @ontology.TimerDecl::on_transition(
        name="tm_lock_job_expire",
        host=ent_j,
        due_at_col="due_ms",
        transition=t_job_expire,
        active_states=["pending"],
        causal_root_col=Some("id"),
      ),
    ],
    external_processes=[
      @ontology.ExternalProcessDecl::new(
        name="ep_lock_job_exec",
        host_entity="m01_lock_job",
        trigger_on_born=true,
        input_cols=[@ontology.project_field(j_owner)],
        idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
        causal_root_col=Some("id"),
        on_success_interaction=Some("complete_lock_job"),
        active_states=["pending"],
      ),
    ],
  )
  let _ = ent_ji
  @plan.compile_modules([mod])
}

///|
/// Scenario 1 (REQ-01 / D-01): SCC-gated `book_one` hot-slot 16-concurrency x 600 requests
/// under default `max_retries=8` MUST achieve strictly 0 failures and 100% exact capacity invariants.
async test "m01_s2_01: PG 18 16-conc x 600 book_one hot-slot dispatch has 0 failures and exact capacity invariants" {
  let plan = @plan.compile_modules([build_booking_vertical_module()])
  let ip_book = m01_s2_find_interaction(plan, "book_one")
  assert_true(ip_book.required_scc_gates.length() > 0)

  @driver.with_isolated_pg_db("m01_s2_01", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // Default `max_retries=8` and default full-jitter exponential backoff (`120ms/4000ms`).
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("m01_host")),
          ("name", @driver.SqlValue::Text("Hot Slot Host")),
        ]),
      ),
    )
    let workers = 16
    for w = 0; w < workers; w = w + 1 {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text("m01_guest_\{w}")),
            ("name", @driver.SqlValue::Text("Guest \{w}")),
          ]),
        ),
      )
    }

    let slot_id = "slot_hot_600"
    let slot_cap : Int64 = 100L
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text(slot_id)),
          ("title", @driver.SqlValue::Text("Hot Slot 16x600")),
          ("cap", @driver.SqlValue::Int(slot_cap)),
        ]),
        caller_id=Some("m01_host"),
      ),
    )

    // 16 concurrent workers executing 8*38 + 8*37 = 600 requests against the same hot slot.
    let held_per_w : Array[Int32] = Array::make(workers, 0)
    let decl_per_w : Array[Int32] = Array::make(workers, 0)
    let retry_ex_per_w : Array[Int32] = Array::make(workers, 0)
    let deadlock_per_w : Array[Int32] = Array::make(workers, 0)
    let other_err_per_w : Array[Int32] = Array::make(workers, 0)
    let first_err : Ref[String] = { val: "", }

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            try {
              let res = eng.dispatch(
                "book_one",
                input=@engine.DispatchInput::new(
                  params=Map([
                    (
                      "booking_id",
                      @driver.SqlValue::Text("bk_hot_w\{wid}_i\{i}"),
                    ),
                    ("slot_id", @driver.SqlValue::Text(slot_id)),
                  ]),
                  caller_id=Some("m01_guest_\{wid}"),
                ),
              )
              match res.outcome {
                @engine.DispatchOutcome::Projected(rows~, ..) =>
                  if rows.length() == 1 {
                    match rows[0][2].1 {
                      @driver.SqlValue::Text("held") =>
                        held_per_w[wid] = held_per_w[wid] + 1
                      @driver.SqlValue::Text("declined") =>
                        decl_per_w[wid] = decl_per_w[wid] + 1
                      _ => {
                        other_err_per_w[wid] = other_err_per_w[wid] + 1
                        if first_err.val == "" {
                          first_err.val = "unexpected outcome state value"
                        }
                      }
                    }
                  } else {
                    other_err_per_w[wid] = other_err_per_w[wid] + 1
                    if first_err.val == "" {
                      first_err.val = "unexpected projected row count: \{rows.length()}"
                    }
                  }
                _ => {
                  other_err_per_w[wid] = other_err_per_w[wid] + 1
                  if first_err.val == "" {
                    first_err.val = "unexpected non-Projected outcome"
                  }
                }
              }
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  deadlock_per_w[wid] = deadlock_per_w[wid] + 1
                } else {
                  retry_ex_per_w[wid] = retry_ex_per_w[wid] + 1
                }
                if first_err.val == "" {
                  let st_str = last_sqlstate.unwrap_or("none")
                  first_err.val = "RetryExhausted(sqlstate=\{st_str}, msg=\{message})"
                }
              }
              err => {
                other_err_per_w[wid] = other_err_per_w[wid] + 1
                if first_err.val == "" {
                  first_err.val = "other error: \{err}"
                }
              }
            }
          }
        })
      }
    })

    let mut held_total = 0
    let mut decl_total = 0
    let mut retry_ex_total = 0
    let mut deadlock_total = 0
    let mut other_err_total = 0
    for w = 0; w < workers; w = w + 1 {
      held_total = held_total + held_per_w[w]
      decl_total = decl_total + decl_per_w[w]
      retry_ex_total = retry_ex_total + retry_ex_per_w[w]
      deadlock_total = deadlock_total + deadlock_per_w[w]
      other_err_total = other_err_total + other_err_per_w[w]
    }
    let failed_total = retry_ex_total + deadlock_total + other_err_total
    println(
      "[m01_s2_01] book_one 16x600: held=\{held_total} declined=\{decl_total} retry_ex=\{retry_ex_total} deadlocks=\{deadlock_total} other_err=\{other_err_total}",
    )

    if failed_total != 0 {
      fail(
        "m01_s2_01: expected 0 failures on SCC-gated hot-slot book_one 16x600, got failed=\{failed_total} (retry_ex=\{retry_ex_total}, deadlocks=\{deadlock_total}, other=\{other_err_total}, first=\{first_err.val})",
      )
    }
    assert_eq(held_total + decl_total, 600)
    assert_eq(held_total, slot_cap.to_int())
    assert_eq(decl_total, 600 - slot_cap.to_int())

    let (slot_st, slot_taken, _ver) = bk_query_slot(pg, slot_id)
    assert_eq(slot_st, "full")
    assert_eq(slot_taken, slot_cap)

    let db_held = pg.query(
      "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1 AND \"state\" = 'held'",
      [@driver.SqlValue::Text(slot_id)],
    )
    assert_eq(db_held[0].get_at(0), Some(@driver.SqlValue::Int(slot_cap)))
    let db_decl = pg.query(
      "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1 AND \"state\" = 'declined'",
      [@driver.SqlValue::Text(slot_id)],
    )
    assert_eq(
      db_decl[0].get_at(0),
      Some(@driver.SqlValue::Int(600L - slot_cap)),
    )
    let db_all = pg.query(
      "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1",
      [@driver.SqlValue::Text(slot_id)],
    )
    assert_eq(db_all[0].get_at(0), Some(@driver.SqlValue::Int(600L)))
  })
}

///|
/// Scenario 2 (REQ-03 / D-03 / R-04): Lockless (no SCC gate) `post_ledger_entry` 16-concurrency x 600
/// on BOTH the same hot escrow account AND 16 distinct escrow accounts under default `max_retries=8`
/// MUST achieve strictly < 2% failures (`failed < 12` / 600), 0 `40P01` deadlocks, and 100% exact
/// balance & ledger-entry invariants.
async test "m01_s2_02: PG 18 16-conc x 600 post_ledger_entry hot-account and distinct-accounts < 2% failures with exact balance invariants" {
  let plan = @plan.compile_modules(build_payment_vertical_modules())
  let ip_le = m01_s2_find_interaction(plan, "post_ledger_entry")
  assert_eq(ip_le.required_scc_gates.length(), 0)

  @driver.with_isolated_pg_db("m01_s2_02", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // Default `max_retries=8` and default full-jitter exponential backoff.
    let eng = @engine.Engine::open(pg, plan)
    let workers = 16

    // -----------------------------------------------------------------------
    // Part A: 16 concurrent x 600 requests on the SAME hot escrow account
    // -----------------------------------------------------------------------
    let hot_acc = "acc_hot_600"
    let hot_init_cents : Int64 = 100000L
    let _ = eng.dispatch(
      "open_escrow_account",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(hot_acc)),
          ("owner_id", @driver.SqlValue::Text("merchant_hot")),
        ]),
        now_ms=100000L,
      ),
    )
    let _ = eng.dispatch(
      "post_ledger_entry",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("le_hot_init")),
          ("account_id", @driver.SqlValue::Text(hot_acc)),
          ("entry_seq", @driver.SqlValue::Int(1L)),
          ("signed_delta", pay_dec(hot_init_cents)),
        ]),
        now_ms=100010L,
      ),
    )

    let hot_ok_w : Array[Int32] = Array::make(workers, 0)
    let hot_sum_w : Array[Int64] = Array::make(workers, 0L)
    let hot_retry_ex_w : Array[Int32] = Array::make(workers, 0)
    let hot_deadlock_w : Array[Int32] = Array::make(workers, 0)
    let hot_other_w : Array[Int32] = Array::make(workers, 0)
    let hot_first_err : Ref[String] = { val: "", }
    let hot_t0 = @async.now()
    let hot_hist : Array[Int32] = Array::make(9, 0)

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            let delta_cents : Int64 = 100L + (wid * 10 + i % 10).to_int64()
            let seq : Int64 = (wid * 100 + i + 2).to_int64()
            try {
              let res = eng.dispatch(
                "post_ledger_entry",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("le_hot_w\{wid}_i\{i}")),
                    ("account_id", @driver.SqlValue::Text(hot_acc)),
                    ("entry_seq", @driver.SqlValue::Int(seq)),
                    ("signed_delta", pay_dec(delta_cents)),
                  ]),
                  now_ms=100100L + seq,
                ),
              )
              if res.attempts >= 1 && res.attempts <= 8 {
                hot_hist[res.attempts] = hot_hist[res.attempts] + 1
              }
              hot_ok_w[wid] = hot_ok_w[wid] + 1
              hot_sum_w[wid] = hot_sum_w[wid] + delta_cents
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  hot_deadlock_w[wid] = hot_deadlock_w[wid] + 1
                } else {
                  hot_retry_ex_w[wid] = hot_retry_ex_w[wid] + 1
                }
                if hot_first_err.val == "" {
                  let st_str = last_sqlstate.unwrap_or("none")
                  hot_first_err.val = "RetryExhausted(sqlstate=\{st_str}, msg=\{message})"
                }
              }
              err => {
                hot_other_w[wid] = hot_other_w[wid] + 1
                if hot_first_err.val == "" {
                  hot_first_err.val = "other error: \{err}"
                }
              }
            }
          }
        })
      }
    })
    let hot_dt = @async.now() - hot_t0

    let mut hot_ok = 0
    let mut hot_sum : Int64 = 0L
    let mut hot_retry_ex = 0
    let mut hot_deadlock = 0
    let mut hot_other = 0
    for w = 0; w < workers; w = w + 1 {
      hot_ok = hot_ok + hot_ok_w[w]
      hot_sum = hot_sum + hot_sum_w[w]
      hot_retry_ex = hot_retry_ex + hot_retry_ex_w[w]
      hot_deadlock = hot_deadlock + hot_deadlock_w[w]
      hot_other = hot_other + hot_other_w[w]
    }
    let hot_failed = hot_retry_ex + hot_deadlock + hot_other
    println(
      "[m01_s2_02] post_ledger_entry hot-account 16x600: ok=\{hot_ok} failed=\{hot_failed} (retry_ex=\{hot_retry_ex}, deadlocks=\{hot_deadlock}, other=\{hot_other}, dt=\{hot_dt}ms, hist=[\{hot_hist[1]},\{hot_hist[2]},\{hot_hist[3]},\{hot_hist[4]},\{hot_hist[5]},\{hot_hist[6]},\{hot_hist[7]},\{hot_hist[8]}])",
    )

    assert_eq(hot_ok + hot_failed, 600)
    assert_eq(hot_deadlock, 0)
    assert_eq(hot_other, 0)
    if hot_failed >= 12 {
      fail(
        "m01_s2_02 Part A: hot-account post_ledger_entry failed=\{hot_failed}/600 (>= 2% threshold 12); first=\{hot_first_err.val}",
      )
    }

    let hot_acc_row = pay_find_row(
      eng.read_table("pay_escrow_account"),
      hot_acc,
    )
    assert_eq(
      pay_row_dec_cents(hot_acc_row, "balance"),
      hot_init_cents + hot_sum,
    )
    assert_eq(
      pay_row_int_opt(hot_acc_row, "entry_count"),
      Some(1L + hot_ok.to_int64()),
    )
    let hot_db_agg = pg.query(
      "SELECT COUNT(*), SUM(\"signed_delta\") FROM \"pay_ledger_entry\" WHERE \"account_id\" = $1",
      [@driver.SqlValue::Text(hot_acc)],
    )
    assert_eq(
      hot_db_agg[0].get_at(0),
      Some(@driver.SqlValue::Int(1L + hot_ok.to_int64())),
    )
    let hot_db_sum = match hot_db_agg[0].get_at(1) {
      Some(v) =>
        match v.as_decimal_unscaled() {
          Some((u, sc)) => {
            let mut s = u
            let ten = @bigint.BigInt::from_int(10)
            for _k = sc; _k < 2; _k = _k + 1 {
              s = s * ten
            }
            s.to_int64()
          }
          None => fail("hot_db_sum not decimal")
        }
      None => fail("hot_db_sum missing")
    }
    assert_eq(hot_db_sum, hot_init_cents + hot_sum)

    // -----------------------------------------------------------------------
    // Part B: 16 concurrent x 600 requests across 16 DISTINCT escrow accounts
    // -----------------------------------------------------------------------
    let dist_init_cents : Int64 = 50000L
    for w = 0; w < workers; w = w + 1 {
      let aid = "acc_dist_\{w}"
      let _ = eng.dispatch(
        "open_escrow_account",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(aid)),
            ("owner_id", @driver.SqlValue::Text("merchant_dist_\{w}")),
          ]),
          now_ms=200000L + w.to_int64(),
        ),
      )
      let _ = eng.dispatch(
        "post_ledger_entry",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("le_dist_init_\{w}")),
            ("account_id", @driver.SqlValue::Text(aid)),
            ("entry_seq", @driver.SqlValue::Int(1L)),
            ("signed_delta", pay_dec(dist_init_cents)),
          ]),
          now_ms=200100L + w.to_int64(),
        ),
      )
    }

    let dist_ok_w : Array[Int32] = Array::make(workers, 0)
    let dist_sum_w : Array[Int64] = Array::make(workers, 0L)
    let dist_retry_ex_w : Array[Int32] = Array::make(workers, 0)
    let dist_deadlock_w : Array[Int32] = Array::make(workers, 0)
    let dist_other_w : Array[Int32] = Array::make(workers, 0)
    let dist_first_err : Ref[String] = { val: "", }

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let aid = "acc_dist_\{wid}"
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            let delta_cents : Int64 = 50L + (wid * 5 + i % 7).to_int64()
            let seq : Int64 = (i + 2).to_int64()
            try {
              let _ = eng.dispatch(
                "post_ledger_entry",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("le_dist_w\{wid}_i\{i}")),
                    ("account_id", @driver.SqlValue::Text(aid)),
                    ("entry_seq", @driver.SqlValue::Int(seq)),
                    ("signed_delta", pay_dec(delta_cents)),
                  ]),
                  now_ms=201000L + (wid * 100 + i).to_int64(),
                ),
              )
              dist_ok_w[wid] = dist_ok_w[wid] + 1
              dist_sum_w[wid] = dist_sum_w[wid] + delta_cents
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  dist_deadlock_w[wid] = dist_deadlock_w[wid] + 1
                } else {
                  dist_retry_ex_w[wid] = dist_retry_ex_w[wid] + 1
                }
                if dist_first_err.val == "" {
                  let st_str = last_sqlstate.unwrap_or("none")
                  dist_first_err.val = "RetryExhausted(sqlstate=\{st_str}, msg=\{message})"
                }
              }
              err => {
                dist_other_w[wid] = dist_other_w[wid] + 1
                if dist_first_err.val == "" {
                  dist_first_err.val = "other error: \{err}"
                }
              }
            }
          }
        })
      }
    })

    let mut dist_ok = 0
    let mut dist_retry_ex = 0
    let mut dist_deadlock = 0
    let mut dist_other = 0
    for w = 0; w < workers; w = w + 1 {
      dist_ok = dist_ok + dist_ok_w[w]
      dist_retry_ex = dist_retry_ex + dist_retry_ex_w[w]
      dist_deadlock = dist_deadlock + dist_deadlock_w[w]
      dist_other = dist_other + dist_other_w[w]
    }
    let dist_failed = dist_retry_ex + dist_deadlock + dist_other
    println(
      "[m01_s2_02] post_ledger_entry distinct-accounts 16x600: ok=\{dist_ok} failed=\{dist_failed} (retry_ex=\{dist_retry_ex}, deadlocks=\{dist_deadlock}, other=\{dist_other})",
    )

    assert_eq(dist_ok + dist_failed, 600)
    assert_eq(dist_deadlock, 0)
    assert_eq(dist_other, 0)
    if dist_failed >= 12 {
      fail(
        "m01_s2_02 Part B: distinct-accounts post_ledger_entry failed=\{dist_failed}/600 (>= 2% threshold 12); first=\{dist_first_err.val}",
      )
    }

    let acc_rows = eng.read_table("pay_escrow_account")
    for w = 0; w < workers; w = w + 1 {
      let aid = "acc_dist_\{w}"
      let r = pay_find_row(acc_rows, aid)
      assert_eq(
        pay_row_dec_cents(r, "balance"),
        dist_init_cents + dist_sum_w[w],
      )
      assert_eq(
        pay_row_int_opt(r, "entry_count"),
        Some(1L + dist_ok_w[w].to_int64()),
      )
      let cnt_rows = pg.query(
        "SELECT COUNT(*) FROM \"pay_ledger_entry\" WHERE \"account_id\" = $1",
        [@driver.SqlValue::Text(aid)],
      )
      assert_eq(
        cnt_rows[0].get_at(0),
        Some(@driver.SqlValue::Int(1L + dist_ok_w[w].to_int64())),
      )
    }
  })
}

///|
/// Scenario 3 (REQ-01 / REQ-02 / D-01 / D-02):
///   - Part A: Zero-column gate lock tables (`_Gate_Erasure_<id>` and `_Gate_Scc_<id>`) exist in
///     `public` schema with strictly 0 user columns; `scan_canary_across_public_schema` visits them
///     with 0 errors, emits 0 `SELECT COUNT(*)` queries against any `_Gate_*` table, and achieves
///     `total_hits == 0` after `erase_subject`.
///   - Part B: Concurrent `fire_due_timer`, `ingest_external_receipt`, `settle_external_receipt`,
///     and `settle_external_process` interleavings preserve global lock order with strictly 0
///     `40P01` deadlocks and 100% accurate terminal state across 12 concurrent rounds.
async test "m01_s2_03: zero-column gate lock tables have zero canary interference and concurrent timer/receipt/EP settlement has 0 deadlocks" {
  // -------------------------------------------------------------------------
  // Part A1: Erasure vertical slice (`_Gate_Erasure_*` + optional `_Gate_Scc_*`)
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m01_s2_03a", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy : M01S2QuerySpyDriver = { inner: pg, direct_queries: [], }
    let spy_drv : &@driver.DatabaseDriver = spy
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let eng = @engine.Engine::open(spy_drv, plan)

    // Verify `_Gate_Erasure_*` table exists and ALL `_Gate_*` tables have strictly 0 user columns.
    let gate_rows = pg.query(
      "SELECT c.relname::text, COUNT(a.attnum) FILTER (WHERE a.attnum > 0 AND NOT a.attisdropped) FROM pg_catalog.pg_class AS c JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace LEFT JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relname LIKE '_Gate_%' GROUP BY c.relname ORDER BY c.relname COLLATE \"C\" ASC",
      [],
    )
    let mut saw_erasure_gate = false
    for r in gate_rows {
      let tname = match r.get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("expected gate table name")
      }
      let col_cnt = match r.get_at(1) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => fail("expected gate column count")
      }
      assert_eq(col_cnt, 0L)
      if tname.has_prefix("_Gate_Erasure_") {
        saw_erasure_gate = true
      }
    }
    assert_true(saw_erasure_gate)

    // Plant personal canary and verify `scan_canary_across_public_schema` skips columns of `_Gate_*`
    let canary = "CANARY_M01_S2_GATE_ZERO_COL"
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_gate_1")),
          ("display_handle", @driver.SqlValue::Text("gate_handle")),
          ("email", @driver.SqlValue::Text("\{canary}@mail.test")),
          ("phone", @driver.SqlValue::Text("tel:\{canary}")),
          ("full_name", @driver.SqlValue::Text("Name \{canary}")),
          ("kyc_token", @driver.SqlValue::Text("sec_gate_1")),
        ]),
        caller_id=Some("u_gate_1"),
        idempotency_key=Some("idem_m01_s2_u1"),
      ),
    )

    spy.direct_queries.clear()
    let pre_scan = eng.scan_canary_across_public_schema(canary)
    assert_true(pre_scan.total_hits > 0)
    let mut scanned_erasure_gate = false
    for stbl in pre_scan.scanned_tables {
      if stbl.has_prefix("_Gate_Erasure_") {
        scanned_erasure_gate = true
      }
    }
    assert_true(scanned_erasure_gate)
    for q in spy.direct_queries {
      if q.contains("SELECT COUNT(*)") && q.contains("\"_Gate_") {
        fail("m01_s2_03a: unexpected canary COUNT query on gate table: \{q}")
      }
    }

    let erase_res = eng.erase_subject(
      subject_entity="deact_user",
      subject_id="u_gate_1",
      now_ms=5000L,
    )
    assert_true(erase_res.subject_found)

    spy.direct_queries.clear()
    let post_scan = eng.scan_canary_across_public_schema(canary)
    assert_eq(post_scan.total_hits, 0)
    assert_eq(post_scan.hits.length(), 0)
    for q in spy.direct_queries {
      if q.contains("SELECT COUNT(*)") && q.contains("\"_Gate_") {
        fail(
          "m01_s2_03a: unexpected post-erasure canary COUNT query on gate table: \{q}",
        )
      }
    }
  })

  // -------------------------------------------------------------------------
  // Part A2: Booking vertical slice (`_Gate_Scc_*` zero columns & zero canary scan queries)
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m01_s2_03b", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy : M01S2QuerySpyDriver = { inner: pg, direct_queries: [], }
    let spy_drv : &@driver.DatabaseDriver = spy
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(spy_drv, plan)

    let gate_rows = pg.query(
      "SELECT c.relname::text, COUNT(a.attnum) FILTER (WHERE a.attnum > 0 AND NOT a.attisdropped) FROM pg_catalog.pg_class AS c JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace LEFT JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relname LIKE '_Gate_Scc_%' GROUP BY c.relname ORDER BY c.relname COLLATE \"C\" ASC",
      [],
    )
    assert_true(gate_rows.length() > 0)
    for r in gate_rows {
      assert_eq(r.get_at(1), Some(@driver.SqlValue::Int(0L)))
    }

    spy.direct_queries.clear()
    let scan = eng.scan_canary_across_public_schema("CANARY_BK_SCC_ZERO_COL")
    assert_eq(scan.total_hits, 0)
    let mut saw_scc_in_scanned = false
    for stbl in scan.scanned_tables {
      if stbl.has_prefix("_Gate_Scc_") {
        saw_scc_in_scanned = true
      }
    }
    assert_true(saw_scc_in_scanned)
    for q in spy.direct_queries {
      if q.contains("SELECT COUNT(*)") && q.contains("\"_Gate_Scc_") {
        fail(
          "m01_s2_03b: unexpected canary COUNT query on SCC gate table: \{q}",
        )
      }
    }
  })

  // -------------------------------------------------------------------------
  // Part B: Concurrent `fire_due_timer` vs `settle_external_receipt` vs
  // `settle_external_process` (12 rounds x 3 concurrent actors, 0 `40P01` deadlocks)
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m01_s2_03c", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_payment_vertical_modules())
    let eng = @engine.Engine::open(pg, plan)

    let rounds = 12
    let deadlock_cnt : Ref[Int32] = { val: 0, }
    let unexpected_err : Ref[String] = { val: "", }

    for r = 0; r < rounds; r = r + 1 {
      let oid = "ord_m01_s2_race_\{r}"
      let due_t : Int64 = (300000 + r * 2000).to_int64()
      let _ = eng.dispatch(
        "place_order",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(oid)),
            ("customer_id", @driver.SqlValue::Text("cust_m01_s2_\{r}")),
            ("amount", pay_dec(8800L)),
            ("expire_due_ms", @driver.SqlValue::Int(due_t)),
          ]),
          now_ms=due_t - 500L,
        ),
      )
      pay_seed_fulfillment_chain(pg, oid, "m01_s2_r\{r}", 2)

      let rcpt_id_ref : Ref[String] = { val: "", }
      @async.with_task_group(fn(group) {
        // Actor 1: Ingest + settle external receipt (binds `pay_gateway_charge` EP settlement)
        group.spawn_bg(async fn() {
          try {
            let rcpt = eng.ingest_external_receipt(
              port_name="pay_gw",
              correlation_key=oid,
              causal_root_key="pay_order:\{oid}",
              received_at_ms=due_t,
              payload_json="{\"event\":\"charge.succeeded\",\"round\":\{r}}",
              provider_receipt_id=Some("gw_m01_s2_r\{r}"),
            )
            rcpt_id_ref.val = rcpt.id
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt.id,
              now_ms=due_t,
              external_process_settlement=Some(
                @engine.ExternalProcessReceiptBinding::new(
                  process_name="pay_gateway_charge",
                  host_id=oid,
                  attempt_fence=1L,
                  outcome=@engine.ExternalProcessSettlementKind::Succeeded,
                ),
              ),
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "actor1 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "actor1 error: \{err}"
              }
          }
        })
        // Actor 2: Fire due expiration timer concurrently at exact same timestamp
        group.spawn_bg(async fn() {
          try {
            let _ = eng.fire_due_timer(
              timer_name="t_pay_expire",
              host_id=oid,
              expected_gen=1L,
              now_ms=due_t,
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "actor2 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "actor2 error: \{err}"
              }
          }
        })
        // Actor 3: Direct concurrent `settle_external_process` (competing duplicate provider callback)
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_process(
              process_name="pay_gateway_charge",
              host_id=oid,
              attempt_fence=1L,
              outcome=@engine.ExternalProcessSettlementKind::Succeeded,
              provider_receipt_id=Some("gw_m01_s2_direct_r\{r}"),
              now_ms=due_t + 1L,
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "actor3 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "actor3 error: \{err}"
              }
          }
        })
      })

      // If timer won and deferred the receipt, drain the deferred receipt to reach terminal state.
      if rcpt_id_ref.val != "" {
        let cur_st = pay_row_str(
          pay_find_row(eng.read_table("pay_order"), oid),
          "state",
        )
        if cur_st == "cancelled" {
          let _ = eng.settle_external_receipt(
            receipt_id=rcpt_id_ref.val,
            now_ms=due_t + 2L,
            external_process_settlement=Some(
              @engine.ExternalProcessReceiptBinding::new(
                process_name="pay_gateway_charge",
                host_id=oid,
                attempt_fence=1L,
                outcome=@engine.ExternalProcessSettlementKind::Succeeded,
              ),
            ),
          )
        }
      }

      let final_st = pay_row_str(
        pay_find_row(eng.read_table("pay_order"), oid),
        "state",
      )
      assert_true(final_st == "paid" || final_st == "late_refunding")
      let refunds_for_oid = pg.query(
        "SELECT COUNT(*) FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'pay_gateway_refund' AND \"host_id\" = $1",
        [@driver.SqlValue::Text(oid)],
      )
      if final_st == "paid" {
        assert_eq(
          pay_count_state(
            pg,
            "pay_commission_record",
            "m01_s2_r\{r}",
            "payable",
          ),
          2L,
        )
        assert_eq(refunds_for_oid[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
      } else {
        assert_eq(
          pay_count_state(
            pg,
            "pay_commission_record",
            "m01_s2_r\{r}",
            "projected",
          ),
          2L,
        )
        assert_eq(refunds_for_oid[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
      }
    }

    assert_eq(deadlock_cnt.val, 0)
    if unexpected_err.val != "" {
      fail(
        "m01_s2_03c: unexpected error during concurrent timer/receipt/EP settlement: \{unexpected_err.val}",
      )
    }
  })

  // -------------------------------------------------------------------------
  // Part C: Combined ErasureGate (1..9999) + `_CausalRoot_` + `_ExternalReceipt_`
  // + SCC Gate (10001+) concurrent `fire_due_timer` vs `settle_external_receipt`
  // vs `settle_external_process` (full D-02 global lock-order chain, 0 deadlocks)
  // -------------------------------------------------------------------------
  let full_chain_plan = m01_s2_build_erasure_scc_timer_ep_plan()
  assert_true(full_chain_plan.erasure_plans().length() > 0)
  let ip_complete = m01_s2_find_interaction(
    full_chain_plan, "complete_lock_job",
  )
  assert_true(ip_complete.required_scc_gates.length() > 0)
  assert_true(ip_complete.required_erasure_gates.length() > 0)

  @driver.with_isolated_pg_db("m01_s2_03d", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, full_chain_plan)

    let _ = eng.dispatch(
      "create_lock_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_chain_1")),
          ("email", @driver.SqlValue::Text("chain@example.test")),
        ]),
      ),
    )

    let rounds = 8
    let deadlock_cnt : Ref[Int32] = { val: 0, }
    let unexpected_err : Ref[String] = { val: "", }

    for r = 0; r < rounds; r = r + 1 {
      let jid = "job_chain_\{r}"
      let due_t : Int64 = (500000 + r * 2000).to_int64()
      let _ = eng.dispatch(
        "create_lock_job",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(jid)),
            ("owner_id", @driver.SqlValue::Text("u_chain_1")),
            ("due_ms", @driver.SqlValue::Int(due_t)),
          ]),
          now_ms=due_t - 500L,
        ),
      )
      let _ = eng.dispatch(
        "add_lock_job_item",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("ji_chain_\{r}")),
            ("job_id", @driver.SqlValue::Text(jid)),
          ]),
          now_ms=due_t - 400L,
        ),
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let rcpt = eng.ingest_external_receipt(
              port_name="job_gw",
              correlation_key=jid,
              causal_root_key="m01_lock_job:\{jid}",
              received_at_ms=due_t,
              payload_json="{\"status\":\"ok\"}",
              provider_receipt_id=Some("jgw_r\{r}"),
            )
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt.id,
              now_ms=due_t,
              external_process_settlement=Some(
                @engine.ExternalProcessReceiptBinding::new(
                  process_name="ep_lock_job_exec",
                  host_id=jid,
                  attempt_fence=1L,
                  outcome=@engine.ExternalProcessSettlementKind::Succeeded,
                ),
              ),
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "chain actor1 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "chain actor1 error: \{err}"
              }
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.fire_due_timer(
              timer_name="tm_lock_job_expire",
              host_id=jid,
              expected_gen=1L,
              now_ms=due_t,
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "chain actor2 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "chain actor2 error: \{err}"
              }
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_process(
              process_name="ep_lock_job_exec",
              host_id=jid,
              attempt_fence=1L,
              outcome=@engine.ExternalProcessSettlementKind::Succeeded,
              provider_receipt_id=Some("jgw_direct_r\{r}"),
              now_ms=due_t + 1L,
            )
          } catch {
            @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
              if last_sqlstate == Some("40P01") {
                deadlock_cnt.val = deadlock_cnt.val + 1
              }
              if unexpected_err.val == "" {
                let st_str = last_sqlstate.unwrap_or("none")
                unexpected_err.val = "chain actor3 RetryExhausted(\{st_str}): \{message}"
              }
            }
            err =>
              if unexpected_err.val == "" {
                unexpected_err.val = "chain actor3 error: \{err}"
              }
          }
        })
      })

      let j_rows = pg.query(
        "SELECT \"state\", \"item_cnt\" FROM \"m01_lock_job\" WHERE \"id\" = $1",
        [@driver.SqlValue::Text(jid)],
      )
      assert_eq(j_rows.length(), 1)
      let j_st = match j_rows[0].get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("expected job state text")
      }
      assert_true(j_st == "done" || j_st == "expired")
      assert_eq(j_rows[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
    }

    assert_eq(deadlock_cnt.val, 0)
    if unexpected_err.val != "" {
      fail("m01_s2_03d: unexpected error: \{unexpected_err.val}")
    }
  })
}
