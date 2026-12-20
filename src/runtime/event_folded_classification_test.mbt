// Single authoritative classification of whole-record derived targets:
// `Schema::is_event_folded_entity` / `Schema::is_event_folded_relation` versus
// the unchanged `Schema::is_derived_entity` / `Schema::is_derived_relation`.

///|
fn efc_event_track(record : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Transform(
    @core.TransformSpec::new(
      track=@core.TransformTrack::EventTrack(event_deps=[
        @core.EventDepSpec::new(
          "on_" + record,
          record,
          mutation_type=@core.MutationEventKind::Create,
        ),
      ]),
      callback_name="efc_event_cb",
    ),
  )
}

///|
fn efc_event_custom(record : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name="efc_custom_cb", event_deps=[
      @core.EventDepSpec::new(
        "on_" + record,
        record,
        mutation_type=@core.MutationEventKind::Create,
      ),
    ]),
  )
}

///|
fn efc_data_custom(record : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name="efc_data_custom_cb", data_deps=[
      @core.DataDepSpec::new(
        "src",
        @core.DataDepKind::RecordDep(
          record_name=record,
          attribute_query=["msg"],
          match_exp=None,
        ),
      ),
    ]),
  )
}

///|
test "event-folded classification: entities and relations are classified by binding spec" {
  let props = [@core.Property::string("msg")]
  let source = @core.Entity::new("Source", properties=props)
  let fact = @core.Entity::new("Fact", properties=props)
  let folded_external = @core.Entity::new("FoldedExternal", properties=props)
  let folded_inline = @core.Entity::new(
    "FoldedInline",
    properties=props,
    computation=Some(efc_event_track("Source")),
  )
  let folded_custom = @core.Entity::new("FoldedCustom", properties=props)
  let projected = @core.Entity::new("Projected", properties=props)
  let filtered = @core.Entity::filtered(
    "Filtered",
    base_entity="Source",
    match_exp=@core.BoolExp::atom("msg", @core.MatchOp::Eq(Json::string("x"))),
  )
  let fact_rel = @core.Relation::new(
    name=Some("FactLink"),
    source="Source",
    source_property="fact_links",
    target="Fact",
    target_property="fact_sources",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let folded_rel = @core.Relation::new(
    name=Some("FoldedLink"),
    source="Source",
    source_property="folded_links",
    target="Fact",
    target_property="folded_sources",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let derived_rel = @core.Relation::new(
    name=Some("DerivedLink"),
    source="Source",
    source_property="derived_links",
    target="Fact",
    target_property="derived_sources",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "efc_vocab",
      entities=[
        source, fact, folded_external, folded_inline, folded_custom, projected, filtered,
      ],
      relations=[fact_rel, folded_rel, derived_rel],
    ),
    @core.SchemaModule::new("efc_rules", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("FoldedExternal"),
        spec=efc_event_track("Source"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("FoldedCustom"),
        spec=efc_event_custom("Source"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("Projected"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="Source",
            key_properties=["msg"],
            callback_name="efc_project",
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Relation("FoldedLink"),
        spec=efc_event_custom("Source"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Relation("DerivedLink"),
        spec=efc_data_custom("Source"),
      ),
    ]),
  ])
  // Event-folded entities: external, inline-desugared, event-based Custom.
  for name in ["FoldedExternal", "FoldedInline", "FoldedCustom"] {
    assert_true(schema.is_derived_entity(name))
    assert_true(schema.is_event_folded_entity(name))
  }
  // State-derived views stay derived and are not event-folded.
  for name in ["Projected", "Filtered"] {
    assert_true(schema.is_derived_entity(name))
    assert_false(schema.is_event_folded_entity(name))
  }
  // Fact entities are neither.
  for name in ["Source", "Fact"] {
    assert_false(schema.is_derived_entity(name))
    assert_false(schema.is_event_folded_entity(name))
  }
  assert_false(schema.is_event_folded_entity("NoSuchEntity"))
  // Relations.
  assert_true(schema.is_derived_relation("FoldedLink"))
  assert_true(schema.is_event_folded_relation("FoldedLink"))
  assert_true(schema.is_derived_relation("DerivedLink"))
  assert_false(schema.is_event_folded_relation("DerivedLink"))
  assert_false(schema.is_derived_relation("FactLink"))
  assert_false(schema.is_event_folded_relation("FactLink"))
  assert_false(schema.is_event_folded_relation("NoSuchRelation"))
  // `is_derived_*` membership is unchanged by the classification.
  let derived = schema.derived_entities()
  assert_eq(derived.length(), 5)
  for
    name in [
      "FoldedExternal", "FoldedInline", "FoldedCustom", "Projected", "Filtered",
    ] {
    assert_true(derived.contains(name))
  }
}
