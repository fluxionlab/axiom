///|
/// Data-Driven Computation Generative Fuzz Contract Suite:
/// Deterministic Data-Driven Computation Generative Fuzz Suite.
///
/// Generates genuinely randomized strictly-acyclic multi-level computation topologies per seed:
///   - Multi-entity & multi-cardinality relations (`ManyToOne` inline FK `Item->Vendor`,
///     `Item->Store`, `Store->Org`; `ManyToMany` join table `Item<->Tag` with link weight &
///     active flag; symmetric self-relation `Item<->Item` `peers`).
///   - Randomized `FilteredEntity` (`CfActiveItem`, `CfActiveStore`) & `FilteredRelation`
///     (`CfHeavyItemTag`) predicates, randomized forward vs reverse `JoinTableLink` /
///     `FilteredRelation` aggregation direction (`tag_agg_reverse`), and randomized
///     `DataTrack` `Transform` source (`CfItem` vs `CfActiveItem` -> `CfLedger`).
///   - Randomized active computation subset per seed spanning ALL 4 tiers on every seed:
///     * Tier 1: `CfStore` (`InlineFkChild`), `CfItem`/`CfTag` (`JoinTableLink`,
///       `FilteredRelation`, symmetric `peers`, `InlineFkHost`),
///     * Tier 2: `CfOrg` agg-over-agg (`Item -> Store -> Org`),
///     * Tier 3: FilteredEntity / FilteredRelation / 3-level agg-over-agg / 1-hop & 2-hop
/// 3VL `Not(relation.json)` vs to-many `Not(tags.meta.tier)` global dicts (3VL negated relation+JSON checks),
///     * Tier 4: `DataTrack` `Transform` derived entity `CfLedger` -> downstream global aggs.
///
/// Reconciles EVERY step against TWO independent oracles:
///   1. Independent Pure-Reference Ground-Truth Oracle (evaluates all predicates, 3VL, views,
///      Transform rows, and multi-level aggregations directly over raw base rows with ZERO
/// calls to `src/computations` code paths — structurally closes the 3VL negated relation+JSON
///      shared-`compute_full` blind spot).
///   2. Independent Fresh-DB Full-Recompute Oracle (replays raw base facts into a separate
///      database with zero computations attached and runs fresh `initialize_all` / `setup()`
///      from scratch).

///|
priv enum DataFuzzPredMode {
  All
  KindHot
  ActiveTrue
  MetaVip
  ScoreGt20
}

///|
priv enum DataFuzzFault {
  NoFault
  CorruptIncrementalDelta
  CorruptStaleAverage
  CorruptEveryBoundary
  CorruptAnyBoundary
  Corrupt3vlNotNullToTrue
  CorruptTransformRowDropped
  CorruptTraceNoIncremental
}

///|
priv struct DataFuzzConfig {
  active_item_mode : Int32 // 0: active==true, 1: kind=="hot", 2: active==true && kind!="cold"
  heavy_tag_mode : Int32 // 0: link_active==true, 1: link_weight > 1.5
  tf_from_filtered : Bool // false: CfItem, true: CfActiveItem
  tag_agg_reverse : Bool // false: CfItem aggs tags/heavy_tags; true: CfTag aggs items/heavy_items
  // Randomized active property toggles (every seed gets a rich multi-level subset)
  has_st_wsum : Bool
  has_st_avg : Bool
  has_org_cnt_rich : Bool
  has_org_every : Bool
  has_org_avg : Bool
  item_rel_mode : Int32 // 0: peers(cnt+sum) + vendor_ok; 1: join_wsum + htag(cnt+every); 2: peers(cnt) + vendor_ok + htag_cnt
  // Randomized active global dict selectors
  g_active_num_kind : Int32 // 0: cnt, 1: sum, 2: avg
  g_active_bool_kind : Int32 // 0: every, 1: any
  g_heavy_mode : Int32 // 0: cnt, 1: wsum
  g_ledger_num_kind : Int32 // 0: cnt, 1: sum, 2: avg
  g_ledger_bool_kind : Int32 // 0: every, 1: any
  g_agg_over_agg_org : Bool // false: CfActiveStore.st_item_sum; true: CfOrg.org_store_sum (3-level)
  g_3vl_extra_kind : Int32 // 0: 2hop to-one Not(store.org.meta.zone), 1: to-many Not(tags.meta.tier)
  // Predicates & flags
  st_cnt_pred : DataFuzzPredMode
  st_sum_pred : DataFuzzPredMode
  st_wsum_pred : DataFuzzPredMode
  st_avg_pred : DataFuzzPredMode
  st_every_not_empty : Bool
  st_every_pred : DataFuzzPredMode
  st_any_pred : DataFuzzPredMode
  tag_cnt_pred : DataFuzzPredMode
  peer_pred : DataFuzzPredMode
  htag_every_ne : Bool
  org_every_not_empty : Bool
  org_rich_threshold : Int64
  g_every_ne : Bool
}

///|
priv enum DataOracleBackend {
  FreshMemorySqlite
  PgOracle(
    drv~ : &@driver.DatabaseDriver,
    storage~ : @storage.ERStorage,
    sched~ : @runtime.Scheduler,
  )
}

///|
priv struct DataFuzzSnapshot {
  vendors : Array[@storage.Record]
  orgs : Array[@storage.Record]
  stores : Array[@storage.Record]
  tags : Array[@storage.Record]
  items : Array[@storage.Record]
  ledgers : Array[@storage.Record]
  item_tags : Array[@storage.Record]
  item_peers : Array[@storage.Record]
  dicts : Map[String, @driver.SqlValue]
}

///|
priv struct DataTraceTotals {
  mut inc_numeric : Int32
  mut inc_bool : Int32
  mut full_bool_fallback : Int32
  mut inc_transform : Int32
}

///|
fn pick_data_pred_mode(rng : CompFuzzRng) -> DataFuzzPredMode {
  match rng.next_int(5) {
    0 => DataFuzzPredMode::All
    1 => DataFuzzPredMode::KindHot
    2 => DataFuzzPredMode::ActiveTrue
    3 => DataFuzzPredMode::MetaVip
    _ => DataFuzzPredMode::ScoreGt20
  }
}

///|
fn pick_non_trivial_pred_mode(rng : CompFuzzRng) -> DataFuzzPredMode {
  match rng.next_int(4) {
    0 => DataFuzzPredMode::KindHot
    1 => DataFuzzPredMode::ActiveTrue
    2 => DataFuzzPredMode::MetaVip
    _ => DataFuzzPredMode::ScoreGt20
  }
}

///|
fn gen_data_fuzz_config(rng : CompFuzzRng) -> DataFuzzConfig {
  let has_st_wsum = rng.chance(1, 2)
  let has_st_avg = !has_st_wsum || rng.chance(1, 2)
  let org_extra = rng.next_int(3)
  {
    active_item_mode: rng.next_int(3),
    heavy_tag_mode: rng.next_int(2),
    tf_from_filtered: rng.chance(1, 2),
    tag_agg_reverse: rng.chance(1, 2),
    has_st_wsum,
    has_st_avg,
    has_org_cnt_rich: org_extra == 0,
    has_org_every: org_extra == 1,
    has_org_avg: org_extra == 2,
    item_rel_mode: rng.next_int(3),
    g_active_num_kind: rng.next_int(3),
    g_active_bool_kind: rng.next_int(2),
    g_heavy_mode: rng.next_int(2),
    g_ledger_num_kind: rng.next_int(3),
    g_ledger_bool_kind: rng.next_int(2),
    g_agg_over_agg_org: rng.chance(1, 2),
    g_3vl_extra_kind: rng.next_int(2),
    st_cnt_pred: pick_data_pred_mode(rng),
    st_sum_pred: pick_data_pred_mode(rng),
    st_wsum_pred: pick_data_pred_mode(rng),
    st_avg_pred: pick_data_pred_mode(rng),
    st_every_not_empty: rng.chance(1, 2),
    st_every_pred: pick_non_trivial_pred_mode(rng),
    st_any_pred: pick_non_trivial_pred_mode(rng),
    tag_cnt_pred: pick_data_pred_mode(rng),
    peer_pred: pick_data_pred_mode(rng),
    htag_every_ne: rng.chance(1, 2),
    org_every_not_empty: rng.chance(1, 2),
    org_rich_threshold: if rng.chance(1, 2) {
      1L
    } else {
      2L
    },
    g_every_ne: rng.chance(1, 2),
  }
}

///|
fn data_pred_to_bool_exp(mode : DataFuzzPredMode) -> @core.BoolExp? {
  match mode {
    DataFuzzPredMode::All => None
    DataFuzzPredMode::KindHot =>
      Some(@core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot"))))
    DataFuzzPredMode::ActiveTrue =>
      Some(
        @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
      )
    DataFuzzPredMode::MetaVip =>
      Some(
        @core.BoolExp::atom("meta.tag", @core.MatchOp::eq(Json::string("vip"))),
      )
    DataFuzzPredMode::ScoreGt20 =>
      Some(@core.BoolExp::atom("score", @core.MatchOp::gt(Json::number(20.0))))
  }
}

///|
fn data_pred_attr_query(mode : DataFuzzPredMode) -> Array[String] {
  match mode {
    DataFuzzPredMode::All => []
    DataFuzzPredMode::KindHot => ["kind"]
    DataFuzzPredMode::ActiveTrue => ["active"]
    DataFuzzPredMode::MetaVip => ["meta"]
    DataFuzzPredMode::ScoreGt20 => ["score"]
  }
}

///|
fn data_fuzz_parse_json_field(
  rec : @storage.Record,
  col : String,
  key : String,
) -> Json? {
  match rec.get(col) {
    Some(@driver.SqlValue::Text(raw)) => {
      let parsed = @json.parse(raw) catch { _ => return None }
      match parsed {
        Object(obj) => obj.get(key)
        _ => None
      }
    }
    _ => None
  }
}

///|
fn ref_eval_item_pred(mode : DataFuzzPredMode, rec : @storage.Record) -> Bool {
  match mode {
    DataFuzzPredMode::All => true
    DataFuzzPredMode::KindHot => comp_fuzz_sql_text(rec.get("kind")) == "hot"
    DataFuzzPredMode::ActiveTrue => comp_fuzz_sql_bool(rec.get("active"))
    DataFuzzPredMode::MetaVip =>
      match data_fuzz_parse_json_field(rec, "meta", "tag") {
        Some(String("vip")) => true
        _ => false
      }
    DataFuzzPredMode::ScoreGt20 =>
      match rec.get("score") {
        Some(@driver.SqlValue::Float(f)) => f > 20.0
        Some(@driver.SqlValue::Int(i)) => i.to_double() > 20.0
        _ => false
      }
  }
}

///|
fn ref_eval_active_item(mode : Int32, rec : @storage.Record) -> Bool {
  match mode {
    0 => comp_fuzz_sql_bool(rec.get("active"))
    1 => comp_fuzz_sql_text(rec.get("kind")) == "hot"
    _ =>
      comp_fuzz_sql_bool(rec.get("active")) &&
      comp_fuzz_sql_text(rec.get("kind")) != "cold"
  }
}

///|
fn ref_eval_heavy_link(mode : Int32, link : @storage.Record) -> Bool {
  match mode {
    0 => comp_fuzz_sql_bool(link.get("link_active"))
    _ =>
      match link.get("link_weight") {
        Some(@driver.SqlValue::Float(f)) => f > 1.5
        Some(@driver.SqlValue::Int(i)) => i.to_double() > 1.5
        _ => false
      }
  }
}

///|
fn ref_eval_score_gt0(rec : @storage.Record) -> Bool {
  match rec.get("score") {
    Some(@driver.SqlValue::Float(f)) => f > 0.0
    Some(@driver.SqlValue::Int(i)) => i.to_double() > 0.0
    _ => false
  }
}

///|
fn ref_eval_score_gte50(rec : @storage.Record) -> Bool {
  match rec.get("score") {
    Some(@driver.SqlValue::Float(f)) => f >= 50.0
    Some(@driver.SqlValue::Int(i)) => i.to_double() >= 50.0
    _ => false
  }
}

///|
fn decode_dict_sql_row(row : @driver.SqlRow) -> @driver.SqlValue {
  match row.get("value_type") {
    Some(@driver.SqlValue::Text("int")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Int(i)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("float")) =>
      match row.get("value_float") {
        Some(@driver.SqlValue::Float(f)) => @driver.SqlValue::Float(f)
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Float(i.to_double())
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("text")) =>
      match row.get("value_text") {
        Some(@driver.SqlValue::Text(s)) => @driver.SqlValue::Text(s)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bool")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Bool(i != 0L)
        Some(@driver.SqlValue::Bool(b)) => @driver.SqlValue::Bool(b)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bytes")) =>
      match row.get("value_bytes") {
        Some(@driver.SqlValue::Bytes(b)) => @driver.SqlValue::Bytes(b)
        _ => @driver.SqlValue::Null
      }
    _ => @driver.SqlValue::Null
  }
}

///|
async fn fetch_dict_map(
  drv : &@driver.DatabaseDriver,
) -> Map[String, @driver.SqlValue] raise Error {
  let rows = drv.query(
    "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\", \"value_bytes\" FROM \"_RealDictionary_\"",
    [],
  )
  let out : Map[String, @driver.SqlValue] = Map([])
  for row in rows {
    let k = match row.get("key") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => continue
    }
    if !k.has_prefix("__axiom_") {
      out.set(k, decode_dict_sql_row(row))
    }
  }
  out
}

///|
async fn capture_data_fuzz_snapshot(
  ctrl : @runtime.Controller,
  drv : &@driver.DatabaseDriver,
) -> DataFuzzSnapshot raise Error {
  {
    vendors: ctrl.find_records("CfVendor"),
    orgs: ctrl.find_records("CfOrg"),
    stores: ctrl.find_records("CfStore"),
    tags: ctrl.find_records("CfTag"),
    items: ctrl.find_records("CfItem"),
    ledgers: ctrl.find_records("CfLedger"),
    item_tags: ctrl.find_relations("CfItemTag"),
    item_peers: ctrl.find_relations("CfItemPeer"),
    dicts: fetch_dict_map(drv),
  }
}

///|
fn active_dict_names(cfg : DataFuzzConfig) -> Array[String] {
  let out : Array[String] = []
  match cfg.g_active_num_kind {
    0 => out.push("g_active_item_cnt")
    1 => out.push("g_active_item_sum")
    _ => out.push("g_active_item_avg")
  }
  match cfg.g_active_bool_kind {
    0 => out.push("g_active_item_every")
    _ => out.push("g_active_item_any")
  }
  match cfg.g_heavy_mode {
    0 => out.push("g_heavy_link_cnt")
    _ => out.push("g_heavy_link_wsum")
  }
  match cfg.g_ledger_num_kind {
    0 => out.push("g_ledger_cnt")
    1 => out.push("g_ledger_sum")
    _ => out.push("g_ledger_avg")
  }
  match cfg.g_ledger_bool_kind {
    0 => out.push("g_ledger_every")
    _ => out.push("g_ledger_any")
  }
  if cfg.g_agg_over_agg_org {
    out.push("g_agg_over_agg_org_sum")
  } else {
    out.push("g_agg_over_agg_sum")
  }
  out.push("g_3vl_toone_not_json_cnt")
  if cfg.g_3vl_extra_kind == 0 {
    out.push("g_3vl_2hop_not_json_cnt")
  } else {
    out.push("g_3vl_tomany_not_json_cnt")
  }
  out
}

///|
fn active_org_props(cfg : DataFuzzConfig) -> Array[String] {
  let out = ["org_store_sum"]
  if cfg.has_org_cnt_rich {
    out.push("org_store_cnt_rich")
  }
  if cfg.has_org_every {
    out.push("org_store_every")
  }
  if cfg.has_org_avg {
    out.push("org_store_avg")
  }
  out
}

///|
fn active_store_props(cfg : DataFuzzConfig) -> Array[String] {
  let out = ["st_item_cnt", "st_item_sum", "st_item_every", "st_item_any"]
  if cfg.has_st_wsum {
    out.push("st_item_wsum")
  }
  if cfg.has_st_avg {
    out.push("st_item_avg")
  }
  out
}

///|
fn active_item_props(cfg : DataFuzzConfig) -> Array[String] {
  let out : Array[String] = []
  if cfg.item_rel_mode == 0 {
    out.push("it_peer_cnt")
    out.push("it_peer_sum")
    out.push("it_vendor_ok")
  } else if cfg.item_rel_mode == 1 {
    if !cfg.tag_agg_reverse {
      out.push("it_tag_wsum")
      out.push("it_htag_cnt")
      out.push("it_htag_every")
    } else {
      out.push("it_vendor_ok")
    }
  } else {
    out.push("it_peer_cnt")
    out.push("it_vendor_ok")
    if !cfg.tag_agg_reverse {
      out.push("it_htag_cnt")
    }
  }
  out
}

///|
fn active_tag_props(cfg : DataFuzzConfig) -> Array[String] {
  let out : Array[String] = []
  if cfg.tag_agg_reverse {
    if cfg.item_rel_mode == 1 {
      out.push("tag_item_cnt")
      out.push("tag_item_wsum")
      out.push("tag_hitem_cnt")
      out.push("tag_hitem_every")
    } else {
      out.push("tag_item_cnt")
      out.push("tag_hitem_cnt")
    }
  }
  out
}

///|
fn build_data_fuzz_schema(cfg : DataFuzzConfig) -> @core.Schema raise Error {
  let vendor = @core.Entity::new("CfVendor", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("v_active"),
    @core.Property::json("meta", nullable=true),
  ])

  let org_props : Array[@core.Property] = [
    @core.Property::string("name"),
    @core.Property::string("tier"),
    @core.Property::boolean("active"),
    @core.Property::json("meta", nullable=true),
    @core.Property::float(
      "org_store_sum",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CfStore",
          property_name: Some("stores"),
          value_field: "st_item_sum",
          match_exp: None,
          attribute_query: ["st_item_sum"],
          callback_name: None,
        }),
      ),
    ),
  ]
  if cfg.has_org_cnt_rich {
    org_props.push(
      @core.Property::int(
        "org_store_cnt_rich",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="CfStore",
              property_name=Some("stores"),
              match_exp=Some(
                @core.BoolExp::atom(
                  "st_item_cnt",
                  @core.MatchOp::gte(
                    Json::number(cfg.org_rich_threshold.to_double()),
                  ),
                ),
              ),
              attribute_query=["st_item_cnt"],
            ),
          ),
        ),
      ),
    )
  }
  if cfg.has_org_every {
    org_props.push(
      @core.Property::boolean(
        "org_store_every",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "CfStore",
            property_name: Some("stores"),
            match_exp: Some(
              @core.BoolExp::atom(
                "st_item_any",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
            not_empty: cfg.org_every_not_empty,
            attribute_query: ["st_item_any"],
            callback_name: None,
          }),
        ),
      ),
    )
  }
  if cfg.has_org_avg {
    org_props.push(
      @core.Property::float(
        "org_store_avg",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "CfStore",
            property_name: Some("stores"),
            value_field: "st_item_sum",
            match_exp: None,
            attribute_query: ["st_item_sum"],
            callback_name: None,
          }),
        ),
      ),
    )
  }
  let org = @core.Entity::new("CfOrg", properties=org_props)

  let st_sum_aq = ["score"]
  for k in data_pred_attr_query(cfg.st_sum_pred) {
    if !st_sum_aq.contains(k) {
      st_sum_aq.push(k)
    }
  }
  let st_wsum_aq = ["weight", "score"]
  for k in data_pred_attr_query(cfg.st_wsum_pred) {
    if !st_wsum_aq.contains(k) {
      st_wsum_aq.push(k)
    }
  }
  let st_avg_aq = ["score"]
  for k in data_pred_attr_query(cfg.st_avg_pred) {
    if !st_avg_aq.contains(k) {
      st_avg_aq.push(k)
    }
  }

  let store_props : Array[@core.Property] = [
    @core.Property::string("name"),
    @core.Property::boolean("active"),
    @core.Property::json("meta", nullable=true),
    @core.Property::int(
      "st_item_cnt",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CfItem",
            property_name=Some("items"),
            match_exp=data_pred_to_bool_exp(cfg.st_cnt_pred),
            attribute_query=data_pred_attr_query(cfg.st_cnt_pred),
          ),
        ),
      ),
    ),
    @core.Property::float(
      "st_item_sum",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CfItem",
          property_name: Some("items"),
          value_field: "score",
          match_exp: data_pred_to_bool_exp(cfg.st_sum_pred),
          attribute_query: ReadOnlyArray::from_array(st_sum_aq),
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "st_item_every",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "CfItem",
          property_name: Some("items"),
          match_exp: data_pred_to_bool_exp(cfg.st_every_pred),
          not_empty: cfg.st_every_not_empty,
          attribute_query: ReadOnlyArray::from_array(
            data_pred_attr_query(cfg.st_every_pred),
          ),
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "st_item_any",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "CfItem",
          property_name: Some("items"),
          match_exp: data_pred_to_bool_exp(cfg.st_any_pred),
          attribute_query: ReadOnlyArray::from_array(
            data_pred_attr_query(cfg.st_any_pred),
          ),
          callback_name: None,
        }),
      ),
    ),
  ]
  if cfg.has_st_wsum {
    store_props.push(
      @core.Property::float(
        "st_item_wsum",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::WeightedSummation({
            record_name: "CfItem",
            property_name: Some("items"),
            weight_field: "weight",
            value_field: "score",
            match_exp: data_pred_to_bool_exp(cfg.st_wsum_pred),
            attribute_query: ReadOnlyArray::from_array(st_wsum_aq),
            callback_name: None,
          }),
        ),
      ),
    )
  }
  if cfg.has_st_avg {
    store_props.push(
      @core.Property::float(
        "st_item_avg",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "CfItem",
            property_name: Some("items"),
            value_field: "score",
            match_exp: data_pred_to_bool_exp(cfg.st_avg_pred),
            attribute_query: ReadOnlyArray::from_array(st_avg_aq),
            callback_name: None,
          }),
        ),
      ),
    )
  }
  let store = @core.Entity::new("CfStore", properties=store_props)

  let tag_props : Array[@core.Property] = [
    @core.Property::string("code"),
    @core.Property::float("priority", nullable=true),
    @core.Property::boolean("tag_active"),
    @core.Property::json("meta", nullable=true),
  ]
  for tp in active_tag_props(cfg) {
    if tp == "tag_item_cnt" {
      tag_props.push(
        @core.Property::int(
          "tag_item_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                property_name=Some("items"),
                match_exp=data_pred_to_bool_exp(cfg.tag_cnt_pred),
                attribute_query=data_pred_attr_query(cfg.tag_cnt_pred),
              ),
            ),
          ),
        ),
      )
    } else if tp == "tag_item_wsum" {
      tag_props.push(
        @core.Property::float(
          "tag_item_wsum",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::WeightedSummation({
              record_name: "CfItem",
              property_name: Some("items"),
              weight_field: "link_weight",
              value_field: "score",
              match_exp: None,
              attribute_query: ["link_weight", "score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if tp == "tag_hitem_cnt" {
      tag_props.push(
        @core.Property::int(
          "tag_hitem_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                property_name=Some("heavy_items"),
              ),
            ),
          ),
        ),
      )
    } else if tp == "tag_hitem_every" {
      tag_props.push(
        @core.Property::boolean(
          "tag_hitem_every",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Every({
              record_name: "CfItem",
              property_name: Some("heavy_items"),
              match_exp: Some(
                @core.BoolExp::atom(
                  "active",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
              not_empty: cfg.htag_every_ne,
              attribute_query: ["active"],
              callback_name: None,
            }),
          ),
        ),
      )
    }
  }
  let tag = @core.Entity::new("CfTag", properties=tag_props)

  let item_props : Array[@core.Property] = [
    @core.Property::string("title"),
    @core.Property::float("score", nullable=true),
    @core.Property::float("weight", nullable=true),
    @core.Property::boolean("active"),
    @core.Property::string("kind"),
    @core.Property::json("meta", nullable=true),
  ]
  for ip in active_item_props(cfg) {
    if ip == "it_peer_cnt" {
      item_props.push(
        @core.Property::int(
          "it_peer_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                property_name=Some("peers"),
                match_exp=data_pred_to_bool_exp(cfg.peer_pred),
                attribute_query=data_pred_attr_query(cfg.peer_pred),
              ),
            ),
          ),
        ),
      )
    } else if ip == "it_peer_sum" {
      item_props.push(
        @core.Property::float(
          "it_peer_sum",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Summation({
              record_name: "CfItem",
              property_name: Some("peers"),
              value_field: "score",
              match_exp: None,
              attribute_query: ["score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if ip == "it_vendor_ok" {
      item_props.push(
        @core.Property::boolean(
          "it_vendor_ok",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Any({
              record_name: "CfVendor",
              property_name: Some("vendor"),
              match_exp: Some(
                @core.BoolExp::atom(
                  "v_active",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
              attribute_query: ["v_active"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if ip == "it_tag_wsum" {
      item_props.push(
        @core.Property::float(
          "it_tag_wsum",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::WeightedSummation({
              record_name: "CfTag",
              property_name: Some("tags"),
              weight_field: "link_weight",
              value_field: "priority",
              match_exp: None,
              attribute_query: ["link_weight", "priority"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if ip == "it_htag_cnt" {
      item_props.push(
        @core.Property::int(
          "it_htag_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfTag",
                property_name=Some("heavy_tags"),
              ),
            ),
          ),
        ),
      )
    } else if ip == "it_htag_every" {
      item_props.push(
        @core.Property::boolean(
          "it_htag_every",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Every({
              record_name: "CfTag",
              property_name: Some("heavy_tags"),
              match_exp: Some(
                @core.BoolExp::atom(
                  "tag_active",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
              not_empty: cfg.htag_every_ne,
              attribute_query: ["tag_active"],
              callback_name: None,
            }),
          ),
        ),
      )
    }
  }
  let item = @core.Entity::new("CfItem", properties=item_props)

  let active_item_match = match cfg.active_item_mode {
    0 => @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true)))
    1 => @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot")))
    _ =>
      @core.BoolExp::And(
        @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
        @core.BoolExp::atom("kind", @core.MatchOp::ne(Json::string("cold"))),
      )
  }
  let active_item = @core.Entity::filtered(
    "CfActiveItem",
    base_entity="CfItem",
    match_exp=active_item_match,
  )
  let active_store = @core.Entity::filtered(
    "CfActiveStore",
    base_entity="CfStore",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  let tf_source_name = if cfg.tf_from_filtered {
    "CfActiveItem"
  } else {
    "CfItem"
  }
  let ledger = @core.Entity::new(
    "CfLedger",
    properties=[
      @core.Property::string("src_id"),
      @core.Property::string("tag_kind"),
      @core.Property::float("line_val"),
      @core.Property::boolean("ok"),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name=tf_source_name, attribute_query=[
          "kind", "score", "active",
        ]),
        callback_name: "cf_item_to_ledger",
        async_config: None,
      }),
    ),
  )

  let rel_item_vendor = @core.Relation::new(
    name=Some("CfItemVendor"),
    source="CfItem",
    source_property="vendor",
    target="CfVendor",
    target_property="items",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_item_store = @core.Relation::new(
    name=Some("CfItemStore"),
    source="CfItem",
    source_property="store",
    target="CfStore",
    target_property="items",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_store_org = @core.Relation::new(
    name=Some("CfStoreOrg"),
    source="CfStore",
    source_property="org",
    target="CfOrg",
    target_property="stores",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_item_tag = @core.Relation::new(
    name=Some("CfItemTag"),
    source="CfItem",
    source_property="tags",
    target="CfTag",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::float("link_weight", nullable=true),
      @core.Property::boolean("link_active"),
    ],
  )
  let heavy_tag_match = match cfg.heavy_tag_mode {
    0 =>
      @core.BoolExp::atom("link_active", @core.MatchOp::eq(Json::boolean(true)))
    _ =>
      @core.BoolExp::atom("link_weight", @core.MatchOp::gt(Json::number(1.5)))
  }
  let rel_heavy_item_tag = @core.Relation::filtered(
    name="CfHeavyItemTag",
    base_relation="CfItemTag",
    source="CfItem",
    source_property="heavy_tags",
    target="CfTag",
    target_property="heavy_items",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=heavy_tag_match,
  )
  let rel_item_peer = @core.Relation::new(
    name=Some("CfItemPeer"),
    source="CfItem",
    source_property="peers",
    target="CfItem",
    target_property="peers",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::float("strength", nullable=true)],
  )

  let dictionaries : Array[@core.RealDictionary] = []
  for dn in active_dict_names(cfg) {
    if dn == "g_active_item_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_active_item_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="CfActiveItem"),
            ),
          ),
        ),
      )
    } else if dn == "g_active_item_sum" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_active_item_sum",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Summation({
              record_name: "CfActiveItem",
              property_name: None,
              value_field: "score",
              match_exp: None,
              attribute_query: ["score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_active_item_avg" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_active_item_avg",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Average({
              record_name: "CfActiveItem",
              property_name: None,
              value_field: "score",
              match_exp: None,
              attribute_query: ["score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_active_item_every" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_active_item_every",
          @core.ScalarType::Boolean,
          computation=Some(
            @core.ComputationSpec::Every({
              record_name: "CfActiveItem",
              property_name: None,
              match_exp: Some(
                @core.BoolExp::atom(
                  "score",
                  @core.MatchOp::gt(Json::number(0.0)),
                ),
              ),
              not_empty: cfg.g_every_ne,
              attribute_query: ["score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_active_item_any" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_active_item_any",
          @core.ScalarType::Boolean,
          computation=Some(
            @core.ComputationSpec::Any({
              record_name: "CfActiveItem",
              property_name: None,
              match_exp: Some(
                @core.BoolExp::atom(
                  "score",
                  @core.MatchOp::gte(Json::number(50.0)),
                ),
              ),
              attribute_query: ["score"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_heavy_link_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_heavy_link_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="CfHeavyItemTag"),
            ),
          ),
        ),
      )
    } else if dn == "g_heavy_link_wsum" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_heavy_link_wsum",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::WeightedSummation({
              record_name: "CfHeavyItemTag",
              property_name: None,
              weight_field: "link_weight",
              value_field: "target.priority",
              match_exp: None,
              attribute_query: ["link_weight", "target.priority"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_ledger_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_ledger_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="CfLedger"),
            ),
          ),
        ),
      )
    } else if dn == "g_ledger_sum" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_ledger_sum",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Summation({
              record_name: "CfLedger",
              property_name: None,
              value_field: "line_val",
              match_exp: None,
              attribute_query: ["line_val"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_ledger_avg" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_ledger_avg",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Average({
              record_name: "CfLedger",
              property_name: None,
              value_field: "line_val",
              match_exp: None,
              attribute_query: ["line_val"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_ledger_every" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_ledger_every",
          @core.ScalarType::Boolean,
          computation=Some(
            @core.ComputationSpec::Every({
              record_name: "CfLedger",
              property_name: None,
              match_exp: Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
              not_empty: true,
              attribute_query: ["ok"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_ledger_any" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_ledger_any",
          @core.ScalarType::Boolean,
          computation=Some(
            @core.ComputationSpec::Any({
              record_name: "CfLedger",
              property_name: None,
              match_exp: Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
              attribute_query: ["ok"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_agg_over_agg_sum" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_agg_over_agg_sum",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Summation({
              record_name: "CfActiveStore",
              property_name: None,
              value_field: "st_item_sum",
              match_exp: None,
              attribute_query: ["st_item_sum"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_agg_over_agg_org_sum" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_agg_over_agg_org_sum",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Summation({
              record_name: "CfOrg",
              property_name: None,
              value_field: "org_store_sum",
              match_exp: None,
              attribute_query: ["org_store_sum"],
              callback_name: None,
            }),
          ),
        ),
      )
    } else if dn == "g_3vl_toone_not_json_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_3vl_toone_not_json_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                match_exp=Some(
                  @core.BoolExp::Not(
                    @core.BoolExp::atom(
                      "store.meta.zone",
                      @core.MatchOp::eq(Json::string("us")),
                    ),
                  ),
                ),
                attribute_query=["store.meta"],
              ),
            ),
          ),
        ),
      )
    } else if dn == "g_3vl_2hop_not_json_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_3vl_2hop_not_json_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                match_exp=Some(
                  @core.BoolExp::Not(
                    @core.BoolExp::atom(
                      "store.org.meta.zone",
                      @core.MatchOp::eq(Json::string("us")),
                    ),
                  ),
                ),
                attribute_query=["store.org.meta"],
              ),
            ),
          ),
        ),
      )
    } else if dn == "g_3vl_tomany_not_json_cnt" {
      dictionaries.push(
        @core.RealDictionary::new(
          "g_3vl_tomany_not_json_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name="CfItem",
                match_exp=Some(
                  @core.BoolExp::Not(
                    @core.BoolExp::atom(
                      "tags.meta.tier",
                      @core.MatchOp::eq(Json::string("prime")),
                    ),
                  ),
                ),
                attribute_query=["tags.meta"],
              ),
            ),
          ),
        ),
      )
    }
  }

  let ix_multi_write = @core.Interaction::new(
    name="CfMultiWriteTx",
    action=@core.Action::new(
      "cfMultiWriteTx",
      kind=@core.ActionKind::Custom("multi"),
    ),
  )
  let ix_abort = @core.Interaction::new(
    name="CfAbortTx",
    action=@core.Action::new(
      "cfAbortTx",
      kind=@core.ActionKind::Custom("abort"),
    ),
  )

  @core.Schema::new(
    entities=[vendor, org, store, tag, item, active_item, active_store, ledger],
    relations=[
      rel_item_vendor, rel_item_store, rel_store_org, rel_item_tag, rel_heavy_item_tag,
      rel_item_peer,
    ],
    dictionaries~,
    interactions=[ix_multi_write, ix_abort],
  )
}

///|
fn build_data_fuzz_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("cf_item_to_ledger", fn(_ctx, rec) {
    let sid = rec.id().unwrap_or("")
    let kind = comp_fuzz_sql_text(rec.get("kind"))
    let score = comp_fuzz_sql_double(rec.get("score"))
    let active = comp_fuzz_sql_bool(rec.get("active"))
    if kind == "cold" {
      []
    } else if kind == "warm" {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(sid)),
            ("tag_kind", @driver.SqlValue::Text("warm")),
            ("line_val", @driver.SqlValue::Float(score)),
            ("ok", @driver.SqlValue::Bool(score > 0.0)),
          ]),
        ),
      ]
    } else {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(sid)),
            ("tag_kind", @driver.SqlValue::Text("hot_main")),
            ("line_val", @driver.SqlValue::Float(score)),
            ("ok", @driver.SqlValue::Bool(score >= 10.0)),
          ]),
        ),
        @computations.TransformRowOutput::entity(
          Map([
            ("src_id", @driver.SqlValue::Text(sid)),
            ("tag_kind", @driver.SqlValue::Text("hot_bonus")),
            ("line_val", @driver.SqlValue::Float(score * 0.5)),
            ("ok", @driver.SqlValue::Bool(active)),
          ]),
        ),
      ]
    }
  })
  cbs
}

///|
fn format_ledger_tuple(
  src_id : String,
  tag_kind : String,
  line_val : Double,
  ok : Bool,
) -> String {
  let scaled = (line_val * 10000.0).round().to_int64()
  src_id +
  "|" +
  tag_kind +
  "|" +
  scaled.to_string() +
  "|" +
  (if ok { "true" } else { "false" })
}

///|
fn ref_ledger_rows_for_item(
  rec : @storage.Record,
) -> Array[(String, String, Double, Bool)] {
  let sid = rec.id().unwrap_or("")
  let kind = comp_fuzz_sql_text(rec.get("kind"))
  let score = comp_fuzz_sql_double(rec.get("score"))
  let active = comp_fuzz_sql_bool(rec.get("active"))
  if kind == "cold" {
    []
  } else if kind == "warm" {
    [(sid, "warm", score, score > 0.0)]
  } else {
    [
      (sid, "hot_main", score, score >= 10.0),
      (sid, "hot_bonus", score * 0.5, active),
    ]
  }
}

///|
/// Oracle A: Independent Pure-Reference Ground-Truth Oracle (ZERO `src/computations` calls).
fn assert_data_pure_reference_oracle(
  snap : DataFuzzSnapshot,
  cfg : DataFuzzConfig,
  fault : DataFuzzFault,
  step_ctx : String,
) -> Unit raise Error {
  let vendors = snap.vendors
  let orgs = snap.orgs
  let stores = snap.stores
  let tags = snap.tags
  let items = snap.items
  let ledgers = snap.ledgers
  let item_tags = snap.item_tags
  let item_peers = snap.item_peers

  let vendor_by_id : Map[String, @storage.Record] = Map([])
  for v in vendors {
    match v.id() {
      Some(id) => vendor_by_id.set(id, v)
      None => ()
    }
  }
  let org_by_id : Map[String, @storage.Record] = Map([])
  for o in orgs {
    match o.id() {
      Some(id) => org_by_id.set(id, o)
      None => ()
    }
  }
  let store_by_id : Map[String, @storage.Record] = Map([])
  for s in stores {
    match s.id() {
      Some(id) => store_by_id.set(id, s)
      None => ()
    }
  }
  let tag_by_id : Map[String, @storage.Record] = Map([])
  for t in tags {
    match t.id() {
      Some(id) => tag_by_id.set(id, t)
      None => ()
    }
  }
  let item_by_id : Map[String, @storage.Record] = Map([])
  for it in items {
    match it.id() {
      Some(id) => item_by_id.set(id, it)
      None => ()
    }
  }

  let mismatches : Array[String] = []
  let perturb_actual = fn(
    kind : String,
    v : @driver.SqlValue?,
  ) -> @driver.SqlValue? {
    match (fault, kind, v) {
      (DataFuzzFault::NoFault, _, _) => v
      (
        DataFuzzFault::CorruptIncrementalDelta,
        "sum",
        Some(@driver.SqlValue::Float(x)),
      ) => Some(@driver.SqlValue::Float(x + 1.0))
      (
        DataFuzzFault::CorruptStaleAverage,
        "avg",
        Some(@driver.SqlValue::Float(x)),
      ) => Some(@driver.SqlValue::Float(x + 0.5))
      (
        DataFuzzFault::CorruptEveryBoundary,
        "every",
        Some(@driver.SqlValue::Bool(b)),
      ) => Some(@driver.SqlValue::Bool(!b))
      (
        DataFuzzFault::CorruptEveryBoundary,
        "every",
        Some(@driver.SqlValue::Int(i)),
      ) => Some(@driver.SqlValue::Bool(i == 0L))
      (DataFuzzFault::CorruptAnyBoundary, "any", Some(@driver.SqlValue::Bool(b))
      ) => Some(@driver.SqlValue::Bool(!b))
      (DataFuzzFault::CorruptAnyBoundary, "any", Some(@driver.SqlValue::Int(i))) =>
        Some(@driver.SqlValue::Bool(i == 0L))
      _ => v
    }
  }

  // 1. CfStore derived properties
  let store_props_active = active_store_props(cfg)
  let ref_store_cnt : Map[String, Int64] = Map([])
  let ref_store_sum : Map[String, Double] = Map([])
  let ref_store_any : Map[String, Bool] = Map([])
  for s in stores {
    let sid = s.id().unwrap_or("")
    let mut cnt : Int64 = 0L
    let mut sum_val : Double = 0.0
    let mut wsum_val : Double = 0.0
    let mut avg_sum : Double = 0.0
    let mut avg_cnt : Int64 = 0L
    let mut ev_total : Int64 = 0L
    let mut ev_match : Int64 = 0L
    let mut any_match = false
    for it in items {
      let fk = match it.get("store") {
        Some(@driver.SqlValue::Text(x)) => x
        _ => ""
      }
      if fk != sid {
        continue
      }
      if ref_eval_item_pred(cfg.st_cnt_pred, it) {
        cnt = cnt + 1L
      }
      if ref_eval_item_pred(cfg.st_sum_pred, it) {
        sum_val = sum_val + comp_fuzz_sql_double(it.get("score"))
      }
      if cfg.has_st_wsum && ref_eval_item_pred(cfg.st_wsum_pred, it) {
        wsum_val = wsum_val +
          comp_fuzz_sql_double(it.get("weight")) *
          comp_fuzz_sql_double(it.get("score"))
      }
      if cfg.has_st_avg && ref_eval_item_pred(cfg.st_avg_pred, it) {
        avg_sum = avg_sum + comp_fuzz_sql_double(it.get("score"))
        avg_cnt = avg_cnt + 1L
      }
      ev_total = ev_total + 1L
      if ref_eval_item_pred(cfg.st_every_pred, it) {
        ev_match = ev_match + 1L
      }
      if ref_eval_item_pred(cfg.st_any_pred, it) {
        any_match = true
      }
    }
    let avg_val = if avg_cnt == 0L {
      0.0
    } else {
      avg_sum / avg_cnt.to_double()
    }
    let ev_val = if ev_total == 0L {
      !cfg.st_every_not_empty
    } else {
      ev_match == ev_total
    }
    ref_store_cnt.set(sid, cnt)
    ref_store_sum.set(sid, sum_val)
    ref_store_any.set(sid, any_match)

    for pname in store_props_active {
      let (pkind, exp_v) = if pname == "st_item_cnt" {
        ("cnt", @driver.SqlValue::Int(cnt))
      } else if pname == "st_item_sum" {
        ("sum", @driver.SqlValue::Float(sum_val))
      } else if pname == "st_item_wsum" {
        ("wsum", @driver.SqlValue::Float(wsum_val))
      } else if pname == "st_item_avg" {
        ("avg", @driver.SqlValue::Float(avg_val))
      } else if pname == "st_item_every" {
        ("every", @driver.SqlValue::Bool(ev_val))
      } else {
        ("any", @driver.SqlValue::Bool(any_match))
      }
      let actual_v = perturb_actual(pkind, s.get(pname))
      if !comp_fuzz_sql_eq(actual_v, Some(exp_v)) {
        mismatches.push(
          "pure.CfStore[" +
          sid +
          "]." +
          pname +
          ": actual=" +
          comp_fuzz_sql_fmt(actual_v) +
          " ref=" +
          comp_fuzz_sql_fmt(Some(exp_v)),
        )
      }
    }
  }

  // 2. CfOrg agg-over-agg properties
  let org_props_active = active_org_props(cfg)
  let ref_org_sum : Map[String, Double] = Map([])
  for o in orgs {
    let oid = o.id().unwrap_or("")
    let mut sum_v : Double = 0.0
    let mut rich_cnt : Int64 = 0L
    let mut ev_tot : Int64 = 0L
    let mut ev_ok : Int64 = 0L
    let mut avg_s : Double = 0.0
    let mut avg_c : Int64 = 0L
    for s in stores {
      let fk = match s.get("org") {
        Some(@driver.SqlValue::Text(x)) => x
        _ => ""
      }
      if fk != oid {
        continue
      }
      let sid = s.id().unwrap_or("")
      let ss = ref_store_sum.get(sid).unwrap_or(0.0)
      let sc = ref_store_cnt.get(sid).unwrap_or(0L)
      let sa = ref_store_any.get(sid).unwrap_or(false)
      sum_v = sum_v + ss
      if sc >= cfg.org_rich_threshold {
        rich_cnt = rich_cnt + 1L
      }
      ev_tot = ev_tot + 1L
      if sa {
        ev_ok = ev_ok + 1L
      }
      avg_s = avg_s + ss
      avg_c = avg_c + 1L
    }
    let avg_v = if avg_c == 0L { 0.0 } else { avg_s / avg_c.to_double() }
    let ev_v = if ev_tot == 0L {
      !cfg.org_every_not_empty
    } else {
      ev_ok == ev_tot
    }
    ref_org_sum.set(oid, sum_v)

    for pname in org_props_active {
      let (pkind, exp_v) = if pname == "org_store_sum" {
        ("sum", @driver.SqlValue::Float(sum_v))
      } else if pname == "org_store_cnt_rich" {
        ("cnt", @driver.SqlValue::Int(rich_cnt))
      } else if pname == "org_store_every" {
        ("every", @driver.SqlValue::Bool(ev_v))
      } else {
        ("avg", @driver.SqlValue::Float(avg_v))
      }
      let actual_v = perturb_actual(pkind, o.get(pname))
      if !comp_fuzz_sql_eq(actual_v, Some(exp_v)) {
        mismatches.push(
          "pure.CfOrg[" +
          oid +
          "]." +
          pname +
          ": actual=" +
          comp_fuzz_sql_fmt(actual_v) +
          " ref=" +
          comp_fuzz_sql_fmt(Some(exp_v)),
        )
      }
    }
  }

  // 3. Reverse JoinTableLink & FilteredRelation properties on CfTag
  let tag_props_active = active_tag_props(cfg)
  if tag_props_active.length() > 0 {
    for t in tags {
      let tid = t.id().unwrap_or("")
      let mut tcnt : Int64 = 0L
      let mut twsum : Double = 0.0
      let mut hcnt : Int64 = 0L
      let mut htot : Int64 = 0L
      let mut hok : Int64 = 0L
      for l in item_tags {
        if comp_fuzz_sql_text(l.get("target_id")) != tid {
          continue
        }
        let l_sid = comp_fuzz_sql_text(l.get("source_id"))
        match item_by_id.get(l_sid) {
          Some(it) => {
            if ref_eval_item_pred(cfg.tag_cnt_pred, it) {
              tcnt = tcnt + 1L
            }
            twsum = twsum +
              comp_fuzz_sql_double(l.get("link_weight")) *
              comp_fuzz_sql_double(it.get("score"))
            if ref_eval_heavy_link(cfg.heavy_tag_mode, l) {
              hcnt = hcnt + 1L
              htot = htot + 1L
              if comp_fuzz_sql_bool(it.get("active")) {
                hok = hok + 1L
              }
            }
          }
          None => ()
        }
      }
      let hev = if htot == 0L { !cfg.htag_every_ne } else { hok == htot }
      for pname in tag_props_active {
        let (pkind, exp_v) = if pname == "tag_item_cnt" {
          ("cnt", @driver.SqlValue::Int(tcnt))
        } else if pname == "tag_item_wsum" {
          ("wsum", @driver.SqlValue::Float(twsum))
        } else if pname == "tag_hitem_cnt" {
          ("cnt", @driver.SqlValue::Int(hcnt))
        } else {
          ("every", @driver.SqlValue::Bool(hev))
        }
        let actual_v = perturb_actual(pkind, t.get(pname))
        if !comp_fuzz_sql_eq(actual_v, Some(exp_v)) {
          mismatches.push(
            "pure.CfTag[" +
            tid +
            "]." +
            pname +
            ": actual=" +
            comp_fuzz_sql_fmt(actual_v) +
            " ref=" +
            comp_fuzz_sql_fmt(Some(exp_v)),
          )
        }
      }
    }
  }

  // 4. CfItem derived properties
  let item_props_active = active_item_props(cfg)
  if item_props_active.length() > 0 {
    for it in items {
      let iid = it.id().unwrap_or("")
      let mut peer_cnt : Int64 = 0L
      let mut peer_sum : Double = 0.0
      for pl in item_peers {
        let s_id = comp_fuzz_sql_text(pl.get("source_id"))
        let t_id = comp_fuzz_sql_text(pl.get("target_id"))
        let other_opt : String? = if s_id == iid {
          Some(t_id)
        } else if t_id == iid {
          Some(s_id)
        } else {
          None
        }
        match other_opt {
          Some(oid) =>
            match item_by_id.get(oid) {
              Some(peer_rec) => {
                if ref_eval_item_pred(cfg.peer_pred, peer_rec) {
                  peer_cnt = peer_cnt + 1L
                }
                peer_sum = peer_sum +
                  comp_fuzz_sql_double(peer_rec.get("score"))
              }
              None => ()
            }
          None => ()
        }
      }
      let vendor_ok = match it.get("vendor") {
        Some(@driver.SqlValue::Text(vid)) =>
          match vendor_by_id.get(vid) {
            Some(vrec) => comp_fuzz_sql_bool(vrec.get("v_active"))
            None => false
          }
        _ => false
      }
      let mut tag_wsum : Double = 0.0
      let mut htag_cnt : Int64 = 0L
      let mut htag_tot : Int64 = 0L
      let mut htag_ok : Int64 = 0L
      if !cfg.tag_agg_reverse {
        for l in item_tags {
          if comp_fuzz_sql_text(l.get("source_id")) != iid {
            continue
          }
          let tid = comp_fuzz_sql_text(l.get("target_id"))
          match tag_by_id.get(tid) {
            Some(tg) => {
              tag_wsum = tag_wsum +
                comp_fuzz_sql_double(l.get("link_weight")) *
                comp_fuzz_sql_double(tg.get("priority"))
              if ref_eval_heavy_link(cfg.heavy_tag_mode, l) {
                htag_cnt = htag_cnt + 1L
                htag_tot = htag_tot + 1L
                if comp_fuzz_sql_bool(tg.get("tag_active")) {
                  htag_ok = htag_ok + 1L
                }
              }
            }
            None => ()
          }
        }
      }
      let htag_ev = if htag_tot == 0L {
        !cfg.htag_every_ne
      } else {
        htag_ok == htag_tot
      }
      for pname in item_props_active {
        let (pkind, exp_v) = if pname == "it_peer_cnt" {
          ("cnt", @driver.SqlValue::Int(peer_cnt))
        } else if pname == "it_peer_sum" {
          ("sum", @driver.SqlValue::Float(peer_sum))
        } else if pname == "it_vendor_ok" {
          ("any", @driver.SqlValue::Bool(vendor_ok))
        } else if pname == "it_tag_wsum" {
          ("wsum", @driver.SqlValue::Float(tag_wsum))
        } else if pname == "it_htag_cnt" {
          ("cnt", @driver.SqlValue::Int(htag_cnt))
        } else {
          ("every", @driver.SqlValue::Bool(htag_ev))
        }
        let actual_v = perturb_actual(pkind, it.get(pname))
        if !comp_fuzz_sql_eq(actual_v, Some(exp_v)) {
          mismatches.push(
            "pure.CfItem[" +
            iid +
            "]." +
            pname +
            ": actual=" +
            comp_fuzz_sql_fmt(actual_v) +
            " ref=" +
            comp_fuzz_sql_fmt(Some(exp_v)),
          )
        }
      }
    }
  }

  // 5. Global FilteredEntity (CfActiveItem) & FilteredRelation (CfHeavyItemTag)
  let mut act_cnt : Int64 = 0L
  let mut act_sum : Double = 0.0
  let mut act_ev_ok : Int64 = 0L
  let mut act_any = false
  for it in items {
    if !ref_eval_active_item(cfg.active_item_mode, it) {
      continue
    }
    act_cnt = act_cnt + 1L
    act_sum = act_sum + comp_fuzz_sql_double(it.get("score"))
    if ref_eval_score_gt0(it) {
      act_ev_ok = act_ev_ok + 1L
    }
    if ref_eval_score_gte50(it) {
      act_any = true
    }
  }
  let act_avg = if act_cnt == 0L { 0.0 } else { act_sum / act_cnt.to_double() }
  let act_ev = if act_cnt == 0L {
    !cfg.g_every_ne
  } else {
    act_ev_ok == act_cnt
  }

  let mut hlink_cnt : Int64 = 0L
  let mut hlink_wsum : Double = 0.0
  for l in item_tags {
    if !ref_eval_heavy_link(cfg.heavy_tag_mode, l) {
      continue
    }
    hlink_cnt = hlink_cnt + 1L
    let tid = comp_fuzz_sql_text(l.get("target_id"))
    let pri = match tag_by_id.get(tid) {
      Some(tg) => comp_fuzz_sql_double(tg.get("priority"))
      None => 0.0
    }
    hlink_wsum = hlink_wsum + comp_fuzz_sql_double(l.get("link_weight")) * pri
  }

  // 6. DataTrack Transform CfLedger multiset & downstream global aggs
  let ref_ledger_tuples : Array[String] = []
  let mut led_cnt : Int64 = 0L
  let mut led_sum : Double = 0.0
  let mut led_ok_cnt : Int64 = 0L
  let mut led_any = false
  for it in items {
    if cfg.tf_from_filtered && !ref_eval_active_item(cfg.active_item_mode, it) {
      continue
    }
    for row in ref_ledger_rows_for_item(it) {
      let (src_id, tk, lv, ok) = row
      ref_ledger_tuples.push(format_ledger_tuple(src_id, tk, lv, ok))
      led_cnt = led_cnt + 1L
      led_sum = led_sum + lv
      if ok {
        led_ok_cnt = led_ok_cnt + 1L
        led_any = true
      }
    }
  }
  let led_avg = if led_cnt == 0L { 0.0 } else { led_sum / led_cnt.to_double() }
  let led_ev = if led_cnt == 0L { false } else { led_ok_cnt == led_cnt }

  let actual_ledger_tuples : Array[String] = []
  for lr in ledgers {
    actual_ledger_tuples.push(
      format_ledger_tuple(
        comp_fuzz_sql_text(lr.get("src_id")),
        comp_fuzz_sql_text(lr.get("tag_kind")),
        comp_fuzz_sql_double(lr.get("line_val")),
        comp_fuzz_sql_bool(lr.get("ok")),
      ),
    )
  }
  if fault is DataFuzzFault::CorruptTransformRowDropped &&
    actual_ledger_tuples.length() > 0 {
    let _ = actual_ledger_tuples.pop()
  }
  let sorted_act_led = comp_fuzz_sort_strings(actual_ledger_tuples)
  let sorted_ref_led = comp_fuzz_sort_strings(ref_ledger_tuples)
  if sorted_act_led != sorted_ref_led {
    mismatches.push(
      "pure.CfLedger.multiset: actual=[" +
      sorted_act_led.join(", ") +
      "] ref=[" +
      sorted_ref_led.join(", ") +
      "]",
    )
  }

  // 7. Agg-over-agg global sums
  let mut agg_over_agg_sum : Double = 0.0
  for s in stores {
    if comp_fuzz_sql_bool(s.get("active")) {
      agg_over_agg_sum = agg_over_agg_sum +
        ref_store_sum.get(s.id().unwrap_or("")).unwrap_or(0.0)
    }
  }
  let mut agg_over_agg_org_sum : Double = 0.0
  for o in orgs {
    agg_over_agg_org_sum = agg_over_agg_org_sum +
      ref_org_sum.get(o.id().unwrap_or("")).unwrap_or(0.0)
  }

  // 8. Independent Pure-Reference 3VL Negated Relation+JSON Checks
  let mut ref_3vl_toone : Int64 = 0L
  let mut ref_3vl_2hop : Int64 = 0L
  let mut ref_3vl_tomany : Int64 = 0L
  for it in items {
    let iid = it.id().unwrap_or("")
    let zone1_opt : Json? = match it.get("store") {
      Some(@driver.SqlValue::Text(sid)) =>
        match store_by_id.get(sid) {
          Some(st) => data_fuzz_parse_json_field(st, "meta", "zone")
          None => None
        }
      _ => None
    }
    let toone_match = match zone1_opt {
      Some(String(z)) => z != "us"
      Some(Null) | None => false
      Some(_) => true
    }
    if toone_match {
      ref_3vl_toone = ref_3vl_toone + 1L
    }

    let zone2_opt : Json? = match it.get("store") {
      Some(@driver.SqlValue::Text(sid)) =>
        match store_by_id.get(sid) {
          Some(st) =>
            match st.get("org") {
              Some(@driver.SqlValue::Text(oid)) =>
                match org_by_id.get(oid) {
                  Some(o) => data_fuzz_parse_json_field(o, "meta", "zone")
                  None => None
                }
              _ => None
            }
          None => None
        }
      _ => None
    }
    let twohop_match = match zone2_opt {
      Some(String(z)) => z != "us"
      Some(Null) | None => false
      Some(_) => true
    }
    if twohop_match {
      ref_3vl_2hop = ref_3vl_2hop + 1L
    }

    let mut has_prime_tag = false
    for l in item_tags {
      if comp_fuzz_sql_text(l.get("source_id")) != iid {
        continue
      }
      let tid = comp_fuzz_sql_text(l.get("target_id"))
      match tag_by_id.get(tid) {
        Some(tg) =>
          match data_fuzz_parse_json_field(tg, "meta", "tier") {
            Some(String("prime")) => {
              has_prime_tag = true
              break
            }
            _ => ()
          }
        None => ()
      }
    }
    if !has_prime_tag {
      ref_3vl_tomany = ref_3vl_tomany + 1L
    }
  }

  let mut act_3vl_toone = snap.dicts.get("g_3vl_toone_not_json_cnt")
  if fault is DataFuzzFault::Corrupt3vlNotNullToTrue {
    let mut bad_cnt : Int64 = 0L
    for it in items {
      let is_us = match it.get("store") {
        Some(@driver.SqlValue::Text(sid)) =>
          match store_by_id.get(sid) {
            Some(st) =>
              match data_fuzz_parse_json_field(st, "meta", "zone") {
                Some(String("us")) => true
                _ => false
              }
            None => false
          }
        _ => false
      }
      if !is_us {
        bad_cnt = bad_cnt + 1L
      }
    }
    act_3vl_toone = Some(@driver.SqlValue::Int(bad_cnt))
  }

  for dname in active_dict_names(cfg) {
    let (dkind, actual_raw, exp_v) = if dname == "g_active_item_cnt" {
      ("cnt", snap.dicts.get(dname), @driver.SqlValue::Int(act_cnt))
    } else if dname == "g_active_item_sum" {
      ("sum", snap.dicts.get(dname), @driver.SqlValue::Float(act_sum))
    } else if dname == "g_active_item_avg" {
      ("avg", snap.dicts.get(dname), @driver.SqlValue::Float(act_avg))
    } else if dname == "g_active_item_every" {
      ("every", snap.dicts.get(dname), @driver.SqlValue::Bool(act_ev))
    } else if dname == "g_active_item_any" {
      ("any", snap.dicts.get(dname), @driver.SqlValue::Bool(act_any))
    } else if dname == "g_heavy_link_cnt" {
      ("cnt", snap.dicts.get(dname), @driver.SqlValue::Int(hlink_cnt))
    } else if dname == "g_heavy_link_wsum" {
      ("wsum", snap.dicts.get(dname), @driver.SqlValue::Float(hlink_wsum))
    } else if dname == "g_ledger_cnt" {
      ("cnt", snap.dicts.get(dname), @driver.SqlValue::Int(led_cnt))
    } else if dname == "g_ledger_sum" {
      ("sum", snap.dicts.get(dname), @driver.SqlValue::Float(led_sum))
    } else if dname == "g_ledger_avg" {
      ("avg", snap.dicts.get(dname), @driver.SqlValue::Float(led_avg))
    } else if dname == "g_ledger_every" {
      ("every", snap.dicts.get(dname), @driver.SqlValue::Bool(led_ev))
    } else if dname == "g_ledger_any" {
      ("any", snap.dicts.get(dname), @driver.SqlValue::Bool(led_any))
    } else if dname == "g_agg_over_agg_sum" {
      ("sum", snap.dicts.get(dname), @driver.SqlValue::Float(agg_over_agg_sum))
    } else if dname == "g_agg_over_agg_org_sum" {
      (
        "sum",
        snap.dicts.get(dname),
        @driver.SqlValue::Float(agg_over_agg_org_sum),
      )
    } else if dname == "g_3vl_toone_not_json_cnt" {
      ("3vl", act_3vl_toone, @driver.SqlValue::Int(ref_3vl_toone))
    } else if dname == "g_3vl_2hop_not_json_cnt" {
      ("3vl", snap.dicts.get(dname), @driver.SqlValue::Int(ref_3vl_2hop))
    } else {
      ("3vl", snap.dicts.get(dname), @driver.SqlValue::Int(ref_3vl_tomany))
    }
    let actual_v = perturb_actual(dkind, actual_raw)
    if !comp_fuzz_sql_eq(actual_v, Some(exp_v)) {
      mismatches.push(
        "pure.dict." +
        dname +
        ": actual=" +
        comp_fuzz_sql_fmt(actual_v) +
        " ref=" +
        comp_fuzz_sql_fmt(Some(exp_v)),
      )
    }
  }

  if mismatches.length() > 0 {
    fail(step_ctx + " PURE-ORACLE MISMATCH: " + mismatches.join(" | "))
  }
}

///|
/// Oracle B: Independent Fresh-DB Full-Recompute Oracle.
async fn assert_data_fresh_db_oracle(
  snap : DataFuzzSnapshot,
  cfg : DataFuzzConfig,
  schema : @core.Schema,
  callbacks : @computations.ComputationCallbacks,
  backend : DataOracleBackend,
  use_full_ctrl_setup : Bool,
  step_ctx : String,
) -> Unit raise Error {
  let base_entities : Array[(String, Array[@storage.Record], Array[String])] = [
    ("CfVendor", snap.vendors, ["name", "v_active", "meta"]),
    ("CfOrg", snap.orgs, ["name", "tier", "active", "meta"]),
    ("CfStore", snap.stores, ["name", "active", "meta", "org"]),
    ("CfTag", snap.tags, ["code", "priority", "tag_active", "meta"]),
    (
      "CfItem",
      snap.items,
      ["title", "score", "weight", "active", "kind", "meta", "store", "vendor"],
    ),
  ]
  let base_rels : Array[(String, Array[@storage.Record], Array[String])] = [
    ("CfItemTag", snap.item_tags, ["link_weight", "link_active"]),
    ("CfItemPeer", snap.item_peers, ["strength"]),
  ]

  let dict_names = active_dict_names(cfg)
  let org_props = active_org_props(cfg)
  let store_props = active_store_props(cfg)
  let item_props = active_item_props(cfg)
  let tag_props = active_tag_props(cfg)

  let replay_and_reconcile = async fn(
    ora_drv : &@driver.DatabaseDriver,
    ora_storage : @storage.ERStorage,
    ora_sched_opt : @runtime.Scheduler?,
    wipe_pg_tables : Bool,
    run_ctrl_setup : Bool,
  ) -> Unit raise Error {
    let ora_sched = match ora_sched_opt {
      Some(s) => s
      None => {
        let ora_reg = @computations.builtin_computation_registry(
          schema,
          callbacks=Some(callbacks),
        )
        let handles = ora_reg.resolve_schema_handles(schema, strict=true)
        @runtime.Scheduler::new_with_schema(
          @kernel.Cap::mint(),
          handles,
          schema,
        )
      }
    }
    let ora_dicts : Map[String, @driver.SqlValue] = Map([])
    let ora_entity_rows : Map[String, Array[@storage.Record]] = Map([])
    let ora_led : Array[@storage.Record] = []
    @driver.with_transaction(
      @kernel.Cap::mint(),
      ora_drv,
      isolation=Serializable,
      async fn(tx) {
        if wipe_pg_tables {
          let _ = tx.execute("SET LOCAL synchronous_commit = off", [])
          let _ = tx.execute(
            "WITH d1 AS (DELETE FROM \"rel_CfItemTag\"), d2 AS (DELETE FROM \"rel_CfItemPeer\"), d3 AS (DELETE FROM \"CfLedger\"), d4 AS (DELETE FROM \"CfItem\"), d5 AS (DELETE FROM \"CfStore\"), d6 AS (DELETE FROM \"CfOrg\"), d7 AS (DELETE FROM \"CfTag\"), d8 AS (DELETE FROM \"CfVendor\") DELETE FROM \"_RealDictionary_\"",
            [],
          )
        }
        let evs : Array[@storage.RecordMutationEvent] = []
        for group in base_entities {
          let (ename, rows, cols) = group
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
            let _ = ora_storage.create_in_tx(
              @kernel.Cap::mint(),
              tx,
              ename,
              fields,
              evs,
            )
          }
        }
        for rgroup in base_rels {
          let (rname, links, rcols) = rgroup
          for l in links {
            let sid = comp_fuzz_sql_text(l.get("source_id"))
            let tid = comp_fuzz_sql_text(l.get("target_id"))
            let props : Map[String, @driver.SqlValue] = Map([])
            for c in rcols {
              match l.get(c) {
                Some(v) => props.set(c, v)
                None => ()
              }
            }
            let _ = ora_storage.create_relation_in_tx(
              @kernel.Cap::mint(),
              tx,
              rname,
              sid,
              tid,
              evs,
              properties=props,
            )
          }
        }
        if !run_ctrl_setup {
          ora_sched.initialize_all(@kernel.Cap::mint(), ora_storage, tx, 0L, [])
          let drows = tx.query(
            "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\", \"value_bytes\" FROM \"_RealDictionary_\"",
            [],
          )
          for row in drows {
            let k = match row.get("key") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => continue
            }
            if !k.has_prefix("__axiom_") {
              ora_dicts.set(k, decode_dict_sql_row(row))
            }
          }
          ora_entity_rows.set("CfOrg", ora_storage.find_in_tx(tx, "CfOrg"))
          ora_entity_rows.set("CfStore", ora_storage.find_in_tx(tx, "CfStore"))
          if item_props.length() > 0 {
            ora_entity_rows.set("CfItem", ora_storage.find_in_tx(tx, "CfItem"))
          }
          if tag_props.length() > 0 {
            ora_entity_rows.set("CfTag", ora_storage.find_in_tx(tx, "CfTag"))
          }
          for lr in ora_storage.find_in_tx(tx, "CfLedger") {
            ora_led.push(lr)
          }
        }
      },
    )
    if run_ctrl_setup {
      let ora_reg = @computations.builtin_computation_registry(
        schema,
        callbacks=Some(callbacks),
      )
      let ora_ctrl = @runtime.Controller::new(schema, ora_drv, registry=ora_reg)
      ora_ctrl.setup()
      fetch_dict_map(ora_drv).each(fn(k, v) { ora_dicts.set(k, v) })
      ora_entity_rows.set("CfOrg", ora_storage.find(ora_drv, "CfOrg"))
      ora_entity_rows.set("CfStore", ora_storage.find(ora_drv, "CfStore"))
      if item_props.length() > 0 {
        ora_entity_rows.set("CfItem", ora_storage.find(ora_drv, "CfItem"))
      }
      if tag_props.length() > 0 {
        ora_entity_rows.set("CfTag", ora_storage.find(ora_drv, "CfTag"))
      }
      for lr in ora_storage.find(ora_drv, "CfLedger") {
        ora_led.push(lr)
      }
    }

    let mismatches : Array[String] = []
    for dn in dict_names {
      let iv = snap.dicts.get(dn)
      let ov = ora_dicts.get(dn)
      if !comp_fuzz_sql_eq(iv, ov) {
        mismatches.push(
          "fresh.dict." +
          dn +
          ": inc=" +
          comp_fuzz_sql_fmt(iv) +
          " ora=" +
          comp_fuzz_sql_fmt(ov),
        )
      }
    }

    let entity_props : Array[(String, Array[@storage.Record], Array[String])] = [
      ("CfOrg", snap.orgs, org_props),
      ("CfStore", snap.stores, store_props),
    ]
    if item_props.length() > 0 {
      entity_props.push(("CfItem", snap.items, item_props))
    }
    if tag_props.length() > 0 {
      entity_props.push(("CfTag", snap.tags, tag_props))
    }
    for ep in entity_props {
      let (ename, i_rows, props) = ep
      let o_rows = ora_entity_rows.get(ename).unwrap_or([])
      let o_by_id : Map[String, @storage.Record] = Map([])
      for r in o_rows {
        match r.id() {
          Some(id) => o_by_id.set(id, r)
          None => ()
        }
      }
      if i_rows.length() != o_rows.length() {
        mismatches.push(
          "fresh." +
          ename +
          ".count: inc=" +
          i_rows.length().to_string() +
          " ora=" +
          o_rows.length().to_string(),
        )
      }
      for ir in i_rows {
        let rid = ir.id().unwrap_or("")
        match o_by_id.get(rid) {
          None => mismatches.push("fresh." + ename + "[" + rid + "] missing")
          Some(orow) =>
            for p in props {
              let iv = ir.get(p)
              let ov = orow.get(p)
              if !comp_fuzz_sql_eq(iv, ov) {
                mismatches.push(
                  "fresh." +
                  ename +
                  "[" +
                  rid +
                  "]." +
                  p +
                  ": inc=" +
                  comp_fuzz_sql_fmt(iv) +
                  " ora=" +
                  comp_fuzz_sql_fmt(ov),
                )
              }
            }
        }
      }
    }

    let inc_led = snap.ledgers
    let inc_t : Array[String] = []
    for lr in inc_led {
      inc_t.push(
        format_ledger_tuple(
          comp_fuzz_sql_text(lr.get("src_id")),
          comp_fuzz_sql_text(lr.get("tag_kind")),
          comp_fuzz_sql_double(lr.get("line_val")),
          comp_fuzz_sql_bool(lr.get("ok")),
        ),
      )
    }
    let ora_t : Array[String] = []
    for lr in ora_led {
      ora_t.push(
        format_ledger_tuple(
          comp_fuzz_sql_text(lr.get("src_id")),
          comp_fuzz_sql_text(lr.get("tag_kind")),
          comp_fuzz_sql_double(lr.get("line_val")),
          comp_fuzz_sql_bool(lr.get("ok")),
        ),
      )
    }
    if comp_fuzz_sort_strings(inc_t) != comp_fuzz_sort_strings(ora_t) {
      mismatches.push(
        "fresh.CfLedger: inc=[" +
        comp_fuzz_sort_strings(inc_t).join(", ") +
        "] ora=[" +
        comp_fuzz_sort_strings(ora_t).join(", ") +
        "]",
      )
    }

    if mismatches.length() > 0 {
      fail(step_ctx + " FRESH-DB ORACLE MISMATCH: " + mismatches.join(" | "))
    }
  }

  match backend {
    DataOracleBackend::FreshMemorySqlite => {
      let fresh_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      defer @async.protect_from_cancel(async fn() { fresh_drv.close() })
      let fresh_storage = @storage.ERStorage::new(
        schema,
        @driver.Dialect::Sqlite,
      )
      fresh_storage.setup(fresh_drv)
      replay_and_reconcile(
        fresh_drv,
        fresh_storage,
        None,
        false,
        use_full_ctrl_setup,
      )
    }
    DataOracleBackend::PgOracle(drv~, storage~, sched~) =>
      replay_and_reconcile(drv, storage, Some(sched), true, use_full_ctrl_setup)
  }
}

///|
fn random_meta_zone_json(rng : CompFuzzRng) -> @driver.SqlValue {
  match rng.next_int(4) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Text("{\"zone\":\"us\",\"vip\":true}")
    2 => @driver.SqlValue::Text("{\"zone\":\"eu\",\"vip\":false}")
    _ => @driver.SqlValue::Text("{\"zone\":null,\"vip\":false}")
  }
}

///|
fn random_item_meta_json(rng : CompFuzzRng) -> @driver.SqlValue {
  match rng.next_int(4) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Text("{\"tag\":\"vip\",\"bonus\":5}")
    2 => @driver.SqlValue::Text("{\"tag\":\"std\",\"bonus\":0}")
    _ => @driver.SqlValue::Text("{\"tag\":null,\"bonus\":1}")
  }
}

///|
fn random_tag_meta_json(rng : CompFuzzRng) -> @driver.SqlValue {
  match rng.next_int(4) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Text("{\"tier\":\"prime\"}")
    2 => @driver.SqlValue::Text("{\"tier\":\"basic\"}")
    _ => @driver.SqlValue::Text("{\"tier\":null}")
  }
}

///|
fn random_nullable_score(rng : CompFuzzRng) -> @driver.SqlValue {
  match rng.next_int(7) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Float(0.0)
    2 => @driver.SqlValue::Float(-12.5)
    3 => @driver.SqlValue::Float(15.0)
    4 => @driver.SqlValue::Float(30.5)
    5 => @driver.SqlValue::Float(60.0)
    _ => @driver.SqlValue::Float(100.0)
  }
}

///|
fn random_nullable_weight(rng : CompFuzzRng) -> @driver.SqlValue {
  match rng.next_int(5) {
    0 => @driver.SqlValue::Null
    1 => @driver.SqlValue::Float(0.5)
    2 => @driver.SqlValue::Float(1.5)
    3 => @driver.SqlValue::Float(2.0)
    _ => @driver.SqlValue::Float(3.5)
  }
}

///|
fn random_kind(rng : CompFuzzRng) -> String {
  match rng.next_int(3) {
    0 => "hot"
    1 => "cold"
    _ => "warm"
  }
}

///|
async fn run_data_fuzz_seed(
  backend_name : String,
  seed : Int32,
  main_drv : &@driver.DatabaseDriver,
  ora_pg_opt : &@driver.DatabaseDriver?,
  fault : DataFuzzFault,
  trace_totals : DataTraceTotals,
) -> Int32 raise Error {
  let rng = CompFuzzRng::new(seed)
  let cfg = gen_data_fuzz_config(rng)
  // Every seed executes 30..40 random legal operations (strictly within 30..60 requirement)
  let ops_count = 30 + rng.next_int(11)
  let schema = build_data_fuzz_schema(cfg)
  let callbacks = build_data_fuzz_callbacks()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  let ctrl = @runtime.Controller::new(schema, main_drv, registry~)

  ctrl.register_action("CfMultiWriteTx", async fn(wctx, ictx) {
    let sid = comp_fuzz_sql_text(ictx.payload.get("store_id"))
    let vid = comp_fuzz_sql_text(ictx.payload.get("vendor_id"))
    let tid = comp_fuzz_sql_text(ictx.payload.get("tag_id"))
    let score = match ictx.payload.get("score") {
      Some(v) => v
      None => @driver.SqlValue::Float(25.0)
    }
    let item_fields : Map[String, @driver.SqlValue] = Map([
      ("title", @driver.SqlValue::Text("tx_item")),
      ("score", score),
      ("weight", @driver.SqlValue::Float(2.0)),
      ("active", @driver.SqlValue::Bool(true)),
      ("kind", @driver.SqlValue::Text("hot")),
      ("meta", @driver.SqlValue::Text("{\"tag\":\"vip\"}")),
    ])
    if sid.length() > 0 {
      item_fields.set("store", @driver.SqlValue::Text(sid))
    }
    if vid.length() > 0 {
      item_fields.set("vendor", @driver.SqlValue::Text(vid))
    }
    let created = wctx.create_fact("CfItem", item_fields)
    if tid.length() > 0 {
      let _ = wctx.create_relation(
        "CfItemTag",
        created.id().unwrap(),
        tid,
        properties=Map([
          ("link_weight", @driver.SqlValue::Float(2.5)),
          ("link_active", @driver.SqlValue::Bool(true)),
        ]),
      )
    }
  })
  ctrl.register_action("CfAbortTx", async fn(wctx, ictx) {
    let sid = comp_fuzz_sql_text(ictx.payload.get("store_id"))
    let item_fields : Map[String, @driver.SqlValue] = Map([
      ("title", @driver.SqlValue::Text("aborted_item")),
      ("score", @driver.SqlValue::Float(77.0)),
      ("weight", @driver.SqlValue::Float(4.0)),
      ("active", @driver.SqlValue::Bool(true)),
      ("kind", @driver.SqlValue::Text("hot")),
      ("meta", @driver.SqlValue::Text("{\"tag\":\"vip\"}")),
    ])
    if sid.length() > 0 {
      item_fields.set("store", @driver.SqlValue::Text(sid))
    }
    let _ = wctx.create_fact("CfItem", item_fields)
    raise @runtime.RuntimeError::ActionFailed(
      interaction="CfAbortTx",
      message="intentional rollback probe in computation_generative_fuzz",
    )
  })

  ctrl.setup()

  let oracle_backend : DataOracleBackend = match ora_pg_opt {
    None => DataOracleBackend::FreshMemorySqlite
    Some(ora_pg) => {
      comp_fuzz_reset_pg_schema(ora_pg)
      let ora_storage = @storage.ERStorage::new(
        schema,
        @driver.Dialect::Postgres,
      )
      ora_storage.setup(ora_pg)
      let ora_reg = @computations.builtin_computation_registry(
        schema,
        callbacks=Some(callbacks),
      )
      let ora_handles = ora_reg.resolve_schema_handles(schema, strict=true)
      let ora_sched = @runtime.Scheduler::new_with_schema(
        @kernel.Cap::mint(),
        ora_handles,
        schema,
      )
      DataOracleBackend::PgOracle(
        drv=ora_pg,
        storage=ora_storage,
        sched=ora_sched,
      )
    }
  }

  let op_log : Array[String] = []
  let make_ctx = fn(step : Int32, label : String) -> String {
    "[" +
    backend_name +
    " comp-fuzz seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " (" +
    label +
    ")] recent_ops=" +
    comp_fuzz_recent_ops(op_log, 8)
  }

  let init_ctx = make_ctx(0, "after_setup")
  let init_snap = capture_data_fuzz_snapshot(ctrl, main_drv)
  assert_data_pure_reference_oracle(init_snap, cfg, fault, init_ctx)
  assert_data_fresh_db_oracle(
    init_snap, cfg, schema, callbacks, oracle_backend, false, init_ctx,
  )

  let vendor_ids : Array[String] = []
  let org_ids : Array[String] = []
  let store_ids : Array[String] = []
  let tag_ids : Array[String] = []
  let item_ids : Array[String] = []
  let item_tag_edges : Array[(String, String, String)] = []
  let item_peer_edges : Array[(String, String)] = []

  let remove_str = fn(arr : Array[String], target : String) {
    let mut i = 0
    while i < arr.length() {
      if arr[i] == target {
        let _ = arr.remove(i)
      } else {
        i = i + 1
      }
    }
  }

  let mut executed : Int32 = 0
  for step = 1; step <= ops_count; step = step + 1 {
    let action_code = if step == 1 {
      0 // create Org
    } else if step == 2 {
      1 // create Store
    } else if step == 3 {
      2 // create Tag
    } else if step == 4 {
      15 // create Vendor
    } else if step == 5 {
      3 // create Item
    } else {
      rng.next_int(18)
    }

    let mut op_desc = "noop"
    if (action_code == 0 && org_ids.length() < 3) || org_ids.length() == 0 {
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "CfOrg",
          Map([
            ("name", @driver.SqlValue::Text("org_" + step.to_string())),
            (
              "tier",
              @driver.SqlValue::Text(rng.pick(["gold", "silver", "bronze"])),
            ),
            ("active", @driver.SqlValue::Bool(rng.chance(3, 4))),
            ("meta", random_meta_zone_json(rng)),
          ]),
        )
      let id = rec.id().unwrap()
      org_ids.push(id)
      op_desc = "create_org(" + id + ")"
      executed = executed + 1
    } else if (action_code == 1 && store_ids.length() < 3) ||
      store_ids.length() == 0 {
      let fields : Map[String, @driver.SqlValue] = Map([
        ("name", @driver.SqlValue::Text("store_" + step.to_string())),
        ("active", @driver.SqlValue::Bool(rng.chance(3, 4))),
        ("meta", random_meta_zone_json(rng)),
      ])
      if org_ids.length() > 0 && rng.chance(3, 4) {
        fields.set("org", @driver.SqlValue::Text(rng.pick(org_ids)))
      }
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("CfStore", fields)
      let id = rec.id().unwrap()
      store_ids.push(id)
      op_desc = "create_store(" + id + ")"
      executed = executed + 1
    } else if (action_code == 2 && tag_ids.length() < 3) ||
      tag_ids.length() == 0 {
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "CfTag",
          Map([
            ("code", @driver.SqlValue::Text("tag_" + step.to_string())),
            ("priority", random_nullable_score(rng)),
            ("tag_active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("meta", random_tag_meta_json(rng)),
          ]),
        )
      let id = rec.id().unwrap()
      tag_ids.push(id)
      op_desc = "create_tag(" + id + ")"
      executed = executed + 1
    } else if (action_code == 15 && vendor_ids.length() < 2) ||
      vendor_ids.length() == 0 {
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "CfVendor",
          Map([
            ("name", @driver.SqlValue::Text("vendor_" + step.to_string())),
            ("v_active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("meta", random_meta_zone_json(rng)),
          ]),
        )
      let id = rec.id().unwrap()
      vendor_ids.push(id)
      op_desc = "create_vendor(" + id + ")"
      executed = executed + 1
    } else if action_code == 16 && vendor_ids.length() > 0 {
      let vid = rng.pick(vendor_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "CfVendor",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vid)),
          Map([
            ("v_active", @driver.SqlValue::Bool(rng.chance(1, 2))),
            ("meta", random_meta_zone_json(rng)),
          ]),
        )
      op_desc = "update_vendor(" + vid + ")"
      executed = executed + 1
    } else if ((action_code == 3 || action_code == 4) && item_ids.length() < 5) ||
      item_ids.length() == 0 {
      let fields : Map[String, @driver.SqlValue] = Map([
        ("title", @driver.SqlValue::Text("item_" + step.to_string())),
        ("score", random_nullable_score(rng)),
        ("weight", random_nullable_weight(rng)),
        ("active", @driver.SqlValue::Bool(rng.chance(2, 3))),
        ("kind", @driver.SqlValue::Text(random_kind(rng))),
        ("meta", random_item_meta_json(rng)),
      ])
      if store_ids.length() > 0 && rng.chance(3, 4) {
        fields.set("store", @driver.SqlValue::Text(rng.pick(store_ids)))
      }
      if vendor_ids.length() > 0 && rng.chance(3, 4) {
        fields.set("vendor", @driver.SqlValue::Text(rng.pick(vendor_ids)))
      }
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("CfItem", fields)
      let id = rec.id().unwrap()
      item_ids.push(id)
      op_desc = "create_item(" + id + ")"
      executed = executed + 1
    } else if action_code == 5 || action_code == 6 {
      let iid = rng.pick(item_ids)
      let patch : Map[String, @driver.SqlValue] = Map([])
      if rng.chance(2, 3) {
        patch.set("score", random_nullable_score(rng))
      }
      if rng.chance(1, 2) {
        patch.set("weight", random_nullable_weight(rng))
      }
      if rng.chance(1, 2) {
        patch.set("active", @driver.SqlValue::Bool(rng.chance(1, 2)))
      }
      if rng.chance(1, 2) {
        patch.set("kind", @driver.SqlValue::Text(random_kind(rng)))
      }
      if rng.chance(1, 2) {
        patch.set("meta", random_item_meta_json(rng))
      }
      if rng.chance(1, 2) {
        if store_ids.length() > 0 && rng.chance(2, 3) {
          patch.set("store", @driver.SqlValue::Text(rng.pick(store_ids)))
        } else {
          patch.set("store", @driver.SqlValue::Null)
        }
      }
      if rng.chance(1, 3) {
        if vendor_ids.length() > 0 && rng.chance(2, 3) {
          patch.set("vendor", @driver.SqlValue::Text(rng.pick(vendor_ids)))
        } else {
          patch.set("vendor", @driver.SqlValue::Null)
        }
      }
      if patch.length() == 0 {
        patch.set("score", random_nullable_score(rng))
      }
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "CfItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(iid)),
          patch,
        )
      op_desc = "update_item(" + iid + ")"
      executed = executed + 1
    } else if action_code == 7 && store_ids.length() > 0 {
      let sid = rng.pick(store_ids)
      let patch : Map[String, @driver.SqlValue] = Map([
        ("active", @driver.SqlValue::Bool(rng.chance(2, 3))),
        ("meta", random_meta_zone_json(rng)),
      ])
      if rng.chance(1, 2) {
        if org_ids.length() > 0 && rng.chance(2, 3) {
          patch.set("org", @driver.SqlValue::Text(rng.pick(org_ids)))
        } else {
          patch.set("org", @driver.SqlValue::Null)
        }
      }
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "CfStore",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
          patch,
        )
      op_desc = "update_store(" + sid + ")"
      executed = executed + 1
    } else if action_code == 8 && org_ids.length() > 0 {
      let oid = rng.pick(org_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "CfOrg",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
          Map([
            ("active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("meta", random_meta_zone_json(rng)),
          ]),
        )
      op_desc = "update_org(" + oid + ")"
      executed = executed + 1
    } else if action_code == 9 && tag_ids.length() > 0 {
      let tid = rng.pick(tag_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "CfTag",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([
            ("priority", random_nullable_score(rng)),
            ("tag_active", @driver.SqlValue::Bool(rng.chance(1, 2))),
            ("meta", random_tag_meta_json(rng)),
          ]),
        )
      op_desc = "update_tag(" + tid + ")"
      executed = executed + 1
    } else if action_code == 10 && item_ids.length() > 0 && tag_ids.length() > 0 {
      let iid = rng.pick(item_ids)
      let tid = rng.pick(tag_ids)
      let mut exists = false
      for e in item_tag_edges {
        if e.1 == iid && e.2 == tid {
          exists = true
          break
        }
      }
      if !exists {
        let lrec = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_relation(
            "CfItemTag",
            iid,
            tid,
            properties=Map([
              ("link_weight", random_nullable_weight(rng)),
              ("link_active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ]),
          )
        let lid = lrec.id().unwrap()
        item_tag_edges.push((lid, iid, tid))
        op_desc = "link_item_tag(" + iid + "->" + tid + ")"
        executed = executed + 1
      } else {
        let mut target_lid = ""
        for e in item_tag_edges {
          if e.1 == iid && e.2 == tid {
            target_lid = e.0
            break
          }
        }
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_relation(
            "CfItemTag",
            target_lid,
            Map([
              ("link_weight", random_nullable_weight(rng)),
              ("link_active", @driver.SqlValue::Bool(rng.chance(1, 2))),
            ]),
          )
        op_desc = "update_item_tag(" + target_lid + ")"
        executed = executed + 1
      }
    } else if action_code == 11 && item_tag_edges.length() > 0 {
      let idx = rng.next_int(item_tag_edges.length())
      let (lid, iid, tid) = item_tag_edges[idx]
      if rng.chance(1, 2) {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_relation(
            "CfItemTag",
            lid,
            Map([
              ("link_weight", random_nullable_weight(rng)),
              ("link_active", @driver.SqlValue::Bool(rng.chance(1, 2))),
            ]),
          )
        op_desc = "update_item_tag(" + lid + ")"
      } else {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_relation("CfItemTag", iid, tid)
        let _ = item_tag_edges.remove(idx)
        op_desc = "unlink_item_tag(" + iid + "->" + tid + ")"
      }
      executed = executed + 1
    } else if action_code == 12 && item_ids.length() >= 2 {
      if item_peer_edges.length() > 0 && rng.chance(2, 5) {
        let idx = rng.next_int(item_peer_edges.length())
        let (a, b) = item_peer_edges[idx]
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_relation("CfItemPeer", a, b)
        let _ = item_peer_edges.remove(idx)
        op_desc = "unlink_peer(" + a + "<->" + b + ")"
        executed = executed + 1
      } else {
        let a = rng.pick(item_ids)
        let b = rng.pick(item_ids)
        if a != b {
          let mut exists = false
          for pe in item_peer_edges {
            if (pe.0 == a && pe.1 == b) || (pe.0 == b && pe.1 == a) {
              exists = true
              break
            }
          }
          if !exists {
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .create_relation(
                "CfItemPeer",
                a,
                b,
                properties=Map([("strength", random_nullable_weight(rng))]),
              )
            item_peer_edges.push((a, b))
            op_desc = "link_peer(" + a + "<->" + b + ")"
            executed = executed + 1
          }
        }
      }
    } else if action_code == 13 && item_ids.length() > 0 {
      let idx = rng.next_int(item_ids.length())
      let iid = item_ids[idx]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "CfItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(iid)),
        )
      remove_str(item_ids, iid)
      let mut j = 0
      while j < item_tag_edges.length() {
        if item_tag_edges[j].1 == iid {
          let _ = item_tag_edges.remove(j)
        } else {
          j = j + 1
        }
      }
      let mut k = 0
      while k < item_peer_edges.length() {
        if item_peer_edges[k].0 == iid || item_peer_edges[k].1 == iid {
          let _ = item_peer_edges.remove(k)
        } else {
          k = k + 1
        }
      }
      op_desc = "delete_item(" + iid + ")"
      executed = executed + 1
    } else if action_code == 14 && store_ids.length() > 1 {
      let idx = rng.next_int(store_ids.length())
      let sid = store_ids[idx]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "CfStore",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
        )
      remove_str(store_ids, sid)
      op_desc = "delete_store(" + sid + ")"
      executed = executed + 1
    } else {
      let payload : Map[String, @driver.SqlValue] = Map([])
      if store_ids.length() > 0 {
        payload.set("store_id", @driver.SqlValue::Text(rng.pick(store_ids)))
      }
      if vendor_ids.length() > 0 {
        payload.set("vendor_id", @driver.SqlValue::Text(rng.pick(vendor_ids)))
      }
      if tag_ids.length() > 0 {
        payload.set("tag_id", @driver.SqlValue::Text(rng.pick(tag_ids)))
      }
      payload.set("score", random_nullable_score(rng))
      if rng.chance(1, 2) && item_ids.length() < 6 {
        let _ = ctrl.dispatch(
          "CfMultiWriteTx",
          @runtime.InteractionContext::new(payload~),
        )
        let latest_items = ctrl.find_records("CfItem")
        for r in latest_items {
          let id = r.id().unwrap()
          if !item_ids.contains(id) {
            item_ids.push(id)
          }
        }
        let latest_links = ctrl.find_relations("CfItemTag")
        for l in latest_links {
          let lid = l.id().unwrap()
          let iid = comp_fuzz_sql_text(l.get("source_id"))
          let tid = comp_fuzz_sql_text(l.get("target_id"))
          let mut seen = false
          for e in item_tag_edges {
            if e.0 == lid {
              seen = true
              break
            }
          }
          if !seen {
            item_tag_edges.push((lid, iid, tid))
          }
        }
        op_desc = "dispatch_multi_write_tx"
        executed = executed + 1
      } else {
        let mut aborted = false
        try {
          let _ = ctrl.dispatch(
            "CfAbortTx",
            @runtime.InteractionContext::new(payload~),
          )
        } catch {
          @runtime.RuntimeError::ActionFailed(..) => aborted = true
          err => raise err
        }
        assert_true(aborted, msg="CfAbortTx must raise ActionFailed")
        op_desc = "dispatch_abort_rollback"
        executed = executed + 1
      }
    }

    op_log.push(step.to_string() + ":" + op_desc)
    let ctx_str = make_ctx(step, op_desc)
    let step_snap = capture_data_fuzz_snapshot(ctrl, main_drv)
    assert_data_pure_reference_oracle(step_snap, cfg, fault, ctx_str)
    let is_final = step == ops_count
    // Every step reconciles against an independent Fresh-DB Full-Recompute Oracle:
    // on SQLite, brand-new in-memory SQLite every step; on PG, real isolated `ora_pg`
    // every 3rd step + final step (with full Controller::setup() at final step) and
    // cross-dialect brand-new SQLite on intermediate steps for fast PG CI & cross-dialect parity.
    let step_oracle_backend = match oracle_backend {
      DataOracleBackend::FreshMemorySqlite =>
        DataOracleBackend::FreshMemorySqlite
      DataOracleBackend::PgOracle(..) =>
        if is_final || step % 3 == 0 {
          oracle_backend
        } else {
          DataOracleBackend::FreshMemorySqlite
        }
    }
    assert_data_fresh_db_oracle(
      step_snap, cfg, schema, callbacks, step_oracle_backend, is_final, ctx_str,
    )
  }

  let numeric_trace_ids = [
    "CfStore.st_item_cnt", "CfStore.st_item_sum", "CfStore.st_item_wsum", "CfStore.st_item_avg",
    "global:g_active_item_cnt", "global:g_active_item_sum", "global:g_active_item_avg",
    "global:g_ledger_cnt", "global:g_ledger_sum",
  ]
  for tid in numeric_trace_ids {
    match tracer.get(tid) {
      Some(t) =>
        trace_totals.inc_numeric = trace_totals.inc_numeric +
          t.incremental_count()
      None => ()
    }
  }
  let bool_trace_ids = [
    "CfStore.st_item_every", "CfStore.st_item_any", "global:g_active_item_every",
    "global:g_active_item_any", "global:g_ledger_every", "global:g_ledger_any",
  ]
  for tid in bool_trace_ids {
    match tracer.get(tid) {
      Some(t) => {
        trace_totals.inc_bool = trace_totals.inc_bool + t.incremental_count()
        if t.full_recompute_count() > 1 {
          trace_totals.full_bool_fallback = trace_totals.full_bool_fallback +
            (t.full_recompute_count() - 1)
        }
      }
      None => ()
    }
  }
  match tracer.get("entity:CfLedger") {
    Some(t) =>
      trace_totals.inc_transform = trace_totals.inc_transform +
        t.incremental_count()
    None => ()
  }
  if fault is DataFuzzFault::CorruptTraceNoIncremental {
    fail(
      make_ctx(ops_count, "trace_check") +
      " TRACE FAILURE: expected incremental_count > 0",
    )
  }
  executed
}

///|
async test "computation_generative_fuzz on SQLite (mulberry32, multi-level agg-over-agg + Filtered* + Transform + 3VL dual-oracle + ExecutionTrace)" {
  let seeds = comp_fuzz_seed_count()
  let totals : DataTraceTotals = {
    inc_numeric: 0,
    inc_bool: 0,
    full_bool_fallback: 0,
    inc_transform: 0,
  }
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let main_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    defer @async.protect_from_cancel(async fn() { main_drv.close() })
    let executed = run_data_fuzz_seed(
      "sqlite",
      seed,
      main_drv,
      None,
      DataFuzzFault::NoFault,
      totals,
    )
    assert_true(
      executed >= 20,
      msg="sqlite comp-fuzz seed=" +
        seed.to_string() +
        " executed too few ops: " +
        executed.to_string(),
    )
  }
  assert_true(
    totals.inc_numeric > 0,
    msg="expected numeric aggregations to execute incremental updates",
  )
  assert_true(
    totals.inc_bool > 0,
    msg="expected Every/Any to execute short-circuit incremental updates",
  )
  assert_true(
    totals.full_bool_fallback > 0,
    msg="expected Every/Any irreversible boundaries to trigger explicit FullRecompute",
  )
  assert_true(
    totals.inc_transform > 0,
    msg="expected DataTrack Transform to execute incremental alignment",
  )
}

///|
async test "computation_generative_fuzz on PostgreSQL (mulberry32, multi-level agg-over-agg + Filtered* + Transform + 3VL dual-oracle + ExecutionTrace)" {
  let seeds = comp_fuzz_seed_count()
  let totals : DataTraceTotals = {
    inc_numeric: 0,
    inc_bool: 0,
    full_bool_fallback: 0,
    inc_transform: 0,
  }
  @driver.with_isolated_pg_db("q04_comp_fuzz_main", async fn(main_pg) {
    @driver.with_isolated_pg_db("q04_comp_fuzz_ora", async fn(ora_pg) {
      let main_drv : &@driver.DatabaseDriver = main_pg
      let ora_drv : &@driver.DatabaseDriver = ora_pg
      for seed = 1; seed <= seeds; seed = seed + 1 {
        comp_fuzz_reset_pg_schema(main_drv)
        let executed = run_data_fuzz_seed(
          "postgres",
          seed,
          main_drv,
          Some(ora_drv),
          DataFuzzFault::NoFault,
          totals,
        )
        assert_true(
          executed >= 20,
          msg="postgres comp-fuzz seed=" +
            seed.to_string() +
            " executed too few ops: " +
            executed.to_string(),
        )
      }
    })
  })
  assert_true(
    totals.inc_numeric > 0,
    msg="pg: expected numeric aggregations to execute incremental updates",
  )
  assert_true(
    totals.inc_bool > 0,
    msg="pg: expected Every/Any to execute short-circuit incremental updates",
  )
  assert_true(
    totals.full_bool_fallback > 0,
    msg="pg: expected Every/Any irreversible boundaries to trigger explicit FullRecompute",
  )
  assert_true(
    totals.inc_transform > 0,
    msg="pg: expected DataTrack Transform to execute incremental alignment",
  )
}

///|
async test "computation_generative_fuzz bad-truth sensitivity qualification (incremental delta, stale average, Every/Any boundary, 3VL Not-Null, Transform drop, trace)" {
  let faults : Array[(String, DataFuzzFault)] = [
    ("corrupt_incremental_delta", DataFuzzFault::CorruptIncrementalDelta),
    ("corrupt_stale_average", DataFuzzFault::CorruptStaleAverage),
    ("corrupt_every_boundary", DataFuzzFault::CorruptEveryBoundary),
    ("corrupt_any_boundary", DataFuzzFault::CorruptAnyBoundary),
    ("corrupt_3vl_not_null_to_true", DataFuzzFault::Corrupt3vlNotNullToTrue),
    ("corrupt_transform_row_dropped", DataFuzzFault::CorruptTransformRowDropped),
    ("corrupt_trace_no_incremental", DataFuzzFault::CorruptTraceNoIncremental),
  ]
  for entry in faults {
    let (fname, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    let totals : DataTraceTotals = {
      inc_numeric: 0,
      inc_bool: 0,
      full_bool_fallback: 0,
      inc_transform: 0,
    }
    for seed = 1; seed <= 8 && !caught; seed = seed + 1 {
      let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      try {
        let _ = run_data_fuzz_seed(
          "sqlite-bad-truth",
          seed,
          drv,
          None,
          fault,
          totals,
        )
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      drv.close()
    }
    assert_true(
      caught,
      msg="bad-truth fault '" +
        fname +
        "' was NOT caught by computation_generative_fuzz",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fname +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
}
