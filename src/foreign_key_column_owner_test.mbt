// A relation stored as a foreign key has a column in the table of the entity at
// its end, named after that end. A property of the same name, declared on
// another record of the table, would be the same column, so `Schema::compile`
// refuses the two together, whatever writes them.
//
// The test compiles a relation and a property on every two records of a table.

///|
/// The records with rows of their own whose rows `record` has. `V` and `W` are
/// views on `Base` and `VV` one on `V`; `In1` and `In2` are merged into `M`,
/// and `M` and `In3` into `MM`.
fn fko_tables(record : String) -> Array[String] {
  match record {
    "Base" | "V" | "W" | "VV" => ["Base"]
    "M" => ["In1", "In2"]
    "MM" => ["In1", "In2", "In3"]
    other => [other]
  }
}

///|
/// `record` is what the view `view` is on, itself or through another view.
fn fko_on_base_of(record : String, view : String) -> Bool {
  match view {
    "V" | "W" => record == "Base"
    "VV" => record == "Base" || record == "V"
    _ => false
  }
}

///|
/// The relation `Lk` with `Peer`, whose foreign key is the column `p` of
/// `relation_on`, and the property `p` of `property_on`.
///
/// `owner` is what writes the property: `none`; `computation`, `machine`,
/// `process` or `trigger`, declared on `property_on`; `fence`, a process on it
/// whose attempt fence the property is; or `rows`, a computation that makes the
/// rows of the first record of `fko_tables(property_on)`.
/// `computed` says that a computation makes the links.
fn fko_schema(
  relation_on : String,
  property_on : String,
  owner : String,
  computed~ : Bool,
  at_target~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  let properties = fn(record : String) {
    let out = [
      @core.Property::string("kind", nullable=true),
      @core.Property::int("fence", nullable=true),
      @core.Property::timestamp("due", nullable=true),
    ]
    // A view names a column of its base, so the base has it too.
    if record == property_on || fko_on_base_of(record, property_on) {
      out.push(
        if owner == "fence" {
          @core.Property::int("p", nullable=true)
        } else {
          @core.Property::string("p", nullable=true)
        },
      )
    }
    out
  }
  let own = fn(name : String) {
    @core.Entity::new(name, properties=properties(name))
  }
  let view = fn(name : String, base : String) {
    @core.Entity::filtered(
      name,
      base_entity=base,
      match_exp=@core.BoolExp::atom(
        "kind",
        @core.MatchOp::eq(Json::string("a")),
      ),
      properties=properties(name),
    )
  }
  let merged = fn(name : String, inputs : Array[String]) {
    @core.Entity::merged(
      name,
      input_entities=inputs,
      common_properties=properties(name),
    )
  }
  let custom = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name=id, event_deps=[
          @core.EventDepSpec::new(
            id + "_on_step",
            "Step",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      ),
    )
  }
  let bindings : Array[@core.ComputationBinding] = []
  if computed {
    bindings.push(custom("links", @core.BindingTarget::Relation("Lk")))
  }
  let property = @core.BindingTarget::Property(record=property_on, property="p")
  match owner {
    "computation" => bindings.push(custom("value", property))
    "rows" =>
      bindings.push(
        custom("rows", @core.BindingTarget::Entity(fko_tables(property_on)[0])),
      )
    "machine" =>
      bindings.push(
        @core.ComputationBinding::new(
          id=Some("machine"),
          target=property,
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="p",
              initial_state="new",
              states=[@core.StateNodeSpec::new("new")],
              transfers=[],
            ),
          ),
        ),
      )
    _ => ()
  }
  let patch = [
    @core.FieldPatchSpec::new(
      property="p",
      expr=@core.FieldPatchExpr::literal(Json::string("done")),
    ),
  ]
  let relation = if at_target {
    @core.Relation::new(
      name=Some("Lk"),
      source="Peer",
      source_property="hosts",
      target=relation_on,
      target_property="p",
      cardinality=@core.Cardinality::OneToMany,
    )
  } else {
    @core.Relation::new(
      name=Some("Lk"),
      source=relation_on,
      source_property="p",
      target="Peer",
      target_property="hosts",
      cardinality=@core.Cardinality::ManyToOne,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "fko",
      entities=[
        @core.Entity::new("Step", properties=[
          @core.Property::string("does"),
          @core.Property::string("host"),
          @core.Property::string("peer"),
        ]),
        @core.Entity::new("Peer", properties=[
          @core.Property::string("label", nullable=true),
        ]),
        own("Base"),
        view("V", "Base"),
        view("W", "Base"),
        view("VV", "V"),
        own("In1"),
        own("In2"),
        own("In3"),
        merged("M", ["In1", "In2"]),
        merged("MM", ["M", "In3"]),
      ],
      relations=[relation],
      computation_bindings=bindings,
      external_processes=if owner == "process" {
        [
          @core.ExternalProcessSpec::new(
            name="proc",
            host_entity=property_on,
            attempt_fence_property="fence",
            outbox_topic="proc",
            on_completed=patch,
          ),
        ]
      } else if owner == "fence" {
        [
          @core.ExternalProcessSpec::new(
            name="proc",
            host_entity=property_on,
            attempt_fence_property="p",
            outbox_topic="proc",
          ),
        ]
      } else {
        []
      },
      scheduled_triggers=if owner == "trigger" {
        [
          @core.ScheduledTriggerSpec::new(
            name="due",
            host_entity=property_on,
            due_at_property="due",
            on_due_patches=patch,
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
let fko_groups : Array[Array[String]] = [
  ["Base", "V", "W", "VV"],
  ["In1", "In2", "In3", "M", "MM"],
]

///|
test "foreign key column owner: a relation and a property that are one column are refused" {
  let wrong : Array[String] = []
  let counts = Map([("one table", 0), ("one record", 0)])
  for group in fko_groups {
    for relation_on in group {
      for property_on in group {
        for
          owner in [
            "none", "computation", "machine", "process", "fence", "trigger", "rows",
          ] {
          for computed in [false, true] {
            for at_target in [false, true] {
              let expected = if (
                  relation_on == property_on ||
                  fko_on_base_of(relation_on, property_on)
                ) &&
                !["M", "MM"].contains(relation_on) {
                "one record"
              } else {
                "one table"
              }
              counts[expected] = counts[expected] + 1
              let actual = try {
                ignore(
                  fko_schema(
                    relation_on,
                    property_on,
                    owner,
                    computed~,
                    at_target~,
                  ),
                )
                "accepted"
              } catch {
                ConflictingDeclaration(kind="Relation", name="Lk", detail~) =>
                  if detail.contains("in one table") {
                    "one table"
                  } else {
                    "one record"
                  }
                err => @debug.to_string(err)
              }
              if actual != expected {
                wrong.push(
                  "relation on \{relation_on}, property on \{property_on}, owner \{owner}, computed \{computed}, at target \{at_target}: \{actual}, not \{expected}",
                )
              }
            }
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
  assert_eq(counts, Map([("one table", 840), ("one record", 308)]))
}
