///|
/// Cross-entity batch equi-join lookup hydration (`ERStorage::hydrate_equi_joins` /
/// `ERStorage::hydrate_equi_joins_in_tx`).
/// Compresses $N$ parent records × $K$ lookup specifications into constant $K$
/// deduplicated parameterized SQL queries (0 queries when no valid non-null keys exist),
/// using `<c1> IN ($1, ...)` for single-column joins and `(<c1>, <c2>, ...) IN (($1, $2), ...)`
/// for composite joins across both SQLite and PostgreSQL.

///|
let equi_join_max_params_per_chunk : Int32 = 500

///|
priv struct ValidatedEquiJoinLookup {
  lookup : EquiJoinLookupSpec
  target_mapping : EntityMapping
  target_cols : Array[ColumnMapping]
  target_visible_props : Array[String]
  effective_filter : MatchExp
}

///|
fn normalize_for_equi_join_key(
  col : ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  match col.logical_kind {
    ColumnLogicalKind::Decimal(..) =>
      @driver.SqlValue::Decimal(decimal_from_sql_value(val))
    _ => normalize_value_for_column(col, val)
  }
}

///|
fn equi_join_tuple_bucket_key(vals : Array[@driver.SqlValue]) -> String {
  let parts : Array[Json] = []
  for v in vals {
    let tagged = match v {
      @driver.SqlValue::Null => "N"
      @driver.SqlValue::Bool(b) => if b { "B:1" } else { "B:0" }
      @driver.SqlValue::Int(i) => "I:" + i.to_string()
      @driver.SqlValue::Float(f) => "F:" + f.to_string()
      @driver.SqlValue::Decimal(d) => "D:" + d.normalize().to_string()
      @driver.SqlValue::Text(s) => "T:" + s
      @driver.SqlValue::Bytes(bs) => "X:" + encode_bytes_hex_lower(bs)
    }
    parts.push(Json::string(tagged))
  }
  @text.json_text(Json::array(parts))
}

///|
fn clone_record_for_equi_join(rec : Record) -> Record {
  Record::new(fields=rec.fields.copy(), relations=rec.relations.copy())
}

///|
async fn ERStorage::hydrate_equi_joins_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  records : Array[Record],
  lookups : Array[EquiJoinLookupSpec],
) -> Array[Record] raise StorageError {
  // 1. Fail-fast validation of every lookup specification even when `records` is empty.
  let seen_aliases : Map[String, Bool] = Map([])
  let validated : Array[ValidatedEquiJoinLookup] = []
  for lookup in lookups.map(EquiJoinLookupSpec::detached) {
    if !@core.is_valid_identifier(lookup.alias_name) {
      raise StorageError::InvalidQuery(
        "EquiJoinLookupSpec alias_name '" +
        lookup.alias_name +
        "' must be a valid identifier",
      )
    }
    if seen_aliases.contains(lookup.alias_name) {
      raise StorageError::InvalidQuery(
        "Duplicate EquiJoinLookupSpec alias_name '" + lookup.alias_name + "'",
      )
    }
    seen_aliases.set(lookup.alias_name, true)
    let (target_mapping, target_view_match_opt) = self.resolve_entity_target(
      lookup.target_entity,
    )
    if lookup.join_pairs.length() == 0 {
      raise StorageError::InvalidQuery(
        "EquiJoinLookupSpec '" +
        lookup.alias_name +
        "' join_pairs must not be empty",
      )
    }
    let target_cols : Array[ColumnMapping] = []
    for pair in lookup.join_pairs {
      if !@core.is_valid_identifier(pair.host_property) {
        raise StorageError::InvalidQuery(
          "EquiJoinLookupSpec '" +
          lookup.alias_name +
          "' host_property '" +
          pair.host_property +
          "' must be a valid identifier",
        )
      }
      if !@core.is_valid_identifier(pair.source_property) {
        raise StorageError::InvalidQuery(
          "EquiJoinLookupSpec '" +
          lookup.alias_name +
          "' source_property '" +
          pair.source_property +
          "' must be a valid identifier",
        )
      }
      target_cols.push(require_column(target_mapping, pair.source_property))
    }
    let target_visible_props = expand_field_list(
      target_mapping,
      lookup.fields,
      "EquiJoinLookupSpec.fields(" + lookup.alias_name + ")",
    )
    let effective_filter = match target_view_match_opt {
      Some(vm) => MatchExp::And(vm, lookup.filter)
      None => lookup.filter
    }
    let dummy_filter_params : Array[@driver.SqlValue] = []
    let _ = self.compile_match_exp_with_alias(
      target_mapping, effective_filter, "t0", dummy_filter_params, 1,
    )
    let dummy_order_params : Array[@driver.SqlValue] = []
    let _ = self.compile_order_by_sql(
      target_mapping,
      lookup.order_by,
      "t0",
      dummy_order_params,
      1,
    )
    validated.push({
      lookup,
      target_mapping,
      target_cols,
      target_visible_props,
      effective_filter,
    })
  }

  if records.length() == 0 {
    return []
  }

  let out_records : Array[Record] = records.map(clone_record_for_equi_join)

  // 2. Execute at most one deduplicated batch query per lookup (chunked only if > 500 params).
  for v in validated {
    let k = v.lookup.join_pairs.length()
    let parent_bkeys : Array[String?] = []
    let seen_bkeys : Map[String, Bool] = Map([])
    let unique_encoded_tuples : Array[Array[@driver.SqlValue]] = []

    for rec in out_records {
      let logical_tuple : Array[@driver.SqlValue] = []
      let encoded_tuple : Array[@driver.SqlValue] = []
      let mut all_valid = true
      for j = 0; j < k; j = j + 1 {
        let pair = v.lookup.join_pairs[j]
        let tcol = v.target_cols[j]
        match rec.fields.get(pair.host_property) {
          None | Some(@driver.SqlValue::Null) => {
            all_valid = false
            break
          }
          Some(raw_val) => {
            let norm_val = normalize_for_equi_join_key(tcol, raw_val)
            let enc_val = self.encode_value_for_column(
              tcol,
              raw_val,
              of=v.lookup.target_entity,
              id="",
            )
            logical_tuple.push(norm_val)
            encoded_tuple.push(enc_val)
          }
        }
      }
      if all_valid {
        let bkey = equi_join_tuple_bucket_key(logical_tuple)
        parent_bkeys.push(Some(bkey))
        if !seen_bkeys.contains(bkey) {
          seen_bkeys.set(bkey, true)
          unique_encoded_tuples.push(encoded_tuple)
        }
      } else {
        parent_bkeys.push(None)
      }
    }

    if unique_encoded_tuples.length() == 0 {
      for i = 0; i < out_records.length(); i = i + 1 {
        if v.lookup.many {
          out_records[i].relations.set(
            v.lookup.alias_name,
            HydratedRelation::Many([]),
          )
        } else {
          out_records[i].relations.set(
            v.lookup.alias_name,
            HydratedRelation::One(None),
          )
        }
      }
      continue
    }

    let target_select_props : Array[String] = []
    for p in v.target_visible_props {
      target_select_props.push(p)
    }
    for pair in v.lookup.join_pairs {
      append_unique_str(target_select_props, pair.source_property)
    }

    let chunk_size = if k <= 1 {
      equi_join_max_params_per_chunk
    } else {
      let s = equi_join_max_params_per_chunk / k
      if s < 1 {
        1
      } else {
        s
      }
    }

    let buckets : Map[String, Array[Map[String, @driver.SqlValue]]] = Map([])
    let root_alias = "t0"
    let selected_cols : Array[String] = []
    for prop_name in target_select_props {
      let col = require_column(v.target_mapping, prop_name)
      selected_cols.push(
        self.qualified_col(root_alias, col.column_name) +
        " AS " +
        self.dialect.quote_identifier(col.property_name),
      )
    }
    let select_prefix = "SELECT " +
      selected_cols.join(", ") +
      " FROM " +
      self.dialect.quote_identifier(v.target_mapping.table_name) +
      " AS " +
      self.dialect.quote_identifier(root_alias) +
      " WHERE "

    let total_tuples = unique_encoded_tuples.length()
    let mut chunk_start = 0
    while chunk_start < total_tuples {
      let chunk_end = if chunk_start + chunk_size < total_tuples {
        chunk_start + chunk_size
      } else {
        total_tuples
      }
      let params : Array[@driver.SqlValue] = []
      let in_pred = if k == 1 {
        let col_sql = self.qualified_col(
          root_alias,
          v.target_cols[0].column_name,
        )
        let phs : Array[String] = []
        for t = chunk_start; t < chunk_end; t = t + 1 {
          params.push(unique_encoded_tuples[t][0])
          phs.push(self.dialect.placeholder(params.length()))
        }
        col_sql + " IN (" + phs.join(", ") + ")"
      } else {
        let lhs_cols : Array[String] = []
        for c in v.target_cols {
          lhs_cols.push(self.qualified_col(root_alias, c.column_name))
        }
        let row_phs : Array[String] = []
        for t = chunk_start; t < chunk_end; t = t + 1 {
          let elem_phs : Array[String] = []
          for j = 0; j < k; j = j + 1 {
            params.push(unique_encoded_tuples[t][j])
            elem_phs.push(self.dialect.placeholder(params.length()))
          }
          row_phs.push("(" + elem_phs.join(", ") + ")")
        }
        "(" + lhs_cols.join(", ") + ") IN (" + row_phs.join(", ") + ")"
      }

      let (filter_sql, after_where_alias) = self.compile_match_exp_with_alias(
        v.target_mapping,
        v.effective_filter,
        root_alias,
        params,
        1,
      )
      let where_sql = if filter_sql == "1 = 1" {
        in_pred
      } else {
        "(" + in_pred + ") AND (" + filter_sql + ")"
      }
      let (order_sql, _) = self.compile_order_by_sql(
        v.target_mapping,
        v.lookup.order_by,
        root_alias,
        params,
        after_where_alias,
      )
      let sql = select_prefix + where_sql + order_sql
      let rows = self.checked_run_query(run_query, sql, params)
      for row in rows {
        let decoded = self.decode_row_to_fields(
          v.target_mapping.column_by_property,
          row,
        )
        let target_tuple : Array[@driver.SqlValue] = []
        let mut row_key_ok = true
        for j = 0; j < k; j = j + 1 {
          let pair = v.lookup.join_pairs[j]
          let tcol = v.target_cols[j]
          match decoded.get(pair.source_property) {
            None | Some(@driver.SqlValue::Null) => {
              row_key_ok = false
              break
            }
            Some(v_dec) =>
              target_tuple.push(normalize_for_equi_join_key(tcol, v_dec))
          }
        }
        if !row_key_ok {
          continue
        }
        let bkey = equi_join_tuple_bucket_key(target_tuple)
        let visible = extract_visible_fields(decoded, v.target_visible_props)
        match buckets.get(bkey) {
          Some(arr) => arr.push(visible)
          None => buckets.set(bkey, [visible])
        }
      }
      chunk_start = chunk_end
    }

    for i = 0; i < out_records.length(); i = i + 1 {
      let matched : Array[Map[String, @driver.SqlValue]] = match
        parent_bkeys[i] {
        Some(bkey) =>
          match buckets.get(bkey) {
            Some(arr) => arr
            None => []
          }
        None => []
      }
      if v.lookup.many {
        let rel_list : Array[RelatedRecord] = []
        for vis in matched {
          rel_list.push(RelatedRecord::new(fields=vis.copy()))
        }
        out_records[i].relations.set(
          v.lookup.alias_name,
          HydratedRelation::Many(rel_list),
        )
      } else if matched.length() > 0 {
        out_records[i].relations.set(
          v.lookup.alias_name,
          HydratedRelation::One(
            Some(RelatedRecord::new(fields=matched[0].copy())),
          ),
        )
      } else {
        out_records[i].relations.set(
          v.lookup.alias_name,
          HydratedRelation::One(None),
        )
      }
    }
  }

  out_records
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` inside an active
/// transaction using constant $K$ deduplicated parameterized SQL queries.
pub async fn ERStorage::hydrate_equi_joins_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  records : Array[Record],
  lookups : Array[EquiJoinLookupSpec],
) -> Array[Record] raise StorageError {
  self.hydrate_equi_joins_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    records,
    lookups,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` directly on `driver`
/// using constant $K$ deduplicated parameterized SQL queries.
pub async fn ERStorage::hydrate_equi_joins(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  records : Array[Record],
  lookups : Array[EquiJoinLookupSpec],
) -> Array[Record] raise StorageError {
  self.hydrate_equi_joins_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    records,
    lookups,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}
