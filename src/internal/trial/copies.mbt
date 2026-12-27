// The same business many times over in one dispatch. What a test asks for is done once more for a row that
// says the same: then as many of these can be put there at once as one likes, each with a copy of all the rows
// there are, so that none has anything to do with another. How many statements it takes does not go by how
// many there are, and to each comes what comes to it where it is the only one. Nobody has to think of what
// is to be tried: whatever a test does is tried so.

///|
/// Of what is done for a row: its entity, and the interaction that puts such rows there.
const EACH : String = "EachOfMany"

///|
const MANY : String = "DoesMany"

///|
/// The column with who has called.
const ME : String = "me"

///|
/// Why this cannot be done for many.
priv suberror Alone {
  Alone(String)
}

///|
/// What is asked for, as rules see it that are caused by a row: `kept` has what is the same for every copy
/// and is no column.
priv struct Said {
  ask : @plan.AskPlan
  kept : Map[String, (@plan.TypePlan, @plan.Value)]
}

///|
fn is_column(ty : @plan.TypePlan) -> Bool {
  match ty {
    Text(_, _)
    | Int
    | Bool
    | Time
    | Span
    | Decimal(_, _)
    | Date
    | Zone
    | OneOf(_)
    | Id(_)
    | Points(_, _) => true
    Opt(t) => is_column(t)
    _ => false
  }
}

///|
fn Said::ast(self : Said, x : @plan.Ast) -> @plan.Ast raise Alone {
  let me = (hops : Array[@plan.Hop], column : String, ty : @plan.TypePlan) => {
    @plan.Ast::Cell(Event, { from: EACH, hops, column, ty, })
  }
  match x {
    Cell(Event | Was, path) if path.from == self.ask.name => {
      let first = if path.hops is [hop, ..] { hop.via } else { path.column }
      match self.kept.get(first) {
        Some((ty, value)) if path.hops is [] => Lit(Of(ty, value))
        Some(_) => raise Alone("a rule goes on from \{first}")
        None => Cell(Event, { ..path, from: EACH, })
      }
    }
    Arg(name, ty) =>
      match self.kept.get(name) {
        Some((ty, value)) => Lit(Of(ty, value))
        None => me([], name, ty)
      }
    Mine(path) =>
      me(
        [{ via: ME, to: path.from, maybe: false, now: false, }, ..path.hops],
        path.column,
        path.ty,
      )
    MineId =>
      match self.ask.who.of {
        Some(of) => me([], ME, Id(of.name))
        None => raise Alone("nobody has called")
      }
    Claim(_, _) => raise Alone("a claim of the caller")
    IsLive(who, id) => IsLive(who, self.ast(id))
    Apply(op, parts) => Apply(op, parts.map(p => self.ast(p)))
    Held(h) => Held({ ..h, body: self.ast(h.body), })
    IfGiven(name, part) => IfGiven(name, self.ast(part))
    Beside(b) => Beside({ ..b, where_: self.ast(b.where_), })
    HowMany(set) =>
      HowMany({ ..set, of: self.ast(set.of), where_: self.ast(set.where_), })
    Cell(_, _)
    | IdOf(_)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => x
  }
}

///|
fn Said::cells(
  self : Said,
  cells : Array[@plan.CellPlan],
) -> Array[@plan.CellPlan] raise Alone {
  cells.map(c => { ..c, value: self.ast(c.value), })
}

///|
fn Said::then(self : Said, then : @plan.ThenPlan) -> @plan.ThenPlan raise Alone {
  guard then is Apply(effects) else { return then }
  Apply(
    effects.map(e => {
      match e {
        Set(cell) => @plan.EffectPlan::Set(self.cells([cell])[0])
        SetIfGiven(cell) => SetIfGiven(self.cells([cell])[0])
        Born(entity~, cells) => Born(entity~, self.cells(cells))
        Moves(..) | Remove => e
      }
    }),
  )
}

///|
fn Said::step(self : Said, step : @plan.StepPlan) -> @plan.StepPlan raise Alone {
  let or_ = (then : @plan.ThenPlan?) => {
    match then {
      Some(then) => Some(self.then(then))
      None => None
    }
  }
  let host : @plan.HostPlan = match step.host {
    At(find) =>
      At(
        match find {
          ById(id, missing~) => ById(self.ast(id), missing=or_(missing))
          ByMaybe(id, none~, missing~) =>
            ByMaybe(self.ast(id), none=self.then(none), missing=or_(missing))
          ByKey(key~, cells, missing~) =>
            ByKey(key~, self.cells(cells), missing=self.then(missing))
          OrBorn(key~, cells, rest~) =>
            OrBorn(key~, self.cells(cells), rest=self.cells(rest))
          OwnRow => raise Alone("a rule is about what has caused it")
        },
      )
    Each(each) =>
      Each({
        ..each,
        of: self.ast(each.of),
        where_: self.ast(each.where_),
        shut: match each.shut {
          Closed(cond, or_refuse) => Closed(self.ast(cond), or_refuse)
          shut => shut
        },
      })
  }
  {
    ..step,
    host,
    arms: step.arms.map(arm => {
      let if_ : @plan.GuardPlan = match arm.if_ {
        When(cond) => When(self.ast(cond))
        Judged(key, a, b, called~) =>
          Judged(key, self.ast(a), self.ast(b), called~)
        Always | Otherwise => arm.if_
      }
      { if_, then: self.then(arm.then), }
    }),
    turns: step.turns.map(turn => {
      ..turn,
      line: {
        ..turn.line,
        by: turn.line.by.map(by => { ..by, of: self.ast(by.of), }),
      },
    }),
  }
}

///|
/// An application, and what is asked of it.
priv struct Asked {
  /// It does it for every row that is put there.
  program : @plan.Program
  codes : @code.Codes
  said : Said
  /// What the row of the first copy has in it.
  cells : @plan.Cells
  given : @plan.Cells
  /// By entity, the columns and the rows as they stand in the table.
  rows : Array[(String, Array[String], Array[Array[@driver.SqlValue]])]
  /// By entity, which of the columns have an id in them.
  ids : Map[String, Array[String]]
  /// Of all rows there are.
  there : Map[String, Unit]
  settings : Map[String, @plan.Value]
  now : Int64
}

///|
/// The id of the same row in another copy. Which of two rows of one copy comes first by its id stays as it is.
fn in_copy(id : String, copy : Int32) -> String {
  if copy == 0 {
    id
  } else {
    "\{id}-\{copy}"
  }
}

///|
fn Asked::value(self : Asked, value : @plan.Value, copy : Int32) -> @plan.Value {
  match value {
    Text(id) if self.there.contains(id) => Text(in_copy(id, copy))
    Many(all) => Many(all.map(v => self.value(v, copy)))
    One(all) =>
      One(Map::from_iter(all.iter().map(x => (x.0, self.value(x.1, copy)))))
    value => value
  }
}

///|
fn Asked::has_id(self : Asked, value : @plan.Value) -> Bool {
  match value {
    Text(id) => self.there.contains(id)
    Many(all) => all.any(v => self.has_id(v))
    One(all) => all.values().any(v => self.has_id(v))
    _ => false
  }
}

///|
async fn columns_of(
  driver : &@driver.DatabaseDriver,
  entity : String,
) -> Array[String] {
  let table = @names.table(entity).replace_all(old="\"", new="")
  driver
  .query("SELECT \"name\" FROM pragma_table_info('\{table}')", [])
  .map(r => {
    match r.get_at(0) {
      Some(Text(name)) => name
      _ => ""
    }
  })
}

///|
async fn rows_of(
  driver : &@driver.DatabaseDriver,
  entity : String,
  columns : Array[String],
) -> Array[Array[@driver.SqlValue]] {
  driver
  .query(
    "SELECT \{columns.map(c => "\"\{c}\"").join(", ")} FROM \{@names.table(entity)}",
    [],
  )
  .map(r => r.values)
}

///|
async fn asked_of(
  plans : Array[@plan.ModulePlan],
  codes : @code.Codes,
  engine : @engine.Engine,
  interaction : String,
  by : @plan.ByPlan,
  given : @plan.Cells,
) -> Asked {
  let env = engine.env
  let ask = match env.program.ask(interaction) {
    Some(ask) => ask
    None => raise Alone("there is no \{interaction}")
  }
  guard ask.once is None else { raise Alone("it is done once") }
  let rows = []
  let ids : Map[String, Array[String]] = Map([])
  let there : Map[String, Unit] = Map([])
  for entity in env.program.entities {
    let columns = columns_of(env.driver, entity.name)
    let all = rows_of(env.driver, entity.name, columns)
    rows.push((entity.name, columns, all))
    ids[entity.name] = [
      "id",
      ..entity.columns.filter(c => c.ty.points_to() is Some(_)).map(c => c.name),
    ]
    let at = columns.search("id").unwrap()
    for row in all {
      if row[at] is Text(id) {
        there[id] = ()
      }
    }
  }
  let bare : Asked = {
    program: env.program,
    codes,
    said: { ask, kept: Map([]), },
    cells: Map([]),
    given,
    rows,
    ids,
    there,
    settings: env.settings,
    now: (env.clock)(),
  }
  let cells : @plan.Cells = Map([])
  let kept : Map[String, (@plan.TypePlan, @plan.Value)] = Map([])
  let columns : Array[@plan.ColumnPlan] = []
  for item in ask.items {
    let value = given.get(item.name).unwrap_or(Null)
    if is_column(item.ty) {
      columns.push({
        name: item.name,
        ty: item.ty,
        how: if item.ty.points_to() is Some(_) {
          Link
        } else {
          Fixed
        },
        owners: [],
        group: None,
      })
      cells[item.name] = value
    } else if bare.has_id(value) {
      raise Alone("\{item.name} names rows in a list")
    } else {
      kept[item.name] = (item.ty, value)
    }
  }
  if ask.who.of is Some(of) {
    columns.push({
      name: ME,
      ty: Id(of.name),
      how: Link,
      owners: [],
      group: None,
    })
    cells[ME] = Text(by.id)
  }
  let said = { ask, kept, }
  let each : @plan.EntityPlan = { name: EACH, columns, projects: None, }
  let many : @plan.AskPlan = {
    ..ask,
    name: MANY,
    who: {
      kind: System,
      name: "system",
      of: None,
      live: [],
      never_stops: None,
      layer: None,
      only: [],
      waiver: None,
    },
    items: [],
    checks: [],
    needs: [],
    outcome: Done(ignoring=[]),
    appends: [..ask.appends, EACH],
    steps: [],
    decides: true,
  }
  let steps = ask.steps.map(s => said.step(s))
  let module_ : @plan.ModulePlan = {
    name: "many",
    parts: [
      Entity(each, {
        entity: EACH,
        keys: [],
        gates: [],
        checks: [],
        aparts: [],
        one_of: [],
        on_remove: Map([]),
        sequences: [],
      }),
      Interaction(many),
    ],
    wires: if steps is [] {
      []
    } else {
      [{ on: Born(EACH), steps, }]
    },
    said: [],
    derived: [],
    unrecorded: [],
    used: [],
    unfit: [],
  }
  // The rules have their names once: nobody asks for it by itself here.
  let others = plans.map(m => {
    let parts = m.parts.map(part => {
      match part {
        Interaction(one) if one.name == ask.name =>
          @plan.PartPlan::Interaction({ ..one, steps: [], })
        _ => part
      }
    })
    { ..m, parts, }
  })
  { ..bare, program: @check.program([..others, module_]), said, cells, }
}

///|
/// What came of so many of them.
priv struct Came {
  end : String
  /// The rows of each copy, as the first one has them; and of those that belong to none, or to several.
  copies : Array[Array[String]]
  apart : Array[String]
  sent : Map[(Int32, String, String), Int32]
}

///|
const NEEDS_ORDER : String = "stopped: NEEDS-ORDER"

///|
/// Why it was stopped, but for what is another each time: which rows it was about.
fn ending(error : Error) -> String {
  match error {
    @run.Stop::Refused(plan, ..) => "refused: \{plan.code}"
    @run.Stop::Broken(why) =>
      "stopped: \{why.split(" ").take(if why.contains("NEEDS-ORDER") { 1 } else { 4 }).join(" ")}"
    error => "stopped: \{error}"
  }
}

///|
/// However many values stand in a list, however many rows are written, and however often a part is said for one more
/// of them, it is the same statement.
fn shape(sql : String) -> String {
  // What is written is told by the table: a row may have a word where another has none.
  if sql.split("INSERT INTO ").to_array() is [_, into, ..] &&
    into.split(" VALUES ").to_array() is [head, _, ..] {
    return "INSERT INTO \{head} VALUES .."
  }
  let out = StringBuilder()
  let all = sql.to_array()
  let mut i = 0
  while i < all.length() {
    let c = all[i]
    let number = c is ('0'..<='9') &&
      (i == 0 || all[i - 1] is (' ' | '(' | ',' | '='))
    i += 1
    if number || c is ('?' | '$') {
      out.write_char('?')
      while i < all.length() && all[i] is ('0'..<='9') {
        i += 1
      }
    } else {
      out.write_char(c)
    }
  }
  let mut said = out.to_string()
  for ;; {
    let was = said
    for pair in [("?, ?", "?"), ("(?), (?)", "(?)"), ("?,?", "?")] {
      said = said.replace_all(old=pair.0, new=pair.1)
    }
    if said == was {
      break
    }
  }
  for between in [" UNION ALL ", " OR "] {
    let bare = (part : String) => part.trim(chars="() ").to_owned()
    let parts : Array[String] = []
    for part in said.split(between) {
      let part = part.to_owned()
      if !(parts.last() is Some(last) && bare(last).has_suffix(bare(part))) {
        parts.push(part)
      }
    }
    said = parts.join(between)
  }
  // Which of the parts was the last can no more be told by them.
  said.replace_all(old="(", new="").replace_all(old=")", new="")
}

///|
test "however many there are, it is the same statement" {
  let same = (a : String, b : String) => assert_eq(shape(a), shape(b))
  same(
    "SELECT t FROM a WHERE id IN (?1)", "SELECT t FROM a WHERE id IN (?1, ?2, ?3)",
  )
  same(
    "SELECT t FROM a WHERE id IN ($1)", "SELECT t FROM a WHERE id IN ($1, $2)",
  )
  same(
    "WITH k(\"c0\") AS (VALUES (0, ?1)) SELECT k", "WITH k(\"c0\") AS (VALUES (0, ?1), (1, ?2)) SELECT k",
  )
  same(
    "SELECT t WHERE ((a = ?1 AND b = ?2))", "SELECT t WHERE ((a = ?1 AND b = ?2) OR (a = ?3 AND b = ?4))",
  )
  same("SELECT ?1 UNION ALL SELECT ?2", "SELECT ?1")
  same(
    "INSERT INTO a VALUES (?1, NULL)", "INSERT INTO a VALUES (?1, NULL), (?2, ?3)",
  )
  assert_true(shape("SELECT a") != shape("SELECT b"))
}

///|
fn text_of(value : @driver.SqlValue) -> String {
  match value {
    Text(s) => s
    Int(n) => "\{n}"
    Null => "-"
    value => "\{@debug.to_string(value)}"
  }
}

///|
/// The rows there are afterwards, apart by whose they are. What a rule has made belongs to whom it points at.
async fn Asked::told(
  self : Asked,
  driver : &@driver.DatabaseDriver,
  many : Int32,
) -> (Array[Array[String]], Array[String]) {
  let whose : Map[String, Int32] = Map([])
  let base : Map[String, String] = Map([])
  for id, _ in self.there {
    for copy in 0..<many {
      whose[in_copy(id, copy)] = copy
      base[in_copy(id, copy)] = id
    }
  }
  let rows = []
  for of in self.rows {
    let (entity, columns, _) = of
    let ids = self.ids[entity]
    for row in rows_of(driver, entity, columns) {
      let points = []
      for i, column in columns {
        if ids.contains(column) && row[i] is Text(id) {
          points.push(id)
        }
      }
      rows.push((entity, columns, ids, row, points))
    }
  }
  // One new row may point at another.
  for ;; {
    let mut more = false
    for row in rows {
      let (_, columns, _, cells, points) = row
      guard cells[columns.search("id").unwrap()] is Text(own) &&
        !whose.contains(own) else {
        continue
      }
      for to in points {
        if whose.get(to) is Some(copy) {
          whose[own] = copy
          more = true
          break
        }
      }
    }
    if !more {
      break
    }
  }
  let copies = Array::makei(many, _ => [])
  let apart = []
  for row in rows {
    let (entity, columns, ids, cells, points) = row
    let mut copy : Int32? = None
    let mut several = false
    for to in points {
      match (copy, whose.get(to)) {
        (None, at) => copy = at
        (Some(a), Some(b)) if a != b => several = true
        _ => ()
      }
    }
    let said = []
    for i, column in columns {
      if column == "_event" {
        continue
      }
      let value = match cells[i] {
        Text(id) if ids.contains(column) => base.get(id).unwrap_or("new")
        value => text_of(value)
      }
      said.push("\{column} \{value}")
    }
    let said = "\{entity}: \{said.join(", ")}"
    match copy {
      Some(copy) if !several => copies[copy].push(said)
      _ => apart.push(if several { "of several: \{said}" } else { said })
    }
  }
  copies.each(c => c.sort())
  apart.sort()
  (copies, apart)
}

///|
/// Puts so many copies there, and does it for all of them at once.
async fn Asked::of_many(self : Asked, many : Int32) -> Came {
  let ask = self.said.ask
  let codes = self.codes.copy()
  codes[Decide(MANY)] = Decide(async fn(port, _) {
    let out = []
    for copy in 0..<many {
      if self.said.ask.steps is [_, ..] {
        let cells : @plan.Cells = Map([])
        for column, value in self.cells {
          cells[column] = self.value(value, copy)
        }
        out.push(@code.Given::Append(entity=EACH, id=None, cells))
      }
      if self.codes.get(Decide(ask.name)) is Some(Decide(decide)) {
        let given : @plan.Cells = Map([])
        for name, value in self.given {
          given[name] = self.value(value, copy)
        }
        out.append(decide(port, given))
      }
    }
    out
  })
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() {
    driver.close() catch {
      _ => ()
    }
  })
  let shelf : Shelf = { there: Map([]), }
  let env = @run.Env::new(
    @kernel.Cap::mint(),
    driver,
    self.program,
    clock=() => self.now,
    blobs=Some(shelf),
    settings=self.settings,
    digest_keys=Map::from_iter(
      self.program.digest_keys.iter().map(name => (name, b"the key of a test")),
    ),
    in_test=true,
  )
  let engine = @engine.Engine::open(
    env,
    codes,
    post_commit=[],
    take_back=false,
    both_ways=false,
    table=@meet.judged(self.program).table,
  )
  @driver.with_transaction(env.cap, driver, async fn(tx) {
    for of in self.rows {
      let (entity, columns, rows) = of
      let ids = self.ids[entity]
      for row in rows {
        for copy in 0..<many {
          let values = row.mapi((i, value) => {
            match value {
              Text(id) if ids.contains(columns[i]) && self.there.contains(id) =>
                @driver.SqlValue::Text(in_copy(id, copy))
              value => value
            }
          })
          ignore(
            tx.execute(
              "INSERT INTO \{@names.table(entity)} (\{columns.map(c => "\"\{c}\"").join(", ")}) VALUES (\{columns.mapi((i, _) => "?\{i + 1}").join(", ")})",
              values,
            ),
          )
        }
      }
    }
  })
  let since = @env.now()
  let end = try {
    ignore(
      @engine.dispatch(
        engine,
        Asked(
          interaction=MANY,
          by={
            kind: System,
            name: "system",
            id: "many",
            claims: [],
            layers: [],
            until: None,
          },
          cells=Map([]),
          seen=Map([]),
        ),
      ),
    )
    "done"
  } catch {
    error => ending(error)
  }
  let sent : Map[(Int32, String, String), Int32] = Map([])
  if @env.get_env_var("AXIOM_SENT") is Some(_) {
    println("== \{many} at once: \{end}, \{@env.now() - since} ms")
    for one in engine.sent() {
      println("\{one.layer} \{one.by} \{one.values} \{shape(one.sql)}")
    }
  }
  for one in engine.sent() {
    let key = (one.layer, one.by, shape(one.sql))
    sent[key] = sent.get(key).unwrap_or(0) + 1
  }
  let (copies, apart) = self.told(driver, many)
  { end, copies, apart, sent, }
}

///|
/// What of these is not among those, and the other way round.
fn differs(a : Array[String], b : Array[String]) -> String {
  let left = b.copy()
  let more = []
  for one in a {
    match left.search(one) {
      Some(i) => ignore(left.remove(i))
      None => more.push(one)
    }
  }
  "\{more.join(" | ")} INSTEAD OF \{left.join(" | ")}"
}

///|
/// How many are done at once. Every statement that is sent more often for the last than for the one before is
/// asked for one after the other.
let at_once : Array[Int32] = [1, 4, 12]

///|
/// Others for whoever looks into it by hand: `AXIOM_COPIES=1,4,20`. And with `AXIOM_SENT=1` it prints every statement
/// it has sent, and who has.
fn how_many() -> Array[Int32] {
  guard @env.get_env_var("AXIOM_COPIES") is Some(all) else { return at_once }
  all
  .split(",")
  .map(n => {
    @string.parse_int(n) catch {
      _ => abort("AXIOM_COPIES has to be numbers")
    }
  })
  .to_array()
}

///|
/// Does what a test asks for, and then the same for many at once, each on a copy of the rows there were. `tells`
/// is told what is not as it has to be: a statement that is sent more often where there are more of them, or one
/// of them to which something else comes than where it is alone. `alone`: is told why it could not be tried.
/// SQLite only: elsewhere it does what it is asked for, and that is all.
pub async fn[T] for_many(
  plans : Array[@plan.ModulePlan],
  codes : @code.Codes,
  engine : @engine.Engine,
  interaction : String,
  by : @plan.ByPlan,
  given : @plan.Cells,
  does : async () -> T,
  tells~ : (String) -> Unit,
  alone~ : (String) -> Unit,
) -> T {
  if !(engine.env.driver.dialect() is Sqlite) {
    return does()
  }
  let asked = asked_of(plans, codes, engine, interaction, by, given) catch {
    Alone(why) => {
      alone(why)
      return does()
    }
    error => raise error
  }
  let done : Result[T, Error] = Ok(does()) catch { error => Err(error) }
  let here = match done {
    Ok(_) => "done"
    Err(error) => ending(error)
  }
  let (was, was_apart) = asked.told(engine.env.driver, 1)
  let all = []
  for many in how_many() {
    all.push((many, asked.of_many(many)))
  }
  let one = all[0].1
  // The row that says it has to be there as long as what it names is.
  if one.end == "refused: still_referenced" && here != one.end {
    alone("what it names is removed")
    return again(done)
  }
  // Whether that is right is told by whoever has asked for it. How many cause something has a say in whether an
  // order is needed, and that it is a row that does.
  if here.has_prefix("stopped") != one.end.has_prefix("stopped") {
    alone("\{here} where it is asked for, and \{one.end} where a row causes it")
    return again(done)
  }
  if (here == "done") != (one.end == "done") {
    tells("asked for it is \{here}, and caused by a row \{one.end}")
  } else if here == "done" &&
    (one.copies[0] != was[0] || one.apart != was_apart) {
    tells(
      "caused by a row it comes to something else than asked for: \{differs(one.copies[0], was[0])} ; \{differs(one.apart, was_apart)}",
    )
  }
  for came in all[1:] {
    if came.1.end != one.end && came.1.end == NEEDS_ORDER {
      alone(
        "alone it is \{one.end}, and with others like it an order is needed",
      )
      return again(done)
    }
  }
  for came in all[1:] {
    let (many, came) = came
    if came.end != one.end {
      tells("alone it is \{one.end}, and \{many} at once \{came.end}")
      continue
    }
    for copy, rows in came.copies {
      if rows != one.copies[0] {
        tells(
          "of \{many} at once, to number \{copy} comes something else than to one alone: \{differs(rows, one.copies[0])}",
        )
        break
      }
    }
    let apart = []
    for _ in 0..<many {
      apart.append(one.apart)
    }
    apart.sort()
    if came.apart != apart {
      tells("\{many} at once: \{differs(came.apart, apart)}")
    }
  }
  let ((few, a), (many, b)) = (all[all.length() - 2], all[all.length() - 1])
  for key, n in b.sent {
    let had = a.sent.get(key).unwrap_or(0)
    if n > had {
      let (layer, by, sql) = key
      tells(
        "asked one by one, \{had} times for \{few} and \{n} for \{many}: layer \{layer}, \{if by == "" { "no rule in particular" } else { by }}: \{sql}",
      )
    }
  }
  again(done)
}

///|
/// What came of it, as if nothing had been done in between.
fn[T] again(done : Result[T, Error]) -> T raise {
  match done {
    Ok(done) => done
    Err(error) => raise error
  }
}
