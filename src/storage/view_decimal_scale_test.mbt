// A view compares two decimal columns by what they are worth, also when they
// keep a different number of places.

///|
/// `Bid` is a table of its own, `Cap` a foreign key of its source.
fn vds_schema() -> @core.Schema raise @core.SchemaError {
  let relations : Array[@core.Relation] = []
  for base in [("Bid", @core.Cardinality::ManyToMany), ("Cap", ManyToOne)] {
    let (name, cardinality) = base
    let property = name.to_lower()
    relations.push(
      @core.Relation::new(
        name=Some(name),
        source="Offer",
        source_property=property,
        target="Limit",
        target_property=property + "_offers",
        cardinality~,
      ),
    )
    for view in [("Same", @core.ScalarCompareOp::Eq), ("Below", Lt)] {
      relations.push(
        @core.Relation::filtered(
          name=name + view.0,
          base_relation=name,
          source="Offer",
          source_property=property + view.0,
          target="Limit",
          target_property=property + view.0 + "_offers",
          cardinality~,
          match_exp=FieldRef(lhs="source.price", op=view.1, rhs="target.price"),
        ),
      )
    }
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "vds",
      entities=[
        @core.Entity::new("Offer", properties=[
          @core.Property::decimal("price", precision=10, scale=2),
        ]),
        @core.Entity::new("Limit", properties=[
          @core.Property::decimal("price", precision=10, scale=4),
        ]),
        @core.Entity::filtered(
          "OfferSame",
          base_entity="Offer",
          match_exp=FieldRef(lhs="price", op=Eq, rhs="cap.price"),
        ),
      ],
      relations~,
    ),
  ])
}

///|
async fn vds_check(driver : &@driver.DatabaseDriver) -> Unit {
  let cap = @kernel.Cap::mint()
  let storage = @storage.ERStorage::new(vds_schema(), driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []
  let text = fn(value : String) { @driver.SqlValue::Text(value) }
  let _ = storage.create(
    cap,
    driver,
    "Limit",
    Map([("id", text("limit")), ("price", text("1.5000"))]),
    events,
  )
  for offer in [("low", "1.49"), ("same", "1.50"), ("over", "2.00")] {
    let _ = storage.create(
      cap,
      driver,
      "Offer",
      Map([("id", text(offer.0)), ("price", text(offer.1))]),
      events,
    )
    for name in ["Bid", "Cap"] {
      let _ = storage.create_relation(
        cap,
        driver,
        name,
        offer.0,
        "limit",
        events,
      )
    }
  }
  let lines : Array[String] = []
  for name in ["BidSame", "BidBelow", "CapSame", "CapBelow"] {
    let offers = storage
      .find_relations(driver, name)
      .map(link => {
        guard link.get("source_id") is Some(Text(id)) else { "?" }
        id
      })
    lines.push(name + ": " + offers.join(" "))
  }
  let offers = storage
    .find(driver, "OfferSame")
    .map(offer => offer.id().unwrap())
  lines.push("OfferSame: " + offers.join(" "))
  let told = events
    .filter(event => event.record_name.has_suffix("Same"))
    .map(event => event.record_name)
  told.sort()
  lines.push("told: " + told.join(" "))
  assert_eq(lines, [
    "BidSame: same", "BidBelow: low", "CapSame: same", "CapBelow: low", "OfferSame: same",
    "told: BidSame CapSame OfferSame",
  ])
}

///|
async test "a view compares decimals of a different scale by their value (SQLite)" {
  vds_check(@driver.SqliteDriver::open_memory())
}

///|
async test "a view compares decimals of a different scale by their value (PostgreSQL)" {
  @driver.with_isolated_pg_db("vds", async fn(pg) { vds_check(pg) })
}
