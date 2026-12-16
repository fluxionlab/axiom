///|
/// Whitebox regression test for B1 wildcard site #1 (`src/storage/filtered_views.mbt`):
/// directly invokes `ERStorage::compile_relation_match_exp_with_aliases` with `MatchExp::Exists`
/// and `MatchExp::NotExists` to prove storage-layer Fail-Closed rejection (never emits `"1 = 1"`).

///|
test "filtered_views compile_relation_match_exp_with_aliases rejects MatchExp::Exists and MatchExp::NotExists" {
  let doc = @core.Entity::new("FvExDoc", properties=[
    @core.Property::string("folder_id"),
  ])
  let tag = @core.Entity::new("FvExTag", properties=[
    @core.Property::string("folder_id"),
    @core.Property::string("label"),
  ])
  let rel = @core.Relation::new(
    source="FvExDoc",
    source_property="tags",
    target="FvExTag",
    target_property="docs",
    cardinality=@core.Cardinality::ManyToMany,
    name=Some("FvExDocTag"),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("fv_ex_wb", entities=[doc, tag], relations=[rel]),
  ])
  for dialect in [@driver.Dialect::Sqlite, @driver.Dialect::Postgres] {
    let storage = ERStorage::new(schema, dialect)
    let base_rel = storage.require_relation("FvExDocTag")
    let src_m = storage.require_entity("FvExDoc")
    let tgt_m = storage.require_entity("FvExTag")

    let exists_exp = MatchExp::exists(target_entity="FvExTag", join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="folder_id",
        source_property="folder_id",
      ),
    ])
    let not_exists_exp = MatchExp::not_exists(target_entity="FvExTag", join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="folder_id",
        source_property="folder_id",
      ),
    ])

    for
      bad_exp in [
        exists_exp,
        not_exists_exp,
        MatchExp::And(MatchExp::All, exists_exp),
      ] {
      let params : Array[@driver.SqlValue] = []
      let mut rejected = false
      try {
        let _ = storage.compile_relation_match_exp_with_aliases(
          base_rel,
          src_m,
          tgt_m,
          bad_exp,
          Some("j0"),
          "s0",
          "t0",
          params,
          1,
        )
      } catch {
        StorageError::InvalidQuery(msg) =>
          rejected = msg.contains("Exists/NotExists")
        _ => ()
      }
      assert_true(
        rejected,
        msg="compile_relation_match_exp_with_aliases must fail closed on Exists/NotExists (never silent 1 = 1)",
      )
    }
  }
}
