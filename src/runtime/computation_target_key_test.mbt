// A handle reports its target, and the kernel accepts it only when it is the
// target the schema declares: the same record and the same set of columns.
// The names in a reported target are the application's strings. One column
// named "name,note" is not the two columns `name` and `note`, although both
// lists joined with commas read the same. Three places compare a reported
// target with the declared ones: a factory's handle against its binding, a
// handle offered through `register_declared_computation` against the
// asynchronous bindings, and a directly registered handle against the bindings
// it takes the place of.

///|
/// `Acct` (name, note, a, b, c) with the Custom computation `probe` declared on
/// `Properties(Acct, declared)`; asynchronous when `asynchronous` is true.
fn ctk_schema(
  declared : Array[String],
  asynchronous~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "computation_target_key",
      entities=[
        @core.Entity::new(
          "Acct",
          properties=["name", "note", "a", "b", "c"].map(name => {
            @core.Property::string(name, nullable=true)
          }),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared"),
          target=@core.BindingTarget::Properties(
            record="Acct",
            properties=ReadOnlyArray::from_array(declared),
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="probe",
              async_config=if asynchronous {
                Some(@core.AsyncConfig::new())
              } else {
                None
              },
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// A handle `id` that reports `Properties(Acct, reported)`.
fn ctk_handle(id : String, reported : Array[String]) -> OwnerProbeHandle {
  {
    handle_id: id,
    reported: @runtime.ComputationTarget::Properties(
      record="Acct",
      properties=ReadOnlyArray::from_array(reported),
    ),
    other: None,
    calls: Ref(0),
    write_entity: "Acct",
  }
}

///|
/// The outcome of `setup`, by the text of the refusal.
async fn ctk_setup(ctrl : @runtime.Controller) -> String {
  try {
    ctrl.setup()
    "accepted"
  } catch {
    @runtime.RuntimeError::Unsupported(text) =>
      if text.contains("but the schema declares 'properties:Acct.") {
        "refused: not the declared target"
      } else if text.contains(
          "but the schema declares no asynchronous computation binding on it",
        ) {
        "refused: no asynchronous binding on it"
      } else {
        "refused otherwise: " + text
      }
    _ => "another error"
  }
}

///|
/// (declared, reported, whether they are the same set of columns).
let ctk_cases : Array[(Array[String], Array[String], Bool)] = [
  (["name", "note"], ["name,note"], false),
  (["a", "b", "c"], ["a,b", "c"], false),
  (["a", "b", "c"], ["a", "b,c"], false),
  (["name", "note"], ["note", "name"], true),
  (["name", "note"], ["name", "note", "name"], true),
]

///|
async test "computation target key: a factory's handle that reports the declared columns joined into one is refused at setup" {
  for case in ctk_cases {
    let (declared, reported, same) = case
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @runtime.Controller::new(
      ctk_schema(declared, asynchronous=false),
      driver,
      @kernel.Cap::mint(),
    )
    ctrl.register_custom_computation_factory("probe", fn(id, _target, _spec) {
      ctk_handle(id, reported)
    })
    let outcome = ctk_setup(ctrl)
    driver.close()
    assert_eq(
      (reported, outcome),
      (
        reported,
        if same {
          "accepted"
        } else {
          "refused: not the declared target"
        },
      ),
    )
  }
}

///|
async test "computation target key: a handle offered as declared that reports the declared columns joined into one is refused at setup" {
  for case in ctk_cases {
    let (declared, reported, same) = case
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @runtime.Controller::new(
      ctk_schema(declared, asynchronous=true),
      driver,
      @kernel.Cap::mint(),
    )
    ctrl.register_declared_computation(ctk_handle("offered", reported))
    let outcome = ctk_setup(ctrl)
    driver.close()
    assert_eq(
      (reported, outcome),
      (
        reported,
        if same {
          "accepted"
        } else {
          "refused: no asynchronous binding on it"
        },
      ),
    )
  }
}

///|
/// A directly registered handle takes the place of the declared computation on
/// its own target only, and goes by its id there.
test "computation target key: a directly registered handle does not displace the declared computation on other columns" {
  for case in ctk_cases {
    let (declared, reported, same) = case
    let registry = @runtime.ComputationRegistry::new()
    let factory_calls = Ref(0)
    registry.register_custom_factory("probe", fn(id, _target, _spec) {
      factory_calls.val = factory_calls.val + 1
      ctk_handle(id, declared)
    })
    registry.register_handle(
      @kernel.Cap::mint(),
      ctk_handle("direct", reported),
    )
    let resolved = registry
      .resolve_schema_handles(ctk_schema(declared, asynchronous=false))
      .map(h => h.id())
    assert_eq(
      (reported, resolved, factory_calls.val),
      if same {
        (reported, ["declared"], 0)
      } else {
        (reported, ["direct", "declared"], 1)
      },
    )
  }
}
