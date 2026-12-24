///|
/// The scheduler scopes a context with a target value and then hands the same
/// value to hooks (`on_async_scheduled`, `on_sync_output_produced`). The owner
/// the context keeps must not share a property array with that value.
async test "computation owner pinning: a context's owner does not grow when the caller's target value grows" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("owner_scope_probe", entities=[
      @core.Entity::new("Acct", properties=[
        @core.Property::string("name"),
        @core.Property::string("note"),
      ]),
    ]),
  ])
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, drv.dialect())
  storage.setup(drv)
  let seen = @driver.with_transaction(@kernel.Cap::mint(), drv, fn(tx) {
    let ctx = ComputationContext::new(
      @kernel.Cap::mint(),
      storage~,
      tx~,
      now_ms=0L,
    )
    let target = ComputationTarget::Properties(record="Acct", properties=[
      "name",
    ])
    let scoped = ctx.with_owner_scope(Some({ id: "acct_name", target, }))
    match target {
      ComputationTarget::Properties(properties~, ..) => properties.push("note")
      _ => ()
    }
    match scoped.active_owner {
      Some(owner) => owner.target.source_key()
      None => "none"
    }
  })
  drv.close()
  assert_eq(seen, "properties:Acct.[name]")
}
