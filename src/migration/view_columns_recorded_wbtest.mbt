// What a manifest records of a column a view lists: whether a declaration names it as its own by
// the name of the view. That the column is owned under every name of its record is for who writes
// it to ask (`Schema::is_derived_field`); recorded, it would make another manifest of the same
// schema, and refuse every database that has the one before.

///|
fn vcr_schema() -> @core.Schema raise Error {
  let columns = [
    @core.Property::string("st", nullable=true),
    @core.Property::int("n", nullable=true),
  ]
  @core.Schema::compile([
    @core.SchemaModule::new(
      "vcr",
      entities=[
        @core.Entity::new("Doc", properties=columns),
        @core.Entity::new("Memo", properties=columns),
        @core.Entity::new(
          "OpenDoc",
          properties=columns,
          filtered=Some(
            @core.FilteredEntitySpec::new(
              base_entity="Doc",
              match_exp=@core.BoolExp::atom(
                "st",
                @core.MatchOp::eq(Json::string("open")),
              ),
            ),
          ),
        ),
        @core.Entity::new(
          "Paper",
          merged=Some(
            @core.MergedEntitySpec::new(
              input_entities=["Doc", "Memo"],
              common_properties=columns,
            ),
          ),
        ),
      ],
      external_processes=["Doc", "Memo"].map(name => {
        @core.ExternalProcessSpec::new(
          name="work_on_\{name}",
          host_entity=name,
          attempt_fence_property="n",
          outbox_topic="work",
        )
      }),
    ),
  ])
}

///|
test "view columns recorded: a manifest is the one it was" {
  let schema = vcr_schema()
  let manifest = build_migration_manifest(schema)
  let computed = []
  for e in manifest.entities {
    for p in e.properties {
      if p.computed {
        computed.push("\{e.name}.\{p.name}")
      }
    }
  }
  computed.sort()
  assert_eq(computed, ["Doc.n", "Memo.n"])
  // As it is made without the rule about names.
  assert_eq(
    manifest.model_hash,
    "e29ce1bc373cf728ebc2427664ea4f9dc268c6da0fa39c46222039ce595362b5",
  )
}
