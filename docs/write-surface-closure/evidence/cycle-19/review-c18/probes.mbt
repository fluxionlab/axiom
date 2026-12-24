///|
/// Review c18 probe C2 (card 2, SW-027 delete_in_tx): an inline foreign key
/// relation hosted on the deleted row, whose referenced end survives. Observed
/// quantity is storage state queried per relation before and after the delete,
/// plus the events `delete_in_tx` collects. Positive control: a join-table
/// relation on the same row (K2). Second control: an inline foreign key hosted
/// on another entity and pointing at the deleted row (K3).
async test "review c18 probe C2: delete_in_tx removes links hosted on the deleted row" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let host = @axiom.Entity::new("HostE", properties=[
    @axiom.Property::string("label"),
  ])
  let tgt = @axiom.Entity::new("TgtE", properties=[
    @axiom.Property::string("label"),
  ])
  let tag = @axiom.Entity::new("TagE", properties=[
    @axiom.Property::string("label"),
  ])
  let refe = @axiom.Entity::new("RefE", properties=[
    @axiom.Property::string("label"),
  ])
  // n:1 from HostE to TgtE: inline foreign key hosted on HostE (table_map.mbt:2428 ff.)
  let host_tgt = @axiom.Relation::new(
    name=Some("HostTgt"),
    source="HostE",
    source_property="tgt",
    target="TgtE",
    target_property="hosts",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  // n:n between HostE and TagE: join table (control, K2)
  let host_tag = @axiom.Relation::new(
    name=Some("HostTag"),
    source="HostE",
    source_property="tags",
    target="TagE",
    target_property="hosts",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  // n:1 from RefE to HostE: inline foreign key hosted on RefE, pointing at HostE (control, K3)
  let ref_host = @axiom.Relation::new(
    name=Some("RefHost"),
    source="RefE",
    source_property="host",
    target="HostE",
    target_property="refs",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "c2",
      entities=[host, tgt, tag, refe],
      relations=[host_tgt, host_tag, ref_host],
    ),
  ])
  let ctrl = @axiom.Controller::new(schema, driver)
  ctrl.setup()
  for rname in ["HostTgt", "HostTag", "RefHost"] {
    match ctrl.storage.table_map.get_relation(rname) {
      Some(r) => println("C2 layout " + rname + ": " + @debug.to_string(r.layout))
      None => println("C2 layout " + rname + ": none")
    }
  }
  let h = ctrl.create_fact("HostE", Map([("label", @axiom.SqlValue::Text("h1"))]))
  let t = ctrl.create_fact("TgtE", Map([("label", @axiom.SqlValue::Text("t1"))]))
  let g = ctrl.create_fact("TagE", Map([("label", @axiom.SqlValue::Text("g1"))]))
  let r = ctrl.create_fact("RefE", Map([("label", @axiom.SqlValue::Text("r1"))]))
  let hid = h.id().unwrap()
  let _ = ctrl.create_relation("HostTgt", hid, t.id().unwrap())
  let _ = ctrl.create_relation("HostTag", hid, g.id().unwrap())
  let _ = ctrl.create_relation("RefHost", r.id().unwrap(), hid)
  async fn counts(c : @axiom.Controller) -> String raise {
    "HostE=" +
    c.find_records("HostE").length().to_string() +
    " TgtE=" +
    c.find_records("TgtE").length().to_string() +
    " TagE=" +
    c.find_records("TagE").length().to_string() +
    " RefE=" +
    c.find_records("RefE").length().to_string() +
    " HostTgt=" +
    c.find_relations("HostTgt").length().to_string() +
    " HostTag=" +
    c.find_relations("HostTag").length().to_string() +
    " RefHost=" +
    c.find_relations("RefHost").length().to_string()
  }
  println("C2 before: " + counts(ctrl))
  let events : Array[@axiom.RecordMutationEvent] = []
  let deleted = @axiom.with_transaction(driver, async fn(tx) {
    ctrl.storage.delete_in_tx(
      tx,
      "HostE",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(hid)),
      events,
    )
  })
  println("C2 deleted rows: " + deleted.length().to_string())
  println("C2 after: " + counts(ctrl))
  for ev in events {
    println(
      "C2 event " +
      @debug.to_string(ev.kind) +
      " " +
      ev.record_name +
      " changed=" +
      @debug.to_string(ev.changed_keys),
    )
  }
  driver.close()
}

