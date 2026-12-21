///|
/// Cycle 20 acceptance probe, second part: the two layouts the first probe did
/// not run. R3 is n:1 from an entity to a relation (inline foreign key hosted on
/// the entity, pointing at the relation); R4 is n:n from an entity to a
/// relation (join table, relation as target).
async test "c20 probe 2a: inline foreign key to a relation, join table with a relation target" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let a = @axiom.Entity::new("AE", properties=[@axiom.Property::string("label")])
  let b = @axiom.Entity::new("BE", properties=[@axiom.Property::string("label")])
  let d = @axiom.Entity::new("DE", properties=[@axiom.Property::string("label")])
  let r1 = @axiom.Relation::new(
    name=Some("R1"),
    source="AE",
    source_property="bs",
    target="BE",
    target_property="as_",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let r3 = @axiom.Relation::new(
    name=Some("R3"),
    source="DE",
    source_property="link",
    target="R1",
    target_property="ds",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let r4 = @axiom.Relation::new(
    name=Some("R4"),
    source="DE",
    source_property="links",
    target="R1",
    target_property="dset",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let schema = try {
    @axiom.Schema::compile([
      @axiom.SchemaModule::new("c20b", entities=[a, b, d], relations=[r1, r3, r4]),
    ])
  } catch {
    e => {
      println("compile error: " + @debug.to_string(e))
      return
    }
  }
  let ctrl = @axiom.Controller::new(schema, driver)
  try {
    ctrl.setup()
  } catch {
    e => {
      println("setup error: " + @debug.to_string(e))
      return
    }
  }
  for rname in ["R1", "R3", "R4"] {
    match ctrl.storage.table_map.get_relation(rname) {
      Some(r) => println("layout " + rname + ": " + @debug.to_string(r.layout))
      None => println("layout " + rname + ": none")
    }
  }
  let ae = ctrl.create_fact("AE", Map([("label", @axiom.SqlValue::Text("a"))]))
  let be = ctrl.create_fact("BE", Map([("label", @axiom.SqlValue::Text("b"))]))
  let de = try {
    ctrl.create_fact("DE", Map([("label", @axiom.SqlValue::Text("d"))]))
  } catch {
    e => {
      println("create DE (no link) error: " + @debug.to_string(e))
      driver.close()
      return
    }
  }
  let l1 = ctrl.create_relation("R1", ae.id().unwrap(), be.id().unwrap())
  for rname in ["R3", "R4"] {
    let r = try {
      let _ = ctrl.create_relation(rname, de.id().unwrap(), l1.id().unwrap())
      "created"
    } catch {
      e => "error: " + @debug.to_string(e)
    }
    println("create " + rname + ": " + r)
  }
  let fk = try {
    let _ = ctrl.create_fact(
      "DE",
      Map([
        ("label", @axiom.SqlValue::Text("d2")),
        ("link", @axiom.SqlValue::Text(l1.id().unwrap())),
      ]),
    )
    "created"
  } catch {
    e => "error: " + @debug.to_string(e)
  }
  println("create DE with link field: " + fk)
  println(
    "counts: R1=" +
    ctrl.find_relations("R1").length().to_string() +
    " R3=" +
    ctrl.find_relations("R3").length().to_string() +
    " R4=" +
    ctrl.find_relations("R4").length().to_string() +
    " DE=" +
    ctrl.find_records("DE").length().to_string(),
  )
  driver.close()
}

///|
/// Cycle 20 acceptance probe, second part: the two layouts the first probe did
/// not run. R3 is n:1 from an entity to a relation (inline foreign key hosted on
/// the entity, pointing at the relation); R4 is n:n from an entity to a
/// relation (join table, relation as target).
async test "c20 probe 2b: join table with a relation target only" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let a = @axiom.Entity::new("AE", properties=[@axiom.Property::string("label")])
  let b = @axiom.Entity::new("BE", properties=[@axiom.Property::string("label")])
  let d = @axiom.Entity::new("DE", properties=[@axiom.Property::string("label")])
  let r1 = @axiom.Relation::new(
    name=Some("R1"),
    source="AE",
    source_property="bs",
    target="BE",
    target_property="as_",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let _r3 = @axiom.Relation::new(
    name=Some("R3"),
    source="DE",
    source_property="link",
    target="R1",
    target_property="ds",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let r4 = @axiom.Relation::new(
    name=Some("R4"),
    source="DE",
    source_property="links",
    target="R1",
    target_property="dset",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let schema = try {
    @axiom.Schema::compile([
      @axiom.SchemaModule::new("c20b", entities=[a, b, d], relations=[r1, r4]),
    ])
  } catch {
    e => {
      println("compile error: " + @debug.to_string(e))
      return
    }
  }
  let ctrl = @axiom.Controller::new(schema, driver)
  try {
    ctrl.setup()
  } catch {
    e => {
      println("setup error: " + @debug.to_string(e))
      return
    }
  }
  for rname in ["R1", "R4"] {
    match ctrl.storage.table_map.get_relation(rname) {
      Some(r) => println("layout " + rname + ": " + @debug.to_string(r.layout))
      None => println("layout " + rname + ": none")
    }
  }
  let ae = ctrl.create_fact("AE", Map([("label", @axiom.SqlValue::Text("a"))]))
  let be = ctrl.create_fact("BE", Map([("label", @axiom.SqlValue::Text("b"))]))
  let de = try {
    ctrl.create_fact("DE", Map([("label", @axiom.SqlValue::Text("d"))]))
  } catch {
    e => {
      println("create DE (no link) error: " + @debug.to_string(e))
      driver.close()
      return
    }
  }
  let l1 = ctrl.create_relation("R1", ae.id().unwrap(), be.id().unwrap())
  for rname in ["R4"] {
    let r = try {
      let _ = ctrl.create_relation(rname, de.id().unwrap(), l1.id().unwrap())
      "created"
    } catch {
      e => "error: " + @debug.to_string(e)
    }
    println("create " + rname + ": " + r)
  }
  let fk = try {
    let _ = ctrl.create_fact(
      "DE",
      Map([
        ("label", @axiom.SqlValue::Text("d2")),
        
      ]),
    )
    "created"
  } catch {
    e => "error: " + @debug.to_string(e)
  }
  println("create DE with link field: " + fk)
  println(
    "counts: R1=" +
    ctrl.find_relations("R1").length().to_string() +
    " R4=" +
    ctrl.find_relations("R4").length().to_string() +
    " DE=" +
    ctrl.find_records("DE").length().to_string(),
  )
  driver.close()
}
