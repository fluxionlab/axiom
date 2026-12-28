///|
enum DiffTargetEnt {
  Witness
}

///|
enum DiffGroupEnt {
  Witness
}

///|
enum DiffItemEnt {
  Witness
}

///|
enum DiffKpEnt {
  Witness
}

///|
priv struct DiffRng {
  mut state : UInt32
}

///|
fn DiffRng::new(seed : UInt32) -> DiffRng {
  { state: seed, }
}

///|
fn DiffRng::next_u32(self : DiffRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn DiffRng::next_int(self : DiffRng, bound : Int32) -> Int32 {
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
priv struct RefTargetRow {
  mut label : String?
  mut bonus : @bigint.BigInt? // scale 2
}

///|
priv struct RefItemRow {
  id : String
  mut dept : String
  cat : String // immutable fact key for KeyedProjection
  mut amt : @bigint.BigInt? // scale 2
  mut wt : Int64?
  mut rank : Int64?
  mut flag : Bool?
  mut target_id : String?
  mut state : String
}

///|
fn diff_pow10(exp : Int32) -> @bigint.BigInt {
  let mut acc = @bigint.BigInt::from_int(1)
  let ten = @bigint.BigInt::from_int(10)
  for _i = 0; _i < exp; _i = _i + 1 {
    acc = acc * ten
  }
  acc
}

///|
/// Naive exact BigInt 5-mode rounded division for reference oracle.
/// `sum_unscaled` is at scale `s_in`; returns unscaled value at `s_out`, or `None` if `cnt <= 0`.
fn ref_round_avg(
  sum_unscaled : @bigint.BigInt,
  cnt : Int64,
  s_in : Int32,
  s_out : Int32,
  mode : @ontology.RoundingMode,
) -> @bigint.BigInt? {
  if cnt <= 0L {
    return None
  }
  let delta = s_out - s_in
  let (num, den) = if delta >= 0 {
    (sum_unscaled * diff_pow10(delta), @bigint.BigInt::from_int64(cnt))
  } else {
    (sum_unscaled, @bigint.BigInt::from_int64(cnt) * diff_pow10(-delta))
  }
  let zero = @bigint.BigInt::from_int(0)
  let one = @bigint.BigInt::from_int(1)
  let two = @bigint.BigInt::from_int(2)
  let is_neg = num < zero
  let abs_num = if is_neg { -num } else { num }
  let q = abs_num / den
  let r = abs_num % den
  let mag = match mode {
    @ontology.RoundingMode::HalfUp => if r * two >= den { q + one } else { q }
    @ontology.RoundingMode::HalfEven =>
      if r * two > den || (r * two == den && q % two != zero) {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Floor =>
      if is_neg && r > zero {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Ceil =>
      if !is_neg && r > zero {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Truncate => q
  }
  Some(if is_neg { -mag } else { mag })
}

///|
fn ref_dec_eq(
  got : @driver.SqlValue,
  expected_unscaled : @bigint.BigInt?,
  expected_scale : Int32,
) -> Bool {
  match expected_unscaled {
    None => got == @driver.SqlValue::Null
    Some(eu) =>
      match got.as_decimal_unscaled() {
        Some((gu, gs)) =>
          if gs == expected_scale {
            gu == eu
          } else if gs > expected_scale {
            gu == eu * diff_pow10(gs - expected_scale)
          } else {
            gu * diff_pow10(expected_scale - gs) == eu
          }
        None => false
      }
  }
}

///|
fn ref_int_eq(got : @driver.SqlValue, expected : Int64?) -> Bool {
  match expected {
    None => got == @driver.SqlValue::Null
    Some(en) => got == @driver.SqlValue::Int(en)
  }
}

///|
fn ref_bool_eq(got : @driver.SqlValue, expected : Bool?) -> Bool {
  match expected {
    None => got == @driver.SqlValue::Null
    Some(eb) => got == @driver.SqlValue::Bool(eb)
  }
}

///|
fn ref_str_eq(got : @driver.SqlValue, expected : String?) -> Bool {
  match expected {
    None => got == @driver.SqlValue::Null
    Some(es) => got == @driver.SqlValue::Text(es)
  }
}

///|
fn diff_row_map(row : @driver.SqlRow) -> Map[String, @driver.SqlValue] {
  let m : Map[String, @driver.SqlValue] = Map([])
  for i = 0; i < row.columns.length(); i = i + 1 {
    m[row.columns[i]] = row.values[i]
  }
  m
}

///|
fn diff_rand_opt_amt(rng : DiffRng) -> @bigint.BigInt? {
  let k = rng.next_int(10)
  if k == 0 {
    None
  } else {
    // Mix negative/positive ties (e.g. -25, -20, 20, 25, 35, 105) to stress all 5 rounding modes
    let choices : Array[Int64] = [
      -35L, -30L, -25L, -20L, -15L, -5L, 0L, 5L, 15L, 20L, 25L, 30L, 35L, 105L, 250L,
      -125L,
    ]
    Some(@bigint.BigInt::from_int64(choices[rng.next_int(choices.length())]))
  }
}

///|
fn diff_rand_opt_int(rng : DiffRng, max_v : Int32) -> Int64? {
  if rng.next_int(5) == 0 {
    None
  } else {
    Some((rng.next_int(max_v) - max_v / 3).to_int64())
  }
}

///|
fn diff_rand_opt_bool(rng : DiffRng) -> Bool? {
  match rng.next_int(3) {
    0 => None
    1 => Some(true)
    _ => Some(false)
  }
}

///|
fn diff_rand_opt_label(rng : DiffRng) -> String? {
  match rng.next_int(4) {
    0 => None
    1 => Some("good")
    2 => Some("bad")
    _ => Some("vip")
  }
}

///|
fn diff_opt_dec_sql(v : @bigint.BigInt?, scale : Int32) -> @driver.SqlValue {
  match v {
    Some(u) => @driver.SqlValue::decimal_from_unscaled(u, scale~)
    None => @driver.SqlValue::Null
  }
}

///|
fn diff_opt_int_sql(v : Int64?) -> @driver.SqlValue {
  match v {
    Some(n) => @driver.SqlValue::Int(n)
    None => @driver.SqlValue::Null
  }
}

///|
fn diff_opt_bool_sql(v : Bool?) -> @driver.SqlValue {
  match v {
    Some(b) => @driver.SqlValue::Bool(b)
    None => @driver.SqlValue::Null
  }
}

///|
fn diff_opt_str_sql(v : String?) -> @driver.SqlValue {
  match v {
    Some(s) => @driver.SqlValue::Text(s)
    None => @driver.SqlValue::Null
  }
}

///|
async test "m02_s23_diff_150_seeds: 150 seeds x 50 steps PG 18 vs naive full in-memory reference model (0 divergences)" {
  @driver.with_isolated_pg_db("m02_s23_diff_150", async fn(pg) {
    // 1. DiffTarget: mutable Lookup target
    let (auth_t, ent_t, (t_lbl, t_bonus)) = @ontology.define_entity(
      DiffTargetEnt::Witness,
      "diff_target",
      fn(m) {
        let lbl = m.registered_string("label", nullable=true)
        let bonus = m.registered_decimal(
          "bonus",
          precision=18,
          scale=2,
          nullable=true,
        )
        (lbl, bonus)
      },
    )
    let b_t = auth_t.export_birth(
      "birth_target",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_t, t_lbl, @ontology.Expr::Param("label")),
          @ontology.birth_set(auth_t, t_bonus, @ontology.Expr::Param("bonus")),
        ]),
      ),
    )
    let u_t = auth_t.export_transition(
      "upd_target",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.patch_set(auth_t, t_lbl, @ontology.Expr::Param("label")),
          @ontology.patch_set(auth_t, t_bonus, @ontology.Expr::Param("bonus")),
        ]),
      ),
    )

    // 2. DiffGroup: natural-key host with Count, Sum, 5-mode Avg, WeightedSum, Any, Every, Latest, Earliest, SameRowScalar
    let (
      auth_g,
      _,
      (
        g_dept,
        g_cnt,
        g_sum,
        g_hu,
        g_he,
        g_fl,
        g_cl,
        g_tr,
        g_wsum,
        g_any,
        g_ev,
        g_lat,
        g_ear,
        g_dbl,
      ),
    ) = @ontology.define_entity(DiffGroupEnt::Witness, "diff_group", fn(m) {
      let dept = m.fact_string("dept")
      let cnt = m.derived_int("active_cnt")
      let sum = m.derived_decimal("amt_sum", precision=18, scale=2)
      let hu = m.derived_decimal("avg_hu", precision=18, scale=1, nullable=true)
      let he = m.derived_decimal("avg_he", precision=18, scale=1, nullable=true)
      let fl = m.derived_decimal("avg_fl", precision=18, scale=1, nullable=true)
      let cl = m.derived_decimal("avg_cl", precision=18, scale=1, nullable=true)
      let tr = m.derived_decimal("avg_tr", precision=18, scale=1, nullable=true)
      let wsum = m.derived_decimal("w_sum", precision=18, scale=2)
      let any_f = m.derived_bool("has_flag")
      let ev_f = m.derived_bool("all_flag")
      let lat = m.derived_decimal(
        "latest_amt",
        precision=18,
        scale=2,
        nullable=true,
      )
      let ear = m.derived_decimal(
        "earliest_amt",
        precision=18,
        scale=2,
        nullable=true,
      )
      let dbl = m.derived_int("double_cnt")
      (dept, cnt, sum, hu, he, fl, cl, tr, wsum, any_f, ev_f, lat, ear, dbl)
    })
    let active_flt = Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="diff_item", col="state"),
        @ontology.Expr::LitString("active"),
      ),
    )
    let dept_fks = ReadOnlyArray::from_array([
      @ontology.FkPair::new("dept", parent_ref_col="dept"),
    ])
    let amt_expr = @ontology.Expr::TargetCol(entity="diff_item", col="amt")
    let wt_expr = @ontology.Expr::TargetCol(entity="diff_item", col="wt")
    let flag_expr = @ontology.Expr::TargetCol(entity="diff_item", col="flag")
    let b_g = auth_g.export_birth(
      "birth_group",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_g, g_dept, @ontology.Expr::Param("dept")),
        ]),
      ),
    )

    // 3. DiffItem: mutable natural key `dept`, mutable pointer `target_id`, nullable 3VL fields, `Lookup -> SameRowScalar`
    let (
      auth_i,
      _,
      (
        i_dept,
        i_cat,
        i_amt,
        i_wt,
        i_rank,
        i_flag,
        i_tid,
        i_st,
        i_tlbl,
        i_tbon,
        i_tot,
      ),
    ) = @ontology.define_entity(DiffItemEnt::Witness, "diff_item", fn(m) {
      let dept = m.registered_string("dept")
      let cat = m.fact_string("cat")
      let amt = m.registered_decimal(
        "amt",
        precision=18,
        scale=2,
        nullable=true,
      )
      let wt = m.registered_int("wt", nullable=true)
      let rank = m.registered_int("rank", nullable=true)
      let flag = m.registered_bool("flag", nullable=true)
      let tid = m.registered_ref(ent_t, "target_id", nullable=true)
      let st = m.state_col("state", states=["active", "void"], initial_states=[
        "active",
      ])
      let tlbl = m.derived_string("target_label", nullable=true)
      let tbon = m.derived_decimal(
        "target_bonus",
        precision=18,
        scale=2,
        nullable=true,
      )
      let tot = m.derived_decimal("total_val", precision=18, scale=2)
      (dept, cat, amt, wt, rank, flag, tid, st, tlbl, tbon, tot)
    })
    let b_i = auth_i.export_birth(
      "birth_item",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_i, i_dept, @ontology.Expr::Param("dept")),
          @ontology.birth_set(auth_i, i_cat, @ontology.Expr::Param("cat")),
          @ontology.birth_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
          @ontology.birth_set(auth_i, i_wt, @ontology.Expr::Param("wt")),
          @ontology.birth_set(auth_i, i_rank, @ontology.Expr::Param("rank")),
          @ontology.birth_set(auth_i, i_flag, @ontology.Expr::Param("flag")),
          @ontology.birth_set(auth_i, i_tid, @ontology.Expr::Param("target_id")),
          @ontology.patch_state(auth_i, i_st, "active"),
        ]),
      ),
    )
    let u_i = auth_i.export_transition(
      "upd_item",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.patch_set(auth_i, i_dept, @ontology.Expr::Param("dept")),
          @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
          @ontology.patch_set(auth_i, i_wt, @ontology.Expr::Param("wt")),
          @ontology.patch_set(auth_i, i_rank, @ontology.Expr::Param("rank")),
          @ontology.patch_set(auth_i, i_flag, @ontology.Expr::Param("flag")),
          @ontology.patch_set(auth_i, i_tid, @ontology.Expr::Param("target_id")),
        ]),
      ),
      from_states=Some(["active"]),
    )
    let v_i = auth_i.export_transition(
      "void_item",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([@ontology.patch_state(auth_i, i_st, "void")]),
      ),
      from_states=Some(["active"]),
    )

    // 4. DiffKp: KeyedProjection on `(dept, cat)` (with zero-multiplicity row deletion!)
    // Note: KP key columns must be immutable non-null on `diff_item`, so use `cat` as immutable key
    // Wait: `dept` is mutable on `diff_item`! For `KeyedProjection` (which requires immutable non-null key_cols),
    // let's make `diff_kp` keyed on immutable `cat` (or add immutable `kp_dept` = initial dept? Wait: `cat` alone
    // OR let's keep `dept` immutable on `diff_kp`? No — `dept` is mutated in our test to test natural-key switching!).
    // So let's key `diff_kp` on `(cat)`? Even better: let's add immutable `bucket` (`fact_string`) on `diff_item`
    // and key `diff_kp` on `(bucket, cat)` so we test BOTH mutable natural-key switching on `dept` AND
    // composite immutable-key `KeyedProjection` with zero-multiplicity deletion!
    let _ = (i_tlbl, i_tbon, i_tot)
    // Wait — let's actually define `diff_kp` keyed on `(cat)`! `cat` has 4 values ("c0".."c3") and items get voided -> mult drops to 0 frequently!
    let (auth_kp, _, (_kp_cat, kp_cnt, kp_sum)) = @ontology.define_entity(
      DiffKpEnt::Witness,
      "diff_kp",
      fn(m) {
        let cat = m.fact_string("cat")
        let cnt = m.derived_int("kp_cnt")
        let sum = m.derived_decimal("kp_sum", precision=18, scale=2)
        (cat, cnt, sum)
      },
    )

    let q_3vl = @ontology.QuerySpec::new(
      name="q_diff_3vl",
      entity="diff_item",
      joins=[
        @ontology.QueryJoinHop::new(
          join_alias="tgt",
          from_fk_col="target_id",
          target_entity="diff_target",
        ),
      ],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="diff_item", col="state"),
              @ontology.Expr::LitString("active"),
            ),
            @ontology.Expr::Unary(
              @ontology.UnaryOp::Not,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::JoinCol(join_alias="tgt", col="label"),
                @ontology.Expr::LitString("bad"),
              ),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(i_dept)],
    )
    let q_cur = @ontology.QuerySpec::new(
      name="q_diff_cursor",
      entity="diff_item",
      projections=[
        @ontology.project_field(i_dept),
        @ontology.project_field(i_rank),
      ],
      order_by=[
        ("dept", @ontology.SortDir::AscNullsFirst),
        ("rank", @ontology.SortDir::DescNullsLast),
      ],
      limit=Some(3),
    )
    let q_gb = @ontology.QuerySpec::new(
      name="q_diff_groupby",
      entity="diff_item",
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="diff_item", col="state"),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
      group_by=["dept"],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt_all",
          op=@ontology.QueryAggOp::CountAll,
        ),
        @ontology.QueryAggCol::new(
          output_name="cnt_amt",
          op=@ontology.QueryAggOp::CountCol(col="amt"),
        ),
        @ontology.QueryAggCol::new(
          output_name="sum_amt",
          op=@ontology.QueryAggOp::Sum(
            col="amt",
            out_precision=Some(18),
            out_scale=Some(2),
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="min_amt",
          op=@ontology.QueryAggOp::Min(col="amt"),
        ),
        @ontology.QueryAggCol::new(
          output_name="max_amt",
          op=@ontology.QueryAggOp::Max(col="amt"),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_hu",
          op=@ontology.QueryAggOp::Avg(
            col="amt",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_he",
          op=@ontology.QueryAggOp::Avg(
            col="amt",
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_fl",
          op=@ontology.QueryAggOp::Avg(
            col="amt",
            rounding=@ontology.RoundingMode::Floor,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_cl",
          op=@ontology.QueryAggOp::Avg(
            col="amt",
            rounding=@ontology.RoundingMode::Ceil,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tr",
          op=@ontology.QueryAggOp::Avg(
            col="amt",
            rounding=@ontology.RoundingMode::Truncate,
            out_precision=18,
            out_scale=1,
          ),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_diff_150",
        entities=[
          auth_t.build_spec(),
          auth_g.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_diff_group_dept",
                cols=ReadOnlyArray::from_array(["dept"]),
              ),
            ],
            derived=[
              auth_g.define_derived(
                g_cnt,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Count,
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_sum,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Sum(amt_expr),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_hu,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Average(
                    expr=amt_expr,
                    rounding=@ontology.RoundingMode::HalfUp,
                    out_precision=18,
                    out_scale=1,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_he,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Average(
                    expr=amt_expr,
                    rounding=@ontology.RoundingMode::HalfEven,
                    out_precision=18,
                    out_scale=1,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_fl,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Average(
                    expr=amt_expr,
                    rounding=@ontology.RoundingMode::Floor,
                    out_precision=18,
                    out_scale=1,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_cl,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Average(
                    expr=amt_expr,
                    rounding=@ontology.RoundingMode::Ceil,
                    out_precision=18,
                    out_scale=1,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_tr,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Average(
                    expr=amt_expr,
                    rounding=@ontology.RoundingMode::Truncate,
                    out_precision=18,
                    out_scale=1,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_wsum,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::WeightedSum(
                    value=amt_expr,
                    weight=wt_expr,
                  ),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_any,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Any(flag_expr),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_ev,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  agg=@ontology.AggOp::Every(flag_expr),
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_lat,
                @ontology.DerivedDef::Extremum(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  kind=@ontology.ExtremumKind::Latest,
                  order_col="rank",
                  value_col="amt",
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_ear,
                @ontology.DerivedDef::Extremum(
                  source_entity="diff_item",
                  group_by_fks=dept_fks,
                  kind=@ontology.ExtremumKind::Earliest,
                  order_col="rank",
                  value_col="amt",
                  filter=active_flt,
                ),
              ),
              auth_g.define_derived(
                g_dbl,
                @ontology.DerivedDef::SameRowScalar(
                  expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Mul,
                    @ontology.Expr::TargetCol(
                      entity="diff_group",
                      col="active_cnt",
                    ),
                    @ontology.Expr::LitInt(2L),
                  ),
                ),
              ),
            ],
          ),
          auth_i.build_spec(derived=[
            auth_i.define_derived(
              i_tlbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("target_id"),
                target_entity="diff_target",
                target_col="label",
              ),
            ),
            auth_i.define_derived(
              i_tbon,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("target_id"),
                target_entity="diff_target",
                target_col="bonus",
              ),
            ),
            auth_i.define_derived(
              i_tot,
              @ontology.DerivedDef::SameRowScalar(
                expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Coalesce,
                    @ontology.Expr::TargetCol(entity="diff_item", col="amt"),
                    @ontology.Expr::LitDecimal(unscaled="0", scale=2),
                  ),
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Coalesce,
                    @ontology.Expr::TargetCol(
                      entity="diff_item",
                      col="target_bonus",
                    ),
                    @ontology.Expr::LitDecimal(unscaled="0", scale=2),
                  ),
                ),
              ),
            ),
          ]),
          auth_kp.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_diff_kp_cat",
                cols=ReadOnlyArray::from_array(["cat"]),
              ),
            ],
            derived=[
              auth_kp.define_derived(
                kp_cnt,
                @ontology.DerivedDef::keyed_projection(
                  source_entity="diff_item",
                  key_cols=ReadOnlyArray::from_array(["cat"]),
                  value_expr=@ontology.Expr::LitInt(1L),
                  reducer=Some(@ontology.ProjectionReducer::Count),
                  filter=active_flt,
                ),
              ),
              auth_kp.define_derived(
                kp_sum,
                @ontology.DerivedDef::keyed_projection(
                  source_entity="diff_item",
                  key_cols=ReadOnlyArray::from_array(["cat"]),
                  value_expr=amt_expr,
                  reducer=Some(@ontology.ProjectionReducer::Sum(amt_expr)),
                  filter=active_flt,
                ),
              ),
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_target",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "label",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "bonus",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: false,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bt",
                b_t,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "edit_target",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "label",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "bonus",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: false,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_ut",
                u_t,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_group",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "dept",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bg",
                b_g,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_item",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "dept",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "cat",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "amt",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: false,
              },
              {
                name: "wt",
                value_type: @ontology.ColumnValueType::Int64,
                required: false,
              },
              {
                name: "rank",
                value_type: @ontology.ColumnValueType::Int64,
                required: false,
              },
              {
                name: "flag",
                value_type: @ontology.ColumnValueType::Bool,
                required: false,
              },
              {
                name: "target_id",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bi",
                b_i,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "edit_item",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "dept",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "amt",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: false,
              },
              {
                name: "wt",
                value_type: @ontology.ColumnValueType::Int64,
                required: false,
              },
              {
                name: "rank",
                value_type: @ontology.ColumnValueType::Int64,
                required: false,
              },
              {
                name: "flag",
                value_type: @ontology.ColumnValueType::Bool,
                required: false,
              },
              {
                name: "target_id",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_ui",
                u_i,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "void_item",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_vi",
                v_i,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        queries=[q_3vl, q_cur, q_gb],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    let total_seeds : Int32 = match @driver.get_env("AXIOM_DIFF_SEEDS") {
      Some(s) => {
        let mut n : Int32 = 0
        for ch in s {
          if ch >= '0' && ch <= '9' {
            n = n * 10 + (ch.to_int() - '0'.to_int())
          }
        }
        if n > 0 {
          n
        } else {
          150
        }
      }
      None => 150
    }
    let depts = ["d0", "d1", "d2"]
    let cats = ["c0", "c1", "c2", "c3"]

    for seed = 1; seed <= total_seeds; seed = seed + 1 {
      // Fast per-seed reset in the SAME isolated PG database (zero DB create/drop overhead!)
      if seed > 1 {
        s23_exec(
          pg,
          "TRUNCATE TABLE \"diff_item\", \"diff_group\", \"diff_kp\", \"diff_target\", \"_GroupAnchor_\", \"_Change_\" CASCADE",
          [],
        )
      }

      let rng = DiffRng::new(seed.reinterpret_as_uint() * 2654435761U + 17U)
      let ref_targets : Map[String, RefTargetRow] = Map([])
      let target_ids : Array[String] = []
      let ref_groups : Map[String, String] = Map([])
      let created_depts : Map[String, Bool] = Map([])
      let ref_items : Map[String, RefItemRow] = Map([])
      let item_ids : Array[String] = []
      let mut next_t = 0
      let mut next_i = 0

      // Helper to verify diff_kp keyed by `cat`
      for step = 1; step <= 50; step = step + 1 {
        let op = if target_ids.length() < 2 {
          0
        } else if step == 12 || step == 28 || step == 40 {
          // Deliberately spawn groups AFTER items exist to exercise `_GroupAnchor_` backfill!
          2
        } else {
          rng.next_int(10)
        }

        if op == 0 {
          // Birth target
          let tid = "t_\{next_t}"
          next_t = next_t + 1
          let lbl = diff_rand_opt_label(rng)
          let bon = diff_rand_opt_amt(rng)
          let _ = eng.dispatch(
            "add_target",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(tid)),
                ("label", diff_opt_str_sql(lbl)),
                ("bonus", diff_opt_dec_sql(bon, 2)),
              ]),
            ),
          )
          ref_targets[tid] = { label: lbl, bonus: bon, }
          target_ids.push(tid)
        } else if op == 1 && target_ids.length() > 0 {
          // Update existing target -> reverse Lookup + chained SameRowScalar
          let tid = target_ids[rng.next_int(target_ids.length())]
          let lbl = diff_rand_opt_label(rng)
          let bon = diff_rand_opt_amt(rng)
          let _ = eng.dispatch(
            "edit_target",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(tid)),
                ("label", diff_opt_str_sql(lbl)),
                ("bonus", diff_opt_dec_sql(bon, 2)),
              ]),
            ),
          )
          let rt = ref_targets[tid]
          rt.label = lbl
          rt.bonus = bon
        } else if op == 2 {
          // Birth GroupHost for an uncreated dept (tests host-born-after-children backfill!)
          let mut picked : String? = None
          for d in depts {
            if !created_depts.contains(d) {
              picked = Some(d)
              break
            }
          }
          match picked {
            Some(dept) => {
              let gid = "g_\{dept}"
              let _ = eng.dispatch(
                "add_group",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text(gid)),
                    ("dept", @driver.SqlValue::Text(dept)),
                  ]),
                ),
              )
              created_depts[dept] = true
              ref_groups[gid] = dept
            }
            None => ()
          }
        } else if op >= 3 && op <= 5 {
          // Birth Item
          let iid = "i_" + s23_pad5(next_i)
          next_i = next_i + 1
          let dept = depts[rng.next_int(depts.length())]
          let cat = cats[rng.next_int(cats.length())]
          let amt = diff_rand_opt_amt(rng)
          let wt = diff_rand_opt_int(rng, 9)
          let rank = diff_rand_opt_int(rng, 20)
          let flag = diff_rand_opt_bool(rng)
          let tid_opt : String? = if target_ids.length() == 0 ||
            rng.next_int(4) == 0 {
            None
          } else {
            Some(target_ids[rng.next_int(target_ids.length())])
          }
          let _ = eng.dispatch(
            "add_item",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(iid)),
                ("dept", @driver.SqlValue::Text(dept)),
                ("cat", @driver.SqlValue::Text(cat)),
                ("amt", diff_opt_dec_sql(amt, 2)),
                ("wt", diff_opt_int_sql(wt)),
                ("rank", diff_opt_int_sql(rank)),
                ("flag", diff_opt_bool_sql(flag)),
                ("target_id", diff_opt_str_sql(tid_opt)),
              ]),
            ),
          )
          ref_items[iid] = {
            id: iid,
            dept,
            cat,
            amt,
            wt,
            rank,
            flag,
            target_id: tid_opt,
            state: "active",
          }
          item_ids.push(iid)
        } else if (op == 6 || op == 7) && item_ids.length() > 0 {
          // Update active Item (natural-key dept switch, pointer switch incl. NULL, amt/wt/rank/flag)
          let iid = item_ids[rng.next_int(item_ids.length())]
          let ri = ref_items[iid]
          if ri.state == "active" {
            let dept = depts[rng.next_int(depts.length())]
            let amt = diff_rand_opt_amt(rng)
            let wt = diff_rand_opt_int(rng, 9)
            let rank = diff_rand_opt_int(rng, 20)
            let flag = diff_rand_opt_bool(rng)
            let tid_opt : String? = if target_ids.length() == 0 ||
              rng.next_int(3) == 0 {
              None
            } else {
              Some(target_ids[rng.next_int(target_ids.length())])
            }
            let _ = eng.dispatch(
              "edit_item",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(iid)),
                  ("dept", @driver.SqlValue::Text(dept)),
                  ("amt", diff_opt_dec_sql(amt, 2)),
                  ("wt", diff_opt_int_sql(wt)),
                  ("rank", diff_opt_int_sql(rank)),
                  ("flag", diff_opt_bool_sql(flag)),
                  ("target_id", diff_opt_str_sql(tid_opt)),
                ]),
              ),
            )
            ri.dept = dept
            ri.amt = amt
            ri.wt = wt
            ri.rank = rank
            ri.flag = flag
            ri.target_id = tid_opt
          }
        } else if item_ids.length() > 0 {
          // Void active Item (removes from filtered IVMs & decrements KP multiplicity -> zero deletion!)
          let iid = item_ids[rng.next_int(item_ids.length())]
          let ri = ref_items[iid]
          if ri.state == "active" {
            let _ = eng.dispatch(
              "void_item",
              input=@engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text(iid))]),
              ),
            )
            ri.state = "void"
          }
        }

        if step == 25 || step == 50 {
          // Reconcile `diff_kp` (keyed by `cat`) + all other tables + read queries
          verify_diff_oracle_checkpoint_cat_kp(
            eng, seed, step, ref_targets, ref_groups, ref_items,
          )
        }
      }
    }
  })
}

///|
async fn verify_diff_oracle_checkpoint_cat_kp(
  eng : @engine.Engine,
  seed : Int32,
  step : Int32,
  ref_targets : Map[String, RefTargetRow],
  ref_groups : Map[String, String],
  ref_items : Map[String, RefItemRow],
) -> Unit {
  let ctx = "seed=\{seed} step=\{step}"
  let zero = @bigint.BigInt::from_int(0)

  // Verify `diff_kp` keyed by immutable `cat` (including zero-multiplicity row deletion!)
  let ref_kp : Map[String, (Int64, @bigint.BigInt)] = Map([])
  for _, it in ref_items {
    if it.state == "active" {
      let add_amt = it.amt.unwrap_or(zero)
      match ref_kp.get(it.cat) {
        Some((c, s)) => ref_kp[it.cat] = (c + 1L, s + add_amt)
        None => ref_kp[it.cat] = (1L, add_amt)
      }
    }
  }
  let db_kp = eng.read_table("diff_kp")
  if db_kp.length() != ref_kp.length() {
    fail(
      "\{ctx}: diff_kp row count mismatch db=\{db_kp.length()} ref=\{ref_kp.length()}",
    )
  }
  for r in db_kp {
    let rm = diff_row_map(r)
    let c = match rm.get("cat") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("\{ctx}: diff_kp missing cat")
    }
    match ref_kp.get(c) {
      None =>
        fail(
          "\{ctx}: unexpected diff_kp key '\{c}' should have been deleted at mult=0",
        )
      Some((exp_cnt, exp_sum)) => {
        if !ref_int_eq(
            rm.get("kp_cnt").unwrap_or(@driver.SqlValue::Null),
            Some(exp_cnt),
          ) {
          fail("\{ctx}: diff_kp(\{c}).kp_cnt mismatch")
        }
        if !ref_dec_eq(
            rm.get("kp_sum").unwrap_or(@driver.SqlValue::Null),
            Some(exp_sum),
            2,
          ) {
          fail("\{ctx}: diff_kp(\{c}).kp_sum mismatch")
        }
      }
    }
  }

  // Verify `diff_item`, `diff_group`, `q_diff_3vl`, `q_diff_cursor`, `q_diff_groupby`
  // (reuse logic by delegating to shared helpers!)
  // 1. `diff_item`
  let db_items = eng.read_table("diff_item")
  if db_items.length() != ref_items.length() {
    fail(
      "\{ctx}: diff_item row count mismatch db=\{db_items.length()} ref=\{ref_items.length()}",
    )
  }
  for r in db_items {
    let rm = diff_row_map(r)
    let id = match rm.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("\{ctx}: missing diff_item id")
    }
    let ri = match ref_items.get(id) {
      Some(x) => x
      None => fail("\{ctx}: unexpected diff_item id=\{id}")
    }
    let (exp_lbl, exp_bonus) = match ri.target_id {
      None => (None, None)
      Some(tid) =>
        match ref_targets.get(tid) {
          Some(t) => (t.label, t.bonus)
          None => (None, None)
        }
    }
    let exp_total = ri.amt.unwrap_or(zero) + exp_bonus.unwrap_or(zero)
    if !ref_str_eq(
        rm.get("target_label").unwrap_or(@driver.SqlValue::Null),
        exp_lbl,
      ) {
      fail("\{ctx}: diff_item(\{id}).target_label mismatch")
    }
    if !ref_dec_eq(
        rm.get("target_bonus").unwrap_or(@driver.SqlValue::Null),
        exp_bonus,
        2,
      ) {
      fail("\{ctx}: diff_item(\{id}).target_bonus mismatch")
    }
    if !ref_dec_eq(
        rm.get("total_val").unwrap_or(@driver.SqlValue::Null),
        Some(exp_total),
        2,
      ) {
      fail("\{ctx}: diff_item(\{id}).total_val mismatch")
    }
  }

  // 2. `diff_group`
  let db_groups = eng.read_table("diff_group")
  if db_groups.length() != ref_groups.length() {
    fail(
      "\{ctx}: diff_group row count mismatch db=\{db_groups.length()} ref=\{ref_groups.length()}",
    )
  }
  for r in db_groups {
    let rm = diff_row_map(r)
    let gid = match rm.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("\{ctx}: missing diff_group id")
    }
    let dept = ref_groups.get(gid).unwrap()
    let mut active_cnt : Int64 = 0L
    let mut amt_cnt : Int64 = 0L
    let mut amt_sum = zero
    let mut w_sum = zero
    let mut any_true = false
    let mut any_not_true = false
    let active_rows : Array[RefItemRow] = []
    for _, it in ref_items {
      if it.dept == dept && it.state == "active" {
        active_cnt = active_cnt + 1L
        active_rows.push(it)
        match it.amt {
          Some(a) => {
            amt_cnt = amt_cnt + 1L
            amt_sum = amt_sum + a
            match it.wt {
              Some(w) => w_sum = w_sum + a * @bigint.BigInt::from_int64(w)
              None => ()
            }
          }
          None => ()
        }
        match it.flag {
          Some(true) => any_true = true
          _ => any_not_true = true
        }
      }
    }
    let exp_every = !any_not_true
    let mut exp_latest : @bigint.BigInt? = None
    let mut exp_earliest : @bigint.BigInt? = None
    if active_rows.length() > 0 {
      let lat = active_rows.copy()
      lat.sort_by(fn(a, b) {
        match (a.rank, b.rank) {
          (Some(ra), Some(rb)) =>
            if ra > rb {
              -1
            } else if ra < rb {
              1
            } else {
              a.id.lexical_compare(b.id)
            }
          (Some(_), None) => -1
          (None, Some(_)) => 1
          (None, None) => a.id.lexical_compare(b.id)
        }
      })
      exp_latest = lat[0].amt

      let ear = active_rows.copy()
      ear.sort_by(fn(a, b) {
        match (a.rank, b.rank) {
          (None, Some(_)) => -1
          (Some(_), None) => 1
          (Some(ra), Some(rb)) =>
            if ra < rb {
              -1
            } else if ra > rb {
              1
            } else {
              a.id.lexical_compare(b.id)
            }
          (None, None) => a.id.lexical_compare(b.id)
        }
      })
      exp_earliest = ear[0].amt
    }

    if !ref_int_eq(
        rm.get("active_cnt").unwrap_or(@driver.SqlValue::Null),
        Some(active_cnt),
      ) {
      fail("\{ctx}: diff_group(\{gid}).active_cnt mismatch")
    }
    if !ref_int_eq(
        rm.get("double_cnt").unwrap_or(@driver.SqlValue::Null),
        Some(active_cnt * 2L),
      ) {
      fail("\{ctx}: diff_group(\{gid}).double_cnt mismatch")
    }
    if !ref_dec_eq(
        rm.get("amt_sum").unwrap_or(@driver.SqlValue::Null),
        Some(amt_sum),
        2,
      ) {
      fail("\{ctx}: diff_group(\{gid}).amt_sum mismatch")
    }
    if !ref_dec_eq(
        rm.get("w_sum").unwrap_or(@driver.SqlValue::Null),
        Some(w_sum),
        2,
      ) {
      fail("\{ctx}: diff_group(\{gid}).w_sum mismatch")
    }
    if !ref_bool_eq(
        rm.get("has_flag").unwrap_or(@driver.SqlValue::Null),
        Some(any_true),
      ) {
      fail("\{ctx}: diff_group(\{gid}).has_flag mismatch")
    }
    if !ref_bool_eq(
        rm.get("all_flag").unwrap_or(@driver.SqlValue::Null),
        Some(exp_every),
      ) {
      fail("\{ctx}: diff_group(\{gid}).all_flag mismatch")
    }
    if !ref_dec_eq(
        rm.get("latest_amt").unwrap_or(@driver.SqlValue::Null),
        exp_latest,
        2,
      ) {
      fail("\{ctx}: diff_group(\{gid}).latest_amt mismatch")
    }
    if !ref_dec_eq(
        rm.get("earliest_amt").unwrap_or(@driver.SqlValue::Null),
        exp_earliest,
        2,
      ) {
      fail("\{ctx}: diff_group(\{gid}).earliest_amt mismatch")
    }
    let modes : Array[(String, @ontology.RoundingMode)] = [
      ("avg_hu", @ontology.RoundingMode::HalfUp),
      ("avg_he", @ontology.RoundingMode::HalfEven),
      ("avg_fl", @ontology.RoundingMode::Floor),
      ("avg_cl", @ontology.RoundingMode::Ceil),
      ("avg_tr", @ontology.RoundingMode::Truncate),
    ]
    for mp in modes {
      let exp_avg = ref_round_avg(amt_sum, amt_cnt, 2, 1, mp.1)
      if !ref_dec_eq(rm.get(mp.0).unwrap_or(@driver.SqlValue::Null), exp_avg, 1) {
        fail("\{ctx}: diff_group(\{gid}).\{mp.0} mismatch")
      }
    }
  }

  // 3. `ReadQuerySelect` 3VL
  let q_3vl_res = eng.query("q_diff_3vl")
  let exp_3vl : Array[String] = []
  for _, it in ref_items {
    if it.state == "active" {
      match it.target_id {
        None => ()
        Some(tid) =>
          match ref_targets.get(tid) {
            None => ()
            Some(t) =>
              match t.label {
                Some(lbl) => if lbl != "bad" { exp_3vl.push(it.id) }
                None => ()
              }
          }
      }
    }
  }
  exp_3vl.sort_by(String::lexical_compare)
  let got_3vl : Array[String] = []
  for row in q_3vl_res.rows {
    got_3vl.push(s23_row_text(row, "id").unwrap())
  }
  if got_3vl != exp_3vl {
    fail(
      "\{ctx}: q_diff_3vl mismatch got=\{got_3vl.length()} exp=\{exp_3vl.length()}",
    )
  }

  // 4. `ReadQuerySeekCursor` full page walk
  let all_sorted : Array[RefItemRow] = []
  for _, it in ref_items {
    all_sorted.push(it)
  }
  all_sorted.sort_by(fn(a, b) {
    let dc = a.dept.lexical_compare(b.dept)
    if dc != 0 {
      return dc
    }
    let rc = match (a.rank, b.rank) {
      (Some(ra), Some(rb)) => if ra > rb { -1 } else if ra < rb { 1 } else { 0 }
      (Some(_), None) => -1
      (None, Some(_)) => 1
      (None, None) => 0
    }
    if rc != 0 {
      return rc
    }
    a.id.lexical_compare(b.id)
  })
  let exp_cursor_ids : Array[String] = []
  for it in all_sorted {
    exp_cursor_ids.push(it.id)
  }
  let got_cursor_ids : Array[String] = []
  let mut cur : @engine.KeysetCursor? = None
  while true {
    let page = eng.query(
      "q_diff_cursor",
      input=@engine.QueryInput::new(cursor=cur),
    )
    for row in page.rows {
      got_cursor_ids.push(s23_row_text(row, "id").unwrap())
    }
    match page.next_cursor {
      None => break
      Some(nc) => cur = Some(nc)
    }
  }
  if got_cursor_ids != exp_cursor_ids {
    fail(
      "\{ctx}: q_diff_cursor walk mismatch got=\{got_cursor_ids.length()} exp=\{exp_cursor_ids.length()}",
    )
  }

  // 5. `ReadQueryGroupBy` (`COUNT`, `SUM`, `MIN`, `MAX`, 5-mode `AVG`)
  let grp_res = eng.query("q_diff_groupby")
  let ref_gb : Map[String, Array[RefItemRow]] = Map([])
  for _, it in ref_items {
    if it.state == "active" {
      match ref_gb.get(it.dept) {
        Some(arr) => arr.push(it)
        None => ref_gb[it.dept] = [it]
      }
    }
  }
  if grp_res.rows.length() != ref_gb.length() {
    fail(
      "\{ctx}: q_diff_groupby group count mismatch db=\{grp_res.rows.length()} ref=\{ref_gb.length()}",
    )
  }
  for row in grp_res.rows {
    let dept = s23_row_text(row, "dept").unwrap()
    let rows_in_grp = ref_gb.get(dept).unwrap()
    let mut sum_a = zero
    let mut cnt_a : Int64 = 0L
    let mut min_a : @bigint.BigInt? = None
    let mut max_a : @bigint.BigInt? = None
    for it in rows_in_grp {
      match it.amt {
        Some(a) => {
          cnt_a = cnt_a + 1L
          sum_a = sum_a + a
          min_a = match min_a {
            None => Some(a)
            Some(m) => if a < m { Some(a) } else { Some(m) }
          }
          max_a = match max_a {
            None => Some(a)
            Some(m) => if a > m { Some(a) } else { Some(m) }
          }
        }
        None => ()
      }
    }
    if !ref_int_eq(
        s23_row_val(row, "cnt_all"),
        Some(rows_in_grp.length().to_int64()),
      ) {
      fail("\{ctx}: q_diff_groupby(\{dept}).cnt_all mismatch")
    }
    if !ref_int_eq(s23_row_val(row, "cnt_amt"), Some(cnt_a)) {
      fail("\{ctx}: q_diff_groupby(\{dept}).cnt_amt mismatch")
    }
    let exp_sum_opt = if cnt_a > 0L { Some(sum_a) } else { None }
    if !ref_dec_eq(s23_row_val(row, "sum_amt"), exp_sum_opt, 2) {
      fail("\{ctx}: q_diff_groupby(\{dept}).sum_amt mismatch")
    }
    if !ref_dec_eq(s23_row_val(row, "min_amt"), min_a, 2) {
      fail("\{ctx}: q_diff_groupby(\{dept}).min_amt mismatch")
    }
    if !ref_dec_eq(s23_row_val(row, "max_amt"), max_a, 2) {
      fail("\{ctx}: q_diff_groupby(\{dept}).max_amt mismatch")
    }
    let gmodes : Array[(String, @ontology.RoundingMode)] = [
      ("avg_hu", @ontology.RoundingMode::HalfUp),
      ("avg_he", @ontology.RoundingMode::HalfEven),
      ("avg_fl", @ontology.RoundingMode::Floor),
      ("avg_cl", @ontology.RoundingMode::Ceil),
      ("avg_tr", @ontology.RoundingMode::Truncate),
    ]
    for mp in gmodes {
      let exp_avg = ref_round_avg(sum_a, cnt_a, 2, 1, mp.1)
      if !ref_dec_eq(s23_row_val(row, mp.0), exp_avg, 1) {
        fail("\{ctx}: q_diff_groupby(\{dept}).\{mp.0} mismatch")
      }
    }
  }
}
