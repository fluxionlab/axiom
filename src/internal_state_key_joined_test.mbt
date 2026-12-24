// State under the older key format, for the kinds a schema with a link keeps:
// the matched item of each link, and the exact sum behind a column of whole
// numbers. Read as absent, either would be computed anew without a word; it is
// refused instead. The projection keys go by the schema of
// `internal_state_key_test.mbt`.

///|
/// `Team.active_people` counts the members who are active, by the links of
/// `Membership`; `Team.height` sums their heights into a whole number.
fn iskj_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iskj",
      entities=[
        @core.Entity::new("Team", properties=[
          @core.Property::string("title"),
          @core.Property::int("active_people", nullable=true),
          @core.Property::int("height", nullable=true),
        ]),
        @core.Entity::new("Person", properties=[
          @core.Property::boolean("active"),
          @core.Property::float("height"),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Membership"),
          source="Team",
          source_property="people",
          target="Person",
          target_property="teams",
          cardinality=@core.Cardinality::ManyToMany,
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("k_count"),
          target=@core.BindingTarget::Property(
            record="Team",
            property="active_people",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="Membership",
              property_name=Some("people"),
              match_exp=Some(
                @core.BoolExp::atom(
                  "target.active",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("k_sum"),
          target=@core.BindingTarget::Property(record="Team", property="height"),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="Membership",
              property_name=Some("people"),
              value_field="target.height",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// What is stored of the state, the count and the people.
async fn iskj_dump(driver : &@driver.DatabaseDriver) -> String raise Error {
  let out = StringBuilder()
  for
    q in [
      "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      "SELECT * FROM \"Team\" ORDER BY \"id\"", "SELECT * FROM \"Person\" ORDER BY \"id\"",
    ] {
    for row in driver.query(q, []) {
      out.write_string(@debug.to_string(row.values))
      out.write_string("\n")
    }
  }
  out.to_string()
}

///|
/// The team `t1` with the active member `p1`, whose state is then what the
/// older version would have left: `older` gives its key from the id of the link.
/// A controller that was never set up makes the member inactive and taller.
async fn iskj_scenario(
  older : (String) -> String,
  value : String,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = iskj_schema()
  let controller = fn() {
    @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
  }
  let first = controller()
  first.setup()
  let tw = first.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact(
    "Team",
    Map([("id", isk_text("t1")), ("title", isk_text("t"))]),
  )
  let _ = tw.create_fact(
    "Person",
    Map([
      ("id", isk_text("p1")),
      ("active", @driver.SqlValue::Bool(true)),
      ("height", isk_float(1.5)),
    ]),
  )
  let link = tw.create_relation("Membership", "t1", "p1")
  assert_eq(
    isk_property(first, "Team", "t1", "active_people"),
    Some(isk_int(1L)),
  )
  assert_eq(isk_property(first, "Team", "t1", "height"), Some(isk_int(1L)))
  let key = older(link.id().unwrap())
  isk_store_old_format(driver, key, "value_text", isk_text(value))
  let before = iskj_dump(driver)
  let outcome = try {
    let _ = controller()
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Person",
        @storage.MatchExp::Eq("id", isk_text("p1")),
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("height", isk_float(2.5)),
        ]),
      )
    "accepted"
  } catch {
    e => @debug.to_string(e)
  }
  if !outcome.contains("older key format") || !outcome.contains("upgrade") {
    fail("state under " + key + " was not refused: " + outcome)
  }
  assert_eq(iskj_dump(driver), before)
}

///|
async test "the item of a link stored under the older key format stops the next change" {
  isk_on_both("iskj_old_item", async fn(d) {
    iskj_scenario(
      link => "__axiom_agg_item__:k_count:t1:" + link,
      "{\"present\":true,\"matched\":true,\"value\":1}",
      d,
    )
  })
}

///|
async test "an exact sum stored under the older key format stops the next change" {
  isk_on_both("iskj_old_sum", async fn(d) {
    iskj_scenario(_ => "__axiom_sum__:k_sum:t1", "{\"sum\":1.5,\"count\":1}", d)
  })
}

///|
async test "a projection key tracked under the older key format stops the next change" {
  isk_on_both("iskj_old_kp", async fn(d) {
    isk_old_format_scenario(
      "__axiom_kp_key__:k_slot:[[\"tag\",{\"t\":\"text\",\"v\":\"x\"}]]",
      "value_text",
      isk_text("{\"contributors\":[]}"),
      isk_create_second_item,
      d,
    )
  })
}
