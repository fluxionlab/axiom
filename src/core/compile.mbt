///|
/// Authoritative Open Schema compiler (`Schema::compile`), v2 declaration validation,
/// and compile-time security theorems 1, 2, and 3.
///
/// Strictly pure, zero FFI, zero closures, zero `Ref`, and Perceus cycle-free.

///|
fn binding_owner_display(target : BindingTarget) -> String {
  match target {
    Global(name) => name
    Entity(name) => name
    Relation(name) => name
    Property(record~, property~) => "\{record}.\{property}"
    Properties(record~, properties~) => "\{record}.[\{properties.join(",")}]"
  }
}

///|
fn binding_owner_record(target : BindingTarget) -> String? {
  match target {
    Global(_) => None
    Entity(name) => Some(name)
    Relation(name) => Some(name)
    Property(record~, ..) => Some(record)
    Properties(record~, ..) => Some(record)
  }
}

///|
fn binding_owner_label(b : ComputationBinding) -> String {
  match b.module_name {
    Some(m) => "binding(\{m}):\{b.id}"
    None => "binding:\{b.id}"
  }
}

///|
fn collect_known_fields_for_record(
  record_name : String,
  idx : SchemaIndex,
) -> Map[String, Bool] {
  let known : Map[String, Bool] = Map([])
  let visited : Map[String, Bool] = Map([])
  if idx.entity_map.contains(record_name) {
    collect_entity_known_fields(
      record_name,
      idx.entity_map,
      idx.entity_prop_maps,
      idx.entity_rel_props,
      visited,
      known,
    )
  } else if idx.relation_map.contains(record_name) {
    collect_relation_known_fields(
      record_name,
      idx.relation_map,
      idx.relation_prop_maps,
      visited,
      known,
    )
  }
  known
}

///|
fn find_declared_property_on_record(
  record_name : String,
  prop_name : String,
  idx : SchemaIndex,
) -> Property? {
  match idx.entity_map.get(record_name) {
    Some(e) =>
      match e.find_property(prop_name) {
        Some(p) => return Some(p)
        None => ()
      }
    None => ()
  }
  match idx.relation_map.get(record_name) {
    Some(r) =>
      match r.find_property(prop_name) {
        Some(p) => return Some(p)
        None => ()
      }
    None => ()
  }
  None
}

///|
fn bool_exp_contains_hierarchy_match(exp : BoolExp) -> Bool {
  match exp {
    True | False | Atom(_) | FieldRef(..) => false
    And(l, r) | Or(l, r) =>
      bool_exp_contains_hierarchy_match(l) ||
      bool_exp_contains_hierarchy_match(r)
    Not(inner) => bool_exp_contains_hierarchy_match(inner)
    HierarchyMatch(..) => true
    Exists(filter~, ..) | NotExists(filter~, ..) =>
      bool_exp_contains_hierarchy_match(filter)
  }
}

///|
fn bool_exp_contains_exists(exp : BoolExp) -> Bool {
  match exp {
    True | False | Atom(_) | FieldRef(..) | HierarchyMatch(..) => false
    And(l, r) | Or(l, r) =>
      bool_exp_contains_exists(l) || bool_exp_contains_exists(r)
    Not(inner) => bool_exp_contains_exists(inner)
    Exists(..) | NotExists(..) => true
  }
}

///|
fn validate_scalar_expr_structure(
  owner : String,
  constraint_name : String,
  expr : ScalarExpr,
) -> Unit raise SchemaError {
  match expr {
    Column(_)
    | IntLit(_)
    | FloatLit(_)
    | DecimalLit(_)
    | StringLit(_)
    | BoolLit(_)
    | NullLit => ()
    Neg(e) | Abs(e) | Not(e) | IsNull(e) | IsNotNull(e) =>
      validate_scalar_expr_structure(owner, constraint_name, e)
    Binary(lhs~, rhs~, ..)
    | Compare(lhs~, rhs~, ..)
    | And(lhs, rhs)
    | Or(lhs, rhs) => {
      validate_scalar_expr_structure(owner, constraint_name, lhs)
      validate_scalar_expr_structure(owner, constraint_name, rhs)
    }
    Coalesce(items) => {
      if items.length() == 0 {
        raise SchemaError::InvalidConstraint(
          owner~,
          constraint=constraint_name,
          detail="Coalesce requires at least one argument",
        )
      }
      for item in items {
        validate_scalar_expr_structure(owner, constraint_name, item)
      }
    }
    If(cond~, then_expr~, else_expr~) => {
      validate_scalar_expr_structure(owner, constraint_name, cond)
      validate_scalar_expr_structure(owner, constraint_name, then_expr)
      validate_scalar_expr_structure(owner, constraint_name, else_expr)
    }
  }
}

///|
fn validate_check_constraints_for_record(
  owner_name : String,
  checks : Array[CheckConstraint],
  known_fields : Map[String, Bool],
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for cc in checks {
    assert_valid_identifier("CheckConstraint", cc.name)
    if seen.contains(cc.name) {
      raise SchemaError::DuplicateName(
        kind="CheckConstraint",
        name="\{owner_name}.\{cc.name}",
      )
    }
    seen[cc.name] = true
    validate_scalar_expr_structure(owner_name, cc.name, cc.expr)
    for col in cc.expr.referenced_columns() {
      if !known_fields.contains(col) {
        raise SchemaError::UnknownReference(
          owner_kind="CheckConstraint",
          owner_name="\{owner_name}.\{cc.name}",
          ref_kind="Property",
          ref_name=col,
        )
      }
    }
  }
}

///|
fn validate_indexes_for_record(
  owner_name : String,
  indexes : Array[IndexSpec],
  known_fields : Map[String, Bool],
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for index_spec in indexes {
    assert_valid_identifier("IndexSpec", index_spec.name)
    if seen.contains(index_spec.name) {
      raise SchemaError::DuplicateName(
        kind="IndexSpec",
        name="\{owner_name}.\{index_spec.name}",
      )
    }
    seen[index_spec.name] = true
    if index_spec.columns.length() == 0 {
      raise SchemaError::InvalidIndex(
        owner=owner_name,
        index=index_spec.name,
        detail="index must declare at least one column",
      )
    }
    let seen_cols : Map[String, Bool] = Map([])
    for col in index_spec.columns {
      if seen_cols.contains(col) {
        raise SchemaError::InvalidIndex(
          owner=owner_name,
          index=index_spec.name,
          detail="duplicate column '\{col}' in index",
        )
      }
      seen_cols[col] = true
      if !known_fields.contains(col) {
        raise SchemaError::UnknownReference(
          owner_kind="IndexSpec",
          owner_name="\{owner_name}.\{index_spec.name}",
          ref_kind="Property",
          ref_name=col,
        )
      }
    }
    match index_spec.index_method {
      BTree => ()
      Gin =>
        if index_spec.unique {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="unique indexes are only supported for BTree index_method",
          )
        }
      Hnsw(m~, ef_construction~, ..) => {
        if index_spec.unique {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="unique indexes are only supported for BTree index_method",
          )
        }
        if index_spec.columns.length() != 1 {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="Hnsw index requires exactly one column",
          )
        }
        if m <= 0 || ef_construction <= 0 {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="Hnsw index requires m > 0 and ef_construction > 0",
          )
        }
      }
    }
    match index_spec.where_clause {
      None => ()
      Some(expr) => {
        if bool_exp_contains_hierarchy_match(expr) {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="partial index where_clause cannot contain HierarchyMatch",
          )
        }
        if bool_exp_contains_exists(expr) {
          raise SchemaError::InvalidIndex(
            owner=owner_name,
            index=index_spec.name,
            detail="partial index where_clause cannot contain Exists/NotExists",
          )
        }
        validate_record_match_exp(
          "IndexSpecWhere",
          "\{owner_name}.\{index_spec.name}",
          owner_name,
          expr,
          idx.entity_map,
          idx.relation_map,
          idx.entity_prop_maps,
          idx.entity_rel_props,
          idx.relation_prop_maps,
        )
      }
    }
  }
}

///|
fn validate_v2_constraints_and_indexes(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for e in schema.entities {
    let known = collect_known_fields_for_record(e.name, idx)
    validate_check_constraints_for_record(e.name, e.check_constraints, known)
    validate_indexes_for_record(e.name, e.indexes, known, idx)
  }
  for r in schema.relations {
    let known = collect_known_fields_for_record(r.name, idx)
    validate_check_constraints_for_record(r.name, r.check_constraints, known)
    validate_indexes_for_record(r.name, r.indexes, known, idx)
  }
}

///|
fn validate_join_key(
  owner : String,
  host_record : String?,
  source_record : String,
  join_key : JoinKeySpec,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  match join_key {
    RelationPath(relation_name~, direction~) =>
      match idx.relation_map.get(relation_name) {
        None =>
          raise SchemaError::UnknownReference(
            owner_kind="JoinKeySpec",
            owner_name=owner,
            ref_kind="Relation",
            ref_name=relation_name,
          )
        Some(rel) =>
          match host_record {
            None =>
              raise SchemaError::InvalidComputation(
                owner~,
                detail="JoinKeySpec::RelationPath '\{relation_name}' cannot be used on a global dictionary computation",
              )
            Some(host) => {
              let endpoints_ok = match direction {
                FromSource =>
                  (
                    entity_is_compatible_with_endpoint(
                      host,
                      rel.source,
                      idx.entity_map,
                      idx.entity_top_merged,
                    ) ||
                    rel.source == host
                  ) &&
                  (
                    source_record == rel.name ||
                    entity_is_compatible_with_endpoint(
                      source_record,
                      rel.target,
                      idx.entity_map,
                      idx.entity_top_merged,
                    ) ||
                    rel.target == source_record
                  )
                FromTarget =>
                  (
                    entity_is_compatible_with_endpoint(
                      host,
                      rel.target,
                      idx.entity_map,
                      idx.entity_top_merged,
                    ) ||
                    rel.target == host
                  ) &&
                  (
                    source_record == rel.name ||
                    entity_is_compatible_with_endpoint(
                      source_record,
                      rel.source,
                      idx.entity_map,
                      idx.entity_top_merged,
                    ) ||
                    rel.source == source_record
                  )
              }
              if !endpoints_ok {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="JoinKeySpec::RelationPath '\{relation_name}' endpoints do not align with host '\{host}' and source '\{source_record}'",
                )
              }
            }
          }
      }
    KeyEquiJoin(pairs~) => {
      if pairs.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="JoinKeySpec::KeyEquiJoin requires at least one key pair",
        )
      }
      match host_record {
        None =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="JoinKeySpec::KeyEquiJoin cannot be used on a global dictionary computation",
          )
        Some(host) => {
          let host_known = collect_known_fields_for_record(host, idx)
          let source_known = collect_known_fields_for_record(source_record, idx)
          for pair in pairs {
            if !is_valid_identifier(pair.host_property) {
              raise SchemaError::InvalidIdentifier(
                kind="JoinKeySpec.host_property",
                name=pair.host_property,
                detail="KeyEquiJoin host_property on '\{owner}' must be a valid identifier",
              )
            }
            if !is_valid_identifier(pair.source_property) {
              raise SchemaError::InvalidIdentifier(
                kind="JoinKeySpec.source_property",
                name=pair.source_property,
                detail="KeyEquiJoin source_property on '\{owner}' must be a valid identifier",
              )
            }
            if !host_known.contains(pair.host_property) {
              raise SchemaError::UnknownReference(
                owner_kind="JoinKeySpec",
                owner_name=owner,
                ref_kind="Property",
                ref_name="\{host}.\{pair.host_property}",
              )
            }
            if source_record != interaction_event_entity_name &&
              !source_known.contains(pair.source_property) {
              raise SchemaError::UnknownReference(
                owner_kind="JoinKeySpec",
                owner_name=owner,
                ref_kind="Property",
                ref_name="\{source_record}.\{pair.source_property}",
              )
            }
          }
        }
      }
    }
  }
}

///|
fn resolve_binding_join_key(
  owner : String,
  spec_join_key : JoinKeySpec?,
  binding_join_key : JoinKeySpec?,
) -> JoinKeySpec? raise SchemaError {
  match (spec_join_key, binding_join_key) {
    (Some(sj), Some(bj)) =>
      if sj != bj {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="ComputationBinding.join_key conflicts with spec.join_key",
        )
      } else {
        Some(sj)
      }
    (Some(sj), None) => Some(sj)
    (None, Some(bj)) => Some(bj)
    (None, None) => None
  }
}

///|
fn validate_field_patch_expr(
  owner_kind : String,
  owner_name : String,
  host_record : String,
  host_known : Map[String, Bool],
  expr : FieldPatchExpr,
) -> Unit raise SchemaError {
  match expr {
    Literal(_) | DecimalLiteral(_) | Null | NowMs => ()
    OutcomePath(path) =>
      if !is_valid_dotted_path(path) {
        raise SchemaError::InvalidIdentifier(
          kind="\{owner_kind}.OutcomePath",
          name=path,
          detail="OutcomePath on '\{owner_name}' must be a valid dotted path",
        )
      }
    EventPath(path) =>
      if !is_valid_dotted_path(path) {
        raise SchemaError::InvalidIdentifier(
          kind="\{owner_kind}.EventPath",
          name=path,
          detail="EventPath on '\{owner_name}' must be a valid dotted path",
        )
      }
    HostField(field) =>
      if !host_known.contains(field) {
        raise SchemaError::UnknownReference(
          owner_kind~,
          owner_name~,
          ref_kind="Property",
          ref_name="\{host_record}.\{field}",
        )
      }
    IncrementInt(field~, ..) =>
      if !host_known.contains(field) {
        raise SchemaError::UnknownReference(
          owner_kind~,
          owner_name~,
          ref_kind="Property",
          ref_name="\{host_record}.\{field}",
        )
      }
    AddDecimal(field~, delta_expr~)
    | SubDecimal(field~, delta_expr~)
    | AddInt(field~, delta_expr~)
    | SubInt(field~, delta_expr~) => {
      if !host_known.contains(field) {
        raise SchemaError::UnknownReference(
          owner_kind~,
          owner_name~,
          ref_kind="Property",
          ref_name="\{host_record}.\{field}",
        )
      }
      validate_field_patch_expr(
        owner_kind, owner_name, host_record, host_known, delta_expr,
      )
    }
    If(cond~, then_expr~, else_expr~) => {
      validate_scalar_expr_structure(host_record, owner_name, cond)
      for col in cond.referenced_columns() {
        if !host_known.contains(col) {
          raise SchemaError::UnknownReference(
            owner_kind~,
            owner_name~,
            ref_kind="Property",
            ref_name="\{host_record}.\{col}",
          )
        }
      }
      validate_field_patch_expr(
        owner_kind, owner_name, host_record, host_known, then_expr,
      )
      validate_field_patch_expr(
        owner_kind, owner_name, host_record, host_known, else_expr,
      )
    }
    Scalar(se) => {
      validate_scalar_expr_structure(host_record, owner_name, se)
      for col in se.referenced_columns() {
        if !host_known.contains(col) {
          raise SchemaError::UnknownReference(
            owner_kind~,
            owner_name~,
            ref_kind="Property",
            ref_name="\{host_record}.\{col}",
          )
        }
      }
    }
  }
}

///|
fn validate_record_field_root_exists(
  owner_kind : String,
  owner_name : String,
  record_name : String,
  field_path : String,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  if record_name == interaction_event_entity_name {
    return
  }
  let known = collect_known_fields_for_record(record_name, idx)
  let root = dotted_root_segment(field_path)
  if !known.contains(root) {
    raise SchemaError::UnknownReference(
      owner_kind~,
      owner_name~,
      ref_kind="Property",
      ref_name="\{record_name}.\{root}",
    )
  }
}

///|
fn string_sets_equal_dedup(a : Array[String], b : Array[String]) -> Bool {
  let seen_a : Map[String, Bool] = Map([])
  for x in a {
    seen_a[x] = true
  }
  let seen_b : Map[String, Bool] = Map([])
  for y in b {
    seen_b[y] = true
  }
  if seen_a.length() != seen_b.length() {
    return false
  }
  for x in a {
    if !seen_b.contains(x) {
      return false
    }
  }
  true
}

///|
fn has_unconditional_unique_key_set_on_entity(
  ent : Entity,
  host_props : Array[String],
) -> Bool {
  if host_props.length() == 1 && host_props[0] == "id" {
    return true
  }
  match ent.identity {
    Some(ident) if string_sets_equal_dedup(ident.properties, host_props) =>
      return true
    _ => ()
  }
  for uq in ent.constraints {
    if uq.where_clause is None &&
      string_sets_equal_dedup(uq.properties, host_props) {
      return true
    }
  }
  for ix in ent.indexes {
    if ix.unique &&
      ix.where_clause is None &&
      ix.index_method == IndexMethod::BTree &&
      string_sets_equal_dedup(ix.columns, host_props) {
      return true
    }
  }
  false
}

///|
fn validate_all_computation_bindings(
  schema : Schema,
  idx : SchemaIndex,
  options : CompileOptions,
) -> Unit raise SchemaError {
  let derived_entity_targets : Map[String, Bool] = Map([])
  for b in schema.computation_bindings {
    match b.target {
      BindingTarget::Entity(ename) => derived_entity_targets[ename] = true
      _ => ()
    }
  }
  for b in schema.computation_bindings {
    let owner = binding_owner_display(b.target)
    let owner_rec = binding_owner_record(b.target)

    // 1. Verify target exists in assembled schema
    match b.target {
      BindingTarget::Global(dname) =>
        if !idx.dict_map.contains(dname) {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="RealDictionary",
            ref_name=dname,
          )
        }
      BindingTarget::Entity(ename) =>
        if !idx.entity_map.contains(ename) {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="Entity",
            ref_name=ename,
          )
        }
      BindingTarget::Relation(rname) =>
        if !idx.relation_map.contains(rname) {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="Relation",
            ref_name=rname,
          )
        }
      BindingTarget::Property(record~, property~) => {
        if !idx.entity_map.contains(record) &&
          !idx.relation_map.contains(record) {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="Record",
            ref_name=record,
          )
        }
        if find_declared_property_on_record(record, property, idx) is None {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="Property",
            ref_name="\{record}.\{property}",
          )
        }
      }
      BindingTarget::Properties(record~, properties~) => {
        if !idx.entity_map.contains(record) &&
          !idx.relation_map.contains(record) {
          raise SchemaError::UnknownReference(
            owner_kind="ComputationBinding",
            owner_name=b.id,
            ref_kind="Record",
            ref_name=record,
          )
        }
        if properties.length() == 0 {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="BindingTarget::Properties requires at least one property",
          )
        }
        let seen_props : Map[String, Bool] = Map([])
        for pname in properties {
          if seen_props.contains(pname) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="duplicate property '\{pname}' in BindingTarget::Properties",
            )
          }
          seen_props[pname] = true
          if find_declared_property_on_record(record, pname, idx) is None {
            raise SchemaError::UnknownReference(
              owner_kind="ComputationBinding",
              owner_name=b.id,
              ref_kind="Property",
              ref_name="\{record}.\{pname}",
            )
          }
        }
        match b.spec {
          Lookup(_) | RecordStateMachine(_) | Custom(_) => ()
          _ =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="BindingTarget::Properties only supports multi-column specs (Lookup, RecordStateMachine, Custom)",
            )
        }
      }
    }

    // 2. Run base spec validation
    validate_computation_spec(
      owner,
      owner_rec,
      b.spec,
      idx.entity_map,
      idx.relation_map,
      idx.entity_prop_maps,
      idx.entity_rel_props,
      idx.relation_prop_maps,
      idx.dict_map,
      idx.interaction_map,
    )

    // 3. Deep v2 spec & JoinKeySpec validation
    match b.spec {
      Count(c) =>
        match b.join_key {
          Some(jk) => {
            if c.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Count cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, c.record_name, jk, idx)
          }
          None => ()
        }
      Summation(s) =>
        match b.join_key {
          Some(jk) => {
            if s.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Summation cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, s.record_name, jk, idx)
          }
          None => ()
        }
      WeightedSummation(ws) =>
        match b.join_key {
          Some(jk) => {
            if ws.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="WeightedSummation cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, ws.record_name, jk, idx)
          }
          None => ()
        }
      Average(avg) =>
        match b.join_key {
          Some(jk) => {
            if avg.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Average cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, avg.record_name, jk, idx)
          }
          None => ()
        }
      Every(ev) =>
        match b.join_key {
          Some(jk) => {
            if ev.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Every cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, ev.record_name, jk, idx)
          }
          None => ()
        }
      Any(an) =>
        match b.join_key {
          Some(jk) => {
            if an.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Any cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, an.record_name, jk, idx)
          }
          None => ()
        }
      Min(m) => {
        validate_record_field_root_exists(
          "Min",
          owner,
          m.record_name,
          m.value_field,
          idx,
        )
        let resolved_jk = resolve_binding_join_key(
          owner,
          m.join_key,
          b.join_key,
        )
        match resolved_jk {
          Some(jk) => {
            if m.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Min cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, m.record_name, jk, idx)
          }
          None => ()
        }
      }
      Max(m) => {
        validate_record_field_root_exists(
          "Max",
          owner,
          m.record_name,
          m.value_field,
          idx,
        )
        let resolved_jk = resolve_binding_join_key(
          owner,
          m.join_key,
          b.join_key,
        )
        match resolved_jk {
          Some(jk) => {
            if m.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Max cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, m.record_name, jk, idx)
          }
          None => ()
        }
      }
      LatestBy(lb) => {
        validate_record_field_root_exists(
          "LatestBy",
          owner,
          lb.record_name,
          lb.order_field,
          idx,
        )
        validate_record_field_root_exists(
          "LatestBy",
          owner,
          lb.record_name,
          lb.value_field,
          idx,
        )
        match lb.tie_breaker_field {
          Some(tb) => {
            if !is_valid_dotted_path(tb) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="LatestBy tie_breaker_field '\{tb}' must be a valid dotted path",
              )
            }
            validate_record_field_root_exists(
              "LatestBy",
              owner,
              lb.record_name,
              tb,
              idx,
            )
          }
          None => ()
        }
        let resolved_jk = resolve_binding_join_key(
          owner,
          lb.join_key,
          b.join_key,
        )
        match resolved_jk {
          Some(jk) => {
            if lb.property_name is Some(_) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="LatestBy cannot specify both legacy property_name and join_key",
              )
            }
            validate_join_key(owner, owner_rec, lb.record_name, jk, idx)
          }
          None => ()
        }
      }
      Lookup(lk) => {
        let host = match b.target {
          Property(record~, ..) | Properties(record~, ..) => record
          _ =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="Lookup must target a record Property or Properties",
            )
        }
        let host_known = collect_known_fields_for_record(host, idx)
        if !host_known.contains(lk.pointer_property) {
          raise SchemaError::UnknownReference(
            owner_kind="Lookup",
            owner_name=owner,
            ref_kind="Property",
            ref_name="\{host}.\{lk.pointer_property}",
          )
        }
        let target_known = collect_known_fields_for_record(
          lk.target_entity,
          idx,
        )
        if lk.target_entity != interaction_event_entity_name &&
          !target_known.contains(lk.target_key) {
          raise SchemaError::UnknownReference(
            owner_kind="Lookup",
            owner_name=owner,
            ref_kind="Property",
            ref_name="\{lk.target_entity}.\{lk.target_key}",
          )
        }
        let resolved_jk = resolve_binding_join_key(
          owner,
          lk.join_key,
          b.join_key,
        )
        match resolved_jk {
          Some(jk) =>
            validate_join_key(owner, Some(host), lk.target_entity, jk, idx)
          None => ()
        }
        let proj_host_set : Map[String, Bool] = Map([])
        for proj in lk.projections {
          assert_valid_identifier("LookupProjectionField", proj.host_property)
          assert_valid_identifier("LookupProjectionField", proj.target_property)
          if proj_host_set.contains(proj.host_property) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="duplicate Lookup host_property '\{proj.host_property}'",
            )
          }
          proj_host_set[proj.host_property] = true
          if find_declared_property_on_record(host, proj.host_property, idx)
            is None {
            raise SchemaError::UnknownReference(
              owner_kind="Lookup",
              owner_name=owner,
              ref_kind="Property",
              ref_name="\{host}.\{proj.host_property}",
            )
          }
          if lk.target_entity != interaction_event_entity_name &&
            !target_known.contains(proj.target_property) {
            raise SchemaError::UnknownReference(
              owner_kind="Lookup",
              owner_name=owner,
              ref_kind="Property",
              ref_name="\{lk.target_entity}.\{proj.target_property}",
            )
          }
        }
        match b.target {
          Property(property~, ..) =>
            if lk.projections.length() != 1 ||
              lk.projections[0].host_property != property {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Lookup bound to single Property '\{property}' must project exactly ['\{property}']",
              )
            }
          Properties(properties~, ..) => {
            if properties.length() != proj_host_set.length() {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="Lookup BindingTarget::Properties must match LookupSpec.projections host_property set",
              )
            }
            for p in properties {
              if !proj_host_set.contains(p) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="Lookup BindingTarget::Properties includes '\{p}' not declared in projections",
                )
              }
            }
          }
          _ => ()
        }
      }
      KeyedProjection(kp) => {
        let target_rec = match b.target {
          Entity(e) => e
          Relation(r) => r
          _ =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="KeyedProjection must target an Entity or Relation",
            )
        }
        let seen_src_aliases : Map[String, Bool] = Map([])
        for src in kp.sources {
          assert_valid_identifier("KeyedProjectionSource", src.alias_name)
          if seen_src_aliases.contains(src.alias_name) {
            raise SchemaError::DuplicateName(
              kind="KeyedProjectionSource",
              name="\{owner}.\{src.alias_name}",
            )
          }
          seen_src_aliases[src.alias_name] = true
        }
        let target_known = collect_known_fields_for_record(target_rec, idx)
        let seen_keys : Map[String, Bool] = Map([])
        for kp_prop in kp.key_properties {
          assert_valid_identifier("KeyedProjectionKey", kp_prop)
          if seen_keys.contains(kp_prop) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="duplicate key property '\{kp_prop}' in KeyedProjection",
            )
          }
          seen_keys[kp_prop] = true
          if !target_known.contains(kp_prop) {
            raise SchemaError::UnknownReference(
              owner_kind="KeyedProjection",
              owner_name=owner,
              ref_kind="Property",
              ref_name="\{target_rec}.\{kp_prop}",
            )
          }
        }
      }
      RecordStateMachine(rsm) => {
        let host = match b.target {
          Property(record~, ..) | Properties(record~, ..) => record
          _ =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine must target a record Property or Properties",
            )
        }
        let host_known = collect_known_fields_for_record(host, idx)
        if find_declared_property_on_record(host, rsm.state_property, idx)
          is None {
          raise SchemaError::UnknownReference(
            owner_kind="RecordStateMachine",
            owner_name=owner,
            ref_kind="Property",
            ref_name="\{host}.\{rsm.state_property}",
          )
        }
        for op in rsm.owned_properties {
          if find_declared_property_on_record(host, op, idx) is None {
            raise SchemaError::UnknownReference(
              owner_kind="RecordStateMachine",
              owner_name=owner,
              ref_kind="Property",
              ref_name="\{host}.\{op}",
            )
          }
        }
        match rsm.target_lookup_key {
          None => ()
          Some(lk) => {
            assert_valid_identifier("RecordStateMachine.target_lookup_key", lk)
            if lk != "id" {
              if find_declared_property_on_record(host, lk, idx) is None {
                raise SchemaError::UnknownReference(
                  owner_kind="RecordStateMachine",
                  owner_name=owner,
                  ref_kind="Property",
                  ref_name="\{host}.\{lk}",
                )
              }
              if !has_single_column_unconditional_unique_on_record(
                  host, lk, idx, 0,
                ) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateMachine target_lookup_key '\{host}.\{lk}' must be 'id' or backed by a single-column unconditional UniqueConstraint or Entity.identity",
                )
              }
            }
          }
        }
        match rsm.version_property {
          None => ()
          Some(vp) =>
            match find_declared_property_on_record(host, vp, idx) {
              None =>
                raise SchemaError::UnknownReference(
                  owner_kind="RecordStateMachine",
                  owner_name=owner,
                  ref_kind="Property",
                  ref_name="\{host}.\{vp}",
                )
              Some(prop) =>
                match prop.kind {
                  Scalar(Int) => ()
                  _ =>
                    raise SchemaError::InvalidComputation(
                      owner~,
                      detail="RecordStateMachine version_property '\{vp}' must have Int scalar type",
                    )
                }
            }
        }
        match rsm.expected_version_path {
          Some(p) if !is_valid_dotted_path(p) =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine expected_version_path '\{p}' must be a valid dotted path",
            )
          _ => ()
        }
        match rsm.fence_property {
          None => ()
          Some(fp) =>
            match find_declared_property_on_record(host, fp, idx) {
              None =>
                raise SchemaError::UnknownReference(
                  owner_kind="RecordStateMachine",
                  owner_name=owner,
                  ref_kind="Property",
                  ref_name="\{host}.\{fp}",
                )
              Some(prop) =>
                match prop.kind {
                  Scalar(Int) => ()
                  _ =>
                    raise SchemaError::InvalidComputation(
                      owner~,
                      detail="RecordStateMachine fence_property '\{fp}' must have Int scalar type",
                    )
                }
            }
        }
        match rsm.expected_fence_path {
          Some(p) if !is_valid_dotted_path(p) =>
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine expected_fence_path '\{p}' must be a valid dotted path",
            )
          _ => ()
        }
        if options.enforce_explicit_rsm_cas_paths &&
          rsm.transfers.length() > 0 &&
          !rsm.allow_implicit_cas_paths {
          match rsm.version_property {
            Some(vp) if rsm.expected_version_path is None => {
              let mut has_inherit_version = false
              for tr in rsm.transfers {
                if tr.version_guard == TransferCasGuard::Inherit {
                  has_inherit_version = true
                  break
                }
              }
              if has_inherit_version {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateMachine with version_property '\{vp}' and active transfers must declare expected_version_path, configure explicit per-transfer version_guard on every transfer, or set allow_implicit_cas_paths=true when enforce_explicit_rsm_cas_paths is enabled",
                )
              }
            }
            _ => ()
          }
          match rsm.fence_property {
            Some(fp) if rsm.expected_fence_path is None => {
              let mut has_inherit_fence = false
              for tr in rsm.transfers {
                if tr.fence_guard == TransferCasGuard::Inherit {
                  has_inherit_fence = true
                  break
                }
              }
              if has_inherit_fence {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateMachine with fence_property '\{fp}' and active transfers must declare expected_fence_path, configure explicit per-transfer fence_guard on every transfer, or set allow_implicit_cas_paths=true when enforce_explicit_rsm_cas_paths is enabled",
                )
              }
            }
            _ => ()
          }
        }
        let owned_set : Map[String, Bool] = Map([])
        for p in rsm.all_owned_properties() {
          owned_set[p] = true
        }
        let state_names : Map[String, Bool] = Map([])
        for st in rsm.states {
          state_names[st.name] = true
        }
        for rule in rsm.initial_state_rules {
          let (rule_expr, rule_state) = rule
          if !state_names.contains(rule_state) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine initial_state_rules references undeclared state '\{rule_state}'",
            )
          }
          if bool_exp_contains_hierarchy_match(rule_expr) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine initial_state_rules does not allow HierarchyMatch",
            )
          }
          if bool_exp_contains_exists(rule_expr) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine initial_state_rules does not allow Exists/NotExists",
            )
          }
          validate_record_match_exp(
            "RecordStateMachine.initial_state_rules",
            owner,
            host,
            rule_expr,
            idx.entity_map,
            idx.relation_map,
            idx.entity_prop_maps,
            idx.entity_rel_props,
            idx.relation_prop_maps,
          )
        }
        match b.target {
          Property(property~, ..) =>
            if !owned_set.contains(property) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="RecordStateMachine target property '\{property}' is not governed by this state machine",
              )
            }
          Properties(properties~, ..) =>
            for p in properties {
              if !owned_set.contains(p) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateMachine target property '\{p}' is not governed by this state machine",
                )
              }
            }
          _ => ()
        }
        for tr in rsm.transfers {
          if !is_valid_dotted_path(tr.target_id_path) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateTransfer target_id_path '\{tr.target_id_path}' must be a valid dotted path",
            )
          }
          match tr.version_guard {
            TransferCasGuard::Inherit => ()
            TransferCasGuard::RequirePath(p) => {
              if rsm.version_property is None {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer version_guard requires parent RecordStateMachine to declare version_property",
                )
              }
              if !is_valid_dotted_path(p) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer version_guard RequirePath '\{p}' must be a valid dotted path",
                )
              }
            }
            TransferCasGuard::HostSnapshot =>
              if rsm.version_property is None {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer version_guard requires parent RecordStateMachine to declare version_property",
                )
              }
          }
          match tr.fence_guard {
            TransferCasGuard::Inherit => ()
            TransferCasGuard::RequirePath(p) => {
              if rsm.fence_property is None {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer fence_guard requires parent RecordStateMachine to declare fence_property",
                )
              }
              if !is_valid_dotted_path(p) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer fence_guard RequirePath '\{p}' must be a valid dotted path",
                )
              }
            }
            TransferCasGuard::HostSnapshot =>
              if rsm.fence_property is None {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer fence_guard requires parent RecordStateMachine to declare fence_property",
                )
              }
          }
          validate_mutation_event_keys(
            "RecordStateTransfer",
            owner,
            tr.trigger_record,
            tr.trigger_mutation,
            tr.trigger_keys,
            idx.entity_map,
            idx.relation_map,
            idx.entity_prop_maps,
            idx.entity_rel_props,
            idx.relation_prop_maps,
          )
          match tr.trigger_match {
            Some(expr) =>
              validate_record_match_exp(
                "RecordStateTransfer",
                owner,
                tr.trigger_record,
                expr,
                idx.entity_map,
                idx.relation_map,
                idx.entity_prop_maps,
                idx.entity_rel_props,
                idx.relation_prop_maps,
              )
            None => ()
          }
          match tr.host_match {
            Some(hm) => {
              if bool_exp_contains_hierarchy_match(hm) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer host_match does not allow HierarchyMatch",
                )
              }
              if bool_exp_contains_exists(hm) {
                raise SchemaError::InvalidComputation(
                  owner~,
                  detail="RecordStateTransfer host_match does not allow Exists/NotExists",
                )
              }
              validate_record_match_exp(
                "RecordStateTransfer.host_match",
                owner,
                host,
                hm,
                idx.entity_map,
                idx.relation_map,
                idx.entity_prop_maps,
                idx.entity_rel_props,
                idx.relation_prop_maps,
              )
            }
            None => ()
          }
          for pf in tr.patch_fields {
            if find_declared_property_on_record(host, pf.property, idx) is None {
              raise SchemaError::UnknownReference(
                owner_kind="RecordStateTransfer",
                owner_name=owner,
                ref_kind="Property",
                ref_name="\{host}.\{pf.property}",
              )
            }
            if !owned_set.contains(pf.property) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="RecordStateTransfer patch field '\{pf.property}' is not listed in RecordStateMachine owned_properties",
              )
            }
            validate_field_patch_expr(
              "RecordStateTransfer",
              owner,
              host,
              host_known,
              pf.expr,
            )
          }
        }
      }
      _ => ()
    }

    // 4. Validate Keyed GroupBy `auto_create_host` invariants
    if b.auto_create_host {
      let host_entity = match b.target {
        BindingTarget::Property(record~, ..) => record
        _ =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="auto_create_host is only supported on Entity Property ComputationBindings",
          )
      }
      let host_ent = match idx.entity_map.get(host_entity) {
        Some(ent) => ent
        None =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="auto_create_host target '\{host_entity}' must be a concrete non-derived Entity",
          )
      }
      if host_ent.is_derived() || derived_entity_targets.contains(host_entity) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="auto_create_host target '\{host_entity}' must be a concrete non-derived Entity",
        )
      }
      let effective_jk : JoinKeySpec? = match b.spec {
        Count(_)
        | Summation(_)
        | WeightedSummation(_)
        | Average(_)
        | Every(_)
        | Any(_) => b.join_key
        Min(m) => resolve_binding_join_key(owner, m.join_key, b.join_key)
        Max(m) => resolve_binding_join_key(owner, m.join_key, b.join_key)
        LatestBy(lb) => resolve_binding_join_key(owner, lb.join_key, b.join_key)
        _ =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="auto_create_host is only supported on Keyed GroupBy aggregation operators (Count, Summation, WeightedSummation, Average, Every, Any, Min, Max, LatestBy)",
          )
      }
      let pairs = match effective_jk {
        Some(JoinKeySpec::KeyEquiJoin(pairs~)) if pairs.length() > 0 => pairs
        _ =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="auto_create_host requires a non-empty JoinKeySpec::KeyEquiJoin",
          )
      }
      let host_props : Array[String] = []
      let seen_hp : Map[String, Bool] = Map([])
      for p in pairs {
        if seen_hp.contains(p.host_property) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="auto_create_host KeyEquiJoin cannot bind duplicate host_property '\{p.host_property}'",
          )
        }
        seen_hp[p.host_property] = true
        host_props.push(p.host_property)
      }
      if !has_unconditional_unique_key_set_on_entity(host_ent, host_props) {
        let cols_label = host_props.join(", ")
        raise SchemaError::InvalidComputation(
          owner~,
          detail="auto_create_host requires host join key [\{cols_label}] on entity '\{host_entity}' to be 'id' or backed by an unconditional Entity.identity, UniqueConstraint, or unique BTree IndexSpec",
        )
      }
    }
  }

  // Ensure external computation bindings do not claim EntityIdentity properties
  for b in schema.computation_bindings {
    let owned_pairs = binding_owned_property_pairs(b)
    for pair in owned_pairs {
      let (rec, prop) = pair
      match idx.entity_map.get(rec) {
        Some(ent) =>
          match ent.identity {
            Some(id_spec) if id_spec.properties.contains(prop) =>
              raise SchemaError::InvalidIdentity(
                entity=rec,
                detail="identity property '\{prop}' cannot be owned by a computation",
              )
            _ => ()
          }
        None => ()
      }
    }
  }
}

///|
fn validate_policy_bindings(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for pb in schema.policy_bindings {
    let target_interaction = match
      idx.interaction_map.get(pb.interaction_name) {
      Some(it) => it
      None =>
        raise SchemaError::UnknownReference(
          owner_kind="PolicyBinding",
          owner_name=pb.interaction_name,
          ref_kind="Interaction",
          ref_name=pb.interaction_name,
        )
    }
    validate_conditions(
      pb.interaction_name,
      pb.conditions,
      target_interaction.admission_snapshot,
      idx.entity_map,
      idx.relation_map,
      idx.entity_prop_maps,
      idx.entity_rel_props,
      idx.relation_prop_maps,
    )
  }
}

///|
fn validate_outboxes(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for ob in schema.outboxes {
    assert_valid_identifier("OutboxSpec", ob.name)
    if seen.contains(ob.name) {
      raise SchemaError::DuplicateName(kind="OutboxSpec", name=ob.name)
    }
    seen[ob.name] = true
    if ob.topic.length() == 0 {
      raise SchemaError::InvalidOutbox(
        outbox=ob.name,
        detail="outbox topic must be non-empty",
      )
    }
    if !is_known_record(ob.source_record, idx.entity_map, idx.relation_map) {
      raise SchemaError::UnknownReference(
        owner_kind="OutboxSpec",
        owner_name=ob.name,
        ref_kind="Record",
        ref_name=ob.source_record,
      )
    }
    if ob.mutation_types.length() == 0 {
      raise SchemaError::InvalidOutbox(
        outbox=ob.name,
        detail="outbox must subscribe to at least one mutation type",
      )
    }
    for iname in ob.interaction_names {
      if !idx.interaction_map.contains(iname) {
        raise SchemaError::UnknownReference(
          owner_kind="OutboxSpec",
          owner_name=ob.name,
          ref_kind="Interaction",
          ref_name=iname,
        )
      }
    }
    match ob.match_exp {
      Some(expr) =>
        validate_record_match_exp(
          "OutboxSpec",
          ob.name,
          ob.source_record,
          expr,
          idx.entity_map,
          idx.relation_map,
          idx.entity_prop_maps,
          idx.entity_rel_props,
          idx.relation_prop_maps,
        )
      None => ()
    }
    for pf in ob.payload_fields {
      if !is_valid_dotted_path(pf) {
        raise SchemaError::InvalidOutbox(
          outbox=ob.name,
          detail="payload field '\{pf}' must be a valid dotted path",
        )
      }
      validate_record_field_root_exists(
        "OutboxSpec",
        ob.name,
        ob.source_record,
        pf,
        idx,
      )
    }
    if ob.max_retries < 0 {
      raise SchemaError::InvalidOutbox(
        outbox=ob.name,
        detail="max_retries must be non-negative",
      )
    }
    if ob.retry_backoff_ms <= 0L {
      raise SchemaError::InvalidOutbox(
        outbox=ob.name,
        detail="retry_backoff_ms must be positive",
      )
    }
    if ob.lease_timeout_ms <= 0L {
      raise SchemaError::InvalidOutbox(
        outbox=ob.name,
        detail="lease_timeout_ms must be positive",
      )
    }
    if ob.trigger_on_enter_match {
      if ob.match_exp is None {
        raise SchemaError::InvalidOutbox(
          outbox=ob.name,
          detail="trigger_on_enter_match requires match_exp to be set",
        )
      }
      let can_enter = mutation_list_matches(
          ob.mutation_types,
          MutationEventKind::Create,
        ) ||
        mutation_list_matches(ob.mutation_types, MutationEventKind::Update)
      if !can_enter {
        raise SchemaError::InvalidOutbox(
          outbox=ob.name,
          detail="trigger_on_enter_match cannot subscribe exclusively to Delete mutations; include Create, Update, or Any",
        )
      }
    }
  }
}

///|
fn validate_scheduled_triggers(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for st in schema.scheduled_triggers {
    assert_valid_identifier("ScheduledTriggerSpec", st.name)
    if seen.contains(st.name) {
      raise SchemaError::DuplicateName(
        kind="ScheduledTriggerSpec",
        name=st.name,
      )
    }
    seen[st.name] = true
    if !idx.entity_map.contains(st.host_entity) {
      raise SchemaError::UnknownReference(
        owner_kind="ScheduledTriggerSpec",
        owner_name=st.name,
        ref_kind="Entity",
        ref_name=st.host_entity,
      )
    }
    match
      find_declared_property_on_record(st.host_entity, st.due_at_property, idx) {
      None =>
        raise SchemaError::UnknownReference(
          owner_kind="ScheduledTriggerSpec",
          owner_name=st.name,
          ref_kind="Property",
          ref_name="\{st.host_entity}.\{st.due_at_property}",
        )
      Some(prop) =>
        match prop.kind {
          Scalar(Int | Timestamp) => ()
          _ =>
            raise SchemaError::InvalidScheduledTrigger(
              trigger=st.name,
              detail="due_at_property '\{st.due_at_property}' must have Int or Timestamp scalar type",
            )
        }
    }
    match st.fence_property {
      None => ()
      Some(fp) =>
        match find_declared_property_on_record(st.host_entity, fp, idx) {
          None =>
            raise SchemaError::UnknownReference(
              owner_kind="ScheduledTriggerSpec",
              owner_name=st.name,
              ref_kind="Property",
              ref_name="\{st.host_entity}.\{fp}",
            )
          Some(prop) =>
            match prop.kind {
              Scalar(Int) => ()
              _ =>
                raise SchemaError::InvalidScheduledTrigger(
                  trigger=st.name,
                  detail="fence_property '\{fp}' must have Int scalar type",
                )
            }
        }
    }
    match st.match_exp {
      Some(expr) =>
        validate_record_match_exp(
          "ScheduledTriggerSpec",
          st.name,
          st.host_entity,
          expr,
          idx.entity_map,
          idx.relation_map,
          idx.entity_prop_maps,
          idx.entity_rel_props,
          idx.relation_prop_maps,
        )
      None => ()
    }
    match st.target_interaction {
      Some(ti) if !idx.interaction_map.contains(ti) =>
        raise SchemaError::UnknownReference(
          owner_kind="ScheduledTriggerSpec",
          owner_name=st.name,
          ref_kind="Interaction",
          ref_name=ti,
        )
      _ => ()
    }
    match st.target_event_source {
      Some(tes) if !idx.event_source_map.contains(tes) =>
        raise SchemaError::UnknownReference(
          owner_kind="ScheduledTriggerSpec",
          owner_name=st.name,
          ref_kind="EventSource",
          ref_name=tes,
        )
      _ => ()
    }
    let host_known = collect_known_fields_for_record(st.host_entity, idx)
    for pf in st.on_due_patches {
      if find_declared_property_on_record(st.host_entity, pf.property, idx)
        is None {
        raise SchemaError::UnknownReference(
          owner_kind="ScheduledTriggerSpec",
          owner_name=st.name,
          ref_kind="Property",
          ref_name="\{st.host_entity}.\{pf.property}",
        )
      }
      validate_field_patch_expr(
        "ScheduledTriggerSpec",
        st.name,
        st.host_entity,
        host_known,
        pf.expr,
      )
    }
    for pf in st.payload_fields {
      if !is_valid_dotted_path(pf) {
        raise SchemaError::InvalidScheduledTrigger(
          trigger=st.name,
          detail="payload field '\{pf}' must be a valid dotted path",
        )
      }
      validate_record_field_root_exists(
        "ScheduledTriggerSpec",
        st.name,
        st.host_entity,
        pf,
        idx,
      )
    }
  }
}

///|
fn validate_external_processes(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for ep in schema.external_processes {
    assert_valid_identifier("ExternalProcessSpec", ep.name)
    if seen.contains(ep.name) {
      raise SchemaError::DuplicateName(kind="ExternalProcessSpec", name=ep.name)
    }
    seen[ep.name] = true
    if !idx.entity_map.contains(ep.host_entity) {
      raise SchemaError::UnknownReference(
        owner_kind="ExternalProcessSpec",
        owner_name=ep.name,
        ref_kind="Entity",
        ref_name=ep.host_entity,
      )
    }
    if ep.outbox_topic.length() == 0 {
      raise SchemaError::InvalidExternalProcess(
        process=ep.name,
        detail="outbox_topic must be non-empty",
      )
    }
    match
      find_declared_property_on_record(
        ep.host_entity,
        ep.attempt_fence_property,
        idx,
      ) {
      None =>
        raise SchemaError::UnknownReference(
          owner_kind="ExternalProcessSpec",
          owner_name=ep.name,
          ref_kind="Property",
          ref_name="\{ep.host_entity}.\{ep.attempt_fence_property}",
        )
      Some(prop) =>
        match prop.kind {
          Scalar(Int) => ()
          _ =>
            raise SchemaError::InvalidExternalProcess(
              process=ep.name,
              detail="attempt_fence_property '\{ep.attempt_fence_property}' must have Int scalar type",
            )
        }
    }
    match ep.state_property {
      None =>
        if ep.trigger_state is Some(_) {
          raise SchemaError::InvalidExternalProcess(
            process=ep.name,
            detail="trigger_state requires state_property to be declared",
          )
        }
      Some(sp) =>
        if find_declared_property_on_record(ep.host_entity, sp, idx) is None {
          raise SchemaError::UnknownReference(
            owner_kind="ExternalProcessSpec",
            owner_name=ep.name,
            ref_kind="Property",
            ref_name="\{ep.host_entity}.\{sp}",
          )
        }
    }
    match ep.trigger_match {
      Some(expr) =>
        validate_record_match_exp(
          "ExternalProcessSpec",
          ep.name,
          ep.host_entity,
          expr,
          idx.entity_map,
          idx.relation_map,
          idx.entity_prop_maps,
          idx.entity_rel_props,
          idx.relation_prop_maps,
        )
      None => ()
    }
    for iname in ep.trigger_interaction_names {
      if !idx.interaction_map.contains(iname) {
        raise SchemaError::UnknownReference(
          owner_kind="ExternalProcessSpec",
          owner_name=ep.name,
          ref_kind="Interaction",
          ref_name=iname,
        )
      }
    }
    for field in ep.input_projection {
      if !is_valid_dotted_path(field) {
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="input_projection field '\{field}' must be a valid dotted path",
        )
      }
      validate_record_field_root_exists(
        "ExternalProcessSpec",
        ep.name,
        ep.host_entity,
        field,
        idx,
      )
    }
    match ep.timeout_ms {
      Some(t) if t <= 0L =>
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="timeout_ms must be positive",
        )
      _ => ()
    }
    for prop in ep.co_owned_properties {
      if find_declared_property_on_record(ep.host_entity, prop, idx) is None {
        raise SchemaError::UnknownReference(
          owner_kind="ExternalProcessSpec",
          owner_name=ep.name,
          ref_kind="Property",
          ref_name="\{ep.host_entity}.\{prop}",
        )
      }
      if prop == ep.attempt_fence_property {
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="co_owned_properties cannot include exclusive attempt_fence_property '\{prop}'",
        )
      }
    }
    match ep.settle_host_match {
      Some(expr) => {
        if bool_exp_contains_hierarchy_match(expr) {
          raise SchemaError::InvalidExternalProcess(
            process=ep.name,
            detail="settle_host_match does not allow HierarchyMatch",
          )
        }
        if bool_exp_contains_exists(expr) {
          raise SchemaError::InvalidExternalProcess(
            process=ep.name,
            detail="settle_host_match does not allow Exists/NotExists",
          )
        }
        validate_record_match_exp(
          "ExternalProcessSpec.settle_host_match",
          ep.name,
          ep.host_entity,
          expr,
          idx.entity_map,
          idx.relation_map,
          idx.entity_prop_maps,
          idx.entity_rel_props,
          idx.relation_prop_maps,
        )
      }
      None => ()
    }
    let host_known = collect_known_fields_for_record(ep.host_entity, idx)
    let all_patch_lists = [
      ep.on_started,
      ep.on_completed,
      ep.on_failed,
      ep.on_cancelled,
      ep.on_expired,
    ]
    for patch_list in all_patch_lists {
      for pf in patch_list {
        if find_declared_property_on_record(ep.host_entity, pf.property, idx)
          is None {
          raise SchemaError::UnknownReference(
            owner_kind="ExternalProcessSpec",
            owner_name=ep.name,
            ref_kind="Property",
            ref_name="\{ep.host_entity}.\{pf.property}",
          )
        }
        validate_field_patch_expr(
          "ExternalProcessSpec",
          ep.name,
          ep.host_entity,
          host_known,
          pf.expr,
        )
      }
    }
  }
}

///|
fn binding_owned_property_pairs(
  b : ComputationBinding,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(rec : String, prop : String) -> Unit {
    let k = rec + "." + prop
    if !seen.contains(k) {
      seen[k] = true
      out.push((rec, prop))
    }
  }
  match b.target {
    BindingTarget::Property(record~, property~) => {
      add(record, property)
      match b.spec {
        Lookup(lk) =>
          for p in lk.owned_properties() {
            add(record, p)
          }
        RecordStateMachine(rsm) =>
          for p in rsm.all_owned_properties() {
            add(record, p)
          }
        _ => ()
      }
    }
    BindingTarget::Properties(record~, properties~) => {
      for p in properties {
        add(record, p)
      }
      match b.spec {
        Lookup(lk) =>
          for p in lk.owned_properties() {
            add(record, p)
          }
        RecordStateMachine(rsm) =>
          for p in rsm.all_owned_properties() {
            add(record, p)
          }
        _ => ()
      }
    }
    _ => ()
  }
  out
}

///|
fn binding_owned_target_keys(b : ComputationBinding) -> Array[String] {
  match b.target {
    BindingTarget::Global(d) => ["global:" + d]
    BindingTarget::Entity(e) => ["entity:" + e]
    BindingTarget::Relation(r) => ["relation:" + r]
    BindingTarget::Property(..) | BindingTarget::Properties(..) => {
      let out : Array[String] = []
      for pair in binding_owned_property_pairs(b) {
        let (rec, prop) = pair
        out.push("property:" + rec + "." + prop)
      }
      out
    }
  }
}

///|
fn has_single_column_unconditional_unique_on_record(
  record_name : String,
  prop_name : String,
  idx : SchemaIndex,
  depth : Int32,
) -> Bool {
  if depth > 32 {
    return false
  }
  match idx.entity_map.get(record_name) {
    Some(ent) => {
      match ent.identity {
        Some(ident) =>
          if ident.properties.length() == 1 && ident.properties[0] == prop_name {
            return true
          }
        None => ()
      }
      for uq in ent.constraints {
        if uq.where_clause is None &&
          uq.properties.length() == 1 &&
          uq.properties[0] == prop_name {
          return true
        }
      }
      match ent.filtered {
        Some(fe) =>
          return has_single_column_unconditional_unique_on_record(
            fe.base_entity,
            prop_name,
            idx,
            depth + 1,
          )
        None => ()
      }
      false
    }
    None =>
      match idx.relation_map.get(record_name) {
        Some(rel) => {
          for uq in rel.constraints {
            if uq.where_clause is None &&
              uq.properties.length() == 1 &&
              uq.properties[0] == prop_name {
              return true
            }
          }
          match rel.filtered {
            Some(fr) =>
              return has_single_column_unconditional_unique_on_record(
                fr.base_relation,
                prop_name,
                idx,
                depth + 1,
              )
            None => ()
          }
          false
        }
        None => false
      }
  }
}

///|
fn validate_external_process_state_coownership(
  ep : ExternalProcessSpec,
  state_prop : String,
  rsm : RecordStateMachineSpec,
) -> Unit raise SchemaError {
  let valid_states : Map[String, Bool] = Map([])
  for s in rsm.states {
    valid_states[s.name] = true
  }
  match ep.trigger_state {
    Some(ts) =>
      if !valid_states.contains(ts) {
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="trigger_state '\{ts}' is not a declared state on host RecordStateMachine '\{ep.host_entity}.\{state_prop}'",
        )
      }
    None => ()
  }
  fn validate_scalar_state_expr(
    hook_name : String,
    se : ScalarExpr,
  ) -> Unit raise SchemaError {
    match se {
      ScalarExpr::StringLit(st_val) =>
        if !valid_states.contains(st_val) {
          raise SchemaError::InvalidExternalProcess(
            process=ep.name,
            detail="\{hook_name} sets state_property '\{state_prop}' to undeclared state '\{st_val}' not in host RecordStateMachine",
          )
        }
      ScalarExpr::If(then_expr~, else_expr~, ..) => {
        validate_scalar_state_expr(hook_name, then_expr)
        validate_scalar_state_expr(hook_name, else_expr)
      }
      ScalarExpr::Column(_)
      | ScalarExpr::IntLit(_)
      | ScalarExpr::FloatLit(_)
      | ScalarExpr::DecimalLit(_)
      | ScalarExpr::BoolLit(_)
      | ScalarExpr::NullLit
      | ScalarExpr::Neg(_)
      | ScalarExpr::Abs(_)
      | ScalarExpr::Binary(..)
      | ScalarExpr::Coalesce(_)
      | ScalarExpr::Compare(..)
      | ScalarExpr::And(_, _)
      | ScalarExpr::Or(_, _)
      | ScalarExpr::Not(_)
      | ScalarExpr::IsNull(_)
      | ScalarExpr::IsNotNull(_) =>
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="\{hook_name} must assign a statically verifiable declared string state literal (or If of literals) to co-owned state_property '\{state_prop}'",
        )
    }
  }
  fn validate_patch_state_expr(
    hook_name : String,
    expr : FieldPatchExpr,
  ) -> Unit raise SchemaError {
    match expr {
      FieldPatchExpr::Literal(Json::String(st_val)) =>
        if !valid_states.contains(st_val) {
          raise SchemaError::InvalidExternalProcess(
            process=ep.name,
            detail="\{hook_name} sets state_property '\{state_prop}' to undeclared state '\{st_val}' not in host RecordStateMachine",
          )
        }
      FieldPatchExpr::Scalar(se) => validate_scalar_state_expr(hook_name, se)
      FieldPatchExpr::If(then_expr~, else_expr~, ..) => {
        validate_patch_state_expr(hook_name, then_expr)
        validate_patch_state_expr(hook_name, else_expr)
      }
      FieldPatchExpr::Literal(_)
      | FieldPatchExpr::DecimalLiteral(_)
      | FieldPatchExpr::Null
      | FieldPatchExpr::NowMs
      | FieldPatchExpr::OutcomePath(_)
      | FieldPatchExpr::HostField(_)
      | FieldPatchExpr::EventPath(_)
      | FieldPatchExpr::IncrementInt(..)
      | FieldPatchExpr::AddInt(..)
      | FieldPatchExpr::SubInt(..)
      | FieldPatchExpr::AddDecimal(..)
      | FieldPatchExpr::SubDecimal(..) =>
        raise SchemaError::InvalidExternalProcess(
          process=ep.name,
          detail="\{hook_name} must assign a statically verifiable declared string state literal (or If of literals) to co-owned state_property '\{state_prop}'; dynamic expressions are forbidden",
        )
    }
  }
  let lifecycle_hooks : Array[(String, Array[FieldPatchSpec])] = [
    ("on_started", ep.on_started),
    ("on_completed", ep.on_completed),
    ("on_failed", ep.on_failed),
    ("on_cancelled", ep.on_cancelled),
    ("on_expired", ep.on_expired),
  ]
  for pair in lifecycle_hooks {
    let (hook_name, patches) = pair
    for pf in patches {
      if pf.property == state_prop {
        validate_patch_state_expr(hook_name, pf.expr)
      }
    }
  }
}

///|
fn validate_scheduled_trigger_state_coownership(
  st : ScheduledTriggerSpec,
  state_prop : String,
  rsm : RecordStateMachineSpec,
) -> Unit raise SchemaError {
  let valid_states : Map[String, Bool] = Map([])
  for s in rsm.states {
    valid_states[s.name] = true
  }
  fn validate_scalar_state_expr(se : ScalarExpr) -> Unit raise SchemaError {
    match se {
      ScalarExpr::StringLit(st_val) =>
        if !valid_states.contains(st_val) {
          raise SchemaError::InvalidScheduledTrigger(
            trigger=st.name,
            detail="on_due_patches sets state_property '\{state_prop}' to undeclared state '\{st_val}' not in host RecordStateMachine",
          )
        }
      ScalarExpr::If(then_expr~, else_expr~, ..) => {
        validate_scalar_state_expr(then_expr)
        validate_scalar_state_expr(else_expr)
      }
      ScalarExpr::Column(_)
      | ScalarExpr::IntLit(_)
      | ScalarExpr::FloatLit(_)
      | ScalarExpr::DecimalLit(_)
      | ScalarExpr::BoolLit(_)
      | ScalarExpr::NullLit
      | ScalarExpr::Neg(_)
      | ScalarExpr::Abs(_)
      | ScalarExpr::Binary(..)
      | ScalarExpr::Coalesce(_)
      | ScalarExpr::Compare(..)
      | ScalarExpr::And(_, _)
      | ScalarExpr::Or(_, _)
      | ScalarExpr::Not(_)
      | ScalarExpr::IsNull(_)
      | ScalarExpr::IsNotNull(_) =>
        raise SchemaError::InvalidScheduledTrigger(
          trigger=st.name,
          detail="on_due_patches must assign a statically verifiable declared string state literal (or If of literals) to co-owned state_property '\{state_prop}'",
        )
    }
  }
  fn validate_patch_state_expr(
    expr : FieldPatchExpr,
  ) -> Unit raise SchemaError {
    match expr {
      FieldPatchExpr::Literal(Json::String(st_val)) =>
        if !valid_states.contains(st_val) {
          raise SchemaError::InvalidScheduledTrigger(
            trigger=st.name,
            detail="on_due_patches sets state_property '\{state_prop}' to undeclared state '\{st_val}' not in host RecordStateMachine",
          )
        }
      FieldPatchExpr::Scalar(se) => validate_scalar_state_expr(se)
      FieldPatchExpr::If(then_expr~, else_expr~, ..) => {
        validate_patch_state_expr(then_expr)
        validate_patch_state_expr(else_expr)
      }
      FieldPatchExpr::Literal(_)
      | FieldPatchExpr::DecimalLiteral(_)
      | FieldPatchExpr::Null
      | FieldPatchExpr::NowMs
      | FieldPatchExpr::OutcomePath(_)
      | FieldPatchExpr::HostField(_)
      | FieldPatchExpr::EventPath(_)
      | FieldPatchExpr::IncrementInt(..)
      | FieldPatchExpr::AddInt(..)
      | FieldPatchExpr::SubInt(..)
      | FieldPatchExpr::AddDecimal(..)
      | FieldPatchExpr::SubDecimal(..) =>
        raise SchemaError::InvalidScheduledTrigger(
          trigger=st.name,
          detail="on_due_patches must assign a statically verifiable declared string state literal (or If of literals) to co-owned state_property '\{state_prop}'; dynamic expressions are forbidden",
        )
    }
  }
  for pf in st.on_due_patches {
    if pf.property == state_prop {
      validate_patch_state_expr(pf.expr)
    }
  }
}

///|
/// The relations whose links are in the table of a merged relation: its inputs,
/// at any depth, and the relations those inputs are views on.
fn relations_stored_in_merged(schema : Schema) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  for r in schema.relations {
    if r.merged is Some(_) {
      for name in expand_derived_field_owners(schema, r.name) {
        out[name] = true
      }
    }
  }
  out
}

///|
/// The entity that holds the foreign key `r` is stored as and the name of that
/// column, or `None` when the links of `r` are rows of a table.
fn relation_foreign_key(
  r : Relation,
  in_merged_relation : Map[String, Bool],
) -> (String, String)? {
  if r.filtered is Some(_) ||
    r.merged is Some(_) ||
    in_merged_relation.contains(r.name) ||
    r.properties.length() > 0 {
    return None
  }
  match r.cardinality {
    ManyToOne | OneToOne => Some((r.source, r.source_property))
    OneToMany => Some((r.target, r.target_property))
    ManyToMany => None
  }
}

///|
/// Refuses a computation that names a column to be written and could never
/// write it: a key column of a `KeyedProjection`, or a host column of the join
/// key of an `auto_create_host`. Such a column
///
/// - is not the column of another declaration, unless that is a sequence that
///   takes manual values;
/// - on an entity, is its `id`, a property of it or, for `auto_create_host`
///   only, the foreign key of a relation no computation owns;
/// - on a relation, is not the `id` of the link, which the storage gives.
///
/// Both targets are concrete records here: a view or a merged record has an
/// owner already.
fn validate_named_write_columns(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let in_merged_relation = relations_stored_in_merged(schema)
  let owned_by_other = fn(record : String, column : String) -> Bool {
    schema.is_derived_field(record, column) &&
    !schema.accepts_manual_value(record, column)
  }
  let own_column = fn(entity : String, column : String) -> Bool {
    column == "id" ||
    (
      idx.entity_prop_maps.get(entity) is Some(properties) &&
      properties.contains(column)
    )
  }
  let plain_foreign_key = fn(entity : String, column : String) -> Bool {
    idx.entity_rel_props.get(entity) is Some(ends) &&
    ends.get(column) is Some(name) &&
    !schema.is_derived_relation(name) &&
    idx.relation_map.get(name) is Some(r) &&
    relation_foreign_key(r, in_merged_relation) == Some((entity, column))
  }
  let require = fn(
    b : ComputationBinding,
    record : String,
    column : String,
    writable : Bool,
  ) -> Unit raise SchemaError {
    if !writable || owned_by_other(record, column) {
      raise SchemaError::InvalidComputation(
        owner=binding_owner_display(b.target),
        detail="key column '\{record}.\{column}' is not one computation '\{b.id}' can write",
      )
    }
  }
  for b in schema.computation_bindings {
    match (b.spec, b.target) {
      (KeyedProjection(kp), Entity(entity)) =>
        for column in kp.key_properties {
          require(b, entity, column, own_column(entity, column))
        }
      (KeyedProjection(kp), Relation(relation)) =>
        for column in kp.key_properties {
          require(b, relation, column, column != "id")
        }
      _ => ()
    }
    if b.auto_create_host && b.target is Property(record~, ..) {
      let spec_join_key = match b.spec {
        Min(m) => m.join_key
        Max(m) => m.join_key
        LatestBy(lb) => lb.join_key
        _ => None
      }
      let join_key = resolve_binding_join_key(b.id, spec_join_key, b.join_key)
      if join_key is Some(KeyEquiJoin(pairs~)) {
        for pair in pairs {
          let column = pair.host_property
          require(
            b,
            record,
            column,
            own_column(record, column) || plain_foreign_key(record, column),
          )
        }
      }
    }
  }
}

///|
/// Compile-time Security Theorem 1:
/// Global unique derived owner across inline views, normalized
/// `ComputationBinding`s (including `Lookup` and `RecordStateMachine` multi-column ownership),
/// `ExternalProcessSpec` (`attempt_fence_property`, `state_property`, and all `on_*` patch
/// columns), and `ScheduledTriggerSpec.on_due_patches`. A column is the same one under every
/// record that names it (`expand_derived_field_owners`): a merged entity and its inputs, a
/// view and its base, two views of one base. Permits controlled co-ownership
/// among same-host `RecordStateMachine`, `ExternalProcessSpec`, and `ScheduledTriggerSpec`
/// managed columns while keeping `attempt_fence_property` strictly exclusive.
fn enforce_theorem_1_unique_owners(schema : Schema) -> Unit raise SchemaError {
  let owner_map : Map[String, String] = Map([])
  let expanded_binding_owners : Map[String, String] = Map([])
  let rsm_state_owners : Map[String, (String, RecordStateMachineSpec)] = Map([])
  let rsm_all_owners : Map[String, String] = Map([])
  let data_based_owners : Map[String, String] = Map([])
  let exclusive_fence_owners : Map[String, String] = Map([])
  let port_owners : Map[String, String] = Map([])

  // 1. Whole-entity / whole-relation filtered & merged views
  for e in schema.entities {
    if e.filtered is Some(_) {
      owner_map["entity:" + e.name] = "filtered_entity:" + e.name
    } else if e.merged is Some(_) {
      owner_map["entity:" + e.name] = "merged_entity:" + e.name
    }
  }
  for r in schema.relations {
    if r.filtered is Some(_) {
      owner_map["relation:" + r.name] = "filtered_relation:" + r.name
    } else if r.merged is Some(_) {
      owner_map["relation:" + r.name] = "merged_relation:" + r.name
    }
  }

  // 2. All normalized ComputationBindings (inline-desugared + external)
  for b in schema.computation_bindings {
    let label = binding_owner_label(b)
    for target_key in binding_owned_target_keys(b) {
      match owner_map.get(target_key) {
        Some(first_owner) =>
          raise SchemaError::DuplicateDerivedOwner(
            target=target_key,
            first_owner~,
            second_owner=label,
          )
        None => owner_map[target_key] = label
      }
    }
    for pair in binding_owned_property_pairs(b) {
      let (rec, prop) = pair
      for owner_rec in expand_derived_field_owners(schema, rec) {
        let ek = "property:" + owner_rec + "." + prop
        match expanded_binding_owners.get(ek) {
          Some(first_owner) if first_owner != label =>
            raise SchemaError::DuplicateDerivedOwner(
              target=ek,
              first_owner~,
              second_owner=label,
            )
          _ => expanded_binding_owners[ek] = label
        }
        if !b.spec.is_event_based() {
          data_based_owners[ek] = label
        }
      }
    }
    match (b.spec, binding_owner_record(b.target)) {
      (RecordStateMachine(rsm), Some(host)) =>
        for owner_rec in expand_derived_field_owners(schema, host) {
          let sk = "property:" + owner_rec + "." + rsm.state_property
          rsm_state_owners[sk] = (label, rsm)
          for p in rsm.all_owned_properties() {
            rsm_all_owners["property:" + owner_rec + "." + p] = label
          }
        }
      _ => ()
    }
  }

  // Ensure distinct ComputationBinding explicit IDs
  let seen_binding_ids : Map[String, Bool] = Map([])
  for b in schema.computation_bindings {
    if seen_binding_ids.contains(b.id) {
      raise SchemaError::DuplicateName(kind="ComputationBinding", name=b.id)
    }
    seen_binding_ids[b.id] = true
  }

  // A relation stored as a foreign key has a column of its host entity. When a
  // computation owns the relation, no other relation may have that column.
  let foreign_key_relations : Map[String, String] = Map([])
  let computed_relations : Map[String, Bool] = Map([])
  for b in schema.computation_bindings {
    if b.target is Relation(name) {
      computed_relations[name] = true
    }
  }
  let in_merged_relation = relations_stored_in_merged(schema)
  for r in schema.relations {
    guard relation_foreign_key(r, in_merged_relation) is Some((host, column)) else {
      continue
    }
    for owner_rec in expand_derived_field_owners(schema, host) {
      let key = "property:" + owner_rec + "." + column
      match foreign_key_relations.get(key) {
        Some(first) =>
          if computed_relations.contains(first) ||
            computed_relations.contains(r.name) {
            raise SchemaError::DuplicateDerivedOwner(
              target=key,
              first_owner="relation:" + first,
              second_owner="relation:" + r.name,
            )
          }
        None => foreign_key_relations[key] = r.name
      }
    }
  }

  // The name of a scoped sequence is the identity of its counters: one
  // declaration owns it.
  let seen_sequence_names : Map[String, Bool] = Map([])
  for b in schema.computation_bindings {
    if b.spec is ScopedSequence(seq) {
      if seen_sequence_names.contains(seq.name) {
        raise SchemaError::DuplicateName(kind="ScopedSequence", name=seq.name)
      }
      seen_sequence_names[seq.name] = true
    }
  }

  // 3a. ExternalProcessSpec: reserve all strictly exclusive `attempt_fence_property`
  //     columns across the host and all expanded MergedEntity members first so
  //     declaration order never allows cross-process or cross-merge co-ownership.
  for ep in schema.external_processes {
    let ep_label = "external_process:" + ep.name
    for owner_rec in expand_derived_field_owners(schema, ep.host_entity) {
      let fence_key = "property:" + owner_rec + "." + ep.attempt_fence_property
      match exclusive_fence_owners.get(fence_key) {
        Some(first_owner) =>
          raise SchemaError::DuplicateDerivedOwner(
            target=fence_key,
            first_owner~,
            second_owner=ep_label,
          )
        None => ()
      }
      match owner_map.get(fence_key) {
        Some(first_owner) =>
          raise SchemaError::DuplicateDerivedOwner(
            target=fence_key,
            first_owner~,
            second_owner=ep_label,
          )
        None => ()
      }
      match expanded_binding_owners.get(fence_key) {
        Some(first_owner) =>
          raise SchemaError::DuplicateDerivedOwner(
            target=fence_key,
            first_owner~,
            second_owner=ep_label,
          )
        None => ()
      }
      owner_map[fence_key] = ep_label
      exclusive_fence_owners[fence_key] = ep_label
    }
  }

  // 3b. ExternalProcessSpec: controlled `state_property` co-ownership, Theorem 1 tracking
  //     of all `on_*` patch columns, and controlled `co_owned_properties` validation,
  //     expanded symmetrically across `expand_derived_field_owners(schema, ep.host_entity)`.
  for ep in schema.external_processes {
    let ep_label = "external_process:" + ep.name
    let host_owners = expand_derived_field_owners(schema, ep.host_entity)
    match ep.state_property {
      None => ()
      Some(sp) =>
        for owner_rec in host_owners {
          let state_key = "property:" + owner_rec + "." + sp
          match exclusive_fence_owners.get(state_key) {
            Some(first_owner) =>
              raise SchemaError::DuplicateDerivedOwner(
                target=state_key,
                first_owner~,
                second_owner=ep_label,
              )
            None => ()
          }
          let existing_owner = match owner_map.get(state_key) {
            Some(o) => Some(o)
            None => expanded_binding_owners.get(state_key)
          }
          match existing_owner {
            None => {
              owner_map[state_key] = ep_label
              port_owners[state_key] = ep_label
            }
            Some(first_owner) =>
              match rsm_state_owners.get(state_key) {
                Some((_, rsm)) =>
                  validate_external_process_state_coownership(ep, sp, rsm)
                None =>
                  if !exclusive_fence_owners.contains(state_key) &&
                    port_owners.contains(state_key) {
                    ()
                  } else {
                    raise SchemaError::DuplicateDerivedOwner(
                      target=state_key,
                      first_owner~,
                      second_owner=ep_label,
                    )
                  }
              }
          }
        }
    }
    let seen_ep_props : Map[String, Bool] = Map([])
    let ep_patch_lists = [
      ep.on_started,
      ep.on_completed,
      ep.on_failed,
      ep.on_cancelled,
      ep.on_expired,
    ]
    for patch_list in ep_patch_lists {
      for pf in patch_list {
        let prop = pf.property
        if prop == ep.attempt_fence_property || Some(prop) == ep.state_property {
          continue
        }
        if seen_ep_props.contains(prop) {
          continue
        }
        seen_ep_props[prop] = true
        for owner_rec in host_owners {
          let pk = "property:" + owner_rec + "." + prop
          match exclusive_fence_owners.get(pk) {
            Some(first_owner) =>
              raise SchemaError::DuplicateDerivedOwner(
                target=pk,
                first_owner~,
                second_owner=ep_label,
              )
            None => ()
          }
          let existing_owner = match owner_map.get(pk) {
            Some(o) => Some(o)
            None => expanded_binding_owners.get(pk)
          }
          match existing_owner {
            None => {
              owner_map[pk] = ep_label
              port_owners[pk] = ep_label
            }
            Some(first_owner) =>
              match rsm_state_owners.get(pk) {
                Some((_, rsm)) =>
                  validate_external_process_state_coownership(ep, prop, rsm)
                None =>
                  if rsm_all_owners.contains(pk) || port_owners.contains(pk) {
                    ()
                  } else {
                    raise SchemaError::DuplicateDerivedOwner(
                      target=pk,
                      first_owner~,
                      second_owner=ep_label,
                    )
                  }
              }
          }
        }
      }
    }
    let seen_co_props : Map[String, Bool] = Map([])
    for prop in ep.co_owned_properties {
      if seen_co_props.contains(prop) {
        continue
      }
      seen_co_props[prop] = true
      for owner_rec in host_owners {
        let pk = "property:" + owner_rec + "." + prop
        match exclusive_fence_owners.get(pk) {
          Some(first_owner) =>
            raise SchemaError::DuplicateDerivedOwner(
              target=pk,
              first_owner~,
              second_owner=ep_label,
            )
          None => ()
        }
        match data_based_owners.get(pk) {
          Some(first_owner) =>
            raise SchemaError::InvalidExternalProcess(
              process=ep.name,
              detail="co_owned_properties cannot include DataBased derived property '\{owner_rec}.\{prop}' owned by '\{first_owner}'",
            )
          None => ()
        }
        let existing_owner = match owner_map.get(pk) {
          Some(o) => Some(o)
          None => expanded_binding_owners.get(pk)
        }
        match existing_owner {
          None => {
            owner_map[pk] = ep_label
            port_owners[pk] = ep_label
          }
          Some(first_owner) =>
            if rsm_all_owners.contains(pk) || port_owners.contains(pk) {
              ()
            } else {
              raise SchemaError::DuplicateDerivedOwner(
                target=pk,
                first_owner~,
                second_owner=ep_label,
              )
            }
        }
      }
    }
  }

  // 4. ScheduledTriggerSpec: track all `on_due_patches` columns under Theorem 1,
  //    expanded symmetrically across `expand_derived_field_owners(schema, st.host_entity)`.
  for st in schema.scheduled_triggers {
    let st_label = "scheduled_trigger:" + st.name
    let st_owners = expand_derived_field_owners(schema, st.host_entity)
    let seen_st_props : Map[String, Bool] = Map([])
    for pf in st.on_due_patches {
      let prop = pf.property
      if seen_st_props.contains(prop) {
        continue
      }
      seen_st_props[prop] = true
      for owner_rec in st_owners {
        let pk = "property:" + owner_rec + "." + prop
        match exclusive_fence_owners.get(pk) {
          Some(first_owner) =>
            raise SchemaError::DuplicateDerivedOwner(
              target=pk,
              first_owner~,
              second_owner=st_label,
            )
          None => ()
        }
        let existing_owner = match owner_map.get(pk) {
          Some(o) => Some(o)
          None => expanded_binding_owners.get(pk)
        }
        match existing_owner {
          None => {
            owner_map[pk] = st_label
            port_owners[pk] = st_label
          }
          Some(first_owner) =>
            match rsm_state_owners.get(pk) {
              Some((_, rsm)) =>
                validate_scheduled_trigger_state_coownership(st, prop, rsm)
              None =>
                if rsm_all_owners.contains(pk) || port_owners.contains(pk) {
                  ()
                } else {
                  raise SchemaError::DuplicateDerivedOwner(
                    target=pk,
                    first_owner~,
                    second_owner=st_label,
                  )
                }
            }
        }
      }
    }
  }
}

///|
priv enum DepRef {
  RecordExistence(String)
  RecordField(String, String)
  RecordAnyField(String)
  Dictionary(String)
}

///|
priv enum NodeProduct {
  GlobalDict(String)
  WholeRecord(String)
  RecordProperties(String, Array[String])
}

///|
priv struct DepGraphNode {
  id : String
  product : NodeProduct
  deps : Array[DepRef]
}

///|
priv struct DepGraphResult {
  nodes : Array[DepGraphNode]
  adj : Array[Array[Int32]]
  topological_order : Array[String]
}

///|
fn split_dotted_segments(path : String) -> Array[String] {
  let out : Array[String] = []
  for seg in path.split(".") {
    out.push(seg.to_owned())
  }
  out
}

///|
fn add_dotted_field_deps(
  start_record : String,
  path : String,
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  let segs = split_dotted_segments(path)
  if segs.length() == 0 {
    return
  }
  deps.push(DepRef::RecordField(start_record, segs[0]))
  if segs.length() == 1 {
    return
  }
  // Follow dotted relation traversals (e.g. `post.status` on `Approval` -> `Post.status`)
  let mut cur_rec = start_record
  for i = 0; i < segs.length() - 1; i = i + 1 {
    let seg = segs[i]
    let next_seg = segs[i + 1]
    let rel_name_opt = match idx.entity_rel_props.get(cur_rec) {
      Some(rmap) => rmap.get(seg)
      None => None
    }
    match rel_name_opt {
      None => break
      Some(rel_name) => {
        deps.push(DepRef::RecordExistence(rel_name))
        match idx.relation_map.get(rel_name) {
          None => break
          Some(rel) => {
            let next_rec = if rel.source == cur_rec &&
              rel.source_property == seg {
              rel.target
            } else if rel.target == cur_rec && rel.target_property == seg {
              rel.source
            } else {
              break
            }
            deps.push(DepRef::RecordField(next_rec, next_seg))
            cur_rec = next_rec
          }
        }
      }
    }
  }
}

///|
fn add_match_exp_deps(
  record_name : String,
  match_exp : BoolExp?,
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  match match_exp {
    None => ()
    Some(expr) =>
      for key in expr.referenced_keys() {
        add_dotted_field_deps(record_name, key, idx, deps)
      }
  }
}

///|
fn add_attr_query_deps(
  record_name : String,
  attribute_query : Array[String],
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  for key in attribute_query {
    add_dotted_field_deps(record_name, key, idx, deps)
  }
}

///|
fn add_join_key_deps(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  match (host_record, property_name) {
    (Some(hr), Some(rp)) =>
      match idx.entity_rel_props.get(hr) {
        Some(rmap) =>
          match rmap.get(rp) {
            Some(rel_name) => deps.push(DepRef::RecordExistence(rel_name))
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  match join_key {
    None => ()
    Some(RelationPath(relation_name~, ..)) =>
      deps.push(DepRef::RecordExistence(relation_name))
    Some(KeyEquiJoin(pairs~)) =>
      for pair in pairs {
        match host_record {
          Some(hr) => deps.push(DepRef::RecordField(hr, pair.host_property))
          None => ()
        }
        deps.push(DepRef::RecordField(source_record, pair.source_property))
      }
  }
}

///|
fn add_data_dep_list(
  owner_record : String?,
  data_deps : Array[DataDepSpec],
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  for d in data_deps {
    match d.dep {
      RecordDep(record_name~, attribute_query~, match_exp~) => {
        deps.push(DepRef::RecordExistence(record_name))
        add_match_exp_deps(record_name, match_exp, idx, deps)
        if attribute_query.length() > 0 {
          add_attr_query_deps(record_name, attribute_query, idx, deps)
        } else if match_exp is None {
          match owner_record {
            Some(hr) if hr == record_name => ()
            _ => deps.push(DepRef::RecordAnyField(record_name))
          }
        }
      }
      PropertyDep(property_path~) =>
        match owner_record {
          Some(hr) => add_dotted_field_deps(hr, property_path, idx, deps)
          None => ()
        }
      DictionaryDep(dictionary_name~) =>
        deps.push(DepRef::Dictionary(dictionary_name))
    }
  }
}

///|
fn add_event_trigger_deps(
  trigger_record : String,
  trigger_mutation : MutationEventKind,
  trigger_keys : Array[String],
  trigger_match : BoolExp?,
  idx : SchemaIndex,
  deps : Array[DepRef],
) -> Unit {
  deps.push(DepRef::RecordExistence(trigger_record))
  match trigger_mutation {
    Create | Delete =>
      add_match_exp_deps(trigger_record, trigger_match, idx, deps)
    Update | Any =>
      if trigger_keys.length() > 0 {
        for k in trigger_keys {
          add_dotted_field_deps(trigger_record, k, idx, deps)
        }
        add_match_exp_deps(trigger_record, trigger_match, idx, deps)
      } else if trigger_match is Some(_) {
        add_match_exp_deps(trigger_record, trigger_match, idx, deps)
      } else {
        deps.push(DepRef::RecordAnyField(trigger_record))
      }
  }
}

///|
fn add_patch_expr_host_deps(
  host_record : String,
  owned_set : Map[String, Bool],
  expr : FieldPatchExpr,
  deps : Array[DepRef],
) -> Unit {
  match expr {
    Literal(_)
    | DecimalLiteral(_)
    | Null
    | NowMs
    | OutcomePath(_)
    | EventPath(_) => ()
    HostField(field) | IncrementInt(field~, ..) =>
      if !owned_set.contains(field) {
        deps.push(DepRef::RecordField(host_record, field))
      }
    AddDecimal(field~, delta_expr~)
    | SubDecimal(field~, delta_expr~)
    | AddInt(field~, delta_expr~)
    | SubInt(field~, delta_expr~) => {
      if !owned_set.contains(field) {
        deps.push(DepRef::RecordField(host_record, field))
      }
      add_patch_expr_host_deps(host_record, owned_set, delta_expr, deps)
    }
    If(cond~, then_expr~, else_expr~) => {
      for col in cond.referenced_columns() {
        if !owned_set.contains(col) {
          deps.push(DepRef::RecordField(host_record, col))
        }
      }
      add_patch_expr_host_deps(host_record, owned_set, then_expr, deps)
      add_patch_expr_host_deps(host_record, owned_set, else_expr, deps)
    }
    Scalar(se) =>
      for col in se.referenced_columns() {
        if !owned_set.contains(col) {
          deps.push(DepRef::RecordField(host_record, col))
        }
      }
  }
}

///|
fn extract_binding_deps(
  b : ComputationBinding,
  idx : SchemaIndex,
) -> Array[DepRef] {
  let deps : Array[DepRef] = []
  let owner_rec = binding_owner_record(b.target)
  match b.spec {
    Count(c) => {
      deps.push(DepRef::RecordExistence(c.record_name))
      add_join_key_deps(
        owner_rec,
        c.record_name,
        c.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(c.record_name, c.match_exp, idx, deps)
      add_attr_query_deps(c.record_name, c.attribute_query, idx, deps)
    }
    Summation(s) => {
      deps.push(DepRef::RecordExistence(s.record_name))
      add_dotted_field_deps(s.record_name, s.value_field, idx, deps)
      add_join_key_deps(
        owner_rec,
        s.record_name,
        s.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(s.record_name, s.match_exp, idx, deps)
      add_attr_query_deps(s.record_name, s.attribute_query, idx, deps)
    }
    WeightedSummation(ws) => {
      deps.push(DepRef::RecordExistence(ws.record_name))
      add_dotted_field_deps(ws.record_name, ws.weight_field, idx, deps)
      add_dotted_field_deps(ws.record_name, ws.value_field, idx, deps)
      add_join_key_deps(
        owner_rec,
        ws.record_name,
        ws.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(ws.record_name, ws.match_exp, idx, deps)
      add_attr_query_deps(ws.record_name, ws.attribute_query, idx, deps)
    }
    Average(avg) => {
      deps.push(DepRef::RecordExistence(avg.record_name))
      add_dotted_field_deps(avg.record_name, avg.value_field, idx, deps)
      add_join_key_deps(
        owner_rec,
        avg.record_name,
        avg.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(avg.record_name, avg.match_exp, idx, deps)
      add_attr_query_deps(avg.record_name, avg.attribute_query, idx, deps)
    }
    Every(ev) => {
      deps.push(DepRef::RecordExistence(ev.record_name))
      add_join_key_deps(
        owner_rec,
        ev.record_name,
        ev.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(ev.record_name, ev.match_exp, idx, deps)
      add_attr_query_deps(ev.record_name, ev.attribute_query, idx, deps)
    }
    Any(an) => {
      deps.push(DepRef::RecordExistence(an.record_name))
      add_join_key_deps(
        owner_rec,
        an.record_name,
        an.property_name,
        b.join_key,
        idx,
        deps,
      )
      add_match_exp_deps(an.record_name, an.match_exp, idx, deps)
      add_attr_query_deps(an.record_name, an.attribute_query, idx, deps)
    }
    Min(m) => {
      let jk = match m.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      deps.push(DepRef::RecordExistence(m.record_name))
      add_dotted_field_deps(m.record_name, m.value_field, idx, deps)
      add_join_key_deps(
        owner_rec,
        m.record_name,
        m.property_name,
        jk,
        idx,
        deps,
      )
      add_match_exp_deps(m.record_name, m.match_exp, idx, deps)
      add_attr_query_deps(m.record_name, m.attribute_query, idx, deps)
    }
    Max(m) => {
      let jk = match m.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      deps.push(DepRef::RecordExistence(m.record_name))
      add_dotted_field_deps(m.record_name, m.value_field, idx, deps)
      add_join_key_deps(
        owner_rec,
        m.record_name,
        m.property_name,
        jk,
        idx,
        deps,
      )
      add_match_exp_deps(m.record_name, m.match_exp, idx, deps)
      add_attr_query_deps(m.record_name, m.attribute_query, idx, deps)
    }
    LatestBy(lb) => {
      let jk = match lb.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      deps.push(DepRef::RecordExistence(lb.record_name))
      add_dotted_field_deps(lb.record_name, lb.order_field, idx, deps)
      add_dotted_field_deps(lb.record_name, lb.value_field, idx, deps)
      match lb.tie_breaker_field {
        Some(tb) => add_dotted_field_deps(lb.record_name, tb, idx, deps)
        None => ()
      }
      add_join_key_deps(
        owner_rec,
        lb.record_name,
        lb.property_name,
        jk,
        idx,
        deps,
      )
      add_match_exp_deps(lb.record_name, lb.match_exp, idx, deps)
      add_attr_query_deps(lb.record_name, lb.attribute_query, idx, deps)
    }
    Lookup(lk) => {
      let jk = match lk.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      match owner_rec {
        Some(hr) => deps.push(DepRef::RecordField(hr, lk.pointer_property))
        None => ()
      }
      deps.push(DepRef::RecordExistence(lk.target_entity))
      deps.push(DepRef::RecordField(lk.target_entity, lk.target_key))
      for proj in lk.projections {
        deps.push(DepRef::RecordField(lk.target_entity, proj.target_property))
      }
      add_join_key_deps(owner_rec, lk.target_entity, None, jk, idx, deps)
    }
    KeyedProjection(kp) => {
      for src in kp.sources {
        deps.push(DepRef::RecordExistence(src.record_name))
        if src.attribute_query.length() == 0 {
          deps.push(DepRef::RecordAnyField(src.record_name))
        } else {
          add_attr_query_deps(src.record_name, src.attribute_query, idx, deps)
        }
        add_match_exp_deps(src.record_name, src.match_exp, idx, deps)
      }
      add_data_dep_list(owner_rec, kp.data_deps, idx, deps)
    }
    Transform(t) =>
      match t.track {
        DataTrack(record_name~, attribute_query~) => {
          deps.push(DepRef::RecordExistence(record_name))
          if attribute_query.length() == 0 {
            deps.push(DepRef::RecordAnyField(record_name))
          } else {
            add_attr_query_deps(record_name, attribute_query, idx, deps)
          }
        }
        EventTrack(event_deps~) =>
          for ed in event_deps {
            add_event_trigger_deps(
              ed.record_name,
              ed.mutation_type,
              ed.keys,
              None,
              idx,
              deps,
            )
          }
      }
    StateMachine(sm) =>
      for tr in sm.transfers {
        add_event_trigger_deps(
          tr.trigger_record,
          tr.trigger_mutation,
          tr.trigger_keys,
          tr.trigger_match,
          idx,
          deps,
        )
      }
    RecordStateMachine(rsm) => {
      let owned_set : Map[String, Bool] = Map([])
      for p in rsm.all_owned_properties() {
        owned_set[p] = true
      }
      match owner_rec {
        Some(hr) =>
          for rule in rsm.initial_state_rules {
            let (rule_expr, _) = rule
            for key in rule_expr.referenced_keys() {
              let root = dotted_root_segment(key)
              if !owned_set.contains(root) && root != "id" {
                add_dotted_field_deps(hr, key, idx, deps)
              }
            }
          }
        None => ()
      }
      for tr in rsm.transfers {
        add_event_trigger_deps(
          tr.trigger_record,
          tr.trigger_mutation,
          tr.trigger_keys,
          tr.trigger_match,
          idx,
          deps,
        )
        match owner_rec {
          Some(hr) => {
            match tr.host_match {
              Some(hm) =>
                for key in hm.referenced_keys() {
                  let root = dotted_root_segment(key)
                  if !owned_set.contains(root) && root != "id" {
                    add_dotted_field_deps(hr, key, idx, deps)
                  }
                }
              None => ()
            }
            for pf in tr.patch_fields {
              add_patch_expr_host_deps(hr, owned_set, pf.expr, deps)
            }
          }
          None => ()
        }
      }
    }
    RealTime(rt) => {
      add_data_dep_list(owner_rec, rt.data_deps, idx, deps)
      match owner_rec {
        Some(hr) => add_attr_query_deps(hr, rt.attribute_query, idx, deps)
        None => ()
      }
    }
    ScopedSequence(seq) =>
      match owner_rec {
        Some(hr) => {
          for item in seq.scope {
            match item {
              ScalarScope(path~, ..) | RefScope(path~, ..) =>
                add_dotted_field_deps(hr, path, idx, deps)
            }
          }
          add_match_exp_deps(hr, seq.match_exp, idx, deps)
        }
        None => ()
      }
    RealDictionary(dc) => add_data_dep_list(owner_rec, dc.data_deps, idx, deps)
    Custom(cc) => {
      add_data_dep_list(owner_rec, cc.data_deps, idx, deps)
      for ed in cc.event_deps {
        add_event_trigger_deps(
          ed.record_name,
          ed.mutation_type,
          ed.keys,
          None,
          idx,
          deps,
        )
      }
      match owner_rec {
        Some(hr) => add_attr_query_deps(hr, cc.attribute_query, idx, deps)
        None => ()
      }
    }
  }
  deps
}

///|
fn record_derives_from(
  rec : String,
  base_candidate : String,
  idx : SchemaIndex,
) -> Bool {
  if rec == base_candidate {
    return true
  }
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [rec]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if visited.contains(cur) {
      continue
    }
    visited[cur] = true
    if cur == base_candidate {
      return true
    }
    match idx.entity_map.get(cur) {
      Some(e) => {
        match e.filtered {
          Some(f) => queue.push(f.base_entity)
          None => ()
        }
        match e.merged {
          Some(m) =>
            for inp in m.input_entities {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
    match idx.relation_map.get(cur) {
      Some(r) => {
        match r.filtered {
          Some(f) => queue.push(f.base_relation)
          None => ()
        }
        match r.merged {
          Some(m) =>
            for inp in m.input_relations {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
  }
  false
}

///|
fn producer_satisfies_dep(
  producer : DepGraphNode,
  consumer : DepGraphNode,
  dep : DepRef,
  idx : SchemaIndex,
) -> Bool {
  let is_same_node = producer.id == consumer.id
  match dep {
    DepRef::Dictionary(d) =>
      match producer.product {
        NodeProduct::GlobalDict(pd) => pd == d
        _ => false
      }
    DepRef::RecordExistence(rec) =>
      match producer.product {
        NodeProduct::WholeRecord(pr) => pr == rec
        NodeProduct::RecordProperties(pr, props) =>
          !is_same_node &&
          props.contains(hard_deletion_property_name) &&
          record_derives_from(rec, pr, idx) &&
          (match consumer.product {
            NodeProduct::RecordProperties(cr, _) => cr != pr
            _ => true
          })
        NodeProduct::GlobalDict(_) => false
      }
    DepRef::RecordField(rec, field) =>
      match producer.product {
        NodeProduct::WholeRecord(pr) => pr == rec
        NodeProduct::RecordProperties(pr, props) =>
          props.contains(field) && record_derives_from(rec, pr, idx)
        NodeProduct::GlobalDict(_) => false
      }
    DepRef::RecordAnyField(rec) =>
      match producer.product {
        NodeProduct::WholeRecord(pr) => pr == rec
        NodeProduct::RecordProperties(pr, _) =>
          if !record_derives_from(rec, pr, idx) {
            false
          } else {
            match consumer.product {
              NodeProduct::RecordProperties(cr, _) => cr != pr
              _ => true
            }
          }
        NodeProduct::GlobalDict(_) => false
      }
  }
}

///|
fn find_cycle_dfs(
  u : Int32,
  adj : Array[Array[Int32]],
  nodes : Array[DepGraphNode],
  color : Array[Int32],
  stack : Array[Int32],
) -> Array[String]? {
  color[u] = 1
  stack.push(u)
  for v in adj[u] {
    if color[v] == 1 {
      let cycle : Array[String] = []
      let mut found_start = false
      for s_idx in stack {
        if s_idx == v {
          found_start = true
        }
        if found_start {
          cycle.push(nodes[s_idx].id)
        }
      }
      cycle.push(nodes[v].id)
      return Some(cycle)
    } else if color[v] == 0 {
      match find_cycle_dfs(v, adj, nodes, color, stack) {
        Some(cycle) => return Some(cycle)
        None => ()
      }
    }
  }
  let _ = stack.pop()
  color[u] = 2
  None
}

///|
/// Compile-time Security Theorem 2:
/// Stratified Acyclic Dependency Graph across all modules (data deps + sync event triggers + views).
/// Returns arena-indexed dependency graph and deterministic topological order
/// (cycle-proof even when `enforce_acyclic == false`).
fn enforce_theorem_2_acyclic_graph(
  schema : Schema,
  idx : SchemaIndex,
  enforce_acyclic : Bool,
) -> DepGraphResult raise SchemaError {
  let nodes : Array[DepGraphNode] = []

  // 1. Add filtered/merged entity & relation view nodes
  for e in schema.entities {
    match e.filtered {
      Some(f) => {
        let deps : Array[DepRef] = [DepRef::RecordExistence(f.base_entity)]
        add_match_exp_deps(f.base_entity, Some(f.match_exp), idx, deps)
        nodes.push({
          id: "entity:" + e.name,
          product: NodeProduct::WholeRecord(e.name),
          deps,
        })
      }
      None =>
        match e.merged {
          Some(m) => {
            let deps : Array[DepRef] = []
            for inp in m.input_entities {
              deps.push(DepRef::RecordExistence(inp))
            }
            nodes.push({
              id: "entity:" + e.name,
              product: NodeProduct::WholeRecord(e.name),
              deps,
            })
          }
          None => ()
        }
    }
  }
  for r in schema.relations {
    match r.filtered {
      Some(f) => {
        let deps : Array[DepRef] = [DepRef::RecordExistence(f.base_relation)]
        add_match_exp_deps(f.base_relation, Some(f.match_exp), idx, deps)
        nodes.push({
          id: "relation:" + r.name,
          product: NodeProduct::WholeRecord(r.name),
          deps,
        })
      }
      None =>
        match r.merged {
          Some(m) => {
            let deps : Array[DepRef] = []
            for inp in m.input_relations {
              deps.push(DepRef::RecordExistence(inp))
            }
            nodes.push({
              id: "relation:" + r.name,
              product: NodeProduct::WholeRecord(r.name),
              deps,
            })
          }
          None => ()
        }
    }
  }

  // 2. Add normalized ComputationBinding nodes
  for b in schema.computation_bindings {
    let product = match b.target {
      BindingTarget::Global(d) => NodeProduct::GlobalDict(d)
      BindingTarget::Entity(e) => NodeProduct::WholeRecord(e)
      BindingTarget::Relation(r) => NodeProduct::WholeRecord(r)
      BindingTarget::Property(record~, ..)
      | BindingTarget::Properties(record~, ..) => {
        let props : Array[String] = []
        for pair in binding_owned_property_pairs(b) {
          props.push(pair.1)
        }
        NodeProduct::RecordProperties(record, props)
      }
    }
    let deps = extract_binding_deps(b, idx)
    nodes.push({ id: b.id, product, deps, })
  }

  // 3. Build Arena adjacency list (producer -> consumer)
  let n = nodes.length()
  let adj : Array[Array[Int32]] = []
  let in_degree : Array[Int32] = []
  for _i = 0; _i < n; _i = _i + 1 {
    adj.push([])
    in_degree.push(0)
  }
  for c = 0; c < n; c = c + 1 {
    let consumer = nodes[c]
    for p = 0; p < n; p = p + 1 {
      let producer = nodes[p]
      let mut linked = false
      for dep in consumer.deps {
        if producer_satisfies_dep(producer, consumer, dep, idx) {
          linked = true
          break
        }
      }
      if linked {
        adj[p].push(c)
        in_degree[c] = in_degree[c] + 1
      }
    }
  }

  // 4. Enforce acyclicity via 3-color DFS when enabled (default for Schema::compile)
  if enforce_acyclic {
    let color : Array[Int32] = []
    for _i = 0; _i < n; _i = _i + 1 {
      color.push(0)
    }
    let stack : Array[Int32] = []
    for i = 0; i < n; i = i + 1 {
      if color[i] == 0 {
        match find_cycle_dfs(i, adj, nodes, color, stack) {
          Some(cycle_path) =>
            raise SchemaError::CyclicDependency(
              cycle_path~,
              detail="cyclic computation dependency detected: " +
                cycle_path.join(" -> "),
            )
          None => ()
        }
      }
    }
  }

  // 5. Compute deterministic Kahn topological order (cycle-proof for legacy_compat)
  let queue : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if in_degree[i] == 0 {
      queue.push(i)
    }
  }
  let visited_topo : Array[Bool] = []
  for _i = 0; _i < n; _i = _i + 1 {
    visited_topo.push(false)
  }
  let topo_order : Array[String] = []
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    if visited_topo[u] {
      continue
    }
    visited_topo[u] = true
    topo_order.push(nodes[u].id)
    for v in adj[u] {
      in_degree[v] = in_degree[v] - 1
      if in_degree[v] == 0 && !visited_topo[v] {
        queue.push(v)
      }
    }
  }
  // Append any remaining nodes in deterministic order when enforce_acyclic == false
  for i = 0; i < n; i = i + 1 {
    if !visited_topo[i] {
      visited_topo[i] = true
      topo_order.push(nodes[i].id)
    }
  }
  { nodes, adj, topological_order: topo_order, }
}

///|
/// Compile-time Security Theorem 3:
/// Monotonic `AND` policy conjunction & default Fail-Closed enforcement for `Protected` interactions.
fn enforce_theorem_3_fail_closed_policies(
  schema : Schema,
  options : CompileOptions,
) -> Unit raise SchemaError {
  if !options.enforce_fail_closed_policies {
    return
  }
  for it in schema.interactions {
    match it.visibility {
      InteractionVisibility::Protected =>
        if schema.effective_conditions(it.name) is None {
          raise SchemaError::UnprotectedInteraction(
            interaction=it.name,
            detail="Protected interaction '\{it.name}' has no effective admission policy; add inline conditions, attach a PolicyBinding, or mark InteractionVisibility::Public",
          )
        }
      InteractionVisibility::Public | InteractionVisibility::Internal => ()
    }
  }
}

///|
/// Validates compile-time PII & compliance invariants:
/// 1. Unconditionally rejects `FieldSensitivity::Pii` / `FieldSensitivity::SecretPii`
///    on pure `DataBased` derived property columns (while allowing fact columns and
///    event-folded / `RecordStateMachine` / `StateMachine` / `ExternalProcess` governed columns);
/// 2. When `options.enforce_pii_subject_entities` is true, verifies that every declared
///    `subject_kind` resolves to a declared `Entity` in the schema.
fn validate_pii_annotations(
  schema : Schema,
  idx : SchemaIndex,
  options : CompileOptions,
) -> Unit raise SchemaError {
  let data_based_set : Map[String, Bool] = Map([])
  for pair in schema.data_based_derived_fields() {
    data_based_set[pair.0 + "\u0000" + pair.1] = true
  }
  let check_record_prop = fn(
    record_name : String,
    p : Property,
  ) -> Unit raise SchemaError {
    match p.sensitivity.pii_target() {
      None => ()
      Some((subject_kind, _subject_key_path)) => {
        for owner in expand_derived_field_owners(schema, record_name) {
          if data_based_set.contains(owner + "\u0000" + p.name) {
            raise SchemaError::ConflictingDeclaration(
              kind="FieldSensitivity",
              name="\{record_name}.\{p.name}",
              detail="pure DataBased derived property '\{record_name}.\{p.name}' cannot carry FieldSensitivity::Pii or FieldSensitivity::SecretPii; annotate fact or event-folded/state-machine columns instead",
            )
          }
        }
        if options.enforce_pii_subject_entities &&
          !idx.entity_map.contains(subject_kind) {
          raise SchemaError::UnknownReference(
            owner_kind="FieldSensitivity",
            owner_name="\{record_name}.\{p.name}",
            ref_kind="Entity",
            ref_name=subject_kind,
          )
        }
      }
    }
  }
  for e in schema.entities {
    for p in e.declared_properties() {
      check_record_prop(e.name, p)
    }
  }
  for r in schema.relations {
    for p in r.declared_properties() {
      check_record_prop(r.name, p)
    }
  }
  for it in schema.interactions {
    match it.auto_erase_subject {
      Some(spec) => {
        if it.action.kind == ActionKind::Get {
          raise SchemaError::InvalidInteraction(
            interaction=it.name,
            detail="ActionKind::Get interaction '\{it.name}' cannot declare auto_erase_subject",
          )
        }
        if spec.subject_kind.trim().length() == 0 {
          raise SchemaError::InvalidInteraction(
            interaction=it.name,
            detail="auto_erase_subject.subject_kind must not be empty",
          )
        }
        if !is_valid_dotted_path(spec.subject_id_path) {
          raise SchemaError::InvalidInteraction(
            interaction=it.name,
            detail="auto_erase_subject.subject_id_path '\{spec.subject_id_path}' must be a valid dotted path",
          )
        }
        match spec.mode {
          AutoEraseMode::Pseudonymize(tok) if tok.trim().length() == 0 =>
            raise SchemaError::InvalidInteraction(
              interaction=it.name,
              detail="auto_erase_subject Pseudonymize token must not be empty",
            )
          _ => ()
        }
        if options.enforce_pii_subject_entities &&
          !idx.entity_map.contains(spec.subject_kind) {
          raise SchemaError::UnknownReference(
            owner_kind="AutoEraseSubjectSpec",
            owner_name=it.name,
            ref_kind="Entity",
            ref_name=spec.subject_kind,
          )
        }
      }
      None => ()
    }
  }
  if options.enforce_pii_subject_entities {
    for it in schema.interactions {
      match it.payload {
        Some(ps) =>
          for item in ps.items {
            match item.sensitivity.pii_target() {
              Some((subject_kind, _)) =>
                if !idx.entity_map.contains(subject_kind) {
                  raise SchemaError::UnknownReference(
                    owner_kind="FieldSensitivity",
                    owner_name="\{it.name}.\{item.name}",
                    ref_kind="Entity",
                    ref_name=subject_kind,
                  )
                }
              None => ()
            }
          }
        None => ()
      }
    }
  }
}

///|
/// Authoritative Open Schema compilation entrypoint.
///
/// Assembles 0..N composable `SchemaModule`s, desugars inline computations into normalized
/// `ComputationBinding`s, validates all v1 & v2 concept/constraint/index/port declarations,
/// and enforces Compile-Time Security Theorems 1 (unique derived owner + controlled
/// `ExternalProcess`/`RecordStateMachine` state co-ownership), 2 (stratified acyclic DAG),
/// and 3 (monotonic `AND` policy conjunction + default Fail-Closed for `Protected` interactions).
pub fn Schema::compile(
  modules : Array[SchemaModule],
  options~ : CompileOptions = CompileOptions::default(),
) -> Schema raise SchemaError {
  let seen_modules : Map[String, Bool] = Map([])
  let entities : Array[Entity] = []
  let relations : Array[Relation] = []
  let dictionaries : Array[RealDictionary] = []
  let event_sources : Array[EventSource] = []
  let interactions : Array[Interaction] = []
  let side_effects : Array[RecordMutationSideEffect] = []
  let custom_property_types : Array[CustomPropertyTypeDesc] = []
  let seen_custom_types : Map[String, CustomPropertyTypeDesc] = Map([])
  let computation_bindings : Array[ComputationBinding] = []
  let policy_bindings : Array[PolicyBinding] = []
  let outboxes : Array[OutboxSpec] = []
  let scheduled_triggers : Array[ScheduledTriggerSpec] = []
  let external_processes : Array[ExternalProcessSpec] = []

  // Assemble all modules in declaration order and desugar inline computations
  for m in modules {
    assert_valid_namespaced_identifier("SchemaModule", m.name)
    if seen_modules.contains(m.name) {
      raise SchemaError::DuplicateName(kind="SchemaModule", name=m.name)
    }
    seen_modules[m.name] = true
    let mod_tag : String? = Some(m.name)

    for e in m.entities {
      entities.push(e)
      match e.computation {
        Some(spec) =>
          computation_bindings.push(
            ComputationBinding::new(
              target=BindingTarget::Entity(e.name),
              spec~,
              version=e.computation_version,
              module_name=mod_tag,
            ),
          )
        None => ()
      }
      for p in e.declared_properties() {
        match p.computation {
          Some(spec) =>
            computation_bindings.push(
              ComputationBinding::new(
                target=BindingTarget::Property(record=e.name, property=p.name),
                spec~,
                join_key=p.join_key,
                version=p.computation_version,
                module_name=mod_tag,
              ),
            )
          None => ()
        }
      }
    }

    for r in m.relations {
      relations.push(r)
      match r.computation {
        Some(spec) =>
          computation_bindings.push(
            ComputationBinding::new(
              target=BindingTarget::Relation(r.name),
              spec~,
              version=r.computation_version,
              module_name=mod_tag,
            ),
          )
        None => ()
      }
      for p in r.declared_properties() {
        match p.computation {
          Some(spec) =>
            computation_bindings.push(
              ComputationBinding::new(
                target=BindingTarget::Property(record=r.name, property=p.name),
                spec~,
                join_key=p.join_key,
                version=p.computation_version,
                module_name=mod_tag,
              ),
            )
          None => ()
        }
      }
    }

    for d in m.dictionaries {
      dictionaries.push(d)
      match d.computation {
        Some(spec) =>
          computation_bindings.push(
            ComputationBinding::new(
              target=BindingTarget::Global(d.name),
              spec~,
              version=d.computation_version,
              module_name=mod_tag,
            ),
          )
        None => ()
      }
    }

    for es in m.event_sources {
      event_sources.push(es)
    }
    for it in m.interactions {
      interactions.push(it)
    }
    for se in m.side_effects {
      side_effects.push(se)
    }
    for ct in m.custom_property_types {
      validate_custom_property_type(ct.name, ct)
      match seen_custom_types.get(ct.name) {
        Some(existing) =>
          if existing != ct {
            raise SchemaError::ConflictingDeclaration(
              kind="CustomPropertyType",
              name=ct.name,
              detail="conflicting custom property type declarations for '\{ct.name}' across modules (sqlite_type/postgres_type/args differ)",
            )
          }
        None => {
          seen_custom_types[ct.name] = ct
          custom_property_types.push(ct)
        }
      }
    }
    for b in m.computation_bindings {
      let stamped_mod = match b.module_name {
        Some(_) => b.module_name
        None => mod_tag
      }
      computation_bindings.push({
        id: b.id,
        target: b.target,
        spec: b.spec,
        join_key: b.join_key,
        version: b.version,
        requires_serializable: b.requires_serializable,
        module_name: stamped_mod,
        auto_create_host: b.auto_create_host,
      })
    }
    for pb in m.policy_bindings {
      let stamped_mod = match pb.module_name {
        Some(_) => pb.module_name
        None => mod_tag
      }
      policy_bindings.push({
        interaction_name: pb.interaction_name,
        conditions: pb.conditions,
        module_name: stamped_mod,
      })
    }
    for ob in m.outboxes {
      outboxes.push(ob)
    }
    for st in m.scheduled_triggers {
      scheduled_triggers.push(st)
    }
    for ep in m.external_processes {
      external_processes.push(ep)
    }
  }

  let entity_index_by_name : Map[String, Int32] = Map([])
  for i = 0; i < entities.length(); i = i + 1 {
    let ename = entities[i].name
    if !entity_index_by_name.contains(ename) {
      entity_index_by_name[ename] = i
    }
  }
  let relation_index_by_name : Map[String, Int32] = Map([])
  for i = 0; i < relations.length(); i = i + 1 {
    let rname = relations[i].name
    if !relation_index_by_name.contains(rname) {
      relation_index_by_name[rname] = i
    }
  }

  let draft : Schema = {
    entities,
    relations,
    dictionaries,
    event_sources,
    interactions,
    side_effects,
    custom_property_types,
    computation_bindings,
    policy_bindings,
    outboxes,
    scheduled_triggers,
    external_processes,
    plan: CompiledSchemaPlan::empty(),
    entity_index_by_name,
    relation_index_by_name,
    derived_fields_cache: [],
    derived_field_set: Map([]),
    manual_value_field_set: Map([]),
    data_based_derived_fields_cache: [],
    data_based_derived_field_set: Map([]),
    derived_entities_cache: [],
    derived_entity_set: Map([]),
    derived_relations_cache: [],
    derived_relation_set: Map([]),
    event_folded_entity_set: Map([]),
    event_folded_relation_set: Map([]),
    non_wildcard_interaction_subscribers: Map([]),
  }

  // 1. Base concept & reference validation
  let idx = validate_schema_base(draft)

  // 2. v2 CheckConstraint & IndexSpec validation
  validate_v2_constraints_and_indexes(draft, idx)

  // 3. Unified inline + external ComputationBinding validation
  validate_all_computation_bindings(draft, idx, options)

  // 4. External PolicyBinding & port spec validation
  validate_policy_bindings(draft, idx)
  validate_outboxes(draft, idx)
  validate_scheduled_triggers(draft, idx)
  validate_external_processes(draft, idx)

  // 5. Theorem 1: Global unique derived owner (+ ExternalProcess/RecordStateMachine co-ownership exception)
  enforce_theorem_1_unique_owners(draft)

  // 6. Theorem 2: Stratified acyclic dependency graph
  let dep_graph = enforce_theorem_2_acyclic_graph(
    draft,
    idx,
    options.enforce_acyclic_dependencies,
  )

  // 7. Theorem 3: Monotonic policy conjunction & default Fail-Closed
  enforce_theorem_3_fail_closed_policies(draft, options)

  // Precompute derived field / entity / relation lookup caches once at compile time
  let (derived_fields_cache, derived_field_set, manual_value_field_set) = compute_derived_fields_cache(
    draft,
  )
  let (data_based_derived_fields_cache, data_based_derived_field_set) = compute_data_based_derived_fields_cache(
    draft,
  )
  let (derived_entities_cache, derived_entity_set) = compute_derived_entities_cache(
    draft,
  )
  let (derived_relations_cache, derived_relation_set) = compute_derived_relations_cache(
    draft,
  )
  let (event_folded_entity_set, event_folded_relation_set) = compute_event_folded_target_sets(
    draft,
  )
  let cached_draft : Schema = {
    ..draft,
    derived_fields_cache,
    derived_field_set,
    manual_value_field_set,
    data_based_derived_fields_cache,
    data_based_derived_field_set,
    derived_entities_cache,
    derived_entity_set,
    derived_relations_cache,
    derived_relation_set,
    event_folded_entity_set,
    event_folded_relation_set,
  }

  // The columns a computation names to be written are ones it can write
  validate_named_write_columns(cached_draft, idx)

  // 7a. Retention is only honoured on fact and event-folded entities
  validate_state_derived_view_retention(cached_draft)

  // 7b. Compliance invariants: reject @pii/@secret_pii on pure DataBased derived columns
  //     and optionally enforce declared subject_kind entities
  validate_pii_annotations(cached_draft, idx, options)

  // 8. Six Backward-Inference Static Compiler Passes (Pass 1 - Pass 6)
  let (compiled_plan, non_wildcard_interaction_subscribers) = run_backward_inference_passes(
    cached_draft, idx, dep_graph,
  )

  { ..cached_draft, plan: compiled_plan, non_wildcard_interaction_subscribers, }
}
