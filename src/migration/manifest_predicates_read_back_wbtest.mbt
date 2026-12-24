// The predicates of a manifest, read back from their JSON. Nothing but the tests of
// what a manifest says of them needs that.

///|
fn decode_match_op_json(j : Json) -> @core.MatchOp raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for MatchOp",
      )
  }
  let tag = match obj.get("tag") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'tag' in MatchOp JSON",
      )
  }
  let req_val = fn() -> Json raise MigrationError {
    match obj.get("value") {
      Some(v) => v
      None =>
        raise MigrationError::ManifestCorrupted(
          message="Missing 'value' in MatchOp '" + tag + "'",
        )
    }
  }
  let req_str_val = fn() -> String raise MigrationError {
    match obj.get("value") {
      Some(String(s)) => s
      _ =>
        raise MigrationError::ManifestCorrupted(
          message="Expected string 'value' in MatchOp '" + tag + "'",
        )
    }
  }
  let req_arr_val = fn() -> Array[Json] raise MigrationError {
    match obj.get("values") {
      Some(Array(vs)) => vs
      _ =>
        raise MigrationError::ManifestCorrupted(
          message="Expected array 'values' in MatchOp '" + tag + "'",
        )
    }
  }
  match tag {
    "Eq" => @core.MatchOp::eq(req_val())
    "Ne" => @core.MatchOp::ne(req_val())
    "Gt" => @core.MatchOp::gt(req_val())
    "Gte" => @core.MatchOp::gte(req_val())
    "Lt" => @core.MatchOp::lt(req_val())
    "Lte" => @core.MatchOp::lte(req_val())
    "In" => @core.MatchOp::in_(req_arr_val())
    "NotIn" => @core.MatchOp::not_in(req_arr_val())
    "IsNull" => @core.MatchOp::IsNull
    "IsNotNull" => @core.MatchOp::IsNotNull
    "Contains" => @core.MatchOp::Contains(req_str_val())
    "StartsWith" => @core.MatchOp::StartsWith(req_str_val())
    "EndsWith" => @core.MatchOp::EndsWith(req_str_val())
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown MatchOp tag '" + tag + "'",
      )
  }
}

///|
fn decode_bool_exp_json(j : Json) -> @core.BoolExp raise MigrationError {
  if flat_parts(j) is Some((tag, terms, shape)) {
    let join = if tag == "And" {
      @core.BoolExp::and_
    } else {
      @core.BoolExp::or_
    }
    guard join_in_shape(terms.map(decode_bool_exp_json), shape, join)
      is Some(whole) else {
      raise MigrationError::ManifestCorrupted(
        message="'$shape' in BoolExp::\{tag} JSON does not join its terms",
      )
    }
    return whole
  }
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for BoolExp",
      )
  }
  let tag = match obj.get("tag") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'tag' in BoolExp JSON",
      )
  }
  match tag {
    "True" => @core.BoolExp::True
    "False" => @core.BoolExp::False
    "Atom" => {
      let key = match obj.get("key") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'key' in BoolExp::Atom JSON",
          )
      }
      let op_json = match obj.get("op") {
        Some(v) => v
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'op' in BoolExp::Atom JSON",
          )
      }
      @core.BoolExp::atom(key, decode_match_op_json(op_json))
    }
    "And" => {
      let l = match obj.get("left") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'left' in BoolExp::And JSON",
          )
      }
      let r = match obj.get("right") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'right' in BoolExp::And JSON",
          )
      }
      @core.BoolExp::and_(l, r)
    }
    "Or" => {
      let l = match obj.get("left") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'left' in BoolExp::Or JSON",
          )
      }
      let r = match obj.get("right") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'right' in BoolExp::Or JSON",
          )
      }
      @core.BoolExp::or_(l, r)
    }
    "Not" => {
      let inner = match obj.get("inner") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'inner' in BoolExp::Not JSON",
          )
      }
      @core.BoolExp::not_(inner)
    }
    "FieldRef" => {
      let lhs = match obj.get("lhs") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'lhs' in BoolExp::FieldRef JSON",
          )
      }
      let op = match obj.get("op") {
        Some(String("Eq")) => @core.ScalarCompareOp::Eq
        Some(String("Ne")) => @core.ScalarCompareOp::Ne
        Some(String("Gt")) => @core.ScalarCompareOp::Gt
        Some(String("Gte")) => @core.ScalarCompareOp::Gte
        Some(String("Lt")) => @core.ScalarCompareOp::Lt
        Some(String("Lte")) => @core.ScalarCompareOp::Lte
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Invalid or missing 'op' in BoolExp::FieldRef JSON",
          )
      }
      let rhs = match obj.get("rhs") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'rhs' in BoolExp::FieldRef JSON",
          )
      }
      @core.BoolExp::field_ref(lhs, op, rhs)
    }
    "HierarchyMatch" => {
      let parent_key = match obj.get("parent_key") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'parent_key' in BoolExp::HierarchyMatch JSON",
          )
      }
      let root_id = match obj.get("root_id") {
        Some(v) => v
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'root_id' in BoolExp::HierarchyMatch JSON",
          )
      }
      let direction = match obj.get("direction") {
        Some(String("Descendants")) => @core.HierarchyDirection::Descendants
        Some(String("Ancestors")) => @core.HierarchyDirection::Ancestors
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Invalid or missing 'direction' in BoolExp::HierarchyMatch JSON",
          )
      }
      let include_self = match obj.get("include_self") {
        Some(True) => true
        Some(False) => false
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'include_self' in BoolExp::HierarchyMatch JSON",
          )
      }
      let max_depth = match obj.get("max_depth") {
        Some(Number(n, ..)) => n.to_int()
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'max_depth' in BoolExp::HierarchyMatch JSON",
          )
      }
      if max_depth <= 0 {
        raise MigrationError::ManifestCorrupted(
          message="Invalid non-positive 'max_depth' in BoolExp::HierarchyMatch JSON",
        )
      }
      @core.BoolExp::HierarchyMatch(
        parent_key~,
        root_id=@core.JsonLiteral::new(root_id),
        direction~,
        include_self~,
        max_depth~,
      )
    }
    "Exists" | "NotExists" => {
      let target_entity = match obj.get("target_entity") {
        Some(String(s)) if s.length() > 0 => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing or empty 'target_entity' in BoolExp::" +
              tag +
              " JSON",
          )
      }
      let join_pairs : Array[@core.KeyEquiJoinPair] = []
      match obj.get("join_pairs") {
        Some(Array(items)) if items.length() > 0 =>
          for item in items {
            match item {
              Object(pobj) => {
                let hp = match pobj.get("host_property") {
                  Some(String(s)) if s.length() > 0 => s
                  _ =>
                    raise MigrationError::ManifestCorrupted(
                      message="Missing or empty 'host_property' in BoolExp::" +
                        tag +
                        " join_pairs JSON",
                    )
                }
                let sp = match pobj.get("source_property") {
                  Some(String(s)) if s.length() > 0 => s
                  _ =>
                    raise MigrationError::ManifestCorrupted(
                      message="Missing or empty 'source_property' in BoolExp::" +
                        tag +
                        " join_pairs JSON",
                    )
                }
                join_pairs.push(
                  @core.KeyEquiJoinPair::new(
                    host_property=hp,
                    source_property=sp,
                  ),
                )
              }
              _ =>
                raise MigrationError::ManifestCorrupted(
                  message="Invalid join_pair entry in BoolExp::" + tag + " JSON",
                )
            }
          }
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing or empty 'join_pairs' in BoolExp::" + tag + " JSON",
          )
      }
      let filter = match obj.get("filter") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'filter' in BoolExp::" + tag + " JSON",
          )
      }
      if tag == "Exists" {
        @core.BoolExp::Exists(
          target_entity~,
          join_pairs=ReadOnlyArray::from_array(join_pairs),
          filter~,
        )
      } else {
        @core.BoolExp::NotExists(
          target_entity~,
          join_pairs=ReadOnlyArray::from_array(join_pairs),
          filter~,
        )
      }
    }
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown BoolExp tag '" + tag + "'",
      )
  }
}

///|
fn decode_filtered_entity_spec(
  j : Json,
) -> @core.FilteredEntitySpec raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for FilteredEntitySpec",
      )
  }
  let base_entity = match obj.get("base_entity") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'base_entity' in FilteredEntitySpec JSON",
      )
  }
  let match_exp = match obj.get("match_exp") {
    Some(v) => decode_bool_exp_json(v)
    None =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'match_exp' in FilteredEntitySpec JSON",
      )
  }
  { base_entity, match_exp, }
}
