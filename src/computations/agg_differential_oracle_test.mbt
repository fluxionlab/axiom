///|
/// Comprehensive regression suites for multi-hop FilteredEntity paths, unbound relation aggregations,
/// nested/local JSON dot-path monitoring, and the deterministic Aggregation Differential Full-Recompute
/// Oracle Suite covering all binding layouts × all 6 aggregation operators × key predicate
/// shapes across SQLite and real PostgreSQL (`127.0.0.1:55439`).

///|
fn agg_diff_approx_eq(a : Double, b : Double) -> Bool {
  let diff = if a >= b { a - b } else { b - a }
  diff <= 0.000001
}

///|
fn agg_diff_sql_eq(a : @driver.SqlValue?, b : @driver.SqlValue?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) => true
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Int(y))) => x == y
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Float(y))) =>
      agg_diff_approx_eq(x, y)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Float(y))) =>
      agg_diff_approx_eq(x.to_double(), y)
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Int(y))) =>
      agg_diff_approx_eq(x, y.to_double())
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Bool(y))) => x == y
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Int(y))) =>
      x == (y != 0L)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Bool(y))) =>
      (x != 0L) == y
    (Some(@driver.SqlValue::Text(x)), Some(@driver.SqlValue::Text(y))) => x == y
    _ => false
  }
}

///|
fn agg_diff_sql_fmt(v : @driver.SqlValue?) -> String {
  match v {
    None => "None"
    Some(@driver.SqlValue::Null) => "Null"
    Some(@driver.SqlValue::Int(i)) => "Int(" + i.to_string() + ")"
    Some(@driver.SqlValue::Float(f)) => "Float(" + f.to_string() + ")"
    Some(@driver.SqlValue::Decimal(d)) => "Decimal(" + d.to_string() + ")"
    Some(@driver.SqlValue::Bool(b)) => "Bool(" + b.to_string() + ")"
    Some(@driver.SqlValue::Text(s)) => "Text(\"" + s + "\")"
    Some(@driver.SqlValue::Bytes(bs)) =>
      "Bytes(" + bs.length().to_string() + ")"
  }
}

///|
fn assert_sql_val_eq(
  actual : @driver.SqlValue?,
  expected : @driver.SqlValue?,
  label : String,
) -> Unit raise Error {
  if !agg_diff_sql_eq(actual, expected) {
    fail(
      label +
      ": actual=" +
      agg_diff_sql_fmt(actual) +
      " != expected=" +
      agg_diff_sql_fmt(expected),
    )
  }
}

///|
/// Replays raw base-table facts from `src_ctrl` into a fresh `oracle_ctrl`
/// (`setup()` runs full recomputation from scratch on all computations).
async fn build_fresh_oracle_controller(
  schema : @core.Schema,
  fresh_drv : &@driver.DatabaseDriver,
  src_ctrl : @runtime.Controller,
  base_entities : Array[(String, Array[String])],
  join_relations : Array[(String, Array[String])],
) -> @runtime.Controller raise Error {
  let fresh_storage = @storage.ERStorage::new(schema, fresh_drv.dialect())
  fresh_storage.setup(fresh_drv)
  let evs : Array[@storage.RecordMutationEvent] = []
  for pair in base_entities {
    let (ename, cols) = pair
    let rows = src_ctrl.find_records(ename)
    for r in rows {
      let fields : Map[String, @driver.SqlValue] = Map([])
      match r.id() {
        Some(id) => fields.set("id", @driver.SqlValue::Text(id))
        None => ()
      }
      for c in cols {
        match r.get(c) {
          Some(v) => fields.set(c, v)
          None => ()
        }
      }
      let _ = fresh_storage.create(
        @kernel.Cap::mint(),
        fresh_drv,
        ename,
        fields,
        evs,
      )
    }
  }
  for rpair in join_relations {
    let (rname, rcols) = rpair
    let links = src_ctrl.find_relations(rname)
    for l in links {
      let sid = match l.get("source_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let tid = match l.get("target_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let props : Map[String, @driver.SqlValue] = Map([])
      for c in rcols {
        match l.get(c) {
          Some(v) => props.set(c, v)
          None => ()
        }
      }
      let _ = fresh_storage.create_relation(
        @kernel.Cap::mint(),
        fresh_drv,
        rname,
        sid,
        tid,
        evs,
        properties=props,
      )
    }
  }
  let ora_reg = @computations.builtin_computation_registry(schema)
  let ora_ctrl = @runtime.Controller::new(schema, fresh_drv, registry=ora_reg)
  ora_ctrl.setup()
  ora_ctrl
}

///|
/// Reconciles every global dictionary and every derived entity property between
/// the incremental controller `inc` and fresh-DB full-recompute controller `ora`.
async fn reconcile_controllers(
  inc : @runtime.Controller,
  ora : @runtime.Controller,
  dict_names : Array[String],
  entity_props : Array[(String, Array[String])],
  step_label : String,
) -> Unit raise Error {
  let mismatches : Array[String] = []
  for dn in dict_names {
    let iv = inc.get_global_value(dn)
    let ov = ora.get_global_value(dn)
    if !agg_diff_sql_eq(iv, ov) {
      mismatches.push(
        "dict." +
        dn +
        ": inc=" +
        agg_diff_sql_fmt(iv) +
        " ora=" +
        agg_diff_sql_fmt(ov),
      )
    }
  }
  for ep in entity_props {
    let (ename, props) = ep
    let i_rows = inc.find_records(ename)
    let o_rows = ora.find_records(ename)
    let o_by_id : Map[String, @storage.Record] = Map([])
    for r in o_rows {
      match r.id() {
        Some(id) => o_by_id.set(id, r)
        None => ()
      }
    }
    if i_rows.length() != o_rows.length() {
      mismatches.push(
        ename +
        ".row_count: inc=" +
        i_rows.length().to_string() +
        " ora=" +
        o_rows.length().to_string(),
      )
    }
    for ir in i_rows {
      let rid = ir.id().unwrap_or("")
      match o_by_id.get(rid) {
        None => mismatches.push(ename + "[" + rid + "] missing in oracle")
        Some(orow) =>
          for p in props {
            let iv = ir.get(p)
            let ov = orow.get(p)
            if !agg_diff_sql_eq(iv, ov) {
              mismatches.push(
                ename +
                "[" +
                rid +
                "]." +
                p +
                ": inc=" +
                agg_diff_sql_fmt(iv) +
                " ora=" +
                agg_diff_sql_fmt(ov),
              )
            }
          }
      }
    }
  }
  if mismatches.length() > 0 {
    fail(step_label + " oracle mismatch: " + mismatches.join(" | "))
  }
}

///|
priv enum OracleBackend {
  FreshMemorySqlite
  ResetPg(&@driver.DatabaseDriver)
}

///|
async fn with_fresh_oracle(
  backend : OracleBackend,
  schema : @core.Schema,
  src_ctrl : @runtime.Controller,
  base_entities : Array[(String, Array[String])],
  join_relations : Array[(String, Array[String])],
  body : async (@runtime.Controller) -> Unit,
) -> Unit raise Error {
  match backend {
    OracleBackend::FreshMemorySqlite => {
      let fresh_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      defer @async.protect_from_cancel(async fn() { fresh_drv.close() })
      let ora = build_fresh_oracle_controller(
        schema, fresh_drv, src_ctrl, base_entities, join_relations,
      )
      body(ora)
    }
    OracleBackend::ResetPg(pg_drv) => {
      let _ = pg_drv.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
      let _ = pg_drv.execute("CREATE SCHEMA public", [])
      let ora = build_fresh_oracle_controller(
        schema, pg_drv, src_ctrl, base_entities, join_relations,
      )
      body(ora)
    }
  }
}

///|
/// A committed raw storage operation recorded so the independent fresh-DB oracle can
/// replay identical base facts via raw `ERStorage` (with ZERO computations attached)
/// and then run `Controller::setup()` full recomputation from scratch.
priv enum RawFactOp {
  CreateEntity(String, Map[String, @driver.SqlValue])
  UpdateEntity(String, String, Map[String, @driver.SqlValue])
  DeleteEntity(String, String)
  CreateRel(String, String, String, String, Map[String, @driver.SqlValue])
  UpdateRel(String, String, Map[String, @driver.SqlValue])
  DeleteRel(String, String, String)
}

///|
fn clone_field_map(
  m : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  m.each(fn(k, v) { out.set(k, v) })
  out
}

///|
async fn replay_raw_ops_to_oracle(
  schema : @core.Schema,
  fresh_drv : &@driver.DatabaseDriver,
  ops : Array[RawFactOp],
) -> @runtime.Controller raise Error {
  let fresh_storage = @storage.ERStorage::new(schema, fresh_drv.dialect())
  fresh_storage.setup(fresh_drv)
  let evs : Array[@storage.RecordMutationEvent] = []
  let rel_id_map : Map[String, String] = Map([])
  for op in ops {
    match op {
      RawFactOp::CreateEntity(ent, fields) => {
        let _ = fresh_storage.create(
          @kernel.Cap::mint(),
          fresh_drv,
          ent,
          clone_field_map(fields),
          evs,
        )
      }
      RawFactOp::UpdateEntity(ent, rid, patch) => {
        let _ = fresh_storage.update(
          @kernel.Cap::mint(),
          fresh_drv,
          ent,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          clone_field_map(patch),
          evs,
        )
      }
      RawFactOp::DeleteEntity(ent, rid) => {
        let _ = fresh_storage.delete(
          @kernel.Cap::mint(),
          fresh_drv,
          ent,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          evs,
        )
      }
      RawFactOp::CreateRel(rel, main_lid, sid, tid, props) => {
        let rec = fresh_storage.create_relation(
          @kernel.Cap::mint(),
          fresh_drv,
          rel,
          sid,
          tid,
          evs,
          properties=clone_field_map(props),
        )
        if main_lid.length() > 0 {
          match rec.id() {
            Some(oid) => rel_id_map.set(rel + ":" + main_lid, oid)
            None => ()
          }
        }
      }
      RawFactOp::UpdateRel(rel, lid, patch) => {
        let mapped_lid = rel_id_map.get(rel + ":" + lid).unwrap_or(lid)
        let _ = fresh_storage.update_relation_by_id(
          @kernel.Cap::mint(),
          fresh_drv,
          rel,
          mapped_lid,
          clone_field_map(patch),
          evs,
        )
      }
      RawFactOp::DeleteRel(rel, sid, tid) => {
        let _ = fresh_storage.delete_relation(
          @kernel.Cap::mint(),
          fresh_drv,
          rel,
          sid,
          tid,
          evs,
        )
      }
    }
  }
  let ora_reg = @computations.builtin_computation_registry(schema)
  let ora_ctrl = @runtime.Controller::new(schema, fresh_drv, registry=ora_reg)
  ora_ctrl.setup()
  ora_ctrl
}

///|
async fn with_replayed_oracle(
  backend : OracleBackend,
  schema : @core.Schema,
  ops : Array[RawFactOp],
  body : async (@runtime.Controller) -> Unit,
) -> Unit raise Error {
  match backend {
    OracleBackend::FreshMemorySqlite => {
      let fresh_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      defer @async.protect_from_cancel(async fn() { fresh_drv.close() })
      let ora = replay_raw_ops_to_oracle(schema, fresh_drv, ops)
      body(ora)
    }
    OracleBackend::ResetPg(pg_drv) => {
      let _ = pg_drv.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
      let _ = pg_drv.execute("CREATE SCHEMA public", [])
      let ora = replay_raw_ops_to_oracle(schema, pg_drv, ops)
      body(ora)
    }
  }
}

///|
/// Scenario 1: Verifies 2-hop nested path through intermediate `FilteredEntity`
/// followed by `ManyToMany` `JoinTable` and `OneToMany` `InlineForeignKey` and relation-plus-JSON leaf paths
/// (relation hop followed by JSON dot path `customer.meta.tag` and 2-hop
/// `active_customer.tags.meta.tier`) across all 6 aggregation operators and bindings.
async fn run_c10_d_c8_01_and_n04_1_scenario(
  drv : &@driver.DatabaseDriver,
  oracle_backend : OracleBackend,
) -> Unit raise Error {
  let m2m_pred = @core.BoolExp::atom(
    "active_customer.tags.name",
    @core.MatchOp::Contains("vip"),
  )
  let o2m_pred = @core.BoolExp::atom(
    "active_customer.reviews.note",
    @core.MatchOp::Contains("great"),
  )
  let rel_json_1hop = @core.BoolExp::atom(
    "active_customer.meta.tier",
    @core.MatchOp::eq(Json::string("gold")),
  )
  let rel_json_2hop = @core.BoolExp::atom(
    "active_customer.tags.meta.badge",
    @core.MatchOp::eq(Json::string("star")),
  )
  let not_rel_json_1hop = @core.BoolExp::Not(
    @core.BoolExp::atom(
      "active_customer.meta.tier",
      @core.MatchOp::eq(Json::string("blocked")),
    ),
  )

  let cust = @core.Entity::new("C10Cust", properties=[
    @core.Property::boolean("active", nullable=false),
    @core.Property::json("meta", nullable=true),
  ])
  let active_cust = @core.Entity::filtered(
    "C10ActiveCust",
    base_entity="C10Cust",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let tag = @core.Entity::new("C10Tag", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::json("meta", nullable=true),
  ])
  let review = @core.Entity::new("C10Review", properties=[
    @core.Property::string("note", nullable=false),
  ])
  let store = @core.Entity::new("C10Store", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::int(
      "cnt_m2m",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: Some("orders"),
          match_exp: Some(m2m_pred),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "cnt_o2m",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: Some("orders"),
          match_exp: Some(o2m_pred),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "sum_m2m",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "C10Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(m2m_pred),
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "wsum_o2m",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "C10Order",
          property_name: Some("orders"),
          weight_field: "weight",
          value_field: "amount",
          match_exp: Some(o2m_pred),
          attribute_query: ["weight", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "avg_rel_json",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "C10Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(rel_json_1hop),
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_m2m",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "C10Order",
          property_name: Some("orders"),
          match_exp: Some(m2m_pred),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_rel_json_2hop",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "C10Order",
          property_name: Some("orders"),
          match_exp: Some(rel_json_2hop),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "cnt_not_rel_json",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: Some("orders"),
          match_exp: Some(not_rel_json_1hop),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let order = @core.Entity::new("C10Order", properties=[
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
    @core.Property::boolean(
      "host_any_json_1hop",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "C10ActiveCust",
          property_name: Some("active_customer"),
          match_exp: Some(
            @core.BoolExp::atom(
              "meta.tier",
              @core.MatchOp::eq(Json::string("gold")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let bundle = @core.Entity::new("C10Bundle", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int(
      "jt_cnt_2hop_json",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10BundleOrder",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.active_customer.tags.meta.badge",
              @core.MatchOp::eq(Json::string("star")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])

  let r_order_store = @core.Relation::new(
    name=Some("C10OrderStore"),
    source="C10Order",
    source_property="store",
    target="C10Store",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_order_acust = @core.Relation::new(
    name=Some("C10OrderActiveCust"),
    source="C10Order",
    source_property="active_customer",
    target="C10ActiveCust",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_acust_tag = @core.Relation::new(
    name=Some("C10ActiveCustTag"),
    source="C10ActiveCust",
    source_property="tags",
    target="C10Tag",
    target_property="active_customers",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let r_rev_acust = @core.Relation::new(
    name=Some("C10ReviewActiveCust"),
    source="C10Review",
    source_property="active_customer",
    target="C10ActiveCust",
    target_property="reviews",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_bundle_order = @core.Relation::new(
    name=Some("C10BundleOrder"),
    source="C10Bundle",
    source_property="orders",
    target="C10Order",
    target_property="bundles",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let dicts = [
    @core.RealDictionary::new(
      "g_cnt_m2m",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: None,
          match_exp: Some(m2m_pred),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_o2m",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: None,
          match_exp: Some(o2m_pred),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_rel_json_1hop",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "C10Order",
          property_name: None,
          match_exp: Some(rel_json_1hop),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_sum_rel_json_2hop",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "C10Order",
          property_name: None,
          value_field: "amount",
          match_exp: Some(rel_json_2hop),
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_o2m",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "C10Order",
          property_name: None,
          match_exp: Some(o2m_pred),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_m2m",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "C10Order",
          property_name: None,
          match_exp: Some(m2m_pred),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[cust, active_cust, tag, review, store, order, bundle],
    relations=[
      r_order_store, r_order_acust, r_acust_tag, r_rev_acust, r_bundle_order,
    ],
    dictionaries=dicts,
  )
  let reg = @computations.builtin_computation_registry(schema)
  let ctrl = @runtime.Controller::new(schema, drv, registry=reg)
  ctrl.setup()

  let dict_names = [
    "g_cnt_m2m", "g_cnt_o2m", "g_cnt_rel_json_1hop", "g_sum_rel_json_2hop", "g_every_o2m",
    "g_any_m2m",
  ]
  let entity_props : Array[(String, Array[String])] = [
    (
      "C10Store",
      [
        "cnt_m2m", "cnt_o2m", "sum_m2m", "wsum_o2m", "avg_rel_json", "every_m2m",
        "any_rel_json_2hop", "cnt_not_rel_json",
      ],
    ),
    ("C10Order", ["host_any_json_1hop"]),
    ("C10Bundle", ["jt_cnt_2hop_json"]),
  ]
  let raw_ops : Array[RawFactOp] = []
  let create_ent = async fn(
    ent : String,
    fields : Map[String, @driver.SqlValue],
  ) -> String raise Error {
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(ent, clone_field_map(fields))
    let id = rec.id().unwrap()
    let rec_fields = clone_field_map(fields)
    rec_fields.set("id", @driver.SqlValue::Text(id))
    raw_ops.push(RawFactOp::CreateEntity(ent, rec_fields))
    id
  }
  let update_ent = async fn(
    ent : String,
    id : String,
    patch : Map[String, @driver.SqlValue],
  ) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        ent,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
        clone_field_map(patch),
      )
    raw_ops.push(RawFactOp::UpdateEntity(ent, id, clone_field_map(patch)))
  }
  let create_rel = async fn(
    rel : String,
    sid : String,
    tid : String,
  ) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(rel, sid, tid)
    raw_ops.push(RawFactOp::CreateRel(rel, "", sid, tid, Map([])))
  }

  let check_oracle = async fn(label : String) -> Unit raise Error {
    with_replayed_oracle(oracle_backend, schema, raw_ops, async fn(ora) {
      reconcile_controllers(ctrl, ora, dict_names, entity_props, label)
    })
    // Also cross-check SQL-compilable predicates directly against ERStorage::find
    let sql_m2m = ctrl.find_records(
      "C10Order",
      match_exp=@storage.bool_exp_to_match_exp(m2m_pred),
    )
    let sql_o2m = ctrl.find_records(
      "C10Order",
      match_exp=@storage.bool_exp_to_match_exp(o2m_pred),
    )
    assert_sql_val_eq(
      ctrl.get_global_value("g_cnt_m2m"),
      Some(@driver.SqlValue::Int(sql_m2m.length().to_int64())),
      label + " sql g_cnt_m2m",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("g_cnt_o2m"),
      Some(@driver.SqlValue::Int(sql_o2m.length().to_int64())),
      label + " sql g_cnt_o2m",
    )
  }

  // Seed data: active customer -> vip tag (with JSON badge=star) & great review; store + order + bundle
  let c1 = create_ent(
    "C10Cust",
    Map([
      ("active", @driver.SqlValue::Bool(true)),
      ("meta", @driver.SqlValue::Text("{\"tier\":\"gold\"}")),
    ]),
  )
  let t1 = create_ent(
    "C10Tag",
    Map([
      ("name", @driver.SqlValue::Text("vip-tier")),
      ("meta", @driver.SqlValue::Text("{\"badge\":\"star\"}")),
    ]),
  )
  let s1 = create_ent(
    "C10Store",
    Map([("title", @driver.SqlValue::Text("S1"))]),
  )
  create_rel("C10ActiveCustTag", c1, t1)
  let _ = create_ent(
    "C10Review",
    Map([
      ("note", @driver.SqlValue::Text("great service")),
      ("active_customer", @driver.SqlValue::Text(c1)),
    ]),
  )
  let o1 = create_ent(
    "C10Order",
    Map([
      ("amount", @driver.SqlValue::Float(50.0)),
      ("weight", @driver.SqlValue::Float(2.0)),
      ("store", @driver.SqlValue::Text(s1)),
      ("active_customer", @driver.SqlValue::Text(c1)),
    ]),
  )
  let b1 = create_ent(
    "C10Bundle",
    Map([("label", @driver.SqlValue::Text("B1"))]),
  )
  create_rel("C10BundleOrder", b1, o1)

  check_oracle("step1_initial_active")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_m2m"),
    Some(@driver.SqlValue::Int(1L)),
    "step1 g_cnt_m2m",
  )
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_rel_json_1hop"),
    Some(@driver.SqlValue::Int(1L)),
    "step1 g_cnt_rel_json_1hop",
  )
  assert_sql_val_eq(
    ctrl.get_global_value("g_sum_rel_json_2hop"),
    Some(@driver.SqlValue::Float(50.0)),
    "step1 g_sum_rel_json_2hop",
  )

  // Step 2 (intermediate FilteredEntity toggle): Flip intermediate FilteredEntity C10Cust.active true -> false
  // without mutating C10Order, C10ActiveCustTag, C10Tag, or C10Review!
  update_ent("C10Cust", c1, Map([("active", @driver.SqlValue::Bool(false))]))
  check_oracle("step2_flip_intermediate_filtered_false")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_m2m"),
    Some(@driver.SqlValue::Int(0L)),
    "step2 g_cnt_m2m",
  )
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_o2m"),
    Some(@driver.SqlValue::Int(0L)),
    "step2 g_cnt_o2m",
  )
  assert_sql_val_eq(
    ctrl.get_global_value("g_sum_rel_json_2hop"),
    Some(@driver.SqlValue::Float(0.0)),
    "step2 g_sum_rel_json_2hop",
  )

  // Step 3: Re-enter intermediate FilteredEntity C10Cust.active false -> true
  update_ent("C10Cust", c1, Map([("active", @driver.SqlValue::Bool(true))]))
  check_oracle("step3_flip_intermediate_filtered_true")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_m2m"),
    Some(@driver.SqlValue::Int(1L)),
    "step3 g_cnt_m2m",
  )

  // Step 4 (relation-plus-JSON leaf update): Update C10Cust.meta JSON column ("gold" -> "blocked") and C10Tag.meta ("star" -> "none")
  update_ent(
    "C10Cust",
    c1,
    Map([("meta", @driver.SqlValue::Text("{\"tier\":\"blocked\"}"))]),
  )
  check_oracle("step4_update_1hop_rel_json")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_rel_json_1hop"),
    Some(@driver.SqlValue::Int(0L)),
    "step4 g_cnt_rel_json_1hop",
  )

  update_ent(
    "C10Tag",
    t1,
    Map([("meta", @driver.SqlValue::Text("{\"badge\":\"none\"}"))]),
  )
  check_oracle("step5_update_2hop_rel_json")
  assert_sql_val_eq(
    ctrl.get_global_value("g_sum_rel_json_2hop"),
    Some(@driver.SqlValue::Float(0.0)),
    "step5 g_sum_rel_json_2hop",
  )

  // Step 6: Set C10Cust.meta to NULL (3VL test on Not(active_customer.meta.tier == "blocked"))
  update_ent("C10Cust", c1, Map([("meta", @driver.SqlValue::Null)]))
  check_oracle("step6_null_rel_json_3vl")
}

///|
/// Deterministic `mulberry32` PRNG for the Aggregation Differential Oracle Sweeper
/// (and reusable base for `computation_generative_fuzz`).
priv struct AggDiffRng {
  mut state : UInt32
}

///|
fn AggDiffRng::new(seed : Int32) -> AggDiffRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn AggDiffRng::next_u32(self : AggDiffRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn AggDiffRng::next_int(self : AggDiffRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn[T] AggDiffRng::pick(self : AggDiffRng, arr : Array[T]) -> T {
  arr[self.next_int(arr.length())]
}

///|
fn build_m01_differential_oracle_schema() -> @core.Schema raise Error {
  let vendor = @core.Entity::new("DiffVendor", properties=[
    @core.Property::string("tier", nullable=true),
    @core.Property::int("rank", nullable=true),
    @core.Property::json("meta", nullable=true),
  ])
  let cust = @core.Entity::new("DiffCust", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::boolean("active", nullable=false),
    @core.Property::float("credit", nullable=true),
    @core.Property::json("meta", nullable=true),
  ])
  let active_cust = @core.Entity::filtered(
    "DiffActiveCust",
    base_entity="DiffCust",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let tag = @core.Entity::new("DiffTag", properties=[
    @core.Property::string("label", nullable=true),
    @core.Property::int("score", nullable=true),
    @core.Property::float("price", nullable=true),
    @core.Property::json("meta", nullable=true),
  ])
  let bucket = @core.Entity::new("DiffBucket", properties=[
    @core.Property::string("code", nullable=true),
    // Reverse TargetToSource JoinTableLink across 2-hop intermediate FilteredEntity + JSON
    @core.Property::int(
      "rev_order_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrderBucket",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::atom(
              "source.active_cust.meta.tier",
              @core.MatchOp::eq(Json::string("gold")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "rev_order_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffOrderBucket",
          property_name: Some("orders"),
          value_field: "source.amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "source.status",
              @core.MatchOp::not_in([Json::string("void"), Json::null()]),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "rev_order_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffOrderBucket",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::or_(
              @core.BoolExp::atom(
                "source.note",
                @core.MatchOp::StartsWith("vip"),
              ),
              @core.BoolExp::atom(
                "weight",
                @core.MatchOp::gt(Json::number(2.0)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let review = @core.Entity::new("DiffReview", properties=[
    @core.Property::string("note", nullable=true),
    @core.Property::int("rating", nullable=true),
  ])
  // Self-referencing InlineFkHost + InlineFkChild + symmetric JoinTableLink
  let emp = @core.Entity::new("DiffEmp", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::boolean("active", nullable=false),
    @core.Property::float("salary", nullable=true),
    @core.Property::int("level", nullable=true),
    @core.Property::json("meta", nullable=true),
    @core.Property::int(
      "mgr_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffEmp",
          property_name: Some("manager"),
          match_exp: Some(
            @core.BoolExp::atom(
              "active",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "mgr_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffEmp",
          property_name: Some("manager"),
          value_field: "salary",
          match_exp: Some(
            @core.BoolExp::atom(
              "meta.dept",
              @core.MatchOp::eq(Json::string("eng")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "mgr_every_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffEmp",
          property_name: Some("manager"),
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::atom(
                "level",
                @core.MatchOp::in_([Json::number(0.0), Json::null()]),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "mgr_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffEmp",
          property_name: Some("manager"),
          match_exp: Some(
            @core.BoolExp::atom("name", @core.MatchOp::EndsWith("lead")),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "rep_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffEmp",
          property_name: Some("reports"),
          match_exp: Some(
            @core.BoolExp::atom(
              "salary",
              @core.MatchOp::gte(Json::number(50.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "rep_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffEmp",
          property_name: Some("reports"),
          value_field: "salary",
          match_exp: Some(
            @core.BoolExp::atom("level", @core.MatchOp::lte(Json::number(5.0))),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "rep_wsum",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "DiffEmp",
          property_name: Some("reports"),
          weight_field: "level",
          value_field: "salary",
          match_exp: Some(
            @core.BoolExp::atom(
              "salary",
              @core.MatchOp::lt(Json::number(500.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "rep_every",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffEmp",
          property_name: Some("reports"),
          match_exp: Some(
            @core.BoolExp::atom(
              "active",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::int(
      "peer_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffEmpPeer",
          property_name: Some("peers"),
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "target.active",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "strength",
                @core.MatchOp::gte(Json::number(2.0)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "peer_wsum",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "DiffEmpPeer",
          property_name: Some("peers"),
          weight_field: "link.strength",
          value_field: "target.salary",
          match_exp: Some(
            @core.BoolExp::atom("target.name", @core.MatchOp::Contains("a")),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "peer_every_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffEmpPeer",
          property_name: Some("peers"),
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::atom(
                "target.meta.flag",
                @core.MatchOp::eq(Json::boolean(false)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "peer_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffEmpPeer",
          property_name: Some("peers"),
          match_exp: Some(
            @core.BoolExp::atom(
              "strength",
              @core.MatchOp::gt(Json::number(3.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let store = @core.Entity::new("DiffStore", properties=[
    @core.Property::string("code", nullable=true),
    @core.Property::int(
      "ord_cnt_m2m",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrder",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::atom(
              "active_cust.tags.label",
              @core.MatchOp::Contains("vip"),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "ord_sum_o2m",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffOrder",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "active_cust.reviews.note",
              @core.MatchOp::Contains("ok"),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "ord_avg_json",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffOrder",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "meta.tag",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "ord_every_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffOrder",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::Not(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("bad")),
                ),
              ),
              @core.BoolExp::atom("note", @core.MatchOp::IsNotNull),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "ord_any_null",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffOrder",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::or_(
              @core.BoolExp::atom("note", @core.MatchOp::IsNull),
              @core.BoolExp::atom(
                "amount",
                @core.MatchOp::ne(Json::number(10.0)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // FilteredRelation over InlineForeignKey (tests canonical_link_id per-edge state!)
    @core.Property::int(
      "paid_ord_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrder",
          property_name: Some("paid_orders"),
          match_exp: Some(
            @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::number(0.0))),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "paid_ord_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffOrder",
          property_name: Some("paid_orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Property(property_name=None) aggregating an InlineForeignKey relation globally
    @core.Property::int(
      "prop_global_rel_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrderStore",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let order = @core.Entity::new("DiffOrder", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::string("note", nullable=true),
    @core.Property::float("amount", nullable=true),
    @core.Property::float("weight", nullable=true),
    @core.Property::json("meta", nullable=true),
    @core.Property::int(
      "host_acust_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffActiveCust",
          property_name: Some("active_cust"),
          match_exp: Some(
            @core.BoolExp::atom(
              "meta.tier",
              @core.MatchOp::eq(Json::string("gold")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "jt_tag_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrderTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "target.vendor.tier",
                @core.MatchOp::eq(Json::string("prime")),
              ),
              @core.BoolExp::atom(
                "weight",
                @core.MatchOp::gt(Json::number(0.0)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "jt_tag_wsum",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "DiffOrderTag",
          property_name: Some("tags"),
          weight_field: "link.weight",
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.label",
              @core.MatchOp::in_([
                Json::string("vip"),
                Json::string("hot"),
                Json::null(),
              ]),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "jt_tag_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffOrderTag",
          property_name: Some("tags"),
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::atom(
                "target.vendor.meta.banned",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "jt_tag_every",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffOrderTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.score",
              @core.MatchOp::gte(Json::number(1.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "jt_tag_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffOrderTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.rank",
              @core.MatchOp::gt(Json::number(1.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "heavy_tag_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffHeavyOrderTag",
          property_name: Some("heavy_tags"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.label",
              @core.MatchOp::ne(Json::string("bad")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let high_order = @core.Entity::filtered(
    "DiffHighOrder",
    base_entity="DiffOrder",
    match_exp=@core.BoolExp::atom(
      "amount",
      @core.MatchOp::gte(Json::number(20.0)),
    ),
  )
  let note_a = @core.Entity::new("DiffNoteA", properties=[
    @core.Property::string("body", nullable=true),
    @core.Property::float("pts", nullable=true),
  ])
  let note_b = @core.Entity::new("DiffNoteB", properties=[
    @core.Property::string("body", nullable=true),
    @core.Property::float("pts", nullable=true),
  ])
  let all_notes = @core.Entity::merged(
    "DiffAllNotes",
    input_entities=["DiffNoteA", "DiffNoteB"],
    common_properties=[
      @core.Property::string("body", nullable=true),
      @core.Property::float("pts", nullable=true),
    ],
  )

  let relations = [
    @core.Relation::new(
      name=Some("DiffTagVendor"),
      source="DiffTag",
      source_property="vendor",
      target="DiffVendor",
      target_property="tags",
      cardinality=@core.Cardinality::ManyToOne,
    ),
    @core.Relation::new(
      name=Some("DiffOrderStore"),
      source="DiffOrder",
      source_property="store",
      target="DiffStore",
      target_property="orders",
      cardinality=@core.Cardinality::ManyToOne,
    ),
    @core.Relation::filtered(
      name="DiffPaidOrderStore",
      base_relation="DiffOrderStore",
      source="DiffOrder",
      source_property="paid_store",
      target="DiffStore",
      target_property="paid_orders",
      cardinality=@core.Cardinality::ManyToOne,
      match_exp=@core.BoolExp::atom(
        "source.status",
        @core.MatchOp::eq(Json::string("paid")),
      ),
    ),
    @core.Relation::new(
      name=Some("DiffOrderActiveCust"),
      source="DiffOrder",
      source_property="active_cust",
      target="DiffActiveCust",
      target_property="orders",
      cardinality=@core.Cardinality::ManyToOne,
    ),
    @core.Relation::new(
      name=Some("DiffActiveCustTag"),
      source="DiffActiveCust",
      source_property="tags",
      target="DiffTag",
      target_property="active_custs",
      cardinality=@core.Cardinality::ManyToMany,
    ),
    @core.Relation::new(
      name=Some("DiffReviewActiveCust"),
      source="DiffReview",
      source_property="active_cust",
      target="DiffActiveCust",
      target_property="reviews",
      cardinality=@core.Cardinality::ManyToOne,
    ),
    @core.Relation::new(
      name=Some("DiffOrderTag"),
      source="DiffOrder",
      source_property="tags",
      target="DiffTag",
      target_property="orders",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::float("weight", nullable=true)],
    ),
    @core.Relation::new(
      name=Some("DiffOrderBucket"),
      source="DiffOrder",
      source_property="buckets",
      target="DiffBucket",
      target_property="orders",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::float("weight", nullable=true)],
    ),
    @core.Relation::filtered(
      name="DiffHeavyOrderTag",
      base_relation="DiffOrderTag",
      source="DiffOrder",
      source_property="heavy_tags",
      target="DiffTag",
      target_property="heavy_orders",
      cardinality=@core.Cardinality::ManyToMany,
      match_exp=@core.BoolExp::atom(
        "weight",
        @core.MatchOp::gte(Json::number(2.0)),
      ),
    ),
    @core.Relation::new(
      name=Some("DiffEmpManager"),
      source="DiffEmp",
      source_property="manager",
      target="DiffEmp",
      target_property="reports",
      cardinality=@core.Cardinality::ManyToOne,
    ),
    @core.Relation::new(
      name=Some("DiffEmpPeer"),
      source="DiffEmp",
      source_property="peers",
      target="DiffEmp",
      target_property="peers",
      cardinality=@core.Cardinality::ManyToMany,
      is_symmetric=true,
      properties=[@core.Property::float("strength", nullable=true)],
    ),
    @core.Relation::new(
      name=Some("DiffLikeRel"),
      source="DiffCust",
      source_property="liked_tags",
      target="DiffTag",
      target_property="liked_by",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::float("weight", nullable=true)],
    ),
    @core.Relation::new(
      name=Some("DiffStarRel"),
      source="DiffCust",
      source_property="starred_tags",
      target="DiffTag",
      target_property="starred_by",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::float("weight", nullable=true)],
    ),
    @core.Relation::merged(
      name="DiffAllEngage",
      input_relations=["DiffLikeRel", "DiffStarRel"],
      source="DiffCust",
      source_property="engaged_tags",
      target="DiffTag",
      target_property="engaged_by",
      cardinality=@core.Cardinality::ManyToMany,
      common_properties=[@core.Property::float("weight", nullable=true)],
    ),
  ]

  let dicts = [
    @core.RealDictionary::new(
      "g_ord_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrder",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "meta.tag",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_ord_sum_nested",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffOrder",
          property_name: None,
          value_field: "amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "active_cust.tags.meta.badge",
              @core.MatchOp::eq(Json::string("star")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_ord_avg",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffOrder",
          property_name: None,
          value_field: "amount",
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::or_(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("bad")),
                ),
                @core.BoolExp::atom("status", @core.MatchOp::IsNull),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_ord_every",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffOrder",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("amount", @core.MatchOp::gte(Json::number(0.0))),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_ord_any",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffOrder",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("note", @core.MatchOp::EndsWith("!")),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_high_ord_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffHighOrder",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_merged_note_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffAllNotes",
          property_name: None,
          value_field: "pts",
          match_exp: Some(
            @core.BoolExp::atom("body", @core.MatchOp::Contains("go")),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_inline_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrderStore",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_inline_src_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffOrderActiveCust",
          property_name: None,
          value_field: "source.amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.meta.tier",
              @core.MatchOp::eq(Json::string("gold")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_frel_inline_avg",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "DiffPaidOrderStore",
          property_name: None,
          value_field: "source.amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_jt_pure_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DiffOrderTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("weight", @core.MatchOp::gte(Json::number(2.0))),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_jt_target_wsum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "DiffOrderTag",
          property_name: None,
          weight_field: "link.weight",
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.tier",
              @core.MatchOp::eq(Json::string("prime")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_frel_jt_every",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "DiffHeavyOrderTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "source.status",
                @core.MatchOp::ne(Json::string("bad")),
              ),
              @core.BoolExp::atom("target.label", @core.MatchOp::IsNotNull),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_merged_any",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "DiffAllEngage",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "source.active",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "target.price",
                @core.MatchOp::gt(Json::number(5.0)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_rel_merged_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffAllEngage",
          property_name: None,
          value_field: "weight",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_agg_over_agg_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "DiffStore",
          property_name: None,
          value_field: "ord_sum_o2m",
          match_exp: Some(
            @core.BoolExp::atom(
              "ord_cnt_m2m",
              @core.MatchOp::gte(Json::number(1.0)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  let abort_interaction = @core.Interaction::new(
    name="DiffAbortTx",
    action=@core.Action::new("diff_abort_tx"),
  )
  // One write each; op 14 of the sweep dispatches all three in one business transaction.
  let set_link_weight = @core.Interaction::new(
    name="DiffSetLinkWeight",
    action=@core.Action::new("diff_set_link_weight"),
  )
  let set_tag_price = @core.Interaction::new(
    name="DiffSetTagPrice",
    action=@core.Action::new("diff_set_tag_price"),
  )
  let set_cust_active = @core.Interaction::new(
    name="DiffSetCustActive",
    action=@core.Action::new("diff_set_cust_active"),
  )

  @core.Schema::new(
    entities=[
      vendor, cust, active_cust, tag, bucket, review, emp, store, order, high_order,
      note_a, note_b, all_notes,
    ],
    relations~,
    dictionaries=dicts,
    interactions=[
      abort_interaction, set_link_weight, set_tag_price, set_cust_active,
    ],
  )
}

///|
/// Runs one deterministic seed of the Aggregation Differential Full-Recompute Oracle
/// Sweeper, mutating across all bindings/views/JSON/nested/self-ref/single-tx-multi-write/
/// rollback paths and reconciling every step against an independent fresh-DB full-recompute oracle.
async fn run_m01_agg_diff_oracle_seed(
  seed : Int32,
  steps : Int32,
  main_drv : &@driver.DatabaseDriver,
  oracle_backend : OracleBackend,
) -> Unit raise Error {
  let rng = AggDiffRng::new(seed)
  let schema = build_m01_differential_oracle_schema()
  let traces = @computations.ExecutionTraceBook::new()
  let reg = @computations.builtin_computation_registry(
    schema,
    tracer=Some(traces),
  )
  let ctrl = @runtime.Controller::new(schema, main_drv, registry=reg)
  ctrl.register_action("DiffAbortTx", async fn(wctx, _ictx) {
    // Perform real writes that fire aggregations and mutate internal _RealDictionary_ states,
    // then abort so the transaction rolls back completely!
    let _ = wctx.create_fact(
      "DiffOrder",
      Map([
        ("status", @driver.SqlValue::Text("paid")),
        ("note", @driver.SqlValue::Text("vip!")),
        ("amount", @driver.SqlValue::Float(999.0)),
        ("weight", @driver.SqlValue::Float(9.0)),
        ("meta", @driver.SqlValue::Text("{\"tag\":\"vip\"}")),
      ]),
    )
    raise @runtime.RuntimeError::ActionFailed(
      interaction="DiffAbortTx",
      message="intentional rollback check",
    )
  })
  ctrl.register_action("DiffSetLinkWeight", async fn(wctx, ictx) {
    let _ = wctx.update_relation(
      "DiffOrderTag",
      ictx.payload.get("id").unwrap().as_text().unwrap(),
      Map([("weight", ictx.payload.get("value").unwrap())]),
    )
  })
  ctrl.register_action("DiffSetTagPrice", async fn(wctx, ictx) {
    let _ = wctx.update_fact(
      "DiffTag",
      @storage.MatchExp::Eq("id", ictx.payload.get("id").unwrap()),
      Map([("price", ictx.payload.get("value").unwrap())]),
    )
  })
  ctrl.register_action("DiffSetCustActive", async fn(wctx, ictx) {
    let _ = wctx.update_fact(
      "DiffCust",
      @storage.MatchExp::Eq("id", ictx.payload.get("id").unwrap()),
      Map([("active", ictx.payload.get("value").unwrap())]),
    )
  })
  ctrl.setup()

  let dict_names = [
    "g_ord_cnt", "g_ord_sum_nested", "g_ord_avg", "g_ord_every", "g_ord_any", "g_high_ord_cnt",
    "g_merged_note_sum", "g_rel_inline_cnt", "g_rel_inline_src_sum", "g_rel_frel_inline_avg",
    "g_rel_jt_pure_cnt", "g_rel_jt_target_wsum", "g_rel_frel_jt_every", "g_rel_merged_any",
    "g_rel_merged_sum", "g_agg_over_agg_sum",
  ]
  let entity_props : Array[(String, Array[String])] = [
    ("DiffBucket", ["rev_order_cnt", "rev_order_avg", "rev_order_any"]),
    (
      "DiffEmp",
      [
        "mgr_cnt", "mgr_sum", "mgr_every_ne", "mgr_any", "rep_cnt", "rep_avg", "rep_wsum",
        "rep_every", "peer_cnt", "peer_wsum", "peer_every_ne", "peer_any",
      ],
    ),
    (
      "DiffStore",
      [
        "ord_cnt_m2m", "ord_sum_o2m", "ord_avg_json", "ord_every_ne", "ord_any_null",
        "paid_ord_cnt", "paid_ord_sum", "prop_global_rel_cnt",
      ],
    ),
    (
      "DiffOrder",
      [
        "host_acust_cnt", "jt_tag_cnt", "jt_tag_wsum", "jt_tag_avg", "jt_tag_every",
        "jt_tag_any", "heavy_tag_cnt",
      ],
    ),
  ]

  let raw_ops : Array[RawFactOp] = []
  let vendor_ids : Array[String] = []
  let cust_ids : Array[String] = []
  let cust_active : Map[String, Bool] = Map([])
  let tag_ids : Array[String] = []
  let bucket_ids : Array[String] = []
  let review_ids : Array[String] = []
  let emp_ids : Array[String] = []
  let store_ids : Array[String] = []
  let order_ids : Array[String] = []
  let note_a_ids : Array[String] = []
  let note_b_ids : Array[String] = []
  // Track live join-table links so we avoid duplicate unique-pair errors and can update/delete cleanly
  let acust_tag_pairs : Array[(String, String)] = []
  let order_tag_links : Array[(String, String, String)] = []
  let order_bucket_links : Array[(String, String, String)] = []
  let peer_links : Array[(String, String, String)] = []
  let like_links : Array[(String, String, String)] = []
  let star_links : Array[(String, String, String)] = []

  let has_pair = fn(
    pairs : Array[(String, String)],
    a : String,
    b : String,
  ) -> Bool {
    for p in pairs {
      if p.0 == a && p.1 == b {
        return true
      }
    }
    false
  }
  let has_triple_pair = fn(
    links : Array[(String, String, String)],
    a : String,
    b : String,
    sym : Bool,
  ) -> Bool {
    for l in links {
      if (l.1 == a && l.2 == b) || (sym && l.1 == b && l.2 == a) {
        return true
      }
    }
    false
  }

  let tiers : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("prime"),
    @driver.SqlValue::Text("std"),
    @driver.SqlValue::Null,
  ]
  let ranks : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Int(5L),
    @driver.SqlValue::Null,
  ]
  let v_metas : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("{\"banned\":false}"),
    @driver.SqlValue::Text("{\"banned\":true}"),
    @driver.SqlValue::Text("{}"),
    @driver.SqlValue::Null,
  ]
  let c_metas : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("{\"tier\":\"gold\"}"),
    @driver.SqlValue::Text("{\"tier\":\"std\"}"),
    @driver.SqlValue::Null,
  ]
  let t_labels : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("vip-tag"),
    @driver.SqlValue::Text("vip"),
    @driver.SqlValue::Text("hot"),
    @driver.SqlValue::Text("bad"),
    @driver.SqlValue::Null,
  ]
  let t_metas : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("{\"badge\":\"star\"}"),
    @driver.SqlValue::Text("{\"badge\":\"none\"}"),
    @driver.SqlValue::Null,
  ]
  let o_statuses : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("paid"),
    @driver.SqlValue::Text("bad"),
    @driver.SqlValue::Text("void"),
    @driver.SqlValue::Text("open"),
    @driver.SqlValue::Null,
  ]
  let o_notes : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("vip!"),
    @driver.SqlValue::Text("vip note"),
    @driver.SqlValue::Text("plain!"),
    @driver.SqlValue::Text("plain"),
    @driver.SqlValue::Null,
  ]
  let o_metas : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("{\"tag\":\"vip\"}"),
    @driver.SqlValue::Text("{\"tag\":\"std\"}"),
    @driver.SqlValue::Null,
  ]
  let amounts : Array[@driver.SqlValue] = [
    @driver.SqlValue::Float(-5.0),
    @driver.SqlValue::Float(0.0),
    @driver.SqlValue::Float(10.0),
    @driver.SqlValue::Float(25.5),
    @driver.SqlValue::Float(100.0),
    @driver.SqlValue::Null,
  ]
  let weights : Array[@driver.SqlValue] = [
    @driver.SqlValue::Float(0.0),
    @driver.SqlValue::Float(1.5),
    @driver.SqlValue::Float(2.0),
    @driver.SqlValue::Float(4.0),
    @driver.SqlValue::Null,
  ]
  let emp_names : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("alice-lead"),
    @driver.SqlValue::Text("bob"),
    @driver.SqlValue::Text("carol-lead"),
    @driver.SqlValue::Null,
  ]
  let emp_metas : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("{\"dept\":\"eng\",\"flag\":true}"),
    @driver.SqlValue::Text("{\"dept\":\"ops\",\"flag\":false}"),
    @driver.SqlValue::Null,
  ]
  let salaries : Array[@driver.SqlValue] = [
    @driver.SqlValue::Float(30.0),
    @driver.SqlValue::Float(80.0),
    @driver.SqlValue::Float(600.0),
    @driver.SqlValue::Null,
  ]
  let levels : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Int(6L),
    @driver.SqlValue::Null,
  ]

  let do_create = async fn(
    ent : String,
    fields : Map[String, @driver.SqlValue],
  ) -> String raise Error {
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(ent, clone_field_map(fields))
    let id = rec.id().unwrap()
    let rf = clone_field_map(fields)
    rf.set("id", @driver.SqlValue::Text(id))
    raw_ops.push(RawFactOp::CreateEntity(ent, rf))
    id
  }
  let do_update = async fn(
    ent : String,
    id : String,
    patch : Map[String, @driver.SqlValue],
  ) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        ent,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
        clone_field_map(patch),
      )
    raw_ops.push(RawFactOp::UpdateEntity(ent, id, clone_field_map(patch)))
  }
  let do_delete = async fn(ent : String, id : String) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .delete_fact(ent, @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)))
    raw_ops.push(RawFactOp::DeleteEntity(ent, id))
  }
  let do_create_rel = async fn(
    rel : String,
    sid : String,
    tid : String,
    props : Map[String, @driver.SqlValue],
  ) -> String raise Error {
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(rel, sid, tid, properties=clone_field_map(props))
    let lid = rec.id().unwrap_or("")
    raw_ops.push(
      RawFactOp::CreateRel(rel, lid, sid, tid, clone_field_map(props)),
    )
    lid
  }
  let do_update_rel = async fn(
    rel : String,
    lid : String,
    patch : Map[String, @driver.SqlValue],
  ) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_relation(rel, lid, clone_field_map(patch))
    raw_ops.push(RawFactOp::UpdateRel(rel, lid, clone_field_map(patch)))
  }
  let do_delete_rel = async fn(
    rel : String,
    sid : String,
    tid : String,
  ) -> Unit raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .delete_relation(rel, sid, tid)
    raw_ops.push(RawFactOp::DeleteRel(rel, sid, tid))
  }

  // Seed a small initial base graph (2 vendors, 2 active custs, 2 tags, 2 stores, 2 emps, 2 orders, 1 review, 2 notes)
  for _i = 0; _i < 2; _i = _i + 1 {
    vendor_ids.push(
      do_create(
        "DiffVendor",
        Map([
          ("tier", rng.pick(tiers)),
          ("rank", rng.pick(ranks)),
          ("meta", rng.pick(v_metas)),
        ]),
      ),
    )
    let cid = do_create(
      "DiffCust",
      Map([
        ("name", @driver.SqlValue::Text("c" + _i.to_string())),
        ("active", @driver.SqlValue::Bool(true)),
        ("credit", @driver.SqlValue::Float(100.0)),
        ("meta", rng.pick(c_metas)),
      ]),
    )
    cust_ids.push(cid)
    cust_active.set(cid, true)
    store_ids.push(
      do_create(
        "DiffStore",
        Map([("code", @driver.SqlValue::Text("S" + _i.to_string()))]),
      ),
    )
    bucket_ids.push(
      do_create(
        "DiffBucket",
        Map([("code", @driver.SqlValue::Text("B" + _i.to_string()))]),
      ),
    )
    tag_ids.push(
      do_create(
        "DiffTag",
        Map([
          ("label", rng.pick(t_labels)),
          ("score", rng.pick(ranks)),
          ("price", rng.pick(amounts)),
          ("meta", rng.pick(t_metas)),
          ("vendor", @driver.SqlValue::Text(rng.pick(vendor_ids))),
        ]),
      ),
    )
  }
  for _i = 0; _i < 2; _i = _i + 1 {
    let mgr_val : @driver.SqlValue = if emp_ids.length() > 0 &&
      rng.next_int(2) == 0 {
      @driver.SqlValue::Text(rng.pick(emp_ids))
    } else {
      @driver.SqlValue::Null
    }
    emp_ids.push(
      do_create(
        "DiffEmp",
        Map([
          ("name", rng.pick(emp_names)),
          ("active", @driver.SqlValue::Bool(rng.next_int(2) == 0)),
          ("salary", rng.pick(salaries)),
          ("level", rng.pick(levels)),
          ("meta", rng.pick(emp_metas)),
          ("manager", mgr_val),
        ]),
      ),
    )
    order_ids.push(
      do_create(
        "DiffOrder",
        Map([
          ("status", rng.pick(o_statuses)),
          ("note", rng.pick(o_notes)),
          ("amount", rng.pick(amounts)),
          ("weight", rng.pick(weights)),
          (
            "meta",
            if _i == 0 {
              @driver.SqlValue::Text("{\"tag\":\"vip\"}")
            } else {
              rng.pick(o_metas)
            },
          ),
          ("store", @driver.SqlValue::Text(rng.pick(store_ids))),
          ("active_cust", @driver.SqlValue::Text(rng.pick(cust_ids))),
        ]),
      ),
    )
  }
  review_ids.push(
    do_create(
      "DiffReview",
      Map([
        ("note", @driver.SqlValue::Text("ok great")),
        ("rating", @driver.SqlValue::Int(5L)),
        ("active_cust", @driver.SqlValue::Text(cust_ids[0])),
      ]),
    ),
  )
  let _ = do_create_rel("DiffActiveCustTag", cust_ids[0], tag_ids[0], Map([]))
  acust_tag_pairs.push((cust_ids[0], tag_ids[0]))
  let ot_id0 = do_create_rel(
    "DiffOrderTag",
    order_ids[0],
    tag_ids[0],
    Map([("weight", @driver.SqlValue::Float(2.5))]),
  )
  order_tag_links.push((ot_id0, order_ids[0], tag_ids[0]))
  let ob_id0 = do_create_rel(
    "DiffOrderBucket",
    order_ids[0],
    bucket_ids[0],
    Map([("weight", @driver.SqlValue::Float(2.5))]),
  )
  order_bucket_links.push((ob_id0, order_ids[0], bucket_ids[0]))
  let p_id0 = do_create_rel(
    "DiffEmpPeer",
    emp_ids[0],
    emp_ids[1],
    Map([("strength", @driver.SqlValue::Float(3.0))]),
  )
  peer_links.push((p_id0, emp_ids[0], emp_ids[1]))
  let lk0 = do_create_rel(
    "DiffLikeRel",
    cust_ids[0],
    tag_ids[0],
    Map([("weight", @driver.SqlValue::Float(4.0))]),
  )
  like_links.push((lk0, cust_ids[0], tag_ids[0]))
  note_a_ids.push(
    do_create(
      "DiffNoteA",
      Map([
        ("body", @driver.SqlValue::Text("go fast")),
        ("pts", @driver.SqlValue::Float(10.0)),
      ]),
    ),
  )

  let verify_step = async fn(
    step_idx : Int32,
    action_desc : String,
  ) -> Unit raise Error {
    let label = "seed=" +
      seed.to_string() +
      " step=" +
      step_idx.to_string() +
      " (" +
      action_desc +
      ")"
    with_replayed_oracle(oracle_backend, schema, raw_ops, async fn(ora) {
      reconcile_controllers(ctrl, ora, dict_names, entity_props, label)
    })
  }

  verify_step(0, "initial_seed")

  let pick_active_cust_or_null = fn(
    allow_null_quarter : Bool,
  ) -> @driver.SqlValue {
    let active_list : Array[String] = []
    for cid in cust_ids {
      if cust_active.get(cid).unwrap_or(false) {
        active_list.push(cid)
      }
    }
    if active_list.length() == 0 || (allow_null_quarter && rng.next_int(4) == 0) {
      @driver.SqlValue::Null
    } else {
      @driver.SqlValue::Text(rng.pick(active_list))
    }
  }

  for step = 1; step <= steps; step = step + 1 {
    let op_kind = rng.next_int(17)
    let mut desc = ""
    if op_kind == 0 {
      // Flip DiffCust.active (intermediate FilteredEntity entry/exit!) & meta JSON
      let cid = rng.pick(cust_ids)
      let next_act = !cust_active.get(cid).unwrap_or(true)
      cust_active.set(cid, next_act)
      do_update(
        "DiffCust",
        cid,
        Map([
          ("active", @driver.SqlValue::Bool(next_act)),
          ("meta", rng.pick(c_metas)),
        ]),
      )
      desc = "flip_cust_active_" + next_act.to_string()
    } else if op_kind == 1 {
      // Update DiffVendor (2-hop nested & relation+JSON)
      let vid = rng.pick(vendor_ids)
      do_update(
        "DiffVendor",
        vid,
        Map([
          ("tier", rng.pick(tiers)),
          ("rank", rng.pick(ranks)),
          ("meta", rng.pick(v_metas)),
        ]),
      )
      desc = "update_vendor"
    } else if op_kind == 2 {
      // Update DiffTag (including FK rebind to vendor + JSON meta)
      let tid = rng.pick(tag_ids)
      let new_v : @driver.SqlValue = if rng.next_int(4) == 0 {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Text(rng.pick(vendor_ids))
      }
      do_update(
        "DiffTag",
        tid,
        Map([
          ("label", rng.pick(t_labels)),
          ("score", rng.pick(ranks)),
          ("price", rng.pick(amounts)),
          ("meta", rng.pick(t_metas)),
          ("vendor", new_v),
        ]),
      )
      desc = "update_tag_and_vendor_fk"
    } else if op_kind == 3 {
      // Create new DiffOrder (tests Create across Unbound, FilteredEntity, InlineFkChild, InlineFkHost, UnboundRelation)
      let st_val : @driver.SqlValue = if rng.next_int(4) == 0 {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Text(rng.pick(store_ids))
      }
      let ac_val = pick_active_cust_or_null(true)
      let oid = do_create(
        "DiffOrder",
        Map([
          ("status", rng.pick(o_statuses)),
          ("note", rng.pick(o_notes)),
          ("amount", rng.pick(amounts)),
          ("weight", rng.pick(weights)),
          ("meta", rng.pick(o_metas)),
          ("store", st_val),
          ("active_cust", ac_val),
        ]),
      )
      order_ids.push(oid)
      desc = "create_order"
    } else if op_kind == 4 && order_ids.length() > 0 {
      // Update DiffOrder (including FK rebind on store & active_cust, status, note, amount, JSON meta)
      let oid = rng.pick(order_ids)
      let st_val : @driver.SqlValue = if rng.next_int(4) == 0 {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Text(rng.pick(store_ids))
      }
      let ac_val = pick_active_cust_or_null(true)
      do_update(
        "DiffOrder",
        oid,
        Map([
          ("status", rng.pick(o_statuses)),
          ("note", rng.pick(o_notes)),
          ("amount", rng.pick(amounts)),
          ("meta", rng.pick(o_metas)),
          ("store", st_val),
          ("active_cust", ac_val),
        ]),
      )
      desc = "update_order_and_fk_rebind"
    } else if op_kind == 5 && order_ids.length() > 1 {
      // Delete DiffOrder (removes incident DiffOrderTag links & updates all aggregates)
      let idx = rng.next_int(order_ids.length())
      let oid = order_ids.remove(idx)
      do_delete("DiffOrder", oid)
      let kept : Array[(String, String, String)] = []
      for l in order_tag_links {
        if l.1 != oid {
          kept.push(l)
        }
      }
      order_tag_links.clear()
      for l in kept {
        order_tag_links.push(l)
      }
      let kept_b : Array[(String, String, String)] = []
      for l in order_bucket_links {
        if l.1 != oid {
          kept_b.push(l)
        }
      }
      order_bucket_links.clear()
      for l in kept_b {
        order_bucket_links.push(l)
      }
      desc = "delete_order"
    } else if op_kind == 6 && order_ids.length() > 0 {
      // Create or Update or Delete DiffOrderTag / DiffOrderBucket (forward + reverse JoinTable links)
      let oid = rng.pick(order_ids)
      if rng.next_int(3) == 0 {
        let bid = rng.pick(bucket_ids)
        if !has_triple_pair(order_bucket_links, oid, bid, false) {
          let lid = do_create_rel(
            "DiffOrderBucket",
            oid,
            bid,
            Map([("weight", rng.pick(weights))]),
          )
          order_bucket_links.push((lid, oid, bid))
          desc = "create_order_bucket_link"
        } else if order_bucket_links.length() > 0 {
          let idx = rng.next_int(order_bucket_links.length())
          let (lid, s, t) = order_bucket_links[idx]
          if rng.next_int(2) == 0 {
            do_update_rel(
              "DiffOrderBucket",
              lid,
              Map([("weight", rng.pick(weights))]),
            )
            desc = "update_order_bucket_weight"
          } else {
            let _ = order_bucket_links.remove(idx)
            do_delete_rel("DiffOrderBucket", s, t)
            desc = "delete_order_bucket_link"
          }
        }
      } else {
        let tid = rng.pick(tag_ids)
        if !has_triple_pair(order_tag_links, oid, tid, false) {
          let lid = do_create_rel(
            "DiffOrderTag",
            oid,
            tid,
            Map([("weight", rng.pick(weights))]),
          )
          order_tag_links.push((lid, oid, tid))
          desc = "create_order_tag_link"
        } else if order_tag_links.length() > 0 {
          let idx = rng.next_int(order_tag_links.length())
          let (lid, s, t) = order_tag_links[idx]
          if rng.next_int(2) == 0 {
            do_update_rel(
              "DiffOrderTag",
              lid,
              Map([("weight", rng.pick(weights))]),
            )
            desc = "update_order_tag_weight"
          } else {
            let _ = order_tag_links.remove(idx)
            do_delete_rel("DiffOrderTag", s, t)
            desc = "delete_order_tag_link"
          }
        }
      }
    } else if op_kind == 7 {
      // Mutate DiffEmp including self-loop manager = self & manager rebind
      let eid = rng.pick(emp_ids)
      let mgr_val : @driver.SqlValue = match rng.next_int(4) {
        0 => @driver.SqlValue::Null
        1 => @driver.SqlValue::Text(eid) // explicit self-loop!
        _ => @driver.SqlValue::Text(rng.pick(emp_ids))
      }
      do_update(
        "DiffEmp",
        eid,
        Map([
          ("name", rng.pick(emp_names)),
          ("active", @driver.SqlValue::Bool(rng.next_int(2) == 0)),
          ("salary", rng.pick(salaries)),
          ("level", rng.pick(levels)),
          ("meta", rng.pick(emp_metas)),
          ("manager", mgr_val),
        ]),
      )
      desc = "update_emp_self_ref"
    } else if op_kind == 8 {
      // Mutate symmetric DiffEmpPeer
      let a = rng.pick(emp_ids)
      let b = rng.pick(emp_ids)
      if !has_triple_pair(peer_links, a, b, true) {
        let lid = do_create_rel(
          "DiffEmpPeer",
          a,
          b,
          Map([("strength", rng.pick(weights))]),
        )
        peer_links.push((lid, a, b))
        desc = "create_sym_peer"
      } else if peer_links.length() > 0 {
        let idx = rng.next_int(peer_links.length())
        let (lid, s, t) = peer_links[idx]
        if rng.next_int(2) == 0 {
          do_update_rel(
            "DiffEmpPeer",
            lid,
            Map([("strength", rng.pick(weights))]),
          )
          desc = "update_sym_peer"
        } else {
          let _ = peer_links.remove(idx)
          do_delete_rel("DiffEmpPeer", s, t)
          desc = "delete_sym_peer"
        }
      }
    } else if op_kind == 9 {
      // Mutate DiffReview (2-hop o2m leaf under intermediate FilteredEntity)
      if review_ids.length() > 0 && rng.next_int(2) == 0 {
        let rid = rng.pick(review_ids)
        let n_val : @driver.SqlValue = if rng.next_int(2) == 0 {
          @driver.SqlValue::Text("ok!")
        } else {
          @driver.SqlValue::Text("nope")
        }
        do_update(
          "DiffReview",
          rid,
          Map([
            ("note", n_val),
            ("active_cust", pick_active_cust_or_null(false)),
          ]),
        )
        desc = "update_review"
      } else {
        let rid = do_create(
          "DiffReview",
          Map([
            ("note", @driver.SqlValue::Text("ok new")),
            ("rating", @driver.SqlValue::Int(4L)),
            ("active_cust", pick_active_cust_or_null(false)),
          ]),
        )
        review_ids.push(rid)
        desc = "create_review"
      }
    } else if op_kind == 10 {
      // Mutate DiffActiveCustTag (only create when cust is currently active!)
      let cid = rng.pick(cust_ids)
      let tid = rng.pick(tag_ids)
      if cust_active.get(cid).unwrap_or(false) &&
        !has_pair(acust_tag_pairs, cid, tid) {
        let _ = do_create_rel("DiffActiveCustTag", cid, tid, Map([]))
        acust_tag_pairs.push((cid, tid))
        desc = "create_acust_tag"
      } else if acust_tag_pairs.length() > 0 {
        let idx = rng.next_int(acust_tag_pairs.length())
        let (c, t) = acust_tag_pairs.remove(idx)
        do_delete_rel("DiffActiveCustTag", c, t)
        desc = "delete_acust_tag"
      }
    } else if op_kind == 11 {
      // Mutate MergedEntity inputs (DiffNoteA / DiffNoteB -> DiffAllNotes)
      if rng.next_int(2) == 0 {
        let body_val : @driver.SqlValue = if rng.next_int(2) == 0 {
          @driver.SqlValue::Text("go now")
        } else {
          @driver.SqlValue::Text("stop")
        }
        if rng.next_int(2) == 0 {
          note_a_ids.push(
            do_create(
              "DiffNoteA",
              Map([("body", body_val), ("pts", rng.pick(amounts))]),
            ),
          )
          desc = "create_note_a"
        } else {
          note_b_ids.push(
            do_create(
              "DiffNoteB",
              Map([("body", body_val), ("pts", rng.pick(amounts))]),
            ),
          )
          desc = "create_note_b"
        }
      } else if note_a_ids.length() > 0 {
        let nid = rng.pick(note_a_ids)
        do_update("DiffNoteA", nid, Map([("pts", rng.pick(amounts))]))
        desc = "update_note_a"
      } else if note_b_ids.length() > 0 {
        let nid = note_b_ids.remove(0)
        do_delete("DiffNoteB", nid)
        desc = "delete_note_b"
      }
    } else if op_kind == 12 {
      // Mutate MergedRelation inputs (DiffLikeRel / DiffStarRel -> DiffAllEngage)
      let cid = rng.pick(cust_ids)
      let tid = rng.pick(tag_ids)
      if rng.next_int(2) == 0 {
        if !has_triple_pair(like_links, cid, tid, false) {
          let lid = do_create_rel(
            "DiffLikeRel",
            cid,
            tid,
            Map([("weight", rng.pick(weights))]),
          )
          like_links.push((lid, cid, tid))
          desc = "create_like_rel"
        } else if like_links.length() > 0 {
          let idx = rng.next_int(like_links.length())
          let (_lid, s, t) = like_links.remove(idx)
          do_delete_rel("DiffLikeRel", s, t)
          desc = "delete_like_rel"
        }
      } else if !has_triple_pair(star_links, cid, tid, false) {
        let lid = do_create_rel(
          "DiffStarRel",
          cid,
          tid,
          Map([("weight", rng.pick(weights))]),
        )
        star_links.push((lid, cid, tid))
        desc = "create_star_rel"
      } else if star_links.length() > 0 {
        let idx = rng.next_int(star_links.length())
        let (lid, _s, _t) = star_links[idx]
        do_update_rel("DiffStarRel", lid, Map([("weight", rng.pick(weights))]))
        desc = "update_star_rel"
      }
    } else if op_kind == 13 && order_ids.length() > 0 {
      // Exercise relation write API directly on InlineForeignKey relation DiffOrderStore
      let oid = rng.pick(order_ids)
      let sid = rng.pick(store_ids)
      if rng.next_int(2) == 0 {
        let _ = do_create_rel("DiffOrderStore", oid, sid, Map([]))
        desc = "create_inline_rel_order_store"
      } else {
        do_delete_rel("DiffOrderStore", oid, sid)
        desc = "delete_inline_rel_order_store"
      }
    } else if op_kind == 14 && order_tag_links.length() > 0 {
      // Single-transaction multi-write: update link weight + target price + cust active in ONE business transaction!
      let (lid, _oid, tid) = rng.pick(order_tag_links)
      let cid = rng.pick(cust_ids)
      let next_act = !cust_active.get(cid).unwrap_or(true)
      let new_w = rng.pick(weights)
      let new_p = rng.pick(amounts)
      let _ = ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::default(),
        async fn(bt) {
          for
            w in [
              ("DiffSetLinkWeight", lid, new_w),
              ("DiffSetTagPrice", tid, new_p),
              ("DiffSetCustActive", cid, @driver.SqlValue::Bool(next_act)),
            ] {
            let _ = bt.dispatch(
              w.0,
              @runtime.InteractionContext::new(
                payload=Map([
                  ("id", @driver.SqlValue::Text(w.1)),
                  ("value", w.2),
                ]),
              ),
            )
          }
        },
      )
      cust_active.set(cid, next_act)
      raw_ops.push(
        RawFactOp::UpdateRel("DiffOrderTag", lid, Map([("weight", new_w)])),
      )
      raw_ops.push(
        RawFactOp::UpdateEntity("DiffTag", tid, Map([("price", new_p)])),
      )
      raw_ops.push(
        RawFactOp::UpdateEntity(
          "DiffCust",
          cid,
          Map([("active", @driver.SqlValue::Bool(next_act))]),
        ),
      )
      desc = "single_tx_multi_write_link_target_cust"
    } else if op_kind == 15 {
      // Rolled-back transaction: dispatch failing action -> MUST NOT leak into derived values or _RealDictionary_!
      let mut aborted = false
      try {
        let res = ctrl.dispatch(
          "DiffAbortTx",
          @runtime.InteractionContext::new(),
        )
        if res.error is Some(_) {
          aborted = true
        }
      } catch {
        @runtime.RuntimeError::ActionFailed(..) => aborted = true
        err => raise err
      }
      if !aborted {
        fail("expected DiffAbortTx to fail and roll back")
      }
      desc = "rolled_back_tx"
      // Pure local JSON update on DiffOrder.meta (tests local JSON dot-path tracking inside random sweep)
    } else if order_ids.length() > 0 {
      let oid = rng.pick(order_ids)
      do_update("DiffOrder", oid, Map([("meta", rng.pick(o_metas))]))
      desc = "update_order_local_json"
    } else {
      desc = "noop"
    }
    if desc.length() > 0 && desc != "noop" {
      verify_step(step, desc)
    }
  }

  // Assert strict Incremental execution actually ran for pure incremental aggregates during the sweep!
  let pure_inc_ids = [
    "global:g_rel_inline_cnt", "global:g_rel_jt_pure_cnt", "global:g_rel_merged_sum",
    "global:g_ord_cnt",
  ]
  for pid in pure_inc_ids {
    match traces.get(pid) {
      Some(tr) => {
        if tr.incremental_count() <= 0 {
          fail(
            "seed=" +
            seed.to_string() +
            ": expected incremental_count > 0 for " +
            pid +
            ", got 0",
          )
        }
        if tr.full_recompute_count() > 1 {
          fail(
            "seed=" +
            seed.to_string() +
            ": pure incremental handle " +
            pid +
            " unexpectedly ran full_recompute_count=" +
            tr.full_recompute_count().to_string(),
          )
        }
      }
      None => fail("missing trace for " + pid)
    }
  }
}

///|
async test "Aggregation Differential Full-Recompute Oracle Sweeper (all bindings x 6 operators x 13 MatchOps x views/JSON/nested/self-ref/tx-rollback) on SQLite" {
  for seed = 1; seed <= 8; seed = seed + 1 {
    let main_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    defer @async.protect_from_cancel(async fn() { main_drv.close() })
    run_m01_agg_diff_oracle_seed(
      seed,
      25,
      main_drv,
      OracleBackend::FreshMemorySqlite,
    )
  }
}

///|
async test "Aggregation Differential Full-Recompute Oracle Sweeper (all bindings x 6 operators x 13 MatchOps x views/JSON/nested/self-ref/tx-rollback) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_m01_diff_main", async fn(main_pg) {
    @driver.with_isolated_pg_db("q04_m01_diff_oracle", async fn(ora_pg) {
      let main_db : &@driver.DatabaseDriver = main_pg
      let ora_db : &@driver.DatabaseDriver = ora_pg
      for seed = 1; seed <= 4; seed = seed + 1 {
        let _ = main_db.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
        let _ = main_db.execute("CREATE SCHEMA public", [])
        run_m01_agg_diff_oracle_seed(
          seed,
          20,
          main_db,
          OracleBackend::ResetPg(ora_db),
        )
      }
    })
  })
}

///|
/// Scenario 2: Verifies local JSON dot-path predicates `meta.tag` across all 6
/// aggregation operators and all 4 bindings `Unbound`, `InlineFkChild`, `InlineFkHost`,
/// `JoinTableLink`, asserting `Update` of `meta` does NOT `Skip` and matches fresh-DB oracle).
async fn run_c10_n04_2_local_json_scenario(
  drv : &@driver.DatabaseDriver,
  oracle_backend : OracleBackend,
) -> Unit raise Error {
  let json_vip = @core.BoolExp::atom(
    "meta.tag",
    @core.MatchOp::eq(Json::string("vip")),
  )
  let json_score_gt = @core.BoolExp::atom(
    "meta.nested.score",
    @core.MatchOp::gt(Json::number(10.0)),
  )
  let jt_target_json = @core.BoolExp::atom(
    "target.meta.tag",
    @core.MatchOp::eq(Json::string("vip")),
  )
  let jt_link_json = @core.BoolExp::atom(
    "link_meta.flag",
    @core.MatchOp::eq(Json::boolean(true)),
  )

  let parent = @core.Entity::new("JParent", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "cnt_json",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "JItem",
          property_name: Some("items"),
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "sum_json",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "JItem",
          property_name: Some("items"),
          value_field: "amount",
          match_exp: Some(json_vip),
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "avg_json_val",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "JItem",
          property_name: Some("items"),
          value_field: "meta.nested.score",
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_json",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "JItem",
          property_name: Some("items"),
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_json",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "JItem",
          property_name: Some("items"),
          match_exp: Some(json_score_gt),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "jt_cnt_tjson",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "JParentTag",
          property_name: Some("tags"),
          match_exp: Some(jt_target_json),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "jt_cnt_ljson",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "JParentTag",
          property_name: Some("tags"),
          match_exp: Some(jt_link_json),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let item = @core.Entity::new("JItem", properties=[
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
    @core.Property::json("meta", nullable=true),
    @core.Property::string("note", nullable=true),
    @core.Property::boolean(
      "host_tag_vip",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "JTag",
          property_name: Some("primary_tag"),
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let tag = @core.Entity::new("JTag", properties=[
    @core.Property::json("meta", nullable=true),
  ])

  let r_item_parent = @core.Relation::new(
    name=Some("JItemParent"),
    source="JItem",
    source_property="parent",
    target="JParent",
    target_property="items",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_item_tag = @core.Relation::new(
    name=Some("JItemPrimaryTag"),
    source="JItem",
    source_property="primary_tag",
    target="JTag",
    target_property="primary_items",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_parent_tag = @core.Relation::new(
    name=Some("JParentTag"),
    source="JParent",
    source_property="tags",
    target="JTag",
    target_property="parents",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::json("link_meta", nullable=true)],
  )

  let dicts = [
    @core.RealDictionary::new(
      "g_cnt_json",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "JItem",
          property_name: None,
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_wsum_json",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "JItem",
          property_name: None,
          weight_field: "weight",
          value_field: "amount",
          match_exp: Some(json_vip),
          attribute_query: ["weight", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_json",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "JItem",
          property_name: None,
          match_exp: Some(json_vip),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_json",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "JItem",
          property_name: None,
          match_exp: Some(json_score_gt),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[parent, item, tag],
    relations=[r_item_parent, r_item_tag, r_parent_tag],
    dictionaries=dicts,
  )
  let traces = @computations.ExecutionTraceBook::new()
  let reg = @computations.builtin_computation_registry(
    schema,
    tracer=Some(traces),
  )
  let ctrl = @runtime.Controller::new(schema, drv, registry=reg)
  ctrl.setup()

  let dict_names = ["g_cnt_json", "g_wsum_json", "g_every_json", "g_any_json"]
  let entity_props : Array[(String, Array[String])] = [
    (
      "JParent",
      [
        "cnt_json", "sum_json", "avg_json_val", "every_json", "any_json", "jt_cnt_tjson",
        "jt_cnt_ljson",
      ],
    ),
    ("JItem", ["host_tag_vip"]),
  ]
  let base_entities : Array[(String, Array[String])] = [
    ("JParent", ["name"]),
    ("JTag", ["meta"]),
    ("JItem", ["amount", "weight", "meta", "note", "parent", "primary_tag"]),
  ]
  let join_rels : Array[(String, Array[String])] = [
    ("JParentTag", ["link_meta"]),
  ]

  let check_oracle = async fn(label : String) -> Unit raise Error {
    with_fresh_oracle(oracle_backend, schema, ctrl, base_entities, join_rels, async fn(
      ora,
    ) {
      reconcile_controllers(ctrl, ora, dict_names, entity_props, label)
    })
  }

  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("JParent", Map([("name", @driver.SqlValue::Text("P1"))]))
    .id()
    .unwrap()
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "JTag",
      Map([("meta", @driver.SqlValue::Text("{\"tag\":\"std\"}"))]),
    )
    .id()
    .unwrap()
  let i1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "JItem",
      Map([
        ("amount", @driver.SqlValue::Float(25.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
        (
          "meta",
          @driver.SqlValue::Text("{\"tag\":\"std\",\"nested\":{\"score\":5}}"),
        ),
        ("note", @driver.SqlValue::Text("n1")),
        ("parent", @driver.SqlValue::Text(p1)),
        ("primary_tag", @driver.SqlValue::Text(t1)),
      ]),
    )
    .id()
    .unwrap()
  let link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "JParentTag",
      p1,
      t1,
      properties=Map([("link_meta", @driver.SqlValue::Text("{\"flag\":false}"))]),
    )
  let lid = link.id().unwrap()
  check_oracle("json_step1_init")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_json"),
    Some(@driver.SqlValue::Int(0L)),
    "json_step1 g_cnt_json",
  )

  // Local JSON dot-path critical trigger: update JSON column `meta` from non-matching to matching!
  let tr_g_cnt = traces.get("global:g_cnt_json").unwrap()
  let inc_before = tr_g_cnt.incremental_count()
  let full_before = tr_g_cnt.full_recompute_count()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "JItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1)),
      Map([
        (
          "meta",
          @driver.SqlValue::Text("{\"tag\":\"vip\",\"nested\":{\"score\":20}}"),
        ),
      ]),
    )
  check_oracle("json_step2_update_item_meta_match")
  assert_sql_val_eq(
    ctrl.get_global_value("g_cnt_json"),
    Some(@driver.SqlValue::Int(1L)),
    "json_step2 g_cnt_json",
  )
  // Verify local JSON update used strict O(1) Incremental (NOT Skip and NOT FullRecompute)!
  if tr_g_cnt.incremental_count() <= inc_before {
    fail("N-04(2): expected local JSON update to increment incremental_count")
  }
  if tr_g_cnt.full_recompute_count() != full_before {
    fail("N-04(2): local JSON update must not fall back to full_recompute")
  }

  // Unrelated field update must still Skip
  let inc_mid = tr_g_cnt.incremental_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "JItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1)),
      Map([("note", @driver.SqlValue::Text("n2"))]),
    )
  if tr_g_cnt.incremental_count() != inc_mid {
    fail("unrelated column update should Skip local JSON aggregate")
  }

  // Update JTag.meta (InlineFkHost + JoinTableLink target JSON) and JParentTag.link_meta
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "JTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1)),
      Map([("meta", @driver.SqlValue::Text("{\"tag\":\"vip\"}"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "JParentTag",
      lid,
      Map([("link_meta", @driver.SqlValue::Text("{\"flag\":true}"))]),
    )
  check_oracle("json_step3_update_tag_and_link_meta")

  // Update JItem.meta back to Null (3VL)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "JItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1)),
      Map([("meta", @driver.SqlValue::Null)]),
    )
  check_oracle("json_step4_update_meta_null")
}

///|
/// Scenario 3: Unbound (`Global` and `Property(property_name=None)`)
/// aggregations directly targeting Relations across `JoinTable`, `InlineForeignKey`
/// (`1:1`/`1:n`/`n:1`), `FilteredRelation` (over both `JoinTable` and `InlineForeignKey`),
/// and `MergedRelation`, including `source.*`, `target.*`, `link.*`, nested endpoint paths,
/// and `FilteredEntity` endpoints, across all 6 aggregation operators.
async fn run_c10_d_c8_02_unbound_relations_scenario(
  drv : &@driver.DatabaseDriver,
  oracle_backend : OracleBackend,
) -> Unit raise Error {
  let vendor = @core.Entity::new("URVendor", properties=[
    @core.Property::string("tier", nullable=false),
  ])
  let cust = @core.Entity::new("URCust", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::float("credit", nullable=false),
    @core.Property::boolean("active", nullable=false),
  ])
  let active_cust = @core.Entity::filtered(
    "URActiveCust",
    base_entity="URCust",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let tag = @core.Entity::new("URTag", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::float("price", nullable=false),
  ])
  let order = @core.Entity::new("UROrder", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::float("amount", nullable=false),
  ])
  // Property(property_name=None) mounted on an entity aggregating a relation globally!
  let summary = @core.Entity::new("URSummary", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "prop_inline_rel_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "UROrderCust",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "prop_join_rel_target_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "UROrderTag",
          property_name: None,
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.label",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])

  let r_tag_vendor = @core.Relation::new(
    name=Some("URTagVendor"),
    source="URTag",
    source_property="vendor",
    target="URVendor",
    target_property="tags",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // ManyToOne InlineForeignKey on UROrder.customer
  let r_order_cust = @core.Relation::new(
    name=Some("UROrderCust"),
    source="UROrder",
    source_property="customer",
    target="URCust",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // OneToMany InlineForeignKey on UROrder.owner_cust
  let r_cust_owned = @core.Relation::new(
    name=Some("URCustOwnedOrder"),
    source="URCust",
    source_property="owned_orders",
    target="UROrder",
    target_property="owner_cust",
    cardinality=@core.Cardinality::OneToMany,
  )
  // OneToOne InlineForeignKey on UROrder.active_cust (FilteredEntity endpoint!)
  let r_order_acust = @core.Relation::new(
    name=Some("UROrderActiveCust"),
    source="UROrder",
    source_property="active_cust",
    target="URActiveCust",
    target_property="primary_order",
    cardinality=@core.Cardinality::OneToOne,
  )
  // FilteredRelation over InlineForeignKey (UROrderCust where source.status == "paid")
  let r_paid_order_cust = @core.Relation::filtered(
    name="URPaidOrderCust",
    base_relation="UROrderCust",
    source="UROrder",
    source_property="paid_customer",
    target="URCust",
    target_property="paid_orders",
    cardinality=@core.Cardinality::ManyToOne,
    match_exp=@core.BoolExp::atom(
      "source.status",
      @core.MatchOp::eq(Json::string("paid")),
    ),
  )
  // Physical JoinTable relation with link properties
  let r_order_tag = @core.Relation::new(
    name=Some("UROrderTag"),
    source="UROrder",
    source_property="tags",
    target="URTag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::float("weight", nullable=false),
      @core.Property::string("kind", nullable=false),
    ],
  )
  // FilteredRelation over JoinTable
  let r_heavy_order_tag = @core.Relation::filtered(
    name="URHeavyOrderTag",
    base_relation="UROrderTag",
    source="UROrder",
    source_property="heavy_tags",
    target="URTag",
    target_property="heavy_orders",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "weight",
      @core.MatchOp::gte(Json::number(2.0)),
    ),
  )
  // MergedRelation over two JoinTable input relations
  let r_like = @core.Relation::new(
    name=Some("URCustLikesTag"),
    source="URCust",
    source_property="liked_tags",
    target="URTag",
    target_property="liked_by",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::float("score", nullable=false)],
  )
  let r_save = @core.Relation::new(
    name=Some("URCustSavesTag"),
    source="URCust",
    source_property="saved_tags",
    target="URTag",
    target_property="saved_by",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::float("score", nullable=false)],
  )
  let r_merged_eng = @core.Relation::merged(
    name="URCustEngagesTag",
    input_relations=["URCustLikesTag", "URCustSavesTag"],
    source="URCust",
    source_property="engaged_tags",
    target="URTag",
    target_property="engaged_by",
    cardinality=@core.Cardinality::ManyToMany,
    common_properties=[@core.Property::float("score", nullable=false)],
  )

  let dicts = [
    // 1. Pure JoinTable link-only Count (must be strict Incremental!)
    @core.RealDictionary::new(
      "g_jt_pure_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "UROrderTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot"))),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 2. JoinTable Count with target.* filter (unbound JoinTable Count with target.* filter)
    @core.RealDictionary::new(
      "g_jt_target_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "UROrderTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "target.label",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 3. JoinTable WeightedSummation combining link.weight * target.price with nested target.vendor.tier filter
    @core.RealDictionary::new(
      "g_jt_nested_wsum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "UROrderTag",
          property_name: None,
          weight_field: "link.weight",
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.tier",
              @core.MatchOp::eq(Json::string("prime")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 4. Physical ManyToOne InlineForeignKey Count (pure presence -> strict Incremental!)
    @core.RealDictionary::new(
      "g_inline_m2o_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "UROrderCust",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 5. Physical OneToMany InlineForeignKey Count + target.amount Summation with source.label filter
    @core.RealDictionary::new(
      "g_inline_o2m_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "URCustOwnedOrder",
          property_name: None,
          value_field: "target.amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "source.label",
              @core.MatchOp::eq(Json::string("gold")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 6. Physical OneToOne InlineForeignKey with FilteredEntity endpoint (URActiveCust)
    @core.RealDictionary::new(
      "g_inline_o2o_fview_cnt",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "UROrderActiveCust",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 7. FilteredRelation over InlineForeignKey (URPaidOrderCust) Average over target.credit
    @core.RealDictionary::new(
      "g_frel_inline_avg",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "URPaidOrderCust",
          property_name: None,
          value_field: "target.credit",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 8. FilteredRelation over JoinTable (URHeavyOrderTag) Every(not_empty=true) on target.label == "vip"
    @core.RealDictionary::new(
      "g_frel_jt_every",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "URHeavyOrderTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "target.label",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // 9. MergedRelation pure-link Summation (strict Incremental!)
    @core.RealDictionary::new(
      "g_merged_rel_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "URCustEngagesTag",
          property_name: None,
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // 10. MergedRelation Any with source.label == "gold" AND target.label == "vip"
    @core.RealDictionary::new(
      "g_merged_rel_any",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "URCustEngagesTag",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "source.label",
                @core.MatchOp::eq(Json::string("gold")),
              ),
              @core.BoolExp::atom(
                "target.label",
                @core.MatchOp::eq(Json::string("vip")),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[vendor, cust, active_cust, tag, order, summary],
    relations=[
      r_tag_vendor, r_order_cust, r_cust_owned, r_order_acust, r_paid_order_cust,
      r_order_tag, r_heavy_order_tag, r_like, r_save, r_merged_eng,
    ],
    dictionaries=dicts,
  )
  let traces = @computations.ExecutionTraceBook::new()
  let reg = @computations.builtin_computation_registry(
    schema,
    tracer=Some(traces),
  )
  let ctrl = @runtime.Controller::new(schema, drv, registry=reg)
  ctrl.setup()

  let dict_names = [
    "g_jt_pure_cnt", "g_jt_target_cnt", "g_jt_nested_wsum", "g_inline_m2o_cnt", "g_inline_o2m_sum",
    "g_inline_o2o_fview_cnt", "g_frel_inline_avg", "g_frel_jt_every", "g_merged_rel_sum",
    "g_merged_rel_any",
  ]
  let entity_props : Array[(String, Array[String])] = [
    ("URSummary", ["prop_inline_rel_cnt", "prop_join_rel_target_sum"]),
  ]
  let base_entities : Array[(String, Array[String])] = [
    ("URVendor", ["tier"]),
    ("URCust", ["label", "credit", "active"]),
    ("URTag", ["label", "price", "vendor"]),
    ("UROrder", ["status", "amount", "customer", "owner_cust", "active_cust"]),
    ("URSummary", ["name"]),
  ]
  let join_rels : Array[(String, Array[String])] = [
    ("UROrderTag", ["weight", "kind"]),
    ("URCustLikesTag", ["score"]),
    ("URCustSavesTag", ["score"]),
  ]

  let check_oracle = async fn(label : String) -> Unit raise Error {
    with_fresh_oracle(oracle_backend, schema, ctrl, base_entities, join_rels, async fn(
      ora,
    ) {
      reconcile_controllers(ctrl, ora, dict_names, entity_props, label)
    })
    // Verify pure inline FK count equals ERStorage::find_relations("UROrderCust").length()
    let m2o_links = ctrl.find_relations("UROrderCust")
    assert_sql_val_eq(
      ctrl.get_global_value("g_inline_m2o_cnt"),
      Some(@driver.SqlValue::Int(m2o_links.length().to_int64())),
      label + " find_relations UROrderCust",
    )
  }

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("URSummary", Map([("name", @driver.SqlValue::Text("Main"))]))
  let v1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("URVendor", Map([("tier", @driver.SqlValue::Text("prime"))]))
    .id()
    .unwrap()
  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "URCust",
      Map([
        ("label", @driver.SqlValue::Text("gold")),
        ("credit", @driver.SqlValue::Float(100.0)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
    .id()
    .unwrap()
  let c2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "URCust",
      Map([
        ("label", @driver.SqlValue::Text("basic")),
        ("credit", @driver.SqlValue::Float(200.0)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
    .id()
    .unwrap()
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "URTag",
      Map([
        ("label", @driver.SqlValue::Text("vip")),
        ("price", @driver.SqlValue::Float(10.0)),
        ("vendor", @driver.SqlValue::Text(v1)),
      ]),
    )
    .id()
    .unwrap()

  // Step 1: Create order with inline FK (customer=c1, owner_cust=c1, active_cust=c1)
  let tr_inline = traces.get("global:g_inline_m2o_cnt").unwrap()
  let tr_jt_pure = traces.get("global:g_jt_pure_cnt").unwrap()
  let tr_merged = traces.get("global:g_merged_rel_sum").unwrap()
  let inline_inc0 = tr_inline.incremental_count()
  let inline_full0 = tr_inline.full_recompute_count()

  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "UROrder",
      Map([
        ("status", @driver.SqlValue::Text("paid")),
        ("amount", @driver.SqlValue::Float(40.0)),
        ("customer", @driver.SqlValue::Text(c1)),
        ("owner_cust", @driver.SqlValue::Text(c1)),
        ("active_cust", @driver.SqlValue::Text(c1)),
      ]),
    )
    .id()
    .unwrap()
  check_oracle("ur_step1_create_order_inline_fks")
  assert_sql_val_eq(
    ctrl.get_global_value("g_inline_m2o_cnt"),
    Some(@driver.SqlValue::Int(1L)),
    "ur_step1 g_inline_m2o_cnt",
  )
  // Pure inline FK presence must use strict Incremental!
  if tr_inline.incremental_count() <= inline_inc0 ||
    tr_inline.full_recompute_count() != inline_full0 {
    fail("pure InlineForeignKey count must run strict Incremental")
  }

  // Step 2: Create JoinTable link & MergedRelation links
  let jt_inc0 = tr_jt_pure.incremental_count()
  let jt_full0 = tr_jt_pure.full_recompute_count()
  let m_inc0 = tr_merged.incremental_count()
  let m_full0 = tr_merged.full_recompute_count()

  let l_ot = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "UROrderTag",
      o1,
      t1,
      properties=Map([
        ("weight", @driver.SqlValue::Float(3.0)),
        ("kind", @driver.SqlValue::Text("hot")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "URCustLikesTag",
      c1,
      t1,
      properties=Map([("score", @driver.SqlValue::Float(5.0))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "URCustSavesTag",
      c2,
      t1,
      properties=Map([("score", @driver.SqlValue::Float(7.0))]),
    )
  check_oracle("ur_step2_create_join_and_merged_links")
  assert_sql_val_eq(
    ctrl.get_global_value("g_jt_target_cnt"),
    Some(@driver.SqlValue::Int(1L)),
    "ur_step2 g_jt_target_cnt",
  )
  assert_sql_val_eq(
    ctrl.get_global_value("g_jt_nested_wsum"),
    Some(@driver.SqlValue::Float(30.0)),
    "ur_step2 g_jt_nested_wsum",
  )
  if tr_jt_pure.incremental_count() <= jt_inc0 ||
    tr_jt_pure.full_recompute_count() != jt_full0 {
    fail("pure JoinTable link count must run strict Incremental")
  }
  if tr_merged.incremental_count() <= m_inc0 ||
    tr_merged.full_recompute_count() != m_full0 {
    fail("pure MergedRelation sum must run strict Incremental")
  }

  // Step 3: Mutate endpoints & nested vendor & FilteredEntity membership & link properties
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URVendor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1)),
      Map([("tier", @driver.SqlValue::Text("std"))]),
    )
  check_oracle("ur_step3a_update_nested_vendor")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URCust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1)),
      Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("credit", @driver.SqlValue::Float(150.0)),
        ("label", @driver.SqlValue::Text("silver")),
      ]),
    )
  check_oracle("ur_step3b_update_cust_view_and_fields")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1)),
      Map([
        ("label", @driver.SqlValue::Text("std")),
        ("price", @driver.SqlValue::Float(25.0)),
      ]),
    )
  check_oracle("ur_step3c_update_tag_fields")

  // Step 4: Exercise relation write APIs (`delete_relation` / `create_relation`) on InlineForeignKey
  // and `update_relation` on JoinTable!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("UROrderCust", o1, c1)
  check_oracle("ur_step4a_delete_inline_rel")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UROrderCust", o1, c2)
  check_oracle("ur_step4b_create_inline_rel")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "UROrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
      Map([("status", @driver.SqlValue::Text("draft"))]),
    )
  check_oracle("ur_step4c_filtered_inline_rel_exit")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "UROrderTag",
      l_ot.id().unwrap(),
      Map([("weight", @driver.SqlValue::Float(1.0))]),
    )
  check_oracle("ur_step4d_filtered_jt_rel_exit")
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("URCustLikesTag", c1, t1)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "UROrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
  check_oracle("ur_step4e_delete_order_and_merged_link")
}

///|
async test "intermediate FilteredEntity multi-hop and relation-plus-JSON leaf path on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c10_d_c8_01_and_n04_1_scenario(drv, OracleBackend::FreshMemorySqlite)
  drv.close()
}

///|
async test "intermediate FilteredEntity multi-hop and relation-plus-JSON leaf path on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c10_dc801_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c10_dc801_oracle", async fn(ora_drv) {
      let ora_db : &@driver.DatabaseDriver = ora_drv
      run_c10_d_c8_01_and_n04_1_scenario(drv, OracleBackend::ResetPg(ora_db))
    })
  })
}

///|
async test "local JSON dot-path monitoring and SQLite full/incremental parity across all bindings" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c10_n04_2_local_json_scenario(drv, OracleBackend::FreshMemorySqlite)
  drv.close()
}

///|
async test "local JSON dot-path monitoring and PostgreSQL full/incremental parity across all bindings" {
  @driver.with_isolated_pg_db("q04_c10_n042_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c10_n042_oracle", async fn(ora_drv) {
      let ora_db : &@driver.DatabaseDriver = ora_drv
      run_c10_n04_2_local_json_scenario(drv, OracleBackend::ResetPg(ora_db))
    })
  })
}

///|
async test "unbound relation aggregations (JoinTable/InlineFK/FilteredRelation/MergedRelation) on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c10_d_c8_02_unbound_relations_scenario(
    drv,
    OracleBackend::FreshMemorySqlite,
  )
  drv.close()
}

///|
async test "unbound relation aggregations (JoinTable/InlineFK/FilteredRelation/MergedRelation) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c10_dc802_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c10_dc802_oracle", async fn(ora_drv) {
      let ora_db : &@driver.DatabaseDriver = ora_drv
      run_c10_d_c8_02_unbound_relations_scenario(
        drv,
        OracleBackend::ResetPg(ora_db),
      )
    })
  })
}
