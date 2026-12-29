///|
/// Compiles the `O3` locked lookup in `"_Idempotency_"` executed STRICTLY AFTER caller policy
/// verification and BEFORE any private business-state inspection (`D-09.2` O3).
/// Bound params: `$1` = `interaction_name`, `$2` = `idempotency_key`, `$3` = `caller_id`.
pub fn compile_idempotency_lookup_op() -> SqlPlanOp {
  SqlPlanOp::IdempotencyLookup(
    sql="SELECT \"payload_sha256\", \"outcome_json\" FROM \"_Idempotency_\" WHERE \"interaction_name\" = $1::text AND \"idempotency_key\" = $2::text AND \"caller_id\" = $3::text FOR UPDATE",
  )
}

///|
/// Compiles the `O3` atomic in-transaction idempotency record insert into `"_Idempotency_"`.
/// Bound params: `$1` = `interaction_name`, `$2` = `idempotency_key`, `$3` = `caller_id`,
/// `$4` = `payload_sha256`, `$5` = `subject_id`, `$6` = `outcome_json`, `$7` = `created_at_ms`,
/// `$8` = `subject_refs` (`text[]`, canonical `"<subject_entity>:<subject_id>"` tags).
pub fn compile_idempotency_record_op() -> SqlPlanOp {
  SqlPlanOp::IdempotencyRecord(
    sql="INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\", \"subject_refs\") VALUES ($1::text, $2::text, $3::text, $4::text, $5::text, $6::text, $7::bigint, $8::text[]) ON CONFLICT (\"interaction_name\", \"idempotency_key\", \"caller_id\") DO NOTHING",
  )
}

///|
/// Compiles the subject tombstone lock statement that acquires an exclusive row lock on the
/// subject row and sets `"_erased" = TRUE` in a single atomic statement (`D-09.3`).
/// Bound params: `$1` = `subject_id`.
pub fn compile_subject_tombstone_lock_op(entity : String) -> SqlPlanOp {
  let tbl = quote_pg_ident(entity)
  SqlPlanOp::SubjectTombstoneLock(
    entity~,
    sql="UPDATE \{tbl} SET \"_erased\" = TRUE, \"_version\" = \"_version\" + 1 WHERE \"id\" = $1::text RETURNING \"id\", \"_erased\", \"_version\"",
  )
}

///|
/// Compiles the ordered `FOR SHARE` subject-erasure guard check used during write dispatch
/// to deterministically serialize concurrent/late writes against `Engine::erase_subject` (`D-09.3`).
/// Bound params: `$1` = `subject_ids` (`text[]`).
pub fn compile_subject_erased_guard_check_op(entity : String) -> SqlPlanOp {
  let tbl = quote_pg_ident(entity)
  SqlPlanOp::SubjectErasedGuardCheck(
    entity~,
    sql="SELECT s.\"id\", s.\"_erased\" FROM \{tbl} AS s WHERE s.\"id\" = ANY($1::text[]) ORDER BY s.\"id\" COLLATE \"C\" ASC FOR SHARE",
  )
}

///|
/// Collects all columns of `spec` participating in `UniqueCols`, `SymmetricUnique`,
/// `KeyedProjection` natural keys (`_kp_nat_key`), or `NeqCols` / `col_a <> col_b` checks
/// so `NOT NULL` `Personal` anonymization generates per-`(t."id", col_name)` unique values (`C-07`),
/// AND runs deterministic BFS 2-coloring scoped to `target_personal_cols` (`R2-C-05`, `L-02`) to
/// generate conflict-free SQL expressions for non-null `Personal Bool` columns under `NeqCols`.
fn collect_erasure_unique_and_bool_coloring(
  spec : @ontology.EntitySpec,
  target_personal_cols : ReadOnlyArray[String],
) -> (Map[String, Bool], Map[String, String]) {
  let needs_unique : Map[String, Bool] = Map([])
  let neq_edges : Array[(String, String)] = []
  for uq in spec.uniques() {
    match uq {
      @ontology.UniqueConstraint::UniqueCols(cols~, ..) =>
        for c in cols {
          needs_unique[c] = true
        }
      @ontology.UniqueConstraint::SymmetricUnique(col_a~, col_b~, ..) => {
        needs_unique[col_a] = true
        needs_unique[col_b] = true
      }
      @ontology.UniqueConstraint::PartialUnique(cols~, ..) =>
        for c in cols {
          needs_unique[c] = true
        }
    }
  }
  for d in spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(key_cols~, ..) =>
        for kc in key_cols {
          if kc != "id" {
            needs_unique[kc] = true
          }
        }
      _ => ()
    }
  }
  fn scan_neq_expr(expr : @ontology.Expr) -> Unit {
    match expr {
      @ontology.Expr::Binary(@ontology.BinaryOp::Neq, lhs, rhs) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => {
            needs_unique[ca] = true
            needs_unique[cb] = true
            neq_edges.push((ca, cb))
          }
          _ => {
            scan_neq_expr(lhs)
            scan_neq_expr(rhs)
          }
        }
      @ontology.Expr::Unary(
        @ontology.UnaryOp::Not,
        @ontology.Expr::Binary(@ontology.BinaryOp::Eq, lhs, rhs),
      ) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => {
            needs_unique[ca] = true
            needs_unique[cb] = true
            neq_edges.push((ca, cb))
          }
          _ => {
            scan_neq_expr(lhs)
            scan_neq_expr(rhs)
          }
        }
      @ontology.Expr::Binary(_, lhs, rhs) => {
        scan_neq_expr(lhs)
        scan_neq_expr(rhs)
      }
      @ontology.Expr::Unary(_, inner) => scan_neq_expr(inner)
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        scan_neq_expr(cond)
        scan_neq_expr(then_expr)
        scan_neq_expr(else_expr)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        scan_neq_expr(col_expr)
        scan_neq_expr(fallback)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        scan_neq_expr(lhs)
        scan_neq_expr(rhs)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          scan_neq_expr(kv.1)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) => scan_neq_expr(expr)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        scan_neq_expr(expr)
        scan_neq_expr(prefix)
      }
      _ => ()
    }
  }
  for chk in spec.checks() {
    match chk {
      @ontology.CheckConstraint::NeqCols(col_a~, col_b~, ..) => {
        needs_unique[col_a] = true
        needs_unique[col_b] = true
        neq_edges.push((col_a, col_b))
      }
      @ontology.CheckConstraint::Predicate(expr~, ..) => scan_neq_expr(expr)
    }
  }

  // Deterministic BFS 2-coloring scoped strictly to `target_personal_cols` (`R2-C-05`, `L-02`)
  let bool_anon_sql : Map[String, String] = Map([])
  let col_by_name : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_by_name[c.name] = c
  }
  let erased_nonnull_bools : Array[String] = []
  let erased_nonnull_set : Map[String, Bool] = Map([])
  let erased_nullable_set : Map[String, Bool] = Map([])
  for cname in target_personal_cols {
    match col_by_name.get(cname) {
      Some(cdecl) =>
        if cdecl.nullable {
          erased_nullable_set[cname] = true
        } else if cdecl.value_type == @ontology.ColumnValueType::Bool {
          erased_nonnull_bools.push(cname)
          erased_nonnull_set[cname] = true
        }
      None => ()
    }
  }
  if erased_nonnull_bools.length() > 0 && neq_edges.length() > 0 {
    erased_nonnull_bools.sort_by(String::lexical_compare)
    let adj : Map[String, Array[String]] = Map([])
    let ext_adj : Map[String, Array[String]] = Map([])
    for b in erased_nonnull_bools {
      adj[b] = []
      ext_adj[b] = []
    }
    let is_bool_col = fn(name : String) -> Bool {
      match col_by_name.get(name) {
        Some(cdecl) => cdecl.value_type == @ontology.ColumnValueType::Bool
        None => false
      }
    }
    for edge in neq_edges {
      let (ca, cb) = edge
      if !is_bool_col(ca) || !is_bool_col(cb) {
        continue
      }
      let a_in = erased_nonnull_set.contains(ca)
      let b_in = erased_nonnull_set.contains(cb)
      if a_in && b_in && ca != cb {
        if !adj[ca].contains(cb) {
          adj[ca].push(cb)
        }
        if !adj[cb].contains(ca) {
          adj[cb].push(ca)
        }
      } else if a_in && !erased_nullable_set.contains(cb) {
        if !ext_adj[ca].contains(cb) {
          ext_adj[ca].push(cb)
        }
      } else if b_in && !erased_nullable_set.contains(ca) {
        if !ext_adj[cb].contains(ca) {
          ext_adj[cb].push(ca)
        }
      }
    }
    for b in erased_nonnull_bools {
      adj[b].sort_by(String::lexical_compare)
      ext_adj[b].sort_by(String::lexical_compare)
    }
    let color : Map[String, Int32] = Map([])
    for root in erased_nonnull_bools {
      if color.contains(root) {
        continue
      }
      color[root] = 0
      let queue : Array[String] = [root]
      let mut head : Int32 = 0
      let comp_nodes : Array[String] = []
      while head < queue.length() {
        let u = queue[head]
        head = head + 1
        comp_nodes.push(u)
        let cu = color[u]
        for w in adj[u] {
          if !color.contains(w) {
            color[w] = 1 - cu
            queue.push(w)
          }
        }
      }
      let mut ext_anchor : (String, Int32)? = None
      for u in comp_nodes {
        let cu = color[u]
        if ext_adj[u].length() > 0 && ext_anchor is None {
          ext_anchor = Some((ext_adj[u][0], cu))
        }
      }
      match ext_anchor {
        None =>
          for u in comp_nodes {
            bool_anon_sql[u] = if color[u] == 0 { "FALSE" } else { "TRUE" }
          }
        Some((ext_col, adj_color)) => {
          let qext = quote_pg_ident(ext_col)
          for u in comp_nodes {
            bool_anon_sql[u] = if color[u] == adj_color {
              "COALESCE(NOT t.\{qext}, FALSE)"
            } else {
              "COALESCE(t.\{qext}, TRUE)"
            }
          }
        }
      }
    }
  }
  (needs_unique, bool_anon_sql)
}

///|
/// Produces a type-safe anonymized SQL expression for a `Personal` column across all 8
/// `ColumnValueType` variants (`C-07`, `D-05.2`, `R2-C-05`):
/// - `nullable == true` -> `NULL` (PG `UNIQUE` permits multiple `NULL`s);
/// - `nullable == false` + `needs_unique` -> deterministic per-`(t."id", col_name)` non-PII
///   unique value satisfying `UniqueCols`, `SymmetricUnique`, `_kp_nat_key`, and `NeqCols`;
/// - `nullable == false` + non-unique `Vector(dims)` -> zero-vector `'[0,...,0]'::vector`
///   (eliminating first-erasure `23502` NOT NULL violations).
fn anonymized_value_sql(
  col : @ontology.ColumnDecl,
  needs_unique : Bool,
  bool_override_sql : String?,
) -> String {
  if col.nullable {
    return "NULL"
  }
  let col_suffix = quote_pg_literal(":\{col.name}")
  let key_expr = "t.\"id\"::text || \{col_suffix}"
  match col.value_type {
    @ontology.ColumnValueType::Text =>
      if needs_unique {
        "('[ERASED:' || md5(\{key_expr}) || ']')::text"
      } else {
        "'[ERASED]'::text"
      }
    @ontology.ColumnValueType::Int64 | @ontology.ColumnValueType::TimestampMs =>
      if needs_unique {
        "(1::bigint + (('x' || substr(md5(\{key_expr}), 1, 15))::bit(60)::bigint))"
      } else {
        "0::bigint"
      }
    @ontology.ColumnValueType::Bool => bool_override_sql.unwrap_or("FALSE")
    @ontology.ColumnValueType::Decimal(precision~, scale~) =>
      if needs_unique {
        let eff_p = if precision > 15 {
          15
        } else if precision < 1 {
          1
        } else {
          precision
        }
        let mod_buf = StringBuilder()
        for _i = 0; _i < eff_p; _i = _i + 1 {
          mod_buf.write_char('9')
        }
        let mod_str = mod_buf.to_string()
        let raw_k = "(1::bigint + ((('x' || substr(md5(\{key_expr}), 1, 15))::bit(60)::bigint) % \{mod_str}::bigint))"
        if scale <= 0 {
          "(\{raw_k})::NUMERIC(\{precision}, \{scale})"
        } else {
          let div_buf = StringBuilder()
          div_buf.write_char('1')
          for _i = 0; _i < scale; _i = _i + 1 {
            div_buf.write_char('0')
          }
          let div_str = div_buf.to_string()
          "(\{raw_k}::numeric / \{div_str}::numeric)::NUMERIC(\{precision}, \{scale})"
        }
      } else {
        "0::NUMERIC(\{precision}, \{scale})"
      }
    @ontology.ColumnValueType::Bytes =>
      if needs_unique {
        "decode(md5(\{key_expr}), 'hex')"
      } else {
        "''::bytea"
      }
    @ontology.ColumnValueType::Json =>
      if needs_unique {
        "jsonb_build_object('_erased', md5(\{key_expr}))"
      } else {
        "'{}'::jsonb"
      }
    @ontology.ColumnValueType::Vector(dims~) => {
      let d = if dims < 1 { 1 } else { dims }
      if needs_unique {
        if d == 1 {
          "('[' || (('x' || substr(md5(\{key_expr}), 1, 6))::bit(24)::int)::text || ']')::vector"
        } else {
          let zbuf = StringBuilder()
          for _i = 2; _i < d; _i = _i + 1 {
            zbuf.write_string(",0")
          }
          let zeros = zbuf.to_string()
          "('[' || (('x' || substr(md5(\{key_expr}), 1, 6))::bit(24)::int)::text || ',' || (('x' || substr(md5(\{key_expr}), 7, 6))::bit(24)::int)::text || '\{zeros}]')::vector"
        }
      } else {
        let zbuf = StringBuilder()
        zbuf.write_char('[')
        for i = 0; i < d; i = i + 1 {
          if i > 0 {
            zbuf.write_char(',')
          }
          zbuf.write_char('0')
        }
        zbuf.write_char(']')
        "'\{zbuf.to_string()}'::vector"
      }
    }
    @ontology.ColumnValueType::TextArray => "'{}'::text[]"
    @ontology.ColumnValueType::IntArray => "'{}'::bigint[]"
  }
}

///|
/// Builds an indexed predicate matching rows of `alias` belonging to subject `$1::text`
/// via `path_hops` (`O(1)` SQL, 1 parameter `$1`, `0 Seq Scan` across all hop counts,
/// supporting both `parent_ref_col == "id"` and non-PK unique `parent_ref_col != "id"`).
fn build_subject_match_where_sql(
  alias_name : String,
  path_hops : ReadOnlyArray[@plan.SubjectPathHop],
) -> String {
  if path_hops.length() == 0 {
    return "\{alias_name}.\"id\" = $1::text"
  }
  fn last_hop_match(cur_alias : String, h : @plan.SubjectPathHop) -> String {
    let fk = quote_pg_ident(h.fk_col)
    if h.parent_ref_col == "id" {
      "\{cur_alias}.\{fk} = $1::text"
    } else {
      let stbl = quote_pg_ident(h.to_entity)
      let pref = quote_pg_ident(h.parent_ref_col)
      "\{cur_alias}.\{fk} = (SELECT _hs.\{pref} FROM \{stbl} AS _hs WHERE _hs.\"id\" = $1::text)"
    }
  }
  if path_hops.length() == 1 {
    return last_hop_match(alias_name, path_hops[0])
  }
  // Multi-hop indexed chain: `alias."fk0" IN (SELECT _h1."pref0" FROM "to0" AS _h1 WHERE ...)`
  fn build_chain(idx : Int32, cur_alias : String) -> String {
    let h = path_hops[idx]
    if idx == path_hops.length() - 1 {
      last_hop_match(cur_alias, h)
    } else {
      let fk = quote_pg_ident(h.fk_col)
      let next_alias = "_eh\{idx + 1}"
      let next_tbl = quote_pg_ident(h.to_entity)
      let pref = quote_pg_ident(h.parent_ref_col)
      let inner = build_chain(idx + 1, next_alias)
      "\{cur_alias}.\{fk} IN (SELECT \{next_alias}.\{pref} FROM \{next_tbl} AS \{next_alias} WHERE \{inner})"
    }
  }
  build_chain(0, alias_name)
}

///|
/// Compiles a single set-level `UPDATE` anonymizing all `Personal` columns of one business
/// table owned by `subject_entity` (`O(1)` SQL, 1 parameter `$1::text`, `0 Seq Scan`, `D-09.3`,
/// `C-06`, `C-07`, `N-02`, `N-03`):
/// - Acquires row locks in deterministic `"id" COLLATE "C" ASC` order via a materialized
///   `FOR UPDATE OF _e` CTE;
/// - Resets hidden wide-accumulator columns (`_acc_sum_*`, `_acc_cnt_*`, `_acc_true_*`,
///   `_acc_false_*`) for any derived `Personal` columns while NEVER zeroing `_kp_multiplicity` (`N-02`).
pub fn compile_subject_erase_business_table_op(
  spec : @ontology.EntitySpec,
  target : @plan.SubjectErasureTarget,
) -> SqlPlanOp {
  let col_map : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_map[c.name] = c
  }
  let derived_by_col : Map[String, @ontology.DerivedDef] = Map([])
  for d in spec.derived() {
    derived_by_col[d.col()] = d.def()
  }
  let (needs_unique, bool_anon_sql) = collect_erasure_unique_and_bool_coloring(
    spec,
    target.personal_cols,
  )
  let tbl = quote_pg_ident(spec.name())
  let where_sql = build_subject_match_where_sql("_e", target.path_hops)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_erase_ids\" AS MATERIALIZED (SELECT _e.\"id\" FROM \{tbl} AS _e WHERE \{where_sql} ORDER BY _e.\"id\" COLLATE \"C\" ASC FOR UPDATE OF _e) UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
  )
  for cname in target.personal_cols {
    match col_map.get(cname) {
      Some(cdecl) => {
        let q = quote_pg_ident(cname)
        let anon = anonymized_value_sql(
          cdecl,
          needs_unique.contains(cname),
          bool_anon_sql.get(cname),
        )
        buf.write_string(", \{q} = \{anon}")
        // C-06 + N-02: Reset hidden accumulator columns backing derived `Personal` columns
        // in the same `O(1)` UPDATE (NEVER zero `_kp_multiplicity`).
        match derived_by_col.get(cname) {
          Some(@ontology.DerivedDef::GroupAggregate(agg~, ..)) =>
            match agg {
              @ontology.AggOp::Average(..) => {
                buf.write_string(
                  ", \{quote_pg_ident(acc_sum_col_name(cname))} = 0",
                )
                buf.write_string(
                  ", \{quote_pg_ident(acc_cnt_col_name(cname))} = 0",
                )
              }
              @ontology.AggOp::Sum(_) =>
                match cdecl.value_type {
                  @ontology.ColumnValueType::Decimal(..) =>
                    buf.write_string(
                      ", \{quote_pg_ident(acc_sum_col_name(cname))} = 0",
                    )
                  _ => ()
                }
              @ontology.AggOp::WeightedSum(..) =>
                buf.write_string(
                  ", \{quote_pg_ident(acc_sum_col_name(cname))} = 0",
                )
              @ontology.AggOp::Any(_) =>
                buf.write_string(
                  ", \{quote_pg_ident(acc_true_col_name(cname))} = 0",
                )
              @ontology.AggOp::Every(_) =>
                buf.write_string(
                  ", \{quote_pg_ident(acc_false_col_name(cname))} = 0",
                )
              @ontology.AggOp::Count => ()
            }
          Some(@ontology.DerivedDef::KeyedProjection(reducer~, ..)) =>
            match reducer {
              Some(@ontology.ProjectionReducer::Sum(_)) =>
                match cdecl.value_type {
                  @ontology.ColumnValueType::Decimal(..) =>
                    buf.write_string(
                      ", \{quote_pg_ident(acc_sum_col_name(cname))} = 0",
                    )
                  _ => ()
                }
              _ => ()
            }
          _ => ()
        }
      }
      None => ()
    }
  }
  buf.write_string(" FROM \"_erase_ids\" AS _k WHERE t.\"id\" = _k.\"id\"")
  // F-04 (`D-07.2`): Atomically capture pre-erasure blob reference strings via PG 18 `RETURNING OLD`
  // on the exact same `SubjectEraseTable` UPDATE (0 extra SQL, 0 new SqlPlanOp variants).
  if target.blob_ref_cols.length() > 0 {
    buf.write_string(" RETURNING ")
    for i = 0; i < target.blob_ref_cols.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      let qb = quote_pg_ident(target.blob_ref_cols[i])
      buf.write_string("OLD.\{qb}::text")
    }
  }
  SqlPlanOp::SubjectEraseTable(entity=spec.name(), sql=buf.to_string())
}

///|
/// Helper: appends hidden accumulator column resets (`_acc_sum_*`, `_acc_cnt_*`, `_acc_true_*`,
/// `_acc_false_*`) for a derived `Personal` column on a merged multi-path `SubjectEraseTable`
/// UPDATE, gated on `_k._m<t_idx>` so unmatched paths are never touched (and NEVER zeros `_kp_multiplicity`).
fn append_conditional_derived_acc_resets(
  buf : StringBuilder,
  derived_by_col : Map[String, @ontology.DerivedDef],
  cname : String,
  cdecl : @ontology.ColumnDecl,
  t_idx : Int32,
) -> Unit {
  fn write_reset(acc_col : String) -> Unit {
    let qa = quote_pg_ident(acc_col)
    buf.write_string(
      ", \{qa} = CASE WHEN _k._m\{t_idx} THEN 0 ELSE t.\{qa} END",
    )
  }
  match derived_by_col.get(cname) {
    Some(@ontology.DerivedDef::GroupAggregate(agg~, ..)) =>
      match agg {
        @ontology.AggOp::Average(..) => {
          write_reset(acc_sum_col_name(cname))
          write_reset(acc_cnt_col_name(cname))
        }
        @ontology.AggOp::Sum(_) =>
          match cdecl.value_type {
            @ontology.ColumnValueType::Decimal(..) =>
              write_reset(acc_sum_col_name(cname))
            _ => ()
          }
        @ontology.AggOp::WeightedSum(..) => write_reset(acc_sum_col_name(cname))
        @ontology.AggOp::Any(_) => write_reset(acc_true_col_name(cname))
        @ontology.AggOp::Every(_) => write_reset(acc_false_col_name(cname))
        @ontology.AggOp::Count => ()
      }
    Some(@ontology.DerivedDef::KeyedProjection(reducer~, ..)) =>
      match reducer {
        Some(@ontology.ProjectionReducer::Sum(_)) =>
          match cdecl.value_type {
            @ontology.ColumnValueType::Decimal(..) =>
              write_reset(acc_sum_col_name(cname))
            _ => ()
          }
        _ => ()
      }
    _ => ()
  }
}

///|
/// Computes per-column connected-component touching path indices on the joint non-null
/// `Personal Bool` `NeqCols` graph for `targets` (`R3-C-05`).
fn compute_multi_path_bool_component_paths(
  spec : @ontology.EntitySpec,
  targets : ReadOnlyArray[@plan.SubjectErasureTarget],
) -> Map[String, Array[Int32]] {
  let col_by_name : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_by_name[c.name] = c
  }
  let owner_idx : Map[String, Int32] = Map([])
  let erased_nonnull_bools : Array[String] = []
  let erased_nonnull_set : Map[String, Bool] = Map([])
  for ti = 0; ti < targets.length(); ti = ti + 1 {
    for cname in targets[ti].personal_cols {
      owner_idx[cname] = ti
      match col_by_name.get(cname) {
        Some(cdecl) =>
          if !cdecl.nullable &&
            cdecl.value_type == @ontology.ColumnValueType::Bool &&
            !erased_nonnull_set.contains(cname) {
            erased_nonnull_set[cname] = true
            erased_nonnull_bools.push(cname)
          }
        None => ()
      }
    }
  }
  if erased_nonnull_bools.length() == 0 {
    return Map([])
  }
  erased_nonnull_bools.sort_by(String::lexical_compare)
  let adj : Map[String, Array[String]] = Map([])
  for b in erased_nonnull_bools {
    adj[b] = []
  }
  fn add_neq_edge(ca : String, cb : String) -> Unit {
    if ca != cb &&
      erased_nonnull_set.contains(ca) &&
      erased_nonnull_set.contains(cb) {
      if !adj[ca].contains(cb) {
        adj[ca].push(cb)
      }
      if !adj[cb].contains(ca) {
        adj[cb].push(ca)
      }
    }
  }
  fn scan_expr(expr : @ontology.Expr) -> Unit {
    match expr {
      @ontology.Expr::Binary(@ontology.BinaryOp::Neq, lhs, rhs) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => add_neq_edge(ca, cb)
          _ => {
            scan_expr(lhs)
            scan_expr(rhs)
          }
        }
      @ontology.Expr::Unary(
        @ontology.UnaryOp::Not,
        @ontology.Expr::Binary(@ontology.BinaryOp::Eq, lhs, rhs),
      ) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => add_neq_edge(ca, cb)
          _ => {
            scan_expr(lhs)
            scan_expr(rhs)
          }
        }
      @ontology.Expr::Binary(_, lhs, rhs) => {
        scan_expr(lhs)
        scan_expr(rhs)
      }
      @ontology.Expr::Unary(_, inner) => scan_expr(inner)
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        scan_expr(cond)
        scan_expr(then_expr)
        scan_expr(else_expr)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        scan_expr(col_expr)
        scan_expr(fallback)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        scan_expr(lhs)
        scan_expr(rhs)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          scan_expr(kv.1)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) => scan_expr(expr)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        scan_expr(expr)
        scan_expr(prefix)
      }
      _ => ()
    }
  }
  for chk in spec.checks() {
    match chk {
      @ontology.CheckConstraint::NeqCols(col_a~, col_b~, ..) =>
        add_neq_edge(col_a, col_b)
      @ontology.CheckConstraint::Predicate(expr~, ..) => scan_expr(expr)
    }
  }
  let visited : Map[String, Bool] = Map([])
  let out : Map[String, Array[Int32]] = Map([])
  for root in erased_nonnull_bools {
    if visited.contains(root) {
      continue
    }
    visited[root] = true
    let queue : Array[String] = [root]
    let mut head : Int32 = 0
    let comp_nodes : Array[String] = []
    let comp_paths : Array[Int32] = []
    let path_seen : Map[Int32, Bool] = Map([])
    while head < queue.length() {
      let u = queue[head]
      head = head + 1
      comp_nodes.push(u)
      match owner_idx.get(u) {
        Some(ti) =>
          if !path_seen.contains(ti) {
            path_seen[ti] = true
            comp_paths.push(ti)
          }
        None => ()
      }
      for w in adj[u] {
        if !visited.contains(w) {
          visited[w] = true
          queue.push(w)
        }
      }
    }
    comp_paths.sort_by(Int32::compare)
    for u in comp_nodes {
      out[u] = comp_paths
    }
  }
  out
}

///|
/// Compiles a merged single atomic `SubjectEraseTable` `UPDATE` for one business table
/// across ALL `SubjectErasureTarget` paths belonging to the same `(subject_entity, entity)`
/// (`R3-C-05`, `D-03.5`):
/// - Delegates directly to `compile_subject_erase_business_table_op` when `targets.length() == 1`;
/// - For `>= 2` paths (e.g., `buyer_id` and `seller_id` on a deal table):
///   1. Indexes every path via `UNION ALL` + `GROUP BY "id"` computing per-path match flags `_m0, _m1, ...`,
///      then locks matched rows in deterministic `ORDER BY _e."id" COLLATE "C" ASC FOR UPDATE OF _e`;
///   2. For multi-path `NeqCols` `Bool` components, assigns deterministic 2-coloring constants
///      (`FALSE`/`TRUE`) when all paths touching the component match on the same row (destroying
///      original self-trade bits with zero `23514`), and falls back to per-path anchor negation
///      when only one path matches (preserving the counterparty's column unchanged);
///   3. Conditionally erases all other `Personal` columns and derived accumulators strictly on `_k._m_i`;
///   4. Conditionally projects `RETURNING CASE WHEN _k._m_i THEN OLD.<blob>::text ELSE NULL::text END`
///      so counterparty blobs on unmatched paths are never returned for deletion.
pub fn compile_subject_erase_business_table_merged_op(
  spec : @ontology.EntitySpec,
  targets : ReadOnlyArray[@plan.SubjectErasureTarget],
) -> SqlPlanOp {
  if targets.length() == 1 {
    return compile_subject_erase_business_table_op(spec, targets[0])
  }
  let col_map : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_map[c.name] = c
  }
  let derived_by_col : Map[String, @ontology.DerivedDef] = Map([])
  for d in spec.derived() {
    derived_by_col[d.col()] = d.def()
  }

  let union_pcols : Array[String] = []
  let seen_up : Map[String, Bool] = Map([])
  for tgt in targets {
    for cname in tgt.personal_cols {
      if !seen_up.contains(cname) {
        seen_up[cname] = true
        union_pcols.push(cname)
      }
    }
  }
  let (needs_unique, joint_bool_anon) = collect_erasure_unique_and_bool_coloring(
    spec,
    ReadOnlyArray::from_array(union_pcols),
  )
  let single_bool_per_target : Array[Map[String, String]] = []
  for tgt in targets {
    let (_, sb) = collect_erasure_unique_and_bool_coloring(
      spec,
      tgt.personal_cols,
    )
    single_bool_per_target.push(sb)
  }
  let comp_paths_map = compute_multi_path_bool_component_paths(spec, targets)

  let tbl = quote_pg_ident(spec.name())
  let buf = StringBuilder()
  buf.write_string("WITH \"_erase_match\" AS MATERIALIZED (SELECT _r.\"id\"")
  for ti = 0; ti < targets.length(); ti = ti + 1 {
    buf.write_string(", BOOL_OR(_r._src = \{ti}) AS _m\{ti}")
  }
  buf.write_string(" FROM (")
  for ti = 0; ti < targets.length(); ti = ti + 1 {
    if ti > 0 {
      buf.write_string(" UNION ALL ")
    }
    let where_sql = build_subject_match_where_sql("_e", targets[ti].path_hops)
    buf.write_string(
      "SELECT _e.\"id\", \{ti} AS _src FROM \{tbl} AS _e WHERE \{where_sql}",
    )
  }
  buf.write_string(
    ") AS _r GROUP BY _r.\"id\"), \"_erase_ids\" AS MATERIALIZED (SELECT _e.\"id\"",
  )
  for ti = 0; ti < targets.length(); ti = ti + 1 {
    buf.write_string(", _m._m\{ti}")
  }
  buf.write_string(
    " FROM \"_erase_match\" AS _m JOIN \{tbl} AS _e ON _e.\"id\" = _m.\"id\" ORDER BY _e.\"id\" COLLATE \"C\" ASC FOR UPDATE OF _e) UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
  )

  for ti = 0; ti < targets.length(); ti = ti + 1 {
    let tgt = targets[ti]
    let sb = single_bool_per_target[ti]
    for cname in tgt.personal_cols {
      match col_map.get(cname) {
        Some(cdecl) => {
          let q = quote_pg_ident(cname)
          let multi_paths = match comp_paths_map.get(cname) {
            Some(ps) => if ps.length() >= 2 { Some(ps) } else { None }
            None => None
          }
          match multi_paths {
            Some(ps) => {
              let cond_buf = StringBuilder()
              for pi = 0; pi < ps.length(); pi = pi + 1 {
                if pi > 0 {
                  cond_buf.write_string(" AND ")
                }
                cond_buf.write_string("_k._m\{ps[pi]}")
              }
              let joint_sql = joint_bool_anon.get(cname).unwrap_or("FALSE")
              let single_sql = sb.get(cname).unwrap_or("FALSE")
              buf.write_string(
                ", \{q} = CASE WHEN (\{cond_buf.to_string()}) THEN \{joint_sql} WHEN _k._m\{ti} THEN \{single_sql} ELSE t.\{q} END",
              )
            }
            None => {
              let anon = anonymized_value_sql(
                cdecl,
                needs_unique.contains(cname),
                sb.get(cname),
              )
              buf.write_string(
                ", \{q} = CASE WHEN _k._m\{ti} THEN \{anon} ELSE t.\{q} END",
              )
            }
          }
          append_conditional_derived_acc_resets(
            buf, derived_by_col, cname, cdecl, ti,
          )
        }
        None => ()
      }
    }
  }

  buf.write_string(" FROM \"_erase_ids\" AS _k WHERE t.\"id\" = _k.\"id\"")

  let blob_entries : Array[(Int32, String)] = []
  for ti = 0; ti < targets.length(); ti = ti + 1 {
    for bcol in targets[ti].blob_ref_cols {
      blob_entries.push((ti, bcol))
    }
  }
  if blob_entries.length() > 0 {
    buf.write_string(" RETURNING ")
    for i = 0; i < blob_entries.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      let (ti, bcol) = blob_entries[i]
      let qb = quote_pg_ident(bcol)
      buf.write_string(
        "CASE WHEN _k._m\{ti} THEN OLD.\{qb}::text ELSE NULL::text END",
      )
    }
  }
  SqlPlanOp::SubjectEraseTable(entity=spec.name(), sql=buf.to_string())
}

///|
/// Collects ALL unique child/descendant entity ownership predicates (`(entity, where_sql_on_alias_e)`)
/// reachable from `erasure_plan.targets`, `erasure_plan.guarded_child_refs`, AND multi-hop
/// `erasure_plan.guarded_descendant_paths` (`DEF-C40-01`, `DEF-C45-01`).
/// Deduplicates by `(entity, where_sql)` (NOT by `entity` alone) so entities declaring multiple
/// distinct `subject_path`s (e.g., `buyer_id` and `seller_id`) keep every path intact.
fn collect_all_child_match_preds(
  erasure_plan : @plan.SubjectErasurePlan,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let seen : Map[(String, String), Bool] = Map([])
  for tgt in erasure_plan.targets {
    if tgt.entity != erasure_plan.subject_entity {
      let pred = build_subject_match_where_sql("e", tgt.path_hops)
      let key = (tgt.entity, pred)
      if !seen.contains(key) {
        seen[key] = true
        out.push(key)
      }
    }
  }
  for hops in erasure_plan.guarded_descendant_paths {
    if hops.length() > 0 {
      let cent = hops[0].from_entity
      if cent != erasure_plan.subject_entity {
        let pred = build_subject_match_where_sql("e", hops)
        let key = (cent, pred)
        if !seen.contains(key) {
          seen[key] = true
          out.push(key)
        }
      }
    }
  }
  for gref in erasure_plan.guarded_child_refs {
    let (child_ent, fk_col, parent_ref_col) = gref
    if child_ent != erasure_plan.subject_entity {
      let pred = if parent_ref_col == "id" {
        "e.\{quote_pg_ident(fk_col)} = $1::text"
      } else {
        let stbl = quote_pg_ident(erasure_plan.subject_entity)
        let qpref = quote_pg_ident(parent_ref_col)
        "e.\{quote_pg_ident(fk_col)} = (SELECT _hs.\{qpref} FROM \{stbl} AS _hs WHERE _hs.\"id\" = $1::text)"
      }
      let key = (child_ent, pred)
      if !seen.contains(key) {
        seen[key] = true
        out.push(key)
      }
    }
  }
  out
}

///|
/// Compiles set-level indexed erasure of `"_Change_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// locking matching rows in ascending `"seq" ASC` PK order per `N-03`).
pub fn compile_subject_erase_change_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_chg_raw\" AS (SELECT c.\"seq\" FROM \"_Change_\" AS c WHERE c.\"subject_id\" = $1::text UNION SELECT c.\"seq\" FROM \"_Change_\" AS c WHERE c.\"entity\" = \{subj_lit} AND c.\"row_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT c.\"seq\" FROM \{ctbl} AS e JOIN \"_Change_\" AS c ON c.\"entity\" = \{clit} AND c.\"row_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    "), \"_chg_ids\" AS MATERIALIZED (SELECT l.\"seq\" FROM (SELECT _r.\"seq\" FROM \"_chg_raw\" AS _r ORDER BY _r.\"seq\" ASC) AS _k CROSS JOIN LATERAL (SELECT _c.\"seq\" FROM \"_Change_\" AS _c WHERE _c.\"seq\" = _k.\"seq\" FOR UPDATE) AS l) UPDATE \"_Change_\" AS c SET \"old_val\" = NULL, \"new_val\" = NULL, \"subject_id\" = NULL FROM \"_chg_ids\" AS t WHERE c.\"seq\" = t.\"seq\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_Change_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_Outbox_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// locking matching rows in ascending `"id" COLLATE "C" ASC` PK order per `N-03`).
pub fn compile_subject_erase_outbox_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_ob_raw\" AS (SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"subject_id\" = $1::text UNION SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"source_entity\" = \{subj_lit} AND o.\"source_row_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT o.\"id\" FROM \{ctbl} AS e JOIN \"_Outbox_\" AS o ON o.\"source_entity\" = \{clit} AND o.\"source_row_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    "), \"_ob_ids\" AS MATERIALIZED (SELECT l.\"id\" FROM (SELECT _r.\"id\" FROM \"_ob_raw\" AS _r ORDER BY _r.\"id\" COLLATE \"C\" ASC) AS _k CROSS JOIN LATERAL (SELECT _o.\"id\" FROM \"_Outbox_\" AS _o WHERE _o.\"id\" = _k.\"id\" FOR UPDATE) AS l) UPDATE \"_Outbox_\" AS o SET \"payload_json\" = '{}', \"last_error\" = NULL, \"dedup_key\" = NULL, \"subject_id\" = NULL FROM \"_ob_ids\" AS t WHERE o.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_Outbox_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_Idempotency_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// `DEF-C41-03`, locking matching rows in ascending composite PK `COLLATE "C" ASC` order per `N-03`).
pub fn compile_subject_erase_idempotency_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let tag_expr = "(\{subj_pfx} || $1::text)"
  let sql = "WITH \"_idem_raw\" AS (SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE i.\"subject_id\" = $1::text UNION SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE i.\"caller_id\" = $1::text UNION SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE cardinality(i.\"subject_refs\") > 0 AND i.\"subject_refs\" @> ARRAY[\{tag_expr}]::text[]), \"_idem_keys\" AS MATERIALIZED (SELECT l.\"interaction_name\", l.\"idempotency_key\", l.\"caller_id\" FROM (SELECT _r.\"interaction_name\", _r.\"idempotency_key\", _r.\"caller_id\" FROM \"_idem_raw\" AS _r ORDER BY _r.\"interaction_name\" COLLATE \"C\" ASC, _r.\"idempotency_key\" COLLATE \"C\" ASC, _r.\"caller_id\" COLLATE \"C\" ASC) AS _k CROSS JOIN LATERAL (SELECT _i.\"interaction_name\", _i.\"idempotency_key\", _i.\"caller_id\" FROM \"_Idempotency_\" AS _i WHERE _i.\"interaction_name\" = _k.\"interaction_name\" AND _i.\"idempotency_key\" = _k.\"idempotency_key\" AND _i.\"caller_id\" = _k.\"caller_id\" FOR UPDATE) AS l) UPDATE \"_Idempotency_\" AS i SET \"outcome_json\" = '{}', \"subject_id\" = NULL, \"subject_refs\" = array_remove(i.\"subject_refs\", \{tag_expr}) FROM \"_idem_keys\" AS k WHERE i.\"interaction_name\" = k.\"interaction_name\" AND i.\"idempotency_key\" = k.\"idempotency_key\" AND i.\"caller_id\" = k.\"caller_id\""
  SqlPlanOp::SubjectEraseTable(entity="_Idempotency_", sql~)
}

///|
/// Compiles set-level indexed erasure of `"_ExternalReceipt_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// locking matching rows in ascending `"id" COLLATE "C" ASC` PK order per `N-03`).
pub fn compile_subject_erase_receipt_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_rcpt_raw\" AS (SELECT r.\"id\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"subject_entity\" = \{subj_lit} AND r.\"subject_id\" = $1::text UNION SELECT r.\"id\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"causal_root_key\" = (\{subj_pfx} || $1::text)",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let cpfx = quote_pg_literal("\{cent}:")
    buf.write_string(
      " UNION SELECT r.\"id\" FROM \{ctbl} AS e JOIN \"_ExternalReceipt_\" AS r ON r.\"causal_root_key\" = (\{cpfx} || e.\"id\") WHERE \{where_e}",
    )
  }
  buf.write_string(
    "), \"_rcpt_ids\" AS MATERIALIZED (SELECT l.\"id\" FROM (SELECT _r.\"id\" FROM \"_rcpt_raw\" AS _r ORDER BY _r.\"id\" COLLATE \"C\" ASC) AS _k CROSS JOIN LATERAL (SELECT _x.\"id\" FROM \"_ExternalReceipt_\" AS _x WHERE _x.\"id\" = _k.\"id\" FOR UPDATE) AS l) UPDATE \"_ExternalReceipt_\" AS r SET \"payload_json\" = '{}', \"last_error\" = NULL, \"unattributed_personal_fields\" = NULL, \"subject_id\" = NULL, \"status\" = CASE WHEN r.\"status\" = 'failed_manual_review' THEN 'dismissed' ELSE r.\"status\" END FROM \"_rcpt_ids\" AS t WHERE r.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_ExternalReceipt_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_CausalRoot_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// locking matching rows in ascending `"causal_root_key" COLLATE "C" ASC` PK order per `N-03`).
/// When `has_external_processes` is `true` (`R2-C-01`, `D-04.1`), also deletes any `"_CausalRoot_"`
/// rows referenced by `"_ExternalProcessAttempt_"."causal_root_key"` for attempts belonging to the
/// erased subject (MUST execute BEFORE `compile_subject_erase_ep_attempt_table_op` clears
/// `"causal_root_key" = NULL`).
pub fn compile_subject_erase_causal_root_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
  has_external_processes~ : Bool = false,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let child_preds = collect_all_child_match_preds(erasure_plan)
  let buf = StringBuilder()
  buf.write_string("WITH \"_cr_raw\" AS (SELECT (\{subj_pfx} || $1::text) AS k")
  for pair in child_preds {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let cpfx = quote_pg_literal("\{cent}:")
    buf.write_string(
      " UNION SELECT (\{cpfx} || e.\"id\") AS k FROM \{ctbl} AS e WHERE \{where_e}",
    )
  }
  if has_external_processes {
    buf.write_string(
      " UNION SELECT a.\"causal_root_key\" AS k FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"subject_id\" = $1::text AND a.\"causal_root_key\" IS NOT NULL UNION SELECT a.\"causal_root_key\" AS k FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"host_entity\" = \{subj_lit} AND a.\"host_id\" = $1::text AND a.\"causal_root_key\" IS NOT NULL",
    )
    for pair in child_preds {
      let (cent, where_e) = pair
      let ctbl = quote_pg_ident(cent)
      let clit = quote_pg_literal(cent)
      buf.write_string(
        " UNION SELECT a.\"causal_root_key\" AS k FROM \{ctbl} AS e JOIN \"_ExternalProcessAttempt_\" AS a ON a.\"host_entity\" = \{clit} AND a.\"host_id\" = e.\"id\" WHERE \{where_e} AND a.\"causal_root_key\" IS NOT NULL",
      )
    }
  }
  buf.write_string(
    "), \"_cr_keys\" AS MATERIALIZED (SELECT l.\"causal_root_key\" AS k FROM (SELECT _r.k FROM \"_cr_raw\" AS _r ORDER BY _r.k COLLATE \"C\" ASC) AS _k CROSS JOIN LATERAL (SELECT _x.\"causal_root_key\" FROM \"_CausalRoot_\" AS _x WHERE _x.\"causal_root_key\" = _k.k FOR UPDATE) AS l) DELETE FROM \"_CausalRoot_\" AS cr WHERE cr.\"causal_root_key\" = ANY(ARRAY(SELECT t.k FROM \"_cr_keys\" AS t))",
  )
  SqlPlanOp::SubjectEraseTable(entity="_CausalRoot_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_ExternalProcessAttempt_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// locking matching rows in ascending `"id" COLLATE "C" ASC` PK order per `N-03`, and clearing
/// `"causal_root_key" = NULL` per `R2-C-01`).
pub fn compile_subject_erase_ep_attempt_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_ep_raw\" AS (SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"subject_id\" = $1::text UNION SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"host_entity\" = \{subj_lit} AND a.\"host_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT a.\"id\" FROM \{ctbl} AS e JOIN \"_ExternalProcessAttempt_\" AS a ON a.\"host_entity\" = \{clit} AND a.\"host_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    "), \"_ep_ids\" AS MATERIALIZED (SELECT l.\"id\" FROM (SELECT _r.\"id\" FROM \"_ep_raw\" AS _r ORDER BY _r.\"id\" COLLATE \"C\" ASC) AS _k CROSS JOIN LATERAL (SELECT _a.\"id\" FROM \"_ExternalProcessAttempt_\" AS _a WHERE _a.\"id\" = _k.\"id\" FOR UPDATE) AS l) UPDATE \"_ExternalProcessAttempt_\" AS a SET \"payload_json\" = '{}', \"last_error\" = NULL, \"subject_id\" = NULL, \"causal_root_key\" = NULL FROM \"_ep_ids\" AS t WHERE a.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(
    entity="_ExternalProcessAttempt_",
    sql=buf.to_string(),
  )
}
