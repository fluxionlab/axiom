///|
/// Parameter binding descriptor emitted by the read-side SQL compiler so `src/engine`
/// binds values in the exact `$1..$k` slot order with zero slot drift.
#derive(Eq, Debug)
pub(all) enum QueryParamBinding {
  UserParam(name~ : String, value_type~ : @ontology.ColumnValueType)
  OptionalFilterParam(col~ : String, value_type~ : @ontology.ColumnValueType)
  CallerId
  NowMs
  CursorCol(
    col_index~ : Int32,
    col_name~ : String,
    value_type~ : @ontology.ColumnValueType,
  )
  CursorAnchorId
  QueryLimit(default_limit~ : Int32)
  QueryOffset(offset~ : Int32)
  NearestVector(param_name~ : String)
  NearestAnnK(ann_k~ : Int64)
  NearestLimit(limit~ : Int32)
}

///|
/// Complete compiled single-statement `WITH ... SELECT` read query with its `SqlPlanOp`,
/// ordered parameter binding plan, and output/cursor column layout.
#derive(Eq, Debug)
pub(all) struct CompiledReadQuery {
  op : SqlPlanOp
  sql : String
  bindings : ReadOnlyArray[QueryParamBinding]
  output_cols : ReadOnlyArray[String]
  cursor_hidden_cols : Int32
  cursor_col_names : ReadOnlyArray[String]
  anchor_only : Bool
  cursor_has_erased : Bool
}

///|
priv struct QuerySlotAlloc {
  mut next_slot : Int32
  slots : Map[String, String]
  bindings : Array[QueryParamBinding]
  param_types : Map[String, @ontology.ColumnValueType]
}

///|
fn QuerySlotAlloc::new(
  params : ReadOnlyArray[@ontology.ParamDecl],
) -> QuerySlotAlloc {
  let pt : Map[String, @ontology.ColumnValueType] = Map([])
  for p in params {
    pt[p.name] = p.value_type
  }
  { next_slot: 1, slots: Map([]), bindings: [], param_types: pt, }
}

///|
fn pg_scalar_cast_for_type(ty : @ontology.ColumnValueType) -> String {
  match ty {
    @ontology.ColumnValueType::Text => "text"
    @ontology.ColumnValueType::Int64 => "bigint"
    @ontology.ColumnValueType::Bool => "boolean"
    @ontology.ColumnValueType::Decimal(..) => "numeric"
    @ontology.ColumnValueType::Bytes => "bytea"
    @ontology.ColumnValueType::TimestampMs => "bigint"
    @ontology.ColumnValueType::Json => "jsonb"
    @ontology.ColumnValueType::Vector(..) => "vector"
    @ontology.ColumnValueType::TextArray => "text[]"
    @ontology.ColumnValueType::IntArray => "bigint[]"
  }
}

///|
fn QuerySlotAlloc::alloc_user_param(
  self : QuerySlotAlloc,
  name : String,
) -> String {
  match self.slots.get(name) {
    Some(s) => s
    None => {
      let ty = self.param_types
        .get(name)
        .unwrap_or(@ontology.ColumnValueType::Text)
      let idx = self.next_slot
      self.next_slot = idx + 1
      let cast = pg_scalar_cast_for_type(ty)
      let s = "$\{idx}::\{cast}"
      self.slots[name] = s
      self.bindings.push(QueryParamBinding::UserParam(name~, value_type=ty))
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_optional_filter(
  self : QuerySlotAlloc,
  col : String,
  value_type : @ontology.ColumnValueType,
) -> String {
  let key = "__opt_flt_\{col}"
  match self.slots.get(key) {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let cast = pg_scalar_cast_for_type(value_type)
      let s = "$\{idx}::\{cast}"
      self.slots[key] = s
      self.bindings.push(
        QueryParamBinding::OptionalFilterParam(col~, value_type~),
      )
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_caller_id(self : QuerySlotAlloc) -> String {
  match self.slots.get("__caller_id") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::text"
      self.slots["__caller_id"] = s
      self.bindings.push(QueryParamBinding::CallerId)
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_now_ms(self : QuerySlotAlloc) -> String {
  match self.slots.get("__now_ms") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::bigint"
      self.slots["__now_ms"] = s
      self.bindings.push(QueryParamBinding::NowMs)
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_cursor_col(
  self : QuerySlotAlloc,
  col_index : Int32,
  col_name : String,
  value_type : @ontology.ColumnValueType,
) -> String {
  let key = "__cur_col_\{col_index}"
  match self.slots.get(key) {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let cast = pg_scalar_cast_for_type(value_type)
      let s = "$\{idx}::\{cast}"
      self.slots[key] = s
      self.bindings.push(
        QueryParamBinding::CursorCol(col_index~, col_name~, value_type~),
      )
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_cursor_anchor_id(self : QuerySlotAlloc) -> String {
  match self.slots.get("__cur_anchor_id") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::text"
      self.slots["__cur_anchor_id"] = s
      self.bindings.push(QueryParamBinding::CursorAnchorId)
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_limit(
  self : QuerySlotAlloc,
  default_limit : Int32,
) -> String {
  match self.slots.get("__query_limit") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::integer"
      self.slots["__query_limit"] = s
      self.bindings.push(QueryParamBinding::QueryLimit(default_limit~))
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_nearest_vector(
  self : QuerySlotAlloc,
  param_name : String,
) -> String {
  let key = "__nearest_vec:\{param_name}"
  match self.slots.get(key) {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::vector"
      self.slots[key] = s
      self.bindings.push(QueryParamBinding::NearestVector(param_name~))
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_nearest_ann_k(
  self : QuerySlotAlloc,
  ann_k : Int64,
) -> String {
  match self.slots.get("__nearest_ann_k") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::bigint"
      self.slots["__nearest_ann_k"] = s
      self.bindings.push(QueryParamBinding::NearestAnnK(ann_k~))
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_nearest_limit(
  self : QuerySlotAlloc,
  limit : Int32,
) -> String {
  match self.slots.get("__nearest_limit") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::integer"
      self.slots["__nearest_limit"] = s
      self.bindings.push(QueryParamBinding::NearestLimit(limit~))
      s
    }
  }
}

///|
fn QuerySlotAlloc::alloc_offset(
  self : QuerySlotAlloc,
  offset : Int32,
) -> String {
  match self.slots.get("__query_offset") {
    Some(s) => s
    None => {
      let idx = self.next_slot
      self.next_slot = idx + 1
      let s = "$\{idx}::bigint"
      self.slots["__query_offset"] = s
      self.bindings.push(QueryParamBinding::QueryOffset(offset~))
      s
    }
  }
}

///|
fn alloc_expr_slots(alloc : QuerySlotAlloc, expr : @ontology.Expr) -> Unit {
  match expr {
    @ontology.Expr::Param(name) => {
      let _ = alloc.alloc_user_param(name)
    }
    @ontology.Expr::InParam(expr=inner, param~)
    | @ontology.Expr::NotInParam(expr=inner, param~) => {
      alloc_expr_slots(alloc, inner)
      let _ = alloc.alloc_user_param(param)
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      alloc_expr_slots(alloc, inner)
      alloc_expr_slots(alloc, prefix)
    }
    @ontology.Expr::CallerId => {
      let _ = alloc.alloc_caller_id()
    }
    @ontology.Expr::NowMs => {
      let _ = alloc.alloc_now_ms()
    }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      alloc_expr_slots(alloc, row_id_expr)
    @ontology.Expr::Unary(_, inner) => alloc_expr_slots(alloc, inner)
    @ontology.Expr::Binary(_, l, r) => {
      alloc_expr_slots(alloc, l)
      alloc_expr_slots(alloc, r)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      alloc_expr_slots(alloc, cond)
      alloc_expr_slots(alloc, then_expr)
      alloc_expr_slots(alloc, else_expr)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      alloc_expr_slots(alloc, col_expr)
      alloc_expr_slots(alloc, fallback)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      alloc_expr_slots(alloc, lhs)
      alloc_expr_slots(alloc, rhs)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        alloc_expr_slots(alloc, kv.1)
      }
    _ => ()
  }
}

///|
fn alloc_policy_slots(
  alloc : QuerySlotAlloc,
  pol : @ontology.PolicyExpr,
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
) -> Unit {
  match pol {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => ()
    @ontology.PolicyExpr::Predicate(expr) => alloc_expr_slots(alloc, expr)
    @ontology.PolicyExpr::OnlyBy(col~) =>
      match onlyby_param_map.get(col) {
        Some(pname) =>
          if pname == "__caller_id" {
            let _ = alloc.alloc_caller_id()
          } else {
            let _ = alloc.alloc_user_param(pname)
          }
        None => if !strict_onlyby_map { let _ = alloc.alloc_user_param(col) }
      }
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      alloc_policy_slots(
        alloc,
        predicate,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      alloc_expr_slots(alloc, subject_expr)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      alloc_policy_slots(alloc, a, onlyby_param_map~, strict_onlyby_map~)
      alloc_policy_slots(alloc, b, onlyby_param_map~, strict_onlyby_map~)
    }
    @ontology.PolicyExpr::Not(inner) =>
      alloc_policy_slots(alloc, inner, onlyby_param_map~, strict_onlyby_map~)
  }
}

///|
/// Builds full ancestor chain for each `QueryJoinHop` alias in join declaration order.
fn build_join_chains(
  joins : ReadOnlyArray[@ontology.QueryJoinHop],
) -> (Map[String, Array[String]], Map[String, String]) {
  let chains : Map[String, Array[String]] = Map([])
  let alias_entity : Map[String, String] = Map([])
  for hop in joins {
    let ch : Array[String] = if hop.from_alias == "" || hop.from_alias == "t" {
      []
    } else {
      match chains.get(hop.from_alias) {
        Some(prev) => prev.copy()
        None => []
      }
    }
    ch.push(hop.join_alias)
    chains[hop.join_alias] = ch
    alias_entity[hop.join_alias] = hop.target_entity
  }
  (chains, alias_entity)
}

///|
fn collect_join_aliases_in_expr(
  expr : @ontology.Expr,
  seen : Map[String, Bool],
  out : Array[String],
) -> Unit {
  match expr {
    @ontology.Expr::JoinCol(join_alias~, ..) =>
      if !seen.contains(join_alias) {
        seen[join_alias] = true
        out.push(join_alias)
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      collect_join_aliases_in_expr(row_id_expr, seen, out)
    @ontology.Expr::Unary(_, inner) =>
      collect_join_aliases_in_expr(inner, seen, out)
    @ontology.Expr::Binary(_, l, r) => {
      collect_join_aliases_in_expr(l, seen, out)
      collect_join_aliases_in_expr(r, seen, out)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_join_aliases_in_expr(cond, seen, out)
      collect_join_aliases_in_expr(then_expr, seen, out)
      collect_join_aliases_in_expr(else_expr, seen, out)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_join_aliases_in_expr(col_expr, seen, out)
      collect_join_aliases_in_expr(fallback, seen, out)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_join_aliases_in_expr(lhs, seen, out)
      collect_join_aliases_in_expr(rhs, seen, out)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_join_aliases_in_expr(kv.1, seen, out)
      }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      collect_join_aliases_in_expr(inner, seen, out)
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      collect_join_aliases_in_expr(inner, seen, out)
      collect_join_aliases_in_expr(prefix, seen, out)
    }
    _ => ()
  }
}

///|
fn build_join_witness_sql(
  expr : @ontology.Expr,
  chains : Map[String, Array[String]],
) -> String? {
  let seen_leaf : Map[String, Bool] = Map([])
  let leaves : Array[String] = []
  collect_join_aliases_in_expr(expr, seen_leaf, leaves)
  if leaves.length() == 0 {
    return None
  }
  let seen_all : Map[String, Bool] = Map([])
  let ordered : Array[String] = []
  for leaf in leaves {
    match chains.get(leaf) {
      Some(ch) =>
        for a in ch {
          if !seen_all.contains(a) {
            seen_all[a] = true
            ordered.push(a)
          }
        }
      None =>
        if !seen_all.contains(leaf) {
          seen_all[leaf] = true
          ordered.push(leaf)
        }
    }
  }
  if ordered.length() == 0 {
    return None
  }
  let buf = StringBuilder()
  for i = 0; i < ordered.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(" AND ")
    }
    buf.write_string("\{quote_pg_ident(ordered[i])}.\"id\" IS NOT NULL")
  }
  Some(buf.to_string())
}

///|
fn expr_is_text_with_joins(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  join_entities : Map[String, String],
  param_slots : Map[String, String],
) -> Bool {
  match expr {
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      if col == "id" {
        true
      } else {
        match join_entities.get(join_alias) {
          Some(ent) =>
            match col_types.get(@ontology.ColRef::new(ent, col)) {
              Some(@ontology.ColumnValueType::Text) => true
              _ => false
            }
          None => false
        }
      }
    @ontology.Expr::Binary(@ontology.BinaryOp::Add, l, r)
    | @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) =>
      expr_is_text_with_joins(l, col_types, join_entities, param_slots) ||
      expr_is_text_with_joins(r, col_types, join_entities, param_slots)
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_text_with_joins(then_expr, col_types, join_entities, param_slots) ||
      expr_is_text_with_joins(else_expr, col_types, join_entities, param_slots)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_text_with_joins(col_expr, col_types, join_entities, param_slots) ||
      expr_is_text_with_joins(fallback, col_types, join_entities, param_slots)
    _ => expr_is_text(expr, col_types, param_slots)
  }
}

///|
fn expr_is_decimal_with_joins(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  join_entities : Map[String, String],
  param_slots : Map[String, String],
) -> Bool {
  match expr {
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      match join_entities.get(join_alias) {
        Some(ent) =>
          match col_types.get(@ontology.ColRef::new(ent, col)) {
            Some(@ontology.ColumnValueType::Decimal(..)) => true
            _ => false
          }
        None => false
      }
    @ontology.Expr::Unary(op, inner) =>
      match op {
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs =>
          expr_is_decimal_with_joins(
            inner, col_types, join_entities, param_slots,
          )
        _ => false
      }
    @ontology.Expr::Binary(op, l, r) =>
      match op {
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce =>
          expr_is_decimal_with_joins(l, col_types, join_entities, param_slots) ||
          expr_is_decimal_with_joins(r, col_types, join_entities, param_slots)
        _ => false
      }
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_decimal_with_joins(
        then_expr, col_types, join_entities, param_slots,
      ) ||
      expr_is_decimal_with_joins(
        else_expr, col_types, join_entities, param_slots,
      )
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_decimal_with_joins(
        col_expr, col_types, join_entities, param_slots,
      ) ||
      expr_is_decimal_with_joins(
        fallback, col_types, join_entities, param_slots,
      )
    @ontology.Expr::RoundDiv(..) => true
    @ontology.Expr::JsonObject(..)
    | @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..)
    | @ontology.Expr::StartsWith(..) => false
    _ => expr_is_decimal(expr, col_types, param_slots)
  }
}

///|
fn wrap_join_witness_3vl(sql : String, witness : String?) -> String {
  match witness {
    Some(w) => "(CASE WHEN (\{w}) THEN (\{sql}) ELSE NULL END)"
    None => sql
  }
}

///|
fn build_chain_witness_sql(
  join_alias : String,
  chains : Map[String, Array[String]],
) -> String {
  match chains.get(join_alias) {
    Some(ch) => {
      let buf = StringBuilder()
      for i = 0; i < ch.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(" AND ")
        }
        buf.write_string("\{quote_pg_ident(ch[i])}.\"id\" IS NOT NULL")
      }
      buf.to_string()
    }
    None => "\{quote_pg_ident(join_alias)}.\"id\" IS NOT NULL"
  }
}

///|
fn combine_witness_and(w1 : String?, w2 : String?) -> String? {
  match (w1, w2) {
    (None, None) => None
    (Some(a), None) => Some(a)
    (None, Some(b)) => Some(b)
    (Some(a), Some(b)) =>
      if a == b {
        Some(a)
      } else {
        Some("((\{a}) AND (\{b}))")
      }
  }
}

///|
/// Recursively constructs a branch-aware 2-valued (`TRUE`/`FALSE`) `LEFT JOIN` existence
/// witness SQL predicate for `expr` (`R3-D-01`):
/// - Returns `None` when no joined hop is referenced on any evaluation path (zero overhead);
/// - `JoinCol(alias, _)` validates the full ancestor chain in `join_chains`;
/// - `IfElse(c, t, f)` binds `witness(c) AND CASE WHEN (c_3vl) THEN witness(t) ELSE witness(f) END`;
/// - `And`/`Or` respect Kleene 3VL absorption (`FALSE` absorbs `And`, `TRUE` absorbs `Or`);
/// - `Coalesce(a, b)` requires `witness(a)` and only requires `witness(b)` when `a IS NULL`;
/// - Strict ops (`Unary`/`Binary`/`RoundDiv`/`StartsWith`/`Min`/`Max`/`JsonObject`) conjoin
///   child witnesses without exponential AST expansion.
fn build_branch_aware_join_witness_sql(
  expr : @ontology.Expr,
  table_alias : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  join_chains : Map[String, Array[String]],
  join_entities : Map[String, String],
  is_filter_context : Bool,
  visible_or_conds~ : Map[@ontology.ColRef, String] = Map([]),
  join_visible_or_conds~ : Map[(String, String), String] = Map([]),
) -> String? {
  match expr {
    @ontology.Expr::JoinCol(join_alias~, ..) =>
      Some(build_chain_witness_sql(join_alias, join_chains))
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      build_branch_aware_join_witness_sql(
        row_id_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
    @ontology.Expr::Unary(op, inner) => {
      let skip_explicit_hop = match (op, inner) {
        (
          @ontology.UnaryOp::IsNull
          | @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::JoinCol(col="id", ..),
        ) => true
        _ => false
      }
      if skip_explicit_hop {
        None
      } else {
        build_branch_aware_join_witness_sql(
          inner,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        )
      }
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let w_cond = build_branch_aware_join_witness_sql(
        cond,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let w_then = build_branch_aware_join_witness_sql(
        then_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let w_else = build_branch_aware_join_witness_sql(
        else_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let w_branch : String? = match (w_then, w_else) {
        (None, None) => None
        (Some(wt), Some(we)) if wt == we => Some(wt)
        _ => {
          let cs = compile_query_expr_3vl_sql(
            cond,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let wt_sql = w_then.unwrap_or("TRUE")
          let we_sql = w_else.unwrap_or("TRUE")
          Some("(CASE WHEN (\{cs}) THEN (\{wt_sql}) ELSE (\{we_sql}) END)")
        }
      }
      combine_witness_and(w_cond, w_branch)
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) => {
      let wl = build_branch_aware_join_witness_sql(
        l,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let wr = build_branch_aware_join_witness_sql(
        r,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      match (wl, wr) {
        (None, None) => None
        (None, Some(wb)) => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          Some("(((\{ls}) IS FALSE) OR (\{wb}))")
        }
        (Some(wa), None) => {
          let rs = compile_query_expr_3vl_sql(
            r,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          Some("(((\{rs}) IS FALSE) OR (\{wa}))")
        }
        (Some(wa), Some(wb)) =>
          if wa == wb {
            Some(wa)
          } else {
            let ls = compile_query_expr_3vl_sql(
              l,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              true,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
            let rs = compile_query_expr_3vl_sql(
              r,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              true,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
            Some(
              "(((\{wa}) AND ((\{ls}) IS FALSE)) OR ((\{wb}) AND ((\{rs}) IS FALSE)) OR ((\{wa}) AND (\{wb})))",
            )
          }
      }
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Or, l, r) => {
      let wl = build_branch_aware_join_witness_sql(
        l,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let wr = build_branch_aware_join_witness_sql(
        r,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      match (wl, wr) {
        (None, None) => None
        (None, Some(wb)) => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          Some("(((\{ls}) IS TRUE) OR (\{wb}))")
        }
        (Some(wa), None) => {
          let rs = compile_query_expr_3vl_sql(
            r,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          Some("(((\{rs}) IS TRUE) OR (\{wa}))")
        }
        (Some(wa), Some(wb)) =>
          if wa == wb {
            Some(wa)
          } else {
            let ls = compile_query_expr_3vl_sql(
              l,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              true,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
            let rs = compile_query_expr_3vl_sql(
              r,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              true,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
            Some(
              "(((\{wa}) AND ((\{ls}) IS TRUE)) OR ((\{wb}) AND ((\{rs}) IS TRUE)) OR ((\{wa}) AND (\{wb})))",
            )
          }
      }
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) => {
      let wl = build_branch_aware_join_witness_sql(
        l,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let wr = build_branch_aware_join_witness_sql(
        r,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      match (wl, wr) {
        (None, None) => None
        (Some(wa), None) => Some(wa)
        (None, Some(wb)) => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          Some("(CASE WHEN ((\{ls}) IS NOT NULL) THEN TRUE ELSE (\{wb}) END)")
        }
        (Some(wa), Some(wb)) =>
          if wa == wb {
            Some(wa)
          } else {
            let ls = compile_query_expr_3vl_sql(
              l,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              true,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
            Some(
              "((\{wa}) AND (CASE WHEN ((\{ls}) IS NOT NULL) THEN TRUE ELSE (\{wb}) END))",
            )
          }
      }
    }
    @ontology.Expr::Binary(_, l, r) =>
      combine_witness_and(
        build_branch_aware_join_witness_sql(
          l,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
        build_branch_aware_join_witness_sql(
          r,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
      )
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let wf = build_branch_aware_join_witness_sql(
        fallback,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      if is_filter_context {
        combine_witness_and(
          build_branch_aware_join_witness_sql(
            col_expr,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
          wf,
        )
      } else {
        wf
      }
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      combine_witness_and(
        build_branch_aware_join_witness_sql(
          lhs,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
        build_branch_aware_join_witness_sql(
          rhs,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
      )
    @ontology.Expr::JsonObject(fields~) => {
      let mut acc : String? = None
      for kv in fields {
        acc = combine_witness_and(
          acc,
          build_branch_aware_join_witness_sql(
            kv.1,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
        )
      }
      acc
    }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      build_branch_aware_join_witness_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      combine_witness_and(
        build_branch_aware_join_witness_sql(
          inner,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
        build_branch_aware_join_witness_sql(
          prefix,
          table_alias,
          col_types,
          param_slots,
          join_chains,
          join_entities,
          is_filter_context,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
      )
    _ => None
  }
}

///|
/// Compiles a read-query expression (both `WHERE` predicates and `computed_projections`)
/// to PostgreSQL 18 SQL with Kleene 3VL multi-hop `LEFT JOIN` existence witness protection
/// (`D-07.2`, `DEF-C31-04`, `R2-C-06`, `R3-D-01`, `#64`, `#66`):
/// - Each join-referencing atom / `NULL`-absorbing op (`IsNull`, `IsNotNull`, `Coalesce`,
///   `Min`, `Max`, `JsonObject`, `InParam`, `NotInParam`, `StartsWith`) binds a branch-aware
///   3VL witness so absent or policy-hidden join hops evaluate to 3VL `UNKNOWN` (`NULL`);
/// - `IfElse` guards `w_cond` fail-closed (`IS NOT TRUE THEN NULL`) ahead of `WHEN (cs)` and
///   evaluates branch witnesses independently (`then_expr` / `else_expr`);
/// - `UnaryOp::Not` delegates directly to `(NOT (inner_sql))` so branch-aware `IfElse.cond`,
///   `Coalesce`, and Kleene `And`/`Or` absorption match `Eq(inner, LitBool(false))`;
/// - Multi-hop `VisibleOr` checks the full ancestor join chain + policy before revealing `col_expr`.
fn compile_query_expr_3vl_sql(
  expr : @ontology.Expr,
  table_alias : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  join_chains : Map[String, Array[String]],
  join_entities : Map[String, String],
  attach_witnesses : Bool,
  is_filter_context : Bool,
  visible_or_conds~ : Map[@ontology.ColRef, String] = Map([]),
  join_visible_or_conds~ : Map[(String, String), String] = Map([]),
) -> String {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) => {
      let ls = compile_query_expr_3vl_sql(
        l,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let rs = compile_query_expr_3vl_sql(
        r,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      "((\{ls}) AND (\{rs}))"
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Or, l, r) => {
      let ls = compile_query_expr_3vl_sql(
        l,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let rs = compile_query_expr_3vl_sql(
        r,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      "((\{ls}) OR (\{rs}))"
    }
    @ontology.Expr::Unary(@ontology.UnaryOp::Not, inner) => {
      // Kleene 3VL (`D-07.2`, `R2-C-06`, `#66`): `compile_query_expr_3vl_sql(inner, ...)`
      // already embeds exact branch-aware / Kleene / Coalesce-absorbed 3VL join witnesses
      // (returning SQL `NULL` whenever any active join hop is absent or hidden), and SQL
      // `NOT (NULL)` is already `NULL`. Delegating directly aligns `Not(a)` with
      // `Eq(a, LitBool(false))` and De Morgan's Law.
      let inner_sql = compile_query_expr_3vl_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      "(NOT (\{inner_sql}))"
    }
    @ontology.Expr::Unary(@ontology.UnaryOp::IsNull, inner) => {
      // Preserve explicit hop-absence test `JoinCol(alias, "id") IS NULL`,
      // while binding recursive branch-aware multi-hop path existence witnesses for any non-PK
      // expression (`DEF-C31-04`, `R2-C-06`, `R3-D-01`).
      let is_explicit_hop_id = match inner {
        @ontology.Expr::JoinCol(col="id", ..) => true
        _ => false
      }
      if is_explicit_hop_id {
        let inner_sql = compile_expr_sql(
          inner,
          table_alias~,
          col_types~,
          param_slots~,
          visible_or_conds~,
          join_visible_or_conds~,
        )
        "((\{inner_sql}) IS NULL)"
      } else {
        let inner_sql = match inner {
          @ontology.Expr::JoinCol(join_alias~, col~) =>
            qual_col(quote_pg_ident(join_alias), col)
          _ =>
            compile_query_expr_3vl_sql(
              inner,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              attach_witnesses,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
        }
        let base = "((\{inner_sql}) IS NULL)"
        if attach_witnesses {
          wrap_join_witness_3vl(
            base,
            build_branch_aware_join_witness_sql(
              inner,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            ),
          )
        } else {
          base
        }
      }
    }
    @ontology.Expr::Unary(@ontology.UnaryOp::IsNotNull, inner) => {
      let is_explicit_hop_id = match inner {
        @ontology.Expr::JoinCol(col="id", ..) => true
        _ => false
      }
      if is_explicit_hop_id {
        let inner_sql = compile_expr_sql(
          inner,
          table_alias~,
          col_types~,
          param_slots~,
          visible_or_conds~,
          join_visible_or_conds~,
        )
        "((\{inner_sql}) IS NOT NULL)"
      } else {
        let inner_sql = match inner {
          @ontology.Expr::JoinCol(join_alias~, col~) =>
            qual_col(quote_pg_ident(join_alias), col)
          _ =>
            compile_query_expr_3vl_sql(
              inner,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              attach_witnesses,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            )
        }
        let base = "((\{inner_sql}) IS NOT NULL)"
        if attach_witnesses {
          wrap_join_witness_3vl(
            base,
            build_branch_aware_join_witness_sql(
              inner,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            ),
          )
        } else {
          base
        }
      }
    }
    @ontology.Expr::Unary(op, inner) => {
      let s = compile_query_expr_3vl_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      match op {
        @ontology.UnaryOp::Neg => "(-(\{s}))"
        @ontology.UnaryOp::Abs => "ABS(\{s})"
        @ontology.UnaryOp::Substring(start~, length~) => {
          let st = if start < 0 { 0 } else { start }
          let len = if length < 0 { 0 } else { length }
          "SUBSTRING((\{s}) FROM \{st + 1} FOR \{len})"
        }
        _ => s
      }
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      // Attach 3VL witnesses independently inside `cond`, `then_expr`, and `else_expr` (`R2-C-06`).
      // Only `cond`'s own join witness guards falling into `else_expr` when `cond` is NULL due to
      // an absent join hop (so an untaken branch's absent join NEVER affects the taken branch).
      let cs = compile_query_expr_3vl_sql(
        cond,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let ts = compile_query_expr_3vl_sql(
        then_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let es = compile_query_expr_3vl_sql(
        else_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      if attach_witnesses {
        match
          build_branch_aware_join_witness_sql(
            cond,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ) {
          Some(w_cond) =>
            "(CASE WHEN ((\{w_cond}) IS NOT TRUE) THEN NULL WHEN (\{cs}) THEN (\{ts}) ELSE (\{es}) END)"
          None => "(CASE WHEN (\{cs}) THEN (\{ts}) ELSE (\{es}) END)"
        }
      } else {
        "(CASE WHEN (\{cs}) THEN (\{ts}) ELSE (\{es}) END)"
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let c = compile_query_expr_3vl_sql(
        col_expr,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let f = compile_query_expr_3vl_sql(
        fallback,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let ref_cols : Array[@ontology.ColRef] = []
      let ref_joins : Array[(String, String)] = []
      collect_visible_or_refs(col_expr, ref_cols, ref_joins)
      let vo_sql = if ref_cols.length() == 0 && ref_joins.length() == 0 {
        "(\{c})"
      } else {
        let conds : Array[String] = []
        let seen_hop : Map[String, Bool] = Map([])
        let mut forced_false = false
        for cr in ref_cols {
          match visible_or_conds.get(cr) {
            Some("TRUE") => ()
            Some("FALSE") | None => forced_false = true
            Some(cond_sql) => conds.push("(\{cond_sql})")
          }
        }
        for jr in ref_joins {
          // Require FULL multi-hop ancestor chain existence + column policy (`R2-C-06`)
          match join_chains.get(jr.0) {
            Some(ch) =>
              for a in ch {
                if !seen_hop.contains(a) {
                  seen_hop[a] = true
                  conds.push("(\{quote_pg_ident(a)}.\"id\" IS NOT NULL)")
                }
              }
            None =>
              if !seen_hop.contains(jr.0) {
                seen_hop[jr.0] = true
                conds.push("(\{quote_pg_ident(jr.0)}.\"id\" IS NOT NULL)")
              }
          }
          match join_visible_or_conds.get(jr) {
            Some("TRUE") => ()
            Some("FALSE") | None => forced_false = true
            Some(cond_sql) => conds.push("(\{cond_sql})")
          }
        }
        if forced_false {
          "(\{f})"
        } else if conds.length() == 0 {
          "(\{c})"
        } else {
          let cbuf = StringBuilder()
          for i = 0; i < conds.length(); i = i + 1 {
            if i > 0 {
              cbuf.write_string(" AND ")
            }
            cbuf.write_string(conds[i])
          }
          "(CASE WHEN (\{cbuf.to_string()}) IS TRUE THEN (\{c}) ELSE (\{f}) END)"
        }
      }
      if attach_witnesses && is_filter_context {
        wrap_join_witness_3vl(
          vo_sql,
          build_branch_aware_join_witness_sql(
            col_expr,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            true,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
        )
      } else {
        vo_sql
      }
    }
    @ontology.Expr::Binary(op, l, r) =>
      match op {
        @ontology.BinaryOp::Eq
        | @ontology.BinaryOp::Neq
        | @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let rs = compile_query_expr_3vl_sql(
            r,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let is_ord = match op {
            @ontology.BinaryOp::Lt
            | @ontology.BinaryOp::Lte
            | @ontology.BinaryOp::Gt
            | @ontology.BinaryOp::Gte => true
            _ => false
          }
          let is_txt = is_ord &&
            (
              expr_is_text_with_joins(l, col_types, join_entities, param_slots) ||
              expr_is_text_with_joins(r, col_types, join_entities, param_slots)
            )
          let cmp_op = match op {
            @ontology.BinaryOp::Eq => "="
            @ontology.BinaryOp::Neq => "<>"
            @ontology.BinaryOp::Lt => "<"
            @ontology.BinaryOp::Lte => "<="
            @ontology.BinaryOp::Gt => ">"
            @ontology.BinaryOp::Gte => ">="
            _ => "="
          }
          if is_txt {
            "((\{ls}) COLLATE \"C\" \{cmp_op} (\{rs}) COLLATE \"C\")"
          } else {
            "((\{ls}) \{cmp_op} (\{rs}))"
          }
        }
        @ontology.BinaryOp::Coalesce
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let rs = compile_query_expr_3vl_sql(
            r,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let base = match op {
            @ontology.BinaryOp::Coalesce => "COALESCE((\{ls}), (\{rs}))"
            @ontology.BinaryOp::Min => "LEAST((\{ls}), (\{rs}))"
            @ontology.BinaryOp::Max => "GREATEST((\{ls}), (\{rs}))"
            _ => "COALESCE((\{ls}), (\{rs}))"
          }
          if attach_witnesses {
            wrap_join_witness_3vl(
              base,
              build_branch_aware_join_witness_sql(
                expr,
                table_alias,
                col_types,
                param_slots,
                join_chains,
                join_entities,
                is_filter_context,
                visible_or_conds~,
                join_visible_or_conds~,
              ),
            )
          } else {
            base
          }
        }
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Mod => {
          let ls = compile_query_expr_3vl_sql(
            l,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          let rs = compile_query_expr_3vl_sql(
            r,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          match op {
            @ontology.BinaryOp::Add =>
              if expr_is_text_with_joins(
                  l, col_types, join_entities, param_slots,
                ) ||
                expr_is_text_with_joins(
                  r, col_types, join_entities, param_slots,
                ) {
                "((\{ls})::text || (\{rs})::text)"
              } else {
                "((\{ls}) + (\{rs}))"
              }
            @ontology.BinaryOp::Sub => "((\{ls}) - (\{rs}))"
            @ontology.BinaryOp::Mul => "((\{ls}) * (\{rs}))"
            @ontology.BinaryOp::Div =>
              if expr_is_decimal_with_joins(
                  l, col_types, join_entities, param_slots,
                ) ||
                expr_is_decimal_with_joins(
                  r, col_types, join_entities, param_slots,
                ) {
                compile_decimal_binary_div_sql(ls, rs, 0, 0, -1)
              } else {
                "((\{ls}) / NULLIF((\{rs}), 0))"
              }
            @ontology.BinaryOp::Mod => "((\{ls}) % NULLIF((\{rs}), 0))"
            _ => "((\{ls}) + (\{rs}))"
          }
        }
        _ =>
          compile_expr_sql(
            expr,
            table_alias~,
            col_types~,
            param_slots~,
            visible_or_conds~,
            join_visible_or_conds~,
          )
      }
    @ontology.Expr::JoinCol(join_alias~, col~) => {
      let base = qual_col(quote_pg_ident(join_alias), col)
      if attach_witnesses {
        wrap_join_witness_3vl(base, build_join_witness_sql(expr, join_chains))
      } else {
        base
      }
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let ls = compile_query_expr_3vl_sql(
        lhs,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let rs = compile_query_expr_3vl_sql(
        rhs,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      compile_expr_round_div_sql(ls, rs, rounding, out_scale)
    }
    @ontology.Expr::JsonObject(fields~) =>
      if fields.length() == 0 {
        "'{}'::jsonb"
      } else {
        let buf = StringBuilder()
        buf.write_string("jsonb_build_object(")
        for i = 0; i < fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          let (k, val_expr) = fields[i]
          let v_sql = compile_query_expr_3vl_sql(
            val_expr,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            attach_witnesses,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          buf.write_string(quote_pg_literal(k))
          buf.write_string("::text, ")
          buf.write_string(format_jsonb_build_value_sql(val_expr, v_sql))
        }
        buf.write_string(")")
        let base = buf.to_string()
        if attach_witnesses {
          wrap_join_witness_3vl(
            base,
            build_branch_aware_join_witness_sql(
              expr,
              table_alias,
              col_types,
              param_slots,
              join_chains,
              join_entities,
              is_filter_context,
              visible_or_conds~,
              join_visible_or_conds~,
            ),
          )
        } else {
          base
        }
      }
    @ontology.Expr::InParam(expr=inner, param~) => {
      let es = compile_query_expr_3vl_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let slot = param_slots.get(param).unwrap_or("NULL::text[]")
      let base = "((\{es}) = ANY(\{slot}))"
      if attach_witnesses {
        wrap_join_witness_3vl(
          base,
          build_branch_aware_join_witness_sql(
            inner,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
        )
      } else {
        base
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      let es = compile_query_expr_3vl_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let slot = param_slots.get(param).unwrap_or("NULL::text[]")
      let base = "((\{es}) <> ALL(\{slot}))"
      if attach_witnesses {
        wrap_join_witness_3vl(
          base,
          build_branch_aware_join_witness_sql(
            inner,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
        )
      } else {
        base
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      let es = compile_query_expr_3vl_sql(
        inner,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let ps = compile_query_expr_3vl_sql(
        prefix,
        table_alias,
        col_types,
        param_slots,
        join_chains,
        join_entities,
        attach_witnesses,
        is_filter_context,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let base = "starts_with((\{es})::text, (\{ps})::text)"
      if attach_witnesses {
        wrap_join_witness_3vl(
          base,
          build_branch_aware_join_witness_sql(
            expr,
            table_alias,
            col_types,
            param_slots,
            join_chains,
            join_entities,
            is_filter_context,
            visible_or_conds~,
            join_visible_or_conds~,
          ),
        )
      } else {
        base
      }
    }
    _ =>
      compile_expr_sql(
        expr,
        table_alias~,
        col_types~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
  }
}

///|
/// Compiles a read-query predicate `Expr` to PostgreSQL 18 SQL with explicit 3VL
/// multi-hop `LEFT JOIN` existence witness protection (`D-07.2`, `R2-C-06`).
fn compile_query_predicate_sql(
  expr : @ontology.Expr,
  table_alias : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  join_chains : Map[String, Array[String]],
  join_entities : Map[String, String],
  attach_witnesses : Bool,
  visible_or_conds~ : Map[@ontology.ColRef, String] = Map([]),
  join_visible_or_conds~ : Map[(String, String), String] = Map([]),
) -> String {
  compile_query_expr_3vl_sql(
    expr,
    table_alias,
    col_types,
    param_slots,
    join_chains,
    join_entities,
    attach_witnesses,
    true,
    visible_or_conds~,
    join_visible_or_conds~,
  )
}

///|
/// Builds the entity-column -> FK target entity lookup map from a `CompiledPlan`
/// so `PolicyExpr::IsLive` compiles to real target `_erased = FALSE` + liveness SQL (`D-09.2` Q5).
pub fn build_fk_target_map(
  plan : @plan.CompiledPlan,
) -> Map[@ontology.ColRef, String] {
  let out : Map[@ontology.ColRef, String] = Map([])
  for ent in plan.entities() {
    for c in ent.columns() {
      let cr = @ontology.ColRef::new(ent.name(), c.name)
      match c.role {
        @ontology.ColumnRoleKind::ImmutableRef(target_entity~, ..) =>
          out[cr] = target_entity
        @ontology.ColumnRoleKind::Fact
        | @ontology.ColumnRoleKind::Derived
        | @ontology.ColumnRoleKind::Registered
        | @ontology.ColumnRoleKind::State(..) => ()
      }
      match c.mutable_ref_target {
        Some((te, _)) => out[cr] = te
        None => ()
      }
    }
    for fk in ent.foreign_keys() {
      out[@ontology.ColRef::new(ent.name(), fk.child_fk_col)] = fk.target_entity
    }
  }
  out
}

///|
fn expr_references_caller(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::CallerId => true
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::NowMs => false
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_references_caller(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_references_caller(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_references_caller(lhs) || expr_references_caller(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_references_caller(cond) ||
      expr_references_caller(then_expr) ||
      expr_references_caller(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_references_caller(col_expr) || expr_references_caller(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_references_caller(lhs) || expr_references_caller(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_references_caller(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_references_caller(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_references_caller(expr) || expr_references_caller(prefix)
  }
}

///|
fn policy_expr_references_caller(
  pol : @ontology.PolicyExpr,
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
) -> Bool {
  match pol {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => false
    @ontology.PolicyExpr::Predicate(expr) => expr_references_caller(expr)
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      expr_references_caller(subject_expr)
    @ontology.PolicyExpr::OnlyBy(col~) => {
      let resolved_param : String? = match onlyby_param_map.get(col) {
        Some(p) => Some(p)
        None => if strict_onlyby_map { None } else { Some(col) }
      }
      resolved_param == Some("__caller_id")
    }
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      policy_expr_references_caller(
        predicate,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_expr_references_caller(a, onlyby_param_map~, strict_onlyby_map~) ||
      policy_expr_references_caller(b, onlyby_param_map~, strict_onlyby_map~)
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_references_caller(
        inner,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
  }
}

///|
fn compile_is_live_exists_sql(
  target_entity : String,
  subject_id_sql : String,
  live_col : String?,
  live_states : ReadOnlyArray[String],
) -> String {
  let tbl = quote_pg_ident(target_entity)
  let buf = StringBuilder()
  buf.write_string(
    "(CASE WHEN (\{subject_id_sql}) IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \{tbl} AS _lv WHERE _lv.\"id\" = (\{subject_id_sql}) AND _lv.\"_erased\" = FALSE",
  )
  match live_col {
    Some(lc) =>
      if live_states.length() > 0 {
        buf.write_string(" AND _lv.\{quote_pg_ident(lc)} IN (")
        for i = 0; i < live_states.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(quote_pg_literal(live_states[i]))
        }
        buf.write_string(")")
      } else {
        buf.write_string(" AND FALSE")
      }
    None => ()
  }
  buf.write_string(") END)")
  buf.to_string()
}

///|
/// Compiles a closed `@ontology.PolicyExpr` to a Kleene 3VL PostgreSQL 18 SQL
/// boolean expression (`TRUE` / `FALSE` / `NULL::boolean`).
///
/// Shared as the single authoritative policy compiler across read-side `Engine::query`,
/// `LEFT JOIN` / `RelExists` / `VisibleOr` pushdown, write-side `OutcomeSpec::Projected`,
/// and write-side `enforce_caller_policy_in_tx`.
///
/// `PolicyExpr::OnlyBy(col)` compiles to pure equality `qual_col = slot` when bound or
/// `NULL::boolean` when unmapped/missing so `NOT(OnlyBy(...))` preserves Kleene `UNKNOWN`
/// and fails closed under top-level `WHERE` / `IS TRUE` evaluation.
pub fn compile_policy_expr_sql(
  pol : @ontology.PolicyExpr,
  table_alias~ : String = "t",
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  param_slots~ : Map[String, String] = Map([]),
  join_chains~ : Map[String, Array[String]] = Map([]),
  join_entities~ : Map[String, String] = Map([]),
  fk_targets~ : Map[@ontology.ColRef, String] = Map([]),
  subject_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
) -> String {
  match pol {
    @ontology.PolicyExpr::AllowAll => "TRUE"
    @ontology.PolicyExpr::DenyAll => "FALSE"
    @ontology.PolicyExpr::Predicate(expr) =>
      compile_query_predicate_sql(
        expr, table_alias, col_types, param_slots, join_chains, join_entities, true,
      )
    @ontology.PolicyExpr::OnlyBy(col~) => {
      let resolved_param : String? = match onlyby_param_map.get(col) {
        Some(p) => Some(p)
        None => if strict_onlyby_map { None } else { Some(col) }
      }
      match resolved_param {
        Some(pname) =>
          match param_slots.get(pname) {
            Some(slot) => "(\{qual_col(table_alias, col)} = \{slot})"
            None => "NULL::boolean"
          }
        None => "NULL::boolean"
      }
    }
    @ontology.PolicyExpr::OnlyToExclude => "NULL::boolean"
    @ontology.PolicyExpr::And(a, b) => {
      let sa = compile_policy_expr_sql(
        a,
        table_alias~,
        col_types~,
        param_slots~,
        join_chains~,
        join_entities~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      let sb = compile_policy_expr_sql(
        b,
        table_alias~,
        col_types~,
        param_slots~,
        join_chains~,
        join_entities~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      "((\{sa}) AND (\{sb}))"
    }
    @ontology.PolicyExpr::Or(a, b) => {
      let sa = compile_policy_expr_sql(
        a,
        table_alias~,
        col_types~,
        param_slots~,
        join_chains~,
        join_entities~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      let sb = compile_policy_expr_sql(
        b,
        table_alias~,
        col_types~,
        param_slots~,
        join_chains~,
        join_entities~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      "((\{sa}) OR (\{sb}))"
    }
    @ontology.PolicyExpr::Not(inner) => {
      let si = compile_policy_expr_sql(
        inner,
        table_alias~,
        col_types~,
        param_slots~,
        join_chains~,
        join_entities~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      "(NOT (\{si}))"
    }
    @ontology.PolicyExpr::Has(entity~, predicate~) => {
      let tbl = quote_pg_ident(entity)
      let inner = compile_policy_expr_sql(
        predicate,
        table_alias="_hp",
        col_types~,
        param_slots~,
        fk_targets~,
        subject_entities~,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
      let exists_sql = "EXISTS (SELECT 1 FROM \{tbl} AS _hp WHERE (\{inner}) IS TRUE)"
      if policy_expr_references_caller(
          predicate,
          onlyby_param_map~,
          strict_onlyby_map~,
        ) {
        match param_slots.get("__caller_id") {
          Some(caller_slot) =>
            "(CASE WHEN \{exists_sql} THEN TRUE WHEN (\{caller_slot}) IS NULL THEN NULL::boolean ELSE FALSE END)"
          None => "(CASE WHEN \{exists_sql} THEN TRUE ELSE NULL::boolean END)"
        }
      } else {
        exists_sql
      }
    }
    @ontology.PolicyExpr::IsLive(subject_expr~, ..) => {
      let s = compile_expr_sql(
        subject_expr,
        table_alias~,
        col_types~,
        param_slots~,
      )
      match subject_expr {
        @ontology.Expr::TargetCol(entity~, col~) =>
          match fk_targets.get(@ontology.ColRef::new(entity, col)) {
            Some(tgt_ent) =>
              compile_is_live_exists_sql(
                tgt_ent,
                s,
                None,
                ReadOnlyArray::from_array([]),
              )
            None => "NULL::boolean"
          }
        @ontology.Expr::CallerId =>
          // `DEF-C40-04` + Plan 2A: Fail-Closed (`NULL::boolean` so `NOT(IsLive)` stays UNKNOWN)
          if subject_entities.length() == 1 {
            compile_is_live_exists_sql(
              subject_entities[0],
              s,
              None,
              ReadOnlyArray::from_array([]),
            )
          } else {
            "NULL::boolean"
          }
        _ => "NULL::boolean"
      }
    }
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity~,
      subject_expr~,
      live_col~,
      live_states~,
    ) => {
      let s = compile_expr_sql(
        subject_expr,
        table_alias~,
        col_types~,
        param_slots~,
      )
      compile_is_live_exists_sql(subject_entity, s, live_col, live_states)
    }
  }
}

///|
/// Returns `true` iff `q` is a pure scalar `CountAll` aggregate query (no row projections,
/// no `GROUP BY`, no `Nearest`, and every aggregate is `CountAll`). Only such queries may
/// authorize visibility via `PolicyMode::CountOnly`.
fn query_is_scalar_count_all(q : @ontology.QuerySpec) -> Bool {
  if q.aggregates.length() == 0 ||
    q.projections.length() > 0 ||
    q.join_projections.length() > 0 ||
    q.computed_projections.length() > 0 ||
    q.group_by.length() > 0 ||
    q.nearest is Some(_) {
    return false
  }
  for agg in q.aggregates {
    match agg.op {
      @ontology.QueryAggOp::CountAll => ()
      _ => return false
    }
  }
  true
}

///|
priv enum VisibleOrColStatus {
  AlwaysFalse
  AlwaysTrue
  ExclOnly
  PositivePolicies(Array[@ontology.PolicySpec])
}

///|
/// Mirrors `build_visible_or_conds` 1-to-1 to classify each non-secret column of `entity`
/// into whether its `VisibleOr` guard emits `"FALSE"`, `"TRUE"`, `OnlyToExclude`-only, or a
/// concrete subset of `Allow`/`OnlyBy` policies (eliminating PG `08P01` over-allocation and
/// `42P02` under-allocation across all query shapes).
fn classify_entity_visible_or_cols(
  policies : ReadOnlyArray[@ontology.PolicySpec],
  entity_spec : @ontology.EntitySpec?,
) -> Map[String, VisibleOrColStatus] {
  let out : Map[String, VisibleOrColStatus] = Map([])
  let mut any_shows_restriction = false
  let mut has_excl = false
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
        if pol.shows_cols.length() > 0 {
          any_shows_restriction = true
        }
      @ontology.PolicyMode::CountOnly => any_shows_restriction = true
      @ontology.PolicyMode::OnlyToExclude => has_excl = true
    }
  }
  let secret_cols : Map[String, Bool] = Map([])
  let cols_to_check : Array[String] = ["id", "_version"]
  match entity_spec {
    Some(spec) =>
      for c in spec.columns() {
        cols_to_check.push(c.name)
        match c.sensitivity {
          @ontology.FieldSensitivity::Secret
          | @ontology.FieldSensitivity::SecretPersonal(..) =>
            secret_cols[c.name] = true
          @ontology.FieldSensitivity::Public
          | @ontology.FieldSensitivity::Personal(..) => ()
        }
      }
    None => ()
  }
  if !any_shows_restriction {
    let base_st = if has_excl {
      VisibleOrColStatus::ExclOnly
    } else {
      VisibleOrColStatus::AlwaysTrue
    }
    for col_name in cols_to_check {
      out[col_name] = if secret_cols.contains(col_name) {
        VisibleOrColStatus::AlwaysFalse
      } else {
        base_st
      }
    }
    return out
  }
  for col_name in cols_to_check {
    if secret_cols.contains(col_name) {
      out[col_name] = VisibleOrColStatus::AlwaysFalse
      continue
    }
    let granting : Array[@ontology.PolicySpec] = []
    let mut unconditional = false
    for pol in policies {
      let grants_col = match pol.mode {
        @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
          if col_name == "id" || pol.shows_cols.length() == 0 {
            true
          } else {
            let mut found = false
            for sc in pol.shows_cols {
              if sc == col_name {
                found = true
                break
              }
            }
            found
          }
        @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
          false
      }
      if !grants_col {
        continue
      }
      match pol.mode {
        @ontology.PolicyMode::Allow =>
          if pol.predicate == @ontology.PolicyExpr::AllowAll {
            unconditional = true
          } else {
            granting.push(pol)
          }
        @ontology.PolicyMode::OnlyBy(..) => granting.push(pol)
        @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
          ()
      }
    }
    if !unconditional && granting.length() == 0 {
      out[col_name] = VisibleOrColStatus::AlwaysFalse
    } else if unconditional {
      out[col_name] = if has_excl {
        VisibleOrColStatus::ExclOnly
      } else {
        VisibleOrColStatus::AlwaysTrue
      }
    } else if !has_excl &&
      granting.length() == 1 &&
      granting[0].mode == @ontology.PolicyMode::Allow &&
      granting[0].predicate == @ontology.PolicyExpr::DenyAll {
      // `build_visible_or_conds` emits literally `"FALSE"` when the sole granting policy
      // is `Allow(DenyAll)` and no `OnlyToExclude` conjunct is appended, triggering
      // `forced_false` short-circuit in `compile_query_expr_3vl_sql`.
      out[col_name] = VisibleOrColStatus::AlwaysFalse
    } else {
      out[col_name] = VisibleOrColStatus::PositivePolicies(granting)
    }
  }
  out
}

///|
fn expr_has_join_col(expr : @ontology.Expr) -> Bool {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  collect_join_aliases_in_expr(expr, seen, out)
  out.length() > 0
}

///|
/// Mirrors `compile_query_expr_3vl_sql`'s `VisibleOr` evaluation (including single-node
/// `forced_false` and `conds.length() == 0` short-circuits) to collect ONLY the `(entity, col)`
/// and `(join_alias, col)` entries whose `visible_or_conds` / `join_visible_or_conds` SQL
/// expressions will actually be emitted into the final query SQL.
fn collect_active_visible_or_cols(
  expr : @ontology.Expr,
  root_entity : String,
  root_status : Map[String, VisibleOrColStatus],
  join_statuses : Map[String, Map[String, VisibleOrColStatus]],
  is_filter_context : Bool,
  out_root_cols : Map[String, Bool],
  out_join_cols : Map[(String, String), Bool],
) -> Unit {
  match expr {
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let ref_cols : Array[@ontology.ColRef] = []
      let ref_joins : Array[(String, String)] = []
      collect_visible_or_refs(col_expr, ref_cols, ref_joins)
      if ref_cols.length() == 0 && ref_joins.length() == 0 {
        collect_active_visible_or_cols(
          col_expr, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
          out_join_cols,
        )
      } else {
        let mut forced_false = false
        let mut has_conds = false
        for cr in ref_cols {
          let st_opt = if cr.entity == root_entity {
            root_status.get(cr.col)
          } else {
            None
          }
          match st_opt {
            Some(VisibleOrColStatus::AlwaysTrue) => ()
            Some(VisibleOrColStatus::AlwaysFalse) | None => forced_false = true
            Some(VisibleOrColStatus::ExclOnly)
            | Some(VisibleOrColStatus::PositivePolicies(_)) => has_conds = true
          }
        }
        for jr in ref_joins {
          // `compile_query_expr_3vl_sql` always pushes `("j"."id" IS NOT NULL)` into `conds`.
          has_conds = true
          let st_opt = match join_statuses.get(jr.0) {
            Some(jm) => jm.get(jr.1)
            None => None
          }
          match st_opt {
            Some(VisibleOrColStatus::AlwaysTrue) => ()
            Some(VisibleOrColStatus::AlwaysFalse) | None => forced_false = true
            Some(VisibleOrColStatus::ExclOnly)
            | Some(VisibleOrColStatus::PositivePolicies(_)) => has_conds = true
          }
        }
        if forced_false {
          collect_active_visible_or_cols(
            fallback, root_entity, root_status, join_statuses, is_filter_context,
            out_root_cols, out_join_cols,
          )
          if is_filter_context && expr_has_join_col(col_expr) {
            collect_active_visible_or_in_witness(
              col_expr, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
            )
          }
        } else if !has_conds {
          collect_active_visible_or_cols(
            col_expr, root_entity, root_status, join_statuses, is_filter_context,
            out_root_cols, out_join_cols,
          )
        } else {
          for cr in ref_cols {
            if cr.entity == root_entity {
              out_root_cols[cr.col] = true
            }
          }
          for jr in ref_joins {
            out_join_cols[jr] = true
          }
          collect_active_visible_or_cols(
            col_expr, root_entity, root_status, join_statuses, is_filter_context,
            out_root_cols, out_join_cols,
          )
          collect_active_visible_or_cols(
            fallback, root_entity, root_status, join_statuses, is_filter_context,
            out_root_cols, out_join_cols,
          )
        }
      }
    }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      collect_active_visible_or_cols(
        row_id_expr, root_entity, root_status, join_statuses, is_filter_context,
        out_root_cols, out_join_cols,
      )
    @ontology.Expr::Unary(_, inner) =>
      collect_active_visible_or_cols(
        inner, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    @ontology.Expr::Binary(_, l, r) => {
      collect_active_visible_or_cols(
        l, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
      collect_active_visible_or_cols(
        r, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_active_visible_or_cols(
        cond, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
      collect_active_visible_or_cols(
        then_expr, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
      collect_active_visible_or_cols(
        else_expr, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_active_visible_or_cols(
        lhs, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
      collect_active_visible_or_cols(
        rhs, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    }
    @ontology.Expr::JsonObject(fields~) =>
      for pair in fields {
        collect_active_visible_or_cols(
          pair.1,
          root_entity,
          root_status,
          join_statuses,
          is_filter_context,
          out_root_cols,
          out_join_cols,
        )
      }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      collect_active_visible_or_cols(
        inner, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      collect_active_visible_or_cols(
        inner, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
      collect_active_visible_or_cols(
        prefix, root_entity, root_status, join_statuses, is_filter_context, out_root_cols,
        out_join_cols,
      )
    }
    _ => ()
  }
}

///|
/// Mirrors `build_branch_aware_join_witness_sql` for the rare case where a `forced_false`
/// `VisibleOr` in filter context wraps a join-referencing `And`/`Or`/`Coalesce`/`IfElse`
/// that contains a nested `VisibleOr`.
fn collect_active_visible_or_in_witness(
  expr : @ontology.Expr,
  root_entity : String,
  root_status : Map[String, VisibleOrColStatus],
  join_statuses : Map[String, Map[String, VisibleOrColStatus]],
  out_root_cols : Map[String, Bool],
  out_join_cols : Map[(String, String), Bool],
) -> Unit {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r)
    | @ontology.Expr::Binary(@ontology.BinaryOp::Or, l, r) => {
      let hl = expr_has_join_col(l)
      let hr = expr_has_join_col(r)
      if hl {
        collect_active_visible_or_in_witness(
          l, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
      }
      if hr {
        collect_active_visible_or_in_witness(
          r, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
      }
      if !hl && hr {
        collect_active_visible_or_cols(
          l, root_entity, root_status, join_statuses, true, out_root_cols, out_join_cols,
        )
      } else if hl && !hr {
        collect_active_visible_or_cols(
          r, root_entity, root_status, join_statuses, true, out_root_cols, out_join_cols,
        )
      }
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) => {
      let hl = expr_has_join_col(l)
      let hr = expr_has_join_col(r)
      if hl {
        collect_active_visible_or_in_witness(
          l, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
      }
      if hr {
        collect_active_visible_or_in_witness(
          r, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
        collect_active_visible_or_cols(
          l, root_entity, root_status, join_statuses, true, out_root_cols, out_join_cols,
        )
      }
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      if expr_has_join_col(cond) {
        collect_active_visible_or_in_witness(
          cond, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
      }
      if expr_has_join_col(then_expr) || expr_has_join_col(else_expr) {
        collect_active_visible_or_cols(
          cond, root_entity, root_status, join_statuses, true, out_root_cols, out_join_cols,
        )
        collect_active_visible_or_in_witness(
          then_expr, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
        collect_active_visible_or_in_witness(
          else_expr, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
        )
      }
    }
    @ontology.Expr::Unary(_, inner)
    | @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      collect_active_visible_or_in_witness(
        inner, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
      )
    @ontology.Expr::Binary(_, l, r)
    | @ontology.Expr::RoundDiv(lhs=l, rhs=r, ..)
    | @ontology.Expr::StartsWith(expr=l, prefix=r) => {
      collect_active_visible_or_in_witness(
        l, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
      )
      collect_active_visible_or_in_witness(
        r, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_active_visible_or_in_witness(
        col_expr, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
      )
      collect_active_visible_or_in_witness(
        fallback, root_entity, root_status, join_statuses, out_root_cols, out_join_cols,
      )
    }
    @ontology.Expr::JsonObject(fields~) =>
      for pair in fields {
        collect_active_visible_or_in_witness(
          pair.1,
          root_entity,
          root_status,
          join_statuses,
          out_root_cols,
          out_join_cols,
        )
      }
    _ => ()
  }
}

///|
/// Returns the subset of `policies` whose predicates will actually be emitted into SQL
/// by `compile_entity_policies_sql(..., is_count_query~)`.
/// Callers MUST use this exact set when allocating/binding SQL parameter slots so
/// PostgreSQL never receives unused `$N` parameters (`08P01`) when `CountOnly` policies
/// are excluded on row-returning queries or an unconditional allow short-circuits the disjunction.
pub fn effective_where_policies(
  policies : ReadOnlyArray[@ontology.PolicySpec],
  is_count_query~ : Bool = false,
) -> ReadOnlyArray[@ontology.PolicySpec] {
  let mut has_unconditional_allow = false
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::Allow =>
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
          break
        }
      @ontology.PolicyMode::CountOnly =>
        if is_count_query && pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
          break
        }
      @ontology.PolicyMode::OnlyBy(..) | @ontology.PolicyMode::OnlyToExclude =>
        ()
    }
  }
  let out : Array[@ontology.PolicySpec] = []
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::OnlyToExclude => out.push(pol)
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
        if !has_unconditional_allow {
          out.push(pol)
        }
      @ontology.PolicyMode::CountOnly =>
        if is_count_query && !has_unconditional_allow {
          out.push(pol)
        }
    }
  }
  ReadOnlyArray::from_array(out)
}

///|
/// Returns the exact subset of `policies` whose predicates will be emitted into SQL
/// (union of `effective_where_policies` and ONLY the `Allow`/`OnlyBy` policies actually
/// emitted by `build_visible_or_conds` for columns in `active_visible_or_cols`).
fn effective_policies_for_query_slots_by_cols(
  policies : ReadOnlyArray[@ontology.PolicySpec],
  col_status : Map[String, VisibleOrColStatus],
  active_visible_or_cols : Map[String, Bool],
  is_count_query~ : Bool = false,
) -> Array[@ontology.PolicySpec] {
  let eff_where = effective_where_policies(policies, is_count_query~)
  let out : Array[@ontology.PolicySpec] = []
  let seen : Map[String, Bool] = Map([])
  for p in eff_where {
    out.push(p)
    seen[p.name] = true
  }
  for col_name, _ in active_visible_or_cols {
    match col_status.get(col_name) {
      Some(VisibleOrColStatus::PositivePolicies(pols)) =>
        for p in pols {
          if !seen.contains(p.name) {
            out.push(p)
            seen[p.name] = true
          }
        }
      _ => ()
    }
  }
  out
}

///|
/// Compiles all applicable `PolicySpec`s on an entity into a single index-friendly
/// PostgreSQL `WHERE` predicate (disjunctive `OR` across Allow/OnlyBy policies,
/// conjunctive `AND NOT COALESCE(..., FALSE)` across `OnlyToExclude` policies).
/// `PolicyMode::CountOnly` policies ONLY grant visibility when `is_count_query=true`;
/// on row-returning queries (`is_count_query=false`) they never bypass `Allow`/`OnlyBy`
/// row restrictions and fail closed (`FALSE`) if no positive row policy grants access.
/// Shared between read-side `Engine::query`, `LEFT JOIN` pushdown, and write-side `OutcomeSpec::Projected`.
pub fn compile_entity_policies_sql(
  policies : ReadOnlyArray[@ontology.PolicySpec],
  table_alias~ : String = "t",
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  param_slots~ : Map[String, String] = Map([]),
  fk_targets~ : Map[@ontology.ColRef, String] = Map([]),
  subject_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
  is_count_query~ : Bool = false,
) -> String? {
  let allow_parts : Array[String] = []
  let excl_parts : Array[String] = []
  let mut has_positive_policy = false
  let mut has_unconditional_allow = false

  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::Allow => {
        has_positive_policy = true
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
        } else {
          allow_parts.push(
            compile_policy_expr_sql(
              pol.predicate,
              table_alias~,
              col_types~,
              param_slots~,
              fk_targets~,
              subject_entities~,
              onlyby_param_map~,
              strict_onlyby_map~,
            ),
          )
        }
      }
      @ontology.PolicyMode::OnlyBy(col~) => {
        has_positive_policy = true
        let by_eq = compile_policy_expr_sql(
          @ontology.PolicyExpr::OnlyBy(col~),
          table_alias~,
          col_types~,
          param_slots~,
          fk_targets~,
          subject_entities~,
          onlyby_param_map~,
          strict_onlyby_map~,
        )
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          allow_parts.push(by_eq)
        } else {
          let extra = compile_policy_expr_sql(
            pol.predicate,
            table_alias~,
            col_types~,
            param_slots~,
            fk_targets~,
            subject_entities~,
            onlyby_param_map~,
            strict_onlyby_map~,
          )
          allow_parts.push("(\{by_eq} AND \{extra})")
        }
      }
      @ontology.PolicyMode::OnlyToExclude => {
        let ex = compile_policy_expr_sql(
          pol.predicate,
          table_alias~,
          col_types~,
          param_slots~,
          fk_targets~,
          subject_entities~,
          onlyby_param_map~,
          strict_onlyby_map~,
        )
        excl_parts.push("(NOT COALESCE((\{ex}), FALSE))")
      }
      @ontology.PolicyMode::CountOnly => {
        has_positive_policy = true
        if is_count_query {
          if pol.predicate != @ontology.PolicyExpr::AllowAll {
            allow_parts.push(
              compile_policy_expr_sql(
                pol.predicate,
                table_alias~,
                col_types~,
                param_slots~,
                fk_targets~,
                subject_entities~,
                onlyby_param_map~,
                strict_onlyby_map~,
              ),
            )
          } else {
            has_unconditional_allow = true
          }
        }
      }
    }
  }

  let conjuncts : Array[String] = []
  if has_positive_policy && !has_unconditional_allow {
    if allow_parts.length() == 0 {
      conjuncts.push("FALSE")
    } else if allow_parts.length() == 1 {
      conjuncts.push(allow_parts[0])
    } else {
      let buf = StringBuilder()
      buf.write_char('(')
      for i = 0; i < allow_parts.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(" OR ")
        }
        buf.write_string(allow_parts[i])
      }
      buf.write_char(')')
      conjuncts.push(buf.to_string())
    }
  }
  for ex in excl_parts {
    conjuncts.push(ex)
  }
  if conjuncts.length() == 0 {
    None
  } else if conjuncts.length() == 1 {
    Some(conjuncts[0])
  } else {
    let buf = StringBuilder()
    for i = 0; i < conjuncts.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(" AND ")
      }
      buf.write_string(conjuncts[i])
    }
    Some(buf.to_string())
  }
}

///|
/// Builds `LEFT JOIN` clauses with target-entity row-policy pushdown into each `ON` clause
/// (`DEF-C40-02`) so unauthorized target rows evaluate to NULL and remain indistinguishable from
/// absent rows while leaving unrestricted joins and 3VL witnesses untouched.
fn build_left_joins_sql(
  plan : @plan.CompiledPlan,
  joins : ReadOnlyArray[@ontology.QueryJoinHop],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  fk_targets : Map[@ontology.ColRef, String],
  subject_entities : ReadOnlyArray[String],
) -> String {
  if joins.length() == 0 {
    return ""
  }
  let buf = StringBuilder()
  for hop in joins {
    let from_a = if hop.from_alias == "" || hop.from_alias == "t" {
      "t"
    } else {
      quote_pg_ident(hop.from_alias)
    }
    let to_a = quote_pg_ident(hop.join_alias)
    let tgt = quote_pg_ident(hop.target_entity)
    buf.write_string(
      " LEFT JOIN \{tgt} AS \{to_a} ON \{from_a}.\{quote_pg_ident(hop.from_fk_col)} = \{to_a}.\{quote_pg_ident(hop.target_ref_col)}",
    )
    let tgt_pols : Array[@ontology.PolicySpec] = []
    for p in plan.policies() {
      if p.entity == hop.target_entity {
        tgt_pols.push(p)
      }
    }
    if tgt_pols.length() > 0 {
      match
        compile_entity_policies_sql(
          ReadOnlyArray::from_array(tgt_pols),
          table_alias=to_a,
          col_types~,
          param_slots~,
          fk_targets~,
          subject_entities~,
          strict_onlyby_map=true,
        ) {
        Some(pol_sql) => buf.write_string(" AND (\{pol_sql})")
        None => ()
      }
    }
  }
  buf.to_string()
}

///|
fn col_is_text_type(
  entity : String,
  col : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Bool {
  if col == "id" {
    true
  } else {
    match col_types.get(@ontology.ColRef::new(entity, col)) {
      Some(@ontology.ColumnValueType::Text) => true
      _ => false
    }
  }
}

///|
fn format_order_col_expr(
  alias_prefix : String,
  col_sql_name : String,
  is_text : Bool,
  dir : @ontology.SortDir,
) -> String {
  let q = quote_pg_ident(col_sql_name)
  let base = if alias_prefix.length() > 0 { "\{alias_prefix}.\{q}" } else { q }
  let coll = if is_text { " COLLATE \"C\"" } else { "" }
  let d = match dir {
    @ontology.SortDir::AscNullsFirst => "ASC NULLS FIRST"
    @ontology.SortDir::DescNullsLast => "DESC NULLS LAST"
  }
  "\{base}\{coll} \{d}"
}

///|
/// Builds per-column policy authorization predicates for `Expr::VisibleOr(col_expr, fallback)`
/// (`D-09.2` Q2, `DEF-C41-01`). Explicitly populates EVERY non-Secret column of `entity`
/// (including `"id"`, `"_version"`, and unrestricted entities without `shows_cols` policies) so
/// `compile_expr_sql` can enforce strict Fail-Closed semantics for any missing map key.
fn build_visible_or_conds(
  entity : String,
  policies : ReadOnlyArray[@ontology.PolicySpec],
  entity_spec : @ontology.EntitySpec?,
  table_alias : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  fk_targets : Map[@ontology.ColRef, String],
  subject_entities : ReadOnlyArray[String],
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
) -> Map[@ontology.ColRef, String] {
  let out : Map[@ontology.ColRef, String] = Map([])
  let mut any_shows_restriction = false
  let mut has_allow_or_onlyby = false
  let mut has_count_only = false
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) => {
        has_allow_or_onlyby = true
        if pol.shows_cols.length() > 0 {
          any_shows_restriction = true
        }
      }
      @ontology.PolicyMode::CountOnly => {
        has_count_only = true
        any_shows_restriction = true
      }
      @ontology.PolicyMode::OnlyToExclude => ()
    }
  }
  let excl_parts : Array[String] = []
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::OnlyToExclude => {
        let ex = compile_policy_expr_sql(
          pol.predicate,
          table_alias~,
          col_types~,
          param_slots~,
          fk_targets~,
          subject_entities~,
          onlyby_param_map~,
          strict_onlyby_map~,
        )
        excl_parts.push("(NOT COALESCE((\{ex}), FALSE))")
      }
      _ => ()
    }
  }
  let secret_cols : Map[String, Bool] = Map([])
  let cols_to_check : Array[String] = ["id", "_version"]
  match entity_spec {
    Some(spec) =>
      for c in spec.columns() {
        cols_to_check.push(c.name)
        match c.sensitivity {
          @ontology.FieldSensitivity::Secret
          | @ontology.FieldSensitivity::SecretPersonal(..) =>
            secret_cols[c.name] = true
          @ontology.FieldSensitivity::Public
          | @ontology.FieldSensitivity::Personal(..) => ()
        }
      }
    None => ()
  }
  if !any_shows_restriction {
    // No `shows_cols` or `CountOnly` restriction: every non-Secret column is authorized
    // whenever `OnlyToExclude` exclusions do not exclude the row.
    let base_ok = if excl_parts.length() == 0 {
      "TRUE"
    } else if excl_parts.length() == 1 {
      excl_parts[0]
    } else {
      let abuf = StringBuilder()
      for i = 0; i < excl_parts.length(); i = i + 1 {
        if i > 0 {
          abuf.write_string(" AND ")
        }
        abuf.write_string(excl_parts[i])
      }
      abuf.to_string()
    }
    for col_name in cols_to_check {
      let cr = @ontology.ColRef::new(entity, col_name)
      out[cr] = if secret_cols.contains(col_name) { "FALSE" } else { base_ok }
    }
    return out
  }
  let _ = (has_allow_or_onlyby, has_count_only)
  for col_name in cols_to_check {
    let cr = @ontology.ColRef::new(entity, col_name)
    if secret_cols.contains(col_name) {
      out[cr] = "FALSE"
      continue
    }
    let branch_conds : Array[String] = []
    let mut unconditional = false
    for pol in policies {
      let grants_col = match pol.mode {
        @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
          if col_name == "id" || pol.shows_cols.length() == 0 {
            true
          } else {
            let mut found = false
            for sc in pol.shows_cols {
              if sc == col_name {
                found = true
                break
              }
            }
            found
          }
        @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
          false
      }
      if !grants_col {
        continue
      }
      match pol.mode {
        @ontology.PolicyMode::Allow =>
          if pol.predicate == @ontology.PolicyExpr::AllowAll {
            unconditional = true
          } else {
            branch_conds.push(
              compile_policy_expr_sql(
                pol.predicate,
                table_alias~,
                col_types~,
                param_slots~,
                fk_targets~,
                subject_entities~,
                onlyby_param_map~,
                strict_onlyby_map~,
              ),
            )
          }
        @ontology.PolicyMode::OnlyBy(col~) => {
          let by_eq = compile_policy_expr_sql(
            @ontology.PolicyExpr::OnlyBy(col~),
            table_alias~,
            col_types~,
            param_slots~,
            fk_targets~,
            subject_entities~,
            onlyby_param_map~,
            strict_onlyby_map~,
          )
          if pol.predicate == @ontology.PolicyExpr::AllowAll {
            branch_conds.push(by_eq)
          } else {
            let extra = compile_policy_expr_sql(
              pol.predicate,
              table_alias~,
              col_types~,
              param_slots~,
              fk_targets~,
              subject_entities~,
              onlyby_param_map~,
              strict_onlyby_map~,
            )
            branch_conds.push("(\{by_eq} AND \{extra})")
          }
        }
        @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
          ()
      }
    }
    let cr = @ontology.ColRef::new(entity, col_name)
    if !unconditional && branch_conds.length() == 0 {
      out[cr] = "FALSE"
    } else {
      let parts : Array[String] = []
      if !unconditional {
        if branch_conds.length() == 1 {
          parts.push(branch_conds[0])
        } else {
          let obuf = StringBuilder()
          obuf.write_char('(')
          for i = 0; i < branch_conds.length(); i = i + 1 {
            if i > 0 {
              obuf.write_string(" OR ")
            }
            obuf.write_string(branch_conds[i])
          }
          obuf.write_char(')')
          parts.push(obuf.to_string())
        }
      }
      for ex in excl_parts {
        parts.push(ex)
      }
      if parts.length() == 0 {
        out[cr] = "TRUE"
      } else if parts.length() == 1 {
        out[cr] = parts[0]
      } else {
        let abuf = StringBuilder()
        for i = 0; i < parts.length(); i = i + 1 {
          if i > 0 {
            abuf.write_string(" AND ")
          }
          abuf.write_string(parts[i])
        }
        out[cr] = abuf.to_string()
      }
    }
  }
  out
}

///|
/// Builds the projected output column list (always starting with `"id"` if not already listed
/// for non-GROUP-BY row queries) and returns `(inner_select_sql, outer_select_sql, output_col_names)`.
fn build_row_projection_clauses(
  q : @ontology.QuerySpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  join_chains : Map[String, Array[String]],
  join_entities : Map[String, String],
  visible_or_conds : Map[@ontology.ColRef, String],
  join_visible_or_conds : Map[(String, String), String],
) -> (String, String, Array[String]) {
  let inner_parts : Array[String] = []
  let outer_parts : Array[String] = []
  let out_names : Array[String] = []
  let seen_out : Map[String, Bool] = Map([])

  // Always include root `"id"` first if not already projected
  let mut has_id = false
  for p in q.projections {
    if p.col() == "id" {
      has_id = true
      break
    }
  }
  if !has_id {
    inner_parts.push("t.\"id\" AS \"id\"")
    outer_parts.push("\"id\"")
    out_names.push("id")
    seen_out["id"] = true
  }

  for p in q.projections {
    let cname = p.col()
    if !seen_out.contains(cname) {
      seen_out[cname] = true
      let qc = quote_pg_ident(cname)
      inner_parts.push("t.\{qc} AS \{qc}")
      outer_parts.push(qc)
      out_names.push(cname)
    }
  }

  for jp in q.join_projections {
    let (jalias, jcol, out_alias) = jp
    if !seen_out.contains(out_alias) {
      seen_out[out_alias] = true
      let qa = quote_pg_ident(out_alias)
      inner_parts.push(
        "\{quote_pg_ident(jalias)}.\{quote_pg_ident(jcol)} AS \{qa}",
      )
      outer_parts.push(qa)
      out_names.push(out_alias)
    }
  }

  for cp in q.computed_projections {
    let (out_alias, expr) = cp
    if !seen_out.contains(out_alias) {
      seen_out[out_alias] = true
      let qa = quote_pg_ident(out_alias)
      let esql = compile_query_expr_3vl_sql(
        expr,
        "t",
        col_types,
        param_slots,
        join_chains,
        join_entities,
        true,
        false,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      inner_parts.push("(\{esql}) AS \{qa}")
      outer_parts.push(qa)
      out_names.push(out_alias)
    }
  }

  let ibuf = StringBuilder()
  for i = 0; i < inner_parts.length(); i = i + 1 {
    if i > 0 {
      ibuf.write_string(", ")
    }
    ibuf.write_string(inner_parts[i])
  }
  let obuf = StringBuilder()
  for i = 0; i < outer_parts.length(); i = i + 1 {
    if i > 0 {
      obuf.write_string(", ")
    }
    obuf.write_string(outer_parts[i])
  }
  (ibuf.to_string(), obuf.to_string(), out_names)
}

///|
fn compile_rel_filter_sql(
  plan : @plan.CompiledPlan,
  rf : @ontology.QueryRelFilter,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
  fk_targets : Map[@ontology.ColRef, String],
  subject_entities : ReadOnlyArray[String],
  root_visible_or_conds : Map[@ontology.ColRef, String],
  join_visible_or_conds : Map[(String, String), String],
  join_chains : Map[String, Array[String]],
  join_entities : Map[String, String],
) -> String {
  let (t_ent, t_fk, r_ref, pred_opt) = match rf {
    @ontology.QueryRelFilter::RelExists(
      target_entity~,
      target_fk_col~,
      root_ref_col~,
      predicate~,
    ) => (target_entity, target_fk_col, root_ref_col, predicate)
    @ontology.QueryRelFilter::RelCountCmp(
      target_entity~,
      target_fk_col~,
      root_ref_col~,
      predicate~,
      ..
    ) => (target_entity, target_fk_col, root_ref_col, predicate)
  }
  let rel_pols : Array[@ontology.PolicySpec] = []
  for p in plan.policies() {
    if p.entity == t_ent {
      rel_pols.push(p)
    }
  }
  let rel_pols_ro = ReadOnlyArray::from_array(rel_pols)
  let rel_where : Array[String] = [
    "_rel.\{quote_pg_ident(t_fk)} = t.\{quote_pg_ident(r_ref)}",
  ]
  match
    compile_entity_policies_sql(
      rel_pols_ro,
      table_alias="_rel",
      col_types~,
      param_slots~,
      fk_targets~,
      subject_entities~,
      strict_onlyby_map=true,
    ) {
    Some(psql) => rel_where.push(psql)
    None => ()
  }
  match pred_opt {
    Some(pred) => {
      // `DEF-C41-01`: Build real policy-aware `VisibleOr` conditions for `t_ent` on alias `"_rel"`
      let rel_vo_conds = build_visible_or_conds(
        t_ent,
        rel_pols_ro,
        plan.entity(t_ent),
        "_rel",
        col_types,
        param_slots,
        fk_targets,
        subject_entities,
        strict_onlyby_map=true,
      )
      rel_where.push(
        compile_query_predicate_sql(
          pred,
          "_rel",
          col_types,
          param_slots,
          Map([]),
          Map([]),
          true,
          visible_or_conds=rel_vo_conds,
        ),
      )
    }
    None => ()
  }
  let wbuf = StringBuilder()
  for i = 0; i < rel_where.length(); i = i + 1 {
    if i > 0 {
      wbuf.write_string(" AND ")
    }
    wbuf.write_string(rel_where[i])
  }
  let rtbl = quote_pg_ident(t_ent)
  match rf {
    @ontology.QueryRelFilter::RelExists(..) =>
      "EXISTS (SELECT 1 FROM \{rtbl} AS _rel WHERE \{wbuf.to_string()})"
    @ontology.QueryRelFilter::RelCountCmp(op~, rhs~, ..) => {
      let rhs_sql = compile_query_expr_3vl_sql(
        rhs,
        "t",
        col_types,
        param_slots,
        join_chains,
        join_entities,
        true,
        true,
        visible_or_conds=root_visible_or_conds,
        join_visible_or_conds~,
      )
      let cmp_op = match op {
        @ontology.BinaryOp::Eq => "="
        @ontology.BinaryOp::Neq => "<>"
        @ontology.BinaryOp::Lt => "<"
        @ontology.BinaryOp::Lte => "<="
        @ontology.BinaryOp::Gt => ">"
        @ontology.BinaryOp::Gte => ">="
        _ => "="
      }
      "((SELECT COUNT(*) FROM \{rtbl} AS _rel WHERE \{wbuf.to_string()}) \{cmp_op} (\{rhs_sql}))"
    }
  }
}

///|
/// Compiles a read-only `QuerySpec` + `CompiledQueryPlan` into a single parameterized
/// PostgreSQL 18 `WITH ... SELECT` statement (`D-07.1..2`, `D-09.2` Q1..Q13):
/// - `ReadQueryGroupBy` when `group_by` or `aggregates` is non-empty
/// - `ReadQueryNearestExact` (Mode A) or `ReadQueryNearestHnsw` (Mode B) when `nearest` is set
/// - `ReadQuerySeekCursor` when `cursor_null_mask` is `Some(...)` (pure `AND` `WITH "_seek" AS (... UNION ALL ...)`)
/// - `ReadQuerySelect` otherwise (with policy pushdown, multi-hop `LEFT JOIN` 3VL witness protection,
///   policy-aware `VisibleOr`, related-table `QueryRelFilter`, explicit `ASC NULLS FIRST` / `DESC NULLS LAST` + `"id" COLLATE "C" ASC`).
pub fn compile_read_query(
  plan : @plan.CompiledPlan,
  q : @ontology.QuerySpec,
  cqp : @plan.CompiledQueryPlan,
  cursor_null_mask~ : ReadOnlyArray[Bool]? = None,
  limit_override~ : Int32? = None,
  offset~ : Int32? = None,
  optional_eq_filters~ : ReadOnlyArray[(String, @ontology.ColumnValueType)] = ReadOnlyArray::from_array([],
  ),
  order_by_override~ : ReadOnlyArray[(String, @ontology.SortDir)]? = None,
) -> CompiledReadQuery {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  for ent in plan.entities() {
    col_types[@ontology.ColRef::new(ent.name(), "_version")] = @ontology.ColumnValueType::Int64
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
    }
  }
  let fk_targets = build_fk_target_map(plan)
  let subject_entities = plan.subject_entities()

  let onlyby_param_map : Map[String, String] = Map([])
  for pair in cqp.onlyby_param_bindings {
    onlyby_param_map[pair.0] = pair.1
  }

  let is_count_query = query_is_scalar_count_all(q)
  let is_group_or_agg_query = q.group_by.length() > 0 ||
    q.aggregates.length() > 0

  // Pre-classify column visibility outcomes for root and every joined alias so parameter slot
  // allocation mirrors `build_visible_or_conds` + `compile_query_expr_3vl_sql` 1-to-1.
  let root_vo_status = classify_entity_visible_or_cols(
    cqp.applicable_policies,
    plan.entity(q.entity),
  )
  let hop_pols_by_alias : Map[String, ReadOnlyArray[@ontology.PolicySpec]] = Map([],
  )
  let join_vo_statuses : Map[String, Map[String, VisibleOrColStatus]] = Map([])
  for hop in q.joins {
    let hop_pols : Array[@ontology.PolicySpec] = []
    for p in plan.policies() {
      if p.entity == hop.target_entity {
        hop_pols.push(p)
      }
    }
    let hop_pols_ro = ReadOnlyArray::from_array(hop_pols)
    hop_pols_by_alias[hop.join_alias] = hop_pols_ro
    join_vo_statuses[hop.join_alias] = classify_entity_visible_or_cols(
      hop_pols_ro,
      plan.entity(hop.target_entity),
    )
  }

  let active_root_vo_cols : Map[String, Bool] = Map([])
  let active_join_vo_cols : Map[(String, String), Bool] = Map([])
  match q.filter {
    Some(qf) =>
      collect_active_visible_or_cols(
        qf.expr(),
        q.entity,
        root_vo_status,
        join_vo_statuses,
        true,
        active_root_vo_cols,
        active_join_vo_cols,
      )
    None => ()
  }
  if !is_group_or_agg_query {
    for cp in q.computed_projections {
      collect_active_visible_or_cols(
        cp.1,
        q.entity,
        root_vo_status,
        join_vo_statuses,
        false,
        active_root_vo_cols,
        active_join_vo_cols,
      )
    }
  }
  for rf in q.rel_filters {
    match rf {
      @ontology.QueryRelFilter::RelCountCmp(rhs~, ..) =>
        collect_active_visible_or_cols(
          rhs,
          q.entity,
          root_vo_status,
          join_vo_statuses,
          true,
          active_root_vo_cols,
          active_join_vo_cols,
        )
      @ontology.QueryRelFilter::RelExists(..) => ()
    }
  }

  let alloc = QuerySlotAlloc::new(q.params)
  // Pre-allocate policy, joined-entity policy, filter, rel_filter, computed_projection, & optional filter slots
  // ONLY for policies that will actually be emitted in SQL (prevents PG `08P01` unused parameter errors).
  for
    pol in effective_policies_for_query_slots_by_cols(
      cqp.applicable_policies,
      root_vo_status,
      active_root_vo_cols,
      is_count_query~,
    ) {
    alloc_policy_slots(
      alloc,
      pol.predicate,
      onlyby_param_map~,
      strict_onlyby_map=true,
    )
    match pol.mode {
      @ontology.PolicyMode::OnlyBy(col~) =>
        alloc_policy_slots(
          alloc,
          @ontology.PolicyExpr::OnlyBy(col~),
          onlyby_param_map~,
          strict_onlyby_map=true,
        )
      _ => ()
    }
  }
  for hop in q.joins {
    let hop_pols_ro = hop_pols_by_alias
      .get(hop.join_alias)
      .unwrap_or(ReadOnlyArray::from_array([]))
    let hop_vo_status = join_vo_statuses.get(hop.join_alias).unwrap_or(Map([]))
    let active_hop_cols : Map[String, Bool] = Map([])
    for jr, _ in active_join_vo_cols {
      if jr.0 == hop.join_alias {
        active_hop_cols[jr.1] = true
      }
    }
    for
      p in effective_policies_for_query_slots_by_cols(
        hop_pols_ro,
        hop_vo_status,
        active_hop_cols,
        is_count_query=false,
      ) {
      alloc_policy_slots(alloc, p.predicate, strict_onlyby_map=true)
    }
  }
  match q.filter {
    Some(qf) => alloc_expr_slots(alloc, qf.expr())
    None => ()
  }
  for rf in q.rel_filters {
    let (t_ent, pred_opt, rhs_opt) = match rf {
      @ontology.QueryRelFilter::RelExists(target_entity~, predicate~, ..) =>
        (target_entity, predicate, None)
      @ontology.QueryRelFilter::RelCountCmp(
        target_entity~,
        predicate~,
        rhs~,
        ..
      ) => (target_entity, predicate, Some(rhs))
    }
    let rel_pols_alloc : Array[@ontology.PolicySpec] = []
    for p in plan.policies() {
      if p.entity == t_ent {
        rel_pols_alloc.push(p)
      }
    }
    let rel_pols_ro = ReadOnlyArray::from_array(rel_pols_alloc)
    let rel_vo_status = classify_entity_visible_or_cols(
      rel_pols_ro,
      plan.entity(t_ent),
    )
    let active_rel_cols : Map[String, Bool] = Map([])
    let empty_rel_join_cols : Map[(String, String), Bool] = Map([])
    match pred_opt {
      Some(pred) =>
        collect_active_visible_or_cols(
          pred,
          t_ent,
          rel_vo_status,
          Map([]),
          true,
          active_rel_cols,
          empty_rel_join_cols,
        )
      None => ()
    }
    for
      p in effective_policies_for_query_slots_by_cols(
        rel_pols_ro,
        rel_vo_status,
        active_rel_cols,
        is_count_query=false,
      ) {
      alloc_policy_slots(alloc, p.predicate, strict_onlyby_map=true)
    }
    match pred_opt {
      Some(pred) => alloc_expr_slots(alloc, pred)
      None => ()
    }
    match rhs_opt {
      Some(rhs) => alloc_expr_slots(alloc, rhs)
      None => ()
    }
  }
  for cp in q.computed_projections {
    alloc_expr_slots(alloc, cp.1)
  }
  let opt_flt_preds : Array[String] = []
  for oflt in optional_eq_filters {
    let (ocol, oty) = oflt
    let slot = alloc.alloc_optional_filter(ocol, oty)
    opt_flt_preds.push("(t.\{quote_pg_ident(ocol)} = \{slot})")
  }

  let (join_chains, join_entities) = build_join_chains(q.joins)
  let joins_sql = build_left_joins_sql(
    plan,
    q.joins,
    col_types,
    alloc.slots,
    fk_targets,
    subject_entities,
  )
  let tbl = quote_pg_ident(q.entity)

  // Build policy-aware `VisibleOr` conditions for `q.entity` AND every joined alias (`D-09.2` Q2, `DEF-C40-02`)
  let visible_or_conds = build_visible_or_conds(
    q.entity,
    cqp.applicable_policies,
    plan.entity(q.entity),
    "t",
    col_types,
    alloc.slots,
    fk_targets,
    subject_entities,
    onlyby_param_map~,
    strict_onlyby_map=true,
  )
  let join_visible_or_conds : Map[(String, String), String] = Map([])
  for hop in q.joins {
    let tgt_pols : Array[@ontology.PolicySpec] = []
    for p in plan.policies() {
      if p.entity == hop.target_entity {
        tgt_pols.push(p)
      }
    }
    // `DEF-C41-01`: Always populate `join_visible_or_conds` even for policy-free public joined
    // entities so Fail-Closed `VisibleOr` explicitly recognizes authorized columns as `"TRUE"`.
    let j_conds = build_visible_or_conds(
      hop.target_entity,
      ReadOnlyArray::from_array(tgt_pols),
      plan.entity(hop.target_entity),
      quote_pg_ident(hop.join_alias),
      col_types,
      alloc.slots,
      fk_targets,
      subject_entities,
      strict_onlyby_map=true,
    )
    for cr, csql in j_conds {
      join_visible_or_conds[(hop.join_alias, cr.col)] = csql
    }
  }

  // Compile combined WHERE (policies AND filter AND rel_filters AND authorized optional_filters)
  let where_parts : Array[String] = []
  match
    compile_entity_policies_sql(
      cqp.applicable_policies,
      table_alias="t",
      col_types~,
      param_slots=alloc.slots,
      fk_targets~,
      subject_entities~,
      onlyby_param_map~,
      strict_onlyby_map=true,
      is_count_query~,
    ) {
    Some(psql) => where_parts.push(psql)
    None => ()
  }
  match q.filter {
    Some(qf) =>
      where_parts.push(
        compile_query_predicate_sql(
          qf.expr(),
          "t",
          col_types,
          alloc.slots,
          join_chains,
          join_entities,
          true,
          visible_or_conds~,
          join_visible_or_conds~,
        ),
      )
    None => ()
  }
  for rf in q.rel_filters {
    where_parts.push(
      compile_rel_filter_sql(
        plan,
        rf,
        col_types,
        alloc.slots,
        fk_targets,
        subject_entities,
        visible_or_conds,
        join_visible_or_conds,
        join_chains,
        join_entities,
      ),
    )
  }
  for opred in opt_flt_preds {
    where_parts.push(opred)
  }

  fn combine_where(extra : Array[String]) -> String {
    let all : Array[String] = []
    for p in where_parts {
      all.push(p)
    }
    for e in extra {
      all.push(e)
    }
    if all.length() == 0 {
      "TRUE"
    } else if all.length() == 1 {
      all[0]
    } else {
      let buf = StringBuilder()
      for i = 0; i < all.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(" AND ")
        }
        buf.write_string(all[i])
      }
      buf.to_string()
    }
  }

  // Case 1: `GROUP BY` / Aggregate read query (`ReadQueryGroupBy`)
  if q.group_by.length() > 0 || q.aggregates.length() > 0 {
    let inner_sel : Array[String] = []
    let outer_sel : Array[String] = []
    let grp_cols : Array[String] = []
    let ord_cols : Array[String] = []
    let out_names : Array[String] = []

    for gcol in q.group_by {
      let qg = quote_pg_ident(gcol)
      inner_sel.push("t.\{qg} AS \{qg}")
      outer_sel.push("\"_grp\".\{qg} AS \{qg}")
      grp_cols.push("t.\{qg}")
      let is_txt = col_is_text_type(q.entity, gcol, col_types)
      ord_cols.push(
        format_order_col_expr(
          "\"_grp\"",
          gcol,
          is_txt,
          @ontology.SortDir::AscNullsFirst,
        ),
      )
      out_names.push(gcol)
    }

    for i = 0; i < q.aggregates.length(); i = i + 1 {
      let agg = q.aggregates[i]
      let qalias = quote_pg_ident(agg.output_name)
      out_names.push(agg.output_name)
      match agg.op {
        @ontology.QueryAggOp::CountAll => {
          inner_sel.push("COUNT(*) AS \"_a\{i}\"")
          outer_sel.push("\"_grp\".\"_a\{i}\" AS \{qalias}")
        }
        @ontology.QueryAggOp::CountCol(col~) => {
          let qc = quote_pg_ident(col)
          inner_sel.push("COUNT(t.\{qc}) AS \"_a\{i}\"")
          outer_sel.push("\"_grp\".\"_a\{i}\" AS \{qalias}")
        }
        @ontology.QueryAggOp::Sum(col~, out_precision~, out_scale~) => {
          let qc = quote_pg_ident(col)
          inner_sel.push("SUM(t.\{qc}) AS \"_a\{i}\"")
          match (out_precision, out_scale) {
            (Some(p), Some(s)) =>
              outer_sel.push(
                "CAST(\"_grp\".\"_a\{i}\" AS NUMERIC(\{p}, \{s})) AS \{qalias}",
              )
            _ => outer_sel.push("\"_grp\".\"_a\{i}\" AS \{qalias}")
          }
        }
        @ontology.QueryAggOp::Min(col~) => {
          let qc = quote_pg_ident(col)
          inner_sel.push("MIN(t.\{qc}) AS \"_a\{i}\"")
          outer_sel.push("\"_grp\".\"_a\{i}\" AS \{qalias}")
        }
        @ontology.QueryAggOp::Max(col~) => {
          let qc = quote_pg_ident(col)
          inner_sel.push("MAX(t.\{qc}) AS \"_a\{i}\"")
          outer_sel.push("\"_grp\".\"_a\{i}\" AS \{qalias}")
        }
        @ontology.QueryAggOp::Avg(col~, rounding~, out_precision~, out_scale~) => {
          let qc = quote_pg_ident(col)
          inner_sel.push(
            "SUM(t.\{qc}) AS \"_asum\{i}\", COUNT(t.\{qc}) AS \"_acnt\{i}\"",
          )
          let s_in = match col_types.get(@ontology.ColRef::new(q.entity, col)) {
            Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
              if scale < 0 {
                0
              } else {
                scale
              }
            _ => 0
          }
          let avg_expr = compile_decimal_round_div_sql(
            "\"_grp\".\"_asum\{i}\"",
            "\"_grp\".\"_acnt\{i}\"",
            s_in,
            out_precision,
            out_scale,
            rounding,
          )
          outer_sel.push("\{avg_expr} AS \{qalias}")
        }
      }
    }

    let buf = StringBuilder()
    buf.write_string("WITH \"_grp\" AS (SELECT ")
    for i = 0; i < inner_sel.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(inner_sel[i])
    }
    buf.write_string(" FROM \{tbl} AS t\{joins_sql} WHERE ")
    buf.write_string(combine_where([]))
    if grp_cols.length() > 0 {
      buf.write_string(" GROUP BY ")
      for i = 0; i < grp_cols.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(grp_cols[i])
      }
    }
    buf.write_string(") SELECT ")
    for i = 0; i < outer_sel.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(outer_sel[i])
    }
    buf.write_string(" FROM \"_grp\"")
    if ord_cols.length() > 0 {
      buf.write_string(" ORDER BY ")
      for i = 0; i < ord_cols.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(ord_cols[i])
      }
    }
    match limit_override {
      Some(lim) => {
        let lim_slot = alloc.alloc_limit(lim)
        buf.write_string(" LIMIT \{lim_slot}")
      }
      None =>
        match q.limit {
          Some(lim) => {
            let lim_slot = alloc.alloc_limit(lim)
            buf.write_string(" LIMIT \{lim_slot}")
          }
          None => ()
        }
    }
    match offset {
      Some(off) => {
        let off_slot = alloc.alloc_offset(off)
        buf.write_string(" OFFSET \{off_slot}")
      }
      None => ()
    }
    let sql = buf.to_string()
    return {
      op: SqlPlanOp::ReadQueryGroupBy(query=q.name, entity=q.entity, sql~),
      sql,
      bindings: ReadOnlyArray::from_array(alloc.bindings),
      output_cols: ReadOnlyArray::from_array(out_names),
      cursor_hidden_cols: 0,
      cursor_col_names: ReadOnlyArray::from_array([]),
      anchor_only: false,
      cursor_has_erased: false,
    }
  }

  // Case 2: Dual-mode `pgvector` `Nearest` (`ReadQueryNearestExact` Mode A vs `ReadQueryNearestHnsw` Mode B)
  match (q.nearest, cqp.nearest_mode) {
    (Some(ns), Some(nmode)) => {
      let dist_op = match ns.metric {
        @ontology.VectorMetric::Cosine => "<=>"
        @ontology.VectorMetric::L2 => "<->"
      }
      let qvcol = quote_pg_ident(ns.vector_col)
      let (inner_proj, outer_proj, out_names) = build_row_projection_clauses(
        q,
        col_types,
        alloc.slots,
        join_chains,
        join_entities,
        visible_or_conds,
        join_visible_or_conds,
      )
      out_names.push("_dist")

      let vec_slot = alloc.alloc_nearest_vector(ns.param_name)
      let eff_limit = limit_override.unwrap_or(ns.limit)

      // Runtime optional_eq_filters violate Mode B physical isolation (`D-01`):
      // dynamically downgrade `HnswApprox` to `AuthorizedExact` (`ReadQueryNearestExact`).
      let effective_nmode = match nmode {
        @plan.NearestExecutionMode::HnswApprox(..) =>
          if optional_eq_filters.length() > 0 {
            @plan.NearestExecutionMode::AuthorizedExact
          } else {
            nmode
          }
        @plan.NearestExecutionMode::AuthorizedExact =>
          @plan.NearestExecutionMode::AuthorizedExact
      }

      match effective_nmode {
        @plan.NearestExecutionMode::AuthorizedExact => {
          // Mode A: Authorized subset `MATERIALIZED` exact distance sort + `"id" COLLATE "C" ASC`
          let extra_where : Array[String] = []
          match ns.partition_literal {
            Some((pcol, plit)) =>
              extra_where.push(
                "(t.\{quote_pg_ident(pcol)} = \{quote_pg_literal(plit)})",
              )
            None => ()
          }
          extra_where.push("t.\{qvcol} IS NOT NULL")
          let lim_slot = alloc.alloc_nearest_limit(eff_limit)
          let offset_clause = match offset {
            Some(off) => " OFFSET \{alloc.alloc_offset(off)}"
            None => ""
          }
          let sql = "WITH \"auth_rows\" AS MATERIALIZED (SELECT t.\"id\" AS \"_row_id\", \{inner_proj}, t.\{qvcol} AS \"_vec\" FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(extra_where)}) SELECT \{outer_proj}, (\"_vec\" \{dist_op} \{vec_slot}) AS \"_dist\" FROM \"auth_rows\" ORDER BY (\"_vec\" \{dist_op} \{vec_slot}) ASC, \"_row_id\" COLLATE \"C\" ASC LIMIT \{lim_slot}\{offset_clause}"
          return {
            op: SqlPlanOp::ReadQueryNearestExact(
              query=q.name,
              entity=q.entity,
              metric=ns.metric,
              sql~,
            ),
            sql,
            bindings: ReadOnlyArray::from_array(alloc.bindings),
            output_cols: ReadOnlyArray::from_array(out_names),
            cursor_hidden_cols: 0,
            cursor_col_names: ReadOnlyArray::from_array([]),
            anchor_only: false,
            cursor_has_erased: false,
          }
        }
        @plan.NearestExecutionMode::HnswApprox(partition_where~, ..) => {
          // Mode B: Two-stage single-statement HNSW Index Scan (`ann_k` -> exact top-`k` tie-break by id)
          let extra_where : Array[String] = []
          match partition_where {
            Some(_) =>
              match ns.partition_literal {
                Some((pcol, plit)) =>
                  extra_where.push(
                    "(t.\{quote_pg_ident(pcol)} = \{quote_pg_literal(plit)})",
                  )
                None => ()
              }
            None => ()
          }
          // `R2-C-07`: Exclude NULL vectors even when PG planner chooses Seq Scan on small tables
          // (pgvector HNSW index preserves Index Scan with `col IS NOT NULL`).
          extra_where.push("t.\{qvcol} IS NOT NULL")
          let needed_ann_k : Int64 = eff_limit.to_int64() +
            offset.unwrap_or(0).to_int64()
          let declared_ann_k : Int64 = ns.ann_k.to_int64()
          let eff_ann_k : Int64 = if declared_ann_k >= needed_ann_k {
            declared_ann_k
          } else {
            needed_ann_k
          }
          let ann_slot = alloc.alloc_nearest_ann_k(eff_ann_k)
          let lim_slot = alloc.alloc_nearest_limit(eff_limit)
          let offset_clause = match offset {
            Some(off) => " OFFSET \{alloc.alloc_offset(off)}"
            None => ""
          }
          let where_clause = combine_where(extra_where)
          let sql = "WITH \"_ann\" AS (SELECT t.\"id\" AS \"_row_id\", \{inner_proj}, (t.\{qvcol} \{dist_op} \{vec_slot}) AS \"_dist\" FROM \{tbl} AS t WHERE \{where_clause} ORDER BY t.\{qvcol} \{dist_op} \{vec_slot} ASC LIMIT \{ann_slot}) SELECT \{outer_proj}, \"_dist\" FROM \"_ann\" ORDER BY \"_dist\" ASC, \"_row_id\" COLLATE \"C\" ASC LIMIT \{lim_slot}\{offset_clause}"
          return {
            op: SqlPlanOp::ReadQueryNearestHnsw(
              query=q.name,
              entity=q.entity,
              metric=ns.metric,
              sql~,
            ),
            sql,
            bindings: ReadOnlyArray::from_array(alloc.bindings),
            output_cols: ReadOnlyArray::from_array(out_names),
            cursor_hidden_cols: 0,
            cursor_col_names: ReadOnlyArray::from_array([]),
            anchor_only: false,
            cursor_has_erased: false,
          }
        }
      }
    }
    _ => ()
  }

  // Case 3 & 4: Row query (`ReadQuerySelect` or `ReadQuerySeekCursor`)
  let (inner_proj, outer_proj, out_names) = build_row_projection_clauses(
    q,
    col_types,
    alloc.slots,
    join_chains,
    join_entities,
    visible_or_conds,
    join_visible_or_conds,
  )
  let base_order = match order_by_override {
    Some(ov) => ov
    None => cqp.effective_order_by
  }
  let mut override_has_personal = false
  match order_by_override {
    Some(ov) =>
      match plan.entity(q.entity) {
        Some(spec) =>
          for ob in ov {
            for c in spec.columns() {
              if c.name == ob.0 {
                match c.sensitivity {
                  @ontology.FieldSensitivity::Personal(..)
                  | @ontology.FieldSensitivity::SecretPersonal(..) =>
                    override_has_personal = true
                  @ontology.FieldSensitivity::Public
                  | @ontology.FieldSensitivity::Secret => ()
                }
              }
            }
          }
        None => ()
      }
    None => ()
  }
  let anchor_only = cqp.cursor_fallback_to_immutable_anchor ||
    override_has_personal
  let eff_order : Array[(String, @ontology.SortDir)] = if anchor_only {
    []
  } else {
    let arr : Array[(String, @ontology.SortDir)] = []
    for ob in base_order {
      if ob.0 != "id" {
        arr.push(ob)
      }
    }
    arr
  }

  // Build hidden cursor sort columns `_cur_0 .. _cur_{m-1}, _cur_id` (plus `_cur_erased` under Q13 anchor_only)
  let is_paginated = limit_override is Some(_) ||
    q.limit is Some(_) ||
    cursor_null_mask is Some(_)
  let cur_inner_buf = StringBuilder()
  let cur_outer_buf = StringBuilder()
  let cur_col_names : Array[String] = []
  let mut cursor_hidden_cols : Int32 = 0
  let mut cursor_has_erased = false
  if is_paginated {
    for i = 0; i < eff_order.length(); i = i + 1 {
      let cname = eff_order[i].0
      cur_col_names.push(cname)
      cur_inner_buf.write_string(
        ", t.\{quote_pg_ident(cname)} AS \"_cur_\{i}\"",
      )
      cur_outer_buf.write_string(", \"_cur_\{i}\"")
      cursor_hidden_cols = cursor_hidden_cols + 1
    }
    cur_inner_buf.write_string(", t.\"id\" AS \"_cur_id\"")
    cur_outer_buf.write_string(", \"_cur_id\"")
    cursor_hidden_cols = cursor_hidden_cols + 1
    if anchor_only {
      cur_inner_buf.write_string(", t.\"_erased\" AS \"_cur_erased\"")
      cur_outer_buf.write_string(", \"_cur_erased\"")
      cursor_hidden_cols = cursor_hidden_cols + 1
      cursor_has_erased = true
    }
  }

  // Build `ORDER BY` clauses for inner table `t` and outer CTE (`_base` / `_seek`)
  let ord_t_buf = StringBuilder()
  let ord_outer_buf = StringBuilder()
  for i = 0; i < eff_order.length(); i = i + 1 {
    let (cname, dir) = eff_order[i]
    let is_txt = col_is_text_type(q.entity, cname, col_types)
    if i > 0 {
      ord_t_buf.write_string(", ")
      ord_outer_buf.write_string(", ")
    }
    ord_t_buf.write_string(format_order_col_expr("t", cname, is_txt, dir))
    if is_paginated {
      ord_outer_buf.write_string(
        format_order_col_expr("", "_cur_\{i}", is_txt, dir),
      )
    } else {
      // Non-paginated query still needs the sort column inside `_base` if not projected
      ord_outer_buf.write_string(
        format_order_col_expr("", "_ord_\{i}", is_txt, dir),
      )
    }
  }
  if eff_order.length() > 0 {
    ord_t_buf.write_string(", ")
    ord_outer_buf.write_string(", ")
  }
  ord_t_buf.write_string("t.\"id\" COLLATE \"C\" ASC")
  if is_paginated {
    ord_outer_buf.write_string("\"_cur_id\" COLLATE \"C\" ASC")
  } else {
    ord_outer_buf.write_string("\"_ord_id\" COLLATE \"C\" ASC")
  }

  let ord_t_sql = ord_t_buf.to_string()
  let ord_outer_sql = ord_outer_buf.to_string()

  // Case 3: Single-statement `WITH "_seek" AS (b_1 UNION ALL ... UNION ALL b_r)` B-Tree Seek Cursor
  match cursor_null_mask {
    Some(mask) => {
      let m = eff_order.length()
      let eff_limit = limit_override.unwrap_or(q.limit.unwrap_or(50))
      let lim_slot = alloc.alloc_limit(eff_limit)

      // Pre-allocate cursor slots for non-null sort columns + anchor id in deterministic order
      let col_slots : Array[String?] = []
      let mask_str = StringBuilder()
      for i = 0; i < m; i = i + 1 {
        let is_null = if i < mask.length() { mask[i] } else { false }
        mask_str.write_char(if is_null { '1' } else { '0' })
        if is_null {
          col_slots.push(None)
        } else {
          let cname = eff_order[i].0
          let cty = col_types
            .get(@ontology.ColRef::new(q.entity, cname))
            .unwrap_or(@ontology.ColumnValueType::Text)
          col_slots.push(Some(alloc.alloc_cursor_col(i, cname, cty)))
        }
      }
      let anchor_slot = alloc.alloc_cursor_anchor_id()

      let branches : Array[String] = []
      let branch_select = "\{inner_proj}\{cur_inner_buf.to_string()}"

      // Generate strictly AND-only B-Tree seek branches `b_1 .. b_r` (r <= 2*m + 1)
      for i = 0; i <= m; i = i + 1 {
        let prefix_preds : Array[String] = []
        for j = 0; j < i; j = j + 1 {
          let cname = eff_order[j].0
          let qc = quote_pg_ident(cname)
          match col_slots[j] {
            None => prefix_preds.push("t.\{qc} IS NULL")
            Some(slot) => {
              let is_txt = col_is_text_type(q.entity, cname, col_types)
              if is_txt {
                prefix_preds.push(
                  "t.\{qc} COLLATE \"C\" = \{slot} COLLATE \"C\"",
                )
              } else {
                prefix_preds.push("t.\{qc} = \{slot}")
              }
            }
          }
        }

        if i < m {
          let (cname, dir) = eff_order[i]
          let qc = quote_pg_ident(cname)
          let is_txt = col_is_text_type(q.entity, cname, col_types)
          match dir {
            @ontology.SortDir::AscNullsFirst =>
              match col_slots[i] {
                None => {
                  // Cursor value is NULL in ASC NULLS FIRST -> strictly after is `IS NOT NULL`
                  let preds = prefix_preds.copy()
                  preds.push("t.\{qc} IS NOT NULL")
                  branches.push(
                    "(SELECT \{branch_select} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(preds)} ORDER BY \{ord_t_sql} LIMIT \{lim_slot})",
                  )
                }
                Some(slot) => {
                  let preds = prefix_preds.copy()
                  if is_txt {
                    preds.push("t.\{qc} COLLATE \"C\" > \{slot} COLLATE \"C\"")
                  } else {
                    preds.push("t.\{qc} > \{slot}")
                  }
                  branches.push(
                    "(SELECT \{branch_select} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(preds)} ORDER BY \{ord_t_sql} LIMIT \{lim_slot})",
                  )
                }
              }
            @ontology.SortDir::DescNullsLast =>
              match col_slots[i] {
                None =>
                  // Cursor value is NULL in DESC NULLS LAST -> NULL is already last (0 branches!)
                  ()
                Some(slot) => {
                  // Branch A: strictly smaller non-null values
                  let preds_a = prefix_preds.copy()
                  if is_txt {
                    preds_a.push(
                      "t.\{qc} COLLATE \"C\" < \{slot} COLLATE \"C\"",
                    )
                  } else {
                    preds_a.push("t.\{qc} < \{slot}")
                  }
                  branches.push(
                    "(SELECT \{branch_select} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(preds_a)} ORDER BY \{ord_t_sql} LIMIT \{lim_slot})",
                  )
                  // Branch B: NULLs come last in DESC NULLS LAST
                  let preds_b = prefix_preds.copy()
                  preds_b.push("t.\{qc} IS NULL")
                  branches.push(
                    "(SELECT \{branch_select} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(preds_b)} ORDER BY \{ord_t_sql} LIMIT \{lim_slot})",
                  )
                }
              }
          }
        } else {
          // Tie-breaker branch: all `0..m-1` sort columns equal, `t."id" COLLATE "C" > $anchor_id`
          let preds = prefix_preds.copy()
          preds.push("t.\"id\" COLLATE \"C\" > \{anchor_slot} COLLATE \"C\"")
          branches.push(
            "(SELECT \{branch_select} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where(preds)} ORDER BY \{ord_t_sql} LIMIT \{lim_slot})",
          )
        }
      }

      let union_buf = StringBuilder()
      for i = 0; i < branches.length(); i = i + 1 {
        if i > 0 {
          union_buf.write_string(" UNION ALL ")
        }
        union_buf.write_string(branches[i])
      }
      let sql = "WITH \"_seek\" AS (\{union_buf.to_string()}) SELECT \{outer_proj}\{cur_outer_buf.to_string()} FROM \"_seek\" ORDER BY \{ord_outer_sql} LIMIT \{lim_slot}"
      let nmask = if anchor_only { "anchor" } else { mask_str.to_string() }
      return {
        op: SqlPlanOp::ReadQuerySeekCursor(
          query=q.name,
          entity=q.entity,
          null_mask=nmask,
          sql~,
        ),
        sql,
        bindings: ReadOnlyArray::from_array(alloc.bindings),
        output_cols: ReadOnlyArray::from_array(out_names),
        cursor_hidden_cols,
        cursor_col_names: ReadOnlyArray::from_array(cur_col_names),
        anchor_only,
        cursor_has_erased,
      }
    }
    None => ()
  }

  // Case 4: Standard single-statement `WITH "_base" AS (...) SELECT ... ORDER BY ... [LIMIT $lim]`
  let extra_inner_buf = StringBuilder()
  if !is_paginated {
    for i = 0; i < eff_order.length(); i = i + 1 {
      let cname = eff_order[i].0
      extra_inner_buf.write_string(
        ", t.\{quote_pg_ident(cname)} AS \"_ord_\{i}\"",
      )
    }
    extra_inner_buf.write_string(", t.\"id\" AS \"_ord_id\"")
  }
  let inner_sel = if is_paginated {
    "\{inner_proj}\{cur_inner_buf.to_string()}"
  } else {
    "\{inner_proj}\{extra_inner_buf.to_string()}"
  }
  let outer_sel = if is_paginated {
    "\{outer_proj}\{cur_outer_buf.to_string()}"
  } else {
    outer_proj
  }
  let limit_clause = match limit_override {
    Some(lim) => " LIMIT \{alloc.alloc_limit(lim)}"
    None =>
      match q.limit {
        Some(lim) => " LIMIT \{alloc.alloc_limit(lim)}"
        None => ""
      }
  }
  let offset_clause = match offset {
    Some(off) => " OFFSET \{alloc.alloc_offset(off)}"
    None => ""
  }
  let sql = "WITH \"_base\" AS (SELECT \{inner_sel} FROM \{tbl} AS t\{joins_sql} WHERE \{combine_where([])}) SELECT \{outer_sel} FROM \"_base\" ORDER BY \{ord_outer_sql}\{limit_clause}\{offset_clause}"
  {
    op: SqlPlanOp::ReadQuerySelect(query=q.name, entity=q.entity, sql~),
    sql,
    bindings: ReadOnlyArray::from_array(alloc.bindings),
    output_cols: ReadOnlyArray::from_array(out_names),
    cursor_hidden_cols,
    cursor_col_names: ReadOnlyArray::from_array(cur_col_names),
    anchor_only,
    cursor_has_erased,
  }
}
