// The id of a computation names the state it keeps and the timers it sets. A
// binding on one column that is given no id goes by `Record.column` there, so a
// schema in which another binding is given that id does not compile.

///|
fn cio_custom(name : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(@core.CustomComputationSpec::new(name~))
}

///|
fn cio_binding(
  target : @core.BindingTarget,
  id? : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id~,
    target~,
    spec=match target {
      Global(_) =>
        @core.ComputationSpec::Average(
          @core.AverageSpec::new(record_name="Item", value_field="v"),
        )
      _ => cio_custom("explicit")
    },
  )
}

///|
/// The column `Acct.name`, whose computation is given no id.
let cio_column : @core.BindingTarget = Property(record="Acct", property="name")

///|
/// Every kind of target an explicit id can be given on.
let cio_targets : Array[@core.BindingTarget] = [
  Global("g"),
  Entity("Made"),
  Relation("Rel"),
  Property(record="Made", property="p"),
  Properties(record="Made", properties=["p", "q"]),
]

///|
fn cio_schema(
  bindings : Array[@core.ComputationBinding],
  inline? : @core.ComputationSpec,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "m",
      entities=[
        @core.Entity::new("Item", properties=[@core.Property::float("v")]),
        @core.Entity::new("Acct", properties=[
          @core.Property::string("name", nullable=true, computation=inline),
        ]),
        @core.Entity::new("Made", properties=[
          @core.Property::string("p", nullable=true),
          @core.Property::string("q", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Rel"),
          source="Item",
          source_property="made",
          target="Made",
          target_property="items",
          cardinality=ManyToMany,
          properties=[@core.Property::string("note", nullable=true)],
        ),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::Float)],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// The name a schema is refused for as declared by two bindings; `None` when it
/// compiles.
fn cio_refused(
  bindings : Array[@core.ComputationBinding],
  inline? : @core.ComputationSpec,
) -> String? raise @core.SchemaError {
  try {
    let _ = cio_schema(bindings, inline?)
    None
  } catch {
    DuplicateName(kind="ComputationBinding", name~) => Some(name)
    e => raise e
  }
}

///|
test "an explicit id that a computation on one column has by default does not compile" {
  let accepted = []
  for target in cio_targets {
    let explicit = cio_binding(target, id="Acct.name")
    let default = cio_binding(cio_column)
    for
      ways in [
        ("explicit first", cio_refused([explicit, default])),
        ("explicit last", cio_refused([default, explicit])),
        ("inline", cio_refused([explicit], inline=cio_custom("inline"))),
      ] {
      let (way, refused) = ways
      match refused {
        None => accepted.push(way + ": " + target.canonical_key())
        // The refusal names the id and both computations.
        Some(name) =>
          for
            part in [
              "Acct.name",
              cio_column.canonical_key(),
              target.canonical_key(),
            ] {
            assert_true(name.contains(part), msg=name + " lacks " + part)
          }
      }
    }
  }
  assert_eq(accepted, [])
}

///|
test "the default id of a column of a relation is taken as well" {
  let column : @core.BindingTarget = Property(record="Rel", property="note")
  let default = cio_binding(column)
  let explicit = cio_binding(Entity("Made"), id="Rel.note")
  for bindings in [[default, explicit], [explicit, default]] {
    guard cio_refused(bindings) is Some(name) else {
      fail("two computations by the id Rel.note")
    }
    assert_true(name.contains(column.canonical_key()), msg=name)
  }
  assert_eq(cio_refused([default, cio_binding(Entity("Made"))]), None)
}

///|
test "two bindings by one computation id are found wherever they stand among others" {
  let explicit = cio_binding(Entity("Made"), id="Acct.name")
  let default = cio_binding(cio_column)
  let others = [
    cio_binding(Global("g")),
    cio_binding(Property(record="Made", property="p")),
  ]
  for
    bindings in [
      [explicit, ..others, default],
      [default, ..others, explicit],
      [others[0], explicit, others[1], default],
    ] {
    assert_true(cio_refused(bindings) is Some(_))
  }
}

///|
/// A computation given its own canonical key as its id goes by the default id.
test "an explicit id equal to the canonical key of its column does not hide the default one" {
  let own_key = cio_binding(cio_column, id=cio_column.canonical_key())
  let other = cio_binding(Entity("Made"), id="Acct.name")
  assert_true(cio_refused([own_key, other]) is Some(_))
  assert_true(cio_refused([other, own_key]) is Some(_))
}

///|
test "the ids of two bindings as written stay distinct as well" {
  let default = cio_binding(cio_column)
  let other = cio_binding(Entity("Made"), id=cio_column.canonical_key())
  assert_eq(cio_refused([default, other]), Some(cio_column.canonical_key()))
  assert_eq(cio_refused([other, default]), Some(cio_column.canonical_key()))
}

///|
test "ids that only look alike compile" {
  let default = cio_binding(cio_column)
  let cases : Array[Array[@core.ComputationBinding]] = [
    // Its own default id, or its own canonical key, written out.
    [cio_binding(cio_column, id="Acct.name")],
    [cio_binding(cio_column, id=cio_column.canonical_key())],
    // The column has another id, so its default one is free.
    [
      cio_binding(cio_column, id="mine"),
      cio_binding(Entity("Made"), id="Acct.name"),
    ],
    // Two columns that go by each other's default id.
    [
      cio_binding(cio_column, id="Made.p"),
      cio_binding(Property(record="Made", property="p"), id="Acct.name"),
    ],
    // Only near the default id.
    [default, cio_binding(Entity("Made"), id="acct.name")],
    [default, cio_binding(Entity("Made"), id="Acct.names")],
    [default, cio_binding(Entity("Made"), id="Acct")],
    [default, cio_binding(Entity("Made"), id="entity:Acct.name")],
    // No id is written anywhere.
    [
      default,
      cio_binding(Global("g")),
      cio_binding(Relation("Rel")),
      cio_binding(Property(record="Made", property="p")),
      cio_binding(Property(record="Made", property="q")),
    ],
    [default, cio_binding(Properties(record="Made", properties=["p", "q"]))],
    [default, cio_binding(Entity("Made"))],
  ]
  for i, bindings in cases {
    assert_eq((i, cio_refused(bindings)), (i, None))
  }
  // A column nothing computes has no computation, and so no id.
  assert_eq(cio_refused([cio_binding(Entity("Made"), id="Acct.name")]), None)
}
