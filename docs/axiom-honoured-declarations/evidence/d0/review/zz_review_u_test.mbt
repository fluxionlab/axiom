///|
/// Review probe U: does `upsert_by_key_in_tx` overwrite caller-supplied keys on the
/// conflict branch, while storage-applied `Literal` defaults stay insert-only?
fn ru_schema(with_rsm : Bool) -> @core.Schema raise @core.SchemaError {
  let src = @core.Entity::new("SrcLog", properties=[
    @core.Property::string("msg"),
    @core.Property::int("level"),
  ])
  let view = @core.Entity::new("ViewLog", properties=[
    @core.Property::string("msg"),
    @core.Property::int("level"),
    @core.Property::int(
      "first_seen",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
    @core.Property::int(
      "lit",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(7.0))),
    ),
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
  ])
  let publish = @core.Interaction::public(
    name="PublishView",
    action=@core.Action::new(
      "publishView",
      kind=@core.ActionKind::Custom("publish"),
    ),
    payload=Some(@core.Payload::new([zp_string_item("view_id")])),
  )
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("published"),
    ],
    initial_state="draft",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="published",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.view_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::Eq(Json::string("PublishView")),
          ),
        ),
      ),
    ],
  )
  let bindings : Array[@core.ComputationBinding] = [
    @core.ComputationBinding::new(
      id=Some("ru_view_projection"),
      target=@core.BindingTarget::Entity("ViewLog"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="SrcLog",
          key_properties=["msg"],
          callback_name="ru_project",
        ),
      ),
    ),
  ]
  if with_rsm {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("ru_view_rsm"),
        target=@core.BindingTarget::Properties(record="ViewLog", properties=[
          "status", "version",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ru_mod",
      entities=[src, view],
      interactions=[publish],
      computation_bindings=bindings,
    ),
  ])
}

///|
async test "review probe U: upsert_by_key conflict branch vs caller-supplied keys" {
  let label = "REVIEW U:"
  let cols = ["id", "msg", "level", "first_seen", "lit", "status", "version"]
  for with_rsm in [false, true] {
    let tag = label + "[with_rsm=" + with_rsm.to_string() + "]"
    let schema = ru_schema(with_rsm) catch {
      err => {
        println(tag + " Schema::compile REJECTED: " + @debug.to_string(err))
        continue
      }
    }
    println(
      tag +
      " Schema::compile ACCEPTED; is_derived_entity(ViewLog)=" +
      schema.is_derived_entity("ViewLog").to_string() +
      " derived_fields=" +
      @debug.to_string(schema.derived_fields()),
    )
    let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let ctrl = @runtime.Controller::new(schema, drv, clock~)
    ctrl.setup()
    let upsert = async fn(
      step : String,
      fields : Map[String, @driver.SqlValue],
    ) -> Unit {
      let _ = @driver.with_transaction(
        drv,
        isolation=@driver.IsolationLevel::ReadCommitted,
        async fn(tx) {
          let evs : Array[@storage.RecordMutationEvent] = []
          let outcome = ctrl.storage.upsert_by_key_in_tx(
            tx,
            "ViewLog",
            ["msg"],
            fields,
            evs,
          )
          let kind = match outcome {
            @storage.UpsertOutcome::Inserted(_) => "Inserted"
            @storage.UpsertOutcome::Updated(_) => "Updated"
            @storage.UpsertOutcome::Unchanged(_) => "Unchanged"
          }
          println(
            tag + " " + step + " -> " + kind + " events=" + zp_event_names(evs),
          )
          ()
        },
      ) catch {
        err => println(tag + " " + step + " ERROR: " + @debug.to_string(err))
      }
      let _ = zp_all(ctrl, "ViewLog", cols, tag + " after " + step + ":")
    }
    // 1. Insert: caller omits first_seen / lit / status / version.
    upsert(
      "step1 insert {msg,level=1}",
      Map([("msg", zp_text("a")), ("level", @driver.SqlValue::Int(1L))]),
    )
    // 2. Insert-time shape a runtime entry would produce by resolving the clock
    //    default and materialising RSM initial values BEFORE calling storage.
    upsert(
      "step2 seed existing row state {first_seen=100,status=published,version=3}",
      Map([
        ("msg", zp_text("a")),
        ("level", @driver.SqlValue::Int(1L)),
        ("first_seen", @driver.SqlValue::Int(100L)),
        ("lit", @driver.SqlValue::Int(9L)),
        ("status", zp_text("published")),
        ("version", @driver.SqlValue::Int(3L)),
      ]),
    )
    // 3. Re-projection of the same key with pre-resolved defaults in `fields`.
    upsert(
      "step3 re-upsert with pre-resolved {first_seen=200,status=draft,version=0}",
      Map([
        ("msg", zp_text("a")),
        ("level", @driver.SqlValue::Int(2L)),
        ("first_seen", @driver.SqlValue::Int(200L)),
        ("status", zp_text("draft")),
        ("version", @driver.SqlValue::Int(0L)),
      ]),
    )
    // 4. Re-projection with those keys absent (what storage-side Literal defaults do).
    upsert(
      "step4 re-upsert {msg,level=3} only",
      Map([("msg", zp_text("a")), ("level", @driver.SqlValue::Int(3L))]),
    )
    @driver.DatabaseDriver::close(drv)
  }
}
