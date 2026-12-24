///|
fn mbi_schema(
  bindings : Array[@core.ComputationBinding],
  data~ : @core.Data? = None,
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
          data~,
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
test "the plan names the computations that need Serializable, and which of them an interaction reaches" {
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
    [@core.CompiledSchemaPlan::empty(), none, plain, flagged, data_track].map(p => {
      p.serializable_computation_ids.iter().collect()
    }),
    [[], [], [], ["mbi_src_count"], ["mbi_src_copy"]],
  )
  // The per-interaction isolation of an interaction whose writes Pass 6 cannot see
  // is not changed by what the rest of the schema needs.
  assert_eq(
    flagged.find_interaction_plan("WriteSrc").map(fn(p) { p.isolation }),
    Some(@core.ExecutionIsolation::ReadCommitted),
  )
  assert_true(
    flagged.explain().contains("serializable_computations: [mbi_src_count]"),
  )
  assert_true(plain.explain().contains("serializable_computations: []"))
  assert_true(
    flagged.explain().contains("isolation=ReadCommitted raised_by=[]"),
  )
  let seen = mbi_schema([mbi_count(true)], data=Some(@core.Data::new("Src"))).plan()
  assert_true(
    seen.explain().contains("isolation=Serializable raised_by=[mbi_src_count]"),
  )
}
