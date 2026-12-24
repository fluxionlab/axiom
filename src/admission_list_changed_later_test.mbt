///|
/// A condition names the callers it lets through in a list. The application wrote the list, and
/// may keep the array it wrote it with: a value added to it, or taken out of it, once the schema
/// is compiled must let nobody through who was refused, nor show a row that was withheld.

///|
/// The only line that differs up to 79a9b9ce, where the condition held the array it was given:
/// `Atom(In(values))` and `Atom(NotIn(values))` (docs/escaped-defects).
fn alc_listed(
  key : String,
  values : Array[Json],
  among : Bool,
) -> @core.BoolExp {
  let op = if among {
    @core.MatchOp::in_(values)
  } else {
    @core.MatchOp::not_in(values)
  }
  @core.BoolExp::atom(key, op)
}

///|
/// The lists the application kept: who may, by the condition of the interaction and by a policy
/// bound to it, who may not, and which rows a reader is shown.
priv struct AlcLists {
  inline : Array[Json]
  bound : Array[Json]
  barred : Array[Json]
  shown : Array[Json]
}

///|
fn alc_one(value : String) -> Array[Json] {
  [Json::string(value)]
}

///|
fn alc_conditions(name : String, match_exp : @core.BoolExp) -> @core.Conditions {
  @core.Conditions::single(
    @core.Condition::new(name, predicate=Some(match_exp)),
  )
}

///|
fn alc_schema(lists : AlcLists) -> @core.Schema raise {
  let guarded = (name : String, conditions : @core.Conditions?) => {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      visibility=Protected,
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new("role", @core.PayloadItemType::Scalar(String)),
        ]),
      ),
      conditions~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "listed",
      entities=[
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      interactions=[
        guarded(
          "inline",
          Some(alc_conditions("may", alc_listed("role", lists.inline, true))),
        ),
        guarded("bound", None),
        guarded(
          "barred",
          Some(
            alc_conditions("may_not", alc_listed("role", lists.barred, false)),
          ),
        ),
        @core.Interaction::public(
          name="read",
          action=@core.Action::new("read", kind=@core.ActionKind::Get),
          data=Some(
            @core.Data::new(
              "Note",
              policy=Some(
                @core.DataPolicy::new(
                  match_exp=Some(alc_listed("text", lists.shown, true)),
                  attribute_query=["text"],
                ),
              ),
            ),
          ),
        ),
      ],
      policy_bindings=[
        @core.PolicyBinding::new(
          interaction_name="bound",
          conditions=alc_conditions(
            "may",
            alc_listed("role", lists.bound, true),
          ),
        ),
      ],
    ),
  ])
}

///|
/// Whom the kernel lets through, and how many of the two rows it shows.
async fn alc_seen(
  driver : &@driver.DatabaseDriver,
  changed : String,
) -> Array[String] {
  let lists : AlcLists = {
    inline: alc_one("admin"),
    bound: alc_one("admin"),
    barred: alc_one("guest"),
    shown: alc_one("admin"),
  }
  let change = () => {
    for list in [lists.inline, lists.bound, lists.shown] {
      list.push(Json::string("guest"))
    }
    lists.barred.clear()
  }
  let schema = alc_schema(lists)
  if changed == "once compiled" {
    change()
  }
  let ctrl = @computations.new_controller(schema, driver)
  for name in ["inline", "bound", "barred"] {
    ctrl.register_action(name, async fn(writer, ctx) {
      let _ = writer.create_fact(
        "Note",
        Map([("text", ctx.payload.get("role").unwrap())]),
      )
    })
  }
  ctrl.setup()
  if changed == "once set up" {
    change()
  }
  let said : Array[String] = []
  for name in ["inline", "bound", "barred"] {
    for role in ["admin", "guest"] {
      let payload = Map([("role", @driver.SqlValue::Text(role))])
      let told = try
        ctrl.dispatch(name, @runtime.InteractionContext::new(payload~))
      catch {
        err =>
          if Debug::to_repr(err).to_string().contains("AdmissionDenied") {
            "refused"
          } else {
            Debug::to_repr(err).to_string()
          }
      } noraise {
        _ => "let through"
      }
      said.push("\{name}: \{role} \{told}")
    }
  }
  driver.execute(
    "INSERT INTO \"Note\" (\"id\", \"text\") VALUES ('of the guest', 'guest')",
    [],
  )
  |> ignore
  let read = ctrl.dispatch("read", @runtime.InteractionContext::new())
  let guests = read.data.filter(row => row.get("text") is Some(Text("guest")))
  said.push(
    "read: \{read.data.length() - guests.length()} of admin, \{guests.length()} of guest",
  )
  said
}

///|
let alc_declared : Array[String] = [
  "inline: admin let through", "inline: guest refused", "bound: admin let through",
  "bound: guest refused", "barred: admin let through", "barred: guest refused", "read: 3 of admin, 0 of guest",
]

///|
/// What is let through or shown and was not declared, by when the lists were changed.
async fn alc_beyond(
  body : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Array[String] {
  let beyond : Array[String] = []
  for changed in ["never", "once compiled", "once set up"] {
    body(async fn(driver) {
      for line in alc_seen(driver, changed) {
        if !alc_declared.contains(line) {
          beyond.push("\{changed}: \{line}")
        }
      }
    })
  }
  beyond
}

///|
async test "an admission list changed later lets nobody else through (sqlite)" {
  let beyond = alc_beyond(async fn(run) {
    let driver = @driver.SqliteDriver::open_memory()
    run(driver)
    @driver.DatabaseDriver::close(driver)
  })
  assert_eq(beyond, [])
}

///|
async test "an admission list changed later lets nobody else through (postgres)" {
  let beyond = alc_beyond(async fn(run) {
    @driver.with_isolated_pg_db("alc", async fn(driver) { run(driver) })
  })
  assert_eq(beyond, [])
}
