// A computation writes only what the schema binds it to: the record its target
// names, and of an entity or relation it owns as a whole, the columns no other
// declaration owns and no foreign key of a relation. A refused write changes
// nothing, reports no event, and leaves the computation able to continue.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn cwa_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn cwa_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn cwa_outcome(err : Error) -> String {
  match err {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      "refused(" + entity + "." + field + ")"
    @runtime.RuntimeError::Storage(
      @storage.StorageError::UnknownProperty(entity~, property~),
    ) => "unknown(" + entity + "." + property + ")"
    @runtime.RuntimeError::ComputationFailed(computation~, message~) =>
      match message.find("unowned property") {
        Some(at) =>
          "failed(" + computation + ": " + message[at:].to_owned() + ")"
        None => "failed(" + computation + ": " + message + ")"
      }
    @async_computations.AsyncError::Runtime(inner) => cwa_outcome(inner)
    other => "failed(" + @debug.to_string(other) + ")"
  }
}

///|
/// The committed events of the records computations own in these scenarios, and
/// nothing else.
priv struct CwaSpy {
  events : Array[String]
}

///|
impl @runtime.RuntimeHook for CwaSpy with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for CwaSpy with fn before_commit(self, _tx, events) {
  for ev in events {
    if ev.record_name != "Trig" && ev.record_name != "Peer" {
      self.events.push(@debug.to_string(ev.kind) + " " + ev.record_name)
    }
  }
}

///|
impl @runtime.RuntimeHook for CwaSpy with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for CwaSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// The records a scenario starts with.
priv struct CwaSeed {
  mut out_id : String
  mut peer_id : String
  mut other_peer_id : String
  mut link_id : String
}

///|
async fn cwa_on_both(
  label : String,
  expected : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> Unit raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("cwa_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  assert_eq(
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres,
    "sqlite: " + expected + "\npostgres: " + expected,
  )
}

///|
fn cwa_on_trig(name : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name~, event_deps=[
      @core.EventDepSpec::new(
        name + "_trig",
        "Trig",
        mutation_type=@core.MutationEventKind::Create,
      ),
    ]),
  )
}

///|
/// Facts `Trig(mode)` and `Peer(label)`.
///
/// `out_writer` owns the entity `Out`. Of its columns, `tagged` belongs to
/// `tag_writer`, `serial` to a sequence that accepts manual values, `attempt`
/// is the fence of an external process and `due_note` is written by a
/// scheduled trigger. `Out` also holds the foreign keys of two relations to
/// `Peer`: `OutPlain`, which no computation owns, and `OutLinked`, which
/// `linked_writer` owns.
///
/// `peer_writer` owns the relation `OutPeer`, whose column `rank` belongs to
/// `rank_writer`.
fn cwa_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cwa",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "Out",
          properties=[
            @core.Property::string("code"),
            @core.Property::string("note", nullable=true),
            @core.Property::string("tagged", nullable=true),
            @core.Property::int("serial", nullable=true),
            @core.Property::int("attempt", nullable=true),
            @core.Property::string("due_note", nullable=true),
            @core.Property::int("due_at", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("out_code", ["code"])],
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("OutPlain"),
          source="Out",
          source_property="plain",
          target="Peer",
          target_property="plain_outs",
          cardinality=@core.Cardinality::ManyToOne,
        ),
        @core.Relation::new(
          name=Some("OutLinked"),
          source="Out",
          source_property="linked",
          target="Peer",
          target_property="linked_outs",
          cardinality=@core.Cardinality::ManyToOne,
        ),
        @core.Relation::new(
          name=Some("OutPeer"),
          source="Out",
          source_property="peers",
          target="Peer",
          target_property="outs",
          cardinality=@core.Cardinality::ManyToMany,
          properties=[
            @core.Property::int("weight", nullable=true),
            @core.Property::int("rank", nullable=true),
          ],
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="out_process",
          host_entity="Out",
          attempt_fence_property="attempt",
          outbox_topic="out.process",
          trigger_match=Some(
            @core.BoolExp::atom(
              "code",
              @core.MatchOp::eq(Json::string("never")),
            ),
          ),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="out_due",
          host_entity="Out",
          due_at_property="due_at",
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="due_note",
              expr=@core.FieldPatchExpr::literal(Json::string("due")),
            ),
          ],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("out_writer"),
          target=@core.BindingTarget::Entity("Out"),
          spec=cwa_on_trig("out_writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("tag_writer"),
          target=@core.BindingTarget::Property(record="Out", property="tagged"),
          spec=cwa_on_trig("tag_writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("out_serial"),
          target=@core.BindingTarget::Property(record="Out", property="serial"),
          spec=@core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="out_serial",
              scope=[
                @core.ScopedSequenceScopeItem::ScalarScope(
                  name="code",
                  scalar_type=@core.ScalarType::String,
                  path="code",
                ),
              ],
              allow_manual_value=true,
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("linked_writer"),
          target=@core.BindingTarget::Relation("OutLinked"),
          spec=cwa_on_trig("linked_writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("peer_writer"),
          target=@core.BindingTarget::Relation("OutPeer"),
          spec=cwa_on_trig("peer_writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("rank_writer"),
          target=@core.BindingTarget::Property(
            record="OutPeer",
            property="rank",
          ),
          spec=cwa_on_trig("rank_writer"),
        ),
      ],
    ),
  ])
}

///|
fn cwa_event_mode(ev : @storage.RecordMutationEvent) -> String {
  match ev.record {
    Some(r) => r.get("mode").bind(@driver.SqlValue::as_text).unwrap_or("")
    None => ""
  }
}

///|
/// The rows computations own: `Out` as `code/note/tagged/serial/attempt/due_note`
/// and `OutPeer` as `weight/rank`, and the number of links of the two relations
/// whose foreign key is on `Out`.
async fn cwa_state(ctrl : @runtime.Controller) -> String raise Error {
  let show = fn(r : @storage.Record, keys : Array[String]) -> String {
    keys
    .map(fn(k) {
      match r.get(k) {
        Some(@driver.SqlValue::Text(s)) => s
        Some(@driver.SqlValue::Int(n)) => n.to_string()
        _ => "-"
      }
    })
    .join("/")
  }
  let outs = ctrl
    .find_records("Out")
    .map(fn(r) {
      show(r, ["code", "note", "tagged", "serial", "attempt", "due_note"])
    })
  outs.sort()
  let links = ctrl
    .find_relations("OutPeer")
    .map(fn(r) { show(r, ["weight", "rank"]) })
  links.sort()
  "Out=[" +
  outs.join(" ") +
  "] OutPlain=" +
  ctrl.find_relations("OutPlain").length().to_string() +
  " OutLinked=" +
  ctrl.find_relations("OutLinked").length().to_string() +
  " OutPeer=[" +
  links.join(" ") +
  "]"
}

///|
/// Starts from one row `Out(code=seed)`, two `Peer` rows and one `OutPeer` link to the
/// first, each written by its owner. Then one `Trig` row is created and the computation
/// `writer` runs `write`; an error it raises is recorded and handled. Returns
/// the outcome of the write, the rows afterwards and the events propagated.
async fn cwa_run(
  driver : &@driver.DatabaseDriver,
  writer : String,
  write : async (
    @runtime.ComputationContext,
    CwaSeed,
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise @runtime.RuntimeError,
) -> String raise Error {
  let schema = cwa_schema()
  let seed : CwaSeed = {
    out_id: "",
    peer_id: "",
    other_peer_id: "",
    link_id: "",
  }
  let outcomes : Array[String] = []
  let cbs = @computations.ComputationCallbacks::new()
  for
    name in [
      "out_writer", "tag_writer", "linked_writer", "peer_writer", "rank_writer",
    ] {
    cbs.register_custom_handlers(
      name,
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        resolve_target_ids=Some(fn(_ctx, _ev) {
          match name {
            "tag_writer" => [seed.out_id]
            "rank_writer" => [seed.link_id]
            _ => []
          }
        }),
        apply_event=Some(async fn(
          ctx,
          ev,
          _hid,
          _cur,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          let emitted : Array[@storage.RecordMutationEvent] = []
          match (cwa_event_mode(ev), name) {
            ("seed_out", "out_writer") => {
              let rec = ctx.create_owned_entity(
                "Out",
                Map([("code", cwa_text("seed")), ("serial", cwa_int(7L))]),
                emitted,
              )
              seed.out_id = rec.id().unwrap_or("")
            }
            ("seed_link", "peer_writer") => {
              let rec = ctx.create_owned_relation(
                "OutPeer",
                seed.out_id,
                seed.peer_id,
                emitted,
                properties=Map([("weight", cwa_int(1L))]),
              )
              seed.link_id = rec.id().unwrap_or("")
            }
            ("go", _) =>
              if name == writer {
                try {
                  write(ctx, seed, emitted)
                  outcomes.push("written")
                } catch {
                  err => {
                    outcomes.push(cwa_outcome(err))
                    if emitted.length() > 0 {
                      outcomes.push("reported " + emitted.length().to_string())
                    }
                  }
                }
              }
            _ => ()
          }
          @runtime.ComputationOutput::Skip
        }),
      ),
    )
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let spy : CwaSpy = { events: [], }
  ctrl.register_hook(spy)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  seed.peer_id = tw
    .create_fact("Peer", Map([("label", cwa_text("p"))]))
    .id()
    .unwrap_or("")
  seed.other_peer_id = tw
    .create_fact("Peer", Map([("label", cwa_text("q"))]))
    .id()
    .unwrap_or("")
  let _ = tw.create_fact("Trig", Map([("mode", cwa_text("seed_out"))]))
  let _ = tw.create_fact("Trig", Map([("mode", cwa_text("seed_link"))]))
  spy.events.clear()
  let _ = tw.create_fact("Trig", Map([("mode", cwa_text("go"))]))
  outcomes.join(",") +
  " " +
  cwa_state(ctrl) +
  " propagated=[" +
  spy.events.join(",") +
  "]"
}

///|
/// Runs one write of a computation that makes several and records its outcome.
async fn cwa_attempt(
  outcomes : Array[String],
  write : async () -> Unit raise @runtime.RuntimeError,
) -> Unit noraise {
  try {
    write()
    outcomes.push("written")
  } catch {
    err => outcomes.push(cwa_outcome(err))
  }
}

///|
/// What a refused write leaves behind: the rows the scenario started with and
/// no event.
fn cwa_refused(entity : String, field : String) -> String {
  "refused(" +
  entity +
  "." +
  field +
  ") Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[]"
}

// Creating a row of an owned entity.

///|
async test "computation write authorization: creating an owned row with the foreign key of a relation no computation owns is refused" {
  cwa_on_both("create_plain_fk", cwa_refused("Out", "plain"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("plain", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating an owned row with the foreign key of a relation another computation owns is refused" {
  cwa_on_both("create_linked_fk", cwa_refused("Out", "linked"), async fn(
    driver,
  ) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("linked", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating an owned row with an empty foreign key is refused" {
  cwa_on_both("create_null_fk", cwa_refused("Out", "plain"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("plain", @driver.SqlValue::Null)]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating an owned row with a column another computation owns is refused" {
  cwa_on_both("create_derived", cwa_refused("Out", "tagged"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("tagged", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating the host row of an external process with its fence column is refused" {
  cwa_on_both("create_fence", cwa_refused("Out", "attempt"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("attempt", cwa_int(99L))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating an owned row with a column a scheduled trigger writes is refused" {
  cwa_on_both("create_due", cwa_refused("Out", "due_note"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Out",
        Map([("code", cwa_text("new")), ("due_note", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating a row of an entity the computation does not own is refused" {
  cwa_on_both("create_other", cwa_refused("Peer", "*"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_entity(
        "Peer",
        Map([("label", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: creating an owned row with its own columns and a manual sequence value is accepted" {
  cwa_on_both(
    "create_ok",
    "written Out=[new/n/-/41/-/- seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[Create Out]",
    async fn(driver) {
      cwa_run(driver, "out_writer", async fn(
        ctx,
        _seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.create_owned_entity(
          "Out",
          Map([
            ("id", cwa_text("chosen")),
            ("code", cwa_text("new")),
            ("note", cwa_text("n")),
            ("serial", cwa_int(41L)),
          ]),
          emitted,
        )
      })
    },
  )
}

// Updating rows of an owned entity.

///|
async test "computation write authorization: updating an owned row with the foreign key of a relation no computation owns is refused" {
  cwa_on_both("update_plain_fk", cwa_refused("Out", "plain"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
        Map([("note", cwa_text("n")), ("plain", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: updating an owned row with the foreign key of a relation another computation owns is refused" {
  cwa_on_both("update_linked_fk", cwa_refused("Out", "linked"), async fn(
    driver,
  ) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
        Map([("linked", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: updating a column of an owned row another computation owns is refused" {
  cwa_on_both("update_derived", cwa_refused("Out", "tagged"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
        Map([("tagged", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: updating the fence column of an external process is refused" {
  cwa_on_both("update_fence", cwa_refused("Out", "attempt"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
        Map([("attempt", cwa_int(99L))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: updating rows of an entity the computation does not own is refused" {
  cwa_on_both("update_other", cwa_refused("Peer", "*"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Peer",
        @storage.MatchExp::All,
        Map([("label", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: updating an owned row with its own columns, and with the number it has, is accepted" {
  cwa_on_both(
    "update_ok",
    "written Out=[seed/n/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[Update Out]",
    async fn(driver) {
      cwa_run(driver, "out_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.update_owned_entity(
          "Out",
          @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
          Map([("note", cwa_text("n")), ("serial", cwa_int(7L))]),
          emitted,
        )
      })
    },
  )
}

///|
async test "computation write authorization: updating an owned row with another number is refused" {
  cwa_on_both("update_number", cwa_refused("Out", "serial"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
        Map([("note", cwa_text("n")), ("serial", cwa_int(8L))]),
        emitted,
      )
    })
  })
}

// Creating or updating a row of an owned entity by key.

///|
async test "computation write authorization: upserting an owned row with the foreign key of a relation no computation owns is refused" {
  cwa_on_both("upsert_plain_fk", cwa_refused("Out", "plain"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        Map([("code", cwa_text("seed")), ("plain", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: upserting an owned row with the foreign key of a relation another computation owns is refused" {
  cwa_on_both("upsert_linked_fk", cwa_refused("Out", "linked"), async fn(
    driver,
  ) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        Map([("code", cwa_text("new")), ("linked", cwa_text(seed.peer_id))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: upserting an owned row with a column another computation owns is refused" {
  cwa_on_both("upsert_derived", cwa_refused("Out", "tagged"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        Map([("code", cwa_text("seed")), ("tagged", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: upserting an owned row with the fence column of an external process is refused" {
  cwa_on_both("upsert_fence", cwa_refused("Out", "attempt"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        Map([("code", cwa_text("seed")), ("attempt", cwa_int(99L))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: upserting a row of an entity the computation does not own is refused" {
  cwa_on_both("upsert_other", cwa_refused("Peer", "*"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.upsert_owned_entity_by_key(
        "Peer",
        ["label"],
        Map([("label", cwa_text("forged"))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: upserting owned rows with their own columns is accepted" {
  cwa_on_both(
    "upsert_ok",
    "written Out=[new/i/-/3/-/- seed/u/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[Update Out,Create Out]",
    async fn(driver) {
      cwa_run(driver, "out_writer", async fn(
        ctx,
        _seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.upsert_owned_entity_by_key(
          "Out",
          ["code"],
          Map([("code", cwa_text("seed")), ("note", cwa_text("u"))]),
          emitted,
        )
        let _ = ctx.upsert_owned_entity_by_key(
          "Out",
          ["code"],
          Map([
            ("code", cwa_text("new")),
            ("note", cwa_text("i")),
            ("serial", cwa_int(3L)),
          ]),
          emitted,
        )
      })
    },
  )
}

// Deleting rows of an owned entity.

///|
async test "computation write authorization: deleting rows of an entity the computation does not own is refused" {
  cwa_on_both("delete_other", cwa_refused("Peer", "*"), async fn(driver) {
    cwa_run(driver, "out_writer", async fn(
      ctx,
      _seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.delete_owned_entity("Peer", @storage.MatchExp::All, emitted)
    })
  })
}

///|
async test "computation write authorization: deleting an owned row is accepted" {
  cwa_on_both(
    "delete_ok",
    "written Out=[] OutPlain=0 OutLinked=0 OutPeer=[] propagated=[Delete OutPeer,Delete Out]",
    async fn(driver) {
      cwa_run(driver, "out_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.delete_owned_entity(
          "Out",
          @storage.MatchExp::Eq("id", cwa_text(seed.out_id)),
          emitted,
        )
      })
    },
  )
}

// Writing links of an owned relation.

///|
async test "computation write authorization: creating a link with a column another computation owns is refused" {
  cwa_on_both("link_derived", cwa_refused("OutPeer", "rank"), async fn(driver) {
    cwa_run(driver, "peer_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.create_owned_relation(
        "OutPeer",
        seed.out_id,
        seed.other_peer_id,
        emitted,
        properties=Map([("weight", cwa_int(2L)), ("rank", cwa_int(9L))]),
      )
    })
  })
}

///|
async test "computation write authorization: updating a column of an owned link another computation owns is refused" {
  cwa_on_both("link_update_derived", cwa_refused("OutPeer", "rank"), async fn(
    driver,
  ) {
    cwa_run(driver, "peer_writer", async fn(
      ctx,
      seed,
      emitted,
    ) -> Unit raise @runtime.RuntimeError {
      let _ = ctx.update_owned_relation_by_id(
        "OutPeer",
        seed.link_id,
        Map([("rank", cwa_int(9L))]),
        emitted,
      )
    })
  })
}

///|
async test "computation write authorization: writing links of a relation the computation does not own is refused" {
  let state = " Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[]"
  cwa_on_both(
    "link_other",
    "refused(OutPlain.*),refused(OutPlain.*),refused(OutPlain.*)" + state,
    async fn(driver) {
      let outcomes : Array[String] = []
      let last = cwa_run(driver, "peer_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        outcomes.clear()
        try {
          let _ = ctx.create_owned_relation(
            "OutPlain",
            seed.out_id,
            seed.peer_id,
            emitted,
          )
          outcomes.push("written")
        } catch {
          err => outcomes.push(cwa_outcome(err))
        }
        try {
          let _ = ctx.update_owned_relation_by_id(
            "OutPlain",
            seed.out_id,
            Map([]),
            emitted,
          )
          outcomes.push("written")
        } catch {
          err => outcomes.push(cwa_outcome(err))
        }
        let _ = ctx.delete_owned_relation(
          "OutPlain",
          seed.out_id,
          seed.peer_id,
          emitted,
        )
      })
      outcomes.push(last)
      outcomes.join(",")
    },
  )
}

///|
async test "computation write authorization: writing links of an owned relation with its own columns is accepted" {
  cwa_on_both(
    "link_ok",
    "written Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[5/-] propagated=[Update OutPeer]",
    async fn(driver) {
      cwa_run(driver, "peer_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.update_owned_relation_by_id(
          "OutPeer",
          seed.link_id,
          Map([("weight", cwa_int(5L))]),
          emitted,
        )
      })
    },
  )
}

///|
async test "computation write authorization: the computation that owns a relation whose foreign key is on another entity writes its links" {
  cwa_on_both(
    "linked_ok",
    "written Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=1 OutPeer=[1/-] propagated=[Update Out]",
    async fn(driver) {
      cwa_run(driver, "linked_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.create_owned_relation(
          "OutLinked",
          seed.out_id,
          seed.peer_id,
          emitted,
        )
      })
    },
  )
}

// Writing one owned column.

///|
async test "computation write authorization: a computation of one column writes no other column through any of its write methods" {
  let state = " Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[]"
  cwa_on_both(
    "property_other",
    "refused(Out.note),refused(Out.serial),refused(Out.plain),refused(Out.*),refused(OutPeer.rank)" +
    state,
    async fn(driver) {
      let outcomes : Array[String] = []
      let last = cwa_run(driver, "tag_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        outcomes.clear()
        cwa_attempt(outcomes, async fn() -> Unit raise @runtime.RuntimeError {
          ctx.update_owned_property(
            "Out",
            seed.out_id,
            "note",
            cwa_text("forged"),
            emitted,
          )
        })
        cwa_attempt(outcomes, async fn() -> Unit raise @runtime.RuntimeError {
          let _ = ctx.atomic_delta_owned(
            "Out",
            seed.out_id,
            Map([("serial", cwa_int(1L))]),
            emitted,
          )
        })
        cwa_attempt(outcomes, async fn() -> Unit raise @runtime.RuntimeError {
          let _ = ctx.compare_and_set_owned(
            "Out",
            seed.out_id,
            Map([("tagged", cwa_text("t")), ("plain", cwa_text(seed.peer_id))]),
            emitted,
          )
        })
        cwa_attempt(outcomes, async fn() -> Unit raise @runtime.RuntimeError {
          let _ = ctx.compare_and_set_owned(
            "Out",
            seed.out_id,
            Map([]),
            emitted,
          )
        })
        let _ = ctx.compare_and_set_relation_owned(
          "OutPeer",
          seed.link_id,
          Map([("rank", cwa_int(9L))]),
          emitted,
        )
      })
      outcomes.push(last)
      outcomes.join(",")
    },
  )
}

///|
async test "computation write authorization: the computation of one column writes it on an entity and on a relation" {
  cwa_on_both(
    "property_ok",
    "written Out=[seed/-/t2/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[Update Out,Update Out]\nwritten Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/6] propagated=[Update OutPeer,Update OutPeer]",
    async fn(driver) {
      let on_entity = cwa_run(driver, "tag_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        ctx.update_owned_property(
          "Out",
          seed.out_id,
          "tagged",
          cwa_text("t1"),
          emitted,
        )
        let _ = ctx.compare_and_set_owned(
          "Out",
          seed.out_id,
          Map([("tagged", cwa_text("t2"))]),
          emitted,
        )
      })
      let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      let on_relation = cwa_run(other, "rank_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        ctx.update_owned_property(
          "OutPeer",
          seed.link_id,
          "rank",
          cwa_int(5L),
          emitted,
        )
        let _ = ctx.compare_and_set_relation_owned(
          "OutPeer",
          seed.link_id,
          Map([("rank", cwa_int(6L))]),
          emitted,
        )
      })
      other.close()
      on_entity + "\n" + on_relation
    },
  )
}

// Refused and accepted writes in one invocation.

///|
async test "computation write authorization: a computation continues after a refused write and only its accepted write is propagated" {
  cwa_on_both(
    "continue",
    "refused(Out.plain),written Out=[new/-/-/2/-/- seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[Create Out]",
    async fn(driver) {
      let first : Array[String] = []
      let last = cwa_run(driver, "out_writer", async fn(
        ctx,
        seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        first.clear()
        try {
          let _ = ctx.create_owned_entity(
            "Out",
            Map([("code", cwa_text("bad")), ("plain", cwa_text(seed.peer_id))]),
            emitted,
          )
          first.push("written")
        } catch {
          err => first.push(cwa_outcome(err))
        }
        let _ = ctx.create_owned_entity(
          "Out",
          Map([("code", cwa_text("new")), ("serial", cwa_int(2L))]),
          emitted,
        )
      })
      first.push(last)
      first.join(",")
    },
  )
}

///|
async test "computation write authorization: a column the entity does not have is reported as unknown" {
  cwa_on_both(
    "unknown",
    "unknown(Out.missing) Out=[seed/-/-/7/-/-] OutPlain=0 OutLinked=0 OutPeer=[1/-] propagated=[]",
    async fn(driver) {
      cwa_run(driver, "out_writer", async fn(
        ctx,
        _seed,
        emitted,
      ) -> Unit raise @runtime.RuntimeError {
        let _ = ctx.create_owned_entity(
          "Out",
          Map([("code", cwa_text("new")), ("missing", cwa_text("x"))]),
          emitted,
        )
      })
    },
  )
}

// Rows an asynchronous computation hands over.

///|
/// `Doc` is filled by the asynchronous computation `doc_feed` with one row of
/// `fields`, either at once (`deliver=false`) or when its task is completed.
/// Returns the outcome, the number of `Doc` rows and of links of the relation
/// whose foreign key is on `Doc`.
async fn cwa_async_run(
  driver : &@driver.DatabaseDriver,
  deliver : Bool,
  fields : (String) -> Map[String, @driver.SqlValue],
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwa_doc",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("code")]),
        @core.Entity::new("Doc", properties=[
          @core.Property::string("code"),
          @core.Property::string("tagged", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("DocSrc"),
          source="Doc",
          source_property="src",
          target="Src",
          target_property="docs",
          cardinality=@core.Cardinality::ManyToOne,
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("doc_feed"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="doc_feed",
              data_deps=[
                @core.DataDepSpec::new(
                  "src",
                  RecordDep(
                    record_name="Src",
                    attribute_query=[],
                    match_exp=None,
                  ),
                ),
              ],
              async_config=Some(config),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("doc_tag"),
          target=@core.BindingTarget::Property(record="Doc", property="tagged"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="doc_tag"),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "doc_tag",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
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
  let src_id : Ref[String] = Ref("")
  let eng = @async_computations.AsyncComputationEngine::new()
  eng.register(
    @async_computations.AsyncComputationDef::new(
      "doc_feed",
      @runtime.ComputationTarget::Entity("Doc"),
      data_dep_sources=["Src"],
      config~,
      skip_setup_init=Some(true),
      compute=fn(_ctx, _hid) {
        if deliver || src_id.val == "" {
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::null(),
            freshness_key=None,
          )
        } else {
          @async_computations.AsyncComputeOutcome::SyncEntityRecords([
            fields(src_id.val),
          ])
        }
      },
      async_return=fn(_rctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::EntityRecords([
          fields(src_id.val),
        ])
      },
    ),
  )
  eng.attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  src_id.val = tw
    .create_fact("Src", Map([("code", cwa_text("s1"))]))
    .id()
    .unwrap_or("")
  let outcome = try {
    if deliver {
      for task in eng.list_tasks(driver, "doc_feed") {
        let _ = eng.complete_task_as_worker(
          driver,
          "doc_feed",
          task.id,
          Json::string("done"),
        )
        let _ = eng.handle_async_return(ctrl, "doc_feed", task.id)
      }
    } else {
      let _ = tw.create_fact("Src", Map([("code", cwa_text("s2"))]))
    }
    "written"
  } catch {
    err => cwa_outcome(err)
  }
  outcome +
  " Doc=" +
  ctrl.find_records("Doc").length().to_string() +
  " DocSrc=" +
  ctrl.find_relations("DocSrc").length().to_string()
}

///|
async test "computation write authorization: rows an asynchronous computation returns at once cannot carry the foreign key of a relation" {
  cwa_on_both(
    "sync_records_fk",
    "failed(doc_feed: unowned property 'src' on 'Doc') Doc=0 DocSrc=0",
    async fn(driver) {
      cwa_async_run(driver, false, fn(src_id) {
        Map([("code", cwa_text("d")), ("src", cwa_text(src_id))])
      })
    },
  )
}

///|
async test "computation write authorization: rows a delivered asynchronous result carries cannot hold the foreign key of a relation" {
  cwa_on_both(
    "async_records_fk",
    "failed(doc_feed: unowned property 'src' on 'Doc') Doc=0 DocSrc=0",
    async fn(driver) {
      cwa_async_run(driver, true, fn(src_id) {
        Map([("code", cwa_text("d")), ("src", cwa_text(src_id))])
      })
    },
  )
}

///|
async test "computation write authorization: rows an asynchronous computation returns cannot carry a column another computation owns" {
  cwa_on_both(
    "sync_records_derived",
    "failed(doc_feed: unowned property 'tagged' on 'Doc') Doc=0 DocSrc=0",
    async fn(driver) {
      cwa_async_run(driver, false, fn(_src_id) {
        Map([("code", cwa_text("d")), ("tagged", cwa_text("forged"))])
      })
    },
  )
}

///|
async test "computation write authorization: rows an asynchronous computation returns with their own columns are accepted" {
  cwa_on_both(
    "async_records_ok",
    "written Doc=1 DocSrc=0; written Doc=1 DocSrc=0",
    async fn(driver) {
      let at_once = cwa_async_run(driver, false, fn(_src_id) {
        Map([("code", cwa_text("d"))])
      })
      let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      let delivered = cwa_async_run(other, true, fn(_src_id) {
        Map([("code", cwa_text("d"))])
      })
      other.close()
      at_once + "; " + delivered
    },
  )
}

// Host rows of grouped aggregates.

///|
fn cwa_count_by(
  host_property : String,
  source_property : String,
  auto_create_host : Bool,
  reads~ : Array[String] = [],
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("host_total"),
    target=@core.BindingTarget::Property(record="Host", property="total"),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(record_name="Src", attribute_query=reads),
    ),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(host_property~, source_property~),
      ]),
    ),
    auto_create_host~,
  )
}

///|
/// Creates one `Src` row in a schema that counts `Src` into `Host.total`, and
/// returns the outcome and the hosts afterwards as the values of `columns`.
async fn cwa_host_outcome(
  ctrl : @runtime.Controller,
  src : Map[String, @driver.SqlValue],
  columns : Array[String],
) -> String raise Error {
  let outcome = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Src", src)
    "written"
  } catch {
    err => cwa_outcome(err)
  }
  let hosts = ctrl
    .find_records("Host")
    .map(fn(r) {
      columns
      .map(fn(p) {
        match r.get(p) {
          Some(@driver.SqlValue::Text(s)) => s
          Some(@driver.SqlValue::Int(n)) => n.to_string()
          _ => "-"
        }
      })
      .join("/")
    })
  outcome +
  " Host=[" +
  hosts.join(" ") +
  "] Src=" +
  ctrl.find_records("Src").length().to_string()
}

///|
/// The facts `Src(hk, other)` are counted into `Host.total` as `declared` says.
/// The handle the application registers for that binding is a built-in count
/// built from `made_up`, a binding of its own on the same column.
async fn cwa_host_run(
  driver : &@driver.DatabaseDriver,
  declared : @core.ComputationBinding,
  made_up : @core.ComputationBinding,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwa_host",
      entities=[
        @core.Entity::new(
          "Host",
          properties=[
            @core.Property::string("k", nullable=true),
            @core.Property::string("alt", nullable=true),
            @core.Property::int("total", nullable=true),
          ],
          constraints=[
            @core.UniqueConstraint::new("host_k", ["k"]),
            @core.UniqueConstraint::new("host_alt", ["alt"]),
          ],
        ),
        @core.Entity::new("Src", properties=[
          @core.Property::string("hk"),
          @core.Property::string("other"),
        ]),
      ],
      computation_bindings=[declared],
    ),
  ])
  let registry = @computations.builtin_computation_registry(schema)
  registry.register_binding_factory("Count", fn(
    id,
    target,
    _binding,
  ) raise @runtime.RuntimeError {
    @computations.build_computation_handle_from_binding(
      id,
      target,
      made_up,
      schema=Some(schema),
    )
  })
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  ctrl.setup()
  cwa_host_outcome(
    ctrl,
    Map([("hk", cwa_text("h1")), ("other", cwa_text("o1"))]),
    ["k", "alt", "total"],
  )
}

///|
async test "computation write authorization: a grouped aggregate creates no host row when its declaration does not allow it" {
  cwa_on_both("host_undeclared", "refused(Host.*) Host=[] Src=0", async fn(
    driver,
  ) {
    cwa_host_run(
      driver,
      cwa_count_by("k", "hk", false),
      cwa_count_by("k", "hk", true),
    )
  })
}

///|
async test "computation write authorization: a grouped aggregate creates no host row by a key its declaration does not name" {
  cwa_on_both("host_other_key", "refused(Host.id) Host=[] Src=0", async fn(
    driver,
  ) {
    cwa_host_run(
      driver,
      cwa_count_by("k", "hk", true, reads=["other"]),
      cwa_count_by("id", "other", true),
    )
  })
}

///|
async test "computation write authorization: a grouped aggregate creates the host row its declaration allows" {
  cwa_on_both("host_declared", "written Host=[h1/-/1] Src=1", async fn(driver) {
    let declared = cwa_count_by("k", "hk", true)
    cwa_host_run(driver, declared, declared)
  })
}

///|
/// The declared binding `Host.total` creates missing hosts by `key`, a column
/// of `Host`: `id`; `name`, which the computation `name_writer` owns;
/// `attempt`, the fence of an external process; `owner`, the foreign key of a
/// relation no computation owns; or `agent`, the foreign key of a relation the
/// computation `agent_writer` owns. Says so when the declarations are refused.
async fn cwa_host_key_run(
  driver : &@driver.DatabaseDriver,
  key : (String, String),
) -> String raise Error {
  let to_peer = fn(name : String, property : String) {
    @core.Relation::new(
      name=Some(name),
      source="Host",
      source_property=property,
      target="Peer",
      target_property=property + "_hosts",
      cardinality=@core.Cardinality::OneToOne,
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwa_host_key",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "Host",
          properties=[
            @core.Property::string("name", nullable=true),
            @core.Property::int("attempt", nullable=true),
            @core.Property::int("total", nullable=true),
          ],
          constraints=[
            @core.UniqueConstraint::new("host_name", ["name"]),
            @core.UniqueConstraint::new("host_attempt", ["attempt"]),
          ],
          indexes=[
            @core.IndexSpec::new("host_owner", ["owner"], unique=true),
            @core.IndexSpec::new("host_agent", ["agent"], unique=true),
          ],
        ),
        @core.Entity::new("Src", properties=[
          @core.Property::string("text"),
          @core.Property::int("number"),
          @core.Property::string("peer"),
        ]),
      ],
      relations=[to_peer("HostOwner", "owner"), to_peer("HostAgent", "agent")],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="host_process",
          host_entity="Host",
          attempt_fence_property="attempt",
          outbox_topic="host.process",
        ),
      ],
      computation_bindings=[
        cwa_count_by(key.0, key.1, true),
        @core.ComputationBinding::new(
          id=Some("name_writer"),
          target=@core.BindingTarget::Property(record="Host", property="name"),
          spec=cwa_on_trig("name_writer"),
        ),
        @core.ComputationBinding::new(
          id=Some("agent_writer"),
          target=@core.BindingTarget::Relation("HostAgent"),
          spec=cwa_on_trig("agent_writer"),
        ),
      ],
    ),
  ]) catch {
    InvalidComputation(detail~, ..) => return "not compiled(" + detail + ")"
    err => raise err
  }
  let cbs = @computations.ComputationCallbacks::new()
  for name in ["name_writer", "agent_writer"] {
    cbs.register_custom_handlers(
      name,
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        resolve_target_ids=Some(fn(_ctx, _ev) { [] }),
        apply_event=Some(fn(_ctx, _ev, _hid, _cur) {
          @runtime.ComputationOutput::Skip
        }),
      ),
    )
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let peer_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Peer", Map([("label", cwa_text("p"))]))
    .id()
    .unwrap_or("")
  let outcome = cwa_host_outcome(
    ctrl,
    Map([
      ("text", cwa_text("t1")),
      ("number", cwa_int(5L)),
      ("peer", cwa_text(peer_id)),
    ]),
    ["name", "attempt", "total"],
  )
  outcome +
  " t1=" +
  ctrl
  .find_records("Host", match_exp=@storage.MatchExp::Eq("id", cwa_text("t1")))
  .length()
  .to_string() +
  " HostOwner=" +
  ctrl.find_relations("HostOwner").length().to_string() +
  " HostAgent=" +
  ctrl.find_relations("HostAgent").length().to_string()
}

///|
async test "computation write authorization: a grouped aggregate creates no host row by a column another computation owns" {
  cwa_on_both(
    "host_key_derived",
    "not compiled(key column 'Host.name' is not one computation 'host_total' can write)",
    async fn(driver) { cwa_host_key_run(driver, ("name", "text")) },
  )
}

///|
async test "computation write authorization: a grouped aggregate creates no host row by the fence column of an external process" {
  cwa_on_both(
    "host_key_fence",
    "not compiled(key column 'Host.attempt' is not one computation 'host_total' can write)",
    async fn(driver) { cwa_host_key_run(driver, ("attempt", "number")) },
  )
}

///|
async test "computation write authorization: a grouped aggregate creates no host row by the foreign key of a relation another computation owns" {
  cwa_on_both(
    "host_key_linked",
    "not compiled(key column 'Host.agent' is not one computation 'host_total' can write)",
    async fn(driver) { cwa_host_key_run(driver, ("agent", "peer")) },
  )
}

///|
async test "computation write authorization: a grouped aggregate creates the host row its declaration keys by id" {
  cwa_on_both(
    "host_key_id",
    "written Host=[-/-/1] Src=1 t1=1 HostOwner=0 HostAgent=0",
    async fn(driver) { cwa_host_key_run(driver, ("id", "text")) },
  )
}

///|
async test "computation write authorization: a grouped aggregate creates the host row its declaration keys by the foreign key of a relation no computation owns" {
  cwa_on_both(
    "host_key_owner",
    "written Host=[-/-/1] Src=1 t1=0 HostOwner=1 HostAgent=0",
    async fn(driver) { cwa_host_key_run(driver, ("owner", "peer")) },
  )
}

// Outputs the scheduler writes for a computation.

///|
/// The computation `item_calc` is bound to `target`. It returns `output` for
/// the row `Item(code=i)` when that row is created or, when `target` is a
/// dictionary entry, when a `Trig` row is created; it runs `write` first if one
/// is given. `reported` is the target its handle reports when it is not
/// `target` itself. Returns the outcome of creating the two rows, the rows of
/// `Item` as `a/b`, the links of the relation whose foreign key is on `Item`,
/// and the two dictionary entries.
async fn cwa_output_run(
  driver : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  output : @runtime.ComputationOutput,
  reported~ : @runtime.ComputationTarget? = None,
  write~ : (async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError)? = None,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwa_output",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("code"),
          @core.Property::int("a", nullable=true),
          @core.Property::int("b", nullable=true),
          @core.Property::boolean(
            @core.hard_deletion_property_name,
            nullable=true,
          ),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("ItemPeer"),
          source="Item",
          source_property="peer",
          target="Peer",
          target_property="items",
          cardinality=@core.Cardinality::ManyToOne,
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("own", @core.ScalarType::Int),
        @core.RealDictionary::new("other", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("item_calc"),
          target~,
          spec=cwa_on_trig("item_calc"),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "item_calc",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, hid, _deps) {
        match hid {
          Some(_) => output
          None => @runtime.ComputationOutput::Skip
        }
      }),
      resolve_target_ids=Some(fn(_ctx, _ev) { [] }),
      apply_event=Some(async fn(
        ctx,
        _ev,
        _hid,
        _cur,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        match write {
          Some(w) => w(ctx)
          None => ()
        }
        output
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
  match reported {
    Some(other) =>
      ctrl.register_custom_computation_binding_factory("item_calc", fn(
        id,
        _target,
        binding,
      ) raise @runtime.RuntimeError {
        @computations.build_computation_handle_from_binding(
          id,
          other,
          binding,
          schema=Some(schema),
          callbacks=Some(cbs),
        )
      })
    None => ()
  }
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact(
    "Peer",
    Map([("id", cwa_text("p1")), ("label", cwa_text("p"))]),
  )
  let outcome = try {
    let _ = tw.create_fact(
      "Item",
      Map([("id", cwa_text("i1")), ("code", cwa_text("i"))]),
    )
    let _ = tw.create_fact("Trig", Map([("mode", cwa_text("go"))]))
    "written"
  } catch {
    err => cwa_outcome(err)
  }
  let items = ctrl
    .find_records("Item")
    .map(fn(r) {
      ["a", "b"]
      .map(fn(p) {
        match r.get(p) {
          Some(@driver.SqlValue::Int(n)) => n.to_string()
          _ => "-"
        }
      })
      .join("/")
    })
  outcome +
  " Item=[" +
  items.join(" ") +
  "] ItemPeer=" +
  ctrl.find_relations("ItemPeer").length().to_string() +
  " own=" +
  @debug.to_string(ctrl.get_global_value("own")) +
  " other=" +
  @debug.to_string(ctrl.get_global_value("other"))
}

///|
fn cwa_item_columns(columns : Array[String]) -> @core.BindingTarget {
  @core.BindingTarget::Properties(
    record="Item",
    properties=ReadOnlyArray::from_array(columns),
  )
}

///|
fn cwa_output_failed(column : String) -> String {
  "failed(item_calc: unowned property '" +
  column +
  "' on 'Item') Item=[] ItemPeer=0 own=None other=None"
}

///|
async test "computation write authorization: a record patch with a column outside the declared target fails the computation" {
  cwa_on_both("patch_column", cwa_output_failed("b"), async fn(driver) {
    cwa_output_run(
      driver,
      cwa_item_columns(["a"]),
      @runtime.ComputationOutput::RecordPatch(
        Map([("a", cwa_int(1L)), ("b", cwa_int(2L))]),
      ),
    )
  })
}

///|
async test "computation write authorization: a record patch with the foreign key of a relation fails the computation" {
  cwa_on_both("patch_fk", cwa_output_failed("peer"), async fn(driver) {
    cwa_output_run(
      driver,
      cwa_item_columns(["a", "b"]),
      @runtime.ComputationOutput::RecordPatch(
        Map([("a", cwa_int(1L)), ("peer", cwa_text("p1"))]),
      ),
    )
  })
}

///|
async test "computation write authorization: a record patch that deletes the row fails the computation when the target does not declare it" {
  cwa_on_both(
    "patch_delete",
    cwa_output_failed(@core.hard_deletion_property_name),
    async fn(driver) {
      cwa_output_run(
        driver,
        cwa_item_columns(["a", "b"]),
        @runtime.ComputationOutput::RecordPatch(
          Map([
            (@core.hard_deletion_property_name, @driver.SqlValue::Bool(true)),
          ]),
        ),
      )
    },
  )
}

///|
async test "computation write authorization: outputs within the declared target are written" {
  let deletion = @core.hard_deletion_property_name
  let deleted = @driver.SqlValue::Bool(true)
  let cases : Array[(@core.BindingTarget, @runtime.ComputationOutput, String)] = [
    (
      cwa_item_columns(["a", "b"]),
      @runtime.ComputationOutput::RecordPatch(
        Map([("a", cwa_int(1L)), ("b", cwa_int(2L))]),
      ),
      "written Item=[1/2] ItemPeer=0 own=None other=None",
    ),
    (
      cwa_item_columns(["b"]),
      @runtime.ComputationOutput::Value(cwa_int(3L)),
      "written Item=[-/3] ItemPeer=0 own=None other=None",
    ),
    (
      @core.BindingTarget::Property(record="Item", property="a"),
      @runtime.ComputationOutput::Value(cwa_int(4L)),
      "written Item=[4/-] ItemPeer=0 own=None other=None",
    ),
    (
      cwa_item_columns(["a", deletion]),
      @runtime.ComputationOutput::RecordPatch(Map([(deletion, deleted)])),
      "written Item=[] ItemPeer=0 own=None other=None",
    ),
    (
      @core.BindingTarget::Property(record="Item", property=deletion),
      @runtime.ComputationOutput::Value(deleted),
      "written Item=[] ItemPeer=0 own=None other=None",
    ),
    (
      @core.BindingTarget::Global("own"),
      @runtime.ComputationOutput::Value(cwa_int(5L)),
      "written Item=[-/-] ItemPeer=0 own=Some(Int(5)) other=None",
    ),
  ]
  for i, c in cases {
    let (target, output, expected) = c
    cwa_on_both("output_ok_" + i.to_string(), expected, async fn(driver) {
      cwa_output_run(driver, target, output)
    })
  }
}

///|
async test "computation write authorization: a computation of one dictionary entry writes no other entry" {
  let run = async fn(driver : &@driver.DatabaseDriver, key : String) {
    cwa_output_run(
      driver,
      @core.BindingTarget::Global("own"),
      @runtime.ComputationOutput::Skip,
      write=Some(async fn(ctx) -> Unit raise @runtime.RuntimeError {
        ctx.set_owned_global_value(key, cwa_int(6L))
      }),
    )
  }
  cwa_on_both(
    "global_other",
    "refused(_RealDictionary_.other) Item=[-/-] ItemPeer=0 own=None other=None",
    async fn(driver) { run(driver, "other") },
  )
  cwa_on_both(
    "global_own",
    "written Item=[-/-] ItemPeer=0 own=Some(Int(6)) other=None",
    async fn(driver) { run(driver, "own") },
  )
}

///|
async test "computation write authorization: a handle that repeats a declared column writes the declared target" {
  cwa_on_both(
    "repeated_column",
    "written Item=[7/-] ItemPeer=0 own=None other=None",
    async fn(driver) {
      cwa_output_run(
        driver,
        cwa_item_columns(["a"]),
        @runtime.ComputationOutput::Value(cwa_int(7L)),
        reported=Some(
          @runtime.ComputationTarget::Properties(record="Item", properties=[
            "a", "a",
          ]),
        ),
      )
    },
  )
}
