/// A declaration on a view, or on a merged record, that gives a row `_isDeleted_` deletes the row,
/// as one on the record itself does: also where the same patch takes the row out of the view. The
/// row was looked for again in the view once the patch was written, was not found there, and stayed,
/// while the outcome said that it was done (docs/escaped-defects).
///
/// Every scenario runs on SQLite and on PostgreSQL.

///|
let dtv_gone : String = "gone"

///|
fn dtv_text(value : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Text(value)
}

///|
fn dtv_is(column : String, value : String) -> @axiom.BoolExp {
  @axiom.BoolExp::atom(column, @axiom.MatchOp::eq(Json::string(value)))
}

///|
/// Every row begins as `open`: by its default, or by the machine that owns the state.
fn dtv_state(owned : Bool) -> @axiom.Property {
  @axiom.Property::string(
    "st",
    nullable=true,
    default_value=if owned {
      None
    } else {
      Some(@axiom.DefaultValueSpec::literal(Json::string("open")))
    },
  )
}

///|
fn dtv_columns(owned : Bool) -> Array[@axiom.Property] {
  [
    dtv_state(owned),
    @axiom.Property::string("kind", nullable=true),
    @axiom.Property::timestamp("due", nullable=true),
    @axiom.Property::int("fence", nullable=true),
    @axiom.Property::boolean("_isDeleted_", nullable=true),
  ]
}

///|
fn dtv_link_columns(owned : Bool) -> Array[@axiom.Property] {
  [dtv_state(owned), @axiom.Property::boolean("_isDeleted_", nullable=true)]
}

///|
/// What gives `_isDeleted_`, and the row it is about with it. With `leaves` it also takes the row
/// out of the views, which have those that are `open`.
fn dtv_patches(leaves : Bool) -> Array[@axiom.FieldPatchSpec] {
  let set = fn(property : String, value : Json) {
    @axiom.FieldPatchSpec::new(
      property~,
      expr=@axiom.FieldPatchExpr::literal(value),
    )
  }
  let deleted = set("_isDeleted_", Json::boolean(true))
  if leaves {
    [set("st", Json::string(dtv_gone)), deleted]
  } else {
    [deleted]
  }
}

///|
/// Leaves the views by its state, and deletes by a patch.
fn dtv_machine() -> @axiom.ComputationSpec {
  RecordStateMachine(
    @axiom.RecordStateMachineSpec::new(
      state_property="st",
      states=["open", dtv_gone].map(name => @axiom.StateNodeSpec::new(name)),
      initial_state="open",
      owned_properties=["_isDeleted_"],
      transfers=[
        @axiom.RecordStateTransferSpec::new(
          current="open",
          next=dtv_gone,
          trigger_record=@axiom.interaction_event_entity_name,
          target_id_path="payload.id",
          trigger_match=Some(dtv_is("interaction_name", "End")),
          patch_fields=[
            @axiom.FieldPatchSpec::new(
              property="_isDeleted_",
              expr=@axiom.FieldPatchExpr::literal(Json::boolean(true)),
            ),
          ],
        ),
      ],
    ),
  )
}

///|
/// `Doc` and `Memo` are merged in `Paper`. `OpenDoc` is a view of `Doc`, `OpenBig` one of that, and
/// `OpenPaper` one of `Paper`. `Tag` links a `Doc` to a `Box`; `OpenTag` is a view of it.
let dtv_entities : Array[String] = [
  "Doc", "OpenDoc", "OpenBig", "Paper", "OpenPaper",
]

///|
/// `by` deletes rows of `host`.
fn dtv_schema(by : String, host : String, leaves : Bool) -> @axiom.Schema raise {
  let of_links = host == "Tag" || host == "OpenTag"
  let columns = dtv_columns(by == "machine" && !of_links)
  let link_columns = dtv_link_columns(by == "machine" && of_links)
  let view = fn(name : String, base : String, match_exp : @axiom.BoolExp) {
    @axiom.Entity::new(
      name,
      properties=columns,
      filtered=Some(
        @axiom.FilteredEntitySpec::new(base_entity=base, match_exp~),
      ),
    )
  }
  let act = fn(name : String) {
    @axiom.Interaction::public(
      name~,
      action=@axiom.Action::new("act", kind=@axiom.ActionKind::Custom("act")),
    )
  }
  let count = fn(target : @axiom.BindingTarget, record : String) {
    @axiom.ComputationBinding::new(
      target~,
      spec=Count(@axiom.CountSpec::new(record_name=record)),
    )
  }
  let counted = [..dtv_entities, "Tag", "OpenTag"]
  let bindings = [
    ..counted.map(name => count(Global("n\{name}"), name)),
    count(Property(record="Box", property="tags"), "Tag"),
  ]
  if by == "machine" {
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("machine"),
        target=Properties(record=host, properties=["st", "_isDeleted_"]),
        spec=dtv_machine(),
      ),
    )
  }
  let patches = dtv_patches(leaves)
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "dtv",
      entities=[
        @axiom.Entity::new("Doc", properties=columns),
        @axiom.Entity::new("Memo", properties=columns),
        @axiom.Entity::new("Box", properties=[
          @axiom.Property::int("tags", nullable=true),
        ]),
        view("OpenDoc", "Doc", dtv_is("st", "open")),
        view("OpenBig", "OpenDoc", dtv_is("kind", "big")),
        @axiom.Entity::new(
          "Paper",
          merged=Some(
            @axiom.MergedEntitySpec::new(
              input_entities=["Doc", "Memo"],
              common_properties=columns,
            ),
          ),
        ),
        view("OpenPaper", "Paper", dtv_is("st", "open")),
      ],
      relations=[
        @axiom.Relation::new(
          name=Some("Tag"),
          source="Doc",
          source_property="boxes",
          target="Box",
          target_property="docs",
          cardinality=ManyToMany,
          properties=link_columns,
        ),
        @axiom.Relation::new(
          name=Some("OpenTag"),
          source="Doc",
          source_property="open_boxes",
          target="Box",
          target_property="open_docs",
          cardinality=ManyToMany,
          properties=link_columns,
          filtered=Some(
            @axiom.FilteredRelationSpec::new(
              base_relation="Tag",
              match_exp=dtv_is("st", "open"),
            ),
          ),
        ),
      ],
      dictionaries=counted.map(name => {
        @axiom.RealDictionary::new("n\{name}", Int)
      }),
      interactions=["Make", "End"].map(act),
      computation_bindings=bindings,
      scheduled_triggers=if by == "trigger" {
        [
          @axiom.ScheduledTriggerSpec::new(
            name="due",
            host_entity=host,
            due_at_property="due",
            on_due_patches=patches,
          ),
        ]
      } else {
        []
      },
      external_processes=if by == "result" || by == "timeout" {
        [
          @axiom.ExternalProcessSpec::new(
            name="work",
            host_entity=host,
            attempt_fence_property="fence",
            outbox_topic="work",
            timeout_ms=Some(1000L),
            on_completed=patches,
            on_expired=patches,
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
/// Makes `d1` and `d2`, both in every view, has `by` delete the first, and says what is left.
async fn dtv_run(
  db : &@axiom.DatabaseDriver,
  by : String,
  host : String,
  leaves : Bool,
) -> String raise Error {
  let clock = @axiom.ManualClock::new(initial_ms=1000L)
  let rt = @axiom.new_managed_controller(
    dtv_schema(by, host, leaves),
    db,
    clock~,
  )
  let relation = host == "Tag" || host == "OpenTag"
  let links : Array[String] = []
  rt.controller.register_action("Make", async fn(w, _) {
    let _ = w.create_fact("Box", Map([("id", dtv_text("b1"))]))
    for id in ["d1", "d2"] {
      let due = if id == "d1" { 2000L } else { 90000000L }
      let _ = w.create_fact(
        "Doc",
        Map([
          ("id", dtv_text(id)),
          ("kind", dtv_text("big")),
          ("due", @axiom.SqlValue::Int(due)),
        ]),
      )
      let link = w.create_relation("Tag", id, "b1")
      links.push(link.id().unwrap())
    }
  })
  rt.setup()
  let _ = rt.dispatch("Make", @axiom.InteractionContext::new())
  let said = match by {
    "machine" => {
      let id = if relation { links[0] } else { "d1" }
      let _ = rt.dispatch(
        "End",
        @axiom.InteractionContext::new(payload=Map([("id", dtv_text(id))])),
      )
      "done"
    }
    "result" => {
      let outcome = rt.settle_external_process(
        "work",
        "d1",
        1L,
        Completed(Map([])),
      )
      if outcome is Applied(..) {
        "done"
      } else {
        @debug.to_string(outcome)
      }
    }
    _ => {
      // Of the two attempts, both of which have run out, the first is the one of `d1`.
      clock.set(5000L)
      let outcomes = rt.drain_due_triggers(now_ms=Some(5000L), limit=1)
      if outcomes is [Fired(..)] {
        "done"
      } else {
        @debug.to_string(outcomes)
      }
    }
  }
  let left = [
    for name in dtv_entities => {
      "\{name}=" + rt.find_records(name).map(row => row.id().unwrap()).join("+")
    }
  ]
  for name in ["Tag", "OpenTag"] {
    left.push("\{name}=\{rt.find_relations(name).length()}")
  }
  for name in [..dtv_entities, "Tag", "OpenTag"] {
    left.push("n\{name}=\{@debug.to_string(rt.get_global_value("n\{name}"))}")
  }
  left.push("tags=" + @debug.to_string(rt.find_records("Box")[0].get("tags")))
  "\{said}: " + left.join(" ")
}

///|
/// What is left is the same whichever name of the record the declaration goes by.
async fn dtv_check(
  by : String,
  hosts : Array[String],
  left : Int32,
  leaves~ : Array[Bool] = [false, true],
) -> Unit raise Error {
  let wanted : Array[String] = []
  let one = "Some(Int(1))"
  let entity = left == 1
  for name in dtv_entities {
    wanted.push("\{name}=" + (if entity { "d2" } else { "d1+d2" }))
  }
  for name in ["Tag", "OpenTag"] {
    wanted.push("\{name}=1")
  }
  for name in [..dtv_entities, "Tag", "OpenTag"] {
    let gone = entity || name == "Tag" || name == "OpenTag"
    wanted.push("n\{name}=" + (if gone { one } else { "Some(Int(2))" }))
  }
  wanted.push("tags=\{one}")
  let wanted = "done: " + wanted.join(" ")
  for host in hosts {
    for leave in leaves {
      css_on_both("dtv_\{by}", async fn(db) {
        let got = dtv_run(db, by, host, leave)
        assert_eq(
          ("\{by} on \{host}, leaves=\{leave}", got),
          ("\{by} on \{host}, leaves=\{leave}", wanted),
        )
      })
    }
  }
}

///|
async test "deletion through a view: a trigger deletes the row it patches" {
  dtv_check("trigger", dtv_entities, 1)
}

///|
async test "deletion through a view: the result of a process deletes the row" {
  dtv_check("result", dtv_entities, 1)
}

///|
async test "deletion through a view: a process that ran out of time deletes the row" {
  dtv_check("timeout", dtv_entities, 1)
}

///|
async test "deletion through a view: a state machine deletes the row it moves" {
  dtv_check("machine", dtv_entities, 1, leaves=[true])
}

///|
async test "deletion through a view: a state machine deletes the link it moves" {
  dtv_check("machine", ["Tag", "OpenTag"], 2, leaves=[true])
}
