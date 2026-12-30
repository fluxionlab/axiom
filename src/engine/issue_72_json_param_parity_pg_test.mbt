///|
/// Regression & parity suite for GitHub issue #72:
/// Mode C, Mode D (`Expr::JsonObject`), and read queries MUST identically validate
/// scalar `ColumnValueType::Json` parameters and `Expr::JsonObject` JSON-typed fields
/// (RFC 8259, depth <= `MAX_JSON_DEPTH` (256), no NUL bytes / lone UTF-16 surrogates,
/// no duplicate keys, PG 18 numeric bounds, and no non-Text/Null scalar payloads),
/// without silently coercing invalid JSON into quoted JSON strings.

///|
priv enum I72Doc {
  Witness
}

///|
fn i72_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn i72_text_of(units : Array[Int32]) -> String {
  let out = StringBuilder()
  for unit in units {
    out.write_char(unit.unsafe_to_char())
  }
  out.to_string()
}

///|
fn i72_build_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth, _ent, (c_meta, c_wrapped, c_seq)) = @ontology.define_entity(
    I72Doc::Witness,
    "i72_doc",
    fn(m) {
      (
        m.registered_json("meta", nullable=true),
        m.registered_json("wrapped", nullable=true),
        m.registered_int("seq"),
      )
    },
  )

  let b_seed = auth.export_birth(
    "b_seed",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth, c_meta, @ontology.Expr::Param("meta")),
      @ontology.birth_set(auth, c_seq, @ontology.Expr::LitInt(0L)),
    ]),
  )

  let wrap_expr = @ontology.Expr::JsonObject(fields=[
    ("meta", @ontology.Expr::Param("meta")),
    ("note", @ontology.Expr::Param("note")),
  ])

  let tr_wrap_c = auth.export_transition(
    "tr_wrap_c",
    body=@ontology.patch_stmt([@ontology.patch_set(auth, c_wrapped, wrap_expr)]),
  )

  let tr_wrap_d1 = auth.export_transition(
    "tr_wrap_d1",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_seq, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_wrap_d2 = auth.export_transition(
    "tr_wrap_d2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_seq, @ontology.Expr::LitInt(2L)),
      @ontology.patch_set(auth, c_wrapped, wrap_expr),
    ]),
  )

  let coalesce_bad_expr = @ontology.Expr::JsonObject(fields=[
    (
      "k",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Coalesce,
        @ontology.Expr::Param("opt_meta"),
        @ontology.Expr::LitString("{bad"),
      ),
    ),
  ])
  let tr_coalesce_bad_c = auth.export_transition(
    "tr_coalesce_bad_c",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_wrapped, coalesce_bad_expr),
    ]),
  )
  let tr_coalesce_bad_d2 = auth.export_transition(
    "tr_coalesce_bad_d2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_seq, @ontology.Expr::LitInt(3L)),
      @ontology.patch_set(auth, c_wrapped, coalesce_bad_expr),
    ]),
  )

  let coalesce_ok_expr = @ontology.Expr::JsonObject(fields=[
    (
      "k",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Coalesce,
        @ontology.Expr::Param("opt_meta"),
        @ontology.Expr::LitString("{\"ok\":true}"),
      ),
    ),
  ])
  let tr_coalesce_ok_c = auth.export_transition(
    "tr_coalesce_ok_c",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_wrapped, coalesce_ok_expr),
    ]),
  )
  let tr_coalesce_ok_d2 = auth.export_transition(
    "tr_coalesce_ok_d2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, c_seq, @ontology.Expr::LitInt(4L)),
      @ontology.patch_set(auth, c_wrapped, coalesce_ok_expr),
    ]),
  )

  let match_id = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  let q_echo = @ontology.QuerySpec::new(
    name="q_echo_meta",
    entity="i72_doc",
    params=[i72_param("meta", @ontology.ColumnValueType::Json, required=false)],
    projections=[@ontology.project_field(c_meta)],
    computed_projections=[
      (
        "echo",
        @ontology.Expr::JsonObject(fields=[
          ("meta", @ontology.Expr::Param("meta")),
        ]),
      ),
    ],
    order_by=[("id", @ontology.SortDir::AscNullsFirst)],
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "i72_mod",
      entities=[auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_doc",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param("meta", @ontology.ColumnValueType::Json, required=false),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ac_seed",
              b_seed,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "wrap_mode_c",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param("meta", @ontology.ColumnValueType::Json, required=false),
            i72_param("note", @ontology.ColumnValueType::Text, required=false),
          ],
          actions=[
            @ontology.bind_action("ac_wc", tr_wrap_c, match_spec=match_id),
          ],
        ),
        @ontology.InteractionDecl::new(
          "wrap_mode_d",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param("meta", @ontology.ColumnValueType::Json, required=false),
            i72_param("note", @ontology.ColumnValueType::Text, required=false),
          ],
          actions=[
            @ontology.bind_action(
              "ac_wd1",
              tr_wrap_d1,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              decl_ordinal=0,
            ),
            @ontology.bind_action(
              "ac_wd2",
              tr_wrap_d2,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              decl_ordinal=1,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "coalesce_bad_mode_c",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param(
              "opt_meta",
              @ontology.ColumnValueType::Json,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "ac_cbc",
              tr_coalesce_bad_c,
              match_spec=match_id,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "coalesce_bad_mode_d",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param(
              "opt_meta",
              @ontology.ColumnValueType::Json,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "ac_cbd1",
              tr_wrap_d1,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              decl_ordinal=0,
            ),
            @ontology.bind_action(
              "ac_cbd2",
              tr_coalesce_bad_d2,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              decl_ordinal=1,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "coalesce_ok_mode_c",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param(
              "opt_meta",
              @ontology.ColumnValueType::Json,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "ac_coc",
              tr_coalesce_ok_c,
              match_spec=match_id,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "coalesce_ok_mode_d",
          params=[
            i72_param("id", @ontology.ColumnValueType::Text),
            i72_param(
              "opt_meta",
              @ontology.ColumnValueType::Json,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "ac_cod1",
              tr_wrap_d1,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              decl_ordinal=0,
            ),
            @ontology.bind_action(
              "ac_cod2",
              tr_coalesce_ok_d2,
              match_spec=match_id,
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              decl_ordinal=1,
            ),
          ],
        ),
      ],
      queries=[q_echo],
    ),
  ])
}

///|
async test "issue_72_pg: Mode C, Mode D, and read queries identically reject malformed, lone-surrogate, NUL, over-deep, duplicate-key, out-of-range-numeric, and non-text Json params" {
  @driver.with_isolated_pg_db("i72_bad_json", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = i72_build_plan()
    let eng = @engine.Engine::open(pg, plan)

    for id in ["mc", "md"] {
      let _ = eng.dispatch(
        "seed_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(id)),
            ("meta", @driver.SqlValue::Null),
          ]),
        ),
      )
    }

    let raw_high_surr = "{\"k\":\"" + i72_text_of([0xD800]) + "\"}"
    let raw_low_surr = "{\"k\":\"" + i72_text_of([0xDC00]) + "\"}"
    let over_deep_arr = "[".repeat(@text.MAX_JSON_DEPTH + 1) +
      "]".repeat(@text.MAX_JSON_DEPTH + 1)
    let over_deep_obj = "{\"a\":".repeat(@text.MAX_JSON_DEPTH + 1) +
      "1" +
      "}".repeat(@text.MAX_JSON_DEPTH + 1)

    let bad_cases : Array[(String, @driver.SqlValue)] = [
      ("malformed_obj", @driver.SqlValue::Text("{bad")),
      ("empty_text", @driver.SqlValue::Text("")),
      ("trailing_comma", @driver.SqlValue::Text("[1,]")),
      ("escaped_lone_high_surrogate", @driver.SqlValue::Text("\"\\uD800\"")),
      ("escaped_lone_low_surrogate", @driver.SqlValue::Text("\"\\uDC00\"")),
      (
        "nested_escaped_lone_high_surrogate",
        @driver.SqlValue::Text("{\"k\":\"\\uD800\"}"),
      ),
      ("raw_lone_high_surrogate", @driver.SqlValue::Text(raw_high_surr)),
      ("raw_lone_low_surrogate", @driver.SqlValue::Text(raw_low_surr)),
      ("over_deep_array_257", @driver.SqlValue::Text(over_deep_arr)),
      ("over_deep_object_257", @driver.SqlValue::Text(over_deep_obj)),
      ("raw_nul_byte", @driver.SqlValue::Text("{\"k\":\"a\u0000b\"}")),
      ("escaped_nul_byte", @driver.SqlValue::Text("{\"k\":\"a\\u0000b\"}")),
      ("duplicate_keys", @driver.SqlValue::Text("{\"a\":1,\"a\":2}")),
      ("pg_numeric_overflow", @driver.SqlValue::Text("{\"n\":1e200000}")),
      ("non_text_int", @driver.SqlValue::Int(42L)),
      ("non_text_bool", @driver.SqlValue::Bool(true)),
    ]

    for tc in bad_cases {
      let (label, bad_val) = tc

      // Mode D must reject with InvalidParam(name="meta") — never silently coerce to JSON string
      let res_d : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
        eng.dispatch(
          "wrap_mode_d",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("md")),
              ("meta", bad_val),
              ("note", @driver.SqlValue::Text("ok")),
            ]),
          ),
        ),
      ) catch {
        err => Err(err)
      }
      match res_d {
        Err(@engine.EngineError::InvalidParam(name="meta", ..)) => ()
        Err(err) =>
          fail(
            "case '\{label}': expected Mode D InvalidParam(meta), got Err(\{Show::to_string(err)})",
          )
        Ok(_) =>
          fail("case '\{label}': expected Mode D InvalidParam(meta), got Ok")
      }

      // Mode C must identically reject with InvalidParam(name="meta")
      let res_c : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
        eng.dispatch(
          "wrap_mode_c",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("mc")),
              ("meta", bad_val),
              ("note", @driver.SqlValue::Text("ok")),
            ]),
          ),
        ),
      ) catch {
        err => Err(err)
      }
      match res_c {
        Err(@engine.EngineError::InvalidParam(name="meta", ..)) => ()
        Err(err) =>
          fail(
            "case '\{label}': expected Mode C InvalidParam(meta), got Err(\{Show::to_string(err)})",
          )
        Ok(_) =>
          fail("case '\{label}': expected Mode C InvalidParam(meta), got Ok")
      }

      // Read query execution and compile_query_sql must identically reject with InvalidParam(name="meta")
      let res_q : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(
          "q_echo_meta",
          input=@engine.QueryInput::new(params=Map([("meta", bad_val)])),
        ),
      ) catch {
        err => Err(err)
      }
      match res_q {
        Err(@engine.EngineError::InvalidParam(name="meta", ..)) => ()
        Err(err) =>
          fail(
            "case '\{label}': expected Query InvalidParam(meta), got Err(\{Show::to_string(err)})",
          )
        Ok(_) =>
          fail("case '\{label}': expected Query InvalidParam(meta), got Ok")
      }

      let res_cq : Result[
        (@sql_compiler.SqlPlanOp, Array[@driver.SqlValue]),
        @engine.EngineError,
      ] = Ok(
        eng.compile_query_sql(
          "q_echo_meta",
          input=@engine.QueryInput::new(params=Map([("meta", bad_val)])),
        ),
      ) catch {
        err => Err(err)
      }
      match res_cq {
        Err(@engine.EngineError::InvalidParam(name="meta", ..)) => ()
        Err(err) =>
          fail(
            "case '\{label}': expected compile_query_sql InvalidParam(meta), got Err(\{Show::to_string(err)})",
          )
        Ok(_) =>
          fail(
            "case '\{label}': expected compile_query_sql InvalidParam(meta), got Ok",
          )
      }

      // Read query optional_filters on a Json column must also reject with InvalidParam(name="meta")
      let res_opt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(
          "q_echo_meta",
          input=@engine.QueryInput::new(
            optional_filters=Map([("meta", bad_val)]),
          ),
        ),
      ) catch {
        err => Err(err)
      }
      match res_opt {
        Err(@engine.EngineError::InvalidParam(name="meta", ..)) => ()
        Err(err) =>
          fail(
            "case '\{label}': expected optional_filters InvalidParam(meta), got Err(\{Show::to_string(err)})",
          )
        Ok(_) =>
          fail(
            "case '\{label}': expected optional_filters InvalidParam(meta), got Ok",
          )
      }
    }

    // Verify neither row was mutated by any rejected dispatch
    let rows = pg.query(
      "SELECT \"id\", \"wrapped\"::text FROM \"i72_doc\" ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(rows.length(), 2)
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[1].get_at(1), Some(@driver.SqlValue::Null))
  })
}

///|
async test "issue_72_pg: Mode C and Mode D produce identical JsonObject results across valid nested JSON, scalars, surrogate pairs, trailing zeros, NULL, and depth 256" {
  @driver.with_isolated_pg_db("i72_valid_json", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = i72_build_plan()
    let eng = @engine.Engine::open(pg, plan)

    for id in ["mc", "md"] {
      let _ = eng.dispatch(
        "seed_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(id)),
            ("meta", @driver.SqlValue::Null),
          ]),
        ),
      )
    }

    let depth_256 = "[".repeat(@text.MAX_JSON_DEPTH) +
      "]".repeat(@text.MAX_JSON_DEPTH)

    let valid_cases : Array[(String, @driver.SqlValue?, String)] = [
      (
        "nested_obj_arr_trailing_zero",
        Some(
          @driver.SqlValue::Text(
            "{\"arr\":[1,true,null,\"hi\"],\"nested\":{\"price\":10.50}}",
          ),
        ),
        "{bad_plain_text_stays_string",
      ),
      (
        "top_array",
        Some(@driver.SqlValue::Text("[1,\"two\",{\"three\":3.50}]")),
        "plain",
      ),
      ("top_int", Some(@driver.SqlValue::Text("42")), "n"),
      ("top_decimal", Some(@driver.SqlValue::Text("-10.50")), "d"),
      ("top_true", Some(@driver.SqlValue::Text("true")), "t"),
      ("top_false", Some(@driver.SqlValue::Text("false")), "f"),
      ("top_null_json", Some(@driver.SqlValue::Text("null")), "nu"),
      ("top_string", Some(@driver.SqlValue::Text("\"hello world\"")), "s"),
      (
        "valid_surrogate_pair",
        Some(
          @driver.SqlValue::Text(
            "{\"esc\":\"\\uD83D\\uDE00\",\"raw\":\"😀\"}",
          ),
        ),
        "emoji",
      ),
      ("exact_depth_256", Some(@driver.SqlValue::Text(depth_256)), "deep"),
      ("sql_null", Some(@driver.SqlValue::Null), "null_param"),
      ("omitted_optional", None, "omit_param"),
    ]

    for tc in valid_cases {
      let (label, meta_opt, note_val) = tc
      let params_c : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text("mc")),
        ("note", @driver.SqlValue::Text(note_val)),
      ])
      let params_d : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text("md")),
        ("note", @driver.SqlValue::Text(note_val)),
      ])
      let q_params : Map[String, @driver.SqlValue] = Map([])
      match meta_opt {
        Some(v) => {
          params_c["meta"] = v
          params_d["meta"] = v
          q_params["meta"] = v
        }
        None => ()
      }

      eng.reset_executed_op_tags()
      let _ = eng.dispatch(
        "wrap_mode_c",
        input=@engine.DispatchInput::new(params=params_c),
      )
      let mut saw_c = false
      for tag in eng.executed_op_tags() {
        if tag == @sql_compiler.PlanOpTag::SetUpdateWithChangeTag {
          saw_c = true
        }
      }
      assert_true(saw_c)

      eng.reset_executed_op_tags()
      let _ = eng.dispatch(
        "wrap_mode_d",
        input=@engine.DispatchInput::new(params=params_d),
      )
      let mut saw_d = false
      for tag in eng.executed_op_tags() {
        if tag == @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag {
          saw_d = true
        }
      }
      assert_true(saw_d)

      let rows = pg.query(
        "SELECT \"id\", \"wrapped\"::text FROM \"i72_doc\" ORDER BY \"id\" ASC",
        [],
      )
      assert_eq(rows.length(), 2)
      let mc_txt = match rows[0].get_at(1) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("case '\{label}': missing mc wrapped text")
      }
      let md_txt = match rows[1].get_at(1) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("case '\{label}': missing md wrapped text")
      }
      assert_eq(md_txt, mc_txt)

      // Read query must also succeed for all valid Json params
      let qres = eng.query(
        "q_echo_meta",
        input=@engine.QueryInput::new(params=q_params),
      )
      assert_eq(qres.rows.length(), 2)
    }
  })
}

///|
async test "issue_72_pg: Mode D sql_value_to_expr_json rejects malformed JSON fallback in Coalesce without silent string coercion" {
  @driver.with_isolated_pg_db("i72_coalesce_json", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = i72_build_plan()
    let eng = @engine.Engine::open(pg, plan)

    for id in ["mc", "md"] {
      let _ = eng.dispatch(
        "seed_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(id)),
            ("meta", @driver.SqlValue::Null),
          ]),
        ),
      )
    }

    // With opt_meta = Null, Coalesce evaluates to LitString("{bad") inside a JSON-typed expr:
    // both Mode C (PG jsonb cast) and Mode D (sql_value_to_expr_json) MUST reject!
    let bad_c : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "coalesce_bad_mode_c",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("mc")),
            ("opt_meta", @driver.SqlValue::Null),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(bad_c is Err(_))

    let bad_d : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "coalesce_bad_mode_d",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("md")),
            ("opt_meta", @driver.SqlValue::Null),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match bad_d {
      Err(@engine.EngineError::InvalidParam(..)) => ()
      Err(err) =>
        fail(
          "expected Mode D sql_value_to_expr_json InvalidParam on malformed Coalesce fallback, got Err(\{Show::to_string(err)})",
        )
      Ok(_) =>
        fail(
          "expected Mode D sql_value_to_expr_json InvalidParam on malformed Coalesce fallback, got Ok",
        )
    }

    // Valid JSON fallback in Coalesce succeeds identically in Mode C and Mode D
    let _ = eng.dispatch(
      "coalesce_ok_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("mc")),
          ("opt_meta", @driver.SqlValue::Null),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "coalesce_ok_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("md")),
          ("opt_meta", @driver.SqlValue::Null),
        ]),
      ),
    )
    let rows = pg.query(
      "SELECT \"id\", \"wrapped\"::text FROM \"i72_doc\" ORDER BY \"id\" ASC",
      [],
    )
    assert_eq(rows.length(), 2)
    assert_eq(
      rows[0].get_at(1),
      Some(@driver.SqlValue::Text("{\"k\": {\"ok\": true}}")),
    )
    assert_eq(rows[1].get_at(1), rows[0].get_at(1))
  })
}
