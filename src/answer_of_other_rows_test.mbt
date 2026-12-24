// Whether a grant names a user is up to the grants, so nothing that follows
// events may depend on a view that asks it by `Exists`. Kept in a column that is
// computed from the grants, the same answer can be asked for, and what depends
// on it follows each write of either. So does what asks for a column of the
// record that a path leads to.
//
// Every case runs on SQLite and on PostgreSQL.

///|
fn aor_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn aor_count(name : String, record_name : String) -> @core.RealDictionary {
  @core.RealDictionary::new(
    name,
    @core.ScalarType::Int,
    computation=Some(Count(@core.CountSpec::new(record_name~))),
  )
}

///|
/// `Asked` are the users whose `code` is the `who` of a grant, and `Granted`
/// those whose `granted`, the greatest `level` of these grants, is not null.
/// `NotGranted` are the others. `Led` are those of whose team `on` holds.
fn aor_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "aor",
      entities=[
        @core.Entity::new("User", properties=[
          @core.Property::string("code", nullable=true),
          @core.Property::int(
            "granted",
            nullable=true,
            computation=Some(
              Max(
                @core.MaxSpec::new(
                  record_name="Grant",
                  value_field="level",
                  join_key=Some(
                    KeyEquiJoin(pairs=[
                      @core.KeyEquiJoinPair::new(
                        host_property="code",
                        source_property="who",
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
        @core.Entity::new("Grant", properties=[
          @core.Property::string("who", nullable=true),
          @core.Property::int("level"),
        ]),
        @core.Entity::new("Team", properties=[@core.Property::boolean("on")]),
        @core.Entity::filtered(
          "Asked",
          base_entity="User",
          match_exp=@core.BoolExp::exists(target_entity="Grant", join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="code",
              source_property="who",
            ),
          ]),
        ),
        @core.Entity::filtered(
          "Granted",
          base_entity="User",
          match_exp=@core.BoolExp::atom("granted", IsNotNull),
        ),
        @core.Entity::filtered(
          "NotGranted",
          base_entity="User",
          match_exp=@core.BoolExp::atom("granted", IsNull),
        ),
        @core.Entity::filtered(
          "Led",
          base_entity="User",
          match_exp=@core.BoolExp::atom(
            "team.on",
            @core.MatchOp::eq(Json::boolean(true)),
          ),
        ),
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
      dictionaries=[
        aor_count("granted_users", "Granted"),
        aor_count("other_users", "NotGranted"),
        aor_count("led_users", "Led"),
      ],
    ),
  ])
}

///|
async fn aor_run(driver : &@driver.DatabaseDriver) -> String raise Error {
  let ctrl = @axiom.new_managed_controller(aor_schema(), driver).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let by_id = (id : String) => @storage.MatchExp::Eq("id", aor_text(id))
  let told : Array[String] = []
  // The rows that are read, and the counts that follow the events
  let tell = async fn(what : String) raise Error {
    let ids = async fn(record : String) raise Error {
      let ids = ctrl.find_records(record).map(row => row.id().unwrap_or(""))
      ids.sort()
      ids.join("+")
    }
    let count = async fn(name : String) raise Error {
      match ctrl.get_global_value(name) {
        Some(Int(n)) => n.to_string()
        _ => "none"
      }
    }
    told.push(
      "\{what}: asked \{ids("Asked")}, granted \{ids("Granted")} \{count("granted_users")}, not \{ids("NotGranted")} \{count("other_users")}, led \{ids("Led")} \{count("led_users")}",
    )
  }
  let user = async fn(
    id : String,
    column : String,
    value : String?,
  ) raise Error {
    let value = value.map(aor_text).unwrap_or(@driver.SqlValue::Null)
    let _ = writer.update_fact("User", by_id(id), Map([(column, value)]))
  }
  for team in [("t1", true), ("t2", false)] {
    let _ = writer.create_fact(
      "Team",
      Map([("id", aor_text(team.0)), ("on", Bool(team.1))]),
    )
  }
  let _ = writer.create_fact(
    "User",
    Map([
      ("id", aor_text("u")),
      ("code", aor_text("a")),
      ("team", aor_text("t1")),
    ]),
  )
  let _ = writer.create_fact(
    "User",
    Map([
      ("id", aor_text("v")),
      ("code", aor_text("b")),
      ("team", aor_text("t2")),
    ]),
  )
  tell("two users")
  for grant in [("g", "a"), ("h", "a")] {
    let _ = writer.create_fact(
      "Grant",
      Map([
        ("id", aor_text(grant.0)),
        ("who", aor_text(grant.1)),
        ("level", Int(1L)),
      ]),
    )
  }
  tell("two grants of u")
  let _ = writer.delete_fact("Grant", by_id("h"))
  tell("one of them is gone")
  let _ = writer.update_fact("Grant", by_id("g"), Map([("who", aor_text("b"))]))
  tell("the other is of v")
  user("u", "code", Some("b"))
  tell("u has the code of v")
  user("v", "code", None)
  tell("v has no code")
  let _ = writer.delete_fact("Grant", by_id("g"))
  tell("no grant")
  let _ = writer.update_fact("Team", by_id("t2"), Map([("on", Bool(true))]))
  tell("both teams are on")
  let _ = writer.update_fact("Team", by_id("t1"), Map([("on", Bool(false))]))
  tell("the first is off")
  user("u", "team", Some("t2"))
  tell("u is in the second")
  let _ = writer.delete_fact("Team", by_id("t2"))
  tell("the second is gone")
  told.join("\n")
}

///|
let aor_expected : String =
  #|two users: asked , granted  0, not u+v 2, led u 1
  #|two grants of u: asked u, granted u 1, not v 1, led u 1
  #|one of them is gone: asked u, granted u 1, not v 1, led u 1
  #|the other is of v: asked v, granted v 1, not u 1, led u 1
  #|u has the code of v: asked u+v, granted u+v 2, not  0, led u 1
  #|v has no code: asked u, granted u 1, not v 1, led u 1
  #|no grant: asked , granted  0, not u+v 2, led u 1
  #|both teams are on: asked , granted  0, not u+v 2, led u+v 2
  #|the first is off: asked , granted  0, not u+v 2, led v 1
  #|u is in the second: asked , granted  0, not u+v 2, led u+v 2
  #|the second is gone: asked , granted  0, not u+v 2, led  0

///|
async test "what follows a column computed from other rows, or a path, follows each write of them (SQLite)" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(aor_run(driver), aor_expected)
  driver.close()
}

///|
async test "what follows a column computed from other rows, or a path, follows each write of them (PostgreSQL)" {
  @driver.with_isolated_pg_db("aor", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    assert_eq(aor_run(driver), aor_expected)
  })
}

///|
async test "a side effect that is registered is refused for a view that other rows decide" {
  let ctrl = @axiom.new_managed_controller(
      aor_schema(),
      @driver.SqliteDriver::open_memory(),
    ).controller
  let register = (record_name : String) => {
    try {
      ctrl.register_record_mutation_side_effect(
        @core.RecordMutationSideEffect::new(
          name="on_\{record_name}",
          record_name~,
          handler_name="on_\{record_name}",
        ),
        (_ctx, _event) => None,
      )
      "registered"
    } catch {
      @runtime.RuntimeError::Unsupported(detail) if detail.contains(
          "asks Exists of 'Grant'",
        ) => "refused"
      _ => "another error"
    }
  }
  assert_eq(["Asked", "Granted", "Led", "User"].map(register), [
    "refused", "registered", "registered", "registered",
  ])
}
