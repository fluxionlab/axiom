///|
/// Axiom v2 Real PostgreSQL (`127.0.0.1:55439`) `READ COMMITTED` Dual-Connection
/// PostgreSQL Concurrency Stress Suite:
///
/// Opens TWO independent `PostgresDriver` connection pools against each isolated
/// PostgreSQL database (`@driver.with_isolated_pg_db` + `PostgresDriver::open(pg_a.url())`)
/// and executes 5 real concurrent contention scenarios via `@async.with_task_group`
/// under verified `IsolationLevel::ReadCommitted` across both `--target native` and
/// `--target js`:
/// 1. `Lookup` concurrent pointer-switch vs target-update cross-contention
/// 2. `Max` concurrent extremum-delete vs higher/runner-up extremum-insert contention
/// 3. `KeyedProjection` dual-connection same-natural-key confluence, partial withdrawal
/// (multiplicity > 0 PK stability), and delete-vs-reinsert race
/// 4. `RecordStateMachine` dual-connection CAS / version / fence contention verifying
///    strictly 1 winner + 1 loser with exact `StateCasMismatch | VersionConflict | FenceLost`
/// 5. `ScopedSequence::reserve_sequence_range` multi-task dual-connection batch reservation
///    interleaved with single-record creates verifying strictly zero overlap & zero gaps

///|
fn pg_conc_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal in pg conc test: " + s)
  }
}

///|
fn pg_conc_eq(k : String, v : String) -> @core.BoolExp {
  @core.BoolExp::atom(k, @core.MatchOp::eq(Json::string(v)))
}

///|
/// Scenario 1: `Lookup` concurrent pointer-switch (`FOR UPDATE` host +
/// `FOR SHARE` target) vs target-update (`FOR UPDATE` target + `FOR UPDATE` host)
/// under PostgreSQL `READ COMMITTED`. Any `40P01` deadlock must be transparently
/// absorbed by `Controller::dispatch`'s retry loop and converge to 100% consistent
/// projections with zero stale-field residue.
async test "v2 PG READ COMMITTED dual-connection concurrency [1/5]: Lookup pointer-switch vs target-update cross-contention" {
  @driver.with_isolated_pg_db("v2_pg_conc_lookup", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let ver = @core.Entity::new("PgConcVer", properties=[
      @core.Property::string("ver_key"),
      @core.Property::decimal("rate", precision=18, scale=4, nullable=true),
      @core.Property::string("title", nullable=true),
      @core.Property::int("rank", nullable=true),
      @core.Property::string("memo", nullable=true),
    ])
    let host = @core.Entity::new("PgConcHost", properties=[
      @core.Property::string("name"),
      @core.Property::string("ver_ptr", nullable=true),
      @core.Property::decimal(
        "resolved_rate",
        precision=18,
        scale=4,
        nullable=true,
      ),
      @core.Property::string("resolved_title", nullable=true),
      @core.Property::int("resolved_rank", nullable=true),
    ])

    let act_switch = @core.Interaction::public(
      name="switch_ptr",
      action=@core.Action::new(
        "switch_ptr",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_upd_ver = @core.Interaction::public(
      name="update_ver",
      action=@core.Action::new(
        "update_ver",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_lookup_mod",
        entities=[ver, host],
        interactions=[act_switch, act_upd_ver],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("pg_conc_host_lookup"),
            target=@core.BindingTarget::Properties(record="PgConcHost", properties=[
              "resolved_rate", "resolved_title", "resolved_rank",
            ]),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="ver_ptr",
                target_entity="PgConcVer",
                target_key="ver_key",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="resolved_rate",
                    target_property="rate",
                    default_value=Some(Json::string("0.0000")),
                  ),
                  @core.LookupProjectionField::new(
                    host_property="resolved_title",
                    target_property="title",
                    default_value=Some(Json::string("NONE")),
                  ),
                  @core.LookupProjectionField::new(
                    host_property="resolved_rank",
                    target_property="rank",
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])

    let wire_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise Error {
      let c = @runtime.Controller::new(schema, drv)
      @computations.register_builtin_computations_on_controller(c)
      c.register_action("switch_ptr", async fn(wctx, ictx) {
        let hid = match ictx.payload.get("host_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let ptr_val = match ictx.payload.get("ver_ptr") {
          Some(v) => v
          None => @driver.SqlValue::Null
        }
        let _ = wctx.update_fact(
          "PgConcHost",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
          Map([("ver_ptr", ptr_val)]),
        )
      })
      c.register_action("update_ver", async fn(wctx, ictx) {
        let vid = match ictx.payload.get("ver_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let patch : Map[String, @driver.SqlValue] = Map([])
        for k in ["rate", "title", "rank"] {
          match ictx.payload.get(k) {
            Some(v) => patch.set(k, v)
            None => ()
          }
        }
        let _ = wctx.update_fact(
          "PgConcVer",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vid)),
          patch,
        )
      })
      c
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)

    // Seed 3 versions (V1, V2, V3) and 4 hosts
    let v1 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcVer",
        Map([
          ("ver_key", @driver.SqlValue::Text("V1")),
          ("rate", @driver.SqlValue::Decimal(pg_conc_dec("10.0000"))),
          ("title", @driver.SqlValue::Text("V1_init")),
          ("rank", @driver.SqlValue::Int(1L)),
          ("memo", @driver.SqlValue::Text("m1")),
        ]),
      )
    let v2 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcVer",
        Map([
          ("ver_key", @driver.SqlValue::Text("V2")),
          ("rate", @driver.SqlValue::Decimal(pg_conc_dec("20.0000"))),
          ("title", @driver.SqlValue::Text("V2_init")),
          ("rank", @driver.SqlValue::Int(2L)),
          ("memo", @driver.SqlValue::Text("m2")),
        ]),
      )
    let v3 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcVer",
        Map([
          ("ver_key", @driver.SqlValue::Text("V3")),
          ("rate", @driver.SqlValue::Decimal(pg_conc_dec("30.0000"))),
          ("title", @driver.SqlValue::Text("V3_init")),
          ("rank", @driver.SqlValue::Int(3L)),
          ("memo", @driver.SqlValue::Text("m3")),
        ]),
      )
    let v1_id = v1.id().unwrap()
    let v2_id = v2.id().unwrap()
    let v3_id = v3.id().unwrap()

    let host_ids : Array[String] = []
    for i = 0; i < 4; i = i + 1 {
      let ptr = if i % 2 == 0 { "V1" } else { "V2" }
      let h = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgConcHost",
          Map([
            ("name", @driver.SqlValue::Text("H" + i.to_string())),
            ("ver_ptr", @driver.SqlValue::Text(ptr)),
          ]),
        )
      host_ids.push(h.id().unwrap())
    }

    let mut total_dispatches = 0
    let mut retried_dispatches = 0
    let opts = @runtime.DispatchOptions::default()

    // 18 rounds of 4-way dual-connection cross-contention (pointer switches racing target updates)
    for round = 1; round <= 18; round = round + 1 {
      let r = round
      let r_str = r.to_string()
      let results : Array[@runtime.DispatchResult] = []
      @async.with_task_group(fn(group) {
        // Task 1 (ctrl_a): switch H0 between V1/V2/NULL
        group.spawn_bg(async fn() {
          let next_ptr : @driver.SqlValue = if r % 5 == 0 {
            @driver.SqlValue::Null
          } else if r % 2 == 1 {
            @driver.SqlValue::Text("V2")
          } else {
            @driver.SqlValue::Text("V1")
          }
          let res = ctrl_a.dispatch(
            "switch_ptr",
            @runtime.InteractionContext::new(
              payload=Map([
                ("host_id", @driver.SqlValue::Text(host_ids[0])),
                ("ver_ptr", next_ptr),
              ]),
            ),
            options=opts,
          )
          results.push(res)
        })
        // Task 2 (ctrl_b): update V2 projected columns concurrently!
        group.spawn_bg(async fn() {
          let rate_val = pg_conc_dec((20 + r).to_string() + ".2500")
          let rank_val : @driver.SqlValue = if r % 4 == 0 {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Int((200 + r).to_int64())
          }
          let res = ctrl_b.dispatch(
            "update_ver",
            @runtime.InteractionContext::new(
              payload=Map([
                ("ver_id", @driver.SqlValue::Text(v2_id)),
                ("rate", @driver.SqlValue::Decimal(rate_val)),
                ("title", @driver.SqlValue::Text("V2_r" + r_str)),
                ("rank", rank_val),
              ]),
            ),
            options=opts,
          )
          results.push(res)
        })
        // Task 3 (ctrl_a): update V1 (active or historical depending on interleaving!)
        group.spawn_bg(async fn() {
          let rate_val = pg_conc_dec((10 + r).to_string() + ".5000")
          let res = ctrl_a.dispatch(
            "update_ver",
            @runtime.InteractionContext::new(
              payload=Map([
                ("ver_id", @driver.SqlValue::Text(v1_id)),
                ("rate", @driver.SqlValue::Decimal(rate_val)),
                ("title", @driver.SqlValue::Text("V1_r" + r_str)),
                ("rank", @driver.SqlValue::Int((100 + r).to_int64())),
              ]),
            ),
            options=opts,
          )
          results.push(res)
        })
        // Task 4 (ctrl_b): switch H1/H2 pointers while racing V3 updates
        group.spawn_bg(async fn() {
          let target_h = if r % 2 == 0 { host_ids[1] } else { host_ids[2] }
          let next_ptr : @driver.SqlValue = if r % 3 == 0 {
            @driver.SqlValue::Text("V3")
          } else if r % 3 == 1 {
            @driver.SqlValue::Text("V2")
          } else {
            @driver.SqlValue::Text("V1")
          }
          let res1 = ctrl_b.dispatch(
            "switch_ptr",
            @runtime.InteractionContext::new(
              payload=Map([
                ("host_id", @driver.SqlValue::Text(target_h)),
                ("ver_ptr", next_ptr),
              ]),
            ),
            options=opts,
          )
          results.push(res1)
          let res2 = ctrl_b.dispatch(
            "update_ver",
            @runtime.InteractionContext::new(
              payload=Map([
                ("ver_id", @driver.SqlValue::Text(v3_id)),
                (
                  "rate",
                  @driver.SqlValue::Decimal(
                    pg_conc_dec((30 + r).to_string() + ".7500"),
                  ),
                ),
                ("title", @driver.SqlValue::Text("V3_r" + r_str)),
                ("rank", @driver.SqlValue::Int((300 + r).to_int64())),
              ]),
            ),
            options=opts,
          )
          results.push(res2)
        })
      })

      assert_eq(results.length(), 5)
      for res in results {
        assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
        total_dispatches = total_dispatches + 1
        if res.attempts > 1 {
          retried_dispatches = retried_dispatches + 1
        }
      }

      // Quiescent verification after EVERY round: 100% of hosts MUST equal their current target!
      let vers = ctrl_a.find_records("PgConcVer")
      let ver_by_key : Map[String, @storage.Record] = Map([])
      for vr in vers {
        ver_by_key.set(comp_fuzz_sql_text(vr.get("ver_key")), vr)
      }
      let hosts = ctrl_a.find_records("PgConcHost")
      assert_eq(hosts.length(), 4)
      for hr in hosts {
        let hid = hr.id().unwrap()
        let ptr_opt = match hr.get("ver_ptr") {
          Some(@driver.SqlValue::Text(s)) => Some(s)
          _ => None
        }
        let target_opt = match ptr_opt {
          Some(k) => ver_by_key.get(k)
          None => None
        }
        let exp_rate = match target_opt {
          Some(t) =>
            match t.get("rate") {
              Some(@driver.SqlValue::Decimal(d)) =>
                Some(@driver.SqlValue::Decimal(d))
              _ => Some(@driver.SqlValue::Decimal(pg_conc_dec("0.0000")))
            }
          None => Some(@driver.SqlValue::Decimal(pg_conc_dec("0.0000")))
        }
        let exp_title = match target_opt {
          Some(t) =>
            match t.get("title") {
              Some(@driver.SqlValue::Text(s)) => Some(@driver.SqlValue::Text(s))
              _ => Some(@driver.SqlValue::Text("NONE"))
            }
          None => Some(@driver.SqlValue::Text("NONE"))
        }
        let exp_rank = match target_opt {
          Some(t) =>
            match t.get("rank") {
              Some(@driver.SqlValue::Int(i)) => Some(@driver.SqlValue::Int(i))
              _ => Some(@driver.SqlValue::Null)
            }
          None => Some(@driver.SqlValue::Null)
        }
        assert_true(
          comp_fuzz_sql_eq(hr.get("resolved_rate"), exp_rate),
          msg="Lookup PG conc round=" +
            r_str +
            " host=" +
            hid +
            " resolved_rate mismatch: act=" +
            comp_fuzz_sql_fmt(hr.get("resolved_rate")) +
            " exp=" +
            comp_fuzz_sql_fmt(exp_rate),
        )
        assert_true(
          comp_fuzz_sql_eq(hr.get("resolved_title"), exp_title),
          msg="Lookup PG conc round=" +
            r_str +
            " host=" +
            hid +
            " resolved_title mismatch: act=" +
            comp_fuzz_sql_fmt(hr.get("resolved_title")) +
            " exp=" +
            comp_fuzz_sql_fmt(exp_title),
        )
        assert_true(
          comp_fuzz_sql_eq(hr.get("resolved_rank"), exp_rank),
          msg="Lookup PG conc round=" +
            r_str +
            " host=" +
            hid +
            " resolved_rank mismatch: act=" +
            comp_fuzz_sql_fmt(hr.get("resolved_rank")) +
            " exp=" +
            comp_fuzz_sql_fmt(exp_rank),
        )
      }
    }
    println(
      "[v2_pg_concurrency][1/5 Lookup] dispatches=" +
      total_dispatches.to_string() +
      " absorbed_retries=" +
      retried_dispatches.to_string(),
    )
  })
}

///|
/// Scenario 2: `Max` concurrent extremum-delete (`LIMIT 1` re-election) vs
/// concurrent new-higher / runner-up extremum-insert under PostgreSQL `READ COMMITTED`.
async test "v2 PG READ COMMITTED dual-connection concurrency [2/5]: Max extremum-delete vs new-extremum-insert cross-contention" {
  @driver.with_isolated_pg_db("v2_pg_conc_max", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let grp = @core.Entity::new("PgConcMaxGroup", properties=[
      @core.Property::string("grp_key"),
      @core.Property::int("max_score", nullable=true),
      @core.Property::decimal("max_dec", precision=18, scale=4, nullable=true),
    ])
    let item = @core.Entity::new("PgConcMaxItem", properties=[
      @core.Property::string("grp_key"),
      @core.Property::int("score", nullable=true),
      @core.Property::decimal("dec_val", precision=18, scale=4, nullable=true),
    ])

    let act_del = @core.Interaction::public(
      name="del_max_item",
      action=@core.Action::new(
        "del_max_item",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_ins = @core.Interaction::public(
      name="ins_max_item",
      action=@core.Action::new(
        "ins_max_item",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )

    let join_g = @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(
        host_property="grp_key",
        source_property="grp_key",
      ),
    ])

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_max_mod",
        entities=[grp, item],
        interactions=[act_del, act_ins],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("pg_conc_grp_max_score"),
            target=@core.BindingTarget::Property(
              record="PgConcMaxGroup",
              property="max_score",
            ),
            join_key=Some(join_g),
            spec=@core.ComputationSpec::Max(
              @core.MaxSpec::new(
                record_name="PgConcMaxItem",
                value_field="score",
              ),
            ),
          ),
          @core.ComputationBinding::new(
            id=Some("pg_conc_grp_max_dec"),
            target=@core.BindingTarget::Property(
              record="PgConcMaxGroup",
              property="max_dec",
            ),
            join_key=Some(join_g),
            spec=@core.ComputationSpec::Max(
              @core.MaxSpec::new(
                record_name="PgConcMaxItem",
                value_field="dec_val",
              ),
            ),
          ),
        ],
      ),
    ])

    let wire_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise Error {
      let c = @runtime.Controller::new(schema, drv)
      @computations.register_builtin_computations_on_controller(c)
      c.register_action("del_max_item", async fn(wctx, ictx) {
        let iid = match ictx.payload.get("item_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let _ = wctx.delete_fact(
          "PgConcMaxItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(iid)),
        )
      })
      c.register_action("ins_max_item", async fn(wctx, ictx) {
        let gk = match ictx.payload.get("grp_key") {
          Some(v) => v
          None => @driver.SqlValue::Text("G1")
        }
        let sc = match ictx.payload.get("score") {
          Some(v) => v
          None => @driver.SqlValue::Int(0L)
        }
        let dv = match ictx.payload.get("dec_val") {
          Some(v) => v
          None => @driver.SqlValue::Decimal(pg_conc_dec("0.0000"))
        }
        let _ = wctx.create_fact(
          "PgConcMaxItem",
          Map([("grp_key", gk), ("score", sc), ("dec_val", dv)]),
        )
      })
      c
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)

    let _ = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcMaxGroup",
        Map([("grp_key", @driver.SqlValue::Text("G1"))]),
      )
    let _ = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcMaxItem",
        Map([
          ("grp_key", @driver.SqlValue::Text("G1")),
          ("score", @driver.SqlValue::Int(10L)),
          ("dec_val", @driver.SqlValue::Decimal(pg_conc_dec("10.0000"))),
        ]),
      )

    // 16 rounds: delete current max on ctrl_a while ctrl_b concurrently inserts higher/runner-up items
    for round = 1; round <= 16; round = round + 1 {
      let r = round
      let base_val : Int64 = (100 * r).to_int64()
      let cur_max_rec = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgConcMaxItem",
          Map([
            ("grp_key", @driver.SqlValue::Text("G1")),
            ("score", @driver.SqlValue::Int(base_val)),
            (
              "dec_val",
              @driver.SqlValue::Decimal(
                pg_conc_dec(base_val.to_string() + ".1234"),
              ),
            ),
          ]),
        )
      let cur_max_id = cur_max_rec.id().unwrap()

      let results : Array[@runtime.DispatchResult] = []
      @async.with_task_group(fn(group) {
        // Task A (ctrl_a): delete current max item
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "del_max_item",
            @runtime.InteractionContext::new(
              payload=Map([("item_id", @driver.SqlValue::Text(cur_max_id))]),
            ),
          )
          results.push(res)
        })
        // Task B (ctrl_b): concurrently insert higher (even) or runner-up (odd) item
        group.spawn_bg(async fn() {
          let new_sc = if r % 2 == 0 { base_val + 25L } else { base_val - 5L }
          let new_dec = pg_conc_dec(new_sc.to_string() + ".5678")
          let res = ctrl_b.dispatch(
            "ins_max_item",
            @runtime.InteractionContext::new(
              payload=Map([
                ("grp_key", @driver.SqlValue::Text("G1")),
                ("score", @driver.SqlValue::Int(new_sc)),
                ("dec_val", @driver.SqlValue::Decimal(new_dec)),
              ]),
            ),
          )
          results.push(res)
        })
        // Task C (ctrl_a): concurrently insert another competing value
        group.spawn_bg(async fn() {
          let comp_sc = if r % 3 == 0 { base_val + 40L } else { base_val - 10L }
          let comp_dec = pg_conc_dec(comp_sc.to_string() + ".9999")
          let res = ctrl_a.dispatch(
            "ins_max_item",
            @runtime.InteractionContext::new(
              payload=Map([
                ("grp_key", @driver.SqlValue::Text("G1")),
                ("score", @driver.SqlValue::Int(comp_sc)),
                ("dec_val", @driver.SqlValue::Decimal(comp_dec)),
              ]),
            ),
          )
          results.push(res)
        })
      })

      assert_eq(results.length(), 3)
      for res in results {
        assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
      }

      // Compute ground-truth MAX over all remaining PgConcMaxItem rows in PG
      let all_items = ctrl_a.find_records("PgConcMaxItem")
      let mut true_max_sc : Int64? = None
      let mut true_max_dec : @core.DecimalValue? = None
      for it in all_items {
        match it.get("score") {
          Some(@driver.SqlValue::Int(v)) =>
            match true_max_sc {
              None => true_max_sc = Some(v)
              Some(c) => if v > c { true_max_sc = Some(v) }
            }
          _ => ()
        }
        match it.get("dec_val") {
          Some(@driver.SqlValue::Decimal(d)) =>
            match true_max_dec {
              None => true_max_dec = Some(d)
              Some(c) => if d.compare(c) > 0 { true_max_dec = Some(d) }
            }
          _ => ()
        }
      }
      let g_row = ctrl_a
        .find_one(
          "PgConcMaxGroup",
          @storage.MatchExp::Eq("grp_key", @driver.SqlValue::Text("G1")),
        )
        .unwrap()
      let exp_sc = match true_max_sc {
        Some(v) => Some(@driver.SqlValue::Int(v))
        None => Some(@driver.SqlValue::Null)
      }
      let exp_dec = match true_max_dec {
        Some(d) => Some(@driver.SqlValue::Decimal(d))
        None => Some(@driver.SqlValue::Null)
      }
      assert_true(
        comp_fuzz_sql_eq(g_row.get("max_score"), exp_sc),
        msg="Max PG conc round=" +
          r.to_string() +
          " max_score mismatch: act=" +
          comp_fuzz_sql_fmt(g_row.get("max_score")) +
          " exp=" +
          comp_fuzz_sql_fmt(exp_sc),
      )
      assert_true(
        comp_fuzz_sql_eq(g_row.get("max_dec"), exp_dec),
        msg="Max PG conc round=" +
          r.to_string() +
          " max_dec mismatch: act=" +
          comp_fuzz_sql_fmt(g_row.get("max_dec")) +
          " exp=" +
          comp_fuzz_sql_fmt(exp_dec),
      )
    }
    println(
      "[v2_pg_concurrency][2/5 Max] 16 concurrent delete-vs-insert rounds ok",
    )
  })
}

///|
/// Scenario 3: `KeyedProjection` dual-connection same-natural-key
/// concurrent confluence, partial withdrawal with PK `id` stability (multiplicity > 0),
/// and concurrent last-contributor delete vs re-insert (`ON CONFLICT DO NOTHING` +
/// `FOR UPDATE` race) under PostgreSQL `READ COMMITTED`.
async test "v2 PG READ COMMITTED dual-connection concurrency [3/5]: KeyedProjection same-natural-key confluence, multiplicity safety & delete-vs-insert race" {
  @driver.with_isolated_pg_db("v2_pg_conc_kp", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let src_a = @core.Entity::new("PgConcKpSrcA", properties=[
      @core.Property::string("k1"),
      @core.Property::string("k2"),
      @core.Property::boolean("active"),
      @core.Property::string("note"),
    ])
    let src_b = @core.Entity::new("PgConcKpSrcB", properties=[
      @core.Property::string("k1"),
      @core.Property::string("k2"),
      @core.Property::boolean("active"),
      @core.Property::string("note"),
    ])
    let view = @core.Entity::new("PgConcKpView", properties=[
      @core.Property::string("k1"),
      @core.Property::string("k2"),
      @core.Property::string("source_tag"),
      @core.Property::string("note"),
    ])

    let active_exp = @core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    )

    let interactions : Array[@core.Interaction] = []
    for name in ["kp_ins_a", "kp_del_a", "kp_ins_b", "kp_upd_b", "kp_del_b"] {
      interactions.push(
        @core.Interaction::public(
          name~,
          action=@core.Action::new(
            name,
            kind=@core.ActionKind::Custom("custom"),
          ),
        ),
      )
    }

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_kp_mod",
        entities=[src_a, src_b, view],
        interactions~,
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("pg_conc_kp_view_binding"),
            target=@core.BindingTarget::Entity("PgConcKpView"),
            spec=@core.ComputationSpec::KeyedProjection(
              @core.KeyedProjectionSpec::new(
                sources=[
                  @core.KeyedProjectionSourceSpec::new(
                    alias_name="src_a",
                    record_name="PgConcKpSrcA",
                    match_exp=Some(active_exp),
                  ),
                  @core.KeyedProjectionSourceSpec::new(
                    alias_name="src_b",
                    record_name="PgConcKpSrcB",
                    match_exp=Some(active_exp),
                  ),
                ],
                key_properties=["k1", "k2"],
                callback_name="pg_conc_project_view",
              ),
            ),
          ),
        ],
      ),
    ])

    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_keyed_projection("pg_conc_project_view", fn(
      _ctx,
      source_alias,
      rec,
      _deps,
    ) {
      let k1 = comp_fuzz_sql_text(rec.get("k1"))
      let k2 = comp_fuzz_sql_text(rec.get("k2"))
      let note = comp_fuzz_sql_text(rec.get("note"))
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("k1", @driver.SqlValue::Text(k1)),
            ("k2", @driver.SqlValue::Text(k2)),
            ("source_tag", @driver.SqlValue::Text(source_alias)),
            ("note", @driver.SqlValue::Text(source_alias + ":" + note)),
          ]),
        ),
      ]
    })

    let wire_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise Error {
      let c = @runtime.Controller::new(schema, drv)
      @computations.register_builtin_computations_on_controller(
        c,
        callbacks=Some(cbs),
      )
      c.register_action("kp_ins_a", async fn(wctx, ictx) {
        let _ = wctx.create_fact(
          "PgConcKpSrcA",
          Map([
            ("k1", ictx.payload.get("k1").unwrap()),
            ("k2", ictx.payload.get("k2").unwrap()),
            ("active", @driver.SqlValue::Bool(true)),
            ("note", ictx.payload.get("note").unwrap()),
          ]),
        )
      })
      c.register_action("kp_del_a", async fn(wctx, ictx) {
        let _ = wctx.delete_fact(
          "PgConcKpSrcA",
          @storage.MatchExp::Eq("id", ictx.payload.get("id").unwrap()),
        )
      })
      c.register_action("kp_ins_b", async fn(wctx, ictx) {
        let _ = wctx.create_fact(
          "PgConcKpSrcB",
          Map([
            ("k1", ictx.payload.get("k1").unwrap()),
            ("k2", ictx.payload.get("k2").unwrap()),
            ("active", @driver.SqlValue::Bool(true)),
            ("note", ictx.payload.get("note").unwrap()),
          ]),
        )
      })
      c.register_action("kp_upd_b", async fn(wctx, ictx) {
        let _ = wctx.update_fact(
          "PgConcKpSrcB",
          @storage.MatchExp::Eq("id", ictx.payload.get("id").unwrap()),
          Map([("note", ictx.payload.get("note").unwrap())]),
        )
      })
      c.register_action("kp_del_b", async fn(wctx, ictx) {
        let _ = wctx.delete_fact(
          "PgConcKpSrcB",
          @storage.MatchExp::Eq("id", ictx.payload.get("id").unwrap()),
        )
      })
      c
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)

    let reconcile_view = async fn(label : String) -> Map[String, String] {
      let rows_a = ctrl_a.find_records("PgConcKpSrcA")
      let rows_b = ctrl_a.find_records("PgConcKpSrcB")
      rows_a.sort_by(fn(x, y) {
        x.id().unwrap().lexical_compare(y.id().unwrap())
      })
      rows_b.sort_by(fn(x, y) {
        x.id().unwrap().lexical_compare(y.id().unwrap())
      })
      let exp : Map[String, (String, String)] = Map([])
      for r in rows_a {
        if comp_fuzz_sql_bool(r.get("active")) {
          let nk = comp_fuzz_sql_text(r.get("k1")) +
            "|" +
            comp_fuzz_sql_text(r.get("k2"))
          exp.set(nk, ("src_a", "src_a:" + comp_fuzz_sql_text(r.get("note"))))
        }
      }
      for r in rows_b {
        if comp_fuzz_sql_bool(r.get("active")) {
          let nk = comp_fuzz_sql_text(r.get("k1")) +
            "|" +
            comp_fuzz_sql_text(r.get("k2"))
          exp.set(nk, ("src_b", "src_b:" + comp_fuzz_sql_text(r.get("note"))))
        }
      }
      let views = ctrl_a.find_records("PgConcKpView")
      assert_eq(
        views.length(),
        exp.length(),
        msg=label + " PgConcKpView row count mismatch",
      )
      let ids_by_nk : Map[String, String] = Map([])
      for v in views {
        let nk = comp_fuzz_sql_text(v.get("k1")) +
          "|" +
          comp_fuzz_sql_text(v.get("k2"))
        ids_by_nk.set(nk, v.id().unwrap())
        match exp.get(nk) {
          None => fail(label + " unexpected orphan PgConcKpView key=" + nk)
          Some((exp_tag, exp_note)) => {
            assert_eq(comp_fuzz_sql_text(v.get("source_tag")), exp_tag)
            assert_eq(comp_fuzz_sql_text(v.get("note")), exp_note)
          }
        }
      }
      ids_by_nk
    }

    // Phase A: Concurrent same-natural-key inserts from both SrcA and SrcB across 2 PG pools!
    let mut kp_dispatches = 0
    let mut kp_retries = 0
    let keys : Array[(String, String)] = [
      ("A", "1"),
      ("A", "2"),
      ("B", "1"),
      ("B", "2"),
    ]
    let phase_a_res : Array[@runtime.DispatchResult] = []
    @async.with_task_group(fn(group) {
      for i = 0; i < keys.length(); i = i + 1 {
        let (k1, k2) = keys[i]
        let idx = i
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "kp_ins_a",
            @runtime.InteractionContext::new(
              payload=Map([
                ("k1", @driver.SqlValue::Text(k1)),
                ("k2", @driver.SqlValue::Text(k2)),
                ("note", @driver.SqlValue::Text("a1_" + idx.to_string())),
              ]),
            ),
          )
          phase_a_res.push(res)
        })
        group.spawn_bg(async fn() {
          let res = ctrl_b.dispatch(
            "kp_ins_b",
            @runtime.InteractionContext::new(
              payload=Map([
                ("k1", @driver.SqlValue::Text(k1)),
                ("k2", @driver.SqlValue::Text(k2)),
                ("note", @driver.SqlValue::Text("b1_" + idx.to_string())),
              ]),
            ),
          )
          phase_a_res.push(res)
        })
      }
    })
    for res in phase_a_res {
      assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
      kp_dispatches = kp_dispatches + 1
      if res.attempts > 1 {
        kp_retries = kp_retries + 1
      }
    }
    let stable_ids = reconcile_view("PhaseA-confluence")
    assert_eq(stable_ids.length(), 4)

    // Phase B: Concurrent partial withdrawal (delete SrcA) + concurrent update on surviving SrcB
    // Multiplicity remains > 0 -> ZERO deletion, primary key `id` MUST remain strictly unchanged!
    let rows_a_now = ctrl_a.find_records("PgConcKpSrcA")
    let rows_b_now = ctrl_a.find_records("PgConcKpSrcB")
    @async.with_task_group(fn(group) {
      for ra in rows_a_now {
        let aid = ra.id().unwrap()
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "kp_del_a",
            @runtime.InteractionContext::new(
              payload=Map([("id", @driver.SqlValue::Text(aid))]),
            ),
          )
          assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
        })
      }
      for rb in rows_b_now {
        let bid = rb.id().unwrap()
        group.spawn_bg(async fn() {
          let res = ctrl_b.dispatch(
            "kp_upd_b",
            @runtime.InteractionContext::new(
              payload=Map([
                ("id", @driver.SqlValue::Text(bid)),
                ("note", @driver.SqlValue::Text("b_surviving_" + bid)),
              ]),
            ),
          )
          assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
        })
      }
    })
    let after_b_ids = reconcile_view("PhaseB-multiplicity-pk-stability")
    assert_eq(after_b_ids.length(), 4)
    for nk, orig_id in stable_ids {
      assert_eq(
        after_b_ids.get(nk),
        Some(orig_id),
        msg="KeyedProjection PK id drifted under concurrent withdrawal + update for key=" +
          nk,
      )
    }

    // Phase C (delete-vs-reinsert stress): 12 rounds of concurrent last-contributor delete vs fresh re-insert
    // on the exact same hot natural key ("HOT", "1")!
    for round = 1; round <= 12; round = round + 1 {
      let r = round
      let seed_a = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgConcKpSrcA",
          Map([
            ("k1", @driver.SqlValue::Text("HOT")),
            ("k2", @driver.SqlValue::Text("1")),
            ("active", @driver.SqlValue::Bool(true)),
            ("note", @driver.SqlValue::Text("seed_" + r.to_string())),
          ]),
        )
      let seed_id = seed_a.id().unwrap()

      let phase_c_res : Array[@runtime.DispatchResult] = []
      @async.with_task_group(fn(group) {
        // Task A (ctrl_a): delete the sole existing contributor (triggers multiplicity -> 0 DELETE)
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "kp_del_a",
            @runtime.InteractionContext::new(
              payload=Map([("id", @driver.SqlValue::Text(seed_id))]),
            ),
          )
          phase_c_res.push(res)
        })
        // Task B (ctrl_b): concurrently insert a brand-new contributor on ("HOT", "1")!
        group.spawn_bg(async fn() {
          let res = ctrl_b.dispatch(
            "kp_ins_b",
            @runtime.InteractionContext::new(
              payload=Map([
                ("k1", @driver.SqlValue::Text("HOT")),
                ("k2", @driver.SqlValue::Text("1")),
                ("note", @driver.SqlValue::Text("reins_b_" + r.to_string())),
              ]),
            ),
          )
          phase_c_res.push(res)
        })
        // Task C (ctrl_a): concurrently insert another contributor on ("HOT", "1")
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "kp_ins_a",
            @runtime.InteractionContext::new(
              payload=Map([
                ("k1", @driver.SqlValue::Text("HOT")),
                ("k2", @driver.SqlValue::Text("1")),
                ("note", @driver.SqlValue::Text("reins_a_" + r.to_string())),
              ]),
            ),
          )
          phase_c_res.push(res)
        })
      })
      for res in phase_c_res {
        assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
        kp_dispatches = kp_dispatches + 1
        if res.attempts > 1 {
          kp_retries = kp_retries + 1
        }
      }

      let _ = reconcile_view("PhaseC-delete-vs-reinsert-round-" + r.to_string())

      // Clean up all ("HOT", "1") contributors before next round so next round starts cleanly with 1 contributor
      let hot_a = ctrl_a.find_records("PgConcKpSrcA")
      for ra in hot_a {
        if comp_fuzz_sql_text(ra.get("k1")) == "HOT" {
          let _ = ctrl_a
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "PgConcKpSrcA",
              @storage.MatchExp::Eq(
                "id",
                @driver.SqlValue::Text(ra.id().unwrap()),
              ),
            )
        }
      }
      let hot_b = ctrl_a.find_records("PgConcKpSrcB")
      for rb in hot_b {
        if comp_fuzz_sql_text(rb.get("k1")) == "HOT" {
          let _ = ctrl_a
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "PgConcKpSrcB",
              @storage.MatchExp::Eq(
                "id",
                @driver.SqlValue::Text(rb.id().unwrap()),
              ),
            )
        }
      }
      let _ = reconcile_view("PhaseC-cleanup-round-" + r.to_string())
    }
    println(
      "[v2_pg_concurrency][3/5 KeyedProjection] Phase A/B/C (12 delete-vs-reinsert rounds) dispatches=" +
      kp_dispatches.to_string() +
      " absorbed_retries=" +
      kp_retries.to_string() +
      " ok",
    )
  })
}

///|
/// Scenario 4: `RecordStateMachine` dual-connection CAS / version / fence
/// contention under PostgreSQL `READ COMMITTED`, verifying strictly 1 winner +
/// 1 loser receiving exact `ConcurrencyConflict(StateCasMismatch | VersionConflict | FenceLost)`.
async test "v2 PG READ COMMITTED dual-connection concurrency [4/5]: RecordStateMachine CAS / version / fence contention" {
  @driver.with_isolated_pg_db("v2_pg_conc_rsm", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let state_job = @core.Entity::new("PgConcRsmStateJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("owner", nullable=true),
      @core.Property::decimal("amount", precision=18, scale=4, nullable=true),
    ])
    let ver_job = @core.Entity::new("PgConcRsmVerJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("owner", nullable=true),
      @core.Property::decimal("amount", precision=18, scale=4, nullable=true),
      @core.Property::int("version", nullable=true),
    ])
    let fence_job = @core.Entity::new("PgConcRsmFenceJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("owner", nullable=true),
      @core.Property::decimal("amount", precision=18, scale=4, nullable=true),
      @core.Property::int("version", nullable=true),
      @core.Property::int("fence", nullable=true),
    ])

    let rsm_state_spec = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["owner", "amount"],
      cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("claimed"),
      ],
      initial_state="pending",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="claimed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(pg_conc_eq("interaction_name", "claim_state_job")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="owner",
              expr=@core.FieldPatchExpr::EventPath("payload.owner"),
            ),
            @core.FieldPatchSpec::new(
              property="amount",
              expr=@core.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ],
        ),
      ],
    )

    let rsm_ver_spec = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["owner", "amount"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
      states=[@core.StateNodeSpec::new("active")],
      initial_state="active",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="active",
          next="active",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(pg_conc_eq("interaction_name", "update_ver_job")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="owner",
              expr=@core.FieldPatchExpr::EventPath("payload.owner"),
            ),
            @core.FieldPatchSpec::new(
              property="amount",
              expr=@core.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ],
        ),
      ],
    )

    let rsm_fence_spec = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["owner", "amount"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      fence_property=Some("fence"),
      expected_fence_path=Some("payload.expected_fence"),
      cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
      states=[
        @core.StateNodeSpec::new("running"),
        @core.StateNodeSpec::new("completed"),
      ],
      initial_state="running",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="running",
          next="completed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(
            pg_conc_eq("interaction_name", "complete_fence_job"),
          ),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="owner",
              expr=@core.FieldPatchExpr::EventPath("payload.owner"),
            ),
            @core.FieldPatchSpec::new(
              property="amount",
              expr=@core.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ],
        ),
      ],
    )

    let interactions : Array[@core.Interaction] = []
    for
      name in [
        "claim_state_job", "update_ver_job", "complete_fence_job", "bump_job_fence",
      ] {
      interactions.push(
        @core.Interaction::public(
          name~,
          action=@core.Action::new(
            name,
            kind=@core.ActionKind::Custom("custom"),
          ),
        ),
      )
    }

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_rsm_mod",
        entities=[state_job, ver_job, fence_job],
        interactions~,
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_conc_state"),
            target=@core.BindingTarget::Properties(
              record="PgConcRsmStateJob",
              properties=ReadOnlyArray::from_array(
                rsm_state_spec.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_state_spec),
          ),
          @core.ComputationBinding::new(
            id=Some("rsm_conc_ver"),
            target=@core.BindingTarget::Properties(
              record="PgConcRsmVerJob",
              properties=ReadOnlyArray::from_array(
                rsm_ver_spec.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_ver_spec),
          ),
          @core.ComputationBinding::new(
            id=Some("rsm_conc_fence"),
            target=@core.BindingTarget::Properties(
              record="PgConcRsmFenceJob",
              properties=ReadOnlyArray::from_array(
                rsm_fence_spec.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_fence_spec),
          ),
        ],
      ),
    ])

    let wire_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise Error {
      let c = @runtime.Controller::new(schema, drv)
      @computations.register_builtin_computations_on_controller(c)
      c.register_action("claim_state_job", fn(_wctx, _ictx) { () })
      c.register_action("update_ver_job", fn(_wctx, _ictx) { () })
      c.register_action("complete_fence_job", fn(_wctx, _ictx) { () })
      c.register_action("bump_job_fence", async fn(wctx, ictx) {
        let jid = comp_fuzz_sql_text(ictx.payload.get("job_id"))
        let nf = ictx.payload.get("next_fence").unwrap()
        let _ = wctx.update_fact(
          "PgConcRsmFenceJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
          Map([("fence", nf)]),
        )
      })
      c
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)

    // Sub-race 4a: 10 rounds of StateCasMismatch contention (strictly 1 win, 1 StateCasMismatch)
    for r = 1; r <= 10; r = r + 1 {
      let j = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact("PgConcRsmStateJob", Map([]))
      let jid = j.id().unwrap()
      let winners : Array[String] = []
      let conflict_kinds : Array[@runtime.ConcurrencyConflictKind] = []
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let res = ctrl_a.dispatch(
              "claim_state_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(jid)),
                  ("owner", @driver.SqlValue::Text("worker_A")),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("111.1111"))),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            winners.push("worker_A")
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
              conflict_kinds.push(kind)
            err => raise err
          }
        })
        group.spawn_bg(async fn() {
          try {
            let res = ctrl_b.dispatch(
              "claim_state_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(jid)),
                  ("owner", @driver.SqlValue::Text("worker_B")),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("222.2222"))),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            winners.push("worker_B")
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
              conflict_kinds.push(kind)
            err => raise err
          }
        })
      })
      assert_eq(winners.length(), 1, msg="4a expected strictly 1 winner")
      assert_eq(conflict_kinds.length(), 1, msg="4a expected strictly 1 loser")
      assert_eq(
        conflict_kinds[0],
        @runtime.ConcurrencyConflictKind::StateCasMismatch,
      )
      let row = ctrl_a
        .find_one(
          "PgConcRsmStateJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
        )
        .unwrap()
      assert_eq(row.get("status"), Some(@driver.SqlValue::Text("claimed")))
      assert_eq(row.get("owner"), Some(@driver.SqlValue::Text(winners[0])))
      let exp_amt = if winners[0] == "worker_A" {
        pg_conc_dec("111.1111")
      } else {
        pg_conc_dec("222.2222")
      }
      assert_true(
        comp_fuzz_sql_eq(
          row.get("amount"),
          Some(@driver.SqlValue::Decimal(exp_amt)),
        ),
      )
    }

    // Sub-race 4b: 10 rounds of VersionConflict contention (same state self-loop, same expected_version)
    let vj = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact("PgConcRsmVerJob", Map([]))
    let vjid = vj.id().unwrap()
    for r = 0; r < 10; r = r + 1 {
      let cur_v : Int64 = r.to_int64()
      let winners : Array[String] = []
      let conflict_kinds : Array[@runtime.ConcurrencyConflictKind] = []
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let res = ctrl_a.dispatch(
              "update_ver_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(vjid)),
                  ("owner", @driver.SqlValue::Text("ver_A_" + r.to_string())),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("10.0001"))),
                  ("expected_version", @driver.SqlValue::Int(cur_v)),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            winners.push("ver_A_" + r.to_string())
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
              conflict_kinds.push(kind)
            err => raise err
          }
        })
        group.spawn_bg(async fn() {
          try {
            let res = ctrl_b.dispatch(
              "update_ver_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(vjid)),
                  ("owner", @driver.SqlValue::Text("ver_B_" + r.to_string())),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("20.0002"))),
                  ("expected_version", @driver.SqlValue::Int(cur_v)),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            winners.push("ver_B_" + r.to_string())
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
              conflict_kinds.push(kind)
            err => raise err
          }
        })
      })
      assert_eq(winners.length(), 1, msg="4b expected strictly 1 winner")
      assert_eq(conflict_kinds.length(), 1, msg="4b expected strictly 1 loser")
      assert_eq(
        conflict_kinds[0],
        @runtime.ConcurrencyConflictKind::VersionConflict,
      )
      let row = ctrl_a
        .find_one(
          "PgConcRsmVerJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vjid)),
        )
        .unwrap()
      assert_eq(row.get("version"), Some(@driver.SqlValue::Int(cur_v + 1L)))
      assert_eq(row.get("owner"), Some(@driver.SqlValue::Text(winners[0])))
    }

    // Sub-race 4c: 10 rounds of FenceLost contention (fence bump racing stale-fence worker + dual stale workers)
    let mut fence_lost_observed = 0
    for r = 1; r <= 10; r = r + 1 {
      let fj = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgConcRsmFenceJob",
          Map([("fence", @driver.SqlValue::Int(1L))]),
        )
      let fjid = fj.id().unwrap()
      let mut worker_won = false
      let mut worker_fence_lost = false

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let res = ctrl_a.dispatch(
            "bump_job_fence",
            @runtime.InteractionContext::new(
              payload=Map([
                ("job_id", @driver.SqlValue::Text(fjid)),
                ("next_fence", @driver.SqlValue::Int(2L)),
              ]),
            ),
          )
          assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
        })
        group.spawn_bg(async fn() {
          try {
            let res = ctrl_b.dispatch(
              "complete_fence_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(fjid)),
                  ("owner", @driver.SqlValue::Text("zombie_worker")),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("55.5500"))),
                  ("expected_version", @driver.SqlValue::Int(0L)),
                  ("expected_fence", @driver.SqlValue::Int(1L)),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            worker_won = true
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(
              kind=@runtime.ConcurrencyConflictKind::FenceLost,
              ..
            ) => worker_fence_lost = true
            err => raise err
          }
        })
      })

      let row = ctrl_a
        .find_one(
          "PgConcRsmFenceJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fjid)),
        )
        .unwrap()
      assert_eq(row.get("fence"), Some(@driver.SqlValue::Int(2L)))
      if worker_won {
        assert_eq(row.get("status"), Some(@driver.SqlValue::Text("completed")))
        assert_eq(
          row.get("owner"),
          Some(@driver.SqlValue::Text("zombie_worker")),
        )
      } else {
        assert_true(worker_fence_lost)
        fence_lost_observed = fence_lost_observed + 1
        assert_eq(row.get("status"), Some(@driver.SqlValue::Text("running")))
        // Now verify dual-connection concurrent race on the bumped fence=2:
        // stale fence=1 MUST fail FenceLost, fresh fence=2 MUST succeed!
        let stale_lost : Array[Bool] = []
        let fresh_won : Array[Bool] = []
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            try {
              let _ = ctrl_a.dispatch(
                "complete_fence_job",
                @runtime.InteractionContext::new(
                  payload=Map([
                    ("job_id", @driver.SqlValue::Text(fjid)),
                    ("owner", @driver.SqlValue::Text("stale_again")),
                    ("amount", @driver.SqlValue::Decimal(pg_conc_dec("1.0000"))),
                    ("expected_version", @driver.SqlValue::Int(0L)),
                    ("expected_fence", @driver.SqlValue::Int(1L)),
                  ]),
                ),
              )
            } catch {
              @runtime.RuntimeError::ConcurrencyConflict(
                kind=@runtime.ConcurrencyConflictKind::FenceLost
                | @runtime.ConcurrencyConflictKind::StateCasMismatch,
                ..
              ) => stale_lost.push(true)
              err => raise err
            }
          })
          group.spawn_bg(async fn() {
            let res = ctrl_b.dispatch(
              "complete_fence_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(fjid)),
                  ("owner", @driver.SqlValue::Text("fresh_f2")),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("99.9900"))),
                  ("expected_version", @driver.SqlValue::Int(0L)),
                  ("expected_fence", @driver.SqlValue::Int(2L)),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
            fresh_won.push(true)
          })
        })
        assert_eq(stale_lost.length(), 1)
        assert_eq(fresh_won.length(), 1)
        let row2 = ctrl_a
          .find_one(
            "PgConcRsmFenceJob",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fjid)),
          )
          .unwrap()
        assert_eq(row2.get("status"), Some(@driver.SqlValue::Text("completed")))
        assert_eq(row2.get("owner"), Some(@driver.SqlValue::Text("fresh_f2")))
      }
    }

    // Deterministic dual-connection FenceLost check (both connections send stale fence=1 when fence=2)
    let fj_det = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgConcRsmFenceJob",
        Map([("fence", @driver.SqlValue::Int(2L))]),
      )
    let fj_det_id = fj_det.id().unwrap()
    let det_fences : Array[@runtime.ConcurrencyConflictKind] = []
    @async.with_task_group(fn(group) {
      for side = 0; side < 2; side = side + 1 {
        let c = if side == 0 { ctrl_a } else { ctrl_b }
        group.spawn_bg(async fn() {
          try {
            let _ = c.dispatch(
              "complete_fence_job",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text(fj_det_id)),
                  ("owner", @driver.SqlValue::Text("stale_dual")),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("5.0000"))),
                  ("expected_version", @driver.SqlValue::Int(0L)),
                  ("expected_fence", @driver.SqlValue::Int(1L)),
                ]),
              ),
            )
          } catch {
            @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
              det_fences.push(kind)
            err => raise err
          }
        })
      }
    })
    assert_eq(det_fences.length(), 2)
    assert_eq(det_fences[0], @runtime.ConcurrencyConflictKind::FenceLost)
    assert_eq(det_fences[1], @runtime.ConcurrencyConflictKind::FenceLost)
    println(
      "[v2_pg_concurrency][4/5 RecordStateMachine] StateCasMismatch + VersionConflict + FenceLost (race_hits=" +
      fence_lost_observed.to_string() +
      ") ok",
    )
  })
}

///|
/// Scenario 5: `ScopedSequence::reserve_sequence_range` multi-task dual-connection
/// concurrent batch reservation interleaved with single-record creates under
/// PostgreSQL `READ COMMITTED`, verifying strictly zero overlap and seamless coverage.
async test "v2 PG READ COMMITTED dual-connection concurrency [5/5]: reserve_sequence_range multi-task zero-overlap & seamless union" {
  @driver.with_isolated_pg_db("v2_pg_conc_seq_range", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let spec = @core.ScopedSequenceSpec::new(
      name="pg_conc_order_seq",
      scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="tenant",
          scalar_type=@core.ScalarType::String,
          path="tenant",
        ),
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="region",
          scalar_type=@core.ScalarType::String,
          path="region",
        ),
      ],
      initial_value=1000L,
      step=3L,
    )
    let order = @core.Entity::new("PgConcSeqOrder", properties=[
      @core.Property::string("tenant"),
      @core.Property::string("region"),
      @core.Property::int(
        "order_no",
        nullable=true,
        computation=Some(@core.ComputationSpec::ScopedSequence(spec)),
      ),
    ])
    let schema = @core.Schema::new(entities=[order])
    let ctrl_a = @runtime.Controller::new(schema, drv_a)
    let ctrl_b = @runtime.Controller::new(schema, drv_b)
    @computations.register_builtin_computations_on_controller(ctrl_a)
    @computations.register_builtin_computations_on_controller(ctrl_b)
    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)

    let canonical_key = @computations.encode_scoped_sequence_key(
      spec,
      Map([
        ("tenant", @driver.SqlValue::Text("ACME")),
        ("region", @driver.SqlValue::Text("us-east")),
      ]),
    )
    let json_obj_key = "{\"tenant\":\"ACME\",\"region\":\"us-east\"}"

    // 10 concurrent batch reservations (sum=44) + 2 concurrent single creates = 46 contiguous numbers!
    let batch_counts : Array[Int32] = [2, 5, 3, 7, 4, 6, 1, 8, 3, 5]
    let reserved_ranges : Array[@computations.ReservedSequenceRange] = []
    let single_nos : Array[Int64] = []

    @async.with_task_group(fn(group) {
      for i = 0; i < batch_counts.length(); i = i + 1 {
        let idx = i
        let cnt = batch_counts[idx]
        let c = if idx % 2 == 0 { ctrl_a } else { ctrl_b }
        let k = if idx % 2 == 0 { canonical_key } else { json_obj_key }
        group.spawn_bg(async fn() {
          let r = @computations.reserve_sequence_range(c, spec, k, cnt)
          reserved_ranges.push(r)
        })
      }
      for s = 0; s < 2; s = s + 1 {
        let c = if s == 0 { ctrl_a } else { ctrl_b }
        group.spawn_bg(async fn() {
          let rec = c
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "PgConcSeqOrder",
              Map([
                ("tenant", @driver.SqlValue::Text("ACME")),
                ("region", @driver.SqlValue::Text("us-east")),
              ]),
            )
          let loaded = c
            .find_one(
              "PgConcSeqOrder",
              @storage.MatchExp::Eq(
                "id",
                @driver.SqlValue::Text(rec.id().unwrap()),
              ),
            )
            .unwrap()
          match loaded.get("order_no") {
            Some(@driver.SqlValue::Int(n)) => single_nos.push(n)
            other =>
              fail(
                "expected Int order_no on single create, got " +
                comp_fuzz_sql_fmt(other),
              )
          }
        })
      }
    })

    assert_eq(reserved_ranges.length(), 10)
    assert_eq(single_nos.length(), 2)

    let seen : Map[Int64, Bool] = Map([])
    let mut total_count : Int32 = 0

    for r in reserved_ranges {
      assert_eq(r.sequence_name, "pg_conc_order_seq")
      assert_eq(r.scope_key, canonical_key)
      assert_eq(r.step, 3L)
      assert_eq(r.end, r.start + 3L * (r.count.to_int64() - 1L))
      let vals = r.values()
      assert_eq(vals.length(), r.count)
      for v in vals {
        if seen.contains(v) {
          fail(
            "OVERLAPPING sequence value in concurrent batch reservation: " +
            v.to_string(),
          )
        }
        seen.set(v, true)
        total_count = total_count + 1
      }
    }
    for n in single_nos {
      if seen.contains(n) {
        fail(
          "OVERLAPPING sequence value between single create and batch reservation: " +
          n.to_string(),
        )
      }
      seen.set(n, true)
      total_count = total_count + 1
    }

    assert_eq(total_count, 46)
    for i = 0; i < 46; i = i + 1 {
      let expected = 1000L + 3L * i.to_int64()
      assert_true(
        seen.contains(expected),
        msg="gap in concurrent sequence range union at " + expected.to_string(),
      )
    }
    println(
      "[v2_pg_concurrency][5/5 reserve_sequence_range] 12 concurrent tasks (46 numbers) zero-overlap & seamless union ok",
    )
  })
}

///|
/// Scenario 6: `RecordStateMachine` self-loop transitions (`active -> active`) on a host
/// configured with `fence_property` (and NO `version_property`) under PostgreSQL
/// `READ COMMITTED` dual-connection concurrency:
/// - `SubDecimal` concurrent deductions across 2 connections (zero Lost Update)
/// - `compute_patch_name` callback concurrent increments across 2 connections (zero Lost Update)
/// - Plus sync `ScalarExpr::Binary(Div)` `1 / 3 -> 0.3333` into `Decimal(18, 4)` column.
async test "v2 PG READ COMMITTED dual-connection concurrency [6/7]: RecordStateMachine self-loop with fence_property (SubDecimal & compute_patch_name) zero Lost Update" {
  @driver.with_isolated_pg_db("v2_pg_conc_rsm_selfloop", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let ledger = @core.Entity::new("PgLoopLedger", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::int(
        "attempt_fence",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::decimal("balance", precision=18, scale=2),
      @core.Property::int(
        "bonus",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::decimal("ratio", precision=18, scale=4, nullable=true),
    ])
    let debit_ev = @core.Entity::new("PgLoopDebitEv", properties=[
      @core.Property::string("ledger_id"),
      @core.Property::decimal("amount", precision=18, scale=2),
    ])
    let bonus_ev = @core.Entity::new("PgLoopBonusEv", properties=[
      @core.Property::string("ledger_id"),
      @core.Property::int("delta"),
    ])
    let ratio_ev = @core.Entity::new("PgLoopRatioEv", properties=[
      @core.Property::string("ledger_id"),
    ])

    let act_debit = @core.Interaction::public(
      name="loop_debit",
      action=@core.Action::new(
        "loop_debit",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_bonus = @core.Interaction::public(
      name="loop_bonus",
      action=@core.Action::new(
        "loop_bonus",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_ratio = @core.Interaction::public(
      name="loop_ratio",
      action=@core.Action::new(
        "loop_ratio",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )

    let rsm_spec = @core.RecordStateMachineSpec::new(
      state_property="status",
      initial_state="active",
      owned_properties=["balance", "bonus", "ratio"],
      fence_property=Some("attempt_fence"),
      states=[@core.StateNodeSpec::new("active")],
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="active",
          next="active",
          trigger_record="PgLoopDebitEv",
          target_id_path="ledger_id",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="balance",
              expr=@core.FieldPatchExpr::SubDecimal(
                field="balance",
                delta_expr=@core.FieldPatchExpr::EventPath("amount"),
              ),
            ),
          ],
        ),
        @core.RecordStateTransferSpec::new(
          current="active",
          next="active",
          trigger_record="PgLoopBonusEv",
          target_id_path="ledger_id",
          compute_patch_name=Some("pg_loop_add_bonus"),
        ),
        @core.RecordStateTransferSpec::new(
          current="active",
          next="active",
          trigger_record="PgLoopRatioEv",
          target_id_path="ledger_id",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="ratio",
              expr=@core.FieldPatchExpr::Scalar(
                @core.ScalarExpr::Binary(
                  op=@core.ScalarBinaryOp::Div,
                  lhs=@core.ScalarExpr::DecimalLit(pg_conc_dec("1")),
                  rhs=@core.ScalarExpr::DecimalLit(pg_conc_dec("3")),
                ),
              ),
            ),
          ],
        ),
      ],
    )

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_rsm_selfloop_mod",
        entities=[ledger, debit_ev, bonus_ev, ratio_ev],
        interactions=[act_debit, act_bonus, act_ratio],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_pg_loop_ledger"),
            target=@core.BindingTarget::Properties(record="PgLoopLedger", properties=[
              "status", "balance", "bonus", "ratio",
            ]),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_spec),
          ),
        ],
      ),
    ])

    let wire_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise {
      let cbs = @computations.ComputationCallbacks::new()
      cbs.register_record_state_patch("pg_loop_add_bonus", fn(
        _ctx,
        host_rec,
        event,
      ) {
        let cur_bonus : Int64 = match host_rec.get("bonus") {
          Some(@driver.SqlValue::Int(i)) => i
          _ => 0L
        }
        let delta : Int64 = match event.record {
          Some(r) =>
            match r.get("delta") {
              Some(@driver.SqlValue::Int(i)) => i
              _ => 1L
            }
          None => 1L
        }
        Map([("bonus", @driver.SqlValue::Int(cur_bonus + delta))])
      })
      let reg = @runtime.ComputationRegistry::new()
      @computations.register_builtin_computations(
        reg,
        schema,
        callbacks=Some(cbs),
      )
      let ctrl = @runtime.Controller::new(schema, drv, registry=reg)
      ctrl.register_action("loop_debit", async fn(actx, ic) {
        let lid = match ic.payload.get("ledger_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let amt = match ic.payload.get("amount") {
          Some(v) => v
          None => @driver.SqlValue::Decimal(pg_conc_dec("10.00"))
        }
        let _ = actx.create_fact(
          "PgLoopDebitEv",
          Map([("ledger_id", @driver.SqlValue::Text(lid)), ("amount", amt)]),
        )
      })
      ctrl.register_action("loop_bonus", async fn(actx, ic) {
        let lid = match ic.payload.get("ledger_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let delta = match ic.payload.get("delta") {
          Some(v) => v
          None => @driver.SqlValue::Int(1L)
        }
        let _ = actx.create_fact(
          "PgLoopBonusEv",
          Map([("ledger_id", @driver.SqlValue::Text(lid)), ("delta", delta)]),
        )
      })
      ctrl.register_action("loop_ratio", async fn(actx, ic) {
        let lid = match ic.payload.get("ledger_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let _ = actx.create_fact(
          "PgLoopRatioEv",
          Map([("ledger_id", @driver.SqlValue::Text(lid))]),
        )
      })
      ctrl
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    let _ = ctrl_b.initialize_scheduler_only()

    // Create host ledger with balance = 100.00, bonus = 0, attempt_fence = 1 (via direct storage seed + RSM init)
    let lid = "loop_ledger_1"
    let _ = @driver.with_transaction(@kernel.Cap::mint(), drv_a, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl_a
        .storage(@kernel.Cap::mint())
        .create_in_tx(
          @kernel.Cap::mint(),
          tx,
          "PgLoopLedger",
          Map([
            ("id", @driver.SqlValue::Text(lid)),
            ("status", @driver.SqlValue::Text("active")),
            ("attempt_fence", @driver.SqlValue::Int(1L)),
            ("balance", @driver.SqlValue::Decimal(pg_conc_dec("100.00"))),
            ("bonus", @driver.SqlValue::Int(0L)),
          ]),
          evs,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
    })

    // 1. Concurrent SubDecimal deductions: 2 independent PG connections x 5 rounds of -10.00 each = -100.00 total
    let opts = @runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
      max_retries=10,
    )
    @async.with_task_group(fn(group) {
      for worker = 0; worker < 2; worker = worker + 1 {
        let ctrl = if worker == 0 { ctrl_a } else { ctrl_b }
        group.spawn_bg(async fn() {
          for _round = 0; _round < 5; _round = _round + 1 {
            let _ = ctrl.dispatch(
              "loop_debit",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("ledger_id", @driver.SqlValue::Text(lid)),
                  ("amount", @driver.SqlValue::Decimal(pg_conc_dec("10.00"))),
                ]),
              ),
              options=opts,
            )
          }
        })
      }
    })

    let after_debit = ctrl_a
      .find_one(
        "PgLoopLedger",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
      )
      .unwrap()
    assert_eq(
      after_debit.get("balance"),
      Some(@driver.SqlValue::Decimal(pg_conc_dec("0.00"))),
      msg="SubDecimal self-loop with fence_property must have zero Lost Update",
    )

    // 2. Concurrent compute_patch_name increments: 2 independent PG connections x 5 rounds of +3 each = +30 total
    @async.with_task_group(fn(group) {
      for worker = 0; worker < 2; worker = worker + 1 {
        let ctrl = if worker == 0 { ctrl_a } else { ctrl_b }
        group.spawn_bg(async fn() {
          for _round = 0; _round < 5; _round = _round + 1 {
            let _ = ctrl.dispatch(
              "loop_bonus",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("ledger_id", @driver.SqlValue::Text(lid)),
                  ("delta", @driver.SqlValue::Int(3L)),
                ]),
              ),
              options=opts,
            )
          }
        })
      }
    })

    // 3. Also verify end-to-end sync RSM Decimal Div `1 / 3` -> `0.3333` in Decimal(18, 4) column
    let _ = ctrl_a.dispatch(
      "loop_ratio",
      @runtime.InteractionContext::new(
        payload=Map([("ledger_id", @driver.SqlValue::Text(lid))]),
      ),
      options=opts,
    )

    let final_rec = ctrl_a
      .find_one(
        "PgLoopLedger",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
      )
      .unwrap()
    assert_eq(
      final_rec.get("bonus"),
      Some(@driver.SqlValue::Int(30L)),
      msg="compute_patch_name self-loop with fence_property must have zero Lost Update",
    )
    assert_eq(
      final_rec.get("ratio"),
      Some(@driver.SqlValue::Decimal(pg_conc_dec("0.3333"))),
      msg="sync RSM Decimal Div 1 / 3 targeting Decimal(18, 4) must produce 0.3333",
    )
    println(
      "[v2_pg_concurrency][6/7 RSM self-loop fence_property] SubDecimal & compute_patch_name zero Lost Update + 1/3=0.3333 ok",
    )
  })
}

///|
/// Scenario 7: `Global` and `Relation`-host `Any` / `Every` / `Average` dual-counter
/// dictionary locking under PostgreSQL `READ COMMITTED` dual-connection concurrency.
/// Verifies zero counter drift when 2 independent connections concurrently delete the last
/// 2 `true` records, race delete-last-true vs insert-new-true, and concurrently insert/delete
/// numeric records for `Average`.
async test "v2 PG READ COMMITTED dual-connection concurrency [7/7]: Global & Relation-host Every/Any/Average dual-counter lock zero drift" {
  @driver.with_isolated_pg_db("v2_pg_conc_global_rel_agg", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let item = @core.Entity::new("PgAggItem", properties=[
      @core.Property::boolean("active"),
      @core.Property::float("score"),
      @core.Property::decimal("amount", precision=18, scale=2),
    ])
    let team = @core.Entity::new("PgAggTeam", properties=[
      @core.Property::string("name"),
    ])
    let agg_member = @core.Entity::new("PgAggMember", properties=[
      @core.Property::string("name"),
    ])
    let team_member = @core.Relation::new(
      name=Some("PgAggTeamMember"),
      source="PgAggTeam",
      source_property="members",
      target="PgAggMember",
      target_property="teams",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::boolean(
          "rel_any_active",
          default_value=Some(
            @core.DefaultValueSpec::literal(Json::boolean(false)),
          ),
        ),
        @core.Property::boolean(
          "rel_every_active_ne",
          default_value=Some(
            @core.DefaultValueSpec::literal(Json::boolean(false)),
          ),
        ),
        @core.Property::float(
          "rel_avg_score",
          default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
        ),
      ],
    )

    let active_pred = @core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    )

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_conc_global_rel_agg_mod",
        entities=[item, team, agg_member],
        relations=[team_member],
        dictionaries=[
          @core.RealDictionary::new(
            "g_any_active",
            @core.ScalarType::Boolean,
            computation=Some(
              @core.ComputationSpec::Any(
                @core.AnySpec::new(
                  record_name="PgAggItem",
                  match_exp=Some(active_pred),
                ),
              ),
            ),
          ),
          @core.RealDictionary::new(
            "g_every_active_vac",
            @core.ScalarType::Boolean,
            computation=Some(
              @core.ComputationSpec::Every(
                @core.EverySpec::new(
                  record_name="PgAggItem",
                  match_exp=Some(active_pred),
                  not_empty=false,
                ),
              ),
            ),
          ),
          @core.RealDictionary::new(
            "g_every_active_ne",
            @core.ScalarType::Boolean,
            computation=Some(
              @core.ComputationSpec::Every(
                @core.EverySpec::new(
                  record_name="PgAggItem",
                  match_exp=Some(active_pred),
                  not_empty=true,
                ),
              ),
            ),
          ),
          @core.RealDictionary::new(
            "g_avg_score",
            @core.ScalarType::Float,
            computation=Some(
              @core.ComputationSpec::Average(
                @core.AverageSpec::new(
                  record_name="PgAggItem",
                  value_field="score",
                ),
              ),
            ),
          ),
          @core.RealDictionary::new(
            "g_avg_amount",
            @core.ScalarType::Decimal(precision=18, scale=2),
            computation=Some(
              @core.ComputationSpec::Average(
                @core.AverageSpec::new(
                  record_name="PgAggItem",
                  value_field="amount",
                ),
              ),
            ),
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rel_any_active_bind"),
            target=@core.BindingTarget::Property(
              record="PgAggTeamMember",
              property="rel_any_active",
            ),
            spec=@core.ComputationSpec::Any(
              @core.AnySpec::new(
                record_name="PgAggItem",
                match_exp=Some(active_pred),
              ),
            ),
          ),
          @core.ComputationBinding::new(
            id=Some("rel_every_active_ne_bind"),
            target=@core.BindingTarget::Property(
              record="PgAggTeamMember",
              property="rel_every_active_ne",
            ),
            spec=@core.ComputationSpec::Every(
              @core.EverySpec::new(
                record_name="PgAggItem",
                match_exp=Some(active_pred),
                not_empty=true,
              ),
            ),
          ),
          @core.ComputationBinding::new(
            id=Some("rel_avg_score_bind"),
            target=@core.BindingTarget::Property(
              record="PgAggTeamMember",
              property="rel_avg_score",
            ),
            spec=@core.ComputationSpec::Average(
              @core.AverageSpec::new(
                record_name="PgAggItem",
                value_field="score",
              ),
            ),
          ),
        ],
      ),
    ])

    let wire_ctrl = fn(drv : &@driver.DatabaseDriver) -> @runtime.Controller {
      let reg = @runtime.ComputationRegistry::new()
      @computations.register_builtin_computations(reg, schema)
      @runtime.Controller::new(schema, drv, registry=reg)
    }

    let ctrl_a = wire_ctrl(drv_a)
    let ctrl_b = wire_ctrl(drv_b)
    ctrl_a.setup()
    let _ = ctrl_b.initialize_scheduler_only()

    // Create Relation host row (`PgAggTeamMember`)
    let t1 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact("PgAggTeam", Map([("name", @driver.SqlValue::Text("Core"))]))
    let m1 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgAggMember",
        Map([("name", @driver.SqlValue::Text("Alice"))]),
      )
    let rel_row = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_relation("PgAggTeamMember", t1.id().unwrap(), m1.id().unwrap())
    let rel_id = rel_row.id().unwrap()

    // Part A: Repeat 6 rounds of seeding 2 `active=true` items and concurrently deleting
    // both on 2 independent PG connections under READ COMMITTED.
    for round = 0; round < 6; round = round + 1 {
      let i1 = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgAggItem",
          Map([
            ("active", @driver.SqlValue::Bool(true)),
            ("score", @driver.SqlValue::Float(10.0)),
            ("amount", @driver.SqlValue::Decimal(pg_conc_dec("10.00"))),
          ]),
        )
      let i2 = ctrl_b
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgAggItem",
          Map([
            ("active", @driver.SqlValue::Bool(true)),
            ("score", @driver.SqlValue::Float(20.0)),
            ("amount", @driver.SqlValue::Decimal(pg_conc_dec("20.00"))),
          ]),
        )
      let id1 = i1.id().unwrap()
      let id2 = i2.id().unwrap()

      assert_eq(
        ctrl_a.get_global_value("g_any_active"),
        Some(@driver.SqlValue::Bool(true)),
      )
      assert_eq(
        ctrl_a.get_global_value("g_avg_score"),
        Some(@driver.SqlValue::Float(15.0)),
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = ctrl_a
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "PgAggItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id1)),
            )
        })
        group.spawn_bg(async fn() {
          let _ = ctrl_b
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "PgAggItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id2)),
            )
        })
      })

      assert_eq(
        ctrl_a.get_global_value("g_any_active"),
        Some(@driver.SqlValue::Bool(false)),
        msg="round " + round.to_string() + ": Global Any must converge to false",
      )
      assert_eq(
        ctrl_a.get_global_value("g_every_active_ne"),
        Some(@driver.SqlValue::Bool(false)),
        msg="round " +
          round.to_string() +
          ": Global Every(not_empty=true) must converge to false",
      )
      assert_eq(
        ctrl_a.get_global_value("g_every_active_vac"),
        Some(@driver.SqlValue::Bool(true)),
        msg="round " +
          round.to_string() +
          ": Global Every(not_empty=false) must converge to true",
      )
      assert_eq(
        ctrl_a.get_global_value("g_avg_score"),
        Some(@driver.SqlValue::Float(0.0)),
        msg="round " +
          round.to_string() +
          ": Global Float Average must converge to 0.0",
      )
      assert_eq(
        ctrl_a.get_global_value("g_avg_amount"),
        Some(@driver.SqlValue::Decimal(pg_conc_dec("0.00"))),
        msg="round " +
          round.to_string() +
          ": Global Decimal Average must converge to 0.00",
      )
      let rel_after = ctrl_a
        .storage(@kernel.Cap::mint())
        .find_relation_by_id(drv_a, "PgAggTeamMember", rel_id)
        .unwrap()
      assert_eq(
        rel_after.get("rel_any_active"),
        Some(@driver.SqlValue::Bool(false)),
        msg="round " +
          round.to_string() +
          ": Relation-host Any must converge to false",
      )
      assert_eq(
        rel_after.get("rel_every_active_ne"),
        Some(@driver.SqlValue::Bool(false)),
        msg="round " +
          round.to_string() +
          ": Relation-host Every must converge to false",
      )
      assert_eq(
        rel_after.get("rel_avg_score"),
        Some(@driver.SqlValue::Float(0.0)),
        msg="round " +
          round.to_string() +
          ": Relation-host Average must converge to 0.0",
      )
    }

    // Part B: Concurrent delete-last-true vs insert-new-true race (4 rounds)
    // Proves post-lock refresh prevents stale `last_value == true` from skipping write!
    for round = 0; round < 4; round = round + 1 {
      let seed = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgAggItem",
          Map([
            ("active", @driver.SqlValue::Bool(true)),
            ("score", @driver.SqlValue::Float(100.0)),
            ("amount", @driver.SqlValue::Decimal(pg_conc_dec("100.00"))),
          ]),
        )
      let seed_id = seed.id().unwrap()
      let new_id_ref : Ref[String] = { val: "", }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = ctrl_a
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "PgAggItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_id)),
            )
        })
        group.spawn_bg(async fn() {
          let created = ctrl_b
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "PgAggItem",
              Map([
                ("active", @driver.SqlValue::Bool(true)),
                ("score", @driver.SqlValue::Float(40.0)),
                ("amount", @driver.SqlValue::Decimal(pg_conc_dec("40.00"))),
              ]),
            )
          new_id_ref.val = created.id().unwrap()
        })
      })

      assert_eq(
        ctrl_a.get_global_value("g_any_active"),
        Some(@driver.SqlValue::Bool(true)),
        msg="delete-vs-insert round " +
          round.to_string() +
          ": Global Any must remain true",
      )
      assert_eq(
        ctrl_a.get_global_value("g_avg_score"),
        Some(@driver.SqlValue::Float(40.0)),
        msg="delete-vs-insert round " +
          round.to_string() +
          ": Global Average must be 40.0",
      )
      assert_eq(
        ctrl_a.get_global_value("g_avg_amount"),
        Some(@driver.SqlValue::Decimal(pg_conc_dec("40.00"))),
      )
      let rel_mid = ctrl_a
        .storage(@kernel.Cap::mint())
        .find_relation_by_id(drv_a, "PgAggTeamMember", rel_id)
        .unwrap()
      assert_eq(
        rel_mid.get("rel_any_active"),
        Some(@driver.SqlValue::Bool(true)),
      )
      assert_eq(
        rel_mid.get("rel_avg_score"),
        Some(@driver.SqlValue::Float(40.0)),
      )

      // Cleanup before next round
      let _ = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "PgAggItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(new_id_ref.val)),
        )
    }

    // Part C: Concurrent multi-record insert/delete batch for Average precision
    let pre1 = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgAggItem",
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("score", @driver.SqlValue::Float(5.0)),
          ("amount", @driver.SqlValue::Decimal(pg_conc_dec("5.00"))),
        ]),
      )
    let pre2 = ctrl_b
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PgAggItem",
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("score", @driver.SqlValue::Float(15.0)),
          ("amount", @driver.SqlValue::Decimal(pg_conc_dec("15.00"))),
        ]),
      )
    let pre1_id = pre1.id().unwrap()
    let pre2_id = pre2.id().unwrap()

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        for v in [10.0, 20.0, 30.0, 40.0] {
          let dec_s = v.to_int64().to_string() + ".00"
          let _ = ctrl_a
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "PgAggItem",
              Map([
                ("active", @driver.SqlValue::Bool(true)),
                ("score", @driver.SqlValue::Float(v)),
                ("amount", @driver.SqlValue::Decimal(pg_conc_dec(dec_s))),
              ]),
            )
        }
      })
      group.spawn_bg(async fn() {
        let _ = ctrl_b
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "PgAggItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre1_id)),
          )
        let _ = ctrl_b
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "PgAggItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre2_id)),
          )
        for v in [50.0, 60.0] {
          let dec_s = v.to_int64().to_string() + ".00"
          let _ = ctrl_b
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "PgAggItem",
              Map([
                ("active", @driver.SqlValue::Bool(true)),
                ("score", @driver.SqlValue::Float(v)),
                ("amount", @driver.SqlValue::Decimal(pg_conc_dec(dec_s))),
              ]),
            )
        }
      })
    })

    // Remaining items: 10, 20, 30, 40, 50, 60 -> sum = 210, count = 6, avg = 35.0
    assert_eq(
      ctrl_a.get_global_value("g_avg_score"),
      Some(@driver.SqlValue::Float(35.0)),
    )
    assert_eq(
      ctrl_a.get_global_value("g_avg_amount"),
      Some(@driver.SqlValue::Decimal(pg_conc_dec("35.00"))),
    )
    assert_eq(
      ctrl_a.get_global_value("g_every_active_ne"),
      Some(@driver.SqlValue::Bool(true)),
    )
    let rel_final = ctrl_a
      .storage(@kernel.Cap::mint())
      .find_relation_by_id(drv_a, "PgAggTeamMember", rel_id)
      .unwrap()
    assert_eq(
      rel_final.get("rel_avg_score"),
      Some(@driver.SqlValue::Float(35.0)),
    )
    assert_eq(
      rel_final.get("rel_any_active"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      rel_final.get("rel_every_active_ne"),
      Some(@driver.SqlValue::Bool(true)),
    )
    println(
      "[v2_pg_concurrency][7/7 Global & Relation Every/Any/Average] dual-counter PG row lock zero drift ok",
    )
  })
}
