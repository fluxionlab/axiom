// The name of a scoped sequence is the identity of its counters, so one
// declaration owns it: a schema that declares the name twice does not compile,
// however alike or different the two declarations are.

///|
fn sno_spec(
  name : String,
  scope~ : String = "tenant",
  step~ : Int64 = 1L,
) -> @core.ComputationSpec {
  @core.ComputationSpec::ScopedSequence(
    @core.ScopedSequenceSpec::new(name~, step~, scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="k",
        scalar_type=@core.ScalarType::String,
        path=scope,
      ),
    ]),
  )
}

///|
fn sno_entity(name : String, inline? : @core.ComputationSpec) -> @core.Entity {
  @core.Entity::new(name, properties=[
    @core.Property::string("tenant"),
    @core.Property::string("region"),
    @core.Property::int("no", nullable=true, computation=inline),
  ])
}

///|
fn sno_module(
  name : String,
  record : String,
  spec : @core.ComputationSpec,
) -> @core.SchemaModule {
  @core.SchemaModule::new(name, entities=[sno_entity(record)], computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("seq_" + record),
      target=@core.BindingTarget::Property(record~, property="no"),
      spec~,
    ),
  ])
}

///|
fn sno_outcome(build : () -> @core.Schema raise @core.SchemaError) -> String {
  try {
    let _ = build()
    "accepted"
  } catch {
    @core.SchemaError::DuplicateName(kind~, name~) =>
      "duplicate " + kind + " " + name
    _ => "another error"
  }
}

///|
test "a sequence name declared by two bindings does not compile" {
  for
    second in [
      sno_spec("shared"),
      sno_spec("shared", step=10L),
      sno_spec("shared", scope="region"),
    ] {
    assert_eq(
      sno_outcome(() => {
        @core.Schema::compile([
          sno_module("a", "InvA", sno_spec("shared")),
          sno_module("b", "InvB", second),
        ])
      }),
      "duplicate ScopedSequence shared",
    )
  }
}

///|
test "a sequence name declared on a property and by a binding, or on two properties, does not compile" {
  assert_eq(
    sno_outcome(() => {
      @core.Schema::compile([
        @core.SchemaModule::new("a", entities=[
          sno_entity("InvA", inline=sno_spec("shared")),
        ]),
        sno_module("b", "InvB", sno_spec("shared")),
      ])
    }),
    "duplicate ScopedSequence shared",
  )
  assert_eq(
    sno_outcome(() => {
      @core.Schema::new(entities=[
        sno_entity("InvA", inline=sno_spec("shared")),
        sno_entity("InvB", inline=sno_spec("shared", step=2L)),
      ])
    }),
    "duplicate ScopedSequence shared",
  )
}

///|
test "sequences with names of their own compile, and so does one shared through a merged entity" {
  assert_eq(
    sno_outcome(() => {
      @core.Schema::compile([
        sno_module("a", "InvA", sno_spec("shared")),
        sno_module("b", "InvB", sno_spec("Shared")),
      ])
    }),
    "accepted",
  )
  assert_eq(
    sno_outcome(() => {
      @core.Schema::compile([
        @core.SchemaModule::new(
          "m",
          entities=[
            sno_entity("InvA"),
            sno_entity("InvB"),
            @core.Entity::merged("Inv", input_entities=["InvA", "InvB"], common_properties=[
              @core.Property::string("tenant"),
              @core.Property::string("region"),
              @core.Property::int("no", nullable=true),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("seq"),
              target=@core.BindingTarget::Property(record="Inv", property="no"),
              spec=sno_spec("shared"),
            ),
          ],
        ),
      ])
    }),
    "accepted",
  )
}
