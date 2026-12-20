///|
fn mbi_schema(
  bindings : Array[@core.ComputationBinding],
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mbi_mod",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("name")]),
        @core.Entity::new("SrcCopy", properties=[@core.Property::string("name")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("src_count", @core.ScalarType::Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="WriteSrc",
          action=@core.Action::new("writeSrc", kind=@core.ActionKind::Create),
        ),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
fn mbi_count(requires_serializable : Bool) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("mbi_src_count"),
    target=@core.BindingTarget::Global("src_count"),
    spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="Src")),
    requires_serializable~,
  )
}

///|
test "CompiledSchemaPlan max_binding_isolation is the strictest isolation any binding requires" {
  let none = mbi_schema([]).plan()
  let plain = mbi_schema([mbi_count(false)]).plan()
  let flagged = mbi_schema([mbi_count(true)]).plan()
  let data_track = mbi_schema([
    mbi_count(false),
    @core.ComputationBinding::new(
      id=Some("mbi_src_copy"),
      target=@core.BindingTarget::Entity("SrcCopy"),
      spec=@core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
            "name",
          ]),
          callback_name="mbi_copy_src",
        ),
      ),
    ),
  ]).plan()
  assert_eq(
    [
      @core.CompiledSchemaPlan::empty().max_binding_isolation,
      none.max_binding_isolation,
      plain.max_binding_isolation,
      flagged.max_binding_isolation,
      data_track.max_binding_isolation,
    ],
    [
      @core.ExecutionIsolation::ReadCommitted,
      @core.ExecutionIsolation::ReadCommitted,
      @core.ExecutionIsolation::ReadCommitted,
      @core.ExecutionIsolation::Serializable,
      @core.ExecutionIsolation::Serializable,
    ],
  )
  // The per-interaction isolation of an interaction whose writes Pass 6 cannot see
  // is not changed by the schema-level value.
  assert_eq(
    flagged.find_interaction_plan("WriteSrc").map(fn(p) { p.isolation }),
    Some(@core.ExecutionIsolation::ReadCommitted),
  )
  assert_true(flagged.explain().contains("max_binding_isolation: Serializable"))
  assert_true(plain.explain().contains("max_binding_isolation: ReadCommitted"))
}
