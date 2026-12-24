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
