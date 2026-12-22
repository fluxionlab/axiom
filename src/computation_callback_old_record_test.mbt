// The record an update replaced is part of the event a callback gets: like the
// rest of the event, each call has its own copy of it, so what one callback
// does to it is not seen by the next one.
//
// Helpers of `computation_write_events_test.mbt`.

///|
/// `Trig(note)` is updated once, from `before` to `after`. Two callbacks of the
/// computation of `Item.phase` run for it; each notes the old and the new note
/// it is given and then changes every part of the event.
async fn cwe_old_record_run(
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_old_record",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("note")]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("phase", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("phase"),
          target=@core.BindingTarget::Property(record="Item", property="phase"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="phase", event_deps=[
              @core.EventDepSpec::new(
                "trig_update",
                "Trig",
                mutation_type=@core.MutationEventKind::Update,
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let log : Array[String] = []
  let note = fn(who : String, ev : @storage.RecordMutationEvent) {
    let read = fn(rec : @storage.Record?) -> String {
      rec
      .bind(fn(r) { r.get("note") })
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("none")
    }
    log.push(who + " " + read(ev.old_record) + ">" + read(ev.record))
    cwe_tamper_event(ev)
  }
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "phase",
    @computations.CustomComputationHandlers::new(
      resolve_target_ids=Some(async fn(
        ctx,
        ev,
      ) -> Array[String] raise @runtime.RuntimeError {
        note("resolve", ev)
        ctx.find_records("Item").map(fn(r) { r.id().unwrap_or("") })
      }),
      apply_event=Some(fn(_ctx, ev, _hid, _last) {
        note("apply", ev)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Item", Map([]))
  let _ = tw.create_fact("Trig", Map([("note", cwe_text("before"))]))
  let _ = tw.update_fact(
    "Trig",
    @storage.MatchExp::All,
    Map([("note", cwe_text("after"))]),
  )
  log.join(", ")
}

///|
async test "computation callback event: each callback gets its own copy of the record an update replaced" {
  cwe_on_both(
    "cb_old_record", "resolve before>after, apply before>after", cwe_old_record_run,
  )
}
