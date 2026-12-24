///|
/// Schema for the test-support writer test: a fact entity with a derived
/// property, a second fact entity, and a relation with a plain property.
fn test_writer_schema() -> @core.Schema raise {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "review_count",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
      ),
    ),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let post_tags = @core.Relation::new(
    name=Some("PostTags"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight")],
  )
  @core.Schema::new(entities=[post, tag], relations=[post_tags])
}

///|
async test "test-support writer forwards all seven writes and keeps the derived-field guard" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(
    test_writer_schema(),
    driver,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  controller.setup()
  let writer = controller.test_writer(@test_support.TestCap::mint())

  // create_fact and create_facts_batch
  let post = writer.create_fact(
    "Post",
    Map([("title", @driver.SqlValue::Text("first"))]),
  )
  let pid = post.id().unwrap()
  let tags = writer.create_facts_batch("Tag", [
    Map([("label", @driver.SqlValue::Text("a"))]),
    Map([("label", @driver.SqlValue::Text("b"))]),
  ])
  assert_eq(tags.length(), 2)
  assert_eq(controller.find_records("Tag").length(), 2)
  let ta = tags[0].id().unwrap()
  let tb = tags[1].id().unwrap()

  // update_fact
  let updated = writer.update_fact(
    "Post",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
    Map([("title", @driver.SqlValue::Text("second"))]),
  )
  assert_eq(updated.length(), 1)
  let reread = controller.find_one(
    "Post",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
  )
  assert_eq(
    reread.unwrap().get("title"),
    Some(@driver.SqlValue::Text("second")),
  )

  // create_relation, update_relation, delete_relation
  let link = writer.create_relation(
    "PostTags",
    pid,
    ta,
    properties=Map([("weight", @driver.SqlValue::Int(3L))]),
  )
  assert_eq(link.get("weight"), Some(@driver.SqlValue::Int(3L)))
  let _ = writer.create_relation("PostTags", pid, tb)
  assert_eq(
    controller.find_relations("PostTags", source_id=Some(pid)).length(),
    2,
  )
  let relinked = writer.update_relation(
    "PostTags",
    link.id().unwrap(),
    Map([("weight", @driver.SqlValue::Int(7L))]),
  )
  assert_eq(relinked.get("weight"), Some(@driver.SqlValue::Int(7L)))
  let unlinked = writer.delete_relation("PostTags", pid, tb)
  assert_eq(unlinked.length(), 1)
  assert_eq(
    controller.find_relations("PostTags", source_id=Some(pid)).length(),
    1,
  )

  // delete_fact
  let deleted = writer.delete_fact(
    "Tag",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tb)),
  )
  assert_eq(deleted.length(), 1)
  assert_eq(controller.find_records("Tag").length(), 1)

  // The writer enforces the derived-field guard as the controller does.
  let mut forbidden = false
  try {
    let _ = writer.create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("bad")),
        ("review_count", @driver.SqlValue::Int(99L)),
      ]),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="review_count",
    ) => forbidden = true
    _ => ()
  }
  assert_true(forbidden)
  assert_eq(controller.find_records("Post").length(), 1)
  driver.close()
}
