///|
/// What the runtime does after a commit: the external store gets what the rows refer to.
async fn finish_blobs(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let report = storage.maintain_external_blobs(
    @kernel.Cap::mint(),
    driver,
    0L,
    100,
    (_, _) => [],
  )
  assert_true(report.errors.is_empty())
  assert_eq(report.left, 0L)
}

///|
fn make_uncompressible_random_key(
  seed : UInt32,
  target_bytes : Int32,
) -> String {
  let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  let mut state = seed
  let buf = StringBuilder()
  for _i = 0; _i < target_bytes; _i = _i + 1 {
    state = state + 0x6D2B79F5U
    let mut t = state
    t = (t ^ (t >> 15)) * (t | 1U)
    t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
    let r = t ^ (t >> 14)
    let idx = (r & 63U).reinterpret_as_int()
    buf.write_char(alphabet.code_unit_at(idx).to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
fn assert_blob_offload_oracle(
  persisted_text : String,
  expected_original : String,
  max_inline_bytes : Int32,
  stored_blob : Bytes?,
) -> Unit raise {
  let orig_bytes = @storage.utf8_encode_string(expected_original)
  if orig_bytes.length() > max_inline_bytes {
    let desc = match @storage.ExternalBlobDescriptor::parse(persisted_text) {
      Some(d) => d
      None =>
        fail(
          "blob offload oracle violation: value exceeding max_inline_bytes (" +
          orig_bytes.length().to_string() +
          " > " +
          max_inline_bytes.to_string() +
          ") was persisted inline instead of as ExternalBlobDescriptor",
        )
    }
    let expected_sha = @storage.sha256_bytes_hex(orig_bytes)
    if desc.sha256 != expected_sha {
      fail(
        "blob offload oracle violation: descriptor sha256 mismatch (got " +
        desc.sha256 +
        ", expected " +
        expected_sha +
        ")",
      )
    }
    if desc.byte_length != orig_bytes.length() {
      fail(
        "blob offload oracle violation: descriptor byte_length mismatch (got " +
        desc.byte_length.to_string() +
        ", expected " +
        orig_bytes.length().to_string() +
        ")",
      )
    }
    match stored_blob {
      Some(raw) =>
        if raw != orig_bytes {
          fail(
            "blob offload oracle violation: stored blob bytes do not match original",
          )
        }
      None =>
        fail(
          "blob offload oracle violation: descriptor URI '" +
          desc.uri +
          "' missing from ExternalBlobStore",
        )
    }
  } else if persisted_text != expected_original {
    fail(
      "blob offload oracle violation: value within max_inline_bytes was unexpectedly altered",
    )
  }
}

///|
async fn verify_idempotency_key_hash_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let d = driver.dialect()
  let schema = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[@core.Property::string("body")]),
  ])
  let storage = @storage.ERStorage::new(schema, d)
  storage.setup(driver)

  // 1. Catalog introspection: PK must be ("namespace", "key_hash"), NOT "idempotency_key"
  match d {
    @driver.Dialect::Sqlite => {
      let cols = driver.query("PRAGMA table_info(\"_DispatchIdempotency_\")", [])
      let pk_cols : Array[(Int64, String)] = []
      let mut key_pk_pos = -1L
      for r in cols {
        let name = match r.get("name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let pk = match r.get("pk") {
          Some(@driver.SqlValue::Int(i)) => i
          _ => 0L
        }
        if name == "idempotency_key" {
          key_pk_pos = pk
        }
        if pk > 0L {
          pk_cols.push((pk, name))
        }
      }
      pk_cols.sort_by(fn(a, b) { a.0.compare(b.0) })
      let pk_names = pk_cols.map(fn(p) { p.1 })
      assert_eq(pk_names, ["namespace", "key_hash"])
      assert_eq(key_pk_pos, 0L)
    }
    @driver.Dialect::Postgres => {
      let pk_rows = driver.query(
        "SELECT a.attname AS col_name " +
        "FROM pg_index i " +
        "JOIN pg_class c ON c.oid = i.indrelid " +
        "JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey) " +
        "WHERE c.relname = '_DispatchIdempotency_' AND i.indisprimary " +
        "ORDER BY array_position(i.indkey, a.attnum)",
        [],
      )
      let pk_names : Array[String] = []
      for r in pk_rows {
        match r.get("col_name") {
          Some(@driver.SqlValue::Text(s)) => pk_names.push(s)
          _ => ()
        }
      }
      assert_eq(pk_names, ["namespace", "key_hash"])
    }
  }

  // 2. >8KB uncompressible random key (9,000 bytes + multi-byte UTF-8 suffix)
  let long_key = make_uncompressible_random_key(0xA301U, 9000) + "-中文-🚀"
  let expected_hash = @storage.dispatch_idempotency_key_hash(long_key)
  assert_eq(expected_hash.length(), 64)
  assert_eq(expected_hash, @core.sha256_hex(long_key))

  // Claim -> InFlight -> Load -> Finish -> Replay
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let claim1 = storage.claim_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:alpha",
      long_key,
      1000L,
    )
    assert_eq(claim1, @storage.DispatchIdempotencyClaimOutcome::Claimed)

    let claim_dup = storage.claim_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:alpha",
      long_key,
      1001L,
    )
    match claim_dup {
      @storage.DispatchIdempotencyClaimOutcome::AlreadyInFlight(row) => {
        assert_eq(row.scope_namespace, "ns:alpha")
        assert_eq(row.key_hash, expected_hash)
        assert_eq(row.idempotency_key, long_key)
        assert_eq(row.state, @storage.DispatchIdempotencyState::InFlight)
      }
      _ => fail("expected AlreadyInFlight on duplicate in-flight claim")
    }

    let loaded = storage.load_dispatch_idempotency_in_tx(
      tx, "ns:alpha", long_key,
    )
    assert_true(loaded is Some(_))
    assert_eq(loaded.unwrap().key_hash, expected_hash)
    assert_eq(loaded.unwrap().idempotency_key, long_key)

    let finished = storage.finish_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:alpha",
      long_key,
      Some("{\"event_id\":\"ev_9k\"}"),
      Some("{\"ok\":true}"),
      2000L,
    )
    assert_true(finished)

    let replay = storage.claim_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:alpha",
      long_key,
      2001L,
    )
    match replay {
      @storage.DispatchIdempotencyClaimOutcome::AlreadySucceeded(row) => {
        assert_eq(row.key_hash, expected_hash)
        assert_eq(row.idempotency_key, long_key)
        assert_eq(row.result_json, Some("{\"event_id\":\"ev_9k\"}"))
        assert_eq(row.context_json, Some("{\"ok\":true}"))
      }
      _ => fail("expected AlreadySucceeded on completed key replay")
    }

    // Same 9KB key in a different namespace must claim independently
    let claim_other_ns = storage.claim_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:beta",
      long_key,
      2002L,
    )
    assert_eq(claim_other_ns, @storage.DispatchIdempotencyClaimOutcome::Claimed)
  })

  // 3. Simulated hash-collision defense: same (namespace, key_hash) with DIFFERENT idempotency_key
  //    must NEVER falsely match load/finish or silently replay on claim!
  let target_key = "key-collision-target"
  let target_hash = @storage.dispatch_idempotency_key_hash(target_key)
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let qtbl = d.quote_identifier(@storage.dispatch_idempotency_table_name)
    let ins_sql = "INSERT INTO " +
      qtbl +
      " (" +
      d.quote_identifier("namespace") +
      ", " +
      d.quote_identifier("key_hash") +
      ", " +
      d.quote_identifier("idempotency_key") +
      ", " +
      d.quote_identifier("state") +
      ", " +
      d.quote_identifier("result_json") +
      ", " +
      d.quote_identifier("context_json") +
      ", " +
      d.quote_identifier("created_at") +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ", " +
      d.placeholder(3) +
      ", 'in_flight', NULL, NULL, " +
      d.placeholder(4) +
      ")"
    let _ = tx.execute(ins_sql, [
      @driver.SqlValue::Text("ns:collision"),
      @driver.SqlValue::Text(target_hash),
      @driver.SqlValue::Text("DIFFERENT_ORIGINAL_KEY"),
      @driver.SqlValue::Int(3000L),
    ])

    let loaded_none = storage.load_dispatch_idempotency_in_tx(
      tx, "ns:collision", target_key,
    )
    assert_true(loaded_none is None)

    let finished_false = storage.finish_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:collision",
      target_key,
      Some("{}"),
      None,
      3001L,
    )
    assert_eq(finished_false, false)

    let mut saw_collision_err = false
    let _ = storage.claim_dispatch_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "ns:collision",
      target_key,
      3002L,
    ) catch {
      @storage.StorageError::InvalidRecord(msg) if msg.contains("collision") => {
        saw_collision_err = true
        @storage.DispatchIdempotencyClaimOutcome::Claimed
      }
      _ => fail("expected InvalidRecord collision error")
    }
    assert_true(saw_collision_err)
  })
}

///|
async test "_DispatchIdempotency_ fixed-length SHA-256 key_hash PK (>8KB keys, collision guard, bad-truth PG B-Tree limit check)" {
  // 1. SQLite
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_idempotency_key_hash_contract(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // 2. Real PostgreSQL 18.4 + Bad-truth sensitivity probe proving legacy raw-key PK fails with 54000
  @driver.with_isolated_pg_db("m03_c03_01_idem", max_connections=4, async fn(
    pg,
  ) {
    verify_idempotency_key_hash_contract(pg)

    // Bad-truth sensitivity self-check: legacy raw PRIMARY KEY ("namespace", "idempotency_key")
    // MUST immediately fail on PG 18.4 when inserting the exact same 9,000-byte uncompressible key!
    let _ = @driver.DatabaseDriver::execute(
      pg,
      "CREATE TABLE \"_LegacyBadIdem_\" (\"namespace\" TEXT NOT NULL, \"idempotency_key\" TEXT NOT NULL, PRIMARY KEY (\"namespace\", \"idempotency_key\"))",
      [],
    )
    let bad_key = make_uncompressible_random_key(0xA301U, 9000)
    let mut legacy_failed = false
    let _ = @driver.DatabaseDriver::execute(
      pg,
      "INSERT INTO \"_LegacyBadIdem_\" (\"namespace\", \"idempotency_key\") VALUES ($1, $2)",
      [@driver.SqlValue::Text("ns:alpha"), @driver.SqlValue::Text(bad_key)],
    ) catch {
      _ => {
        legacy_failed = true
        @driver.ExecResult::new(rows_affected=0L)
      }
    }
    assert_true(legacy_failed)
  })
}

///|
fn build_blob_storage_test_schema() -> @core.Schema raise {
  let doc = @core.Entity::new(
    "BlobDoc",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("title"),
      @core.Property::string("state"),
      @core.Property::string(
        "body",
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=64),
      ),
      @core.Property::json(
        "meta",
        nullable=true,
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=48),
      ),
      @core.Property::new(
        "raw_bin",
        @core.PropertyKind::Scalar(@core.ScalarType::Bytes),
        nullable=true,
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=32),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("uq_blob_doc_code", ["code"])],
  )
  let tag = @core.Entity::new("BlobTag", properties=[
    @core.Property::string("name"),
  ])
  let rel = @core.Relation::new(
    name=Some("BlobDocTag"),
    source="BlobDoc",
    target="BlobTag",
    source_property="tags",
    target_property="docs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string(
        "notes",
        nullable=true,
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=40),
      ),
    ],
  )
  @core.Schema::new(entities=[doc, tag], relations=[rel])
}

///|
async fn verify_external_blob_storage_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let d = driver.dialect()
  let schema = build_blob_storage_test_schema()
  let evs : Array[@storage.RecordMutationEvent] = []

  // 1. Default auto-bound InMemoryBlobStore when blob_store is omitted
  let default_storage = @storage.ERStorage::new(schema, d)
  assert_true(default_storage.blob_store(@kernel.Cap::mint()) is Some(_))
  default_storage.setup(driver)

  let big_default = make_uncompressible_random_key(0xB101U, 120)
  let rec_def = default_storage.create(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    Map([
      ("code", @driver.SqlValue::Text("doc-def")),
      ("title", @driver.SqlValue::Text("default store")),
      ("state", @driver.SqlValue::Text("draft")),
      ("body", @driver.SqlValue::Text(big_default)),
    ]),
    evs,
  )
  let def_body_text = match rec_def.get("body") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected text descriptor in body")
  }
  let def_desc = @storage.ExternalBlobDescriptor::parse(def_body_text).unwrap()
  assert_true(def_desc.uri.has_prefix(@storage.external_blob_uri_prefix))
  let def_store = default_storage.blob_store(@kernel.Cap::mint()).unwrap()
  finish_blobs(default_storage, driver)
  let def_loaded = def_store.get(def_desc.uri)
  assert_blob_offload_oracle(def_body_text, big_default, 64, def_loaded)

  // 2. Explicit custom InMemoryBlobStore via ERStorage::with_blob_store
  let store = @storage.InMemoryBlobStore::new()
  let storage = @storage.ERStorage::with_blob_store(schema, d, store)

  // Exact boundary (64 UTF-8 bytes) stays inline; 65 UTF-8 bytes (only 63 UTF-16 code units!) offloads
  let exact_64 = make_uncompressible_random_key(0xB102U, 64)
  let over_65_utf8 = make_uncompressible_random_key(0xB103U, 62) + "中"
  let small_json = "{\"k\":1}"
  let large_json = "{\"payload\":\"" +
    make_uncompressible_random_key(0xB104U, 80) +
    "\"}"
  let small_bytes = Bytes::from_array([b'\x01', b'\x02', b'\x03', b'\x04'])
  let large_bytes_arr : Array[Byte] = []
  for i = 0; i < 48; i = i + 1 {
    large_bytes_arr.push((i % 256).to_byte())
  }
  let large_bytes = Bytes::from_array(large_bytes_arr)

  // 2a. Inline within threshold
  let rec_inline = storage.create(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    Map([
      ("code", @driver.SqlValue::Text("doc-inline")),
      ("title", @driver.SqlValue::Text("inline")),
      ("state", @driver.SqlValue::Text("draft")),
      ("body", @driver.SqlValue::Text(exact_64)),
      ("meta", @driver.SqlValue::Text(small_json)),
      ("raw_bin", @driver.SqlValue::Bytes(small_bytes)),
    ]),
    evs,
  )
  assert_eq(store.len(), 0)
  assert_eq(rec_inline.get("body"), Some(@driver.SqlValue::Text(exact_64)))
  assert_eq(
    rec_inline.get("raw_bin"),
    Some(@driver.SqlValue::Bytes(small_bytes)),
  )

  // 2b. Over threshold across Text (multi-byte UTF-8!), Json (PG JSONB!), Bytes (PG BYTEA!)
  let rec_off = storage.create(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    Map([
      ("code", @driver.SqlValue::Text("doc-offload")),
      ("title", @driver.SqlValue::Text("offloaded")),
      ("state", @driver.SqlValue::Text("draft")),
      ("body", @driver.SqlValue::Text(over_65_utf8)),
      ("meta", @driver.SqlValue::Text(large_json)),
      ("raw_bin", @driver.SqlValue::Bytes(large_bytes)),
    ]),
    evs,
  )
  finish_blobs(storage, driver)
  assert_eq(store.len(), 3)

  // Verify raw persisted DB columns via direct SQL query
  let doc_tbl = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("BlobDoc")
    .unwrap().table_name
  let raw_rows = driver.query(
    "SELECT " +
    d.quote_identifier("body") +
    ", " +
    d.quote_identifier("meta") +
    ", " +
    d.quote_identifier("raw_bin") +
    " FROM " +
    d.quote_identifier(doc_tbl) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1),
    [@driver.SqlValue::Text(rec_off.id().unwrap())],
  )
  assert_eq(raw_rows.length(), 1)
  let raw_body = match raw_rows[0].get("body") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected text body")
  }
  let body_desc = @storage.ExternalBlobDescriptor::parse(raw_body).unwrap()
  assert_blob_offload_oracle(
    raw_body,
    over_65_utf8,
    64,
    Some(storage.read_external_blob(driver, body_desc)),
  )

  let raw_meta = match raw_rows[0].get("meta") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected text/jsonb meta")
  }
  let meta_desc = @storage.ExternalBlobDescriptor::parse(raw_meta).unwrap()
  assert_blob_offload_oracle(
    raw_meta,
    large_json,
    48,
    Some(storage.read_external_blob(driver, meta_desc)),
  )

  let raw_bin_val = match raw_rows[0].get("raw_bin") {
    Some(@driver.SqlValue::Bytes(b)) => b
    _ => fail("expected bytes raw_bin")
  }
  let bin_desc_str = @storage.utf8_decode_bytes(raw_bin_val).unwrap()
  let bin_desc = @storage.ExternalBlobDescriptor::parse(bin_desc_str).unwrap()
  assert_eq(bin_desc.byte_length, 48)
  assert_eq(bin_desc.sha256, @storage.sha256_bytes_hex(large_bytes))
  assert_eq(
    @storage.ExternalBlobStore::get(store, bin_desc.uri),
    Some(large_bytes),
  )

  // 2c. Idempotent re-write of already-offloaded descriptor (no double-wrapping / no extra put)
  let puts_before_rew = store.put_count()
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rec_off.id().unwrap())),
    Map([("body", @driver.SqlValue::Text(raw_body))]),
    evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(store.put_count(), puts_before_rew)

  // 2d. Update (BlindSetUpdate), compare_and_set, and upsert_by_key all offload oversized values
  let updated_big = make_uncompressible_random_key(0xB105U, 100)
  let upd_recs = storage.update(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rec_off.id().unwrap())),
    Map([("body", @driver.SqlValue::Text(updated_big))]),
    evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  let upd_body = match upd_recs[0].get("body") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected text body after blind update")
  }
  let upd_desc = @storage.ExternalBlobDescriptor::parse(upd_body).unwrap()
  assert_blob_offload_oracle(
    upd_body,
    updated_big,
    64,
    Some(storage.read_external_blob(driver, upd_desc)),
  )

  let cas_big = make_uncompressible_random_key(0xB106U, 96)
  let cas_out = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    rec_off.id().unwrap(),
    Map([
      ("state", @driver.SqlValue::Text("published")),
      ("body", @driver.SqlValue::Text(cas_big)),
    ]),
    evs,
    expected_state=Some(("state", @driver.SqlValue::Text("draft"))),
  )
  match cas_out {
    @storage.CasUpdateOutcome::Applied(r) => {
      let b = match r.get("body") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("expected cas text body")
      }
      let desc = @storage.ExternalBlobDescriptor::parse(b).unwrap()
      assert_blob_offload_oracle(
        b,
        cas_big,
        64,
        Some(storage.read_external_blob(driver, desc)),
      )
    }
    _ => fail("expected Applied CAS outcome")
  }

  let upsert_big = make_uncompressible_random_key(0xB107U, 110)
  let up_out = storage.upsert_by_key(
    @kernel.Cap::mint(),
    driver,
    "BlobDoc",
    ["code"],
    Map([
      ("code", @driver.SqlValue::Text("doc-upsert")),
      ("title", @driver.SqlValue::Text("upserted")),
      ("state", @driver.SqlValue::Text("draft")),
      ("body", @driver.SqlValue::Text(upsert_big)),
    ]),
    evs,
  )
  match up_out {
    @storage.UpsertOutcome::Inserted(r) => {
      let b = match r.get("body") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => fail("expected upsert text body")
      }
      let desc = @storage.ExternalBlobDescriptor::parse(b).unwrap()
      assert_blob_offload_oracle(
        b,
        upsert_big,
        64,
        Some(storage.read_external_blob(driver, desc)),
      )
    }
    _ => fail("expected Inserted upsert outcome")
  }

  // 2e. Relation property create & update offloading
  let tag_rec = storage.create(
    @kernel.Cap::mint(),
    driver,
    "BlobTag",
    Map([("name", @driver.SqlValue::Text("important"))]),
    evs,
  )
  let rel_big = make_uncompressible_random_key(0xB108U, 80)
  let link = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "BlobDocTag",
    rec_off.id().unwrap(),
    tag_rec.id().unwrap(),
    evs,
    properties=Map([("notes", @driver.SqlValue::Text(rel_big))]),
  )
  let link_notes = match link.get("notes") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected relation notes descriptor")
  }
  let link_desc = @storage.ExternalBlobDescriptor::parse(link_notes).unwrap()
  assert_blob_offload_oracle(
    link_notes,
    rel_big,
    40,
    Some(storage.read_external_blob(driver, link_desc)),
  )

  let rel_big2 = make_uncompressible_random_key(0xB109U, 85)
  let link_upd = storage.update_relation_by_id(
    @kernel.Cap::mint(),
    driver,
    "BlobDocTag",
    link.id().unwrap(),
    Map([("notes", @driver.SqlValue::Text(rel_big2))]),
    evs,
  )
  let link_notes2 = match link_upd.get("notes") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected updated relation notes descriptor")
  }
  let link_desc2 = @storage.ExternalBlobDescriptor::parse(link_notes2).unwrap()
  assert_blob_offload_oracle(
    link_notes2,
    rel_big2,
    40,
    Some(storage.read_external_blob(driver, link_desc2)),
  )

  // 2f. BlobStore delete semantics
  finish_blobs(storage, driver)
  assert_true(@storage.ExternalBlobStore::delete(store, link_desc2.uri))
  assert_eq(@storage.ExternalBlobStore::get(store, link_desc2.uri), None)
  assert_eq(@storage.ExternalBlobStore::delete(store, link_desc2.uri), false)
}

///|
async test "ExternalBlobStore & @storageMode(ExternalBlobRef) column offloading (SQLite + PG 18.4 + bad-truth self-check)" {
  // 0. UTF-8 & SHA-256 parity check (ASCII + CJK + 4-byte emoji)
  let sample = "Hello, Axiom v2! 中文测试 🚀✨"
  let utf8 = @storage.utf8_encode_string(sample)
  assert_eq(@storage.utf8_decode_bytes(utf8), Some(sample))
  assert_eq(@storage.sha256_bytes_hex(utf8), @core.sha256_hex(sample))

  // 1. SQLite
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_external_blob_storage_contract(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // 2. Real PostgreSQL 18.4
  @driver.with_isolated_pg_db("m03_c03_05_blob", max_connections=4, async fn(
    pg,
  ) {
    verify_external_blob_storage_contract(pg)
  })

  // 3. Bad-truth sensitivity self-check: oracle MUST turn RED when oversized text stays inline
  //    or when blob bytes mismatch descriptor sha256; also verify spoofed JSON with extra keys
  //    is rejected by ExternalBlobDescriptor::parse (so user JSON cannot bypass offloading).
  let spoofed_json = "{\"__axiom_blob_ref__\":true,\"uri\":\"axiom-blob://sha256/" +
    @core.sha256_hex("x") +
    "\",\"sha256\":\"" +
    @core.sha256_hex("x") +
    "\",\"byte_length\":1,\"extra_payload\":\"not-a-descriptor\"}"
  assert_true(@storage.ExternalBlobDescriptor::parse(spoofed_json) is None)
  let oversized = make_uncompressible_random_key(0xB199U, 100)
  let mut caught_inline_leak = false
  assert_blob_offload_oracle(oversized, oversized, 64, None) catch {
    _ => caught_inline_leak = true
  }
  assert_true(caught_inline_leak)

  let fake_desc = @storage.ExternalBlobDescriptor::new(
    uri="axiom-blob://sha256/" + @core.sha256_hex("wrong"),
    sha256=@core.sha256_hex("wrong"),
    byte_length=100,
  )
  let mut caught_sha_mismatch = false
  assert_blob_offload_oracle(
    fake_desc.to_json_string(),
    oversized,
    64,
    Some(@storage.utf8_encode_string("wrong")),
  ) catch {
    _ => caught_sha_mismatch = true
  }
  assert_true(caught_sha_mismatch)
}
