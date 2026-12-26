// An installation makes its tables one after the other, and may be interrupted between any two.
// What is written down before the first tells those it made from those of somebody else.

///|
/// Under which `_MigrationOpLog_` has the tables an installation that has not finished makes.
let installation_id : String = "installation"

///|
/// Kept by a transaction on PostgreSQL that begins or ends an installation. SQLite has one writer.
/// Of an application that is not in `public` it is another one, by `@own_schema.own_lock_key`.
let installation_lock_key : Int64 = 6052718849316157L

///|
/// By the tables, so that a computation that has failed can be put right and the installation gone
/// on with.
fn installation_op_key(declared : MigrationManifest) -> String {
  "tables:" + sha256_canonical_json(storage_manifest_to_json(declared.storage))
}

///|
async fn lock_installations_in_tx(
  tx : &@driver.TransactionConn,
) -> Unit raise @driver.DriverError {
  if tx.dialect() is Postgres {
    let key = @own_schema.own_lock_key(
      (sql, params) => tx.query(sql, params),
      installation_lock_key,
    )
    let _ = tx.query("SELECT pg_advisory_xact_lock(\{key})", [])
  }
}

///|
/// The tables of the installation that has begun here and has not finished. There is a manifest
/// once it has.
async fn installation_begun_in_tx(
  tx : &@driver.TransactionConn,
) -> String? raise @driver.DriverError {
  let d = tx.dialect()
  let query = (sql, params) => tx.query(sql, params)
  if @unfinished_run.count_there(d, query, [migration_op_log_table_name]) == 0 {
    return None
  }
  let rows = tx.query(
    "SELECT \"op_key\" FROM \{d.quote_identifier(migration_op_log_table_name)} WHERE \"migration_id\" = \{d.placeholder(1)}",
    [Text(installation_id)],
  )
  if rows is [row, ..] && row.get_at(0) is Some(Text(op_key)) {
    Some(op_key)
  } else {
    None
  }
}

///|
async fn has_manifest_in_tx(
  tx : &@driver.TransactionConn,
) -> Bool raise @driver.DriverError {
  let d = tx.dialect()
  let query = (sql, params) => tx.query(sql, params)
  @unfinished_run.count_there(d, query, [migration_manifest_table_name]) > 0 &&
  @unfinished_run.model_hash_there(d, query) is Some(_)
}

///|
/// Whether tables may be made here for `declared`, before the first is: none of them is there, or
/// they are those of an installation that was interrupted, or of one beside this. `false` if a
/// manifest is there by now.
async fn begin_installation(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  declared : MigrationManifest,
  now_ms : Int64,
) -> Bool raise MigrationError {
  let mine = installation_op_key(declared)
  let wanted : Array[(String, String)] = declared.storage.tables.map(table => {
    let whose = if table.kind == "entity" { "entity" } else { "relation" }
    (
      table.table_name,
      "the \{whose} \{table.record_names.map(r => "'\{r}'").join(", ")}",
    )
  })
  for
    table in framework_tables_of(
      storage,
      beside_others=is_beside_others(driver),
    ) {
    // What the ids are counted in tells of no installation, and is left where tables are dropped.
    if table.name != @storage.postgres_id_sequence_name {
      wanted.push((table.name, "the framework"))
    }
  }
  with_migration_tx(driver, ReadCommitted, "installation", async fn(tx) {
    lock_installations_in_tx(tx)
    if has_manifest_in_tx(tx) {
      return false
    }
    match installation_begun_in_tx(tx) {
      Some(begun) if begun == mine => return true
      Some(_) =>
        raise MigrationError::InstallFailed(
          phase="installation",
          message="An installation of a model with other tables has begun here and has not finished. Install that model, or drop the tables it has made and '\{migration_op_log_table_name}'",
        )
      None => ()
    }
    let present = live_object_kinds(tx.dialect(), (sql, params) => {
      tx.query(sql, params)
    })
    let taken = wanted.filter_map(table => {
      let (name, whose) = table
      if present.get(@core.table_name_key(name)) is Some((there, kind)) {
        Some(
          "the \{kind} '\{there}', where the table '\{name}' of \{whose} would be",
        )
      } else {
        None
      }
    })
    if !taken.is_empty() {
      raise MigrationError::Storage(
        Unsupported(
          "The model cannot be installed: the database already has \{taken.join("; ")}, and nothing says that an installation of this model made it. Rename or drop what is there, or install into another database; to take the tables over as they are, record them with create_migration_baseline",
        ),
      )
    }
    let _ = tx.execute(compile_op_log_table_ddl(tx.dialect()), [])
    mark_migration_op_complete_in_tx(tx, installation_id, mine, now_ms)
    true
  })
}

///|
/// Writes down in one that `declared` is what the database has now and that no installation has
/// begun. `false`, and nothing is written, if another model has been installed meanwhile.
async fn end_installation(
  driver : &@driver.DatabaseDriver,
  declared : MigrationManifest,
  now_ms : Int64,
) -> Bool raise MigrationError {
  with_migration_tx(driver, ReadCommitted, "manifest", async fn(tx) {
    lock_installations_in_tx(tx)
    let d = tx.dialect()
    if has_manifest_in_tx(tx) &&
      @unfinished_run.model_hash_there(d, (sql, params) => tx.query(sql, params)) !=
      Some(declared.model_hash) {
      return false
    }
    refuse_manifest_beside_unfinished_run_in_tx(tx)
    save_migration_manifest_in_tx(tx, declared, now_ms)
    if installation_begun_in_tx(tx) is Some(_) {
      let _ = tx.execute(
        "DELETE FROM \{d.quote_identifier(migration_op_log_table_name)} WHERE \"migration_id\" = \{d.placeholder(1)}",
        [Text(installation_id)],
      )
    }
    true
  })
}

///|
/// Tables that an installation has made and not gone on from hold nothing the computations begin
/// with, which no manifest would say.
async fn refuse_baseline_of_an_installation(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  with_migration_tx(driver, ReadCommitted, "installation", async fn(tx) {
    if !has_manifest_in_tx(tx) && installation_begun_in_tx(tx) is Some(_) {
      raise MigrationError::InstallFailed(
        phase="installation",
        message="An installation has begun here and has not finished, so what its computations begin with may not be there. Run setup with install=true again, and record no baseline",
      )
    }
  })
}
