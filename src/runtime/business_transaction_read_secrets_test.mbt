///|
/// The secret values `BusinessTransactionScope` hands to the application through its read
/// methods are redacted from every error that leaves the transaction afterwards: from the
/// transaction body, from a savepoint inside it, and from a transactional audit callback.

///|
fn read_secrets_schema() -> @core.Schema raise @core.SchemaError {
  let secret = fn(name : String) {
    @core.Property::string(
      name,
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    )
  }
  let vault = @core.Entity::new("ReadVault", properties=[
    @core.Property::string("label"),
    secret("token"),
  ])
  let reader = @core.Entity::new("VaultReader", properties=[
    @core.Property::string("name"),
  ])
  let grant = @core.Relation::new(
    name=Some("VaultGrant"),
    source="ReadVault",
    target="VaultReader",
    source_property="readers",
    target_property="vaults",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[secret("pass_phrase")],
  )
  let touch = @core.Interaction::new(
    name="TouchVault",
    action=@core.Action::new("touch_vault", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "read_secrets_mod",
      entities=[vault, reader],
      relations=[grant],
      interactions=[touch],
    ),
  ])
}

///|
fn secret_text(rec : @storage.Record, column : String) -> String {
  match rec.get(column) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => abort("the read did not return the secret column " + column)
  }
}

///|
/// Runs `body` in a business transaction, lets the transaction fail with what `body`
/// returns in the message, and gives back the message the caller of the transaction gets.
async fn message_of_failed_tx(
  ctrl : @runtime.Controller,
  body : async (@runtime.BusinessTransactionScope) -> String,
) -> String {
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="read_secrets"),
      async fn(bt) {
        let told = body(bt)
        raise @runtime.RuntimeError::ActionFailed(
          interaction="read_secrets",
          message="leaked " + told,
        )
      },
    )
    fail("the transaction was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    err => raise err
  }
}

///|
/// A controller with one vault `v1`, one reader `r1` and the grant between them. Its audit
/// callback fails with the text put in the returned `Ref`, once there is one.
async fn open_read_secrets(
  driver : &@driver.DatabaseDriver,
) -> (@runtime.Controller, Ref[String?]) {
  let ctrl = @runtime.Controller::new(read_secrets_schema(), driver)
  ctrl.register_action("TouchVault", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "ReadVault",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("v1")),
      Map([("label", @driver.SqlValue::Text("touched"))]),
    )
  })
  let told_by_audit : Ref[String?] = Ref(None)
  ctrl.register_transactional_audit_callback(
    _actx => {
      match told_by_audit.val {
        Some(told) =>
          raise @runtime.RuntimeError::ActionFailed(
            interaction="audit",
            message="leaked " + told,
          )
        None => ()
      }
    },
    name="read_secrets_audit",
  )
  ctrl.setup()
  let seed = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = seed.create_fact(
    "ReadVault",
    Map([
      ("id", @driver.SqlValue::Text("v1")),
      ("label", @driver.SqlValue::Text("first")),
      ("token", @driver.SqlValue::Text("tok-7f3a91")),
    ]),
  )
  let _ = seed.create_fact(
    "VaultReader",
    Map([
      ("id", @driver.SqlValue::Text("r1")),
      ("name", @driver.SqlValue::Text("ann")),
    ]),
  )
  let _ = seed.create_relation(
    "VaultGrant",
    "v1",
    "r1",
    properties=Map([("pass_phrase", @driver.SqlValue::Text("phrase-55c0de"))]),
  )
  (ctrl, told_by_audit)
}

///|
async fn run_read_secrets_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let (ctrl, told_by_audit) = open_read_secrets(driver)
  let v1 = @storage.MatchExp::Eq("id", @driver.SqlValue::Text("v1"))

  // 1. Every read method that returns rows
  let reads : Array[
    (String, async (@runtime.BusinessTransactionScope) -> String),
  ] = [
    (
      "find_records",
      async fn(bt) { secret_text(bt.find_records("ReadVault")[0], "token") },
    ),
    (
      "find_one",
      async fn(bt) {
        secret_text(bt.find_one("ReadVault", v1).unwrap(), "token")
      },
    ),
    (
      "lock_records",
      async fn(bt) {
        secret_text(
          bt.lock_records([@runtime.LockRecordTarget::new("ReadVault", "v1")])[0],
          "token",
        )
      },
    ),
    (
      "find_relations",
      async fn(bt) {
        secret_text(bt.find_relations("VaultGrant")[0], "pass_phrase")
      },
    ),
    (
      "find_page",
      async fn(bt) {
        let page = bt.find_page(
          "ReadVault",
          page=@storage.PageRequest::Offset(offset=0, limit=5),
        )
        secret_text(page.items[0], "token")
      },
    ),
  ]
  for read in reads {
    let (name, body) = read
    assert_eq(
      (name, message_of_failed_tx(ctrl, body)),
      (name, "leaked [REDACTED]"),
    )
  }

  // 2. A savepoint that fails: its error carries neither a value read inside it nor one read before it
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="read_secrets_savepoint"),
    async fn(bt) {
      let before = secret_text(
        bt.find_relations("VaultGrant")[0],
        "pass_phrase",
      )
      let told = try {
        let _ : Unit = bt.with_savepoint(async fn(sp) {
          let inside = secret_text(
            sp.find_one("ReadVault", v1).unwrap(),
            "token",
          )
          raise @runtime.RuntimeError::ActionFailed(
            interaction="savepoint",
            message="leaked " + before + " and " + inside,
          )
        })
        "the savepoint did not fail"
      } catch {
        @runtime.RuntimeError::ActionFailed(message~, ..) => message
        err => raise err
      }
      assert_eq(told, "leaked [REDACTED] and [REDACTED]")
    },
  )

  // 3. A transactional audit callback that fails with a value the transaction read
  let audit_error = try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="read_secrets_audit"),
      async fn(bt) {
        told_by_audit.val = Some(
          secret_text(bt.find_relations("VaultGrant")[0], "pass_phrase"),
        )
        let _ = bt.dispatch("TouchVault", @runtime.InteractionContext::new())
      },
    )
    "the callback did not fail"
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    err => raise err
  }
  assert_eq(audit_error, "leaked [REDACTED]")
}

///|
async test "secret values a business transaction reads are redacted from the errors it raises (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_read_secrets_suite(db)
  db.close()
}

///|
async test "secret values a business transaction reads are redacted from the errors it raises (PostgreSQL)" {
  @driver.with_isolated_pg_db("bt_read_secrets", async fn(pg) {
    run_read_secrets_suite(pg)
  })
}
