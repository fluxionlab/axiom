///|
/// H4: static isolation inference vs. handler writes that the interaction did not
/// declare through `data`. `use_data_track=true` makes the Serializable-requiring
/// computation a `DataTrack` `Transform` over `B`; otherwise it is a `Count` binding
/// over `B` flagged `requires_serializable=true`.
fn h4_schema(use_data_track : Bool) -> @core.Schema raise @core.SchemaError {
  let a = @core.Entity::new("A", properties=[@core.Property::string("name")])
  let b = @core.Entity::new("B", properties=[@core.Property::string("name")])
  let b_copy = @core.Entity::new("BCopy", properties=[
    @core.Property::string("name"),
  ])
  let touch_kind = fn(
    name : String,
    kind : @core.ActionKind,
    data : @core.Data?,
  ) -> @core.Interaction {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind~),
      data~,
    )
  }
  let touch = fn(name : String, data : @core.Data?) -> @core.Interaction {
    touch_kind(name, @core.ActionKind::Create, data)
  }
  let binding = if use_data_track {
    @core.ComputationBinding::new(
      id=Some("h4_b_copy"),
      target=@core.BindingTarget::Entity("BCopy"),
      spec=@core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::DataTrack(record_name="B", attribute_query=[
            "name",
          ]),
          callback_name="h4_copy_b",
        ),
      ),
    )
  } else {
    @core.ComputationBinding::new(
      id=Some("h4_b_count"),
      target=@core.BindingTarget::Global("b_count"),
      spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="B")),
      requires_serializable=true,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "h4_mod",
      entities=[a, b, b_copy],
      dictionaries=[@core.RealDictionary::new("b_count", @core.ScalarType::Int)],
      interactions=[
        touch("TouchB1", None),
        touch("TouchB2", Some(@core.Data::new("B"))),
        // Declares `data` = B but with a non-matching ActionKind (Update) while the
        // handler still inserts into B.
        touch_kind(
          "TouchB3",
          @core.ActionKind::Update,
          Some(@core.Data::new("B")),
        ),
        touch("TouchA", Some(@core.Data::new("A"))),
      ],
      computation_bindings=[binding],
    ),
  ])
}

///|
async fn h4_run(variant : String, use_data_track : Bool) -> Unit {
  let label = "PROBE H4[" + variant + "]:"
  let schema = h4_schema(use_data_track) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  let plan = schema.plan()
  for name in ["TouchB1", "TouchB2", "TouchB3", "TouchA"] {
    match plan.find_interaction_plan(name) {
      Some(p) =>
        println(
          label +
          " plan(" +
          name +
          "): isolation=" +
          @debug.to_string(p.isolation) +
          " execution_mode=" +
          @debug.to_string(p.execution_mode) +
          " reachable_computation_ids=" +
          @debug.to_string(p.reachable_computation_ids) +
          " direct_subscriber_ids=" +
          @debug.to_string(p.direct_subscriber_ids) +
          " skip_scheduler_wakeup=" +
          p.skip_scheduler_wakeup.to_string(),
        )
      None => println(label + " plan(" + name + "): <none>")
    }
  }
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fires = Ref(0)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("h4_copy_b", fn(_ctx, rec) {
    fires.val = fires.val + 1
    [
      @computations.TransformRowOutput::entity(
        Map([("name", rec.get("name").unwrap_or(@driver.SqlValue::Null))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  for name in ["TouchB1", "TouchB2", "TouchB3"] {
    ctrl.register_action(name, async fn(wctx, _ictx) {
      println(
        label +
        " handler(" +
        name +
        "): wctx.current_isolation()=" +
        @debug.to_string(wctx.current_isolation()),
      )
      let _ = wctx.create_fact("B", Map([("name", zp_text("from-" + name))]))
    })
  }
  ctrl.register_action("TouchA", async fn(wctx, _ictx) {
    println(
      label +
      " handler(TouchA): wctx.current_isolation()=" +
      @debug.to_string(wctx.current_isolation()),
    )
    let _ = wctx.create_fact("A", Map([("name", zp_text("from-TouchA"))]))
  })
  ctrl.setup()
  for name in ["TouchB1", "TouchB2", "TouchB3", "TouchA"] {
    let before = fires.val
    let _ = zp_dispatch(ctrl, name, @runtime.InteractionContext::new(), label)
    println(
      label +
      " after " +
      name +
      ": DataTrack callback fires during this dispatch=" +
      (fires.val - before).to_string() +
      " count(B)=" +
      ctrl.count("B").to_string() +
      " count(BCopy)=" +
      ctrl.count("BCopy").to_string() +
      " global b_count=" +
      zp_val(ctrl.get_global_value("b_count")),
    )
  }
  drv.close()
}

///|
async test "probe H4: static isolation vs undeclared handler writes" {
  h4_run("DataTrack Transform over B", true)
  h4_run("Count over B with requires_serializable=true", false)
}

///|
async test "probe H5: DefaultValueSpec::NowMs on create_fact" {
  let label = "PROBE H5:"
  let build = fn() -> @core.Schema raise @core.SchemaError {
    let stamp = @core.Entity::new("Stamp", properties=[
      @core.Property::string("label"),
      @core.Property::int(
        "created_at",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
      @core.Property::timestamp(
        "created_ts",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
      @core.Property::int(
        "lit",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(7.0))),
      ),
    ])
    let stamp_nn = @core.Entity::new("StampNN", properties=[
      @core.Property::string("label"),
      @core.Property::int(
        "created_at",
        nullable=false,
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
    ])
    let stamp_gen = @core.Entity::new("StampGen", properties=[
      @core.Property::string("label"),
      @core.Property::string(
        "token",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::NamedGenerator("zp_gen")),
      ),
    ])
    let mk = @core.Interaction::public(
      name="MakeStamps",
      action=@core.Action::new("makeStamps", kind=@core.ActionKind::Create),
    )
    @core.Schema::compile([
      @core.SchemaModule::new("h5_mod", entities=[stamp, stamp_nn, stamp_gen], interactions=[
        mk,
      ]),
    ])
  }
  let schema = build() catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(label + " Schema::compile ACCEPTED")
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=5_000L)
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.setup()
  let stamp_cols = ["label", "created_at", "created_ts", "lit"]
  // Controller::create_fact (outside a dispatch).
  let r1 = Some(ctrl.create_fact("Stamp", Map([("label", zp_text("direct"))]))) catch {
    err => {
      println(
        label +
        " Controller::create_fact(Stamp nullable) ERROR: " +
        @debug.to_string(err),
      )
      None
    }
  }
  match r1 {
    Some(r) =>
      println(
        label +
        " Controller::create_fact(Stamp nullable) at clock=5000 returned " +
        zp_row(r, stamp_cols),
      )
    None => ()
  }
  let r2 = Some(
    ctrl.create_fact("StampNN", Map([("label", zp_text("direct"))])),
  ) catch {
    err => {
      println(
        label +
        " Controller::create_fact(StampNN non-nullable) ERROR: " +
        @debug.to_string(err),
      )
      None
    }
  }
  match r2 {
    Some(r) =>
      println(
        label +
        " Controller::create_fact(StampNN non-nullable) returned " +
        zp_row(r, ["label", "created_at"]),
      )
    None => ()
  }
  let r3 = Some(
    ctrl.create_fact("StampGen", Map([("label", zp_text("direct"))])),
  ) catch {
    err => {
      println(
        label +
        " Controller::create_fact(StampGen NamedGenerator) ERROR: " +
        @debug.to_string(err),
      )
      None
    }
  }
  match r3 {
    Some(r) =>
      println(
        label +
        " Controller::create_fact(StampGen NamedGenerator, nullable) returned " +
        zp_row(r, ["label", "token"]),
      )
    None => ()
  }
  // ActionWriteContext::create_fact (inside a dispatch).
  ctrl.register_action("MakeStamps", async fn(wctx, _ictx) {
    println(label + " handler: wctx.now_ms()=" + wctx.now_ms().to_string())
    let s = wctx.create_fact("Stamp", Map([("label", zp_text("handler"))]))
    println(
      label +
      " handler wctx.create_fact(Stamp nullable) returned " +
      zp_row(s, stamp_cols),
    )
    let nn = Some(
      wctx.create_fact("StampNN", Map([("label", zp_text("handler"))])),
    ) catch {
      err => {
        println(
          label +
          " handler wctx.create_fact(StampNN non-nullable) ERROR: " +
          @debug.to_string(err),
        )
        None
      }
    }
    match nn {
      Some(r) =>
        println(
          label +
          " handler wctx.create_fact(StampNN non-nullable) returned " +
          zp_row(r, ["label", "created_at"]),
        )
      None => ()
    }
  })
  let _ = zp_dispatch(
    ctrl,
    "MakeStamps",
    @runtime.InteractionContext::new(),
    label,
  )
  let _ = zp_all(ctrl, "Stamp", stamp_cols, label + " stored:")
  let _ = zp_all(ctrl, "StampNN", ["label", "created_at"], label + " stored:")
  let _ = zp_all(ctrl, "StampGen", ["label", "token"], label + " stored:")
  drv.close()
}

///|
async test "probe H6: handler-less Create/Update/Delete interactions vs handler closure" {
  let label = "PROBE H6:"
  let build = fn() -> @core.Schema raise @core.SchemaError {
    let note = @core.Entity::new("Note", properties=[
      @core.Property::string("title", nullable=true),
    ])
    let payload = @core.Payload::new([
      zp_string_item("id", required=false),
      zp_string_item("title", required=false),
    ])
    let mk = fn(
      name : String,
      kind : @core.ActionKind,
      data : @core.Data?,
    ) -> @core.Interaction {
      @core.Interaction::public(
        name~,
        action=@core.Action::new(name, kind~),
        payload=Some(payload),
        data~,
      )
    }
    let d = Some(@core.Data::new("Note"))
    @core.Schema::compile([
      @core.SchemaModule::new("h6_mod", entities=[note], interactions=[
        mk("HcCreate", @core.ActionKind::Create, None),
        mk("HcCreateData", @core.ActionKind::Create, d),
        mk("HcUpdate", @core.ActionKind::Update, None),
        mk("HcUpdateData", @core.ActionKind::Update, d),
        mk("HcDelete", @core.ActionKind::Delete, None),
        mk("HcDeleteData", @core.ActionKind::Delete, d),
        mk("HcCustom", @core.ActionKind::Custom("custom"), None),
      ]),
    ])
  }
  let schema = build() catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  let _ = ctrl.create_fact(
    "Note",
    Map([("id", zp_text("n1")), ("title", zp_text("original"))]),
  )
  println(
    label +
    " handler_closure_violations() with zero handlers registered = " +
    @debug.to_string(ctrl.handler_closure_violations()),
  )
  let verify_msg = try {
    ctrl.verify_handler_closure()
    "passed"
  } catch {
    err => "raised " + @debug.to_string(err)
  }
  println(label + " verify_handler_closure() " + verify_msg)
  for
    name in [
      "HcCreate", "HcCreateData", "HcUpdate", "HcUpdateData", "HcDelete", "HcDeleteData",
      "HcCustom",
    ] {
    let _ = zp_dispatch(
      ctrl,
      name,
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("id", zp_text("n1")), ("title", zp_text("changed"))]),
      ),
      label,
    )
    let _ = zp_all(
      ctrl,
      "Note",
      ["id", "title"],
      label + " after " + name + ":",
    )
  }
  println(
    label +
    " _InteractionEvent_ count after 7 dispatches = " +
    ctrl.count(@core.interaction_event_entity_name).to_string(),
  )
  drv.close()
}
