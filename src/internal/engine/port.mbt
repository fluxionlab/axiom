///|
/// What a decision asks through. Each time it is run it is given one of its own.
priv struct Asking {
  work : Work
  ask : @plan.AskPlan
  /// It is only asked what it would say: whatever it reads need not be held.
  to_compare : Bool
  mut over : Bool
  /// The ids it was given for rows it has still to hand over.
  handed : Array[(String, String)]
  /// The first read that could not be answered: a row that is not held, a deadlock, a connection
  /// that is lost. Whatever the decision makes of the error, that is what the dispatch ends with.
  mut failed : Error?
  /// A read is under way.
  mut busy : Bool
  /// What it has been told.
  bases : Array[Basis]
  sets : Array[BasisSet]
  /// What it has looked at, for `loose_ends`: the items of the payload, whether a row had something
  /// personal in it, and the keys of the digests it has made.
  taken : Map[String, Unit]
  mut personal : Bool
  digested : Map[String, Unit]
}

///|
fn Asking::open(self : Asking) -> Unit raise @run.Stop {
  guard !self.over else {
    raise Broken("the decision of \{self.ask.name} is over, and still asks")
  }
}

///|
/// One read. Two at once would be told what the other one is told.
async fn[T] Asking::reads(self : Asking, f : async () -> T) -> T {
  self.sure(() => {
    self.open()
    if self.busy {
      raise @run.Stop::Broken(
        "the decision of \{self.ask.name} asks for something while it still waits for something else: one after the other",
      )
    }
  })
  self.busy = true
  defer {
    self.busy = false
  }
  // Also where it has given up waiting itself.
  errdefer (if self.failed is None {
    self.failed = Some(
      @run.Stop::Broken("a read of \{self.ask.name} was cut off"),
    )
  })
  f() catch {
    error => raise self.noted(error)
  }
}

///|
fn[T] Asking::sure(self : Asking, f : () -> T raise) -> T raise {
  f() catch {
    error => raise self.noted(error)
  }
}

///|
/// The same error; the first of them is what the dispatch fails with.
fn Asking::noted(self : Asking, error : Error) -> Error {
  if self.failed is None {
    self.failed = Some(error)
  }
  error
}

///|
fn Asking::read(
  self : Asking,
  number : Int32,
) -> @plan.GuardedPlan raise @run.Stop {
  self.open()
  guard self.ask.reads.get(number) is Some(read) else {
    raise Broken("\{self.ask.name} has no read \{number}")
  }
  read
}

///|
/// The rows this read has come to have to be held, with all that hangs on them, before the decision is
/// told anything of them.
async fn Asking::need(self : Asking) -> Unit {
  guard !self.to_compare else { return }
  let work = self.work
  let wanted = work.ask(() => work.collect(_ => [], hint=false, only=on_reads))
  self.hold(wanted)
}

///|
/// Holds it there and then, and the decision goes on: to begin anew would ask once more all that was asked
/// before, for each row that is asked for.
///
/// On PostgreSQL what comes before a lock that is held is only tried, so nobody waits for one who waits for
/// him: where it is not to be had, all of it begins again, and holds from its beginning whatever was asked for.
/// What was read before it was held is looked at again.
///
/// On SQLite a decision runs in a transaction that has had the whole database to itself since before its first
/// question: in between nobody can have changed anything.
async fn Asking::hold(self : Asking, wanted : @hold.Wanted) -> Unit {
  guard wanted.weight() > 0 && !self.to_compare else { return }
  self.work.hold(wanted)
}

///|
fn Asking::note(
  self : Asking,
  read : Int32,
  anchor : Bool,
  id : String,
) -> Unit {
  self.work.read.get_or_init((read, anchor), () => Map([]))[id] = ()
}

///|
/// Reads what all these rows are given out with: a column may be looked up in another row.
async fn Asking::given_ahead(
  self : Asking,
  entity : String,
  ids : Array[String],
  columns : Array[String],
) -> Unit {
  let eyes = self.work.eyes()
  self.work.read_ahead(ids, id => {
    let row : @plan.RowKey = { entity, id, }
    guard eyes.there(row) else { return }
    each_as_far(columns, column => ignore(eyes.read(Row(row), column)))
  })
}

///|
/// The row as the decision gets it: the columns it has said it reads.
async fn Asking::give(
  self : Asking,
  key : @plan.RowKey,
  columns : Array[String],
  as_read~ : Array[(String, String)] = [],
  batch? : Children,
) -> @plan.Stored? {
  let work = self.work
  let eyes = work.eyes()
  work.ask(() => {
    guard eyes.there(key) && work.store.get(key) is Some(row) else {
      return None
    }
    let cells : @plan.Cells = Map([])
    let ledger = work.ledger
    for column in columns {
      let gone_by = []
      ledger.basing = Some(gone_by)
      defer {
        ledger.basing = None
      }
      let value = copied(eyes.read(Row(key), column))
      cells[column] = value
      if !(value is Null) &&
        work.program().entity(key.entity) is Some(entity) &&
        entity.column(column) is Some(c) &&
        c.ty.any_personal() {
        self.personal = true
      }
      if work.quiet == 0 {
        for one in gone_by {
          self.bases.push({
            at: one.0,
            value: one.1,
            why: as_read.iter().find_first(x => x.0 == column).map(x => x.1),
            batch,
          })
        }
      }
    }
    Some({ ..row, cells, })
  })
}

///|
impl @code.Port for Asking with fn one(self, number, id) {
  self.reads(() => {
    guard self.read(number) is One(entity~, key=None, columns~, as_read~) else {
      raise @run.Stop::Broken(
        "\{self.ask.name}: read \{number} is not of one row",
      )
    }
    self.note(number, false, id)
    self.need()
    self.give({ entity, id, }, columns, as_read~)
  })
}

///|
impl @code.Port for Asking with fn many(self, number, ids) {
  self.reads(() => {
    guard self.read(number) is One(entity~, key=None, columns~, as_read~) else {
      raise @run.Stop::Broken(
        "\{self.ask.name}: read \{number} is not of one row",
      )
    }
    for id in ids {
      self.note(number, false, id)
    }
    self.need()
    self.given_ahead(entity, ids, columns)
    let out = []
    for id in ids {
      out.push(self.give({ entity, id, }, columns, as_read~))
    }
    out
  })
}

///|
impl @code.Port for Asking with fn one_by(self, number, cells) {
  self.reads(() => {
    guard self.read(number) is One(entity~, key=Some(key), columns~, as_read~) else {
      raise @run.Stop::Broken(
        "\{self.ask.name}: read \{number} does not go by a key",
      )
    }
    let work = self.work
    let plan = work.ask(() => work.store.key_plan(entity, key))
    for column in plan.columns {
      guard cells.contains(column) else {
        raise @run.Stop::Broken(
          "\{self.ask.name}: read \{number} goes by a key of \{entity}, and is not told its \{column}",
        )
      }
    }
    guard @names.key_lock(entity, key, plan, cells) is Some(name) else {
      return None
    }
    let wanted = @hold.Wanted::new()
    let mut said = false
    for i, line in work.root.keys {
      if line.key is Of(entity=e, key=k, _) &&
        e == entity &&
        k == key &&
        line.why is LookedFor &&
        line.when is Rehearsed {
        said = true
        work.want_key(wanted, name, Key(work.root.root, i))
      }
    }
    guard said else {
      raise @run.Stop::Broken(
        "\{self.ask.name}: the plan of what is held says nothing of the key that read \{number} goes by",
      )
    }
    self.hold(wanted)
    match work.ask(() => work.store.with_key(entity, key, cells)) {
      [id, ..] => {
        self.note(number, false, id)
        self.need()
        self.give({ entity, id, }, columns, as_read~)
      }
      [] => None
    }
  })
}

///|
impl @code.Port for Asking with fn all(self, number, anchor, except~) {
  self.reads(() => {
    guard self.read(number)
      is All(
        entity~,
        within~,
        where_~,
        order~,
        columns~,
        as_read~,
        may_grow~,
        ..
      ) else {
      raise @run.Stop::Broken(
        "\{self.ask.name}: read \{number} is not of a set",
      )
    }
    let work = self.work
    self.note(number, true, anchor)
    let row = (id : String) => {
      let at = At::Row({ entity, id, })
      { ..work.eyes(host=at, event=work.start), line: Some(at), }
    }
    let is_in = (id : String) => {
      if except is Some((column, other)) &&
        row(id).read(Row({ entity, id, }), column) == Text(other) {
        return false
      }
      match where_ {
        Some(where_) => @eval.holds(where_, row(id))
        None => true
      }
    }
    let all = work.ask(() => {
      work.quietly(() => {
        work.store.children({ entity, column: within, of: anchor, })
      })
    })
    work.read_ahead(all, id => ignore(is_in(id)))
    let ids = work.ask(() => work.quietly(() => all.filter(is_in)))
    for id in ids {
      self.note(number, false, id)
    }
    self.need()
    work.unnoted(() => work.sort(entity, order, ids, row))
    let set : Children = { entity, column: within, of: anchor, }
    self.sets.push({
      set,
      except,
      where_: where_.unwrap_or(Lit(Bool(true))),
      ids: ids.copy(),
      why: may_grow,
    })
    self.given_ahead(entity, ids, columns)
    let out = []
    for id in ids {
      if self.give({ entity, id, }, columns, as_read~, batch=set) is Some(row) {
        out.push(row)
      }
    }
    out
  })
}

///|
impl @code.Port for Asking with fn peek(self, number, id) {
  self.reads(() => {
    guard self.read(number) is Peek(entity~, columns~, why=_) else {
      raise @run.Stop::Broken("\{self.ask.name}: read \{number} is not a peek")
    }
    let work = self.work
    work.unwatched(() => work.unnoted(() => self.give({ entity, id, }, columns)))
  })
}

///|
impl @code.Port for Asking with fn old(self, number, id) {
  self.reads(() => {
    self.open()
    guard self.ask.rewrites.get(number) is Some(rewrite) else {
      raise @run.Stop::Broken("\{self.ask.name} has no rewrite \{number}")
    }
    self.give({ entity: rewrite.entity, id, }, rewrite.columns)
  })
}

///|
impl @code.Port for Asking with fn caller(self, entity) {
  self.sure(() => {
    self.open()
    guard self.work.by is Some(by) &&
      by.layers.iter().find_first(l => l.of == entity) is Some(layer) else {
      raise @run.Stop::Broken("nobody with a row of \{entity} is calling")
    }
    layer.id
  })
}

///|
impl @code.Port for Asking with fn took(self, item) {
  self.sure(() => self.open())
  self.taken[item] = ()
}

///|
impl @code.Port for Asking with fn now(self) {
  self.sure(() => self.open())
  self.work.now_used = true
  self.work.now.unwrap_or(self.work.received)
}

///|
impl @code.Port for Asking with fn received(self) {
  self.sure(() => self.open())
  self.work.received
}

///|
impl @code.Port for Asking with fn digest(self, key, text) {
  self.sure(() => {
    self.open()
    let digest = self.work.run.engine.env.digest(key, text)
    self.digested[key] = ()
    digest
  })
}

///|
impl @code.Port for Asking with fn number(self, entity) {
  self.sure(() => self.open())
  let id = self.work.run.new_id()
  self.handed.push((entity, id))
  id
}

///|
impl @code.Port for Asking with fn setting(self, name) {
  self.sure(() => {
    guard self.work.run.engine.env.settings.get(name) is Some(value) else {
      raise @run.Stop::Broken("there is no setting \{name}")
    }
    self.work.settings[name] = value
    value
  })
}

///|
impl @code.Port for Asking with fn random_code(self, length~, among~) {
  self.sure(() => {
    self.open()
    self.work.run.random_code(length, among)
  })
}

///|
/// Holds what these rows will bring about, all of it at once: row by row it would take a statement for
/// each, and begin again for each where the decision has asked what time it is.
async fn Work::hold_for_decided(
  self : Work,
  ask : @plan.AskPlan,
  rows : Array[(Int32, String, String?, @plan.Cells)],
) -> Unit {
  guard rows is [_, ..] && !self.once_more() else { return }
  self.run.memory.decided[ask.name] = rows.map(x => (x.1, x.3))
  let wanted = {
    self.quiet += 1
    self.ledger.mute += 1
    defer {
      self.quiet -= 1
      self.ledger.mute -= 1
    }
    self.guess([(0, { event: self.start, was: Some(self.start), })])
  }
  self.hold(wanted)
}

///|
/// Reads the rows these point at all together, however many there are. What is locked later on is
/// looked at once more then, as all that was read before.
async fn Work::read_pointed_at(
  self : Work,
  rows : Array[(Int32, String, String?, @plan.Cells)],
) -> Unit {
  let these : Map[String, Unit] = Map([])
  for one in rows {
    if one.2 is Some(id) {
      these[id] = ()
    }
  }
  for one in rows {
    for column in self.entity(one.1).columns {
      guard column.ty.points_to() is Some(to) &&
        one.3.get(column.name) is Some(Text(id)) &&
        // One of these themselves is not there yet.
        !these.contains(id) &&
        !self.store.now.contains({ entity: to, id, }) &&
        !self.store.base.contains({ entity: to, id, }) else {
        continue
      }
      self.store.lacks.rows[{ entity: to, id, }] = ()
    }
  }
  if !self.store.lacks.is_empty() {
    self.store.fetch(self.tx())
  }
}

///|
/// Runs the decision under the locks and puts there what it hands over, those that are pointed at
/// first. The rules begin when all of it is there, in the order it was handed over.
async fn Work::decide(
  self : Work,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
) -> Unit {
  guard self.run.engine.codes.get(Decide(ask.name)) is Some(Decide(decide)) else {
    raise @run.Stop::Broken("the decision of \{ask.name} is missing")
  }
  let (draws, ids) = (self.run.draws, self.run.ids)
  let (given, handed) = match self.handed_over {
    Some(handed_over) => handed_over
    None => {
      self.asked = Some({ ask, cells, decide, then: Map([]), })
      self.decided_from = (draws, ids)
      self.decision(ask, cells, decide)
    }
  }
  let first = self.handed_over is None
  self.handed_over = Some((given, handed))
  if first && self.run.engine.env.in_test && self.dry is None {
    self.run.draws = draws
    self.run.ids = ids
    let (bases, sets) = (self.ledger.bases.copy(), self.ledger.sets.copy())
    let (again, _) = self.decision(ask, cells, decide)
    self.ledger.bases.clear()
    self.ledger.bases.append(bases)
    self.ledger.sets.clear()
    self.ledger.sets.append(sets)
    guard again == given else {
      raise @run.Stop::Broken(
        "\{ask.name}: its decision, run twice on the same data, has not handed over the same. It has to each time; what nobody may guess is drawn through the engine",
      )
    }
  }
  let left : Array[(Int32, String, String?, @plan.Cells)] = []
  for i, one in given {
    match one {
      Append(entity~, id~, cells) => {
        guard ask.appends.contains(entity) else {
          raise @run.Stop::Broken(
            "\{ask.name} has not said that it adds a \{entity}",
          )
        }
        left.push((i, entity, id, cells))
      }
      Version(rewrite~, id~, version~, cells) => {
        guard ask.rewrites.get(rewrite) is Some(plan) else {
          raise @run.Stop::Broken("\{ask.name} has no rewrite \{rewrite}")
        }
        self.versions.push({
          row: { entity: plan.entity, id, },
          version,
          cells,
          written: false,
        })
      }
    }
  }
  let under : Map[(String, String), Int32] = Map([])
  for one in left {
    if one.2 is Some(id) {
      under[(one.1, id)] = under.get((one.1, id)).unwrap_or(0) + 1
    }
  }
  for one in handed {
    guard under.get(one) == Some(1) else {
      raise @run.Stop::Broken(
        "\{ask.name} has asked for the id of a new \{one.0} and has not handed over that one row",
      )
    }
  }
  let given_ids : Map[(String, String), Unit] = Map([])
  for one in handed {
    given_ids[one] = ()
  }
  for one in left {
    guard one.2 is None || given_ids.contains((one.1, one.2.unwrap())) else {
      raise @run.Stop::Broken(
        "\{ask.name} hands over a \{one.1} under an id it was not given",
      )
    }
  }
  self.read_pointed_at(left)
  self.hold_for_decided(ask, left)
  let ahead = []
  for one in left {
    ahead.push((one.1, self.told(self.entity(one.1), one.3)))
  }
  self.births_ahead(ahead)
  self.sets_ahead(ahead.map(one => ({ entity: one.0, id: "", }, one.1)))
  self.lines_ahead(self.lines_with(ahead))
  self.come_in_ahead(
    ahead.mapi((i, one) => {
      ({ entity: one.0, id: left[i].2.unwrap_or(""), }, one.1)
    }),
  )
  let from = self.queue.length()
  // What each has caused, in the order they were handed over.
  let caused : Array[Array[Happened]] = Array::makei(given.length(), _ => [])
  let turns = InTurn::new(left)
  self.ledger.handing = true
  for _ in 0..<left.length() {
    guard turns.next() is Some(at) else {
      raise @run.Stop::Broken(
        "\{ask.name}: the new rows point at each other in a circle",
      )
    }
    let (i, entity, id, cells) = left[at]
    guard ask.decided(entity) is Some(by) else {
      raise @run.Stop::Broken(
        "\{ask.name} has not said that it adds a \{entity}",
      )
    }
    self.ledger.nth = i
    let row = self.insert(entity, cells, Doing::of(by), id?)
    guard id is None || id == Some(row.id) else {
      raise @run.Stop::Broken(
        "\{ask.name}: the \{entity} is there already, so the id it was given is no use",
      )
    }
    caused[i].append(self.queue[from:].to_owned())
    self.queue.truncate(from)
  }
  self.ledger.handing = false
  self.told_of_new = None
  // Those of one row stay in the order they came in.
  for all in caused {
    self.queue.append(all)
  }
}

///|
/// The rows a decision hands over, each once all it points at of them have been: always the first that
/// can be, in the order they were handed over.
priv struct InTurn {
  /// Of each, which ones point at it.
  waiting : Array[Array[Int32]]
  /// How many times each still points at one that has not been.
  points : Array[Int32]
  /// Those that can be next. The greatest comes first, so they are in it with the sign turned.
  ready : @priority_queue.PriorityQueue[Int32]
}

///|
fn InTurn::new(rows : Array[(Int32, String, String?, @plan.Cells)]) -> InTurn {
  let by_id : Map[String, Array[Int32]] = Map([])
  for at, one in rows {
    if one.2 is Some(id) {
      by_id.get_or_init(id, () => []).push(at)
    }
  }
  let waiting = Array::makei(rows.length(), _ => [])
  let points = Array::make(rows.length(), 0)
  let ready = @priority_queue.PriorityQueue([])
  for at, one in rows {
    for value in one.3.values() {
      guard value is Text(id) && by_id.get(id) is Some(all) else { continue }
      for of in all {
        // Itself it does not wait for.
        if of != at {
          waiting[of].push(at)
          points[at] += 1
        }
      }
    }
    if points[at] == 0 {
      ready.push(-at)
    }
  }
  { waiting, points, ready, }
}

///|
/// None where each that is left points at another that is.
fn InTurn::next(self : InTurn) -> Int32? {
  guard self.ready.pop() is Some(first) else { return None }
  for at in self.waiting[-first] {
    self.points[at] -= 1
    if self.points[at] == 0 {
      self.ready.push(-at)
    }
  }
  Some(-first)
}

///|
/// Stands for the lines of the plan that hang on what a decision asks for, and on no node.
let on_reads : Int32 = -1

///|
async fn Work::decision(
  self : Work,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
  decide : async (&@code.Port, @plan.Cells) -> Array[@code.Given],
  to_compare~ : Bool = false,
) -> (Array[@code.Given], Array[(String, String)]) {
  let asking : Asking = {
    work: self,
    ask,
    to_compare,
    over: false,
    handed: [],
    failed: None,
    busy: false,
    bases: [],
    sets: [],
    taken: Map([]),
    personal: false,
    digested: Map([]),
  }
  let given = {
    defer {
      asking.over = true
    }
    decide(asking, copied_cells(cells)) catch {
      error => {
        if asking.failed is Some(failed) {
          raise failed
        }
        match error {
          @code.Declined::Declined(plan) => {
            guard ask.refuses.contains(plan) else {
              raise @run.Stop::Broken(
                "\{ask.name} has not said that it refuses with \{plan.code}",
              )
            }
            raise @run.Stop::Refused(plan, at=ask.name, about=None)
          }
          Anew(_) => raise error
          // What the framework says of how it is used never repeats a value.
          @code.Misused(why) =>
            raise @run.Stop::Broken("the decision of \{ask.name}: \{why}")
          error =>
            raise @run.Stop::from(error, at="the decision of \{ask.name}")
        }
      }
    }
  }
  if asking.failed is Some(failed) {
    raise failed
  }
  if asking.busy {
    raise @run.Stop::Broken(
      "the decision of \{ask.name} is over while a read of it is still under way",
    )
  }
  self.tally(asking, cells, given)
  self.ledger.bases.append(asking.bases)
  self.ledger.sets.append(asking.sets)
  (given.map(copied_given), asking.handed)
}
