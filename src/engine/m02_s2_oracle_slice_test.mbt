///|
/// Qualification tests & 10-seed real PG 18 full-path calibration slice for `M-02-S2` (`D-04`, `D-05`, `REQ-04`, `REQ-05`).
///
/// 1. `m02_s2_01_referee_fault_injection_qualification`:
///    Positive & negative fault-injection qualification proving the 4-way differential referee
///    accurately rejects perturbations in every single check dimension (Refused/Ok status,
///    all 4 DispatchOutcome variants, business table rows + `_version` + `_Change_` audit,
///    and read query `QuerySpec` with 3VL `LEFT JOIN` & `PolicySpec`), prints exact `seed`
///    and `step`, and passes when restored; plus unknown-is-failure check.
/// 2. `m02_s2_02_10_seed_full_path_calibration_slice_pg`:
///    10 deterministic seeds on isolated PG 18 covering Mode A (`CrossTableWarSiblingCteTag`),
///    Mode B (`MixedFoldSetSinglePublishTag`), Mode C (`SetBirthWithChangeTag` /
///    `SetUpdateWithChangeTag` / `SetDeleteWithChangeTag`), Mode D (`FoldWriteBackWithChangeTag`),
///    mixed segment (Mode C + Mode D in the same layer), and read queries (`ReadQuerySelectTag`,
///    `ReadQueryGroupByTag`), verifying 4-way equality after every step.

///|
priv enum M02S2User {
  W
}

///|
priv enum M02S2WarA {
  W
}

///|
priv enum M02S2WarB {
  W
}

///|
priv enum M02S2Mix {
  W
}

///|
priv enum M02S2Parent {
  W
}

///|
priv enum M02S2Item {
  W
}

///|
priv enum M02S2Kp {
  W
}

///|
priv enum M02S2Kv {
  W
}

///|
priv enum M02S2Doc {
  W
}

///|
priv struct M02S2Rng {
  mut state : UInt32
}

///|
fn M02S2Rng::new(seed : UInt32) -> M02S2Rng {
  { state: seed, }
}

///|
fn M02S2Rng::next_u32(self : M02S2Rng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn M02S2Rng::next_int(self : M02S2Rng, bound : Int32) -> Int32 {
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn m02s2_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn m02s2_tag_count(
  counts : ReadOnlyArray[(@sql_compiler.PlanOpTag, Int32)],
  tag : @sql_compiler.PlanOpTag,
) -> Int32 {
  for pair in counts {
    if pair.0 == tag {
      return pair.1
    }
  }
  0
}

///|
fn m02s2_clone_queries(
  qs : Array[(String, Array[Array[(String, @driver.SqlValue)]])],
) -> Array[(String, Array[Array[(String, @driver.SqlValue)]])] {
  let out : Array[(String, Array[Array[(String, @driver.SqlValue)]])] = []
  for q in qs {
    let rows : Array[Array[(String, @driver.SqlValue)]] = []
    for r in q.1 {
      rows.push(r.copy())
    }
    out.push((q.0, rows))
  }
  out
}

///|
fn m02s2_assert_rejected_with_seed_step(
  res : Result[Unit, String],
  seed : Int32,
  step : Int32,
  category : String,
) -> Unit raise {
  match res {
    Ok(_) =>
      fail(
        "fault injection failed: expected rejection for \{category} at seed=\{seed} step=\{step}, but got Ok",
      )
    Err(msg) =>
      assert_true(
        msg.contains("seed=\{seed}") &&
        msg.contains("step=\{step}") &&
        msg.contains("[\{category}]"),
        msg="expected diagnostic with seed=\{seed} step=\{step} [\{category}], got: \{msg}",
      )
  }
}

///|
/// Builds the full-path calibration schema covering Mode A, Mode B, Mode C (Birth/Update/Delete),
/// Mode D, mixed segment, all 5 DerivedDefs, all 6 AggOps, all 6 TransitionStmts, all 6 MatchSpecs,
/// all 4 DispatchOutcomes, Kleene 3VL PolicyExprs, GateDecl, Check/Unique/FK, and LEFT JOIN QuerySpecs.
fn m02s2_build_calibration_module() -> @ontology.SchemaModule {
  let (auth_u, _ent_u, (u_st, u_name, u_pin, u_email)) = @ontology.define_entity(
    M02S2User::W,
    "cal_user",
    fn(m) {
      let st = m.state_col("state", states=["active", "suspended"], initial_states=[
        "active",
      ])
      let name = m.registered_string("name")
      let pin = m.registered_secret_string("secret_pin", nullable=true)
      let email = m.registered_personal_string(
        "email",
        subject_entity="cal_user",
        subject_path=["id"],
        nullable=true,
      )
      (st, name, pin, email)
    },
  )

  let (auth_wa, _ent_wa, (wa_st, wa_note, wa_val)) = @ontology.define_entity(
    M02S2WarA::W,
    "cal_war_a",
    fn(m) {
      let st = m.state_col("state", states=["draft", "open", "closed"], initial_states=[
        "draft", "open",
      ])
      let note = m.registered_string("note")
      let val = m.registered_int("val")
      (st, note, val)
    },
  )
  let (auth_wb, _ent_wb, (wb_note, wb_val)) = @ontology.define_entity(
    M02S2WarB::W,
    "cal_war_b",
    fn(m) { (m.registered_string("note"), m.registered_int("val")) },
  )

  let (auth_mix, _ent_mix, (mix_ord, mix_pay, mix_bal, mix_tag)) = @ontology.define_entity(
    M02S2Mix::W,
    "cal_mix",
    fn(m) {
      let ord = m.state_col("order_state", states=["draft", "confirmed"], initial_states=[
        "draft",
      ])
      let pay = m.state_col("pay_state", states=["unpaid", "paid"], initial_states=[
        "unpaid",
      ])
      let bal = m.registered_int("bal")
      let tag = m.registered_string("tag")
      (ord, pay, bal, tag)
    },
  )

  let (
    auth_p,
    ent_p,
    (
      p_dept,
      p_st,
      p_lbl,
      p_owner,
      p_tok,
      p_cnt,
      p_sum,
      p_avg,
      p_wsum,
      p_any,
      p_every,
      p_lat,
      p_ear,
      p_dbl,
    ),
  ) = @ontology.define_entity(M02S2Parent::W, "cal_parent", fn(m) {
    let dept = m.fact_string("dept")
    let st = m.state_col("state", states=["open", "closing", "closed"], initial_states=[
      "open",
    ])
    let lbl = m.registered_string("label", nullable=true)
    let owner = m.fact_string("owner_id")
    let tok = m.registered_string("access_token", nullable=true)
    let cnt = m.derived_int("held_cnt")
    let sum = m.derived_decimal("amt_sum", precision=18, scale=2)
    let avg = m.derived_decimal("amt_avg", precision=18, scale=1, nullable=true)
    let wsum = m.derived_decimal("w_sum", precision=18, scale=2)
    let any_ok = m.derived_bool("any_ok")
    let all_ok = m.derived_bool("all_ok")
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
    (
      dept, st, lbl, owner, tok, cnt, sum, avg, wsum, any_ok, all_ok, lat, ear, dbl,
    )
  })

  let (
    auth_i,
    ent_i,
    (
      i_pid,
      i_cat,
      i_code,
      i_amt,
      i_wt,
      i_rank,
      i_ok,
      i_st,
      i_note,
      i_plbl,
      i_eff,
    ),
  ) = @ontology.define_entity(M02S2Item::W, "cal_item", fn(m) {
    let pid = m.fact_ref(ent_p, "parent_id")
    let cat = m.fact_string("cat")
    let code = m.registered_string("code", nullable=true)
    let amt = m.registered_decimal("amt", precision=18, scale=2, nullable=true)
    let wt = m.registered_int("wt", nullable=true)
    let rank = m.registered_int("rank", nullable=true)
    let ok = m.registered_bool("ok", nullable=true)
    let st = m.state_col("state", states=["held", "cancelled"], initial_states=[
      "held",
    ])
    let note = m.registered_string("note", nullable=true)
    let plbl = m.derived_string("parent_lbl", nullable=true)
    let eff = m.derived_decimal("eff_amt", precision=18, scale=2)
    (pid, cat, code, amt, wt, rank, ok, st, note, plbl, eff)
  })

  let (auth_kp, _ent_kp, (kp_cat, kp_cnt, kp_sum, kp_dbl)) = @ontology.define_entity(
    M02S2Kp::W,
    "cal_kp",
    fn(m) {
      let cat = m.fact_string("cat")
      let cnt = m.derived_int("kp_cnt")
      let sum = m.derived_decimal("kp_sum", precision=18, scale=2)
      let dbl = m.derived_int("kp_dbl")
      (cat, cnt, sum, dbl)
    },
  )
  let _ = kp_cat

  let (auth_kv, ent_kv, (kv_v1, kv_v2, kv_st)) = @ontology.define_entity(
    M02S2Kv::W,
    "cal_kv",
    fn(m) {
      let v1 = m.registered_int("v1", nullable=true)
      let v2 = m.registered_int("v2", nullable=true)
      let st = m.state_col("state", states=["idle", "ready"], initial_states=[
        "idle",
      ])
      (v1, v2, st)
    },
  )

  let (auth_doc, _ent_doc, (doc_owner, doc_tok, doc_title, doc_pid)) = @ontology.define_entity(
    M02S2Doc::W,
    "cal_doc",
    fn(m) {
      let owner = m.fact_string("owner_id")
      let tok = m.registered_string("access_token", nullable=true)
      let title = m.registered_string("title")
      let pid = m.registered_ref(ent_p, "parent_id", nullable=true)
      (owner, tok, title, pid)
    },
  )

  // Derived definitions
  let held_flt = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.field_expr(i_st),
      @ontology.Expr::LitString("held"),
    ),
  )
  let parent_fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("parent_id"),
  ])
  let spec_p = auth_p.build_spec(
    record_changes=true,
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_cal_parent_dept_nonempty",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Neq,
          @ontology.field_expr(p_dept),
          @ontology.Expr::LitString(""),
        ),
      ),
    ],
    derived=[
      auth_p.define_derived(
        p_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::Count,
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(i_amt)),
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(i_amt),
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=1,
          ),
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_wsum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::WeightedSum(
            value=@ontology.field_expr(i_amt),
            weight=@ontology.field_expr(i_wt),
          ),
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_any,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::Any(@ontology.field_expr(i_ok)),
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_every,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          agg=@ontology.AggOp::Every(@ontology.field_expr(i_ok)),
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          kind=@ontology.ExtremumKind::Latest,
          order_col="rank",
          value_col="amt",
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_ear,
        @ontology.DerivedDef::Extremum(
          source_entity="cal_item",
          group_by_fks=parent_fks,
          kind=@ontology.ExtremumKind::Earliest,
          order_col="rank",
          value_col="amt",
          filter=held_flt,
        ),
      ),
      auth_p.define_derived(
        p_dbl,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(p_cnt),
            @ontology.Expr::LitInt(2L),
          ),
        ),
      ),
    ],
    gates=[
      auth_p.define_gate(
        "gate_close_needs_zero_held",
        entered_state="closed",
        refusal_code="PARENT_HAS_HELD_ITEMS",
        predicate=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(p_cnt),
          @ontology.Expr::LitInt(0L),
        ),
        decl_ordinal=1,
      ),
    ],
  )

  let spec_i = auth_i.build_spec(
    record_changes=true,
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_cal_item_code",
        cols=ReadOnlyArray::from_array(["code"]),
      ),
    ],
    derived=[
      auth_i.define_derived(
        i_plbl,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("parent_id"),
          target_entity="cal_parent",
          target_col="label",
        ),
      ),
      auth_i.define_derived(
        i_eff,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(i_amt),
            @ontology.Expr::LitDecimal(unscaled="0", scale=2),
          ),
        ),
      ),
    ],
  )

  let spec_kp = auth_kp.build_spec(record_changes=false, derived=[
    auth_kp.define_derived(
      kp_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="cal_item",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=held_flt,
      ),
    ),
    auth_kp.define_derived(
      kp_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="cal_item",
        key_cols=ReadOnlyArray::from_array(["cat"]),
        value_expr=@ontology.field_expr(i_amt),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(i_amt)),
        ),
        filter=held_flt,
      ),
    ),
    auth_kp.define_derived(
      kp_dbl,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(kp_cnt),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    ),
  ])

  // Births & transitions
  let b_u = auth_u.export_birth(
    "b_cal_user",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_u, u_st, "active"),
      @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
      @ontology.birth_set(auth_u, u_pin, @ontology.Expr::Param("pin")),
      @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
    ]),
  )
  let b_wa = auth_wa.export_birth(
    "b_cal_war_a",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_wa, wa_st, "open"),
      @ontology.birth_set(auth_wa, wa_note, @ontology.Expr::Param("note")),
      @ontology.birth_set(auth_wa, wa_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_wb = auth_wb.export_birth(
    "b_cal_war_b",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_wb, wb_note, @ontology.Expr::Param("note")),
      @ontology.birth_set(auth_wb, wb_val, @ontology.Expr::Param("val")),
    ]),
  )
  // Mode A WAR cycle: war_a reads war_b.note & war_b.val, war_b reads war_a.note & war_a.val
  let tr_war_a = auth_wa.export_transition(
    "tr_cal_war_a",
    valid_from_states=Some(["open"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Param("do_close"),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_wa, wa_st, "closed"),
        @ontology.patch_set(
          auth_wa,
          wa_note,
          @ontology.Expr::EntityCol(
            entity="cal_war_b",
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
            entity="cal_war_b",
            row_id_expr=@ontology.Expr::LitString("wb1"),
            col="note",
          ),
        ),
        @ontology.patch_add(auth_wa, wa_val, @ontology.Expr::Param("delta")),
      ]),
    ),
  )
  let tr_war_b = auth_wb.export_transition(
    "tr_cal_war_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_wb,
        wb_note,
        @ontology.Expr::EntityCol(
          entity="cal_war_a",
          row_id_expr=@ontology.Expr::LitString("wa1"),
          col="note",
        ),
      ),
      @ontology.patch_add(auth_wb, wb_val, @ontology.Expr::Param("delta")),
    ]),
  )
  let tr_wb_set = auth_wb.export_transition(
    "tr_cal_wb_set",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_wb, wb_note, @ontology.Expr::Param("note")),
    ]),
  )

  // Mode B transitions on cal_mix
  let b_mix = auth_mix.export_birth(
    "b_cal_mix",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_mix, mix_ord, "draft"),
      @ontology.birth_state(auth_mix, mix_pay, "unpaid"),
      @ontology.birth_set(auth_mix, mix_bal, @ontology.Expr::LitInt(10L)),
      @ontology.birth_set(auth_mix, mix_tag, @ontology.Expr::LitString("init")),
    ]),
  )
  let tr_mix_f1 = auth_mix.export_transition(
    "tr_mix_f1",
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
    "tr_mix_f2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_mix,
        mix_bal,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(mix_bal),
          @ontology.Expr::Param("d2"),
        ),
      ),
    ]),
  )
  let tr_mix_pay = auth_mix.export_transition(
    "tr_mix_pay",
    from_states=Some(["unpaid"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_mix, mix_pay, "paid")]),
  )
  let tr_mix_tag = auth_mix.export_transition(
    "tr_mix_tag",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_mix, mix_tag, @ontology.Expr::Param("tag")),
    ]),
  )

  // Parent & Item transitions
  let b_p = auth_p.export_birth(
    "b_cal_parent",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_p, p_dept, @ontology.Expr::Param("dept")),
      @ontology.birth_state(auth_p, p_st, "open"),
      @ontology.birth_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
      @ontology.birth_set(auth_p, p_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_p, p_tok, @ontology.Expr::Param("access_token")),
    ]),
  )
  let tr_p_lbl = auth_p.export_transition(
    "tr_p_lbl",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
    ]),
  )
  let tr_p_begin_close = auth_p.export_transition(
    "tr_p_begin_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closing")]),
  )
  let tr_p_finish_close = auth_p.export_transition(
    "tr_p_finish_close",
    from_states=Some(["closing"]),
    transition_tag=Some("finish_close"),
    reached_state=Some("closed"),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closed")]),
  )
  let tr_p_direct_close = auth_p.export_transition(
    "tr_p_direct_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "closed")]),
  )

  let b_i = auth_i.export_birth(
    "b_cal_item",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_i, i_pid, @ontology.Expr::Param("parent_id")),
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
    "tr_i_upd",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::Param("wt"),
        @ontology.Expr::LitInt(-100L),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="ERR_WEIGHT_TOO_LOW",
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
          @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("amt")),
          @ontology.patch_set(auth_i, i_wt, @ontology.Expr::Param("wt")),
          @ontology.patch_set(auth_i, i_rank, @ontology.Expr::Param("rank")),
          @ontology.patch_set(auth_i, i_ok, @ontology.Expr::Param("ok")),
          @ontology.patch_set(auth_i, i_note, @ontology.Expr::Param("note")),
        ]),
      ),
    ),
  )
  let tr_i_cancel = auth_i.export_transition(
    "tr_i_cancel",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_i, i_st, "cancelled")]),
  )
  let tr_i_del = auth_i.export_transition(
    "tr_i_del",
    body=@ontology.delete_stmt(auth_i),
  )

  // KeyOrBorn + Mode D fold on cal_kv
  let b_kv_upsert = auth_kv.export_birth(
    "b_kv_upsert",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_kv, kv_v1, @ontology.Expr::Param("v1")),
        @ontology.birth_set(auth_kv, kv_v2, @ontology.Expr::Param("v2")),
        @ontology.birth_state(auth_kv, kv_st, "idle"),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(auth_kv, kv_v1, @ontology.Expr::Param("v1")),
        @ontology.patch_set(auth_kv, kv_v2, @ontology.Expr::Param("v2")),
        @ontology.patch_state(auth_kv, kv_st, "ready"),
      ]),
    ),
  )
  let tr_kv_self_bonus = auth_kv.export_transition(
    "tr_kv_self_bonus",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_kv, kv_v2, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_kv_fold1 = auth_kv.export_transition(
    "tr_kv_fold1",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::Param("refuse_me"),
        @ontology.Expr::LitBool(true),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="KV_FOLD_REFUSED",
        branch_ordinal=1,
      ),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_kv, kv_v1, @ontology.Expr::Param("d1")),
      ]),
    ),
  )
  let tr_kv_fold2 = auth_kv.export_transition(
    "tr_kv_fold2",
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

  let b_doc = auth_doc.export_birth(
    "b_cal_doc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_doc,
        doc_owner,
        @ontology.Expr::Param("owner_id"),
      ),
      @ontology.birth_set(
        auth_doc,
        doc_tok,
        @ontology.Expr::Param("access_token"),
      ),
      @ontology.birth_set(auth_doc, doc_title, @ontology.Expr::Param("title")),
      @ontology.birth_set(auth_doc, doc_pid, @ontology.Expr::Param("parent_id")),
    ]),
  )

  // Policies covering Allow, OnlyBy, OnlyToExclude, Not(OnlyBy), Predicate, Or
  let policies : Array[@ontology.PolicySpec] = [
    @ontology.PolicySpec::new(
      name="pol_user_allow",
      entity="cal_user",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_item_allow",
      entity="cal_item",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_kv_allow",
      entity="cal_kv",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_war_a_allow",
      entity="cal_war_a",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_war_b_allow",
      entity="cal_war_b",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_mix_allow",
      entity="cal_mix",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_kp_allow",
      entity="cal_kp",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_parent_owner",
      entity="cal_parent",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=[
        "id", "_version", "dept", "state", "label", "owner_id", "held_cnt", "double_cnt",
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
      name="pol_parent_onlyby",
      entity="cal_parent",
      mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
      shows_cols=[
        "id", "_version", "dept", "state", "label", "held_cnt", "double_cnt",
      ],
      predicate=@ontology.PolicyExpr::AllowAll,
    ),
    @ontology.PolicySpec::new(
      name="pol_doc_owner",
      entity="cal_doc",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=["id", "_version", "owner_id", "title", "parent_id"],
      predicate=@ontology.PolicyExpr::Or(
        @ontology.PolicyExpr::DenyAll,
        @ontology.PolicyExpr::And(
          @ontology.PolicyExpr::IsLive(
            subject_expr=@ontology.Expr::CallerId,
            is_caller_param_derived=false,
          ),
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(doc_owner),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ),
    ),
    @ontology.PolicySpec::new(
      name="pol_doc_not_onlyby",
      entity="cal_doc",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=["id", "_version", "owner_id", "title", "parent_id"],
      predicate=@ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::OnlyBy(col="access_token"),
      ),
    ),
    @ontology.PolicySpec::new(
      name="pol_doc_exclude_hidden",
      entity="cal_doc",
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

  // Queries: LEFT JOIN 3VL + PolicySpec + VisibleOr, RelExists/RelCountCmp, GroupBy
  let q_doc_join_3vl = @ontology.QuerySpec::new(
    name="q_doc_join_3vl",
    entity="cal_doc",
    params=[
      m02s2_param(
        "access_token",
        @ontology.ColumnValueType::Text,
        required=false,
      ),
    ],
    joins=[
      @ontology.QueryJoinHop::new(
        join_alias="jp",
        from_fk_col="parent_id",
        target_entity="cal_parent",
      ),
    ],
    projections=[
      @ontology.project_field(doc_owner),
      @ontology.project_field(doc_title),
    ],
    join_projections=[("jp", "label", "parent_label")],
    computed_projections=[
      (
        "vis_lbl",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="jp", col="label"),
          fallback=@ontology.Expr::LitString("<masked>"),
        ),
      ),
    ],
    order_by=[("title", @ontology.SortDir::DescNullsLast)],
  )

  let q_parent_rel = @ontology.QuerySpec::new(
    name="q_parent_rel",
    entity="cal_parent",
    params=[
      m02s2_param(
        "access_token",
        @ontology.ColumnValueType::Text,
        required=false,
      ),
      m02s2_param("min_items", @ontology.ColumnValueType::Int64, required=true),
    ],
    rel_filters=[
      @ontology.QueryRelFilter::RelCountCmp(
        target_entity="cal_item",
        target_fk_col="parent_id",
        root_ref_col="id",
        predicate=held_flt,
        op=@ontology.BinaryOp::Gte,
        rhs=@ontology.Expr::Param("min_items"),
      ),
    ],
    projections=[
      @ontology.project_field(p_dept),
      @ontology.project_field(p_st),
      @ontology.project_field(p_cnt),
      @ontology.project_field(p_dbl),
    ],
    order_by=[("held_cnt", @ontology.SortDir::DescNullsLast)],
  )

  let q_item_groupby = @ontology.QuerySpec::new(
    name="q_item_groupby",
    entity="cal_item",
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
          rounding=@ontology.RoundingMode::HalfUp,
          out_precision=18,
          out_scale=1,
        ),
      ),
    ],
  )

  @ontology.SchemaModule::new(
    "m02_s2_cal",
    entities=[
      auth_u.build_spec(record_changes=true),
      auth_wa.build_spec(record_changes=true),
      auth_wb.build_spec(record_changes=true),
      auth_mix.build_spec(record_changes=true),
      spec_p,
      spec_i,
      spec_kp,
      auth_kv.build_spec(record_changes=true),
      auth_doc.build_spec(record_changes=true),
    ],
    policies~,
    queries=[q_doc_join_3vl, q_parent_rel, q_item_groupby],
    interactions=[
      @ontology.InteractionDecl::new(
        "seed_user",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("name", @ontology.ColumnValueType::Text),
          m02s2_param("pin", @ontology.ColumnValueType::Text, required=false),
          m02s2_param("email", @ontology.ColumnValueType::Text, required=false),
        ],
        actions=[
          @ontology.bind_birth_action(
            "au",
            b_u,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="cal_user"),
      ),
      @ontology.InteractionDecl::new(
        "seed_war_pair",
        params=[
          m02s2_param("note", @ontology.ColumnValueType::Text),
          m02s2_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "awa",
            b_wa,
            id_expr=@ontology.Expr::LitString("wa1"),
            binding_ordinal=1,
          ),
          @ontology.bind_birth_action(
            "awb",
            b_wb,
            id_expr=@ontology.Expr::LitString("wb1"),
            binding_ordinal=2,
          ),
        ],
      ),
      // Mode A: CrossTableWarSiblingCteTag
      @ontology.InteractionDecl::new(
        "run_mode_a_war",
        params=[
          m02s2_param(
            "do_close",
            @ontology.ColumnValueType::Bool,
            required=false,
          ),
          m02s2_param("delta", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_action(
            "a_wa",
            tr_war_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="wa1"),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "a_wb",
            tr_war_b,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
            binding_ordinal=2,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_war_a"),
      ),
      @ontology.InteractionDecl::new("seed_mix", actions=[
        @ontology.bind_birth_action(
          "am1",
          b_mix,
          id_expr=@ontology.Expr::LitString("m1"),
          binding_ordinal=1,
        ),
        @ontology.bind_birth_action(
          "am2",
          b_mix,
          id_expr=@ontology.Expr::LitString("m2"),
          binding_ordinal=2,
        ),
      ]),
      // Mode B: MixedFoldSetSinglePublishTag
      @ontology.InteractionDecl::new(
        "run_mode_b_mix",
        params=[
          m02s2_param("d1", @ontology.ColumnValueType::Int64),
          m02s2_param("d2", @ontology.ColumnValueType::Int64),
          m02s2_param("tag", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "mf1",
            tr_mix_f1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "mf2",
            tr_mix_f2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
          ),
          @ontology.bind_action(
            "ms_pay",
            tr_mix_pay,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m2"),
            binding_ordinal=3,
          ),
          @ontology.bind_action(
            "ms_tag",
            tr_mix_tag,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m2"),
            binding_ordinal=4,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_mix"),
      ),
      @ontology.InteractionDecl::new(
        "create_parent",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("dept", @ontology.ColumnValueType::Text),
          m02s2_param("label", @ontology.ColumnValueType::Text, required=false),
          m02s2_param("owner_id", @ontology.ColumnValueType::Text),
          m02s2_param(
            "access_token",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        caller_policy=Some(
          @ontology.policy_is_live_entity(
            subject_entity="cal_user",
            subject_expr=@ontology.Expr::CallerId,
            live_col=Some("state"),
            live_states=["active"],
          ),
        ),
        actions=[
          @ontology.bind_birth_action(
            "ap",
            b_p,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="cal_parent"),
        declassified_cols=[
          @ontology.ColRef::new("cal_parent", "id"),
          @ontology.ColRef::new("cal_parent", "dept"),
        ],
      ),
      @ontology.InteractionDecl::new(
        "edit_parent_label",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("label", @ontology.ColumnValueType::Text, required=false),
        ],
        actions=[
          @ontology.bind_action(
            "a_plbl",
            tr_p_lbl,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
            on_zero_match_refuse=Some("NO_SUCH_PARENT"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_parent"),
        declassified_cols=[@ontology.ColRef::new("cal_parent", "id")],
      ),
      @ontology.InteractionDecl::new(
        "add_item",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("parent_id", @ontology.ColumnValueType::Text),
          m02s2_param("cat", @ontology.ColumnValueType::Text),
          m02s2_param("code", @ontology.ColumnValueType::Text, required=false),
          m02s2_param(
            "amt",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
            required=false,
          ),
          m02s2_param("wt", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("rank", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("ok", @ontology.ColumnValueType::Bool, required=false),
          m02s2_param("note", @ontology.ColumnValueType::Text, required=false),
        ],
        caller_guards=[
          (
            "GUARD_USER_ACTIVE",
            @ontology.PolicyExpr::Has(
              entity="cal_user",
              predicate=@ontology.PolicyExpr::And(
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
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "ai",
            b_i,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="cal_item",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(i_pid),
            @ontology.project_field(i_st),
            @ontology.project_field(i_plbl),
            @ontology.project_field(i_eff),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "edit_item",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param(
            "amt",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
            required=false,
          ),
          m02s2_param("wt", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("rank", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("ok", @ontology.ColumnValueType::Bool, required=false),
          m02s2_param("note", @ontology.ColumnValueType::Text, required=false),
        ],
        actions=[
          @ontology.bind_action(
            "a_iu",
            tr_i_upd,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_item"),
      ),
      // Mode C Delete (`SetDeleteWithChangeTag`) + KP DeleteZero + Issue #70 UpdatedVersion(cal_kp)
      @ontology.InteractionDecl::new(
        "delete_item",
        params=[m02s2_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_id",
            tr_i_del,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_kp"),
      ),
      // Multi-layer cascade: open -> closing (L0) -> cancel items (L1) -> MatchUpFk finish_close (L2) + Gate
      @ontology.InteractionDecl::new(
        "close_parent_cascade",
        params=[m02s2_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_pbc",
            tr_p_begin_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_parent"),
        declassified_cols=[
          @ontology.ColRef::new("cal_parent", "id"),
          @ontology.ColRef::new("cal_parent", "state"),
          @ontology.ColRef::new("cal_parent", "held_cnt"),
        ],
      ),
      // Direct close without cancelling items -> triggers GateDecl("PARENT_HAS_HELD_ITEMS") when held_cnt > 0
      @ontology.InteractionDecl::new(
        "direct_close_parent",
        params=[m02s2_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_pdc",
            tr_p_direct_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Unit,
        declassified_cols=[
          @ontology.ColRef::new("cal_parent", "id"),
          @ontology.ColRef::new("cal_parent", "state"),
          @ontology.ColRef::new("cal_parent", "held_cnt"),
        ],
      ),
      // MatchKeyOrBorn + KeyOrBornBranch
      @ontology.InteractionDecl::new(
        "upsert_kv",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("v1", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("v2", @ontology.ColumnValueType::Int64, required=false),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_kv_up",
            b_kv_upsert,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="cal_kv",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(kv_v1),
            @ontology.project_field(kv_v2),
            @ontology.project_field(kv_st),
          ]),
        ),
      ),
      // Mixed segment: Layer 0 simultaneously runs Mode D (`cal_kv` fold) AND Mode C (`cal_war_b` set)
      @ontology.InteractionDecl::new(
        "run_mixed_segment_d_and_c",
        params=[
          m02s2_param("kv_id", @ontology.ColumnValueType::Text),
          m02s2_param("d1", @ontology.ColumnValueType::Int64, required=false),
          m02s2_param("d2", @ontology.ColumnValueType::Int64),
          m02s2_param("refuse_me", @ontology.ColumnValueType::Bool),
          m02s2_param("note", @ontology.ColumnValueType::Text),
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
            binding_ordinal=1,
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
            binding_ordinal=2,
          ),
          @ontology.bind_action(
            "a_wb_set",
            tr_wb_set,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
            binding_ordinal=3,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="cal_kv"),
      ),
      @ontology.InteractionDecl::new(
        "create_doc",
        params=[
          m02s2_param("id", @ontology.ColumnValueType::Text),
          m02s2_param("owner_id", @ontology.ColumnValueType::Text),
          m02s2_param(
            "access_token",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
          m02s2_param("title", @ontology.ColumnValueType::Text),
          m02s2_param(
            "parent_id",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_doc",
            b_doc,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="cal_doc"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "c_cancel_items_on_closing",
        ent_p,
        cause_state="closing",
        tr_i_cancel,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="parent_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
        binding_ordinal=1,
      ),
      @ontology.bind_transition_on_enter(
        "c_finish_close_on_item_cancelled",
        ent_i,
        cause_state="cancelled",
        tr_p_finish_close,
        match_spec=@ontology.MatchSpec::MatchUpFk(
          fk_col="parent_id",
          parent_ref_col="id",
        ),
        order=Some(@ontology.OrderSpec::CauseColOrder(col="id")),
        binding_ordinal=2,
      ),
      // MatchSelf cascade rule: when cal_kv enters "ready", bumps v2 by +1 via MatchSelf
      @ontology.bind_transition_on_enter(
        "c_kv_self_on_ready",
        ent_kv,
        cause_state="ready",
        tr_kv_self_bonus,
        match_spec=@ontology.MatchSpec::MatchSelf,
        binding_ordinal=3,
      ),
    ],
  )
}

///|
/// Test 1: Fault-injection positive/negative qualification of the 4-way differential referee
/// and unknown-is-failure contract (`D-05`, Contract 2).
test "m02_s2_01_referee_fault_injection_qualification: all 4 equality checks reject targeted faults and pass when restored" {
  let mod = m02s2_build_calibration_module()
  let oracle = RefOracleDb::new([mod])
  let seed : Int32 = 42
  let step : Int32 = 7

  // Seed user & parent & item & doc in oracle to get rich baseline state
  let _ = oracle.dispatch(
    "seed_user",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("u_alice")),
        ("name", @driver.SqlValue::Text("Alice")),
        ("pin", @driver.SqlValue::Text("secret_999")),
      ]),
    ),
  )
  let _ = oracle.dispatch(
    "create_parent",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("p1")),
        ("dept", @driver.SqlValue::Text("eng")),
        ("label", @driver.SqlValue::Text("Core")),
        ("owner_id", @driver.SqlValue::Text("u_alice")),
        ("access_token", @driver.SqlValue::Text("tok_p1")),
      ]),
      caller_id=Some("u_alice"),
    ),
  )
  let d_res = oracle.dispatch(
    "add_item",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("i1")),
        ("parent_id", @driver.SqlValue::Text("p1")),
        ("cat", @driver.SqlValue::Text("c0")),
        ("code", @driver.SqlValue::Text("K1")),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(1250),
            scale=2,
          ),
        ),
        ("wt", @driver.SqlValue::Int(2L)),
        ("rank", @driver.SqlValue::Int(10L)),
        ("ok", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("n1")),
      ]),
      caller_id=Some("u_alice"),
    ),
  )
  let _ = oracle.dispatch(
    "create_doc",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("d1")),
        ("owner_id", @driver.SqlValue::Text("u_alice")),
        ("access_token", @driver.SqlValue::Text("tok_d1")),
        ("title", @driver.SqlValue::Text("Spec")),
        ("parent_id", @driver.SqlValue::Text("p1")),
      ]),
    ),
  )

  let qin = @engine.QueryInput::new(
    params=Map([("access_token", @driver.SqlValue::Text("tok_other"))]),
    caller_id=Some("u_alice"),
  )
  let exp_q_rows = oracle.query("q_doc_join_3vl", input=qin)
  let exp_queries : Array[(String, Array[Array[(String, @driver.SqlValue)]])] = [
    ("q_doc_join_3vl", exp_q_rows),
  ]

  let clean_snapshot : ObservedStepSnapshot = {
    status: d_res.status,
    tables: ref_clone_tables(oracle.tables),
    changes: d_res.changes.copy(),
    query_results: m02s2_clone_queries(exp_queries),
  }

  // Positive control: clean snapshot MUST pass
  assert_eq(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, clean_snapshot),
    Ok(()),
  )

  // --- Fault 1: OUTCOME_STATUS (Ok vs Refused, and Refused code mismatch) ---
  let f1a : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Refused("SPURIOUS_REFUSE"),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f1a),
    seed,
    step,
    "OUTCOME_STATUS",
  )

  // Also test Refused(code_a) vs Refused(code_b)
  let refused_res = oracle.dispatch(
    "direct_close_parent",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text("p1"))]),
    ),
  )
  assert_true(
    refused_res.status == RefOutcomeStatus::Refused("PARENT_HAS_HELD_ITEMS"),
  )
  let clean_refused : ObservedStepSnapshot = {
    status: refused_res.status,
    tables: ref_clone_tables(oracle.tables),
    changes: [],
    query_results: m02s2_clone_queries(exp_queries),
  }
  assert_eq(
    ref_compare_four_way(
      seed, step, oracle, refused_res, exp_queries, clean_refused,
    ),
    Ok(()),
  )
  let f1b : ObservedStepSnapshot = {
    ..clean_refused,
    status: RefOutcomeStatus::Refused("WRONG_GATE_CODE"),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, refused_res, exp_queries, f1b),
    seed,
    step,
    "OUTCOME_STATUS",
  )

  // --- Fault 2: DISPATCH_OUTCOME (Projected, CreatedIds, UpdatedVersion, Unit) ---
  let f2a : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::Projected(
        entity="cal_item",
        rows=ReadOnlyArray::from_array([]),
      ),
    ),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f2a),
    seed,
    step,
    "DISPATCH_OUTCOME",
  )
  let f2b : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Ok(@engine.DispatchOutcome::Unit),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f2b),
    seed,
    step,
    "DISPATCH_OUTCOME",
  )
  let exp_ver_res : RefDispatchResult = {
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::UpdatedVersion(entity="cal_parent", version=2L),
    ),
    changes: d_res.changes,
    prev_versions: d_res.prev_versions,
    direct_write_layers: d_res.direct_write_layers,
    host_ivm_refresh_ops: d_res.host_ivm_refresh_ops,
    lookup_anchor_hits: d_res.lookup_anchor_hits,
    ivm_mutated: d_res.ivm_mutated,
    extremum_refreshed: d_res.extremum_refreshed,
    ivm_refreshed: Map([]),
    surviving_touched_by_ent: Map([("cal_parent", ["p1"])]),
  }
  let f2c : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::UpdatedVersion(entity="cal_parent", version=99L),
    ),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, exp_ver_res, exp_queries, f2c),
    seed,
    step,
    "DISPATCH_OUTCOME",
  )
  // Ghost version check (Issue #70): 0 surviving touched rows MUST reject version=1L!
  let exp_zero_ver_res : RefDispatchResult = {
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::UpdatedVersion(entity="cal_kp", version=0L),
    ),
    changes: d_res.changes,
    prev_versions: d_res.prev_versions,
    direct_write_layers: d_res.direct_write_layers,
    host_ivm_refresh_ops: d_res.host_ivm_refresh_ops,
    lookup_anchor_hits: d_res.lookup_anchor_hits,
    ivm_mutated: d_res.ivm_mutated,
    extremum_refreshed: d_res.extremum_refreshed,
    ivm_refreshed: Map([]),
    surviving_touched_by_ent: Map([("cal_kp", [])]),
  }
  let f2c_ghost : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::UpdatedVersion(entity="cal_kp", version=1L),
    ),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(
      seed, step, oracle, exp_zero_ver_res, exp_queries, f2c_ghost,
    ),
    seed,
    step,
    "DISPATCH_OUTCOME",
  )
  let exp_cid_res : RefDispatchResult = {
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::CreatedIds(
        entity="cal_item",
        ids=ReadOnlyArray::from_array(["i1"]),
      ),
    ),
    changes: d_res.changes,
    prev_versions: d_res.prev_versions,
    direct_write_layers: d_res.direct_write_layers,
    host_ivm_refresh_ops: d_res.host_ivm_refresh_ops,
    lookup_anchor_hits: d_res.lookup_anchor_hits,
    ivm_mutated: d_res.ivm_mutated,
    extremum_refreshed: d_res.extremum_refreshed,
    ivm_refreshed: Map([]),
    surviving_touched_by_ent: d_res.surviving_touched_by_ent,
  }
  let f2d : ObservedStepSnapshot = {
    ..clean_snapshot,
    status: RefOutcomeStatus::Ok(
      @engine.DispatchOutcome::CreatedIds(
        entity="cal_item",
        ids=ReadOnlyArray::from_array(["i1", "i_ghost"]),
      ),
    ),
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, exp_cid_res, exp_queries, f2d),
    seed,
    step,
    "DISPATCH_OUTCOME",
  )

  // --- Fault 3a & 3b: TABLE_ROWS_AND_VERSION (business column value & `_version`) ---
  let bad_tbl_val = ref_clone_tables(oracle.tables)
  bad_tbl_val["cal_parent"]["p1"].cols["held_cnt"] = @driver.SqlValue::Int(999L)
  let f3a : ObservedStepSnapshot = { ..clean_snapshot, tables: bad_tbl_val, }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f3a),
    seed,
    step,
    "TABLE_ROWS_AND_VERSION",
  )

  // Fault 3b: `_version` perturbation on untouched non-IVM row, IVM-mutated unbumped row, AND IVM-mutated upper-bound overflow (`D-10`)
  let bad_tbl_ver = ref_clone_tables(oracle.tables)
  bad_tbl_ver["cal_user"]["u_alice"].version = 777L
  let f3b : ObservedStepSnapshot = { ..clean_snapshot, tables: bad_tbl_ver, }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f3b),
    seed,
    step,
    "TABLE_ROWS_AND_VERSION",
  )
  let bad_tbl_ivm_ver = ref_clone_tables(oracle.tables)
  bad_tbl_ivm_ver["cal_parent"]["p1"].version = 1L
  let f3b_ivm : ObservedStepSnapshot = {
    ..clean_snapshot,
    tables: bad_tbl_ivm_ver,
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f3b_ivm),
    seed,
    step,
    "TABLE_ROWS_AND_VERSION",
  )
  let bad_tbl_ivm_upper = ref_clone_tables(oracle.tables)
  bad_tbl_ivm_upper["cal_parent"]["p1"].version = 999L
  let f3b_ivm_upper : ObservedStepSnapshot = {
    ..clean_snapshot,
    tables: bad_tbl_ivm_upper,
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f3b_ivm_upper),
    seed,
    step,
    "TABLE_ROWS_AND_VERSION",
  )

  // Fault 3b-multi (`D-10` tightened lower bound): when `dir_layers = 2` on an IVM-refreshed
  // existing row (`pv = 1`), skipping one direct-write layer's `_version` bump (`actual = 2 < pv + max(2, 1) = 3`)
  // MUST be rejected with `TABLE_ROWS_AND_VERSION`, whereas `actual = 3` passes!
  let multi_dir_res : RefDispatchResult = {
    ..d_res,
    prev_versions: Map([(("cal_parent", "p1"), 1L)]),
    direct_write_layers: Map([(("cal_parent", "p1"), 2L)]),
    host_ivm_refresh_ops: Map([(("cal_parent", "p1"), 1L)]),
    ivm_mutated: Map([(("cal_parent", "p1"), true)]),
    ivm_refreshed: Map([(("cal_parent", "p1"), true)]),
  }
  let bad_tbl_multi_dir = ref_clone_tables(oracle.tables)
  bad_tbl_multi_dir["cal_parent"]["p1"].version = 2L
  let f3b_multi_dir : ObservedStepSnapshot = {
    ..clean_snapshot,
    tables: bad_tbl_multi_dir,
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(
      seed, step, oracle, multi_dir_res, exp_queries, f3b_multi_dir,
    ),
    seed,
    step,
    "TABLE_ROWS_AND_VERSION",
  )
  let ok_tbl_multi_dir = ref_clone_tables(oracle.tables)
  ok_tbl_multi_dir["cal_parent"]["p1"].version = 3L
  let ok_multi_dir : ObservedStepSnapshot = {
    ..clean_snapshot,
    tables: ok_tbl_multi_dir,
  }
  assert_eq(
    ref_compare_four_way(
      seed, step, oracle, multi_dir_res, exp_queries, ok_multi_dir,
    ),
    Ok(()),
  )

  // --- Fault 3c: CHANGE_AUDIT (mutated / dropped `_Change_` entry) ---
  assert_true(d_res.changes.length() > 0)
  let bad_changes = d_res.changes.copy()
  let _ = bad_changes.pop()
  let f3c : ObservedStepSnapshot = { ..clean_snapshot, changes: bad_changes, }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f3c),
    seed,
    step,
    "CHANGE_AUDIT",
  )

  // --- Fault 4: READ_QUERY (3VL LEFT JOIN column value & row count) ---
  assert_eq(exp_q_rows.length(), 1)
  let bad_q_val = m02s2_clone_queries(exp_queries)
  bad_q_val[0].1[0][3] = ("parent_label", @driver.SqlValue::Text("CORRUPTED"))
  let f4a : ObservedStepSnapshot = {
    ..clean_snapshot,
    query_results: bad_q_val,
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f4a),
    seed,
    step,
    "READ_QUERY",
  )

  let bad_q_cnt : Array[(String, Array[Array[(String, @driver.SqlValue)]])] = [
    ("q_doc_join_3vl", []),
  ]
  let f4b : ObservedStepSnapshot = {
    ..clean_snapshot,
    query_results: bad_q_cnt,
  }
  m02s2_assert_rejected_with_seed_step(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, f4b),
    seed,
    step,
    "READ_QUERY",
  )

  // Restore check: original clean snapshot STILL passes
  assert_eq(
    ref_compare_four_way(seed, step, oracle, d_res, exp_queries, clean_snapshot),
    Ok(()),
  )

  // Unknown-is-failure check: unsupported cursor query MUST raise UnsupportedFeature
  let mut got_unsupported = false
  try {
    let _ = oracle.query(
      "q_doc_join_3vl",
      input=@engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([]),
          anchor_id: "d1",
          anchor_only: true,
        }),
      ),
    )
  } catch {
    RefOracleError::UnsupportedFeature(_) => got_unsupported = true
    _ => ()
  }
  assert_true(got_unsupported)
}

///|
/// Test 2: 10-seed real PostgreSQL 18 full-path calibration slice (`D-04`, `D-05`, `R-05`).
/// Verifies 4-way equality after every step across 10 deterministic seeds and asserts via
/// `Engine::executed_op_tag_counts()` that Mode A, Mode B, Mode C (Birth/Update/Delete),
/// Mode D, mixed segment, and read queries (`ReadQuerySelectTag`, `ReadQueryGroupByTag`)
/// are all genuinely executed (count > 0).
async test "m02_s2_02_10_seed_full_path_calibration_slice_pg: 10 seeds x full write/read paths 4-way equality & op tag coverage" {
  @driver.with_isolated_pg_db("m02_s2_10_seeds", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let mod = m02s2_build_calibration_module()
    let plan = @plan.compile_modules([mod]) catch {
      @plan.PlanError::OutcomeColumnNotVisible(interaction~, entity~, col~) =>
        fail(
          "OutcomeColumnNotVisible(interaction=\{interaction}, entity=\{entity}, col=\{col})",
        )
      @plan.PlanError::QueryColumnNotVisible(query~, entity~, col~) =>
        fail(
          "QueryColumnNotVisible(query=\{query}, entity=\{entity}, col=\{col})",
        )
      @plan.PlanError::OnlyByPredicateMissing(query~, entity~, col~) =>
        fail(
          "OnlyByPredicateMissing(query=\{query}, entity=\{entity}, col=\{col})",
        )
      @plan.PlanError::ImplicitConfidentialControlFlowLeak(
        interaction~,
        reason~,
      ) =>
        fail(
          "ImplicitConfidentialControlFlowLeak(interaction=\{interaction}, reason=\{reason})",
        )
      @plan.PlanError::CompileNeedsOrder(decls~, reason~) =>
        fail("CompileNeedsOrder(decls=\{decls.length()}, reason=\{reason})")
      err => raise err
    }

    // Verify statically that `run_mixed_segment_d_and_c` Layer 0 is genuinely a mixed segment
    // (contains BOTH a Mode D fold entity AND a Mode C set entity in the same layer!)
    let mixed_plan = plan.interaction("run_mixed_segment_d_and_c").unwrap()
    assert_true(mixed_plan.layers.length() > 0)
    assert_true(mixed_plan.layers[0].fold_entities.length() > 0)
    assert_true(mixed_plan.layers[0].set_entities.length() > 0)

    let eng = @engine.Engine::open(pg, plan)
    let oracle = RefOracleDb::new([mod])
    eng.reset_executed_op_tags()

    let mut mixed_segment_both_hit_count : Int32 = 0

    for seed = 1; seed <= 10; seed = seed + 1 {
      if seed > 1 {
        let _ = pg.execute(
          "TRUNCATE TABLE \"cal_doc\", \"cal_item\", \"cal_kp\", \"cal_parent\", \"cal_kv\", \"cal_mix\", \"cal_war_a\", \"cal_war_b\", \"cal_user\", \"_Change_\" CASCADE",
          [],
        )
        oracle.reset()
      }

      let rng = M02S2Rng::new(seed.reinterpret_as_uint() * 2654435761U + 101U)
      let mut step : Int32 = 0
      let item_ids : Array[String] = []
      let parent_ids : Array[String] = []
      let cats = ["c0", "c1", "c2"]

      fn make_queries(
        seed_i : Int32,
        step_i : Int32,
      ) -> Array[(String, @engine.QueryInput)] {
        let caller_opt : String? = match (seed_i + step_i) % 3 {
          0 => None
          1 => Some("u_alice")
          _ => Some("u_bob")
        }
        let tok_val : @driver.SqlValue = match (seed_i + step_i) % 4 {
          0 => @driver.SqlValue::Null
          1 => @driver.SqlValue::Text("tok_p1")
          2 => @driver.SqlValue::Text("tok_d1")
          _ => @driver.SqlValue::Text("tok_other")
        }
        [
          (
            "q_doc_join_3vl",
            @engine.QueryInput::new(
              params=Map([("access_token", tok_val)]),
              caller_id=caller_opt,
            ),
          ),
          (
            "q_parent_rel",
            @engine.QueryInput::new(
              params=Map([
                ("access_token", tok_val),
                ("min_items", @driver.SqlValue::Int((step_i % 2).to_int64())),
              ]),
              caller_id=caller_opt,
            ),
          ),
          ("q_item_groupby", @engine.QueryInput::new()),
        ]
      }

      // Step 1-2: Seed users (tests CreatedIds + Secret column excluded from `_Change_`)
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_alice")),
            ("name", @driver.SqlValue::Text("Alice")),
            ("pin", @driver.SqlValue::Text("pin_secret_\{seed}")),
          ]),
        ),
        make_queries(seed, step),
      )
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_bob")),
            ("name", @driver.SqlValue::Text("Bob")),
            ("pin", @driver.SqlValue::Null),
          ]),
        ),
        make_queries(seed, step),
      )

      // Step 3-5: Mode A WAR pair seed + Mode A execution (non-closing then closing + valid_from_states violation!)
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "seed_war_pair",
        @engine.DispatchInput::new(
          params=Map([
            ("note", @driver.SqlValue::Text("w0_\{seed}")),
            ("val", @driver.SqlValue::Int(seed.to_int64())),
          ]),
        ),
        make_queries(seed, step),
      )
      // Mode A with do_close = NULL (3VL else branch) and do_close = true (then branch), then repeat on closed -> VALID_FROM_STATES_VIOLATION!
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "run_mode_a_war",
        @engine.DispatchInput::new(
          params=Map([
            ("do_close", @driver.SqlValue::Null),
            ("delta", @driver.SqlValue::Int((rng.next_int(7) + 1).to_int64())),
          ]),
        ),
        make_queries(seed, step),
      )
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "run_mode_a_war",
        @engine.DispatchInput::new(
          params=Map([
            ("do_close", @driver.SqlValue::Bool(true)),
            ("delta", @driver.SqlValue::Int((rng.next_int(5) + 1).to_int64())),
          ]),
        ),
        make_queries(seed, step),
      )
      // Now wa1 is "closed": do_close=false commits (Issue #73), do_close=true raises VALID_FROM_STATES_VIOLATION!
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "run_mode_a_war",
        @engine.DispatchInput::new(
          params=Map([
            ("do_close", @driver.SqlValue::Bool(false)),
            ("delta", @driver.SqlValue::Int(2L)),
          ]),
        ),
        make_queries(seed, step),
      )
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "run_mode_a_war",
        @engine.DispatchInput::new(
          params=Map([
            ("do_close", @driver.SqlValue::Bool(true)),
            ("delta", @driver.SqlValue::Int(3L)),
          ]),
        ),
        make_queries(seed, step),
      )

      // Step 8-9: Mode B seed + Mode B execution (`MixedFoldSetSinglePublishTag`)
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "seed_mix",
        @engine.DispatchInput::new(),
        make_queries(seed, step),
      )
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "run_mode_b_mix",
        @engine.DispatchInput::new(
          params=Map([
            ("d1", @driver.SqlValue::Int((rng.next_int(10) + 1).to_int64())),
            ("d2", @driver.SqlValue::Int((rng.next_int(20) + 1).to_int64())),
            ("tag", @driver.SqlValue::Text("mtag_\{seed}")),
          ]),
        ),
        make_queries(seed, step),
      )

      // Step 10: Caller policy refusal check (caller_id=None -> CALLER_POLICY_DENIED)
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "create_parent",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p_denied")),
            ("dept", @driver.SqlValue::Text("d0")),
            ("label", @driver.SqlValue::Text("Nope")),
            ("owner_id", @driver.SqlValue::Text("u_alice")),
            ("access_token", @driver.SqlValue::Null),
          ]),
          caller_id=None,
        ),
        make_queries(seed, step),
      )

      // Step 11-12: Create 2 parents (plus check CheckConstraint failure on empty dept on odd seeds)
      for pi = 1; pi <= 2; pi = pi + 1 {
        let pid = "p\{pi}"
        parent_ids.push(pid)
        step = step + 1
        ref_run_and_verify_step(
          seed,
          step,
          eng,
          oracle,
          "create_parent",
          @engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text(pid)),
              ("dept", @driver.SqlValue::Text("dept_\{pi}")),
              (
                "label",
                if pi == 1 {
                  @driver.SqlValue::Text("Lbl_\{seed}_\{pi}")
                } else {
                  @driver.SqlValue::Null
                },
              ),
              (
                "owner_id",
                @driver.SqlValue::Text(
                  if pi == 1 {
                    "u_alice"
                  } else {
                    "u_bob"
                  },
                ),
              ),
              (
                "access_token",
                if pi == 1 {
                  @driver.SqlValue::Text("tok_p1")
                } else {
                  @driver.SqlValue::Null
                },
              ),
            ]),
            caller_id=Some("u_alice"),
          ),
          make_queries(seed, step),
        )
      }

      // CheckConstraint + on_zero_match_refuse checks
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "create_parent",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p_bad_chk")),
            ("dept", @driver.SqlValue::Text("")),
            ("label", @driver.SqlValue::Null),
            ("owner_id", @driver.SqlValue::Text("u_alice")),
            ("access_token", @driver.SqlValue::Null),
          ]),
          caller_id=Some("u_alice"),
        ),
        make_queries(seed, step),
      )
      step = step + 1
      ref_run_and_verify_step(
        seed,
        step,
        eng,
        oracle,
        "edit_parent_label",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p_missing")),
            ("label", @driver.SqlValue::Text("ghost")),
          ]),
        ),
        make_queries(seed, step),
      )

      // Seed docs for 3VL LEFT JOIN + PolicySpec (including hidden excluded doc & NULL parent_id)
      for di = 1; di <= 3; di = di + 1 {
        step = step + 1
        ref_run_and_verify_step(
          seed,
          step,
          eng,
          oracle,
          "create_doc",
          @engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("d\{di}")),
              (
                "owner_id",
                @driver.SqlValue::Text(
                  if di == 1 {
                    "u_alice"
                  } else {
                    "u_bob"
                  },
                ),
              ),
              (
                "access_token",
                match di {
                  1 => @driver.SqlValue::Text("tok_d1")
                  2 => @driver.SqlValue::Null
                  _ => @driver.SqlValue::Text("tok_d3")
                },
              ),
              (
                "title",
                @driver.SqlValue::Text(
                  if di == 3 {
                    "hidden"
                  } else {
                    "Doc_\{seed}_\{di}"
                  },
                ),
              ),
              (
                "parent_id",
                match di {
                  1 => @driver.SqlValue::Text("p1")
                  2 => @driver.SqlValue::Text("p2")
                  _ => @driver.SqlValue::Null
                },
              ),
            ]),
          ),
          make_queries(seed, step),
        )
      }

      // Randomized write sequence (12 steps per seed):
      // exercises Mode C Birth/Update/Delete, MatchKeyOrBorn, Mode D fold, Mixed segment,
      // Lookup reverse refresh, GroupAggregate (6 ops), Extremum, KP birth/update/delete-zero/re-birth,
      // UniqueConstraint, Branch Refuse, GateDecl refusal, and multi-layer cascade!
      for k = 0; k < 12; k = k + 1 {
        step = step + 1
        let choice = if k < 4 {
          0 // Add items first so aggregates/KP/Extremum are populated
        } else if k == 4 {
          1 // Update parent label -> Lookup reverse refresh
        } else if k == 5 {
          2 // MatchKeyOrBorn birth then existing
        } else if k == 6 {
          3 // Mixed segment (Mode D + Mode C in Layer 0!)
        } else if k == 7 {
          4 // Direct close gate refusal (when p1 has held items)
        } else if k == 8 {
          5 // Edit item (including branch refusal or NULLs)
        } else if k == 9 {
          6 // Delete item (Mode C Delete + KP delete-zero!)
        } else if k == 10 {
          7 // Multi-layer cascade close p1 (L0 -> L1 cancel -> L2 MatchUpFk closed + Gate pass)
        } else {
          rng.next_int(7)
        }

        match choice {
          0 => {
            let iid = "it_\{seed}_\{k}"
            let pid = parent_ids[rng.next_int(parent_ids.length())]
            let cat = cats[rng.next_int(cats.length())]
            let amt : @driver.SqlValue = if rng.next_int(4) == 0 {
              @driver.SqlValue::Null
            } else {
              let v = (rng.next_int(50) - 10) * 25
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(v),
                scale=2,
              )
            }
            let wt : @driver.SqlValue = if rng.next_int(4) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Int((rng.next_int(5) - 1).to_int64())
            }
            let rank : @driver.SqlValue = if rng.next_int(4) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Int(rng.next_int(10).to_int64())
            }
            let ok : @driver.SqlValue = match rng.next_int(3) {
              0 => @driver.SqlValue::Null
              1 => @driver.SqlValue::Bool(true)
              _ => @driver.SqlValue::Bool(false)
            }
            let code : @driver.SqlValue = if k == 3 && seed % 2 == 0 {
              // Deliberately duplicate code from k==0 on even seeds to test UniqueConstraint rollback!
              @driver.SqlValue::Text("CODE_\{seed}_0")
            } else if rng.next_int(3) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Text("CODE_\{seed}_\{k}")
            }
            let caller_opt : String? = if k == 2 && seed % 3 == 0 {
              // Test caller_guards refusal
              Some("u_nobody")
            } else {
              Some("u_alice")
            }
            let prev_cnt = oracle.tables["cal_item"].length()
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "add_item",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(iid)),
                  ("parent_id", @driver.SqlValue::Text(pid)),
                  ("cat", @driver.SqlValue::Text(cat)),
                  ("code", code),
                  ("amt", amt),
                  ("wt", wt),
                  ("rank", rank),
                  ("ok", ok),
                  ("note", @driver.SqlValue::Text("n_\{k}")),
                ]),
                caller_id=caller_opt,
              ),
              make_queries(seed, step),
            )
            if oracle.tables["cal_item"].length() > prev_cnt {
              item_ids.push(iid)
            }
          }
          1 => {
            let pid = parent_ids[rng.next_int(parent_ids.length())]
            let lbl = if rng.next_int(3) == 0 {
              @driver.SqlValue::Null
            } else {
              @driver.SqlValue::Text("UpdLbl_\{seed}_\{k}")
            }
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "edit_parent_label",
              @engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text(pid)), ("label", lbl)]),
              ),
              make_queries(seed, step),
            )
          }
          2 => {
            // Upsert kv twice: first on_born, second on_existing (exercises KeyOrBornBranch both arms!)
            let kid = "kv_1"
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "upsert_kv",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(kid)),
                  ("v1", @driver.SqlValue::Int(10L)),
                  ("v2", @driver.SqlValue::Int(100L)),
                ]),
              ),
              make_queries(seed, step),
            )
            step = step + 1
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "upsert_kv",
              @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(kid)),
                  (
                    "v1",
                    if seed % 2 == 0 {
                      @driver.SqlValue::Null
                    } else {
                      @driver.SqlValue::Int(5L)
                    },
                  ),
                  ("v2", @driver.SqlValue::Int(200L)),
                ]),
              ),
              make_queries(seed, step),
            )
          }
          3 => {
            // Mixed segment: Layer 0 executes BOTH Mode D (`cal_kv`) AND Mode C (`cal_war_b`)!
            let pre_fold = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
            )
            let pre_set = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
            )
            let do_refuse = seed % 5 == 0 && k == 6
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "run_mixed_segment_d_and_c",
              @engine.DispatchInput::new(
                params=Map([
                  ("kv_id", @driver.SqlValue::Text("kv_1")),
                  (
                    "d1",
                    if seed % 3 == 0 {
                      @driver.SqlValue::Null
                    } else {
                      @driver.SqlValue::Int(7L)
                    },
                  ),
                  ("d2", @driver.SqlValue::Int(3L)),
                  ("refuse_me", @driver.SqlValue::Bool(do_refuse)),
                  ("note", @driver.SqlValue::Text("mix_seg_\{seed}_\{k}")),
                ]),
              ),
              make_queries(seed, step),
            )
            let post_fold = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
            )
            let post_set = m02s2_tag_count(
              eng.executed_op_tag_counts(),
              @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
            )
            if !do_refuse && post_fold > pre_fold && post_set > pre_set {
              mixed_segment_both_hit_count = mixed_segment_both_hit_count + 1
            }
          }
          4 =>
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "direct_close_parent",
              @engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text("p1"))]),
              ),
              make_queries(seed, step),
            )
          5 =>
            if item_ids.length() > 0 {
              let iid = item_ids[rng.next_int(item_ids.length())]
              let wt_v : @driver.SqlValue = if seed % 2 == 1 && k == 8 {
                @driver.SqlValue::Int(-200L) // Triggers Branch Refuse("ERR_WEIGHT_TOO_LOW")
              } else if seed % 2 == 0 && k == 8 {
                @driver.SqlValue::Int(-50L) // Triggers Branch TransitionStmt::Skip
              } else {
                @driver.SqlValue::Int((rng.next_int(6) + 1).to_int64())
              }
              ref_run_and_verify_step(
                seed,
                step,
                eng,
                oracle,
                "edit_item",
                @engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text(iid)),
                    (
                      "amt",
                      @driver.SqlValue::decimal_from_unscaled(
                        @bigint.BigInt::from_int((rng.next_int(40) + 1) * 15),
                        scale=2,
                      ),
                    ),
                    ("wt", wt_v),
                    ("rank", @driver.SqlValue::Int(rng.next_int(20).to_int64())),
                    ("ok", @driver.SqlValue::Bool(rng.next_int(2) == 0)),
                    ("note", @driver.SqlValue::Text("edited_\{k}")),
                  ]),
                ),
                make_queries(seed, step),
              )
            }
          6 =>
            if item_ids.length() > 0 {
              let idx = rng.next_int(item_ids.length())
              let iid = item_ids[idx]
              ref_run_and_verify_step(
                seed,
                step,
                eng,
                oracle,
                "delete_item",
                @engine.DispatchInput::new(
                  params=Map([("id", @driver.SqlValue::Text(iid))]),
                ),
                make_queries(seed, step),
              )
            }
          _ =>
            ref_run_and_verify_step(
              seed,
              step,
              eng,
              oracle,
              "close_parent_cascade",
              @engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text("p1"))]),
              ),
              make_queries(seed, step),
            )
        }
      }
    }

    // Assert ALL required execution paths were genuinely hit via Engine::executed_op_tag_counts()!
    let counts = eng.executed_op_tag_counts()
    let mode_a_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag,
    )
    let mode_b_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag,
    )
    let mode_c_birth_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
    )
    let mode_c_upd_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
    )
    let mode_c_del_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::SetDeleteWithChangeTag,
    )
    let mode_d_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
    )
    let read_sel_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::ReadQuerySelectTag,
    )
    let read_grp_cnt = m02s2_tag_count(
      counts,
      @sql_compiler.PlanOpTag::ReadQueryGroupByTag,
    )

    println(
      "M02-S2 10-seed op_tag_counts: modeA=\{mode_a_cnt} modeB=\{mode_b_cnt} modeC_birth=\{mode_c_birth_cnt} modeC_upd=\{mode_c_upd_cnt} modeC_del=\{mode_c_del_cnt} modeD=\{mode_d_cnt} mixed_seg_both=\{mixed_segment_both_hit_count} read_sel=\{read_sel_cnt} read_grp=\{read_grp_cnt}",
    )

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
      mixed_segment_both_hit_count > 0,
      msg="expected mixed segment layer hitting both Mode D and Mode C > 0",
    )
    assert_true(read_sel_cnt > 0, msg="expected ReadQuerySelectTag > 0")
    assert_true(read_grp_cnt > 0, msg="expected ReadQueryGroupByTag > 0")
  })
}
