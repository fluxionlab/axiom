// How many statements it takes, whatever the number of rows.

///|
/// A transaction that counts what is asked of it.
priv struct Counting {
  under : &@driver.TransactionConn
  asked : Array[String]
}

///|
impl @driver.TransactionConn for Counting with fn tx_id(self) {
  self.under.tx_id()
}

///|
impl @driver.TransactionConn for Counting with fn isolation(self) {
  self.under.isolation()
}

///|
impl @driver.TransactionConn for Counting with fn dialect(self) {
  self.under.dialect()
}

///|
impl @driver.TransactionConn for Counting with fn query(self, sql, values) {
  self.asked.push(sql)
  self.under.query(sql, values)
}

///|
impl @driver.TransactionConn for Counting with fn execute(self, sql, values) {
  self.asked.push(sql)
  self.under.execute(sql, values)
}

///|
impl @driver.TransactionConn for Counting with fn savepoint(self, name) {
  self.under.savepoint(name)
}

///|
impl @driver.TransactionConn for Counting with fn release_savepoint(self, name) {
  self.under.release_savepoint(name)
}

///|
impl @driver.TransactionConn for Counting with fn rollback_to_savepoint(
  self,
  name,
) {
  self.under.rollback_to_savepoint(name)
}

///|
/// The statements it takes to land this.
async fn statements_for(
  driver : &@driver.DatabaseDriver,
  tables : Tables,
  event : EventRow,
  writes : Array[Write],
  requests~ : Array[Request] = [],
  fired~ : Array[Fired] = [],
) -> Array[String] {
  let asked = []
  let _ = within(driver, tx => {
    let tx = Counting::{ under: tx, asked, }
    tables.land_in(
      tx,
      {
        held: @hold.Held::none(tx),
        event,
        writes,
        personal: [],
        requests,
        concludes: None,
        whose: Whose::nobody(),
        erased: [],
        troubles: [],
        fired,
        births: Map([]),
      },
      every_lock,
      false,
    )
  })
  asked
}

///|
/// A batch in which every row has a timer that goes off or begins anew, and one that sends something to
/// another system for every row.
async fn as_many_for_all(driver : &@driver.DatabaseDriver) -> Unit {
  let seats_ = opened(driver, seats())
  let seat = (n : Int32) => a_seat("s\{n}", { "at": Int(100L) })
  let _ = landed(
    driver,
    seats_,
    event("born"),
    Array::makei(42, n => born("Seat", "s\{n}", seat(n))),
  )
  let taken = async fn(from : Int32, to : Int32) {
    let all = Array::makei(to - from, i => from + i)
    let with_mark = async fn(what : String, moment : Int64, mark : Int64?) {
      statements_for(
        driver,
        seats_,
        event("\{what}\{to}"),
        all.map(n => {
          changed("Seat", "s\{n}", seat(n), {
            "one": Text("\{what}\{n}"),
            "at": Int(moment),
          })
        }),
        fired=all.map(n => {
          row: key("Seat", "s\{n}"),
          timer: "Leave",
          at: mark,
        }),
      ).length()
    }
    (with_mark("off", 100L, Some(100L)), with_mark("anew", 200L, None))
  }
  assert_eq(taken(0, 2), taken(2, 42))
}

///|
async fn as_many_to_send(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let sent = async fn(many : Int32) {
    statements_for(
      driver,
      tables,
      event("send\{many}"),
      [],
      requests=Array::makei(many, n => {
        process: "Print",
        host: key("Post", "p\{n}"),
        entry: 1,
        content: { "picture": Null },
      }),
    ).length()
  }
  assert_eq(sent(2), sent(40))
}

///|
async test "sqlite: rows with a timer take as many statements for forty as for two" {
  on_sqlite(as_many_for_all)
}

///|
async test "postgres: rows with a timer take as many statements for forty as for two" {
  on_postgres(as_many_for_all)
}

///|
async test "sqlite: what is to be sent takes as many statements for forty rows as for two" {
  on_sqlite(as_many_to_send)
}

///|
async test "postgres: what is to be sent takes as many statements for forty rows as for two" {
  on_postgres(as_many_to_send)
}
