///|
/// Test-support writer: seeds fact and relation rows outside an interaction for
/// the tests of this module. It is obtained only through
/// `Controller::test_writer`, whose capability parameter can be minted only
/// inside this module (`internal/test_support`), so code outside the module
/// cannot obtain one. Every method has the name and the parameters of the
/// direct-write method of `Controller` it stands in for and only forwards to
/// it, so each write enforces `DerivedFieldGuard` and propagates reactive
/// computations exactly as that method does.
struct TestWriter {
  controller : Controller
}

///|
/// Returns the test-support writer of this controller. The capability
/// parameter keeps the writer inside this module.
pub fn Controller::test_writer(
  self : Controller,
  _cap : @test_support.TestCap,
) -> TestWriter {
  { controller: self, }
}

///|
/// Test support: creates a fact record as `Controller::create_fact` does.
pub async fn TestWriter::create_fact(
  self : TestWriter,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.controller.create_fact(entity_name, data)
}

///|
/// Test support: creates fact records in one transaction as
/// `Controller::create_facts_batch` does.
pub async fn TestWriter::create_facts_batch(
  self : TestWriter,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  self.controller.create_facts_batch(entity_name, rows)
}

///|
/// Test support: updates fact records as `Controller::update_fact` does.
pub async fn TestWriter::update_fact(
  self : TestWriter,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
) -> Array[@storage.Record] raise RuntimeError {
  self.controller.update_fact(entity_name, match_exp, patch)
}

///|
/// Test support: deletes fact records as `Controller::delete_fact` does.
pub async fn TestWriter::delete_fact(
  self : TestWriter,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Array[@storage.Record] raise RuntimeError {
  self.controller.delete_fact(entity_name, match_exp)
}

///|
/// Test support: creates a relation link as `Controller::create_relation` does.
pub async fn TestWriter::create_relation(
  self : TestWriter,
  relation_name : String,
  source_id : String,
  target_id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.Record raise RuntimeError {
  self.controller.create_relation(
    relation_name,
    source_id,
    target_id,
    properties~,
  )
}

///|
/// Test support: updates the properties of a relation link as
/// `Controller::update_relation` does.
pub async fn TestWriter::update_relation(
  self : TestWriter,
  relation_name : String,
  link_id : String,
  properties : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.controller.update_relation(relation_name, link_id, properties)
}

///|
/// Test support: deletes relation links as `Controller::delete_relation` does.
pub async fn TestWriter::delete_relation(
  self : TestWriter,
  relation_name : String,
  source_id : String,
  target_id : String,
) -> Array[@storage.Record] raise RuntimeError {
  self.controller.delete_relation(relation_name, source_id, target_id)
}
