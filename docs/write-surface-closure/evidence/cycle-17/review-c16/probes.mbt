///|
/// Probe E1 (TR-158): a Custom computation declared on a single property of a
/// plain fact entity calls `ensure_group_host_by_key` and inserts a host row
/// with caller-chosen key and non-key columns. The binding declares no
/// `auto_create_host`. Control: `create_owned_entity` on the same entity is rejected.
async test "review c16 probe E1: ensure_group_host_by_key under a Property owner" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let host = @axiom.Entity::new(
    "PHost",
    properties=[
      @axiom.Property::string("k"),
      @axiom.Property::string("mode", nullable=true),
      @axiom.Property::string("note", nullable=true),
      @axiom.Property::string("tag", nullable=true),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_phost_k", ["k"])],
  )
  let binding = @axiom.ComputationBinding::new(
    id=Some("phost_tag"),
    target=@axiom.BindingTarget::Property(record="PHost", property="tag"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="phost_tag_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "host_create",
          "PHost",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "e1",
      entities=[host],
      computation_bindings=[binding],
    ),
  ])
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "phost_tag_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @axiom.ComputationOutput::Value(@axiom.SqlValue::Text("init"))
      }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _host_id,
        _cur,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        let mode = match ev.record {
          Some(r) => r.get("mode").bind(@axiom.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        if mode == "ensure" {
          let _ = ctx.ensure_group_host_by_key(
            "PHost",
            ["k"],
            Map([
              ("k", @axiom.SqlValue::Text("rogue-key")),
              ("note", @axiom.SqlValue::Text("rogue-note")),
            ]),
          )
          return @axiom.ComputationOutput::Skip
        }
        if mode == "create" {
          let _ = ctx.create_owned_entity(
            "PHost",
            Map([("k", @axiom.SqlValue::Text("ctl-key"))]),
            [],
          )
          return @axiom.ComputationOutput::Skip
        }
        @axiom.ComputationOutput::Value(@axiom.SqlValue::Text("ok"))
      }),
    ),
  )
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(schema, callbacks=Some(cbs)),
  )
  ctrl.setup()
  // Control: create_owned_entity under the Property owner is rejected.
  let control = try {
    let _ = ctrl.create_fact(
      "PHost",
      Map([
        ("k", @axiom.SqlValue::Text("c1")),
        ("mode", @axiom.SqlValue::Text("create")),
      ]),
    )
    "accepted"
  } catch {
    @axiom.RuntimeError::DerivedFieldWriteForbidden(..) => "DerivedFieldWriteForbidden"
    other => "other: " + @debug.to_string(other)
  }
  println("E1 control create_owned_entity: " + control)
  let before = ctrl.find_records("PHost").length()
  let attack = try {
    let _ = ctrl.create_fact(
      "PHost",
      Map([
        ("k", @axiom.SqlValue::Text("a1")),
        ("mode", @axiom.SqlValue::Text("ensure")),
      ]),
    )
    "accepted"
  } catch {
    other => "raised: " + @debug.to_string(other)
  }
  println("E1 attack ensure_group_host_by_key: " + attack)
  let rows = ctrl.find_records("PHost")
  println("E1 PHost rows before=" + before.to_string() + " after=" + rows.length().to_string())
  for r in rows {
    println(
      "E1 row k=" +
      @debug.to_string(r.get("k")) +
      " note=" +
      @debug.to_string(r.get("note")),
    )
  }
  driver.close()
}

///|
/// Probe E2 (TR-154): a Custom computation owns a derived entity `Mirror`;
/// a plain fact entity `Dep` relies on `Mirror` (`is_target_reliance`), and a
/// plain fact entity `Ref` holds an inline foreign key to `Mirror` (n:1).
/// The computation deletes its `Mirror` row through `delete_owned_entity`.
async test "review c16 probe E2: delete_owned_entity cascade reachability" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let trigger = @axiom.Entity::new("Trig", properties=[
    @axiom.Property::string("mode"),
  ])
  let mirror = @axiom.Entity::new("Mirror", properties=[
    @axiom.Property::string("code"),
  ])
  let dep = @axiom.Entity::new("Dep", properties=[
    @axiom.Property::string("label"),
  ])
  let refe = @axiom.Entity::new("RefE", properties=[
    @axiom.Property::string("label"),
  ])
  let mirror_dep = @axiom.Relation::new(
    name=Some("MirrorDep"),
    source="Mirror",
    source_property="deps",
    target="Dep",
    target_property="mirror",
    cardinality=@axiom.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let ref_mirror = @axiom.Relation::new(
    name=Some("RefMirror"),
    source="RefE",
    source_property="mirror",
    target="Mirror",
    target_property="refs",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let binding = @axiom.ComputationBinding::new(
    id=Some("mirror_comp"),
    target=@axiom.BindingTarget::Entity("Mirror"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="mirror_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "trig_create",
          "Trig",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let schema = try {
    @axiom.Schema::compile([
      @axiom.SchemaModule::new(
        "e2",
        entities=[trigger, mirror, dep, refe],
        relations=[mirror_dep, ref_mirror],
        computation_bindings=[binding],
      ),
    ])
  } catch {
    err => {
      println("E2 Schema::compile rejected: " + @debug.to_string(err))
      driver.close()
      return
    }
  }
  println("E2 Schema::compile accepted")
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "mirror_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) { @axiom.ComputationOutput::Skip }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _host_id,
        _cur,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        let mode = match ev.record {
          Some(r) => r.get("mode").bind(@axiom.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        let emitted : Array[@axiom.RecordMutationEvent] = []
        if mode == "make" {
          let _ = ctx.create_owned_entity(
            "Mirror",
            Map([("code", @axiom.SqlValue::Text("m1"))]),
            emitted,
          )
        } else if mode == "kill" {
          let _ = ctx.delete_owned_entity(
            "Mirror",
            @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("m1")),
            emitted,
          )
        }
        @axiom.ComputationOutput::Mutations(emitted)
      }),
    ),
  )
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(schema, callbacks=Some(cbs)),
  )
  ctrl.setup()
  let _ = ctrl.create_fact("Trig", Map([("mode", @axiom.SqlValue::Text("make"))]))
  let mirrors = ctrl.find_records("Mirror")
  println("E2 Mirror rows after make=" + mirrors.length().to_string())
  let mid = mirrors[0].id().unwrap()
  let d = ctrl.create_fact("Dep", Map([("label", @axiom.SqlValue::Text("d1"))]))
  let r = ctrl.create_fact("RefE", Map([("label", @axiom.SqlValue::Text("r1"))]))
  let link1 = try {
    let _ = ctrl.create_relation("MirrorDep", mid, d.id().unwrap())
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  let link2 = try {
    let _ = ctrl.create_relation("RefMirror", r.id().unwrap(), mid)
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E2 link MirrorDep: " + link1 + "; link RefMirror: " + link2)
  println(
    "E2 before kill: Dep=" +
    ctrl.find_records("Dep").length().to_string() +
    " MirrorDep=" +
    ctrl.find_relations("MirrorDep").length().to_string() +
    " RefMirror=" +
    ctrl.find_relations("RefMirror").length().to_string(),
  )
  let kill = try {
    let _ = ctrl.create_fact(
      "Trig",
      Map([("mode", @axiom.SqlValue::Text("kill"))]),
    )
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E2 kill: " + kill)
  println(
    "E2 after kill: Mirror=" +
    ctrl.find_records("Mirror").length().to_string() +
    " Dep=" +
    ctrl.find_records("Dep").length().to_string() +
    " MirrorDep=" +
    ctrl.find_relations("MirrorDep").length().to_string() +
    " RefMirror=" +
    ctrl.find_relations("RefMirror").length().to_string() +
    " RefE=" +
    ctrl.find_records("RefE").length().to_string(),
  )
  driver.close()
}

///|
/// Probe E3 (lead from cycle 16 card 1 sweep): an `Entity(Own)` owner writes the
/// inline foreign key of relations hosted on `Own`: (a) a plain relation, (b) a
/// relation declared as another computation's target.
async test "review c16 probe E3: Entity owner writes inline foreign keys hosted on its rows" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let trigger = @axiom.Entity::new("Trig3", properties=[
    @axiom.Property::string("mode"),
    @axiom.Property::string("wid", nullable=true),
  ])
  let own = @axiom.Entity::new("Own", properties=[
    @axiom.Property::string("code"),
  ])
  let w = @axiom.Entity::new("W", properties=[@axiom.Property::string("label")])
  let own_w = @axiom.Relation::new(
    name=Some("OwnW"),
    source="Own",
    source_property="w",
    target="W",
    target_property="owns",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let own_w2 = @axiom.Relation::new(
    name=Some("OwnW2"),
    source="Own",
    source_property="w2",
    target="W",
    target_property="owns2",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let own_binding = @axiom.ComputationBinding::new(
    id=Some("own_comp"),
    target=@axiom.BindingTarget::Entity("Own"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="own_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "trig3_create",
          "Trig3",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let rel_binding = @axiom.ComputationBinding::new(
    id=Some("own_w2_comp"),
    target=@axiom.BindingTarget::Relation("OwnW2"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="own_w2_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "trig3_create_r",
          "Trig3",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let schema = try {
    @axiom.Schema::compile([
      @axiom.SchemaModule::new(
        "e3",
        entities=[trigger, own, w],
        relations=[own_w, own_w2],
        computation_bindings=[own_binding, rel_binding],
      ),
    ])
  } catch {
    err => {
      println("E3 Schema::compile rejected: " + @debug.to_string(err))
      return
    }
  }
  println("E3 Schema::compile accepted")
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "own_w2_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) { @axiom.ComputationOutput::Skip }),
      apply_event=Some(async fn(_ctx, _ev, _h, _c) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        @axiom.ComputationOutput::Skip
      }),
    ),
  )
  cbs.register_custom_handlers(
    "own_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) { @axiom.ComputationOutput::Skip }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _host_id,
        _cur,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        let (mode, wid) = match ev.record {
          Some(r) =>
            (
              r.get("mode").bind(@axiom.SqlValue::as_text).unwrap_or(""),
              r.get("wid").bind(@axiom.SqlValue::as_text).unwrap_or(""),
            )
          None => ("", "")
        }
        let emitted : Array[@axiom.RecordMutationEvent] = []
        if mode == "plain" {
          let _ = ctx.create_owned_entity(
            "Own",
            Map([
              ("code", @axiom.SqlValue::Text("o1")),
              ("w", @axiom.SqlValue::Text(wid)),
            ]),
            emitted,
          )
        } else if mode == "none" {
          let _ = ctx.create_owned_entity(
            "Own",
            Map([("code", @axiom.SqlValue::Text("o0"))]),
            emitted,
          )
        } else if mode == "foreign" {
          let _ = ctx.create_owned_entity(
            "Own",
            Map([
              ("code", @axiom.SqlValue::Text("o2")),
              ("w2", @axiom.SqlValue::Text(wid)),
            ]),
            emitted,
          )
        }
        @axiom.ComputationOutput::Mutations(emitted)
      }),
    ),
  )
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(schema, callbacks=Some(cbs)),
  )
  ctrl.setup()
  let wrow = ctrl.create_fact("W", Map([("label", @axiom.SqlValue::Text("w"))]))
  let wid = wrow.id().unwrap()
  for mode in ["none", "plain", "foreign"] {
    let res = try {
      let _ = ctrl.create_fact(
        "Trig3",
        Map([
          ("mode", @axiom.SqlValue::Text(mode)),
          ("wid", @axiom.SqlValue::Text(wid)),
        ]),
      )
      "ok"
    } catch {
      err => "raised: " + @debug.to_string(err)
    }
    println("E3 mode=" + mode + ": " + res)
  }
  println(
    "E3 after: Own=" +
    ctrl.find_records("Own").length().to_string() +
    " OwnW=" +
    ctrl.find_relations("OwnW").length().to_string() +
    " OwnW2=" +
    ctrl.find_relations("OwnW2").length().to_string(),
  )
}

///|
/// Probe E4 (TR-158, kernel-side caller): the declared binding is a Custom
/// computation on `PHost4.tag` without `auto_create_host`. The application's
/// factory for it returns a built-in Count handle built from a binding the
/// application made up (`auto_create_host=true`, `KeyEquiJoin` on `k`). The
/// handle's target equals the declared target.
async test "review c16 probe E4: auto_create_host taken from an application-made binding" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let host = @axiom.Entity::new(
    "PHost4",
    properties=[
      @axiom.Property::string("k"),
      @axiom.Property::int("tag", nullable=true),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_phost4_k", ["k"])],
  )
  let src = @axiom.Entity::new("Src4", properties=[
    @axiom.Property::string("hk"),
  ])
  let declared = @axiom.ComputationBinding::new(
    id=Some("phost4_tag"),
    target=@axiom.BindingTarget::Property(record="PHost4", property="tag"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="phost4_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "src4_create",
          "Src4",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "e4",
      entities=[host, src],
      computation_bindings=[declared],
    ),
  ])
  let made_up = @axiom.ComputationBinding::new(
    id=Some("made_up"),
    target=@axiom.BindingTarget::Property(record="PHost4", property="tag"),
    spec=@axiom.ComputationSpec::Count(
      @axiom.CountSpec::new(record_name="Src4"),
    ),
    join_key=Some(
      @axiom.JoinKeySpec::equi_join([
        @axiom.KeyEquiJoinPair::new(host_property="k", source_property="hk"),
      ]),
    ),
    auto_create_host=true,
  )
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(schema),
  )
  ctrl.register_custom_computation_binding_factory("phost4_cb", fn(
    id,
    target,
    _binding,
  ) {
    @axiom.build_computation_handle_from_binding(
      id,
      target,
      made_up,
      schema=Some(schema),
    )
  })
  let setup = try {
    ctrl.setup()
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E4 setup: " + setup)
  let res = try {
    let _ = ctrl.create_fact(
      "Src4",
      Map([("hk", @axiom.SqlValue::Text("zzz"))]),
    )
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E4 create Src4: " + res)
  let rows = ctrl.find_records("PHost4")
  println("E4 PHost4 rows=" + rows.length().to_string())
  for r in rows {
    println(
      "E4 row k=" +
      @debug.to_string(r.get("k")) +
      " tag=" +
      @debug.to_string(r.get("tag")),
    )
  }
}

///|
/// Probe E4 (TR-158, kernel-side caller): the declared binding is a Custom
/// computation on `PHost4.tag` without `auto_create_host`. The application's
/// factory for it returns a built-in Count handle built from a binding the
/// application made up (`auto_create_host=true`, `KeyEquiJoin` on `k`). The
/// handle's target equals the declared target.
async test "review c16 probe E4 control: same factory, made-up binding without auto_create_host" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let host = @axiom.Entity::new(
    "PHost4",
    properties=[
      @axiom.Property::string("k"),
      @axiom.Property::int("tag", nullable=true),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_phost4_k", ["k"])],
  )
  let src = @axiom.Entity::new("Src4", properties=[
    @axiom.Property::string("hk"),
  ])
  let declared = @axiom.ComputationBinding::new(
    id=Some("phost4_tag"),
    target=@axiom.BindingTarget::Property(record="PHost4", property="tag"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="phost4_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "src4_create",
          "Src4",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "e4",
      entities=[host, src],
      computation_bindings=[declared],
    ),
  ])
  let made_up = @axiom.ComputationBinding::new(
    id=Some("made_up"),
    target=@axiom.BindingTarget::Property(record="PHost4", property="tag"),
    spec=@axiom.ComputationSpec::Count(
      @axiom.CountSpec::new(record_name="Src4"),
    ),
    join_key=Some(
      @axiom.JoinKeySpec::equi_join([
        @axiom.KeyEquiJoinPair::new(host_property="k", source_property="hk"),
      ]),
    ),
  )
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(schema),
  )
  ctrl.register_custom_computation_binding_factory("phost4_cb", fn(
    id,
    target,
    _binding,
  ) {
    @axiom.build_computation_handle_from_binding(
      id,
      target,
      made_up,
      schema=Some(schema),
    )
  })
  let setup = try {
    ctrl.setup()
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E4-control setup: " + setup)
  let res = try {
    let _ = ctrl.create_fact(
      "Src4",
      Map([("hk", @axiom.SqlValue::Text("zzz"))]),
    )
    "ok"
  } catch {
    err => "raised: " + @debug.to_string(err)
  }
  println("E4-control create Src4: " + res)
  let rows = ctrl.find_records("PHost4")
  println("E4-control PHost4 rows=" + rows.length().to_string())
  for r in rows {
    println(
      "E4-control row k=" +
      @debug.to_string(r.get("k")) +
      " tag=" +
      @debug.to_string(r.get("tag")),
    )
  }
}
