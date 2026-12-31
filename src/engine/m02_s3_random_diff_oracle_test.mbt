///|
/// Full-syntax deterministic randomized differential oracle test (`M-02-S3`, `D-05`, `REQ-05`).
///
/// Reuses the physically isolated in-memory Issue #63 reference evaluator (`RefOracleDb`) and
/// 4-way differential referee (`ref_run_and_verify_step`) from `m02_s2_oracle_ref_test.mbt`.
///
/// Key properties:
/// - Deterministic `mulberry32` PRNG per seed (`seed = 1..total_seeds`).
/// - Seed count controlled via `@driver.get_env("AXIOM_DIFF_SEEDS")` (default `100` for CI,
///   `500` for milestone acceptance; zero skipped tests, zero new FFI).
/// - Reuses a single isolated PG 18 database (`@driver.with_isolated_pg_db("m02_s3_diff", max_connections=4)`)
///   resetting schema per seed via `DROP SCHEMA public CASCADE` + `CREATE SCHEMA public`.
/// - Generates genuinely distinct randomized schemas, rules, derived definitions, cascades, gates,
///   policies (Kleene 3VL), constraints, dispatch outcomes, operation sequences, and random read
///   queries per seed, covering all Consensus C AST variants and all active write/read execution paths.
/// - Zero calls to `@sql_compiler` compilation functions (references only `@sql_compiler.PlanOpTag`
///   to assert execution path coverage via `Engine::executed_op_tag_counts()`).

///|
priv enum M02S3User {
  W
}

///|
priv enum M02S3OrgSubj {
  W
}

///|
priv enum M02S3WarA {
  W
}

///|
priv enum M02S3WarB {
  W
}

///|
priv enum M02S3Mix {
  W
}

///|
priv enum M02S3Target {
  W
}

///|
priv enum M02S3Parent {
  W
}

///|
priv enum M02S3Item {
  W
}

///|
priv enum M02S3Sub {
  W
}

///|
priv enum M02S3Kp {
  W
}

///|
priv enum M02S3Kv {
  W
}

///|
priv enum M02S3Doc {
  W
}

///|
priv enum M02S3Ban {
  W
}

///|
priv enum M02S3Note {
  W
}

///|
priv enum M02S3TieSrc {
  W
}

///|
priv enum M02S3TieTgt {
  W
}

///|
priv enum M02S3PolishDoc {
  W
}

///|
priv struct M02S3Rng {
  mut state : UInt32
}

///|
fn M02S3Rng::new(seed : UInt32) -> M02S3Rng {
  { state: seed, }
}

///|
fn M02S3Rng::next_u32(self : M02S3Rng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn M02S3Rng::next_int(self : M02S3Rng, bound : Int32) -> Int32 {
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn M02S3Rng::next_bool(self : M02S3Rng) -> Bool {
  (self.next_u32() & 1U) == 1U
}

///|
fn m02s3_parse_seed_count() -> Int32 raise {
  match @driver.get_env("AXIOM_DIFF_SEEDS") {
    None => 100
    Some(raw) => {
      let chars = raw.to_array()
      if chars.length() == 0 {
        return 100
      }
      let mut acc : Int32 = 0
      for ch in chars {
        if ch < '0' || ch > '9' {
          fail("invalid AXIOM_DIFF_SEEDS value: \{raw}")
        }
        acc = acc * 10 + (ch.to_int() - '0'.to_int())
      }
      if acc <= 0 {
        fail("AXIOM_DIFF_SEEDS must be positive, got: \{raw}")
      }
      acc
    }
  }
}

///|
fn m02s3_parse_seed_start() -> Int32 raise {
  match @driver.get_env("AXIOM_DIFF_SEED_START") {
    None => 1
    Some(raw) => {
      let chars = raw.to_array()
      if chars.length() == 0 {
        return 1
      }
      let mut acc : Int32 = 0
      for ch in chars {
        if ch < '0' || ch > '9' {
          fail("invalid AXIOM_DIFF_SEED_START value: \{raw}")
        }
        acc = acc * 10 + (ch.to_int() - '0'.to_int())
      }
      if acc <= 0 {
        fail("AXIOM_DIFF_SEED_START must be positive, got: \{raw}")
      }
      acc
    }
  }
}

///|
fn m02s3_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn m02s3_rand_rounding(rng : M02S3Rng) -> @ontology.RoundingMode {
  match rng.next_int(5) {
    0 => @ontology.RoundingMode::HalfUp
    1 => @ontology.RoundingMode::HalfEven
    2 => @ontology.RoundingMode::Floor
    3 => @ontology.RoundingMode::Ceil
    _ => @ontology.RoundingMode::Truncate
  }
}

///|
fn m02s3_rand_sort_dir(rng : M02S3Rng) -> @ontology.SortDir {
  if rng.next_bool() {
    @ontology.SortDir::AscNullsFirst
  } else {
    @ontology.SortDir::DescNullsLast
  }
}

///|
priv struct M02S3SeedConfig {
  multi_subject : Bool
  mode_a_variant : Int32 // 0..3
  mode_b_order_kind : Int32 // 0..3 (3 = homogeneous Int64+Decimal OrderSpec, F-05)
  use_count_only_policy : Bool
  use_3layer_cascade : Bool
  use_ext_dims : Bool
}

///|
priv struct M02S3Generated {
  cfg : M02S3SeedConfig
  modules : Array[@ontology.SchemaModule]
}

///|
fn m02s3_generate_schema(seed : Int32, rng : M02S3Rng) -> M02S3Generated {
  let multi_subject = seed % 5 == 0
  let mode_a_variant = (seed + rng.next_int(4)) % 4
  let mode_b_order_kind = seed % 4
  let kp_mode = (seed + rng.next_int(3)) % 3
  let ext_use_earliest = if seed % 2 == 0 { true } else { rng.next_bool() }
  let use_partial_unique = if seed % 2 == 1 { true } else { rng.next_bool() }
  let use_count_only_policy = seed % 4 == 0
  let use_shared_cascade = if seed % 3 == 0 { true } else { rng.next_bool() }
  let use_3layer_cascade = if seed % 2 == 0 { true } else { rng.next_bool() }
  let gate_variant = (seed + rng.next_int(3)) % 3
  let avg_rounding = match seed % 5 {
    0 => @ontology.RoundingMode::HalfUp
    1 => @ontology.RoundingMode::HalfEven
    2 => @ontology.RoundingMode::Floor
    3 => @ontology.RoundingMode::Ceil
    _ => m02s3_rand_rounding(rng)
  }
  let query_avg_rounding = m02s3_rand_rounding(rng)
  let use_filter_on_agg = rng.next_bool()
  let use_filter_on_ext = rng.next_bool()
  let use_filter_on_kp = if kp_mode == 2 { false } else { rng.next_bool() }
  let use_rel_exists_query = seed % 2 == 0
  let rel_cmp_op = match rng.next_int(5) {
    0 => @ontology.BinaryOp::Gte
    1 => @ontology.BinaryOp::Gt
    2 => @ontology.BinaryOp::Eq
    3 => @ontology.BinaryOp::Lte
    _ => @ontology.BinaryOp::Neq
  }
  let sel_limit : Int32? = if rng.next_bool() {
    Some(rng.next_int(4) + 2)
  } else {
    None
  }
  let sel_sort_dir = m02s3_rand_sort_dir(rng)

  let use_ext_dims = seed % 2 == 0
  let cfg : M02S3SeedConfig = {
    multi_subject,
    mode_a_variant,
    mode_b_order_kind,
    use_count_only_policy,
    use_3layer_cascade,
    use_ext_dims,
  }

  // 1. Subject entities: `r_user` (always) and optional `r_org_subj` (multi-subject seeds)
  let (auth_u, ent_u, (u_st, u_name, u_pin, u_email)) = @ontology.define_entity(
    M02S3User::W,
    "r_user",
    fn(m) {
      let st = m.state_col("state", states=["active", "suspended"], initial_states=[
        "active",
      ])
      let name = m.registered_string("name")
      let pin = m.registered_secret_string("secret_pin", nullable=true)
      let email = m.registered_personal_string(
        "email",
        subject_entity="r_user",
        subject_path=["id"],
        nullable=true,
      )
      (st, name, pin, email)
    },
  )

  let (auth_org, _ent_org, (org_name, org_contact)) = @ontology.define_entity(
    M02S3OrgSubj::W,
    "r_org_subj",
    fn(m) {
      let nm = m.registered_string("name")
      let ct = m.registered_personal_string(
        "contact",
        subject_entity="r_org_subj",
        subject_path=["id"],
        nullable=true,
      )
      (nm, ct)
    },
  )

  // 2. Mode A cross-table WAR pair: `r_wa` & `r_wb`
  let (auth_wa, _ent_wa, (wa_st, wa_note, wa_val)) = @ontology.define_entity(
    M02S3WarA::W,
    "r_wa",
    fn(m) {
      let st = m.state_col("state", states=["open", "paused", "closed"], initial_states=[
        "open",
      ])
      let note = m.registered_string("note")
      let val = m.registered_int("val")
      (st, note, val)
    },
  )
  let (auth_wb, _ent_wb, (wb_note, wb_val)) = @ontology.define_entity(
    M02S3WarB::W,
    "r_wb",
    fn(m) { (m.registered_string("note"), m.registered_int("val")) },
  )

  // 3. Mode B single-entity mixed fold+set: `r_mix`
  let (auth_mix, _ent_mix, (mix_ord, mix_pay, mix_bal, mix_tag, mix_prio)) = @ontology.define_entity(
    M02S3Mix::W,
    "r_mix",
    fn(m) {
      let ord = m.state_col("order_state", states=["draft", "confirmed"], initial_states=[
        "draft",
      ])
      let pay = m.state_col("pay_state", states=["unpaid", "paid"], initial_states=[
        "unpaid",
      ])
      let bal = m.registered_int("bal")
      let tag = m.registered_string("tag")
      let prio = m.registered_int("prio")
      (ord, pay, bal, tag, prio)
    },
  )

  // 4. Lookup target: `r_target`
  let (auth_tgt, ent_tgt, (tgt_lbl, tgt_bonus)) = @ontology.define_entity(
    M02S3Target::W,
    "r_target",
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

  // 5. Parent entity with randomized GroupAggregate (all 6 AggOps), Extremum (Latest/Earliest), SameRowScalar, GateDecl
  let (
    auth_p,
    ent_p,
    (
      p_dept,
      p_st,
      p_lbl,
      p_owner,
      p_tok,
      p_cascade_hits,
      p_cnt,
      p_sum,
      p_avg,
      p_wsum,
      p_any,
      p_every,
      p_ext,
      p_scalar,
    ),
  ) = @ontology.define_entity(M02S3Parent::W, "r_parent", fn(m) {
    let dept = m.fact_string("dept")
    let st = m.state_col("state", states=["open", "closing", "closed"], initial_states=[
      "open",
    ])
    let lbl = m.registered_string("label", nullable=true)
    let owner = m.fact_ref(ent_u, "owner_id")
    let tok = m.registered_string("access_token", nullable=true)
    let chits = m.registered_int("cascade_hits")
    let cnt = m.derived_int("held_cnt")
    let sum = m.derived_decimal("amt_sum", precision=18, scale=2)
    let avg = m.derived_decimal("amt_avg", precision=18, scale=1, nullable=true)
    let wsum = m.derived_decimal("w_sum", precision=18, scale=2)
    let any_ok = m.derived_bool("any_ok")
    let all_ok = m.derived_bool("all_ok")
    let ext = m.derived_decimal("ext_amt", precision=18, scale=2, nullable=true)
    let sc = m.derived_decimal("scalar_score", precision=18, scale=2)
    (
      dept, st, lbl, owner, tok, chits, cnt, sum, avg, wsum, any_ok, all_ok, ext,
      sc,
    )
  })

  // 6. Item entity with Lookup (mutable pointer_fk -> r_target) + chained SameRowScalar + Check/Unique
  let (
    auth_i,
    ent_i,
    (
      i_pid,
      i_tid,
      i_cat,
      i_code,
      i_amt,
      i_wt,
      i_rank,
      i_ok,
      i_st,
      i_note,
      i_tlbl,
      i_tbonus,
      i_eff,
    ),
  ) = @ontology.define_entity(M02S3Item::W, "r_item", fn(m) {
    let pid = m.fact_ref(ent_p, "parent_id")
    let tid = m.registered_ref(ent_tgt, "target_id", nullable=true)
    let cat = m.fact_string("cat")
    let code = m.registered_string("code", nullable=true)
    let amt = m.registered_decimal("amt", precision=18, scale=2, nullable=true)
    let wt = m.registered_int("wt", nullable=true)
    let rank = m.registered_int("rank", nullable=true)
    let ok = m.registered_bool("ok", nullable=true)
    let st = m.state_col("state", states=["held", "locked", "cancelled"], initial_states=[
      "held",
    ])
    let note = m.registered_string("note")
    let tlbl = m.derived_string("target_label", nullable=true)
    let tbonus = m.derived_decimal(
      "target_bonus",
      precision=18,
      scale=2,
      nullable=true,
    )
    let eff = m.derived_decimal("eff_amt", precision=18, scale=2)
    (pid, tid, cat, code, amt, wt, rank, ok, st, note, tlbl, tbonus, eff)
  })

  // 7. Sub-item entity for 3-layer cascades (Layer 0 parent -> Layer 1 item -> Layer 2 sub)
  //    and optional extra_sources on KeyedProjection
  let (auth_sub, _ent_sub, (sub_iid, sub_pid, sub_cat, sub_amt, sub_st)) = @ontology.define_entity(
    M02S3Sub::W,
    "r_sub",
    fn(m) {
      let iid = m.fact_string("item_id")
      let pid = m.fact_ref(ent_p, "parent_id")
      let cat = m.fact_string("cat")
      let amt = m.registered_decimal(
        "amt",
        precision=18,
        scale=2,
        nullable=true,
      )
      let st = m.state_col("state", states=["pending", "finalized"], initial_states=[
        "pending",
      ])
      (iid, pid, cat, amt, st)
    },
  )

  // 8. KeyedProjection entity: Count / Sum / MultiSource (with delete-zero & revival)
  let (auth_kp2, _ent_kp2, (_kp2_cat, kp2_cnt, kp2_sum, kp2_dbl)) = @ontology.define_entity(
    M02S3Kp::W,
    "r_kp",
    fn(m) {
      let cat = m.fact_string("cat")
      let cnt = m.derived_int("kp_cnt")
      let sum = m.derived_decimal("kp_sum", precision=18, scale=2)
      let dbl = m.derived_int("kp_dbl")
      (cat, cnt, sum, dbl)
    },
  )

  // 9. KeyOrBorn + Mode D fold + Mixed-segment entity: `r_kv`
  let (auth_kv, _ent_kv, (kv_v1, kv_v2, kv_st)) = @ontology.define_entity(
    M02S3Kv::W,
    "r_kv",
    fn(m) {
      let v1 = m.registered_int("v1", nullable=true)
      let v2 = m.registered_int("v2")
      let st = m.state_col("state", states=["idle", "ready"], initial_states=[
        "idle",
      ])
      (v1, v2, st)
    },
  )

  // 10. Policy-protected Document entity for 3VL Policies, LEFT JOIN 1-hop/2-hop, NeqCols & SymmetricUnique
  let (
    auth_doc,
    _ent_doc,
    (doc_author, doc_reviewer, doc_tok, doc_title, doc_pid, doc_secret),
  ) = @ontology.define_entity(M02S3Doc::W, "r_doc", fn(m) {
    let author = m.fact_ref(ent_u, "author_id")
    let reviewer = m.registered_string("reviewer_id", nullable=true)
    let tok = m.registered_string("access_token", nullable=true)
    let title = m.registered_string("title")
    let pid = m.registered_ref(ent_p, "parent_id", nullable=true)
    let sec = m.registered_secret_string("internal_secret", nullable=true)
    (author, reviewer, tok, title, pid, sec)
  })

  // 11. Plan 2A / Cross-table Projected Policy entities: `r_ban` (with NULL dirty row) & `r_note` (nullable FK)
  let (auth_ban, _ent_ban, (ban_uid, ban_reason)) = @ontology.define_entity(
    M02S3Ban::W,
    "r_ban",
    fn(m) {
      (m.fact_string("user_id", nullable=true), m.registered_string("reason"))
    },
  )
  let (auth_note, _ent_note, (note_reviewer, note_tag)) = @ontology.define_entity(
    M02S3Note::W,
    "r_note",
    fn(m) {
      let rev = m.registered_ref(ent_u, "reviewer_id", nullable=true)
      let tag = m.registered_string("tag")
      (rev, tag)
    },
  )

  // 12. Tied SharedTransition cascade convergence pair: `r_tie_src` & `r_tie_tgt`
  let (auth_tie_src, ent_tie_src, (ts_st, ts_tid)) = @ontology.define_entity(
    M02S3TieSrc::W,
    "r_tie_src",
    fn(m) {
      let st = m.state_col("state", states=["idle", "fire_a", "fire_b"], initial_states=[
        "idle",
      ])
      let tid = m.fact_string("target_id")
      (st, tid)
    },
  )
  let (auth_tie_tgt, _ent_tie_tgt, (tt_st, tt_hits)) = @ontology.define_entity(
    M02S3TieTgt::W,
    "r_tie_tgt",
    fn(m) {
      let st = m.state_col("state", states=["open", "done"], initial_states=[
        "open",
      ])
      let hits = m.registered_int("hits")
      (st, hits)
    },
  )

  // 13. Polish VisibleOr sibling-Allow(AllowAll) + F-02b inner-expr slot entity: `r_pdoc`
  let (auth_pdoc, _ent_pdoc, (pd_pub, pd_priv, pd_denied, pd_owner)) = @ontology.define_entity(
    M02S3PolishDoc::W,
    "r_pdoc",
    fn(m) {
      (
        m.registered_string("pub_col"),
        m.registered_string("priv_col"),
        m.registered_string("denied_col"),
        m.fact_string("owner_id"),
      )
    },
  )

  // --- Derived definitions ---
  let held_flt : @ontology.Expr? = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(i_st),
      @ontology.Expr::LitString("held"),
    ),
  )
  let agg_flt : @ontology.Expr? = if use_filter_on_agg {
    held_flt
  } else {
    None
  }
  let ext_flt : @ontology.Expr? = if use_filter_on_ext {
    held_flt
  } else {
    None
  }
  let kp_flt : @ontology.Expr? = if use_filter_on_kp { held_flt } else { None }

  let p_scalar_expr : @ontology.Expr = match seed % 3 {
    0 =>
      @ontology.Expr::RoundDiv(
        lhs=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(p_sum),
          @ontology.Expr::LitDecimal(unscaled="100", scale=2),
        ),
        rhs=@ontology.Expr::LitInt(3L),
        rounding=avg_rounding,
        out_scale=2,
      )
    1 =>
      @ontology.Expr::IfElse(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          @ontology.field_expr(p_cnt),
          @ontology.Expr::LitInt(0L),
        ),
        then_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::Abs,
          @ontology.field_expr(p_sum),
        ),
        else_expr=@ontology.Expr::LitDecimal(unscaled="0", scale=2),
      )
    _ =>
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Coalesce,
        @ontology.field_expr(p_ext),
        @ontology.Expr::LitDecimal(unscaled="0", scale=2),
      )
  }

  let gate_pred : @ontology.Expr = match gate_variant {
    0 =>
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(p_cnt),
        @ontology.Expr::LitInt(0L),
      )
    1 =>
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Lte,
        @ontology.field_expr(p_sum),
        @ontology.Expr::LitDecimal(unscaled="20000", scale=2),
      )
    _ =>
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(p_every),
        @ontology.Expr::LitBool(true),
      )
  }

  let spec_p = auth_p.build_spec(
    record_changes=true,
    foreign_keys=[
      {
        name: "fk_r_parent_owner",
        child_fk_col: "owner_id",
        target_entity: "r_user",
        parent_ref_col: "id",
      },
    ],
    derived=[
      auth_p.define_derived(
        p_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          // Alternate between chained `Lookup -> SameRowScalar -> GroupAggregate` (even seeds,
          // Mode D multi-hop Graph 1) and direct base-column `GroupAggregate` (odd seeds,
          // Mode C inline delta IVM)!
          agg=@ontology.AggOp::Sum(
            if seed % 2 == 0 {
              @ontology.field_expr(i_eff)
            } else {
              @ontology.field_expr(i_amt)
            },
          ),
          filter=agg_flt,
        ),
      ),
      auth_p.define_derived(
        p_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(i_amt),
            rounding=avg_rounding,
            out_precision=18,
            out_scale=1,
          ),
          filter=agg_flt,
        ),
      ),
      auth_p.define_derived(
        p_wsum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::WeightedSum(
            value=@ontology.field_expr(i_amt),
            weight=@ontology.field_expr(i_wt),
          ),
          filter=agg_flt,
        ),
      ),
      auth_p.define_derived(
        p_any,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Any(@ontology.field_expr(i_ok)),
          filter=agg_flt,
        ),
      ),
      auth_p.define_derived(
        p_every,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Every(@ontology.field_expr(i_ok)),
          filter=agg_flt,
        ),
      ),
      auth_p.define_derived(
        p_ext,
        @ontology.DerivedDef::Extremum(
          source_entity="r_item",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          kind=if ext_use_earliest {
            @ontology.ExtremumKind::Earliest
          } else {
            @ontology.ExtremumKind::Latest
          },
          order_col="rank",
          value_col="amt",
          filter=ext_flt,
        ),
      ),
      auth_p.define_derived(
        p_scalar,
        @ontology.DerivedDef::SameRowScalar(expr=p_scalar_expr),
      ),
    ],
    gates=[
      auth_p.define_gate(
        "gate_parent_close",
        entered_state="closed",
        refusal_code="ERR_PARENT_GATE",
        predicate=gate_pred,
        decl_ordinal=1,
      ),
    ],
  )

  let item_uniques : Array[@ontology.UniqueConstraint] = if use_partial_unique {
    [
      @ontology.UniqueConstraint::partial_unique(
        name="puq_r_item_code_held",
        cols=["code"],
        where_expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(i_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ]
  } else {
    [
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_r_item_code",
        cols=ReadOnlyArray::from_array(["code"]),
      ),
    ]
  }

  let spec_i = auth_i.build_spec(
    record_changes=true,
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_r_item_amt_min",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Or,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.field_expr(i_amt),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.field_expr(i_amt),
            @ontology.Expr::LitDecimal(unscaled="-50000", scale=2),
          ),
        ),
      ),
    ],
    uniques=item_uniques,
    foreign_keys=[
      {
        name: "fk_r_item_parent",
        child_fk_col: "parent_id",
        target_entity: "r_parent",
        parent_ref_col: "id",
      },
      {
        name: "fk_r_item_target",
        child_fk_col: "target_id",
        target_entity: "r_target",
        parent_ref_col: "id",
      },
    ],
    derived=[
      auth_i.define_derived(
        i_tlbl,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("target_id"),
          target_entity="r_target",
          target_col="label",
        ),
      ),
      auth_i.define_derived(
        i_tbonus,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("target_id"),
          target_entity="r_target",
          target_col="bonus",
        ),
      ),
      // Chained SameRowScalar depending on Lookup (`i_tbonus`) AND fact/registered (`i_amt`)!
      auth_i.define_derived(
        i_eff,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.field_expr(i_amt),
              @ontology.Expr::LitDecimal(unscaled="0", scale=2),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.field_expr(i_tbonus),
              @ontology.Expr::LitDecimal(unscaled="0", scale=2),
            ),
          ),
        ),
      ),
    ],
  )

  let spec_sub = auth_sub.build_spec(record_changes=true, foreign_keys=[
    {
      name: "fk_r_sub_parent",
      child_fk_col: "parent_id",
      target_entity: "r_parent",
      parent_ref_col: "id",
    },
  ])

  let kp_extra_cnt : ReadOnlyArray[@ontology.KeyedProjectionSource] = if kp_mode ==
    2 {
    ReadOnlyArray::from_array([
      @ontology.KeyedProjectionSource::new(
        source_entity="r_sub",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
      ),
    ])
  } else {
    ReadOnlyArray::from_array([])
  }
  let kp_extra_sum : ReadOnlyArray[@ontology.KeyedProjectionSource] = if kp_mode ==
    2 {
    ReadOnlyArray::from_array([
      @ontology.KeyedProjectionSource::new(
        source_entity="r_sub",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.field_expr(sub_amt),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(sub_amt)),
        ),
      ),
    ])
  } else {
    ReadOnlyArray::from_array([])
  }
  let spec_kp = auth_kp2.build_spec(record_changes=false, derived=[
    auth_kp2.define_derived(
      kp2_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="r_item",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=kp_flt,
        extra_sources=kp_extra_cnt,
      ),
    ),
    auth_kp2.define_derived(
      kp2_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="r_item",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.field_expr(i_amt),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(i_amt)),
        ),
        filter=kp_flt,
        extra_sources=kp_extra_sum,
      ),
    ),
    auth_kp2.define_derived(
      kp2_dbl,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(kp2_cnt),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    ),
  ])

  let spec_wa = auth_wa.build_spec(
    record_changes=true,
    checks=if mode_a_variant == 3 {
      [
        @ontology.CheckConstraint::Predicate(
          name="chk_r_wa_val_min",
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.field_expr(wa_val),
            @ontology.Expr::LitInt(-100L),
          ),
        ),
      ]
    } else {
      []
    },
  )

  let spec_doc = auth_doc.build_spec(
    record_changes=true,
    checks=[
      @ontology.CheckConstraint::NeqCols(
        name="chk_r_doc_author_neq_reviewer",
        col_a="author_id",
        col_b="reviewer_id",
      ),
    ],
    uniques=[
      @ontology.UniqueConstraint::SymmetricUnique(
        name="suq_r_doc_pair",
        col_a="author_id",
        col_b="reviewer_id",
      ),
    ],
    foreign_keys=[
      {
        name: "fk_r_doc_author",
        child_fk_col: "author_id",
        target_entity: "r_user",
        parent_ref_col: "id",
      },
      {
        name: "fk_r_doc_parent",
        child_fk_col: "parent_id",
        target_entity: "r_parent",
        parent_ref_col: "id",
      },
    ],
  )

  // --- Births & transitions ---
  let b_u = auth_u.export_birth(
    "b_r_user",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_u, u_st, "active"),
      @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
      @ontology.birth_set(auth_u, u_pin, @ontology.Expr::Param("pin")),
      @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
    ]),
  )
  let tr_u_suspend = auth_u.export_transition(
    "tr_r_user_suspend",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_u, u_st, "suspended")]),
  )
  let b_org = auth_org.export_birth(
    "b_r_org_subj",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_org, org_name, @ontology.Expr::Param("name")),
      @ontology.birth_set(
        auth_org,
        org_contact,
        @ontology.Expr::Param("contact"),
      ),
    ]),
  )

  let b_wa = auth_wa.export_birth(
    "b_r_wa",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_wa, wa_st, "open"),
      @ontology.birth_set(auth_wa, wa_note, @ontology.Expr::Param("note")),
      @ontology.birth_set(auth_wa, wa_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_wb = auth_wb.export_birth(
    "b_r_wb",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_wb, wb_note, @ontology.Expr::Param("note")),
      @ontology.birth_set(auth_wb, wb_val, @ontology.Expr::Param("val")),
    ]),
  )

  let tr_wa_body : @ontology.TransitionStmt = match mode_a_variant {
    0 =>
      @ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("flag"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_wa, wa_st, "paused"),
          @ontology.patch_set(
            auth_wa,
            wa_note,
            @ontology.Expr::EntityCol(
              entity="r_wb",
              row_id_expr=@ontology.Expr::LitString("wb1"),
              col="note",
            ),
          ),
          @ontology.patch_add(auth_wa, wa_val, @ontology.Expr::Param("delta")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_wa,
            wa_note,
            @ontology.Expr::EntityCol(
              entity="r_wb",
              row_id_expr=@ontology.Expr::LitString("wb1"),
              col="note",
            ),
          ),
          @ontology.patch_add(auth_wa, wa_val, @ontology.Expr::Param("delta")),
        ]),
      )
    1 =>
      @ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Param("delta"),
          @ontology.Expr::LitInt(-50L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="ERR_MODE_A_REFUSE",
          branch_ordinal=1,
        ),
        else_branch=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Param("flag"),
          then_branch=@ontology.TransitionStmt::Skip,
          else_branch=@ontology.patch_stmt([
            @ontology.patch_set(
              auth_wa,
              wa_note,
              @ontology.Expr::EntityCol(
                entity="r_wb",
                row_id_expr=@ontology.Expr::LitString("wb1"),
                col="note",
              ),
            ),
            @ontology.patch_add(auth_wa, wa_val, @ontology.Expr::Param("delta")),
          ]),
        ),
      )
    2 =>
      @ontology.patch_stmt([
        @ontology.patch_set(
          auth_wa,
          wa_note,
          @ontology.Expr::EntityCol(
            entity="r_wb",
            row_id_expr=@ontology.Expr::LitString("wb1"),
            col="note",
          ),
        ),
        @ontology.patch_set(
          auth_wa,
          wa_val,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Max,
            @ontology.field_expr(wa_val),
            @ontology.Expr::EntityCol(
              entity="r_wb",
              row_id_expr=@ontology.Expr::LitString("wb1"),
              col="val",
            ),
          ),
        ),
      ])
    _ =>
      @ontology.patch_stmt([
        @ontology.patch_set(
          auth_wa,
          wa_note,
          @ontology.Expr::EntityCol(
            entity="r_wb",
            row_id_expr=@ontology.Expr::LitString("wb1"),
            col="note",
          ),
        ),
        @ontology.patch_add(auth_wa, wa_val, @ontology.Expr::Param("delta")),
      ])
  }
  let tr_wa_swap = auth_wa.export_transition(
    "tr_r_wa_swap",
    valid_from_states=Some(["open", "paused"]),
    body=tr_wa_body,
  )
  let tr_wa_plain_set = auth_wa.export_transition(
    "tr_r_wa_plain_set",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_wa, wa_val, @ontology.Expr::LitInt(77L)),
    ]),
  )
  let tr_wa_branch_ref = auth_wa.export_transition(
    "tr_r_wa_branch_ref",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.field_expr(wa_val),
        @ontology.Expr::LitInt(-10000L),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="ERR_XT_WA_BRANCH_REF",
        branch_ordinal=1,
      ),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_wa, wa_val, @ontology.Expr::LitInt(0L)),
      ]),
    ),
  )
  let tr_wb_swap = auth_wb.export_transition(
    "tr_r_wb_swap",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_wb,
        wb_note,
        @ontology.Expr::EntityCol(
          entity="r_wa",
          row_id_expr=@ontology.Expr::LitString("wa1"),
          col="note",
        ),
      ),
      @ontology.patch_add(auth_wb, wb_val, @ontology.Expr::Param("delta")),
    ]),
  )
  let tr_wb_set = auth_wb.export_transition(
    "tr_r_wb_set",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_wb, wb_note, @ontology.Expr::Param("note")),
    ]),
  )

  // Mode B transitions on `r_mix`
  let b_mix = auth_mix.export_birth(
    "b_r_mix",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_mix, mix_ord, "draft"),
      @ontology.birth_state(auth_mix, mix_pay, "unpaid"),
      @ontology.birth_set(auth_mix, mix_bal, @ontology.Expr::LitInt(10L)),
      @ontology.birth_set(auth_mix, mix_tag, @ontology.Expr::LitString("init")),
      @ontology.birth_set(auth_mix, mix_prio, @ontology.Expr::LitInt(5L)),
    ]),
  )
  let tr_mix_f1 = auth_mix.export_transition(
    "tr_r_mix_f1",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_mix,
        mix_bal,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(mix_bal),
          @ontology.Expr::Param("d1"),
        ),
      ),
    ]),
  )
  let tr_mix_f2 = auth_mix.export_transition(
    "tr_r_mix_f2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_mix,
        mix_bal,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Sub,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(mix_bal),
            @ontology.Expr::LitInt(2L),
          ),
          @ontology.Expr::Param("d2"),
        ),
      ),
    ]),
  )
  let tr_mix_pay = auth_mix.export_transition(
    "tr_r_mix_pay",
    from_states=Some(["unpaid"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_mix, mix_pay, "paid")]),
  )
  let tr_mix_tag = auth_mix.export_transition(
    "tr_r_mix_tag",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_mix, mix_tag, @ontology.Expr::Param("tag")),
    ]),
  )

  // Target births/updates for Lookup pointer changes & target column updates
  let b_tgt = auth_tgt.export_birth(
    "b_r_target",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_tgt, tgt_lbl, @ontology.Expr::Param("label")),
      @ontology.birth_set(auth_tgt, tgt_bonus, @ontology.Expr::Param("bonus")),
    ]),
  )
  let tr_tgt_upd = auth_tgt.export_transition(
    "tr_r_target_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_tgt, tgt_lbl, @ontology.Expr::Param("label")),
      @ontology.patch_set(auth_tgt, tgt_bonus, @ontology.Expr::Param("bonus")),
    ]),
  )

  // Parent births/transitions
  let b_p = auth_p.export_birth(
    "b_r_parent",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_p, p_dept, @ontology.Expr::Param("dept")),
      @ontology.birth_state(auth_p, p_st, "open"),
      @ontology.birth_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
      @ontology.birth_set(auth_p, p_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_p, p_tok, @ontology.Expr::Param("access_token")),
      @ontology.birth_set(auth_p, p_cascade_hits, @ontology.Expr::LitInt(0L)),
    ]),
  )
  let tr_p_lbl = auth_p.export_transition(
    "tr_r_parent_lbl",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
    ]),
  )
  let tr_p_begin_close = auth_p.export_transition(
    "tr_r_parent_begin_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closing")]),
  )
  let tr_p_finish_close = auth_p.export_transition(
    "tr_r_parent_finish_close",
    from_states=Some(["closing"]),
    transition_tag=Some("finish_close"),
    reached_state=Some("closed"),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closed")]),
  )
  let tr_p_direct_close = auth_p.export_transition(
    "tr_r_parent_direct_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closed")]),
  )
  let tr_p_bump_hit = auth_p.export_transition(
    "tr_r_parent_bump_hit",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_p, p_cascade_hits, @ontology.Expr::LitInt(1L)),
    ]),
  )

  // Item births/transitions (including SharedTransition variant!)
  let b_i = auth_i.export_birth(
    "b_r_item",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_i, i_pid, @ontology.Expr::Param("parent_id")),
      @ontology.birth_set(auth_i, i_tid, @ontology.Expr::Param("target_id")),
      @ontology.birth_set(auth_i, i_cat, @ontology.Expr::Param("cat")),
      @ontology.birth_set(auth_i, i_code, @ontology.Expr::Param("code")),
      @ontology.birth_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(auth_i, i_wt, @ontology.Expr::Param("wt")),
      @ontology.birth_set(auth_i, i_rank, @ontology.Expr::Param("rank")),
      @ontology.birth_set(auth_i, i_ok, @ontology.Expr::Param("ok")),
      @ontology.birth_state(auth_i, i_st, "held"),
      @ontology.birth_set(auth_i, i_note, @ontology.Expr::Param("note")),
    ]),
  )
  let tr_i_upd = auth_i.export_transition(
    "tr_r_item_upd",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::Param("wt"),
        @ontology.Expr::LitInt(-100L),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="ERR_ITEM_WT_LOW",
        branch_ordinal=1,
      ),
      else_branch=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("wt"),
          @ontology.Expr::LitInt(-50L),
        ),
        then_branch=@ontology.TransitionStmt::Skip,
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_i, i_tid, @ontology.Expr::Param("target_id")),
          @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
          @ontology.patch_set(auth_i, i_wt, @ontology.Expr::Param("wt")),
          @ontology.patch_set(auth_i, i_rank, @ontology.Expr::Param("rank")),
          @ontology.patch_set(auth_i, i_ok, @ontology.Expr::Param("ok")),
          @ontology.patch_set(auth_i, i_note, @ontology.Expr::Param("note")),
        ]),
      ),
    ),
  )
  let tr_i_lock_named = auth_i.export_transition(
    "tr_r_item_lock",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_i, i_st, "locked")]),
  )
  let tr_i_lock_shared = auth_i.export_shared_transition(
    "sh_r_item_lock",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_i, i_st, "locked")]),
  )
  let tr_i_cancel = auth_i.export_transition(
    "tr_r_item_cancel",
    from_states=Some(["held", "locked"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_i, i_st, "cancelled")]),
  )
  let tr_i_del = auth_i.export_transition(
    "tr_r_item_del",
    body=@ontology.delete_stmt(auth_i),
  )

  // Sub-item births/transitions
  let b_sub = auth_sub.export_birth(
    "b_r_sub",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_sub, sub_iid, @ontology.Expr::Param("item_id")),
      @ontology.birth_set(auth_sub, sub_pid, @ontology.Expr::Param("parent_id")),
      @ontology.birth_set(auth_sub, sub_cat, @ontology.Expr::Param("cat")),
      @ontology.birth_set(auth_sub, sub_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_state(auth_sub, sub_st, "pending"),
    ]),
  )
  let b_sub_on_item_born = auth_sub.export_birth(
    "b_r_sub_auto",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_sub, sub_iid, @ontology.Expr::CausePk),
      @ontology.birth_set(auth_sub, sub_pid, @ontology.cause_field_expr(i_pid)),
      @ontology.birth_set(auth_sub, sub_cat, @ontology.cause_field_expr(i_cat)),
      @ontology.birth_set(
        auth_sub,
        sub_amt,
        @ontology.Expr::LitDecimal(unscaled="500", scale=2),
      ),
      @ontology.birth_state(auth_sub, sub_st, "pending"),
    ]),
  )
  let tr_sub_finalize = auth_sub.export_transition(
    "tr_r_sub_finalize",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_sub, sub_st, "finalized"),
    ]),
  )
  let tr_sub_del = auth_sub.export_transition(
    "tr_r_sub_del",
    body=@ontology.delete_stmt(auth_sub),
  )

  // KeyOrBorn + Mode D fold on `r_kv`
  let b_kv_upsert = auth_kv.export_birth(
    "b_r_kv_upsert",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_kv, kv_v1, @ontology.Expr::Param("v1")),
        @ontology.birth_set(auth_kv, kv_v2, @ontology.Expr::Param("v2")),
        @ontology.birth_state(auth_kv, kv_st, "idle"),
      ]),
      on_existing=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("v2"),
          @ontology.Expr::LitInt(-999L),
        ),
        then_branch=@ontology.TransitionStmt::Skip,
        else_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_kv, kv_v1, @ontology.Expr::Param("v1")),
          @ontology.patch_set(auth_kv, kv_v2, @ontology.Expr::Param("v2")),
          @ontology.patch_state(auth_kv, kv_st, "ready"),
        ]),
      ),
    ),
  )
  let tr_kv_self_bonus = auth_kv.export_transition(
    "tr_r_kv_self_bonus",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_kv, kv_v2, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_kv_fold1 = auth_kv.export_transition(
    "tr_r_kv_fold1",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::Param("refuse_me"),
        @ontology.Expr::LitBool(true),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="ERR_KV_FOLD",
        branch_ordinal=1,
      ),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_kv, kv_v1, @ontology.Expr::Param("d1")),
      ]),
    ),
  )
  let tr_kv_fold2 = auth_kv.export_transition(
    "tr_r_kv_fold2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_kv,
        kv_v1,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(kv_v1),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::Param("d2"),
        ),
      ),
    ]),
  )

  // Doc birth
  let b_doc = auth_doc.export_birth(
    "b_r_doc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_doc,
        doc_author,
        @ontology.Expr::Param("author_id"),
      ),
      @ontology.birth_set(
        auth_doc,
        doc_reviewer,
        @ontology.Expr::Param("reviewer_id"),
      ),
      @ontology.birth_set(
        auth_doc,
        doc_tok,
        @ontology.Expr::Param("access_token"),
      ),
      @ontology.birth_set(auth_doc, doc_title, @ontology.Expr::Param("title")),
      @ontology.birth_set(auth_doc, doc_pid, @ontology.Expr::Param("parent_id")),
      @ontology.birth_set(
        auth_doc,
        doc_secret,
        @ontology.Expr::Param("internal_secret"),
      ),
    ]),
  )

  // Ban & Note births + Tied SharedTransition & Multi-Refuse transitions
  let b_ban_null = auth_ban.export_birth(
    "b_r_ban_null",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_ban, ban_uid, @ontology.Expr::LitNull),
      @ontology.birth_set(
        auth_ban,
        ban_reason,
        @ontology.Expr::LitString("dirty_null"),
      ),
    ]),
  )
  let b_ban_bob = auth_ban.export_birth(
    "b_r_ban_bob",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_ban, ban_uid, @ontology.Expr::LitString("u_bob")),
      @ontology.birth_set(
        auth_ban,
        ban_reason,
        @ontology.Expr::LitString("banned_bob"),
      ),
    ]),
  )
  let b_pdoc_1 = auth_pdoc.export_birth(
    "b_r_pdoc_1",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_pdoc, pd_pub, @ontology.Expr::LitString("pub_1")),
      @ontology.birth_set(
        auth_pdoc,
        pd_priv,
        @ontology.Expr::LitString("priv_1"),
      ),
      @ontology.birth_set(
        auth_pdoc,
        pd_denied,
        @ontology.Expr::LitString("denied_1"),
      ),
      @ontology.birth_set(
        auth_pdoc,
        pd_owner,
        @ontology.Expr::LitString("u_alice"),
      ),
    ]),
  )
  let b_pdoc_2 = auth_pdoc.export_birth(
    "b_r_pdoc_2",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_pdoc, pd_pub, @ontology.Expr::LitString("pub_2")),
      @ontology.birth_set(
        auth_pdoc,
        pd_priv,
        @ontology.Expr::LitString("priv_2"),
      ),
      @ontology.birth_set(
        auth_pdoc,
        pd_denied,
        @ontology.Expr::LitString("denied_2"),
      ),
      @ontology.birth_set(
        auth_pdoc,
        pd_owner,
        @ontology.Expr::LitString("u_bob"),
      ),
    ]),
  )
  let b_note = auth_note.export_birth(
    "b_r_note",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_note,
        note_reviewer,
        @ontology.Expr::Param("reviewer_id"),
      ),
      @ontology.birth_set(auth_note, note_tag, @ontology.Expr::Param("tag")),
    ]),
  )
  let b_tie_tgt = auth_tie_tgt.export_birth(
    "b_r_tie_tgt",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_tie_tgt, tt_st, "open"),
      @ontology.birth_set(auth_tie_tgt, tt_hits, @ontology.Expr::LitInt(0L)),
    ]),
  )
  let b_tie_src = auth_tie_src.export_birth(
    "b_r_tie_src",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_tie_src, ts_st, "idle"),
      @ontology.birth_set(
        auth_tie_src,
        ts_tid,
        @ontology.Expr::LitString("tt1"),
      ),
    ]),
  )
  let tr_ts_fire_a = auth_tie_src.export_transition(
    "tr_r_ts_fire_a",
    from_states=Some(["idle"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_tie_src, ts_st, "fire_a"),
    ]),
  )
  let tr_ts_fire_b = auth_tie_src.export_transition(
    "tr_r_ts_fire_b",
    from_states=Some(["idle"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_tie_src, ts_st, "fire_b"),
    ]),
  )
  let sh_tie_done = auth_tie_tgt.export_shared_transition(
    "sh_r_tie_done",
    from_states=Some(["open"]),
    transition_tag=Some("tr_r_tie_done"),
    reached_state=Some("done"),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_tie_tgt, tt_st, "done"),
      @ontology.patch_add(auth_tie_tgt, tt_hits, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_mr_d1_b5 = auth_ban.export_transition(
    "tr_r_mr_d1_b5",
    body=@ontology.TransitionStmt::Refuse(code="ERR_MR_D1_B5", branch_ordinal=5),
  )
  let tr_mr_d2_b1 = auth_ban.export_transition(
    "tr_r_mr_d2_b1",
    body=@ontology.TransitionStmt::Refuse(code="ERR_MR_D2_B1", branch_ordinal=1),
  )
  let tr_mr_alpha = auth_ban.export_transition(
    "tr_r_mr_alpha",
    body=@ontology.TransitionStmt::Refuse(
      code="ERR_MR_ALPHA_LONG",
      branch_ordinal=4,
    ),
  )
  let tr_mr_zeta = auth_ban.export_transition(
    "tr_r_mr_zeta",
    body=@ontology.TransitionStmt::Refuse(code="ERR_MR_ZETA", branch_ordinal=1),
  )
  let tr_mr_noop = auth_ban.export_transition(
    "tr_r_mr_noop",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_ban,
        ban_reason,
        @ontology.Expr::LitString("noop"),
      ),
    ]),
  )

  // --- Randomized Policies (Kleene 3VL, IsLive CallerId vs TargetCol, IsLiveEntity, Not(OnlyBy), OnlyToExclude, CountOnly) ---
  let doc_owner_live_pred : @ontology.PolicyExpr = if multi_subject {
    // Multi-subject seed: test TargetCol IsLive (resolved via fk_targets -> r_user) + IsLiveEntity!
    @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::IsLive(
        subject_expr=@ontology.field_expr(doc_author),
        is_caller_param_derived=false,
      ),
      @ontology.policy_is_live_entity(
        subject_entity="r_user",
        subject_expr=@ontology.Expr::CallerId,
        live_col=Some("state"),
        live_states=["active"],
      ),
    )
  } else {
    // Single-subject seed: test CallerId IsLive AND TargetCol IsLive!
    @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::IsLive(
        subject_expr=@ontology.Expr::CallerId,
        is_caller_param_derived=false,
      ),
      @ontology.PolicyExpr::IsLive(
        subject_expr=@ontology.field_expr(doc_author),
        is_caller_param_derived=false,
      ),
    )
  }

  let policies : Array[@ontology.PolicySpec] = [
    @ontology.PolicySpec::new(
      name="pol_u_allow",
      entity="r_user",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_wa_allow",
      entity="r_wa",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_wb_allow",
      entity="r_wb",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_mix_allow",
      entity="r_mix",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_tgt_allow",
      entity="r_target",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_item_allow",
      entity="r_item",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_sub_allow",
      entity="r_sub",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_kp_allow",
      entity="r_kp",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_kv_allow",
      entity="r_kv",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    // Parent policies: Allow by owner OR OnlyBy(access_token), exposing restricted `shows_cols` for VisibleOr!
    @ontology.PolicySpec::new(
      name="pol_p_owner",
      entity="r_parent",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=[
        "id", "_version", "dept", "state", "label", "owner_id", "access_token", "cascade_hits",
        "held_cnt", "amt_sum", "amt_avg", "w_sum", "any_ok", "all_ok", "ext_amt",
        "scalar_score",
      ],
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(p_owner),
          @ontology.Expr::CallerId,
        ),
      ),
    ),
    @ontology.PolicySpec::new(
      name="pol_p_onlyby",
      entity="r_parent",
      mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
      shows_cols=[
        "id", "_version", "dept", "state", "label", "owner_id", "access_token", "cascade_hits",
        "held_cnt", "amt_sum", "amt_avg", "w_sum", "any_ok", "all_ok", "ext_amt",
        "scalar_score",
      ],
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    // Doc policies: Or(DenyAll, And(live_pred, author==caller)), Allow Not(OnlyBy), OnlyToExclude hidden
    @ontology.PolicySpec::new(
      name="pol_doc_owner",
      entity="r_doc",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=[
        "id", "_version", "author_id", "reviewer_id", "title", "parent_id",
      ],
      predicate=@ontology.PolicyExpr::Or(
        @ontology.PolicyExpr::DenyAll,
        @ontology.PolicyExpr::And(
          doc_owner_live_pred,
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(doc_author),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ),
    ),
    @ontology.PolicySpec::new(
      name="pol_doc_not_onlyby",
      entity="r_doc",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=[
        "id", "_version", "author_id", "reviewer_id", "title", "parent_id",
      ],
      predicate=@ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::OnlyBy(col="access_token"),
      ),
    ),
    @ontology.PolicySpec::new(
      name="pol_doc_exclude_hidden",
      entity="r_doc",
      mode=@ontology.PolicyMode::OnlyToExclude,
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(doc_title),
          @ontology.Expr::LitString("hidden"),
        ),
      ),
    ),
  ]
  if use_ext_dims {
    // Plan 2A & Cross-table Projected policies on `r_ban`, `r_note`, `r_tie_src`, `r_tie_tgt`
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_ban_allow",
        entity="r_ban",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_tie_src_allow",
        entity="r_tie_src",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_tie_tgt_allow",
        entity="r_tie_tgt",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
    // Read-side nullable FK `Not(IsLive* / IsLiveEntity)` (NULL reviewer_id stays hidden!)
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_note_not_is_live_fk",
        entity="r_note",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["id", "_version", "reviewer_id", "tag"],
        predicate=if seed % 3 == 0 {
          @ontology.PolicyExpr::Not(
            @ontology.PolicyExpr::IsLive(
              subject_expr=@ontology.field_expr(note_reviewer),
              is_caller_param_derived=false,
            ),
          )
        } else {
          @ontology.PolicyExpr::Not(
            @ontology.policy_is_live_entity(
              subject_entity="r_user",
              subject_expr=@ontology.field_expr(note_reviewer),
              live_col=Some("state"),
              live_states=["active"],
            ),
          )
        },
      ),
    )
    // Plan 2A `Not(Has)` anti-null-poisoning + anonymous fail-closed on `r_note`
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_note_not_has_ban",
        entity="r_note",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["id", "_version", "reviewer_id", "tag"],
        predicate=@ontology.PolicyExpr::And(
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(note_tag),
              @ontology.Expr::LitString("open"),
            ),
          ),
          @ontology.PolicyExpr::Not(
            @ontology.policy_has(
              "r_ban",
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(ban_uid),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ),
        ),
      ),
    )
    // Cross-table `Has` policy on `r_parent` evaluated by `OutcomeSpec::Projected(entity="r_note")`
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_note_parent_open",
        entity="r_note",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["id", "_version", "reviewer_id", "tag"],
        predicate=@ontology.PolicyExpr::And(
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(note_tag),
              @ontology.Expr::LitString("team"),
            ),
          ),
          @ontology.policy_has(
            "r_parent",
            @ontology.PolicyExpr::And(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(p_owner),
                  @ontology.Expr::CallerId,
                ),
              ),
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(p_st),
                  @ontology.Expr::LitString("open"),
                ),
              ),
            ),
          ),
        ),
      ),
    )
    // F-02 sibling Allow(shows_cols=["pub_col"], AllowAll) + parameterized sibling Allow(shows_cols=["priv_col"])
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_pdoc_pub",
        entity="r_pdoc",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["pub_col"],
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_pdoc_priv",
        entity="r_pdoc",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["priv_col"],
        predicate=@ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(pd_owner),
            @ontology.Expr::Param("owner_f"),
          ),
        ),
      ),
    )
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_pdoc_denied",
        entity="r_pdoc",
        mode=@ontology.PolicyMode::Allow,
        shows_cols=["denied_col"],
        predicate=@ontology.PolicyExpr::DenyAll,
      ),
    )
    if seed % 4 == 0 {
      policies.push(
        @ontology.PolicySpec::new(
          name="pol_pdoc_excl",
          entity="r_pdoc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(pd_owner),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      )
    }
  }
  if multi_subject {
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_org_allow",
        entity="r_org_subj",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
  }
  if use_count_only_policy {
    policies.push(
      @ontology.PolicySpec::new(
        name="pol_doc_count_only",
        entity="r_doc",
        mode=@ontology.PolicyMode::CountOnly,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    )
  }

  // --- Randomized Queries (ReadQuerySelectTag + ReadQueryGroupByTag) ---
  let queries : Array[@ontology.QuerySpec] = []

  // Q1: 1-hop or 2-hop LEFT JOIN (`r_doc -> r_parent [-> r_user]`) with 3VL PolicySpec & VisibleOr
  let q_join_hops : Array[@ontology.QueryJoinHop] = if seed % 2 == 0 {
    [
      @ontology.QueryJoinHop::new(
        join_alias="jp",
        from_fk_col="parent_id",
        target_entity="r_parent",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="ju",
        from_alias="jp",
        from_fk_col="owner_id",
        target_entity="r_user",
      ),
    ]
  } else {
    [
      @ontology.QueryJoinHop::new(
        join_alias="jp",
        from_fk_col="parent_id",
        target_entity="r_parent",
      ),
    ]
  }
  let q_join_projs : Array[(String, String, String)] = if seed % 2 == 0 {
    [("jp", "label", "parent_label"), ("ju", "name", "owner_name")]
  } else {
    [("jp", "label", "parent_label")]
  }
  let q_join_filter : @ontology.QueryFilter? = match rng.next_int(3) {
    0 =>
      Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.Expr::JoinCol(join_alias="jp", col="label"),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Neq,
              @ontology.Expr::JoinCol(join_alias="jp", col="label"),
              @ontology.Expr::LitString("NEVER_MATCH"),
            ),
          ),
        ),
      )
    1 =>
      Some(
        @ontology.query_where(
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(doc_title),
            prefix=@ontology.Expr::Param("title_prefix"),
          ),
        ),
      )
    _ => None
  }
  let q_doc_join = @ontology.QuerySpec::new(
    name="q_doc_join_3vl",
    entity="r_doc",
    params=[
      m02s3_param(
        "access_token",
        @ontology.ColumnValueType::Text,
        required=false,
      ),
      m02s3_param(
        "title_prefix",
        @ontology.ColumnValueType::Text,
        required=false,
      ),
    ],
    joins=q_join_hops,
    filter=q_join_filter,
    projections=[
      @ontology.project_field(doc_author),
      @ontology.project_field(doc_title),
    ],
    join_projections=q_join_projs,
    computed_projections=[
      (
        "vis_lbl",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="jp", col="label"),
          fallback=@ontology.Expr::LitString("<masked>"),
        ),
      ),
    ],
    order_by=[("title", sel_sort_dir)],
    limit=sel_limit,
  )
  queries.push(q_doc_join)

  // Q2: Parent query with RelExists / RelCountCmp + computed RoundDiv/Coalesce
  let rel_filter : @ontology.QueryRelFilter = if use_rel_exists_query {
    @ontology.QueryRelFilter::RelExists(
      target_entity="r_item",
      target_fk_col="parent_id",
      root_ref_col="id",
      predicate=held_flt,
    )
  } else {
    @ontology.QueryRelFilter::RelCountCmp(
      target_entity="r_item",
      target_fk_col="parent_id",
      root_ref_col="id",
      predicate=held_flt,
      op=rel_cmp_op,
      rhs=@ontology.Expr::Param("min_items"),
    )
  }
  let q_parent_rel = @ontology.QuerySpec::new(
    name="q_parent_rel",
    entity="r_parent",
    params=[
      m02s3_param(
        "access_token",
        @ontology.ColumnValueType::Text,
        required=false,
      ),
      m02s3_param("min_items", @ontology.ColumnValueType::Int64, required=true),
    ],
    rel_filters=[rel_filter],
    projections=[
      @ontology.project_field(p_dept),
      @ontology.project_field(p_st),
      @ontology.project_field(p_cnt),
      @ontology.project_field(p_scalar),
    ],
    order_by=[("held_cnt", sel_sort_dir)],
  )
  queries.push(q_parent_rel)

  // Q3: Item single-table 3VL filter with InParam / NotInParam + Substring / Coalesce computed projection
  let q_item_filter_expr : @ontology.Expr = if seed % 2 == 0 {
    @ontology.Expr::InParam(expr=@ontology.field_expr(i_cat), param="cats")
  } else {
    @ontology.Expr::NotInParam(expr=@ontology.field_expr(i_cat), param="cats")
  }
  let q_item_sel = @ontology.QuerySpec::new(
    name="q_item_sel",
    entity="r_item",
    params=[m02s3_param("cats", @ontology.ColumnValueType::TextArray)],
    filter=Some(@ontology.query_where(q_item_filter_expr)),
    projections=[
      @ontology.project_field(i_cat),
      @ontology.project_field(i_st),
      @ontology.project_field(i_tlbl),
      @ontology.project_field(i_eff),
    ],
    computed_projections=[
      (
        "note_short",
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Substring(start=1, length=4),
          @ontology.field_expr(i_note),
        ),
      ),
    ],
    order_by=[("eff_amt", sel_sort_dir)],
    limit=sel_limit,
  )
  queries.push(q_item_sel)

  // Q4: Item GROUP BY query covering all 6 QueryAggOp variants + F-02b unused computed_projections
  let grp_f02b_params : Array[@ontology.ParamDecl] = if seed % 2 == 0 {
    [m02s3_param("unused_grp_cp", @ontology.ColumnValueType::Text)]
  } else {
    []
  }
  let grp_f02b_computed : Array[(String, @ontology.Expr)] = if seed % 2 == 0 {
    [
      ("dead_grp_cp", @ontology.Expr::Param("unused_grp_cp")),
      (
        "dead_grp_vo",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.field_expr(i_cat),
          fallback=@ontology.Expr::CallerId,
        ),
      ),
    ]
  } else {
    []
  }
  let q_item_grp = @ontology.QuerySpec::new(
    name="q_item_groupby",
    entity="r_item",
    params=grp_f02b_params,
    group_by=["cat"],
    aggregates=[
      @ontology.QueryAggCol::new(
        output_name="row_cnt",
        op=@ontology.QueryAggOp::CountAll,
      ),
      @ontology.QueryAggCol::new(
        output_name="amt_cnt",
        op=@ontology.QueryAggOp::CountCol(col="amt"),
      ),
      @ontology.QueryAggCol::new(
        output_name="amt_sum",
        op=@ontology.QueryAggOp::Sum(
          col="amt",
          out_precision=Some(18),
          out_scale=Some(2),
        ),
      ),
      @ontology.QueryAggCol::new(
        output_name="min_rank",
        op=@ontology.QueryAggOp::Min(col="rank"),
      ),
      @ontology.QueryAggCol::new(
        output_name="max_rank",
        op=@ontology.QueryAggOp::Max(col="rank"),
      ),
      @ontology.QueryAggCol::new(
        output_name="avg_amt",
        op=@ontology.QueryAggOp::Avg(
          col="amt",
          rounding=query_avg_rounding,
          out_precision=18,
          out_scale=1,
        ),
      ),
    ],
    computed_projections=grp_f02b_computed,
  )
  queries.push(q_item_grp)

  // Q5: Optional CountOnly query on `r_doc` when CountOnly policy is enabled
  if use_count_only_policy {
    let q_doc_cnt = @ontology.QuerySpec::new(
      name="q_doc_count_only",
      entity="r_doc",
      params=[
        m02s3_param(
          "access_token",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
      ],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="doc_cnt",
          op=@ontology.QueryAggOp::CountAll,
        ),
      ],
    )
    queries.push(q_doc_cnt)
  }

  // Q6: Plan 2A read-side policy query on `r_note` (Not(IsLive* nullable FK) + Not(Has ban dirty NULL) + cross-table Has)
  if use_ext_dims {
    let q_note_policy = @ontology.QuerySpec::new(
      name="q_note_policy",
      entity="r_note",
      projections=[
        @ontology.project_field(note_reviewer),
        @ontology.project_field(note_tag),
      ],
      order_by=[("tag", sel_sort_dir)],
    )
    queries.push(q_note_policy)

    // Q7 (`F-02` + `F-02b`): VisibleOr over sibling Allow(shows_cols=["pub_col"], AllowAll) with
    // unused Param("owner_f") plus F-02b VO_INNER_A1 / VO_INNER_A2 / VO_INNER_B1 / duplicate out_alias
    let pdoc_computed : Array[(String, @ontology.Expr)] = match seed % 3 {
      0 =>
        [
          (
            "v_pub",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.field_expr(pd_pub),
              fallback=@ontology.Expr::Param("fb_p"),
            ),
          ),
          (
            "v_pub_c",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.field_expr(pd_pub),
              fallback=@ontology.Expr::CallerId,
            ),
          ),
        ]
      1 =>
        [
          (
            "v_pub",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.field_expr(pd_pub),
              fallback=@ontology.Expr::Param("fb_p"),
            ),
          ),
          (
            "v_b1",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(pd_denied),
                @ontology.Expr::Param("dead_p"),
              ),
              fallback=@ontology.Expr::LitString("MASKED_B1"),
            ),
          ),
        ]
      _ =>
        [
          (
            "v_pub",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.field_expr(pd_pub),
              fallback=@ontology.Expr::Param("fb_p"),
            ),
          ),
          ("v_pub", @ontology.Expr::Param("dead_p")),
          (
            "v_priv",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.field_expr(pd_priv),
              fallback=@ontology.Expr::LitString("MASKED"),
            ),
          ),
          (
            "v_b1",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(pd_denied),
                @ontology.Expr::Param("dead_p"),
              ),
              fallback=@ontology.Expr::LitString("MASKED_B1"),
            ),
          ),
        ]
    }
    queries.push(
      @ontology.QuerySpec::new(
        name="q_pdoc_vo_sibling",
        entity="r_pdoc",
        params=[
          m02s3_param("owner_f", @ontology.ColumnValueType::Text),
          m02s3_param("fb_p", @ontology.ColumnValueType::Text),
          m02s3_param("dead_p", @ontology.ColumnValueType::Text),
        ],
        projections=[],
        computed_projections=pdoc_computed,
      ),
    )
  }

  // Q8 (`F-06`): OnlyBy alias parameter binding inside `q.filter` on `r_parent`
  let ob_alias_filter_expr = if seed % 2 == 0 {
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(p_tok),
      @ontology.Expr::Param("tok_alias"),
    )
  } else {
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::Param("tok_alias"),
      @ontology.field_expr(p_tok),
    )
  }
  queries.push(
    @ontology.QuerySpec::new(
      name="q_parent_onlyby_alias",
      entity="r_parent",
      params=[
        m02s3_param(
          "tok_alias",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
      ],
      filter=Some(@ontology.query_where(ob_alias_filter_expr)),
      projections=[
        @ontology.project_field(p_dept),
        @ontology.project_field(p_st),
        @ontology.project_field(p_cnt),
      ],
    ),
  )

  // --- Cascade rules (2-layer and 3-layer + SharedTransition + MatchUpFk + MatchSelf + Rule 6) ---
  let cascades : Array[@ontology.CascadeRuleDecl] = []

  // Layer 1: when `r_parent` enters `closing`, lock all held `r_item` children
  if use_shared_cascade {
    cascades.push(
      @ontology.bind_shared_transition_on_enter(
        "c_p_closing_lock_items_shared",
        ent_p,
        cause_state="closing",
        tr_i_lock_shared,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="parent_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=held_flt,
        ),
        decl_ordinal=1,
      ),
    )
  } else {
    cascades.push(
      @ontology.bind_transition_on_enter(
        "c_p_closing_lock_items",
        ent_p,
        cause_state="closing",
        tr_i_lock_named,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="parent_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=held_flt,
        ),
        decl_ordinal=1,
      ),
    )
  }

  // Layer 1: `r_parent` entering `closing` also transitions itself via MatchSelf to `closed` (checked by GateDecl!)
  cascades.push(
    @ontology.bind_transition_on_enter(
      "c_p_closing_finish_self",
      ent_p,
      cause_state="closing",
      tr_p_finish_close,
      match_spec=@ontology.MatchSpec::MatchSelf,
      decl_ordinal=2,
    ),
  )

  // Optional 3-layer cascade:
  //   - on `r_item` born -> auto-birth a `r_sub` (bind_birth_on_born)
  //   - on `r_item` entering `locked` -> finalize `r_sub` (Layer 2!) AND bump parent `cascade_hits` via MatchUpFk!
  if use_3layer_cascade {
    cascades.push(
      @ontology.bind_birth_on_born(
        "c_i_born_auto_sub",
        ent_i,
        b_sub_on_item_born,
        id_expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::LitString("sub_auto_"),
          @ontology.Expr::CausePk,
        ),
        decl_ordinal=3,
      ),
    )
    cascades.push(
      @ontology.bind_transition_on_enter(
        "c_i_locked_finalize_subs",
        ent_i,
        cause_state="locked",
        tr_sub_finalize,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="item_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        decl_ordinal=4,
      ),
    )
    cascades.push(
      @ontology.bind_transition_on_enter(
        "c_i_locked_bump_parent",
        ent_i,
        cause_state="locked",
        tr_p_bump_hit,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="parent_id",
          parent_ref_col="id",
        ),
        decl_ordinal=5,
      ),
    )
  }

  // Layer 1 on `r_kv` entering `ready`: MatchSelf self-bonus
  cascades.push(
    @ontology.bind_transition_on_enter(
      "c_kv_ready_self_bonus",
      _ent_kv,
      cause_state="ready",
      tr_kv_self_bonus,
      match_spec=@ontology.MatchSpec::MatchSelf,
      decl_ordinal=6,
    ),
  )

  // Dimension 4: Tied SharedTransition cascade convergence (`r_tie_src` -> `r_tie_tgt`), 3 randomized tie variants
  if use_ext_dims {
    match seed % 3 {
      0 => {
        // Variant 0: decl_ordinal=1 (ts_z) vs decl_ordinal=2 (ts_a), order=None, binding_ordinal=1
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_d1",
            ent_tie_src,
            cause_state="fire_a",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            binding_ordinal=1,
            decl_ordinal=1,
          ),
        )
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_d2",
            ent_tie_src,
            cause_state="fire_b",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            binding_ordinal=1,
            decl_ordinal=2,
          ),
        )
      }
      1 => {
        // Variant 1: equal decl_ordinal=1, lexicographical decl_name tie-break ("c_tie_alpha_long" < "c_tie_zeta")
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_alpha_long",
            ent_tie_src,
            cause_state="fire_a",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            binding_ordinal=1,
            decl_ordinal=1,
          ),
        )
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_zeta",
            ent_tie_src,
            cause_state="fire_b",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            binding_ordinal=1,
            decl_ordinal=1,
          ),
        )
      }
      _ => {
        // Variant 2: Some(ConstOrder(10L)) (ts_z, decl_ordinal=2) MUST beat None (ts_a, decl_ordinal=1)
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_some",
            ent_tie_src,
            cause_state="fire_a",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            order=Some(@ontology.OrderSpec::ConstOrder(10L)),
            binding_ordinal=1,
            decl_ordinal=2,
          ),
        )
        cascades.push(
          @ontology.bind_shared_transition_on_enter(
            "c_tie_none",
            ent_tie_src,
            cause_state="fire_b",
            sh_tie_done,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="target_id",
              parent_ref_col="id",
            ),
            order=None,
            binding_ordinal=1,
            decl_ordinal=1,
          ),
        )
      }
    }
  }

  // --- Randomized Mode A outcome & Mode B order ---
  let mode_a_outcome : @ontology.OutcomeSpec = match mode_a_variant {
    0 => @ontology.OutcomeSpec::UpdatedVersion(entity="r_wa")
    1 => @ontology.OutcomeSpec::Unit
    2 =>
      @ontology.OutcomeSpec::Projected(
        entity="r_wa",
        cols=ReadOnlyArray::from_array([
          @ontology.project_field(wa_st),
          @ontology.project_field(wa_note),
          @ontology.project_field(wa_val),
        ]),
      )
    _ => @ontology.OutcomeSpec::UpdatedVersion(entity="r_wa")
  }

  let (mix_o1, mix_o2) : (@ontology.OrderSpec?, @ontology.OrderSpec?) = match
    mode_b_order_kind {
    0 =>
      (
        Some(@ontology.OrderSpec::ConstOrder(1L)),
        Some(@ontology.OrderSpec::ConstOrder(2L)),
      )
    1 =>
      (
        Some(@ontology.OrderSpec::TargetColOrder(col="prio")),
        Some(@ontology.OrderSpec::ConstOrder(10L)),
      )
    2 =>
      (
        Some(@ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::Param("ord1"))),
        Some(@ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::Param("ord2"))),
      )
    _ =>
      // `F-05`: Homogeneous Numeric family (`Int64` TargetColOrder vs `Decimal` ArgOrder)
      (
        Some(@ontology.OrderSpec::TargetColOrder(col="prio")),
        Some(
          @ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::Param("ord_dec")),
        ),
      )
  }

  // Caller guard for `add_item`: exercises Has + IsLiveEntity + Not(OnlyBy) / Predicate
  let item_caller_policy : @ontology.PolicyExpr = @ontology.PolicyExpr::And(
    @ontology.policy_has(
      "r_user",
      @ontology.PolicyExpr::And(
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetPk,
            @ontology.Expr::CallerId,
          ),
        ),
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(u_st),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
    ),
    @ontology.policy_is_live_entity(
      subject_entity="r_user",
      subject_expr=@ontology.Expr::CallerId,
      live_col=Some("state"),
      live_states=["active"],
    ),
  )

  let entities : Array[@ontology.EntitySpec] = [
    auth_u.build_spec(record_changes=true),
    spec_wa,
    auth_wb.build_spec(record_changes=true),
    auth_mix.build_spec(record_changes=true),
    auth_tgt.build_spec(record_changes=true),
    spec_p,
    spec_i,
    spec_sub,
    spec_kp,
    auth_kv.build_spec(record_changes=true),
    spec_doc,
  ]
  if use_ext_dims {
    entities.push(auth_ban.build_spec(record_changes=true))
    entities.push(auth_note.build_spec(record_changes=true))
    entities.push(auth_tie_src.build_spec(record_changes=true))
    entities.push(auth_tie_tgt.build_spec(record_changes=true))
    entities.push(auth_pdoc.build_spec(record_changes=true))
  }
  if multi_subject {
    entities.push(auth_org.build_spec(record_changes=true))
  }

  let interactions : Array[@ontology.InteractionDecl] = [
    @ontology.InteractionDecl::new(
      "seed_user",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("name", @ontology.ColumnValueType::Text),
        m02s3_param("pin", @ontology.ColumnValueType::Text, required=false),
        m02s3_param("email", @ontology.ColumnValueType::Text, required=false),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_seed_u",
          b_u,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_user"),
    ),
    @ontology.InteractionDecl::new(
      "suspend_user",
      params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_suspend_u",
          tr_u_suspend,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_user"),
    ),
    @ontology.InteractionDecl::new(
      "seed_war_and_mix",
      params=[],
      actions=[
        @ontology.bind_birth_action(
          "a_b_wa",
          b_wa,
          id_expr=@ontology.Expr::LitString("wa1"),
          param_expr=Some(
            @ontology.expr_json_object([
              ("note", @ontology.Expr::LitString("A0")),
              ("val", @ontology.Expr::LitInt(10L)),
            ]),
          ),
          decl_ordinal=1,
        ),
        @ontology.bind_birth_action(
          "a_b_wb",
          b_wb,
          id_expr=@ontology.Expr::LitString("wb1"),
          param_expr=Some(
            @ontology.expr_json_object([
              ("note", @ontology.Expr::LitString("B0")),
              ("val", @ontology.Expr::LitInt(20L)),
            ]),
          ),
          decl_ordinal=2,
        ),
        @ontology.bind_birth_action(
          "a_b_mix",
          b_mix,
          id_expr=@ontology.Expr::LitString("m1"),
          decl_ordinal=3,
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_wa"),
    ),
    // Mode A: Cross-table WAR sibling CTE
    @ontology.InteractionDecl::new(
      "run_mode_a_war",
      params=[
        m02s3_param("flag", @ontology.ColumnValueType::Bool, required=false),
        m02s3_param("delta", @ontology.ColumnValueType::Int64),
      ],
      actions=[
        @ontology.bind_action(
          "a_wa_swap",
          tr_wa_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="wa1"),
          decl_ordinal=1,
        ),
        @ontology.bind_action(
          "a_wb_swap",
          tr_wb_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
          decl_ordinal=2,
        ),
      ],
      outcome=mode_a_outcome,
    ),
    // Mode B: Single-entity mixed fold + set single publish
    @ontology.InteractionDecl::new(
      "run_mode_b_mix",
      params=[
        m02s3_param("d1", @ontology.ColumnValueType::Int64),
        m02s3_param("d2", @ontology.ColumnValueType::Int64),
        m02s3_param("tag", @ontology.ColumnValueType::Text),
        m02s3_param("ord1", @ontology.ColumnValueType::Int64),
        m02s3_param("ord2", @ontology.ColumnValueType::Int64),
        m02s3_param(
          "ord_dec",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
        ),
      ],
      actions=[
        @ontology.bind_action(
          "a_mix_f1",
          tr_mix_f1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          order=mix_o1,
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        @ontology.bind_action(
          "a_mix_f2",
          tr_mix_f2,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          order=mix_o2,
          binding_ordinal=2,
          decl_ordinal=2,
        ),
        @ontology.bind_action(
          "a_mix_pay",
          tr_mix_pay,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          decl_ordinal=3,
        ),
        @ontology.bind_action(
          "a_mix_tag",
          tr_mix_tag,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          decl_ordinal=4,
        ),
      ],
      outcome=@ontology.OutcomeSpec::Projected(
        entity="r_mix",
        cols=ReadOnlyArray::from_array([
          @ontology.project_field(mix_ord),
          @ontology.project_field(mix_pay),
          @ontology.project_field(mix_bal),
          @ontology.project_field(mix_tag),
        ]),
      ),
    ),
    // Target CRUD for Lookup
    @ontology.InteractionDecl::new(
      "add_target",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("label", @ontology.ColumnValueType::Text, required=false),
        m02s3_param(
          "bonus",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_b_tgt",
          b_tgt,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_target"),
    ),
    @ontology.InteractionDecl::new(
      "edit_target",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("label", @ontology.ColumnValueType::Text, required=false),
        m02s3_param(
          "bonus",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_action(
          "a_upd_tgt",
          tr_tgt_upd,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          on_zero_match_refuse=Some("ERR_TARGET_NOT_FOUND"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_target"),
    ),
    // Parent CRUD & cascade close
    @ontology.InteractionDecl::new(
      "add_parent",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("dept", @ontology.ColumnValueType::Text),
        m02s3_param("label", @ontology.ColumnValueType::Text, required=false),
        m02s3_param("owner_id", @ontology.ColumnValueType::Text),
        m02s3_param(
          "access_token",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_b_p",
          b_p,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::Projected(
        entity="r_parent",
        cols=ReadOnlyArray::from_array([
          @ontology.project_field(p_dept),
          @ontology.project_field(p_st),
          @ontology.project_field(p_cnt),
        ]),
      ),
    ),
    @ontology.InteractionDecl::new(
      "edit_parent_label",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("label", @ontology.ColumnValueType::Text, required=false),
      ],
      actions=[
        @ontology.bind_action(
          "a_upd_p_lbl",
          tr_p_lbl,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_parent"),
    ),
    @ontology.InteractionDecl::new(
      "close_parent_cascade",
      params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_p_begin_close",
          tr_p_begin_close,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_parent"),
    ),
    @ontology.InteractionDecl::new(
      "direct_close_parent",
      params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_p_direct_close",
          tr_p_direct_close,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::Unit,
    ),
    // Item CRUD with caller_policy + caller_guards + reverify_caller_in_tx
    @ontology.InteractionDecl::new(
      "add_item",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("parent_id", @ontology.ColumnValueType::Text),
        m02s3_param(
          "target_id",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        m02s3_param("cat", @ontology.ColumnValueType::Text),
        m02s3_param("code", @ontology.ColumnValueType::Text, required=false),
        m02s3_param(
          "amt",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          required=false,
        ),
        m02s3_param("wt", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("rank", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("ok", @ontology.ColumnValueType::Bool, required=false),
        m02s3_param("note", @ontology.ColumnValueType::Text),
      ],
      reverify_caller_in_tx=true,
      caller_policy=Some(item_caller_policy),
      caller_guards=[
        (
          "ERR_CALLER_NOT_LIVE",
          @ontology.policy_is_live_entity(
            subject_entity="r_user",
            subject_expr=@ontology.Expr::CallerId,
            live_col=Some("state"),
            live_states=["active"],
          ),
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_b_i",
          b_i,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_item"),
    ),
    @ontology.InteractionDecl::new(
      "edit_item",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param(
          "target_id",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        m02s3_param(
          "amt",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          required=false,
        ),
        m02s3_param("wt", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("rank", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("ok", @ontology.ColumnValueType::Bool, required=false),
        m02s3_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "a_upd_i",
          tr_i_upd,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          on_zero_match_refuse=Some("ERR_ITEM_MISSING"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_item"),
    ),
    @ontology.InteractionDecl::new(
      "cancel_item",
      params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_cancel_i",
          tr_i_cancel,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_item"),
    ),
    // Delete item (first delete any child subs so FK holds, then delete item -> tests UpdatedVersion==0L #70 AND KP delete-zero!)
    @ontology.InteractionDecl::new(
      "delete_item_tree",
      params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_del_subs_for_item",
          tr_sub_del,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="item_id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=1,
        ),
        @ontology.bind_action(
          "a_del_item",
          tr_i_del,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          decl_ordinal=2,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_item"),
    ),
    // Direct sub-item birth (for KP multi-source & 3-layer cascade)
    @ontology.InteractionDecl::new(
      "add_sub",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("item_id", @ontology.ColumnValueType::Text),
        m02s3_param("parent_id", @ontology.ColumnValueType::Text),
        m02s3_param("cat", @ontology.ColumnValueType::Text),
        m02s3_param(
          "amt",
          @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_b_sub",
          b_sub,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_sub"),
    ),
    // KeyOrBornBranch upsert on `r_kv`
    @ontology.InteractionDecl::new(
      "upsert_kv",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("v1", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("v2", @ontology.ColumnValueType::Int64),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_kv_upsert",
          b_kv_upsert,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_kv"),
    ),
    // Mixed segment (Layer 0 runs BOTH Mode D on `r_kv` AND Mode C on `r_wb`)
    @ontology.InteractionDecl::new(
      "run_mixed_segment_d_and_c",
      params=[
        m02s3_param("kv_id", @ontology.ColumnValueType::Text),
        m02s3_param("d1", @ontology.ColumnValueType::Int64, required=false),
        m02s3_param("d2", @ontology.ColumnValueType::Int64),
        m02s3_param("refuse_me", @ontology.ColumnValueType::Bool),
        m02s3_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "a_kv_f1",
          tr_kv_fold1,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("kv_id"),
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          decl_ordinal=1,
        ),
        @ontology.bind_action(
          "a_kv_f2",
          tr_kv_fold2,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("kv_id"),
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          decl_ordinal=2,
        ),
        @ontology.bind_action(
          "a_wb_set_in_mix",
          tr_wb_set,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
          decl_ordinal=3,
        ),
      ],
      outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_kv"),
    ),
    // Doc birth (with Projected outcome testing PolicySpec filtering & Secret omission)
    @ontology.InteractionDecl::new(
      "add_doc",
      params=[
        m02s3_param("id", @ontology.ColumnValueType::Text),
        m02s3_param("author_id", @ontology.ColumnValueType::Text),
        m02s3_param(
          "reviewer_id",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        m02s3_param(
          "access_token",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        m02s3_param("title", @ontology.ColumnValueType::Text),
        m02s3_param(
          "parent_id",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        m02s3_param(
          "internal_secret",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_b_doc",
          b_doc,
          id_expr=@ontology.Expr::Param("id"),
          decl_ordinal=1,
        ),
      ],
      outcome=@ontology.OutcomeSpec::Projected(
        entity="r_doc",
        cols=ReadOnlyArray::from_array([
          @ontology.project_field(doc_author),
          @ontology.project_field(doc_title),
        ]),
      ),
    ),
  ]

  if use_ext_dims {
    interactions.push(
      @ontology.InteractionDecl::new(
        "seed_ext_dims",
        params=[],
        actions=[
          @ontology.bind_birth_action(
            "a_b_ban_null",
            b_ban_null,
            id_expr=@ontology.Expr::LitString("b_null"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
            decl_ordinal=1,
          ),
          @ontology.bind_birth_action(
            "a_b_ban_bob",
            b_ban_bob,
            id_expr=@ontology.Expr::LitString("b_bob"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
            decl_ordinal=2,
          ),
          @ontology.bind_birth_action(
            "a_b_tie_tgt",
            b_tie_tgt,
            id_expr=@ontology.Expr::LitString("tt1"),
            decl_ordinal=3,
          ),
          @ontology.bind_birth_action(
            "a_b_tie_src_z",
            b_tie_src,
            id_expr=@ontology.Expr::LitString("ts_z"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
            decl_ordinal=4,
          ),
          @ontology.bind_birth_action(
            "a_b_tie_src_a",
            b_tie_src,
            id_expr=@ontology.Expr::LitString("ts_a"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
            decl_ordinal=5,
          ),
          @ontology.bind_birth_action(
            "a_b_pdoc_1",
            b_pdoc_1,
            id_expr=@ontology.Expr::LitString("pd1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
            decl_ordinal=6,
          ),
          @ontology.bind_birth_action(
            "a_b_pdoc_2",
            b_pdoc_2,
            id_expr=@ontology.Expr::LitString("pd2"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
            decl_ordinal=7,
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_tie_tgt"),
      ),
    )
    // Dimension 5 (`F-03` & `F-04`): Cross-table multi-segment refusal arbitration:
    // - `(seed / 2) % 2 == 0`: `F-03` multi-segment Mode C KP-delete-risk (`r_item` Delete ord=2 vs `r_wa` Update ord=1)
    // - `(seed / 2) % 2 == 1`: `F-04` cross-table Mode D Branch Refuse (`r_wa` ord=1) vs Mode C MatchBorn (`r_ban` ord=2)
    interactions.push(
      @ontology.InteractionDecl::new(
        "run_xtable_refuse_compete",
        params=[],
        actions=if seed / 2 % 2 == 0 {
          [
            @ontology.bind_action(
              "a_xt_wa_early_zero",
              tr_wa_plain_set,
              match_spec=@ontology.MatchSpec::MatchConst(
                const_pk="no_such_wa_row",
              ),
              on_zero_match_refuse=Some("ERR_XT_WA_EARLY_ZERO"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_xt_item_del_late_zero",
              tr_i_del,
              match_spec=@ontology.MatchSpec::MatchConst(
                const_pk="no_such_item_row",
              ),
              on_zero_match_refuse=Some("ERR_XT_ITEM_DEL_LATE"),
              decl_ordinal=2,
            ),
          ]
        } else {
          [
            @ontology.bind_action(
              "a_xt_wa_branch_ref",
              tr_wa_branch_ref,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wa1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_xt_ban_dup_born",
              b_ban_bob,
              id_expr=@ontology.Expr::LitString("b_bob"),
              decl_ordinal=2,
            ),
          ]
        },
        outcome=@ontology.OutcomeSpec::Unit,
      ),
    )
    // Dimension 1 & 2: `add_note` with Plan 2A `Not(Has)` / `Not(IsLiveEntity)` caller_policy AND
    // `OutcomeSpec::Projected(entity="r_note")` exercising cross-table `PolicySpec` (`r_ban`, `r_user`, `r_parent`)
    interactions.push(
      @ontology.InteractionDecl::new(
        "add_note",
        params=[
          m02s3_param("id", @ontology.ColumnValueType::Text),
          m02s3_param(
            "reviewer_id",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
          m02s3_param("tag", @ontology.ColumnValueType::Text),
        ],
        caller_policy=Some(
          if seed / 2 % 2 == 0 {
            @ontology.PolicyExpr::And(
              @ontology.PolicyExpr::Not(
                @ontology.policy_has(
                  "r_ban",
                  @ontology.PolicyExpr::Predicate(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.field_expr(ban_uid),
                      @ontology.Expr::CallerId,
                    ),
                  ),
                ),
              ),
              @ontology.PolicyExpr::Not(
                @ontology.policy_is_live_entity(
                  subject_entity="r_user",
                  subject_expr=@ontology.Expr::CallerId,
                  live_col=Some("state"),
                  live_states=["suspended"],
                ),
              ),
            )
          } else {
            @ontology.PolicyExpr::Not(
              @ontology.policy_has(
                "r_ban",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(ban_uid),
                    @ontology.Expr::CallerId,
                  ),
                ),
              ),
            )
          },
        ),
        actions=[
          @ontology.bind_birth_action(
            "a_b_note",
            b_note,
            id_expr=@ontology.Expr::Param("id"),
            decl_ordinal=1,
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="r_note",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(note_reviewer),
            @ontology.project_field(note_tag),
          ]),
        ),
      ),
    )
    // Dimension 3: Same-layer multi-declaration simultaneous Refuse (including on_zero_match_refuse)
    interactions.push(
      @ontology.InteractionDecl::new(
        "run_multi_refuse_compete",
        params=[],
        actions=match seed % 3 {
          0 =>
            [
              @ontology.bind_action(
                "a_mr_d1_b5",
                tr_mr_d1_b5,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_bob"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
                decl_ordinal=1,
              ),
              @ontology.bind_action(
                "a_mr_late_zero",
                tr_mr_noop,
                match_spec=@ontology.MatchSpec::MatchConst(
                  const_pk="missing_ban_row",
                ),
                on_zero_match_refuse=Some("ERR_MR_LATE_ZERO"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
                decl_ordinal=2,
              ),
            ]
          1 =>
            [
              @ontology.bind_action(
                "a_mr_early_zero",
                tr_mr_noop,
                match_spec=@ontology.MatchSpec::MatchConst(
                  const_pk="missing_ban_row",
                ),
                on_zero_match_refuse=Some("ERR_MR_EARLY_ZERO"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
                decl_ordinal=1,
              ),
              @ontology.bind_action(
                "a_mr_d2_b1",
                tr_mr_d2_b1,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_bob"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
                decl_ordinal=2,
              ),
            ]
          _ =>
            [
              @ontology.bind_action(
                "a_mr_zeta",
                tr_mr_zeta,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_bob"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
                decl_ordinal=1,
              ),
              @ontology.bind_action(
                "a_mr_alpha_long",
                tr_mr_alpha,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_bob"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
                decl_ordinal=1,
              ),
            ]
        },
        outcome=@ontology.OutcomeSpec::Unit,
      ),
    )
    // Dimension 4: Tied SharedTransition cascade convergence trigger (ts_z -> fire_a, ts_a -> fire_b)
    interactions.push(
      @ontology.InteractionDecl::new(
        "run_tied_shared_cascade",
        params=[],
        actions=[
          @ontology.bind_action(
            "a_ts_fire_a",
            tr_ts_fire_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="ts_z"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
            decl_ordinal=1,
          ),
          @ontology.bind_action(
            "a_ts_fire_b",
            tr_ts_fire_b,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="ts_a"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
            decl_ordinal=2,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="r_tie_tgt"),
      ),
    )
  }

  if multi_subject {
    interactions.push(
      @ontology.InteractionDecl::new(
        "seed_org_subj",
        params=[
          m02s3_param("id", @ontology.ColumnValueType::Text),
          m02s3_param("name", @ontology.ColumnValueType::Text),
          m02s3_param(
            "contact",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_seed_org",
            b_org,
            id_expr=@ontology.Expr::Param("id"),
            decl_ordinal=1,
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="r_org_subj"),
      ),
    )
  }

  let mod_main = @ontology.SchemaModule::new(
    "m02_s3_rand_\{seed}",
    entities~,
    interactions~,
    cascade_rules=cascades,
    policies~,
    queries~,
  )

  { cfg, modules: [mod_main], }
}

///|
fn m02s3_make_queries(
  seed : Int32,
  step : Int32,
  cfg : M02S3SeedConfig,
  rng : M02S3Rng,
) -> Array[(String, @engine.QueryInput)] {
  // Rotate caller_id and access_token including None (NULL) to stress Kleene 3VL Not(OnlyBy) fail-closed!
  let caller_opt : String? = match (seed + step + rng.next_int(4)) % 4 {
    0 => Some("u_alice")
    1 => Some("u_bob")
    2 => Some("u_suspended")
    _ => None
  }
  let tok_params : Map[String, @driver.SqlValue] = match
    (seed + step + rng.next_int(4)) % 4 {
    0 => Map([("access_token", @driver.SqlValue::Text("tok_a"))])
    1 => Map([("access_token", @driver.SqlValue::Text("tok_other"))])
    2 => Map([("access_token", @driver.SqlValue::Null)])
    _ => Map([])
  }
  let q_doc_params : Map[String, @driver.SqlValue] = Map([])
  for k, v in tok_params {
    q_doc_params[k] = v
  }
  q_doc_params["title_prefix"] = if rng.next_bool() {
    @driver.SqlValue::Text("doc")
  } else {
    @driver.SqlValue::Text("h")
  }

  let q_parent_params : Map[String, @driver.SqlValue] = Map([])
  for k, v in tok_params {
    q_parent_params[k] = v
  }
  q_parent_params["min_items"] = @driver.SqlValue::Int(
    rng.next_int(3).to_int64(),
  )

  let cats_arr : Array[String] = match rng.next_int(3) {
    0 => ["alpha"]
    1 => ["alpha", "beta"]
    _ => ["beta", "gamma"]
  }

  let tok_alias_params : Map[String, @driver.SqlValue] = match
    (seed + step + rng.next_int(4)) % 4 {
    0 => Map([("tok_alias", @driver.SqlValue::Text("tok_a"))])
    1 => Map([("tok_alias", @driver.SqlValue::Text("tok_other"))])
    2 => Map([("tok_alias", @driver.SqlValue::Null)])
    _ => Map([])
  }
  let owner_f_val = if rng.next_bool() { "u_alice" } else { "u_bob" }

  let out : Array[(String, @engine.QueryInput)] = [
    (
      "q_doc_join_3vl",
      @engine.QueryInput::new(params=q_doc_params, caller_id=caller_opt),
    ),
    (
      "q_parent_rel",
      @engine.QueryInput::new(params=q_parent_params, caller_id=caller_opt),
    ),
    (
      "q_parent_onlyby_alias",
      @engine.QueryInput::new(params=tok_alias_params, caller_id=caller_opt),
    ),
    (
      "q_item_sel",
      @engine.QueryInput::new(
        array_params=Map([
          (
            "cats",
            @engine.ArrayParam::TextArray(ReadOnlyArray::from_array(cats_arr)),
          ),
        ]),
        caller_id=caller_opt,
      ),
    ),
    (
      "q_item_groupby",
      @engine.QueryInput::new(
        params=if seed % 2 == 0 {
          Map([("unused_grp_cp", @driver.SqlValue::Text("UNUSED"))])
        } else {
          Map([])
        },
        caller_id=caller_opt,
      ),
    ),
  ]
  if cfg.use_ext_dims {
    out.push(("q_note_policy", @engine.QueryInput::new(caller_id=caller_opt)))
    out.push(
      (
        "q_pdoc_vo_sibling",
        @engine.QueryInput::new(
          params=Map([
            ("owner_f", @driver.SqlValue::Text(owner_f_val)),
            ("fb_p", @driver.SqlValue::Text("FALLBACK_P")),
            ("dead_p", @driver.SqlValue::Text("DEAD_P")),
          ]),
          caller_id=caller_opt,
        ),
      ),
    )
  }
  if cfg.use_count_only_policy {
    out.push(
      (
        "q_doc_count_only",
        @engine.QueryInput::new(params=tok_params, caller_id=caller_opt),
      ),
    )
  }
  out
}

///|
fn m02s3_rand_dec(
  rng : M02S3Rng,
  allow_null~ : Bool = true,
) -> @driver.SqlValue {
  if allow_null && rng.next_int(4) == 0 {
    @driver.SqlValue::Null
  } else {
    let v = (rng.next_int(80) - 20) * 25
    @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(v),
      scale=2,
    )
  }
}

///|
fn m02s3_kp_has_cat(oracle : RefOracleDb, cat : String) -> Bool {
  match oracle.tables.get("r_kp") {
    Some(tbl) => {
      for _, row in tbl {
        match row.cols.get("cat") {
          Some(@driver.SqlValue::Text(c)) if c == cat => return true
          _ => ()
        }
      }
      false
    }
    None => false
  }
}

///|
/// Randomized full-syntax differential oracle test:
/// - Default 100 seeds in CI; set `AXIOM_DIFF_SEEDS=500` for milestone acceptance.
/// - Asserts 4-way equality after EVERY step and verifies every active write & read execution path
///   was genuinely hit via `Engine::executed_op_tag_counts()`.
async test "m02_s3_01_random_full_syntax_differential_oracle_pg" {
  let seed_start = m02s3_parse_seed_start()
  let total_seeds = m02s3_parse_seed_count()
  @driver.with_isolated_pg_db("m02_s3_diff", max_connections=4, async fn(
    driver,
  ) {
    let total_tags : Map[@sql_compiler.PlanOpTag, Int32] = Map([])
    let mut mixed_seg_both_hits : Int32 = 0
    let mut kp_delete_zero_hits : Int32 = 0
    let mut kp_revive_hits : Int32 = 0
    let mut multi_subject_seeds : Int32 = 0
    let mut multi_layer_cascade_seeds : Int32 = 0
    let mut count_only_seeds : Int32 = 0
    let mut not_islive_has_hits : Int32 = 0
    let mut projected_xtable_policy_hits : Int32 = 0
    let mut multi_refuse_hits : Int32 = 0
    let mut tied_shared_cascade_hits : Int32 = 0
    let mut f02_vo_sibling_hits : Int32 = 0
    let mut f02b_vo_inner_slot_hits : Int32 = 0
    let mut f03_f04_xtable_refuse_hits : Int32 = 0
    let mut f05_homog_dec_order_hits : Int32 = 0
    let mut f06_onlyby_alias_hits : Int32 = 0
    let mut total_steps_executed : Int32 = 0

    for seed_idx = 0; seed_idx < total_seeds; seed_idx = seed_idx + 1 {
      let seed = seed_start + seed_idx
      if seed_idx > 0 {
        let _ = @driver.DatabaseDriver::execute(
          driver,
          "DROP SCHEMA public CASCADE",
          [],
        )
        let _ = @driver.DatabaseDriver::execute(
          driver,
          "CREATE SCHEMA public",
          [],
        )
      }

      let rng = M02S3Rng::new(
        seed.reinterpret_as_uint() * 2654435761U + 1013904223U,
      )
      let gen = m02s3_generate_schema(seed, rng)
      let cfg = gen.cfg
      if cfg.multi_subject {
        multi_subject_seeds = multi_subject_seeds + 1
      }
      if cfg.use_3layer_cascade {
        multi_layer_cascade_seeds = multi_layer_cascade_seeds + 1
      }
      if cfg.use_count_only_policy {
        count_only_seeds = count_only_seeds + 1
      }

      let plan = @plan.compile_modules(gen.modules)
      let eng = @engine.Engine::open(driver, plan)
      let oracle = RefOracleDb::new(gen.modules) catch {
        err =>
          fail(
            "[seed=\{seed}] RefOracleDb::new failed: \{ref_oracle_err_str(err)}",
          )
      }

      let mut step : Int32 = 0
      let run_step = async fn(
        inter : String,
        input : @engine.DispatchInput,
        with_queries : Bool,
      ) -> Unit {
        step = step + 1
        total_steps_executed = total_steps_executed + 1
        let qs = if with_queries {
          f06_onlyby_alias_hits = f06_onlyby_alias_hits + 1
          if cfg.use_ext_dims {
            f02_vo_sibling_hits = f02_vo_sibling_hits + 1
            f02b_vo_inner_slot_hits = f02b_vo_inner_slot_hits + 1
          } else if seed % 2 == 0 {
            f02b_vo_inner_slot_hits = f02b_vo_inner_slot_hits + 1
          }
          m02s3_make_queries(seed, step, cfg, rng)
        } else {
          []
        }
        ref_run_and_verify_step(seed, step, eng, oracle, inter, input, qs)
      }

      // --- Seed base rows (users, targets, war/mix, parents, docs) ---
      run_step(
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_alice")),
            ("name", @driver.SqlValue::Text("Alice")),
            ("pin", @driver.SqlValue::Text("1111")),
            ("email", @driver.SqlValue::Text("a@ex.com")),
          ]),
        ),
        false,
      )
      run_step(
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_bob")),
            ("name", @driver.SqlValue::Text("Bob")),
            ("pin", @driver.SqlValue::Null),
            ("email", @driver.SqlValue::Text("b@ex.com")),
          ]),
        ),
        false,
      )
      run_step(
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_suspended")),
            ("name", @driver.SqlValue::Text("Susp")),
            ("pin", @driver.SqlValue::Null),
            ("email", @driver.SqlValue::Null),
          ]),
        ),
        false,
      )
      run_step(
        "suspend_user",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("u_suspended"))]),
        ),
        false,
      )
      if cfg.multi_subject {
        run_step(
          "seed_org_subj",
          @engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("org_1")),
              ("name", @driver.SqlValue::Text("OrgOne")),
              ("contact", @driver.SqlValue::Text("org@ex.com")),
            ]),
          ),
          false,
        )
      }
      run_step("seed_war_and_mix", @engine.DispatchInput::new(), false)
      if cfg.use_ext_dims {
        run_step("seed_ext_dims", @engine.DispatchInput::new(), false)
      }
      run_step(
        "add_target",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t1")),
            ("label", @driver.SqlValue::Text("T1_Init")),
            (
              "bonus",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(250),
                scale=2,
              ),
            ),
          ]),
        ),
        false,
      )
      run_step(
        "add_target",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t2")),
            ("label", @driver.SqlValue::Null),
            ("bonus", @driver.SqlValue::Null),
          ]),
        ),
        false,
      )
      run_step(
        "add_parent",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p1")),
            ("dept", @driver.SqlValue::Text("eng")),
            ("label", @driver.SqlValue::Text("P1_Lbl")),
            ("owner_id", @driver.SqlValue::Text("u_alice")),
            ("access_token", @driver.SqlValue::Text("tok_a")),
          ]),
          caller_id=Some("u_alice"),
        ),
        false,
      )
      run_step(
        "add_parent",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p2")),
            ("dept", @driver.SqlValue::Text("ops")),
            ("label", @driver.SqlValue::Null),
            ("owner_id", @driver.SqlValue::Text("u_bob")),
            ("access_token", @driver.SqlValue::Null),
          ]),
          caller_id=Some("u_bob"),
        ),
        false,
      )
      run_step(
        "add_doc",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("d1")),
            ("author_id", @driver.SqlValue::Text("u_alice")),
            ("reviewer_id", @driver.SqlValue::Text("u_bob")),
            ("access_token", @driver.SqlValue::Text("tok_a")),
            ("title", @driver.SqlValue::Text("doc_alpha")),
            ("parent_id", @driver.SqlValue::Text("p1")),
            ("internal_secret", @driver.SqlValue::Text("sec_1")),
          ]),
          caller_id=Some("u_alice"),
        ),
        true,
      )
      // Deliberate NeqCols / SymmetricUnique / hidden-title exercise
      let d2_reviewer : @driver.SqlValue = match seed % 3 {
        0 => @driver.SqlValue::Text("u_alice") // NeqCols violation -> rollback!
        1 => @driver.SqlValue::Text("u_bob") // SymmetricUnique test (with author=u_bob, reviewer=u_alice below)
        _ => @driver.SqlValue::Null
      }
      run_step(
        "add_doc",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("d2")),
            ("author_id", @driver.SqlValue::Text("u_alice")),
            ("reviewer_id", d2_reviewer),
            ("access_token", @driver.SqlValue::Null),
            (
              "title",
              @driver.SqlValue::Text(
                if seed % 2 == 0 {
                  "hidden"
                } else {
                  "doc_beta"
                },
              ),
            ),
            ("parent_id", @driver.SqlValue::Text("p2")),
            ("internal_secret", @driver.SqlValue::Null),
          ]),
          caller_id=Some("u_bob"),
        ),
        true,
      )
      // SymmetricUnique mirror check: author=u_bob, reviewer=u_alice collides with d1 (author=u_alice, reviewer=u_bob)!
      run_step(
        "add_doc",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("d3")),
            ("author_id", @driver.SqlValue::Text("u_bob")),
            (
              "reviewer_id",
              if seed % 2 == 0 {
                @driver.SqlValue::Text("u_alice")
              } else {
                @driver.SqlValue::Null
              },
            ),
            ("access_token", @driver.SqlValue::Text("tok_other")),
            ("title", @driver.SqlValue::Text("doc_gamma")),
            ("parent_id", @driver.SqlValue::Null),
            ("internal_secret", @driver.SqlValue::Null),
          ]),
          caller_id=Some("u_bob"),
        ),
        true,
      )

      // --- Exercise 4 expanded dimensions (`M-02-S2` `REQ-08`) ---
      if cfg.use_ext_dims {
        // Dim 1: Plan 2A `Not(Has)` / `Not(IsLiveEntity)` anonymous & banned caller rejection
        let denied_caller : String? = if seed / 2 % 2 == 0 {
          None
        } else {
          Some("u_bob")
        }
        run_step(
          "add_note",
          @engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("n_denied")),
              ("reviewer_id", @driver.SqlValue::Null),
              ("tag", @driver.SqlValue::Text("open")),
            ]),
            caller_id=denied_caller,
          ),
          false,
        )
        not_islive_has_hits = not_islive_has_hits + 1

        // Dim 1 + 2: Authenticated non-banned caller `u_alice` succeeds despite `b_null` dirty NULL row,
        // exercising nullable FK `Not(IsLive*)` + cross-table `PolicySpec` inside `OutcomeSpec::Projected(r_note)`!
        let note_rev_val : @driver.SqlValue = match seed % 3 {
          0 => @driver.SqlValue::Null
          1 => @driver.SqlValue::Text("u_suspended")
          _ => @driver.SqlValue::Text("u_alice")
        }
        let note_tag_val : String = match seed % 3 {
          0 => "open"
          1 => "team"
          _ => "closed"
        }
        run_step(
          "add_note",
          @engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("n1")),
              ("reviewer_id", note_rev_val),
              ("tag", @driver.SqlValue::Text(note_tag_val)),
            ]),
            caller_id=Some("u_alice"),
          ),
          false,
        )
        not_islive_has_hits = not_islive_has_hits + 1
        projected_xtable_policy_hits = projected_xtable_policy_hits + 1

        // Dim 3: Same-layer multi-declaration simultaneous Refuse (including on_zero_match_refuse)
        run_step(
          "run_multi_refuse_compete",
          @engine.DispatchInput::new(),
          false,
        )
        multi_refuse_hits = multi_refuse_hits + 1

        // Dim 5 (`F-03` & `F-04`): Cross-table multi-segment refusal arbitration
        run_step(
          "run_xtable_refuse_compete",
          @engine.DispatchInput::new(),
          false,
        )
        f03_f04_xtable_refuse_hits = f03_f04_xtable_refuse_hits + 1

        // Dim 4: Tied SharedTransition cascade convergence + verify exact `_reached_cause` execution order
        run_step("run_tied_shared_cascade", @engine.DispatchInput::new(), false)
        let tie_rows = @driver.DatabaseDriver::query(
          driver,
          "SELECT \"cause_name\", \"cause_pk\" FROM \"_Change_\" WHERE \"entity\" = 'r_tie_tgt' AND \"col_name\" = '_reached_cause' ORDER BY \"seq\" ASC",
          [],
        )
        let tie_n = tie_rows.length()
        let tt_cnt = oracle.tables["r_tie_tgt"].length()
        let ts_cnt = oracle.tables["r_tie_src"].length()
        assert_eq(
          tie_n,
          2,
          msg="[seed=\{seed}] expected 2 _reached_cause rows for tied SharedTransition, got=\{tie_n} r_tie_tgt=\{tt_cnt} r_tie_src=\{ts_cnt}",
        )
        let exp_first_cname = match seed % 3 {
          0 => "c_tie_d1"
          1 => "c_tie_alpha_long"
          _ => "c_tie_some"
        }
        assert_eq(
          tie_rows[0].get("cause_name"),
          Some(@driver.SqlValue::Text(exp_first_cname)),
          msg="[seed=\{seed}] tied SharedTransition causal winner mismatch",
        )
        assert_eq(
          tie_rows[0].get("cause_pk"),
          Some(@driver.SqlValue::Text("ts_z")),
          msg="[seed=\{seed}] tied SharedTransition causal winner pk mismatch",
        )
        tied_shared_cascade_hits = tied_shared_cascade_hits + 1
      }

      // --- Exercise Mode A (CrossTableWarSiblingCteTag) & Mode B (MixedFoldSetSinglePublishTag) ---
      let mode_a_delta : Int64 = if cfg.mode_a_variant == 1 && seed % 2 == 0 {
        -60L // triggers Branch Refuse in Mode A
      } else if cfg.mode_a_variant == 3 && seed % 2 == 0 {
        -200L // triggers CheckConstraint rollback in Mode A
      } else {
        (rng.next_int(15) - 5).to_int64()
      }
      let mode_a_flag : @driver.SqlValue = match rng.next_int(3) {
        0 => @driver.SqlValue::Bool(true)
        1 => @driver.SqlValue::Bool(false)
        _ => @driver.SqlValue::Null // 3VL NULL condition in Mode A Branch!
      }
      run_step(
        "run_mode_a_war",
        @engine.DispatchInput::new(
          params=Map([
            ("flag", mode_a_flag),
            ("delta", @driver.SqlValue::Int(mode_a_delta)),
          ]),
        ),
        false,
      )
      let ord_dec_unscaled : Int32 = match rng.next_int(3) {
        0 => 450 // 4.50 < prio(5)
        1 => 500 // 5.00 == prio(5)
        _ => 550 // 5.50 > prio(5)
      }
      run_step(
        "run_mode_b_mix",
        @engine.DispatchInput::new(
          params=Map([
            ("d1", @driver.SqlValue::Int((rng.next_int(10) + 1).to_int64())),
            ("d2", @driver.SqlValue::Int((rng.next_int(7) + 1).to_int64())),
            ("tag", @driver.SqlValue::Text("mb_\{seed}")),
            ("ord1", @driver.SqlValue::Int(rng.next_int(5).to_int64())),
            ("ord2", @driver.SqlValue::Int(rng.next_int(5).to_int64())),
            (
              "ord_dec",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(ord_dec_unscaled),
                scale=2,
              ),
            ),
          ]),
        ),
        false,
      )
      if cfg.mode_b_order_kind == 3 {
        f05_homog_dec_order_hits = f05_homog_dec_order_hits + 1
      }

      // --- Randomized stateful workload (items, Lookup, KP delete-zero & revival, KeyOrBorn, Mixed Segment, Cascades, Gates) ---
      let live_items : Array[String] = []
      let mut item_seq : Int32 = 0
      let mut kv_created = false

      for k = 0; k < 10; k = k + 1 {
        // Ensure key paths occur reliably while keeping rich random ordering across seeds
        let op : Int32 = if k == 0 || k == 1 {
          0 // birth items (creates KP rows, triggers auto-sub when 3-layer enabled)
        } else if k == 2 {
          1 // KeyOrBorn on_born + on_existing
        } else if k == 3 {
          2 // Mixed segment (Mode D + Mode C in same layer)
        } else if k == 4 {
          3 // Delete item (triggers KP delete-zero & #70 UpdatedVersion==0L)
        } else if k == 5 {
          0 // Re-birth item (triggers KP revival)
        } else {
          rng.next_int(9)
        }

        match op {
          0 => {
            item_seq = item_seq + 1
            let iid = "it_\{seed}_\{item_seq}"
            let pid = if rng.next_int(3) == 0 { "p2" } else { "p1" }
            let tid : @driver.SqlValue = match rng.next_int(3) {
              0 => @driver.SqlValue::Text("t1")
              1 => @driver.SqlValue::Text("t2")
              _ => @driver.SqlValue::Null
            }
            let cat = if k == 0 || k == 5 {
              "alpha"
            } else if rng.next_bool() {
              "beta"
            } else {
              "gamma"
            }
            let code : @driver.SqlValue = if item_seq == 2 && seed % 2 == 0 {
              // Deliberate duplicate code for UniqueCols / PartialUnique test
              @driver.SqlValue::Text("C_\{seed}_1")
            } else if rng.next_int(3) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Text("C_\{seed}_\{item_seq}")
            }
            let amt : @driver.SqlValue = if item_seq == 3 && seed % 4 == 0 {
              // Deliberate CheckConstraint violation (< -500.00)
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(-60000),
                scale=2,
              )
            } else {
              m02s3_rand_dec(rng)
            }
            let wt : @driver.SqlValue = if rng.next_int(4) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Int((rng.next_int(7) - 2).to_int64())
            }
            let rank : @driver.SqlValue = if rng.next_int(4) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Int(rng.next_int(12).to_int64())
            }
            let ok : @driver.SqlValue = match rng.next_int(3) {
              0 => @driver.SqlValue::Null
              1 => @driver.SqlValue::Bool(true)
              _ => @driver.SqlValue::Bool(false)
            }
            let caller_opt : String? = if k == 6 && seed % 3 == 0 {
              Some("u_suspended") // exercises caller_policy / caller_guards refusal
            } else if k == 7 && seed % 5 == 0 {
              None
            } else {
              Some("u_alice")
            }
            let kp_had_alpha = m02s3_kp_has_cat(oracle, "alpha")
            let prev_len = oracle.tables["r_item"].length()
            run_step(
              "add_item",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(iid)),
                  ("parent_id", @driver.SqlValue::Text(pid)),
                  ("target_id", tid),
                  ("cat", @driver.SqlValue::Text(cat)),
                  ("code", code),
                  ("amt", amt),
                  ("wt", wt),
                  ("rank", rank),
                  ("ok", ok),
                  ("note", @driver.SqlValue::Text("note_\{item_seq}")),
                ]),
                caller_id=caller_opt,
              ),
              k % 2 == 0,
            )
            if oracle.tables["r_item"].length() > prev_len {
              live_items.push(iid)
            }
            if !kp_had_alpha && m02s3_kp_has_cat(oracle, "alpha") && k >= 5 {
              kp_revive_hits = kp_revive_hits + 1
            }
          }
          1 => {
            // KeyOrBornBranch: first call hits on_born, second hits on_existing (with Skip/Patch + self-cascade)
            let v1_a : @driver.SqlValue = if rng.next_bool() {
              @driver.SqlValue::Int(10L)
            } else {
              @driver.SqlValue::Null
            }
            run_step(
              "upsert_kv",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text("kv1")),
                  ("v1", v1_a),
                  ("v2", @driver.SqlValue::Int(50L)),
                ]),
              ),
              false,
            )
            kv_created = true
            let v2_b : Int64 = if seed % 4 == 0 { -999L } else { 75L }
            run_step(
              "upsert_kv",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text("kv1")),
                  (
                    "v1",
                    if rng.next_bool() {
                      @driver.SqlValue::Int(5L)
                    } else {
                      @driver.SqlValue::Null
                    },
                  ),
                  ("v2", @driver.SqlValue::Int(v2_b)),
                ]),
              ),
              false,
            )
          }
          2 => {
            if !kv_created {
              run_step(
                "upsert_kv",
                @engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("kv1")),
                    ("v1", @driver.SqlValue::Int(1L)),
                    ("v2", @driver.SqlValue::Int(2L)),
                  ]),
                ),
                false,
              )
              kv_created = true
            }
            let pre_d = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
            )
            let pre_c = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
            )
            let do_refuse = seed % 7 == 0 && k == 3
            run_step(
              "run_mixed_segment_d_and_c",
              @engine.DispatchInput::new(
                params=Map([
                  ("kv_id", @driver.SqlValue::Text("kv1")),
                  (
                    "d1",
                    if rng.next_bool() {
                      @driver.SqlValue::Null
                    } else {
                      @driver.SqlValue::Int(4L)
                    },
                  ),
                  ("d2", @driver.SqlValue::Int(3L)),
                  ("refuse_me", @driver.SqlValue::Bool(do_refuse)),
                  ("note", @driver.SqlValue::Text("mix_\{seed}_\{k}")),
                ]),
              ),
              false,
            )
            let post_d = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
            )
            let post_c = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
            )
            if !do_refuse && post_d > pre_d && post_c > pre_c {
              mixed_seg_both_hits = mixed_seg_both_hits + 1
            }
          }
          3 =>
            if live_items.length() > 0 {
              // Pick first live item (often cat="alpha") and delete it + its subs
              let idx = if k == 4 {
                0
              } else {
                rng.next_int(live_items.length())
              }
              let iid = live_items[idx]
              let kp_before = oracle.tables["r_kp"].length()
              run_step(
                "delete_item_tree",
                @engine.DispatchInput::new(
                  params=Map([("id", @driver.SqlValue::Text(iid))]),
                ),
                true,
              )
              if oracle.tables["r_kp"].length() < kp_before {
                kp_delete_zero_hits = kp_delete_zero_hits + 1
              }
            }
          4 => {
            // Update Lookup target `r_target` (triggers IvmLookupReverseRefresh + chained SameRowScalar + GroupAgg!)
            let tid = if rng.next_bool() { "t1" } else { "t2" }
            let new_lbl = if rng.next_int(3) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Text("T_Upd_\{seed}_\{k}")
            }
            run_step(
              "edit_target",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(tid)),
                  ("label", new_lbl),
                  ("bonus", m02s3_rand_dec(rng)),
                ]),
              ),
              true,
            )
          }
          5 =>
            if live_items.length() > 0 {
              // Edit item: pointer switch (t1/t2/NULL), Branch Refuse/Skip, or missing-id on_zero_match_refuse
              let use_missing = seed % 5 == 0 && k == 7
              let iid = if use_missing {
                "no_such_item"
              } else {
                live_items[rng.next_int(live_items.length())]
              }
              let wt_v : @driver.SqlValue = match rng.next_int(5) {
                0 => @driver.SqlValue::Int(-200L) // Branch Refuse
                1 => @driver.SqlValue::Int(-50L) // Branch Skip
                2 => @driver.SqlValue::Null
                _ => @driver.SqlValue::Int((rng.next_int(8) + 1).to_int64())
              }
              let new_tid : @driver.SqlValue = match rng.next_int(3) {
                0 => @driver.SqlValue::Text("t1")
                1 => @driver.SqlValue::Text("t2")
                _ => @driver.SqlValue::Null
              }
              run_step(
                "edit_item",
                @engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text(iid)),
                    ("target_id", new_tid),
                    ("amt", m02s3_rand_dec(rng)),
                    ("wt", wt_v),
                    ("rank", @driver.SqlValue::Int(rng.next_int(15).to_int64())),
                    ("ok", @driver.SqlValue::Bool(rng.next_bool())),
                    ("note", @driver.SqlValue::Text("ed_\{k}")),
                  ]),
                ),
                false,
              )
            }
          6 =>
            // Direct close parent (tests GateDecl refusal or pass on p1/p2)
            run_step(
              "direct_close_parent",
              @engine.DispatchInput::new(
                params=Map([
                  (
                    "id",
                    @driver.SqlValue::Text(
                      if rng.next_bool() {
                        "p1"
                      } else {
                        "p2"
                      },
                    ),
                  ),
                ]),
              ),
              false,
            )
          7 =>
            // Update parent label (affects LEFT JOIN query) or cancel item
            if rng.next_bool() {
              run_step(
                "edit_parent_label",
                @engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("p1")),
                    (
                      "label",
                      if rng.next_bool() {
                        @driver.SqlValue::Text("PL_\{seed}_\{k}")
                      } else {
                        @driver.SqlValue::Null
                      },
                    ),
                  ]),
                ),
                true,
              )
            } else if live_items.length() > 0 {
              let iid = live_items[rng.next_int(live_items.length())]
              run_step(
                "cancel_item",
                @engine.DispatchInput::new(
                  params=Map([("id", @driver.SqlValue::Text(iid))]),
                ),
                false,
              )
            }
          _ =>
            // Multi-layer cascade close (`p1` entering `closing` -> lock items -> finalize subs + bump parent + self finish close + GateDecl)
            run_step(
              "close_parent_cascade",
              @engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text("p1"))]),
              ),
              true,
            )
        }
      }

      // Guarantee multi-layer cascade close + final full read query check on every seed
      run_step(
        "close_parent_cascade",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("p1"))]),
        ),
        true,
      )

      // Accumulate Engine::executed_op_tag_counts() across all seeds
      for pair in eng.executed_op_tag_counts() {
        let prev = total_tags.get(pair.0).unwrap_or(0)
        total_tags[pair.0] = prev + pair.1
      }
    }

    let mode_a_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag)
      .unwrap_or(0)
    let mode_b_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag)
      .unwrap_or(0)
    let mode_c_birth_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::SetBirthWithChangeTag)
      .unwrap_or(0)
    let mode_c_upd_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::SetUpdateWithChangeTag)
      .unwrap_or(0)
    let mode_c_del_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::SetDeleteWithChangeTag)
      .unwrap_or(0)
    let mode_d_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag)
      .unwrap_or(0)
    let read_sel_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::ReadQuerySelectTag)
      .unwrap_or(0)
    let read_grp_cnt = total_tags
      .get(@sql_compiler.PlanOpTag::ReadQueryGroupByTag)
      .unwrap_or(0)
    let kp_del_zero_tag = total_tags
      .get(@sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag)
      .unwrap_or(0)
    let lookup_rev_tag = total_tags
      .get(@sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag)
      .unwrap_or(0)
    let ext_ref_tag = total_tags
      .get(@sql_compiler.PlanOpTag::IvmExtremumRefreshTag)
      .unwrap_or(0)

    println(
      "M02-S3 diff_oracle summary: seed_start=\{seed_start} seeds=\{total_seeds} steps=\{total_steps_executed} modeA=\{mode_a_cnt} modeB=\{mode_b_cnt} modeC_birth=\{mode_c_birth_cnt} modeC_upd=\{mode_c_upd_cnt} modeC_del=\{mode_c_del_cnt} modeD=\{mode_d_cnt} mixed_seg_both=\{mixed_seg_both_hits} read_sel=\{read_sel_cnt} read_grp=\{read_grp_cnt} kp_del_zero_tag=\{kp_del_zero_tag} kp_del_zero_hits=\{kp_delete_zero_hits} kp_revive_hits=\{kp_revive_hits} lookup_rev=\{lookup_rev_tag} extremum_ref=\{ext_ref_tag} multi_subj_seeds=\{multi_subject_seeds} multi_layer_seeds=\{multi_layer_cascade_seeds} count_only_seeds=\{count_only_seeds} not_islive_has=\{not_islive_has_hits} projected_xtable_pol=\{projected_xtable_policy_hits} multi_refuse=\{multi_refuse_hits} tied_shared_cascade=\{tied_shared_cascade_hits} f02_vo_sibling=\{f02_vo_sibling_hits} f02b_vo_inner_slot=\{f02b_vo_inner_slot_hits} f03_f04_xtable_refuse=\{f03_f04_xtable_refuse_hits} f05_homog_dec_order=\{f05_homog_dec_order_hits} f06_onlyby_alias=\{f06_onlyby_alias_hits}",
    )

    // Strict assertions: every active write & read execution path MUST have hit count > 0
    assert_true(
      mode_a_cnt > 0,
      msg="expected Mode A CrossTableWarSiblingCteTag > 0",
    )
    assert_true(
      mode_b_cnt > 0,
      msg="expected Mode B MixedFoldSetSinglePublishTag > 0",
    )
    assert_true(
      mode_c_birth_cnt > 0,
      msg="expected Mode C SetBirthWithChangeTag > 0",
    )
    assert_true(
      mode_c_upd_cnt > 0,
      msg="expected Mode C SetUpdateWithChangeTag > 0",
    )
    assert_true(
      mode_c_del_cnt > 0,
      msg="expected Mode C SetDeleteWithChangeTag > 0",
    )
    assert_true(
      mode_d_cnt > 0,
      msg="expected Mode D FoldWriteBackWithChangeTag > 0",
    )
    assert_true(
      mixed_seg_both_hits > 0,
      msg="expected mixed segment hitting both Mode D and Mode C > 0",
    )
    assert_true(read_sel_cnt > 0, msg="expected ReadQuerySelectTag > 0")
    assert_true(read_grp_cnt > 0, msg="expected ReadQueryGroupByTag > 0")
    assert_true(
      kp_del_zero_tag > 0 && kp_delete_zero_hits > 0,
      msg="expected IvmKeyedProjectionDeleteZeroTag and kp_delete_zero_hits > 0",
    )
    assert_true(kp_revive_hits > 0, msg="expected kp_revive_hits > 0")
    assert_true(
      lookup_rev_tag > 0,
      msg="expected IvmLookupReverseRefreshTag > 0",
    )
    assert_true(ext_ref_tag > 0, msg="expected IvmExtremumRefreshTag > 0")
    assert_true(multi_subject_seeds > 0, msg="expected multi_subject_seeds > 0")
    assert_true(
      multi_layer_cascade_seeds > 0,
      msg="expected multi_layer_cascade_seeds > 0",
    )
    assert_true(count_only_seeds > 0, msg="expected count_only_seeds > 0")
    assert_true(not_islive_has_hits > 0, msg="expected not_islive_has_hits > 0")
    assert_true(
      projected_xtable_policy_hits > 0,
      msg="expected projected_xtable_policy_hits > 0",
    )
    assert_true(multi_refuse_hits > 0, msg="expected multi_refuse_hits > 0")
    assert_true(
      tied_shared_cascade_hits > 0,
      msg="expected tied_shared_cascade_hits > 0",
    )
    assert_true(f02_vo_sibling_hits > 0, msg="expected f02_vo_sibling_hits > 0")
    assert_true(
      f02b_vo_inner_slot_hits > 0,
      msg="expected f02b_vo_inner_slot_hits > 0",
    )
    assert_true(
      f03_f04_xtable_refuse_hits > 0,
      msg="expected f03_f04_xtable_refuse_hits > 0",
    )
    assert_true(
      f05_homog_dec_order_hits > 0,
      msg="expected f05_homog_dec_order_hits > 0",
    )
    assert_true(
      f06_onlyby_alias_hits > 0,
      msg="expected f06_onlyby_alias_hits > 0",
    )
  })
}

///|
priv enum M02S3RegDoc {
  W
}

///|
priv enum M02S3RegOpen {
  W
}

///|
priv enum M02S3RegTgt {
  W
}

///|
priv enum M02S3RegPar {
  W
}

///|
priv enum M02S3RegItm {
  W
}

///|
/// Dedicated regression test locking the three genuine production engine defects discovered
/// during `M-02-S3` (`R-05`):
/// 1. `CountOnly` row-policy isolation & unused parameter binding (`08P01`):
///    - On an entity with `Allow(owner == CallerId)` + `CountOnly(AllowAll)` + `OnlyToExclude`,
///      `OutcomeSpec::Projected` and row-returning `QuerySpec` MUST enforce `Allow` (never
///      bypassed by `CountOnly(AllowAll)`) and never fail with PG `08P01`, while scalar
///      `CountAll` honors `CountOnly(AllowAll)`.
///    - On an entity with `Allow(owner == CallerId)` + `Allow(AllowAll)`, neither
///      `OutcomeSpec::Projected` nor `QuerySpec` fails with PG `08P01` unused parameter errors.
/// 2. Transitive `Lookup` dependency inside `SameRowScalar` aggregated by `GroupAggregate`:
///    - `expr_safe_for_set_ivm` must recurse into `SameRowScalar` expressions so updating or
///      deleting a source row without changing `pointer_fk` never emits `u.<lookup_col>` (`42703`).
/// 3. Mode D `compute_fold_entity_scopes` missing `deletes_row`:
///    - Deleting a source row whose `SameRowScalar` depends on `Lookup` must populate
///      `scope_written_cols` so `Lookup` target tables are loaded into `s0` and delete deltas
///      subtract the exact derived value (`25.00 -> 0.00`, not `25.00 -> 5.00`).
async test "m02_s3_02_r05_engine_findings_regression_pg" {
  @driver.with_isolated_pg_db("m02_s3_r05_reg", max_connections=2, async fn(
    driver,
  ) {
    let (auth_d, _, (d_owner, d_title)) = @ontology.define_entity(
      M02S3RegDoc::W,
      "reg_doc",
      fn(m) { (m.fact_string("owner_id"), m.registered_string("title")) },
    )
    let (auth_o, _, (o_owner, o_title)) = @ontology.define_entity(
      M02S3RegOpen::W,
      "reg_open",
      fn(m) { (m.fact_string("owner_id"), m.registered_string("title")) },
    )
    let (auth_t, ent_t, t_bonus) = @ontology.define_entity(
      M02S3RegTgt::W,
      "reg_tgt",
      fn(m) {
        m.registered_decimal("bonus", precision=18, scale=2, nullable=true)
      },
    )
    let (auth_p, ent_p, p_sum) = @ontology.define_entity(
      M02S3RegPar::W,
      "reg_par",
      fn(m) { m.derived_decimal("amt_sum", precision=18, scale=2) },
    )
    let (auth_i, _, (i_pid, i_tid, i_amt, i_tbonus, i_eff)) = @ontology.define_entity(
      M02S3RegItm::W,
      "reg_itm",
      fn(m) {
        let pid = m.fact_ref(ent_p, "parent_id")
        let tid = m.registered_ref(ent_t, "target_id", nullable=true)
        let amt = m.registered_decimal(
          "amt",
          precision=18,
          scale=2,
          nullable=true,
        )
        let tb = m.derived_decimal(
          "target_bonus",
          precision=18,
          scale=2,
          nullable=true,
        )
        let eff = m.derived_decimal("eff_amt", precision=18, scale=2)
        (pid, tid, amt, tb, eff)
      },
    )

    let spec_p = auth_p.build_spec(derived=[
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="reg_itm",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("parent_id"),
          ]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(i_eff)),
          filter=None,
        ),
      ),
    ])
    let spec_i = auth_i.build_spec(
      foreign_keys=[
        {
          name: "fk_reg_i_p",
          child_fk_col: "parent_id",
          target_entity: "reg_par",
          parent_ref_col: "id",
        },
        {
          name: "fk_reg_i_t",
          child_fk_col: "target_id",
          target_entity: "reg_tgt",
          parent_ref_col: "id",
        },
      ],
      derived=[
        auth_i.define_derived(
          i_tbonus,
          @ontology.DerivedDef::Lookup(
            pointer_fk=@ontology.FkPair::new("target_id"),
            target_entity="reg_tgt",
            target_col="bonus",
          ),
        ),
        auth_i.define_derived(
          i_eff,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Coalesce,
                @ontology.field_expr(i_amt),
                @ontology.Expr::LitDecimal(unscaled="0", scale=2),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Coalesce,
                @ontology.field_expr(i_tbonus),
                @ontology.Expr::LitDecimal(unscaled="0", scale=2),
              ),
            ),
          ),
        ),
      ],
    )

    let b_d = auth_d.export_birth(
      "b_reg_doc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      ]),
    )
    let b_o = auth_o.export_birth(
      "b_reg_open",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_o, o_title, @ontology.Expr::Param("title")),
      ]),
    )
    let b_t = auth_t.export_birth(
      "b_reg_tgt",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_bonus, @ontology.Expr::Param("bonus")),
      ]),
    )
    let b_p = auth_p.export_birth("b_reg_par", body=@ontology.patch_stmt([]))
    let b_i = auth_i.export_birth(
      "b_reg_itm",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_pid, @ontology.Expr::Param("parent_id")),
        @ontology.birth_set(auth_i, i_tid, @ontology.Expr::Param("target_id")),
        @ontology.birth_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
      ]),
    )
    let tr_i_amt = auth_i.export_transition(
      "tr_reg_itm_amt",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
      ]),
    )
    let tr_i_del = auth_i.export_transition(
      "tr_reg_itm_del",
      body=@ontology.delete_stmt(auth_i),
    )

    let mod = @ontology.SchemaModule::new(
      "m02_s3_r05_reg",
      entities=[
        auth_d.build_spec(),
        auth_o.build_spec(),
        auth_t.build_spec(),
        spec_p,
        spec_i,
      ],
      policies=[
        // Entity 1: Allow(owner==CallerId) + CountOnly(AllowAll) + OnlyToExclude(hidden)
        @ontology.PolicySpec::new(
          name="pol_d_owner",
          entity="reg_doc",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(d_owner),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_d_count_only",
          entity="reg_doc",
          mode=@ontology.PolicyMode::CountOnly,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_d_excl_hidden",
          entity="reg_doc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(d_title),
              @ontology.Expr::LitString("hidden"),
            ),
          ),
        ),
        // Entity 2: Allow(owner==CallerId) + Allow(AllowAll) -> unconditional allow must not leak $2!
        @ontology.PolicySpec::new(
          name="pol_o_owner",
          entity="reg_open",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(o_owner),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_o_all",
          entity="reg_open",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_doc_rows",
          entity="reg_doc",
          projections=[
            @ontology.project_field(d_owner),
            @ontology.project_field(d_title),
          ],
          order_by=[("title", @ontology.SortDir::AscNullsFirst)],
        ),
        @ontology.QuerySpec::new(name="q_doc_count", entity="reg_doc", aggregates=[
          @ontology.QueryAggCol::new(
            output_name="cnt",
            op=@ontology.QueryAggOp::CountAll,
          ),
        ]),
        @ontology.QuerySpec::new(name="q_open_rows", entity="reg_open", projections=[
          @ontology.project_field(o_owner),
          @ontology.project_field(o_title),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_doc",
          params=[
            m02s3_param("id", @ontology.ColumnValueType::Text),
            m02s3_param("owner_id", @ontology.ColumnValueType::Text),
            m02s3_param("title", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_d",
              b_d,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="reg_doc",
            cols=ReadOnlyArray::from_array([
              @ontology.project_field(d_owner),
              @ontology.project_field(d_title),
            ]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "add_open",
          params=[
            m02s3_param("id", @ontology.ColumnValueType::Text),
            m02s3_param("owner_id", @ontology.ColumnValueType::Text),
            m02s3_param("title", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_o",
              b_o,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="reg_open",
            cols=ReadOnlyArray::from_array([
              @ontology.project_field(o_owner),
              @ontology.project_field(o_title),
            ]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "add_tgt",
          params=[
            m02s3_param("id", @ontology.ColumnValueType::Text),
            m02s3_param(
              "bonus",
              @ontology.ColumnValueType::Decimal(precision=18, scale=2),
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_t",
              b_t,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_par",
          params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_p",
              b_p,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_itm",
          params=[
            m02s3_param("id", @ontology.ColumnValueType::Text),
            m02s3_param("parent_id", @ontology.ColumnValueType::Text),
            m02s3_param(
              "target_id",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
            m02s3_param(
              "amt",
              @ontology.ColumnValueType::Decimal(precision=18, scale=2),
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_i",
              b_i,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_itm_amt_only",
          params=[
            m02s3_param("id", @ontology.ColumnValueType::Text),
            m02s3_param(
              "amt",
              @ontology.ColumnValueType::Decimal(precision=18, scale=2),
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "a_u_i",
              tr_i_amt,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "del_itm",
          params=[m02s3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_del_i",
              tr_i_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)

    // 1a. OutcomeSpec::Projected on `reg_doc` must NOT fail with 08P01 AND must enforce owner policy!
    let r_alice = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("title", @driver.SqlValue::Text("doc1")),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_alice.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) =>
        assert_eq(rows.length(), 1)
      _ => fail("expected Projected outcome for alice")
    }
    let r_bob_on_alice = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("owner_id", @driver.SqlValue::Text("bob")),
          ("title", @driver.SqlValue::Text("doc2")),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_bob_on_alice.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) =>
        // CountOnly(AllowAll) MUST NOT bypass Allow(owner==CallerId) in OutcomeSpec::Projected!
        assert_eq(rows.length(), 0)
      _ => fail("expected empty Projected outcome for non-owner caller")
    }
    let _ = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d3")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("title", @driver.SqlValue::Text("hidden")),
        ]),
        caller_id=Some("alice"),
      ),
    )

    // 1b. Row-returning query must ONLY see caller's own non-hidden doc; scalar CountAll sees all 2 non-hidden docs!
    let q_alice = eng.query(
      "q_doc_rows",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(q_alice.rows.length(), 1)
    let q_anon = eng.query("q_doc_rows", input=@engine.QueryInput::new())
    assert_eq(q_anon.rows.length(), 0)
    let q_cnt_anon = eng.query("q_doc_count", input=@engine.QueryInput::new())
    assert_eq(q_cnt_anon.rows.length(), 1)
    assert_eq(q_cnt_anon.rows[0][0].1, @driver.SqlValue::Int(2L))

    // 1c. Unconditional Allow alongside parameterized Allow must NOT crash with 08P01!
    let r_open = eng.dispatch(
      "add_open",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("title", @driver.SqlValue::Text("pub")),
        ]),
        caller_id=Some("bob"),
      ),
    )
    match r_open.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) =>
        assert_eq(rows.length(), 1)
      _ => fail("expected Projected outcome for reg_open")
    }
    let q_open = eng.query(
      "q_open_rows",
      input=@engine.QueryInput::new(caller_id=Some("bob")),
    )
    assert_eq(q_open.rows.length(), 1)

    // 2. Transitive Lookup through SameRowScalar into GroupAggregate must NOT emit `u.target_bonus` (42703)!
    let _ = eng.dispatch(
      "add_tgt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          (
            "bonus",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(500),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_par",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("p1"))]),
      ),
    )
    let _ = eng.dispatch(
      "add_itm",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i1")),
          ("parent_id", @driver.SqlValue::Text("p1")),
          ("target_id", @driver.SqlValue::Text("t1")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(1000),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    // Update amt WITHOUT touching target_id -> previously crashed with `42703: column u.target_bonus does not exist`!
    let _ = eng.dispatch(
      "upd_itm_amt_only",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i1")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(2000),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    let p_rows_1 = eng.read_table("reg_par")
    let i_rows_1 = eng.read_table("reg_itm")
    assert_eq(p_rows_1.length(), 1)
    let got_sum_1 = p_rows_1[0].get("amt_sum").unwrap()
    let got_eff_1 = i_rows_1[0].get("eff_amt").unwrap_or(@driver.SqlValue::Null)
    let got_tb_1 = i_rows_1[0]
      .get("target_bonus")
      .unwrap_or(@driver.SqlValue::Null)
    assert_true(
      ref_values_equal(
        got_sum_1,
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(2500),
          scale=2,
        ),
      ),
      msg="expected reg_par.amt_sum=25.00, got \{ref_val_debug(got_sum_1)}; item eff_amt=\{ref_val_debug(got_eff_1)} target_bonus=\{ref_val_debug(got_tb_1)}",
    )
    // Delete item -> previously also crashed with `42703: column u.target_bonus does not exist`!
    let _ = eng.dispatch(
      "del_itm",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("i1"))]),
      ),
    )
    let p_rows_2 = eng.read_table("reg_par")
    assert_true(
      ref_values_equal(
        p_rows_2[0].get("amt_sum").unwrap(),
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(0),
          scale=2,
        ),
      ),
    )
  })
}
