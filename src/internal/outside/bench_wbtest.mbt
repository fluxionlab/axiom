// A dispatch that does next to nothing, in the place of the real one: it writes one line into the
// table `did`, and concludes what it was done for in the same transaction. What it comes to is told
// beforehand, by what the row or the report is called.

///|
/// What a dispatch comes to.
priv enum Way {
  Says(String)
  Breaks
  /// The database had no time for it.
  NoTime
  /// Another version has taken the database over.
  Older
}

///|
priv struct Bench {
  driver : &@driver.DatabaseDriver
  env : @run.Env
  tables : @land.Tables
  program : @plan.Program
  mut now : Int64
  mut ids : Int32
  ways : Map[String, Way]
  /// What was done, in the order it was committed.
  did : Array[String]
}

///|
/// Where one of two processes is held up.
priv struct Hold {
  /// When the dispatch has written, right before it commits.
  mut landed : (async () -> Unit)?
  /// Right before the transaction in which something is written down commits.
  mut kept : (async () -> Unit)?
  /// In the dispatch, before it asks again what the answer comes after.
  mut asked : (async () -> Unit)?
  /// Before the next transaction begins.
  mut begins : (async () -> Unit)?
  /// Every connection is taken.
  mut busy : Bool
  /// The database does not answer.
  mut away : Bool
}

///|
fn Hold::none() -> Hold {
  {
    landed: None,
    kept: None,
    asked: None,
    begins: None,
    busy: false,
    away: false,
  }
}

///|
/// Goes to the database as `inner` does, but for the pause before one commit.
priv struct Paused {
  inner : &@driver.DatabaseDriver
  hold : Hold
}

///|
impl @driver.DatabaseDriver for Paused with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for Paused with fn capabilities(self) {
  self.inner.capabilities()
}

///|
/// A statement that writes by itself is a transaction as any other, and can be held up where they can.
impl @driver.DatabaseDriver for Paused with fn query(self, sql, params) {
  if !sql.has_prefix("WITH ours") {
    return self.inner.query(sql, params)
  }
  let driver : &@driver.DatabaseDriver = self
  @driver.with_transaction(@kernel.Cap::mint(), driver, tx => {
    tx.query(sql, params)
  }) catch {
    err =>
      match driver_error(err) {
        Some(err) => raise err
        None => raise @driver.DriverError::Unsupported("\{err}")
      }
  }
}

///|
impl @driver.DatabaseDriver for Paused with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for Paused with fn begin_transaction(
  self,
  isolation,
) {
  if self.hold.begins is Some(f) {
    self.hold.begins = None
    f() catch {
      _ => ()
    }
  }
  if self.hold.busy {
    raise ConnectionBusy("a test")
  }
  if self.hold.away {
    raise Unsupported("the database is away")
  }
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for Paused with fn commit(self, tx) {
  if self.hold.kept is Some(f) {
    self.hold.kept = None
    f() catch {
      err => raise @driver.DriverError::Unsupported("the pause: \{err}")
    }
  }
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for Paused with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for Paused with fn close(self) {
  self.inner.close()
}

///|
/// Goes to the database as `inner` does, and keeps what is sent within transactions.
priv struct Kept {
  inner : &@driver.DatabaseDriver
  said : Array[String]
  open : Map[Int64, &@driver.TransactionConn]
}

///|
priv struct KeptTx {
  driver : Kept
  inner : &@driver.TransactionConn
}

///|
impl @driver.DatabaseDriver for Kept with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for Kept with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for Kept with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for Kept with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for Kept with fn begin_transaction(self, isolation) {
  let inner = self.inner.begin_transaction(isolation)
  self.open[inner.tx_id()] = inner
  KeptTx::{ driver: self, inner, }
}

///|
impl @driver.DatabaseDriver for Kept with fn commit(self, tx) {
  if self.open.get(tx.tx_id()) is Some(inner) {
    self.open.remove(tx.tx_id())
    self.inner.commit(inner)
  }
}

///|
impl @driver.DatabaseDriver for Kept with fn rollback(self, tx) {
  if self.open.get(tx.tx_id()) is Some(inner) {
    self.open.remove(tx.tx_id())
    self.inner.rollback(inner)
  }
}

///|
impl @driver.DatabaseDriver for Kept with fn close(self) {
  self.inner.close()
}

///|
impl @driver.TransactionConn for KeptTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for KeptTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for KeptTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for KeptTx with fn query(self, sql, values) {
  self.driver.said.push(sql)
  self.inner.query(sql, values)
}

///|
impl @driver.TransactionConn for KeptTx with fn execute(self, sql, values) {
  self.driver.said.push(sql)
  self.inner.execute(sql, values)
}

///|
impl @driver.TransactionConn for KeptTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for KeptTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for KeptTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
fn who(kind : @plan.WhoKind, name : String) -> @plan.WhoPlan {
  {
    kind,
    name,
    of: None,
    live: [],
    never_stops: None,
    layer: None,
    only: [],
    waiver: None,
  }
}

///|
fn by(kind : @plan.WhoKind, name : String) -> @plan.ByPlan {
  { kind, name, id: name, claims: [], layers: [], until: None, }
}

///|
fn item(name : String, ty : @plan.TypePlan) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose: None,
    seen: false,
    missing: None,
    repeats: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
/// Something is reported by its number; a process does something for a `Bill`.
fn small(look_up : @plan.LookUpPlan) -> @plan.Program {
  let text : @plan.TypePlan = Text(0, 200)
  let paid : @plan.AskPlan = {
    name: "Paid",
    who: who(Outside, "bank"),
    items: [
      item("number", text),
      item("amount", Int),
      item("payer", Personal(text, false)),
      item("letter", text),
      item("bill", Opt(Id("Bill"))),
    ],
    checks: [],
    needs: [],
    once: Some(Reported(["number"], sent_as=["letter"])),
    outcome: Done(ignoring=[]),
    appends: [],
    ones: [],
    reads: [],
    rewrites: [],
    refuses: [],
    digests: [],
    steps: [],
    decides: false,
  }
  let states = ["Asking", "Unclear", "Held", "Off"]
  let column = (name : String, ty : @plan.TypePlan, how : @plan.How) => @plan.ColumnPlan::{
    name,
    ty,
    how,
    owners: [],
    group: None,
  }
  let bill : @plan.EntityPlan = {
    name: "Bill",
    columns: [
      column(
        "state",
        OneOf(states),
        State({
          all: states,
          born: ["Asking"],
          next: [
            ("Asking", ["Unclear", "Held", "Off"]),
            ("Unclear", ["Held", "Off"]),
          ],
          erases: [],
          said_erases: false,
        }),
      ),
      column("amount", Int, Mutable),
      column("payer", Personal(text, false), Fixed),
      column("firm", Id("Firm"), Link),
      column("lapses", Opt(Time), Mutable),
      column("reminds", Opt(Time), Mutable),
    ],
    projects: None,
  }
  let firm : @plan.EntityPlan = {
    name: "Firm",
    columns: [column("title", text, Mutable)],
    projects: None,
  }
  let of_bill = (
    name : String,
    ty : @plan.TypePlan,
    hops : Array[@plan.Hop],
    anew : String?,
  ) => @plan.SentPlan::{
    name,
    ty,
    value: Cell(Host, { from: "Bill", hops, column: name, ty, }),
    anew,
  }
  let collect : @plan.ProcessPlan = {
    name: "Collect",
    entity: "Bill",
    column: "state",
    starts: ["Asking"],
    sends: [
      of_bill("amount", Int, [], None),
      of_bill("payer", Personal(text, false), [], None),
      of_bill(
        "title",
        text,
        [{ via: "firm", to: "Firm", maybe: false, now: false, }],
        Some("the other side wants the present one"),
      ),
    ],
    times: 3,
    within: 600_000L,
    unknown: "Unclear",
    look_up,
    receipt: [
      item("receipt", text),
      {
        ..item("by", Opt(Personal(text, false))),
        owners: [
          {
            path: { from: "Bill", hops: [], column: "firm", ty: Id("Firm"), },
            to: "Firm",
            shared: false,
            once: true,
          },
        ],
      },
    ],
    checks: [],
    completed: [],
    failed: [],
    turned: OnlyRecorded("it is a test"),
    late: OnlyRecorded("it is a test"),
  }
  let state : @plan.Ast = Cell(Host, {
    from: "Bill",
    hops: [],
    column: "state",
    ty: OneOf(states),
  })
  // The one takes the row out of the states it waits in, the other leaves it as it is, and hangs on
  // another row besides.
  let lapse : @plan.TimerPlan = {
    name: "Lapse",
    entity: "Bill",
    at: "lapses",
    while_: Apply(In, [state, Lit(Choice("Asking")), Lit(Choice("Unclear"))]),
    steps: [],
  }
  let remind : @plan.TimerPlan = {
    name: "Remind",
    entity: "Bill",
    at: "reminds",
    while_: Apply(And, [
      Apply(Equal, [state, Lit(Choice("Asking"))]),
      Apply(Equal, [
        Cell(Host, {
          from: "Bill",
          hops: [{ via: "firm", to: "Firm", maybe: false, now: false, }],
          column: "title",
          ty: text,
        }),
        Lit(Text("Acme")),
      ]),
    ]),
    steps: [],
  }
  {
    ..@plan.Program::empty(),
    timers: [remind, lapse],
    entities: [firm, bill],
    limits: ["Bill", "Firm"].map(entity => @plan.LimitsPlan::{
      entity,
      keys: [],
      gates: [],
      checks: [],
      aparts: [],
      one_of: [],
      on_remove: Map([]),
      sequences: [],
    }),
    asks: [paid],
    processes: [collect],
    unfinished: Some({
      who: Some(who(Account, "clerk")),
      why: "",
      tries: 3,
      apart: 60_000L,
    }),
    fingerprint: "a test",
  }
}

///|
async fn Bench::new(
  driver : &@driver.DatabaseDriver,
  look_up~ : @plan.LookUpPlan = Every(60_000L),
) -> Bench {
  let program = small(look_up)
  let tables = @land.Tables::new(program, driver.dialect())
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    program,
    clock=() => 0L,
    blobs=None,
    settings=Map([]),
    digest_keys=Map([]),
    in_test=true,
  )
  tables.open(env, take_back=false)
  let _ = driver.execute(
    "CREATE TABLE \"did\" (\"what\" TEXT NOT NULL, \"received\" TEXT NOT NULL)",
    [],
  )
  for id in ["b1", "b2"] {
    for sql in rows_of(id) {
      ignore(driver.execute(sql, []))
    }
    // Sent long ago.
    let _ = driver.execute(
      "INSERT INTO \"_Request_\" (\"process\", \"host_entity\", \"host_id\", \"entry\", \"event\", \"content\", \"shape\", \"step\", \"tries\", \"next_at\", \"fence\") VALUES ('Collect', 'Bill', '\{id}', 1, 'e', '{}', '\{sent_shape}', 'left', 1, 0, 1)",
      [],
    )
  }
  { driver, env, tables, program, now: 1000L, ids: 0, ways: Map([]), did: [], }
}

///|
/// What the values that are sent are, as the landing part puts it down.
let sent_shape = "{\"amount\":\"whole number\",\"payer\":\"personal text\",\"title\":\"text\"}"

///|
/// A bill that is asked for, and the firm it is of.
fn rows_of(id : String) -> Array[String] {
  [
    "INSERT INTO \"Firm\" (\"id\", \"title\", \"_version\", \"_event\") VALUES ('f\{id}', 'Acme', 1, 'e')",
    "INSERT INTO \"Bill\" (\"id\", \"state\", \"amount\", \"payer\", \"firm\", \"_version\", \"_event\") VALUES ('\{id}', 'Asking', 5, 'Ann', 'f\{id}', 1, 'e')",
  ]
}

///|
/// Another version has the database, or this one has it again.
async fn Bench::older(self : Bench, older : Bool) -> Unit {
  let now = if older { "another" } else { self.program.fingerprint }
  self.run(
    "UPDATE \"_Engine_\" SET \"fingerprint\" = '\{now}' WHERE \"current\" = 1",
  )
}

///|
/// One process: what it has counted is its own.
/// `behind`: how much later it is by the clock of the others.
fn Bench::process(
  self : Bench,
  hold~ : Hold = Hold::none(),
  behind~ : Int64 = 0L,
  line? : Line,
) -> Desk {
  let cap = @kernel.Cap::mint()
  {
    cap,
    driver: Paused::{ inner: self.driver, hold, },
    program: self.program,
    tables: self.tables,
    clock: () => self.now - behind,
    new_id: () => {
      self.ids += 1
      "r\{1000 + self.ids}"
    },
    settings: Map([]),
    digest: (_, text) => text,
    current: tx => self.tables.still_current(self.env, tx),
    dispatch: cause => self.dispatch(hold, cause),
    admit: (who, by) => {
      if who.name != by.name {
        raise @run.Refused(
          { code: "not_allowed", status: 403, },
          at="a test",
          about=None,
        )
      }
    },
    line,
  }
}

///|
async fn Bench::dispatch(
  self : Bench,
  hold : Hold,
  cause : @run.Cause,
) -> @run.Outcome {
  if cause is Answered(received=None, host~, _, ..) {
    return self.unclear(host.id)
  }
  if cause is Due(timer~, host~, at~) {
    return self.goes_off(hold, timer, host.id, at)
  }
  let (id, what) = match cause {
    Reported(received~, cells~, ..) =>
      (received, "\{say(cells["number"])} \{say(cells["amount"])}")
    Answered(received=Some(id), host~, against~, Completed(_), ..) =>
      (id, "\{host.id}\{turned(against)} completed")
    Answered(received=Some(id), host~, against~, Failed(code~, ..), ..) =>
      (id, "\{host.id}\{turned(against)} failed \{code}")
    _ => fail("not told by anybody")
  }
  let against = match cause {
    Answered(against~, process~, host~, received=_, _) =>
      Some((process, host, against))
    _ => None
  }
  let nowhere = Ref(false)
  let answer = (replayed : Bool, nowhere : Bool) => @run.Outcome::{
    event: Some("of \{id}"),
    result: None,
    given: Map([]),
    versions: Map([]),
    born: [],
    replayed,
    nowhere,
  }
  let cap = @kernel.Cap::mint()
  let d = self.driver.dialect()
  let done = @driver.with_transaction(cap, self.driver, async fn(tx) {
    let hold_it = if d is Postgres { " FOR NO KEY UPDATE" } else { "" }
    let rows = tx.query(
      "SELECT \"conclusion\" FROM \"_Received_\" WHERE \"id\" = \{d.placeholder(1)}\{hold_it}",
      [Text(id)],
    )
    if rows[0].get_at(0) is Some(Text("done")) {
      return false
    }
    let ended = rows[0].get_at(0)
    // While the row waits, whatever comes is the answer it waits for.
    let mut waits = false
    if against is Some((process, host, against)) {
      let rows = tx.query(
        "SELECT \"state\" FROM \"Bill\" WHERE \"id\" = '\{host.id}'\{hold_it}",
        [],
      )
      waits = rows is [row] && row.get_at(0) is Some(Text("Asking" | "Unclear"))
      if rows.is_empty() || (against is None && !waits) {
        nowhere.val = true
        if ended is Some(Null) {
          @land.conclude(tx, self.tables, id, Done, at=self.now)
          if rows.is_empty() {
            @land.note(
              tx,
              self.tables,
              { kind: "nowhere", at: process, row: Some(host), due: None, },
              at=self.now,
            )
          }
        }
        // It is on record that there was nothing to do.
        return true
      }
    }
    if !waits && against is Some((process, host, Some(against))) {
      if hold.asked is Some(f) {
        hold.asked = None
        f()
      }
      guard @land.standing(tx, self.tables, process~, host~, before=id)
        is Some({ received, conclusion: Some(Done), completed: said, }) &&
        received == against else {
        nowhere.val = true
        return false
      }
      // The same in other words, and the row still stands where that has brought it.
      let completed = cause is Answered(Completed(_), ..)
      let rows = tx.query(
        "SELECT \"state\" FROM \"Bill\" WHERE \"id\" = '\{host.id}'",
        [],
      )
      let other = if completed { "Off" } else { "Held" }
      if said == completed && rows[0].get_at(0) != Some(Text(other)) {
        @land.conclude(tx, self.tables, id, Differs, at=self.now)
        nowhere.val = true
        return true
      }
    }
    match self.ways.get(what) {
      Some(Says(code)) =>
        raise @run.Refused({ code, status: 409, }, at="a rule", about=None)
      Some(Breaks) => raise @run.Broken("a fault")
      Some(NoTime) => raise @run.Stop::Again("a lock")
      Some(Older) => raise @run.Outdated
      None => ()
    }
    let _ = tx.execute(
      "INSERT INTO \"did\" (\"what\", \"received\") VALUES (\{d.placeholder(1)}, \{d.placeholder(2)})",
      [Text(what), Text(id)],
    )
    @land.conclude(tx, self.tables, id, Done, at=self.now)
    if cause is Answered(host~, reply, ..) {
      let state = if reply is Completed(_) { "Held" } else { "Off" }
      let _ = tx.execute(
        "UPDATE \"Bill\" SET \"state\" = '\{state}' WHERE \"id\" = '\{host.id}'",
        [],
      )
    }
    if !waits && against is Some((process, host, Some(_))) {
      @land.note(
        tx,
        self.tables,
        { kind: "turned", at: process, row: Some(host), due: None, },
        at=self.now,
      )
    }
    if hold.landed is Some(f) {
      hold.landed = None
      f()
    }
    true
  })
  if done && !nowhere.val {
    self.did.push(what)
  }
  answer(!done && !nowhere.val, nowhere.val)
}

///|
fn turned(against : String?) -> String {
  if against is Some(_) {
    " turned"
  } else {
    ""
  }
}

///|
fn say(value : @plan.Value) -> String {
  match value {
    Text(s) => s
    Int(n) => "\{n}"
    _ => "?"
  }
}

///|
/// The moment of a timer has come. Whether it still has is asked under the lock.
async fn Bench::goes_off(
  self : Bench,
  hold : Hold,
  timer : String,
  id : String,
  at : Int64,
) -> @run.Outcome {
  if hold.asked is Some(f) {
    hold.asked = None
    f()
  }
  let what = "\{id} \{timer}"
  let d = self.driver.dialect()
  let column = if timer == "Lapse" { "lapses" } else { "reminds" }
  let hold_it = if d is Postgres { " FOR NO KEY UPDATE" } else { "" }
  let fired = @names.fired(timer)
  let done = @driver.with_transaction(@kernel.Cap::mint(), self.driver, async fn(
    tx,
  ) {
    let rows = tx.query(
      "SELECT \"\{column}\", \{fired}, \"state\" FROM \"Bill\" WHERE \"id\" = '\{id}'\{hold_it}",
      [],
    )
    guard rows is [row] &&
      row.get_at(0) == Some(Int(at)) &&
      row.get_at(1) != Some(Int(at)) &&
      row.get_at(2) is Some(Text("Asking" | "Unclear")) else {
      return false
    }
    match self.ways.get(what) {
      Some(Says(code)) =>
        raise @run.Refused({ code, status: 409, }, at="a rule", about=None)
      Some(Breaks) => raise @run.Broken("a fault")
      Some(NoTime) => raise @run.Stop::Again("a lock")
      Some(Older) => raise @run.Outdated
      None => ()
    }
    let _ = tx.execute(
      if timer == "Lapse" {
        "UPDATE \"Bill\" SET \"state\" = 'Off' WHERE \"id\" = '\{id}'"
      } else {
        "UPDATE \"Bill\" SET \{fired} = \{at} WHERE \"id\" = '\{id}'"
      },
      [],
    )
    let _ = tx.execute(
      "INSERT INTO \"did\" (\"what\", \"received\") VALUES ('\{what}', '')",
      [],
    )
    if hold.landed is Some(f) {
      hold.landed = None
      f()
    }
    true
  })
  if done {
    self.did.push(what)
  }
  { ..nothing_done, nowhere: !done, }
}

///|
/// All attempts are used up.
async fn Bench::unclear(self : Bench, id : String) -> @run.Outcome {
  match self.ways.get("\{id} unknown") {
    Some(Says(code)) =>
      raise @run.Refused({ code, status: 409, }, at="a rule", about=None)
    Some(_) => raise @run.Broken("a fault")
    None => ()
  }
  let done = self.driver.execute(
    "UPDATE \"Bill\" SET \"state\" = 'Unclear' WHERE \"id\" = '\{id}' AND \"state\" = 'Asking'",
    [],
  )
  { ..nothing_done, nowhere: done.rows_affected == 0L, }
}

///|
/// How many lines there are, whoever thinks he has written one.
async fn Bench::lines(self : Bench) -> Int64 {
  let rows = self.driver.query("SELECT count(*) FROM \"did\"", [])
  guard rows[0].get_at(0) is Some(Int(n)) else { fail("no count") }
  n
}

///|
fn paid(
  number : String,
  amount : Int64,
  payer~ : String = "Ann",
  letter~ : String = "first",
  bill? : String,
) -> Told {
  Reported(interaction="Paid", by=by(Outside, "bank"), cells={
    "number": Text(number),
    "amount": Int(amount),
    "payer": Text(payer),
    "letter": Text(letter),
    "bill": match bill {
      Some(id) => Text(id)
      None => Null
    },
  })
}

///|
fn answered(id : String, reply : @code.Reply) -> Told {
  Answered(
    process="Collect",
    by=by(System, "system"),
    key=request_key("Collect", { entity: "Bill", id, }),
    reply,
  )
}

///|
/// What was said, in short.
fn told(heard : Heard) -> String {
  match heard {
    Done(o) => if o.replayed { "done before" } else { "done" }
    Refused(why) => why.code
    Waiting => "waiting"
  }
}

///|
async fn on_both(name : String, f : async (Bench) -> Unit) -> Unit {
  let lite = @driver.SqliteDriver::open_memory()
  f(Bench::new(lite)) catch {
    @run.Stop::Broken(why) => fail("on SQLite: broken: \{why}")
    err => fail("on SQLite: \{@debug.to_string(err)}")
  }
  @driver.DatabaseDriver::close(lite)
  on_postgres(name, f)
}

///|
/// With a process that never looks up what became of a request.
async fn on_never(name : String, f : async (Bench) -> Unit) -> Unit {
  let lite = @driver.SqliteDriver::open_memory()
  f(Bench::new(lite, look_up=Never("it is a test")))
  @driver.DatabaseDriver::close(lite)
  @driver.with_isolated_pg_db("outside_" + name, async fn(pg) {
    f(Bench::new(pg, look_up=Never("it is a test")))
  })
}

///|
async fn on_postgres(name : String, f : async (Bench) -> Unit) -> Unit {
  @driver.with_isolated_pg_db("outside_" + name, async fn(pg) {
    f(Bench::new(pg))
  })
}

///|
/// Returns when so many connections of this database wait for a lock.
async fn Bench::waits(self : Bench, count : Int64) -> Unit {
  for _ in 0..<300 {
    let rows = self.driver.query(
      "SELECT count(DISTINCT l.pid)::bigint FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
      [],
    )
    if rows[0].get_at(0) is Some(Int(n)) && n >= count {
      return
    }
    @async.sleep(10)
  }
  fail("nobody waits")
}
