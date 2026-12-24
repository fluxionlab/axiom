// What an outbox and a side effect are told of a view whose condition asks a
// column of another record, `team.on`: a row that comes into it is made there,
// one that leaves it is deleted, whichever of the two records is written, and
// the row that is told of one that left is as it was in the view. An outbox
// that asks the same in its own condition finds no such column in the event, so
// it is told nothing, or everything, whatever the team is.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// `Led` are the users of a team that is on. The outboxes and the side effect
/// ask for every kind of change, but for `made`, that has the default.
fn tov_schema() -> @core.Schema raise Error {
  let is_on = @core.BoolExp::atom(
    "team.on",
    @core.MatchOp::eq(Json::boolean(true)),
  )
  let outbox = (
    name : String,
    source_record : String,
    match_exp : @core.BoolExp?,
  ) => {
    @core.OutboxSpec::new(
      name~,
      topic=name,
      source_record~,
      mutation_types=[Any],
      match_exp~,
      payload_fields=["code"],
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "tov",
      entities=[
        @core.Entity::new("Team", properties=[@core.Property::boolean("on")]),
        @core.Entity::new("User", properties=[
          @core.Property::string("code", nullable=true),
        ]),
        @core.Entity::filtered("Led", base_entity="User", match_exp=is_on),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Member"),
          source="User",
          source_property="team",
          target="Team",
          target_property="members",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Change",
          action=@core.Action::new("change"),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="effect",
          record_name="Led",
          handler_name="effect",
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="made", topic="made", source_record="Led", payload_fields=[
          "code",
        ]),
        outbox("all", "Led", None),
        outbox("path", "User", Some(is_on)),
        @core.OutboxSpec::new(
          name="path_entered",
          topic="path_entered",
          source_record="User",
          mutation_types=[Any],
          match_exp=Some(is_on),
          trigger_on_enter_match=true,
        ),
        outbox("not_path", "User", Some(@core.BoolExp::not_(is_on))),
      ],
    ),
  ])
}

///|
async fn tov_steps(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let managed = @axiom.new_managed_controller(tov_schema(), driver)
  let ctrl = managed.controller
  let told : Array[String] = []
  let code = (row : @storage.Record?) => {
    match row {
      None => "-"
      Some(row) =>
        match row.get("code") {
          Some(Text(code)) => code
          _ => "no code"
        }
    }
  }
  ctrl.register_side_effect_handler("effect", (_ctx, event) => {
    let kind = match event.kind {
      Create => "create"
      Update => "update"
      Delete => "delete"
      Any => "any"
    }
    told.push(
      "effect \{kind} \{event.record_name} \{event.record_id} \{code(event.old_record)}>\{code(event.record)}",
    )
    None
  })
  let step : Ref[async (@runtime.ActionWriteContext) -> Unit] = Ref(_ctx => ())
  ctrl.register_action("Change", async fn(ctx, _asked) { (step.val)(ctx) })
  ctrl.setup()
  let steps : Array[String] = []
  let mut seen = 0
  let run = async fn(
    name : String,
    change : async (@runtime.ActionWriteContext) -> Unit,
  ) {
    step.val = change
    told.clear()
    let result = ctrl.dispatch("Change", @runtime.InteractionContext::new())
    assert_eq(@debug.to_string(result.error), "None")
    let rows = driver.query(
      "SELECT \"spec_name\", \"mutation_kind\", \"record_id\", \"payload_json\" FROM \"_Outbox_\" ORDER BY \"id\"",
      [],
    )
    for row in rows[seen:] {
      let text = (at : Int32) => {
        match row.get_at(at) {
          Some(Text(text)) => text
          other => @debug.to_string(other)
        }
      }
      told.push("\{text(0)}: \{text(1)} \{text(2)} \{text(3)}")
    }
    seen = rows.length()
    steps.push("\{name}: \{told.join(", ")}")
  }
  let text = (value : String) => @driver.SqlValue::Text(value)
  let u = @storage.MatchExp::Eq("id", text("u"))
  let t = @storage.MatchExp::Eq("id", text("t"))
  run("the team", async fn(ctx) {
    let _ = ctx.create_fact(
      "Team",
      Map([("id", text("t")), ("on", Bool(true))]),
    )
  })
  run("made in it", async fn(ctx) {
    let _ = ctx.create_fact(
      "User",
      Map([("id", text("u")), ("code", text("a")), ("team", text("t"))]),
    )
  })
  run("written in it", async fn(ctx) {
    let _ = ctx.update_fact("User", u, Map([("code", text("b"))]))
  })
  run("left by the team", async fn(ctx) {
    let _ = ctx.update_fact("Team", t, Map([("on", Bool(false))]))
  })
  run("written outside", async fn(ctx) {
    let _ = ctx.update_fact("User", u, Map([("code", text("c"))]))
  })
  run("back by the team", async fn(ctx) {
    let _ = ctx.update_fact("Team", t, Map([("on", Bool(true))]))
  })
  run("left by itself", async fn(ctx) {
    let _ = ctx.update_fact(
      "User",
      u,
      Map([("code", text("d")), ("team", @driver.SqlValue::Null)]),
    )
  })
  run("back by itself", async fn(ctx) {
    let _ = ctx.update_fact("User", u, Map([("team", text("t"))]))
  })
  run("deleted", async fn(ctx) { let _ = ctx.delete_fact("User", u) })
  steps
}

///|
/// `path` and `path_entered` are nowhere, and `not_path` is told of each write of
/// the user, also of one of a team that is on.
let tov_expected : String =
  #|the team: 
  #|made in it: effect create Led u ->a, not_path: create u {"code":"a"}, made: create u {"code":"a"}, all: create u {"code":"a"}
  #|written in it: effect update Led u a>b, not_path: update u {"code":"b"}, all: update u {"code":"b"}
  #|left by the team: effect delete Led u b>-, all: delete u {"code":"b"}
  #|written outside: not_path: update u {"code":"c"}
  #|back by the team: effect create Led u ->c, made: create u {"code":"c"}, all: create u {"code":"c"}
  #|left by itself: effect delete Led u c>-, not_path: update u {"code":"d"}, all: delete u {"code":"c"}
  #|back by itself: effect create Led u ->d, not_path: update u {"code":"d"}, made: create u {"code":"d"}, all: create u {"code":"d"}
  #|deleted: effect delete Led u d>-, all: delete u {"code":"d"}, not_path: delete u {"code":"d"}

///|
async test "an outbox and a side effect of a view are told of each row that enters and leaves it (SQLite)" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(tov_steps(driver).join("\n"), tov_expected)
  driver.close()
}

///|
async test "an outbox and a side effect of a view are told of each row that enters and leaves it (PostgreSQL)" {
  @driver.with_isolated_pg_db("told_of_a_view", async fn(driver) {
    assert_eq(tov_steps(driver).join("\n"), tov_expected)
  })
}
