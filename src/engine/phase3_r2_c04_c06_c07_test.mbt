///|
/// Phase 3 M-02 / S2.2 PG 18.7 end-to-end regression suite for `R2-C-04`, `R2-C-06`, and `R2-C-07`:
/// - `R2-C-04`:
///   1. `KeysetCursor::encode_token` / `decode_token` lossless lowercase-hex `SqlValue::Bytes`
///      codec + strict hex validation rejecting odd-length / non-hex / prefixed tokens;
///   2. `O3` `IdempotencyPayloadMismatch` distinguishing different `SqlValue::Bytes` payloads;
///   3. `OutcomeSpec::Projected` idempotent replay preserving exact `SqlValue::Bytes`;
///   4. `encode_pg_sql_value_array` `bytea[]` batch write (`MatchBorn` batch + Mode D write-back)
///      on PG 18.7 with zero `22P02` + Mode D `Extremum` unsigned byte lexical order parity;
/// - `R2-C-06`:
///   1. Multi-hop `LEFT JOIN` `computed_projections` (`IsNull`, `Not(IsNotNull)`, `Not(Eq)`,
///      `Coalesce`, explicit `IsNull(id)`, multi-hop `VisibleOr`, `IfElse`) under absent hops
///      and policy-hidden target rows on PG 18.7;
///   2. `filter` `IfElse` and `Not(IfElse(...))` per-branch 3VL witness isolation (untaken branch
///      absent hop never drops matching rows; taken branch / condition absent hop still excluded);
/// - `R2-C-07`:
///   1. Small table + `ANALYZE` (Seq Scan) Mode B `ReadQueryNearestHnsw` returns ZERO `_dist = Null`
///      rows;
///   2. 2,000-row table + `ANALYZE` `EXPLAIN (COSTS OFF)` maintains HNSW `Index Scan` (0 `Seq Scan`)
///      for both unpartitioned and partitioned Mode B queries with zero `_dist = Null` rows.

///|
priv enum P3C04User {
  Witness
}

///|
priv enum P3C04Blob {
  Witness
}

///|
priv enum P3C06Reg {
  Witness
}

///|
priv enum P3C06Cust {
  Witness
}

///|
priv enum P3C06Ord {
  Witness
}

///|
priv enum P3C07Doc {
  Witness
}

///|
priv enum P3C07PartDoc {
  Witness
}

///|
fn p3s22_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p3s22_row_val(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue {
  for pair in row {
    if pair.0 == col {
      return pair.1
    }
  }
  @driver.SqlValue::Null
}

///|
fn p3s22_collect_ids(res : @engine.QueryResult) -> Array[String] {
  let out : Array[String] = []
  for row in res.rows {
    match p3s22_row_val(row, "id") {
      @driver.SqlValue::Text(s) => out.push(s)
      _ => ()
    }
  }
  out
}

///|
test "phase3_r2_c04_cursor: Bytes KeysetCursor hex codec and strict malformed hex rejection" {
  let sample_bytes : Bytes = b"\x00\xde\xad\xbe\xef\xff"
  let empty_bytes = Bytes::from_array([])
  let cur_in : @engine.KeysetCursor = {
    values: ReadOnlyArray::from_array([
      ("raw", @driver.SqlValue::Bytes(sample_bytes)),
      ("empty", @driver.SqlValue::Bytes(empty_bytes)),
    ]),
    anchor_id: "b1",
    anchor_only: false,
  }
  let tok = cur_in.encode_token()
  assert_true(tok.contains("\"t\":\"bytes\""))
  assert_true(tok.contains("\"v\":\"00deadbeefff\""))
  assert_false(tok.contains("\"t\":\"null\""))
  let cur_out = @engine.KeysetCursor::decode_token(tok)
  assert_eq(cur_out.values.length(), 2)
  assert_eq(cur_out.values[0].1, @driver.SqlValue::Bytes(sample_bytes))
  assert_eq(cur_out.values[1].1, @driver.SqlValue::Bytes(empty_bytes))

  // Malformed hex bytes cursor tokens MUST be rejected with InvalidCursor
  let bad_bytes_tokens : Array[String] = [
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":\"abc\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":\"zz\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":\"0x00\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":\"\\\\x00\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":\" 00\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"raw\",\"val\":{\"t\":\"bytes\",\"v\":123}}]}",
  ]
  for bad in bad_bytes_tokens {
    let dec_res : Result[@engine.KeysetCursor, @engine.EngineError] = Ok(
      @engine.KeysetCursor::decode_token(bad),
    ) catch {
      err => Err(err)
    }
    match dec_res {
      Err(@engine.EngineError::InvalidCursor(..)) => ()
      _ => fail("expected InvalidCursor for malformed bytes token: \{bad}")
    }
  }
}

///|
async test "phase3_r2_c04_o3_hash_collision: O3 idempotency SHA-256 distinguishes distinct SqlValue::Bytes params on PG 18.7" {
  @driver.with_isolated_pg_db("p3_r2_c04_o3_hash_pg", async fn(pg) {
    let (auth_u, _, u_name) = @ontology.define_entity(
      P3C04User::Witness,
      "p3_c04_user_hash",
      fn(m) { m.registered_string("name") },
    )
    let born_u = auth_u.export_birth(
      "born_u_hash",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        ]),
      ),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3_c04_o3_hash",
        entities=[auth_u.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_user_with_bytes_param",
            params=[
              p3s22_param("id", @ontology.ColumnValueType::Text),
              p3s22_param("name", @ontology.ColumnValueType::Text),
              p3s22_param(
                "sig",
                @ontology.ColumnValueType::Bytes,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                born_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(pg, plan)
    let sig_a : Bytes = b"\x01\x02\x03\x04"
    let sig_b : Bytes = b"\x01\x02\x03\x05"
    let _ = eng.dispatch(
      "add_user_with_bytes_param",
      input=@engine.DispatchInput::new(
        idempotency_key=Some("idem_sig_1"),
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("name", @driver.SqlValue::Text("Alice")),
          ("sig", @driver.SqlValue::Bytes(sig_a)),
        ]),
      ),
    )
    // Exact replay with sig_a succeeds
    let r1_replay = eng.dispatch(
      "add_user_with_bytes_param",
      input=@engine.DispatchInput::new(
        idempotency_key=Some("idem_sig_1"),
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("name", @driver.SqlValue::Text("Alice")),
          ("sig", @driver.SqlValue::Bytes(sig_a)),
        ]),
      ),
    )
    assert_eq(r1_replay.layers_executed, 0)

    // Same idempotency_key with distinct sig_b MUST raise IdempotencyPayloadMismatch
    let mismatch_res : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "add_user_with_bytes_param",
        input=@engine.DispatchInput::new(
          idempotency_key=Some("idem_sig_1"),
          params=Map([
            ("id", @driver.SqlValue::Text("u1")),
            ("name", @driver.SqlValue::Text("Alice")),
            ("sig", @driver.SqlValue::Bytes(sig_b)),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match mismatch_res {
      Err(@engine.EngineError::IdempotencyPayloadMismatch(..)) => ()
      _ =>
        fail(
          "R2-C-04: expected IdempotencyPayloadMismatch for distinct SqlValue::Bytes payloads",
        )
    }
  })
}

///|
async test "phase3_r2_c04_o3_projected: O3 idempotency hash and OutcomeSpec::Projected preserve SqlValue::Bytes on PG 18.7" {
  @driver.with_isolated_pg_db("p3_r2_c04_o3_pg", async fn(pg) {
    let (auth_u, ent_u, u_name) = @ontology.define_entity(
      P3C04User::Witness,
      "p3_c04_user_o3",
      fn(m) { m.registered_string("name") },
    )
    let (auth_b, _, (b_user, b_tag, b_raw)) = @ontology.define_entity(
      P3C04Blob::Witness,
      "p3_c04_blob_o3",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let tag = m.registered_personal_string(
          "tag",
          subject_entity="p3_c04_user_o3",
          subject_path=["user_id"],
          nullable=false,
        )
        let raw = m.registered_personal_bytes(
          "raw",
          subject_entity="p3_c04_user_o3",
          subject_path=["user_id"],
          nullable=true,
        )
        (uid, tag, raw)
      },
    )
    let born_u = auth_u.export_birth(
      "born_u_o3",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        ]),
      ),
    )
    let born_b_single = auth_b.export_birth(
      "born_b_o3",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_b, b_user, @ontology.Expr::Param("user_id")),
          @ontology.birth_set(auth_b, b_tag, @ontology.Expr::Param("tag")),
          @ontology.birth_set(auth_b, b_raw, @ontology.Expr::Param("raw")),
        ]),
      ),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3_c04_o3",
        entities=[auth_u.build_spec(), auth_b.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_user",
            params=[
              p3s22_param("id", @ontology.ColumnValueType::Text),
              p3s22_param("name", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                born_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_blob_projected",
            params=[
              p3s22_param("id", @ontology.ColumnValueType::Text),
              p3s22_param("user_id", @ontology.ColumnValueType::Text),
              p3s22_param("tag", @ontology.ColumnValueType::Text),
              p3s22_param(
                "raw",
                @ontology.ColumnValueType::Bytes,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                born_b_single,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="p3_c04_blob_o3",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(b_tag),
                @ontology.project_field(b_raw),
              ]),
            ),
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "add_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("name", @driver.SqlValue::Text("Alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u2")),
          ("name", @driver.SqlValue::Text("Bob")),
        ]),
      ),
    )

    let bytes_a : Bytes = b"\x00\xde\xad\xbe\xef\xff"
    let bytes_b : Bytes = b"\x00\xde\xad\xbe\xef\xfe"
    let r1 = eng.dispatch(
      "add_blob_projected",
      input=@engine.DispatchInput::new(
        idempotency_key=Some("idem_bytes_1"),
        params=Map([
          ("id", @driver.SqlValue::Text("b1")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("tag", @driver.SqlValue::Text("first")),
          ("raw", @driver.SqlValue::Bytes(bytes_a)),
        ]),
      ),
    )
    match r1.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) => {
        assert_eq(rows.length(), 1)
        assert_eq(
          p3s22_row_val(rows[0], "raw"),
          @driver.SqlValue::Bytes(bytes_a),
        )
      }
      _ => fail("expected Projected outcome on first dispatch")
    }

    // 1a. Exact replay MUST return exact SqlValue::Bytes(bytes_a) (NOT Null!)
    let r1_replay = eng.dispatch(
      "add_blob_projected",
      input=@engine.DispatchInput::new(
        idempotency_key=Some("idem_bytes_1"),
        params=Map([
          ("id", @driver.SqlValue::Text("b1")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("tag", @driver.SqlValue::Text("first")),
          ("raw", @driver.SqlValue::Bytes(bytes_a)),
        ]),
      ),
    )
    assert_eq(r1_replay.layers_executed, 0)
    match r1_replay.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) => {
        assert_eq(rows.length(), 1)
        assert_eq(
          p3s22_row_val(rows[0], "raw"),
          @driver.SqlValue::Bytes(bytes_a),
        )
      }
      _ => fail("expected Projected outcome on idempotent replay")
    }

    // 1b. Different Bytes payload with same idempotency_key MUST raise IdempotencyPayloadMismatch!
    let mismatch_res : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "add_blob_projected",
        input=@engine.DispatchInput::new(
          idempotency_key=Some("idem_bytes_1"),
          params=Map([
            ("id", @driver.SqlValue::Text("b1")),
            ("user_id", @driver.SqlValue::Text("u1")),
            ("tag", @driver.SqlValue::Text("first")),
            ("raw", @driver.SqlValue::Bytes(bytes_b)),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match mismatch_res {
      Err(@engine.EngineError::IdempotencyPayloadMismatch(..)) => ()
      _ =>
        fail(
          "R2-C-04: expected IdempotencyPayloadMismatch for distinct SqlValue::Bytes payloads",
        )
    }
  })
}

///|
async test "phase3_r2_c04_bytea_array: PG 18.7 bytea[] batch write (zero 22P02) and Extremum unsigned byte order" {
  @driver.with_isolated_pg_db("p3_r2_c04_bytes_pg", async fn(pg) {
    let (auth_u, ent_u, (u_name, u_latest_tag, u_earliest_tag)) = @ontology.define_entity(
      P3C04User::Witness,
      "p3_c04_user",
      fn(m) {
        let name = m.registered_personal_string(
          "name",
          subject_entity="p3_c04_user",
          subject_path=["id"],
          nullable=false,
        )
        let latest_tag = m.derived_personal_string(
          "latest_tag",
          subject_entity="p3_c04_user",
          subject_path=["id"],
          nullable=true,
        )
        let earliest_tag = m.derived_personal_string(
          "earliest_tag",
          subject_entity="p3_c04_user",
          subject_path=["id"],
          nullable=true,
        )
        (name, latest_tag, earliest_tag)
      },
    )
    let (auth_b, _, (b_user, b_tag, b_raw)) = @ontology.define_entity(
      P3C04Blob::Witness,
      "p3_c04_blob",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let tag = m.registered_personal_string(
          "tag",
          subject_entity="p3_c04_user",
          subject_path=["user_id"],
          nullable=false,
        )
        let raw = m.registered_personal_bytes(
          "raw",
          subject_entity="p3_c04_user",
          subject_path=["user_id"],
          nullable=true,
        )
        (uid, tag, raw)
      },
    )

    let born_u = auth_u.export_birth(
      "born_u",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        ]),
      ),
    )
    let born_b_single = auth_b.export_birth(
      "born_b_single",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_b, b_user, @ontology.Expr::Param("user_id")),
          @ontology.birth_set(auth_b, b_tag, @ontology.Expr::Param("tag")),
          @ontology.birth_set(auth_b, b_raw, @ontology.Expr::Param("raw")),
        ]),
      ),
    )
    let born_b_batch = auth_b.export_birth(
      "born_b_batch",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(
            auth_b,
            b_user,
            @ontology.Expr::ArgField("user_id"),
          ),
          @ontology.birth_set(auth_b, b_tag, @ontology.Expr::ArgField("tag")),
          @ontology.birth_set(auth_b, b_raw, @ontology.Expr::ArgField("raw")),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3_c04",
        entities=[
          auth_u.build_spec(derived=[
            auth_u.define_derived(
              u_latest_tag,
              @ontology.DerivedDef::Extremum(
                source_entity="p3_c04_blob",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="raw",
                value_col="tag",
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_earliest_tag,
              @ontology.DerivedDef::Extremum(
                source_entity="p3_c04_blob",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                kind=@ontology.ExtremumKind::Earliest,
                order_col="raw",
                value_col="tag",
                filter=None,
              ),
            ),
          ]),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_user",
            params=[
              p3s22_param("id", @ontology.ColumnValueType::Text),
              p3s22_param("name", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                born_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_blob_projected",
            params=[
              p3s22_param("id", @ontology.ColumnValueType::Text),
              p3s22_param("user_id", @ontology.ColumnValueType::Text),
              p3s22_param("tag", @ontology.ColumnValueType::Text),
              p3s22_param(
                "raw",
                @ontology.ColumnValueType::Bytes,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                born_b_single,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="p3_c04_blob",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(b_tag),
                @ontology.project_field(b_raw),
              ]),
            ),
          ),
          @ontology.InteractionDecl::new("batch_add_blobs", actions=[
            @ontology.bind_birth_action(
              "ab_batch",
              born_b_batch,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
            ),
          ]),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_users",
            entity="p3_c04_user",
            projections=[
              @ontology.project_field(u_name),
              @ontology.project_field(u_latest_tag),
              @ontology.project_field(u_earliest_tag),
            ],
            order_by=[("id", @ontology.SortDir::AscNullsFirst)],
          ),
          @ontology.QuerySpec::new(
            name="q_blobs",
            entity="p3_c04_blob",
            projections=[
              @ontology.project_field(b_tag),
              @ontology.project_field(b_raw),
            ],
            order_by=[("id", @ontology.SortDir::AscNullsFirst)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "add_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("name", @driver.SqlValue::Text("Alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u2")),
          ("name", @driver.SqlValue::Text("Bob")),
        ]),
      ),
    )

    // Batch MatchBorn + Mode D write-back over PG `bytea[]` (must NOT throw PG 22P02!)
    // Includes empty bytes, 0x00deadbeefff, 0x8000, 0xff01, and NULL to verify both
    // PG bytea[] round-trip AND unsigned byte Extremum ordering (`0x00... < 0x80... < 0xff...`).
    let bytes_a : Bytes = b"\x00\xde\xad\xbe\xef\xff"
    let b_hi : Bytes = b"\xff\x01"
    let b_mid : Bytes = b"\x80\x00"
    let b_empty = Bytes::from_array([])
    let _ = eng.dispatch(
      "batch_add_blobs",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "ab_batch",
            [
              Map([
                ("id", @driver.SqlValue::Text("b1")),
                ("user_id", @driver.SqlValue::Text("u1")),
                ("tag", @driver.SqlValue::Text("first")),
                ("raw", @driver.SqlValue::Bytes(bytes_a)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("b2")),
                ("user_id", @driver.SqlValue::Text("u1")),
                ("tag", @driver.SqlValue::Text("high")),
                ("raw", @driver.SqlValue::Bytes(b_hi)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("b3")),
                ("user_id", @driver.SqlValue::Text("u1")),
                ("tag", @driver.SqlValue::Text("mid")),
                ("raw", @driver.SqlValue::Bytes(b_mid)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("b4")),
                ("user_id", @driver.SqlValue::Text("u1")),
                ("tag", @driver.SqlValue::Text("empty")),
                ("raw", @driver.SqlValue::Bytes(b_empty)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("b5")),
                ("user_id", @driver.SqlValue::Text("u2")),
                ("tag", @driver.SqlValue::Text("null_raw")),
                ("raw", @driver.SqlValue::Null),
              ]),
            ],
          ),
        ]),
      ),
    )

    // Verify exact bytea round-trip from PG
    let q_b = eng.query("q_blobs")
    assert_eq(q_b.rows.length(), 5)
    assert_eq(
      p3s22_row_val(q_b.rows[0], "raw"),
      @driver.SqlValue::Bytes(bytes_a),
    )
    assert_eq(p3s22_row_val(q_b.rows[1], "raw"), @driver.SqlValue::Bytes(b_hi))
    assert_eq(p3s22_row_val(q_b.rows[2], "raw"), @driver.SqlValue::Bytes(b_mid))
    assert_eq(
      p3s22_row_val(q_b.rows[3], "raw"),
      @driver.SqlValue::Bytes(b_empty),
    )
    assert_eq(p3s22_row_val(q_b.rows[4], "raw"), @driver.SqlValue::Null)

    // Verify Extremum ordered by Bytes:
    // - u1 (non-null Bytes): Latest = b2 0xff01 ("high"), Earliest = b4 empty ("empty")
    // - u2 (NULL Bytes): Earliest/Latest = b5 ("null_raw")
    let q_u = eng.query("q_users")
    assert_eq(q_u.rows.length(), 2)
    assert_eq(
      p3s22_row_val(q_u.rows[0], "latest_tag"),
      @driver.SqlValue::Text("high"),
    )
    assert_eq(
      p3s22_row_val(q_u.rows[0], "earliest_tag"),
      @driver.SqlValue::Text("empty"),
    )
    assert_eq(
      p3s22_row_val(q_u.rows[1], "earliest_tag"),
      @driver.SqlValue::Text("null_raw"),
    )
  })
}

///|
async fn run_p3_c06_fixture(
  db_suffix : String,
  body : async (@engine.Engine) -> Unit,
) -> Unit {
  @driver.with_isolated_pg_db(db_suffix, async fn(pg) {
    let (auth_reg, ent_reg, (_r_tier, _r_priv, _r_owner, _r_pub)) = @ontology.define_entity(
      P3C06Reg::Witness,
      "p3_c06_reg",
      fn(m) {
        let tier = m.registered_string("tier", nullable=true)
        let priv_note = m.registered_string("priv_note", nullable=true)
        let owner = m.registered_string("owner_id", nullable=true)
        let is_pub = m.registered_bool("is_pub", nullable=false)
        (tier, priv_note, owner, is_pub)
      },
    )
    let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
      P3C06Cust::Witness,
      "p3_c06_cust",
      fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
    )
    let (auth_ord, _, (o_cust, o_kind, o_local)) = @ontology.define_entity(
      P3C06Ord::Witness,
      "p3_c06_ord",
      fn(m) {
        let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
        let kind = m.registered_string("kind", nullable=false)
        let local_tag = m.registered_string("local_tag", nullable=true)
        (cust, kind, local_tag)
      },
    )

    let joins = [
      @ontology.QueryJoinHop::new(
        join_alias="c",
        from_fk_col="cust_id",
        target_entity="p3_c06_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="p3_c06_reg",
      ),
    ]

    let q_proj = @ontology.QuerySpec::new(
      name="q_proj",
      entity="p3_c06_ord",
      joins~,
      projections=[
        @ontology.project_field(o_cust),
        @ontology.project_field(o_kind),
        @ontology.project_field(o_local),
      ],
      computed_projections=[
        (
          "tier_is_null",
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
          ),
        ),
        (
          "tier_not_notnull",
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNotNull,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            ),
          ),
        ),
        (
          "tier_not_gold",
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
          ),
        ),
        (
          "tier_coalesce",
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            @ontology.Expr::LitString("none"),
          ),
        ),
        (
          "hop_absent",
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.Expr::JoinCol(join_alias="r", col="id"),
          ),
        ),
        (
          "safe_priv",
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::JoinCol(join_alias="r", col="priv_note"),
            fallback=@ontology.Expr::LitString("MASKED"),
          ),
        ),
        (
          "effective_label",
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_c06_ord", col="kind"),
              @ontology.Expr::LitString("local"),
            ),
            then_expr=@ontology.Expr::TargetCol(
              entity="p3_c06_ord",
              col="local_tag",
            ),
            else_expr=@ontology.Expr::JoinCol(join_alias="r", col="tier"),
          ),
        ),
      ],
      order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    )

    let q_if_else_join = @ontology.QuerySpec::new(
      name="q_if_else_join",
      entity="p3_c06_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_c06_ord", col="kind"),
              @ontology.Expr::LitString("local"),
            ),
            then_expr=@ontology.Expr::LitBool(true),
            else_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
      order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    )

    let q_if_then_join = @ontology.QuerySpec::new(
      name="q_if_then_join",
      entity="p3_c06_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_c06_ord", col="kind"),
              @ontology.Expr::LitString("remote"),
            ),
            then_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
      order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    )

    let q_not_if_else_join = @ontology.QuerySpec::new(
      name="q_not_if_else_join",
      entity="p3_c06_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p3_c06_ord", col="kind"),
                @ontology.Expr::LitString("local"),
              ),
              then_expr=@ontology.Expr::LitBool(false),
              else_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::JoinCol(join_alias="r", col="tier"),
                @ontology.Expr::LitString("gold"),
              ),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
      order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    )

    let q_if_cond_join = @ontology.QuerySpec::new(
      name="q_if_cond_join",
      entity="p3_c06_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
            then_expr=@ontology.Expr::LitBool(false),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
      order_by=[("id", @ontology.SortDir::AscNullsFirst)],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3_c06",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="reg_pub",
            entity="p3_c06_reg",
            shows_cols=["id", "tier", "owner_id", "is_pub"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p3_c06_reg", col="is_pub"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="reg_owner",
            entity="p3_c06_reg",
            shows_cols=["id", "tier", "priv_note", "owner_id", "is_pub"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p3_c06_reg", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        queries=[
          q_proj, q_if_else_join, q_if_then_join, q_not_if_else_join, q_if_cond_join,
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "p3_c06_reg", [
      [
        ("id", @driver.SqlValue::Text("r_hidden")),
        ("tier", @driver.SqlValue::Text("gold")),
        ("priv_note", @driver.SqlValue::Text("SECRET_BOB")),
        ("owner_id", @driver.SqlValue::Text("bob")),
        ("is_pub", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_null")),
        ("tier", @driver.SqlValue::Null),
        ("priv_note", @driver.SqlValue::Text("ALICE_NOTE")),
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_gold")),
        ("tier", @driver.SqlValue::Text("gold")),
        ("priv_note", @driver.SqlValue::Text("BOB_PUBLIC_ROW_NOTE")),
        ("owner_id", @driver.SqlValue::Text("bob")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_silver")),
        ("tier", @driver.SqlValue::Text("silver")),
        ("priv_note", @driver.SqlValue::Text("ALICE_SILVER_NOTE")),
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "p3_c06_cust", [
      [
        ("id", @driver.SqlValue::Text("c_no_reg")),
        ("reg_id", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("c_hidden")),
        ("reg_id", @driver.SqlValue::Text("r_hidden")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_null")),
        ("reg_id", @driver.SqlValue::Text("r_null")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_gold")),
        ("reg_id", @driver.SqlValue::Text("r_gold")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_silver")),
        ("reg_id", @driver.SqlValue::Text("r_silver")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "p3_c06_ord", [
      // o1: local, absent hop 1 (cust_id = NULL)
      [
        ("id", @driver.SqlValue::Text("o1_local_no_c")),
        ("cust_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("local")),
        ("local_tag", @driver.SqlValue::Text("L1")),
      ],
      // o2: remote, absent hop 2 (reg_id = NULL)
      [
        ("id", @driver.SqlValue::Text("o2_rem_no_r")),
        ("cust_id", @driver.SqlValue::Text("c_no_reg")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_tag", @driver.SqlValue::Text("L2")),
      ],
      // o3: local, policy-hidden hop 2 (r_hidden owned by bob, is_pub = false)
      [
        ("id", @driver.SqlValue::Text("o3_local_hid_r")),
        ("cust_id", @driver.SqlValue::Text("c_hidden")),
        ("kind", @driver.SqlValue::Text("local")),
        ("local_tag", @driver.SqlValue::Text("L3")),
      ],
      // o4: remote, policy-hidden hop 2 (r_hidden)
      [
        ("id", @driver.SqlValue::Text("o4_rem_hid_r")),
        ("cust_id", @driver.SqlValue::Text("c_hidden")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_tag", @driver.SqlValue::Text("L4")),
      ],
      // o5: remote, visible hop 2 with r.tier = NULL (owned by alice)
      [
        ("id", @driver.SqlValue::Text("o5_rem_r_null")),
        ("cust_id", @driver.SqlValue::Text("c_null")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_tag", @driver.SqlValue::Text("L5")),
      ],
      // o6: remote, visible hop 2 with r.tier = 'gold' (owned by bob)
      [
        ("id", @driver.SqlValue::Text("o6_rem_r_gold")),
        ("cust_id", @driver.SqlValue::Text("c_gold")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_tag", @driver.SqlValue::Text("L6")),
      ],
      // o7: remote, visible hop 2 with r.tier = 'silver' (owned by alice)
      [
        ("id", @driver.SqlValue::Text("o7_rem_r_silver")),
        ("cust_id", @driver.SqlValue::Text("c_silver")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_tag", @driver.SqlValue::Text("L7")),
      ],
    ])

    body(eng)
  })
}

///|
async test "phase3_r2_c06_computed_proj: computed_projections multi-hop 3VL witnesses under absent & policy-hidden hops on PG 18.7" {
  run_p3_c06_fixture("p3_r2_c06_proj_pg", async fn(eng) {
    let inp_alice = @engine.QueryInput::new(caller_id=Some("alice"))

    // --- 1. computed_projections 3VL truth table ---
    let res_proj = eng.query("q_proj", input=inp_alice)
    assert_eq(res_proj.rows.length(), 7)

    // Absent / policy-hidden rows (o1..o4): IsNull/Not(IsNotNull)/Not(Eq)/Coalesce MUST be Null,
    // explicit hop_absent MUST be true, VisibleOr MUST be "MASKED"!
    for idx in [0, 1, 2, 3] {
      let row = res_proj.rows[idx]
      assert_eq(p3s22_row_val(row, "tier_is_null"), @driver.SqlValue::Null)
      assert_eq(p3s22_row_val(row, "tier_not_notnull"), @driver.SqlValue::Null)
      assert_eq(p3s22_row_val(row, "tier_not_gold"), @driver.SqlValue::Null)
      assert_eq(p3s22_row_val(row, "tier_coalesce"), @driver.SqlValue::Null)
      assert_eq(p3s22_row_val(row, "hop_absent"), @driver.SqlValue::Bool(true))
      assert_eq(
        p3s22_row_val(row, "safe_priv"),
        @driver.SqlValue::Text("MASKED"),
      )
    }
    // Local rows (o1, o3) still compute their taken local branch in `effective_label`!
    assert_eq(
      p3s22_row_val(res_proj.rows[0], "effective_label"),
      @driver.SqlValue::Text("L1"),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[2], "effective_label"),
      @driver.SqlValue::Text("L3"),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[1], "effective_label"),
      @driver.SqlValue::Null,
    )

    // o5 (visible hop, tier = NULL, owned by alice)
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "tier_is_null"),
      @driver.SqlValue::Bool(true),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "tier_not_notnull"),
      @driver.SqlValue::Bool(true),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "tier_not_gold"),
      @driver.SqlValue::Null,
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "tier_coalesce"),
      @driver.SqlValue::Text("none"),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "hop_absent"),
      @driver.SqlValue::Bool(false),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[4], "safe_priv"),
      @driver.SqlValue::Text("ALICE_NOTE"),
    )

    // o6 (visible hop, tier = 'gold', owned by bob -> priv_note masked for alice)
    assert_eq(
      p3s22_row_val(res_proj.rows[5], "tier_is_null"),
      @driver.SqlValue::Bool(false),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[5], "tier_not_notnull"),
      @driver.SqlValue::Bool(false),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[5], "tier_not_gold"),
      @driver.SqlValue::Bool(false),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[5], "tier_coalesce"),
      @driver.SqlValue::Text("gold"),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[5], "safe_priv"),
      @driver.SqlValue::Text("MASKED"),
    )

    // o7 (visible hop, tier = 'silver', owned by alice)
    assert_eq(
      p3s22_row_val(res_proj.rows[6], "tier_is_null"),
      @driver.SqlValue::Bool(false),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[6], "tier_not_gold"),
      @driver.SqlValue::Bool(true),
    )
    assert_eq(
      p3s22_row_val(res_proj.rows[6], "safe_priv"),
      @driver.SqlValue::Text("ALICE_SILVER_NOTE"),
    )
  })
}

///|
async test "phase3_r2_c06_ifelse_filter: filter IfElse & Not(IfElse) per-branch 3VL witness isolation on PG 18.7" {
  run_p3_c06_fixture("p3_r2_c06_if_pg", async fn(eng) {
    let inp_alice = @engine.QueryInput::new(caller_id=Some("alice"))

    // --- 2. filter IfElse & Not(IfElse) per-branch 3VL witness isolation ---
    // IfElse(kind = 'local', true, r.tier = 'gold'):
    // MUST match o1 & o3 (local, even with absent/hidden r!) + o6 (remote, visible gold)!
    assert_eq(p3s22_collect_ids(eng.query("q_if_else_join", input=inp_alice)), [
      "o1_local_no_c", "o3_local_hid_r", "o6_rem_r_gold",
    ])
    // Mirror: IfElse(kind = 'remote', r.tier = 'gold', true) -> identical result!
    assert_eq(p3s22_collect_ids(eng.query("q_if_then_join", input=inp_alice)), [
      "o1_local_no_c", "o3_local_hid_r", "o6_rem_r_gold",
    ])
    // Not(IfElse(kind = 'local', false, r.tier = 'gold')):
    // - o1/o3 (local, absent/hidden r): IfElse = false -> NOT(false) = true -> MATCHED!
    // - o2/o4 (remote, absent/hidden r): IfElse = NULL -> NOT(NULL) = NULL -> EXCLUDED!
    // - o5 (remote, visible tier = NULL): r.tier = 'gold' is NULL -> NOT(NULL) = NULL -> EXCLUDED!
    // - o6 (remote, visible tier = 'gold'): IfElse = true -> NOT(true) = false -> EXCLUDED!
    // - o7 (remote, visible tier = 'silver'): IfElse = false -> NOT(false) = true -> MATCHED!
    assert_eq(
      p3s22_collect_ids(eng.query("q_not_if_else_join", input=inp_alice)),
      ["o1_local_no_c", "o3_local_hid_r", "o7_rem_r_silver"],
    )
    // Condition join witness preserved: IfElse(r.tier = 'gold', false, true)
    // MUST exclude absent/hidden o1..o4 and gold o6, matching only o5 & o7!
    assert_eq(p3s22_collect_ids(eng.query("q_if_cond_join", input=inp_alice)), [
      "o5_rem_r_null", "o7_rem_r_silver",
    ])
  })
}

///|
async test "phase3_r2_c07: Nearest Mode B excludes NULL vectors under small-table SeqScan AND keeps HNSW Index Scan on 2k rows" {
  @driver.with_isolated_pg_db("p3_r2_c07_hnsw_pg", async fn(pg) {
    let (auth_doc, _, (d_title, _d_emb)) = @ontology.define_entity(
      P3C07Doc::Witness,
      "p3_c07_doc",
      fn(m) {
        let title = m.registered_string("title")
        let emb = m.registered_vector("emb", dims=4, nullable=true)
        (title, emb)
      },
    )
    let (auth_pdoc, _, (pd_title, _pd_cat, _pd_emb)) = @ontology.define_entity(
      P3C07PartDoc::Witness,
      "p3_c07_pdoc",
      fn(m) {
        let title = m.registered_string("title")
        let cat = m.registered_string("cat")
        let emb = m.registered_vector("emb", dims=4, nullable=true)
        (title, cat, emb)
      },
    )

    let q_unpart = @ontology.QuerySpec::new(
      name="q_hnsw_unpart",
      entity="p3_c07_doc",
      projections=[@ontology.project_field(d_title)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
          ann_k=20,
        ),
      ),
    )
    let q_part = @ontology.QuerySpec::new(
      name="q_hnsw_part",
      entity="p3_c07_pdoc",
      projections=[@ontology.project_field(pd_title)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
          ann_k=20,
          partition_literal=Some(("cat", "news")),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3_c07",
        entities=[
          auth_doc.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_p3_c07_unpart",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
            ),
          ]),
          auth_pdoc.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_p3_c07_part",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              partition_pred=Some(("cat", "news")),
            ),
          ]),
        ],
        queries=[q_unpart, q_part],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let qvec = @driver.SqlValue::Text("[1,0,0,0]")

    // --- Part 1: Small table (5 rows, 2 with emb = NULL) + ANALYZE (planner chooses Seq Scan) ---
    eng.seed_rows(@kernel.Cap::mint(), "p3_c07_doc", [
      [
        ("id", @driver.SqlValue::Text("s1")),
        ("title", @driver.SqlValue::Text("S1")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s2")),
        ("title", @driver.SqlValue::Text("S2")),
        ("emb", @driver.SqlValue::Text("[0.8,0.6,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s3")),
        ("title", @driver.SqlValue::Text("S3")),
        ("emb", @driver.SqlValue::Text("[0.6,0.8,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s_null_1")),
        ("title", @driver.SqlValue::Text("NULL1")),
        ("emb", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("s_null_2")),
        ("title", @driver.SqlValue::Text("NULL2")),
        ("emb", @driver.SqlValue::Null),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "p3_c07_pdoc", [
      [
        ("id", @driver.SqlValue::Text("s1")),
        ("title", @driver.SqlValue::Text("S1")),
        ("cat", @driver.SqlValue::Text("news")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s2")),
        ("title", @driver.SqlValue::Text("S2")),
        ("cat", @driver.SqlValue::Text("news")),
        ("emb", @driver.SqlValue::Text("[0.8,0.6,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s3")),
        ("title", @driver.SqlValue::Text("S3")),
        ("cat", @driver.SqlValue::Text("other")),
        ("emb", @driver.SqlValue::Text("[0.6,0.8,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("s_null_1")),
        ("title", @driver.SqlValue::Text("NULL1")),
        ("cat", @driver.SqlValue::Text("news")),
        ("emb", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("s_null_2")),
        ("title", @driver.SqlValue::Text("NULL2")),
        ("cat", @driver.SqlValue::Text("other")),
        ("emb", @driver.SqlValue::Null),
      ],
    ])
    let _ = @driver.DatabaseDriver::execute(pg, "ANALYZE \"p3_c07_doc\"", [])
    let _ = @driver.DatabaseDriver::execute(pg, "ANALYZE \"p3_c07_pdoc\"", [])

    let r_small_unpart = eng.query(
      "q_hnsw_unpart",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    assert_eq(
      r_small_unpart.op_tag,
      @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
    )
    assert_eq(p3s22_collect_ids(r_small_unpart), ["s1", "s2", "s3"])
    for row in r_small_unpart.rows {
      assert_false(p3s22_row_val(row, "_dist").is_null())
    }

    let r_small_part = eng.query(
      "q_hnsw_part",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    assert_eq(
      r_small_part.op_tag,
      @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
    )
    assert_eq(p3s22_collect_ids(r_small_part), ["s1", "s2"])
    for row in r_small_part.rows {
      assert_false(p3s22_row_val(row, "_dist").is_null())
    }

    // --- Part 2: 2,000-row tables (1,900 vectors + 100 NULLs) + ANALYZE -> EXPLAIN must use HNSW Index Scan, 0 Seq Scan ---
    let _ = @driver.DatabaseDriver::execute(
      pg,
      "INSERT INTO \"p3_c07_doc\" (\"id\", \"title\", \"emb\") SELECT 'd_' || g, 'T_' || g, CASE WHEN g <= 100 THEN NULL ELSE format('[%s,%s,0,0]', (g % 100 + 1)::float / 101.0, (100 - g % 100)::float / 101.0)::vector END FROM generate_series(1, 2000) AS g",
      [],
    )
    let _ = @driver.DatabaseDriver::execute(
      pg,
      "INSERT INTO \"p3_c07_pdoc\" (\"id\", \"title\", \"cat\", \"emb\") SELECT 'd_' || g, 'T_' || g, CASE WHEN g % 2 = 0 THEN 'news' ELSE 'other' END, CASE WHEN g <= 100 THEN NULL ELSE format('[%s,%s,0,0]', (g % 100 + 1)::float / 101.0, (100 - g % 100)::float / 101.0)::vector END FROM generate_series(1, 2000) AS g",
      [],
    )
    let _ = @driver.DatabaseDriver::execute(pg, "ANALYZE \"p3_c07_doc\"", [])
    let _ = @driver.DatabaseDriver::execute(pg, "ANALYZE \"p3_c07_pdoc\"", [])

    for qname in ["q_hnsw_unpart", "q_hnsw_part"] {
      let (op, bound) = eng.compile_query_sql(
        qname,
        input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
      )
      let sql = match op {
        @sql_compiler.SqlPlanOp::ReadQueryNearestHnsw(sql~, ..) => sql
        _ => fail("expected ReadQueryNearestHnsw for \{qname}")
      }
      let exp_rows = @driver.DatabaseDriver::query(
        pg,
        "EXPLAIN (COSTS OFF) \{sql}",
        bound,
      )
      let plan_buf = StringBuilder()
      for er in exp_rows {
        match er.values[0] {
          @driver.SqlValue::Text(line) => {
            plan_buf.write_string(line)
            plan_buf.write_char('\n')
          }
          _ => ()
        }
      }
      let plan_text = plan_buf.to_string()
      assert_true(plan_text.contains("Index Scan"))
      assert_false(plan_text.contains("Seq Scan"))

      let res = eng.query(
        qname,
        input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
      )
      assert_eq(res.rows.length(), 5)
      for row in res.rows {
        assert_false(p3s22_row_val(row, "_dist").is_null())
      }
    }
  })
}
