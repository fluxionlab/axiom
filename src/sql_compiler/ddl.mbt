///|
/// Quotes a PostgreSQL identifier using double quotes (escaping embedded `"` as `""`).
pub fn quote_pg_ident(ident : String) -> String {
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
/// Quotes a PostgreSQL string literal using single quotes (escaping embedded `'` as `''`).
pub fn quote_pg_literal(s : String) -> String {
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
/// Maps an ontology `ColumnValueType` to its native PostgreSQL 18 SQL type name.
pub fn pg_column_type(ty : @ontology.ColumnValueType) -> String {
  match ty {
    @ontology.ColumnValueType::Text => "TEXT"
    @ontology.ColumnValueType::Int64 => "BIGINT"
    @ontology.ColumnValueType::Bool => "BOOLEAN"
    @ontology.ColumnValueType::Decimal(precision~, scale~) =>
      "NUMERIC(\{precision}, \{scale})"
    @ontology.ColumnValueType::Bytes => "BYTEA"
    @ontology.ColumnValueType::TimestampMs => "BIGINT"
    @ontology.ColumnValueType::Json => "JSONB"
    @ontology.ColumnValueType::Vector(dims~) => "vector(\{dims})"
    @ontology.ColumnValueType::TextArray => "TEXT[]"
    @ontology.ColumnValueType::IntArray => "BIGINT[]"
  }
}

///|
/// Maps an ontology `ColumnValueType` to its PostgreSQL 18 array cast suffix (e.g. `text[]`).
pub fn pg_array_type(ty : @ontology.ColumnValueType) -> String {
  match ty {
    @ontology.ColumnValueType::Text => "text[]"
    @ontology.ColumnValueType::Int64 => "bigint[]"
    @ontology.ColumnValueType::Bool => "boolean[]"
    @ontology.ColumnValueType::Decimal(..) => "numeric[]"
    @ontology.ColumnValueType::Bytes => "bytea[]"
    @ontology.ColumnValueType::TimestampMs => "bigint[]"
    @ontology.ColumnValueType::Json => "jsonb[]"
    @ontology.ColumnValueType::Vector(..) => "text[]"
    @ontology.ColumnValueType::TextArray => "text[]"
    @ontology.ColumnValueType::IntArray => "bigint[]"
  }
}

///|
/// Wraps an unnested array element expression with an explicit cast when PostgreSQL
/// requires one (e.g. `text[]` elements inserted into a `vector(d)` column).
pub fn pg_cast_from_array_elem(
  expr_sql : String,
  ty : @ontology.ColumnValueType,
) -> String {
  match ty {
    @ontology.ColumnValueType::Vector(..) => "(\{expr_sql})::vector"
    _ => expr_sql
  }
}

///|
/// Returns the per-entity staging table name `"_FoldStage_<Entity>"`.
pub fn fold_stage_table_name(entity : String) -> String {
  "_FoldStage_\{entity}"
}

///|
/// Hidden wide accumulator column name `"_acc_sum_<col>"` (`NUMERIC(38, s_in)`).
pub fn acc_sum_col_name(col : String) -> String {
  "_acc_sum_\{col}"
}

///|
/// Hidden count accumulator column name `"_acc_cnt_<col>"` (`BIGINT`) for `Average`.
pub fn acc_cnt_col_name(col : String) -> String {
  "_acc_cnt_\{col}"
}

///|
/// Hidden true-count accumulator column name `"_acc_true_<col>"` (`BIGINT`) for `Any`.
pub fn acc_true_col_name(col : String) -> String {
  "_acc_true_\{col}"
}

///|
/// Hidden false-count accumulator column name `"_acc_false_<col>"` (`BIGINT`) for `Every`.
pub fn acc_false_col_name(col : String) -> String {
  "_acc_false_\{col}"
}

///|
/// Hidden Z-Set multiplicity column name `"_kp_multiplicity"` (`BIGINT`) for `KeyedProjection` entities.
pub fn kp_multiplicity_col_name() -> String {
  "_kp_multiplicity"
}

///|
/// Hidden per-timer monotonic generation fence column name `"_timer_gen_<name>"` (`BIGINT`).
pub fn timer_gen_col_name(timer_name : String) -> String {
  "_timer_gen_\{timer_name}"
}

///|
/// Hidden per-external-process monotonic attempt fence column name `"_ep_fence_<name>"` (`BIGINT`).
pub fn ep_fence_col_name(process_name : String) -> String {
  "_ep_fence_\{process_name}"
}

///|
/// Infers the persistent wide accumulator scale `s_in` for a `KeyedProjection` `Sum` column.
pub fn infer_kp_sum_accumulator_scale(
  host_entity : String,
  derived_col : String,
  reducer : @ontology.ProjectionReducer?,
  extra_sources : ReadOnlyArray[@ontology.KeyedProjectionSource],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Int32 {
  let mut best = match
    col_types.get(@ontology.ColRef::new(host_entity, derived_col)) {
    Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
      if scale < 0 {
        0
      } else {
        scale
      }
    _ => 0
  }
  match reducer {
    Some(@ontology.ProjectionReducer::Sum(e)) => {
      let es = infer_expr_decimal_scale(e, col_types)
      if es > best {
        best = es
      }
    }
    _ => ()
  }
  for esrc in extra_sources {
    match esrc.reducer {
      Some(@ontology.ProjectionReducer::Sum(e)) => {
        let es = infer_expr_decimal_scale(e, col_types)
        if es > best {
          best = es
        }
      }
      _ => ()
    }
  }
  best
}

///|
/// Infers the persistent wide accumulator scale `s_in` for a `GroupAggregate` column.
pub fn infer_agg_accumulator_scale(
  host_entity : String,
  derived_col : String,
  agg : @ontology.AggOp,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Int32 {
  let host_scale = match
    col_types.get(@ontology.ColRef::new(host_entity, derived_col)) {
    Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
      if scale < 0 {
        0
      } else {
        scale
      }
    _ => 0
  }
  match agg {
    @ontology.AggOp::Average(expr~, ..) =>
      infer_expr_decimal_scale(expr, col_types)
    @ontology.AggOp::Sum(expr) => {
      let es = infer_expr_decimal_scale(expr, col_types)
      if es > host_scale {
        es
      } else {
        host_scale
      }
    }
    @ontology.AggOp::WeightedSum(value~, weight~) => {
      let es = infer_expr_decimal_scale(value, col_types) +
        infer_expr_decimal_scale(weight, col_types)
      if es > host_scale {
        es
      } else {
        host_scale
      }
    }
    _ => 0
  }
}

///|
/// Returns all non-derived columns of an entity in declaration order.
pub fn non_derived_columns(
  spec : @ontology.EntitySpec,
) -> ReadOnlyArray[@ontology.ColumnDecl] {
  let out : Array[@ontology.ColumnDecl] = []
  for c in spec.columns() {
    match c.role {
      @ontology.ColumnRoleKind::Derived => ()
      _ => out.push(c)
    }
  }
  ReadOnlyArray::from_array(out)
}

///|
fn pg_derived_default_clause(
  col : @ontology.ColumnDecl,
  spec : @ontology.EntitySpec,
) -> String {
  for d in spec.derived() {
    if d.col() == col.name {
      match d.def() {
        @ontology.DerivedDef::GroupAggregate(agg~, ..) =>
          match agg {
            @ontology.AggOp::Count
            | @ontology.AggOp::Sum(_)
            | @ontology.AggOp::WeightedSum(..) =>
              match col.value_type {
                @ontology.ColumnValueType::Int64
                | @ontology.ColumnValueType::Decimal(..) => return " DEFAULT 0"
                _ => ()
              }
            @ontology.AggOp::Any(_) => return " DEFAULT FALSE"
            @ontology.AggOp::Every(_) => return " DEFAULT TRUE"
            @ontology.AggOp::Average(..) => return ""
          }
        @ontology.DerivedDef::SameRowScalar(..) =>
          if !col.nullable {
            match col.value_type {
              @ontology.ColumnValueType::Int64
              | @ontology.ColumnValueType::Decimal(..) => return " DEFAULT 0"
              @ontology.ColumnValueType::Bool => return " DEFAULT FALSE"
              @ontology.ColumnValueType::Text => return " DEFAULT ''"
              _ => ()
            }
          }
        @ontology.DerivedDef::KeyedProjection(reducer~, ..) =>
          match reducer {
            Some(@ontology.ProjectionReducer::Count)
            | Some(@ontology.ProjectionReducer::Sum(_)) =>
              match col.value_type {
                @ontology.ColumnValueType::Int64
                | @ontology.ColumnValueType::Decimal(..) => return " DEFAULT 0"
                _ => ()
              }
            None => ()
          }
        _ => ()
      }
    }
  }
  ""
}

///|
/// Compiles PostgreSQL 18 `CREATE TABLE` DDL for a single business entity,
/// including `NUMERIC(p,s)`, `CHECK`, immediate vs `DEFERRABLE INITIALLY DEFERRED`
/// `UNIQUE` constraints, and `DEFERRABLE INITIALLY DEFERRED` `FOREIGN KEY` constraints
/// explicitly carrying `(child_fk_col, parent_ref_col)`.
pub fn compile_entity_table_ddl(
  spec : @ontology.EntitySpec,
  uniques : ReadOnlyArray[@plan.CompiledUniqueConstraint],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  timers~ : ReadOnlyArray[@ontology.TimerDecl] = ReadOnlyArray::from_array([]),
  external_processes~ : ReadOnlyArray[@ontology.ExternalProcessDecl] = ReadOnlyArray::from_array([],
  ),
) -> String {
  let buf = StringBuilder()
  let tbl = quote_pg_ident(spec.name())
  buf.write_string("CREATE TABLE IF NOT EXISTS \{tbl} (\n")
  buf.write_string("  \"id\" TEXT COLLATE \"C\" PRIMARY KEY,\n")
  buf.write_string("  \"_version\" BIGINT NOT NULL DEFAULT 1,\n")
  buf.write_string("  \"_erased\" BOOLEAN NOT NULL DEFAULT FALSE")

  for c in spec.columns() {
    buf.write_string(",\n  ")
    buf.write_string(quote_pg_ident(c.name))
    buf.write_string(" ")
    buf.write_string(pg_column_type(c.value_type))
    if c.value_type == @ontology.ColumnValueType::Text {
      buf.write_string(" COLLATE \"C\"")
    }
    match c.role {
      @ontology.ColumnRoleKind::Derived => {
        let def_clause = pg_derived_default_clause(c, spec)
        if !c.nullable && def_clause.length() > 0 {
          buf.write_string(" NOT NULL")
        }
        buf.write_string(def_clause)
      }
      _ => if !c.nullable { buf.write_string(" NOT NULL") }
    }
  }

  // Persistent hidden wide-accumulator, boolean-counter, & KeyedProjection Z-Set multiplicity columns (D-05.3/4)
  let mut has_kp = false
  let mut kp_key_cols : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
  for d in spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(
        key_cols~,
        reducer~,
        extra_sources~,
        ..
      ) => {
        if !has_kp {
          has_kp = true
          kp_key_cols = key_cols
          let mult_col = quote_pg_ident(kp_multiplicity_col_name())
          buf.write_string(",\n  \{mult_col} BIGINT NOT NULL DEFAULT 0")
        }
        match reducer {
          Some(@ontology.ProjectionReducer::Sum(_)) =>
            match col_types.get(@ontology.ColRef::new(spec.name(), d.col())) {
              Some(@ontology.ColumnValueType::Decimal(..)) => {
                let s_in = infer_kp_sum_accumulator_scale(
                  spec.name(),
                  d.col(),
                  reducer,
                  extra_sources,
                  col_types,
                )
                let sum_col = quote_pg_ident(acc_sum_col_name(d.col()))
                buf.write_string(
                  ",\n  \{sum_col} NUMERIC(38, \{s_in}) NOT NULL DEFAULT 0",
                )
              }
              _ => ()
            }
          _ => ()
        }
      }
      @ontology.DerivedDef::GroupAggregate(agg~, ..) =>
        match agg {
          @ontology.AggOp::Average(..) => {
            let s_in = infer_agg_accumulator_scale(
              spec.name(),
              d.col(),
              agg,
              col_types,
            )
            let sum_col = quote_pg_ident(acc_sum_col_name(d.col()))
            let cnt_col = quote_pg_ident(acc_cnt_col_name(d.col()))
            buf.write_string(
              ",\n  \{sum_col} NUMERIC(38, \{s_in}) NOT NULL DEFAULT 0",
            )
            buf.write_string(",\n  \{cnt_col} BIGINT NOT NULL DEFAULT 0")
          }
          @ontology.AggOp::Sum(_) =>
            match col_types.get(@ontology.ColRef::new(spec.name(), d.col())) {
              Some(@ontology.ColumnValueType::Decimal(..)) => {
                let s_in = infer_agg_accumulator_scale(
                  spec.name(),
                  d.col(),
                  agg,
                  col_types,
                )
                let sum_col = quote_pg_ident(acc_sum_col_name(d.col()))
                buf.write_string(
                  ",\n  \{sum_col} NUMERIC(38, \{s_in}) NOT NULL DEFAULT 0",
                )
              }
              _ => ()
            }
          @ontology.AggOp::WeightedSum(..) => {
            let s_in = infer_agg_accumulator_scale(
              spec.name(),
              d.col(),
              agg,
              col_types,
            )
            let sum_col = quote_pg_ident(acc_sum_col_name(d.col()))
            buf.write_string(
              ",\n  \{sum_col} NUMERIC(38, \{s_in}) NOT NULL DEFAULT 0",
            )
          }
          @ontology.AggOp::Any(_) => {
            let t_col = quote_pg_ident(acc_true_col_name(d.col()))
            buf.write_string(",\n  \{t_col} BIGINT NOT NULL DEFAULT 0")
          }
          @ontology.AggOp::Every(_) => {
            let f_col = quote_pg_ident(acc_false_col_name(d.col()))
            buf.write_string(",\n  \{f_col} BIGINT NOT NULL DEFAULT 0")
          }
          @ontology.AggOp::Count => ()
        }
      _ => ()
    }
  }

  // Persistent hidden per-timer generation fence columns `"_timer_gen_<name>"` (D-08.2)
  for tm in timers {
    if tm.host_entity == spec.name() {
      let gen_col = quote_pg_ident(timer_gen_col_name(tm.name))
      buf.write_string(",\n  \{gen_col} BIGINT NOT NULL DEFAULT 0")
    }
  }

  // Persistent hidden per-external-process attempt fence columns `"_ep_fence_<name>"` (D-08.3)
  for ep in external_processes {
    if ep.host_entity == spec.name() {
      let fence_col = quote_pg_ident(ep_fence_col_name(ep.name))
      buf.write_string(",\n  \{fence_col} BIGINT NOT NULL DEFAULT 0")
    }
  }

  for chk in spec.checks() {
    match chk {
      @ontology.CheckConstraint::NeqCols(name~, col_a~, col_b~) => {
        buf.write_string(",\n  CONSTRAINT ")
        buf.write_string(quote_pg_ident(name))
        buf.write_string(" CHECK (")
        buf.write_string(quote_pg_ident(col_a))
        buf.write_string(" <> ")
        buf.write_string(quote_pg_ident(col_b))
        buf.write_string(")")
      }
      @ontology.CheckConstraint::Predicate(name~, expr~) => {
        let pred_sql = compile_expr_sql(
          expr,
          table_alias="",
          col_types~,
          subst_map=Map([]),
        )
        buf.write_string(",\n  CONSTRAINT ")
        buf.write_string(quote_pg_ident(name))
        buf.write_string(" CHECK (\{pred_sql})")
      }
    }
  }

  for uq in uniques {
    if uq.entity == spec.name() && !uq.is_symmetric && uq.partial_where is None {
      buf.write_string(",\n  CONSTRAINT ")
      buf.write_string(quote_pg_ident(uq.name))
      buf.write_string(" UNIQUE (")
      for i = 0; i < uq.cols.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(quote_pg_ident(uq.cols[i]))
      }
      buf.write_string(")")
      if uq.mode == @plan.UniqueMode::DeferredMutable {
        buf.write_string(" DEFERRABLE INITIALLY DEFERRED")
      }
    }
  }

  // Natural-key UNIQUE constraint for `KeyedProjection` entities (`ON CONFLICT` target, D-05.3)
  if has_kp && !(kp_key_cols.length() == 1 && kp_key_cols[0] == "id") {
    let mut already_unique = false
    for uq in uniques {
      if uq.entity == spec.name() &&
        !uq.is_symmetric &&
        uq.partial_where is None &&
        uq.mode == @plan.UniqueMode::ImmediateImmutable &&
        uq.cols.length() == kp_key_cols.length() {
        let mut same = true
        for ki = 0; ki < kp_key_cols.length(); ki = ki + 1 {
          if uq.cols[ki] != kp_key_cols[ki] {
            same = false
            break
          }
        }
        if same {
          already_unique = true
          break
        }
      }
    }
    if !already_unique {
      let uq_name = quote_pg_ident("_kp_nat_key_\{spec.name()}")
      buf.write_string(",\n  CONSTRAINT \{uq_name} UNIQUE (")
      for ki = 0; ki < kp_key_cols.length(); ki = ki + 1 {
        if ki > 0 {
          buf.write_string(", ")
        }
        buf.write_string(quote_pg_ident(kp_key_cols[ki]))
      }
      buf.write_string(")")
    }
  }

  for fk in spec.foreign_keys() {
    buf.write_string(",\n  CONSTRAINT ")
    buf.write_string(quote_pg_ident(fk.name))
    buf.write_string(" FOREIGN KEY (")
    buf.write_string(quote_pg_ident(fk.child_fk_col))
    buf.write_string(") REFERENCES ")
    buf.write_string(quote_pg_ident(fk.target_entity))
    buf.write_string("(")
    buf.write_string(quote_pg_ident(fk.parent_ref_col))
    buf.write_string(") DEFERRABLE INITIALLY DEFERRED")
  }

  buf.write_string("\n)")
  buf.to_string()
}

///|
/// Compiles PostgreSQL 18 DDL for the per-entity strongly typed staging table
/// `"_FoldStage_<Entity>"` used for mixed fold + set single-publish transactions.
pub fn compile_fold_stage_ddl(spec : @ontology.EntitySpec) -> String {
  let buf = StringBuilder()
  let tbl = quote_pg_ident(fold_stage_table_name(spec.name()))
  buf.write_string("CREATE TABLE IF NOT EXISTS \{tbl} (\n")
  buf.write_string("  \"tx_id\" BIGINT NOT NULL,\n")
  buf.write_string("  \"row_id\" TEXT COLLATE \"C\" NOT NULL,\n")
  buf.write_string("  \"is_born\" BOOLEAN NOT NULL DEFAULT FALSE")
  for c in non_derived_columns(spec) {
    let has_col = quote_pg_ident("has_\{c.name}")
    let val_col = quote_pg_ident("val_\{c.name}")
    let ty = pg_column_type(c.value_type)
    buf.write_string(",\n  \{has_col} BOOLEAN NOT NULL DEFAULT FALSE")
    buf.write_string(",\n  \{val_col} \{ty}")
    if c.value_type == @ontology.ColumnValueType::Text {
      buf.write_string(" COLLATE \"C\"")
    }
  }
  buf.write_string(",\n  PRIMARY KEY (\"tx_id\", \"row_id\")\n)")
  buf.to_string()
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `_Change_` column-level audit table.
pub fn compile_change_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_Change_" (
    #|  "seq" BIGSERIAL PRIMARY KEY,
    #|  "tx_id" BIGINT NOT NULL,
    #|  "layer" INTEGER NOT NULL,
    #|  "entity" TEXT COLLATE "C" NOT NULL,
    #|  "row_id" TEXT COLLATE "C" NOT NULL,
    #|  "col_name" TEXT COLLATE "C" NOT NULL,
    #|  "old_val" TEXT,
    #|  "new_val" TEXT,
    #|  "cause_name" TEXT,
    #|  "cause_ent" TEXT,
    #|  "cause_pk" TEXT,
    #|  "payload_index" INTEGER,
    #|  "subject_id" TEXT COLLATE "C"
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `_DispatchReached_` Rule-6 tracking table.
pub fn compile_dispatch_reached_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_DispatchReached_" (
    #|  "tx_id" BIGINT NOT NULL,
    #|  "transition_name" TEXT COLLATE "C" NOT NULL,
    #|  "entity" TEXT COLLATE "C" NOT NULL,
    #|  "row_id" TEXT COLLATE "C" NOT NULL,
    #|  "target_state" TEXT COLLATE "C" NOT NULL,
    #|  PRIMARY KEY ("tx_id", "transition_name", "entity", "row_id", "target_state")
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `_GroupAnchor_` natural-key synchronization table (D-05.1).
pub fn compile_group_anchor_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_GroupAnchor_" (
    #|  "agg_id" TEXT COLLATE "C" NOT NULL,
    #|  "group_key_hash" TEXT COLLATE "C" NOT NULL,
    #|  "_version" BIGINT NOT NULL DEFAULT 1,
    #|  PRIMARY KEY ("agg_id", "group_key_hash")
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `"_Idempotency_"` replay table (`D-09.2` O3,
/// `D-09.3`, `DEF-C41-03`). `"subject_refs"` stores canonical `"<subject_entity>:<subject_id>"`
/// tags with a GIN index so subject erasure is 100% decoupled from optional `"_Change_"`.
pub fn compile_idempotency_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_Idempotency_" (
    #|  "interaction_name" TEXT COLLATE "C" NOT NULL,
    #|  "idempotency_key" TEXT COLLATE "C" NOT NULL,
    #|  "caller_id" TEXT COLLATE "C" NOT NULL,
    #|  "payload_sha256" TEXT COLLATE "C" NOT NULL,
    #|  "subject_id" TEXT COLLATE "C",
    #|  "outcome_json" TEXT NOT NULL,
    #|  "created_at_ms" BIGINT NOT NULL,
    #|  "subject_refs" TEXT[] NOT NULL DEFAULT '{}'::text[],
    #|  PRIMARY KEY ("interaction_name", "idempotency_key", "caller_id")
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the monotonic outbox ID sequence `"_outbox_id_seq"`.
pub fn compile_outbox_sequence_ddl() -> String {
  "CREATE SEQUENCE IF NOT EXISTS \"_outbox_id_seq\""
}

///|
/// Compiles PostgreSQL 18 DDL for the transactional `"_Outbox_"` table (D-08.1).
pub fn compile_outbox_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_Outbox_" (
    #|  "id" TEXT COLLATE "C" PRIMARY KEY DEFAULT ('ob_' || lpad(nextval('"_outbox_id_seq"')::text, 20, '0')),
    #|  "tx_id" BIGINT NOT NULL,
    #|  "outbox_name" TEXT COLLATE "C" NOT NULL,
    #|  "topic" TEXT COLLATE "C" NOT NULL,
    #|  "source_entity" TEXT COLLATE "C" NOT NULL,
    #|  "source_row_id" TEXT COLLATE "C" NOT NULL,
    #|  "event_kind" TEXT COLLATE "C" NOT NULL,
    #|  "payload_json" TEXT NOT NULL,
    #|  "dedup_key" TEXT COLLATE "C",
    #|  "subject_id" TEXT COLLATE "C",
    #|  "status" TEXT COLLATE "C" NOT NULL DEFAULT 'pending',
    #|  "attempts" INTEGER NOT NULL DEFAULT 0,
    #|  "max_attempts" INTEGER NOT NULL DEFAULT 5,
    #|  "base_backoff_ms" BIGINT NOT NULL DEFAULT 1000,
    #|  "max_backoff_ms" BIGINT NOT NULL DEFAULT 60000,
    #|  "next_attempt_at_ms" BIGINT NOT NULL,
    #|  "lease_owner" TEXT COLLATE "C",
    #|  "lease_until_ms" BIGINT,
    #|  "last_error" TEXT,
    #|  "created_at_ms" BIGINT NOT NULL,
    #|  "updated_at_ms" BIGINT NOT NULL
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `"_CausalRoot_"` version anchor table (`D-08.2`).
pub fn compile_causal_root_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_CausalRoot_" (
    #|  "causal_root_key" TEXT COLLATE "C" PRIMARY KEY,
    #|  "_version" BIGINT NOT NULL DEFAULT 1
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the monotonic external receipt ID sequence.
pub fn compile_external_receipt_sequence_ddl() -> String {
  "CREATE SEQUENCE IF NOT EXISTS \"_external_receipt_id_seq\""
}

///|
/// Compiles PostgreSQL 18 DDL for the permanent `"_ExternalReceipt_"` inbound sequencing table (`D-08.2`, `D-09.3`).
pub fn compile_external_receipt_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_ExternalReceipt_" (
    #|  "id" TEXT COLLATE "C" PRIMARY KEY DEFAULT ('rcpt_' || lpad(nextval('"_external_receipt_id_seq"')::text, 20, '0')),
    #|  "port_name" TEXT COLLATE "C" NOT NULL,
    #|  "correlation_key" TEXT COLLATE "C" NOT NULL,
    #|  "causal_root_key" TEXT COLLATE "C" NOT NULL,
    #|  "receipt_seq" BIGINT NOT NULL,
    #|  "provider_receipt_id" TEXT COLLATE "C",
    #|  "received_at_ms" BIGINT NOT NULL,
    #|  "status" TEXT COLLATE "C" NOT NULL DEFAULT 'pending',
    #|  "payload_json" TEXT NOT NULL,
    #|  "subject_entity" TEXT COLLATE "C",
    #|  "subject_id" TEXT COLLATE "C",
    #|  "unattributed_personal_fields" TEXT,
    #|  "last_error" TEXT,
    #|  "created_at_ms" BIGINT NOT NULL,
    #|  "updated_at_ms" BIGINT NOT NULL,
    #|  CONSTRAINT "_ext_receipt_port_corr_seq_uq" UNIQUE ("port_name", "correlation_key", "receipt_seq")
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for the monotonic external process attempt ID sequence.
pub fn compile_external_process_attempt_sequence_ddl() -> String {
  "CREATE SEQUENCE IF NOT EXISTS \"_external_process_attempt_id_seq\""
}

///|
/// Compiles PostgreSQL 18 DDL for the fenced `"_ExternalProcessAttempt_"` table (`D-08.3`, `R-06`).
pub fn compile_external_process_attempt_table_ddl() -> String {
  (
    #|CREATE TABLE IF NOT EXISTS "_ExternalProcessAttempt_" (
    #|  "id" TEXT COLLATE "C" PRIMARY KEY DEFAULT ('epa_' || lpad(nextval('"_external_process_attempt_id_seq"')::text, 20, '0')),
    #|  "tx_id" BIGINT NOT NULL,
    #|  "process_name" TEXT COLLATE "C" NOT NULL,
    #|  "host_entity" TEXT COLLATE "C" NOT NULL,
    #|  "host_id" TEXT COLLATE "C" NOT NULL,
    #|  "attempt_fence" BIGINT NOT NULL,
    #|  "op_idempotency_key" TEXT COLLATE "C" NOT NULL,
    #|  "compensation_kind" TEXT COLLATE "C",
    #|  "source_process_name" TEXT COLLATE "C",
    #|  "matched_attempt_fence" BIGINT,
    #|  "causal_root_key" TEXT COLLATE "C",
    #|  "subject_id" TEXT COLLATE "C",
    #|  "idempotency_contract" TEXT COLLATE "C" NOT NULL,
    #|  "payload_json" TEXT NOT NULL,
    #|  "status" TEXT COLLATE "C" NOT NULL DEFAULT 'pending',
    #|  "attempts" INTEGER NOT NULL DEFAULT 0,
    #|  "max_attempts" INTEGER NOT NULL DEFAULT 5,
    #|  "base_backoff_ms" BIGINT NOT NULL DEFAULT 1000,
    #|  "max_backoff_ms" BIGINT NOT NULL DEFAULT 60000,
    #|  "timeout_ms" BIGINT NOT NULL DEFAULT 30000,
    #|  "next_attempt_at_ms" BIGINT NOT NULL,
    #|  "claim_lease_token" TEXT COLLATE "C",
    #|  "lease_owner" TEXT COLLATE "C",
    #|  "lease_until_ms" BIGINT,
    #|  "dispatch_started_at_ms" BIGINT,
    #|  "settled_outcome" TEXT COLLATE "C",
    #|  "provider_receipt_id" TEXT COLLATE "C",
    #|  "last_error" TEXT,
    #|  "created_at_ms" BIGINT NOT NULL,
    #|  "updated_at_ms" BIGINT NOT NULL,
    #|  CONSTRAINT "_ep_attempt_op_idemp_uq" UNIQUE ("op_idempotency_key")
    #|)
  )
}

///|
/// Compiles PostgreSQL 18 DDL for a symmetric unique constraint (`LEAST`/`GREATEST`).
pub fn compile_symmetric_unique_ddl(
  uq : @plan.CompiledUniqueConstraint,
) -> String {
  let idx_name = quote_pg_ident(uq.name)
  let tbl = quote_pg_ident(uq.entity)
  let ca = quote_pg_ident(uq.cols[0])
  let cb = quote_pg_ident(uq.cols[1])
  "CREATE UNIQUE INDEX IF NOT EXISTS \{idx_name} ON \{tbl} (LEAST(\{ca}, \{cb}), GREATEST(\{ca}, \{cb}))"
}

///|
/// Compiles PostgreSQL 18 DDL for a partial unique index (`CREATE UNIQUE INDEX ... WHERE (...)`).
/// Partial unique indexes are never `DEFERRABLE` in PostgreSQL (`F-01`, `D-05.1`).
pub fn compile_partial_unique_ddl(
  uq : @plan.CompiledUniqueConstraint,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> String {
  let idx_name = quote_pg_ident(uq.name)
  let tbl = quote_pg_ident(uq.entity)
  let buf = StringBuilder()
  buf.write_string("CREATE UNIQUE INDEX IF NOT EXISTS \{idx_name} ON \{tbl} (")
  for i = 0; i < uq.cols.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(quote_pg_ident(uq.cols[i]))
  }
  buf.write_string(")")
  match uq.partial_where {
    Some(wexpr) => {
      let where_sql = compile_expr_sql(
        wexpr,
        table_alias="",
        col_types~,
        subst_map=Map([]),
      )
      buf.write_string(" WHERE (\{where_sql})")
    }
    None => ()
  }
  buf.to_string()
}

///|
/// Compiles PostgreSQL 18 DDL for an automatically synthesized secondary or HNSW index.
pub fn compile_index_ddl(
  idx : @plan.CompiledIndexSpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> String {
  let idx_name = quote_pg_ident(idx.name)
  let tbl = quote_pg_ident(idx.entity)
  match idx.vector_metric {
    Some(metric) => {
      let col = quote_pg_ident(idx.cols[0].0)
      let ops = match metric {
        @ontology.VectorMetric::Cosine => "vector_cosine_ops"
        @ontology.VectorMetric::L2 => "vector_l2_ops"
      }
      let partial = match idx.partial_where {
        Some(w) => " WHERE \{w}"
        None => ""
      }
      "CREATE INDEX IF NOT EXISTS \{idx_name} ON \{tbl} USING hnsw (\{col} \{ops})\{partial}"
    }
    None => {
      let uniq = if idx.unique { "UNIQUE " } else { "" }
      let buf = StringBuilder()
      buf.write_string(
        "CREATE \{uniq}INDEX IF NOT EXISTS \{idx_name} ON \{tbl} (",
      )
      for i = 0; i < idx.cols.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let col_name = idx.cols[i].0
        let dir = idx.cols[i].1
        buf.write_string(quote_pg_ident(col_name))
        let is_text = if col_name == "id" ||
          (
            idx.entity == "_Change_" &&
            (
              col_name == "entity" ||
              col_name == "row_id" ||
              col_name == "subject_id"
            )
          ) ||
          (
            idx.entity == "_Outbox_" &&
            (
              col_name == "topic" ||
              col_name == "dedup_key" ||
              col_name == "subject_id" ||
              col_name == "status" ||
              col_name == "outbox_name" ||
              col_name == "source_entity" ||
              col_name == "source_row_id" ||
              col_name == "lease_owner"
            )
          ) ||
          (
            idx.entity == "_ExternalReceipt_" &&
            (
              col_name == "port_name" ||
              col_name == "correlation_key" ||
              col_name == "causal_root_key" ||
              col_name == "provider_receipt_id" ||
              col_name == "status" ||
              col_name == "subject_entity" ||
              col_name == "subject_id"
            )
          ) ||
          (
            idx.entity == "_Idempotency_" &&
            (
              col_name == "interaction_name" ||
              col_name == "idempotency_key" ||
              col_name == "caller_id" ||
              col_name == "payload_sha256" ||
              col_name == "subject_id"
            )
          ) ||
          (
            idx.entity == "_ExternalProcessAttempt_" &&
            (
              col_name == "process_name" ||
              col_name == "host_entity" ||
              col_name == "host_id" ||
              col_name == "op_idempotency_key" ||
              col_name == "compensation_kind" ||
              col_name == "source_process_name" ||
              col_name == "causal_root_key" ||
              col_name == "subject_id" ||
              col_name == "idempotency_contract" ||
              col_name == "status" ||
              col_name == "claim_lease_token" ||
              col_name == "lease_owner" ||
              col_name == "settled_outcome" ||
              col_name == "provider_receipt_id"
            )
          ) {
          true
        } else {
          match col_types.get(@ontology.ColRef::new(idx.entity, col_name)) {
            Some(@ontology.ColumnValueType::Text) => true
            _ => false
          }
        }
        if is_text {
          buf.write_string(" COLLATE \"C\"")
        }
        // For unique arbiter indexes (e.g. `_Outbox_` dedup `ON CONFLICT`), omit explicit
        // `NULLS FIRST` so PostgreSQL arbiter index inference matches cleanly.
        if !idx.unique {
          match dir {
            @ontology.SortDir::AscNullsFirst =>
              buf.write_string(" ASC NULLS FIRST")
            @ontology.SortDir::DescNullsLast =>
              buf.write_string(" DESC NULLS LAST")
          }
        }
      }
      buf.write_string(")")
      match idx.partial_where {
        Some(w) => buf.write_string(" WHERE \{w}")
        None => ()
      }
      buf.to_string()
    }
  }
}

///|
/// Canonical zero-column PostgreSQL gate lock table name for a `SubjectErasurePlan` (`1..9999`).
pub fn erasure_gate_table_name(gate_id : Int64) -> String {
  "_Gate_Erasure_\{gate_id}"
}

///|
/// Canonical zero-column PostgreSQL gate lock table name for a `G_tbl` SCC (`10001+`).
pub fn scc_gate_table_name(gate_id : Int64) -> String {
  "_Gate_Scc_\{gate_id}"
}

///|
/// Canonical zero-column PostgreSQL gate lock table name for a Step-2 conflict group (`20001+`).
pub fn group_gate_table_name(gate_id : Int64) -> String {
  "_Gate_Group_\{gate_id}"
}

///|
/// Compiles all PostgreSQL 18 DDL statements for a `CompiledPlan` in dependency-safe order
/// (internal tables, zero-column gate lock tables, business tables, symmetric unique indexes,
/// per-entity `_FoldStage_`, and synthesized composite/vector indexes).
pub fn compile_all_ddl(plan : @plan.CompiledPlan) -> ReadOnlyArray[String] {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  let mut has_vector_col = false
  for ent in plan.entities() {
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
      match c.value_type {
        @ontology.ColumnValueType::Vector(..) => has_vector_col = true
        _ => ()
      }
    }
  }

  let stmts : Array[String] = []
  if has_vector_col {
    stmts.push("CREATE EXTENSION IF NOT EXISTS vector")
  }
  stmts.push(compile_change_table_ddl())
  stmts.push(compile_dispatch_reached_table_ddl())
  stmts.push(compile_group_anchor_table_ddl())
  stmts.push(compile_idempotency_table_ddl())
  stmts.push(
    "CREATE INDEX IF NOT EXISTS \"idx__Idempotency__subject_refs\" ON \"_Idempotency_\" USING GIN (\"subject_refs\") WITH (fastupdate = off) WHERE cardinality(\"subject_refs\") > 0",
  )
  stmts.push(compile_causal_root_table_ddl())
  stmts.push(compile_external_receipt_sequence_ddl())
  stmts.push(compile_external_receipt_table_ddl())
  if plan.outboxes().length() > 0 {
    stmts.push(compile_outbox_sequence_ddl())
    stmts.push(compile_outbox_table_ddl())
  }
  if plan.external_processes().length() > 0 {
    stmts.push(compile_external_process_attempt_sequence_ddl())
    stmts.push(compile_external_process_attempt_table_ddl())
  }

  // Zero-row, zero-column PostgreSQL gate lock tables (`1..9999` erasure gates, `10001+` SCC gates).
  // Having zero user columns guarantees zero interference with dynamic `pg_attribute` canary scans.
  let erasure_gate_ids : Array[Int64] = []
  let eg_seen : Map[Int64, Bool] = Map([])
  for ep in plan.erasure_plans() {
    if ep.erasure_gate_id > 0L && !eg_seen.contains(ep.erasure_gate_id) {
      eg_seen[ep.erasure_gate_id] = true
      erasure_gate_ids.push(ep.erasure_gate_id)
    }
  }
  erasure_gate_ids.sort_by(Int64::compare)
  for gid in erasure_gate_ids {
    let qtbl = quote_pg_ident(erasure_gate_table_name(gid))
    stmts.push("CREATE TABLE IF NOT EXISTS \{qtbl} ()")
  }

  let scc_gate_ids : Array[Int64] = []
  let sg_seen : Map[Int64, Bool] = Map([])
  for scc in plan.table_write_graph().sccs {
    match scc.advisory_gate_id {
      Some(gid) =>
        if gid > 0L && !sg_seen.contains(gid) {
          sg_seen[gid] = true
          scc_gate_ids.push(gid)
        }
      None => ()
    }
  }
  scc_gate_ids.sort_by(Int64::compare)
  for gid in scc_gate_ids {
    let qtbl = quote_pg_ident(scc_gate_table_name(gid))
    stmts.push("CREATE TABLE IF NOT EXISTS \{qtbl} ()")
  }

  let group_gate_ids : Array[Int64] = []
  let gg_seen : Map[Int64, Bool] = Map([])
  for cg in plan.conflict_groups() {
    match cg.gate_id {
      Some(gid) =>
        if gid > 0L && !gg_seen.contains(gid) {
          gg_seen[gid] = true
          group_gate_ids.push(gid)
        }
      None => ()
    }
  }
  group_gate_ids.sort_by(Int64::compare)
  for gid in group_gate_ids {
    let qtbl = quote_pg_ident(group_gate_table_name(gid))
    stmts.push("CREATE TABLE IF NOT EXISTS \{qtbl} ()")
  }

  for ent in plan.entities() {
    stmts.push(
      compile_entity_table_ddl(
        ent,
        plan.unique_constraints(),
        col_types,
        timers=plan.timers(),
        external_processes=plan.external_processes(),
      ),
    )
  }

  for uq in plan.unique_constraints() {
    if uq.is_symmetric {
      stmts.push(compile_symmetric_unique_ddl(uq))
    } else if uq.partial_where is Some(_) {
      stmts.push(compile_partial_unique_ddl(uq, col_types))
    }
  }

  // Generate `_FoldStage_<Entity>` tables for every entity appearing in mixed fold+set layers
  // (or fold layers) across both regular and synthetic timer interactions so zero per-transaction DDL is ever needed.
  let stage_needed : Map[String, Bool] = Map([])
  for ip in plan.interactions() {
    for lp in ip.layers {
      for e in lp.mixed_fold_set_entities {
        stage_needed[e] = true
      }
    }
  }
  for tm in plan.timers() {
    match plan.timer_interaction_plan(tm.name) {
      Some(tip) =>
        for lp in tip.layers {
          for e in lp.mixed_fold_set_entities {
            stage_needed[e] = true
          }
        }
      None => ()
    }
  }
  for ent in plan.entities() {
    if stage_needed.contains(ent.name()) {
      stmts.push(compile_fold_stage_ddl(ent))
    }
  }

  for idx in plan.indexes() {
    stmts.push(compile_index_ddl(idx, col_types))
  }

  ReadOnlyArray::from_array(stmts)
}
