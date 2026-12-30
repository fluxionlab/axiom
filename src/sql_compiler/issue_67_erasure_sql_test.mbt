///|
/// SQL compiler regression test for GitHub issue #67:
/// Self-referential `subject_path` on `subject_entity` (e.g. `User.referrer_id -> User.id`)
/// must be included in internal-table erasure SQL (`_Change_`, `_Outbox_`, `_ExternalReceipt_`,
/// `_CausalRoot_`, `_ExternalProcessAttempt_`) via `collect_all_child_match_preds`.

///|
priv enum ScI67User {
  Witness
}

///|
test "issue_67_self_ref_erasure_sql: internal table erasure SQL includes self-referential referrer_id path on subject_entity" {
  let (auth_u, _ent_u, _) = @ontology.define_entity(
    ScI67User::Witness,
    "sc_i67_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="sc_i67_user",
        subject_path=["id"],
      )
      let rf = m.fact_string("referrer_id", nullable=true)
      let rn = m.registered_personal_string(
        "referrer_note",
        subject_entity="sc_i67_user",
        subject_path=["referrer_id"],
        nullable=true,
      )
      (em, rf, rn)
    },
  )
  let u_spec = auth_u.build_spec(foreign_keys=[
    {
      name: "fk_sc_i67_referrer",
      child_fk_col: "referrer_id",
      target_entity: "sc_i67_user",
      parent_ref_col: "id",
    },
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_i67", entities=[u_spec]),
  ])
  let ep = plan.erasure_plan("sc_i67_user").unwrap()

  let chg_sql = match @sql_compiler.compile_subject_erase_change_table_op(ep) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(
    chg_sql.contains("e.\"referrer_id\" = $1::text"),
    msg="issue #67: _Change_ erasure SQL must include self-referential referrer_id predicate, got: \{chg_sql}",
  )

  let ob_sql = match @sql_compiler.compile_subject_erase_outbox_table_op(ep) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(
    ob_sql.contains("e.\"referrer_id\" = $1::text"),
    msg="issue #67: _Outbox_ erasure SQL must include self-referential referrer_id predicate, got: \{ob_sql}",
  )

  let rcpt_sql = match
    @sql_compiler.compile_subject_erase_receipt_table_op(ep) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(
    rcpt_sql.contains("e.\"referrer_id\" = $1::text"),
    msg="issue #67: _ExternalReceipt_ erasure SQL must include self-referential referrer_id predicate, got: \{rcpt_sql}",
  )

  let cr_sql = match
    @sql_compiler.compile_subject_erase_causal_root_table_op(
      ep,
      has_external_processes=true,
    ) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(
    cr_sql.contains("e.\"referrer_id\" = $1::text"),
    msg="issue #67: _CausalRoot_ erasure SQL must include self-referential referrer_id predicate, got: \{cr_sql}",
  )

  let ep_att_sql = match
    @sql_compiler.compile_subject_erase_ep_attempt_table_op(ep) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(
    ep_att_sql.contains("e.\"referrer_id\" = $1::text"),
    msg="issue #67: _ExternalProcessAttempt_ erasure SQL must include self-referential referrer_id predicate, got: \{ep_att_sql}",
  )
}
