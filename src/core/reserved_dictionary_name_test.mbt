// The keys that begin with `__axiom_` in the dictionary are those of the state
// computations keep. A dictionary declared under such a name could never be
// read or written, so the schema that declares it does not compile.

///|
fn rdn_outcome(compile : () -> @core.Schema raise @core.SchemaError) -> String {
  try {
    ignore(compile())
    "compiled"
  } catch {
    InvalidIdentifier(kind~, name~, ..) => "refused " + kind + " " + name
    _ => "another error"
  }
}

///|
test "reserved dictionary name: a schema that declares one does not compile" {
  for
    c in [
      ("__axiom_", "refused RealDictionary __axiom_"),
      ("__axiom_x", "refused RealDictionary __axiom_x"),
      ("__axiom_state__", "refused RealDictionary __axiom_state__"),
      ("__axiom", "compiled"),
      ("_axiom_x", "compiled"),
      ("x__axiom_", "compiled"),
      ("__AXIOM_x", "compiled"),
    ] {
    let (name, expected) = c
    let dictionary = fn() {
      @core.RealDictionary::new(name, @core.ScalarType::Int)
    }
    let by_compile = rdn_outcome(fn() raise @core.SchemaError {
      @core.Schema::compile([
        @core.SchemaModule::new("m", dictionaries=[dictionary()]),
      ])
    })
    let by_new = rdn_outcome(fn() raise @core.SchemaError {
      @core.Schema::new(dictionaries=[dictionary()])
    })
    let computed = rdn_outcome(fn() raise @core.SchemaError {
      @core.Schema::compile([
        @core.SchemaModule::new("m", dictionaries=[dictionary()], computation_bindings=[
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Global(name),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(name="calc"),
            ),
          ),
        ]),
      ])
    })
    assert_eq((name, by_compile), (name, expected))
    assert_eq((name, by_new), (name, expected))
    assert_eq((name, computed), (name, expected))
  }
}
