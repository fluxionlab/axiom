///|
fn build_pg_identity_race_schema() -> @core.Schema raise @core.SchemaError {
  let namespace_entity = @core.Entity::new("Namespace", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "token_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Token",
            property_name=Some("tokens"),
          ),
        ),
      ),
    ),
  ])
  let token_entity = @core.Entity::new(
    "Token",
    identity=Some(@core.EntityIdentity::new("by_ns_token", ["ns", "token"])),
    properties=[
      @core.Property::string("ns"),
      @core.Property::string("token"),
      @core.Property::string("holder"),
    ],
  )
  let token_ns_rel = @core.Relation::new(
    name=Some("Token_namespace_tokens_Namespace"),
    source="Token",
    source_property="namespace",
    target="Namespace",
    target_property="tokens",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let total_tokens = @core.RealDictionary::new(
    "total_tokens",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Token")),
    ),
  )
  let create_namespace = @core.Interaction::new(
    name="CreateNamespace",
    action=@core.Action::new("create_namespace"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "name",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let register_token = @core.Interaction::new(
    name="RegisterToken",
    action=@core.Action::new("register_token"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "ns",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "holder",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "namespace_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  @core.Schema::new(
    entities=[namespace_entity, token_entity],
    relations=[token_ns_rel],
    dictionaries=[total_tokens],
    interactions=[create_namespace, register_token],
  )
}

///|
fn configure_identity_controller(
  controller : @runtime.Controller,
) -> Unit raise {
  @computations.register_builtin_computations_on_controller(controller)
  controller.register_action("CreateNamespace", async fn(write_ctx, ictx) {
    let name = ictx.payload.get("name").unwrap()
    let _ = write_ctx.create_fact("Namespace", Map([("name", name)]))
  })
  controller.register_action("RegisterToken", async fn(write_ctx, ictx) {
    let ns = ictx.payload.get("ns").unwrap()
    let token = ictx.payload.get("token").unwrap()
    let holder = ictx.payload.get("holder").unwrap()
    let namespace_id = ictx.payload.get("namespace_id").unwrap()
    let _ = write_ctx.create_fact(
      "Token",
      Map([
        ("ns", ns),
        ("token", token),
        ("holder", holder),
        ("namespace", namespace_id),
      ]),
    )
    // Hold the winner's uncommitted index lock briefly so the racing connection
    // deterministically enters real PostgreSQL lock wait before winner commits.
    @async.sleep(15)
  })
}

///|
fn token_create_events(
  result : @runtime.DispatchResult,
) -> Array[@storage.RecordMutationEvent] {
  let out : Array[@storage.RecordMutationEvent] = []
  for ev in result.mutations {
    if ev.record_name == "Token" && ev.kind == @core.MutationEventKind::Create {
      out.push(ev)
    }
  }
  out
}

///|
async test "[Q02-C2-S4] real PostgreSQL two-connection concurrent Entity.identity race (single-controller pool + dual-controller replicas, >=5 rounds) converges with downstream Count == 1" {
  let schema = build_pg_identity_race_schema()
  let race_rounds = 6

  // -------------------------------------------------------------------------
  // Topology A: Single Controller over a concurrent PostgreSQL connection pool
  // -------------------------------------------------------------------------
  let _ : Unit = @driver.with_isolated_pg_db("c2_s4_pool", max_connections=8, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let ctrl = @runtime.Controller::new(schema, db)
    configure_identity_controller(ctrl)
    ctrl.setup()

    assert_eq(
      ctrl.get_global_value("total_tokens"),
      Some(@driver.SqlValue::Int(0L)),
    )

    for round = 0; round < race_rounds; round = round + 1 {
      let ns_name = "pool_ns_" + round.to_string()
      let tok_key = "tok_same_" + round.to_string()
      let ns_res = ctrl.dispatch(
        "CreateNamespace",
        @runtime.InteractionContext::new(
          payload=Map([("name", @driver.SqlValue::Text(ns_name))]),
        ),
      )
      let mut ns_id = ""
      for ev in ns_res.mutations {
        if ev.record_name == "Namespace" &&
          ev.kind == @core.MutationEventKind::Create {
          ns_id = ev.record_id
        }
      }
      assert_true(ns_id.length() > 0)

      let mut res_a_opt : @runtime.DispatchResult? = None
      let mut res_b_opt : @runtime.DispatchResult? = None
      @async.with_task_group(async fn(group) {
        let ta = group.spawn(async fn() {
          ctrl.dispatch(
            "RegisterToken",
            @runtime.InteractionContext::new(
              payload=Map([
                ("ns", @driver.SqlValue::Text(ns_name)),
                ("token", @driver.SqlValue::Text(tok_key)),
                ("holder", @driver.SqlValue::Text("pool_holder_a")),
                ("namespace_id", @driver.SqlValue::Text(ns_id)),
              ]),
            ),
          )
        })
        let tb = group.spawn(async fn() {
          ctrl.dispatch(
            "RegisterToken",
            @runtime.InteractionContext::new(
              payload=Map([
                ("ns", @driver.SqlValue::Text(ns_name)),
                ("token", @driver.SqlValue::Text(tok_key)),
                ("holder", @driver.SqlValue::Text("pool_holder_b")),
                ("namespace_id", @driver.SqlValue::Text(ns_id)),
              ]),
            ),
          )
        })
        res_a_opt = Some(ta.wait())
        res_b_opt = Some(tb.wait())
      })
      let res_a = res_a_opt.unwrap()
      let res_b = res_b_opt.unwrap()

      // Exactly one winner emits a Token Create event; loser emits zero Token Create events
      let creates_a = token_create_events(res_a)
      let creates_b = token_create_events(res_b)
      assert_eq(creates_a.length() + creates_b.length(), 1)
      let winner_ev = if creates_a.length() == 1 {
        creates_a[0]
      } else {
        creates_b[0]
      }

      // Exactly 1 Token row persisted for this natural key, matching winner's id & holder
      let matching_tokens = ctrl.find_records(
        "Token",
        match_exp=@storage.MatchExp::And(
          @storage.MatchExp::Eq("ns", @driver.SqlValue::Text(ns_name)),
          @storage.MatchExp::Eq("token", @driver.SqlValue::Text(tok_key)),
        ),
      )
      assert_eq(matching_tokens.length(), 1)
      assert_eq(matching_tokens[0].id(), Some(winner_ev.record_id))
      assert_eq(
        matching_tokens[0].get("holder"),
        winner_ev.record.unwrap().get("holder"),
      )

      // Downstream property Count on Namespace is strictly 1 (no double-count)
      let ns_rec = ctrl
        .find_one(
          "Namespace",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ns_id)),
        )
        .unwrap()
      assert_eq(ns_rec.get("token_count"), Some(@driver.SqlValue::Int(1L)))

      // Downstream global Count advances by strictly 1 per round
      assert_eq(
        ctrl.get_global_value("total_tokens"),
        Some(@driver.SqlValue::Int((round + 1).to_int64())),
      )
    }

    // Both winner and loser interaction events must have committed (1 CreateNamespace + 2 RegisterToken per round)
    assert_eq(
      ctrl.find_records(@core.interaction_event_entity_name).length(),
      race_rounds * 3,
    )
    assert_eq(ctrl.find_records("Token").length(), race_rounds)
  })

  // -------------------------------------------------------------------------
  // Topology B: Two independent Controller replicas over separate PG drivers
  // -------------------------------------------------------------------------
  let _ : Unit = @driver.with_isolated_pg_db(
    "c2_s4_replicas",
    max_connections=4,
    async fn(pg_admin) {
      let drv_a = @driver.PostgresDriver::open(
        pg_admin.url(),
        max_connections=4,
      )
      errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
        @driver.DatabaseDriver::close(drv_a) catch {
          _ => ()
        }
      })
      let drv_b = @driver.PostgresDriver::open(
        pg_admin.url(),
        max_connections=4,
      )
      errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
        @driver.DatabaseDriver::close(drv_b) catch {
          _ => ()
        }
      })

      let db_a : &@driver.DatabaseDriver = drv_a
      let db_b : &@driver.DatabaseDriver = drv_b
      let ctrl_a = @runtime.Controller::new(schema, db_a)
      let ctrl_b = @runtime.Controller::new(schema, db_b)
      configure_identity_controller(ctrl_a)
      configure_identity_controller(ctrl_b)

      // Both replicas initialize idempotently against the same PostgreSQL database
      ctrl_a.setup()
      ctrl_b.setup()

      for round = 0; round < race_rounds; round = round + 1 {
        let ns_name = "rep_ns_" + round.to_string()
        let tok_key = "rep_tok_" + round.to_string()
        let ns_res = ctrl_a.dispatch(
          "CreateNamespace",
          @runtime.InteractionContext::new(
            payload=Map([("name", @driver.SqlValue::Text(ns_name))]),
          ),
        )
        let mut ns_id = ""
        for ev in ns_res.mutations {
          if ev.record_name == "Namespace" &&
            ev.kind == @core.MutationEventKind::Create {
            ns_id = ev.record_id
          }
        }
        assert_true(ns_id.length() > 0)

        let mut res_a_opt : @runtime.DispatchResult? = None
        let mut res_b_opt : @runtime.DispatchResult? = None
        @async.with_task_group(async fn(group) {
          let ta = group.spawn(async fn() {
            ctrl_a.dispatch(
              "RegisterToken",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("ns", @driver.SqlValue::Text(ns_name)),
                  ("token", @driver.SqlValue::Text(tok_key)),
                  ("holder", @driver.SqlValue::Text("replica_a")),
                  ("namespace_id", @driver.SqlValue::Text(ns_id)),
                ]),
              ),
            )
          })
          let tb = group.spawn(async fn() {
            ctrl_b.dispatch(
              "RegisterToken",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("ns", @driver.SqlValue::Text(ns_name)),
                  ("token", @driver.SqlValue::Text(tok_key)),
                  ("holder", @driver.SqlValue::Text("replica_b")),
                  ("namespace_id", @driver.SqlValue::Text(ns_id)),
                ]),
              ),
            )
          })
          res_a_opt = Some(ta.wait())
          res_b_opt = Some(tb.wait())
        })
        let res_a = res_a_opt.unwrap()
        let res_b = res_b_opt.unwrap()

        // Zero errors across both replicas; exactly 1 winner Create event
        let creates_a = token_create_events(res_a)
        let creates_b = token_create_events(res_b)
        assert_eq(creates_a.length() + creates_b.length(), 1)
        let winner_ev = if creates_a.length() == 1 {
          creates_a[0]
        } else {
          creates_b[0]
        }

        // Both replicas observe the exact same converged single row
        let rows_a = ctrl_a.find_records(
          "Token",
          match_exp=@storage.MatchExp::And(
            @storage.MatchExp::Eq("ns", @driver.SqlValue::Text(ns_name)),
            @storage.MatchExp::Eq("token", @driver.SqlValue::Text(tok_key)),
          ),
        )
        let rows_b = ctrl_b.find_records(
          "Token",
          match_exp=@storage.MatchExp::And(
            @storage.MatchExp::Eq("ns", @driver.SqlValue::Text(ns_name)),
            @storage.MatchExp::Eq("token", @driver.SqlValue::Text(tok_key)),
          ),
        )
        assert_eq(rows_a.length(), 1)
        assert_eq(rows_b.length(), 1)
        assert_eq(rows_a[0].id(), Some(winner_ev.record_id))
        assert_eq(rows_b[0].id(), Some(winner_ev.record_id))
        assert_eq(rows_a[0].get("holder"), rows_b[0].get("holder"))

        // Downstream property Count == 1 on both replicas
        let ns_a = ctrl_a
          .find_one(
            "Namespace",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ns_id)),
          )
          .unwrap()
        let ns_b = ctrl_b
          .find_one(
            "Namespace",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ns_id)),
          )
          .unwrap()
        assert_eq(ns_a.get("token_count"), Some(@driver.SqlValue::Int(1L)))
        assert_eq(ns_b.get("token_count"), Some(@driver.SqlValue::Int(1L)))

        // Downstream global Count == round + 1 on both replicas
        let expected_global = Some(
          @driver.SqlValue::Int((round + 1).to_int64()),
        )
        assert_eq(ctrl_a.get_global_value("total_tokens"), expected_global)
        assert_eq(ctrl_b.get_global_value("total_tokens"), expected_global)
      }

      // Both replicas observe all committed interaction events (1 CreateNamespace + 2 RegisterToken per round)
      assert_eq(
        ctrl_a.find_records(@core.interaction_event_entity_name).length(),
        race_rounds * 3,
      )
      assert_eq(
        ctrl_b.find_records(@core.interaction_event_entity_name).length(),
        race_rounds * 3,
      )

      @driver.DatabaseDriver::close(drv_a)
      @driver.DatabaseDriver::close(drv_b)
    },
  )
}
