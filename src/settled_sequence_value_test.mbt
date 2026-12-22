// The number a scoped sequence gives a row is settled when the row is created:
// the writer of the row gives it (`allow_manual_value`), or the sequence does.
// A computation that owns the rows may afterwards repeat the number a row has,
// which changes nothing, and may not change it.
//
// Every case runs on SQLite and on PostgreSQL.

///|
fn ssv_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn ssv_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn ssv_on_trig(name : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name~, event_deps=[
      @core.EventDepSpec::new(
        name + "_on_trig",
        "Trig",
        mutation_type=@core.MutationEventKind::Create,
      ),
    ]),
  )
}

///|
/// The sequence `id` on `record.property`, one counter for each value of `g`.
fn ssv_sequence(
  id : String,
  record : String,
  property : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Property(record~, property~),
    spec=@core.ComputationSpec::ScopedSequence(
      @core.ScopedSequenceSpec::new(name=id, allow_manual_value=true, scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="g",
          scalar_type=@core.ScalarType::String,
          path="g",
        ),
      ]),
    ),
  )
}

///|
fn ssv_numbered(extra : Array[@core.Property]) -> Array[@core.Property] {
  [
    ..extra,
    @core.Property::string("g"),
    @core.Property::string("note", nullable=true),
    @core.Property::int("n", nullable=true),
    @core.Property::float("f", nullable=true),
  ]
}

///|
/// `writer` owns the rows of `Out` and `linker` the links of `Lk`; `n` and `f`
/// of both are sequences. `te` and `tr` turn each `Src` row into a row of
/// `Copy` and a link of `CopyLk` and pass its `num` on as their `n`. `heard`
/// counts the updates of `Out` and `Lk` that reach other computations, a number
/// a sequence gives included.
fn ssv_schema() -> @core.Schema raise @core.SchemaError {
  let transform = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
          "num", "note", "peer",
        ]),
        callback_name: id,
        async_config: None,
      }),
    )
  }
  let many = fn(name : String, source : String) {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property="peers_" + name,
      target="Peer",
      target_property="of_" + name,
      cardinality=@core.Cardinality::ManyToMany,
      properties=ssv_numbered([]),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ssv",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "Out",
          properties=ssv_numbered([@core.Property::string("code")]),
          constraints=[@core.UniqueConstraint::new("out_code", ["code"])],
        ),
        @core.Entity::new("Src", properties=[
          @core.Property::int("num", nullable=true),
          @core.Property::string("note"),
          @core.Property::string("peer"),
        ]),
        @core.Entity::new("Copy", properties=ssv_numbered([])),
      ],
      relations=[many("Lk", "Trig"), many("CopyLk", "Src")],
      dictionaries=[@core.RealDictionary::new("heard", @core.ScalarType::Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("writer"),
          target=@core.BindingTarget::Entity("Out"),
          spec=ssv_on_trig("writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("linker"),
          target=@core.BindingTarget::Relation("Lk"),
          spec=ssv_on_trig("linker"),
        ),
        @core.ComputationBinding::new(
          id=Some("heard"),
          target=@core.BindingTarget::Global("heard"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="heard", event_deps=[
              @core.EventDepSpec::new(
                "heard_out",
                "Out",
                mutation_type=@core.MutationEventKind::Update,
              ),
              @core.EventDepSpec::new(
                "heard_lk",
                "Lk",
                mutation_type=@core.MutationEventKind::Update,
              ),
            ]),
          ),
        ),
        transform("te", @core.BindingTarget::Entity("Copy")),
        transform("tr", @core.BindingTarget::Relation("CopyLk")),
        ssv_sequence("out_n", "Out", "n"),
        ssv_sequence("out_f", "Out", "f"),
        ssv_sequence("lk_n", "Lk", "n"),
        ssv_sequence("lk_f", "Lk", "f"),
        ssv_sequence("copy_n", "Copy", "n"),
        ssv_sequence("copy_f", "Copy", "f"),
        ssv_sequence("copy_lk_n", "CopyLk", "n"),
        ssv_sequence("copy_lk_f", "CopyLk", "f"),
      ],
    ),
  ])
}

///|
/// The writes `writer` and `linker` make on a `Trig` row, by its `mode`.
priv struct SsvWrites {
  entity : Map[
    String,
    async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError,
  ]
  link : Map[
    String,
    async (@runtime.ComputationContext, String) -> Unit raise @runtime.RuntimeError,
  ]
}

///|
fn ssv_controller(
  driver : &@driver.DatabaseDriver,
  writes : SsvWrites,
) -> @runtime.Controller raise Error {
  let schema = ssv_schema()
  let mode_of = fn(event : @storage.RecordMutationEvent) {
    event.record
    .bind(r => r.get("mode"))
    .bind(@driver.SqlValue::as_text)
    .unwrap_or("")
  }
  let cbs = @computations.ComputationCallbacks::new()
  let register = fn(
    name : String,
    apply_event : async (
      @runtime.ComputationContext,
      @storage.RecordMutationEvent,
      String?,
      @driver.SqlValue?,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError,
  ) {
    cbs.register_custom_handlers(
      name,
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        apply_event=Some(apply_event),
      ),
    )
  }
  register("writer", async fn(
    ctx,
    event,
    _hid,
    _cur,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
    if writes.entity.get(mode_of(event)) is Some(write) {
      write(ctx)
    }
    @runtime.ComputationOutput::Skip
  })
  register("linker", async fn(
    ctx,
    event,
    _hid,
    _cur,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
    if writes.link.get(mode_of(event)) is Some(write) {
      write(ctx, event.record_id)
    }
    @runtime.ComputationOutput::Skip
  })
  register("heard", async fn(
    ctx,
    _event,
    _hid,
    _cur,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
    let before = match ctx.get_global_value("heard") {
      Some(Int(n)) => n
      _ => 0L
    }
    @runtime.ComputationOutput::Value(ssv_int(before + 1L))
  })
  let copied = fn(src : @storage.Record) {
    let fields : Map[String, @driver.SqlValue] = Map([
      ("g", ssv_text("x")),
      ("note", src.get("note").unwrap_or(@driver.SqlValue::Null)),
    ])
    if src.get("num") is Some(Int(n)) {
      fields["n"] = ssv_int(n)
    }
    fields
  }
  cbs.register_transform_data("te", fn(_ctx, src) {
    [@computations.TransformRowOutput::entity(copied(src))]
  })
  cbs.register_transform_data("tr", fn(_ctx, src) {
    [
      @computations.TransformRowOutput::relation(
        source_id=src.id().unwrap_or(""),
        target_id=src.get("peer").bind(@driver.SqlValue::as_text).unwrap_or(""),
        properties=copied(src),
      ),
    ]
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
}

///|
/// The rows as `<name>=<n>/<f>`, `-` for null, in the order of their names.
fn ssv_rows(rows : Array[@storage.Record], name : String) -> String {
  let show = fn(row : @storage.Record, column : String) {
    match row.get(column) {
      Some(Int(n)) => n.to_string()
      Some(Float(f)) => f.to_string()
      Some(Text(s)) => s
      _ => "-"
    }
  }
  let rows = rows.copy()
  rows.sort_by((a, b) => show(a, name).compare(show(b, name)))
  rows
  .map(row => show(row, name) + "=" + show(row, "n") + "/" + show(row, "f"))
  .join(" ")
}

///|
fn ssv_error(err : Error) -> String {
  match err {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      "refused(" + entity + "." + field + ")"
    @runtime.RuntimeError::ComputationFailed(computation~, ..) =>
      "failed(" + computation + ")"
    other => "other(" + @debug.to_string(other) + ")"
  }
}

///|
async fn ssv_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ssv_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  if on_sqlite == on_postgres {
    on_sqlite
  } else {
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres
  }
}

///|
/// Runs each write on a `Trig` row of its own and returns, for each, how it
/// ended, the rows afterwards and the number of updates heard so far.
async fn ssv_run(
  driver : &@driver.DatabaseDriver,
  writes : SsvWrites,
  relation : Bool,
) -> String raise Error {
  let ctrl = ssv_controller(driver, writes)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Peer", Map([("label", ssv_text("p"))]))
  let modes = if relation {
    writes.link.keys().collect()
  } else {
    writes.entity.keys().collect()
  }
  let lines : Array[String] = []
  for mode in modes {
    let outcome = try {
      let _ = tw.create_fact("Trig", Map([("mode", ssv_text(mode))]))
      "written"
    } catch {
      err => ssv_error(err)
    }
    let rows = if relation {
      ssv_rows(ctrl.find_relations("Lk"), "note")
    } else {
      ssv_rows(ctrl.find_records("Out"), "code")
    }
    let heard = match ctrl.get_global_value("heard") {
      Some(Int(n)) => n.to_string()
      _ => "0"
    }
    lines.push(mode + ": " + outcome + " | " + rows + " | " + heard)
  }
  lines.join("\n")
}

///|
async test "settled sequence value: a computation gives the number of its row when it creates the row and never changes it" {
  let nan = @driver.SqlValue::Float(0.0 / 0.0)
  let row = fn(code : String, extra : Array[(String, @driver.SqlValue)]) {
    let fields = Map([("code", ssv_text(code)), ("g", ssv_text("x"))])
    for e in extra {
      fields[e.0] = e.1
    }
    fields
  }
  let create = fn(code : String, extra : Array[(String, @driver.SqlValue)]) {
    async fn(
      ctx : @runtime.ComputationContext,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity("Out", row(code, extra), [])
    }
  }
  let update = fn(
    match_exp : @storage.MatchExp,
    patch : Array[(String, @driver.SqlValue)],
  ) {
    async fn(
      ctx : @runtime.ComputationContext,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity("Out", match_exp, Map(patch), [])
    }
  }
  let upsert = fn(code : String, extra : Array[(String, @driver.SqlValue)]) {
    async fn(
      ctx : @runtime.ComputationContext,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        row(code, extra),
        [],
      )
    }
  }
  let a = @storage.MatchExp::Eq("code", ssv_text("a"))
  let writes : SsvWrites = {
    entity: Map([
      ("create a", create("a", [])),
      ("create b with 41", create("b", [("n", ssv_int(41L))])),
      ("update a to 900", update(a, [("n", ssv_int(900L))])),
      ("update a to null", update(a, [("n", @driver.SqlValue::Null)])),
      ("update a to NaN", update(a, [("f", nan)])),
      (
        "update a to 900 and its note",
        update(a, [("n", ssv_int(900L)), ("note", ssv_text("lost"))]),
      ),
      (
        "update both rows to the number of a",
        update(@storage.MatchExp::All, [("n", ssv_int(1L))]),
      ),
      ("update a to its number", update(a, [("n", ssv_int(1L))])),
      (
        "update a to its number and a note",
        update(a, [("n", ssv_int(1L)), ("note", ssv_text("kept"))]),
      ),
      (
        "update no row to 5",
        update(@storage.MatchExp::Eq("code", ssv_text("none")), [
          ("n", ssv_int(5L)),
        ]),
      ),
      ("upsert a with 901", upsert("a", [("n", ssv_int(901L))])),
      ("upsert a with NaN", upsert("a", [("f", nan)])),
      ("upsert a with its number", upsert("a", [("n", ssv_int(1L))])),
      (
        "upsert a with its number and a note",
        upsert("a", [("n", ssv_int(1L)), ("note", ssv_text("kept too"))]),
      ),
      ("upsert a without a number", upsert("a", [])),
      ("upsert c with 50", upsert("c", [("n", ssv_int(50L))])),
      ("upsert c with 50 again", upsert("c", [("n", ssv_int(50L))])),
      (
        "upsert c with 50 given as a decimal fraction",
        upsert("c", [("n", @driver.SqlValue::Float(50.0))]),
      ),
      ("upsert d", upsert("d", [])),
    ]),
    link: Map([]),
  }
  let actual = ssv_on_both("entity", async fn(driver) {
    ssv_run(driver, writes, false)
  })
  assert_eq(
    actual,
    (
      #|create a: written | a=1/1 | 2
      #|create b with 41: written | a=1/1 b=41/2 | 3
      #|update a to 900: refused(Out.n) | a=1/1 b=41/2 | 3
      #|update a to null: refused(Out.n) | a=1/1 b=41/2 | 3
      #|update a to NaN: refused(Out.f) | a=1/1 b=41/2 | 3
      #|update a to 900 and its note: refused(Out.n) | a=1/1 b=41/2 | 3
      #|update both rows to the number of a: refused(Out.n) | a=1/1 b=41/2 | 3
      #|update a to its number: written | a=1/1 b=41/2 | 3
      #|update a to its number and a note: written | a=1/1 b=41/2 | 4
      #|update no row to 5: written | a=1/1 b=41/2 | 4
      #|upsert a with 901: refused(Out.n) | a=1/1 b=41/2 | 4
      #|upsert a with NaN: refused(Out.f) | a=1/1 b=41/2 | 4
      #|upsert a with its number: written | a=1/1 b=41/2 | 4
      #|upsert a with its number and a note: written | a=1/1 b=41/2 | 5
      #|upsert a without a number: written | a=1/1 b=41/2 | 5
      #|upsert c with 50: written | a=1/1 b=41/2 c=50/3 | 6
      #|upsert c with 50 again: written | a=1/1 b=41/2 c=50/3 | 6
      #|upsert c with 50 given as a decimal fraction: written | a=1/1 b=41/2 c=50/3 | 6
      #|upsert d: written | a=1/1 b=41/2 c=50/3 d=2/4 | 8
    ),
  )
}

///|
async test "settled sequence value: a computation gives the number of its link when it creates the link and never changes it" {
  let create = fn(note : String, extra : Array[(String, @driver.SqlValue)]) {
    async fn(
      ctx : @runtime.ComputationContext,
      trig : String,
    ) -> Unit raise @runtime.RuntimeError {
      let peer = ctx.find_records("Peer")[0].id().unwrap_or("")
      let properties = Map([("note", ssv_text(note)), ("g", ssv_text("x"))])
      for e in extra {
        properties[e.0] = e.1
      }
      let _ = ctx.create_owned_relation("Lk", trig, peer, [], properties~)
    }
  }
  let update = fn(note : String, patch : Array[(String, @driver.SqlValue)]) {
    async fn(
      ctx : @runtime.ComputationContext,
      _trig : String,
    ) -> Unit raise @runtime.RuntimeError {
      for link in ctx.find_relations("Lk") {
        if link.get("note") == Some(ssv_text(note)) {
          let _ = ctx.update_owned_relation_by_id(
            "Lk",
            link.id().unwrap_or(""),
            Map(patch),
            [],
          )
        }
      }
    }
  }
  let writes : SsvWrites = {
    entity: Map([]),
    link: Map([
      ("create a", create("a", [])),
      ("create b with 41", create("b", [("n", ssv_int(41L))])),
      ("update a to 900", update("a", [("n", ssv_int(900L))])),
      ("update a to null", update("a", [("n", @driver.SqlValue::Null)])),
      (
        "update a to NaN",
        update("a", [("f", @driver.SqlValue::Float(0.0 / 0.0))]),
      ),
      ("update a to its number", update("a", [("n", ssv_int(1L))])),
      (
        "update a to its number and a note",
        update("a", [("n", ssv_int(1L)), ("note", ssv_text("A"))]),
      ),
    ]),
  }
  let actual = ssv_on_both("link", async fn(driver) {
    ssv_run(driver, writes, true)
  })
  assert_eq(
    actual,
    (
      #|create a: written | a=1/1 | 2
      #|create b with 41: written | a=1/1 b=41/2 | 3
      #|update a to 900: refused(Lk.n) | a=1/1 b=41/2 | 3
      #|update a to null: refused(Lk.n) | a=1/1 b=41/2 | 3
      #|update a to NaN: refused(Lk.f) | a=1/1 b=41/2 | 3
      #|update a to its number: written | a=1/1 b=41/2 | 3
      #|update a to its number and a note: written | A=1/1 b=41/2 | 4
    ),
  )
}

///|
/// A row made from a source row follows it, except in the number it was
/// created with.
async test "settled sequence value: a transform passes the number of its source on when it creates the row and does not follow a change of it" {
  let run = async fn(driver : &@driver.DatabaseDriver) raise Error {
    let ctrl = ssv_controller(driver, { entity: Map([]), link: Map([]), })
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let peer = tw
      .create_fact("Peer", Map([("label", ssv_text("p"))]))
      .id()
      .unwrap_or("")
    let source = async fn(
      note : String,
      num : Array[(String, @driver.SqlValue)],
    ) raise Error {
      let fields = Map([("note", ssv_text(note)), ("peer", ssv_text(peer))])
      for e in num {
        fields[e.0] = e.1
      }
      tw.create_fact("Src", fields).id().unwrap_or("")
    }
    let given = source("given", [("num", ssv_int(41L))])
    let numbered = source("numbered", [])
    let lines : Array[String] = []
    let show = async fn(label : String, outcome : String) raise Error {
      lines.push(
        label +
        ": " +
        outcome +
        " | " +
        ssv_rows(ctrl.find_records("Copy"), "note") +
        " | " +
        ssv_rows(ctrl.find_relations("CopyLk"), "note"),
      )
    }
    show("created", "written")
    for
      step in [
        ("given: note", given, Map([("note", ssv_text("given2"))])),
        ("numbered: note", numbered, Map([("note", ssv_text("numbered2"))])),
        ("given: 41 to 42", given, Map([("num", ssv_int(42L))])),
        ("numbered: none to 7", numbered, Map([("num", ssv_int(7L))])),
      ] {
      let (label, id, patch) = step
      let outcome = try {
        let _ = tw.update_fact(
          "Src",
          @storage.MatchExp::Eq("id", ssv_text(id)),
          patch,
        )
        "written"
      } catch {
        @runtime.RuntimeError::DerivedFieldWriteForbidden(..)
        | @runtime.RuntimeError::ComputationFailed(..) => "refused"
        err => ssv_error(err)
      }
      show(label, outcome)
    }
    lines.join("\n")
  }
  assert_eq(
    ssv_on_both("transform", run),
    (
      #|created: written | given=41/1 numbered=1/2 | given=41/1 numbered=1/2
      #|given: note: written | given2=41/1 numbered=1/2 | given2=41/1 numbered=1/2
      #|numbered: note: written | given2=41/1 numbered2=1/2 | given2=41/1 numbered2=1/2
      #|given: 41 to 42: refused | given2=41/1 numbered2=1/2 | given2=41/1 numbered2=1/2
      #|numbered: none to 7: refused | given2=41/1 numbered2=1/2 | given2=41/1 numbered2=1/2
    ),
  )
}
