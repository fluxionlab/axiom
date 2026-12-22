// `Schema::accepts_manual_value`: the derived columns the writer of a row may
// give a value for are the columns of a scoped sequence that allows it:
// the one declaration that owns the column decides it.

///|
fn amv_sequence(
  allow_manual_value : Bool,
  name~ : String = "seq",
) -> @core.ComputationSpec {
  @core.ComputationSpec::ScopedSequence(
    @core.ScopedSequenceSpec::new(
      name~,
      scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="code",
          scalar_type=@core.ScalarType::String,
          path="code",
        ),
      ],
      allow_manual_value~,
    ),
  )
}

///|
fn amv_custom() -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(@core.CustomComputationSpec::new(name="calc"))
}

///|
/// `In1(code, n)` and `In2(code, n)` merged into `Both`; `Doc(code, n, m)`
/// whose `m` declares its computation on the property.
fn amv_schema(
  bindings : Array[(String, @core.ComputationSpec)],
) -> @core.Schema raise @core.SchemaError {
  let properties = fn() {
    [@core.Property::string("code"), @core.Property::int("n", nullable=true)]
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "accepts_manual_value",
      entities=[
        @core.Entity::new("In1", properties=properties()),
        @core.Entity::new("In2", properties=properties()),
        @core.Entity::merged(
          "Both",
          input_entities=["In1", "In2"],
          common_properties=properties(),
        ),
        @core.Entity::new(
          "Doc",
          properties=[
            ..properties(),
            @core.Property::int(
              "m",
              nullable=true,
              computation=Some(amv_sequence(true, name="seq_m")),
            ),
          ],
        ),
      ],
      computation_bindings=bindings.mapi((i, b) => {
        @core.ComputationBinding::new(
          id=Some("b" + i.to_string()),
          target=@core.BindingTarget::Property(record=b.0, property="n"),
          spec=b.1,
        )
      }),
    ),
  ])
}

///|
test "accepts manual value: a sequence that allows it, a sequence that does not, another computation, no computation" {
  let schema = amv_schema([
    ("Doc", amv_sequence(true)),
    ("In1", amv_sequence(false, name="seq_in1")),
    ("In2", amv_custom()),
  ])
  let answers = [
    ("Doc", "n"),
    ("Doc", "m"),
    ("In1", "n"),
    ("In2", "n"),
    ("Doc", "code"),
    ("Doc", "missing"),
    ("Missing", "n"),
  ].map(c => {
    (
      c.0 + "." + c.1,
      schema.is_derived_field(c.0, c.1),
      schema.accepts_manual_value(c.0, c.1),
    )
  })
  assert_eq(answers, [
    ("Doc.n", true, true),
    ("Doc.m", true, true),
    ("In1.n", true, false),
    ("In2.n", true, false),
    ("Doc.code", false, false),
    ("Doc.missing", false, false),
    ("Missing.n", false, false),
  ])
}

///|
test "accepts manual value: a column of a merged entity follows its declaration, which is the only one" {
  let manual = amv_schema([("Both", amv_sequence(true))])
  for record in ["Both", "In1", "In2"] {
    assert_true(manual.is_derived_field(record, "n"))
    assert_true(manual.accepts_manual_value(record, "n"))
  }
  // A second owner of `In1.n` is refused, in either order of declaration.
  for
    bindings in [
      [("Both", amv_sequence(true)), ("In1", amv_custom())],
      [("In1", amv_custom()), ("Both", amv_sequence(true))],
    ] {
    let refused = try {
      ignore(amv_schema(bindings))
      "accepted"
    } catch {
      DuplicateDerivedOwner(target~, ..) => target
      err => raise err
    }
    assert_eq(refused, "property:In1.n")
  }
}
