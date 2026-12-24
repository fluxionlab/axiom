// A number that does not fit its column is refused without being shown: a sum
// less what was added to it is what the database held, which may be secret.

///|
/// `Purse.held` is secret, and `all` and `Owner.total` are sums of it.
fn dov_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "dov",
      entities=[
        @core.Entity::new("Purse", properties=[
          @core.Property::decimal(
            "held",
            precision=6,
            scale=2,
            sensitivity=Secret,
          ),
        ]),
        @core.Entity::new("Owner", properties=[
          @core.Property::decimal(
            "total",
            precision=6,
            scale=2,
            computation=Some(
              Summation(
                @core.SummationSpec::new(
                  record_name="Purse",
                  value_field="held",
                  property_name=Some("purses"),
                ),
              ),
            ),
          ),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("PurseOwner"),
          source="Purse",
          source_property="owner",
          target="Owner",
          target_property="purses",
          cardinality=ManyToOne,
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("all", Decimal(precision=6, scale=2)),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("all"),
          target=Global("all"),
          spec=Summation(
            @core.SummationSpec::new(record_name="Purse", value_field="held"),
          ),
        ),
      ],
    ),
  ])
}

///|
async test "a decimal that does not fit is refused without the value the database held" {
  let writes : Array[async (@runtime.ActionWriteContext) -> Unit raise Error] = [
    async fn(w) {
      ignore(
        w.atomic_increment(
          RecordField(entity="Purse", record_id="p", property="held"),
          aae_money("200.00"),
        ),
      )
    },
    async fn(w) {
      let fields = Map([("id", rcl_text("q")), ("held", aae_money("200.00"))])
      ignore(w.create_fact("Purse", fields))
    },
  ]
  let actual = rcl_on_both("dov", async fn(driver) {
    let schema = dov_schema()
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let row = Map([("id", rcl_text("p")), ("held", aae_money("9876.54"))])
    ignore(tw.create_fact("Purse", row))
    let lines = []
    for write in writes {
      ctrl.register_action("Act", async fn(w, _ctx) { write(w) })
      let told = try {
        ignore(ctrl.dispatch("Act", @runtime.InteractionContext::new()))
        "committed"
      } catch {
        err => @debug.to_string(err)
      }
      let shown = told.contains("76.54") || told.contains("committed")
      let rows = ctrl.find_records("Purse").length()
      lines.push("\{shown} \{rows} \{aae_value(ctrl.get_global_value("all"))}")
    }
    lines.join(" | ")
  })
  assert_eq(actual, "false 1 9876.54 | false 1 9876.54")
}

///|
/// The sum of one owner is a column of its row.
async test "a sum that does not fit its column is refused without the value" {
  let actual = rcl_on_both("dov_column", async fn(driver) {
    let schema = dov_schema()
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    ignore(tw.create_fact("Owner", Map([("id", rcl_text("o"))])))
    let row = Map([("id", rcl_text("p")), ("held", aae_money("9876.54"))])
    ignore(tw.create_fact("Purse", row))
    ignore(tw.create_relation("PurseOwner", "p", "o"))
    // Nothing of the dictionary is in the way: the other sum is made smaller.
    let less = Map([("id", rcl_text("q")), ("held", aae_money("-9000.00"))])
    ignore(tw.create_fact("Purse", less))
    let more = Map([("id", rcl_text("r")), ("held", aae_money("200.00"))])
    ignore(tw.create_fact("Purse", more))
    ctrl.register_action("Act", async fn(w, _ctx) {
      ignore(w.create_relation("PurseOwner", "r", "o"))
    })
    let told = try {
      ignore(ctrl.dispatch("Act", @runtime.InteractionContext::new()))
      "committed"
    } catch {
      err => @debug.to_string(err)
    }
    let total = ctrl.find_records("Owner").map(r => aae_value(r.get("total")))
    "\{told.contains("76.54")} \{told.contains("committed")} \{told.contains("overflow") || told.contains("not fit")} \{total.join(",")}"
  })
  assert_eq(actual, "false false true 9876.54")
}

///|
/// What a computation hands over for a column comes this way too, and nothing
/// but the computation knows it.
test "a value that does not fit its decimal column is refused without the value" {
  for dialect in ([Sqlite, Postgres] : Array[@driver.Dialect]) {
    let told = try {
      ignore(
        @storage.encode_decimal_for_column(dialect, aae_money("10076.54"), 6, 2),
      )
      "fits"
    } catch {
      @storage.StorageError::InvalidRecord(message) => message
      _ => "another error"
    }
    assert_eq(told, "decimal value does not fit Decimal(6, 2)")
  }
}
