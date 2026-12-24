// Declarations that `Schema::compile` refused for a while and that work: a fence that is advanced
// under another name of the same record, an event entity whose `user_id` has to be there, and one
// that takes no event because none is kept (docs/escaped-defects).
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn dwr_text(value : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Text(value)
}

///|
fn dwr_action(name : String, event? : String) -> @axiom.Interaction {
  @axiom.Interaction::public(
    name~,
    action=@axiom.Action::new("act", kind=@axiom.ActionKind::Custom("act")),
    event_entity_name=event.unwrap_or(@axiom.interaction_event_entity_name),
  )
}

///|
/// The trigger is on `host`; `Doc`, of which `OpenDoc` is a view and which `Paper` merges with
/// `Memo`, has the attempts of a process, and so has `Memo`.
fn dwr_fences(host : String) -> @axiom.Schema raise {
  let columns = [
    @axiom.Property::string("st", nullable=true),
    @axiom.Property::timestamp("due", nullable=true),
    @axiom.Property::int("fence", nullable=true),
  ]
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "dwr",
      entities=[
        @axiom.Entity::new("Doc", properties=columns),
        @axiom.Entity::new("Memo", properties=columns),
        @axiom.Entity::new(
          "OpenDoc",
          properties=columns,
          filtered=Some(
            @axiom.FilteredEntitySpec::new(
              base_entity="Doc",
              match_exp=@axiom.BoolExp::atom(
                "st",
                @axiom.MatchOp::eq(Json::string("open")),
              ),
            ),
          ),
        ),
        @axiom.Entity::new(
          "Paper",
          merged=Some(
            @axiom.MergedEntitySpec::new(
              input_entities=["Doc", "Memo"],
              common_properties=columns,
            ),
          ),
        ),
      ],
      interactions=["Make", "Steal", "Fire"].map(name => dwr_action(name)),
      external_processes=["Doc", "Memo"].map(name => {
        @axiom.ExternalProcessSpec::new(
          name="work_on_\{name}",
          host_entity=name,
          attempt_fence_property="fence",
          outbox_topic="work",
        )
      }),
      scheduled_triggers=[
        @axiom.ScheduledTriggerSpec::new(
          name="late",
          host_entity=host,
          due_at_property="due",
          fence_property=Some("fence"),
          target_interaction=Some("Fire"),
        ),
      ],
    ),
  ])
}

///|
async test "wrongly refused: a trigger goes by a fence that is advanced under another name" {
  for host in ["Doc", "OpenDoc", "Paper"] {
    css_on_both("dwr_fence", async fn(db) {
      let rt = @axiom.new_managed_controller(
        dwr_fences(host),
        db,
        clock=@axiom.ManualClock::new(initial_ms=5000L),
      )
      let fired : Array[@axiom.SqlValue?] = []
      rt.controller.register_action("Make", async fn(w, _) {
        let _ = w.create_fact(
          "Doc",
          Map([
            ("id", dwr_text("d1")),
            ("st", dwr_text("open")),
            ("due", @axiom.SqlValue::Int(2000L)),
          ]),
        )
      })
      let mut under = "Doc"
      rt.controller.register_action("Steal", async fn(w, _) {
        let _ = w.update_fact(
          under,
          @axiom.MatchExp::All,
          Map([("fence", @axiom.SqlValue::Int(9L))]),
        )
      })
      rt.controller.register_action("Fire", (_w, ctx) => {
        fired.push(ctx.payload.get("record_id"))
      })
      rt.setup()
      let _ = rt.dispatch("Make", @axiom.InteractionContext::new())
      for name in ["Doc", "OpenDoc", "Paper"] {
        under = name
        let said = hn_said_later(async fn() {
          let _ = rt.dispatch("Steal", @axiom.InteractionContext::new())
        })
        assert_true(said.contains("DerivedFieldWriteForbidden"), msg=said)
      }
      let outcomes = rt.drain_due_triggers()
      assert_true(outcomes is [Fired(..)], msg=@debug.to_string(outcomes))
      assert_eq(fired, [Some(dwr_text("d1"))])
    })
  }
}

///|
/// `Told` has the events of `Tell` and of `ring`. That it wants a user is said by the column, or
/// by a constraint.
fn dwr_events(by_constraint : Bool) -> @axiom.Schema raise {
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "dwr_events",
      entities=[
        @axiom.Entity::new(
          "Told",
          properties=[
            @axiom.Property::string("interaction_name"),
            @axiom.Property::string("user_id", nullable=by_constraint),
            @axiom.Property::string("payload_json"),
            @axiom.Property::int("created_at"),
          ],
          non_null_constraints=if by_constraint {
            [@axiom.NonNullConstraint::new("told_by", "user_id")]
          } else {
            []
          },
        ),
        @axiom.Entity::new("Doc", properties=[@axiom.Property::string("name")]),
      ],
      interactions=[dwr_action("Tell", event="Told")],
      event_sources=[@axiom.EventSource::new("ring", "Told")],
    ),
  ])
}

///|
async test "wrongly refused: an event entity wants a user, and a dispatch without one is stopped" {
  for by_constraint in [false, true] {
    css_on_both("dwr_user", async fn(db) {
      let rt = @axiom.new_managed_controller(dwr_events(by_constraint), db)
      rt.controller.register_action("Tell", async fn(w, _) {
        let _ = w.create_fact("Doc", Map([("name", dwr_text("a"))]))
      })
      rt.setup()
      let entries : Array[(String, async (@axiom.InteractionContext) -> Unit)] = [
        ("interaction", async fn(ctx) { let _ = rt.dispatch("Tell", ctx) }),
        (
          "event source",
          async fn(ctx) {
            let _ = rt.controller.dispatch_event_source("ring", ctx)
          },
        ),
      ]
      for entry in entries {
        let (name, tell) = entry
        let before = (rt.count("Told"), rt.count("Doc"))
        let said = try {
          tell(@axiom.InteractionContext::new())
          "accepted"
        } catch {
          @axiom.RuntimeError::Storage(
            NonNullConstraintViolation(entity~, property~, ..),
          ) => "\{entity}.\{property} is wanted"
          // As for any other column that is declared not to be null.
          @axiom.RuntimeError::Storage(
            Driver(NotNullViolation(column=Some(column), ..)),
          ) if !by_constraint && column.has_suffix("user_id") =>
            "Told.user_id is wanted"
          err => @debug.to_string(err)
        }
        assert_eq(
          (name, by_constraint, said),
          (name, by_constraint, "Told.user_id is wanted"),
        )
        assert_eq((rt.count("Told"), rt.count("Doc")), before)
        tell(@axiom.InteractionContext::new(user_id=Some("u1")))
        assert_eq(rt.count("Told"), before.0 + 1L)
      }
    })
  }
}

///|
/// The entity named for the events is a view, which takes no rows, and wants a user, whom the
/// dispatch of a trigger never has. Nothing is written to it where the event is not kept.
async test "wrongly refused: an event that is not kept names an entity that could not take it" {
  for persistence in [@axiom.EventPersistence::Ephemeral, TelemetryStream] {
    css_on_both("dwr_unkept", async fn(db) {
      let columns = [
        @axiom.Property::string("interaction_name"),
        @axiom.Property::string("user_id", nullable=false),
      ]
      let schema = @axiom.Schema::compile([
        @axiom.SchemaModule::new(
          "dwr",
          entities=[
            @axiom.Entity::new("Base", properties=columns),
            @axiom.Entity::new(
              "Log",
              properties=columns,
              filtered=Some(
                @axiom.FilteredEntitySpec::new(
                  base_entity="Base",
                  match_exp=@axiom.BoolExp::atom(
                    "interaction_name",
                    @axiom.MatchOp::eq(Json::string("Go")),
                  ),
                ),
              ),
            ),
            @axiom.Entity::new("Doc", properties=[
              @axiom.Property::string("st", nullable=true),
              @axiom.Property::timestamp("due", nullable=true),
            ]),
          ],
          interactions=[
            dwr_action("Make"),
            @axiom.Interaction::public(
              name="Go",
              action=@axiom.Action::new("go", kind=Custom("go")),
              event_entity_name="Log",
              persistence~,
            ),
          ],
          event_sources=[@axiom.EventSource::new("ring", "Log", persistence~)],
          scheduled_triggers=[
            @axiom.ScheduledTriggerSpec::new(
              name="go_on",
              host_entity="Doc",
              due_at_property="due",
              target_interaction=Some("Go"),
            ),
          ],
        ),
      ])
      let rt = @axiom.new_managed_controller(
        schema,
        db,
        clock=@axiom.ManualClock::new(initial_ms=5000L),
      )
      rt.controller.register_action("Make", async fn(w, _) {
        let _ = w.create_fact(
          "Doc",
          Map([("id", dwr_text("d1")), ("due", @axiom.SqlValue::Int(2000L))]),
        )
      })
      rt.controller.register_action("Go", async fn(w, _) {
        let _ = w.update_fact("Doc", All, Map([("st", dwr_text("gone"))]))
      })
      rt.setup()
      let _ = rt.dispatch("Make", @axiom.InteractionContext::new())
      let outcomes = rt.drain_due_triggers()
      assert_true(outcomes is [Fired(..)], msg=@debug.to_string(outcomes))
      assert_eq(rt.find_records("Doc").map(it => it.get("st")), [
        Some(dwr_text("gone")),
      ])
      let _ = rt.controller.dispatch_event_source(
        "ring",
        @axiom.InteractionContext::new(),
      )
      assert_eq(rt.count("Base"), 0L)
    })
  }
}
