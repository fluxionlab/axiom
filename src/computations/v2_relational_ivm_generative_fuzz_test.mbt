///|
/// Axiom v2 Unified Multi-Operator Relational IVM Generative Differential Fuzz Suite:
///
/// Runs deterministic `mulberry32(seed)` operation sequences (`35..50` legal operations
/// per seed; default CI `40` seeds, expandable via `AXIOM_FUZZ_SEEDS=150` to `150` seeds)
/// across a unified multi-module Open Schema exercising ALL Axiom v2 relational IVM
/// operators simultaneously plus multi-level topological cascades:
/// - `Keyed GroupBy` (`Count`, exact `Decimal(18, 4)` `Summation` / `WeightedSummation` /
///   `Average`, `Every`, `Any`) over composite 2-key `KeyEquiJoin(org_code, region)` with
///   cross-group migration (`g1 -> g2`, `g1 -> NULL`, `NULL -> g2`)
/// - Semilattice extrema (`Min` Decimal, `Max` Int, `LatestBy` with `tie_breaker_field`
///   and `id` tie-breaking, deliberate ties, empty groups, and extremum-deletion fallback)
/// - Bilateral `Lookup` (`FuzzEntry.rate_ver_key -> FuzzRateVersion.ver_key`) projecting
///   multiple columns (`resolved_rate` with Decimal default, `resolved_rank` nullable with
///   NULL fallback, `resolved_tag` with String default), including pointer switches, NULL
///   resets, missing keys, target updates, historical non-current version updates, unrelated
///   target column updates, and target deletions
/// - Multi-source multiplicity-safe `KeyedProjection` (`entry: FuzzEntry [active=true]` +
///   `boost: FuzzBoost [enabled=true]` -> `FuzzSummaryView` keyed by `["bucket", "code"]`),
///   asserting primary key `id` stability across every step and multiplicity-safe withdrawal
/// - Multi-level topological cascades:
///   * Level 2A/2B: `Lookup` outputs (`resolved_rate`, `resolved_rank`) feed downstream
///     `FuzzOrg.effective_total` (`Keyed GroupBy Summation` Decimal) & `FuzzOrg.max_resolved_rank` (`Max`)
///   * Level 2C: `KeyedProjection` derived entity `FuzzSummaryView` feeds downstream global
///     `g_summary_count` (`Count`) & `g_summary_weight` (`Summation`)
///
/// Reconciles EVERY step against:
/// 1. An independent pure-reference relational evaluation oracle (zero calls to
///    `src/computations` code paths, exact `@core.DecimalValue` zero-Double arithmetic)
/// 2. Periodic fresh-DB from-zero `setup()` full-recompute reconciliation (both SQLite
///    and real PostgreSQL `127.0.0.1:55439`)
///
/// Includes a 6-fault bad-truth injection self-check verifying that the oracle immediately
/// rejects: missed old-group decrement, stale extremum on delete, Lookup stale field,
/// KeyedProjection multiplicity drop, Decimal float truncation, and dropped cascade updates.

///|
priv enum V2IvmFuzzFault {
  NoFault
  CorruptMissOldGroupDecrement
  CorruptStaleExtremumOnDelete
  CorruptLookupStaleField
  CorruptKpMultiplicityDrop
  CorruptDecimalFloatTruncation
  CorruptCascadeDropped
}

///|
priv struct V2IvmFuzzSnapshot {
  orgs : Array[@storage.Record]
  rate_versions : Array[@storage.Record]
  entries : Array[@storage.Record]
  boosts : Array[@storage.Record]
  summaries : Array[@storage.Record]
  g_summary_count : @driver.SqlValue?
  g_summary_weight : @driver.SqlValue?
}

///|
priv struct V2IvmTraceTotals {
  mut inc_groupby : Int32
  mut inc_bool_witness_loss : Int32
  mut inc_extremum : Int32
  mut inc_lookup : Int32
  mut inc_kp : Int32
}

///|
fn ivm_fuzz_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in ivm fuzz: " + s)
  }
}

///|
fn ivm_fuzz_dec_zero4() -> @core.DecimalValue {
  @core.DecimalValue::zero(scale=4) catch {
    _ => abort("invalid decimal zero")
  }
}

///|
fn ivm_fuzz_dec_opt(v : @driver.SqlValue?) -> @core.DecimalValue? {
  match v {
    Some(@driver.SqlValue::Decimal(d)) => Some(d)
    Some(@driver.SqlValue::Int(i)) =>
      Some(
        @core.DecimalValue::from_int64(i, scale=4) catch {
          _ => ivm_fuzz_dec_zero4()
        },
      )
    _ => None
  }
}

///|
fn ivm_fuzz_str_opt(v : @driver.SqlValue?) -> String? {
  match v {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
}

///|
fn ivm_fuzz_int_opt(v : @driver.SqlValue?) -> Int64? {
  match v {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
}

///|
fn ivm_fuzz_bool_val(v : @driver.SqlValue?) -> Bool {
  match v {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
fn ivm_fuzz_str_eq_opt(a : String?, b : String?) -> Bool {
  match (a, b) {
    (Some(x), Some(y)) => x == y
    _ => false
  }
}

///|
fn ivm_fuzz_codepoint_cmp(a : String, b : String) -> Int32 {
  let ca = a.to_array()
  let cb = b.to_array()
  let min_len = if ca.length() < cb.length() {
    ca.length()
  } else {
    cb.length()
  }
  for i = 0; i < min_len; i = i + 1 {
    if ca[i] < cb[i] {
      return -1
    }
    if ca[i] > cb[i] {
      return 1
    }
  }
  if ca.length() < cb.length() {
    -1
  } else if ca.length() > cb.length() {
    1
  } else {
    0
  }
}

///|
fn build_v2_ivm_fuzz_schema() -> @core.Schema raise Error {
  let org = @core.Entity::new("FuzzOrg", properties=[
    @core.Property::string("org_code"),
    @core.Property::string("region"),
    @core.Property::int("entry_count", nullable=true),
    @core.Property::decimal("amount_sum", precision=18, scale=4, nullable=true),
    @core.Property::decimal(
      "weighted_sum",
      precision=18,
      scale=4,
      nullable=true,
    ),
    @core.Property::decimal("amount_avg", precision=18, scale=4, nullable=true),
    @core.Property::boolean("all_positive", nullable=true),
    @core.Property::boolean("all_positive_ne", nullable=true),
    @core.Property::boolean("any_flagged", nullable=true),
    @core.Property::decimal("min_amount", precision=18, scale=4, nullable=true),
    @core.Property::int("max_score", nullable=true),
    @core.Property::string("latest_label", nullable=true),
    // Level-2 cascades consuming Lookup outputs on FuzzEntry
    @core.Property::decimal(
      "effective_total",
      precision=18,
      scale=4,
      nullable=true,
    ),
    @core.Property::int("max_resolved_rank", nullable=true),
  ])

  let rate_ver = @core.Entity::new("FuzzRateVersion", properties=[
    @core.Property::string("ver_key"),
    @core.Property::decimal("rate", precision=18, scale=4, nullable=true),
    @core.Property::int("rank", nullable=true),
    @core.Property::string("tag", nullable=true),
    @core.Property::string("unused_note", nullable=true),
  ])

  let entry = @core.Entity::new("FuzzEntry", properties=[
    @core.Property::string("org_code", nullable=true),
    @core.Property::string("region", nullable=true),
    @core.Property::boolean("active"),
    @core.Property::decimal("amount", precision=18, scale=4, nullable=true),
    @core.Property::decimal("weight", precision=18, scale=4, nullable=true),
    @core.Property::int("score", nullable=true),
    @core.Property::boolean("flagged"),
    @core.Property::int("seq_ts", nullable=true),
    @core.Property::int("priority", nullable=true),
    @core.Property::string("label", nullable=true),
    @core.Property::string("rate_ver_key", nullable=true),
    @core.Property::string("proj_bucket", nullable=true),
    @core.Property::string("proj_code", nullable=true),
    // Lookup outputs (multi-column Properties mount)
    @core.Property::decimal(
      "resolved_rate",
      precision=18,
      scale=4,
      nullable=true,
    ),
    @core.Property::int("resolved_rank", nullable=true),
    @core.Property::string("resolved_tag", nullable=true),
  ])

  let boost = @core.Entity::new("FuzzBoost", properties=[
    @core.Property::string("proj_bucket", nullable=true),
    @core.Property::string("proj_code", nullable=true),
    @core.Property::boolean("enabled"),
    @core.Property::string("title", nullable=true),
    @core.Property::int("bonus", nullable=true),
  ])

  let summary = @core.Entity::new("FuzzSummaryView", properties=[
    @core.Property::string("bucket"),
    @core.Property::string("code"),
    @core.Property::string("source_tag"),
    @core.Property::string("summary_note", nullable=true),
    @core.Property::int("weight_val"),
  ])

  let g_summary_count = @core.RealDictionary::new(
    "g_summary_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="FuzzSummaryView"),
      ),
    ),
  )
  let g_summary_weight = @core.RealDictionary::new(
    "g_summary_weight",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="FuzzSummaryView",
          value_field="weight_val",
        ),
      ),
    ),
  )

  let org_entry_join = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="org_code",
      source_property="org_code",
    ),
    @core.KeyEquiJoinPair::new(host_property="region", source_property="region"),
  ])

  let active_true_exp = @core.BoolExp::atom(
    "active",
    @core.MatchOp::Eq(Json::boolean(true)),
  )
  let score_pos_exp = @core.BoolExp::atom(
    "score",
    @core.MatchOp::Gt(Json::number(0.0)),
  )
  let flagged_true_exp = @core.BoolExp::atom(
    "flagged",
    @core.MatchOp::Eq(Json::boolean(true)),
  )
  let enabled_true_exp = @core.BoolExp::atom(
    "enabled",
    @core.MatchOp::Eq(Json::boolean(true)),
  )

  let base_mod = @core.SchemaModule::new(
    "v2_ivm_fuzz_base",
    entities=[org, rate_ver, entry, boost, summary],
    dictionaries=[g_summary_count, g_summary_weight],
  )

  let derived_mod = @core.SchemaModule::new("v2_ivm_fuzz_derived", computation_bindings=[
    // Level 1: Bilateral Lookup on FuzzEntry -> FuzzRateVersion
    @core.ComputationBinding::new(
      id=Some("fuzz_entry_rate_lookup"),
      target=@core.BindingTarget::Properties(record="FuzzEntry", properties=[
        "resolved_rate", "resolved_rank", "resolved_tag",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="rate_ver_key",
          target_entity="FuzzRateVersion",
          target_key="ver_key",
          projections=[
            @core.LookupProjectionField::new(
              host_property="resolved_rate",
              target_property="rate",
              default_value=Some(Json::string("0.0000")),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_rank",
              target_property="rank",
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_tag",
              target_property="tag",
              default_value=Some(Json::string("FALLBACK")),
            ),
          ],
        ),
      ),
    ),
    // Level 1: Keyed GroupBy 6 abelian & boolean aggregations
    @core.ComputationBinding::new(
      id=Some("fuzz_org_entry_count"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="entry_count",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="FuzzEntry",
          match_exp=Some(active_true_exp),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_amount_sum"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="amount_sum",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="FuzzEntry", value_field="amount"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_weighted_sum"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="weighted_sum",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="FuzzEntry",
          weight_field="weight",
          value_field="amount",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_amount_avg"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="amount_avg",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Average(
        @core.AverageSpec::new(record_name="FuzzEntry", value_field="amount"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_all_positive"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="all_positive",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="FuzzEntry",
          match_exp=Some(score_pos_exp),
          not_empty=false,
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_all_positive_ne"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="all_positive_ne",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="FuzzEntry",
          match_exp=Some(score_pos_exp),
          not_empty=true,
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_any_flagged"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="any_flagged",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Any(
        @core.AnySpec::new(
          record_name="FuzzEntry",
          match_exp=Some(flagged_true_exp),
        ),
      ),
    ),
    // Level 1: Semilattice extrema (Min, Max, LatestBy)
    @core.ComputationBinding::new(
      id=Some("fuzz_org_min_amount"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="min_amount",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(record_name="FuzzEntry", value_field="amount"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_max_score"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="max_score",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="FuzzEntry", value_field="score"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_latest_label"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="latest_label",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="FuzzEntry",
          order_field="seq_ts",
          tie_breaker_field=Some("priority"),
          value_field="label",
        ),
      ),
    ),
    // Level 2: Topological cascades consuming Lookup outputs on FuzzEntry
    @core.ComputationBinding::new(
      id=Some("fuzz_org_effective_total"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="effective_total",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="FuzzEntry",
          value_field="resolved_rate",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("fuzz_org_max_resolved_rank"),
      target=@core.BindingTarget::Property(
        record="FuzzOrg",
        property="max_resolved_rank",
      ),
      join_key=Some(org_entry_join),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="FuzzEntry", value_field="resolved_rank"),
      ),
    ),
    // Level 1: Multi-source multiplicity-safe KeyedProjection
    @core.ComputationBinding::new(
      id=Some("fuzz_summary_view_kp"),
      target=@core.BindingTarget::Entity("FuzzSummaryView"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="entry",
              record_name="FuzzEntry",
              match_exp=Some(active_true_exp),
            ),
            @core.KeyedProjectionSourceSpec::new(
              alias_name="boost",
              record_name="FuzzBoost",
              match_exp=Some(enabled_true_exp),
            ),
          ],
          key_properties=["bucket", "code"],
          callback_name="fuzz_project_summary",
        ),
      ),
    ),
  ])

  @core.Schema::compile([base_mod, derived_mod])
}

///|
fn build_v2_ivm_fuzz_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("fuzz_project_summary", fn(
    _ctx,
    source_alias,
    rec,
    _deps,
  ) {
    let bucket = match rec.get("proj_bucket") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let code = match rec.get("proj_code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    if source_alias == "entry" {
      let lbl = match rec.get("label") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "no_label"
      }
      let sc = match rec.get("score") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 0L
      }
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("bucket", @driver.SqlValue::Text(bucket)),
            ("code", @driver.SqlValue::Text(code)),
            ("source_tag", @driver.SqlValue::Text("entry")),
            ("summary_note", @driver.SqlValue::Text("E:" + lbl)),
            ("weight_val", @driver.SqlValue::Int(sc)),
          ]),
        ),
      ]
    } else if source_alias == "boost" {
      let title = match rec.get("title") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "no_title"
      }
      let bonus = match rec.get("bonus") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 0L
      }
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("bucket", @driver.SqlValue::Text(bucket)),
            ("code", @driver.SqlValue::Text(code)),
            ("source_tag", @driver.SqlValue::Text("boost")),
            ("summary_note", @driver.SqlValue::Text("B:" + title)),
            ("weight_val", @driver.SqlValue::Int(bonus)),
          ]),
        ),
      ]
    } else {
      []
    }
  })
  cbs
}

///|
async fn capture_v2_ivm_snapshot(
  ctrl : @runtime.Controller,
) -> V2IvmFuzzSnapshot raise Error {
  let orgs = ctrl.find_records("FuzzOrg")
  let rate_versions = ctrl.find_records("FuzzRateVersion")
  let entries = ctrl.find_records("FuzzEntry")
  let boosts = ctrl.find_records("FuzzBoost")
  let summaries = ctrl.find_records("FuzzSummaryView")
  let g_summary_count = ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(ctrl.driver(@kernel.Cap::mint()), "g_summary_count")
  let g_summary_weight = ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(ctrl.driver(@kernel.Cap::mint()), "g_summary_weight")
  {
    orgs,
    rate_versions,
    entries,
    boosts,
    summaries,
    g_summary_count,
    g_summary_weight,
  }
}

///|
fn ivm_clone_record_with_override(
  rec : @storage.Record,
  col : String,
  val : @driver.SqlValue,
) -> @storage.Record {
  let m : Map[String, @driver.SqlValue] = Map([])
  for k, v in rec.fields {
    m.set(k, v)
  }
  m.set(col, val)
  @storage.Record::new(fields=m)
}

///|
fn inject_v2_ivm_fault(
  snap : V2IvmFuzzSnapshot,
  fault : V2IvmFuzzFault,
) -> V2IvmFuzzSnapshot {
  match fault {
    V2IvmFuzzFault::NoFault => snap
    V2IvmFuzzFault::CorruptMissOldGroupDecrement => {
      let orgs : Array[@storage.Record] = []
      let mut injected = false
      for o in snap.orgs {
        if !injected {
          let cur = match o.get("entry_count") {
            Some(@driver.SqlValue::Int(i)) => i
            _ => 0L
          }
          orgs.push(
            ivm_clone_record_with_override(
              o,
              "entry_count",
              @driver.SqlValue::Int(cur + 1L),
            ),
          )
          injected = true
        } else {
          orgs.push(o)
        }
      }
      { ..snap, orgs, }
    }
    V2IvmFuzzFault::CorruptStaleExtremumOnDelete => {
      let orgs : Array[@storage.Record] = []
      let mut injected = false
      for o in snap.orgs {
        if !injected {
          let cur = match o.get("max_score") {
            Some(@driver.SqlValue::Int(i)) => i + 777L
            _ => 777L
          }
          orgs.push(
            ivm_clone_record_with_override(
              o,
              "max_score",
              @driver.SqlValue::Int(cur),
            ),
          )
          injected = true
        } else {
          orgs.push(o)
        }
      }
      { ..snap, orgs, }
    }
    V2IvmFuzzFault::CorruptLookupStaleField => {
      let entries : Array[@storage.Record] = []
      let mut injected = false
      for e in snap.entries {
        if !injected {
          let stale = match e.get("resolved_tag") {
            Some(@driver.SqlValue::Text(s)) => s + "_STALE"
            _ => "STALE_V1"
          }
          entries.push(
            ivm_clone_record_with_override(
              e,
              "resolved_tag",
              @driver.SqlValue::Text(stale),
            ),
          )
          injected = true
        } else {
          entries.push(e)
        }
      }
      { ..snap, entries, }
    }
    V2IvmFuzzFault::CorruptKpMultiplicityDrop => {
      if snap.summaries.length() == 0 {
        return snap
      }
      let summaries : Array[@storage.Record] = []
      for i = 1; i < snap.summaries.length(); i = i + 1 {
        summaries.push(snap.summaries[i])
      }
      { ..snap, summaries, }
    }
    V2IvmFuzzFault::CorruptDecimalFloatTruncation => {
      let orgs : Array[@storage.Record] = []
      let mut injected = false
      for o in snap.orgs {
        if !injected {
          match o.get("amount_sum") {
            Some(@driver.SqlValue::Decimal(d)) if !d.is_zero() => {
              // Simulate IEEE-754 Double precision loss on high-precision Decimal(18, 4)
              let delta = ivm_fuzz_dec("0.0001")
              let corrupted = d.add(delta)
              orgs.push(
                ivm_clone_record_with_override(
                  o,
                  "amount_sum",
                  @driver.SqlValue::Decimal(corrupted),
                ),
              )
              injected = true
            }
            _ => orgs.push(o)
          }
        } else {
          orgs.push(o)
        }
      }
      { ..snap, orgs, }
    }
    V2IvmFuzzFault::CorruptCascadeDropped => {
      let orgs : Array[@storage.Record] = []
      let mut injected = false
      for o in snap.orgs {
        if !injected {
          let cur = match o.get("effective_total") {
            Some(@driver.SqlValue::Decimal(d)) => d.add(ivm_fuzz_dec("1.0000"))
            _ => ivm_fuzz_dec("1.0000")
          }
          orgs.push(
            ivm_clone_record_with_override(
              o,
              "effective_total",
              @driver.SqlValue::Decimal(cur),
            ),
          )
          injected = true
        } else {
          orgs.push(o)
        }
      }
      { ..snap, orgs, }
    }
  }
}

///|
/// Independent pure-reference relational evaluation oracle (zero calls to
/// `src/computations` code paths). Computes expected Lookup projections,
/// Level-1 Keyed GroupBy & Semilattice Extrema, Level-2 Lookup->GroupBy/Max
/// cascades, multi-source KeyedProjection with deterministic precedence, and
/// downstream global aggregations directly from raw base facts.
fn assert_v2_ivm_pure_reference_oracle(
  snap : V2IvmFuzzSnapshot,
  ctx : String,
) -> Unit raise Error {
  // 1. Index FuzzRateVersion by ver_key (first matching row if duplicates exist, though ver_key is unique in fuzz)
  let rv_by_key : Map[String, @storage.Record] = Map([])
  for rv in snap.rate_versions {
    match ivm_fuzz_str_opt(rv.get("ver_key")) {
      Some(k) => rv_by_key.set(k, rv)
      None => ()
    }
  }

  // 2. Verify Lookup on every FuzzEntry and record expected Lookup columns for Level-2 cascades
  let exp_resolved_rate : Map[String, @core.DecimalValue] = Map([])
  let exp_resolved_rank : Map[String, Int64?] = Map([])

  for e in snap.entries {
    let eid = e.id().unwrap()
    let ptr = ivm_fuzz_str_opt(e.get("rate_ver_key"))
    let target_opt = match ptr {
      Some(k) => rv_by_key.get(k)
      None => None
    }
    let expected_rate = match target_opt {
      Some(t) =>
        match ivm_fuzz_dec_opt(t.get("rate")) {
          Some(d) => d
          None => ivm_fuzz_dec_zero4()
        }
      None => ivm_fuzz_dec_zero4()
    }
    let expected_rank : Int64? = match target_opt {
      Some(t) => ivm_fuzz_int_opt(t.get("rank"))
      None => None
    }
    let expected_tag = match target_opt {
      Some(t) =>
        match ivm_fuzz_str_opt(t.get("tag")) {
          Some(s) => s
          None => "FALLBACK"
        }
      None => "FALLBACK"
    }

    exp_resolved_rate.set(eid, expected_rate)
    exp_resolved_rank.set(eid, expected_rank)

    let act_rate = e.get("resolved_rate")
    let exp_rate_sql = Some(@driver.SqlValue::Decimal(expected_rate))
    if !comp_fuzz_sql_eq(act_rate, exp_rate_sql) {
      fail(
        ctx +
        " Lookup resolved_rate mismatch on FuzzEntry " +
        eid +
        ": actual=" +
        comp_fuzz_sql_fmt(act_rate) +
        " expected=" +
        comp_fuzz_sql_fmt(exp_rate_sql),
      )
    }
    let act_rank = e.get("resolved_rank")
    let exp_rank_sql : @driver.SqlValue? = match expected_rank {
      Some(v) => Some(@driver.SqlValue::Int(v))
      None => Some(@driver.SqlValue::Null)
    }
    if !comp_fuzz_sql_eq(act_rank, exp_rank_sql) {
      fail(
        ctx +
        " Lookup resolved_rank mismatch on FuzzEntry " +
        eid +
        ": actual=" +
        comp_fuzz_sql_fmt(act_rank) +
        " expected=" +
        comp_fuzz_sql_fmt(exp_rank_sql),
      )
    }
    let act_tag = e.get("resolved_tag")
    let exp_tag_sql = Some(@driver.SqlValue::Text(expected_tag))
    if !comp_fuzz_sql_eq(act_tag, exp_tag_sql) {
      fail(
        ctx +
        " Lookup resolved_tag mismatch on FuzzEntry " +
        eid +
        ": actual=" +
        comp_fuzz_sql_fmt(act_tag) +
        " expected=" +
        comp_fuzz_sql_fmt(exp_tag_sql),
      )
    }
  }

  // 3. Verify all 11 derived properties on every FuzzOrg (Level-1 GroupBy + Extrema + Level-2 Cascades)
  for o in snap.orgs {
    let oid = o.id().unwrap()
    let o_code = ivm_fuzz_str_opt(o.get("org_code"))
    let o_reg = ivm_fuzz_str_opt(o.get("region"))

    let mut entry_count : Int64 = 0L
    let mut amount_sum = ivm_fuzz_dec_zero4()
    let mut weighted_sum = ivm_fuzz_dec_zero4()
    let mut avg_sum = ivm_fuzz_dec_zero4()
    let mut avg_cnt : Int64 = 0L
    let mut all_positive = true
    let mut any_flagged = false
    let mut min_amount : @core.DecimalValue? = None
    let mut max_score : Int64? = None
    let mut best_latest_ts : Int64? = None
    let mut best_latest_prio : Int64? = None
    let mut best_latest_id = ""
    let mut best_latest_label : @driver.SqlValue? = None
    let mut effective_total = ivm_fuzz_dec_zero4()
    let mut max_resolved_rank : Int64? = None

    for e in snap.entries {
      let e_code = ivm_fuzz_str_opt(e.get("org_code"))
      let e_reg = ivm_fuzz_str_opt(e.get("region"))
      if !ivm_fuzz_str_eq_opt(o_code, e_code) ||
        !ivm_fuzz_str_eq_opt(o_reg, e_reg) {
        continue
      }
      let eid = e.id().unwrap()
      if ivm_fuzz_bool_val(e.get("active")) {
        entry_count = entry_count + 1L
      }
      // Average counts every matching row in the group (treating NULL amount as 0)
      avg_cnt = avg_cnt + 1L
      match ivm_fuzz_dec_opt(e.get("amount")) {
        Some(a) => {
          amount_sum = amount_sum.add(a)
          avg_sum = avg_sum.add(a)
          match min_amount {
            None => min_amount = Some(a)
            Some(cur_min) => if a.compare(cur_min) < 0 { min_amount = Some(a) }
          }
          match ivm_fuzz_dec_opt(e.get("weight")) {
            Some(w) => {
              let prod = w.mul(a)
              weighted_sum = weighted_sum.add(prod)
            }
            None => ()
          }
        }
        None => ()
      }
      // Every(score > 0, not_empty=false): NULL score does NOT satisfy score > 0
      let score_opt = ivm_fuzz_int_opt(e.get("score"))
      let passes_pos = match score_opt {
        Some(sc) => sc > 0L
        None => false
      }
      if !passes_pos {
        all_positive = false
      }
      if ivm_fuzz_bool_val(e.get("flagged")) {
        any_flagged = true
      }
      match score_opt {
        Some(sc) =>
          match max_score {
            None => max_score = Some(sc)
            Some(cur_max) => if sc > cur_max { max_score = Some(sc) }
          }
        None => ()
      }
      // LatestBy(order_field="seq_ts", tie_breaker_field="priority", value_field="label")
      // Strict order: (seq_ts DESC, priority DESC NULLS LAST, id DESC)
      match ivm_fuzz_int_opt(e.get("seq_ts")) {
        Some(ts) => {
          let prio = ivm_fuzz_int_opt(e.get("priority"))
          let is_better = match best_latest_ts {
            None => true
            Some(bts) =>
              if ts != bts {
                ts > bts
              } else {
                let p_cmp = match (prio, best_latest_prio) {
                  (Some(pa), Some(pb)) =>
                    if pa > pb {
                      1
                    } else if pa < pb {
                      -1
                    } else {
                      0
                    }
                  (Some(_), None) => 1
                  (None, Some(_)) => -1
                  (None, None) => 0
                }
                if p_cmp != 0 {
                  p_cmp > 0
                } else {
                  ivm_fuzz_codepoint_cmp(eid, best_latest_id) > 0
                }
              }
          }
          if is_better {
            best_latest_ts = Some(ts)
            best_latest_prio = prio
            best_latest_id = eid
            best_latest_label = e.get("label")
          }
        }
        None => ()
      }
      // Level-2 cascades from expected Lookup outputs
      match exp_resolved_rate.get(eid) {
        Some(rr) => effective_total = effective_total.add(rr)
        None => ()
      }
      match exp_resolved_rank.get(eid) {
        Some(Some(rk)) =>
          match max_resolved_rank {
            None => max_resolved_rank = Some(rk)
            Some(cur) => if rk > cur { max_resolved_rank = Some(rk) }
          }
        _ => ()
      }
    }

    let exp_wsum = weighted_sum.rescale(4) catch { _ => weighted_sum }
    let exp_avg = if avg_cnt <= 0L {
      ivm_fuzz_dec_zero4()
    } else {
      let denom = @core.DecimalValue::from_int64(avg_cnt) catch {
        _ => ivm_fuzz_dec("1")
      }
      avg_sum.div_trunc(denom, 4) catch {
        _ => ivm_fuzz_dec_zero4()
      }
    }

    let checks : Array[(String, @driver.SqlValue?, @driver.SqlValue?)] = [
      (
        "entry_count",
        o.get("entry_count"),
        Some(@driver.SqlValue::Int(entry_count)),
      ),
      (
        "amount_sum",
        o.get("amount_sum"),
        Some(@driver.SqlValue::Decimal(amount_sum)),
      ),
      (
        "weighted_sum",
        o.get("weighted_sum"),
        Some(@driver.SqlValue::Decimal(exp_wsum)),
      ),
      (
        "amount_avg",
        o.get("amount_avg"),
        Some(@driver.SqlValue::Decimal(exp_avg)),
      ),
      (
        "all_positive",
        o.get("all_positive"),
        Some(@driver.SqlValue::Bool(all_positive)),
      ),
      (
        "all_positive_ne",
        o.get("all_positive_ne"),
        Some(@driver.SqlValue::Bool(avg_cnt > 0L && all_positive)),
      ),
      (
        "any_flagged",
        o.get("any_flagged"),
        Some(@driver.SqlValue::Bool(any_flagged)),
      ),
      (
        "min_amount",
        o.get("min_amount"),
        match min_amount {
          Some(d) => Some(@driver.SqlValue::Decimal(d))
          None => Some(@driver.SqlValue::Null)
        },
      ),
      (
        "max_score",
        o.get("max_score"),
        match max_score {
          Some(v) => Some(@driver.SqlValue::Int(v))
          None => Some(@driver.SqlValue::Null)
        },
      ),
      (
        "latest_label",
        o.get("latest_label"),
        match best_latest_ts {
          Some(_) =>
            match best_latest_label {
              Some(v) => Some(v)
              None => Some(@driver.SqlValue::Null)
            }
          None => Some(@driver.SqlValue::Null)
        },
      ),
      (
        "effective_total",
        o.get("effective_total"),
        Some(@driver.SqlValue::Decimal(effective_total)),
      ),
      (
        "max_resolved_rank",
        o.get("max_resolved_rank"),
        match max_resolved_rank {
          Some(v) => Some(@driver.SqlValue::Int(v))
          None => Some(@driver.SqlValue::Null)
        },
      ),
    ]

    for ch in checks {
      let (col, act, exp) = ch
      if !comp_fuzz_sql_eq(act, exp) {
        fail(
          ctx +
          " FuzzOrg." +
          col +
          " mismatch on org=" +
          oid +
          ": actual=" +
          comp_fuzz_sql_fmt(act) +
          " expected=" +
          comp_fuzz_sql_fmt(exp),
        )
      }
    }
  }

  // 4. Verify multi-source KeyedProjection (FuzzSummaryView) with deterministic precedence:
  //    source declaration order (`entry` index 0, `boost` index 1), then `id ASC`, last writer wins.
  let sorted_entries : Array[@storage.Record] = []
  for e in snap.entries {
    sorted_entries.push(e)
  }
  sorted_entries.sort_by(fn(a, b) {
    a.id().unwrap().lexical_compare(b.id().unwrap())
  })
  let sorted_boosts : Array[@storage.Record] = []
  for b in snap.boosts {
    sorted_boosts.push(b)
  }
  sorted_boosts.sort_by(fn(a, b) {
    a.id().unwrap().lexical_compare(b.id().unwrap())
  })

  // Map natural key "bucket|code" -> (source_tag, summary_note, weight_val)
  let exp_summaries : Map[String, (String, String, Int64)] = Map([])
  for e in sorted_entries {
    if !ivm_fuzz_bool_val(e.get("active")) {
      continue
    }
    match
      (
        ivm_fuzz_str_opt(e.get("proj_bucket")),
        ivm_fuzz_str_opt(e.get("proj_code")),
      ) {
      (Some(bucket), Some(code)) => {
        let lbl = match ivm_fuzz_str_opt(e.get("label")) {
          Some(s) => s
          None => "no_label"
        }
        let sc = match ivm_fuzz_int_opt(e.get("score")) {
          Some(i) => i
          None => 0L
        }
        exp_summaries.set(bucket + "|" + code, ("entry", "E:" + lbl, sc))
      }
      _ => ()
    }
  }
  for b in sorted_boosts {
    if !ivm_fuzz_bool_val(b.get("enabled")) {
      continue
    }
    match
      (
        ivm_fuzz_str_opt(b.get("proj_bucket")),
        ivm_fuzz_str_opt(b.get("proj_code")),
      ) {
      (Some(bucket), Some(code)) => {
        let title = match ivm_fuzz_str_opt(b.get("title")) {
          Some(s) => s
          None => "no_title"
        }
        let bonus = match ivm_fuzz_int_opt(b.get("bonus")) {
          Some(i) => i
          None => 0L
        }
        exp_summaries.set(bucket + "|" + code, ("boost", "B:" + title, bonus))
      }
      _ => ()
    }
  }

  let act_summaries : Map[String, @storage.Record] = Map([])
  for s in snap.summaries {
    let bucket = comp_fuzz_sql_text(s.get("bucket"))
    let code = comp_fuzz_sql_text(s.get("code"))
    let nk = bucket + "|" + code
    if act_summaries.contains(nk) {
      fail(
        ctx + " KeyedProjection duplicate natural key in FuzzSummaryView: " + nk,
      )
    }
    act_summaries.set(nk, s)
  }

  if act_summaries.length() != exp_summaries.length() {
    fail(
      ctx +
      " KeyedProjection FuzzSummaryView row count mismatch: actual=" +
      act_summaries.length().to_string() +
      " expected=" +
      exp_summaries.length().to_string(),
    )
  }

  let mut exp_sum_weight : Int64 = 0L
  for nk, exp_row in exp_summaries {
    let (exp_src, exp_note, exp_w) = exp_row
    exp_sum_weight = exp_sum_weight + exp_w
    match act_summaries.get(nk) {
      None =>
        fail(
          ctx +
          " KeyedProjection missing surviving natural key in FuzzSummaryView: " +
          nk,
        )
      Some(act) => {
        if !comp_fuzz_sql_eq(
            act.get("source_tag"),
            Some(@driver.SqlValue::Text(exp_src)),
          ) {
          fail(
            ctx +
            " KeyedProjection source_tag mismatch on key=" +
            nk +
            ": actual=" +
            comp_fuzz_sql_fmt(act.get("source_tag")) +
            " expected=" +
            exp_src,
          )
        }
        if !comp_fuzz_sql_eq(
            act.get("summary_note"),
            Some(@driver.SqlValue::Text(exp_note)),
          ) {
          fail(
            ctx +
            " KeyedProjection summary_note mismatch on key=" +
            nk +
            ": actual=" +
            comp_fuzz_sql_fmt(act.get("summary_note")) +
            " expected=" +
            exp_note,
          )
        }
        if !comp_fuzz_sql_eq(
            act.get("weight_val"),
            Some(@driver.SqlValue::Int(exp_w)),
          ) {
          fail(
            ctx +
            " KeyedProjection weight_val mismatch on key=" +
            nk +
            ": actual=" +
            comp_fuzz_sql_fmt(act.get("weight_val")) +
            " expected=" +
            exp_w.to_string(),
          )
        }
      }
    }
  }

  // 5. Verify Level-2C global aggregations over FuzzSummaryView
  let exp_g_cnt = Some(@driver.SqlValue::Int(exp_summaries.length().to_int64()))
  if !comp_fuzz_sql_eq(snap.g_summary_count, exp_g_cnt) {
    fail(
      ctx +
      " global g_summary_count mismatch: actual=" +
      comp_fuzz_sql_fmt(snap.g_summary_count) +
      " expected=" +
      comp_fuzz_sql_fmt(exp_g_cnt),
    )
  }
  let exp_g_w = Some(@driver.SqlValue::Int(exp_sum_weight))
  if !comp_fuzz_sql_eq(snap.g_summary_weight, exp_g_w) {
    fail(
      ctx +
      " global g_summary_weight mismatch: actual=" +
      comp_fuzz_sql_fmt(snap.g_summary_weight) +
      " expected=" +
      comp_fuzz_sql_fmt(exp_g_w),
    )
  }
}

///|
/// Replays raw base facts from `snap` into a brand-new empty database with zero
/// computations, then runs fresh `Controller::setup()` from scratch and asserts
/// 100% column-by-column equality against `snap`.
async fn assert_v2_ivm_fresh_db_oracle(
  snap : V2IvmFuzzSnapshot,
  schema : @core.Schema,
  callbacks : @computations.ComputationCallbacks,
  pg_ora_drv : &@driver.DatabaseDriver?,
  ctx : String,
) -> Unit raise Error {
  let (drv, should_close) : (&@driver.DatabaseDriver, Bool) = match pg_ora_drv {
    Some(pg) => {
      comp_fuzz_reset_pg_schema(pg)
      (pg, false)
    }
    None =>
      ((@driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver), true)
  }
  defer @async.protect_from_cancel(async fn() {
    if should_close {
      drv.close()
    }
  })
  let storage = @storage.ERStorage::new(schema, drv.dialect())
  storage.setup(drv)
  // Replay ONLY raw base fact rows with their exact original IDs
  let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
    let evs : Array[@storage.RecordMutationEvent] = []
    for o in snap.orgs {
      let m : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(o.id().unwrap())),
        ("org_code", o.get("org_code").unwrap()),
        ("region", o.get("region").unwrap()),
      ])
      let _ = storage.create_in_tx(@kernel.Cap::mint(), tx, "FuzzOrg", m, evs)
    }
    for rv in snap.rate_versions {
      let m : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(rv.id().unwrap())),
        ("ver_key", rv.get("ver_key").unwrap()),
      ])
      for col in ["rate", "rank", "tag", "unused_note"] {
        match rv.get(col) {
          Some(v) => m.set(col, v)
          None => ()
        }
      }
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "FuzzRateVersion",
        m,
        evs,
      )
    }
    for e in snap.entries {
      let m : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(e.id().unwrap())),
      ])
      for
        col in [
          "org_code", "region", "active", "amount", "weight", "score", "flagged",
          "seq_ts", "priority", "label", "rate_ver_key", "proj_bucket", "proj_code",
        ] {
        match e.get(col) {
          Some(v) => m.set(col, v)
          None => ()
        }
      }
      let _ = storage.create_in_tx(@kernel.Cap::mint(), tx, "FuzzEntry", m, evs)
    }
    for b in snap.boosts {
      let m : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(b.id().unwrap())),
      ])
      for col in ["proj_bucket", "proj_code", "enabled", "title", "bonus"] {
        match b.get(col) {
          Some(v) => m.set(col, v)
          None => ()
        }
      }
      let _ = storage.create_in_tx(@kernel.Cap::mint(), tx, "FuzzBoost", m, evs)
    }
  })

  // Now run fresh Controller::setup() from zero
  let ora_ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ora_ctrl,
    callbacks=Some(callbacks),
  )
  ora_ctrl.setup()
  let ora_snap = capture_v2_ivm_snapshot(ora_ctrl)

  // Compare every FuzzEntry Lookup column
  let ora_entries : Map[String, @storage.Record] = Map([])
  for e in ora_snap.entries {
    ora_entries.set(e.id().unwrap(), e)
  }
  for e in snap.entries {
    let eid = e.id().unwrap()
    let oe = ora_entries.get(eid).unwrap()
    for col in ["resolved_rate", "resolved_rank", "resolved_tag"] {
      if !comp_fuzz_sql_eq(e.get(col), oe.get(col)) {
        fail(
          ctx +
          " fresh-DB oracle mismatch on FuzzEntry." +
          col +
          " id=" +
          eid +
          ": inc=" +
          comp_fuzz_sql_fmt(e.get(col)) +
          " fresh=" +
          comp_fuzz_sql_fmt(oe.get(col)),
        )
      }
    }
  }

  // Compare every FuzzOrg derived column
  let ora_orgs : Map[String, @storage.Record] = Map([])
  for o in ora_snap.orgs {
    ora_orgs.set(o.id().unwrap(), o)
  }
  for o in snap.orgs {
    let oid = o.id().unwrap()
    let oo = ora_orgs.get(oid).unwrap()
    for
      col in [
        "entry_count", "amount_sum", "weighted_sum", "amount_avg", "all_positive",
        "all_positive_ne", "any_flagged", "min_amount", "max_score", "latest_label",
        "effective_total", "max_resolved_rank",
      ] {
      if !comp_fuzz_sql_eq(o.get(col), oo.get(col)) {
        fail(
          ctx +
          " fresh-DB oracle mismatch on FuzzOrg." +
          col +
          " id=" +
          oid +
          ": inc=" +
          comp_fuzz_sql_fmt(o.get(col)) +
          " fresh=" +
          comp_fuzz_sql_fmt(oo.get(col)),
        )
      }
    }
  }

  // Compare FuzzSummaryView by natural key (bucket|code)
  let ora_sums : Map[String, @storage.Record] = Map([])
  for s in ora_snap.summaries {
    let nk = comp_fuzz_sql_text(s.get("bucket")) +
      "|" +
      comp_fuzz_sql_text(s.get("code"))
    ora_sums.set(nk, s)
  }
  if snap.summaries.length() != ora_sums.length() {
    fail(
      ctx +
      " fresh-DB oracle FuzzSummaryView count mismatch: inc=" +
      snap.summaries.length().to_string() +
      " fresh=" +
      ora_sums.length().to_string(),
    )
  }
  for s in snap.summaries {
    let nk = comp_fuzz_sql_text(s.get("bucket")) +
      "|" +
      comp_fuzz_sql_text(s.get("code"))
    match ora_sums.get(nk) {
      None => fail(ctx + " fresh-DB oracle missing FuzzSummaryView key=" + nk)
      Some(os) =>
        for col in ["source_tag", "summary_note", "weight_val"] {
          if !comp_fuzz_sql_eq(s.get(col), os.get(col)) {
            fail(
              ctx +
              " fresh-DB oracle FuzzSummaryView." +
              col +
              " mismatch on key=" +
              nk +
              ": inc=" +
              comp_fuzz_sql_fmt(s.get(col)) +
              " fresh=" +
              comp_fuzz_sql_fmt(os.get(col)),
            )
          }
        }
    }
  }
  if !comp_fuzz_sql_eq(snap.g_summary_count, ora_snap.g_summary_count) {
    fail(ctx + " fresh-DB oracle g_summary_count mismatch")
  }
  if !comp_fuzz_sql_eq(snap.g_summary_weight, ora_snap.g_summary_weight) {
    fail(ctx + " fresh-DB oracle g_summary_weight mismatch")
  }
}

///|
fn ivm_rand_nullable_org_pair(
  rng : CompFuzzRng,
) -> (@driver.SqlValue, @driver.SqlValue) {
  let r = rng.next_int(10)
  if r == 0 {
    (@driver.SqlValue::Null, @driver.SqlValue::Text("us"))
  } else if r == 1 {
    (@driver.SqlValue::Text("orgA"), @driver.SqlValue::Null)
  } else if r < 4 {
    (@driver.SqlValue::Text("orgA"), @driver.SqlValue::Text("us"))
  } else if r < 7 {
    (@driver.SqlValue::Text("orgA"), @driver.SqlValue::Text("eu"))
  } else {
    (@driver.SqlValue::Text("orgB"), @driver.SqlValue::Text("us"))
  }
}

///|
fn ivm_rand_decimal_amount(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[String?] = [
    None,
    Some("0.0000"),
    Some("0.0001"),
    Some("-0.0001"),
    Some("12.3456"),
    Some("-45.6789"),
    Some("100.2500"),
    Some("999.9999"),
    Some("100000000001.1234"),
    Some("500000000000.0001"),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(s) => @driver.SqlValue::Decimal(ivm_fuzz_dec(s))
  }
}

///|
fn ivm_rand_decimal_weight(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[String?] = [
    None,
    Some("0.0000"),
    Some("1.0000"),
    Some("1.5000"),
    Some("2.0000"),
    Some("0.2500"),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(s) => @driver.SqlValue::Decimal(ivm_fuzz_dec(s))
  }
}

///|
fn ivm_rand_decimal_rate(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[String?] = [
    None,
    Some("0.0000"),
    Some("0.0001"),
    Some("10.5000"),
    Some("250.7525"),
    Some("100000000000.0007"),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(s) => @driver.SqlValue::Decimal(ivm_fuzz_dec(s))
  }
}

///|
fn ivm_rand_nullable_score(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[Int64?] = [
    None,
    Some(-10L),
    Some(0L),
    Some(1L),
    Some(5L),
    Some(10L),
    Some(10L),
    Some(50L),
    Some(50L),
    Some(100L),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(v) => @driver.SqlValue::Int(v)
  }
}

///|
fn ivm_rand_nullable_ts(rng : CompFuzzRng) -> @driver.SqlValue {
  // Small pool triggers frequent seq_ts ties so priority & id tie-breakers are heavily exercised
  let pool : Array[Int64?] = [
    None,
    Some(100L),
    Some(200L),
    Some(200L),
    Some(300L),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(v) => @driver.SqlValue::Int(v)
  }
}

///|
fn ivm_rand_nullable_prio(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[Int64?] = [None, Some(1L), Some(2L), Some(2L), Some(5L)]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(v) => @driver.SqlValue::Int(v)
  }
}

///|
fn ivm_rand_nullable_label(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[String?] = [
    None,
    Some("alpha"),
    Some("beta"),
    Some("gamma"),
    Some("delta"),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(s) => @driver.SqlValue::Text(s)
  }
}

///|
fn ivm_rand_ver_ptr(rng : CompFuzzRng) -> @driver.SqlValue {
  let pool : Array[String?] = [
    None,
    Some("V1"),
    Some("V2"),
    Some("V3"),
    Some("V_MISSING"),
  ]
  match rng.pick(pool) {
    None => @driver.SqlValue::Null
    Some(s) => @driver.SqlValue::Text(s)
  }
}

///|
fn ivm_rand_kp_key(rng : CompFuzzRng) -> (@driver.SqlValue, @driver.SqlValue) {
  let r = rng.next_int(6)
  if r == 0 {
    (@driver.SqlValue::Null, @driver.SqlValue::Text("c1"))
  } else if r == 1 {
    (@driver.SqlValue::Text("b1"), @driver.SqlValue::Text("c1"))
  } else if r == 2 {
    (@driver.SqlValue::Text("b1"), @driver.SqlValue::Text("c2"))
  } else if r == 3 {
    (@driver.SqlValue::Text("b2"), @driver.SqlValue::Text("c1"))
  } else if r == 4 {
    (@driver.SqlValue::Text("b2"), @driver.SqlValue::Text("c2"))
  } else {
    (@driver.SqlValue::Text("b1"), @driver.SqlValue::Null)
  }
}

///|
fn ivm_remove_str(xs : Array[String], target : String) -> Unit {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == target {
      let _ = xs.remove(i)
      return
    }
    i = i + 1
  }
}

///|
async fn run_v2_ivm_fuzz_seed(
  backend_label : String,
  seed : Int32,
  main_drv : &@driver.DatabaseDriver,
  pg_ora_drv : &@driver.DatabaseDriver?,
  fault : V2IvmFuzzFault,
  totals : V2IvmTraceTotals,
) -> Int32 raise Error {
  let rng = CompFuzzRng::new(seed)
  let schema = build_v2_ivm_fuzz_schema()
  let callbacks = build_v2_ivm_fuzz_callbacks()
  let tracer = @computations.ExecutionTraceBook::new()

  let ctrl = @runtime.Controller::new(schema, main_drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  ctrl.setup()

  // Seed 3 organizations with composite (org_code, region) keys
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FuzzOrg",
      Map([
        ("org_code", @driver.SqlValue::Text("orgA")),
        ("region", @driver.SqlValue::Text("us")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FuzzOrg",
      Map([
        ("org_code", @driver.SqlValue::Text("orgA")),
        ("region", @driver.SqlValue::Text("eu")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FuzzOrg",
      Map([
        ("org_code", @driver.SqlValue::Text("orgB")),
        ("region", @driver.SqlValue::Text("us")),
      ]),
    )

  // Seed 3 Lookup versions (V1, V2, V3)
  let rv_ids : Map[String, String] = Map([])
  for vk in ["V1", "V2", "V3"] {
    let rv = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FuzzRateVersion",
        Map([
          ("ver_key", @driver.SqlValue::Text(vk)),
          ("rate", ivm_rand_decimal_rate(rng)),
          ("rank", ivm_rand_nullable_score(rng)),
          ("tag", @driver.SqlValue::Text("tag_" + vk)),
          ("unused_note", @driver.SqlValue::Text("init_" + vk)),
        ]),
      )
    rv_ids.set(vk, rv.id().unwrap())
  }

  let entry_ids : Array[String] = []
  let boost_ids : Array[String] = []
  let prev_summary_ids : Map[String, String] = Map([])
  let op_log : Array[String] = []
  let ops_count = 35 + rng.next_int(16) // 35..50 steps
  let mut executed = 0

  let make_ctx = fn(step : Int32, op_desc : String) -> String {
    "[" +
    backend_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " op=" +
    op_desc +
    " recent=" +
    comp_fuzz_recent_ops(op_log, 6) +
    "]"
  }

  // Capture baseline full_recompute_count after seeding the 3 FuzzOrg hosts.
  // Persisted dual-counter Every/Any MUST incur ZERO full recomputations during
  // all random witness-loss deletions, flips, and cross-group migrations.
  let bool_agg_ids = [
    "fuzz_org_all_positive", "fuzz_org_all_positive_ne", "fuzz_org_any_flagged",
  ]
  let bool_agg_full_baseline : Map[String, Int32] = Map([])
  for bid in bool_agg_ids {
    match tracer.get(bid) {
      Some(t) => bool_agg_full_baseline.set(bid, t.full_recompute_count())
      None => bool_agg_full_baseline.set(bid, 0)
    }
  }

  // Initial check
  let init_snap = capture_v2_ivm_snapshot(ctrl)
  assert_v2_ivm_pure_reference_oracle(init_snap, make_ctx(0, "init"))

  for step = 1; step <= ops_count; step = step + 1 {
    let action = rng.next_int(12)
    let mut op_desc = ""

    if (action <= 2 || entry_ids.length() == 0) && entry_ids.length() < 9 {
      // Create FuzzEntry
      let (oc, reg) = ivm_rand_nullable_org_pair(rng)
      let (bk, cd) = ivm_rand_kp_key(rng)
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "FuzzEntry",
          Map([
            ("org_code", oc),
            ("region", reg),
            ("active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("amount", ivm_rand_decimal_amount(rng)),
            ("weight", ivm_rand_decimal_weight(rng)),
            ("score", ivm_rand_nullable_score(rng)),
            ("flagged", @driver.SqlValue::Bool(rng.chance(1, 3))),
            ("seq_ts", ivm_rand_nullable_ts(rng)),
            ("priority", ivm_rand_nullable_prio(rng)),
            ("label", ivm_rand_nullable_label(rng)),
            ("rate_ver_key", ivm_rand_ver_ptr(rng)),
            ("proj_bucket", bk),
            ("proj_code", cd),
          ]),
        )
      let eid = rec.id().unwrap()
      entry_ids.push(eid)
      op_desc = "create_entry(" + eid + ")"
      executed = executed + 1
    } else if action == 3 && entry_ids.length() > 0 {
      // Cross-group migration (org_code, region) + value/active/flag update
      let eid = rng.pick(entry_ids)
      let (oc, reg) = ivm_rand_nullable_org_pair(rng)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FuzzEntry",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
          Map([
            ("org_code", oc),
            ("region", reg),
            ("active", @driver.SqlValue::Bool(rng.chance(1, 2))),
            ("amount", ivm_rand_decimal_amount(rng)),
            ("weight", ivm_rand_decimal_weight(rng)),
            ("score", ivm_rand_nullable_score(rng)),
            ("flagged", @driver.SqlValue::Bool(rng.chance(1, 3))),
          ]),
        )
      op_desc = "migrate_entry(" + eid + ")"
      executed = executed + 1
    } else if action == 4 && entry_ids.length() > 0 {
      // Lookup pointer switch (V1/V2/V3/V_MISSING/NULL) + LatestBy fields
      let eid = rng.pick(entry_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FuzzEntry",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
          Map([
            ("rate_ver_key", ivm_rand_ver_ptr(rng)),
            ("seq_ts", ivm_rand_nullable_ts(rng)),
            ("priority", ivm_rand_nullable_prio(rng)),
            ("label", ivm_rand_nullable_label(rng)),
          ]),
        )
      op_desc = "switch_ptr_and_latest(" + eid + ")"
      executed = executed + 1
    } else if action == 5 && entry_ids.length() > 0 {
      // KeyedProjection key change / active toggle on FuzzEntry
      let eid = rng.pick(entry_ids)
      let (bk, cd) = ivm_rand_kp_key(rng)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FuzzEntry",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
          Map([
            ("proj_bucket", bk),
            ("proj_code", cd),
            ("active", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("label", ivm_rand_nullable_label(rng)),
          ]),
        )
      op_desc = "update_entry_kp(" + eid + ")"
      executed = executed + 1
    } else if action == 6 && entry_ids.length() > 0 {
      // Delete FuzzEntry (exercises GroupBy decrement, Extremum delete fallback, KP multiplicity check!)
      let eid = rng.pick(entry_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "FuzzEntry",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
        )
      ivm_remove_str(entry_ids, eid)
      op_desc = "delete_entry(" + eid + ")"
      executed = executed + 1
    } else if action == 7 {
      // Update FuzzRateVersion (projected fields OR unrelated unused_note, or recreate if deleted)
      let vk = rng.pick(["V1", "V2", "V3"])
      match rv_ids.get(vk) {
        Some(rvid) =>
          if rng.chance(1, 4) {
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .update_fact(
                "FuzzRateVersion",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rvid)),
                Map([
                  (
                    "unused_note",
                    @driver.SqlValue::Text("note_" + step.to_string()),
                  ),
                ]),
              )
            op_desc = "update_rv_unused(" + vk + ")"
          } else {
            let tag_val : @driver.SqlValue = if rng.chance(1, 4) {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Text("tag_" + vk + "_" + step.to_string())
            }
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .update_fact(
                "FuzzRateVersion",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rvid)),
                Map([
                  ("rate", ivm_rand_decimal_rate(rng)),
                  ("rank", ivm_rand_nullable_score(rng)),
                  ("tag", tag_val),
                ]),
              )
            op_desc = "update_rv_projected(" + vk + ")"
          }
        None => {
          let rv = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "FuzzRateVersion",
              Map([
                ("ver_key", @driver.SqlValue::Text(vk)),
                ("rate", ivm_rand_decimal_rate(rng)),
                ("rank", ivm_rand_nullable_score(rng)),
                ("tag", @driver.SqlValue::Text("recreated_" + vk)),
                ("unused_note", @driver.SqlValue::Text("re")),
              ]),
            )
          rv_ids.set(vk, rv.id().unwrap())
          op_desc = "recreate_rv(" + vk + ")"
        }
      }
      executed = executed + 1
    } else if action == 8 {
      // Delete or recreate a FuzzRateVersion (Lookup reverse-leg target deletion!)
      let vk = rng.pick(["V1", "V2", "V3"])
      match rv_ids.get(vk) {
        Some(rvid) => {
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .delete_fact(
              "FuzzRateVersion",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rvid)),
            )
          rv_ids.remove(vk)
          op_desc = "delete_rv(" + vk + ")"
        }
        None => {
          let rv = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "FuzzRateVersion",
              Map([
                ("ver_key", @driver.SqlValue::Text(vk)),
                ("rate", ivm_rand_decimal_rate(rng)),
                ("rank", ivm_rand_nullable_score(rng)),
                (
                  "tag",
                  @driver.SqlValue::Text("re_" + vk + "_" + step.to_string()),
                ),
                ("unused_note", @driver.SqlValue::Text("re")),
              ]),
            )
          rv_ids.set(vk, rv.id().unwrap())
          op_desc = "create_rv(" + vk + ")"
        }
      }
      executed = executed + 1
    } else if (action == 9 || boost_ids.length() == 0) && boost_ids.length() < 6 {
      // Create FuzzBoost (Source B for KeyedProjection multi-source confluence!)
      let (bk, cd) = ivm_rand_kp_key(rng)
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "FuzzBoost",
          Map([
            ("proj_bucket", bk),
            ("proj_code", cd),
            ("enabled", @driver.SqlValue::Bool(rng.chance(3, 4))),
            ("title", @driver.SqlValue::Text("boost_" + step.to_string())),
            ("bonus", @driver.SqlValue::Int((rng.next_int(30) - 5).to_int64())),
          ]),
        )
      let bid = rec.id().unwrap()
      boost_ids.push(bid)
      op_desc = "create_boost(" + bid + ")"
      executed = executed + 1
    } else if action == 10 && boost_ids.length() > 0 {
      // Update FuzzBoost
      let bid = rng.pick(boost_ids)
      let (bk, cd) = ivm_rand_kp_key(rng)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FuzzBoost",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
          Map([
            ("proj_bucket", bk),
            ("proj_code", cd),
            ("enabled", @driver.SqlValue::Bool(rng.chance(2, 3))),
            ("title", @driver.SqlValue::Text("b_upd_" + step.to_string())),
            ("bonus", @driver.SqlValue::Int((rng.next_int(40) - 10).to_int64())),
          ]),
        )
      op_desc = "update_boost(" + bid + ")"
      executed = executed + 1
    } else if boost_ids.length() > 0 {
      // Delete FuzzBoost (exercises KeyedProjection multiplicity withdrawal!)
      let bid = rng.pick(boost_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "FuzzBoost",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
        )
      ivm_remove_str(boost_ids, bid)
      op_desc = "delete_boost(" + bid + ")"
      executed = executed + 1
    } else {
      // Fallback: update an entry's score/amount
      let eid = rng.pick(entry_ids)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FuzzEntry",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
          Map([
            ("amount", ivm_rand_decimal_amount(rng)),
            ("score", ivm_rand_nullable_score(rng)),
          ]),
        )
      op_desc = "tweak_entry(" + eid + ")"
      executed = executed + 1
    }

    op_log.push(step.to_string() + ":" + op_desc)
    let ctx = make_ctx(step, op_desc)
    let raw_snap = capture_v2_ivm_snapshot(ctrl)

    // Assert KeyedProjection primary key `id` stability across steps!
    let cur_summary_ids : Map[String, String] = Map([])
    for s in raw_snap.summaries {
      let nk = comp_fuzz_sql_text(s.get("bucket")) +
        "|" +
        comp_fuzz_sql_text(s.get("code"))
      let sid = s.id().unwrap()
      cur_summary_ids.set(nk, sid)
      match prev_summary_ids.get(nk) {
        Some(prev_id) =>
          if prev_id != sid {
            fail(
              ctx +
              " KeyedProjection primary key id DRIFTED for surviving natural key=" +
              nk +
              ": prev_id=" +
              prev_id +
              " new_id=" +
              sid,
            )
          }
        None => ()
      }
    }
    prev_summary_ids.clear()
    for nk, sid in cur_summary_ids {
      prev_summary_ids.set(nk, sid)
    }

    // Apply optional bad-truth injection on later steps (where data is rich) before calling oracle
    let snap_to_check = if step >= 8 && !(fault is V2IvmFuzzFault::NoFault) {
      inject_v2_ivm_fault(raw_snap, fault)
    } else {
      raw_snap
    }

    // Every single step: independent pure-reference relational oracle
    assert_v2_ivm_pure_reference_oracle(snap_to_check, ctx)

    // Periodic independent fresh-DB from-zero setup() reconciliation
    let is_final = step == ops_count
    if fault is V2IvmFuzzFault::NoFault && (is_final || step == 20) {
      let use_pg_ora = match pg_ora_drv {
        Some(pg) => if is_final && seed % 5 == 1 { Some(pg) } else { None }
        None => None
      }
      assert_v2_ivm_fresh_db_oracle(
        raw_snap, schema, callbacks, use_pg_ora, ctx,
      )
    }
  }

  // Verify bool_agg_incremental_witness_loss invariant: zero full recomputations
  // across Every(not_empty=false), Every(not_empty=true), and Any during all
  // random deletes, predicate flips, and cross-group equi-join migrations.
  for bid in bool_agg_ids {
    match tracer.get(bid) {
      Some(t) => {
        let base_full = bool_agg_full_baseline.get(bid).unwrap_or(0)
        if t.full_recompute_count() != base_full {
          fail(
            "[bool_agg_incremental_witness_loss][" +
            backend_label +
            " seed=" +
            seed.to_string() +
            "] handle " +
            bid +
            " triggered unexpected full_recompute_count=" +
            t.full_recompute_count().to_string() +
            " (baseline=" +
            base_full.to_string() +
            ")",
          )
        }
        totals.inc_bool_witness_loss = totals.inc_bool_witness_loss +
          t.incremental_count()
      }
      None =>
        fail(
          "[bool_agg_incremental_witness_loss] missing tracer for handle " + bid,
        )
    }
  }

  for
    tid in [
      "fuzz_org_entry_count", "fuzz_org_amount_sum", "fuzz_org_weighted_sum", "fuzz_org_amount_avg",
      "fuzz_org_all_positive", "fuzz_org_all_positive_ne", "fuzz_org_any_flagged",
      "fuzz_org_effective_total",
    ] {
    match tracer.get(tid) {
      Some(t) => totals.inc_groupby = totals.inc_groupby + t.incremental_count()
      None => ()
    }
  }
  for
    tid in [
      "fuzz_org_min_amount", "fuzz_org_max_score", "fuzz_org_latest_label", "fuzz_org_max_resolved_rank",
    ] {
    match tracer.get(tid) {
      Some(t) =>
        totals.inc_extremum = totals.inc_extremum + t.incremental_count()
      None => ()
    }
  }
  match tracer.get("fuzz_entry_rate_lookup") {
    Some(t) => totals.inc_lookup = totals.inc_lookup + t.incremental_count()
    None => ()
  }
  match tracer.get("fuzz_summary_view_kp") {
    Some(t) => totals.inc_kp = totals.inc_kp + t.incremental_count()
    None => ()
  }

  executed
}

///|
async test "v2_relational_ivm_generative_fuzz on SQLite (Keyed GroupBy Decimal + Min/Max/LatestBy + Lookup + KeyedProjection + cascades)" {
  let seeds = comp_fuzz_seed_count()
  println(
    "[v2_relational_ivm_generative_fuzz][sqlite] seeds=" + seeds.to_string(),
  )
  let totals : V2IvmTraceTotals = {
    inc_groupby: 0,
    inc_bool_witness_loss: 0,
    inc_extremum: 0,
    inc_lookup: 0,
    inc_kp: 0,
  }
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv.close() })
    let executed = run_v2_ivm_fuzz_seed(
      "sqlite",
      seed,
      drv,
      None,
      V2IvmFuzzFault::NoFault,
      totals,
    )
    assert_true(executed >= 35, msg="sqlite ivm fuzz executed too few steps")
  }
  assert_true(
    totals.inc_groupby > 0,
    msg="expected Keyed GroupBy incremental > 0",
  )
  assert_true(
    totals.inc_bool_witness_loss > 0,
    msg="expected bool_agg_incremental_witness_loss incremental > 0",
  )
  assert_true(
    totals.inc_extremum > 0,
    msg="expected Min/Max/LatestBy incremental > 0",
  )
  assert_true(totals.inc_lookup > 0, msg="expected Lookup incremental > 0")
  assert_true(totals.inc_kp > 0, msg="expected KeyedProjection incremental > 0")
}

///|
async test "v2_relational_ivm_generative_fuzz on PostgreSQL (Keyed GroupBy Decimal + Min/Max/LatestBy + Lookup + KeyedProjection + cascades)" {
  let seeds = comp_fuzz_seed_count()
  println(
    "[v2_relational_ivm_generative_fuzz][postgres] seeds=" + seeds.to_string(),
  )
  let totals : V2IvmTraceTotals = {
    inc_groupby: 0,
    inc_bool_witness_loss: 0,
    inc_extremum: 0,
    inc_lookup: 0,
    inc_kp: 0,
  }
  @driver.with_isolated_pg_db("v2_ivm_fuzz_main", async fn(main_pg) {
    @driver.with_isolated_pg_db("v2_ivm_fuzz_ora", async fn(ora_pg) {
      let main_drv : &@driver.DatabaseDriver = (
        main_pg : &@driver.DatabaseDriver)
      let ora_drv : &@driver.DatabaseDriver = (ora_pg : &@driver.DatabaseDriver)
      for seed = 1; seed <= seeds; seed = seed + 1 {
        comp_fuzz_reset_pg_schema(main_drv)
        let executed = run_v2_ivm_fuzz_seed(
          "postgres",
          seed,
          main_drv,
          Some(ora_drv),
          V2IvmFuzzFault::NoFault,
          totals,
        )
        assert_true(executed >= 35, msg="pg ivm fuzz executed too few steps")
      }
    })
  })
  assert_true(
    totals.inc_groupby > 0,
    msg="pg expected Keyed GroupBy incremental > 0",
  )
  assert_true(
    totals.inc_bool_witness_loss > 0,
    msg="pg expected bool_agg_incremental_witness_loss incremental > 0",
  )
  assert_true(
    totals.inc_extremum > 0,
    msg="pg expected Min/Max/LatestBy incremental > 0",
  )
  assert_true(totals.inc_lookup > 0, msg="pg expected Lookup incremental > 0")
  assert_true(
    totals.inc_kp > 0,
    msg="pg expected KeyedProjection incremental > 0",
  )
}

///|
async test "v2_relational_ivm_generative_fuzz 6-fault bad-truth sensitivity self-check" {
  let faults : Array[(String, V2IvmFuzzFault)] = [
    ("miss_old_group_decrement", V2IvmFuzzFault::CorruptMissOldGroupDecrement),
    ("stale_extremum_on_delete", V2IvmFuzzFault::CorruptStaleExtremumOnDelete),
    ("lookup_stale_field", V2IvmFuzzFault::CorruptLookupStaleField),
    ("kp_multiplicity_drop", V2IvmFuzzFault::CorruptKpMultiplicityDrop),
    ("decimal_float_truncation", V2IvmFuzzFault::CorruptDecimalFloatTruncation),
    ("cascade_dropped", V2IvmFuzzFault::CorruptCascadeDropped),
  ]
  for entry in faults {
    let (fname, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    let totals : V2IvmTraceTotals = {
      inc_groupby: 0,
      inc_bool_witness_loss: 0,
      inc_extremum: 0,
      inc_lookup: 0,
      inc_kp: 0,
    }
    for seed = 1; seed <= 6 && !caught; seed = seed + 1 {
      let drv : &@driver.DatabaseDriver = (
        @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
      try {
        let _ = run_v2_ivm_fuzz_seed(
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
        "' was NOT caught by v2_relational_ivm_generative_fuzz oracle",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fname +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
  // Restored control: NoFault passes cleanly on seed 1
  let drv_ok : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_ok.close() })
  let totals_ok : V2IvmTraceTotals = {
    inc_groupby: 0,
    inc_bool_witness_loss: 0,
    inc_extremum: 0,
    inc_lookup: 0,
    inc_kp: 0,
  }
  let _ = run_v2_ivm_fuzz_seed(
    "sqlite-restored",
    1,
    drv_ok,
    None,
    V2IvmFuzzFault::NoFault,
    totals_ok,
  )
}
