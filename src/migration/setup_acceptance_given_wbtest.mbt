// The hashes `setup` accepts are those it was given. The application may change
// its own array while the manifest of the database is being read; that neither
// lets a database in that was not accepted nor keeps one out that was.
// Uses the driver of `given_values_changed_later_wbtest.mbt`.
// Every case runs on SQLite and on PostgreSQL.

///|
async test "hashes changed after setup was given them do not change what it accepts" {
  let schema = fn(properties : Array[String]) -> @core.Schema raise Error {
    @core.Schema::compile([
      @core.SchemaModule::new("sag", entities=[
        @core.Entity::new(
          "Row",
          properties=properties.map(p => {
            @core.Property::string(p, nullable=true)
          }),
        ),
      ]),
    ])
  }
  let code = schema(["name"])
  let database = schema(["name", "note"])
  let engine = MigrationEngine::new()
  let accepted = engine.build_manifest(database).model_hash
  let actual : Array[String] = []
  iskm_on_both("sag_setup", async fn(inner) {
    let _ = engine.setup(
      @computations.new_controller(database, inner),
      options=SetupMigrationOptions::install(),
    )
    for
      given in [
        (
          "given, then cleared",
          accepted,
          (hashes : Array[String]) => hashes.clear(),
        ),
        (
          "not given, then added",
          "other",
          (hashes : Array[String]) => hashes.push(accepted),
        ),
      ] {
      let (name, hash, change) = given
      let later = GclLater::new()
      let driver : GclDriver = { inner, later, }
      let hashes = [hash]
      later.change = Some(() => change(hashes))
      let outcome = try {
        let result = engine.setup(
          @computations.new_controller(code, driver),
          options=SetupMigrationOptions::attach(accept_model_hashes=hashes),
        )
        @debug.to_string(result.mode)
      } catch {
        ManifestMismatch(accept_model_hashes~, ..) =>
          "mismatch, accepted were the ones given: \{accept_model_hashes == [hash]}"
        err => @debug.to_string(err)
      }
      let changed = if later.change is None { "" } else { "NOT CHANGED " }
      actual.push("\{name}: \{changed}\{outcome}")
    }
  })
  let wanted =
    #|given, then cleared: Some(Accepted)
    #|not given, then added: mismatch, accepted were the ones given: true
  assert_eq(actual.join("\n"), "\{wanted}\n\{wanted}")
}
