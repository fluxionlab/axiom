# makes the probe of the two added rows in a clone of f921c81e: argv[1] is the clone. One-off.
import sys
p = sys.argv[1] + '/src/computations/sequence_reserve_transaction_test.mbt'
s = open(p, encoding='utf-8').read()
s = s.replace('  mut begun : Int32\n', '  mut begun : Int32\n  said : Array[String]\n', 1).replace('    begun: 0,\n', '    begun: 0,\n    said: [],\n', 1)
for m in ('query', 'execute'):
    h = f'impl @driver.TransactionConn for ReserveTx with fn {m}(self, sql, params) {{\n'
    assert h in s
    s = s.replace(h, h + '  self.faults.said.push(sql)\n', 1)
s += '''
///|
async fn acceptor_probe(inner : &@driver.DatabaseDriver) -> Unit {
  let faults = ReserveFaults::new()
  let driver : &@driver.DatabaseDriver = ReserveDriver::{ inner, faults, }
  let first = reserving(driver)
  let schema = reserve_schema_of_probe()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  let controller = @runtime.Controller::new(schema, driver)
  let rows = async fn() {
    inner.query("SELECT \\"key\\" FROM \\"_RealDictionary_\\"", []).length()
  }
  let by_handle = async fn(spec : @core.ScopedSequenceSpec) {
    @computations.ScopedSequenceHandle::new(
      "Row.no",
      @runtime.ComputationTarget::Property(entity="Row", property="no"),
      spec,
    ).reserve_sequence_range(storage, driver, "{\\"shop\\":\\"a\\"}", 2)
  }
  let by_controller = async fn(spec : @core.ScopedSequenceSpec) {
    @computations.reserve_sequence_range(
      controller, spec, "{\\"shop\\":\\"b\\"}", 2,
    )
  }
  assert_eq(first(), 1L)
  let begun = faults.begun
  let before = rows()
  let other = @core.ScopedSequenceSpec::new(
    name="reserved",
    step=5L,
    scope=[ScalarScope(name="shop", scalar_type=String, path="shop")],
  )
  let mut refused = 0
  for reserve in [by_handle, by_controller] {
    let _ = reserve(other) catch {
      @runtime.RuntimeError::ComputationFailed(..) => {
        refused = refused + 1
        continue
      }
      err => raise err
    }
  }
  println("PROBE refused=\\{refused} begun=\\{faults.begun - begun} rows=\\{rows() - before}")
  for reserve in [by_handle, by_controller] {
    faults.said.clear()
    let n = faults.begun
    let range = reserve(reserve_sequence())
    println("PROBE \\{range.start}..\\{range.end} begun=\\{faults.begun - n}")
    for sql in faults.said {
      if !sql.has_prefix("SELECT") || sql.contains("\\"Row\\"") {
        println("PROBE   " + sql)
      }
    }
  }
}

///|
fn reserve_schema_of_probe() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new("reserve_mod", entities=[
      @core.Entity::new("Row", properties=[
        @core.Property::string("shop"),
        @core.Property::int(
          "no",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::ScopedSequence(reserve_sequence()),
          ),
        ),
      ]),
      @core.Entity::new("Note", properties=[@core.Property::string("text")]),
    ]),
  ])
}

///|
async test "acceptor probe (SQLite)" {
  acceptor_probe(@driver.SqliteDriver::open_memory())
}
'''
open(p, 'w', encoding='utf-8').write(s)
