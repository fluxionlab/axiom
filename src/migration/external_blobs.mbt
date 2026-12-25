///|
/// The properties of `manifest` whose contents are kept outside the database: the names of the
/// record and of the property.
fn external_blob_properties(
  manifest : MigrationManifest,
) -> Array[(String, String)] {
  let found : Array[(String, String)] = []
  let add = (record : String, properties : Array[PropertyManifest]) => {
    for property in properties {
      if property.external_blob {
        found.push((record, property.name))
      }
    }
  }
  for entity in manifest.entities {
    add(entity.name, entity.properties)
  }
  for relation in manifest.relations {
    add(relation.name, relation.properties)
  }
  found
}

///|
/// Refuses the model `next` if it no longer has a property as `ExternalBlobRef` whose rows still
/// refer to contents outside the database. Nobody could read them any more, and when such a row is
/// deleted, or a person erased, nothing would tell that the content goes with it.
async fn refuse_references_left_behind_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let still = external_blob_properties(next)
  for property in external_blob_properties(previous) {
    if still.contains(property) {
      continue
    }
    let (record, name) = property
    for stored in previous.storage.records {
      if stored.record_name != record {
        continue
      }
      for attribute in stored.attributes {
        if attribute.name == name &&
          (storage.column_refers_to_external_blobs_in_tx(
            @kernel.Cap::mint(),
            tx,
            attribute.table_name,
            attribute.column_name,
          ) catch {
            err => raise MigrationError::Storage(err)
          }) {
          raise MigrationError::InvalidApprovedDiff(
            message="'\{record}.\{name}' is no longer declared ExternalBlobRef, but rows still refer to contents outside the database in it: with the model that declares it, delete these rows or write another value into them (a larger max_inline_bytes keeps it in the row), and migrate then",
          )
        }
      }
    }
  }
}
