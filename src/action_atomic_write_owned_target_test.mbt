// An atomic write of an action writes facts, as `update_fact` does. A column or
// a dictionary entry that a declaration owns is refused, whichever kind of
// declaration it is, and nothing is written.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// `Own` has a column of every kind that belongs to a declaration, and `free`,
/// which belongs to none.
fn aao_schema() -> @core.Schema raise Error {
  let never = @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name="t"),
  )
  let bind = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(id=Some(id), target~, spec=never)
  }
  let zero = Some(@core.DefaultValueSpec::literal(Json::number(0.0)))
  let int = fn(name : String) { @core.Property::int(name, nullable=true) }
  let counter = fn(name : String) {
    @core.Property::int(name, nullable=true, default_value=zero)
  }
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let set = fn(property : String, value : Json) {
    @core.FieldPatchSpec::new(
      property~,
      expr=@core.FieldPatchExpr::literal(value),
    )
  }
  let machine = fn(record : String, owned_properties : Array[String]) {
    @core.ComputationBinding::new(
      id=Some(record + "_phase"),
      target=Properties(
        record~,
        properties=ReadOnlyArray::from_array(
          ["phase", "ver", ..owned_properties],
        ),
      ),
      spec=RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="phase",
          version_property=Some("ver"),
          owned_properties~,
          states=["wait", "run", "end"].map(s => @core.StateNodeSpec::new(s)),
          initial_state="wait",
          transfers=[
            @core.RecordStateTransferSpec::new(
              current="wait",
              next="run",
              trigger_record="Cmd",
              target_id_path="of",
            ),
          ],
        ),
      ),
    )
  }
  let interaction = fn(
    name : String,
    visibility : @core.InteractionVisibility,
    conditions : @core.Conditions?,
  ) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      visibility~,
      conditions~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "aao",
      entities=[
        @core.Entity::new("Cmd", properties=[@core.Property::string("of")]),
        @core.Entity::new("Peer", properties=[@core.Property::int("size")]),
        @core.Entity::new("Own", properties=[
          counter("free"),
          @core.Property::int("inline", nullable=true, computation=Some(never)),
          int("bound"),
          int("pair_a"),
          int("pair_b"),
          text("looks_at"),
          int("looked_up"),
          @core.Property::string(
            "step",
            nullable=true,
            computation=Some(
              StateMachine(
                @core.StateMachineSpec::new(
                  states=[
                    @core.StateNodeSpec::new("s0"),
                    @core.StateNodeSpec::new("s1"),
                  ],
                  initial_state="s0",
                  transfers=[
                    @core.StateTransferSpec::new(
                      current="s0",
                      next="s1",
                      trigger_record="Cmd",
                      target_id_path="of",
                    ),
                  ],
                ),
              ),
            ),
          ),
          @core.Property::int("serial", nullable=true),
          int("due_at"),
          int("due_hits"),
        ]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("phase", nullable=false),
          @core.Property::int("ver", nullable=false),
          int("tries"),
          counter("fence"),
          counter("shared"),
          int("done_at"),
        ]),
        @core.Entity::new("Doc", properties=[
          @core.Property::string("phase", nullable=false),
          @core.Property::int("ver", nullable=false),
          counter("fence"),
        ]),
        @core.Entity::new("In1", properties=[int("p"), counter("q")]),
        @core.Entity::new("In2", properties=[int("p"), counter("s")]),
        @core.Entity::merged("Both", input_entities=["In1", "In2"], common_properties=[
          int("p"),
        ]),
        @core.Entity::new("Made", properties=[int("n")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("OwnPeer"),
          source="Own",
          source_property="peer",
          target="Peer",
          target_property="owners",
          cardinality=ManyToOne,
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("free_key", Int),
        @core.RealDictionary::new("bound_key", Int),
        @core.RealDictionary::new(
          "inline_key",
          Int,
          computation=Some(Count(@core.CountSpec::new(record_name="Own"))),
        ),
      ],
      interactions=[
        interaction("Act", Public, None),
        interaction(
          "ProtectedAct",
          Protected,
          Some(
            @core.Conditions::single(
              @core.Condition::new("ok", handler_name=Some("ok")),
            ),
          ),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="job",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="job",
          state_property=Some("phase"),
          trigger_state=Some("run"),
          on_completed=[
            set("phase", Json::string("end")),
            @core.FieldPatchSpec::new(property="done_at", expr=NowMs),
          ],
          co_owned_properties=["shared"],
        ),
        @core.ExternalProcessSpec::new(
          name="doc",
          host_entity="Doc",
          attempt_fence_property="fence",
          outbox_topic="doc",
          co_owned_properties=["ver"],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Own",
          due_at_property="due_at",
          on_due_patches=[set("due_hits", Json::number(1.0))],
        ),
      ],
      computation_bindings=[
        bind("bound", Property(record="Own", property="bound")),
        bind("pair", Properties(record="Own", properties=["pair_a", "pair_b"])),
        @core.ComputationBinding::new(
          id=Some("look"),
          target=Property(record="Own", property="looked_up"),
          spec=Lookup(
            @core.LookupSpec::new(
              pointer_property="looks_at",
              target_entity="Peer",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="looked_up",
                  target_property="size",
                ),
              ],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("serial"),
          target=Property(record="Own", property="serial"),
          spec=ScopedSequence(
            @core.ScopedSequenceSpec::new(name="serial", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="looks_at",
                scalar_type=String,
                path="looks_at",
              ),
            ]),
          ),
        ),
        machine("Job", ["tries"]),
        machine("Doc", []),
        bind("both_p", Property(record="Both", property="p")),
        bind("made", Entity("Made")),
        bind("own_peer", Relation("OwnPeer")),
        bind("bound_key", Global("bound_key")),
      ],
    ),
  ])
}

///|
async fn aao_controller(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let schema = aao_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      callbacks=Some(rcl_callbacks()),
    ),
  )
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  ctrl.register_condition("ok", _ => true)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for entity in ["Peer", "Own", "Job", "Doc", "In1"] {
    let row = Map([("id", rcl_text("r"))])
    match entity {
      "Peer" => row["size"] = Int(1L)
      "Own" => row["looks_at"] = rcl_text("r")
      _ => ()
    }
    ignore(tw.create_fact(entity, row))
  }
  ctrl
}

///|
/// What came of `write` in an action of `interaction`: what was refused, or
/// what it gave, or another error.
async fn aao_try(
  ctrl : @runtime.Controller,
  interaction : String,
  write : async (@runtime.ActionWriteContext) -> String raise Error,
) -> String {
  let outcome = Ref("not run")
  ctrl.register_action(interaction, async fn(w, _ctx) {
    outcome.val = write(w) catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
        "refused \{entity}.\{field}"
      err => @debug.to_string(err)
    }
  })
  let result = ctrl.dispatch(interaction, @runtime.InteractionContext::new())
  assert_true(result.error is None)
  outcome.val
}

///|
/// The two atomic writes of `target`. The value compared with is the one
/// stored, so that only the owner is a reason not to write.
async fn aao_atomic_writes(
  ctrl : @runtime.Controller,
  interaction : String,
  target : @storage.AtomicTarget,
  stored : @driver.SqlValue,
) -> Array[String] {
  [
    aao_try(ctrl, interaction, async fn(w) {
      @debug.to_string(w.atomic_increment(target, Int(5L)))
    }),
    aao_try(ctrl, interaction, async fn(w) {
      @debug.to_string(w.atomic_compare_and_set(target, stored, Int(7L)))
    }),
  ]
}

///|
/// The rows of a merged entity are written under the names of its inputs, and
/// those of `Made` are its computation's: there the whole record is refused.
/// Shown for each column are what became of `update_fact`, `atomic_increment`
/// and `atomic_compare_and_set`, and whether the row is what it was.
async test "an atomic write of an action to a column that a declaration owns is refused as update_fact is" {
  let columns = [
    ("Own", "inline"),
    ("Own", "bound"),
    ("Own", "pair_a"),
    ("Own", "pair_b"),
    ("Own", "looked_up"),
    ("Own", "step"),
    ("Own", "serial"),
    ("Own", "due_hits"),
    ("Own", "peer"),
    ("Job", "phase"),
    ("Job", "ver"),
    ("Job", "tries"),
    ("Job", "fence"),
    ("Job", "shared"),
    ("Job", "done_at"),
    ("In1", "p"),
    ("Both", "*"),
    ("Made", "*"),
  ]
  for interaction in ["Act", "ProtectedAct"] {
    let actual = rcl_on_both("aao_columns", async fn(driver) {
      let ctrl = aao_controller(driver)
      let id = @storage.MatchExp::Eq("id", rcl_text("r"))
      let lines : Array[String] = []
      for pair in columns {
        let (entity, name) = pair
        let property = match (entity, name) {
          ("Both", "*") => "p"
          (_, "*") => "n"
          _ => name
        }
        let before = ctrl.find_records(entity)
        let stored = before
          .get(0)
          .bind(row => row.get(property))
          .unwrap_or(@driver.SqlValue::Null)
        let ordinary = aao_try(ctrl, interaction, async fn(w) {
          w
          .update_fact(entity, id, Map([(property, Int(7L))]))
          .length()
          .to_string()
        })
        let writes = aao_atomic_writes(
          ctrl,
          interaction,
          RecordField(entity~, record_id="r", property~),
          stored,
        )
        let unchanged = ctrl.find_records(entity) == before
        lines.push(
          "\{entity}.\{name}: " +
          [ordinary, ..writes, unchanged.to_string()].join(" | "),
        )
      }
      lines.join("\n")
    })
    let wanted = columns.map(pair => {
      let refused = "refused \{pair.0}.\{pair.1}"
      "\{pair.0}.\{pair.1}: \{refused} | \{refused} | \{refused} | true"
    })
    assert_eq((interaction, actual), (interaction, wanted.join("\n")))
  }
}

///|
/// A protected action may change a column it shares with an external process
/// where it names the attempt or the version it has seen. An atomic write names
/// the row and, when it compares, the column itself: that is enough only where
/// the column is the version.
async test "an atomic write of a protected action to a column shared with an external process is refused unless it names the version" {
  let actual = rcl_on_both("aao_shared", async fn(driver) {
    let ctrl = aao_controller(driver)
    let writes = aao_atomic_writes(
      ctrl,
      "ProtectedAct",
      RecordField(entity="Job", record_id="r", property="shared"),
      Int(0L),
    )
    let fenced = aao_try(ctrl, "ProtectedAct", async fn(w) {
      let seen = @storage.MatchExp::And(
        Eq("id", rcl_text("r")),
        Eq("fence", Int(0L)),
      )
      let rows = w.update_fact("Job", seen, Map([("shared", Int(9L))]))
      "wrote \{rows.length()}"
    })
    let version = ctrl.find_records("Doc")[0].get("ver").unwrap()
    let versions = aao_atomic_writes(
      ctrl,
      "ProtectedAct",
      RecordField(entity="Doc", record_id="r", property="ver"),
      version,
    )
    let stored = [
      ctrl.find_records("Job")[0].get("shared"),
      ctrl.find_records("Doc")[0].get("ver"),
    ]
    [..writes, fenced, ..versions, @debug.to_string(stored)].join(" | ")
  })
  assert_eq(
    actual, "refused Job.shared | refused Job.shared | wrote 1 | refused Doc.ver | true | [Some(Int(9)), Some(Int(7))]",
  )
}

///|
/// The state computations keep is in the dictionary too, under keys that begin
/// with `__axiom_`, and so is what external processes settled with.
async test "an atomic write of an action to a dictionary entry that a declaration owns is refused" {
  let keys = [
    "inline_key", "bound_key", "__axiom_state__:x", "__axiom_ep_settled__:job", "__axiom_mine",
  ]
  let actual = rcl_on_both("aao_keys", async fn(driver) {
    let ctrl = aao_controller(driver)
    let entries = async fn() {
      driver
      .query("SELECT * FROM \"_RealDictionary_\" ORDER BY \"key\"", [])
      .map(row => @debug.to_string(row))
    }
    let lines : Array[String] = []
    for key in keys {
      let before = entries()
      let stored = if key == "inline_key" {
        @driver.SqlValue::Int(1L)
      } else {
        Null
      }
      let writes = aao_atomic_writes(ctrl, "Act", GlobalKey(key), stored)
      let unchanged = entries() == before
      lines.push("\{key}: " + [..writes, unchanged.to_string()].join(" | "))
    }
    lines.join("\n")
  })
  let wanted = keys.map(key => {
    let refused = "refused _RealDictionary_.\{key}"
    "\{key}: \{refused} | \{refused} | true"
  })
  assert_eq(actual, wanted.join("\n"))
}

///|
/// A key the database would store as another is no way to an owned entry. With
/// a NUL it is a key of its own on SQLite, and none on PostgreSQL.
async test "an atomic write of an action to a dictionary entry with a NUL in its key leaves the owned one alone" {
  for interaction in ["Act", "ProtectedAct"] {
    let actual = rcl_on_both("aao_nul_keys", async fn(driver) {
      let ctrl = aao_controller(driver)
      let before = ctrl.get_global_value("inline_key")
      let writes = aao_atomic_writes(
        ctrl,
        interaction,
        GlobalKey("inline_key\u{0}x"),
        Int(5L),
      ).map(told => if told.contains("cannot store") { "refused" } else { told })
      let unchanged = ctrl.get_global_value("inline_key") == before
      [..writes, unchanged.to_string()].join(" | ")
    })
    assert_eq(
      (interaction, actual),
      (
        interaction, "sqlite: Int(5) | true | true; postgres: refused | refused | true",
      ),
    )
  }
}

///|
/// The refusal is an error the caller of the dispatch can handle and show.
async test "an atomic write of an action to a dictionary entry with half a surrogate pair in its key fails the dispatch" {
  let half = StringBuilder()
  half.write_string("inline_key")
  half.write_char((0xD800).unsafe_to_char())
  let key = @storage.AtomicTarget::GlobalKey(half.to_string())
  for interaction in ["Act", "ProtectedAct"] {
    let actual = rcl_on_both("aao_half_keys", async fn(driver) {
      let ctrl = aao_controller(driver)
      let before = ctrl.get_global_value("inline_key")
      let lines = []
      for increment in [true, false] {
        ctrl.register_action(interaction, async fn(w, _ctx) {
          if increment {
            ignore(w.atomic_increment(key, Int(5L)))
          } else {
            ignore(w.atomic_compare_and_set(key, Null, Int(7L)))
          }
        })
        let told = try {
          ignore(ctrl.dispatch(interaction, @runtime.InteractionContext::new()))
          "committed"
        } catch {
          @runtime.RuntimeError::Storage(
            @storage.StorageError::InvalidRecord(message),
          ) => message
          err => @debug.to_string(err)
        }
        // Whole characters only, as an error is written out and stored.
        let whole = told
          .iter()
          .all(c => c.to_int() < 0xD800 || c.to_int() > 0xDFFF)
        lines.push((whole && told.contains("cannot store")).to_string())
      }
      lines.push((ctrl.get_global_value("inline_key") == before).to_string())
      lines.join(" ")
    })
    assert_eq((interaction, actual), (interaction, "true true true"))
  }
}

///|
async test "an atomic write of an action to a column or a dictionary entry of no declaration is made" {
  let actual = rcl_on_both("aao_free", async fn(driver) {
    let ctrl = aao_controller(driver)
    let column = aao_atomic_writes(
      ctrl,
      "Act",
      RecordField(entity="Own", record_id="r", property="free"),
      Int(5L),
    )
    let input = aao_atomic_writes(
      ctrl,
      "Act",
      RecordField(entity="In1", record_id="r", property="q"),
      Int(5L),
    )
    let key = aao_atomic_writes(ctrl, "Act", GlobalKey("free_key"), Int(5L))
    let stored = [
      ctrl.find_records("Own")[0].get("free"),
      ctrl.find_records("In1")[0].get("q"),
      ctrl.get_global_value("free_key"),
    ]
    [..column, ..input, ..key, @debug.to_string(stored)].join(" | ")
  })
  assert_eq(
    actual, "Int(5) | true | Int(5) | true | Int(5) | true | [Some(Int(7)), Some(Int(7)), Some(Int(7))]",
  )
}

///|
/// The inputs of a merged entity share a table. A row is one of the input it
/// was made for only, and has the columns of that input; the merged entity and
/// a view are no names to write by.
async test "an atomic write of an action names a row as update_fact does" {
  let actual = rcl_on_both("aao_names", async fn(driver) {
    let ctrl = aao_controller(driver)
    let lines = []
    for
      name in [
        ("In1", "q"),
        ("In2", "s"),
        ("In2", "q"),
        ("In2", "p"),
        ("Both", "q"),
      ] {
      let (entity, property) = name
      let ordinary = aao_try(ctrl, "Act", async fn(w) {
        let of_row = @storage.MatchExp::Eq("id", rcl_text("r"))
        let rows = w.update_fact(entity, of_row, Map([(property, Int(0L))]))
        "wrote \{rows.length()}"
      })
      let writes = aao_atomic_writes(
        ctrl,
        "Act",
        RecordField(entity~, record_id="r", property~),
        Int(5L),
      )
      lines.push("\{entity}.\{property}: " + [ordinary, ..writes].join(" | "))
    }
    lines.join("\n")
  })
  let no_column = "Storage(UnknownProperty(entity=\"In2\", property=\"q\"))"
  let no_row = "Storage(RecordNotFound(entity=\"In2\", id=\"r\"))"
  assert_eq(
    actual,
    [
      "In1.q: wrote 1 | Int(5) | true",
      "In2.s: wrote 0 | \{no_row} | false",
      "In2.q: \{no_column} | \{no_column} | \{no_column}",
      "In2.p: refused In2.p | refused In2.p | refused In2.p",
      "Both.q: refused Both.* | refused Both.* | refused Both.*",
    ].join("\n"),
  )
}
