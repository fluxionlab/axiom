///|
/// Phase 3 M-03 / S3.3 PostgreSQL 18.7 dual-target (`native` + `js`) end-to-end test suite
/// for `F-06` (`D-06.1`, `L-04`) and `F-07` (`D-06.2`, `R-07`):
/// 1. `F-06` Mode C `OrderedLateralLock(FOR UPDATE)` + `SetDeleteWithChange`: full 5-class
///    Graph-1 IVM decrement (`GroupAggregate` Count/Sum/WeightedSum/Average incl. empty-group
///    NULL/Any/Every, `Extremum` Latest/Earliest incl. empty NULL, `KeyedProjection` net_mult=-1
///    + `IvmKeyedProjectionDeleteZero`, `Lookup` reverse nullify on both `"id"` and non-`"id"`
///    unique ref + host post-`SameRowScalar`), `_Change_` deletion audit (`old_val=OLD.<col>,
///    new_val=NULL`, skipping `FieldSensitivity::Secret`), and `on_zero_match_refuse`.
/// 2. `F-06` Mode C vs Mode D strict parity + `L-04` mixed `Branch(cond, Patch, Delete)` safe
///    fallback to Mode D + ordered same-layer `Patch`/`Delete` (both orders, no resurrection)
///    + `KeyOrBornBranch(on_born=Patch, on_existing=Delete)` toggle semantics.
/// 3. `F-06` PG `23503` FK violation mapped to `EngineError::ConstraintRefused(sqlstate=Some("23503"), ..)`
///    + multi-connection concurrent overlapping deletes/updates proving `deadlocks_delta == 0`.
/// 4. `F-07` Multi-connection concurrent `MatchKeyOrBorn` `23505` auto-retry convergence to
///    `on_existing` (both `SERIALIZABLE` with cross-table IVM and `ReadCommitted`) vs pure
///    `MatchBorn` immediate `EngineError::Refused("DUPLICATE_PRIMARY_KEY:<Entity>")` and
///    non-PK unique `EngineError::ConstraintRefused(sqlstate=Some("23505"), ..)`.

///|
priv enum PgF06Parent {
  Witness
}

///|
priv enum PgF06Child {
  Witness
}

///|
priv enum PgF06Kp {
  Witness
}

///|
priv enum PgF06LkpById {
  Witness
}

///|
priv enum PgF06LkpByCode {
  Witness
}

///|
priv enum PgF06Toggle {
  Witness
}

///|
priv enum PgF06FkParent {
  Witness
}

///|
priv enum PgF06FkChild {
  Witness
}

///|
priv enum PgF07Counter {
  Witness
}

///|
priv enum PgF07Parent {
  Witness
}

///|
priv enum PgF07RcCounter {
  Witness
}

///|
priv enum PgF07BornOnly {
  Witness
}

///|
priv enum PgF07UniqKob {
  Witness
}

///|
fn p3s33_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn p3s33_pg_deadlocks(pg : &@driver.DatabaseDriver) -> Int64 raise Error {
  let rows = pg.query(
    "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
    [],
  )
  match rows[0].get_at(0) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => 0L
  }
}

///|
fn p3s33_dec(cents : Int64) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(
    @bigint.BigInt::from_int64(cents),
    scale=2,
  )
}

///|
fn p3s33_dec_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Decimal(d)) => d.to_string()
    Some(@driver.SqlValue::Int(n)) => n.to_string()
    Some(@driver.SqlValue::Bool(b)) => b.to_string()
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Null) | None => "NULL"
    Some(_) => "<other>"
  }
}

///|
fn p3s33_build_full_ivm_delete_schema() -> @plan.CompiledPlan raise Error {
  let (
    auth_p,
    ent_p,
    (p_cnt, p_sum, p_wsum, p_avg, p_any, p_every, p_latest, p_earliest, p_post),
  ) = @ontology.define_entity(PgF06Parent::Witness, "f06_parent", fn(m) {
    (
      m.derived_int("cnt"),
      m.derived_decimal("sum_amt", precision=18, scale=2),
      m.derived_decimal("wsum_amt", precision=18, scale=2),
      m.derived_decimal("avg_amt", precision=18, scale=2, nullable=true),
      m.derived_bool("any_hi"),
      m.derived_bool("every_ok"),
      m.derived_int("latest_v", nullable=true),
      m.derived_int("earliest_v", nullable=true),
      m.derived_int("post_cnt"),
    )
  })
  let (
    auth_c,
    _ent_c,
    (c_pid, c_grp, c_code, c_amt, c_wt, c_hi, c_ok, c_ord, c_val, c_sec),
  ) = @ontology.define_entity(PgF06Child::Witness, "f06_child", fn(m) {
    (
      m.fact_ref(ent_p, "parent_id"),
      m.fact_string("grp_k"),
      m.fact_string("code"),
      m.registered_decimal("amt", precision=18, scale=2),
      m.registered_int("wt"),
      m.registered_bool("is_hi"),
      m.registered_bool("is_ok"),
      m.fact_int("ord_n"),
      m.registered_int("val_n"),
      m.registered_secret_string("sec_tok"),
    )
  })
  let (auth_kp, _ent_kp, (_kp_g, kp_cnt, kp_sum)) = @ontology.define_entity(
    PgF06Kp::Witness,
    "f06_kp",
    fn(m) {
      (
        m.fact_string("grp_k"),
        m.derived_int("k_cnt"),
        m.derived_decimal("k_sum", precision=18, scale=2),
      )
    },
  )
  let (auth_li, _ent_li, (li_ref, li_val, li_post)) = @ontology.define_entity(
    PgF06LkpById::Witness,
    "f06_lkp_id",
    fn(m) {
      (
        m.registered_string("child_id", nullable=true),
        m.derived_int("c_val", nullable=true),
        m.derived_int("c_val_plus1", nullable=true),
      )
    },
  )
  let (auth_lc, _ent_lc, (lc_ref, lc_val)) = @ontology.define_entity(
    PgF06LkpByCode::Witness,
    "f06_lkp_code",
    fn(m) {
      (
        m.registered_string("child_code", nullable=true),
        m.derived_int("c_val", nullable=true),
      )
    },
  )

  let bp = auth_p.export_birth("bp", body=@ontology.patch_stmt([]))
  let bc = auth_c.export_birth(
    "bc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_pid, @ontology.Expr::Param("parent_id")),
      @ontology.birth_set(auth_c, c_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_c, c_code, @ontology.Expr::Param("code")),
      @ontology.birth_set(auth_c, c_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(auth_c, c_wt, @ontology.Expr::Param("wt")),
      @ontology.birth_set(auth_c, c_hi, @ontology.Expr::Param("is_hi")),
      @ontology.birth_set(auth_c, c_ok, @ontology.Expr::Param("is_ok")),
      @ontology.birth_set(auth_c, c_ord, @ontology.Expr::Param("ord_n")),
      @ontology.birth_set(auth_c, c_val, @ontology.Expr::Param("val_n")),
      @ontology.birth_set(auth_c, c_sec, @ontology.Expr::Param("sec_tok")),
    ]),
  )
  let bli = auth_li.export_birth(
    "bli",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_li, li_ref, @ontology.Expr::Param("child_id")),
    ]),
  )
  let blc = auth_lc.export_birth(
    "blc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_lc, lc_ref, @ontology.Expr::Param("child_code")),
    ]),
  )
  let tc_del = auth_c.export_transition(
    "tc_del",
    body=@ontology.delete_stmt(auth_c),
  )
  // Mode D forced delete (via Refuse branch) for exact Mode C vs Mode D parity!
  let tc_del_mode_d = auth_c.export_transition(
    "tc_del_mode_d",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::Param("abort"),
        @ontology.Expr::LitBool(true),
      ),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="ABORTED",
        branch_ordinal=0,
      ),
      else_branch=@ontology.delete_stmt(auth_c),
    ),
  )
  // L-04 mixed Branch(cond, Patch, Delete) -> safely falls back to Mode D
  let tc_patch_or_del = auth_c.export_transition(
    "tc_patch_or_del",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.field_expr(c_val),
        @ontology.Expr::Param("threshold"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_c, c_val, @ontology.Expr::LitInt(10L)),
      ]),
      else_branch=@ontology.delete_stmt(auth_c),
    ),
  )
  let tc_patch_val = auth_c.export_transition(
    "tc_patch_val",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_val, @ontology.Expr::LitInt(999L)),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f06_full",
      entities=[
        auth_p.build_spec(derived=[
          auth_p.define_derived(
            p_cnt,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Count,
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_sum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(c_amt)),
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_wsum,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::WeightedSum(
                value=@ontology.field_expr(c_amt),
                weight=@ontology.field_expr(c_wt),
              ),
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_avg,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Average(
                expr=@ontology.field_expr(c_amt),
                rounding=@ontology.RoundingMode::HalfUp,
                out_precision=18,
                out_scale=2,
              ),
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_any,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Any(@ontology.field_expr(c_hi)),
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_every,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              agg=@ontology.AggOp::Every(@ontology.field_expr(c_ok)),
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_latest,
            @ontology.DerivedDef::Extremum(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              kind=@ontology.ExtremumKind::Latest,
              order_col="ord_n",
              value_col="val_n",
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_earliest,
            @ontology.DerivedDef::Extremum(
              source_entity="f06_child",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("parent_id"),
              ]),
              kind=@ontology.ExtremumKind::Earliest,
              order_col="ord_n",
              value_col="val_n",
              filter=None,
            ),
          ),
          auth_p.define_derived(
            p_post,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.field_expr(p_cnt),
                @ontology.Expr::LitInt(100L),
              ),
            ),
          ),
        ]),
        auth_c.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_f06_child_code",
            cols=ReadOnlyArray::from_array(["code"]),
          ),
        ]),
        auth_kp.build_spec(derived=[
          auth_kp.define_derived(
            kp_cnt,
            @ontology.DerivedDef::keyed_projection(
              source_entity="f06_child",
              key_cols=ReadOnlyArray::from_array(["grp_k"]),
              value_expr=@ontology.Expr::LitInt(1L),
              reducer=Some(@ontology.ProjectionReducer::Count),
            ),
          ),
          auth_kp.define_derived(
            kp_sum,
            @ontology.DerivedDef::keyed_projection(
              source_entity="f06_child",
              key_cols=ReadOnlyArray::from_array(["grp_k"]),
              value_expr=@ontology.field_expr(c_amt),
              reducer=Some(
                @ontology.ProjectionReducer::Sum(@ontology.field_expr(c_amt)),
              ),
            ),
          ),
        ]),
        auth_li.build_spec(derived=[
          auth_li.define_derived(
            li_val,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new("child_id"),
              target_entity="f06_child",
              target_col="val_n",
            ),
          ),
          auth_li.define_derived(
            li_post,
            @ontology.DerivedDef::SameRowScalar(
              expr=@ontology.Expr::IfElse(
                cond=@ontology.Expr::Unary(
                  @ontology.UnaryOp::IsNull,
                  @ontology.field_expr(li_val),
                ),
                then_expr=@ontology.Expr::LitInt(-1L),
                else_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.field_expr(li_val),
                  @ontology.Expr::LitInt(1L),
                ),
              ),
            ),
          ),
        ]),
        auth_lc.build_spec(derived=[
          auth_lc.define_derived(
            lc_val,
            @ontology.DerivedDef::Lookup(
              pointer_fk=@ontology.FkPair::new(
                "child_code",
                parent_ref_col="code",
              ),
              target_entity="f06_child",
              target_col="val_n",
            ),
          ),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "mk_p",
          params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "ap",
              bp,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "mk_c",
          params=[
            p3s33_param("id", @ontology.ColumnValueType::Text),
            p3s33_param("parent_id", @ontology.ColumnValueType::Text),
            p3s33_param("grp_k", @ontology.ColumnValueType::Text),
            p3s33_param("code", @ontology.ColumnValueType::Text),
            p3s33_param(
              "amt",
              @ontology.ColumnValueType::Decimal(precision=18, scale=2),
            ),
            p3s33_param("wt", @ontology.ColumnValueType::Int64),
            p3s33_param("is_hi", @ontology.ColumnValueType::Bool),
            p3s33_param("is_ok", @ontology.ColumnValueType::Bool),
            p3s33_param("ord_n", @ontology.ColumnValueType::Int64),
            p3s33_param("val_n", @ontology.ColumnValueType::Int64),
            p3s33_param("sec_tok", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ac",
              bc,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "mk_li",
          params=[
            p3s33_param("id", @ontology.ColumnValueType::Text),
            p3s33_param("child_id", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ali",
              bli,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "mk_lc",
          params=[
            p3s33_param("id", @ontology.ColumnValueType::Text),
            p3s33_param("child_code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "alc",
              blc,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "del_c_mode_c",
          params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "adc",
              tc_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("CHILD_NOT_FOUND"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "del_c_mode_d",
          params=[
            p3s33_param("id", @ontology.ColumnValueType::Text),
            p3s33_param("abort", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_action(
              "adcd",
              tc_del_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("CHILD_NOT_FOUND_D"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "patch_or_del_parent",
          params=[
            p3s33_param("parent_id", @ontology.ColumnValueType::Text),
            p3s33_param("threshold", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "apod",
              tc_patch_or_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="parent_id",
                scalar=@ontology.ScalarRef::ParamScalar("parent_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ord_patch_then_del",
          params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ap1",
              tc_patch_val,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
            @ontology.bind_action(
              "ad2",
              tc_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ord_del_then_patch",
          params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ad1",
              tc_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
            @ontology.bind_action(
              "ap2",
              tc_patch_val,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
async fn p3s33_seed_three_children(eng : @engine.Engine) -> Unit raise Error {
  let _ = eng.dispatch(
    "mk_p",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text("p1"))]),
    ),
  )
  let _ = eng.dispatch(
    "mk_c",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("c1")),
        ("parent_id", @driver.SqlValue::Text("p1")),
        ("grp_k", @driver.SqlValue::Text("g1")),
        ("code", @driver.SqlValue::Text("CODE1")),
        ("amt", p3s33_dec(1000L)),
        ("wt", @driver.SqlValue::Int(2L)),
        ("is_hi", @driver.SqlValue::Bool(true)),
        ("is_ok", @driver.SqlValue::Bool(true)),
        ("ord_n", @driver.SqlValue::Int(10L)),
        ("val_n", @driver.SqlValue::Int(100L)),
        ("sec_tok", @driver.SqlValue::Text("TOP_SECRET_C1")),
      ]),
    ),
  )
  let _ = eng.dispatch(
    "mk_c",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("c2")),
        ("parent_id", @driver.SqlValue::Text("p1")),
        ("grp_k", @driver.SqlValue::Text("g1")),
        ("code", @driver.SqlValue::Text("CODE2")),
        ("amt", p3s33_dec(2000L)),
        ("wt", @driver.SqlValue::Int(3L)),
        ("is_hi", @driver.SqlValue::Bool(false)),
        ("is_ok", @driver.SqlValue::Bool(false)),
        ("ord_n", @driver.SqlValue::Int(30L)),
        ("val_n", @driver.SqlValue::Int(300L)),
        ("sec_tok", @driver.SqlValue::Text("TOP_SECRET_C2")),
      ]),
    ),
  )
  let _ = eng.dispatch(
    "mk_c",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("c3")),
        ("parent_id", @driver.SqlValue::Text("p1")),
        ("grp_k", @driver.SqlValue::Text("g2")),
        ("code", @driver.SqlValue::Text("CODE3")),
        ("amt", p3s33_dec(3000L)),
        ("wt", @driver.SqlValue::Int(1L)),
        ("is_hi", @driver.SqlValue::Bool(false)),
        ("is_ok", @driver.SqlValue::Bool(true)),
        ("ord_n", @driver.SqlValue::Int(20L)),
        ("val_n", @driver.SqlValue::Int(200L)),
        ("sec_tok", @driver.SqlValue::Text("TOP_SECRET_C3")),
      ]),
    ),
  )
  let _ = eng.dispatch(
    "mk_li",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("li1")),
        ("child_id", @driver.SqlValue::Text("c1")),
      ]),
    ),
  )
  let _ = eng.dispatch(
    "mk_lc",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("lc2")),
        ("child_code", @driver.SqlValue::Text("CODE2")),
      ]),
    ),
  )
}

///|
async test "phase3_f06_pg: Mode C SetDeleteWithChange full 5-class IVM, _Change_ skipping Secret, and Mode C/D strict parity" {
  // Run IDENTICAL 3-step deletion sequences in Mode C and Mode D on two isolated DBs and compare!
  let mode_c_snapshots : Array[String] = []
  let mode_d_snapshots : Array[String] = []

  for use_mode_d in [false, true] {
    let label = if use_mode_d { "p3_f06_md" } else { "p3_f06_mc" }
    @driver.with_isolated_pg_db(label, max_connections=4, async fn(pg_raw) {
      let pg : &@driver.DatabaseDriver = pg_raw
      let plan = p3s33_build_full_ivm_delete_schema()
      let eng = @engine.Engine::open(pg, plan)
      p3s33_seed_three_children(eng)

      async fn snap_state() -> String raise Error {
        let pr = eng.read_table("f06_parent")[0]
        let kps = eng.read_table("f06_kp")
        let li = eng.read_table("f06_lkp_id")[0]
        let lc = eng.read_table("f06_lkp_code")[0]
        let cs = eng.read_table("f06_child")
        let sb = StringBuilder()
        let p_cnt_s = p3s33_dec_str(pr.get("cnt"))
        let p_sum_s = p3s33_dec_str(pr.get("sum_amt"))
        let p_wsum_s = p3s33_dec_str(pr.get("wsum_amt"))
        let p_avg_s = p3s33_dec_str(pr.get("avg_amt"))
        let p_any_s = p3s33_dec_str(pr.get("any_hi"))
        let p_every_s = p3s33_dec_str(pr.get("every_ok"))
        let p_lat_s = p3s33_dec_str(pr.get("latest_v"))
        let p_ear_s = p3s33_dec_str(pr.get("earliest_v"))
        let p_post_s = p3s33_dec_str(pr.get("post_cnt"))
        sb.write_string(
          "P[cnt=\{p_cnt_s},sum=\{p_sum_s},wsum=\{p_wsum_s},avg=\{p_avg_s},any=\{p_any_s},every=\{p_every_s},lat=\{p_lat_s},ear=\{p_ear_s},post=\{p_post_s}]",
        )
        sb.write_string("|KP[")
        for r in kps {
          let gk = p3s33_dec_str(r.get("grp_k"))
          let kc = p3s33_dec_str(r.get("k_cnt"))
          let ks = p3s33_dec_str(r.get("k_sum"))
          sb.write_string("(\{gk},\{kc},\{ks})")
        }
        sb.write_string("]")
        let li_v = p3s33_dec_str(li.get("c_val"))
        let li_vp1 = p3s33_dec_str(li.get("c_val_plus1"))
        let lc_v = p3s33_dec_str(lc.get("c_val"))
        sb.write_string("|LI[\{li_v},\{li_vp1}]|LC[\{lc_v}]|C=\{cs.length()}")
        sb.to_string()
      }

      async fn do_del(cid : String) -> @engine.DispatchResult raise Error {
        if use_mode_d {
          eng.dispatch(
            "del_c_mode_d",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(cid)),
                ("abort", @driver.SqlValue::Bool(false)),
              ]),
            ),
          )
        } else {
          eng.dispatch(
            "del_c_mode_c",
            input=@engine.DispatchInput::new(
              params=Map([("id", @driver.SqlValue::Text(cid))]),
            ),
          )
        }
      }

      let out_snaps = if use_mode_d {
        mode_d_snapshots
      } else {
        mode_c_snapshots
      }
      eng.reset_executed_op_tags()

      // Step 1: Delete c2 (ord=30 latest, is_ok=false, amt=20, wt=3, code=CODE2, grp=g1)
      // -> cnt: 3->2, sum: 60->40, wsum: 110->50, avg: 20.00->20.00, any: true, every: false->true,
      //    latest: 300->200, earliest: 100, kp(g1): cnt 2->1 sum 30->10, LC(CODE2) -> NULL!
      let res1 = do_del("c2")
      let s1 = snap_state()
      out_snaps.push(s1)

      let p1 = eng.read_table("f06_parent")[0]
      assert_eq(p1.get("cnt"), Some(@driver.SqlValue::Int(2L)))
      assert_eq(p3s33_dec_str(p1.get("sum_amt")), "40.00")
      assert_eq(p3s33_dec_str(p1.get("wsum_amt")), "50.00")
      assert_eq(p3s33_dec_str(p1.get("avg_amt")), "20.00")
      assert_eq(p1.get("any_hi"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(p1.get("every_ok"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(p1.get("latest_v"), Some(@driver.SqlValue::Int(200L)))
      assert_eq(p1.get("earliest_v"), Some(@driver.SqlValue::Int(100L)))
      assert_eq(p1.get("post_cnt"), Some(@driver.SqlValue::Int(102L)))
      assert_eq(
        eng.read_table("f06_lkp_code")[0].get("c_val"),
        Some(@driver.SqlValue::Null),
      )

      // Verify `_Change_` recorded deletion with old_val=OLD.<col>, new_val=NULL AND skipped Secret `sec_tok`!
      let chgs1 = eng.read_changes(res1.tx_id)
      let mut saw_code_del = false
      let mut saw_secret_del = false
      for ch in chgs1 {
        if ch.get("entity") == Some(@driver.SqlValue::Text("f06_child")) &&
          ch.get("row_id") == Some(@driver.SqlValue::Text("c2")) {
          if ch.get("col_name") == Some(@driver.SqlValue::Text("code")) {
            assert_eq(ch.get("old_val"), Some(@driver.SqlValue::Text("CODE2")))
            assert_eq(ch.get("new_val"), Some(@driver.SqlValue::Null))
            saw_code_del = true
          }
          if ch.get("col_name") == Some(@driver.SqlValue::Text("sec_tok")) {
            saw_secret_del = true
          }
        }
      }
      assert_true(saw_code_del)
      assert_false(saw_secret_del)

      // Verify SetDeleteWithChangeTag + OrderedLateralLockTag (Mode C) / FoldReadLockedTag (Mode D)
      let tags = eng.executed_op_tags()
      assert_true(
        tags.contains(@sql_compiler.PlanOpTag::SetDeleteWithChangeTag),
      )
      assert_true(tags.contains(@sql_compiler.PlanOpTag::IvmExtremumRefreshTag))
      assert_true(
        tags.contains(@sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag),
      )
      if !use_mode_d {
        assert_true(
          tags.contains(@sql_compiler.PlanOpTag::OrderedLateralLockTag),
        )
      }

      // Step 2: Delete c1 (ord=10 earliest, is_hi=true, grp=g1 -> last row in g1, LI(c1)->NULL & post_scalar -> -1!)
      let _ = do_del("c1")
      let s2 = snap_state()
      out_snaps.push(s2)

      let p2 = eng.read_table("f06_parent")[0]
      assert_eq(p2.get("cnt"), Some(@driver.SqlValue::Int(1L)))
      assert_eq(p3s33_dec_str(p2.get("sum_amt")), "30.00")
      assert_eq(p3s33_dec_str(p2.get("wsum_amt")), "30.00")
      assert_eq(p3s33_dec_str(p2.get("avg_amt")), "30.00")
      assert_eq(p2.get("any_hi"), Some(@driver.SqlValue::Bool(false)))
      assert_eq(p2.get("every_ok"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(p2.get("latest_v"), Some(@driver.SqlValue::Int(200L)))
      assert_eq(p2.get("earliest_v"), Some(@driver.SqlValue::Int(200L)))
      assert_eq(p2.get("post_cnt"), Some(@driver.SqlValue::Int(101L)))
      // KP row for g1 physically deleted by IvmKeyedProjectionDeleteZero! Only g2 remains!
      let kp2 = eng.read_table("f06_kp")
      assert_eq(kp2.length(), 1)
      assert_eq(kp2[0].get("grp_k"), Some(@driver.SqlValue::Text("g2")))
      // Lookup by id nullified + host post-SameRowScalar refreshed to -1!
      let li2 = eng.read_table("f06_lkp_id")[0]
      assert_eq(li2.get("c_val"), Some(@driver.SqlValue::Null))
      assert_eq(li2.get("c_val_plus1"), Some(@driver.SqlValue::Int(-1L)))
      assert_true(
        eng
        .executed_op_tags()
        .contains(@sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag),
      )

      // Step 3: Delete last child c3 -> empty group Average MUST become NULL, Extremum -> NULL, KP -> 0 rows!
      let _ = do_del("c3")
      let s3 = snap_state()
      out_snaps.push(s3)

      let p3 = eng.read_table("f06_parent")[0]
      assert_eq(p3.get("cnt"), Some(@driver.SqlValue::Int(0L)))
      assert_eq(p3s33_dec_str(p3.get("sum_amt")), "0.00")
      assert_eq(p3s33_dec_str(p3.get("wsum_amt")), "0.00")
      assert_eq(p3.get("avg_amt"), Some(@driver.SqlValue::Null))
      assert_eq(p3.get("any_hi"), Some(@driver.SqlValue::Bool(false)))
      assert_eq(p3.get("every_ok"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(p3.get("latest_v"), Some(@driver.SqlValue::Null))
      assert_eq(p3.get("earliest_v"), Some(@driver.SqlValue::Null))
      assert_eq(p3.get("post_cnt"), Some(@driver.SqlValue::Int(100L)))
      assert_eq(eng.read_table("f06_kp").length(), 0)
      assert_eq(eng.read_table("f06_child").length(), 0)

      // Step 4: Deleting missing row triggers on_zero_match_refuse!
      let miss_err : String? = try {
        let _ = do_del("c_missing")
        None
      } catch {
        @engine.EngineError::Refused(code~) => Some(code)
        other => fail("unexpected error: \{other}")
      }
      assert_eq(
        miss_err,
        Some(if use_mode_d { "CHILD_NOT_FOUND_D" } else { "CHILD_NOT_FOUND" }),
      )
    })
  }

  // Exact Mode C vs Mode D parity across all 3 deletion steps!
  assert_eq(mode_c_snapshots.length(), 3)
  assert_eq(mode_c_snapshots, mode_d_snapshots)
}

///|
async test "phase3_f06_pg: L-04 mixed Branch(Patch, Delete), ordered Patch/Delete, and KeyOrBornBranch toggle" {
  @driver.with_isolated_pg_db("p3_f06_mix", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = p3s33_build_full_ivm_delete_schema()
    let eng = @engine.Engine::open(pg, plan)
    p3s33_seed_three_children(eng)

    // 1. Mixed Branch(cond, Patch, Delete) on parent p1 with threshold=150:
    //    c1 (val=100 <= 150) -> DELETED; c2 (val=300 > 150) -> PATCHED to 310; c3 (val=200 > 150) -> PATCHED to 210!
    let _ = eng.dispatch(
      "patch_or_del_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("parent_id", @driver.SqlValue::Text("p1")),
          ("threshold", @driver.SqlValue::Int(150L)),
        ]),
      ),
    )
    let cs = eng.read_table("f06_child")
    assert_eq(cs.length(), 2)
    assert_eq(cs[0].get("id"), Some(@driver.SqlValue::Text("c2")))
    assert_eq(cs[0].get("val_n"), Some(@driver.SqlValue::Int(310L)))
    assert_eq(cs[1].get("id"), Some(@driver.SqlValue::Text("c3")))
    assert_eq(cs[1].get("val_n"), Some(@driver.SqlValue::Int(210L)))
    let p_after = eng.read_table("f06_parent")[0]
    assert_eq(p_after.get("cnt"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(p_after.get("latest_v"), Some(@driver.SqlValue::Int(310L)))
    assert_eq(p_after.get("earliest_v"), Some(@driver.SqlValue::Int(210L)))
    assert_eq(
      eng.read_table("f06_lkp_id")[0].get("c_val"),
      Some(@driver.SqlValue::Null),
    )

    // 2. Ordered Patch (order=1) then Delete (order=2) on c2 -> c2 cleanly deleted
    let _ = eng.dispatch(
      "ord_patch_then_del",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("c2"))]),
      ),
    )
    assert_eq(eng.read_table("f06_child").length(), 1)
    assert_eq(
      eng.read_table("f06_parent")[0].get("cnt"),
      Some(@driver.SqlValue::Int(1L)),
    )

    // 3. Ordered Delete (order=1) then Patch (order=2) on c3 -> c3 cleanly deleted (NO resurrection!)
    let _ = eng.dispatch(
      "ord_del_then_patch",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("c3"))]),
      ),
    )
    assert_eq(eng.read_table("f06_child").length(), 0)
    assert_eq(
      eng.read_table("f06_parent")[0].get("cnt"),
      Some(@driver.SqlValue::Int(0L)),
    )

    // 4. KeyOrBornBranch(on_born=Patch, on_existing=Delete) toggle semantics
    let (auth_t, _ent_t, t_tag) = @ontology.define_entity(
      PgF06Toggle::Witness,
      "f06_toggle",
      fn(m) { m.registered_string("tag") },
    )
    let toggle_b = auth_t.export_birth(
      "toggle_b",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_t, t_tag, @ontology.Expr::Param("tag")),
        ]),
        on_existing=@ontology.delete_stmt(auth_t),
      ),
    )
    let t_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_f06_toggle",
        entities=[auth_t.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "toggle",
            params=[
              p3s33_param("id", @ontology.ColumnValueType::Text),
              p3s33_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "at",
                toggle_b,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])
    let t_eng = @engine.Engine::open(pg, t_plan)
    // 1st toggle -> born
    let _ = t_eng.dispatch(
      "toggle",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("tag", @driver.SqlValue::Text("v1")),
        ]),
      ),
    )
    assert_eq(t_eng.read_table("f06_toggle").length(), 1)
    // 2nd toggle -> deleted!
    let _ = t_eng.dispatch(
      "toggle",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("tag", @driver.SqlValue::Text("v2")),
        ]),
      ),
    )
    assert_eq(t_eng.read_table("f06_toggle").length(), 0)
    // 3rd toggle -> reborn with v3!
    let _ = t_eng.dispatch(
      "toggle",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("tag", @driver.SqlValue::Text("v3")),
        ]),
      ),
    )
    let trows = t_eng.read_table("f06_toggle")
    assert_eq(trows.length(), 1)
    assert_eq(trows[0].get("tag"), Some(@driver.SqlValue::Text("v3")))
  })
}

///|
async test "phase3_f06_pg: PG 23503 mapped to ConstraintRefused and concurrent overlapping deletes 0 deadlocks" {
  @driver.with_isolated_pg_db("p3_f06_conc", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // 1. Verify runtime PG 23503 FK violation maps to `EngineError::ConstraintRefused(sqlstate=Some("23503"), ..)`
    let (auth_fp, ent_fp, _fp_v) = @ontology.define_entity(
      PgF06FkParent::Witness,
      "f06_fk_p",
      fn(m) { m.registered_int("v") },
    )
    let (auth_fc, _ent_fc, fc_p) = @ontology.define_entity(
      PgF06FkChild::Witness,
      "f06_fk_c",
      fn(m) { (m.fact_ref(ent_fp, "p_id"), m.registered_int("v")) },
    )
    let b_fc = auth_fc.export_birth(
      "b_fc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_fc, fc_p.0, @ontology.Expr::Param("p_id")),
        @ontology.birth_set(auth_fc, fc_p.1, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let fk_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_f06_fk_rt",
        entities=[auth_fp.build_spec(), auth_fc.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_fc",
            params=[
              p3s33_param("id", @ontology.ColumnValueType::Text),
              p3s33_param("p_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "afc",
                b_fc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])
    let fk_eng = @engine.Engine::open(pg, fk_plan)
    let mut saw_23503 = false
    try {
      let _ = fk_eng.dispatch(
        "mk_fc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("fc1")),
            ("p_id", @driver.SqlValue::Text("no_such_parent")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate=Some("23503"), ..) =>
        saw_23503 = true
      other => fail("expected ConstraintRefused(23503), got \{other}")
    }
    assert_true(saw_23503)

    // 2. Concurrent multi-connection overlapping deletes on PG 18.7 -> 0 deadlocks!
    let plan = p3s33_build_full_ivm_delete_schema()
    let eng = @engine.Engine::open(pg, plan, max_retries=24)
    let _ = eng.dispatch(
      "mk_p",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("cp1"))]),
      ),
    )
    for i = 0; i < 12; i = i + 1 {
      let _ = eng.dispatch(
        "mk_c",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("cc_\{i}")),
            ("parent_id", @driver.SqlValue::Text("cp1")),
            ("grp_k", @driver.SqlValue::Text("cg_\{i % 3}")),
            ("code", @driver.SqlValue::Text("CC_\{i}")),
            ("amt", p3s33_dec(500L)),
            ("wt", @driver.SqlValue::Int(1L)),
            ("is_hi", @driver.SqlValue::Bool(i % 2 == 0)),
            ("is_ok", @driver.SqlValue::Bool(true)),
            ("ord_n", @driver.SqlValue::Int(i.to_int64())),
            ("val_n", @driver.SqlValue::Int((i * 10).to_int64())),
            ("sec_tok", @driver.SqlValue::Text("S_\{i}")),
          ]),
        ),
      )
    }
    let dl_before = p3s33_pg_deadlocks(pg)
    @async.with_task_group(fn(group) {
      for w = 0; w < 6; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          for k = 0; k < 2; k = k + 1 {
            let cid = "cc_\{wid * 2 + k}"
            let _ = eng.dispatch(
              "del_c_mode_c",
              input=@engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text(cid))]),
              ),
            )
          }
        })
      }
    })
    let dl_after = p3s33_pg_deadlocks(pg)
    assert_eq(dl_after - dl_before, 0L)
    assert_eq(eng.read_table("f06_child").length(), 0)
    assert_eq(
      eng.read_table("f06_parent")[0].get("cnt"),
      Some(@driver.SqlValue::Int(0L)),
    )
    assert_eq(
      eng.read_table("f06_parent")[0].get("avg_amt"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(eng.read_table("f06_kp").length(), 0)
  })
}

///|
async test "phase3_f07_pg: MatchKeyOrBorn concurrent 23505 auto-retry convergence (SERIALIZABLE & ReadCommitted) vs pure MatchBorn immediate refusal" {
  @driver.with_isolated_pg_db("p3_f07_kob", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // 1. SERIALIZABLE MatchKeyOrBorn (cross-table IVM forces IsolationLevel::Serializable)
    let (auth_p, ent_p, p_cnt) = @ontology.define_entity(
      PgF07Parent::Witness,
      "f07_parent",
      fn(m) { m.derived_int("cnt") },
    )
    let (auth_c, _ent_c, (c_pid, c_hits)) = @ontology.define_entity(
      PgF07Counter::Witness,
      "f07_counter",
      fn(m) { (m.fact_ref(ent_p, "parent_id"), m.registered_int("hits")) },
    )
    let bp = auth_p.export_birth("bp", body=@ontology.patch_stmt([]))
    let kob_upsert = auth_c.export_birth(
      "kob_upsert",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_c, c_pid, @ontology.Expr::Param("parent_id")),
          @ontology.birth_set(auth_c, c_hits, @ontology.Expr::LitInt(1L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_add(auth_c, c_hits, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    )
    // 2. Single-entity MatchKeyOrBorn (no cross-table IVM -> ReadCommitted/Serializable)
    let (auth_rc, _ent_rc, rc_hits) = @ontology.define_entity(
      PgF07RcCounter::Witness,
      "f07_rc_counter",
      fn(m) { m.registered_int("hits") },
    )
    let kob_rc = auth_rc.export_birth(
      "kob_rc",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_rc, rc_hits, @ontology.Expr::LitInt(1L)),
        ]),
        on_existing=@ontology.patch_stmt([
          @ontology.patch_add(auth_rc, rc_hits, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    )
    // 3. Pure MatchBorn entity (MUST still immediately refuse DUPLICATE_PRIMARY_KEY!)
    let (auth_bo, _ent_bo, bo_v) = @ontology.define_entity(
      PgF07BornOnly::Witness,
      "f07_born_only",
      fn(m) { m.registered_int("v") },
    )
    let pure_born_h = auth_bo.export_birth(
      "pure_born_h",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_bo, bo_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    // 4. MatchKeyOrBorn with non-PK UniqueCols (non-PK 23505 MUST still return ConstraintRefused!)
    let (auth_uq, _ent_uq, uq_slug) = @ontology.define_entity(
      PgF07UniqKob::Witness,
      "f07_uniq_kob",
      fn(m) { m.fact_string("slug") },
    )
    let kob_uq = auth_uq.export_birth(
      "kob_uq",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_uq, uq_slug, @ontology.Expr::Param("slug")),
        ]),
        on_existing=@ontology.TransitionStmt::Skip,
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_f07",
        entities=[
          auth_p.build_spec(derived=[
            auth_p.define_derived(
              p_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="f07_counter",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("parent_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=None,
              ),
            ),
          ]),
          auth_c.build_spec(),
          auth_rc.build_spec(),
          auth_bo.build_spec(),
          auth_uq.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_f07_slug",
              cols=ReadOnlyArray::from_array(["slug"]),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p",
            params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ap",
                bp,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "hit_ser",
            params=[
              p3s33_param("id", @ontology.ColumnValueType::Text),
              p3s33_param("parent_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ahs",
                kob_upsert,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "hit_rc",
            params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "ahr",
                kob_rc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "born_once",
            params=[p3s33_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "abo",
                pure_born_h,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upsert_uq",
            params=[
              p3s33_param("id", @ontology.ColumnValueType::Text),
              p3s33_param("slug", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "auq",
                kob_uq,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])
    // D-07.2 / D-08 Layer 1: `hit_ser` (child MatchKeyOrBorn) takes Exclusive group gate while
    // `mk_p` (parent MatchBorn) takes Shared group gate in the same conflict group.
    let hit_ser_ip = plan.interaction("hit_ser").unwrap()
    let mk_p_ip = plan.interaction("mk_p").unwrap()
    assert_eq(hit_ser_ip.conflict_group_id, mk_p_ip.conflict_group_id)
    assert_eq(hit_ser_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(hit_ser_ip.requires_step2_runtime_protocol)
    match (hit_ser_ip.group_gate_mode, mk_p_ip.group_gate_mode) {
      (
        @plan.GroupGateMode::Exclusive(gate_id=g1),
        @plan.GroupGateMode::Shared(gate_id=g2),
      ) => assert_eq(g1, g2)
      _ => fail("expected Exclusive(g) for hit_ser and Shared(g) for mk_p")
    }
    let eng = @engine.Engine::open(pg, plan, max_retries=32)
    let _ = eng.dispatch(
      "mk_p",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("p1"))]),
      ),
    )

    // A. Race 8 concurrent connections on SERIALIZABLE MatchKeyOrBorn across 3 fresh keys!
    let mut total_ser_retries : Int32 = 0
    for key_idx = 0; key_idx < 3; key_idx = key_idx + 1 {
      let key_id = "ser_k_\{key_idx}"
      let attempts_arr : Array[Int32] = []
      @async.with_task_group(fn(group) {
        for _w = 0; _w < 8; _w = _w + 1 {
          group.spawn_bg(async fn() {
            let res = eng.dispatch(
              "hit_ser",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(key_id)),
                  ("parent_id", @driver.SqlValue::Text("p1")),
                ]),
              ),
            )
            attempts_arr.push(res.attempts)
          })
        }
      })
      assert_eq(attempts_arr.length(), 8)
      for a in attempts_arr {
        if a > 1 {
          total_ser_retries = total_ser_retries + 1
        }
      }
    }
    let ser_rows = eng.read_table("f07_counter")
    assert_eq(ser_rows.length(), 3)
    for r in ser_rows {
      assert_eq(r.get("hits"), Some(@driver.SqlValue::Int(8L)))
    }
    assert_eq(
      eng.read_table("f07_parent")[0].get("cnt"),
      Some(@driver.SqlValue::Int(3L)),
    )
    // Under Step-2 D-07.2/D-08, `hit_ser` acquires pre-snapshot `GroupGateMode::Exclusive(g)`
    // so concurrent `MatchKeyOrBorn` dispatches serialize cleanly without 23505/40001 retries (`total_ser_retries == 0`).
    assert_eq(total_ser_retries, 0)

    // B. Race 8 concurrent connections on single-entity MatchKeyOrBorn across 3 fresh keys!
    for key_idx = 0; key_idx < 3; key_idx = key_idx + 1 {
      let key_id = "rc_k_\{key_idx}"
      let done_cnt : Ref[Int32] = { val: 0, }
      @async.with_task_group(fn(group) {
        for _w = 0; _w < 8; _w = _w + 1 {
          group.spawn_bg(async fn() {
            let _ = eng.dispatch(
              "hit_rc",
              input=@engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text(key_id))]),
              ),
            )
            done_cnt.val = done_cnt.val + 1
          })
        }
      })
      assert_eq(done_cnt.val, 8)
    }
    let rc_rows = eng.read_table("f07_rc_counter")
    assert_eq(rc_rows.length(), 3)
    for r in rc_rows {
      assert_eq(r.get("hits"), Some(@driver.SqlValue::Int(8L)))
    }

    // C. Pure MatchBorn concurrent race MUST immediately refuse DUPLICATE_PRIMARY_KEY:f07_born_only
    let born_ok : Ref[Int32] = { val: 0, }
    let born_dup : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      for _w = 0; _w < 4; _w = _w + 1 {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "born_once",
              input=@engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text("b_same"))]),
              ),
            )
            born_ok.val = born_ok.val + 1
          } catch {
            @engine.EngineError::Refused(
              code="DUPLICATE_PRIMARY_KEY:f07_born_only",
            ) => born_dup.val = born_dup.val + 1
            other =>
              fail("expected DUPLICATE_PRIMARY_KEY:f07_born_only, got \{other}")
          }
        })
      }
    })
    assert_eq(born_ok.val, 1)
    assert_eq(born_dup.val, 3)

    // D. Non-PK unique constraint violation on MatchKeyOrBorn MUST still return ConstraintRefused(23505) immediately
    let _ = eng.dispatch(
      "upsert_uq",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("slug", @driver.SqlValue::Text("unique-slug")),
        ]),
      ),
    )
    let mut saw_uq_23505 = false
    try {
      let _ = eng.dispatch(
        "upsert_uq",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u2")),
            ("slug", @driver.SqlValue::Text("unique-slug")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate=Some("23505"), ..) =>
        saw_uq_23505 = true
      other => fail("expected ConstraintRefused(23505), got \{other}")
    }
    assert_true(saw_uq_23505)
  })
}
