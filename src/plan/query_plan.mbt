///|
fn plan_quote_ident(ident : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in ident {
    if ch == '"' {
      buf.write_string("\"\"")
    } else {
      buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn plan_quote_lit(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('\'')
  for ch in s {
    if ch == '\'' {
      buf.write_string("''")
    } else {
      buf.write_char(ch)
    }
  }
  buf.write_char('\'')
  buf.to_string()
}

///|
fn format_partition_where(col : String, lit : String) -> String {
  "(\{plan_quote_ident(col)} = \{plan_quote_lit(lit)})"
}

///|
/// Checks whether a `PolicyExpr` references only columns belonging to `pcol` on `entity`
/// (with no cross-entity `Has`, `IsLive`, `OnlyToExclude`, `DenyAll`, or other columns).
fn policy_expr_is_partition_only(
  p : @ontology.PolicyExpr,
  entity : String,
  pcol : String,
) -> Bool {
  match p {
    @ontology.PolicyExpr::AllowAll => true
    @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::Has(..)
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..)
    | @ontology.PolicyExpr::OnlyToExclude => false
    @ontology.PolicyExpr::OnlyBy(col~) => col == pcol
    @ontology.PolicyExpr::Predicate(expr) => {
      let reads = @ontology.extract_expr_reads(expr)
      if reads.length() == 0 {
        return false
      }
      for cr in reads {
        if cr.entity != entity || cr.col != pcol {
          return false
        }
      }
      true
    }
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_expr_is_partition_only(a, entity, pcol) &&
      policy_expr_is_partition_only(b, entity, pcol)
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_is_partition_only(inner, entity, pcol)
  }
}

///|
fn merge_eq_col_lists(a : Array[String], b : Array[String]) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for c in a {
    if !seen.contains(c) {
      seen[c] = true
      out.push(c)
    }
  }
  for c in b {
    if !seen.contains(c) {
      seen[c] = true
      out.push(c)
    }
  }
  out
}

///|
fn combine_conjunctive_eq_branches(
  left : Array[Array[String]],
  right : Array[Array[String]],
) -> Array[Array[String]] {
  let out : Array[Array[String]] = []
  let seen : Map[String, Bool] = Map([])
  for lb in left {
    for rb in right {
      let merged = merge_eq_col_lists(lb, rb)
      let key = merged.join(",")
      if !seen.contains(key) {
        seen[key] = true
        out.push(merged)
      }
    }
  }
  if out.length() == 0 {
    [[]]
  } else {
    out
  }
}

///|
/// Collects root-entity equality filter column branches (`TargetCol(entity, col) = ...`)
/// per disjunctive `OR` branch for automatic B-Tree index synthesis (`DEF-C31-02`).
fn collect_eq_branches_from_expr(
  expr : @ontology.Expr,
  entity : String,
) -> Array[Array[String]] {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) =>
      combine_conjunctive_eq_branches(
        collect_eq_branches_from_expr(l, entity),
        collect_eq_branches_from_expr(r, entity),
      )
    @ontology.Expr::Binary(@ontology.BinaryOp::Or, l, r) => {
      let out : Array[Array[String]] = []
      let seen : Map[String, Bool] = Map([])
      for b in collect_eq_branches_from_expr(l, entity) {
        let k = b.join(",")
        if !seen.contains(k) {
          seen[k] = true
          out.push(b)
        }
      }
      for b in collect_eq_branches_from_expr(r, entity) {
        let k = b.join(",")
        if !seen.contains(k) {
          seen[k] = true
          out.push(b)
        }
      }
      if out.length() == 0 {
        [[]]
      } else {
        out
      }
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Eq, l, r) => {
      let cols : Array[String] = []
      match l {
        @ontology.Expr::TargetCol(entity=e, col~) =>
          if e == entity && col != "id" {
            cols.push(col)
          }
        _ => ()
      }
      match r {
        @ontology.Expr::TargetCol(entity=e, col~) =>
          if e == entity && col != "id" && !cols.contains(col) {
            cols.push(col)
          }
        _ => ()
      }
      [cols]
    }
    _ => [[]]
  }
}

///|
/// Exhaustively extracts per-disjunctive-branch equality filter columns from a `PolicyExpr`.
fn collect_eq_branches_from_policy_expr(
  p : @ontology.PolicyExpr,
  entity : String,
) -> Array[Array[String]] {
  match p {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::Has(..)
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..)
    | @ontology.PolicyExpr::Not(_) => [[]]
    @ontology.PolicyExpr::Predicate(expr) =>
      collect_eq_branches_from_expr(expr, entity)
    @ontology.PolicyExpr::OnlyBy(col~) =>
      if col != "id" {
        [[col]]
      } else {
        [[]]
      }
    @ontology.PolicyExpr::And(a, b) =>
      combine_conjunctive_eq_branches(
        collect_eq_branches_from_policy_expr(a, entity),
        collect_eq_branches_from_policy_expr(b, entity),
      )
    @ontology.PolicyExpr::Or(a, b) => {
      let out : Array[Array[String]] = []
      let seen : Map[String, Bool] = Map([])
      for br in collect_eq_branches_from_policy_expr(a, entity) {
        let k = br.join(",")
        if !seen.contains(k) {
          seen[k] = true
          out.push(br)
        }
      }
      for br in collect_eq_branches_from_policy_expr(b, entity) {
        let k = br.join(",")
        if !seen.contains(k) {
          seen[k] = true
          out.push(br)
        }
      }
      if out.length() == 0 {
        [[]]
      } else {
        out
      }
    }
  }
}

///|
/// Extracts per-disjunctive-branch equality filter columns across all applicable
/// `PolicySpec`s on `entity` (explicitly handling `PolicyMode::OnlyBy(col~)` and
/// preserving separate disjunctive branches across multiple `Allow`/`OnlyBy` policies,
/// `DEF-C31-02`).
fn collect_eq_branches_from_policies(
  policies : ReadOnlyArray[@ontology.PolicySpec],
  entity : String,
) -> Array[Array[String]] {
  let out : Array[Array[String]] = []
  let seen : Map[String, Bool] = Map([])
  let mut has_unconditional_allow = false
  for pol in policies {
    match pol.mode {
      @ontology.PolicyMode::Allow =>
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
        } else {
          for br in collect_eq_branches_from_policy_expr(pol.predicate, entity) {
            if br.length() > 0 {
              let k = br.join(",")
              if !seen.contains(k) {
                seen[k] = true
                out.push(br)
              }
            }
          }
        }
      @ontology.PolicyMode::OnlyBy(col~) => {
        let base : Array[Array[String]] = if col != "id" {
          [[col]]
        } else {
          [[]]
        }
        let pred_brs = if pol.predicate == @ontology.PolicyExpr::AllowAll {
          [[]]
        } else {
          collect_eq_branches_from_policy_expr(pol.predicate, entity)
        }
        for br in combine_conjunctive_eq_branches(base, pred_brs) {
          if br.length() > 0 {
            let k = br.join(",")
            if !seen.contains(k) {
              seen[k] = true
              out.push(br)
            }
          }
        }
      }
      @ontology.PolicyMode::CountOnly =>
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
        } else {
          for br in collect_eq_branches_from_policy_expr(pol.predicate, entity) {
            if br.length() > 0 {
              let k = br.join(",")
              if !seen.contains(k) {
                seen[k] = true
                out.push(br)
              }
            }
          }
        }
      @ontology.PolicyMode::OnlyToExclude => ()
    }
  }
  if has_unconditional_allow || out.length() == 0 {
    [[]]
  } else {
    out
  }
}

///|
/// Computes the visible column allowlist across all policies on `entity`.
/// Returns `None` if visibility is unrestricted (no policy restricts `shows_cols`),
/// or `Some(allowed_map)` containing the intersection across all disjunctive allow policies.
fn compute_entity_visible_cols(
  policies : Array[@ontology.PolicySpec],
  entity : String,
) -> (Bool, Map[String, Bool]?) {
  let allow_policies : Array[@ontology.PolicySpec] = []
  let mut has_count_only = false
  for p in policies {
    if p.entity != entity {
      continue
    }
    match p.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
        allow_policies.push(p)
      @ontology.PolicyMode::CountOnly => has_count_only = true
      @ontology.PolicyMode::OnlyToExclude => ()
    }
  }
  if allow_policies.length() == 0 {
    if has_count_only {
      return (true, Some(Map([])))
    }
    return (false, None)
  }
  let mut has_any_shows = false
  for p in allow_policies {
    if p.shows_cols.length() > 0 {
      has_any_shows = true
      break
    }
  }
  if !has_any_shows {
    return (false, None)
  }
  // Intersection across all disjunctive allow policies (`D-09.2` Q2, `DEF-C40-02`):
  // `shows_cols = []` denotes the universal column set (identity element for intersection),
  // consistent with `compute_entity_any_branch_visible_cols`, `build_visible_or_conds`, and runtime Q12.
  let mut inter : Map[String, Bool]? = None
  for p in allow_policies {
    if p.shows_cols.length() == 0 {
      continue
    }
    let pset : Map[String, Bool] = Map([])
    for c in p.shows_cols {
      pset[c] = true
    }
    match inter {
      None => inter = Some(pset)
      Some(cur) => {
        let next : Map[String, Bool] = Map([])
        for k, _ in cur {
          if pset.contains(k) {
            next[k] = true
          }
        }
        inter = Some(next)
      }
    }
  }
  (false, inter)
}

///|
/// Computes the union of `shows_cols` across all allow/only_by policies on `entity`
/// (used to validate `Expr::VisibleOr` partial-branch visibility, `D-09.2` Q2).
/// Returns `None` if `entity` has zero `PolicySpec`s (public unrestricted, aligned with
/// `compute_entity_visible_cols` and `build_visible_or_conds`) or if at least one allow/only_by
/// policy is unrestricted (`shows_cols.length() == 0`). Returns Fail-Closed `Some(Map([]))`
/// when `CountOnly` or `OnlyToExclude`-without-`Allow`/`OnlyBy` policies exist on `entity`.
fn compute_entity_any_branch_visible_cols(
  policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Map[String, Bool]? {
  let allow_policies : Array[@ontology.PolicySpec] = []
  let mut has_any_policy = false
  for p in policies {
    if p.entity != entity {
      continue
    }
    has_any_policy = true
    match p.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
        allow_policies.push(p)
      @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
        ()
    }
  }
  if !has_any_policy {
    return None
  }
  if allow_policies.length() == 0 {
    return Some(Map([]))
  }
  let union_map : Map[String, Bool] = Map([])
  for p in allow_policies {
    if p.shows_cols.length() == 0 {
      return None
    }
    for c in p.shows_cols {
      union_map[c] = true
    }
  }
  Some(union_map)
}

///|
fn check_col_not_secret_and_visible(
  ctx : CompileCtx,
  context : String,
  query_name : String,
  entity : String,
  col : String,
  visible_cols : Map[String, Bool]?,
  is_outcome~ : Bool = false,
) -> Unit raise PlanError {
  if col == "id" {
    return
  }
  if col == "_version" {
    // Q1: Hidden `_version` on root or joined rows must be rejected when `shows_cols` restricts visibility
    match visible_cols {
      Some(allowed) =>
        if !allowed.contains("_version") {
          if is_outcome {
            raise PlanError::OutcomeColumnNotVisible(
              interaction=query_name,
              entity~,
              col~,
            )
          } else {
            raise PlanError::QueryColumnNotVisible(
              query=query_name,
              entity~,
              col~,
            )
          }
        }
      None => ()
    }
    return
  }
  let cr = @ontology.ColRef::new(entity, col)
  match ctx.columns.get(cr) {
    None => raise PlanError::UnknownColumn(entity~, col~, context~)
    Some(cdecl) => {
      match cdecl.sensitivity {
        @ontology.FieldSensitivity::Secret
        | @ontology.FieldSensitivity::SecretPersonal(..) =>
          raise PlanError::SecretColumnProjectionForbidden(
            context~,
            entity~,
            col~,
          )
        @ontology.FieldSensitivity::Public
        | @ontology.FieldSensitivity::Personal(..) => ()
      }
      match visible_cols {
        Some(allowed) =>
          if !allowed.contains(col) {
            if is_outcome {
              raise PlanError::OutcomeColumnNotVisible(
                interaction=query_name,
                entity~,
                col~,
              )
            } else {
              raise PlanError::QueryColumnNotVisible(
                query=query_name,
                entity~,
                col~,
              )
            }
          }
        None => ()
      }
    }
  }
}

///|

///|
/// Exhaustively validates `col_expr` inside `Expr::VisibleOr(col_expr~, fallback~)` (`D-09.2` Q2,
/// `DEF-C40-02`, zero wildcards `N-14`):
/// - `TargetCol`: enforces `entity == root_entity`, non-Secret, non-CountOnly, and visible in at
///   least one allow branch of `root_entity`;
/// - `JoinCol`: resolves `join_alias`, enforces non-Secret, non-CountOnly, and visible in at least
///   one allow branch of the joined entity (SQL emits real policy-aware `CASE WHEN` on `join_alias`);
/// - `EntityCol`: correlated subqueries carry no joined row policy guard, so enforces unconditional
///   visibility and non-Secret via `check_col_not_secret_and_visible` (never degrades to raw output).
fn validate_visible_or_inner_expr(
  ctx : CompileCtx,
  query_name : String,
  root_entity : String,
  join_entities : Map[String, String],
  root_visible_cols : Map[String, Bool]?,
  all_policies : Array[@ontology.PolicySpec],
  expr : @ontology.Expr,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="CausePk is a write-side cascade expression and is forbidden in read queries",
      )
    @ontology.Expr::ArgField(f) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="ArgField('\{f}') is a write-side batch expression and is forbidden in read queries",
      )
    @ontology.Expr::Param(p) =>
      match param_types.get(p) {
        Some(ty) if is_array_param_type(ty) =>
          raise PlanError::InvalidQuerySpec(
            query=query_name,
            reason="array parameter '\{p}' can only be used inside InParam or NotInParam",
          )
        _ => ()
      }
    @ontology.Expr::TargetVersion =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="TargetVersion is a write-side expression; use TargetCol(entity, \"_version\") in read queries",
      )
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != root_entity {
        raise PlanError::InvalidQuerySpec(
          query=query_name,
          reason="VisibleOr TargetCol entity '\{entity}' does not match query entity '\{root_entity}'",
        )
      }
      if col == "id" {
        return
      }
      let (is_co, _) = compute_entity_visible_cols(all_policies, entity)
      if is_co {
        raise PlanError::CountOnlyViolation(
          query=query_name,
          entity~,
          reason="VisibleOr cannot project column from CountOnly entity '\{entity}'",
        )
      }
      if col != "_version" {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          None =>
            raise PlanError::UnknownColumn(
              entity~,
              col~,
              context="query_visible_or:\{query_name}",
            )
          Some(cdecl) =>
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Secret
              | @ontology.FieldSensitivity::SecretPersonal(..) =>
                raise PlanError::SecretColumnProjectionForbidden(
                  context="query_visible_or:\{query_name}",
                  entity~,
                  col~,
                )
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Personal(..) => ()
            }
        }
      }
      match compute_entity_any_branch_visible_cols(all_policies, entity) {
        Some(any_vis) =>
          if !any_vis.contains(col) {
            raise PlanError::QueryColumnNotVisible(
              query=query_name,
              entity~,
              col~,
            )
          }
        None => ()
      }
    }
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      match join_entities.get(join_alias) {
        None =>
          raise PlanError::InvalidQuerySpec(
            query=query_name,
            reason="unknown join alias '\{join_alias}' in VisibleOr expression",
          )
        Some(jent) => {
          let (j_co, _) = compute_entity_visible_cols(all_policies, jent)
          if j_co {
            raise PlanError::CountOnlyViolation(
              query=query_name,
              entity=jent,
              reason="VisibleOr cannot project JoinCol from CountOnly entity '\{jent}'",
            )
          }
          if col == "id" {
            return
          }
          if col != "_version" {
            match ctx.columns.get(@ontology.ColRef::new(jent, col)) {
              None =>
                raise PlanError::UnknownColumn(
                  entity=jent,
                  col~,
                  context="query_visible_or_join:\{query_name}",
                )
              Some(cdecl) =>
                match cdecl.sensitivity {
                  @ontology.FieldSensitivity::Secret
                  | @ontology.FieldSensitivity::SecretPersonal(..) =>
                    raise PlanError::SecretColumnProjectionForbidden(
                      context="query_visible_or_join:\{query_name}",
                      entity=jent,
                      col~,
                    )
                  @ontology.FieldSensitivity::Public
                  | @ontology.FieldSensitivity::Personal(..) => ()
                }
            }
          }
          match compute_entity_any_branch_visible_cols(all_policies, jent) {
            Some(any_vis) =>
              if !any_vis.contains(col) {
                raise PlanError::QueryColumnNotVisible(
                  query=query_name,
                  entity=jent,
                  col~,
                )
              }
            None => ()
          }
        }
      }
    @ontology.Expr::EntityCol(..) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="EntityCol is forbidden in read queries; declare an explicit QueryJoinHop (LEFT JOIN) and use JoinCol so target row policies and VisibleOr guards are enforced (DEF-C41-01)",
      )
    @ontology.Expr::CauseCol(..) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="CauseCol is not valid in VisibleOr read query expressions",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        lhs,
        param_types~,
      )
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        rhs,
        param_types~,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        cond,
        param_types~,
      )
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        then_expr,
        param_types~,
      )
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        else_expr,
        param_types~,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        col_expr,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        fallback,
        param_types~,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      match check_round_div_scale(out_scale) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        lhs,
        param_types~,
      )
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        rhs,
        param_types~,
      )
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
      for kv in fields {
        validate_visible_or_inner_expr(
          ctx,
          query_name,
          root_entity,
          join_entities,
          root_visible_cols,
          all_policies,
          kv.1,
          param_types~,
        )
      }
    }
    @ontology.Expr::InParam(expr=inner, param~) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      match
        check_in_param_types(
          ctx, "InParam", inner, param, param_types, join_entities,
        ) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      match
        check_in_param_types(
          ctx, "NotInParam", inner, param, param_types, join_entities,
        ) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        prefix,
        param_types~,
      )
      match
        check_starts_with_types(ctx, inner, prefix, param_types, join_entities) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
  }
}

///|
fn validate_query_expr(
  ctx : CompileCtx,
  query_name : String,
  root_entity : String,
  join_entities : Map[String, String],
  root_visible_cols : Map[String, Bool]?,
  all_policies : Array[@ontology.PolicySpec],
  expr : @ontology.Expr,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(_)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="CausePk is a write-side cascade expression and is forbidden in read queries",
      )
    @ontology.Expr::ArgField(f) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="ArgField('\{f}') is a write-side batch expression and is forbidden in read queries",
      )
    @ontology.Expr::Param(p) =>
      match param_types.get(p) {
        Some(ty) if is_array_param_type(ty) =>
          raise PlanError::InvalidQuerySpec(
            query=query_name,
            reason="array parameter '\{p}' can only be used inside InParam or NotInParam",
          )
        _ => ()
      }
    @ontology.Expr::TargetVersion =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="TargetVersion is a write-side expression; use TargetCol(entity, \"_version\") in read queries",
      )
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != root_entity {
        raise PlanError::InvalidQuerySpec(
          query=query_name,
          reason="filter TargetCol entity '\{entity}' does not match query entity '\{root_entity}'",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_filter:\{query_name}",
        query_name,
        entity,
        col,
        root_visible_cols,
      )
    }
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      match join_entities.get(join_alias) {
        None =>
          raise PlanError::InvalidQuerySpec(
            query=query_name,
            reason="unknown join alias '\{join_alias}' in query expression",
          )
        Some(jent) => {
          let (_, jvis) = compute_entity_visible_cols(all_policies, jent)
          check_col_not_secret_and_visible(
            ctx,
            "query_join_filter:\{query_name}",
            query_name,
            jent,
            col,
            jvis,
          )
        }
      }
    @ontology.Expr::CauseCol(..) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="CauseCol is not valid in read query expressions",
      )
    @ontology.Expr::EntityCol(..) =>
      raise PlanError::InvalidQuerySpec(
        query=query_name,
        reason="EntityCol is forbidden in read queries; declare an explicit QueryJoinHop (LEFT JOIN) and use JoinCol so target row policies and VisibleOr guards are enforced (DEF-C41-01)",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        lhs,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        rhs,
        param_types~,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        cond,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        then_expr,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        else_expr,
        param_types~,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      // Q2 + DEF-C40-02: Exhaustively validate `col_expr` across all Expr constructors
      // (`TargetCol`, `JoinCol`, `EntityCol`, nested expressions).
      validate_visible_or_inner_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        col_expr,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        fallback,
        param_types~,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      match check_round_div_scale(out_scale) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        lhs,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        rhs,
        param_types~,
      )
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
      for kv in fields {
        validate_query_expr(
          ctx,
          query_name,
          root_entity,
          join_entities,
          root_visible_cols,
          all_policies,
          kv.1,
          param_types~,
        )
      }
    }
    @ontology.Expr::InParam(expr=inner, param~) => {
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      match
        check_in_param_types(
          ctx, "InParam", inner, param, param_types, join_entities,
        ) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      match
        check_in_param_types(
          ctx, "NotInParam", inner, param, param_types, join_entities,
        ) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        inner,
        param_types~,
      )
      validate_query_expr(
        ctx,
        query_name,
        root_entity,
        join_entities,
        root_visible_cols,
        all_policies,
        prefix,
        param_types~,
      )
      match
        check_starts_with_types(ctx, inner, prefix, param_types, join_entities) {
        Some(reason) =>
          raise PlanError::InvalidQuerySpec(query=query_name, reason~)
        None => ()
      }
    }
  }
}

///|
/// Finds any `Expr::Param(name)` inside an `@ontology.Expr` (for Q7 OnlyToExclude probe ban).
fn find_first_param_in_expr(expr : @ontology.Expr) -> String? {
  match expr {
    @ontology.Expr::Param(name) => Some(name)
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => None
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      find_first_param_in_expr(row_id_expr)
    @ontology.Expr::Unary(_, inner) => find_first_param_in_expr(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      match find_first_param_in_expr(lhs) {
        Some(p) => Some(p)
        None => find_first_param_in_expr(rhs)
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      match find_first_param_in_expr(cond) {
        Some(p) => Some(p)
        None =>
          match find_first_param_in_expr(then_expr) {
            Some(p) => Some(p)
            None => find_first_param_in_expr(else_expr)
          }
      }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      match find_first_param_in_expr(col_expr) {
        Some(p) => Some(p)
        None => find_first_param_in_expr(fallback)
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      match find_first_param_in_expr(lhs) {
        Some(p) => Some(p)
        None => find_first_param_in_expr(rhs)
      }
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        match find_first_param_in_expr(kv.1) {
          Some(p) => return Some(p)
          None => ()
        }
      }
      None
    }
    @ontology.Expr::InParam(param~, ..)
    | @ontology.Expr::NotInParam(param~, ..) => Some(param)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      match find_first_param_in_expr(expr) {
        Some(p) => Some(p)
        None => find_first_param_in_expr(prefix)
      }
  }
}

///|
fn find_first_param_in_policy_expr(pe : @ontology.PolicyExpr) -> String? {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => None
    @ontology.PolicyExpr::OnlyBy(col~) => Some(col)
    @ontology.PolicyExpr::Predicate(expr)
    | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
      find_first_param_in_expr(expr)
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      find_first_param_in_policy_expr(predicate)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      match find_first_param_in_policy_expr(a) {
        Some(p) => Some(p)
        None => find_first_param_in_policy_expr(b)
      }
    @ontology.PolicyExpr::Not(inner) => find_first_param_in_policy_expr(inner)
  }
}

///|
fn policy_expr_contains_only_to_exclude(pe : @ontology.PolicyExpr) -> Bool {
  match pe {
    @ontology.PolicyExpr::OnlyToExclude => true
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::Predicate(_)
    | @ontology.PolicyExpr::OnlyBy(..)
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..) => false
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      policy_expr_contains_only_to_exclude(predicate)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_expr_contains_only_to_exclude(a) ||
      policy_expr_contains_only_to_exclude(b)
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_contains_only_to_exclude(inner)
  }
}

///|
fn collect_onlyby_cols_from_policy_expr(
  pe : @ontology.PolicyExpr,
  out : Array[String],
) -> Unit {
  match pe {
    @ontology.PolicyExpr::OnlyBy(col~) =>
      if !out.contains(col) {
        out.push(col)
      }
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::Predicate(_)
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..) => ()
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      collect_onlyby_cols_from_policy_expr(predicate, out)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      collect_onlyby_cols_from_policy_expr(a, out)
      collect_onlyby_cols_from_policy_expr(b, out)
    }
    @ontology.PolicyExpr::Not(inner) =>
      collect_onlyby_cols_from_policy_expr(inner, out)
  }
}

///|
/// Finds the parameter name `p` bound by a top-level conjunctive (`AND`) equality
/// `TargetCol(entity, col) == Param(p)` inside `expr` (`D-09.2` Q6, `DEF-C40-04`).
fn find_filter_bound_param_for_col(
  expr : @ontology.Expr,
  entity : String,
  col : String,
  allowed_params : Map[String, Bool],
) -> String? {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) =>
      match find_filter_bound_param_for_col(l, entity, col, allowed_params) {
        Some(p) => Some(p)
        None => find_filter_bound_param_for_col(r, entity, col, allowed_params)
      }
    @ontology.Expr::Binary(@ontology.BinaryOp::Eq, l, r) =>
      match (l, r) {
        (@ontology.Expr::TargetCol(entity=e, col=c), @ontology.Expr::Param(p))
        | (@ontology.Expr::Param(p), @ontology.Expr::TargetCol(entity=e, col=c)) =>
          if e == entity && c == col && allowed_params.contains(p) {
            Some(p)
          } else {
            None
          }
        _ => None
      }
    _ => None
  }
}

///|
/// Validates an inner `Expr` occurring inside a `PolicyExpr` (either `PolicySpec.predicate`
/// with `host_entity = Some(ent)` or `InteractionDecl.caller_policy` with `host_entity = None`,
/// switching to `Some(has_ent)` inside `PolicyExpr::Has(has_ent, _)`).
/// Enforces entity & column existence, rejects `CauseCol`/`CausePk`/`JoinCol`/`ArgField`,
/// rejects bare top-level `TargetCol`/`TargetPk` when `host_entity is None`, and rejects
/// cross-entity `TargetCol(entity != host_ent)` (`R2-A-05`).
fn validate_policy_inner_expr(
  ctx : CompileCtx,
  context : String,
  host_entity : String?,
  expr : @ontology.Expr,
  param_types~ : Map[String, @ontology.ColumnValueType]? = None,
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::Param(p) =>
      match param_types {
        Some(pt) =>
          match pt.get(p) {
            Some(ty) if is_array_param_type(ty) =>
              raise PlanError::InvalidCauseTrigger(
                decl=context,
                reason="array parameter '\{p}' can only be used inside InParam or NotInParam",
              )
            _ => ()
          }
        None => ()
      }
    @ontology.Expr::TargetPk =>
      match host_entity {
        Some(_) => ()
        None =>
          raise PlanError::InvalidCauseTrigger(
            decl=context,
            reason="top-level caller_policy cannot reference bare TargetPk outside PolicyExpr::Has",
          )
      }
    @ontology.Expr::TargetVersion =>
      match host_entity {
        Some(_) => ()
        None =>
          raise PlanError::InvalidCauseTrigger(
            decl=context,
            reason="top-level caller_policy cannot reference bare TargetVersion outside PolicyExpr::Has",
          )
      }
    @ontology.Expr::TargetCol(entity~, col~) =>
      match host_entity {
        None =>
          raise PlanError::InvalidCauseTrigger(
            decl=context,
            reason="top-level caller_policy cannot reference bare TargetCol '\{entity}.\{col}' outside PolicyExpr::Has",
          )
        Some(he) => {
          if entity != he {
            raise PlanError::InvalidCauseTrigger(
              decl=context,
              reason="policy TargetCol entity '\{entity}' does not match scope entity '\{he}'",
            )
          }
          if col != "id" &&
            col != "_version" &&
            !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
            raise PlanError::UnknownColumn(entity~, col~, context~)
          }
        }
      }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      if !ctx.entities.contains(entity) {
        raise PlanError::UnknownEntity(entity~, context~)
      }
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(entity~, col~, context~)
      }
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        row_id_expr,
        param_types~,
      )
    }
    @ontology.Expr::CauseCol(entity~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=context,
        reason="policy expression cannot reference CauseCol '\{entity}.\{col}'",
      )
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidCauseTrigger(
        decl=context,
        reason="policy expression cannot reference CausePk",
      )
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=context,
        reason="policy expression cannot reference JoinCol '\{join_alias}.\{col}'",
      )
    @ontology.Expr::ArgField(name) =>
      raise PlanError::InvalidCauseTrigger(
        decl=context,
        reason="policy expression cannot reference ArgField '\{name}'",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_policy_inner_expr(ctx, context, host_entity, inner, param_types~)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_policy_inner_expr(ctx, context, host_entity, lhs, param_types~)
      validate_policy_inner_expr(ctx, context, host_entity, rhs, param_types~)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_policy_inner_expr(ctx, context, host_entity, cond, param_types~)
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        then_expr,
        param_types~,
      )
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        else_expr,
        param_types~,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        col_expr,
        param_types~,
      )
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        fallback,
        param_types~,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      match check_round_div_scale(out_scale) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=context, reason~)
        None => ()
      }
      validate_policy_inner_expr(ctx, context, host_entity, lhs, param_types~)
      validate_policy_inner_expr(ctx, context, host_entity, rhs, param_types~)
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=context, reason~)
        None => ()
      }
      for kv in fields {
        validate_policy_inner_expr(
          ctx,
          context,
          host_entity,
          kv.1,
          param_types~,
        )
      }
    }
    @ontology.Expr::InParam(expr=inner, param~) => {
      validate_policy_inner_expr(ctx, context, host_entity, inner, param_types~)
      match param_types {
        Some(pt) =>
          match
            check_in_param_types(ctx, "InParam", inner, param, pt, Map([])) {
            Some(reason) =>
              raise PlanError::InvalidCauseTrigger(decl=context, reason~)
            None => ()
          }
        None => ()
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      validate_policy_inner_expr(ctx, context, host_entity, inner, param_types~)
      match param_types {
        Some(pt) =>
          match
            check_in_param_types(ctx, "NotInParam", inner, param, pt, Map([])) {
            Some(reason) =>
              raise PlanError::InvalidCauseTrigger(decl=context, reason~)
            None => ()
          }
        None => ()
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      validate_policy_inner_expr(ctx, context, host_entity, inner, param_types~)
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        prefix,
        param_types~,
      )
      let pt = param_types.unwrap_or(Map([]))
      match check_starts_with_types(ctx, inner, prefix, pt, Map([])) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=context, reason~)
        None => ()
      }
    }
  }
}

///|
/// Exhaustively validates entities, columns, scope rules, and forbidden AST nodes across a
/// `PolicyExpr` (`R2-A-05`).
fn validate_policy_expr_ast(
  ctx : CompileCtx,
  context : String,
  host_entity : String?,
  pe : @ontology.PolicyExpr,
  param_types~ : Map[String, @ontology.ColumnValueType]? = None,
) -> Unit raise PlanError {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => ()
    @ontology.PolicyExpr::OnlyBy(col~) =>
      match host_entity {
        None =>
          raise PlanError::InvalidCauseTrigger(
            decl=context,
            reason="top-level caller_policy cannot use PolicyExpr::OnlyBy('\{col}') outside PolicyExpr::Has",
          )
        Some(he) =>
          if col != "id" &&
            col != "_version" &&
            !ctx.columns.contains(@ontology.ColRef::new(he, col)) {
            raise PlanError::UnknownColumn(entity=he, col~, context~)
          }
      }
    @ontology.PolicyExpr::Predicate(expr) =>
      validate_policy_inner_expr(ctx, context, host_entity, expr, param_types~)
    @ontology.PolicyExpr::Has(entity~, predicate~) => {
      if !ctx.entities.contains(entity) {
        raise PlanError::UnknownEntity(entity~, context~)
      }
      validate_policy_expr_ast(
        ctx,
        context,
        Some(entity),
        predicate,
        param_types~,
      )
    }
    @ontology.PolicyExpr::IsLive(subject_expr~, ..) =>
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        subject_expr,
        param_types~,
      )
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity~,
      subject_expr~,
      live_col~,
      ..
    ) => {
      if !ctx.entities.contains(subject_entity) {
        raise PlanError::UnknownEntity(entity=subject_entity, context~)
      }
      match live_col {
        Some(lc) =>
          if lc != "id" &&
            !ctx.columns.contains(@ontology.ColRef::new(subject_entity, lc)) {
            raise PlanError::UnknownColumn(
              entity=subject_entity,
              col=lc,
              context~,
            )
          }
        None => ()
      }
      validate_policy_inner_expr(
        ctx,
        context,
        host_entity,
        subject_expr,
        param_types~,
      )
    }
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      validate_policy_expr_ast(ctx, context, host_entity, a, param_types~)
      validate_policy_expr_ast(ctx, context, host_entity, b, param_types~)
    }
    @ontology.PolicyExpr::Not(inner) =>
      validate_policy_expr_ast(ctx, context, host_entity, inner, param_types~)
  }
}

///|
/// Validates all `EntitySpec.vector_indexes`, `PolicySpec`s, and `InteractionDecl.outcome`s.
fn validate_vector_indexes_policies_and_outcomes(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  subject_entities : Array[String],
) -> Unit raise PlanError {
  // 1. Validate declared vector indexes on every entity
  for ent_name in ctx.entity_names {
    let ent = ctx.entities[ent_name]
    let seen_names : Map[String, Bool] = Map([])
    for vi in ent.vector_indexes() {
      if seen_names.contains(vi.name) {
        raise PlanError::InvalidVectorIndexDeclaration(
          entity=ent_name,
          index=vi.name,
          reason="duplicate vector index name",
        )
      }
      seen_names[vi.name] = true
      let vcr = @ontology.ColRef::new(ent_name, vi.vector_col)
      match ctx.columns.get(vcr) {
        Some(cdecl) => {
          match cdecl.sensitivity {
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::SecretPersonal(..) =>
              raise PlanError::SecretColumnProjectionForbidden(
                context="vector_index:\{vi.name}",
                entity=ent_name,
                col=vi.vector_col,
              )
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..) => ()
          }
          match cdecl.value_type {
            @ontology.ColumnValueType::Vector(..) => ()
            _ =>
              raise PlanError::InvalidVectorIndexDeclaration(
                entity=ent_name,
                index=vi.name,
                reason="column '\{vi.vector_col}' is not a Vector column",
              )
          }
        }
        None =>
          raise PlanError::UnknownColumn(
            entity=ent_name,
            col=vi.vector_col,
            context="vector_index:\{vi.name}",
          )
      }
      match vi.partition_pred {
        Some((pcol, _)) =>
          match ctx.columns.get(@ontology.ColRef::new(ent_name, pcol)) {
            None =>
              raise PlanError::UnknownColumn(
                entity=ent_name,
                col=pcol,
                context="vector_index_partition:\{vi.name}",
              )
            Some(pcdecl) => {
              match pcdecl.sensitivity {
                @ontology.FieldSensitivity::Secret
                | @ontology.FieldSensitivity::SecretPersonal(..) =>
                  raise PlanError::SecretColumnProjectionForbidden(
                    context="vector_index_partition:\{vi.name}",
                    entity=ent_name,
                    col=pcol,
                  )
                @ontology.FieldSensitivity::Public
                | @ontology.FieldSensitivity::Personal(..) => ()
              }
              match pcdecl.value_type {
                @ontology.ColumnValueType::Vector(..)
                | @ontology.ColumnValueType::Bytes
                | @ontology.ColumnValueType::Json
                | @ontology.ColumnValueType::TextArray
                | @ontology.ColumnValueType::IntArray =>
                  raise PlanError::InvalidVectorIndexDeclaration(
                    entity=ent_name,
                    index=vi.name,
                    reason="partition predicate column '\{pcol}' must be scalar",
                  )
                _ => ()
              }
            }
          }
        None => ()
      }
    }
  }

  // 2. Validate policies (including Q5 IsLive dual-layer lock, Q7 OnlyToExclude, Q8 CountOnly)
  let ent_has_positive_policy : Map[String, Bool] = Map([])
  let ent_has_only_to_exclude : Map[String, Bool] = Map([])
  for pol in all_policies {
    if !ctx.entities.contains(pol.entity) {
      raise PlanError::UnknownEntity(
        entity=pol.entity,
        context="policy:\{pol.name}",
      )
    }
    for col in pol.shows_cols {
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(pol.entity, col)) {
        raise PlanError::UnknownColumn(
          entity=pol.entity,
          col~,
          context="policy_shows:\{pol.name}",
        )
      }
    }
    match pol.mode {
      @ontology.PolicyMode::Allow => {
        ent_has_positive_policy[pol.entity] = true
        if policy_expr_contains_only_to_exclude(pol.predicate) {
          raise PlanError::OnlyToExcludeCannotGrantAccess(
            context="policy:\{pol.name}",
            entity=pol.entity,
          )
        }
      }
      @ontology.PolicyMode::OnlyBy(col~) => {
        ent_has_positive_policy[pol.entity] = true
        if col != "id" &&
          !ctx.columns.contains(@ontology.ColRef::new(pol.entity, col)) {
          raise PlanError::UnknownColumn(
            entity=pol.entity,
            col~,
            context="policy_only_by:\{pol.name}",
          )
        }
        if policy_expr_contains_only_to_exclude(pol.predicate) {
          raise PlanError::OnlyToExcludeCannotGrantAccess(
            context="policy:\{pol.name}",
            entity=pol.entity,
          )
        }
      }
      @ontology.PolicyMode::CountOnly => {
        ent_has_positive_policy[pol.entity] = true
        if pol.shows_cols.length() > 0 {
          raise PlanError::CountOnlyViolation(
            query="policy:\{pol.name}",
            entity=pol.entity,
            reason="CountOnly policy must not declare non-empty shows_cols (Q8)",
          )
        }
        if policy_expr_contains_only_to_exclude(pol.predicate) {
          raise PlanError::OnlyToExcludeCannotGrantAccess(
            context="policy:\{pol.name}",
            entity=pol.entity,
          )
        }
      }
      @ontology.PolicyMode::OnlyToExclude => {
        ent_has_only_to_exclude[pol.entity] = true
        if policy_expr_contains_only_to_exclude(pol.predicate) {
          raise PlanError::OnlyToExcludeCannotGrantAccess(
            context="policy:\{pol.name}",
            entity=pol.entity,
          )
        }
        // Q7: OnlyToExclude policies cannot accept caller parameter probes
        match find_first_param_in_policy_expr(pol.predicate) {
          Some(bad_param) =>
            raise PlanError::OnlyToExcludeParamProbeForbidden(
              policy=pol.name,
              entity=pol.entity,
              param=bad_param,
            )
          None => ()
        }
      }
    }
    // Q5: Validate IsLive / IsLiveEntity inside every policy predicate
    validate_is_live_in_policy_expr(
      ctx,
      all_policies,
      subject_entities,
      "policy:\{pol.name}",
      Some(pol.entity),
      pol.predicate,
    )
    validate_policy_expr_ast(
      ctx,
      "policy:\{pol.name}",
      Some(pol.entity),
      pol.predicate,
    )
  }

  // Q7: Reject entities that declare OnlyToExclude with zero positive Allow/OnlyBy/CountOnly policies
  for ent_name, _ in ent_has_only_to_exclude {
    if !ent_has_positive_policy.contains(ent_name) {
      raise PlanError::OnlyToExcludeCannotGrantAccess(
        context="entity_policies:\{ent_name}",
        entity=ent_name,
      )
    }
  }

  // Q5 + R2-A-05 + F-02: Validate IsLive / IsLiveEntity and full AST inside every interaction's
  // `caller_policy` and ordered `caller_guards` (rejecting empty guard codes).
  for inter in ctx.all_interactions {
    let inter_pt : Map[String, @ontology.ColumnValueType] = Map([])
    for p in inter.params {
      inter_pt[p.name] = p.value_type
    }
    match inter.caller_policy {
      Some(cp) => {
        if policy_expr_contains_only_to_exclude(cp) {
          raise PlanError::OnlyToExcludeCannotGrantAccess(
            context="interaction_caller_policy:\{inter.name}",
            entity=inter.name,
          )
        }
        validate_is_live_in_policy_expr(
          ctx,
          all_policies,
          subject_entities,
          "interaction_caller_policy:\{inter.name}",
          None,
          cp,
        )
        validate_policy_expr_ast(
          ctx,
          "interaction_caller_policy:\{inter.name}",
          None,
          cp,
          param_types=Some(inter_pt),
        )
      }
      None => ()
    }
    for cg in inter.caller_guards {
      let (guard_code, guard_pe) = cg
      if guard_code.length() == 0 {
        raise PlanError::InvalidCauseTrigger(
          decl="interaction_caller_guard:\{inter.name}",
          reason="caller_guards entry must declare a non-empty refusal code",
        )
      }
      let gctx = "interaction_caller_guard:\{inter.name}:\{guard_code}"
      if policy_expr_contains_only_to_exclude(guard_pe) {
        raise PlanError::OnlyToExcludeCannotGrantAccess(
          context=gctx,
          entity=inter.name,
        )
      }
      validate_is_live_in_policy_expr(
        ctx,
        all_policies,
        subject_entities,
        gctx,
        None,
        guard_pe,
      )
      validate_policy_expr_ast(
        ctx,
        gctx,
        None,
        guard_pe,
        param_types=Some(inter_pt),
      )
    }
  }

  // 3. Validate all 4 constructors of `OutcomeSpec` on every interaction (`D-07.3`, `DEF-C40-03`)
  for inter in ctx.all_interactions {
    match inter.outcome {
      @ontology.OutcomeSpec::Unit => ()
      @ontology.OutcomeSpec::CreatedIds(entity~) => {
        if !ctx.entities.contains(entity) {
          raise PlanError::UnknownEntity(
            entity~,
            context="interaction_outcome:\{inter.name}",
          )
        }
        let (count_only_mode, _) = compute_entity_visible_cols(
          all_policies, entity,
        )
        if count_only_mode {
          raise PlanError::OutcomeColumnNotVisible(
            interaction=inter.name,
            entity~,
            col="id",
          )
        }
      }
      @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
        if !ctx.entities.contains(entity) {
          raise PlanError::UnknownEntity(
            entity~,
            context="interaction_outcome:\{inter.name}",
          )
        }
        let (count_only_mode, visible_cols) = compute_entity_visible_cols(
          all_policies, entity,
        )
        if count_only_mode {
          raise PlanError::OutcomeColumnNotVisible(
            interaction=inter.name,
            entity~,
            col="_version",
          )
        }
        check_col_not_secret_and_visible(
          ctx,
          "interaction_outcome:\{inter.name}",
          inter.name,
          entity,
          "_version",
          visible_cols,
          is_outcome=true,
        )
      }
      @ontology.OutcomeSpec::Projected(entity~, cols~) => {
        if !ctx.entities.contains(entity) {
          raise PlanError::UnknownEntity(
            entity~,
            context="interaction_outcome:\{inter.name}",
          )
        }
        let (count_only_mode, visible_cols) = compute_entity_visible_cols(
          all_policies, entity,
        )
        if count_only_mode {
          raise PlanError::OutcomeColumnNotVisible(
            interaction=inter.name,
            entity~,
            col="id",
          )
        }
        for pcol in cols {
          if pcol.entity() != entity {
            raise PlanError::UnknownEntity(
              entity=pcol.entity(),
              context="interaction_outcome_col:\{inter.name}",
            )
          }
          check_col_not_secret_and_visible(
            ctx,
            "interaction_outcome:\{inter.name}",
            inter.name,
            entity,
            pcol.col(),
            visible_cols,
            is_outcome=true,
          )
        }
      }
    }
  }
}

///|
/// Validates all `QuerySpec`s and builds `CompiledQueryPlan`s including dual-mode
/// `Nearest` Mode A vs Mode B static decision (`D-07.2`, `codex-review-r4 #12`).
fn validate_and_compile_queries(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
) -> Array[CompiledQueryPlan] raise PlanError {
  let out : Array[CompiledQueryPlan] = []
  let seen_q : Map[String, Bool] = Map([])

  for q in ctx.all_queries {
    if seen_q.contains(q.name) {
      raise PlanError::DuplicateQueryDeclaration(query=q.name)
    }
    seen_q[q.name] = true
    if q.entity.has_prefix("_") {
      raise PlanError::InvalidQuerySpec(
        query=q.name,
        reason="direct public query over internal system table '\{q.entity}' is forbidden (O5)",
      )
    }
    let root_spec = match ctx.entities.get(q.entity) {
      None =>
        raise PlanError::UnknownEntity(
          entity=q.entity,
          context="query:\{q.name}",
        )
      Some(s) => s
    }

    // Collect applicable policies on root entity
    let app_policies : Array[@ontology.PolicySpec] = []
    let mut has_row_excluding_policy = false
    let mut has_non_onlyby_allow = false
    let onlyby_cols : Array[String] = []
    for pol in all_policies {
      if pol.entity == q.entity {
        app_policies.push(pol)
        let nested_ob : Array[String] = []
        collect_onlyby_cols_from_policy_expr(pol.predicate, nested_ob)
        for nc in nested_ob {
          if !onlyby_cols.contains(nc) {
            onlyby_cols.push(nc)
          }
        }
        match pol.mode {
          @ontology.PolicyMode::Allow => {
            if nested_ob.length() == 0 {
              has_non_onlyby_allow = true
            }
            if pol.predicate != @ontology.PolicyExpr::AllowAll {
              has_row_excluding_policy = true
            }
          }
          @ontology.PolicyMode::OnlyBy(col~) => {
            has_row_excluding_policy = true
            if !onlyby_cols.contains(col) {
              onlyby_cols.push(col)
            }
          }
          @ontology.PolicyMode::CountOnly
          | @ontology.PolicyMode::OnlyToExclude =>
            has_row_excluding_policy = true
        }
      }
    }
    let (count_only_mode, root_visible_cols) = compute_entity_visible_cols(
      all_policies,
      q.entity,
    )

    // Q6 + DEF-C40-04: Single source of truth for `OnlyBy(col)` parameter resolution across
    // `src/plan`, `src/sql_compiler`, and `src/engine`:
    // - Resolves either an explicitly bound `TargetCol(col) == Param(p)` in `q.filter` OR a
    //   declared parameter named `col` in `q.params`;
    // - When no alternative non-OnlyBy `Allow` exists, the resolved param MUST be `required: true`;
    // - When a disjunctive non-OnlyBy `Allow` exists, an omitted `OnlyBy` param simply causes the
    //   `OnlyBy` branch to evaluate to `FALSE` without blocking the `Allow` branch.
    let onlyby_bindings : Array[(String, String)] = []
    if onlyby_cols.length() > 0 {
      let all_params : Map[String, Bool] = Map([])
      let req_params : Map[String, Bool] = Map([])
      for p in q.params {
        if !is_array_param_type(p.value_type) {
          all_params[p.name] = true
          if p.required {
            req_params[p.name] = true
          }
        }
      }
      for ob_col in onlyby_cols {
        let filter_param = match q.filter {
          Some(qf) =>
            find_filter_bound_param_for_col(
              qf.expr(),
              q.entity,
              ob_col,
              if has_non_onlyby_allow {
                all_params
              } else {
                req_params
              },
            )
          None => None
        }
        match filter_param {
          Some(pname) => onlyby_bindings.push((ob_col, pname))
          None =>
            if !has_non_onlyby_allow {
              if req_params.contains(ob_col) {
                onlyby_bindings.push((ob_col, ob_col))
              } else {
                raise PlanError::OnlyByPredicateMissing(
                  query=q.name,
                  entity=q.entity,
                  col=ob_col,
                )
              }
            } else if all_params.contains(ob_col) {
              onlyby_bindings.push((ob_col, ob_col))
            }
        }
      }
    }

    // Validate multi-hop `LEFT JOIN` path chain (`DEF-C40-02`: check FK & ref visibility)
    let join_entities : Map[String, String] = Map([])
    for hop in q.joins {
      if hop.target_entity.has_prefix("_") {
        raise PlanError::InvalidQuerySpec(
          query=q.name,
          reason="join over internal system table '\{hop.target_entity}' is forbidden (O5)",
        )
      }
      if hop.join_alias == "" ||
        hop.join_alias == "t" ||
        join_entities.contains(hop.join_alias) {
        raise PlanError::InvalidQuerySpec(
          query=q.name,
          reason="invalid or duplicate join alias '\{hop.join_alias}'",
        )
      }
      let from_ent = if hop.from_alias == "" || hop.from_alias == "t" {
        q.entity
      } else {
        match join_entities.get(hop.from_alias) {
          Some(fe) => fe
          None =>
            raise PlanError::InvalidQuerySpec(
              query=q.name,
              reason="join hop '\{hop.join_alias}' references unknown prior alias '\{hop.from_alias}'",
            )
        }
      }
      let (from_co, from_vis) = compute_entity_visible_cols(
        all_policies, from_ent,
      )
      if from_co {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=from_ent,
          reason="cannot LEFT JOIN from CountOnly entity '\{from_ent}'",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_join_fk:\{q.name}",
        q.name,
        from_ent,
        hop.from_fk_col,
        from_vis,
      )
      if !ctx.entities.contains(hop.target_entity) {
        raise PlanError::UnknownEntity(
          entity=hop.target_entity,
          context="query_join_target:\{q.name}",
        )
      }
      let (tgt_co, tgt_vis) = compute_entity_visible_cols(
        all_policies,
        hop.target_entity,
      )
      if tgt_co {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=hop.target_entity,
          reason="cannot LEFT JOIN CountOnly entity '\{hop.target_entity}'",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_join_ref:\{q.name}",
        q.name,
        hop.target_entity,
        hop.target_ref_col,
        tgt_vis,
      )
      join_entities[hop.join_alias] = hop.target_entity
    }

    // Validate projections & Q8/Q9 CountOnly strict scalar-only enforcement (no rows, no cursor)
    let is_group_query = q.group_by.length() > 0 || q.aggregates.length() > 0
    if count_only_mode {
      if q.projections.length() > 0 ||
        q.join_projections.length() > 0 ||
        q.computed_projections.length() > 0 {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=q.entity,
          reason="CountOnly policy forbids row-returning projections (Q8)",
        )
      }
      if q.order_by.length() > 0 || q.limit is Some(_) {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=q.entity,
          reason="CountOnly policy forbids cursor pagination, limit, and order_by (Q9)",
        )
      }
      if q.group_by.length() > 0 || q.nearest is Some(_) {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=q.entity,
          reason="CountOnly policy allows only scalar CountAll without GROUP BY or Nearest (Q8/Q9)",
        )
      }
      if q.aggregates.length() == 0 {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=q.entity,
          reason="CountOnly policy requires scalar CountAll aggregate (Q8)",
        )
      }
      for agg in q.aggregates {
        match agg.op {
          @ontology.QueryAggOp::CountAll => ()
          @ontology.QueryAggOp::CountCol(..)
          | @ontology.QueryAggOp::Sum(..)
          | @ontology.QueryAggOp::Min(..)
          | @ontology.QueryAggOp::Max(..)
          | @ontology.QueryAggOp::Avg(..) =>
            raise PlanError::CountOnlyViolation(
              query=q.name,
              entity=q.entity,
              reason="CountOnly policy forbids column-reading aggregates (Q8/Q13)",
            )
        }
      }
    }
    for pcol in q.projections {
      if pcol.entity() != q.entity {
        raise PlanError::InvalidQuerySpec(
          query=q.name,
          reason="projection column '\{pcol.entity()}.\{pcol.col()}' does not belong to root entity '\{q.entity}'",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_projection:\{q.name}",
        q.name,
        q.entity,
        pcol.col(),
        root_visible_cols,
      )
    }
    for jp in q.join_projections {
      let (jalias, jcol, _) = jp
      match join_entities.get(jalias) {
        None =>
          raise PlanError::InvalidQuerySpec(
            query=q.name,
            reason="join_projection references unknown join alias '\{jalias}'",
          )
        Some(jent) => {
          let (j_co, jvis) = compute_entity_visible_cols(all_policies, jent)
          if j_co {
            raise PlanError::CountOnlyViolation(
              query=q.name,
              entity=jent,
              reason="cannot project column from CountOnly joined entity '\{jent}'",
            )
          }
          check_col_not_secret_and_visible(
            ctx,
            "query_join_projection:\{q.name}",
            q.name,
            jent,
            jcol,
            jvis,
          )
        }
      }
    }
    // Build query parameter type map for `InParam` / `NotInParam` / `StartsWith` validation (`F-03`).
    let q_param_types : Map[String, @ontology.ColumnValueType] = Map([])
    for p in q.params {
      q_param_types[p.name] = p.value_type
    }
    for pol in app_policies {
      validate_policy_expr_ast(
        ctx,
        "query_policy:\{q.name}:\{pol.name}",
        Some(q.entity),
        pol.predicate,
        param_types=Some(q_param_types),
      )
    }
    // `R3-A-05`: Validate PolicySpec parameters on all `q.joins` target entities as well.
    let validated_join_pol_ents : Map[String, Bool] = Map([])
    for hop in q.joins {
      if !validated_join_pol_ents.contains(hop.target_entity) {
        validated_join_pol_ents[hop.target_entity] = true
        for pol in all_policies {
          if pol.entity == hop.target_entity {
            validate_policy_expr_ast(
              ctx,
              "query_join_policy:\{q.name}:\{hop.join_alias}:\{pol.name}",
              Some(hop.target_entity),
              pol.predicate,
              param_types=Some(q_param_types),
            )
          }
        }
      }
    }

    // Q2/Q3: Validate computed projection expressions (e.g. `VisibleOr` or computed fields)
    for cp in q.computed_projections {
      let (_, cexpr) = cp
      validate_query_expr(
        ctx,
        q.name,
        q.entity,
        join_entities,
        root_visible_cols,
        all_policies,
        cexpr,
        param_types=q_param_types,
      )
    }

    // Validate filter expression
    match q.filter {
      Some(qf) =>
        validate_query_expr(
          ctx,
          q.name,
          q.entity,
          join_entities,
          root_visible_cols,
          all_policies,
          qf.expr(),
          param_types=q_param_types,
        )
      None => ()
    }

    // Q4: Validate related-table EXISTS / count filters against related entity's visible columns
    for rf in q.rel_filters {
      let (t_ent, t_fk, r_ref, pred_opt, rhs_opt) = match rf {
        @ontology.QueryRelFilter::RelExists(
          target_entity~,
          target_fk_col~,
          root_ref_col~,
          predicate~,
        ) => (target_entity, target_fk_col, root_ref_col, predicate, None)
        @ontology.QueryRelFilter::RelCountCmp(
          target_entity~,
          target_fk_col~,
          root_ref_col~,
          predicate~,
          rhs~,
          ..
        ) => (target_entity, target_fk_col, root_ref_col, predicate, Some(rhs))
      }
      if t_ent.has_prefix("_") {
        raise PlanError::InvalidQuerySpec(
          query=q.name,
          reason="rel_filter over internal system table '\{t_ent}' is forbidden (O5)",
        )
      }
      if !ctx.entities.contains(t_ent) {
        raise PlanError::UnknownEntity(
          entity=t_ent,
          context="query_rel_filter:\{q.name}",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_rel_filter_root:\{q.name}",
        q.name,
        q.entity,
        r_ref,
        root_visible_cols,
      )
      let (rel_co, rel_vis) = compute_entity_visible_cols(all_policies, t_ent)
      if rel_co {
        raise PlanError::CountOnlyViolation(
          query=q.name,
          entity=t_ent,
          reason="rel_filter cannot correlate against CountOnly entity '\{t_ent}'",
        )
      }
      check_col_not_secret_and_visible(
        ctx,
        "query_rel_filter_fk:\{q.name}",
        q.name,
        t_ent,
        t_fk,
        rel_vis,
      )
      // `R3-A-05`: Validate PolicySpec parameters on every `q.rel_filters` target entity.
      for pol in all_policies {
        if pol.entity == t_ent {
          validate_policy_expr_ast(
            ctx,
            "query_rel_filter_policy:\{q.name}:\{t_ent}:\{pol.name}",
            Some(t_ent),
            pol.predicate,
            param_types=Some(q_param_types),
          )
        }
      }
      match pred_opt {
        Some(pred) =>
          validate_query_expr(
            ctx,
            q.name,
            t_ent,
            Map([]),
            rel_vis,
            all_policies,
            pred,
            param_types=q_param_types,
          )
        None => ()
      }
      match rhs_opt {
        Some(rhs) =>
          validate_query_expr(
            ctx,
            q.name,
            q.entity,
            join_entities,
            root_visible_cols,
            all_policies,
            rhs,
            param_types=q_param_types,
          )
        None => ()
      }
    }

    // Validate GROUP BY and aggregates
    for gcol in q.group_by {
      check_col_not_secret_and_visible(
        ctx,
        "query_group_by:\{q.name}",
        q.name,
        q.entity,
        gcol,
        root_visible_cols,
      )
    }
    for agg in q.aggregates {
      match agg.op {
        @ontology.QueryAggOp::CountAll => ()
        @ontology.QueryAggOp::CountCol(col~)
        | @ontology.QueryAggOp::Sum(col~, ..)
        | @ontology.QueryAggOp::Min(col~)
        | @ontology.QueryAggOp::Max(col~) =>
          check_col_not_secret_and_visible(
            ctx,
            "query_aggregate:\{q.name}",
            q.name,
            q.entity,
            col,
            root_visible_cols,
          )
        @ontology.QueryAggOp::Avg(col~, out_precision~, out_scale~, ..) => {
          check_col_not_secret_and_visible(
            ctx,
            "query_aggregate:\{q.name}",
            q.name,
            q.entity,
            col,
            root_visible_cols,
          )
          if out_precision < 1 ||
            out_precision > 18 ||
            out_scale < 0 ||
            out_scale > out_precision {
            raise PlanError::InvalidQuerySpec(
              query=q.name,
              reason="AVG out_precision/out_scale (\{out_precision}, \{out_scale}) out of valid Decimal(1..18) bounds",
            )
          }
          match ctx.columns.get(@ontology.ColRef::new(q.entity, col)) {
            Some(cdecl) =>
              match cdecl.value_type {
                @ontology.ColumnValueType::Int64
                | @ontology.ColumnValueType::Decimal(..) => ()
                _ =>
                  raise PlanError::InvalidQuerySpec(
                    query=q.name,
                    reason="AVG column '\{col}' must be Int64 or Decimal",
                  )
              }
            None => ()
          }
        }
      }
    }

    // Validate ORDER BY and detect erasable Personal sort column fallback
    let mut has_erasable_sort_col = false
    let eff_order : Array[(String, @ontology.SortDir)] = []
    for ob in q.order_by {
      let (ocol, odir) = ob
      check_col_not_secret_and_visible(
        ctx,
        "query_order_by:\{q.name}",
        q.name,
        q.entity,
        ocol,
        root_visible_cols,
      )
      if ocol != "id" {
        match ctx.columns.get(@ontology.ColRef::new(q.entity, ocol)) {
          Some(cdecl) =>
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Personal(..)
              | @ontology.FieldSensitivity::SecretPersonal(..) =>
                has_erasable_sort_col = true
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Secret => ()
            }
          None => ()
        }
        eff_order.push((ocol, odir))
      }
    }
    if has_erasable_sort_col {
      ctx.listing_items.push({
        category: "cursor_immutable_anchor_fallback",
        subject: "\{q.entity}:\{q.name}",
        detail: "order_by references erasable Personal column; cursor continuation falls back to immutable id anchor",
      })
    }

    // Validate NearestSpec and determine Mode A (AuthorizedExact) vs Mode B (HnswApprox)
    let nearest_mode : NearestExecutionMode? = match q.nearest {
      None => None
      Some(ns) => {
        if is_group_query {
          raise PlanError::InvalidQuerySpec(
            query=q.name,
            reason="cannot combine Nearest with GROUP BY or aggregates",
          )
        }
        if ns.limit <= 0 {
          raise PlanError::InvalidQuerySpec(
            query=q.name,
            reason="Nearest limit must be > 0",
          )
        }
        if ns.ann_k < ns.limit {
          raise PlanError::InvalidQuerySpec(
            query=q.name,
            reason="Nearest ann_k (\{ns.ann_k}) must be >= limit (\{ns.limit})",
          )
        }
        match q_param_types.get(ns.param_name) {
          Some(ty) if is_array_param_type(ty) =>
            raise PlanError::InvalidQuerySpec(
              query=q.name,
              reason="Nearest param_name '\{ns.param_name}' cannot be an array parameter",
            )
          _ => ()
        }
        // Enforce Secret & policy visibility (`root_visible_cols`) on BOTH `vector_col`
        // and `partition_literal` via `check_col_not_secret_and_visible` (`DEF-C31-01`).
        check_col_not_secret_and_visible(
          ctx,
          "query_nearest:\{q.name}",
          q.name,
          q.entity,
          ns.vector_col,
          root_visible_cols,
        )
        let vcr = @ontology.ColRef::new(q.entity, ns.vector_col)
        match ctx.columns.get(vcr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=q.entity,
              col=ns.vector_col,
              context="query_nearest:\{q.name}",
            )
          Some(cdecl) =>
            match cdecl.value_type {
              @ontology.ColumnValueType::Vector(..) => ()
              _ =>
                raise PlanError::InvalidQuerySpec(
                  query=q.name,
                  reason="Nearest column '\{ns.vector_col}' is not a Vector column",
                )
            }
        }
        match ns.partition_literal {
          Some((pcol, _)) =>
            check_col_not_secret_and_visible(
              ctx,
              "query_nearest_partition:\{q.name}",
              q.name,
              q.entity,
              pcol,
              root_visible_cols,
            )
          None => ()
        }

        // Inspect physical VectorIndexDecls on `(q.entity, ns.vector_col)` (codex-review-r4 #12)
        let mut has_global_hnsw = false
        let mut has_any_partial_hnsw = false
        let mut matching_partial_idx : @ontology.VectorIndexDecl? = None
        let mut matching_global_idx : @ontology.VectorIndexDecl? = None
        for vi in root_spec.vector_indexes() {
          if vi.vector_col == ns.vector_col {
            match vi.partition_pred {
              None => {
                has_global_hnsw = true
                if vi.metric == ns.metric {
                  matching_global_idx = Some(vi)
                }
              }
              Some(pp) => {
                has_any_partial_hnsw = true
                match ns.partition_literal {
                  Some(qpp) =>
                    if pp == qpp && vi.metric == ns.metric {
                      matching_partial_idx = Some(vi)
                    }
                  None => ()
                }
              }
            }
          }
        }

        let coexisting_global_and_partial = has_global_hnsw &&
          has_any_partial_hnsw
        if ns.force_exact {
          ctx.listing_items.push({
            category: "nearest_mode_a_fallback",
            subject: "\{q.entity}:\{q.name}",
            detail: "Mode A (AuthorizedExact): force_exact=true (deterministic exact distance sort)",
          })
          Some(NearestExecutionMode::AuthorizedExact)
        } else if coexisting_global_and_partial {
          ctx.listing_items.push({
            category: "nearest_mode_a_fallback",
            subject: "\{q.entity}:\{q.name}",
            detail: "Mode A (AuthorizedExact): coexisting global + partial HNSW on \{q.entity}.\{ns.vector_col} forbids Mode B HNSW",
          })
          Some(NearestExecutionMode::AuthorizedExact)
        } else if !has_row_excluding_policy &&
          !has_any_partial_hnsw &&
          (!has_global_hnsw || matching_global_idx is Some(_)) &&
          q.filter is None &&
          q.joins.length() == 0 &&
          q.rel_filters.length() == 0 &&
          ns.partition_literal is None {
          // Case B1: Public table with zero excluding policies (zero declared HNSW synthesizes
          // matching global HNSW; explicit mismatched-metric global HNSW falls back to Mode A)
          let idx_name = match matching_global_idx {
            Some(vi) => vi.name
            None => {
              let msuf = match ns.metric {
                @ontology.VectorMetric::Cosine => "cos"
                @ontology.VectorMetric::L2 => "l2"
              }
              "idx_\{q.entity}_hnsw_\{ns.vector_col}_\{msuf}"
            }
          }
          Some(
            NearestExecutionMode::HnswApprox(
              index_name=idx_name,
              partition_where=None,
            ),
          )
        } else if !has_global_hnsw &&
          matching_partial_idx is Some(pidx) &&
          ns.partition_literal is Some((pcol, plit)) &&
          q.filter is None &&
          q.joins.length() == 0 &&
          q.rel_filters.length() == 0 {
          // Case B2: Exclusive per-partition partial HNSW with static literal partition predicate.
          // Verify every policy on `q.entity` is strictly partition-only on `pcol` (no extra hidden-column policy).
          let mut all_pol_partition_only = true
          for pol in app_policies {
            match pol.mode {
              @ontology.PolicyMode::Allow =>
                if !policy_expr_is_partition_only(pol.predicate, q.entity, pcol) {
                  all_pol_partition_only = false
                  break
                }
              _ => {
                all_pol_partition_only = false
                break
              }
            }
          }
          if all_pol_partition_only {
            Some(
              NearestExecutionMode::HnswApprox(
                index_name=pidx.name,
                partition_where=Some(format_partition_where(pcol, plit)),
              ),
            )
          } else {
            ctx.listing_items.push({
              category: "nearest_mode_a_fallback",
              subject: "\{q.entity}:\{q.name}",
              detail: "Mode A (AuthorizedExact): non-partition row-excluding policy present on \{q.entity}",
            })
            Some(NearestExecutionMode::AuthorizedExact)
          }
        } else {
          ctx.listing_items.push({
            category: "nearest_mode_a_fallback",
            subject: "\{q.entity}:\{q.name}",
            detail: "Mode A (AuthorizedExact): row-excluding policy or non-literal partition predicate on \{q.entity}",
          })
          Some(NearestExecutionMode::AuthorizedExact)
        }
      }
    }

    out.push({
      name: q.name,
      entity: q.entity,
      applicable_policies: ReadOnlyArray::from_array(app_policies),
      has_row_excluding_policy,
      is_count_only: count_only_mode,
      has_non_onlyby_allow,
      onlyby_param_bindings: ReadOnlyArray::from_array(onlyby_bindings),
      has_erasable_sort_col,
      cursor_fallback_to_immutable_anchor: has_erasable_sort_col,
      nearest_mode,
      effective_order_by: ReadOnlyArray::from_array(eff_order),
    })
  }

  out
}
