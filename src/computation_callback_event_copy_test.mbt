// A built-in computation may call several application callbacks for one event,
// and one callback for several target rows. Each call gets its own copy of the
// event: what one call does to it is not seen by the next one, nor by the
// computation between them.
//
// Every callback here notes whether the event it is given is as storage
// reported it, then changes it. Helpers of `computation_write_events_test.mbt`.

///|
fn cwe_note_event(
  log : Array[String],
  who : String,
  ev : @storage.RecordMutationEvent,
) -> Unit {
  let real = !ev.changed_keys.contains("tampered") &&
    cwe_field(ev, "note") == "real"
  log.push(who + (if real { "" } else { "(changed)" }))
  cwe_tamper_event(ev)
}

///|
/// Facts `Trig(mode, note)` and two `Item` rows; `binding` computes the columns
/// of `Item` or the global `total` from `Trig`. One `Trig` row is created;
/// returns the calls made for it, in order.
async fn cwe_callback_run(
  driver : &@driver.DatabaseDriver,
  binding : @core.ComputationBinding,
  cbs : @computations.ComputationCallbacks,
  log : Array[String],
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_callback",
      entities=[
        @core.Entity::new("Trig", properties=[
          @core.Property::string("mode"),
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("name"),
          @core.Property::string("phase", nullable=true),
          @core.Property::string("remark", nullable=true),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      computation_bindings=[binding],
    ),
  ])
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
  let _ = tw.create_fact("Item", Map([("name", cwe_text("a"))]))
  let _ = tw.create_fact("Item", Map([("name", cwe_text("b"))]))
  log.clear()
  let _ = tw.create_fact(
    "Trig",
    Map([("mode", cwe_text("go")), ("note", cwe_text("real"))]),
  )
  log.join(" ")
}

///|
async fn cwe_item_ids(
  ctx : @runtime.ComputationContext,
) -> Array[String] raise @runtime.RuntimeError {
  ctx.find_records("Item").map(fn(r) { r.id().unwrap_or("") })
}

///|
let cwe_phase_target : @core.BindingTarget = @core.BindingTarget::Property(
  record="Item",
  property="phase",
)

///|
fn cwe_trig_created() -> Array[@core.EventDepSpec] {
  [
    @core.EventDepSpec::new(
      "trig_create",
      "Trig",
      mutation_type=@core.MutationEventKind::Create,
    ),
  ]
}

///|
fn cwe_trig_data() -> Array[@core.DataDepSpec] {
  [
    @core.DataDepSpec::new(
      "trig",
      @core.DataDepKind::RecordDep(
        record_name="Trig",
        attribute_query=["mode", "note"],
        match_exp=None,
      ),
    ),
  ]
}

///|
async test "computation callback event: the callbacks of a data-based custom computation each get the event as reported" {
  cwe_on_both("cb_custom_data", "plan resolve plan compute plan compute", async fn(
    driver,
  ) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "phase",
      @computations.CustomComputationHandlers::new(
        plan_incremental=Some(fn(ev) {
          cwe_note_event(log, "plan", ev)
          @runtime.IncrementalPlan::Incremental([], false)
        }),
        resolve_target_ids=Some(async fn(
          ctx,
          ev,
        ) -> Array[String] raise @runtime.RuntimeError {
          cwe_note_event(log, "resolve", ev)
          cwe_item_ids(ctx)
        }),
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        compute_incremental=Some(fn(_ctx, ev, _hid, _last, _deps) {
          cwe_note_event(log, "compute", ev)
          @runtime.ComputationOutput::Skip
        }),
      ),
    )
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("phase"),
        target=cwe_phase_target,
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="phase",
            data_deps=cwe_trig_data(),
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}

///|
async test "computation callback event: the callbacks of an event-based custom computation each get the event as reported" {
  cwe_on_both("cb_custom_event", "resolve apply apply", async fn(driver) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "phase",
      @computations.CustomComputationHandlers::new(
        resolve_target_ids=Some(async fn(
          ctx,
          ev,
        ) -> Array[String] raise @runtime.RuntimeError {
          cwe_note_event(log, "resolve", ev)
          cwe_item_ids(ctx)
        }),
        apply_event=Some(fn(_ctx, ev, _hid, _cur) {
          cwe_note_event(log, "apply", ev)
          @runtime.ComputationOutput::Skip
        }),
      ),
    )
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("phase"),
        target=cwe_phase_target,
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="phase",
            event_deps=cwe_trig_created(),
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}

///|
async test "computation callback event: the callbacks of a global dictionary computation each get the event as reported" {
  cwe_on_both("cb_dictionary", "plan plan compute", async fn(driver) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_dictionary_compute("total", fn(_ctx, _deps) { cwe_int(0L) })
    cbs.register_dictionary_incremental(
      "total",
      fn(_ctx, ev, _last, _deps) {
        cwe_note_event(log, "compute", ev)
        @runtime.ComputationOutput::Skip
      },
      plan_fn=Some(fn(ev) {
        cwe_note_event(log, "plan", ev)
        @runtime.IncrementalPlan::Incremental([], false)
      }),
    )
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("total"),
        target=@core.BindingTarget::Global("total"),
        spec=@core.ComputationSpec::RealDictionary(
          @core.DictionaryComputationSpec::new(
            dictionary_name="total",
            callback_name="total",
            data_deps=cwe_trig_data(),
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}

///|
async test "computation callback event: the callbacks of a state machine each get the event as reported" {
  cwe_on_both("cb_state", "target target value target value", async fn(driver) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_state_target("phase_target", async fn(
      ctx,
      ev,
    ) -> Array[String] raise @runtime.RuntimeError {
      cwe_note_event(log, "target", ev)
      cwe_item_ids(ctx)
    })
    cbs.register_state_value("phase_done", fn(_prev, ev) {
      if ev is Some(e) {
        cwe_note_event(log, "value", e)
      }
      cwe_text("done")
    })
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("phase"),
        target=cwe_phase_target,
        spec=@core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("new"),
              @core.StateNodeSpec::new(
                "done",
                compute_value_name=Some("phase_done"),
              ),
            ],
            initial_state="new",
            transfers=[
              @core.StateTransferSpec::new(
                current="new",
                next="done",
                trigger_record="Trig",
                target_id_path="mode",
                compute_target_name=Some("phase_target"),
              ),
            ],
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}

///|
async test "computation callback event: the callbacks of a record state machine each get the event as reported" {
  cwe_on_both("cb_record_state", "target value patch value patch", async fn(
    driver,
  ) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_state_target("phase_target", async fn(
      ctx,
      ev,
    ) -> Array[String] raise @runtime.RuntimeError {
      cwe_note_event(log, "target", ev)
      cwe_item_ids(ctx)
    })
    cbs.register_state_value("phase_done", fn(_prev, ev) {
      if ev is Some(e) {
        cwe_note_event(log, "value", e)
      }
      cwe_text("done")
    })
    cbs.register_record_state_patch("phase_patch", fn(_ctx, _host, ev) {
      cwe_note_event(log, "patch", ev)
      Map([("remark", cwe_text("patched"))])
    })
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("phase"),
        target=@core.BindingTarget::Properties(record="Item", properties=[
          "phase", "remark",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="phase",
            owned_properties=["remark"],
            states=[
              @core.StateNodeSpec::new("new"),
              @core.StateNodeSpec::new(
                "done",
                compute_value_name=Some("phase_done"),
              ),
            ],
            initial_state="new",
            transfers=[
              @core.RecordStateTransferSpec::new(
                current="new",
                next="done",
                trigger_record="Trig",
                target_id_path="mode",
                compute_target_name=Some("phase_target"),
                compute_patch_name=Some("phase_patch"),
              ),
            ],
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}

///|
async test "computation callback event: the callbacks of an event-track transform each get the event as reported" {
  cwe_on_both("cb_transform", "target value value", async fn(driver) {
    let log : Array[String] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_event_target("phase", async fn(
      ctx,
      ev,
    ) -> Array[String] raise @runtime.RuntimeError {
      cwe_note_event(log, "target", ev)
      cwe_item_ids(ctx)
    })
    cbs.register_transform_event_property("phase", fn(_ctx, ev, _hid, _cur) {
      cwe_note_event(log, "value", ev)
      None
    })
    cwe_callback_run(
      driver,
      @core.ComputationBinding::new(
        id=Some("phase"),
        target=cwe_phase_target,
        spec=@core.ComputationSpec::Transform(
          @core.TransformSpec::new(
            track=@core.TransformTrack::EventTrack(
              event_deps=ReadOnlyArray::from_array(cwe_trig_created()),
            ),
            callback_name="phase",
          ),
        ),
      ),
      cbs,
      log,
    )
  })
}
