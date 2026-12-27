// Opens what a cell declares, sets the rows up, does the one dispatch, and holds what is stored against what it comes to.

///|
priv struct Bench {
  cell : Cell
  engine : @engine.Engine
  watched : Watched
  cap : @kernel.Cap
  door : @m.Door
  worker : @outside.Worker
  now : Ref[Int64]
  /// The boxes the other side was told of.
  sent : Array[Int64]
  acts : @m.Interaction[Acts, Unit, @m.System]
  /// How many lines the other side answers with.
  lines : Ref[Int32]
}

///|
priv suberror NotOpened {
  NotOpened(Array[String])
}

///|
/// `both_ways`: whatever nothing says the order of is done the other way round as well, and has to come to the same.
async fn Cell::open(
  self : Cell,
  under : &@driver.DatabaseDriver,
  both_ways~ : Bool,
) -> Bench {
  let cap = @kernel.Cap::mint()
  let (module_, acts) = self.module_()
  let program = @check.program([module_.plan(cap)])
  let found = @check.findings([module_.plan(cap)])
  if !found.is_empty() {
    raise NotOpened::NotOpened(found.map(f => "\{f.check} \{f.at}: \{f.what}"))
  }
  let judged = @meet.judged(program)
  if judged.asked is [_, ..] || judged.too_many is [_, ..] {
    raise NotOpened::NotOpened(
      [
        ..judged.asked.map(one => "C73 \{one.who()}: \{one.text()}"),
        ..judged.too_many.map(root => "C74 \{root}: too many rules come of it"),
      ],
    )
  }
  let watched = Watched::over(under)
  let now = Ref(began_at - 1_000_000L)
  let env = @run.Env::new(
    cap,
    watched,
    program,
    clock=() => now.val,
    blobs=None,
    settings=Map([]),
    digest_keys=Map([]),
    in_test=both_ways,
  )
  let engine = @engine.Engine::open(
    env,
    module_.codes(cap),
    post_commit=[],
    take_back=false,
    connection_within=120_000,
    table=judged.table,
  )
  let sent = []
  let handlers = []
  let lines = Ref(0)
  if self.way is WhenAnswered {
    let calls = self.calls()
    handlers.push(
      calls
      .handled_by(fn(_) {
        Completed([
          calls.f.word.to(1L),
          calls.f.lines.to(
            Array::makei(lines.val, i => {
              line.of([
                line.f.tray.to(
                  @m.Id::parse("t\{if self.one || self.deep { 0 } else { i }}"),
                ),
                line.f.many.to(i.to_int64() + 1L),
              ])
            }),
          ),
        ])
      })
      .code(cap),
    )
  }
  if self.kind is Process {
    handlers.push(
      self
      .sends()
      .handled_by(fn(sending) raise {
        if sending.content is { "tag": Number(n, ..), .. } {
          sent.push(n.to_int64())
        } else if sending.content is { "tag": String(s), .. } {
          sent.push(@string.parse_int64(s))
        }
        Accepted
      })
      .code(cap),
    )
  }
  let worker = @outside.Worker::new(engine, name="the worker", handlers)
  {
    cell: self,
    engine,
    watched,
    cap,
    door: @m.Door::new(cap),
    worker,
    now,
    sent,
    acts,
    lines,
  }
}

///|
async fn Bench::rows(self : Bench, entity : String) -> Array[@plan.Stored] {
  let tables = self.engine.tables
  self.watched.under
  .query("SELECT \{tables.columns(entity, "t")} FROM \"\{entity}\" t", [])
  .map(row => tables.read(entity, row))
}

///|
async fn[I] Bench::does(
  self : Bench,
  what : @m.Interaction[I, Unit, @m.System],
  cells : Array[@m.Cell[@m.Plain, @m.Plain, I]],
) -> Unit {
  ignore(
    @engine.dispatch(
      self.engine,
      Asked(
        interaction=what.name,
        by=self.door.system("the table").plan(self.cap),
        cells=what.payload(cells, self.cap),
        seen=Map([]),
      ),
    ),
  )
}

///|
/// Does what falls due, or what is to be sent, until there is none left.
async fn Bench::rounds(
  self : Bench,
  round : async (@run.Halt) -> @run.Round raise @run.Stop,
) -> Unit {
  let halt = @run.Halt::new()
  let before = self.engine.broke().length()
  for _ in 0..<100 {
    let done = round(halt)
    if self.engine.broke()[before:] is [why, ..] {
      raise @run.Stop::Broken(why)
    }
    if done.did == 0 && !done.more {
      return
    }
  }
  fail("it does not come to an end")
}

///|
/// So many shelves, each with boxes of its own, a tray, a spare one and a keeper; or one shelf, and so many times the
/// boxes on it. The yard is one.
async fn Bench::set_up(self : Bench, many : Int32) -> Unit {
  let cell = self.cell
  let (many, deep) = if cell.deep { (1, many) } else { (many, 1) }
  let seed = (entity : String, id : String, cells : @plan.Cells) => {
    @engine.seed(self.engine, { entity, id, }, cells)
  }
  seed("Yard", "y", {
    "closed": Bool(false),
    "bell": Int(bell_at),
    "call": Text("quiet"),
  })
  let level = match (cell.tells, cell.way) {
    (Above, Starts) => 0L
    _ => 1L
  }
  let faults = match (cell.tells, cell.way) {
    (Who, Starts) => 5L
    _ => 0L
  }
  // Which tray and which keeper a shelf goes by.
  let by = (at : Int32) => if cell.one { 0 } else { at }
  let trays = match (cell.one, cell.way) {
    (true, _) => 1
    // There each box has a tray of its own.
    (_, BornWith) => many * deep
    _ => many
  }
  for at in 0..<trays {
    seed("Tray", "t\{at}", {
      "yard_id": Text("y"),
      "level": Int(
        if cell.bad && cell.kind is Lookup && cell.way is BornWith {
          too_great
        } else {
          level
        },
      ),
    })
    seed("Tray", "u\{at}", {
      "yard_id": Text("y"),
      // The tray of what comes in, where that is what is wrong with it.
      "level": Int(
        if cell.bad && cell.kind is Lookup && !(cell.tells is Above) {
          too_great
        } else {
          level
        },
      ),
    })
    seed("Keeper", "p\{at}", {
      "yard_id": Text("y"),
      "faults": Int(faults),
      "stand": Text("here"),
    })
  }
  for at in 0..<(if cell.way is BornWith { 0 } else { many }) {
    seed("Shelf", "s\{at}", {
      "yard_id": Text("y"),
      "nr": Int(at.to_int64() + 1L),
      "tray_id": Text("t\{by(at)}"),
      "spare_id": Text("u\{by(at)}"),
      "keeper_id": Text("p\{by(at)}"),
    })
    if cell.kind is Stands {
      for copy in 0..<deep {
        for n, k in [1L, 2L, 2L, 5L, 6L] {
          seed("Mark", "m\{at}-\{copy}-\{n}", {
            "shelf_id": Text("s\{at}"),
            "k": Int(copy.to_int64() * next_k + k),
          })
        }
      }
    }
    if cell.kind is Turned {
      for a in 1L..<=5L {
        for b in 1L..<=5L {
          for copy in 0..<deep {
            // Of the others on the same shelf only those a box may have.
            if copy > 0 && b != a + 2L {
              continue
            }
            seed("Pair", "q\{at}-\{copy}-\{a}-\{b}", {
              "shelf_id": Text("s\{at}"),
              "a": Int(copy.to_int64() * next_k + a),
              "b": Int(b),
            })
          }
        }
      }
    }
    // The number each box has, and what else is not as with every other.
    let boxes : Array[(Int64, Int64, String)] = match cell.way {
      NewForOld | NewForRemoved => [(1L, 1L, "open")]
      NoKey => [(1L, 1L, "shut"), (8L, 1L, "open"), (9L, 1L, "open")]
      TwoWays => [(1L, 1L, "open"), (2L, 2L, "open"), (4L, 4L, "open")]
      Nested => [(1L, 1L, "open"), (2L, 2L, "open")]
      _ =>
        [
          (1L, 1L, "open"),
          (2L, 2L, "open"),
          (3L, if cell.bad && cell.kind is Key { 1L } else { 4L }, "shut"),
        ]
    }
    for copy in 0..<deep {
      let once_more = copy.to_int64()
      for one in boxes {
        let (role, k, state) = one
        let first = once_more * next_boxes + (at.to_int64() + 1L) * 10L
        let tag = first + role
        let id = (role : Int64) => "b\{first + role}"
        let comes_in = match cell.tells {
          State | Itself => role == 3L
          _ => role <= 2L && cell.way is Starts
        }
        let cells : @plan.Cells = {
          "yard_id": Text("y"),
          "shelf_id": if role >= 8L {
            Null
          } else {
            Text("s\{at}")
          },
          "tray_id": Text(
            if role == 3L && !(cell.tells is Word) {
              "u\{by(at)}"
            } else {
              "t\{by(at)}"
            },
          ),
          "keeper_id": Text("p\{by(at)}"),
          "under_id": match (cell.way, role) {
            (Nested | TwoWays, 2L) => Text(id(1L))
            (EachCauses, 2L | 3L) => Text(id(1L))
            (TakesAll, 2L) => Text("b11")
            (TwoWays, 4L) => Text(id(2L))
            _ => Null
          },
          "beside_id": match (cell.way, role) {
            (TwoWays, 4L) => Text(id(1L))
            _ => Null
          },
          "tag": Int(tag),
          "role": Int(role),
          "k": Int(once_more * next_k + k),
          "n": Int(
            if cell.bad &&
              cell.kind is (Check | Gate) &&
              comes_in &&
              cell.way is Starts {
              too_great
            } else if role >= 8L {
              once_more * cell.next_n() + role - 4L
            } else {
              once_more * cell.next_n() + role + 2L
            },
          ),
          "state": Text(state),
        }
        if cell.tells is Word {
          cells["word"] = Text(
            if cell.way is Starts || role == 3L {
              "Bea"
            } else {
              counts_as
            },
          )
        }
        if cell.kind is Timer {
          cells["due"] = Int(due_at)
        }
        if cell.kind is Apart {
          let slot = once_more * next_slots + cell.slot(role)
          cells["begins"] = Int(began_at + slot * 1000L)
          cells["ends"] = Int(began_at + slot * 1000L + 1000L)
        }
        if cell.kind is OneOf {
          cells["on_yard"] = Text("y")
          cells["on_tray"] = Null
        }
        seed("Box", "b\{tag}", cells)
        if cell.kind is OnRemove {
          seed("Label", "l\{tag}", { "box_id": Text("b\{tag}"), "of": Int(tag) })
        }
      }
    }
  }
}

///|
/// What one run has come to.
priv struct Run {
  statements : Array[Sent]
  /// Of how many boxes that has come about which the column is about.
  turns : Int32
  wrong : Array[String]
  /// Why it was not done, where it was not.
  stopped : String?
}

///|
fn told(error : Error) -> String {
  match error {
    @run.Stop::Refused(why, at~, ..) => "refused \{why.code} by \{at}"
    @run.Stop::Broken(why) => "broken off: \{why}"
    @run.Stop::Again(why) => "asked to begin again: \{why}"
    @run.Stop::Outdated => "outdated"
    error => "failed: \{error}"
  }
}

///|
async fn Cell::run(
  self : Cell,
  under : &@driver.DatabaseDriver,
  many : Int32,
  both_ways~ : Bool,
) -> Run {
  let bench = self.open(under, both_ways~)
  bench.set_up(many)
  bench.lines.val = many
  let y : @m.Id[Yard] = @m.Id::parse("y")
  let of_yard : Array[@m.Cell[@m.Plain, @m.Plain, OfYard]] = []
  let closing = []
  if self.kind is Closed {
    of_yard.push(closes.f.yard.to(y))
    closing.append(bench.watched.during(() => bench.does(closes, of_yard)))
  }
  if self.way is ErasedBefore {
    bench.does(leaves, [leaves.f.yard.to(y)])
  }
  let before = bench.snap()
  let f = bench.acts.f
  let births = self.way is BornWith
  let each = (first : String) => Array::makei(many, i => "\{first}\{i}")
  let asked = tags_of(before.boxes.values().filter(b => self.asks_for(b)))
  let cells = [
    f.yard.to(y),
    f.boxes.to(asked.map(t => @m.Id::parse("b\{t}"))),
    f.trays.to(if births { each("t").map(id => @m.Id::parse(id)) } else { [] }),
    f.keepers.to(
      if births {
        (if self.deep { ["p0"] } else { each("p") }).map(id => @m.Id::parse(id))
      } else {
        []
      },
    ),
  ]
  if f.first is Some(first) {
    cells.push(first.to(@m.Id::parse("s0")))
  }
  let mut stopped = None
  let statements = bench.watched.during(() => {
    bench.does(bench.acts, cells)
    if self.way is ErasedAfter {
      bench.does(leaves, [leaves.f.yard.to(y)])
    }
    let halt = @run.Halt::new()
    let round = match self.way {
      WhenDue => {
        bench.now.val = bell_at + 1L
        bench.worker.due_round(halt).did
      }
      WhenAnswered => bench.worker.deliver_round(halt).did
      _ => 1
    }
    guard round == 1 else { fail("\{round} were done in the round, and not 1") }
  }) catch {
    error => {
      stopped = Some(told(error))
      []
    }
  }
  // Nobody has asked, so nobody is told: what has come to nothing stands among what is left over.
  if stopped is None && self.way is (WhenDue | WhenAnswered) {
    let left = @outside.leftovers(
      bench.engine,
      by=bench.door.system("the table").plan(bench.cap),
    )
    if left is [one, ..] {
      stopped = Some("refused \{one.why}")
    }
  }
  if stopped is None {
    try {
      match self.kind {
        Timer => {
          bench.now.val = due_at + 1L
          bench.rounds(halt => bench.worker.due_round(halt))
        }
        Process => bench.rounds(halt => bench.worker.deliver_round(halt))
        _ => ()
      }
    } catch {
      error => stopped = Some("afterwards \{told(error)}")
    }
  }
  let listed = if self.kind is Query {
    let query = self.lists()
    @read.ask(
      bench.engine.env,
      bench.engine.tables,
      bench.door.system("the table").plan(bench.cap),
      query.plan(bench.cap),
      query.args([query.f.yard.to(y)], bench.cap),
      after=None,
    ).rows
    .map(r => {
      r.shows
      .iter()
      .filter_map(x => if x is Value(Int(n)) { Some(n) } else { None })
      .collect()
    })
    .flatten()
  } else {
    []
  }
  listed.sort()
  bench.sent.sort()
  let after = bench.snap()
  let wrong = self.wrong(before, after, bench.sent, listed)
  let turns = self.came_about(before, after)
  bench.watched.under.close()
  { statements: [..closing, ..statements], turns, wrong, stopped, }
}

///|
/// How it went with a cell.
priv enum Went {
  /// So many boxes had their turn, or so many times something was kept out.
  Well(Int32)
  /// It is stopped every time, and has to be: these words are in what it says.
  Stopped(String, String)
  NotOpened(Array[String])
  Badly(Array[String])
}

///|
async fn Cell::tried(
  self : Cell,
  on : async (async (&@driver.DatabaseDriver) -> Run) -> Run,
) -> Went {
  if self.may_be_stopped() is Some((words, reason)) {
    let mut stopped = 0
    let sizes = [1, 4]
    for many in sizes {
      let run = on(under => self.run(under, many, both_ways=many == 1)) catch {
        NotOpened::NotOpened(why) => return Went::NotOpened(why)
        error => return Badly([told(error)])
      }
      if run.stopped is Some(why) && why.contains(words) {
        if run.turns > 0 {
          return Badly(["it was stopped, and yet something is stored"])
        }
        stopped += 1
      }
    }
    if stopped == sizes.length() {
      return Stopped(words, reason)
    }
  }
  let bad = []
  let mut turns = 0
  let judge = (run : Run, many : Int32, how : String) => {
    match run.stopped {
      Some(why) if self.bad && !why.has_prefix("failed") => {
        // It is to be kept out in the words of the application, or by the engine where a decision would not know of it.
        if why.has_prefix("refused kept_out") ||
          (
            self.kind is All &&
            why.has_prefix("broken off") &&
            !why.contains("ORDER")
          ) {
          turns += self.to_come(many)
        } else {
          bad.push("\{how}: \{why}")
        }
        // Nothing of it may have been stored.
        if run.turns > 0 {
          bad.push("\{how}: it was refused, and yet something is stored")
        }
      }
      Some(why) => bad.push("\{how}: \{why}")
      None => {
        for one in run.wrong {
          bad.push("\{how}: \{one}")
        }
        let wanted = self.to_come(many) + self.beside()
        if run.turns != wanted {
          bad.push(
            "\{how}: it came about for \{run.turns} boxes, and was to for \{wanted}",
          )
        }
        if self.bad && run.wrong.is_empty() {
          bad.push(
            "\{how}: nothing was kept out, and there was nothing to keep out",
          )
        }
        turns += run.turns
      }
    }
  }
  let one = on(under => self.run(under, 2, both_ways=true)) catch {
    NotOpened::NotOpened(why) => return Went::NotOpened(why)
    error => return Badly(["it was not come to the end of it: \{told(error)}"])
  }
  judge(one, 2, "both ways round")
  let sent = []
  for many in [1, 4, 12] {
    let run = on(under => self.run(under, many, both_ways=false)) catch {
      error => return Badly([..bad, "\{many}: \{told(error)}"])
    }
    judge(run, many, "\{many}")
    if run.stopped is None && many > 1 {
      sent.push((many, run.statements))
    }
  }
  if sent is [(few, a), (more, b)] && told_apart(a, b) is Some(why) {
    bad.push(
      "for \{few} it takes \{a.length()} statements, for \{more} it takes \{b.length()}: \{why}",
    )
  }
  if bad.is_empty() {
    Well(turns)
  } else {
    Badly(bad)
  }
}

///|
/// Which statements there are more of the second time. This is where a comparison made elsewhere for a declaration as
/// it stands may be put in its place.
fn told_apart(few : Array[Sent], more : Array[Sent]) -> String? {
  guard by_kind(few) != by_kind(more) else { return None }
  let count = (all : Array[Sent]) => {
    let out : Map[String, Int32] = Map([])
    for one in all {
      let head = one.sql.split("(").next().unwrap_or("").to_owned()
      let from = if one.sql.split(" FROM ").to_array() is [_, from, ..] {
        " FROM \{from.split(" ").next().unwrap_or("")}"
      } else {
        ""
      }
      let sql = "\{head}\{from}"
      out[sql] = out.get(sql).unwrap_or(0) + 1
    }
    out
  }
  let had = count(few)
  let out = []
  for sql, n in count(more) {
    if n != had.get(sql).unwrap_or(0) {
      out.push("\{had.get(sql).unwrap_or(0)} and \{n} x \{sql}")
    }
  }
  Some(out.join(" | "))
}

///|
fn all_digits(s : StringView) -> Bool {
  s != "" && s.iter().all(c => c is ('0'..<='9'))
}

///|
/// `AXIOM_DIMENSIONS`: `n/m`, every m-th cell from the n-th on, and what has come of each is told; or words that have
/// to stand in the name of the cell. `AXIOM_DIMENSIONS_ON=pg`: on PostgreSQL.
async test "every kind of thing, in every way rows change" {
  guard @env.get_env_var("AXIOM_DIMENSIONS_ON") is Some("pg") else {
    each_cell(beside=1, run => run(@driver.SqliteDriver::open_memory()))
    return
  }
  let mut there = false
  // One database for all, and in it a schema for each: a database takes many times as long to make and to drop.
  @bench.on_postgres("dimensions", async fn(url) {
    there = true
    let first = @driver.PostgresDriver::open(url, max_connections=4)
    let making : &@driver.DatabaseDriver = first
    defer @async.protect_from_cancel(() => making.close())
    let mark = if url.contains("?") { "&" } else { "?" }
    // There is one of it for the whole database, and it would go with the schema that happened to ask for it first.
    ignore(making.execute("CREATE EXTENSION IF NOT EXISTS btree_gist", []))
    let mut made = 0
    each_cell(beside=8, async fn(run) {
      made += 1
      let schema = "axiom_test_\{made}"
      ignore(making.execute("CREATE SCHEMA \"\{schema}\"", []))
      defer @async.protect_from_cancel(async fn() {
        ignore(making.execute("DROP SCHEMA \"\{schema}\" CASCADE", []))
      })
      run(
        @driver.PostgresDriver::open(
          "\{url}\{mark}options=-csearch_path%3D\{schema}%2Cpublic",
          max_connections=2,
        ),
      )
    })
  })
  assert_true(there, msg="PostgreSQL is asked for and is not there")
}

///|
/// `on`: does something on a database that is empty. `beside`: so many cells side by side.
async fn each_cell(
  beside~ : Int32,
  on : async (async (&@driver.DatabaseDriver) -> Run) -> Run,
) -> Unit {
  let all = all_cells()
  let asked = @env.get_env_var("AXIOM_DIMENSIONS")
  let mine = []
  let part = match asked {
    Some(s) if s.split("/").to_array() is [n, m] &&
      all_digits(n) &&
      all_digits(m) => Some((@string.parse_int(n), @string.parse_int(m)))
    _ => None
  }
  for i, slot in all {
    let name = match slot {
      Tried(cell) => "\{cell}"
      Unwritten(cell, _) => "\{cell}"
    }
    let wanted = match (asked, part) {
      (_, Some((n, m))) => i % m == n
      (Some(words), None) => name.contains(words)
      (None, None) => true
    }
    if wanted {
      mine.push(slot)
    }
  }
  let red = []
  let say = (line : String) => if asked is Some(_) { println("CELL|\{line}") }
  let mut turns = 0
  let mut unopened = 0
  let mut stopped = 0
  let mut unwritten = 0
  let one = async fn(slot : Slot) {
    match slot {
      Unwritten(cell, why) => {
        unwritten += 1
        say("\{cell}|unwritten|0|\{why}")
      }
      Tried(cell) =>
        match cell.tried(on) {
          Well(n) => {
            turns += n
            say("\{cell}|well|\{n}|")
          }
          Stopped(words, reason) => {
            stopped += 1
            say("\{cell}|stopped|0|\{words}: \{reason}")
          }
          NotOpened(why) => {
            let codes = why.map(w => {
              w.split(" ").next().unwrap_or("").to_owned()
            })
            match cell.not_to_open() {
              Some((code, reason)) if codes.contains(code) => {
                unopened += 1
                say("\{cell}|not opened|0|\{code}: \{reason}")
              }
              _ => {
                red.push(
                  "\{cell}: not opened, and nothing says so: \{why.join("; ")}",
                )
                say("\{cell}|RED|0|not opened: \{why.join("; ")}")
              }
            }
          }
          Badly(why) => {
            red.push("\{cell}: \{why.join("\n    ")}")
            say("\{cell}|RED|0|\{why.join(" ;; ")}")
          }
        }
    }
  }
  // Most of the time a cell on PostgreSQL waits for its answers, so several go side by side there.
  let next = mine.iter()
  @async.with_task_group(group => {
    for _ in 0..<beside {
      group.spawn_bg(async fn() {
        while next.next() is Some(slot) {
          one(slot)
        }
      })
    }
  })
  if asked is Some(_) {
    println(
      "DONE|\{mine.length()} of \{all.length()}|\{turns} turns|not opened \{unopened}|stopped \{stopped}|unwritten \{unwritten}|red \{red.length()}",
    )
  }
  assert_true(
    red.is_empty(),
    msg="\{red.length()} of \{mine.length()} cells:\n\{red.join("\n")}",
  )
}

///|
/// Why an application is not opened with this in it: the check that says so, and what it says in a few words.
fn Cell::not_to_open(self : Cell) -> (String, String)? {
  if self.kind is Sweep && self.way is BornWith {
    return Some(
      (
        "C73", "a rule goes through a set into which the decision itself hands rows, and it is not said whether those count",
      ),
    )
  }
  match (self.kind, self.tells) {
    (Count | Sum | Latest | Earliest, Above | Who) =>
      Some(("C8", "what is kept goes only by columns the row is given itself"))
    (Stands | Turned, Above | Who) =>
      Some(("C8", "what is kept goes only by columns the row is given itself"))
    (Lookup | Check, Above | Who) =>
      Some(("C8", "no row is asked again when another one changes"))
    (Closed, Above | Who) =>
      Some(("C8", "the door is asked only when the row itself is written"))
    _ => None
  }
}

///|
/// What is opened and may be stopped every time: the words it is stopped with, and why. Where it is not, it has to come
/// to the right thing, as any other.
fn Cell::may_be_stopped(self : Cell) -> (String, String)? {
  match (self.kind, self.way) {
    (Sweep, BornWith) =>
      Some(
        (
          "NEEDS-ORDER", "a rule goes through a set into which the decision itself hands rows, and nothing can say which is first",
        ),
      )
    _ => None
  }
}
