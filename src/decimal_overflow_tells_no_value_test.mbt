// A number that does not fit its column is refused without being shown: a sum
// less what was added to it is what the database held, which may be secret.

///|
/// `Purse.held` is secret, and `all` is the sum of it.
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
