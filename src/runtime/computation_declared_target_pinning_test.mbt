// The target the kernel keeps for a computation is the one the schema
// declares, as it is declared: a handle may name the same set of columns in
// another order or name one twice, and that list is not what the kernel uses.
// A handle that reports other columns is refused, that of a state machine too.
//
// Helpers of `computation_target_key_test.mbt`.

///|
/// The columns of the only computation handle `registry` resolves for `schema`.
fn cdt_columns(
  registry : @runtime.ComputationRegistry,
  schema : @core.Schema,
) -> Array[String] raise Error {
  let handles = registry.resolve_schema_handles(schema)
  assert_eq(handles.length(), 1)
  match handles[0].target() {
    @runtime.ComputationTarget::Properties(record="Acct", properties~) =>
      [..properties]
    other => fail("unexpected target " + other.source_key())
  }
}

///|
test "computation declared target: a factory-built handle is kept with the declared columns" {
  let schema = ctk_schema(["name", "note"], asynchronous=false)
  for reported in [["note", "name"], ["name", "note", "name"]] {
    let registry = @runtime.ComputationRegistry::new()
    registry.register_custom_factory("probe", fn(id, _target, _spec) {
      ctk_handle(id, reported)
    })
    assert_eq(cdt_columns(registry, schema), ["name", "note"])
  }
}

///|
test "computation declared target: a handle offered as declared is kept with the declared columns" {
  let schema = ctk_schema(["name", "note"], asynchronous=true)
  for reported in [["note", "name"], ["name", "note", "name"]] {
    let registry = @runtime.ComputationRegistry::new()
    registry.register_declared_handle(ctk_handle("offered", reported))
    assert_eq(cdt_columns(registry, schema), ["name", "note"])
  }
}

///|
/// The columns kept for a state machine on `Acct.note` and `Acct.name` whose handle reports `columns` of `record`, or `refused`.
fn cdt_state_machine(
  record : String,
  columns : Array[String],
) -> Array[String] raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "computation_declared_target",
      entities=["Acct", "Other"].map(name => {
        @core.Entity::new(
          name,
          properties=["name", "note", "free"].map(property => {
            @core.Property::string(property, nullable=true)
          }),
        )
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared"),
          target=@core.BindingTarget::Properties(record="Acct", properties=[
            "note", "name",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="note",
              owned_properties=["name"],
              states=[@core.StateNodeSpec::new("open")],
              initial_state="open",
              transfers=[],
            ),
          ),
        ),
      ],
    ),
  ])
  let registry = @runtime.ComputationRegistry::new()
  registry.register_factory("RecordStateMachine", fn(id, _target, _spec) {
    let handle = ctk_handle(id, columns)
    let reported = @runtime.ComputationTarget::Properties(
      record~,
      properties=ReadOnlyArray::from_array(columns),
    )
    { ..handle, reported, }
  })
  cdt_columns(registry, schema) catch {
    @runtime.RuntimeError::Unsupported(_) => ["refused"]
    err => raise err
  }
}

///|
test "computation declared target: a state machine is kept with the declared columns" {
  assert_eq(cdt_state_machine("Acct", ["note", "name", "note"]), [
    "note", "name",
  ])
}

///|
test "computation declared target: a state machine that reports other columns, or another record, is refused" {
  assert_eq(cdt_state_machine("Acct", ["note"]), ["refused"])
  assert_eq(cdt_state_machine("Acct", ["note", "free"]), ["refused"])
  assert_eq(cdt_state_machine("Other", ["note", "name"]), ["refused"])
}
