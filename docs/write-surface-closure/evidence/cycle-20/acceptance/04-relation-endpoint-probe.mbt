///|
/// Cycle 20 acceptance probe: a relation whose source endpoint is another
/// relation (Schema::compile accepts relation names as endpoints,
/// src/core/schema.mbt:3809-3824). Question: when a link of the inner relation
/// is a row other links point at, do link deletion and entity deletion write
/// objects that appendix F does not list?
async test "c20 probe: relation whose endpoint is a relation" {
  let sd = @axiom.SqliteDriver::open_memory()
  let driver : &@axiom.DatabaseDriver = sd
  let a = @axiom.Entity::new("AE", properties=[@axiom.Property::string("label")])
  let b = @axiom.Entity::new("BE", properties=[@axiom.Property::string("label")])
  let c = @axiom.Entity::new("CE", properties=[@axiom.Property::string("label")])
  let r1 = @axiom.Relation::new(
    name=Some("R1"),
    source="AE",
    source_property="bs",
    target="BE",
    target_property="as_",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let r2 = @axiom.Relation::new(
    name=Some("R2"),
    source="R1",
    source_property="cs",
    target="CE",
    target_property="links",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let schema = try {
    @axiom.Schema::compile([
      @axiom.SchemaModule::new("c20", entities=[a, b, c], relations=[r1, r2]),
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
  for rname in ["R1", "R2"] {
    match ctrl.storage.table_map.get_relation(rname) {
      Some(r) => println("layout " + rname + ": " + @debug.to_string(r.layout))
      None => println("layout " + rname + ": none")
    }
  }
  let ae = ctrl.create_fact("AE", Map([("label", @axiom.SqlValue::Text("a"))]))
  let be = ctrl.create_fact("BE", Map([("label", @axiom.SqlValue::Text("b"))]))
  let ce = ctrl.create_fact("CE", Map([("label", @axiom.SqlValue::Text("c"))]))
  let l1 = ctrl.create_relation("R1", ae.id().unwrap(), be.id().unwrap())
  println("R1 link id: " + @debug.to_string(l1.id()))
  let l2 = try {
    Some(ctrl.create_relation("R2", l1.id().unwrap(), ce.id().unwrap()))
  } catch {
    e => {
      println("create R2 error: " + @debug.to_string(e))
      None
    }
  }
  println("R2 created: " + (l2 is Some(_)).to_string())
  async fn counts(c : @axiom.Controller) -> String raise {
    "R1=" +
    c.find_relations("R1").length().to_string() +
    " R2=" +
    c.find_relations("R2").length().to_string() +
    " AE=" +
    c.find_records("AE").length().to_string()
  }
  println("before: " + counts(ctrl))
  let res = try {
    let d = ctrl.delete_fact(
      "AE",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ae.id().unwrap())),
    )
    "deleted " + d.length().to_string()
  } catch {
    e => "delete AE error: " + @debug.to_string(e)
  }
  println(res)
  println("after: " + counts(ctrl))
  driver.close()
}
