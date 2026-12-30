///|
enum S23Reg {
  Witness
}

///|
enum S23Cust {
  Witness
}

///|
enum S23Order {
  Witness
}

///|
enum S23VecPub {
  Witness
}

///|
enum S23VecPart {
  Witness
}

///|
enum S23VecPol {
  Witness
}

///|
enum S23VecCoex {
  Witness
}

///|
enum S23OutParent {
  Witness
}

///|
enum S23OutItem {
  Witness
}

///|
priv struct S23Rng {
  mut state : UInt32
}

///|
fn S23Rng::new(seed : UInt32) -> S23Rng {
  { state: seed, }
}

///|
fn S23Rng::next_u32(self : S23Rng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn S23Rng::next_unit_float(self : S23Rng) -> Double {
  let u = self.next_u32() & 0x00FFFFFFU
  u.to_double() / 16777216.0 * 2.0 - 1.0
}

///|
fn s23_make_vec8(rng : S23Rng) -> Array[Double] {
  let v : Array[Double] = []
  let mut norm2 = 0.0
  for _i = 0; _i < 8; _i = _i + 1 {
    let x = rng.next_unit_float()
    v.push(x)
    norm2 = norm2 + x * x
  }
  let inv = if norm2 > 1.0e-12 { 1.0 / norm2.sqrt() } else { 1.0 }
  for i = 0; i < 8; i = i + 1 {
    // Quantize to 4 decimal places so PG float32 storage & exact ground truth align cleanly
    let q = (v[i] * inv * 10000.0).round() / 10000.0
    v[i] = q
  }
  v
}

///|
fn s23_format_vec(v : Array[Double]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < v.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(v[i].to_string())
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn s23_cosine_dist(a : Array[Double], b : Array[Double]) -> Double {
  let mut dot = 0.0
  let mut na = 0.0
  let mut nb = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    dot = dot + a[i] * b[i]
    na = na + a[i] * a[i]
    nb = nb + b[i] * b[i]
  }
  let denom = (na * nb).sqrt()
  if denom <= 1.0e-18 {
    1.0
  } else {
    1.0 - dot / denom
  }
}

///|
fn s23_l2_dist(a : Array[Double], b : Array[Double]) -> Double {
  let mut s = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    let d = a[i] - b[i]
    s = s + d * d
  }
  s.sqrt()
}

///|
fn s23_exact_topk(
  ids : Array[String],
  vecs : Array[Array[Double]],
  qvec : Array[Double],
  k : Int32,
  use_cosine : Bool,
) -> Map[String, Bool] {
  let scored : Array[(Double, String)] = []
  for i = 0; i < ids.length(); i = i + 1 {
    let dist = if use_cosine {
      s23_cosine_dist(vecs[i], qvec)
    } else {
      s23_l2_dist(vecs[i], qvec)
    }
    scored.push((dist, ids[i]))
  }
  scored.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  let out : Map[String, Bool] = Map([])
  let lim = if k < scored.length() { k } else { scored.length() }
  for i = 0; i < lim; i = i + 1 {
    out[scored[i].1] = true
  }
  out
}

///|
fn s23_pad5(n : Int32) -> String {
  let s = n.to_string()
  let buf = StringBuilder()
  for _i = s.length(); _i < 5; _i = _i + 1 {
    buf.write_char('0')
  }
  buf.write_string(s)
  buf.to_string()
}

///|
async fn s23_exec(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit {
  let _ = pg.execute(sql, params)
}

///|
async fn s23_query(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] {
  pg.query(sql, params)
}

///|
async fn s23_close(pg : &@driver.DatabaseDriver) -> Unit {
  pg.close()
}

///|
async fn s23_explain_text(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> String {
  let rows = pg.query("EXPLAIN (COSTS OFF) \{sql}", params)
  let buf = StringBuilder()
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(line)) => {
        buf.write_string(line)
        buf.write_char('\n')
      }
      _ => ()
    }
  }
  buf.to_string()
}

///|
fn s23_encode_pg_text_arr(vals : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_char('"')
    for ch in vals[i] {
      if ch == '\\' || ch == '"' {
        buf.write_char('\\')
      }
      buf.write_char(ch)
    }
    buf.write_char('"')
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn s23_encode_pg_int_arr(vals : Array[Int64?]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    match vals[i] {
      Some(n) => buf.write_string(n.to_string())
      None => buf.write_string("NULL")
    }
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn s23_encode_pg_opt_text_arr(vals : Array[String?]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    match vals[i] {
      Some(s) => {
        buf.write_char('"')
        for ch in s {
          if ch == '\\' || ch == '"' {
            buf.write_char('\\')
          }
          buf.write_char(ch)
        }
        buf.write_char('"')
      }
      None => buf.write_string("NULL")
    }
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn s23_row_text(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> String? {
  for pair in row {
    if pair.0 == col {
      match pair.1 {
        @driver.SqlValue::Text(s) => return Some(s)
        _ => return None
      }
    }
  }
  None
}

///|
fn s23_row_val(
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
fn s23_dec_str(v : @driver.SqlValue) -> String {
  match v.as_decimal_unscaled() {
    Some((u, s)) => "\{u.to_string()}/10^\{s}"
    None =>
      match v {
        @driver.SqlValue::Null => "NULL"
        @driver.SqlValue::Int(n) => "INT(\{n})"
        @driver.SqlValue::Text(t) => "TEXT(\{t})"
        _ => "OTHER"
      }
  }
}

///|
async test "m02_s23_01: pure read-only zero-write (tx_attempts=0, sql_count=1), policy pushdown (AND/OR/OnlyToExclude), and multi-hop nullable LEFT JOIN 3VL witness protection" {
  @driver.with_isolated_pg_db("m02_s23_01_read_3vl", async fn(pg) {
    let (auth_reg, ent_reg, (r_tier, _r_blk)) = @ontology.define_entity(
      S23Reg::Witness,
      "s23_reg",
      fn(m) {
        let tier = m.registered_string("tier", nullable=true)
        let blk = m.registered_bool("blocked", nullable=true)
        (tier, blk)
      },
    )
    let (auth_cust, ent_cust, (_c_reg, c_name)) = @ontology.define_entity(
      S23Cust::Witness,
      "s23_cust",
      fn(m) {
        let reg = m.registered_ref(ent_reg, "reg_id", nullable=true)
        let nm = m.registered_string("name", nullable=true)
        (reg, nm)
      },
    )
    let (auth_ord, _, (o_cust, o_tenant, o_flag, o_excl, o_tag)) = @ontology.define_entity(
      S23Order::Witness,
      "s23_ord",
      fn(m) {
        let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
        let tenant = m.fact_string("tenant_id")
        let flag = m.registered_bool("active_flag", nullable=false)
        let excl = m.registered_bool("excluded", nullable=false)
        let tag = m.registered_string("tag", nullable=true)
        (cust, tenant, flag, excl, tag)
      },
    )
    let _ = (r_tier, c_name, o_cust, o_flag, o_excl)

    let q_3vl_not = @ontology.QuerySpec::new(
      name="q_3vl_not",
      entity="s23_ord",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      joins=[
        @ontology.QueryJoinHop::new(
          join_alias="c",
          from_fk_col="cust_id",
          target_entity="s23_cust",
        ),
        @ontology.QueryJoinHop::new(
          join_alias="r",
          from_alias="c",
          from_fk_col="reg_id",
          target_entity="s23_reg",
        ),
      ],
      // Kleene 3VL (`R3-D-01`, `#66`):
      // - When `active_flag = true` (`t.active_flag = false` is FALSE), Kleene `AND` absorbs
      //   `r.blocked = true` (UNKNOWN), so `NOT (UNKNOWN AND FALSE) = NOT (FALSE) = TRUE`,
      //   matching `Eq(..., false)` and De Morgan's Law even when `r` is absent (`o4`, `o5`).
      // - When `active_flag = false` (`t.active_flag = false` is TRUE) and any hop is absent,
      //   `r.blocked` yields NULL via its multi-hop witness -> `NOT (NULL AND TRUE) = NULL` -> EXCLUDED!
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::JoinCol(join_alias="r", col="blocked"),
                @ontology.Expr::LitBool(true),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="s23_ord", col="active_flag"),
                @ontology.Expr::LitBool(false),
              ),
            ),
          ),
        ),
      ),
      projections=[
        @ontology.project_field(o_tenant),
        @ontology.project_field(o_tag),
      ],
      join_projections=[("r", "tier", "reg_tier")],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s23_01",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
        ],
        policies=[
          // Disjunctive (OR) allow policies: tenant match OR public tag='public'
          @ontology.PolicySpec::new(
            name="pol_tenant",
            entity="s23_ord",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="s23_ord", col="tenant_id"),
                @ontology.Expr::Param("tenant_id"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_public_tag",
            entity="s23_ord",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="s23_ord", col="tag"),
                @ontology.Expr::LitString("public"),
              ),
            ),
          ),
          // Conjunctive exclusion policy: AND NOT (excluded = true)
          @ontology.PolicySpec::new(
            name="pol_exclude",
            entity="s23_ord",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="s23_ord", col="excluded"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        queries=[q_3vl_not],
      ),
    ])

    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)
    eng.seed_rows(@kernel.Cap::mint(), "s23_reg", [
      [
        ("id", @driver.SqlValue::Text("r_ok")),
        ("tier", @driver.SqlValue::Text("gold")),
        ("blocked", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_blk")),
        ("tier", @driver.SqlValue::Text("bad")),
        ("blocked", @driver.SqlValue::Bool(true)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "s23_cust", [
      [
        ("id", @driver.SqlValue::Text("c_ok")),
        ("reg_id", @driver.SqlValue::Text("r_ok")),
        ("name", @driver.SqlValue::Text("alice")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_blk")),
        ("reg_id", @driver.SqlValue::Text("r_blk")),
        ("name", @driver.SqlValue::Text("bob")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_noreg")),
        ("reg_id", @driver.SqlValue::Null),
        ("name", @driver.SqlValue::Text("charlie")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "s23_ord", [
      // o1: valid 2-hop path to r_ok (blocked=false), tenant t1 -> INCLUDED
      [
        ("id", @driver.SqlValue::Text("o1")),
        ("cust_id", @driver.SqlValue::Text("c_ok")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o2: valid 2-hop path to r_ok, tenant t2 BUT tag='public' (OR policy) -> INCLUDED
      [
        ("id", @driver.SqlValue::Text("o2")),
        ("cust_id", @driver.SqlValue::Text("c_ok")),
        ("tenant_id", @driver.SqlValue::Text("t2")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("public")),
      ],
      // o3: excluded=true (OnlyToExclude) -> EXCLUDED
      [
        ("id", @driver.SqlValue::Text("o3")),
        ("cust_id", @driver.SqlValue::Text("c_ok")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(true)),
        ("tag", @driver.SqlValue::Text("public")),
      ],
      // o4: cust_id IS NULL (1st hop missing!) with active_flag=true -> Kleene FALSE absorbs r -> INCLUDED!
      [
        ("id", @driver.SqlValue::Text("o4")),
        ("cust_id", @driver.SqlValue::Null),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o4_inactive: cust_id IS NULL (1st hop missing!) with active_flag=false -> NOT(UNKNOWN AND TRUE)=NULL -> EXCLUDED!
      [
        ("id", @driver.SqlValue::Text("o4_inactive")),
        ("cust_id", @driver.SqlValue::Null),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(false)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o5: cust exists (c_noreg) but reg_id IS NULL (2nd hop missing!) with active_flag=true -> Kleene FALSE absorbs r -> INCLUDED!
      [
        ("id", @driver.SqlValue::Text("o5")),
        ("cust_id", @driver.SqlValue::Text("c_noreg")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o5_inactive: cust exists (c_noreg) but reg_id IS NULL (2nd hop missing!) with active_flag=false -> NOT(UNKNOWN AND TRUE)=NULL -> EXCLUDED!
      [
        ("id", @driver.SqlValue::Text("o5_inactive")),
        ("cust_id", @driver.SqlValue::Text("c_noreg")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(false)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o6: valid 2-hop path to r_blk (blocked=true) AND active_flag=false -> NOT(TRUE AND TRUE)=FALSE -> EXCLUDED
      [
        ("id", @driver.SqlValue::Text("o6")),
        ("cust_id", @driver.SqlValue::Text("c_blk")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("active_flag", @driver.SqlValue::Bool(false)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
      // o7: wrong tenant t2 & tag='priv' -> EXCLUDED by policy
      [
        ("id", @driver.SqlValue::Text("o7")),
        ("cust_id", @driver.SqlValue::Text("c_ok")),
        ("tenant_id", @driver.SqlValue::Text("t2")),
        ("active_flag", @driver.SqlValue::Bool(true)),
        ("excluded", @driver.SqlValue::Bool(false)),
        ("tag", @driver.SqlValue::Text("priv")),
      ],
    ])

    cnt.reset()
    let res = eng.query(
      "q_3vl_not",
      input=@engine.QueryInput::new(
        params=Map([("tenant_id", @driver.SqlValue::Text("t1"))]),
      ),
    )
    let snap = cnt.snapshot()
    assert_eq(snap.tx_attempts, 0)
    assert_eq(snap.committed_tx, 0)
    assert_eq(snap.sql_count, 1)
    assert_eq(res.op_tag, @sql_compiler.PlanOpTag::ReadQuerySelectTag)

    let ids : Array[String] = []
    for row in res.rows {
      let rid = s23_row_text(row, "id").unwrap()
      ids.push(rid)
      if rid == "o1" || rid == "o2" {
        assert_eq(s23_row_text(row, "reg_tier"), Some("gold"))
      } else {
        assert_eq(s23_row_text(row, "reg_tier"), None)
      }
    }
    assert_eq(ids, ["o1", "o2", "o4", "o5"])

    // Verify ZERO `_Change_` rows were written
    let chg = s23_query(pg, "SELECT COUNT(*) FROM \"_Change_\"", [])
    assert_eq(chg[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
  })
}

///|
async test "m02_s23_02: explicit null-ordering (ASC NULLS FIRST / DESC NULLS LAST / id COLLATE C) + WITH _seek UNION ALL B-Tree seek cursor on 5,000 rows (EXPLAIN Index Cond, 0 Seq Scan, N={1,20,1000} O(1), Personal fallback)" {
  @driver.with_isolated_pg_db("m02_s23_02_seek_cursor", async fn(pg) {
    let (auth_ord, _, (o_cat, o_score, o_pii)) = @ontology.define_entity(
      S23Order::Witness,
      "s23_cur_ord",
      fn(m) {
        let cat = m.registered_string("cat", nullable=true)
        let score = m.registered_int("score", nullable=true)
        let pii = m.registered_personal_string(
          "email",
          subject_entity="s23_cur_ord",
          subject_path=["id"],
        )
        (cat, score, pii)
      },
    )
    let q_seek = @ontology.QuerySpec::new(
      name="q_seek",
      entity="s23_cur_ord",
      projections=[
        @ontology.project_field(o_cat),
        @ontology.project_field(o_score),
      ],
      order_by=[
        ("cat", @ontology.SortDir::AscNullsFirst),
        ("score", @ontology.SortDir::DescNullsLast),
      ],
      limit=Some(4),
    )
    let q_pii = @ontology.QuerySpec::new(
      name="q_pii_seek",
      entity="s23_cur_ord",
      projections=[@ontology.project_field(o_pii)],
      order_by=[("email", @ontology.SortDir::AscNullsFirst)],
      limit=Some(3),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s23_02",
        entities=[auth_ord.build_spec()],
        queries=[q_seek, q_pii],
      ),
    ])

    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)

    // 1. Exact mixed-NULL pagination walk (verifying every boundary: NULL/non-NULL ASC NULLS FIRST & DESC NULLS LAST)
    let seed_data : Array[(String, String?, Int64?, String)] = [
      ("id_01", None, Some(100L), "z@e"),
      ("id_02", None, Some(50L), "y@e"),
      ("id_03", None, None, "x@e"),
      ("id_04", None, None, "w@e"),
      ("id_05", Some("a"), Some(90L), "v@e"),
      ("id_06", Some("a"), Some(90L), "u@e"),
      ("id_07", Some("a"), Some(10L), "t@e"),
      ("id_08", Some("a"), None, "s@e"),
      ("id_09", Some("b"), Some(200L), "r@e"),
      ("id_10", Some("b"), None, "q@e"),
      ("id_11", Some("B"), Some(300L), "p@e"), // COLLATE "C": "B" (0x42) < "a" (0x61)
    ]
    let rows_to_seed : Array[Array[(String, @driver.SqlValue)]] = []
    for d in seed_data {
      rows_to_seed.push([
        ("id", @driver.SqlValue::Text(d.0)),
        (
          "cat",
          match d.1 {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "score",
          match d.2 {
            Some(n) => @driver.SqlValue::Int(n)
            None => @driver.SqlValue::Null
          },
        ),
        ("email", @driver.SqlValue::Text(d.3)),
      ])
    }
    eng.seed_rows(@kernel.Cap::mint(), "s23_cur_ord", rows_to_seed)

    // Expected order under (cat COLLATE "C" ASC NULLS FIRST, score DESC NULLS LAST, id COLLATE "C" ASC):
    let expected_ids = [
      "id_01", "id_02", "id_03", "id_04", "id_11", "id_05", "id_06", "id_07", "id_08",
      "id_09", "id_10",
    ]
    let collected : Array[String] = []
    let mut cur : @engine.KeysetCursor? = None
    let mut pages = 0
    while true {
      cnt.reset()
      let res = eng.query("q_seek", input=@engine.QueryInput::new(cursor=cur))
      let snap = cnt.snapshot()
      assert_eq(snap.tx_attempts, 0)
      assert_eq(snap.committed_tx, 0)
      assert_eq(snap.sql_count, 1)
      if pages == 0 {
        assert_eq(res.op_tag, @sql_compiler.PlanOpTag::ReadQuerySelectTag)
      } else {
        assert_eq(res.op_tag, @sql_compiler.PlanOpTag::ReadQuerySeekCursorTag)
      }
      for row in res.rows {
        collected.push(s23_row_text(row, "id").unwrap())
      }
      pages = pages + 1
      match res.next_cursor {
        None => break
        Some(nc) => {
          // Verify opaque token round-trip via `@text.json_text` / `@text.parse_json_strict`
          let tok = nc.encode_token()
          let dec = @engine.KeysetCursor::decode_token(tok)
          assert_eq(dec, nc)
          cur = Some(dec)
        }
      }
    }
    assert_eq(collected, expected_ids)
    assert_eq(pages, 3)

    // 2. Erasable Personal sort fallback -> walks strictly in immutable `"id" COLLATE "C" ASC` order
    let pii_ids : Array[String] = []
    let mut pcur : @engine.KeysetCursor? = None
    while true {
      let res = eng.query(
        "q_pii_seek",
        input=@engine.QueryInput::new(cursor=pcur),
      )
      for row in res.rows {
        pii_ids.push(s23_row_text(row, "id").unwrap())
      }
      match res.next_cursor {
        None => break
        Some(nc) => {
          assert_true(nc.anchor_only)
          pcur = Some(nc)
        }
      }
    }
    assert_eq(pii_ids, [
      "id_01", "id_02", "id_03", "id_04", "id_05", "id_06", "id_07", "id_08", "id_09",
      "id_10", "id_11",
    ])

    // 3. Scale to 5,000 rows and verify EXPLAIN (COSTS OFF) Index Cond + 0 Seq Scan across all 4 null masks
    s23_exec(pg, "TRUNCATE TABLE \"s23_cur_ord\"", [])
    let ids5 : Array[String] = []
    let cats5 : Array[String?] = []
    let scores5 : Array[Int64?] = []
    let emails5 : Array[String] = []
    for i = 0; i < 5000; i = i + 1 {
      ids5.push("k_" + s23_pad5(i))
      let cat_opt : String? = if i % 10 == 0 {
        None
      } else {
        Some("cat_" + (i % 25).to_string())
      }
      let sc_opt : Int64? = if i % 7 == 0 {
        None
      } else {
        Some((i * 37 % 1000).to_int64())
      }
      cats5.push(cat_opt)
      scores5.push(sc_opt)
      emails5.push("u\{i}@example.com")
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_cur_ord\" (\"id\", \"cat\", \"score\", \"email\") SELECT * FROM UNNEST($1::text[], $2::text[], $3::bigint[], $4::text[])",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ids5)),
        @driver.SqlValue::Text(s23_encode_pg_opt_text_arr(cats5)),
        @driver.SqlValue::Text(s23_encode_pg_int_arr(scores5)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(emails5)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_cur_ord\"", [])

    let test_cursors : Array[@engine.KeysetCursor] = [
      {
        values: ReadOnlyArray::from_array([
          ("cat", @driver.SqlValue::Text("cat_12")),
          ("score", @driver.SqlValue::Int(500L)),
        ]),
        anchor_id: "k_02500",
        anchor_only: false,
      },
      {
        values: ReadOnlyArray::from_array([
          ("cat", @driver.SqlValue::Null),
          ("score", @driver.SqlValue::Int(500L)),
        ]),
        anchor_id: "k_00500",
        anchor_only: false,
      },
      {
        values: ReadOnlyArray::from_array([
          ("cat", @driver.SqlValue::Text("cat_12")),
          ("score", @driver.SqlValue::Null),
        ]),
        anchor_id: "k_02500",
        anchor_only: false,
      },
      {
        values: ReadOnlyArray::from_array([
          ("cat", @driver.SqlValue::Null),
          ("score", @driver.SqlValue::Null),
        ]),
        anchor_id: "k_00500",
        anchor_only: false,
      },
    ]
    for tc in test_cursors {
      let (op, bparams) = eng.compile_query_sql(
        "q_seek",
        input=@engine.QueryInput::new(cursor=Some(tc), limit_override=Some(10)),
      )
      let sql = match op {
        @sql_compiler.SqlPlanOp::ReadQuerySeekCursor(sql~, ..) => sql
        _ => fail("expected ReadQuerySeekCursor")
      }
      let exp = s23_explain_text(pg, sql, bparams)
      assert_false(exp.contains("Seq Scan"))
      assert_true(exp.contains("Index Cond"))
      assert_true(exp.contains("idx_s23_cur_ord_qry_q_seek"))
    }

    // Also verify Personal anchor-only seek EXPLAIN -> 0 Seq Scan on primary key index
    let (pii_op, pii_params) = eng.compile_query_sql(
      "q_pii_seek",
      input=@engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([]),
          anchor_id: "k_02500",
          anchor_only: true,
        }),
        limit_override=Some(10),
      ),
    )
    let pii_sql = match pii_op {
      @sql_compiler.SqlPlanOp::ReadQuerySeekCursor(sql~, ..) => sql
      _ => fail("expected ReadQuerySeekCursor for pii")
    }
    let pii_exp = s23_explain_text(pg, pii_sql, pii_params)
    assert_false(pii_exp.contains("Seq Scan"))
    assert_true(pii_exp.contains("Index Cond"))
  })
}

///|
async test "m02_s23_03: GROUP BY single-statement exact aggregation (COUNT/SUM/MIN/MAX + 5-mode 0-ULP AVG on NUMERIC(18,17), 20*9e17 wide sum, empty & all-NULL groups)" {
  @driver.with_isolated_pg_db("m02_s23_03_groupby_avg", async fn(pg) {
    let (auth_m, _, (_m_grp, _m_hi, _m_wide, _m_tie)) = @ontology.define_entity(
      S23Order::Witness,
      "s23_metric",
      fn(m) {
        let grp = m.registered_string("grp", nullable=false)
        let hi = m.registered_decimal(
          "hi_val",
          precision=18,
          scale=17,
          nullable=true,
        )
        let wide = m.registered_decimal(
          "wide_val",
          precision=18,
          scale=0,
          nullable=true,
        )
        let tie = m.registered_decimal(
          "tie_val",
          precision=18,
          scale=2,
          nullable=true,
        )
        (grp, hi, wide, tie)
      },
    )

    let q_grp = @ontology.QuerySpec::new(
      name="q_grp_all",
      entity="s23_metric",
      group_by=["grp"],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt_all",
          op=@ontology.QueryAggOp::CountAll,
        ),
        @ontology.QueryAggCol::new(
          output_name="cnt_tie",
          op=@ontology.QueryAggOp::CountCol(col="tie_val"),
        ),
        @ontology.QueryAggCol::new(
          output_name="sum_wide",
          op=@ontology.QueryAggOp::Sum(
            col="wide_val",
            out_precision=None,
            out_scale=None,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="min_tie",
          op=@ontology.QueryAggOp::Min(col="tie_val"),
        ),
        @ontology.QueryAggCol::new(
          output_name="max_tie",
          op=@ontology.QueryAggOp::Max(col="tie_val"),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_hi_hu",
          op=@ontology.QueryAggOp::Avg(
            col="hi_val",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=17,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_hi_tr",
          op=@ontology.QueryAggOp::Avg(
            col="hi_val",
            rounding=@ontology.RoundingMode::Truncate,
            out_precision=18,
            out_scale=17,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_wide_hu",
          op=@ontology.QueryAggOp::Avg(
            col="wide_val",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=0,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tie_hu",
          op=@ontology.QueryAggOp::Avg(
            col="tie_val",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tie_he",
          op=@ontology.QueryAggOp::Avg(
            col="tie_val",
            rounding=@ontology.RoundingMode::HalfEven,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tie_fl",
          op=@ontology.QueryAggOp::Avg(
            col="tie_val",
            rounding=@ontology.RoundingMode::Floor,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tie_cl",
          op=@ontology.QueryAggOp::Avg(
            col="tie_val",
            rounding=@ontology.RoundingMode::Ceil,
            out_precision=18,
            out_scale=1,
          ),
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_tie_tr",
          op=@ontology.QueryAggOp::Avg(
            col="tie_val",
            rounding=@ontology.RoundingMode::Truncate,
            out_precision=18,
            out_scale=1,
          ),
        ),
      ],
    )
    let q_empty_global = @ontology.QuerySpec::new(
      name="q_empty_global",
      entity="s23_metric",
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="s23_metric", col="grp"),
            @ontology.Expr::LitString("__no_such_group__"),
          ),
        ),
      ),
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt",
          op=@ontology.QueryAggOp::CountAll,
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_hi",
          op=@ontology.QueryAggOp::Avg(
            col="hi_val",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=17,
          ),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_s23_03", entities=[auth_m.build_spec()], queries=[
        q_grp, q_empty_global,
      ]),
    ])

    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)

    let seed_rows : Array[Array[(String, @driver.SqlValue)]] = []
    // Group "g_hi17": 3 rows with 1, 1, 0 -> avg = 2/3 = 0.66666666666666667 (HalfUp) vs 0.66666666666666666 (Truncate) — 0-ULP!
    // (Bare PG numeric_div truncates at scale=16 -> 0.66666666666666670 losing 2-3 ULP!)
    let one17 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int64(100000000000000000L),
      scale=17,
    )
    let zero17 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(0),
      scale=17,
    )
    seed_rows.push([
      ("id", @driver.SqlValue::Text("h1")),
      ("grp", @driver.SqlValue::Text("g_hi17")),
      ("hi_val", one17),
      ("wide_val", @driver.SqlValue::Null),
      ("tie_val", @driver.SqlValue::Null),
    ])
    seed_rows.push([
      ("id", @driver.SqlValue::Text("h2")),
      ("grp", @driver.SqlValue::Text("g_hi17")),
      ("hi_val", one17),
      ("wide_val", @driver.SqlValue::Null),
      ("tie_val", @driver.SqlValue::Null),
    ])
    seed_rows.push([
      ("id", @driver.SqlValue::Text("h3")),
      ("grp", @driver.SqlValue::Text("g_hi17")),
      ("hi_val", zero17),
      ("wide_val", @driver.SqlValue::Null),
      ("tie_val", @driver.SqlValue::Null),
    ])

    // Group "g_wide": 20 rows of 900000000000000000 (9e17) -> sum = 1.8e19 > Int64::MAX, avg = 9e17
    let v9e17 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int64(900000000000000000L),
      scale=0,
    )
    for i = 0; i < 20; i = i + 1 {
      seed_rows.push([
        ("id", @driver.SqlValue::Text("w_" + s23_pad5(i))),
        ("grp", @driver.SqlValue::Text("g_wide")),
        ("hi_val", @driver.SqlValue::Null),
        ("wide_val", v9e17),
        ("tie_val", @driver.SqlValue::Null),
      ])
    }

    // Group "g_neg_tie": -0.20 and -0.30 -> avg = -0.25 -> at scale 1:
    // HalfUp = -0.3, HalfEven = -0.2, Floor = -0.3, Ceil = -0.2, Truncate = -0.2
    seed_rows.push([
      ("id", @driver.SqlValue::Text("nt1")),
      ("grp", @driver.SqlValue::Text("g_neg_tie")),
      ("hi_val", @driver.SqlValue::Null),
      ("wide_val", @driver.SqlValue::Null),
      (
        "tie_val",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(-20),
          scale=2,
        ),
      ),
    ])
    seed_rows.push([
      ("id", @driver.SqlValue::Text("nt2")),
      ("grp", @driver.SqlValue::Text("g_neg_tie")),
      ("hi_val", @driver.SqlValue::Null),
      ("wide_val", @driver.SqlValue::Null),
      (
        "tie_val",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(-30),
          scale=2,
        ),
      ),
    ])

    // Group "g_pos_tie": 0.20 and 0.30 -> avg = 0.25 -> at scale 1:
    // HalfUp = 0.3, HalfEven = 0.2, Floor = 0.2, Ceil = 0.3, Truncate = 0.2
    seed_rows.push([
      ("id", @driver.SqlValue::Text("pt1")),
      ("grp", @driver.SqlValue::Text("g_pos_tie")),
      ("hi_val", @driver.SqlValue::Null),
      ("wide_val", @driver.SqlValue::Null),
      (
        "tie_val",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(20),
          scale=2,
        ),
      ),
    ])
    seed_rows.push([
      ("id", @driver.SqlValue::Text("pt2")),
      ("grp", @driver.SqlValue::Text("g_pos_tie")),
      ("hi_val", @driver.SqlValue::Null),
      ("wide_val", @driver.SqlValue::Null),
      (
        "tie_val",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(30),
          scale=2,
        ),
      ),
    ])

    // Group "g_nulls": all value columns NULL -> COUNT(col)=0, SUM/MIN/MAX/AVG=NULL
    seed_rows.push([
      ("id", @driver.SqlValue::Text("n1")),
      ("grp", @driver.SqlValue::Text("g_nulls")),
      ("hi_val", @driver.SqlValue::Null),
      ("wide_val", @driver.SqlValue::Null),
      ("tie_val", @driver.SqlValue::Null),
    ])
    eng.seed_rows(@kernel.Cap::mint(), "s23_metric", seed_rows)

    cnt.reset()
    let res = eng.query("q_grp_all")
    let snap = cnt.snapshot()
    assert_eq(snap.tx_attempts, 0)
    assert_eq(snap.committed_tx, 0)
    assert_eq(snap.sql_count, 1)
    assert_eq(res.op_tag, @sql_compiler.PlanOpTag::ReadQueryGroupByTag)
    assert_eq(res.rows.length(), 5)

    // Rows ordered by grp COLLATE "C" ASC: g_hi17, g_neg_tie, g_nulls, g_pos_tie, g_wide
    let r_hi = res.rows[0]
    assert_eq(s23_row_text(r_hi, "grp"), Some("g_hi17"))
    assert_eq(
      s23_dec_str(s23_row_val(r_hi, "avg_hi_hu")),
      "66666666666666667/10^17",
    )
    assert_eq(
      s23_dec_str(s23_row_val(r_hi, "avg_hi_tr")),
      "66666666666666666/10^17",
    )

    let r_nt = res.rows[1]
    assert_eq(s23_row_text(r_nt, "grp"), Some("g_neg_tie"))
    assert_eq(s23_dec_str(s23_row_val(r_nt, "min_tie")), "-30/10^2")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "max_tie")), "-20/10^2")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "avg_tie_hu")), "-3/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "avg_tie_he")), "-2/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "avg_tie_fl")), "-3/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "avg_tie_cl")), "-2/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_nt, "avg_tie_tr")), "-2/10^1")

    let r_nu = res.rows[2]
    assert_eq(s23_row_text(r_nu, "grp"), Some("g_nulls"))
    assert_eq(s23_row_val(r_nu, "cnt_all"), @driver.SqlValue::Int(1L))
    assert_eq(s23_row_val(r_nu, "cnt_tie"), @driver.SqlValue::Int(0L))
    assert_eq(s23_row_val(r_nu, "avg_tie_hu"), @driver.SqlValue::Null)
    assert_eq(s23_row_val(r_nu, "sum_wide"), @driver.SqlValue::Null)

    let r_pt = res.rows[3]
    assert_eq(s23_row_text(r_pt, "grp"), Some("g_pos_tie"))
    assert_eq(s23_dec_str(s23_row_val(r_pt, "avg_tie_hu")), "3/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_pt, "avg_tie_he")), "2/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_pt, "avg_tie_fl")), "2/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_pt, "avg_tie_cl")), "3/10^1")
    assert_eq(s23_dec_str(s23_row_val(r_pt, "avg_tie_tr")), "2/10^1")

    let r_wd = res.rows[4]
    assert_eq(s23_row_text(r_wd, "grp"), Some("g_wide"))
    assert_eq(s23_row_val(r_wd, "cnt_all"), @driver.SqlValue::Int(20L))
    assert_eq(
      s23_dec_str(s23_row_val(r_wd, "sum_wide")),
      "18000000000000000000/10^0",
    )
    assert_eq(
      s23_dec_str(s23_row_val(r_wd, "avg_wide_hu")),
      "900000000000000000/10^0",
    )

    // Empty global aggregate returns 1 row with COUNT=0 and AVG=NULL
    cnt.reset()
    let empty_res = eng.query("q_empty_global")
    assert_eq(cnt.snapshot().tx_attempts, 0)
    assert_eq(cnt.snapshot().sql_count, 1)
    assert_eq(empty_res.rows.length(), 1)
    assert_eq(s23_row_val(empty_res.rows[0], "cnt"), @driver.SqlValue::Int(0L))
    assert_eq(s23_row_val(empty_res.rows[0], "avg_hi"), @driver.SqlValue::Null)
  })
}

///|
async test "m02_s23_04: Nearest Mode B public HNSW (Cosine <=> & L2 <->, 10k vector(8), session hnsw.ef_search=100, zero SET LOCAL, 20 queries Recall@10 >= 0.95, EXPLAIN HNSW Index Scan & 0 Seq Scan)" {
  @driver.with_isolated_pg_db("m02_s23_04_hnsw_10k", async fn(pg) {
    let (auth_v, _, (v_lbl, _v_cos, _v_l2)) = @ontology.define_entity(
      S23VecPub::Witness,
      "s23_vec_pub",
      fn(m) {
        let lbl = m.registered_string("label", nullable=false)
        let cos_emb = m.registered_vector("cos_emb", dims=8, nullable=false)
        let l2_emb = m.registered_vector("l2_emb", dims=8, nullable=false)
        (lbl, cos_emb, l2_emb)
      },
    )
    let q_cos = @ontology.QuerySpec::new(
      name="q_pub_cos",
      entity="s23_vec_pub",
      projections=[@ontology.project_field(v_lbl)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="cos_emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=10,
          ann_k=20,
        ),
      ),
    )
    let q_l2 = @ontology.QuerySpec::new(
      name="q_pub_l2",
      entity="s23_vec_pub",
      projections=[@ontology.project_field(v_lbl)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="l2_emb",
          metric=@ontology.VectorMetric::L2,
          limit=10,
          ann_k=20,
        ),
      ),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_s23_04", entities=[auth_v.build_spec()], queries=[
        q_cos, q_l2,
      ]),
    ])

    let setup_eng = @engine.Engine::open(pg, plan)
    let _ = setup_eng

    // Bulk load 10,000 deterministic vector(8) rows in a single UNNEST statement
    let rng = S23Rng::new(20261228U)
    let ids : Array[String] = []
    let labels : Array[String] = []
    let vecs : Array[Array[Double]] = []
    let vec_strs : Array[String] = []
    for i = 0; i < 10000; i = i + 1 {
      let id = "v_" + s23_pad5(i)
      let v = s23_make_vec8(rng)
      ids.push(id)
      labels.push("lbl_\{i}")
      vecs.push(v)
      vec_strs.push(s23_format_vec(v))
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_pub\" (\"id\", \"label\", \"cos_emb\", \"l2_emb\") SELECT u.id, u.lbl, u.v::vector, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[]) AS u(id, lbl, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(labels)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(vec_strs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_vec_pub\"", [])

    // Open session driver with `hnsw_ef_search = Some(100)` (zero read-time `SET LOCAL`!)
    let ef_pg = @driver.PostgresDriver::open(pg.url(), hnsw_ef_search=Some(100))
    let cnt = @driver.CountingDriver::new(ef_pg)
    let read_eng = @engine.Engine::new(cnt, plan)

    let mut cos_hits = 0
    let mut l2_hits = 0
    let qrng = S23Rng::new(99887766U)
    for qi = 0; qi < 20; qi = qi + 1 {
      let qv = s23_make_vec8(qrng)
      let qstr = s23_format_vec(qv)

      // Cosine query
      let truth_cos = s23_exact_topk(ids, vecs, qv, 10, true)
      cnt.reset()
      let r_cos = read_eng.query(
        "q_pub_cos",
        input=@engine.QueryInput::new(
          params=Map([("query_vec", @driver.SqlValue::Text(qstr))]),
        ),
      )
      assert_eq(cnt.snapshot().tx_attempts, 0)
      assert_eq(cnt.snapshot().committed_tx, 0)
      assert_eq(cnt.snapshot().sql_count, 1)
      assert_eq(r_cos.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
      assert_eq(r_cos.rows.length(), 10)
      for row in r_cos.rows {
        let rid = s23_row_text(row, "id").unwrap()
        if truth_cos.contains(rid) {
          cos_hits = cos_hits + 1
        }
      }

      // L2 query
      let truth_l2 = s23_exact_topk(ids, vecs, qv, 10, false)
      cnt.reset()
      let r_l2 = read_eng.query(
        "q_pub_l2",
        input=@engine.QueryInput::new(
          params=Map([("query_vec", @driver.SqlValue::Text(qstr))]),
        ),
      )
      assert_eq(cnt.snapshot().tx_attempts, 0)
      assert_eq(cnt.snapshot().committed_tx, 0)
      assert_eq(cnt.snapshot().sql_count, 1)
      assert_eq(r_l2.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
      assert_eq(r_l2.rows.length(), 10)
      for row in r_l2.rows {
        let rid = s23_row_text(row, "id").unwrap()
        if truth_l2.contains(rid) {
          l2_hits = l2_hits + 1
        }
      }

      if qi == 0 {
        // Verify EXPLAIN hits HNSW Index Scan with 0 Seq Scan on both Cosine and L2
        let (op_c, bp_c) = read_eng.compile_query_sql(
          "q_pub_cos",
          input=@engine.QueryInput::new(
            params=Map([("query_vec", @driver.SqlValue::Text(qstr))]),
          ),
        )
        let sql_c = match op_c {
          @sql_compiler.SqlPlanOp::ReadQueryNearestHnsw(sql~, ..) => sql
          _ => fail("expected ReadQueryNearestHnsw")
        }
        let exp_c = s23_explain_text(ef_pg, sql_c, bp_c)
        assert_false(exp_c.contains("Seq Scan"))
        assert_true(exp_c.contains("Index Scan"))
        assert_true(exp_c.contains("idx_s23_vec_pub_hnsw_cos_emb_cos"))

        let (op_l, bp_l) = read_eng.compile_query_sql(
          "q_pub_l2",
          input=@engine.QueryInput::new(
            params=Map([("query_vec", @driver.SqlValue::Text(qstr))]),
          ),
        )
        let sql_l = match op_l {
          @sql_compiler.SqlPlanOp::ReadQueryNearestHnsw(sql~, ..) => sql
          _ => fail("expected ReadQueryNearestHnsw")
        }
        let exp_l = s23_explain_text(ef_pg, sql_l, bp_l)
        assert_false(exp_l.contains("Seq Scan"))
        assert_true(exp_l.contains("Index Scan"))
        assert_true(exp_l.contains("idx_s23_vec_pub_hnsw_l2_emb_l2"))
      }
    }

    // Recall@10 >= 0.95 over 20 queries (190 / 200) on BOTH Cosine and L2
    assert_true(cos_hits >= 190)
    assert_true(l2_hits >= 190)
    s23_close(ef_pg)
  })
}

///|
async test "m02_s23_05: Nearest Mode B exclusive partial HNSW (10k, Recall@10 >= 0.95, 0 cross-tenant interference) vs Mode A fallbacks (row policy, coexisting global+partial, parameterized $tenant_id, 25 equidistant exact min PK, 1,500 cross-tenant mutations)" {
  @driver.with_isolated_pg_db("m02_s23_05_dual_nearest", async fn(pg) {
    // 1. Exclusive per-partition partial HNSW (Mode B for static literal 't1', Mode A for parameterized $tenant_id)
    let (auth_part, _, (pt_ten, _pt_emb)) = @ontology.define_entity(
      S23VecPart::Witness,
      "s23_vec_part",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (ten, emb)
      },
    )
    // 2. Row-excluding policy (tenant + visible=true) -> Mode A AuthorizedExact
    let (auth_pol, _, (pl_ten, pl_vis, _pl_emb)) = @ontology.define_entity(
      S23VecPol::Witness,
      "s23_vec_pol",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let vis = m.registered_bool("visible", nullable=false)
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (ten, vis, emb)
      },
    )
    // 3. Coexisting global + partial HNSW -> FORCED Mode A AuthorizedExact
    let (auth_coex, _, (cx_ten, _cx_emb)) = @ontology.define_entity(
      S23VecCoex::Witness,
      "s23_vec_coex",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (ten, emb)
      },
    )

    let q_part_lit_t1 = @ontology.QuerySpec::new(
      name="q_part_lit_t1",
      entity="s23_vec_part",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[@ontology.project_field(pt_ten)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=10,
          ann_k=20,
          partition_literal=Some(("tenant_id", "t1")),
        ),
      ),
    )
    let q_part_param = @ontology.QuerySpec::new(
      name="q_part_param",
      entity="s23_vec_part",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[@ontology.project_field(pt_ten)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=3,
          ann_k=10,
        ),
      ),
    )
    let q_pol_exact = @ontology.QuerySpec::new(
      name="q_pol_exact",
      entity="s23_vec_pol",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[
        @ontology.project_field(pl_ten),
        @ontology.project_field(pl_vis),
      ],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=3,
          ann_k=10,
        ),
      ),
    )
    let q_coex_t1 = @ontology.QuerySpec::new(
      name="q_coex_t1",
      entity="s23_vec_coex",
      projections=[@ontology.project_field(cx_ten)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=3,
          ann_k=10,
          partition_literal=Some(("tenant_id", "t1")),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s23_05",
        entities=[
          auth_part.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_part_hnsw_t1",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              partition_pred=Some(("tenant_id", "t1")),
            ),
            @ontology.VectorIndexDecl::new(
              name="idx_part_hnsw_t2",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              partition_pred=Some(("tenant_id", "t2")),
            ),
          ]),
          auth_pol.build_spec(),
          auth_coex.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_coex_global_hnsw",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              partition_pred=None,
            ),
            @ontology.VectorIndexDecl::new(
              name="idx_coex_part_t1_hnsw",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              partition_pred=Some(("tenant_id", "t1")),
            ),
          ]),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_part_ten",
            entity="s23_vec_part",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(
                  entity="s23_vec_part",
                  col="tenant_id",
                ),
                @ontology.Expr::Param("tenant_id"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_auth_vis",
            entity="s23_vec_pol",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="s23_vec_pol",
                    col="tenant_id",
                  ),
                  @ontology.Expr::Param("tenant_id"),
                ),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="s23_vec_pol", col="visible"),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
        ],
        queries=[q_part_lit_t1, q_part_param, q_pol_exact, q_coex_t1],
      ),
    ])

    let _ = @engine.Engine::open(pg, plan)

    // --- Part A: 10,000 rows in s23_vec_part (5,000 t1 + 5,000 t2) -> Exclusive Partial HNSW Mode B ---
    let rng = S23Rng::new(11223344U)
    let p_ids : Array[String] = []
    let p_tens : Array[String] = []
    let p_vstrs : Array[String] = []
    let t1_ids : Array[String] = []
    let t1_vecs : Array[Array[Double]] = []
    for i = 0; i < 10000; i = i + 1 {
      let id = "p_" + s23_pad5(i)
      let ten = if i < 5000 { "t1" } else { "t2" }
      let v = s23_make_vec8(rng)
      p_ids.push(id)
      p_tens.push(ten)
      p_vstrs.push(s23_format_vec(v))
      if ten == "t1" {
        t1_ids.push(id)
        t1_vecs.push(v)
      }
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_part\" (\"id\", \"tenant_id\", \"emb\") SELECT u.id, u.ten, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[]) AS u(id, ten, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(p_ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(p_tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(p_vstrs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_vec_part\"", [])

    let ef_pg = @driver.PostgresDriver::open(pg.url(), hnsw_ef_search=Some(100))
    let cnt = @driver.CountingDriver::new(ef_pg)
    let read_eng = @engine.Engine::new(cnt, plan)

    let qrng = S23Rng::new(55667788U)
    let mut part_hits = 0
    let mut first_qstr = ""
    let mut first_t1_ids : Array[String] = []
    for qi = 0; qi < 20; qi = qi + 1 {
      let qv = s23_make_vec8(qrng)
      let qstr = s23_format_vec(qv)
      let truth = s23_exact_topk(t1_ids, t1_vecs, qv, 10, true)
      cnt.reset()
      let res = read_eng.query(
        "q_part_lit_t1",
        input=@engine.QueryInput::new(
          params=Map([
            ("tenant_id", @driver.SqlValue::Text("t1")),
            ("query_vec", @driver.SqlValue::Text(qstr)),
          ]),
        ),
      )
      assert_eq(cnt.snapshot().tx_attempts, 0)
      assert_eq(cnt.snapshot().sql_count, 1)
      assert_eq(res.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
      assert_eq(res.rows.length(), 10)
      let got_ids : Array[String] = []
      for row in res.rows {
        let rid = s23_row_text(row, "id").unwrap()
        assert_eq(s23_row_text(row, "tenant_id"), Some("t1"))
        got_ids.push(rid)
        if truth.contains(rid) {
          part_hits = part_hits + 1
        }
      }
      if qi == 0 {
        first_qstr = qstr
        first_t1_ids = got_ids
        let (op, bp) = read_eng.compile_query_sql(
          "q_part_lit_t1",
          input=@engine.QueryInput::new(
            params=Map([
              ("tenant_id", @driver.SqlValue::Text("t1")),
              ("query_vec", @driver.SqlValue::Text(qstr)),
            ]),
          ),
        )
        let sql = match op {
          @sql_compiler.SqlPlanOp::ReadQueryNearestHnsw(sql~, ..) => sql
          _ => fail("expected ReadQueryNearestHnsw")
        }
        let exp = s23_explain_text(ef_pg, sql, bp)
        assert_false(exp.contains("Seq Scan"))
        assert_true(exp.contains("idx_part_hnsw_t1"))
      }
    }
    assert_true(part_hits >= 190)

    // Mutate/insert 1,000 exact-match vectors in tenant 't2' -> 0 interference on 't1' partial HNSW!
    let t2_ids : Array[String] = []
    let t2_tens : Array[String] = []
    let t2_vs : Array[String] = []
    for i = 0; i < 1000; i = i + 1 {
      t2_ids.push("t2_attack_" + s23_pad5(i))
      t2_tens.push("t2")
      t2_vs.push(first_qstr)
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_part\" (\"id\", \"tenant_id\", \"emb\") SELECT u.id, u.ten, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[]) AS u(id, ten, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(t2_ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(t2_tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(t2_vs)),
      ],
    )
    let after_t2_attack = read_eng.query(
      "q_part_lit_t1",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("query_vec", @driver.SqlValue::Text(first_qstr)),
        ]),
      ),
    )
    let after_ids : Array[String] = []
    for row in after_t2_attack.rows {
      after_ids.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(after_ids, first_t1_ids)

    // Verify parameterized `$tenant_id` without static literal forces Mode A (`ReadQueryNearestExactTag`)
    // Add 25 selective rows for tenant 't_small' (<0.3% selectivity) so PG planner uses the synthesized policy B-Tree index
    let ts_ids : Array[String] = []
    let ts_tens : Array[String] = []
    let ts_vs : Array[String] = []
    for i = 1; i <= 25; i = i + 1 {
      let s = if i < 10 { "0\{i}" } else { "\{i}" }
      ts_ids.push("ts_\{s}")
      ts_tens.push("t_small")
      ts_vs.push(first_qstr)
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_part\" (\"id\", \"tenant_id\", \"emb\") SELECT u.id, u.ten, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[]) AS u(id, ten, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ts_ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ts_tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ts_vs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_vec_part\"", [])
    let (param_op, param_bp) = read_eng.compile_query_sql(
      "q_part_param",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t_small")),
          ("query_vec", @driver.SqlValue::Text(first_qstr)),
        ]),
      ),
    )
    assert_eq(
      param_op.op_tag(),
      @sql_compiler.PlanOpTag::ReadQueryNearestExactTag,
    )
    let param_sql = match param_op {
      @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => sql
      _ => fail("expected ReadQueryNearestExact")
    }
    let param_exp = s23_explain_text(ef_pg, param_sql, param_bp)
    assert_false(param_exp.contains("Seq Scan"))
    assert_false(param_exp.contains("idx_part_hnsw"))
    let param_res = read_eng.query(
      "q_part_param",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t_small")),
          ("query_vec", @driver.SqlValue::Text(first_qstr)),
        ]),
      ),
    )
    let param_got : Array[String] = []
    for row in param_res.rows {
      param_got.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(param_got, ["ts_01", "ts_02", "ts_03"])

    // --- Part B: Mode A AuthorizedExact (row policy, 25 equidistant exact min PK, 1,500 cross-tenant/hidden mutations) ---
    let eq_vec = "[1,0,0,0,0,0,0,0]"
    let pol_ids : Array[String] = []
    let pol_tens : Array[String] = []
    let pol_vis : Array[Bool] = []
    let pol_vs : Array[String] = []
    // 25 equidistant authorized rows for tenant t1 (id_01 .. id_25)
    for i = 1; i <= 25; i = i + 1 {
      let s = if i < 10 { "0\{i}" } else { "\{i}" }
      pol_ids.push("id_\{s}")
      pol_tens.push("t1")
      pol_vis.push(true)
      pol_vs.push(eq_vec)
    }
    // 2,000 background noise rows in t2 & hidden rows in t1 (so planner uses policy B-Tree index)
    for i = 0; i < 2000; i = i + 1 {
      pol_ids.push("bg_" + s23_pad5(i))
      pol_tens.push(if i < 1500 { "t2" } else { "t1" })
      pol_vis.push(i < 1500)
      pol_vs.push(eq_vec)
    }
    let bbuf = StringBuilder()
    bbuf.write_char('{')
    for i = 0; i < pol_vis.length(); i = i + 1 {
      if i > 0 {
        bbuf.write_char(',')
      }
      bbuf.write_string(if pol_vis[i] { "t" } else { "f" })
    }
    bbuf.write_char('}')
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_pol\" (\"id\", \"tenant_id\", \"visible\", \"emb\") SELECT u.id, u.ten, u.vis, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::boolean[], $4::text[]) AS u(id, ten, vis, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(pol_ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(pol_tens)),
        @driver.SqlValue::Text(bbuf.to_string()),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(pol_vs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_vec_pol\"", [])

    cnt.reset()
    let pol_res = read_eng.query(
      "q_pol_exact",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("query_vec", @driver.SqlValue::Text(eq_vec)),
        ]),
      ),
    )
    assert_eq(cnt.snapshot().tx_attempts, 0)
    assert_eq(cnt.snapshot().sql_count, 1)
    assert_eq(pol_res.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
    let pol_got : Array[String] = []
    for row in pol_res.rows {
      pol_got.push(s23_row_text(row, "id").unwrap())
    }
    // Exact lexicographically smallest 3 PKs among 25 equidistant vectors!
    assert_eq(pol_got, ["id_01", "id_02", "id_03"])

    let (pol_op, pol_bp) = read_eng.compile_query_sql(
      "q_pol_exact",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("query_vec", @driver.SqlValue::Text(eq_vec)),
        ]),
      ),
    )
    let pol_sql = match pol_op {
      @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => sql
      _ => fail("expected ReadQueryNearestExact")
    }
    let pol_exp = s23_explain_text(ef_pg, pol_sql, pol_bp)
    assert_false(pol_exp.contains("Seq Scan"))
    assert_true(pol_exp.contains("Index"))

    // Mutate + insert + delete 1,500 cross-tenant & hidden rows -> 100% zero interference!
    s23_exec(
      pg,
      "UPDATE \"s23_vec_pol\" SET \"emb\" = '[0.9999,0.0001,0,0,0,0,0,0]'::vector WHERE \"tenant_id\" = 't2'",
      [],
    )
    s23_exec(
      pg,
      "DELETE FROM \"s23_vec_pol\" WHERE \"tenant_id\" = 't1' AND \"visible\" = FALSE",
      [],
    )
    let pol_res2 = read_eng.query(
      "q_pol_exact",
      input=@engine.QueryInput::new(
        params=Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("query_vec", @driver.SqlValue::Text(eq_vec)),
        ]),
      ),
    )
    let pol_got2 : Array[String] = []
    for row in pol_res2.rows {
      pol_got2.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(pol_got2, ["id_01", "id_02", "id_03"])

    // --- Part C: Coexisting global + partial HNSW forces Mode A (NEVER touches global HNSW!) ---
    let cx_ids : Array[String] = []
    let cx_tens : Array[String] = []
    let cx_vs : Array[String] = []
    for i = 1; i <= 25; i = i + 1 {
      let s = if i < 10 { "0\{i}" } else { "\{i}" }
      cx_ids.push("cx_\{s}")
      cx_tens.push("t1")
      cx_vs.push(eq_vec)
    }
    for i = 0; i < 1500; i = i + 1 {
      cx_ids.push("cxt2_" + s23_pad5(i))
      cx_tens.push("t2")
      cx_vs.push(eq_vec)
    }
    s23_exec(
      pg,
      "INSERT INTO \"s23_vec_coex\" (\"id\", \"tenant_id\", \"emb\") SELECT u.id, u.ten, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[]) AS u(id, ten, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(cx_ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(cx_tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(cx_vs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"s23_vec_coex\"", [])

    let cx_res = read_eng.query(
      "q_coex_t1",
      input=@engine.QueryInput::new(
        params=Map([("query_vec", @driver.SqlValue::Text(eq_vec))]),
      ),
    )
    assert_eq(cx_res.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
    let cx_got : Array[String] = []
    for row in cx_res.rows {
      cx_got.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(cx_got, ["cx_01", "cx_02", "cx_03"])

    let (cx_op, cx_bp) = read_eng.compile_query_sql(
      "q_coex_t1",
      input=@engine.QueryInput::new(
        params=Map([("query_vec", @driver.SqlValue::Text(eq_vec))]),
      ),
    )
    let cx_sql = match cx_op {
      @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => sql
      _ => fail("expected ReadQueryNearestExact")
    }
    let cx_exp = s23_explain_text(ef_pg, cx_sql, cx_bp)
    assert_false(cx_exp.contains("Seq Scan"))
    assert_false(cx_exp.contains("idx_coex_global_hnsw"))

    s23_close(ef_pg)
  })
}

///|
async test "m02_s23_06: full-constructor Outcome (Unit, CreatedIds, UpdatedVersion, Projected) Mode C vs Mode D parity and policy visibility filtering" {
  @driver.with_isolated_pg_db("m02_s23_06_outcomes", async fn(pg) {
    let (auth_p, ent_p, (p_owner, p_cnt)) = @ontology.define_entity(
      S23OutParent::Witness,
      "out_parent",
      fn(m) {
        let owner = m.fact_string("owner_id")
        let cnt = m.derived_int("item_cnt")
        (owner, cnt)
      },
    )
    let (auth_i, _, (i_pid, i_owner, i_val, i_st)) = @ontology.define_entity(
      S23OutItem::Witness,
      "out_item",
      fn(m) {
        let pid = m.fact_ref(ent_p, "parent_id")
        let owner = m.fact_string("owner_id")
        let val = m.registered_int("val")
        let st = m.state_col("state", states=["open", "done"], initial_states=[
          "open",
        ])
        (pid, owner, val, st)
      },
    )
    let d_cnt = auth_p.define_derived(
      p_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="out_item",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("parent_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=None,
      ),
    )
    let b_item_full = auth_i.export_birth(
      "birth_item_full",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_i, i_pid, @ontology.Expr::Param("pid")),
          @ontology.birth_set(auth_i, i_owner, @ontology.Expr::Param("owner")),
          @ontology.birth_set(auth_i, i_val, @ontology.Expr::Param("val")),
          @ontology.patch_state(auth_i, i_st, "open"),
        ]),
      ),
    )
    let t_inc_c = auth_i.export_transition(
      "inc_val",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.patch_set(
            auth_i,
            i_val,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::TargetCol(entity="out_item", col="val"),
              @ontology.Expr::Param("delta"),
            ),
          ),
        ]),
      ),
      from_states=Some(["open"]),
    )
    let t_close = auth_i.export_transition(
      "close_item",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([@ontology.patch_state(auth_i, i_st, "done")]),
      ),
      from_states=Some(["open"]),
    )

    // Mode C (non-colliding flat set) interactions vs Mode D (colliding ordered fold) interactions
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s23_06",
        entities=[auth_p.build_spec(derived=[d_cnt]), auth_i.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="item_owner_vis",
            entity="out_item",
            shows_cols=["val", "state", "_version"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="out_item", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          // 1. Outcome::Unit (Mode C)
          @ontology.InteractionDecl::new(
            "create_unit_c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "val",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_bu",
                b_item_full,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Unit,
          ),
          // 2. Outcome::CreatedIds (Mode C)
          @ontology.InteractionDecl::new(
            "create_ids_c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "val",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_bc",
                b_item_full,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="out_item"),
          ),
          // 3. Outcome::UpdatedVersion on IVM parent (Mode C)
          @ontology.InteractionDecl::new(
            "create_parent_ver_c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "val",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_bv",
                b_item_full,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="out_parent"),
          ),
          // 4. Outcome::UpdatedVersion on updated item (Mode C vs Mode D)
          @ontology.InteractionDecl::new(
            "upd_ver_c",
            params=[
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "delta",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_uc",
                t_inc_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="out_item"),
          ),
          // Mode D: two ordered colliding actions on `out_item` (forces fold path!)
          @ontology.InteractionDecl::new(
            "upd_ver_d",
            params=[
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "delta",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_ud1",
                t_inc_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_ud2",
                t_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="out_item"),
          ),
          // 5. Outcome::Projected with policy filtering (Mode C vs Mode D)
          @ontology.InteractionDecl::new(
            "upd_proj_c",
            params=[
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "delta",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_pc",
                t_inc_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="out_item",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(i_val),
                @ontology.project_field(i_st),
              ]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "upd_proj_d",
            params=[
              {
                name: "pid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "delta",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_pd1",
                t_inc_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "a_pd2",
                t_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="out_item",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(i_val),
                @ontology.project_field(i_st),
              ]),
            ),
          ),
        ],
      ),
    ])
    let _ = p_owner

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "out_parent", [
      [
        ("id", @driver.SqlValue::Text("p1")),
        ("owner_id", @driver.SqlValue::Text("alice")),
      ],
      [
        ("id", @driver.SqlValue::Text("p2")),
        ("owner_id", @driver.SqlValue::Text("alice")),
      ],
    ])

    // Outcome::Unit
    let r_u = eng.dispatch(
      "create_unit_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i1")),
          ("pid", @driver.SqlValue::Text("p1")),
          ("owner", @driver.SqlValue::Text("alice")),
          ("val", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    assert_eq(r_u.outcome, @engine.DispatchOutcome::Unit)

    // Outcome::CreatedIds
    let r_c = eng.dispatch(
      "create_ids_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i2")),
          ("pid", @driver.SqlValue::Text("p1")),
          ("owner", @driver.SqlValue::Text("bob")),
          ("val", @driver.SqlValue::Int(20L)),
        ]),
      ),
    )
    assert_eq(
      r_c.outcome,
      @engine.DispatchOutcome::CreatedIds(
        entity="out_item",
        ids=ReadOnlyArray::from_array(["i2"]),
      ),
    )

    // Outcome::UpdatedVersion on IVM parent (p1 bumped by i1 -> ver 2, i2 -> ver 3, i3 -> ver 4)
    let r_pv = eng.dispatch(
      "create_parent_ver_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i3")),
          ("pid", @driver.SqlValue::Text("p2")),
          ("owner", @driver.SqlValue::Text("alice")),
          ("val", @driver.SqlValue::Int(30L)),
        ]),
      ),
    )
    assert_eq(
      r_pv.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="out_parent", version=2L),
    )

    // Mode C Outcome::Projected filtered by caller_id="alice" -> sees ONLY i1 (bob's i2 hidden!)
    let r_pc = eng.dispatch(
      "upd_proj_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p1")),
          ("delta", @driver.SqlValue::Int(5L)),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_pc.outcome {
      @engine.DispatchOutcome::Projected(entity="out_item", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(s23_row_text(rows[0], "id"), Some("i1"))
        assert_eq(s23_row_val(rows[0], "val"), @driver.SqlValue::Int(15L))
        assert_eq(s23_row_text(rows[0], "state"), Some("open"))
      }
      _ => fail("expected Projected outcome in Mode C")
    }

    // Mode D Outcome::Projected filtered by caller_id="alice" -> sees ONLY i1 (val=20, state=done), bob's i2 hidden!
    let r_pd = eng.dispatch(
      "upd_proj_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p1")),
          ("delta", @driver.SqlValue::Int(5L)),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_pd.outcome {
      @engine.DispatchOutcome::Projected(entity="out_item", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(s23_row_text(rows[0], "id"), Some("i1"))
        assert_eq(s23_row_val(rows[0], "val"), @driver.SqlValue::Int(20L))
        assert_eq(s23_row_text(rows[0], "state"), Some("done"))
      }
      _ => fail("expected Projected outcome in Mode D")
    }

    // Mode C vs Mode D UpdatedVersion parity + SKIP (0 rows touched -> version 0L)
    let r_vc = eng.dispatch(
      "upd_ver_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p2")),
          ("delta", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    assert_eq(
      r_vc.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="out_item", version=2L),
    )
    let r_vd = eng.dispatch(
      "upd_ver_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p2")),
          ("delta", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    assert_eq(
      r_vd.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="out_item", version=3L),
    )
    // SKIP: p2's item is now "done", so from_states=["open"] matches 0 rows -> version 0L in both Mode C & Mode D
    let r_skip_c = eng.dispatch(
      "upd_ver_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p2")),
          ("delta", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    let r_skip_d = eng.dispatch(
      "upd_ver_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p2")),
          ("delta", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    assert_eq(
      r_skip_c.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="out_item", version=0L),
    )
    assert_eq(r_skip_c.outcome, r_skip_d.outcome)
  })
}

///|
async test "m02_s23_07: all 5 read SqlPlanOp tags O(1) constancy across N in {1, 20, 1000} (tx_attempts=0, sql_count=1, constant bound_param_count & normalized_sql_templates)" {
  @driver.with_isolated_pg_db("m02_s23_07_read_o1", async fn(pg) {
    let (auth_v, _, (v_grp, v_score, _v_emb)) = @ontology.define_entity(
      S23VecPub::Witness,
      "s23_o1_tbl",
      fn(m) {
        let grp = m.fact_string("grp")
        let score = m.registered_int("score", nullable=true)
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (grp, score, emb)
      },
    )
    let q_sel = @ontology.QuerySpec::new(
      name="q_sel",
      entity="s23_o1_tbl",
      params=[
        {
          name: "g",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="s23_o1_tbl", col="grp"),
            @ontology.Expr::Param("g"),
          ),
        ),
      ),
      projections=[
        @ontology.project_field(v_grp),
        @ontology.project_field(v_score),
      ],
      order_by=[("score", @ontology.SortDir::DescNullsLast)],
      limit=Some(5),
    )
    let q_grp = @ontology.QuerySpec::new(
      name="q_grp",
      entity="s23_o1_tbl",
      group_by=["grp"],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt",
          op=@ontology.QueryAggOp::CountAll,
        ),
        @ontology.QueryAggCol::new(
          output_name="avg_s",
          op=@ontology.QueryAggOp::Avg(
            col="score",
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=2,
          ),
        ),
      ],
    )
    let q_near_exact = @ontology.QuerySpec::new(
      name="q_near_exact",
      entity="s23_o1_tbl",
      params=[
        {
          name: "g",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="s23_o1_tbl", col="grp"),
            @ontology.Expr::Param("g"),
          ),
        ),
      ),
      projections=[@ontology.project_field(v_grp)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
          ann_k=10,
          force_exact=true,
        ),
      ),
    )
    let q_near_hnsw = @ontology.QuerySpec::new(
      name="q_near_hnsw",
      entity="s23_o1_tbl",
      projections=[@ontology.project_field(v_grp)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::L2,
          limit=5,
          ann_k=10,
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_s23_07", entities=[auth_v.build_spec()], queries=[
        q_sel, q_grp, q_near_exact, q_near_hnsw,
      ]),
    ])
    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)

    let scales : Array[Int32] = [1, 20, 1000]
    let snaps_by_op : Map[
      @sql_compiler.PlanOpTag,
      Array[@driver.SqlCountSnapshot],
    ] = Map([])
    let fixed_cur : @engine.KeysetCursor = {
      values: ReadOnlyArray::from_array([("score", @driver.SqlValue::Int(500L))]),
      anchor_id: "r_00000",
      anchor_only: false,
    }
    let qv = "[1,0,0,0,0,0,0,0]"

    for n in scales {
      s23_exec(pg, "TRUNCATE TABLE \"s23_o1_tbl\"", [])
      let ids : Array[String] = []
      let grps : Array[String] = []
      let scores : Array[Int64?] = []
      let vs : Array[String] = []
      for i = 0; i < n; i = i + 1 {
        ids.push("r_" + s23_pad5(i))
        grps.push("g" + (i % 4).to_string())
        scores.push(Some((i * 13 % 1000).to_int64()))
        vs.push(qv)
      }
      s23_exec(
        pg,
        "INSERT INTO \"s23_o1_tbl\" (\"id\", \"grp\", \"score\", \"emb\") SELECT u.id, u.g, u.sc, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::bigint[], $4::text[]) AS u(id, g, sc, v)",
        [
          @driver.SqlValue::Text(s23_encode_pg_text_arr(ids)),
          @driver.SqlValue::Text(s23_encode_pg_text_arr(grps)),
          @driver.SqlValue::Text(s23_encode_pg_int_arr(scores)),
          @driver.SqlValue::Text(s23_encode_pg_text_arr(vs)),
        ],
      )

      fn record(
        tag : @sql_compiler.PlanOpTag,
        snap : @driver.SqlCountSnapshot,
      ) -> Unit {
        match snaps_by_op.get(tag) {
          Some(arr) => arr.push(snap)
          None => snaps_by_op[tag] = [snap]
        }
      }

      // 1. ReadQuerySelect
      cnt.reset()
      let r1 = eng.query(
        "q_sel",
        input=@engine.QueryInput::new(
          params=Map([("g", @driver.SqlValue::Text("g0"))]),
        ),
      )
      assert_eq(r1.op_tag, @sql_compiler.PlanOpTag::ReadQuerySelectTag)
      record(r1.op_tag, cnt.snapshot())

      // 2. ReadQuerySeekCursor
      cnt.reset()
      let r2 = eng.query(
        "q_sel",
        input=@engine.QueryInput::new(
          params=Map([("g", @driver.SqlValue::Text("g0"))]),
          cursor=Some(fixed_cur),
        ),
      )
      assert_eq(r2.op_tag, @sql_compiler.PlanOpTag::ReadQuerySeekCursorTag)
      record(r2.op_tag, cnt.snapshot())

      // 3. ReadQueryGroupBy
      cnt.reset()
      let r3 = eng.query("q_grp")
      assert_eq(r3.op_tag, @sql_compiler.PlanOpTag::ReadQueryGroupByTag)
      record(r3.op_tag, cnt.snapshot())

      // 4. ReadQueryNearestExact
      cnt.reset()
      let r4 = eng.query(
        "q_near_exact",
        input=@engine.QueryInput::new(
          params=Map([
            ("g", @driver.SqlValue::Text("g0")),
            ("query_vec", @driver.SqlValue::Text(qv)),
          ]),
        ),
      )
      assert_eq(r4.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
      record(r4.op_tag, cnt.snapshot())

      // 5. ReadQueryNearestHnsw
      cnt.reset()
      let r5 = eng.query(
        "q_near_hnsw",
        input=@engine.QueryInput::new(
          params=Map([("query_vec", @driver.SqlValue::Text(qv))]),
        ),
      )
      assert_eq(r5.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
      record(r5.op_tag, cnt.snapshot())
    }

    assert_eq(snaps_by_op.length(), 5)
    for _, snaps in snaps_by_op {
      assert_eq(snaps.length(), 3)
      let s1 = snaps[0]
      let s20 = snaps[1]
      let s1000 = snaps[2]
      assert_eq(s1.tx_attempts, 0)
      assert_eq(s1.committed_tx, 0)
      assert_eq(s1.sql_count, 1)
      assert_eq(s20.tx_attempts, 0)
      assert_eq(s20.sql_count, 1)
      assert_eq(s1000.tx_attempts, 0)
      assert_eq(s1000.sql_count, 1)
      assert_eq(s1.total_bound_params, s20.total_bound_params)
      assert_eq(s20.total_bound_params, s1000.total_bound_params)
      assert_eq(s1.max_bound_params_per_stmt, s20.max_bound_params_per_stmt)
      assert_eq(s20.max_bound_params_per_stmt, s1000.max_bound_params_per_stmt)
      assert_eq(s1.normalized_sql_templates, s20.normalized_sql_templates)
      assert_eq(s20.normalized_sql_templates, s1000.normalized_sql_templates)
    }
  })
}
