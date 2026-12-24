///|
/// DataTrack & EventTrack contract test suite for
/// `Transform` (`DataTrack` & `EventTrack`) across Entity, Relation (`JoinTable` &
/// `InlineForeignKey`), and Property scopes, including chained aggregations,
/// `FilteredEntity` source, overlapping `event_deps` deduplication, atomic rollback,
/// and deterministic combinational reference model self-sweeps on SQLite & real PG.

///|
priv struct TfMulberry32 {
  mut state : UInt32
}

///|
fn TfMulberry32::new(seed : UInt32) -> TfMulberry32 {
  { state: seed, }
}

///|
fn TfMulberry32::next_u32(self : TfMulberry32) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn TfMulberry32::next_int(self : TfMulberry32, bound : Int32) -> Int32 {
  if bound <= 0 {
    0
  } else {
    (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
  }
}

///|
fn tf_sql_text(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn tf_sql_int(v : @driver.SqlValue?) -> Int64 {
  match v {
    Some(@driver.SqlValue::Int(i)) => i
    Some(@driver.SqlValue::Float(f)) => f.to_int64()
    _ => 0L
  }
}

///|
fn tf_sql_bool(v : @driver.SqlValue?) -> Bool {
  match v {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
async fn tf_reset_pg_schema(pg : &@driver.DatabaseDriver) -> Unit raise Error {
  let _ = pg.execute("DROP SCHEMA public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
/// Verifies DataTrack Transform end-to-end across:
/// - Pre-populated `initialize_all` + idempotent second `setup()`
/// - `Entity` target (0/1/multi rows, in-place ID-preserving updates, orphan cleanup,
///   derived property initialization on derived rows, chained `Count`/`Summation`)
/// - `FilteredEntity` -> `Transform` -> `Entity` -> `Count`/`Summation` cascade
/// - `Relation` target with `JoinTable` layout (multi-edge, property update in-place,
///   reordering, edge replacement, orphan cleanup, chained `Count`/`Summation`)
/// - `Relation` target with `InlineForeignKey` layout (`ManyToOne` & `OneToMany`,
///   switching target, clearing to empty `[]`, deleting source, chained `Count`)
/// - `Property` target (entity property with watched vs unrelated field Skip + dotted
///   relation `attribute_query` FullRecompute on related entity update)
/// - Transactional rollback atomicity (rolling back derived rows, links, and `__axiom_tf__` state)
/// - Fail-fast on missing callback and mismatched output variant
async fn verify_q04_c1_t1_data_track_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let author = @core.Entity::new("Author", properties=[
    @core.Property::string("name"),
  ])
  let bucket = @core.Entity::new("Bucket", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "assigned_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Order",
            property_name=Some("assigned_orders"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "owned_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Order",
            property_name=Some("owned_orders"),
          ),
        ),
      ),
    ),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("title"),
    @core.Property::int("amount"),
    @core.Property::int("copies"),
    @core.Property::boolean("active"),
    @core.Property::string("bucket_code", nullable=true),
    @core.Property::string("owner_code", nullable=true),
    @core.Property::string("tag_mode"),
    @core.Property::string("memo", nullable=true),
    @core.Property::string(
      "summary",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
            "title", "amount", "author.name",
          ]),
          callback_name: "order_summary_prop",
          async_config: None,
        }),
      ),
    ),
  ])
  let active_order = @core.Entity::filtered(
    "ActiveOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let badge_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[@core.StateNodeSpec::new("READY")],
      initial_state="READY",
      transfers=[],
    ),
  )
  let invoice_line = @core.Entity::new(
    "InvoiceLine",
    properties=[
      @core.Property::string("src_id"),
      @core.Property::string("label"),
      @core.Property::int("line_amount"),
      @core.Property::string("badge", nullable=true, computation=Some(badge_sm)),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="ActiveOrder", attribute_query=[
          "title", "amount", "copies",
        ]),
        callback_name: "active_order_to_invoices",
        async_config: None,
      }),
    ),
  )

  let rel_order_author = @core.Relation::new(
    name=Some("OrderAuthor"),
    source="Order",
    source_property="author",
    target="Author",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Derived JoinTable relation (ManyToMany with properties)
  let rel_order_auto_tag = @core.Relation::new(
    name=Some("OrderAutoTag"),
    source="Order",
    source_property="auto_tags",
    target="Tag",
    target_property="auto_orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
          "tag_mode", "amount",
        ]),
        callback_name: "order_to_auto_tags",
        async_config: None,
      }),
    ),
  )
  // Derived InlineForeignKey relation (ManyToOne: FK on Order)
  let rel_order_bucket = @core.Relation::new(
    name=Some("OrderBucket"),
    source="Order",
    source_property="assigned_bucket",
    target="Bucket",
    target_property="assigned_orders",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
          "bucket_code",
        ]),
        callback_name: "order_to_bucket",
        async_config: None,
      }),
    ),
  )
  // Derived InlineForeignKey relation (OneToMany: FK on target Order)
  let rel_bucket_owned = @core.Relation::new(
    name=Some("BucketOwnedOrder"),
    source="Bucket",
    source_property="owned_orders",
    target="Order",
    target_property="owner_bucket",
    cardinality=@core.Cardinality::OneToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
          "owner_code",
        ]),
        callback_name: "order_to_owner_bucket",
        async_config: None,
      }),
    ),
  )

  let invoice_count = @core.RealDictionary::new(
    "invoice_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="InvoiceLine"),
      ),
    ),
  )
  let invoice_sum = @core.RealDictionary::new(
    "invoice_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "InvoiceLine",
        property_name: None,
        value_field: "line_amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let auto_tag_count = @core.RealDictionary::new(
    "auto_tag_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="OrderAutoTag"),
      ),
    ),
  )
  let auto_tag_weight_sum = @core.RealDictionary::new(
    "auto_tag_weight_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "OrderAutoTag",
        property_name: None,
        value_field: "weight",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let bucket_link_count = @core.RealDictionary::new(
    "bucket_link_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="OrderBucket"),
      ),
    ),
  )

  let rollback_action = @core.Interaction::new(
    name="RollbackMutateOrder",
    action=@core.Action::new(
      "rollbackMutateOrder",
      kind=@core.ActionKind::Update,
    ),
  )

  let schema = @core.Schema::new(
    entities=[author, bucket, tag, order, active_order, invoice_line],
    relations=[
      rel_order_author, rel_order_auto_tag, rel_order_bucket, rel_bucket_owned,
    ],
    dictionaries=[
      invoice_count, invoice_sum, auto_tag_count, auto_tag_weight_sum, bucket_link_count,
    ],
    interactions=[rollback_action],
  )

  // Pre-seed base records BEFORE Controller::setup() to verify initialize_all full projection
  let pre_storage = @storage.ERStorage::new(schema, driver.dialect())
  pre_storage.setup(driver)
  let a1 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Author",
    Map([("name", @driver.SqlValue::Text("Ada"))]),
    [],
  )
  let a1_id = a1.id().unwrap()
  let b1 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Bucket",
    Map([("code", @driver.SqlValue::Text("US"))]),
    [],
  )
  let b1_id = b1.id().unwrap()
  let b2 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Bucket",
    Map([("code", @driver.SqlValue::Text("EU"))]),
    [],
  )
  let b2_id = b2.id().unwrap()
  let t1 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([("label", @driver.SqlValue::Text("vip"))]),
    [],
  )
  let t1_id = t1.id().unwrap()
  let t2 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([("label", @driver.SqlValue::Text("rush"))]),
    [],
  )
  let t2_id = t2.id().unwrap()
  let t3 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([("label", @driver.SqlValue::Text("bulk"))]),
    [],
  )
  let t3_id = t3.id().unwrap()

  let seed_order = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Order",
    Map([
      ("title", @driver.SqlValue::Text("SeedOrder")),
      ("amount", @driver.SqlValue::Int(100L)),
      ("copies", @driver.SqlValue::Int(2L)),
      ("active", @driver.SqlValue::Bool(true)),
      ("bucket_code", @driver.SqlValue::Text("US")),
      ("owner_code", @driver.SqlValue::Text("EU")),
      ("tag_mode", @driver.SqlValue::Text("ab")),
      ("memo", @driver.SqlValue::Text("init")),
      ("author", @driver.SqlValue::Text(a1_id)),
    ]),
    [],
  )
  let seed_order_id = seed_order.id().unwrap()

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("active_order_to_invoices", fn(_ctx, rec) {
    let copies = tf_sql_int(rec.get("copies"))
    let title = tf_sql_text(rec.get("title"))
    let amount = tf_sql_int(rec.get("amount"))
    let sid = rec.id().unwrap_or("")
    let out : Array[@computations.TransformRowOutput] = []
    for i = 0L; i < copies; i = i + 1L {
      out.push(
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(sid)),
            ("label", @driver.SqlValue::Text(title + "#" + i.to_string())),
            ("line_amount", @driver.SqlValue::Int(amount + i * 10L)),
          ]),
        ),
      )
    }
    out
  })
  cbs.register_transform_data("order_to_auto_tags", fn(_ctx, rec) {
    let oid = rec.id().unwrap_or("")
    let mode = tf_sql_text(rec.get("tag_mode"))
    let w = tf_sql_int(rec.get("amount")) / 10L
    if mode == "ab" {
      [
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t1_id,
          properties=Map([("weight", @driver.SqlValue::Int(w))]),
        ),
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t2_id,
          properties=Map([("weight", @driver.SqlValue::Int(w + 1L))]),
        ),
      ]
    } else if mode == "ba" {
      // Reordered endpoints with updated weights!
      [
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t2_id,
          properties=Map([("weight", @driver.SqlValue::Int(w + 5L))]),
        ),
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t1_id,
          properties=Map([("weight", @driver.SqlValue::Int(w + 2L))]),
        ),
      ]
    } else if mode == "bc" {
      [
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t2_id,
          properties=Map([("weight", @driver.SqlValue::Int(w))]),
        ),
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=t3_id,
          properties=Map([("weight", @driver.SqlValue::Int(w + 3L))]),
        ),
      ]
    } else {
      []
    }
  })
  cbs.register_transform_data("order_to_bucket", fn(_ctx, rec) {
    let oid = rec.id().unwrap_or("")
    let code = tf_sql_text(rec.get("bucket_code"))
    if code == "US" {
      [
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=b1_id,
        ),
      ]
    } else if code == "EU" {
      [
        @computations.TransformRowOutput::relation(
          source_id=oid,
          target_id=b2_id,
        ),
      ]
    } else {
      []
    }
  })
  cbs.register_transform_data("order_to_owner_bucket", fn(_ctx, rec) {
    let oid = rec.id().unwrap_or("")
    let code = tf_sql_text(rec.get("owner_code"))
    if code == "US" {
      [
        @computations.TransformRowOutput::relation(
          source_id=b1_id,
          target_id=oid,
        ),
      ]
    } else if code == "EU" {
      [
        @computations.TransformRowOutput::relation(
          source_id=b2_id,
          target_id=oid,
        ),
      ]
    } else {
      []
    }
  })
  cbs.register_transform_property("order_summary_prop", fn(_ctx, rec_opt) {
    match rec_opt {
      None => None
      Some(rec) => {
        let title = tf_sql_text(rec.get("title"))
        let amt = tf_sql_int(rec.get("amount"))
        let aname = match rec.get_related_one("author") {
          Some(ar) => tf_sql_text(ar.get("name"))
          None => "anon"
        }
        Some(
          @driver.SqlValue::Text(title + ":" + amt.to_string() + "@" + aname),
        )
      }
    }
  })

  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(cbs),
  )
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  ctrl.register_action("RollbackMutateOrder", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([
        ("copies", @driver.SqlValue::Int(4L)),
        ("tag_mode", @driver.SqlValue::Text("none")),
        ("bucket_code", @driver.SqlValue::Text("EU")),
      ]),
    )
  })
  ctrl.register_after_dispatch("RollbackMutateOrder", fn(_adctx) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="RollbackMutateOrder",
      message="intentional post-propagation rollback for Transform state verification",
    )
  })

  // 1. Setup initializes all DataTrack Transforms on pre-seeded record + chained aggregations
  ctrl.setup()
  let init_lines = ctrl.find_records("InvoiceLine")
  assert_eq(init_lines.length(), 2)
  for line in init_lines {
    assert_eq(line.get("badge"), Some(@driver.SqlValue::Text("READY")))
  }
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("invoice_sum"),
    Some(@driver.SqlValue::Int(210L)),
    "init invoice_sum",
  )
  assert_eq(
    ctrl.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("auto_tag_weight_sum"),
    Some(@driver.SqlValue::Int(21L)),
    "init auto_tag_weight_sum",
  )
  assert_eq(
    ctrl.get_global_value("bucket_link_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let b1_init = ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
  let b2_init = ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2_id)),
    )
    .unwrap()
  assert_eq(b1_init.get("assigned_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(b1_init.get("owned_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(b2_init.get("assigned_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(b2_init.get("owned_count"), Some(@driver.SqlValue::Int(1L)))
  let seed_post_setup = ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
    )
    .unwrap()
  assert_eq(
    seed_post_setup.get("summary"),
    Some(@driver.SqlValue::Text("SeedOrder:100@Ada")),
  )

  // 2. Idempotent second setup() produces zero duplicates
  ctrl.setup()
  assert_eq(ctrl.find_records("InvoiceLine").length(), 2)
  assert_eq(ctrl.find_relations("OrderAutoTag").length(), 2)
  assert_eq(ctrl.find_relations("OrderBucket").length(), 1)
  assert_eq(ctrl.find_relations("BucketOwnedOrder").length(), 1)

  // Capture initial derived row & link IDs to assert in-place ID preservation!
  let line0_id = init_lines[0].id().unwrap()
  let init_links = ctrl.find_relations("OrderAutoTag")
  let mut t1_link_id = ""
  let mut t2_link_id = ""
  for l in init_links {
    if tf_sql_text(l.get("target_id")) == t1_id {
      t1_link_id = l.id().unwrap()
    } else if tf_sql_text(l.get("target_id")) == t2_id {
      t2_link_id = l.id().unwrap()
    }
  }
  assert_true(t1_link_id.length() > 0 && t2_link_id.length() > 0)

  let inv_trace = tracer.get("entity:InvoiceLine").unwrap()
  let tag_trace = tracer.get("relation:OrderAutoTag").unwrap()
  let prop_trace = tracer.get("Order.summary").unwrap()

  // 3. Update unrelated field (`memo`): strictly Skip on all transforms!
  let inv_inc_before = inv_trace.incremental_count()
  let tag_inc_before = tag_trace.incremental_count()
  let prop_inc_before = prop_trace.incremental_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([("memo", @driver.SqlValue::Text("unrelated"))]),
    )
  assert_eq(inv_trace.incremental_count(), inv_inc_before)
  assert_eq(tag_trace.incremental_count(), tag_inc_before)
  assert_eq(prop_trace.incremental_count(), prop_inc_before)
  assert_true(inv_trace.skip_count() >= 1)
  assert_true(tag_trace.skip_count() >= 1)

  // 4. Update in-place: grow copies 2 -> 3, reorder JoinTable edges `ab` -> `ba` (preserving link IDs!),
  //    switch InlineFK ManyToOne US -> EU and OneToMany EU -> US
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([
        ("amount", @driver.SqlValue::Int(200L)),
        ("copies", @driver.SqlValue::Int(3L)),
        ("tag_mode", @driver.SqlValue::Text("ba")),
        ("bucket_code", @driver.SqlValue::Text("EU")),
        ("owner_code", @driver.SqlValue::Text("US")),
      ]),
    )
  assert_true(inv_trace.incremental_count() > inv_inc_before)
  let lines_grown = ctrl.find_records("InvoiceLine")
  assert_eq(lines_grown.length(), 3)
  // Index 0 row preserved its ID on in-place update!
  let line0_after = ctrl
    .find_one(
      "InvoiceLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(line0_id)),
    )
    .unwrap()
  assert_eq(line0_after.get("line_amount"), Some(@driver.SqlValue::Int(200L)))
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
  // 200 + 210 + 220 = 630
  assert_sql_val_eq(
    ctrl.get_global_value("invoice_sum"),
    Some(@driver.SqlValue::Int(630L)),
    "grown invoice_sum",
  )

  // Reordered JoinTable edges preserved their link IDs and updated weights in-place:
  // w = 200/10 = 20 => t2 weight=25, t1 weight=22 => sum = 47
  let links_reordered = ctrl.find_relations("OrderAutoTag")
  assert_eq(links_reordered.length(), 2)
  for l in links_reordered {
    if tf_sql_text(l.get("target_id")) == t1_id {
      assert_eq(l.id().unwrap(), t1_link_id)
      assert_eq(l.get("weight"), Some(@driver.SqlValue::Int(22L)))
    } else if tf_sql_text(l.get("target_id")) == t2_id {
      assert_eq(l.id().unwrap(), t2_link_id)
      assert_eq(l.get("weight"), Some(@driver.SqlValue::Int(25L)))
    }
  }
  assert_sql_val_eq(
    ctrl.get_global_value("auto_tag_weight_sum"),
    Some(@driver.SqlValue::Int(47L)),
    "reordered auto_tag_weight_sum",
  )

  // Switched InlineFK targets: US now has assigned=0, owned=1; EU has assigned=1, owned=0
  let b1_sw = ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
  let b2_sw = ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2_id)),
    )
    .unwrap()
  assert_eq(b1_sw.get("assigned_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(b1_sw.get("owned_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(b2_sw.get("assigned_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(b2_sw.get("owned_count"), Some(@driver.SqlValue::Int(0L)))

  // 5. Dotted relation attribute_query: updating Author.name triggers Order.summary FullRecompute!
  let prop_full_before = prop_trace.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Author",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      Map([("name", @driver.SqlValue::Text("Grace"))]),
    )
  assert_true(prop_trace.full_recompute_count() > prop_full_before)
  let seed_after_author = ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
    )
    .unwrap()
  assert_eq(
    seed_after_author.get("summary"),
    Some(@driver.SqlValue::Text("SeedOrder:200@Grace")),
  )

  // 6. Shrink array 3 -> 1, replace JoinTable edge ab/ba -> bc (t1 deleted, t2 kept, t3 added),
  //    clear InlineFK owner_code to Null
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([
        ("copies", @driver.SqlValue::Int(1L)),
        ("tag_mode", @driver.SqlValue::Text("bc")),
        ("owner_code", @driver.SqlValue::Null),
      ]),
    )
  assert_eq(ctrl.find_records("InvoiceLine").length(), 1)
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("invoice_sum"),
    Some(@driver.SqlValue::Int(200L)),
    "shrunk invoice_sum",
  )
  let links_bc = ctrl.find_relations("OrderAutoTag")
  assert_eq(links_bc.length(), 2)
  assert_sql_val_eq(
    ctrl.get_global_value("auto_tag_weight_sum"),
    Some(@driver.SqlValue::Int(43L)),
    "bc auto_tag_weight_sum",
  )
  assert_eq(ctrl.find_relations("BucketOwnedOrder").length(), 0)
  let b1_clr = ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
  assert_eq(b1_clr.get("owned_count"), Some(@driver.SqlValue::Int(0L)))

  // 7. FilteredEntity leave & re-enter: active=false deletes InvoiceLine, active=true recreates it!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(ctrl.find_records("InvoiceLine").length(), 0)
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("invoice_sum"),
    Some(@driver.SqlValue::Int(0L)),
    "zero invoice_sum",
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(ctrl.find_records("InvoiceLine").length(), 1)
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 8. Transactional rollback atomicity: after_dispatch abort rolls back derived rows,
  //    derived relations, aggregations, AND internal `__axiom_tf__` state!
  let tf_inv_state_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "entity:InvoiceLine",
      TransformSource(source_id=seed_order_id),
    ),
  )
  let tf_tag_state_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "relation:OrderAutoTag",
      TransformSource(source_id=seed_order_id),
    ),
  )
  let tf_bkt_state_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "relation:OrderBucket",
      TransformSource(source_id=seed_order_id),
    ),
  )
  let mut rolled_back = false
  try {
    let _ = ctrl.dispatch(
      "RollbackMutateOrder",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => rolled_back = true
    _ => ()
  }
  assert_true(rolled_back)
  assert_eq(ctrl.find_records("InvoiceLine").length(), 1)
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("bucket_link_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "entity:InvoiceLine",
        TransformSource(source_id=seed_order_id),
      ),
    ),
    tf_inv_state_before,
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "relation:OrderAutoTag",
        TransformSource(source_id=seed_order_id),
      ),
    ),
    tf_tag_state_before,
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "relation:OrderBucket",
        TransformSource(source_id=seed_order_id),
      ),
    ),
    tf_bkt_state_before,
  )

  // 9. Delete source record -> all derived rows & links cleaned, index cleared, chained aggs = 0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_order_id)),
    )
  assert_eq(ctrl.find_records("InvoiceLine").length(), 0)
  assert_eq(ctrl.find_relations("OrderAutoTag").length(), 0)
  assert_eq(ctrl.find_relations("OrderBucket").length(), 0)
  assert_eq(
    ctrl.get_global_value("invoice_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("invoice_sum"),
    Some(@driver.SqlValue::Int(0L)),
    "zero invoice_sum",
  )
  assert_eq(
    ctrl.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("bucket_link_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "entity:InvoiceLine",
        TransformSource(source_id=seed_order_id),
      ),
    ),
    Some(@driver.SqlValue::Null),
  )

  // 10. Fail-fast checks: missing callback and wrong TransformRowOutput variant
  let bad_schema = @core.Schema::new(entities=[
    @core.Entity::new("Src", properties=[@core.Property::string("v")]),
    @core.Entity::new(
      "Dst",
      properties=[@core.Property::string("v")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
            "v",
          ]),
          callback_name: "missing_tf_cb",
          async_config: None,
        }),
      ),
    ),
  ])
  let bad_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let bad_ctrl = @runtime.Controller::new(
    bad_schema,
    bad_db,
    registry=@computations.builtin_computation_registry(bad_schema),
  )
  let mut missing_cb_failed = false
  bad_ctrl.setup() catch {
    @runtime.RuntimeError::ComputationFailed(..) => missing_cb_failed = true
    _ => ()
  }
  assert_true(missing_cb_failed)

  let wrong_out_cbs = @computations.ComputationCallbacks::new()
  wrong_out_cbs.register_transform_data("missing_tf_cb", fn(_ctx, _rec) {
    [@computations.TransformRowOutput::relation(source_id="1", target_id="2")]
  })
  let wrong_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let wrong_ctrl = @runtime.Controller::new(
    bad_schema,
    wrong_db,
    registry=@computations.builtin_computation_registry(
      bad_schema,
      callbacks=Some(wrong_out_cbs),
    ),
  )
  wrong_ctrl.setup()
  let mut wrong_variant_failed = false
  try {
    let _ = wrong_ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Src", Map([("v", @driver.SqlValue::Text("x"))]))
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => wrong_variant_failed = true
    _ => ()
  }
  assert_true(wrong_variant_failed)
  bad_db.close()
  wrong_db.close()

  // 11. Adversarial coverage on same driver (SQLite & PG):
  //     (a) DataTrack Transform sourced from FilteredRelation over InlineForeignKey relation
  //     (b) DataTrack Transform mounted on a Relation-hosted Property
  let fr_user = @core.Entity::new("FrUser", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("vip"),
  ])
  let fr_team = @core.Entity::new("FrTeam", properties=[
    @core.Property::string("code"),
  ])
  let fr_rel_inline = @core.Relation::new(
    name=Some("FrUserTeam"),
    source="FrUser",
    source_property="team",
    target="FrTeam",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let fr_vip_rel = @core.Relation::filtered(
    name="FrVipUserTeam",
    base_relation="FrUserTeam",
    source="FrUser",
    source_property="vip_team",
    target="FrTeam",
    target_property="vip_members",
    cardinality=@core.Cardinality::ManyToOne,
    match_exp=@core.BoolExp::atom(
      "source.vip",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let fr_rel_prop = @core.Relation::new(
    name=Some("FrMembership"),
    source="FrUser",
    source_property="memberships",
    target="FrTeam",
    target_property="team_memberships",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::int("level"),
      @core.Property::string(
        "badge_text",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="FrMembership", attribute_query=[
              "role", "level",
            ]),
            callback_name: "fr_rel_badge_prop",
            async_config: None,
          }),
        ),
      ),
    ],
  )
  let fr_proj = @core.Entity::new(
    "FrVipRoster",
    properties=[@core.Property::string("edge_key")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="FrVipUserTeam", attribute_query=[
          "source_id", "target_id",
        ]),
        callback_name: "fr_vip_rel_to_roster",
        async_config: None,
      }),
    ),
  )
  let fr_schema = @core.Schema::new(entities=[fr_user, fr_team, fr_proj], relations=[
    fr_rel_inline, fr_vip_rel, fr_rel_prop,
  ])
  let fr_cbs = @computations.ComputationCallbacks::new()
  fr_cbs.register_transform_data("fr_vip_rel_to_roster", fn(_ctx, rec) {
    let sid = tf_sql_text(rec.get("source_id"))
    let tid = tf_sql_text(rec.get("target_id"))
    [
      @computations.TransformRowOutput::entity(
        Map([("edge_key", @driver.SqlValue::Text(sid + ":" + tid))]),
      ),
    ]
  })
  fr_cbs.register_transform_property("fr_rel_badge_prop", fn(_ctx, rec_opt) {
    match rec_opt {
      None => None
      Some(r) =>
        Some(
          @driver.SqlValue::Text(
            tf_sql_text(r.get("role")) +
            "-L" +
            tf_sql_int(r.get("level")).to_string(),
          ),
        )
    }
  })
  let fr_ctrl = @runtime.Controller::new(
    fr_schema,
    driver,
    registry=@computations.builtin_computation_registry(
      fr_schema,
      callbacks=Some(fr_cbs),
    ),
  )
  fr_ctrl.setup()
  let tm1 = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("FrTeam", Map([("code", @driver.SqlValue::Text("Core"))]))
  let tm1_id = tm1.id().unwrap()
  let fu1 = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FrUser",
      Map([
        ("name", @driver.SqlValue::Text("Lin")),
        ("vip", @driver.SqlValue::Bool(false)),
        ("team", @driver.SqlValue::Text(tm1_id)),
      ]),
    )
  let fu1_id = fu1.id().unwrap()
  assert_eq(fr_ctrl.find_records("FrVipRoster").length(), 0)
  // Promote user to vip -> enters FilteredRelation over InlineFK -> projects FrVipRoster row!
  let _ = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FrUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fu1_id)),
      Map([("vip", @driver.SqlValue::Bool(true))]),
    )
  let roster1 = fr_ctrl.find_records("FrVipRoster")
  assert_eq(roster1.length(), 1)
  assert_eq(
    roster1[0].get("edge_key"),
    Some(@driver.SqlValue::Text(fu1_id + ":" + tm1_id)),
  )
  // Demote user -> leaves FilteredRelation over InlineFK -> deletes orphan FrVipRoster row!
  let _ = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FrUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fu1_id)),
      Map([("vip", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(fr_ctrl.find_records("FrVipRoster").length(), 0)

  // Relation-hosted Property DataTrack Transform create & update
  let mem1 = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "FrMembership",
      fu1_id,
      tm1_id,
      properties=Map([
        ("role", @driver.SqlValue::Text("lead")),
        ("level", @driver.SqlValue::Int(2L)),
      ]),
    )
  let mem1_id = mem1.id().unwrap()
  let mem1_read = fr_ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "FrMembership", mem1_id)
    .unwrap()
  assert_eq(
    mem1_read.get("badge_text"),
    Some(@driver.SqlValue::Text("lead-L2")),
  )
  let _ = fr_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "FrMembership",
      mem1_id,
      Map([("level", @driver.SqlValue::Int(5L))]),
    )
  let mem1_upd = fr_ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "FrMembership", mem1_id)
    .unwrap()
  assert_eq(mem1_upd.get("badge_text"), Some(@driver.SqlValue::Text("lead-L5")))
}

///|
async test "Transform DataTrack full scopes (Entity, JoinTable/InlineFK Relation, Property), FilteredEntity cascade, and rollback on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_t1_data_track_suite(db)
  db.close()
}

///|
async test "Transform DataTrack full scopes (Entity, JoinTable/InlineFK Relation, Property), FilteredEntity cascade, and rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_t1_suite", async fn(pg) {
    verify_q04_c1_t1_data_track_suite(pg)
  })
}

///|
priv struct TfRefItem {
  id : String
  amount : Int64
  copies : Int64
  active : Bool
  bucket_idx : Int32
  tag_mask : Int32
}

///|
/// Combinational reference model sweep for `Transform` `DataTrack`:
/// reconciles Entity, JoinTable Relation, InlineFK Relation, Property, and chained
/// aggregations against an independent pure in-memory reference model every step,
/// plus fresh-DB full-recompute oracle at end of each seed.
async fn run_transform_data_track_reference_sweep(
  driver : &@driver.DatabaseDriver,
  is_pg : Bool,
  seeds : Int32,
  steps_per_seed : Int32,
) -> Unit raise Error {
  let bucket = @core.Entity::new("SwBucket", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "item_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="SwItem",
            property_name=Some("bucket_items"),
          ),
        ),
      ),
    ),
  ])
  let tag = @core.Entity::new("SwTag", properties=[
    @core.Property::string("code"),
  ])
  let item = @core.Entity::new("SwItem", properties=[
    @core.Property::int("amount"),
    @core.Property::int("copies"),
    @core.Property::boolean("active"),
    @core.Property::int("bucket_idx"),
    @core.Property::int("tag_mask"),
    @core.Property::string("noise", nullable=true),
    @core.Property::string(
      "code_label",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="SwItem", attribute_query=[
            "amount", "copies",
          ]),
          callback_name: "sw_item_label",
          async_config: None,
        }),
      ),
    ),
  ])
  let active_item = @core.Entity::filtered(
    "SwActiveItem",
    base_entity="SwItem",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let card = @core.Entity::new(
    "SwCard",
    properties=[
      @core.Property::string("src_id"),
      @core.Property::int("slot"),
      @core.Property::int("val"),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SwActiveItem", attribute_query=[
          "amount", "copies",
        ]),
        callback_name: "sw_active_to_cards",
        async_config: None,
      }),
    ),
  )
  let rel_bucket = @core.Relation::new(
    name=Some("SwItemBucket"),
    source="SwItem",
    source_property="primary_bucket",
    target="SwBucket",
    target_property="bucket_items",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SwItem", attribute_query=[
          "bucket_idx",
        ]),
        callback_name: "sw_item_to_bucket",
        async_config: None,
      }),
    ),
  )
  let rel_tags = @core.Relation::new(
    name=Some("SwItemTag"),
    source="SwItem",
    source_property="auto_tags",
    target="SwTag",
    target_property="tagged_items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SwItem", attribute_query=[
          "tag_mask", "amount",
        ]),
        callback_name: "sw_item_to_tags",
        async_config: None,
      }),
    ),
  )
  let d_card_cnt = @core.RealDictionary::new(
    "sw_card_cnt",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="SwCard")),
    ),
  )
  let d_card_sum = @core.RealDictionary::new(
    "sw_card_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "SwCard",
        property_name: None,
        value_field: "val",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_tag_cnt = @core.RealDictionary::new(
    "sw_tag_cnt",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="SwItemTag"),
      ),
    ),
  )
  let d_tag_sum = @core.RealDictionary::new(
    "sw_tag_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "SwItemTag",
        property_name: None,
        value_field: "weight",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_bkt_cnt = @core.RealDictionary::new(
    "sw_bkt_cnt",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="SwItemBucket"),
      ),
    ),
  )
  let multi_tx_ix = @core.Interaction::new(
    name="SwMultiTx",
    action=@core.Action::new(
      "swMultiTx",
      kind=@core.ActionKind::Custom("multi"),
    ),
  )
  let abort_ix = @core.Interaction::new(
    name="SwAbortTx",
    action=@core.Action::new(
      "swAbortTx",
      kind=@core.ActionKind::Custom("abort"),
    ),
  )

  let schema = @core.Schema::new(
    entities=[bucket, tag, item, active_item, card],
    relations=[rel_bucket, rel_tags],
    dictionaries=[d_card_cnt, d_card_sum, d_tag_cnt, d_tag_sum, d_bkt_cnt],
    interactions=[multi_tx_ix, abort_ix],
  )

  for seed_i = 1; seed_i <= seeds; seed_i = seed_i + 1 {
    let rng = TfMulberry32::new(seed_i.reinterpret_as_uint() * 7919U + 17U)
    let active_driver : &@driver.DatabaseDriver = if is_pg {
      tf_reset_pg_schema(driver)
      driver
    } else {
      @driver.SqliteDriver::open_memory()
    }
    let bkt_ids : Array[String] = []
    let tag_ids : Array[String] = []

    let make_callbacks = fn() -> @computations.ComputationCallbacks {
      let cbs = @computations.ComputationCallbacks::new()
      cbs.register_transform_property("sw_item_label", fn(_ctx, rec_opt) {
        match rec_opt {
          None => None
          Some(r) => {
            let a = tf_sql_int(r.get("amount"))
            let c = tf_sql_int(r.get("copies"))
            Some(@driver.SqlValue::Text(a.to_string() + "x" + c.to_string()))
          }
        }
      })
      cbs.register_transform_data("sw_active_to_cards", fn(_ctx, r) {
        let sid = r.id().unwrap_or("")
        let a = tf_sql_int(r.get("amount"))
        let c = tf_sql_int(r.get("copies"))
        let out : Array[@computations.TransformRowOutput] = []
        for s = 0L; s < c; s = s + 1L {
          out.push(
            @computations.TransformRowOutput::entity(
              Map([
                ("src_id", @driver.SqlValue::Text(sid)),
                ("slot", @driver.SqlValue::Int(s)),
                ("val", @driver.SqlValue::Int(a + s)),
              ]),
            ),
          )
        }
        out
      })
      cbs.register_transform_data("sw_item_to_bucket", fn(_ctx, r) {
        let sid = r.id().unwrap_or("")
        let bi = tf_sql_int(r.get("bucket_idx")).to_int()
        if bi >= 0 && bi < bkt_ids.length() {
          [
            @computations.TransformRowOutput::relation(
              source_id=sid,
              target_id=bkt_ids[bi],
            ),
          ]
        } else {
          []
        }
      })
      cbs.register_transform_data("sw_item_to_tags", fn(_ctx, r) {
        let sid = r.id().unwrap_or("")
        let mask = tf_sql_int(r.get("tag_mask")).to_int()
        let amt = tf_sql_int(r.get("amount"))
        let out : Array[@computations.TransformRowOutput] = []
        if (mask & 1) != 0 && tag_ids.length() >= 1 {
          out.push(
            @computations.TransformRowOutput::relation(
              source_id=sid,
              target_id=tag_ids[0],
              properties=Map([("weight", @driver.SqlValue::Int(amt + 1L))]),
            ),
          )
        }
        if (mask & 2) != 0 && tag_ids.length() >= 2 {
          out.push(
            @computations.TransformRowOutput::relation(
              source_id=sid,
              target_id=tag_ids[1],
              properties=Map([("weight", @driver.SqlValue::Int(amt + 2L))]),
            ),
          )
        }
        out
      })
      cbs
    }

    let cbs = make_callbacks()
    let ctrl = @runtime.Controller::new(
      schema,
      active_driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    ctrl.register_action("SwMultiTx", async fn(wctx, ictx) {
      let mode = tf_sql_int(ictx.payload.get("mode"))
      let a = tf_sql_int(ictx.payload.get("amount"))
      let c = tf_sql_int(ictx.payload.get("copies"))
      let created = wctx.create_fact(
        "SwItem",
        Map([
          ("amount", @driver.SqlValue::Int(a)),
          ("copies", @driver.SqlValue::Int(c)),
          ("active", @driver.SqlValue::Bool(true)),
          ("bucket_idx", @driver.SqlValue::Int(0L)),
          ("tag_mask", @driver.SqlValue::Int(3L)),
        ]),
      )
      let cid = created.id().unwrap()
      if mode == 0L {
        // Create + immediate Delete in the same transaction -> zero orphan derived rows/links!
        let _ = wctx.delete_fact(
          "SwItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
        )
      }
    })
    ctrl.register_action("SwAbortTx", async fn(wctx, _ictx) {
      let _ = wctx.create_fact(
        "SwItem",
        Map([
          ("amount", @driver.SqlValue::Int(99L)),
          ("copies", @driver.SqlValue::Int(3L)),
          ("active", @driver.SqlValue::Bool(true)),
          ("bucket_idx", @driver.SqlValue::Int(0L)),
          ("tag_mask", @driver.SqlValue::Int(3L)),
        ]),
      )
    })
    ctrl.register_after_dispatch("SwAbortTx", fn(_ad) raise {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="SwAbortTx",
        message="intentional sweep rollback",
      )
    })
    ctrl.setup()

    for bi = 0; bi < 2; bi = bi + 1 {
      let br = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "SwBucket",
          Map([("code", @driver.SqlValue::Text("B" + bi.to_string()))]),
        )
      bkt_ids.push(br.id().unwrap())
    }
    for ti = 0; ti < 2; ti = ti + 1 {
      let tr = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "SwTag",
          Map([("code", @driver.SqlValue::Text("T" + ti.to_string()))]),
        )
      tag_ids.push(tr.id().unwrap())
    }

    let model : Array[TfRefItem] = []

    for step = 0; step < steps_per_seed; step = step + 1 {
      let op = if model.length() == 0 { 0 } else { rng.next_int(10) }
      if op <= 3 && model.length() < 6 {
        let amt = (rng.next_int(50) + 1).to_int64()
        let copies = rng.next_int(4).to_int64()
        let act = rng.next_int(2) == 1
        let bi = rng.next_int(3) - 1 // -1 (none), 0, 1
        let mask = rng.next_int(4) // 0..3
        let rec = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "SwItem",
            Map([
              ("amount", @driver.SqlValue::Int(amt)),
              ("copies", @driver.SqlValue::Int(copies)),
              ("active", @driver.SqlValue::Bool(act)),
              ("bucket_idx", @driver.SqlValue::Int(bi.to_int64())),
              ("tag_mask", @driver.SqlValue::Int(mask.to_int64())),
            ]),
          )
        model.push({
          id: rec.id().unwrap(),
          amount: amt,
          copies,
          active: act,
          bucket_idx: bi,
          tag_mask: mask,
        })
      } else if op <= 6 {
        let idx = rng.next_int(model.length())
        let cur = model[idx]
        let sub = rng.next_int(5)
        if sub == 0 {
          // Noise-only update
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "SwItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
              Map([("noise", @driver.SqlValue::Text("n" + step.to_string()))]),
            )
        } else {
          let new_amt = (rng.next_int(50) + 1).to_int64()
          let new_copies = rng.next_int(4).to_int64()
          let new_act = rng.next_int(2) == 1
          let new_bi = rng.next_int(3) - 1
          let new_mask = rng.next_int(4)
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "SwItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
              Map([
                ("amount", @driver.SqlValue::Int(new_amt)),
                ("copies", @driver.SqlValue::Int(new_copies)),
                ("active", @driver.SqlValue::Bool(new_act)),
                ("bucket_idx", @driver.SqlValue::Int(new_bi.to_int64())),
                ("tag_mask", @driver.SqlValue::Int(new_mask.to_int64())),
              ]),
            )
          model[idx] = {
            id: cur.id,
            amount: new_amt,
            copies: new_copies,
            active: new_act,
            bucket_idx: new_bi,
            tag_mask: new_mask,
          }
        }
      } else if op == 7 {
        let idx = rng.next_int(model.length())
        let target_id = model[idx].id
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "SwItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
          )
        let _ = model.remove(idx)
      } else if op == 8 {
        // Single-tx create + delete -> model unchanged
        let _ = ctrl.dispatch(
          "SwMultiTx",
          @runtime.InteractionContext::new(
            payload=Map([
              ("mode", @driver.SqlValue::Int(0L)),
              ("amount", @driver.SqlValue::Int(15L)),
              ("copies", @driver.SqlValue::Int(2L)),
            ]),
          ),
        )
      } else {
        // Intentional aborted tx -> model unchanged
        let mut aborted = false
        try {
          let _ = ctrl.dispatch("SwAbortTx", @runtime.InteractionContext::new())
        } catch {
          @runtime.RuntimeError::ActionFailed(..) => aborted = true
          _ => ()
        }
        assert_true(aborted)
      }

      // Independent pure in-memory reference reconciliation at EVERY step
      let mut exp_card_cnt = 0L
      let mut exp_card_sum = 0L
      let mut exp_tag_cnt = 0L
      let mut exp_tag_sum = 0L
      let mut exp_bkt_cnt = 0L
      let exp_bkt_per : Array[Int64] = [0L, 0L]
      for it in model {
        if it.active {
          exp_card_cnt = exp_card_cnt + it.copies
          for s = 0L; s < it.copies; s = s + 1L {
            exp_card_sum = exp_card_sum + it.amount + s
          }
        }
        if (it.tag_mask & 1) != 0 {
          exp_tag_cnt = exp_tag_cnt + 1L
          exp_tag_sum = exp_tag_sum + it.amount + 1L
        }
        if (it.tag_mask & 2) != 0 {
          exp_tag_cnt = exp_tag_cnt + 1L
          exp_tag_sum = exp_tag_sum + it.amount + 2L
        }
        if it.bucket_idx >= 0 && it.bucket_idx < 2 {
          exp_bkt_cnt = exp_bkt_cnt + 1L
          exp_bkt_per[it.bucket_idx] = exp_bkt_per[it.bucket_idx] + 1L
        }
      }
      let tag_ctx = "seed=" + seed_i.to_string() + " step=" + step.to_string()
      assert_sql_val_eq(
        ctrl.get_global_value("sw_card_cnt"),
        Some(@driver.SqlValue::Int(exp_card_cnt)),
        tag_ctx + " sw_card_cnt",
      )
      assert_sql_val_eq(
        ctrl.get_global_value("sw_card_sum"),
        Some(@driver.SqlValue::Int(exp_card_sum)),
        tag_ctx + " sw_card_sum",
      )
      assert_sql_val_eq(
        ctrl.get_global_value("sw_tag_cnt"),
        Some(@driver.SqlValue::Int(exp_tag_cnt)),
        tag_ctx + " sw_tag_cnt",
      )
      assert_sql_val_eq(
        ctrl.get_global_value("sw_tag_sum"),
        Some(@driver.SqlValue::Int(exp_tag_sum)),
        tag_ctx + " sw_tag_sum",
      )
      assert_sql_val_eq(
        ctrl.get_global_value("sw_bkt_cnt"),
        Some(@driver.SqlValue::Int(exp_bkt_cnt)),
        tag_ctx + " sw_bkt_cnt",
      )
      assert_eq(ctrl.find_records("SwCard").length().to_int64(), exp_card_cnt)
      assert_eq(
        ctrl.find_relations("SwItemTag").length().to_int64(),
        exp_tag_cnt,
      )
      assert_eq(
        ctrl.find_relations("SwItemBucket").length().to_int64(),
        exp_bkt_cnt,
      )
      for bi = 0; bi < 2; bi = bi + 1 {
        let br = ctrl
          .find_one(
            "SwBucket",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bkt_ids[bi])),
          )
          .unwrap()
        assert_sql_val_eq(
          br.get("item_count"),
          Some(@driver.SqlValue::Int(exp_bkt_per[bi])),
          tag_ctx + " bucket[" + bi.to_string() + "].item_count",
        )
      }
      for it in model {
        let row = ctrl
          .find_one(
            "SwItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it.id)),
          )
          .unwrap()
        let exp_lbl = it.amount.to_string() + "x" + it.copies.to_string()
        assert_sql_val_eq(
          row.get("code_label"),
          Some(@driver.SqlValue::Text(exp_lbl)),
          tag_ctx + " SwItem(" + it.id + ").code_label",
        )
      }
    }

    // End-of-seed fresh-DB full-recompute oracle check
    let ora_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ora_pre = @storage.ERStorage::new(schema, ora_db.dialect())
    ora_pre.setup(ora_db)
    for bi = 0; bi < 2; bi = bi + 1 {
      let _ = ora_pre.create(
        @kernel.Cap::mint(),
        ora_db,
        "SwBucket",
        Map([
          ("id", @driver.SqlValue::Text(bkt_ids[bi])),
          ("code", @driver.SqlValue::Text("B" + bi.to_string())),
        ]),
        [],
      )
    }
    for ti = 0; ti < 2; ti = ti + 1 {
      let _ = ora_pre.create(
        @kernel.Cap::mint(),
        ora_db,
        "SwTag",
        Map([
          ("id", @driver.SqlValue::Text(tag_ids[ti])),
          ("code", @driver.SqlValue::Text("T" + ti.to_string())),
        ]),
        [],
      )
    }
    for it in model {
      let _ = ora_pre.create(
        @kernel.Cap::mint(),
        ora_db,
        "SwItem",
        Map([
          ("id", @driver.SqlValue::Text(it.id)),
          ("amount", @driver.SqlValue::Int(it.amount)),
          ("copies", @driver.SqlValue::Int(it.copies)),
          ("active", @driver.SqlValue::Bool(it.active)),
          ("bucket_idx", @driver.SqlValue::Int(it.bucket_idx.to_int64())),
          ("tag_mask", @driver.SqlValue::Int(it.tag_mask.to_int64())),
        ]),
        [],
      )
    }
    let ora_ctrl = @runtime.Controller::new(
      schema,
      ora_db,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(make_callbacks()),
      ),
    )
    ora_ctrl.setup()
    assert_sql_val_eq(
      ctrl.get_global_value("sw_card_cnt"),
      ora_ctrl.get_global_value("sw_card_cnt"),
      "fresh-oracle seed=" + seed_i.to_string() + " sw_card_cnt",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("sw_card_sum"),
      ora_ctrl.get_global_value("sw_card_sum"),
      "fresh-oracle seed=" + seed_i.to_string() + " sw_card_sum",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("sw_tag_cnt"),
      ora_ctrl.get_global_value("sw_tag_cnt"),
      "fresh-oracle seed=" + seed_i.to_string() + " sw_tag_cnt",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("sw_tag_sum"),
      ora_ctrl.get_global_value("sw_tag_sum"),
      "fresh-oracle seed=" + seed_i.to_string() + " sw_tag_sum",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("sw_bkt_cnt"),
      ora_ctrl.get_global_value("sw_bkt_cnt"),
      "fresh-oracle seed=" + seed_i.to_string() + " sw_bkt_cnt",
    )
    ora_db.close()
    if !is_pg {
      active_driver.close()
    }
  }
}

///|
async test "Transform DataTrack combinational reference sweep (8 seeds x 22 steps) on SQLite" {
  let dummy : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_transform_data_track_reference_sweep(dummy, false, 8, 22)
  dummy.close()
}

///|
async test "Transform DataTrack combinational reference sweep (4 seeds x 18 steps) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_t1_sweep", async fn(pg) {
    run_transform_data_track_reference_sweep(pg, true, 4, 18)
  })
}

///|
/// Verifies EventTrack Transform across Entity, Relation (JoinTable &
/// InlineForeignKey), and Property scopes:
/// - `initialize_all` skips EventTrack on pre-seeded records (0 derived rows emitted)
/// - Overlapping `event_deps` strictly deduplicate to a SINGLE callback invocation per event
/// - Key-filtered Update deps ignore unrelated updates
/// - Empty (`[]`), single, and multi-row array outputs + chained `Count` / `Summation`
/// - Transaction rollback atomicity
/// - Deterministic combinational event-folding reference sweep
async fn verify_q04_c2_t2_event_track_suite(
  driver : &@driver.DatabaseDriver,
  steps : Int32,
) -> Unit raise Error {
  let tag = @core.Entity::new("EvTag", properties=[
    @core.Property::string("label"),
  ])
  let order = @core.Entity::new("EvOrder", properties=[
    @core.Property::int("amount"),
    @core.Property::string("status"),
    @core.Property::string("note", nullable=true),
    @core.Property::int(
      "event_hits",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::EventTrack(event_deps=[
            @core.EventDepSpec::new(
              "upd_amt",
              "EvOrder",
              mutation_type=@core.MutationEventKind::Update,
              keys=["amount"],
            ),
            @core.EventDepSpec::new(
              "upd_amt_status",
              "EvOrder",
              mutation_type=@core.MutationEventKind::Update,
              keys=["amount", "status"],
            ),
          ]),
          callback_name: "ev_order_hits_prop",
          async_config: None,
        }),
      ),
    ),
  ])
  let audit = @core.Entity::new(
    "EvAudit",
    properties=[
      @core.Property::string("src_id"),
      @core.Property::string("kind"),
      @core.Property::int("delta"),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          // Intentionally overlapping event_deps!
          @core.EventDepSpec::new(
            "on_create",
            "EvOrder",
            mutation_type=@core.MutationEventKind::Create,
          ),
          @core.EventDepSpec::new(
            "on_amt_update",
            "EvOrder",
            mutation_type=@core.MutationEventKind::Update,
            keys=["amount"],
          ),
          @core.EventDepSpec::new(
            "on_amt_status_update",
            "EvOrder",
            mutation_type=@core.MutationEventKind::Update,
            keys=["amount", "status"],
          ),
        ]),
        callback_name: "ev_order_to_audit",
        async_config: None,
      }),
    ),
  )
  let rel_auto_tag = @core.Relation::new(
    name=Some("EvOrderAutoTag"),
    source="EvOrder",
    source_property="auto_tags",
    target="EvTag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seq_val")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "tag_on_create",
            "EvOrder",
            mutation_type=@core.MutationEventKind::Create,
          ),
          @core.EventDepSpec::new(
            "tag_on_any",
            "EvOrder",
            mutation_type=@core.MutationEventKind::Any,
          ),
        ]),
        callback_name: "ev_order_to_tag",
        async_config: None,
      }),
    ),
  )
  let audit_count = @core.RealDictionary::new(
    "ev_audit_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="EvAudit")),
    ),
  )
  let audit_sum = @core.RealDictionary::new(
    "ev_audit_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "EvAudit",
        property_name: None,
        value_field: "delta",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let tag_link_count = @core.RealDictionary::new(
    "ev_tag_link_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="EvOrderAutoTag"),
      ),
    ),
  )
  let abort_ix = @core.Interaction::new(
    name="EvAbortCreate",
    action=@core.Action::new("evAbortCreate", kind=@core.ActionKind::Create),
  )

  let schema = @core.Schema::new(
    entities=[tag, order, audit],
    relations=[rel_auto_tag],
    dictionaries=[audit_count, audit_sum, tag_link_count],
    interactions=[abort_ix],
  )

  // Pre-seed one EvOrder BEFORE setup() to prove EventTrack initialize_all skips cleanly!
  let pre_storage = @storage.ERStorage::new(schema, driver.dialect())
  pre_storage.setup(driver)
  let tag1 = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "EvTag",
    Map([("label", @driver.SqlValue::Text("primary"))]),
    [],
  )
  let tag1_id = tag1.id().unwrap()
  let pre_order = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "EvOrder",
    Map([
      ("amount", @driver.SqlValue::Int(50L)),
      ("status", @driver.SqlValue::Text("new")),
    ]),
    [],
  )
  let pre_order_id = pre_order.id().unwrap()

  let audit_invocations : Array[Int32] = [0]
  let prop_invocations : Array[Int32] = [0]
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("ev_order_to_audit", fn(_ctx, ev) {
    audit_invocations[0] = audit_invocations[0] + 1
    let rec = match ev.record {
      Some(r) => r
      None => return []
    }
    let amt = tf_sql_int(rec.get("amount"))
    let st = tf_sql_text(rec.get("status"))
    if amt <= 0L {
      // Returning empty array -> skip cleanly
      []
    } else if st == "vip" {
      // Multi-row output (2 audit entries per event)
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(ev.record_id)),
            ("kind", @driver.SqlValue::Text("vip_main")),
            ("delta", @driver.SqlValue::Int(amt)),
          ]),
        ),
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(ev.record_id)),
            ("kind", @driver.SqlValue::Text("vip_bonus")),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ]
    } else {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(ev.record_id)),
            ("kind", @driver.SqlValue::Text("std")),
            ("delta", @driver.SqlValue::Int(amt)),
          ]),
        ),
      ]
    }
  })
  cbs.register_transform_event("ev_order_to_tag", fn(_ctx, ev) {
    // Only link on Create when status == "vip" (overlapping Create + Any deps still invoke once!)
    if ev.kind == @core.MutationEventKind::Create {
      let rec = match ev.record {
        Some(r) => r
        None => return []
      }
      if tf_sql_text(rec.get("status")) == "vip" {
        return [
          @computations.TransformRowOutput::relation(
            source_id=ev.record_id,
            target_id=tag1_id,
            properties=Map([
              ("seq_val", @driver.SqlValue::Int(tf_sql_int(rec.get("amount")))),
            ]),
          ),
        ]
      }
    }
    []
  })
  cbs.register_transform_event_property("ev_order_hits_prop", fn(
    _ctx,
    _ev,
    _hid,
    cur_val,
  ) {
    prop_invocations[0] = prop_invocations[0] + 1
    let prev = tf_sql_int(cur_val)
    Some(@driver.SqlValue::Int(prev + 1L))
  })

  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      tracer=Some(tracer),
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_action("EvAbortCreate", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "EvOrder",
      Map([
        ("amount", @driver.SqlValue::Int(500L)),
        ("status", @driver.SqlValue::Text("vip")),
      ]),
    )
  })
  ctrl.register_after_dispatch("EvAbortCreate", fn(_ad) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="EvAbortCreate",
      message="intentional rollback for EventTrack Transform",
    )
  })

  ctrl.setup()
  // 1. Pre-seeded row MUST NOT trigger EventTrack during initialize_all
  assert_eq(audit_invocations[0], 0)
  assert_eq(prop_invocations[0], 0)
  assert_eq(ctrl.find_records("EvAudit").length(), 0)
  assert_eq(
    ctrl.get_global_value("ev_audit_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("ev_tag_link_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 2. Overlapping event_deps deduplication test:
  //    Updating `amount` matches BOTH `on_amt_update` AND `on_amt_status_update`,
  //    AND matches BOTH `upd_amt` AND `upd_amt_status` on `event_hits` — MUST fire ONCE each!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "EvOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre_order_id)),
      Map([("amount", @driver.SqlValue::Int(75L))]),
    )
  assert_eq(audit_invocations[0], 1)
  assert_eq(prop_invocations[0], 1)
  assert_eq(
    ctrl.get_global_value("ev_audit_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("ev_audit_sum"),
    Some(@driver.SqlValue::Int(75L)),
    "ev_audit_sum",
  )
  let pre_after = ctrl
    .find_one(
      "EvOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre_order_id)),
    )
    .unwrap()
  assert_eq(pre_after.get("event_hits"), Some(@driver.SqlValue::Int(1L)))

  // 3. Unrelated update (`note`) fires NEITHER `EvAudit` NOR `event_hits`
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "EvOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pre_order_id)),
      Map([("note", @driver.SqlValue::Text("ignored"))]),
    )
  assert_eq(audit_invocations[0], 1)
  assert_eq(prop_invocations[0], 1)

  // 4. Aborted tx rolls back all EventTrack entity + relation writes + chained aggs
  let mut aborted = false
  try {
    let _ = ctrl.dispatch("EvAbortCreate", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => aborted = true
    _ => ()
  }
  assert_true(aborted)
  assert_eq(
    ctrl.get_global_value("ev_audit_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_sql_val_eq(
    ctrl.get_global_value("ev_audit_sum"),
    Some(@driver.SqlValue::Int(75L)),
    "ev_audit_sum",
  )
  assert_eq(
    ctrl.get_global_value("ev_tag_link_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 5. Combinational event-folding reference sweep (independent pure in-memory oracle!)
  let rng = TfMulberry32::new(20261208U)
  let order_ids : Array[String] = [pre_order_id]
  let order_hits : Map[String, Int64] = Map([(pre_order_id, 1L)])
  let mut exp_audit_cnt = 1L
  let mut exp_audit_sum = 75L
  let mut exp_tag_links = 0L

  for step = 0; step < steps; step = step + 1 {
    let op = rng.next_int(4)
    if op == 0 || order_ids.length() == 0 {
      let amt = if rng.next_int(5) == 0 {
        0L
      } else {
        (rng.next_int(40) + 1).to_int64()
      }
      let st = if rng.next_int(3) == 0 { "vip" } else { "std" }
      let inv_before = audit_invocations[0]
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "EvOrder",
          Map([
            ("amount", @driver.SqlValue::Int(amt)),
            ("status", @driver.SqlValue::Text(st)),
          ]),
        )
      // Strictly 1 callback invocation per Create despite overlapping deps
      assert_eq(audit_invocations[0], inv_before + 1)
      let oid = rec.id().unwrap()
      order_ids.push(oid)
      order_hits.set(oid, 0L)
      if amt > 0L {
        if st == "vip" {
          exp_audit_cnt = exp_audit_cnt + 2L
          exp_audit_sum = exp_audit_sum + amt + 10L
        } else {
          exp_audit_cnt = exp_audit_cnt + 1L
          exp_audit_sum = exp_audit_sum + amt
        }
      }
      if st == "vip" {
        exp_tag_links = exp_tag_links + 1L
      }
    } else if op == 1 {
      // Update amount + status simultaneously (hits overlapping Update deps!)
      let oid = order_ids[rng.next_int(order_ids.length())]
      let cur_row = ctrl
        .find_one(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
        )
        .unwrap()
      let cur_amt = tf_sql_int(cur_row.get("amount"))
      let raw_amt = (rng.next_int(40) + 1).to_int64()
      let amt = if raw_amt == cur_amt { raw_amt + 1L } else { raw_amt }
      let st = if rng.next_int(2) == 0 { "vip" } else { "std" }
      let inv_before = audit_invocations[0]
      let p_before = prop_invocations[0]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
          Map([
            ("amount", @driver.SqlValue::Int(amt)),
            ("status", @driver.SqlValue::Text(st)),
          ]),
        )
      assert_eq(audit_invocations[0], inv_before + 1)
      assert_eq(prop_invocations[0], p_before + 1)
      order_hits.set(oid, order_hits.get(oid).unwrap_or(0L) + 1L)
      if st == "vip" {
        exp_audit_cnt = exp_audit_cnt + 2L
        exp_audit_sum = exp_audit_sum + amt + 10L
      } else {
        exp_audit_cnt = exp_audit_cnt + 1L
        exp_audit_sum = exp_audit_sum + amt
      }
    } else if op == 2 {
      // Update unrelated note -> zero callback fires
      let oid = order_ids[rng.next_int(order_ids.length())]
      let inv_before = audit_invocations[0]
      let p_before = prop_invocations[0]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
          Map([("note", @driver.SqlValue::Text("s" + step.to_string()))]),
        )
      assert_eq(audit_invocations[0], inv_before)
      assert_eq(prop_invocations[0], p_before)
    } else {
      // Update status to its opposite -> guaranteed real Update hitting overlapping Update deps once!
      let oid = order_ids[rng.next_int(order_ids.length())]
      let cur_row = ctrl
        .find_one(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
        )
        .unwrap()
      let cur_amt = tf_sql_int(cur_row.get("amount"))
      let cur_st = tf_sql_text(cur_row.get("status"))
      let st = if cur_st == "vip" { "std" } else { "vip" }
      let inv_before = audit_invocations[0]
      let p_before = prop_invocations[0]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
          Map([("status", @driver.SqlValue::Text(st))]),
        )
      assert_eq(audit_invocations[0], inv_before + 1)
      assert_eq(prop_invocations[0], p_before + 1)
      order_hits.set(oid, order_hits.get(oid).unwrap_or(0L) + 1L)
      if cur_amt > 0L {
        if st == "vip" {
          exp_audit_cnt = exp_audit_cnt + 2L
          exp_audit_sum = exp_audit_sum + cur_amt + 10L
        } else {
          exp_audit_cnt = exp_audit_cnt + 1L
          exp_audit_sum = exp_audit_sum + cur_amt
        }
      }
    }

    let lbl = "ev_step=" + step.to_string()
    assert_sql_val_eq(
      ctrl.get_global_value("ev_audit_count"),
      Some(@driver.SqlValue::Int(exp_audit_cnt)),
      lbl + " ev_audit_count",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("ev_audit_sum"),
      Some(@driver.SqlValue::Int(exp_audit_sum)),
      lbl + " ev_audit_sum",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("ev_tag_link_count"),
      Some(@driver.SqlValue::Int(exp_tag_links)),
      lbl + " ev_tag_link_count",
    )
    for oid in order_ids {
      let row = ctrl
        .find_one(
          "EvOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
        )
        .unwrap()
      let exp_h = order_hits.get(oid).unwrap_or(0L)
      if exp_h == 0L {
        assert_eq(row.get("event_hits"), Some(@driver.SqlValue::Null))
      } else {
        assert_sql_val_eq(
          row.get("event_hits"),
          Some(@driver.SqlValue::Int(exp_h)),
          lbl + " EvOrder(" + oid + ").event_hits",
        )
      }
    }
  }

  // 6. Cross-entity EventTrack Transform targeting Property via custom target resolver
  //    + EventTrack Transform targeting InlineForeignKey Relation!
  let acct = @core.Entity::new("EvAcct", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "last_deposit",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::EventTrack(event_deps=[
            @core.EventDepSpec::new(
              "on_dep",
              "EvDeposit",
              mutation_type=@core.MutationEventKind::Create,
            ),
          ]),
          callback_name: "ev_acct_last_deposit",
          async_config: None,
        }),
      ),
    ),
  ])
  let dep_ent = @core.Entity::new("EvDeposit", properties=[
    @core.Property::string("acct_id"),
    @core.Property::int("amt"),
  ])
  let rel_last_dep = @core.Relation::new(
    name=Some("EvDepositOwner"),
    source="EvDeposit",
    source_property="owner_acct",
    target="EvAcct",
    target_property="owned_deposits",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "link_dep_owner",
            "EvDeposit",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
        callback_name: "ev_dep_to_inline_owner",
        async_config: None,
      }),
    ),
  )
  let x_schema = @core.Schema::new(entities=[acct, dep_ent], relations=[
    rel_last_dep,
  ])
  let x_cbs = @computations.ComputationCallbacks::new()
  x_cbs.register_transform_event_target("ev_acct_last_deposit", fn(_ctx, ev) {
    match ev.record {
      Some(r) => {
        let aid = tf_sql_text(r.get("acct_id"))
        if aid.length() > 0 {
          [aid]
        } else {
          []
        }
      }
      None => []
    }
  })
  x_cbs.register_transform_event_property("ev_acct_last_deposit", fn(
    _ctx,
    ev,
    _hid,
    cur_v,
  ) {
    let delta = match ev.record {
      Some(r) => tf_sql_int(r.get("amt"))
      None => 0L
    }
    Some(@driver.SqlValue::Int(tf_sql_int(cur_v) + delta))
  })
  x_cbs.register_transform_event("ev_dep_to_inline_owner", fn(_ctx, ev) {
    match ev.record {
      Some(r) => {
        let aid = tf_sql_text(r.get("acct_id"))
        if aid.length() > 0 {
          [
            @computations.TransformRowOutput::relation(
              source_id=ev.record_id,
              target_id=aid,
            ),
          ]
        } else {
          []
        }
      }
      None => []
    }
  })
  let x_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let x_ctrl = @runtime.Controller::new(
    x_schema,
    x_db,
    registry=@computations.builtin_computation_registry(
      x_schema,
      callbacks=Some(x_cbs),
    ),
  )
  x_ctrl.setup()
  let a1 = x_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("EvAcct", Map([("code", @driver.SqlValue::Text("A1"))]))
  let a1_id = a1.id().unwrap()
  let a2 = x_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("EvAcct", Map([("code", @driver.SqlValue::Text("A2"))]))
  let a2_id = a2.id().unwrap()
  let _ = x_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "EvDeposit",
      Map([
        ("acct_id", @driver.SqlValue::Text(a1_id)),
        ("amt", @driver.SqlValue::Int(40L)),
      ]),
    )
  let _ = x_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "EvDeposit",
      Map([
        ("acct_id", @driver.SqlValue::Text(a1_id)),
        ("amt", @driver.SqlValue::Int(25L)),
      ]),
    )
  let a1_after = x_ctrl
    .find_one(
      "EvAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
    )
    .unwrap()
  let a2_after = x_ctrl
    .find_one(
      "EvAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
    )
    .unwrap()
  assert_eq(a1_after.get("last_deposit"), Some(@driver.SqlValue::Int(65L)))
  assert_eq(a2_after.get("last_deposit"), Some(@driver.SqlValue::Null))
  assert_eq(
    x_ctrl.find_relations("EvDepositOwner", target_id=Some(a1_id)).length(),
    2,
  )
  x_db.close()
}

///|
async test "Transform EventTrack across Entity/Relation/Property, overlapping event_deps dedup, rollback & reference sweep on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c2_t2_event_track_suite(db, 24)
  db.close()
}

///|
async test "Transform EventTrack across Entity/Relation/Property, overlapping event_deps dedup, rollback & reference sweep on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_t2_suite", async fn(pg) {
    verify_q04_c2_t2_event_track_suite(pg, 18)
  })
}

///|
async fn verify_d_c11_transform_regressions(
  db : &@driver.DatabaseDriver,
  sweep_steps : Int32,
) -> Unit {
  // -------------------------------------------------------------------------
  // Part A: Relation source.*/target.* (JoinTable,
  // FilteredRelation, InlineForeignKey, relation-hosted Property) + shared
  // multi-hop prefix hydration without deeper-node overwrite
  // -------------------------------------------------------------------------
  let schema_a = @core.Schema::new(
    entities=[
      @core.Entity::new("C12Region", properties=[@core.Property::string("code")]),
      @core.Entity::new("C12Org", properties=[@core.Property::string("name")]),
      @core.Entity::new("C12Cust", properties=[@core.Property::string("tier")]),
      @core.Entity::new("C12Ord", properties=[
        @core.Property::string("code"),
        @core.Property::string("note", nullable=true),
      ]),
      @core.Entity::new("C12Item", properties=[@core.Property::string("sku")]),
      @core.Entity::new("C12Line", properties=[@core.Property::string("tag")]),
      @core.Entity::new(
        "C12OrdItemView",
        properties=[@core.Property::string("summary")],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="C12OrdItem", attribute_query=[
              "qty", "source.code", "source.customer.org.name", "target.sku",
            ]),
            callback_name: "c12_ord_item_view",
            async_config: None,
          }),
        ),
      ),
      @core.Entity::new(
        "C12BigOrdView",
        properties=[@core.Property::string("summary")],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(
              record_name="C12BigOrdItem",
              attribute_query=["qty", "source.code", "target.sku"],
            ),
            callback_name: "c12_big_ord_view",
            async_config: None,
          }),
        ),
      ),
      @core.Entity::new(
        "C12InlineRelView",
        properties=[@core.Property::string("summary")],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="C12OrdCust", attribute_query=[
              "source.code", "target.tier",
            ]),
            callback_name: "c12_inline_rel_view",
            async_config: None,
          }),
        ),
      ),
      @core.Entity::new(
        "C12LineSnapshot",
        properties=[
          @core.Property::string("line_id"),
          @core.Property::string("label"),
        ],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(
              record_name="C12Line",
              // Deep-first shared multi-hop prefix + sibling branch:
              attribute_query=[
                "order.customer.org.name", "order.customer.region.code", "order.customer.tier",
              ],
            ),
            callback_name: "c12_line_snapshot",
            async_config: None,
          }),
        ),
      ),
    ],
    relations=[
      @core.Relation::new(
        name=Some("C12CustOrg"),
        source="C12Cust",
        target="C12Org",
        source_property="org",
        target_property="customers",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("C12CustRegion"),
        source="C12Cust",
        target="C12Region",
        source_property="region",
        target_property="customers",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("C12OrdCust"),
        source="C12Ord",
        target="C12Cust",
        source_property="customer",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("C12LineOrd"),
        source="C12Line",
        target="C12Ord",
        source_property="order",
        target_property="lines",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("C12OrdItem"),
        source="C12Ord",
        target="C12Item",
        source_property="items",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::int("qty"),
          @core.Property::string(
            "rel_label",
            nullable=true,
            computation=Some(
              @core.ComputationSpec::Transform({
                track: @core.TransformTrack::DataTrack(
                  record_name="C12OrdItem",
                  attribute_query=["qty", "source.code", "target.sku"],
                ),
                callback_name: "c12_ord_item_prop",
                async_config: None,
              }),
            ),
          ),
        ],
      ),
      @core.Relation::filtered(
        name="C12BigOrdItem",
        base_relation="C12OrdItem",
        source="C12Ord",
        source_property="big_items",
        target="C12Item",
        target_property="big_orders",
        cardinality=@core.Cardinality::ManyToMany,
        match_exp=@core.BoolExp::atom(
          "qty",
          @core.MatchOp::Gte(Json::number(2.0)),
        ),
      ),
    ],
  )

  let cbs_a = @computations.ComputationCallbacks::new()
  cbs_a.register_transform_data("c12_ord_item_view", fn(_ctx, rec) {
    let scode = tf_sql_text(rec.get("source.code"))
    let org_name = match rec.get_related_one("source") {
      Some(srr) =>
        match srr.get_nested_one("customer") {
          Some(cnode) =>
            match srr.get_child_one(cnode, "org") {
              Some(onode) => tf_sql_text(onode.get("name"))
              None => "NO_ORG"
            }
          None => "NO_CUST"
        }
      None => "NO_SRC"
    }
    let tsku = tf_sql_text(rec.get("target.sku"))
    let qty = tf_sql_int(rec.get("qty"))
    [
      @computations.TransformRowOutput::entity(
        Map([
          (
            "summary",
            @driver.SqlValue::Text(
              scode + ":" + org_name + ":" + tsku + "x" + qty.to_string(),
            ),
          ),
        ]),
      ),
    ]
  })
  cbs_a.register_transform_data("c12_big_ord_view", fn(_ctx, rec) {
    let scode = tf_sql_text(rec.get("source.code"))
    let tsku = tf_sql_text(rec.get("target.sku"))
    let qty = tf_sql_int(rec.get("qty"))
    [
      @computations.TransformRowOutput::entity(
        Map([
          (
            "summary",
            @driver.SqlValue::Text(scode + ":" + tsku + "x" + qty.to_string()),
          ),
        ]),
      ),
    ]
  })
  cbs_a.register_transform_property("c12_ord_item_prop", fn(_ctx, host_opt) {
    match host_opt {
      None => None
      Some(rec) => {
        let scode = tf_sql_text(rec.get("source.code"))
        let tsku = tf_sql_text(rec.get("target.sku"))
        let qty = tf_sql_int(rec.get("qty"))
        Some(@driver.SqlValue::Text(scode + ":" + tsku + "x" + qty.to_string()))
      }
    }
  })
  cbs_a.register_transform_data("c12_inline_rel_view", fn(_ctx, rec) {
    let scode = tf_sql_text(rec.get("source.code"))
    let tier = tf_sql_text(rec.get("target.tier"))
    [
      @computations.TransformRowOutput::entity(
        Map([("summary", @driver.SqlValue::Text(scode + ":" + tier))]),
      ),
    ]
  })
  cbs_a.register_transform_data("c12_line_snapshot", fn(_ctx, rec) {
    let lid = rec.id().unwrap_or("")
    let label = match rec.get_related_one("order") {
      None => "NO_ORD"
      Some(orr) =>
        match orr.get_nested_one("customer") {
          None => "NO_CUST"
          Some(cnode) => {
            let org_name = match orr.get_child_one(cnode, "org") {
              Some(onode) => tf_sql_text(onode.get("name"))
              None => "MISSING_ORG_NODE"
            }
            let reg_code = match orr.get_child_one(cnode, "region") {
              Some(rnode) => tf_sql_text(rnode.get("code"))
              None => "MISSING_REG_NODE"
            }
            let tier = tf_sql_text(cnode.get("tier"))
            org_name + "|" + reg_code + "|" + tier
          }
        }
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("line_id", @driver.SqlValue::Text(lid)),
          ("label", @driver.SqlValue::Text(label)),
        ]),
      ),
    ]
  })

  let ctrl_a = @runtime.Controller::new(
    schema_a,
    db,
    registry=@computations.builtin_computation_registry(
      schema_a,
      callbacks=Some(cbs_a),
    ),
  )
  ctrl_a.setup()

  let r_us = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Region", Map([("code", @driver.SqlValue::Text("US"))]))
  let r_us_id = r_us.id().unwrap()
  let org1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Org", Map([("name", @driver.SqlValue::Text("Acme"))]))
  let org1_id = org1.id().unwrap()
  let org2 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Org", Map([("name", @driver.SqlValue::Text("Beta"))]))
  let org2_id = org2.id().unwrap()
  let cust1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Cust", Map([("tier", @driver.SqlValue::Text("gold"))]))
  let cust1_id = cust1.id().unwrap()
  let cust2 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Cust", Map([("tier", @driver.SqlValue::Text("silver"))]))
  let cust2_id = cust2.id().unwrap()
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12CustOrg", cust1_id, org1_id)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12CustRegion", cust1_id, r_us_id)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12CustOrg", cust2_id, org2_id)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12CustRegion", cust2_id, r_us_id)

  let o1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12Ord",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("note", @driver.SqlValue::Text("n0")),
      ]),
    )
  let o1_id = o1.id().unwrap()
  let o2 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12Ord",
      Map([
        ("code", @driver.SqlValue::Text("O2X")),
        ("note", @driver.SqlValue::Text("n0")),
      ]),
    )
  let o2_id = o2.id().unwrap()
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12OrdCust", o1_id, cust1_id)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12OrdCust", o2_id, cust2_id)

  let it1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Item", Map([("sku", @driver.SqlValue::Text("S1"))]))
  let it1_id = it1.id().unwrap()
  let link1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C12OrdItem",
      o1_id,
      it1_id,
      properties=Map([("qty", @driver.SqlValue::Int(3L))]),
    )
  let link1_id = link1.id().unwrap()

  let ln1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12Line", Map([("tag", @driver.SqlValue::Text("L1"))]))
  let ln1_id = ln1.id().unwrap()
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12LineOrd", ln1_id, o1_id)

  // Initial assertions (5B + P1E)
  let v_items0 = ctrl_a.find_records("C12OrdItemView")
  assert_eq(v_items0.length(), 1)
  assert_eq(
    v_items0[0].get("summary"),
    Some(@driver.SqlValue::Text("O1:Acme:S1x3")),
  )
  let v_big0 = ctrl_a.find_records("C12BigOrdView")
  assert_eq(v_big0.length(), 1)
  assert_eq(v_big0[0].get("summary"), Some(@driver.SqlValue::Text("O1:S1x3")))
  let rel0 = ctrl_a.find_relations("C12OrdItem")
  assert_eq(rel0.length(), 1)
  assert_eq(rel0[0].get("rel_label"), Some(@driver.SqlValue::Text("O1:S1x3")))
  let v_snaps0 = ctrl_a.find_records("C12LineSnapshot")
  assert_eq(v_snaps0.length(), 1)
  assert_eq(
    v_snaps0[0].get("label"),
    Some(@driver.SqlValue::Text("Acme|US|gold")),
  )

  // Update source.code: "O1" -> "O2"
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Ord",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      Map([("code", @driver.SqlValue::Text("O2"))]),
    )
  assert_eq(
    ctrl_a.find_records("C12OrdItemView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:Acme:S1x3")),
  )
  assert_eq(
    ctrl_a.find_records("C12BigOrdView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:S1x3")),
  )
  assert_eq(
    ctrl_a.find_relations("C12OrdItem")[0].get("rel_label"),
    Some(@driver.SqlValue::Text("O2:S1x3")),
  )
  let inline_summaries_1 = ctrl_a
    .find_records("C12InlineRelView")
    .map(fn(r) { tf_sql_text(r.get("summary")) })
  assert_true(inline_summaries_1.contains("O2:gold"))

  // Update deeper endpoint hop source.customer.org.name: "Acme" -> "Globex"
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(org1_id)),
      Map([("name", @driver.SqlValue::Text("Globex"))]),
    )
  assert_eq(
    ctrl_a.find_records("C12OrdItemView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:Globex:S1x3")),
  )
  assert_eq(
    ctrl_a.find_records("C12LineSnapshot")[0].get("label"),
    Some(@driver.SqlValue::Text("Globex|US|gold")),
  )

  // Update sibling hop order.customer.region.code: "US" -> "EU"
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Region",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_us_id)),
      Map([("code", @driver.SqlValue::Text("EU"))]),
    )
  assert_eq(
    ctrl_a.find_records("C12LineSnapshot")[0].get("label"),
    Some(@driver.SqlValue::Text("Globex|EU|gold")),
  )

  // Update target.tier on InlineForeignKey relation source + shallow shared prefix leaf
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cust1_id)),
      Map([("tier", @driver.SqlValue::Text("platinum"))]),
    )
  assert_eq(
    ctrl_a.find_records("C12LineSnapshot")[0].get("label"),
    Some(@driver.SqlValue::Text("Globex|EU|platinum")),
  )
  let inline_summaries_2 = ctrl_a
    .find_records("C12InlineRelView")
    .map(fn(r) { tf_sql_text(r.get("summary")) })
  assert_true(inline_summaries_2.contains("O2:platinum"))

  // Update target.sku: "S1" -> "S9"
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it1_id)),
      Map([("sku", @driver.SqlValue::Text("S9"))]),
    )
  assert_eq(
    ctrl_a.find_records("C12OrdItemView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:Globex:S9x3")),
  )
  assert_eq(
    ctrl_a.find_records("C12BigOrdView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:S9x3")),
  )
  assert_eq(
    ctrl_a.find_relations("C12OrdItem")[0].get("rel_label"),
    Some(@driver.SqlValue::Text("O2:S9x3")),
  )

  // Rebind C12Line.order InlineFK from o1 -> o2 (must update C12LineSnapshot!)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("C12LineOrd", ln1_id, o1_id)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12LineOrd", ln1_id, o2_id)
  assert_eq(
    ctrl_a.find_records("C12LineSnapshot")[0].get("label"),
    Some(@driver.SqlValue::Text("Beta|EU|silver")),
  )

  // Update link qty 3 -> 1 (exits C12BigOrdItem FilteredRelation)
  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "C12OrdItem",
      link1_id,
      Map([("qty", @driver.SqlValue::Int(1L))]),
    )
  assert_eq(ctrl_a.find_records("C12BigOrdView").length(), 0)
  assert_eq(
    ctrl_a.find_records("C12OrdItemView")[0].get("summary"),
    Some(@driver.SqlValue::Text("O2:Globex:S9x1")),
  )

  // -------------------------------------------------------------------------
  // Part B: self-ref and FilteredEntity Property Transform
  // + deterministic combinational sweep over self-ref Entity/Property Transform
  // -------------------------------------------------------------------------
  let schema_b = @core.Schema::new(
    entities=[
      @core.Entity::new("C12Emp", properties=[
        @core.Property::string("name"),
        @core.Property::string("tier"),
        @core.Property::string("unrelated", nullable=true),
        @core.Property::string(
          "tf_eff",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Transform({
              track: @core.TransformTrack::DataTrack(record_name="C12Emp", attribute_query=[
                "name", "mgr.name",
              ]),
              callback_name: "c12_emp_tf_eff",
              async_config: None,
            }),
          ),
        ),
        @core.Property::int(
          "tf_active_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Transform({
              track: @core.TransformTrack::DataTrack(
                record_name="C12ActiveEmp",
                attribute_query=["tier"],
              ),
              callback_name: "c12_emp_active_cnt",
              async_config: None,
            }),
          ),
        ),
      ]),
      @core.Entity::filtered(
        "C12ActiveEmp",
        base_entity="C12Emp",
        match_exp=@core.BoolExp::atom(
          "tier",
          @core.MatchOp::Ne(Json::string("off")),
        ),
      ),
      @core.Entity::new(
        "C12EmpCard",
        properties=[
          @core.Property::string("emp_id"),
          @core.Property::string("emp_name"),
          @core.Property::string("mgr_tier"),
        ],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="C12Emp", attribute_query=[
              "name", "mgr.tier",
            ]),
            callback_name: "c12_emp_card",
            async_config: None,
          }),
        ),
      ),
      @core.Entity::new(
        "C12EmpNameCard",
        properties=[
          @core.Property::string("emp_id"),
          @core.Property::string("pair_name"),
        ],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="C12Emp", attribute_query=[
              "name", "mgr.name",
            ]),
            callback_name: "c12_emp_name_card",
            async_config: None,
          }),
        ),
      ),
    ],
    relations=[
      @core.Relation::new(
        name=Some("C12EmpMgr"),
        source="C12Emp",
        target="C12Emp",
        source_property="mgr",
        target_property="reports",
        cardinality=@core.Cardinality::ManyToOne,
      ),
    ],
  )

  let cbs_b = @computations.ComputationCallbacks::new()
  cbs_b.register_transform_data("c12_emp_card", fn(_ctx, rec) {
    let eid = rec.id().unwrap_or("")
    let name = tf_sql_text(rec.get("name"))
    let mgr_tier = match rec.get_related_one("mgr") {
      Some(m) => tf_sql_text(m.get("tier"))
      None => "NONE"
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("emp_id", @driver.SqlValue::Text(eid)),
          ("emp_name", @driver.SqlValue::Text(name)),
          ("mgr_tier", @driver.SqlValue::Text(mgr_tier)),
        ]),
      ),
    ]
  })
  cbs_b.register_transform_data("c12_emp_name_card", fn(_ctx, rec) {
    let eid = rec.id().unwrap_or("")
    let name = tf_sql_text(rec.get("name"))
    let mgr_name = match rec.get_related_one("mgr") {
      Some(m) => tf_sql_text(m.get("name"))
      None => "NONE"
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("emp_id", @driver.SqlValue::Text(eid)),
          ("pair_name", @driver.SqlValue::Text(name + "@" + mgr_name)),
        ]),
      ),
    ]
  })
  cbs_b.register_transform_property("c12_emp_tf_eff", fn(_ctx, host_opt) {
    match host_opt {
      None => None
      Some(rec) => {
        let name = tf_sql_text(rec.get("name"))
        let mgr_name = match rec.get_related_one("mgr") {
          Some(m) => tf_sql_text(m.get("name"))
          None => "NONE"
        }
        Some(@driver.SqlValue::Text(name + "@" + mgr_name))
      }
    }
  })
  cbs_b.register_transform_property("c12_emp_active_cnt", async fn(
    ctx,
    _host_opt,
  ) raise @runtime.RuntimeError {
    let actives = ctx.find_records("C12ActiveEmp")
    Some(@driver.SqlValue::Int(actives.length().to_int64()))
  })

  let traces_b = @computations.ExecutionTraceBook::new()
  let ctrl_b = @runtime.Controller::new(
    schema_b,
    db,
    registry=@computations.builtin_computation_registry(
      schema_b,
      tracer=Some(traces_b),
      callbacks=Some(cbs_b),
    ),
  )
  ctrl_b.setup()

  let boss = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12Emp",
      Map([
        ("name", @driver.SqlValue::Text("Root")),
        ("tier", @driver.SqlValue::Text("L5")),
        ("unrelated", @driver.SqlValue::Text("u0")),
      ]),
    )
  let boss_id = boss.id().unwrap()
  let dev = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12Emp",
      Map([
        ("name", @driver.SqlValue::Text("Child")),
        ("tier", @driver.SqlValue::Text("L3")),
        ("unrelated", @driver.SqlValue::Text("u0")),
      ]),
    )
  let dev_id = dev.id().unwrap()
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12EmpMgr", dev_id, boss_id)

  let find_card = async fn(eid : String) -> @storage.Record {
    ctrl_b
    .find_one(
      "C12EmpCard",
      @storage.MatchExp::Eq("emp_id", @driver.SqlValue::Text(eid)),
    )
    .unwrap()
  }
  let find_name_card = async fn(eid : String) -> @storage.Record {
    ctrl_b
    .find_one(
      "C12EmpNameCard",
      @storage.MatchExp::Eq("emp_id", @driver.SqlValue::Text(eid)),
    )
    .unwrap()
  }
  let find_emp = async fn(eid : String) -> @storage.Record {
    ctrl_b
    .find_one(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
    )
    .unwrap()
  }

  // Initial assertions
  assert_eq(
    find_card(dev_id).get("mgr_tier"),
    Some(@driver.SqlValue::Text("L5")),
  )
  assert_eq(
    find_name_card(dev_id).get("pair_name"),
    Some(@driver.SqlValue::Text("Child@Root")),
  )
  assert_eq(
    find_emp(dev_id).get("tf_eff"),
    Some(@driver.SqlValue::Text("Child@Root")),
  )
  assert_eq(
    find_emp(boss_id).get("tf_active_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_emp(dev_id).get("tf_active_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 6A: Update boss.tier ("L5" -> "L6") — only relation hop leaf in C12EmpCard!
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("tier", @driver.SqlValue::Text("L6"))]),
    )
  assert_eq(
    find_card(dev_id).get("mgr_tier"),
    Some(@driver.SqlValue::Text("L6")),
  )

  // P2-Transform: Update boss.name ("Root" -> "RootV2") — both local & hop leaf!
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("name", @driver.SqlValue::Text("RootV2"))]),
    )
  assert_eq(
    find_name_card(dev_id).get("pair_name"),
    Some(@driver.SqlValue::Text("Child@RootV2")),
  )
  assert_eq(
    find_emp(dev_id).get("tf_eff"),
    Some(@driver.SqlValue::Text("Child@RootV2")),
  )
  assert_eq(
    find_emp(boss_id).get("tf_eff"),
    Some(@driver.SqlValue::Text("RootV2@NONE")),
  )

  // Unrelated column update must still Skip on C12EmpCard & C12Emp.tf_eff
  let card_trace = traces_b.get("entity:C12EmpCard").unwrap()
  let eff_trace = traces_b.get("C12Emp.tf_eff").unwrap()
  let card_skip_before = card_trace.skip_count()
  let eff_skip_before = eff_trace.skip_count()
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(dev_id)),
      Map([("unrelated", @driver.SqlValue::Text("u1"))]),
    )
  assert_true(card_trace.skip_count() > card_skip_before)
  assert_true(eff_trace.skip_count() > eff_skip_before)

  // FilteredEntity peer leave-view & delete updates surviving hosts
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(dev_id)),
      Map([("tier", @driver.SqlValue::Text("off"))]),
    )
  assert_eq(
    find_emp(boss_id).get("tf_active_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    find_emp(dev_id).get("tf_active_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Delete boss -> dev's mgr_tier & tf_eff & tf_active_cnt all update, boss cards cleaned
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "C12Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
    )
  assert_eq(ctrl_b.find_records("C12EmpCard").length(), 1)
  assert_eq(
    find_card(dev_id).get("mgr_tier"),
    Some(@driver.SqlValue::Text("NONE")),
  )
  assert_eq(
    find_emp(dev_id).get("tf_eff"),
    Some(@driver.SqlValue::Text("Child@NONE")),
  )
  assert_eq(
    find_emp(dev_id).get("tf_active_cnt"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Deterministic combinational sweep on self-referencing C12Emp
  let rng = TfMulberry32::new(1201U)
  let ids : Array[String] = [dev_id]
  let names : Map[String, String] = Map([(dev_id, "Child")])
  let tiers : Map[String, String] = Map([(dev_id, "off")])
  let mgrs : Map[String, String?] = Map([(dev_id, None)])
  let tier_pool = ["L1", "L2", "L5", "off"]

  for step = 0; step < sweep_steps; step = step + 1 {
    let op = rng.next_int(5)
    if op == 0 || ids.length() < 2 {
      let n = "E" + step.to_string()
      let t = tier_pool[rng.next_int(tier_pool.length())]
      let rec = ctrl_b
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "C12Emp",
          Map([
            ("name", @driver.SqlValue::Text(n)),
            ("tier", @driver.SqlValue::Text(t)),
          ]),
        )
      let nid = rec.id().unwrap()
      ids.push(nid)
      names.set(nid, n)
      tiers.set(nid, t)
      mgrs.set(nid, None)
      if ids.length() >= 2 && rng.next_int(2) == 0 {
        let mid = ids[rng.next_int(ids.length() - 1)]
        let _ = ctrl_b
          .test_writer(@test_support.TestCap::mint())
          .create_relation("C12EmpMgr", nid, mid)
        mgrs.set(nid, Some(mid))
      }
    } else if op == 1 {
      let target_id = ids[rng.next_int(ids.length())]
      let new_name = "N" + step.to_string()
      let _ = ctrl_b
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "C12Emp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
          Map([("name", @driver.SqlValue::Text(new_name))]),
        )
      names.set(target_id, new_name)
    } else if op == 2 {
      let target_id = ids[rng.next_int(ids.length())]
      let new_tier = tier_pool[rng.next_int(tier_pool.length())]
      let _ = ctrl_b
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "C12Emp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
          Map([("tier", @driver.SqlValue::Text(new_tier))]),
        )
      tiers.set(target_id, new_tier)
    } else if op == 3 {
      let target_id = ids[rng.next_int(ids.length())]
      match mgrs.get(target_id).unwrap_or(None) {
        Some(old_m) => {
          let _ = ctrl_b
            .test_writer(@test_support.TestCap::mint())
            .delete_relation("C12EmpMgr", target_id, old_m)
          mgrs.set(target_id, None)
        }
        None => ()
      }
      if rng.next_int(3) != 0 {
        let new_m = ids[rng.next_int(ids.length())]
        let _ = ctrl_b
          .test_writer(@test_support.TestCap::mint())
          .create_relation("C12EmpMgr", target_id, new_m)
        mgrs.set(target_id, Some(new_m))
      }
    } else if ids.length() > 2 {
      let del_idx = rng.next_int(ids.length())
      let del_id = ids.remove(del_idx)
      let _ = ctrl_b
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "C12Emp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(del_id)),
        )
      names.remove(del_id)
      tiers.remove(del_id)
      mgrs.remove(del_id)
      for eid in ids {
        if mgrs.get(eid).unwrap_or(None) == Some(del_id) {
          mgrs.set(eid, None)
        }
      }
    }
    // Reconcile every C12Emp & derived card against reference model
    let mut expected_active : Int64 = 0L
    for eid in ids {
      if tiers.get(eid).unwrap_or("") != "off" {
        expected_active = expected_active + 1L
      }
    }
    let actual_cards = ctrl_b.find_records("C12EmpCard")
    assert_eq(actual_cards.length(), ids.length())
    for eid in ids {
      let emp = find_emp(eid)
      let card = find_card(eid)
      let ncard = find_name_card(eid)
      let ename = names.get(eid).unwrap()
      let (exp_mtier, exp_mname) = match mgrs.get(eid).unwrap_or(None) {
        Some(mid) => (tiers.get(mid).unwrap(), names.get(mid).unwrap())
        None => ("NONE", "NONE")
      }
      assert_eq(card.get("mgr_tier"), Some(@driver.SqlValue::Text(exp_mtier)))
      assert_eq(
        ncard.get("pair_name"),
        Some(@driver.SqlValue::Text(ename + "@" + exp_mname)),
      )
      assert_eq(
        emp.get("tf_eff"),
        Some(@driver.SqlValue::Text(ename + "@" + exp_mname)),
      )
      assert_eq(
        emp.get("tf_active_cnt"),
        Some(@driver.SqlValue::Int(expected_active)),
      )
    }
  }
}

///|
async test "Transform relation source.*/target.*, shared multi-hop prefix, self-ref Entity/Property & sweep on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c11_transform_regressions(db, 20)
  db.close()
}

///|
async test "Transform relation source.*/target.*, shared multi-hop prefix, self-ref Entity/Property & sweep on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_t1_dc11", async fn(pg) {
    verify_d_c11_transform_regressions(pg, 14)
  })
}
