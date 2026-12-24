///|
test "MigrationManifest omits trigger_on_enter_match when false and deterministically encodes true" {
  let make_schema = fn(edge : Bool) -> @core.Schema raise @core.SchemaError {
    let entity = @core.Entity::new("JobRecord", properties=[
      @core.Property::string("status"),
      @core.Property::string("note", nullable=true),
    ])
    let ob = @core.OutboxSpec::new(
      name="ob_job_settled",
      topic="job.settled",
      source_record="JobRecord",
      mutation_types=[@core.MutationEventKind::Update],
      match_exp=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::eq(Json::string("settled")),
        ),
      ),
      trigger_on_enter_match=edge,
    )
    @core.Schema::compile([
      @core.SchemaModule::new("m_ob_manifest", entities=[entity], outboxes=[ob]),
    ])
  }

  let s_default = @core.Schema::compile([
    @core.SchemaModule::new(
      "m_ob_manifest",
      entities=[
        @core.Entity::new("JobRecord", properties=[
          @core.Property::string("status"),
          @core.Property::string("note", nullable=true),
        ]),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="ob_job_settled",
          topic="job.settled",
          source_record="JobRecord",
          mutation_types=[@core.MutationEventKind::Update],
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("settled")),
            ),
          ),
        ),
      ],
    ),
  ])
  let s_false = make_schema(false)
  let s_true = make_schema(true)

  let m_default = build_migration_manifest(s_default)
  let m_false = build_migration_manifest(s_false)
  let m_true = build_migration_manifest(s_true)

  let json_default = encode_outbox_spec(s_default.outboxes()[0]).stringify()
  let json_false = encode_outbox_spec(s_false.outboxes()[0]).stringify()
  let json_true = encode_outbox_spec(s_true.outboxes()[0]).stringify()

  // Default / false omits "trigger_on_enter_match" completely (zero hash drift for existing schemas)
  assert_false(json_default.contains("trigger_on_enter_match"))
  assert_false(json_false.contains("trigger_on_enter_match"))
  assert_eq(m_default.model_hash, m_false.model_hash)

  // Explicit true encodes "trigger_on_enter_match":true and changes model_hash deterministically
  assert_true(json_true.contains("\"trigger_on_enter_match\":true"))
  assert_true(m_false.model_hash != m_true.model_hash)

  let m_true2 = build_migration_manifest(make_schema(true))
  assert_eq(m_true.model_hash, m_true2.model_hash)
}
