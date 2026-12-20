// `Entity.retention` on an entity whose rows a `ComputationBinding` derives.
//
// - State-derived view (binding spec is not event-based, e.g. `KeyedProjection`
//   or a data-track `Transform`): its rows are recomputed from source state, so
//   pruning them cannot be honoured. `Schema::compile` rejects the declaration
//   with `SchemaError::InvalidRetention`, naming the deriving binding.
// - Event-folded entity (binding spec is event-based): its rows are
//   authoritative state; the declaration compiles and is enforced at runtime.
//
// Also pins the single-owner rule that keeps the two kinds disjoint: one entity
// cannot be owned by both an event-folded binding and a state-derived owner.

///|
fn dvr_capture(
  f : () -> @core.Schema raise @core.SchemaError,
) -> @core.SchemaError? {
  try {
    let _ = f()
    None
  } catch {
    err => Some(err)
  }
}

///|
fn dvr_ttl() -> @core.EntityRetention {
  @core.EntityRetention::Ttl(
    partition_by=[],
    ttl=@core.RetentionTtl::new(
      timestamp_property="created_at",
      max_age_ms=1_000L,
    ),
  )
}

///|
fn dvr_props() -> Array[@core.Property] {
  [@core.Property::string("msg"), @core.Property::int("created_at")]
}

///|
fn dvr_source() -> @core.Entity {
  @core.Entity::new("Source", properties=dvr_props())
}

///|
fn dvr_keyed_projection() -> @core.ComputationSpec {
  @core.ComputationSpec::KeyedProjection(
    @core.KeyedProjectionSpec::single_source(
      record_name="Source",
      key_properties=["msg"],
      callback_name="dvr_project",
    ),
  )
}

///|
fn dvr_data_track_transform() -> @core.ComputationSpec {
  @core.ComputationSpec::Transform(
    @core.TransformSpec::new(
      track=@core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
        "msg", "created_at",
      ]),
      callback_name="dvr_data_transform",
    ),
  )
}

///|
fn dvr_event_track_transform() -> @core.ComputationSpec {
  @core.ComputationSpec::Transform(
    @core.TransformSpec::new(
      track=@core.TransformTrack::EventTrack(event_deps=[
        @core.EventDepSpec::new(
          "on_source",
          "Source",
          mutation_type=@core.MutationEventKind::Create,
        ),
      ]),
      callback_name="dvr_event_transform",
    ),
  )
}

///|
fn dvr_compile_bound(
  retention : @core.EntityRetention?,
  spec : @core.ComputationSpec,
  binding_id : String,
) -> @core.Schema raise @core.SchemaError {
  let view = @core.Entity::new("View", properties=dvr_props(), retention~)
  @core.Schema::compile([
    @core.SchemaModule::new("dvr_vocab", entities=[dvr_source(), view]),
    @core.SchemaModule::new("dvr_rules", computation_bindings=[
      @core.ComputationBinding::new(
        id=Some(binding_id),
        target=@core.BindingTarget::Entity("View"),
        spec~,
      ),
    ]),
  ])
}

///|
/// Asserts `err` is `InvalidRetention` on `View` whose detail names `binding_id`.
fn dvr_assert_rejected_naming(
  err : @core.SchemaError?,
  binding_id : String,
) -> Unit raise {
  match err {
    Some(@core.SchemaError::InvalidRetention(entity~, detail~)) => {
      assert_eq(entity, "View")
      assert_true(detail.contains(binding_id))
    }
    Some(_) =>
      fail("expected InvalidRetention on View, got another SchemaError")
    None => fail("expected InvalidRetention on View, but the schema compiled")
  }
}

///|
test "derived view retention: Ttl on a KeyedProjection-derived entity is rejected naming the binding" {
  let err = dvr_capture(() => {
    dvr_compile_bound(Some(dvr_ttl()), dvr_keyed_projection(), "dvr_view_kp")
  })
  dvr_assert_rejected_naming(err, "dvr_view_kp")
}

///|
test "derived view retention: Cap on a data-track Transform entity is rejected naming the binding" {
  let cap = @core.EntityRetention::Cap(
    partition_by=[],
    retain_latest=1,
    order_by=["created_at"],
    ttl=None,
  )
  let err = dvr_capture(() => {
    dvr_compile_bound(Some(cap), dvr_data_track_transform(), "dvr_view_dt")
  })
  dvr_assert_rejected_naming(err, "dvr_view_dt")
}

///|
test "derived view retention: Forever on a state-derived entity is rejected like on filtered and merged entities" {
  let err = dvr_capture(() => {
    dvr_compile_bound(
      Some(@core.EntityRetention::Forever),
      dvr_keyed_projection(),
      "dvr_view_forever",
    )
  })
  dvr_assert_rejected_naming(err, "dvr_view_forever")
}

///|
test "derived view retention: inline state-derived computation with retention is rejected naming the desugared binding" {
  let view = @core.Entity::new(
    "View",
    properties=dvr_props(),
    retention=Some(dvr_ttl()),
    computation=Some(dvr_keyed_projection()),
  )
  let err = dvr_capture(() => @core.Schema::new(entities=[dvr_source(), view]))
  dvr_assert_rejected_naming(err, "entity:View")
}

///|
test "derived view retention: event-folded entity keeps its retention declaration" {
  let schema = dvr_compile_bound(
    Some(dvr_ttl()),
    dvr_event_track_transform(),
    "dvr_view_et",
  )
  assert_true(schema.is_derived_entity("View"))
  assert_true(schema.find_entity("View").unwrap().retention is Some(_))
}

///|
test "derived view retention: state-derived entity without retention still compiles" {
  let schema = dvr_compile_bound(None, dvr_keyed_projection(), "dvr_view_none")
  assert_true(schema.is_derived_entity("View"))
}

///|
test "derived owner uniqueness: an entity cannot be both event-folded and state-derived" {
  let view = @core.Entity::new("View", properties=dvr_props())
  // Two external bindings on the same entity target.
  let err1 = dvr_capture(() => {
    @core.Schema::compile([
      @core.SchemaModule::new("dvr_vocab", entities=[dvr_source(), view]),
      @core.SchemaModule::new("dvr_rules", computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("dvr_folded"),
          target=@core.BindingTarget::Entity("View"),
          spec=dvr_event_track_transform(),
        ),
        @core.ComputationBinding::new(
          id=Some("dvr_projected"),
          target=@core.BindingTarget::Entity("View"),
          spec=dvr_keyed_projection(),
        ),
      ]),
    ])
  })
  assert_true(
    err1
    is Some(@core.SchemaError::DuplicateDerivedOwner(target="entity:View", ..)),
  )
  // Inline event-folded computation plus an external state-derived binding.
  let inline_folded = @core.Entity::new(
    "View",
    properties=dvr_props(),
    computation=Some(dvr_event_track_transform()),
  )
  let err2 = dvr_capture(() => {
    @core.Schema::compile([
      @core.SchemaModule::new("dvr_vocab", entities=[
        dvr_source(),
        inline_folded,
      ]),
      @core.SchemaModule::new("dvr_rules", computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("dvr_projected"),
          target=@core.BindingTarget::Entity("View"),
          spec=dvr_keyed_projection(),
        ),
      ]),
    ])
  })
  assert_true(
    err2
    is Some(@core.SchemaError::DuplicateDerivedOwner(target="entity:View", ..)),
  )
  // Filtered view plus an event-folded binding.
  let filtered = @core.Entity::filtered(
    "View",
    base_entity="Source",
    match_exp=@core.BoolExp::atom("msg", @core.MatchOp::Eq(Json::string("x"))),
  )
  let err3 = dvr_capture(() => {
    @core.Schema::compile([
      @core.SchemaModule::new("dvr_vocab", entities=[dvr_source(), filtered]),
      @core.SchemaModule::new("dvr_rules", computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("dvr_folded"),
          target=@core.BindingTarget::Entity("View"),
          spec=dvr_event_track_transform(),
        ),
      ]),
    ])
  })
  assert_true(
    err3
    is Some(@core.SchemaError::DuplicateDerivedOwner(target="entity:View", ..)),
  )
}
