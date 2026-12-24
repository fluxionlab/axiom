// The built-in computations go by the schema of the controller their registry is
// given to. A registry has no schema of its own, so there is none to be mistaken
// about, and one registry serves controllers with different schemas.

///|
/// `Total.sum` adds up `Item.amount`; both have `scale` digits after the point.
fn rfc_schema(scale : Int32) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "rfc",
      entities=[
        @core.Entity::new("Total", properties=[
          @core.Property::string("name"),
          @core.Property::decimal(
            "sum",
            precision=18,
            scale~,
            computation=Some(
              Summation(
                @core.SummationSpec::new(
                  record_name="Item",
                  property_name=Some("items"),
                  value_field="amount",
                ),
              ),
            ),
          ),
        ]),
        @core.Entity::new("Item", properties=[
          @core.Property::decimal("amount", precision=18, scale~),
        ]),
      ],
      relations=[
        @core.Relation::new(
          source="Item",
          source_property="total",
          target="Total",
          target_property="items",
          cardinality=ManyToOne,
        ),
      ],
    ),
  ])
}

///|
/// The sum of one item of 1.25, or of 1 where there are no digits after the point.
async fn rfc_sum(
  registry : @runtime.ComputationRegistry,
  scale : Int32,
) -> String raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(
    rfc_schema(scale),
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let total = writer
    .create_fact("Total", Map([("name", @driver.SqlValue::Text("t"))]))
    .id()
    .unwrap()
  let amount = @core.DecimalValue::from_string(
    if scale == 0 {
      "1"
    } else {
      "1.25"
    },
  )
  let item = writer
    .create_fact("Item", Map([("amount", @driver.SqlValue::Decimal(amount))]))
    .id()
    .unwrap()
  let relation = rfc_schema(scale).relations[0].name
  let _ = writer.create_relation(relation, item, total)
  let sum = match ctrl.find_records("Total")[0].get("sum") {
    Some(Decimal(value)) => value.to_string()
    other => @debug.to_string(other)
  }
  driver.close()
  sum
}

///|
async test "one registry computes for each controller by the schema of that controller" {
  let registry = @computations.builtin_computation_registry()
  let sums = []
  for scale in ([0, 2, 4, 0] : Array[Int32]) {
    sums.push(rfc_sum(registry, scale))
  }
  assert_eq(sums, ["1", "1.25", "1.2500", "1"])
}

///|
/// A factory of the application for an operator, in place of the built-in one.
fn rfc_mine(
  _id : String,
  _target : @runtime.ComputationTarget,
  _binding : @core.ComputationBinding,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  raise @runtime.RuntimeError::Unsupported("mine")
}

///|
async test "of the built-in factory and one of the application for the same operator the last registered is used" {
  let registry = @computations.builtin_computation_registry()
  registry.register_binding_factory("Summation", rfc_mine)
  let mine = rfc_sum(registry, 2) catch {
    @runtime.RuntimeError::Unsupported(message) => message
    err => raise err
  }
  assert_eq(mine, "mine")
  @computations.register_builtin_computations(registry)
  assert_eq(rfc_sum(registry, 2), "1.25")
}
