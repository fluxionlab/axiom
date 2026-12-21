// The natural-key upsert of the row-insert entry on a key that already exists:
// the values the entry resolves for a new row (here a state machine's initial
// state and version) are insert-only. A computation reaches this branch only
// when two transactions insert the same new key concurrently, so the branch is
// exercised here directly.

///|
fn riw_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn riw_schema() -> @core.Schema raise @core.SchemaError {
  let slot = @core.Entity::new(
    "Slot",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("title"),
      @core.Property::string("status"),
      @core.Property::int("version"),
    ],
    constraints=[@core.UniqueConstraint::new("uq_riw_slot_code", ["code"])],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "riw_mod",
      entities=[slot],
      interactions=[
        @core.Interaction::public(
          name="CloseSlot",
          action=@core.Action::new(
            "closeSlot",
            kind=@core.ActionKind::Custom("closeSlot"),
          ),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "record_id",
                @core.PayloadItemType::Scalar(@core.ScalarType::String),
                required=true,
              ),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("riw_slot_rsm"),
          target=@core.BindingTarget::Properties(record="Slot", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("version"),
              states=[
                @core.StateNodeSpec::new("open"),
                @core.StateNodeSpec::new("closed"),
              ],
              initial_state="open",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="open",
                  next="closed",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.record_id",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::Eq(Json::string("CloseSlot")),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn riw_row(r : @storage.Record) -> String {
  let show = fn(k : String) {
    match r.get(k) {
      None | Some(@driver.SqlValue::Null) => "NULL"
      Some(@driver.SqlValue::Text(s)) => s
      Some(@driver.SqlValue::Int(i)) => i.to_string()
      Some(_) => "<other>"
    }
  }
  [show("code"), show("title"), show("status"), show("version")].join(":")
}

///|
fn riw_outcome(o : @storage.UpsertOutcome) -> String {
  match o {
    @storage.UpsertOutcome::Inserted(r) => "Inserted(" + riw_row(r) + ")"
    @storage.UpsertOutcome::Updated(r) => "Updated(" + riw_row(r) + ")"
    @storage.UpsertOutcome::Unchanged(r) => "Unchanged(" + riw_row(r) + ")"
  }
}

///|
async fn riw_run(drv : &@driver.DatabaseDriver) -> Unit {
  let storage = @storage.ERStorage::new(riw_schema(), drv.dialect())
  storage.setup(drv)
  let upsert = async fn(title : String) -> String {
    @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      let out = upsert_entity_row_by_key_in_tx(
        storage,
        tx,
        "Slot",
        ["code"],
        Map([("code", riw_text("a")), ("title", riw_text(title))]),
        [],
        0L,
      )
      riw_outcome(out)
    })
  }
  // A new key is inserted with the initial state and version.
  assert_eq(upsert("first"), "Inserted(a:first:open:0)")
  // The row moves on, as the state machine would move it.
  let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
    storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      "Slot",
      @storage.MatchExp::Eq("code", riw_text("a")),
      Map([
        ("status", riw_text("closed")),
        ("version", @driver.SqlValue::Int(1L)),
      ]),
      [],
    )
  })
  // On the existing key only the caller's fields are written.
  assert_eq(upsert("second"), "Updated(a:second:closed:1)")
  assert_eq(upsert("second"), "Unchanged(a:second:closed:1)")
}

///|
async test "row-insert entry: natural-key upsert on an existing key leaves the state machine columns unchanged (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  riw_run(drv)
  drv.close()
}

///|
async test "row-insert entry: natural-key upsert on an existing key leaves the state machine columns unchanged (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("riw", async fn(pg) { riw_run(pg) })
}
