///|
/// Regression suite for `DEF-C41-01` .. `DEF-C41-03` (`M-04 / S4.1` structural closure):
/// - `DEF-C41-01`: Fail-Closed `VisibleOr` (missing policy key -> fallback, never bare col),
///   read-query `Expr::EntityCol` ban/closure (bare & `VisibleOr(EntityCol)`, `CountOnly`, `_` tables),
///   and `QueryRelFilter` (`RelExists` & `RelCountCmp` `predicate` + `rhs`) policy-aware `VisibleOr`
///   Paired-World indistinguishability on PG 18.7.
/// - `DEF-C41-02`: `O1` exact distinction between structural addressing keys and value/order/filter
///   dependencies across `Lookup`, `Extremum`, `KeyedProjection`, and `GroupAggregate` (zero
///   `ImmutableRef` exemption for value/order/filter sources).
/// - `DEF-C41-03`: All 5 `dml_sql.mbt` `_Change_` omission paths (`record_changes=false` & pure
///   `Secret` entities) zero `42P18` on PG 18.7, and `"_Idempotency_"` subject erasure completely
///   decoupled from `"_Change_"` (single- & multi-subject `record_changes=false` child entities,
///   admin/system callers, `M in {1, 20, 1000}` O(1) + 5k `EXPLAIN 0 Seq Scan`, canary == 0).

///|
priv enum C41User {
  Witness
}

///|
priv enum C41Doc {
  Witness
}

///|
priv enum C41Post {
  Witness
}

///|
priv enum C41Note {
  Witness
}

///|
priv enum C41CountOnly {
  Witness
}

///|
priv enum C41Partner {
  Witness
}

///|
priv enum C41Item {
  Witness
}

///|
priv enum C41Holder {
  Witness
}

///|
priv enum C41SecretOnly {
  Witness
}

///|
priv enum C41OrdNc {
  Witness
}

///|
priv enum C41DealNc {
  Witness
}

///|
/// `DEF-C41-01`:
/// - `PROBE 1A`: `EntityCol` & `VisibleOr(EntityCol)` in read query -> compile rejected;
/// - `PROBE 1B`: Bare `EntityCol` on `CountOnly` entity & `"_Idempotency_"` -> compile rejected;
/// - `PROBE 2`: `RelExists` & `RelCountCmp` (`predicate` + `rhs`) with `VisibleOr` -> policy-aware
///   Paired-World indistinguishability on PG 18.7;
/// - Fail-Closed `compile_expr_sql(VisibleOr)` with empty policy map -> emits `fallback`, never bare col.
async test "def_c41_01: Fail-Closed VisibleOr, read-query EntityCol ban (row-policy/CountOnly/internal), and QueryRelFilter VisibleOr Paired-World on PG 18.7" {
  @driver.with_isolated_pg_db("def_c41_01_query_closure", async fn(pg) {
    // 0. Structural Fail-Closed check on `compile_expr_sql(VisibleOr)` without authorization map
    let unguarded_vo_sql = @sql_compiler.compile_expr_sql(
      @ontology.Expr::VisibleOr(
        col_expr=@ontology.Expr::TargetCol(entity="any_ent", col="secret_like"),
        fallback=@ontology.Expr::LitString("SAFE_FALLBACK"),
      ),
    )
    assert_false(unguarded_vo_sql.contains("\"secret_like\""))
    assert_true(unguarded_vo_sql.contains("'SAFE_FALLBACK'"))

    // Entities for PROBE 1A, 1B, 2
    let (auth_doc, ent_doc, (doc_owner, doc_title)) = @ontology.define_entity(
      C41Doc::Witness,
      "c41_doc",
      fn(m) {
        let ow = m.fact_string("owner_id")
        let tt = m.registered_string("title")
        (ow, tt)
      },
    )
    let (auth_post, ent_post, (post_doc, post_title, post_sec_cnt)) = @ontology.define_entity(
      C41Post::Witness,
      "c41_post",
      fn(m) {
        let did = m.fact_ref(ent_doc, "doc_id")
        let tt = m.registered_string("title")
        let sc = m.registered_int("secret_cnt")
        (did, tt, sc)
      },
    )
    let (auth_co, _, _) = @ontology.define_entity(
      C41CountOnly::Witness,
      "c41_co",
      fn(m) { m.registered_int("v") },
    )
    let (auth_n2, _, (n2_post, n2_pub, n2_owner, n2_tag)) = @ontology.define_entity(
      C41Note::Witness,
      "c41_n2",
      fn(m) {
        let pid = m.fact_ref(ent_post, "post_id")
        let pub_b = m.registered_bool("is_public")
        let ow = m.fact_string("owner_id")
        let tag = m.registered_string("private_tag")
        (pid, pub_b, ow, tag)
      },
    )
    let _ = (doc_owner, doc_title, post_doc, post_sec_cnt)

    let doc_spec = auth_doc.build_spec()
    let post_spec = auth_post.build_spec()
    let co_spec = auth_co.build_spec()
    let n2_spec = auth_n2.build_spec()

    // PROBE 1A-1: Bare `EntityCol` targeting row-policy-protected entity MUST be rejected!
    let r_1a_bare : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c41_1a1",
          entities=[doc_spec, post_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_doc_owner",
              entity="c41_doc",
              shows_cols=["title"],
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c41_doc", col="owner_id"),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_bare_ec",
              entity="c41_post",
              projections=[@ontology.project_field(post_title)],
              computed_projections=[
                (
                  "bare_ec",
                  @ontology.Expr::EntityCol(
                    entity="c41_doc",
                    row_id_expr=@ontology.Expr::TargetCol(
                      entity="c41_post",
                      col="doc_id",
                    ),
                    col="title",
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_1a_bare {
      Err(@plan.PlanError::InvalidQuerySpec(..)) => ()
      _ =>
        fail(
          "DEF-C41-01(1A-bare): expected InvalidQuerySpec rejecting EntityCol in read query",
        )
    }

    // PROBE 1A-2: `VisibleOr(EntityCol(...))` MUST also be rejected!
    let r_1a_vo : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c41_1a2",
          entities=[doc_spec, post_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_doc_owner",
              entity="c41_doc",
              shows_cols=["title"],
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c41_doc", col="owner_id"),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_vo_ec",
              entity="c41_post",
              projections=[@ontology.project_field(post_title)],
              computed_projections=[
                (
                  "vo_ec",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::EntityCol(
                      entity="c41_doc",
                      row_id_expr=@ontology.Expr::TargetCol(
                        entity="c41_post",
                        col="doc_id",
                      ),
                      col="title",
                    ),
                    fallback=@ontology.Expr::LitString("REDACTED"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_1a_vo {
      Err(@plan.PlanError::InvalidQuerySpec(..)) => ()
      _ =>
        fail(
          "DEF-C41-01(1A-vo): expected InvalidQuerySpec rejecting VisibleOr(EntityCol) in read query",
        )
    }

    // PROBE 1B-1: Bare `EntityCol` on `CountOnly` entity -> compile rejected!
    let r_1b_co : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c41_1b1",
          entities=[doc_spec, post_spec, co_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_co",
              entity="c41_co",
              mode=@ontology.PolicyMode::CountOnly,
              shows_cols=[],
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_ec_co",
              entity="c41_post",
              projections=[@ontology.project_field(post_title)],
              computed_projections=[
                (
                  "co_id",
                  @ontology.Expr::EntityCol(
                    entity="c41_co",
                    row_id_expr=@ontology.Expr::LitString("x"),
                    col="id",
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_1b_co {
      Err(@plan.PlanError::InvalidQuerySpec(..)) => ()
      _ =>
        fail(
          "DEF-C41-01(1B-co): expected InvalidQuerySpec rejecting EntityCol on CountOnly entity",
        )
    }

    // PROBE 1B-2: Bare `EntityCol` on internal `_Idempotency_` table -> compile rejected!
    let r_1b_int : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c41_1b2",
          entities=[doc_spec, post_spec],
          queries=[
            @ontology.QuerySpec::new(
              name="q_ec_int",
              entity="c41_post",
              projections=[@ontology.project_field(post_title)],
              computed_projections=[
                (
                  "idem_id",
                  @ontology.Expr::EntityCol(
                    entity="_Idempotency_",
                    row_id_expr=@ontology.Expr::LitString("x"),
                    col="id",
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_1b_int {
      Err(@plan.PlanError::InvalidQuerySpec(..)) => ()
      _ =>
        fail(
          "DEF-C41-01(1B-int): expected InvalidQuerySpec rejecting EntityCol on _Idempotency_",
        )
    }

    // PROBE 2: `QueryRelFilter` (`RelExists` & `RelCountCmp` predicate + rhs) with `VisibleOr` on PG 18.7
    let b_doc = auth_doc.export_birth(
      "b_doc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_doc, doc_owner, @ontology.Expr::Param("owner")),
        @ontology.birth_set(auth_doc, doc_title, @ontology.Expr::Param("title")),
      ]),
    )
    let b_post = auth_post.export_birth(
      "b_post",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_post,
          post_doc,
          @ontology.Expr::Param("doc_id"),
        ),
        @ontology.birth_set(
          auth_post,
          post_title,
          @ontology.Expr::Param("title"),
        ),
        @ontology.birth_set(
          auth_post,
          post_sec_cnt,
          @ontology.Expr::Param("secret_cnt"),
        ),
      ]),
    )
    let b_n2 = auth_n2.export_birth(
      "b_n2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n2, n2_post, @ontology.Expr::Param("post_id")),
        @ontology.birth_set(auth_n2, n2_pub, @ontology.Expr::Param("is_public")),
        @ontology.birth_set(auth_n2, n2_owner, @ontology.Expr::Param("owner")),
        @ontology.birth_set(auth_n2, n2_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let plan_p2 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c41_p2",
        entities=[doc_spec, post_spec, n2_spec],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_post_pub",
            entity="c41_post",
            shows_cols=["doc_id", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_post_admin",
            entity="c41_post",
            shows_cols=["doc_id", "title", "secret_cnt"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("admin"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_n2_pub",
            entity="c41_n2",
            shows_cols=["post_id", "is_public"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c41_n2", col="is_public"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_n2_owner",
            entity="c41_n2",
            shows_cols=["post_id", "is_public", "private_tag"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c41_n2", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_doc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_doc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_post",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "doc_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "secret_cnt",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ap",
                b_post,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_n2",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "post_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "is_public",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "owner",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "tag",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "an",
                b_n2,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_rel_exists_vo",
            entity="c41_post",
            projections=[@ontology.project_field(post_title)],
            rel_filters=[
              @ontology.QueryRelFilter::RelExists(
                target_entity="c41_n2",
                target_fk_col="post_id",
                root_ref_col="id",
                predicate=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::VisibleOr(
                      col_expr=@ontology.Expr::TargetCol(
                        entity="c41_n2",
                        col="private_tag",
                      ),
                      fallback=@ontology.Expr::LitString("REDACTED"),
                    ),
                    @ontology.Expr::LitString("VIP_SECRET"),
                  ),
                ),
              ),
            ],
          ),
          @ontology.QuerySpec::new(
            name="q_rel_count_rhs_vo",
            entity="c41_post",
            projections=[@ontology.project_field(post_title)],
            rel_filters=[
              @ontology.QueryRelFilter::RelCountCmp(
                target_entity="c41_n2",
                target_fk_col="post_id",
                root_ref_col="id",
                predicate=None,
                op=@ontology.BinaryOp::Eq,
                rhs=@ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c41_post",
                    col="secret_cnt",
                  ),
                  fallback=@ontology.Expr::LitInt(99L),
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan_p2)
    let _ = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("owner", @driver.SqlValue::Text("alice")),
          ("title", @driver.SqlValue::Text("Doc1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_post",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("doc_id", @driver.SqlValue::Text("d1")),
          ("title", @driver.SqlValue::Text("Post1")),
          ("secret_cnt", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_n2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n1")),
          ("post_id", @driver.SqlValue::Text("p1")),
          ("is_public", @driver.SqlValue::Bool(true)),
          ("owner", @driver.SqlValue::Text("alice")),
          ("tag", @driver.SqlValue::Text("VIP_SECRET")),
        ]),
      ),
    )

    // Eve hits `pol_n2_pub` (NOT `pol_n2_owner`), so `VisibleOr(private_tag, "REDACTED")` MUST
    // evaluate to `"REDACTED"` != `"VIP_SECRET"` -> 0 rows!
    let res_eve = eng.query(
      "q_rel_exists_vo",
      input=@engine.QueryInput::new(caller_id=Some("eve")),
    )
    assert_eq(res_eve.rows.length(), 0)

    // Owner `alice` hits `pol_n2_owner`, sees real `private_tag = "VIP_SECRET"` -> 1 row!
    let res_alice = eng.query(
      "q_rel_exists_vo",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(res_alice.rows.length(), 1)

    // `RelCountCmp.rhs` with `VisibleOr(secret_cnt, 99)`:
    // Eve is NOT admin -> rhs evaluates to fallback `99` (1 != 99) -> 0 rows!
    let res_rhs_eve = eng.query(
      "q_rel_count_rhs_vo",
      input=@engine.QueryInput::new(caller_id=Some("eve")),
    )
    assert_eq(res_rhs_eve.rows.length(), 0)

    // Admin sees `secret_cnt = 1` (1 == 1) -> 1 row!
    let res_rhs_admin = eng.query(
      "q_rel_count_rhs_vo",
      input=@engine.QueryInput::new(caller_id=Some("admin")),
    )
    assert_eq(res_rhs_admin.rows.length(), 1)
  })
}

///|
/// `DEF-C41-02`: `O1` exact distinction between structural addressing keys and value/order/filter
/// source columns across `Lookup`, `Extremum`, `KeyedProjection`, and `GroupAggregate`.
test "def_c41_02: O1 forbids leaking shows_cols-hidden ImmutableRef via Lookup/Extremum/KeyedProjection/GroupAggregate value/order/filter" {
  let (auth_p, ent_p, _) = @ontology.define_entity(
    C41Partner::Witness,
    "c41_partner",
    fn(m) { m.registered_string("name") },
  )
  let (auth_item, ent_item, (it_partner, it_title, it_seq)) = @ontology.define_entity(
    C41Item::Witness,
    "c41_item",
    fn(m) {
      let pid = m.fact_ref(ent_p, "partner_id")
      let tt = m.registered_string("title")
      let sq = m.registered_int("seq")
      (pid, tt, sq)
    },
  )
  let _ = (it_partner, it_title, it_seq)

  let (auth_h, _, (h_item, h_leaked)) = @ontology.define_entity(
    C41Holder::Witness,
    "c41_holder",
    fn(m) {
      let iid = m.fact_ref(ent_item, "item_id")
      let lk = m.derived_string("leaked_partner_id", nullable=true)
      (iid, lk)
    },
  )
  let _ = h_item
  let d_lkp = auth_h.define_derived(
    h_leaked,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("item_id"),
      target_entity="c41_item",
      target_col="partner_id",
    ),
  )

  // 2A: Lookup projecting `shows_cols`-hidden `ImmutableRef` `c41_item.partner_id` -> DerivedSensitivityLeak
  let r_lkp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c41_02_lkp",
        entities=[
          auth_p.build_spec(),
          auth_item.build_spec(),
          auth_h.build_spec(derived=[d_lkp]),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_item_hide_partner",
            entity="c41_item",
            shows_cols=["title", "seq"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_holder_pub",
            entity="c41_holder",
            shows_cols=["item_id", "leaked_partner_id"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_lkp {
    Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c41_holder",
        col="leaked_partner_id",
        source_entity="c41_item",
        source_col="partner_id",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C41-02(Lookup): expected DerivedSensitivityLeak for Lookup(target_col=hidden ImmutableRef)",
      )
  }

  // 2B: Extremum value_col reading `shows_cols`-hidden `ImmutableRef` -> DerivedSensitivityLeak
  let (auth_h2, ent_h2, h2_latest) = @ontology.define_entity(
    C41Holder::Witness,
    "c41_holder2",
    fn(m) { m.derived_string("latest_partner", nullable=true) },
  )
  let (auth_i2, _, _) = @ontology.define_entity(C41Item::Witness, "c41_item2", fn(
    m,
  ) {
    let hid = m.fact_ref(ent_h2, "holder_id")
    let pid = m.fact_ref(ent_p, "partner_id")
    let sq = m.registered_int("seq")
    (hid, pid, sq)
  })
  let d_ext = auth_h2.define_derived(
    h2_latest,
    @ontology.DerivedDef::Extremum(
      source_entity="c41_item2",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("holder_id"),
      ]),
      kind=@ontology.ExtremumKind::Latest,
      order_col="seq",
      value_col="partner_id",
      filter=None,
    ),
  )
  let r_ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c41_02_ext",
        entities=[
          auth_p.build_spec(),
          auth_h2.build_spec(derived=[d_ext]),
          auth_i2.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_i2_hide_partner",
            entity="c41_item2",
            shows_cols=["seq"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_h2_pub",
            entity="c41_holder2",
            shows_cols=["latest_partner"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_ext {
    Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c41_holder2",
        col="latest_partner",
        source_entity="c41_item2",
        source_col="partner_id",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C41-02(Extremum): expected DerivedSensitivityLeak for Extremum(value_col=hidden ImmutableRef)",
      )
  }

  // 2C: GroupAggregate filter referencing `shows_cols`-hidden `ImmutableRef` -> DerivedSensitivityLeak
  let (auth_h3, ent_h3, h3_cnt) = @ontology.define_entity(
    C41Holder::Witness,
    "c41_holder3",
    fn(m) { m.derived_int("vip_cnt") },
  )
  let (auth_i3, _, _) = @ontology.define_entity(C41Item::Witness, "c41_item3", fn(
    m,
  ) {
    let hid = m.fact_ref(ent_h3, "holder_id")
    let pid = m.fact_ref(ent_p, "partner_id")
    (hid, pid)
  })
  let d_agg = auth_h3.define_derived(
    h3_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="c41_item3",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("holder_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="c41_item3", col="partner_id"),
          @ontology.Expr::LitString("vip_partner"),
        ),
      ),
    ),
  )
  let r_agg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c41_02_agg",
        entities=[
          auth_p.build_spec(),
          auth_h3.build_spec(derived=[d_agg]),
          auth_i3.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_i3_hide_partner",
            entity="c41_item3",
            shows_cols=[],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("admin"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_i3_pub",
            entity="c41_item3",
            shows_cols=["holder_id"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_h3_pub",
            entity="c41_holder3",
            shows_cols=["vip_cnt"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_agg {
    Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c41_holder3",
        col="vip_cnt",
        source_entity="c41_item3",
        source_col="partner_id",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C41-02(GroupAggregate.filter): expected DerivedSensitivityLeak for hidden ImmutableRef in filter",
      )
  }
}

///|
/// `DEF-C41-03`:
/// - Pure `Secret`-only entity birth & update & colliding fold commit cleanly with ZERO `42P18`
///   and ZERO rows written to `"_Change_"`;
/// - `record_changes=false` single-subject (`c41_ord_nc`) and multi-subject (`c41_deal_nc`) child
///   entities commit cleanly with ZERO `42P18`;
/// - Admin (`caller_id=Some("admin_1")`) and System (`caller_id=None`) dispatches with
///   `idempotency_key` projecting `Personal` columns on `record_changes=false` child entities
///   achieve strictly `0` dynamic `pg_catalog` canary hits after `Engine::erase_subject`, while
///   preserving other subjects' columns and maintaining `M in {1, 20, 1000}` O(1) + 5k `EXPLAIN 0 Seq Scan`.
async test "def_c41_03: zero 42P18 on pure-Secret and record_changes=false DML + _Idempotency_ erasure decoupled from _Change_ with 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c41_03_dml_idem", async fn(pg) {
    let (auth_sec, _, s_pin) = @ontology.define_entity(
      C41SecretOnly::Witness,
      "c41_sec_only",
      fn(m) { m.registered_secret_string("pin") },
    )
    let b_sec = auth_sec.export_birth(
      "b_sec",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sec, s_pin, @ontology.Expr::Param("pin")),
      ]),
    )
    let t_sec_upd = auth_sec.export_transition(
      "t_sec_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sec, s_pin, @ontology.Expr::Param("pin")),
      ]),
    )
    let t_sec_fold1 = auth_sec.export_transition(
      "t_sec_f1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sec, s_pin, @ontology.Expr::Param("p1")),
      ]),
    )
    let t_sec_fold2 = auth_sec.export_transition(
      "t_sec_f2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sec, s_pin, @ontology.Expr::Param("p2")),
      ]),
    )

    let (auth_u, ent_u, u_email) = @ontology.define_entity(
      C41User::Witness,
      "c41_u3",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="c41_u3",
          subject_path=["id"],
          nullable=true,
        )
      },
    )
    let (auth_o, _, (o_uid, o_addr)) = @ontology.define_entity(
      C41OrdNc::Witness,
      "c41_ord_nc",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let addr = m.registered_personal_string(
          "addr",
          subject_entity="c41_u3",
          subject_path=["user_id"],
          nullable=true,
        )
        (uid, addr)
      },
    )
    let (auth_d, _, (d_buyer, d_seller, d_bc, d_sc)) = @ontology.define_entity(
      C41DealNc::Witness,
      "c41_deal_nc",
      fn(m) {
        let bid = m.fact_ref(ent_u, "buyer_id")
        let sid = m.fact_ref(ent_u, "seller_id")
        let bc = m.registered_personal_string(
          "buyer_contact",
          subject_entity="c41_u3",
          subject_path=["buyer_id"],
          nullable=true,
        )
        let sc = m.registered_personal_string(
          "seller_contact",
          subject_entity="c41_u3",
          subject_path=["seller_id"],
          nullable=true,
        )
        (bid, sid, bc, sc)
      },
    )

    let b_u = auth_u.export_birth(
      "b_u3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let b_o = auth_o.export_birth(
      "b_o_nc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_uid, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
      ]),
    )
    let t_o_upd = auth_o.export_transition(
      "t_o_nc_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
      ]),
    )
    let b_d = auth_d.export_birth(
      "b_d_nc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_buyer, @ontology.Expr::Param("buyer_id")),
        @ontology.birth_set(
          auth_d,
          d_seller,
          @ontology.Expr::Param("seller_id"),
        ),
        @ontology.birth_set(auth_d, d_bc, @ontology.Expr::Param("bc")),
        @ontology.birth_set(auth_d, d_sc, @ontology.Expr::Param("sc")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c41_03",
        entities=[
          auth_sec.build_spec(),
          auth_u.build_spec(record_changes=false),
          auth_o.build_spec(record_changes=false, foreign_keys=[
            {
              name: "fk_onc_u",
              child_fk_col: "user_id",
              target_entity: "c41_u3",
              parent_ref_col: "id",
            },
          ]),
          auth_d.build_spec(record_changes=false, foreign_keys=[
            {
              name: "fk_dnc_b",
              child_fk_col: "buyer_id",
              target_entity: "c41_u3",
              parent_ref_col: "id",
            },
            {
              name: "fk_dnc_s",
              child_fk_col: "seller_id",
              target_entity: "c41_u3",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_sec",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pin",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "as",
                b_sec,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_sec",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pin",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "asu",
                t_sec_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "fold_sec",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "p1",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "p2",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "asf1",
                t_sec_fold1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=0,
              ),
              @ontology.bind_action(
                "asf2",
                t_sec_fold2,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=1,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_u3",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c41_u3",
              cols=ReadOnlyArray::from_array([@ontology.project_field(u_email)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_ord_nc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "user_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ao",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c41_ord_nc",
              cols=ReadOnlyArray::from_array([@ontology.project_field(o_addr)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "upd_ord_nc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "aou",
                t_o_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c41_ord_nc",
              cols=ReadOnlyArray::from_array([@ontology.project_field(o_addr)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_deal_nc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "buyer_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "seller_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "bc",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "sc",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c41_deal_nc",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(d_bc),
                @ontology.project_field(d_sc),
              ]),
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // 3A: Pure Secret entity birth + set-update + colliding fold-update MUST all succeed (zero 42P18!)
    let _ = eng.dispatch(
      "create_sec",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("pin", @driver.SqlValue::Text("PIN_1111")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "upd_sec",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("pin", @driver.SqlValue::Text("PIN_2222")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "fold_sec",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("p1", @driver.SqlValue::Text("PIN_3333")),
          ("p2", @driver.SqlValue::Text("PIN_4444")),
        ]),
      ),
    )
    let chg_cnt = s41_query(pg, "SELECT COUNT(*) FROM \"_Change_\"", [])
    assert_eq(chg_cnt[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    let sec_row = s41_query(
      pg,
      "SELECT \"pin\" FROM \"c41_sec_only\" WHERE \"id\" = 's1'",
      [],
    )
    assert_eq(sec_row[0].get_at(0), Some(@driver.SqlValue::Text("PIN_4444")))

    // 3B: `record_changes=false` child & multi-subject entities with admin/system `idempotency_key`
    let _ = eng.dispatch(
      "create_u3",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_bob")),
          ("email", @driver.SqlValue::Text("BOB_NC_EMAIL_KEEP")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_u3",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_carol")),
          ("email", @driver.SqlValue::Text("CAROL_NC_EMAIL_CANARY")),
        ]),
        caller_id=Some("admin_1"),
        idempotency_key=Some("ik_nc_u_carol"),
      ),
    )
    let _ = eng.dispatch(
      "create_ord_nc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("onc_1")),
          ("user_id", @driver.SqlValue::Text("u_carol")),
          ("addr", @driver.SqlValue::Text("CAROL_NC_ORD_CANARY")),
        ]),
        caller_id=Some("admin_1"),
        idempotency_key=Some("ik_nc_ord_carol"),
      ),
    )
    let _ = eng.dispatch(
      "upd_ord_nc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("onc_1")),
          ("addr", @driver.SqlValue::Text("CAROL_NC_ORD_UPD_CANARY")),
        ]),
        caller_id=None,
        idempotency_key=Some("ik_nc_ord_upd_carol"),
      ),
    )
    let _ = eng.dispatch(
      "create_deal_nc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("dnc_1")),
          ("buyer_id", @driver.SqlValue::Text("u_bob")),
          ("seller_id", @driver.SqlValue::Text("u_carol")),
          ("bc", @driver.SqlValue::Text("BOB_NC_BUYER_KEEP")),
          ("sc", @driver.SqlValue::Text("CAROL_NC_DEAL_CANARY")),
        ]),
        caller_id=None,
        idempotency_key=Some("ik_nc_deal_carol"),
      ),
    )

    // Verify `_Change_` is STILL strictly 0 rows (proving zero reliance on `_Change_`!)
    let chg_cnt2 = s41_query(pg, "SELECT COUNT(*) FROM \"_Change_\"", [])
    assert_eq(chg_cnt2[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // Pre-erasure canary hits > 0
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_NC_ORD_CANARY").total_hits > 0,
    )
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_NC_ORD_UPD_CANARY").total_hits >
      0,
    )
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_NC_DEAL_CANARY").total_hits >
      0,
    )

    // Erase Carol -> ALL canaries across all tables including `_Idempotency_` MUST be strictly 0!
    let _ = eng.erase_subject(subject_entity="c41_u3", subject_id="u_carol")
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_NC_EMAIL_CANARY").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_NC_ORD_CANARY").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_NC_ORD_UPD_CANARY").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_NC_DEAL_CANARY").total_hits,
      0,
    )

    // Bob's `buyer_contact` on `dnc_1` remains intact!
    let bob_row = s41_query(
      pg,
      "SELECT \"buyer_contact\", \"seller_contact\" FROM \"c41_deal_nc\" WHERE \"id\" = 'dnc_1'",
      [],
    )
    assert_eq(
      bob_row[0].get_at(0),
      Some(@driver.SqlValue::Text("BOB_NC_BUYER_KEEP")),
    )
    assert_eq(bob_row[0].get_at(1), Some(@driver.SqlValue::Null))

    // 3C: M in {1, 20, 1000} O(1) constant SQL/params/templates + 5,000-row EXPLAIN 0 Seq Scan
    let cdrv = @driver.CountingDriver::new(pg)
    let ceng = @engine.Engine::open(cdrv, plan)
    let mut prev_sql : Int32 = -1
    let mut prev_params : Int32 = -1
    let mut prev_tpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for m_size in [1, 20, 1000] {
      let uid = "u_nc_sc_\{m_size}"
      let _ = eng.dispatch(
        "create_u3",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("e_\{m_size}@ex.com")),
          ]),
          caller_id=Some("admin_scale"),
          idempotency_key=Some("ik_nc_sc_\{m_size}"),
        ),
      )
      s41_exec(
        pg,
        "INSERT INTO \"c41_deal_nc\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_contact\", \"seller_contact\") SELECT 'dnc_s_' || $1::text || '_' || g::text, CASE WHEN g % 2 = 0 THEN $1::text ELSE 'u_bob' END, CASE WHEN g % 2 = 1 THEN $1::text ELSE 'u_bob' END, 'bc', 'sc' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m_size.to_int64())],
      )
      cdrv.reset()
      let _ = ceng.erase_subject(subject_entity="c41_u3", subject_id=uid)
      let snap = cdrv.snapshot()
      assert_eq(snap.tx_attempts, 1)
      if prev_sql < 0 {
        prev_sql = snap.sql_count
        prev_params = snap.total_bound_params
        prev_tpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, prev_sql)
        assert_eq(snap.total_bound_params, prev_params)
        assert_eq(snap.normalized_sql_templates, prev_tpls)
      }
    }

    // 5,000-row EXPLAIN (COSTS OFF) 0 Seq Scan on EVERY compiled erase SQL statement
    s41_exec(
      pg,
      "INSERT INTO \"c41_u3\" (\"id\", \"email\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e_' || g::text FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c41_ord_nc\" (\"id\", \"user_id\", \"addr\") SELECT 'bg_o_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'a' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c41_deal_nc\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_contact\", \"seller_contact\") SELECT 'bg_d_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g % 5000) + 1)::text, 5, '0'), 'bc', 'sc' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"new_val\", \"subject_id\") SELECT g, 0, 'c41_ord_nc', 'bg_o_' || lpad(g::text, 5, '0'), 'addr', 'v', 'bg_u_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\") SELECT 'create_ord_nc', 'ik_bg_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\") SELECT 'c41_ord_nc:bg_o_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'p1', 'ck_' || g::text, 'c41_ord_nc:bg_o_' || lpad(g::text, 5, '0'), g, 0, '{}', 'c41_u3', 'bg_u_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(pg, "ANALYZE", [])

    for op in eng.compile_erase_subject_sql("c41_u3") {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
        if exp.contains("Seq Scan") {
          fail("Seq Scan detected in EXPLAIN for:\n\{sql}\nPlan:\n\{exp}")
        }
      }
    }
  })
}
