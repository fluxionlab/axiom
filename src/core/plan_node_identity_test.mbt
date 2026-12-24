// The plan orders the filtered and merged views of a schema together with its
// computations. A binding may be given any id, also the text the plan shows for
// a view (`entity:Name`, `relation:Name`): it stays another node than the view,
// so what reaches the computations behind the view is found all the same.

///|
priv struct PniView {
  name : String
  /// The text the plan shows for the view.
  shown : String
  /// The record the view is over.
  base : String
  entities : Array[@core.Entity]
  relations : Array[@core.Relation]
}

///|
/// A filtered and a merged view, of an entity and of a relation.
fn pni_views() -> Array[PniView] {
  let every = @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("k")))
  let merged_relation = @core.Relation::new(
    name=Some("MergedLink"),
    source="Left",
    source_property="mergedRights",
    target="Right",
    target_property="mergedLefts",
    cardinality=ManyToMany,
    merged=Some(@core.MergedRelationSpec::new(input_relations=["Link", "Tie"])),
  )
  [
    {
      name: "FilteredItem",
      shown: "entity:FilteredItem",
      base: "Item",
      entities: [
        @core.Entity::filtered(
          "FilteredItem",
          base_entity="Item",
          match_exp=every,
        ),
      ],
      relations: [],
    },
    {
      name: "MergedItem",
      shown: "entity:MergedItem",
      base: "Item",
      entities: [
        @core.Entity::new(
          "MergedItem",
          merged=Some(
            @core.MergedEntitySpec::new(input_entities=["Item", "Other"]),
          ),
        ),
      ],
      relations: [],
    },
    {
      name: "FilteredLink",
      shown: "relation:FilteredLink",
      base: "Link",
      entities: [],
      relations: [
        @core.Relation::new(
          name=Some("FilteredLink"),
          source="Left",
          source_property="filteredRights",
          target="Right",
          target_property="filteredLefts",
          cardinality=ManyToMany,
          filtered=Some(
            @core.FilteredRelationSpec::new(
              base_relation="Link",
              match_exp=every,
            ),
          ),
        ),
      ],
    },
    {
      name: "MergedLink",
      shown: "relation:MergedLink",
      base: "Link",
      entities: [],
      relations: [merged_relation],
    },
  ]
}

///|
fn pni_schema(
  view : PniView,
  bindings : Array[@core.ComputationBinding],
) -> @core.Schema raise @core.SchemaError {
  let columns = () => {
    [
      @core.Property::string("kind", nullable=true),
      @core.Property::int("n", nullable=true),
      @core.Property::boolean(@core.hard_deletion_property_name, nullable=true),
    ]
  }
  let relation = (name : String, source : String, target : String) => {
    @core.Relation::new(
      name=Some(name),
      source="Left",
      source_property=source,
      target="Right",
      target_property=target,
      cardinality=ManyToMany,
      properties=columns(),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "pni",
      entities=[
        @core.Entity::new("Item", properties=columns()),
        @core.Entity::new("Other", properties=columns()),
        @core.Entity::new("Left"),
        @core.Entity::new("Right"),
        @core.Entity::new("Apart", properties=[@core.Property::float("v")]),
        ..view.entities,
      ],
      relations=[
        relation("Link", "rights", "lefts"),
        relation("Tie", "tiedRights", "tiedLefts"),
        ..view.relations,
      ],
      event_sources=[@core.EventSource::new("arrived", "Item")],
      interactions=[
        @core.Interaction::public(
          name="Do",
          action=@core.Action::new("do", kind=@core.ActionKind::Create),
          data=Some(@core.Data::new(view.base)),
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("behind", @core.ScalarType::Int),
        @core.RealDictionary::new("apart", @core.ScalarType::Float),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// Counts the rows of `view`, and has to run under `Serializable`.
fn pni_behind(view : PniView) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("behind"),
    target=Global("behind"),
    spec=Count(@core.CountSpec::new(record_name=view.name)),
    requires_serializable=true,
  )
}

///|
/// Reads nothing of what `view` is over.
fn pni_apart(id : String) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=Global("apart"),
    spec=Average(@core.AverageSpec::new(record_name="Apart", value_field="v")),
  )
}

///|
test "a computation behind a view is reached whatever id another computation has" {
  let found = []
  let expected = []
  for view in pni_views() {
    for id in ["apart", view.shown] {
      for first in [true, false] {
        let schema = pni_schema(
          view,
          if first {
            [pni_apart(id), pni_behind(view)]
          } else {
            [pni_behind(view), pni_apart(id)]
          },
        )
        let plan = schema.plan()
        let place = view.name + " " + id + " " + first.to_string()
        let of_interaction = plan.find_interaction_plan("Do").unwrap()
        found.push(
          (
            place,
            of_interaction.isolation,
            [..of_interaction.reachable_computation_ids],
          ),
        )
        expected.push(
          (place, @core.ExecutionIsolation::Serializable, ["behind"]),
        )
        if view.base == "Item" {
          guard plan.event_source_plans is [of_source] else {
            fail("one event source")
          }
          found.push(
            (
              place,
              of_source.isolation,
              [..of_source.reachable_computation_ids],
            ),
          )
          expected.push(
            (place, @core.ExecutionIsolation::Serializable, ["behind"]),
          )
        }
      }
    }
  }
  assert_eq(found, expected)
}

///|
/// A computation that deletes rows of the base by how many the view has: what
/// it reads depends on what it writes.
test "a cycle through a view is refused whatever id its computation has" {
  let compiled = []
  for view in pni_views() {
    for id in ["deletes", view.shown] {
      for first in [true, false] {
        let deletes = @core.ComputationBinding::new(
          id=Some(id),
          target=Property(
            record=view.base,
            property=@core.hard_deletion_property_name,
          ),
          spec=Custom(
            @core.CustomComputationSpec::new(name="deletes", data_deps=[
              @core.DataDepSpec::new(
                "behind",
                DictionaryDep(dictionary_name="behind"),
              ),
            ]),
          ),
        )
        let behind = pni_behind(view)
        try {
          let _ = pni_schema(
            view,
            if first {
              [deletes, behind]
            } else {
              [behind, deletes]
            },
          )
          compiled.push(view.name + " " + id + " " + first.to_string())
        } catch {
          CyclicDependency(..) => ()
          e => raise e
        }
      }
    }
  }
  assert_eq(compiled, [])
}

///|
/// `id` says which rows of the base are deleted, and `behind` computes another
/// column of the same rows from the view. No edge leads from the one to the
/// other but through the view. The first reads that column if `cyclic`.
fn pni_two_columns(
  view : PniView,
  id : String,
  first : Bool,
  cyclic~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  let reads = (record : String, field : String) => {
    @core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name="reads", data_deps=[
        @core.DataDepSpec::new(
          "read",
          RecordDep(record_name=record, attribute_query=[field], match_exp=None),
        ),
      ]),
    )
  }
  let deletes = @core.ComputationBinding::new(
    id=Some(id),
    target=Property(
      record=view.base,
      property=@core.hard_deletion_property_name,
    ),
    spec=if cyclic { reads(view.base, "n") } else { reads("Apart", "v") },
  )
  let behind = @core.ComputationBinding::new(
    id=Some("behind"),
    target=Property(record=view.base, property="n"),
    spec=reads(view.name, "kind"),
    requires_serializable=true,
  )
  pni_schema(view, if first { [deletes, behind] } else { [behind, deletes] })
}

///|
test "a cycle of two columns of one record through a view is refused whatever id its computation has" {
  let compiled = []
  for view in pni_views() {
    for id in ["deletes", view.shown] {
      for first in [true, false] {
        try {
          let _ = pni_two_columns(view, id, first, cyclic=true)
          compiled.push(view.name + " " + id + " " + first.to_string())
        } catch {
          CyclicDependency(..) => ()
          e => raise e
        }
      }
    }
  }
  assert_eq(compiled, [])
}

///|
/// The kind stands before the name of a view, and the id of a binding as it is
/// written.
test "the order of a plan shows each view and each computation once, a view behind what writes its base" {
  for view in pni_views() {
    for id in ["deletes", view.name] {
      for first in [true, false] {
        let order = pni_two_columns(view, id, first, cyclic=false).plan().topological_order
        assert_eq(
          (view.name, first, order),
          (view.name, first, [id, view.shown, "behind"]),
        )
      }
    }
  }
}

///|
/// The views here are over the event record of the interaction itself, which
/// makes them subscribers of the interaction.
test "a computation behind a view of the events is reached whatever id another computation has" {
  let events = (name : String) => {
    @core.Entity::new(name, properties=[
      @core.Property::string("interaction_name"),
      @core.Property::string("user_id", nullable=true),
      @core.Property::string("payload_json"),
      @core.Property::int("created_at"),
    ])
  }
  let found = []
  let expected = []
  for
    view in [
      @core.Entity::filtered(
        "View",
        base_entity="Done",
        match_exp=@core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string("Do")),
        ),
      ),
      @core.Entity::new(
        "View",
        merged=Some(
          @core.MergedEntitySpec::new(input_entities=["Done", "Undone"]),
        ),
      ),
    ] {
    for id in ["apart", "entity:View"] {
      for first in [true, false] {
        let behind = @core.ComputationBinding::new(
          id=Some("behind"),
          target=Global("behind"),
          spec=Count(@core.CountSpec::new(record_name="View")),
          requires_serializable=true,
        )
        let schema = @core.Schema::compile([
          @core.SchemaModule::new(
            "pni_events",
            entities=[
              events("Done"),
              events("Undone"),
              @core.Entity::new("Apart", properties=[@core.Property::float("v")]),
              view,
            ],
            interactions=[
              @core.Interaction::public(
                name="Do",
                action=@core.Action::new("do", kind=@core.ActionKind::Create),
                event_entity_name="Done",
              ),
            ],
            dictionaries=[
              @core.RealDictionary::new("behind", @core.ScalarType::Int),
              @core.RealDictionary::new("apart", @core.ScalarType::Float),
            ],
            computation_bindings=if first {
              [pni_apart(id), behind]
            } else {
              [behind, pni_apart(id)]
            },
          ),
        ])
        let place = (view.merged is Some(_), id, first)
        let plan = schema.plan().find_interaction_plan("Do").unwrap()
        found.push((place, plan.isolation, [..plan.reachable_computation_ids]))
        expected.push(
          (place, @core.ExecutionIsolation::Serializable, ["behind"]),
        )
      }
    }
  }
  assert_eq(found, expected)
}
