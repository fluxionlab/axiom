///|
// The manifest that an earlier version wrote for the same declarations tells of no change: otherwise
// every application would have to migrate when it upgrades, and nothing would have changed.

///|
/// Declarations with a number or an object of JSON in each place where a manifest has one. `spelled`
/// says how the numbers are written: the same ones, in one way or in another.
fn olm_schema(
  spelled : Bool,
  big~ : (Double, String, String) = (
    9007199254740992.0, "9007199254740993", "9007199254740993.0",
  ),
) -> @core.Schema raise Error {
  let number = (value : Double, one : String, other : String) => {
    Json::number(value, repr=if spelled { other } else { one })
  }
  let one = number(1.0, "1", "1.0")
  let half = number(1.5, "1.5", "15e-1")
  let big = number(big.0, big.1, big.2)
  let object : Json = if spelled {
    { "z": [one, half], "a": { "n": null, "m": big } }
  } else {
    { "a": { "m": big, "n": null }, "z": [one, half] }
  }
  let literal = @core.DefaultValueSpec::literal
  let chosen = @core.BoolExp::and_(
    @core.BoolExp::atom("n", @core.MatchOp::gte(one)),
    @core.BoolExp::or_(
      @core.BoolExp::atom("n", @core.MatchOp::eq(big)),
      @core.BoolExp::atom(
        "n",
        @core.MatchOp::in_([one, number(2.0, "2", "2e0")]),
      ),
    ),
  )
  let row = @core.Entity::new(
    "Row",
    identity=Some(@core.EntityIdentity::new("by_code", ["code"])),
    properties=[
      @core.Property::string("code"),
      @core.Property::int("n", default_value=Some(literal(one))),
      @core.Property::int("big", default_value=Some(literal(big))),
      @core.Property::float("f", default_value=Some(literal(half))),
      @core.Property::json("j", default_value=Some(literal(object))),
      @core.Property::decimal(
        "d",
        precision=18,
        scale=2,
        default_value=Some(literal(half)),
      ),
      @core.Property::timestamp("at", default_value=Some(NowMs)),
    ],
    constraints=[
      @core.UniqueConstraint::new("one_big", ["big"], where_clause=Some(chosen)),
    ],
    indexes=[@core.IndexSpec::new("by_f", ["f"], where_clause=Some(chosen))],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "olm",
      entities=[
        row,
        @core.Entity::filtered("Chosen", base_entity="Row", match_exp=chosen),
      ],
      dictionaries=[
        @core.RealDictionary::new("chosen", Int),
        @core.RealDictionary::new("most", Int, default_value=Some(literal(big))),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=Global("chosen"),
          spec=Count(@core.CountSpec::new(record_name="Chosen")),
        ),
        @core.ComputationBinding::new(
          target=Global("most"),
          spec=Max(
            @core.MaxSpec::new(
              record_name="Row",
              value_field="n",
              match_exp=Some(chosen),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// What `5aac9038` wrote to `_MigrationManifest_` on SQLite for `olm_schema(false)`.
let olm_older_manifest : String =
  #|{"computations":[{"allocation_signature":null,"args_signature":"4fcb3b952c3e3458cdd6530bd4d8071eebd4e980c9b4f53e7746ea2a02991698","computation_type":"Max","data_context":"global:most","data_deps_signature":"a0a14197bf6fc8a1f12e84e4ec35900b219f715323da3e3fc39e7e1e6656a380","event_deps_signature":"44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a","function_signature":"44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a","id":"global:most","is_async":false,"is_event_based":false,"output_signature":"50bf3961f04b9c29ffa226b915ec844115282ee0e8c83415dccaf932235ec569","scope_signature":null,"signature":"5a6d0fe4f6dfedbec8b81b19dd56dc865c0379ff07f4b83de673bec23c5cd745","spec":{"args":{"match_exp":{"left":{"key":"n","op":{"tag":"Gte","value":1},"tag":"Atom"},"right":{"left":{"key":"n","op":{"tag":"Eq","value":9007199254740993},"tag":"Atom"},"right":{"key":"n","op":{"tag":"In","values":[1,2]},"tag":"Atom"},"tag":"Or"},"tag":"And"},"value_field":"n"},"data_deps":{"attribute_query":[],"property_name":null,"record_name":"Row"},"event_deps":{},"function":{},"output":{"is_async":false,"target_kind":"global","target_property":null,"target_record":"most"},"state":{},"type":"Max"},"state_graph":null,"state_signature":"44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a","target_kind":"global","target_properties":[],"target_property":null,"target_record":"most"},{"allocation_signature":null,"args_signature":"dfa3e48ccee4e802880b4e663438654eeb628f1a69e10ee7138c4ab533e99b66","computation_type":"Count","data_context":"global:chosen","data_deps_signature":"64a25554a45342387f74e908e68ae74ed7b519da43acde3efd367bf868520a1c","event_deps_signature":"44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a","function_signature":"6a5817603833103b31200fcf0b1b5bc502b712c4e15df8ceca908b8a0af53bcc","id":"global:chosen","is_async":false,"is_event_based":false,"output_signature":"0dbad9b8d6cff8e11c3a33a48346794b665226688dcd2020e6e6f231e5f32f12","scope_signature":null,"signature":"6ecdaf3ee9e9f427eeab3110e2f16c44a45e854409259446afd891147b29f81b","spec":{"args":{"match_exp":null},"data_deps":{"attribute_query":[],"property_name":null,"record_name":"Chosen"},"event_deps":{},"function":{"callback_name":null},"output":{"is_async":false,"target_kind":"global","target_property":null,"target_record":"chosen"},"state":{},"type":"Count"},"state_graph":null,"state_signature":"44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a","target_kind":"global","target_properties":[],"target_property":null,"target_record":"chosen"}],"custom_property_types":[],"dictionaries":[{"collection":false,"computed":true,"default_value":{"tag":"Literal","value":9007199254740993},"name":"most","scalar_type":"int"},{"collection":false,"computed":true,"default_value":null,"name":"chosen","scalar_type":"int"}],"entities":[{"check_constraints":[],"constraints":[{"name":"one_big","properties":["big"],"violation_code":null,"where_clause":{"left":{"key":"n","op":{"tag":"Gte","value":1},"tag":"Atom"},"right":{"left":{"key":"n","op":{"tag":"Eq","value":9007199254740993},"tag":"Atom"},"right":{"key":"n","op":{"tag":"In","values":[1,2]},"tag":"Atom"},"tag":"Or"},"tag":"And"}}],"filtered":null,"identity":{"name":"by_code","properties":["code"]},"is_derived":false,"merged":null,"name":"Row","non_null_constraints":[],"properties":[{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"Literal","value":1.5},"kind_tag":"Scalar","name":"d","nullable":true,"postgres_type":null,"scalar_type":"decimal(18,2)","sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"Literal","value":1.5},"kind_tag":"Scalar","name":"f","nullable":true,"postgres_type":null,"scalar_type":"float","sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"Literal","value":{"a":{"m":9007199254740993,"n":null},"z":[1,1.5]}},"kind_tag":"JsonObject","name":"j","nullable":true,"postgres_type":null,"scalar_type":null,"sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"Literal","value":1},"kind_tag":"Scalar","name":"n","nullable":true,"postgres_type":null,"scalar_type":"int","sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"NowMs"},"kind_tag":"Scalar","name":"at","nullable":true,"postgres_type":null,"scalar_type":"timestamp","sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":{"tag":"Literal","value":9007199254740993},"kind_tag":"Scalar","name":"big","nullable":true,"postgres_type":null,"scalar_type":"int","sqlite_type":null},{"collection":false,"computed":false,"custom_args":null,"custom_type_name":null,"default_value":null,"kind_tag":"Scalar","name":"code","nullable":true,"postgres_type":null,"scalar_type":"string","sqlite_type":null}],"retention":null},{"check_constraints":[],"constraints":[],"filtered":{"base_entity":"Row","match_exp":{"left":{"key":"n","op":{"tag":"Gte","value":1},"tag":"Atom"},"right":{"left":{"key":"n","op":{"tag":"Eq","value":9007199254740993},"tag":"Atom"},"right":{"key":"n","op":{"tag":"In","values":[1,2]},"tag":"Atom"},"tag":"Or"},"tag":"And"}},"identity":null,"is_derived":true,"merged":null,"name":"Chosen","non_null_constraints":[],"properties":[],"retention":null}],"external_processes":[],"generator_version":"1","model_hash":"189c60298411a1848c3204739a49bae40294145a3c124e02ae0029053d2d84d8","outboxes":[],"policy_bindings":[],"relations":[],"scheduled_triggers":[],"sequences":[],"storage":{"managed_constraints":[{"check_expr":null,"columns":["big"],"constraint_name":"one_big","kind":"PartialUnique","object_type":"Index","physical_name":"uniq_cabe3163ac731a40","properties":["big"],"record_name":"Row","table_name":"Row","violation_code":null,"where_clause":{"left":{"key":"n","op":{"tag":"Gte","value":1},"tag":"Atom"},"right":{"left":{"key":"n","op":{"tag":"Eq","value":9007199254740993},"tag":"Atom"},"right":{"key":"n","op":{"tag":"In","values":[1,2]},"tag":"Atom"},"tag":"Or"},"tag":"And"}},{"check_expr":null,"columns":["code"],"constraint_name":"by_code","kind":"EntityIdentity","object_type":"Index","physical_name":"axiom_ident_d26502570a2041c8","properties":["code"],"record_name":"Row","table_name":"Row","violation_code":null,"where_clause":null}],"managed_indexes":[{"columns":["f"],"index_method":{"tag":"BTree"},"index_name":"by_f","physical_name":"idx_Row_by_f","properties":["f"],"record_name":"Row","source":{"tag":"Explicit"},"table_name":"Row","unique":false,"where_clause":{"left":{"key":"n","op":{"tag":"Gte","value":1},"tag":"Atom"},"right":{"left":{"key":"n","op":{"tag":"Eq","value":9007199254740993},"tag":"Atom"},"right":{"key":"n","op":{"tag":"In","values":[1,2]},"tag":"Atom"},"tag":"Or"},"tag":"And"}},{"columns":["n"],"index_method":{"tag":"BTree"},"index_name":"idx_inf_Row_n","physical_name":"idx_inf_Row_n","properties":["n"],"record_name":"Row","source":{"reason":"inferred from FilteredEntity Chosen","tag":"Inferred"},"table_name":"Row","unique":false,"where_clause":null}],"records":[{"attributes":[{"column_name":"d","computed":false,"is_foreign_key":false,"logical_kind":"Decimal(18,2)","name":"d","nullable":true,"postgres_type":"NUMERIC(18, 2)","references_table":null,"sqlite_type":"INTEGER","table_name":"Row"},{"column_name":"f","computed":false,"is_foreign_key":false,"logical_kind":"Float","name":"f","nullable":true,"postgres_type":"DOUBLE PRECISION","references_table":null,"sqlite_type":"REAL","table_name":"Row"},{"column_name":"j","computed":false,"is_foreign_key":false,"logical_kind":"Json","name":"j","nullable":true,"postgres_type":"JSONB","references_table":null,"sqlite_type":"TEXT","table_name":"Row"},{"column_name":"n","computed":false,"is_foreign_key":false,"logical_kind":"Int","name":"n","nullable":true,"postgres_type":"BIGINT","references_table":null,"sqlite_type":"INTEGER","table_name":"Row"},{"column_name":"at","computed":false,"is_foreign_key":false,"logical_kind":"Int","name":"at","nullable":true,"postgres_type":"BIGINT","references_table":null,"sqlite_type":"INTEGER","table_name":"Row"},{"column_name":"id","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"id","nullable":false,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"Row"},{"column_name":"big","computed":false,"is_foreign_key":false,"logical_kind":"Int","name":"big","nullable":true,"postgres_type":"BIGINT","references_table":null,"sqlite_type":"INTEGER","table_name":"Row"},{"column_name":"code","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"code","nullable":false,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"Row"}],"is_abstract":false,"is_synthetic":false,"kind":"entity","layout_kind":null,"layout_signature":null,"record_name":"Row","table_name":"Row"},{"attributes":[],"is_abstract":false,"is_synthetic":false,"kind":"entity_view","layout_kind":null,"layout_signature":null,"record_name":"Chosen","table_name":"Row"},{"attributes":[{"column_name":"id","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"id","nullable":false,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"_InteractionEvent_"},{"column_name":"user_id","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"user_id","nullable":true,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"_InteractionEvent_"},{"column_name":"created_at","computed":false,"is_foreign_key":false,"logical_kind":"Int","name":"created_at","nullable":false,"postgres_type":"BIGINT","references_table":null,"sqlite_type":"INTEGER","table_name":"_InteractionEvent_"},{"column_name":"payload_json","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"payload_json","nullable":true,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"_InteractionEvent_"},{"column_name":"result_ids_json","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"result_ids_json","nullable":true,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"_InteractionEvent_"},{"column_name":"interaction_name","computed":false,"is_foreign_key":false,"logical_kind":"Text","name":"interaction_name","nullable":false,"postgres_type":"TEXT","references_table":null,"sqlite_type":"TEXT","table_name":"_InteractionEvent_"}],"is_abstract":false,"is_synthetic":false,"kind":"entity","layout_kind":null,"layout_signature":null,"record_name":"_InteractionEvent_","table_name":"_InteractionEvent_"}],"tables":[{"columns":[{"column_name":"d","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Decimal(18,2)","nullable":true,"postgres_type":"NUMERIC(18, 2)","property_name":"d","references_table":null,"sqlite_type":"INTEGER"},{"column_name":"f","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Float","nullable":true,"postgres_type":"DOUBLE PRECISION","property_name":"f","references_table":null,"sqlite_type":"REAL"},{"column_name":"j","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Json","nullable":true,"postgres_type":"JSONB","property_name":"j","references_table":null,"sqlite_type":"TEXT"},{"column_name":"n","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Int","nullable":true,"postgres_type":"BIGINT","property_name":"n","references_table":null,"sqlite_type":"INTEGER"},{"column_name":"at","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Int","nullable":true,"postgres_type":"BIGINT","property_name":"at","references_table":null,"sqlite_type":"INTEGER"},{"column_name":"id","is_foreign_key":false,"is_primary_key":true,"logical_kind":"Text","nullable":false,"postgres_type":"TEXT","property_name":"id","references_table":null,"sqlite_type":"TEXT"},{"column_name":"big","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Int","nullable":true,"postgres_type":"BIGINT","property_name":"big","references_table":null,"sqlite_type":"INTEGER"},{"column_name":"code","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Text","nullable":false,"postgres_type":"TEXT","property_name":"code","references_table":null,"sqlite_type":"TEXT"}],"has_discriminator":false,"kind":"entity","record_names":["Row"],"table_name":"Row"},{"columns":[{"column_name":"id","is_foreign_key":false,"is_primary_key":true,"logical_kind":"Text","nullable":false,"postgres_type":"TEXT","property_name":"id","references_table":null,"sqlite_type":"TEXT"},{"column_name":"user_id","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Text","nullable":true,"postgres_type":"TEXT","property_name":"user_id","references_table":null,"sqlite_type":"TEXT"},{"column_name":"created_at","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Int","nullable":false,"postgres_type":"BIGINT","property_name":"created_at","references_table":null,"sqlite_type":"INTEGER"},{"column_name":"payload_json","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Text","nullable":true,"postgres_type":"TEXT","property_name":"payload_json","references_table":null,"sqlite_type":"TEXT"},{"column_name":"result_ids_json","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Text","nullable":true,"postgres_type":"TEXT","property_name":"result_ids_json","references_table":null,"sqlite_type":"TEXT"},{"column_name":"interaction_name","is_foreign_key":false,"is_primary_key":false,"logical_kind":"Text","nullable":false,"postgres_type":"TEXT","property_name":"interaction_name","references_table":null,"sqlite_type":"TEXT"}],"has_discriminator":false,"kind":"entity","record_names":["_InteractionEvent_"],"table_name":"_InteractionEvent_"}]},"text_collation":"C"}

///|
/// What a migration would do where the manifest of the database is `older`.
async fn olm_told(
  older : String,
  schema : @core.Schema,
) -> Array[String] raise Error {
  let sqlite = @driver.SqliteDriver::open_memory()
  let db : &@driver.DatabaseDriver = sqlite
  let options = SetupMigrationOptions::install()
  let _ = MigrationEngine::new().setup(
    @computations.new_controller(schema, db),
    options~,
  )
  guard @text.parse_json(older) is { "model_hash": String(hash), .. } else {
    fail("the manifest has no hash")
  }
  let changed = db.execute(
    "UPDATE _MigrationManifest_ SET manifest_json = ?, model_hash = ?",
    [Text(older), Text(hash)],
  )
  assert_eq(changed.rows_affected, 1L)
  let diff = MigrationEngine::new().generate_migration_diff(
    @computations.new_controller(schema, db),
  )
  let told = []
  for change in diff.changes {
    if !(change is Computation(change_type=Unchanged, ..)) {
      told.push(change_key(change))
    }
  }
  for item in diff.required_decisions {
    told.push("asks \{requirement_key(item)}")
  }
  if diff.from_model_hash != diff.to_model_hash {
    told.push("another hash")
  }
  let is_accepted = try {
    let _ = MigrationEngine::new().setup(
      @computations.new_controller(schema, db),
    )
    true
  } catch {
    _ => false
  }
  if !is_accepted {
    told.push("setup refuses")
  }
  db.close()
  told
}

///|
async test "the manifest an earlier version wrote for the same declarations tells of no change" {
  assert_eq(olm_told(olm_older_manifest, olm_schema(false)), [])
  // The same numbers written in another way, and the keys in another order.
  assert_eq(olm_told(olm_older_manifest, olm_schema(true)), [])
  // One number is the next one.
  let next = (9007199254740994.0, "9007199254740994", "9007199254740994.0")
  let told = olm_told(olm_older_manifest, olm_schema(false, big=next))
  assert_true(told.contains("another hash"))
  assert_true(told.length() > 5)
}
