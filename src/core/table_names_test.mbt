// A table has one owner. A schema of which two declarations, or a declaration
// and the framework, would have one table is refused when it is compiled, and
// the error names both and the table.

///|
fn tnt_compile(
  entities : Array[String],
  relation? : String,
) -> Result[Unit, String] {
  let relations = match relation {
    Some(name) =>
      [
        @core.Relation::new(
          name=Some(name),
          source="Left",
          source_property="rights",
          target="Right",
          target_property="lefts",
          cardinality=ManyToMany,
        ),
      ]
    None => []
  }
  let _ = @core.Schema::compile([
    @core.SchemaModule::new(
      "tnt",
      entities=[..entities, "Left", "Right"].map(name => {
        @core.Entity::new(name, properties=[@core.Property::string("label")])
      }),
      relations~,
    ),
  ]) catch {
    ConflictingDeclaration(detail~, ..) | InvalidIdentifier(detail~, ..) =>
      return Err(detail)
    _ => return Err("another error")
  }
  Ok(())
}

///|
test "a schema in which two declarations would have one table is refused by name" {
  let long = "A".repeat(70)
  let cut = "A".repeat(50) + "_" + @core.sha256_hex(long)[0:12].to_owned()
  // entities, relation, what the error has to name
  let cases : Array[(Array[String], String?, Array[String])] = [
    (["Tk", "tk"], None, ["Entity 'Tk'", "Entity 'tk'", "table 'tk'"]),
    (
      ["rel_Pair"],
      Some("Pair"),
      ["Entity 'rel_Pair'", "Relation 'Pair'", "table 'rel_Pair'"],
    ),
    (
      ["REL_pair"],
      Some("Pair"),
      ["Entity 'REL_pair'", "Relation 'Pair'", "table 'rel_Pair'"],
    ),
    ([long, cut], None, ["Entity '\{long}'", "Entity '\{cut}'"]),
    (["__axiom_shadow_Left"], None, ["__axiom_shadow_Left", "'__axiom_'"]),
    (["SQLite_probe"], None, ["SQLite_probe", "'sqlite_'"]),
    (["_outbox_"], None, ["Entity '_outbox_'", "'_Outbox_'"]),
    (
      ["_engine_"],
      None,
      ["Entity '_engine_'", "the engine that comes after this one"],
    ),
    (["_interactionevent_"], None, ["'_InteractionEvent_'"]),
    ..[
      "_axiom_id_seq", "_RealDictionary_", "_DispatchIdempotency_", "_Outbox_", "_ScheduledTrigger_",
      "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_", "_MigrationRunState_",
    ].map(name => ([name], None, ["Entity '\{name}'", "framework's own"])),
  ]
  for case in cases {
    let (entities, relation, named) = case
    let missing = match tnt_compile(entities, relation?) {
      Ok(_) => ["accepted"]
      Err(detail) => named.filter(part => !detail.contains(part))
    }
    assert_eq((entities, missing), (entities, []))
  }
}

///|
test "a declaration without a table of its own takes no name of a table" {
  let entity = (name : String) => {
    @core.Entity::new(name, properties=[
      @core.Property::string("label", nullable=true),
    ])
  }
  let filtered = (name : String, base : String) => {
    @core.Entity::new(
      name,
      filtered=Some(
        @core.FilteredEntitySpec::new(
          base_entity=base,
          match_exp=@core.BoolExp::atom("label", IsNotNull),
        ),
      ),
    )
  }
  let relation = (
    name : String,
    from : String,
    property : String,
    cardinality : @core.Cardinality,
  ) => {
    @core.Relation::new(
      name=Some(name),
      source=from,
      source_property=property,
      target="Item",
      target_property="of_\{from}_\{property}",
      cardinality~,
    )
  }
  let both = @core.Entity::merged("Both", input_entities=["rel_Pair", "few"], common_properties=[
    @core.Property::string("label", nullable=true),
  ])
  // entities, relations, whether two of them would have one table
  let cases = [
    (
      [entity("rel_owner")],
      [relation("owner", "rel_owner", "a", ManyToOne)],
      false,
    ),
    (
      [entity("rel_owner")],
      [relation("owner", "rel_owner", "a", ManyToMany)],
      true,
    ),
    (
      [],
      [
        relation("Owner", "Item", "a", ManyToOne),
        relation("owner", "Item", "b", OneToOne),
      ],
      false,
    ),
    ([filtered("item", "Item")], [], false),
    (
      [filtered("rel_Pair", "Item")],
      [relation("Pair", "Item", "a", ManyToMany)],
      false,
    ),
    // Both are in the table of the merged one, `few` by what it filters.
    (
      [entity("rel_Pair"), entity("rel_Two"), filtered("few", "rel_Two"), both],
      [
        relation("Pair", "Item", "a", ManyToMany),
        relation("Two", "Item", "b", ManyToMany),
      ],
      false,
    ),
    ([entity("rel_Pair"), entity("few"), both, entity("BOTH")], [], true),
  ]
  for i, case in cases {
    let (entities, relations, refused) = case
    let outcome = try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "tnt",
          entities=[entity("Item"), ..entities],
          relations~,
        ),
      ])
      "compiled"
    } catch {
      ConflictingDeclaration(detail~, ..) if detail.contains(
          "would both have the table",
        ) => "refused"
      _ => "another error"
    }
    assert_eq((i, outcome), (i, if refused { "refused" } else { "compiled" }))
  }
}

///|
test "names that are only alike have tables of their own" {
  let long = "A".repeat(70)
  for
    case in [
      (["Tk", "Tk_"], Some("Pair")),
      (["Pairs", "rel_Pai", "rel_Pairs"], Some("Pair")),
      ([long, long + "B"], None),
      (["_InteractionEvent_", "axiom_shadow_Left", "sqlite"], None),
    ] {
    let (entities, relation) = case
    assert_eq((entities, tnt_compile(entities, relation?)), (entities, Ok(())))
  }
}
