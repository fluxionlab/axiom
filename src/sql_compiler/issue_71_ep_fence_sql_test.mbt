///|
/// Regression tests for issue #71 (`sql_compiler` layer; native / js / wasm-gc):
/// `compile_external_process_bump_fence_batch_op` MUST advance `"_ep_fence_<process>"`
/// monotonically above both the current host row fence AND any historical `attempt_fence`
/// recorded in `"_ExternalProcessAttempt_"` for `(process_name, host_entity, host_id)`
/// using the 3-column leading prefix of `idx__ExternalProcessAttempt__host_fence`
/// (`0 Seq Scan`, constant 1 bound param `$1::text[]`).

///|
priv enum Issue71SqlHost {
  Witness
}

///|
test "issue_71_sql: compile_external_process_bump_fence_batch_op advances fence above historical _ExternalProcessAttempt_ max via host_fence index" {
  let (auth_h, _ent_h, (h_st, h_payload)) = @ontology.define_entity(
    Issue71SqlHost::Witness,
    "i71_sql_host",
    fn(m) {
      let st = m.state_col("state", states=["queued", "done", "cancelled"], initial_states=[
        "queued",
      ])
      let payload = m.fact_string("payload")
      (st, payload)
    },
  )
  let _ = h_st
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_i71_sql", entities=[auth_h.build_spec()], external_processes=[
      @ontology.ExternalProcessDecl::new(
        name="ep71_primary",
        host_entity="i71_sql_host",
        trigger_on_born=true,
        trigger_state=Some("queued"),
        input_cols=[@ontology.project_field(h_payload)],
        idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
        active_states=["queued"],
        late_success_host_states=["cancelled"],
        compensation_kind=Some("refund"),
        compensation_process_name=Some("ep71_comp"),
      ),
      @ontology.ExternalProcessDecl::new(
        name="ep71_comp",
        host_entity="i71_sql_host",
        input_cols=[@ontology.project_field(h_payload)],
        idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
      ),
    ]),
  ])

  let eps = plan.external_processes()
  assert_eq(eps.length(), 2)

  // Primary process bump SQL
  let primary_sql = match
    @sql_compiler.compile_external_process_bump_fence_batch_op(eps[0]) {
    @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(
      entity~,
      process~,
      sql~,
    ) => {
      assert_eq(entity, "i71_sql_host")
      assert_eq(process, "ep71_primary")
      sql
    }
    _ => fail("expected ExternalProcessBumpFenceBatch for ep71_primary")
  }
  assert_true(primary_sql.contains("UPDATE \"i71_sql_host\" AS h"))
  assert_true(
    primary_sql.contains(
      "SET \"_ep_fence_ep71_primary\" = GREATEST(h.\"_ep_fence_ep71_primary\", COALESCE(",
    ),
  )
  assert_true(primary_sql.contains("FROM \"_ExternalProcessAttempt_\" AS a"))
  assert_true(primary_sql.contains("a.\"process_name\" = 'ep71_primary'"))
  assert_true(primary_sql.contains("a.\"host_entity\" = 'i71_sql_host'"))
  assert_true(primary_sql.contains("a.\"host_id\" = h.\"id\""))
  assert_true(primary_sql.contains("WHERE h.\"id\" = ANY($1::text[])"))
  assert_true(
    primary_sql.contains("RETURNING h.\"id\", h.\"_ep_fence_ep71_primary\""),
  )
  assert_false(primary_sql.contains("$2"))

  // Compensation process bump SQL also guards against historical fences
  let comp_sql = match
    @sql_compiler.compile_external_process_bump_fence_batch_op(eps[1]) {
    @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(
      entity~,
      process~,
      sql~,
    ) => {
      assert_eq(entity, "i71_sql_host")
      assert_eq(process, "ep71_comp")
      sql
    }
    _ => fail("expected ExternalProcessBumpFenceBatch for ep71_comp")
  }
  assert_true(
    comp_sql.contains(
      "SET \"_ep_fence_ep71_comp\" = GREATEST(h.\"_ep_fence_ep71_comp\", COALESCE(",
    ),
  )
  assert_true(comp_sql.contains("a.\"process_name\" = 'ep71_comp'"))
  assert_true(comp_sql.contains("a.\"host_entity\" = 'i71_sql_host'"))
  assert_true(comp_sql.contains("a.\"host_id\" = h.\"id\""))
}

///|
test "issue_71_sql: compile_external_process_bump_fence_batch_op escapes embedded quotes in entity and process literals" {
  let ep = @ontology.ExternalProcessDecl::new(
    name="ep'quote",
    host_entity="ent'quote",
    trigger_on_born=true,
  )
  let sql = match
    @sql_compiler.compile_external_process_bump_fence_batch_op(ep) {
    @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(sql~, ..) => sql
    _ => fail("expected ExternalProcessBumpFenceBatch")
  }
  assert_true(sql.contains("a.\"process_name\" = 'ep''quote'"))
  assert_true(sql.contains("a.\"host_entity\" = 'ent''quote'"))
}
