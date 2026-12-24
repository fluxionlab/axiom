///|
/// Runs the freshness-key invalidation & return-code contract suite against `driver`
/// (executed on both SQLite and real PostgreSQL):
/// - Freshness-key vs data-context invalidation decoupling:
///   * Property scope: `Sync` / `Resolved` (including equal-value output and already-`success` tasks)
///     physically deletes unapplied rows for that host regardless of custom `freshnessKey`,
///     without touching another host's pending task sharing the SAME custom `freshnessKey`;
///     terminal (`applied`/`skipped`) rows survive sync invalidation.
///   * Global, Entity, and Relation scopes: `Sync` / `Resolved` (including equal-value output and
///     `NoOp`) physically deletes all unapplied (`pending`/`success`) rows across all custom
///     `freshnessKey` partitions in that computation's task table, preserving terminal rows.
///   * External worker blind-write (`staleBlindWrite`) on physically deleted tasks hits 0 rows
///     and never resurrects them; `handle_async_return` returns `Skipped(MissingTask)`.
/// - Table-global `freshnessKey` max-ID freshness & complete return codes:
///   * Cross-record shared `freshnessKey` latest check across ALL surviving rows (including
///     `pending`, `applied`, `skipped`, and orphaned rows).
///   * Non-latest tasks (both `success` and `pending`) are marked `skipped` and return `StaleTask`.
///   * Latest `pending` task stays `pending` and returns `TaskNotSuccess`.
///   * Terminal (`applied` / `skipped`) tasks short-circuit idempotently with `AlreadyHandled`.
///   * Non-existent task IDs return `MissingTask`.
///   * Explicit `invalidate_unapplied_tasks` (`PropertyHost` vs `All`) honors context boundaries.
async fn run_c1_s4_freshness_and_invalidation_decoupling(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let doc_entity = @core.Entity::new("Doc", properties=[
    @core.Property::int("input", nullable=false),
    @core.Property::string("mode", nullable=false),
    @core.Property::string("fk", nullable=true),
    @core.Property::string(
      "output",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "doc_async_prop",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: Some(@core.AsyncConfig::new()),
        }),
      ),
    ),
  ])
  let trigger_entity = @core.Entity::new("BatchTrigger", properties=[
    @core.Property::int("seq", nullable=false),
    @core.Property::string("scope", nullable=false),
    @core.Property::string("mode", nullable=false),
    @core.Property::string("payload", nullable=false),
    @core.Property::string("fk", nullable=true),
  ])
  let derived_entity = @core.Entity::new(
    "DerivedSnap",
    properties=[@core.Property::string("val", nullable=false)],
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "snap_async_entity",
        data_deps: [
          @core.DataDepSpec::new(
            "batchtrigger",
            RecordDep(
              record_name="BatchTrigger",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: Some(@core.AsyncConfig::new()),
      }),
    ),
  )
  let node_a = @core.Entity::new("NodeA", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let node_b = @core.Entity::new("NodeB", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let derived_rel = @core.Relation::new(
    name=Some("DerivedEdge"),
    source="NodeA",
    target="NodeB",
    source_property="edges",
    target_property="rev_edges",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tag", nullable=true)],
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "edge_async_rel",
        data_deps: [
          @core.DataDepSpec::new(
            "batchtrigger",
            RecordDep(
              record_name="BatchTrigger",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: Some(@core.AsyncConfig::new()),
      }),
    ),
  )
  let global_dict = @core.RealDictionary::new(
    "g_summary",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "global_async_summary",
        data_deps: [
          @core.DataDepSpec::new(
            "batchtrigger",
            RecordDep(
              record_name="BatchTrigger",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: Some(@core.AsyncConfig::new()),
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[doc_entity, trigger_entity, derived_entity, node_a, node_b],
    relations=[derived_rel],
    dictionaries=[global_dict],
  )
  let controller = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()

  // 1. Property-scope async computation with dynamic mode & optional custom freshnessKey
  let prop_return_calls : Ref[Int32] = Ref(0)
  let prop_def = @async_computations.AsyncComputationDef::new(
    "prop:Doc.output",
    @runtime.ComputationTarget::Property(entity="Doc", property="output"),
    data_dep_sources=["Doc", "Doc.input", "Doc.mode", "Doc.fk"],
    watched_properties=Map([("Doc", ["input", "mode", "fk"])]),
    compute=async fn(ctx, host_id) {
      let rid = host_id.unwrap()
      let rec = ctx.find_one(
        "Doc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      match rec {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let input = match row.get("input") {
            Some(@driver.SqlValue::Int(i)) => i
            _ => 0L
          }
          let mode = match row.get("mode") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "skip"
          }
          let fk_opt : String? = match row.get("fk") {
            Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
            _ => None
          }
          match mode {
            "sync" =>
              @async_computations.AsyncComputeOutcome::SyncValue(
                @driver.SqlValue::Text("sync:" + input.to_string()),
              )
            "resolved" => {
              let args_obj : Map[String, Json] = Map([])
              args_obj.set("via", Json::string("resolved"))
              match fk_opt {
                Some(k) => args_obj.set("freshnessKey", Json::string(k))
                None => ()
              }
              @async_computations.AsyncComputeOutcome::Resolved(
                result=Json::string("res:" + input.to_string()),
                args=Json::object(args_obj),
              )
            }
            "resolved_eq_sync" =>
              // Produces the exact same stored string as "sync:<input>" to verify
              // equal-value Resolved output still physically invalidates unapplied tasks.
              @async_computations.AsyncComputeOutcome::Resolved(
                result=Json::string("sync:" + input.to_string()),
                args=Json::object(Map([("raw", Json::boolean(true))])),
              )
            "async" => {
              let args_obj : Map[String, Json] = Map([])
              args_obj.set("input", Json::number(input.to_double()))
              match fk_opt {
                Some(k) => args_obj.set("freshnessKey", Json::string(k))
                None => ()
              }
              @async_computations.AsyncComputeOutcome::Async(
                args=Json::object(args_obj),
                freshness_key=None,
              )
            }
            _ => @async_computations.AsyncComputeOutcome::Skip
          }
        }
      }
    },
    async_return=fn(_rctx, result, args) {
      prop_return_calls.val = prop_return_calls.val + 1
      let raw_mode = match args {
        Object(m) =>
          match m.get("raw") {
            Some(True) => true
            _ => false
          }
        _ => false
      }
      let res_str = match result {
        Some(String(s)) => s
        _ => "none"
      }
      let final_val = if raw_mode { res_str } else { "ret(" + res_str + ")" }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text(final_val),
      )
    },
  )

  let latest_trigger_for_scope = fn(
    triggers : Array[@storage.Record],
    expected_scope : String,
  ) -> @storage.Record? {
    let mut best : @storage.Record? = None
    let mut best_seq : Int64 = -1L
    for row in triggers {
      let s = match row.get("seq") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => -1L
      }
      if s > best_seq {
        best_seq = s
        best = Some(row)
      }
    }
    match best {
      Some(row) if row.get("scope") ==
        Some(@driver.SqlValue::Text(expected_scope)) => Some(row)
      _ => None
    }
  }

  // 2. Global-scope async computation driven by BatchTrigger(scope="global")
  let global_def = @async_computations.AsyncComputationDef::new(
    "global:g_summary",
    @runtime.ComputationTarget::Global("g_summary"),
    data_dep_sources=["BatchTrigger"],
    compute=async fn(ctx, _host_id) {
      let triggers = ctx.find_records("BatchTrigger")
      let last = match latest_trigger_for_scope(triggers, "global") {
        Some(r) => r
        None => return @async_computations.AsyncComputeOutcome::Skip
      }
      let mode = match last.get("mode") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "skip"
      }
      let payload = match last.get("payload") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let fk_opt : String? = match last.get("fk") {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
        _ => None
      }
      match mode {
        "sync" =>
          @async_computations.AsyncComputeOutcome::SyncValue(
            @driver.SqlValue::Text(payload),
          )
        "resolved" =>
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string(payload),
            args=Json::object(Map([])),
          )
        "async" =>
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("payload", Json::string(payload))])),
            freshness_key=fk_opt,
          )
        _ => @async_computations.AsyncComputeOutcome::Skip
      }
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => ""
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text(s),
      )
    },
  )

  // 3. Entity-scope async computation driven by BatchTrigger(scope="entity")
  let entity_def = @async_computations.AsyncComputationDef::new(
    "entity:DerivedSnap",
    @runtime.ComputationTarget::Entity("DerivedSnap"),
    data_dep_sources=["BatchTrigger"],
    compute=async fn(ctx, _host_id) {
      let triggers = ctx.find_records("BatchTrigger")
      let last = match latest_trigger_for_scope(triggers, "entity") {
        Some(r) => r
        None => return @async_computations.AsyncComputeOutcome::Skip
      }
      let mode = match last.get("mode") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "skip"
      }
      let payload = match last.get("payload") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let fk_opt : String? = match last.get("fk") {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
        _ => None
      }
      match mode {
        "async" =>
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("val", Json::string(payload))])),
            freshness_key=fk_opt,
          )
        "resolved_noop" =>
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("noop"),
            args=Json::object(Map([("noop", Json::boolean(true))])),
          )
        "sync" => {
          let rec : Map[String, @driver.SqlValue] = Map([])
          rec.set("val", @driver.SqlValue::Text(payload))
          @async_computations.AsyncComputeOutcome::SyncEntityRecords([rec])
        }
        _ => @async_computations.AsyncComputeOutcome::Skip
      }
    },
    async_return=fn(_rctx, result, args) {
      let is_noop = match args {
        Object(m) =>
          match m.get("noop") {
            Some(True) => true
            _ => false
          }
        _ => false
      }
      if is_noop {
        return @async_computations.AsyncReturnApplyResult::NoOp
      }
      let s = match result {
        Some(String(v)) => v
        _ => "empty"
      }
      let rec : Map[String, @driver.SqlValue] = Map([])
      rec.set("val", @driver.SqlValue::Text(s))
      @async_computations.AsyncReturnApplyResult::EntityRecords([rec])
    },
  )

  // 4. Relation-scope async computation driven by BatchTrigger(scope="relation")
  let relation_def = @async_computations.AsyncComputationDef::new(
    "relation:DerivedEdge",
    @runtime.ComputationTarget::Relation("DerivedEdge"),
    data_dep_sources=["BatchTrigger"],
    compute=async fn(ctx, _host_id) {
      let triggers = ctx.find_records("BatchTrigger")
      let last = match latest_trigger_for_scope(triggers, "relation") {
        Some(r) => r
        None => return @async_computations.AsyncComputeOutcome::Skip
      }
      let mode = match last.get("mode") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "skip"
      }
      let payload = match last.get("payload") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let fk_opt : String? = match last.get("fk") {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
        _ => None
      }
      match mode {
        "async" =>
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("tag", Json::string(payload))])),
            freshness_key=fk_opt,
          )
        "sync_empty" =>
          @async_computations.AsyncComputeOutcome::SyncRelationLinks([])
        _ => @async_computations.AsyncComputeOutcome::Skip
      }
    },
    async_return=fn(_rctx, _result, _args) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )

  engine.register(prop_def)
  engine.register(global_def)
  engine.register(entity_def)
  engine.register(relation_def)
  engine.attach(controller)
  controller.setup()

  // =========================================================================
  // Part A: Property-scope context invalidation vs custom freshnessKey
  // =========================================================================
  let h1_init : Map[String, @driver.SqlValue] = Map([])
  h1_init.set("input", @driver.SqlValue::Int(10L))
  h1_init.set("mode", @driver.SqlValue::Text("sync"))
  let h1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", h1_init)
  let h1_id = h1.id().unwrap()
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("sync:10")),
  )

  // Schedule h1 task T1 under custom freshnessKey "shared-X"
  let h1_async : Map[String, @driver.SqlValue] = Map([])
  h1_async.set("input", @driver.SqlValue::Int(20L))
  h1_async.set("mode", @driver.SqlValue::Text("async"))
  h1_async.set("fk", @driver.SqlValue::Text("shared-X"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_async,
    )

  // Create h2 sharing the EXACT SAME custom freshnessKey "shared-X"
  let h2_init : Map[String, @driver.SqlValue] = Map([])
  h2_init.set("input", @driver.SqlValue::Int(30L))
  h2_init.set("mode", @driver.SqlValue::Text("async"))
  h2_init.set("fk", @driver.SqlValue::Text("shared-X"))
  let h2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", h2_init)
  let h2_id = h2.id().unwrap()

  let tasks_ab = engine.list_tasks(driver, "prop:Doc.output")
  assert_eq(tasks_ab.length(), 2)
  let t1_id = tasks_ab[0].id
  let t2_id = tasks_ab[1].id
  assert_eq(tasks_ab[0].freshness_key, "shared-X")
  assert_eq(tasks_ab[0].host_record_id, Some(h1_id))
  assert_eq(tasks_ab[1].freshness_key, "shared-X")
  assert_eq(tasks_ab[1].host_record_id, Some(h2_id))

  // Update h1 back to mode="sync", input=10 -> produces "sync:10", EQUAL to stored h1.output!
  // Must STILL physically delete T1 (by host context, NOT default freshnessKey) and MUST NOT
  // delete T2 (different host context even though T2 shares freshnessKey "shared-X").
  let h1_eq_sync : Map[String, @driver.SqlValue] = Map([])
  h1_eq_sync.set("input", @driver.SqlValue::Int(10L))
  h1_eq_sync.set("mode", @driver.SqlValue::Text("sync"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_eq_sync,
    )
  assert_eq(engine.find_task(driver, "prop:Doc.output", t1_id), None)
  let t2_after_h1_sync = engine
    .find_task(driver, "prop:Doc.output", t2_id)
    .unwrap()
  assert_eq(
    t2_after_h1_sync.status,
    @async_computations.AsyncTaskStatus::Pending,
  )
  assert_eq(t2_after_h1_sync.host_record_id, Some(h2_id))

  // staleBlindWrite on physically deleted T1 hits 0 rows & never resurrects
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t1_id,
      Json::string("late-20"),
    ),
    0L,
  )
  assert_eq(engine.find_task(driver, "prop:Doc.output", t1_id), None)
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )
  assert_eq(
    @async_computations.AsyncReturnSkipReason::MissingTask.to_reason_string(),
    "missing-task",
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("sync:10")),
  )

  // T2 on h2 still completes and applies cleanly
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t2_id,
      Json::string("ok-30"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t2_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("ret(ok-30)")),
  )

  // Resolved equal-value output also physically deletes an ALREADY-SUCCESS task under custom key
  let h1_async2 : Map[String, @driver.SqlValue] = Map([])
  h1_async2.set("input", @driver.SqlValue::Int(40L))
  h1_async2.set("mode", @driver.SqlValue::Text("async"))
  h1_async2.set("fk", @driver.SqlValue::Text("custom-res-fk"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_async2,
    )
  let tasks_after_t3 = engine.list_tasks(driver, "prop:Doc.output")
  let t3_id = tasks_after_t3[tasks_after_t3.length() - 1].id
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t3_id,
      Json::string("worker-40"),
    ),
    1L,
  )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t3_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Success,
  )

  let h1_eq_res : Map[String, @driver.SqlValue] = Map([])
  h1_eq_res.set("input", @driver.SqlValue::Int(10L))
  h1_eq_res.set("mode", @driver.SqlValue::Text("resolved_eq_sync"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_eq_res,
    )
  assert_eq(engine.find_task(driver, "prop:Doc.output", t3_id), None)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t3_id,
      Json::string("resurrect-40"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t3_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // Terminal row T2 (Applied on h2) MUST survive a subsequent sync output on h2
  let h2_sync : Map[String, @driver.SqlValue] = Map([])
  h2_sync.set("input", @driver.SqlValue::Int(99L))
  h2_sync.set("mode", @driver.SqlValue::Text("sync"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)),
      h2_sync,
    )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t2_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Applied,
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("sync:99")),
  )

  // =========================================================================
  // Part B: Table-global freshnessKey max-ID across records, terminal & orphan
  // =========================================================================
  // B1: Cross-record shared partition: T4 (success, lower id) vs T5 (pending, higher id)
  let h1_p1 : Map[String, @driver.SqlValue] = Map([])
  h1_p1.set("input", @driver.SqlValue::Int(101L))
  h1_p1.set("mode", @driver.SqlValue::Text("async"))
  h1_p1.set("fk", @driver.SqlValue::Text("pool-1"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_p1,
    )
  let t4_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t4_id,
      Json::string("from-T4"),
    ),
    1L,
  )

  let h2_p1 : Map[String, @driver.SqlValue] = Map([])
  h2_p1.set("input", @driver.SqlValue::Int(102L))
  h2_p1.set("mode", @driver.SqlValue::Text("async"))
  h2_p1.set("fk", @driver.SqlValue::Text("pool-1"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)),
      h2_p1,
    )
  let t5_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  assert_true(t5_id > t4_id)

  let calls_before_stale = prop_return_calls.val
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t4_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    @async_computations.AsyncReturnSkipReason::StaleTask.to_reason_string(),
    "stale-task",
  )
  assert_eq(prop_return_calls.val, calls_before_stale)
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t4_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  // Re-delivering terminal Skipped returns AlreadyHandled
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t4_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )
  assert_eq(
    @async_computations.AsyncReturnSkipReason::AlreadyHandled.to_reason_string(),
    "already-handled",
  )

  // Latest task T5 while still Pending -> TaskNotSuccess (status remains Pending)
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t5_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::TaskNotSuccess,
    ),
  )
  assert_eq(
    @async_computations.AsyncReturnSkipReason::TaskNotSuccess.to_reason_string(),
    "task-not-success",
  )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t5_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Pending,
  )
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t5_id,
      Json::string("from-T5"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t5_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("ret(from-T5)")),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t5_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )

  // B2: Non-latest PENDING task blocked by higher-ID APPLIED row -> StaleTask (not TaskNotSuccess!)
  let h1_p2 : Map[String, @driver.SqlValue] = Map([])
  h1_p2.set("input", @driver.SqlValue::Int(201L))
  h1_p2.set("mode", @driver.SqlValue::Text("async"))
  h1_p2.set("fk", @driver.SqlValue::Text("pool-2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_p2,
    )
  let t6_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id

  let h2_p2 : Map[String, @driver.SqlValue] = Map([])
  h2_p2.set("input", @driver.SqlValue::Int(202L))
  h2_p2.set("mode", @driver.SqlValue::Text("async"))
  h2_p2.set("fk", @driver.SqlValue::Text("pool-2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)),
      h2_p2,
    )
  let t7_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Doc.output",
    t7_id,
    Json::string("from-T7"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t7_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  // T6 is still Pending, but T7 (Applied) has higher ID in pool-2 -> StaleTask + marked Skipped
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t6_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t6_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )

  // B3: Surviving higher-ID ORPHANED/SKIPPED row still participates in table-global max-ID freshness
  let h1_p3 : Map[String, @driver.SqlValue] = Map([])
  h1_p3.set("input", @driver.SqlValue::Int(301L))
  h1_p3.set("mode", @driver.SqlValue::Text("async"))
  h1_p3.set("fk", @driver.SqlValue::Text("pool-3"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_p3,
    )
  let t8_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Doc.output",
    t8_id,
    Json::string("from-T8"),
  )

  let h3_init : Map[String, @driver.SqlValue] = Map([])
  h3_init.set("input", @driver.SqlValue::Int(302L))
  h3_init.set("mode", @driver.SqlValue::Text("async"))
  h3_init.set("fk", @driver.SqlValue::Text("pool-3"))
  let h3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", h3_init)
  let h3_id = h3.id().unwrap()
  let t9_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  assert_true(t9_id > t8_id)

  // Delete h3 -> T9 becomes detached orphan; deliver T9 -> OrphanedRecord (status=Skipped)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h3_id)),
    )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t9_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t9_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  // Deliver T8 (host h1 still alive, status Success) -> StaleTask because T9 survives with higher ID!
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t8_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    engine.find_task(driver, "prop:Doc.output", t8_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("sync:10")),
  )

  // Missing task ID -> MissingTask
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", 999999L),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // =========================================================================
  // Part C: Global, Entity, Relation whole-table invalidation vs custom keys
  // =========================================================================
  let trigger_seq : Ref[Int64] = Ref(0L)
  let mk_trigger = fn(
    scope : String,
    mode : String,
    payload : String,
    fk : String?,
  ) -> Map[String, @driver.SqlValue] {
    trigger_seq.val = trigger_seq.val + 1L
    let m : Map[String, @driver.SqlValue] = Map([])
    m.set("seq", @driver.SqlValue::Int(trigger_seq.val))
    m.set("scope", @driver.SqlValue::Text(scope))
    m.set("mode", @driver.SqlValue::Text(mode))
    m.set("payload", @driver.SqlValue::Text(payload))
    match fk {
      Some(k) => m.set("fk", @driver.SqlValue::Text(k))
      None => ()
    }
    m
  }

  // Global: seed terminal applied row GT0, then steady sync value, then 2 custom-key unapplied rows
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-init", Some("gk-0")),
    )
  let gt0_id = engine.list_tasks(driver, "global:g_summary")[0].id
  let _ = engine.complete_task_as_worker(
    driver,
    "global:g_summary",
    gt0_id,
    Json::string("g-steady"),
  )
  assert_eq(
    engine.handle_async_return(controller, "global:g_summary", gt0_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller.get_global_value("g_summary"),
    Some(@driver.SqlValue::Text("g-steady")),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-a", Some("gk-alpha")),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-b", Some("gk-beta")),
    )
  let g_tasks = engine.list_tasks(driver, "global:g_summary")
  assert_eq(g_tasks.length(), 3)
  let gt1_id = g_tasks[1].id
  let gt2_id = g_tasks[2].id
  let _ = engine.complete_task_as_worker(
    driver,
    "global:g_summary",
    gt2_id,
    Json::string("late-gb"),
  )

  // Equal-value Sync ("g-steady") must physically delete BOTH gt1 (pending, gk-alpha)
  // AND gt2 (success, gk-beta), while preserving terminal gt0 (applied)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BatchTrigger", mk_trigger("global", "sync", "g-steady", None))
  assert_eq(engine.find_task(driver, "global:g_summary", gt1_id), None)
  assert_eq(engine.find_task(driver, "global:g_summary", gt2_id), None)
  assert_eq(
    engine.find_task(driver, "global:g_summary", gt0_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Applied,
  )
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "global:g_summary",
      gt1_id,
      Json::string("resurrect"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "global:g_summary", gt1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // Equal-value Resolved ("g-steady") also deletes custom-key unapplied global task
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-c", Some("gk-gamma")),
    )
  let gt3_id = engine.list_tasks(driver, "global:g_summary")[1].id
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "resolved", "g-steady", None),
    )
  assert_eq(engine.find_task(driver, "global:g_summary", gt3_id), None)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "global:g_summary",
      gt3_id,
      Json::string("resurrect-c"),
    ),
    0L,
  )

  // Entity: 2 unapplied tasks under custom keys invalidated by Resolved(NoOp)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("entity", "async", "e-1", Some("ek-1")),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("entity", "async", "e-2", Some("ek-2")),
    )
  let e_tasks = engine.list_tasks(driver, "entity:DerivedSnap")
  assert_eq(e_tasks.length(), 2)
  let et1_id = e_tasks[0].id
  let et2_id = e_tasks[1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "entity:DerivedSnap",
    et2_id,
    Json::string("e-done"),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("entity", "resolved_noop", "", None),
    )
  assert_eq(engine.list_tasks(driver, "entity:DerivedSnap").length(), 0)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "entity:DerivedSnap",
      et1_id,
      Json::string("late-e1"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "entity:DerivedSnap", et2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // Relation: 2 unapplied tasks under custom keys invalidated by empty SyncRelationLinks([])
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("relation", "async", "r-1", Some("rk-1")),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("relation", "async", "r-2", Some("rk-2")),
    )
  let r_tasks = engine.list_tasks(driver, "relation:DerivedEdge")
  assert_eq(r_tasks.length(), 2)
  let rt1_id = r_tasks[0].id
  let rt2_id = r_tasks[1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "relation:DerivedEdge",
    rt2_id,
    Json::string("r-done"),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BatchTrigger", mk_trigger("relation", "sync_empty", "", None))
  assert_eq(engine.list_tasks(driver, "relation:DerivedEdge").length(), 0)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "relation:DerivedEdge",
      rt1_id,
      Json::string("late-r1"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "relation:DerivedEdge", rt2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // Global StaleTask & TaskNotSuccess verification
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-s1", Some("gk-stale-pool")),
    )
  let gs1_id = engine.list_tasks(driver, "global:g_summary")[engine
    .list_tasks(driver, "global:g_summary")
    .length() -
    1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "global:g_summary",
    gs1_id,
    Json::string("old-global"),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BatchTrigger",
      mk_trigger("global", "async", "g-s2", Some("gk-stale-pool")),
    )
  let gs2_id = engine.list_tasks(driver, "global:g_summary")[engine
    .list_tasks(driver, "global:g_summary")
    .length() -
    1].id
  assert_eq(
    engine.handle_async_return(controller, "global:g_summary", gs1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    engine.handle_async_return(controller, "global:g_summary", gs2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::TaskNotSuccess,
    ),
  )

  // Displaced-task + Sync two-mechanism convergence:
  // h1 creates T_disp1 (fk-d1), then T_disp2 (fk-d2) displaces T_disp1, then Sync deletes T_disp2;
  // T_disp2 -> MissingTask (staleBlindWrite 0 rows), T_disp1 -> OrphanedRecord (never overwrites sync).
  let h1_d1 : Map[String, @driver.SqlValue] = Map([])
  h1_d1.set("input", @driver.SqlValue::Int(501L))
  h1_d1.set("mode", @driver.SqlValue::Text("async"))
  h1_d1.set("fk", @driver.SqlValue::Text("fk-disp-1"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_d1,
    )
  let t_disp1_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  let h1_d2 : Map[String, @driver.SqlValue] = Map([])
  h1_d2.set("input", @driver.SqlValue::Int(502L))
  h1_d2.set("mode", @driver.SqlValue::Text("async"))
  h1_d2.set("fk", @driver.SqlValue::Text("fk-disp-2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_d2,
    )
  let t_disp2_id = engine.list_tasks(driver, "prop:Doc.output")[engine
    .list_tasks(driver, "prop:Doc.output")
    .length() -
    1].id
  let h1_sync_win : Map[String, @driver.SqlValue] = Map([])
  h1_sync_win.set("input", @driver.SqlValue::Int(503L))
  h1_sync_win.set("mode", @driver.SqlValue::Text("sync"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_sync_win,
    )
  // T_disp2 (linked) physically deleted; T_disp1 (displaced) stays detached & neutralized by orphan guard
  assert_eq(engine.find_task(driver, "prop:Doc.output", t_disp2_id), None)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t_disp2_id,
      Json::string("late-d2"),
    ),
    0L,
  )
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Doc.output",
      t_disp1_id,
      Json::string("late-d1"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Doc.output", t_disp1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(
    controller
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("sync:503")),
  )

  // Explicit `invalidate_unapplied_tasks` API respects PropertyHost vs All
  let h1_exp : Map[String, @driver.SqlValue] = Map([])
  h1_exp.set("input", @driver.SqlValue::Int(401L))
  h1_exp.set("mode", @driver.SqlValue::Text("async"))
  h1_exp.set("fk", @driver.SqlValue::Text("exp-shared"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
      h1_exp,
    )
  let h2_exp : Map[String, @driver.SqlValue] = Map([])
  h2_exp.set("input", @driver.SqlValue::Int(402L))
  h2_exp.set("mode", @driver.SqlValue::Text("async"))
  h2_exp.set("fk", @driver.SqlValue::Text("exp-shared"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)),
      h2_exp,
    )
  let removed_h1 = engine.invalidate_unapplied_tasks(
    controller,
    "prop:Doc.output",
    @async_computations.AsyncInvalidationScope::PropertyHost(h1_id),
  )
  assert_eq(removed_h1, 1L)
  let removed_all = engine.invalidate_unapplied_tasks(
    controller,
    "prop:Doc.output",
    @async_computations.AsyncInvalidationScope::All,
  )
  assert_eq(removed_all, 1L)
}

///|
async test "freshness-key vs data-context invalidation decoupling, equal-value sync/resolved invalidation, staleBlindWrite no-op, and full return codes on SQLite and PG" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c1_s4_freshness_and_invalidation_decoupling(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("q06_c1_s4", async fn(pg) {
    run_c1_s4_freshness_and_invalidation_decoupling(pg)
  })
}

///|
/// Runs the orphaned-record parking & host-delete detachment contract suite against `driver`
/// (executed on both SQLite and real PostgreSQL):
/// - 1:1 host link displacement on BOTH entity property and relation property scopes:
///   scheduling a newer async task detaches the older task (`host_record_id = NULL`),
///   and orphan guard intercepts displaced tasks BEFORE freshness check and `async_return`.
/// - Full write-path host-delete detachment:
///   1. `controller.dispatch` (action calls `delete_fact`);
///   2. `controller.delete_fact`;
///   3. `controller.delete_relation` and endpoint entity cascade delete;
///   4. `controller.maintain_entity_retention` (TTL expiry);
///   5. `controller.run_in_business_transaction`:
///      - inner `SAVEPOINT` rollback (triggered by `after_dispatch` failure AFTER `propagate`
///        already detached the task inside the savepoint) MUST restore `host_record_id`;
///      - outer BT commit MUST persist detachment;
///      - outer BT abort MUST rollback detachment.
/// - Orphaned-record delivery protocol:
///   `orphaned-record` (marks `skipped`, zero `async_return` calls) -> `already-handled` ->
///   a worker that completes the task again is given 0 rows -> still `already-handled`.
/// - `OrphanTaskPolicy::DeleteOnHostDelete` boundary:
///   unapplied (`pending`/`success`) tasks are physically deleted on host delete while
///   terminal (`applied`) tasks are detached (`host_record_id = NULL`) and preserved.
async fn run_c1_s5_orphan_parking_and_displacement(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1000L)

  let job_entity = @core.Entity::new(
    "Job",
    properties=[
      @core.Property::int("seq", nullable=false),
      @core.Property::int("ts", nullable=false),
      @core.Property::string("fk", nullable=true),
      @core.Property::string(
        "output",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "job_park_async",
            data_deps: [],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            config: None,
            async_config: Some(
              @core.AsyncConfig::new(
                orphan_policy=@core.OrphanTaskPolicy::ParkOrphanedRecord,
              ),
            ),
          }),
        ),
      ),
      @core.Property::string(
        "ephemeral_out",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "job_delete_async",
            data_deps: [],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            config: None,
            async_config: Some(
              @core.AsyncConfig::new(
                orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
              ),
            ),
          }),
        ),
      ),
    ],
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(timestamp_property="ts", max_age_ms=500L),
      ),
    ),
  )

  let member_user = @core.Entity::new("MemberUser", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let team_entity = @core.Entity::new("Team", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let membership_rel = @core.Relation::new(
    name=Some("Membership"),
    source="MemberUser",
    target="Team",
    source_property="teams",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role", nullable=false),
      @core.Property::string(
        "badge",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "membership_badge_async",
            data_deps: [],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            config: None,
            async_config: Some(@core.AsyncConfig::new()),
          }),
        ),
      ),
    ],
  )

  let del_interaction = @core.Interaction::new(
    name="delete_job",
    action=@core.Action::new("delete_job"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "job_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )
  let del_fail_interaction = @core.Interaction::new(
    name="delete_job_then_fail_after_dispatch",
    action=@core.Action::new("delete_job_then_fail_after_dispatch"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "job_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )

  let schema = @core.Schema::new(
    entities=[job_entity, member_user, team_entity],
    relations=[membership_rel],
    interactions=[del_interaction, del_fail_interaction],
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)

  controller.register_action("delete_job", async fn(wctx, ictx) {
    let jid = match ictx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.delete_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
    )
  })
  controller.register_action("delete_job_then_fail_after_dispatch", async fn(
    wctx,
    ictx,
  ) {
    let jid = match ictx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.delete_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
    )
  })
  controller.register_after_dispatch("delete_job_then_fail_after_dispatch", _actx => {
    // Runs strictly AFTER Scheduler::propagate_with_async_hooks has detached the task inside
    // the BT SAVEPOINT, proving SAVEPOINT rollback atomically restores `host_record_id`.
    raise @runtime.RuntimeError::ActionFailed(
      interaction="delete_job_then_fail_after_dispatch",
      message="intentional post-propagate failure to verify savepoint rollback",
    )
  })

  let engine = @async_computations.AsyncComputationEngine::new()
  let job_return_calls : Ref[Int32] = Ref(0)
  let job_park_def = @async_computations.AsyncComputationDef::new(
    "prop:Job.output",
    @runtime.ComputationTarget::Property(entity="Job", property="output"),
    data_dep_sources=["Job", "Job.seq", "Job.fk"],
    watched_properties=Map([("Job", ["seq", "fk"])]),
    config=@core.AsyncConfig::new(
      orphan_policy=@core.OrphanTaskPolicy::ParkOrphanedRecord,
    ),
    compute=async fn(ctx, host_id) {
      let rid = host_id.unwrap()
      match
        ctx.find_one(
          "Job",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        ) {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let seq = match row.get("seq") {
            Some(@driver.SqlValue::Int(i)) => i
            _ => 0L
          }
          let fk_opt : String? = match row.get("fk") {
            Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
            _ => None
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("seq", Json::number(seq.to_double()))])),
            freshness_key=fk_opt,
          )
        }
      }
    },
    async_return=fn(_rctx, result, _args) {
      job_return_calls.val = job_return_calls.val + 1
      let s = match result {
        Some(String(v)) => v
        _ => "none"
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("out:" + s),
      )
    },
  )

  let job_delpol_def = @async_computations.AsyncComputationDef::new(
    "prop:Job.ephemeral_out",
    @runtime.ComputationTarget::Property(entity="Job", property="ephemeral_out"),
    data_dep_sources=["Job", "Job.seq"],
    watched_properties=Map([("Job", ["seq"])]),
    config=@core.AsyncConfig::new(
      orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
    ),
    compute=async fn(ctx, host_id) {
      let rid = host_id.unwrap()
      match
        ctx.find_one(
          "Job",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        ) {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let seq = match row.get("seq") {
            Some(@driver.SqlValue::Int(i)) => i
            _ => 0L
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("seq", Json::number(seq.to_double()))])),
            freshness_key=None,
          )
        }
      }
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => "none"
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("eph:" + s),
      )
    },
  )

  let rel_return_calls : Ref[Int32] = Ref(0)
  let rel_prop_def = @async_computations.AsyncComputationDef::new(
    "prop:Membership.badge",
    @runtime.ComputationTarget::Property(entity="Membership", property="badge"),
    data_dep_sources=["Membership", "Membership.role"],
    watched_properties=Map([("Membership", ["role"])]),
    compute=async fn(ctx, host_id) {
      let rid = host_id.unwrap()
      match ctx.find_relation_by_id("Membership", rid) {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let role = match row.get("role") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "member"
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([("role", Json::string(role))])),
            freshness_key=Some("badge-fk-" + role),
          )
        }
      }
    },
    async_return=fn(_rctx, result, _args) {
      rel_return_calls.val = rel_return_calls.val + 1
      let s = match result {
        Some(String(v)) => v
        _ => "none"
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("BADGE:" + s),
      )
    },
  )

  engine.register(job_park_def)
  engine.register(job_delpol_def)
  engine.register(rel_prop_def)
  engine.attach(controller)
  controller.setup()

  let latest_task_id = async fn(comp_id : String) -> Int64 {
    let tasks = engine.list_tasks(driver, comp_id)
    tasks[tasks.length() - 1].id
  }

  let mk_job = fn(
    seq : Int64,
    ts : Int64,
    fk : String?,
  ) -> Map[String, @driver.SqlValue] {
    let m : Map[String, @driver.SqlValue] = Map([])
    m.set("seq", @driver.SqlValue::Int(seq))
    m.set("ts", @driver.SqlValue::Int(ts))
    match fk {
      Some(k) => m.set("fk", @driver.SqlValue::Text(k))
      None => ()
    }
    m
  }

  // =========================================================================
  // Part A: 1:1 Host link displacement (Entity property) & orphan priority
  // =========================================================================
  let j1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(1L, 1000L, Some("fk-k1")))
  let j1_id = j1.id().unwrap()
  let t1_id = latest_task_id("prop:Job.output")
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t1_id).unwrap().host_record_id,
    Some(j1_id),
  )

  // Updating j1 schedules T2 under a DIFFERENT freshnessKey "fk-k2", displacing T1's host link
  let j1_upd : Map[String, @driver.SqlValue] = Map([])
  j1_upd.set("seq", @driver.SqlValue::Int(2L))
  j1_upd.set("fk", @driver.SqlValue::Text("fk-k2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      j1_upd,
    )
  let t2_id = latest_task_id("prop:Job.output")
  assert_true(t2_id > t1_id)
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t1_id).unwrap().host_record_id,
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t2_id).unwrap().host_record_id,
    Some(j1_id),
  )

  // Even though T1 is the ONLY/LATEST task in partition "fk-k1", orphan guard intercepts it
  // BEFORE freshness check and async_return!
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Job.output",
      t1_id,
      Json::string("old-1"),
    ),
    1L,
  )
  let calls_before = job_return_calls.val
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(
    @async_computations.AsyncReturnSkipReason::OrphanedRecord.to_reason_string(),
    "orphaned-record",
  )
  assert_eq(job_return_calls.val, calls_before)
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t1_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  // Re-delivery short-circuits with AlreadyHandled
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )
  // A worker that completes the parked orphan T1 again changes nothing: T1 stays skipped.
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Job.output",
      t1_id,
      Json::string("revived-1"),
    ),
    0L,
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t1_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )
  assert_eq(job_return_calls.val, calls_before)

  // Orphan guard priority over StaleTask: T2 displaced by T3 in SAME partition "fk-k2"
  let j1_upd2 : Map[String, @driver.SqlValue] = Map([])
  j1_upd2.set("seq", @driver.SqlValue::Int(3L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      j1_upd2,
    )
  let t3_id = latest_task_id("prop:Job.output")
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t2_id).unwrap().host_record_id,
    None,
  )
  // T2 is BOTH displaced (orphan) AND non-latest in "fk-k2" -> MUST return OrphanedRecord
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  // T3 is linked and latest -> completes and applies cleanly
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    t3_id,
    Json::string("v3"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t3_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one("Job", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)))
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("out:v3")),
  )

  // =========================================================================
  // Part B: Relation property 1:1 displacement + delete_relation + cascade delete
  // =========================================================================
  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MemberUser", Map([("name", @driver.SqlValue::Text("alice"))]))
  let u1_id = u1.id().unwrap()
  let u2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MemberUser", Map([("name", @driver.SqlValue::Text("bob"))]))
  let u2_id = u2.id().unwrap()
  let tm1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("title", @driver.SqlValue::Text("core"))]))
  let tm1_id = tm1.id().unwrap()

  let link1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      u1_id,
      tm1_id,
      properties=Map([("role", @driver.SqlValue::Text("dev"))]),
    )
  let link1_id = link1.id().unwrap()
  let mt1_id = latest_task_id("prop:Membership.badge")
  assert_eq(
    engine.find_task(driver, "prop:Membership.badge", mt1_id).unwrap().host_record_id,
    Some(link1_id),
  )

  // Update relation property -> schedules MT2 and displaces MT1
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "Membership",
      link1_id,
      Map([("role", @driver.SqlValue::Text("lead"))]),
    )
  let mt2_id = latest_task_id("prop:Membership.badge")
  assert_eq(
    engine.find_task(driver, "prop:Membership.badge", mt1_id).unwrap().host_record_id,
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:Membership.badge", mt2_id).unwrap().host_record_id,
    Some(link1_id),
  )
  let rel_calls_before = rel_return_calls.val
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Membership.badge",
    mt1_id,
    Json::string("dev-badge"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Membership.badge", mt1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(rel_return_calls.val, rel_calls_before)
  assert_eq(
    engine.handle_async_return(controller, "prop:Membership.badge", mt1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )

  // Delete relation via controller.delete_relation -> detaches MT2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("Membership", u1_id, tm1_id)
  assert_eq(
    engine.find_task(driver, "prop:Membership.badge", mt2_id).unwrap().host_record_id,
    None,
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Membership.badge",
    mt2_id,
    Json::string("lead-badge"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Membership.badge", mt2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(rel_return_calls.val, rel_calls_before)
  // A worker that completes the orphaned relation task again changes nothing.
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Membership.badge",
      mt2_id,
      Json::string("revived-lead-badge"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Membership.badge", mt2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )
  assert_eq(rel_return_calls.val, rel_calls_before)

  // Endpoint entity delete cascades Membership link deletion -> detaches MT3
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      u2_id,
      tm1_id,
      properties=Map([("role", @driver.SqlValue::Text("ops"))]),
    )
  let mt3_id = latest_task_id("prop:Membership.badge")
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "MemberUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
  assert_eq(
    engine.find_task(driver, "prop:Membership.badge", mt3_id).unwrap().host_record_id,
    None,
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Membership.badge",
    mt3_id,
    Json::string("ops-badge"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Membership.badge", mt3_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )

  // =========================================================================
  // Part C: All host deletion write paths
  // =========================================================================
  // Path 1: controller.dispatch (Interaction action -> delete_fact)
  let j_disp = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(10L, 1900L, None))
  let j_disp_id = j_disp.id().unwrap()
  let td_id = latest_task_id("prop:Job.output")
  let _ = controller.dispatch(
    "delete_job",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text(j_disp_id))]),
    ),
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", td_id).unwrap().host_record_id,
    None,
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    td_id,
    Json::string("disp-late"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", td_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", td_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )

  // Path 2: controller.delete_fact
  let j_fact = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(11L, 1900L, None))
  let j_fact_id = j_fact.id().unwrap()
  let tf_id = latest_task_id("prop:Job.output")
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_fact_id)),
    )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tf_id).unwrap().host_record_id,
    None,
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    tf_id,
    Json::string("fact-late"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", tf_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )

  // Path 3: controller.maintain_entity_retention (TTL expiry detaches expired, keeps fresh)
  let j_ret_old = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(12L, 1000L, None))
  let j_ret_old_id = j_ret_old.id().unwrap()
  let tr_old_id = latest_task_id("prop:Job.output")

  let j_ret_fresh = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(13L, 1800L, None))
  let j_ret_fresh_id = j_ret_fresh.id().unwrap()
  let tr_fresh_id = latest_task_id("prop:Job.output")

  clock.advance(1000L) // now_ms = 2000L, cutoff = 1500L -> j1 (1000L) & j_ret_old (1000L) expire
  let ret_report = controller.maintain_entity_retention()
  assert_true(ret_report.removed >= 2)
  assert_eq(
    controller.find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_ret_old_id)),
    ),
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tr_old_id).unwrap().host_record_id,
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tr_fresh_id).unwrap().host_record_id,
    Some(j_ret_fresh_id),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    tr_old_id,
    Json::string("expired-late"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", tr_old_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    tr_fresh_id,
    Json::string("fresh-ok"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", tr_fresh_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_ret_fresh_id)),
    )
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("out:fresh-ok")),
  )

  // Path 4: run_in_business_transaction — inner SAVEPOINT rollback restores host link,
  // while committed outer BT delete detaches host link
  let j_sp_keep = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(14L, 1950L, None))
  let j_sp_keep_id = j_sp_keep.id().unwrap()
  let tsp_keep_id = latest_task_id("prop:Job.output")

  let j_sp_del = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(15L, 1950L, None))
  let j_sp_del_id = j_sp_del.id().unwrap()
  let tsp_del_id = latest_task_id("prop:Job.output")

  let bt_res = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_savepoint_orphan_test",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      // Inner SAVEPOINT deletes j_sp_keep, runs propagate_with_async_hooks (detaching tsp_keep),
      // then fails in after_dispatch -> ROLLBACK TO SAVEPOINT must restore both host & task link!
      let r1 = bt.dispatch(
        "delete_job_then_fail_after_dispatch",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text(j_sp_keep_id))]),
        ),
      )
      assert_true(r1.error is Some(_))

      // Inner SAVEPOINT fails for j_sp_del, then a succeeding dispatch deletes j_sp_del
      let r2 = bt.dispatch(
        "delete_job_then_fail_after_dispatch",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text(j_sp_del_id))]),
        ),
      )
      assert_true(r2.error is Some(_))

      let r3 = bt.dispatch(
        "delete_job",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text(j_sp_del_id))]),
        ),
      )
      assert_true(r3.error is None)
      true
    },
  )
  assert_true(bt_res.value)

  // j_sp_keep survived SAVEPOINT rollback with its task STILL LINKED -> completes & applies!
  assert_true(
    controller.find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_sp_keep_id)),
    )
    is Some(_),
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tsp_keep_id).unwrap().host_record_id,
    Some(j_sp_keep_id),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    tsp_keep_id,
    Json::string("sp-survived"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", tsp_keep_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_sp_keep_id)),
    )
    .unwrap()
    .get("output"),
    Some(@driver.SqlValue::Text("out:sp-survived")),
  )

  // j_sp_del committed deletion -> tsp_del detached -> OrphanedRecord!
  assert_eq(
    controller.find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_sp_del_id)),
    ),
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tsp_del_id).unwrap().host_record_id,
    None,
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    tsp_del_id,
    Json::string("sp-deleted"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", tsp_del_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )

  // Outer BT abort rolls back the delete of a dispatch that ended well AND task detachment
  let j_bt_abort = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(16L, 1950L, None))
  let j_bt_abort_id = j_bt_abort.id().unwrap()
  let tbt_abort_id = latest_task_id("prop:Job.output")
  let mut bt_deleted = false
  let mut bt_aborted = false
  let _ = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_outer_abort_test"),
    async fn(bt) {
      let _ = bt.dispatch(
        "delete_job",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text(j_bt_abort_id))]),
        ),
      )
      bt_deleted = bt.find_one(
          "Job",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_bt_abort_id)),
        )
        is None
      raise @runtime.RuntimeError::ActionFailed(
        interaction="bt_outer_abort_test",
        message="abort outer BT after the delete",
      )
    },
  ) catch {
    _ => {
      bt_aborted = true
      { value: (), dispatch_results: [], entity_retention: None, }
    }
  }
  assert_true(bt_deleted)
  assert_true(bt_aborted)
  assert_eq(
    engine.find_task(driver, "prop:Job.output", tbt_abort_id).unwrap().host_record_id,
    Some(j_bt_abort_id),
  )

  // =========================================================================
  // Part D: OrphanTaskPolicy::DeleteOnHostDelete boundary
  // =========================================================================
  // j_del_app: ephemeral_out task is Applied (terminal) -> preserved & detached on delete
  let j_del_app = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(20L, 1950L, None))
  let j_del_app_id = j_del_app.id().unwrap()
  let e_app_id = latest_task_id("prop:Job.ephemeral_out")
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.ephemeral_out",
    e_app_id,
    Json::string("term"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.ephemeral_out", e_app_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // j_del_pend: ephemeral_out task is Pending -> physically deleted on host delete
  let j_del_pend = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(21L, 1950L, None))
  let j_del_pend_id = j_del_pend.id().unwrap()
  let e_pend_id = latest_task_id("prop:Job.ephemeral_out")

  // j_del_succ: ephemeral_out task is Success (unapplied) -> physically deleted on host delete
  let j_del_succ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(22L, 1950L, None))
  let j_del_succ_id = j_del_succ.id().unwrap()
  let e_succ_id = latest_task_id("prop:Job.ephemeral_out")
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.ephemeral_out",
    e_succ_id,
    Json::string("unapplied-succ"),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Job",
      @storage.MatchExp::In("id", [
        @driver.SqlValue::Text(j_del_app_id),
        @driver.SqlValue::Text(j_del_pend_id),
        @driver.SqlValue::Text(j_del_succ_id),
      ]),
    )

  // Applied row preserved with host_record_id = None
  let e_app_row = engine
    .find_task(driver, "prop:Job.ephemeral_out", e_app_id)
    .unwrap()
  assert_eq(e_app_row.status, @async_computations.AsyncTaskStatus::Applied)
  assert_eq(e_app_row.host_record_id, None)

  // Pending & Success rows physically deleted; worker blind-write hits 0 rows; return = MissingTask
  assert_eq(engine.find_task(driver, "prop:Job.ephemeral_out", e_pend_id), None)
  assert_eq(engine.find_task(driver, "prop:Job.ephemeral_out", e_succ_id), None)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "prop:Job.ephemeral_out",
      e_pend_id,
      Json::string("late-pend"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.ephemeral_out", e_succ_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // Defensive Step 4 check: even if host_record_id is still set on a task whose host row was
  // deleted directly at SQL level bypassing hooks, handle_async_return still catches it as
  // OrphanedRecord without calling async_return.
  let j_oob = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Job", mk_job(30L, 1950L, None))
  let j_oob_id = j_oob.id().unwrap()
  let t_oob_id = latest_task_id("prop:Job.output")
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:Job.output",
    t_oob_id,
    Json::string("oob-late"),
  )
  let d = driver.dialect()
  let oob_del_sql = "DELETE FROM " +
    d.quote_identifier("Job") +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let _ = driver.execute(oob_del_sql, [@driver.SqlValue::Text(j_oob_id)])
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t_oob_id).unwrap().host_record_id,
    Some(j_oob_id),
  )
  let calls_before_oob = job_return_calls.val
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t_oob_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )
  assert_eq(job_return_calls.val, calls_before_oob)
  assert_eq(
    engine.find_task(driver, "prop:Job.output", t_oob_id).unwrap().status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:Job.output", t_oob_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    ),
  )
}

///|
async test "orphaned-record parking, 1:1 host link displacement, full write-path host delete detachment (dispatch/delete_fact/delete_relation/retention/BT savepoint), and DeleteOnHostDelete boundary on SQLite and PG" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c1_s5_orphan_parking_and_displacement(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("q06_c1_s5", async fn(pg) {
    run_c1_s5_orphan_parking_and_displacement(pg)
  })
}
