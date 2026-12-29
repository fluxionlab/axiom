///|
/// Phase 4 M-01 / S1.2 pure SQL compiler tests (`wasm-gc` + `native` + `js`):
/// - `R3-A-01` & `L-03`: Pure-PII entity (empty `vals_del`) still emits `scrub_chg_ids` + `scrub_chg`
///   when `record_changes=true`, omits `scrub_chg` when `record_changes=false`, skips `Personal`/
///   `Secret`/`SecretPersonal` from `_Change_` delete insert, and projects `u._old_<bi>::text`
///   for `is_blob_ref` columns.
/// - `R3-B-03`: `Expr::LitInt(Int64::min_value)` compiles to `'-9223372036854775808'::bigint`.

///|
priv enum P4SqlPurePii {
  Witness
}

///|
test "r3_a01_sql_l03: pure-PII entity with empty vals_del scrubs _Change_ iff record_changes=true and projects blob_ref" {
  let (auth, _ent, (_c_email, _c_uri, _c_sec_blob)) = @ontology.define_entity(
    P4SqlPurePii::Witness,
    "p4sql_pure_pii",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="p4sql_pure_pii",
        subject_path=["id"],
      )
      let uri = m.registered_personal_string(
        "avatar_uri",
        subject_entity="p4sql_pure_pii",
        subject_path=["id"],
        is_blob_ref=true,
      )
      let sb = m.registered_secret_personal_string(
        "cert_uri",
        subject_entity="p4sql_pure_pii",
        subject_path=["id"],
        is_blob_ref=true,
      )
      (em, uri, sb)
    },
  )
  // 1. `record_changes = true` with ZERO Public non-derived columns (`vals_del == ""`)
  let spec_rec = auth.build_spec(record_changes=true)
  let op_rec = @sql_compiler.compile_set_delete_with_change_op(
    spec_rec, "t.\"id\" = 'u1'",
  )
  let sql_rec = match op_rec {
    @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
    _ => fail("expected SetDeleteWithChange")
  }
  assert_true(sql_rec.contains("_noop_chg"))
  assert_false(sql_rec.contains("INSERT INTO \"_Change_\""))
  assert_true(sql_rec.contains("scrub_chg_ids AS MATERIALIZED"))
  assert_true(sql_rec.contains("scrub_chg AS (UPDATE \"_Change_\""))
  assert_true(sql_rec.contains("'email'"))
  assert_true(sql_rec.contains("'avatar_uri'"))
  assert_false(sql_rec.contains("'cert_uri'"))
  // Trailing blob_ref projections cover both `Personal` and `SecretPersonal` `is_blob_ref` cols
  assert_true(sql_rec.contains(", u._old_1::text, u._old_2::text FROM del"))

  // 2. `record_changes = false`: MUST NOT emit `scrub_chg_ids` or `scrub_chg` (`L-03`)
  let spec_norec = auth.build_spec(record_changes=false)
  let op_norec = @sql_compiler.compile_set_delete_with_change_op(
    spec_norec, "t.\"id\" = 'u1'",
  )
  let sql_norec = match op_norec {
    @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
    _ => fail("expected SetDeleteWithChange")
  }
  assert_false(sql_norec.contains("scrub_chg_ids"))
  assert_false(sql_norec.contains("scrub_chg"))
  assert_true(sql_norec.contains(", u._old_1::text, u._old_2::text FROM del"))
}

///|
test "r3_b03_sql: Expr::LitInt Int64::min_value compiles as quoted bigint literal" {
  let min_i64 : Int64 = -9223372036854775808L
  let sql = @sql_compiler.compile_expr_sql(@ontology.Expr::LitInt(min_i64))
  assert_eq(sql, "'-9223372036854775808'::bigint")
}
