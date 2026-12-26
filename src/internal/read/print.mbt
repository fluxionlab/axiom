// What is asked of the database, as text: rows, the ways between them, conditions. How a whole
// statement is put together is in `statement.mbt`, who is calling in `caller.mbt`, what of a column
// may be seen in `hidden.mbt`.
//
// The names that stand in a statement for something of the kernel begin with `_`, as no name of an
// application does. Those of rows (`r`, `j1`, `x2`) only stand before a point.

///|
/// A parameter in the text of a statement until all of it is there. No other text has this character.
const MARK : Char = '\u{1}'

///|
/// The last moment there is, `Lit::Forever`. As `eval` has it.
const FOREVER : Int64 = 9223372036854775807L

///|
/// One statement in the making.
priv struct Print {
  tables : @land.Tables
  dialect : @driver.Dialect
  program : @plan.Program
  by : @plan.ByPlan
  now : Int64
  /// The policies of the query, for what stands in `visible_or`.
  under : Array[@plan.PolicyPlan]
  args : @plan.Cells
  /// What tells them from others in the same statement.
  args_of : String
  /// The name it was bound by, how it stands there, the value.
  binds : Array[(String, @plan.TypePlan, @driver.SqlValue)]
  whys : Array[Why]
  mine : Array[(Int32, OfMine, String)]
  /// The entities it reads.
  entities : Array[String]
  /// Of the columns it brings, those a look at which is kept on record.
  kept : Array[Kept]
  /// A secret is only compared where the payload brings it: whoever knows it may.
  may_compare_secret : Bool
  names : Ref[Int32]
}

///|
/// What is asked of the caller outside of `_me`.
#derive(Eq)
priv enum OfMine {
  Value(@plan.Path)
  Erased(@plan.Path)
  NoRow(@plan.Path)
}

///|
/// Where the caller is found.
priv enum Caller {
  /// Nobody the condition could ask about.
  Nobody
  /// Outside of `_me`: this layer.
  Layer(Int32)
  /// Where the row itself is at hand.
  At(Host)
}

///|
/// A row at hand: what it is called, and its entity.
priv struct Host {
  at : String
  entity : String
}

///|
priv struct Join {
  /// The way walked, from a name by a column.
  way : String
  name : String
  entity : String
  text : String
}

///|
/// What the rows an expression speaks of are called, in one `FROM`.
priv struct Scope {
  joins : Array[Join]
  /// The rows at hand may be missing, so every join is a `LEFT JOIN`.
  loose : Bool
  me : Caller
  line : Host
  /// The row a named condition is said of, and the way to it.
  host : (Host, Array[@plan.Hop])?
  beside : Array[(Int32, Host)]
}

///|
fn Scope::new(me : Caller, line : Host, loose~ : Bool = false) -> Scope {
  { joins: [], loose, me, line, host: None, beside: [], }
}

///|
/// The same rows, and nobody the condition could ask about. A query asks nothing of the caller.
fn Scope::of_nobody(self : Scope) -> Scope {
  { ..self, me: Nobody, }
}

///|
let nothing : Host = { at: "", entity: "", }

///|
fn Print::new(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  now : Int64,
  under~ : Array[@plan.PolicyPlan] = [],
  args~ : @plan.Cells = Map([]),
) -> Print {
  Print::of(env.program, env.driver.dialect(), tables, by, now, under~, args~)
}

///|
/// The same with no database at hand: all that a statement is put together from.
fn Print::of(
  program : @plan.Program,
  dialect : @driver.Dialect,
  tables : @land.Tables,
  by : @plan.ByPlan,
  now : Int64,
  under~ : Array[@plan.PolicyPlan],
  args~ : @plan.Cells,
) -> Print {
  {
    tables,
    dialect,
    program,
    by,
    now,
    under,
    args,
    args_of: "",
    binds: [],
    whys: [],
    mine: [],
    entities: [],
    kept: [],
    may_compare_secret: false,
    names: Ref(0),
  }
}

///|
/// Something that may be declared and that no statement is written with. An application that would come
/// to it is not opened, see `unwritten`.
fn not_yet(what : String) -> @run.Stop {
  Broken("\{what} cannot be asked of the database yet")
}

///|
fn Print::name(self : Print, start : String) -> String {
  self.names.val += 1
  "\{start}\{self.names.val}"
}

///|
/// The table of an entity, and that it is read.
fn Print::from(self : Print, entity : String) -> String {
  if !self.entities.contains(entity) {
    self.entities.push(entity)
  }
  @names.table(entity)
}

///|
fn id_of(at : String) -> String {
  "\{at}.\{@names.column("id")}"
}

///|
/// A parameter. The same one stands in a statement as often as it is needed.
fn Print::bind(
  self : Print,
  name : String,
  ty : @plan.TypePlan,
  value : @plan.Value,
) -> String raise @run.Stop {
  let at = match self.binds.search_by(b => b.0 == name) {
    Some(i) => i
    None => {
      let bound : @driver.SqlValue = if value is Null {
        Null
      } else {
        self.tables.bind(ty, value)
      }
      self.binds.push((name, ty, bound))
      self.binds.length() - 1
    }
  }
  "\{MARK}\{at}\{MARK}"
}

///|
/// The statement with its parameters in place, numbered as they come. One that does not stand there
/// is not sent: PostgreSQL could not tell its type and refuses the whole of it.
fn Print::finished(
  self : Print,
  text : String,
) -> (String, Array[@driver.SqlValue]) {
  let out = StringBuilder()
  let used : Array[Int32] = []
  let mut at = 0
  for part in text.split(MARK.to_string()) {
    // Between two marks stands the place of a parameter.
    if at % 2 == 0 {
      out.write_view(part)
    } else {
      let i = @string.parse_int(part) catch { _ => abort("a torn parameter") }
      let number = match used.search(i) {
        Some(n) => n + 1
        None => {
          used.push(i)
          used.length()
        }
      }
      out.write_string(self.tables.parameter(self.binds[i].1, number))
    }
    at += 1
  }
  (out.to_string(), used.map(i => self.binds[i].2))
}

///|
/// Text that stands in the statement itself, so that an index over some of the rows can be used.
fn Print::text(self : Print, s : String) -> String raise @run.Stop {
  if s.iter().any(c => c < ' ') {
    self.bind("text \{s}", Text(0, 0), Text(s))
  } else {
    "'\{s.replace_all(old="'", new="''")}'"
  }
}

///|
/// A whole number. PostgreSQL takes a short one for a small one, and two small ones may not add up.
fn Print::whole(self : Print, n : Int64) -> String {
  match self.dialect {
    Postgres => "(\{n})::bigint"
    // In brackets, as two signs in a row begin a comment.
    Sqlite => if n < 0L { "(\{n})" } else { n.to_string() }
  }
}

///|
/// A column where it is kept: the row, and the type it is declared with. That of a path may say
/// besides that there may be no row to walk to.
priv struct Place {
  host : Host
  column : String
  ty : @plan.TypePlan
  owners : Array[@plan.OwnerPlan]
  /// There may be no such row.
  maybe : Bool
}

///|
fn Place::sql(self : Place) -> String {
  "\{self.host.at}.\{@names.column(self.column)}"
}

///|
/// The way from the row `host` to the column at the end of a path.
fn Print::place(
  self : Print,
  s : Scope,
  host : Host,
  path : @plan.Path,
) -> Place raise @run.Stop {
  let (host, maybe) = self.walk(s, host, path.hops, s.loose)
  self.at_home(s, host, path.column, maybe)
}

///|
/// The row the hops lead to, and whether it may be missing. Each way is joined once.
fn Print::walk(
  self : Print,
  s : Scope,
  host : Host,
  hops : Array[@plan.Hop],
  maybe : Bool,
) -> (Host, Bool) raise @run.Stop {
  let mut host = host
  let mut maybe = maybe
  for hop in hops {
    // The reference may itself be that of the row above.
    let from = self.at_home(s, host, hop.via, maybe)
    maybe = from.maybe || hop.maybe
    let way = from.sql()
    host = match s.joins.iter().find_first(j => j.way == way) {
      Some(j) => { at: j.name, entity: j.entity, }
      None => {
        let at = self.name("j")
        let join = if maybe { "LEFT JOIN" } else { "JOIN" }
        s.joins.push({
          way,
          name: at,
          entity: hop.to,
          text: "\{join} \{self.from(hop.to)} \{at} ON \{id_of(at)} = \{way}",
        })
        { at, entity: hop.to, }
      }
    }
  }
  (host, maybe)
}

///|
/// The column of a row, or where it is kept: a `Lookup` is a column of the row above and is in no
/// table of its own.
fn Print::at_home(
  self : Print,
  s : Scope,
  host : Host,
  column : String,
  maybe : Bool,
) -> Place raise @run.Stop {
  if column == "id" {
    return { host, column, ty: Id(host.entity), owners: [], maybe, }
  }
  if looked_up_from(self.program, host.entity, column) is Some(path) {
    let (host, maybe) = self.walk(s, host, path.hops, maybe)
    return self.at_home(s, host, path.column, maybe)
  }
  guard self.program.entity(host.entity) is Some(e) &&
    e.column(column) is Some(c) else {
    raise Broken("a read asks \{host.entity}.\{column}, and there is none")
  }
  { host, column, ty: c.ty, owners: c.owners, maybe, }
}

///|
/// Where a column of this name is found that is in no table of its own.
fn looked_up_from(
  program : @plan.Program,
  entity : String,
  column : String,
) -> @plan.Path? {
  let above = program.derived
    .iter()
    .find_first(d => d.entity == entity && d.column == column)
  match above {
    Some({ formula: Lookup(path), .. }) => Some(path)
    _ => None
  }
}

///|
/// Every step from a row to where the column at the end of a path is kept, and what it is called
/// there.
fn Print::steps(self : Print, path : @plan.Path) -> (Array[@plan.Hop], String) {
  let steps = []
  let mut entity = path.from
  let home = (column : String) => {
    match looked_up_from(self.program, entity, column) {
      Some(above) => {
        let (before, column) = self.steps(above)
        steps.append(before)
        column
      }
      None => column
    }
  }
  for hop in path.hops {
    steps.push({ ..hop, via: home(hop.via), })
    entity = hop.to
  }
  let column = home(path.column)
  (steps, column)
}

///|
/// The row an expression speaks of, and what is walked from there before its own way.
fn Scope::row(
  self : Scope,
  row : @plan.Row,
) -> (Host, Array[@plan.Hop]) raise @run.Stop {
  match row {
    Line => (self.line, [])
    Host if self.host is Some(host) => host
    Beside(n) if self.beside.rev_iter().find_first(b => b.0 == n) is Some(b) =>
      (b.1, [])
    _ => raise Broken("a read speaks of a row it does not have")
  }
}

///|
fn Print::cell(
  self : Print,
  s : Scope,
  row : @plan.Row,
  path : @plan.Path,
) -> Place raise @run.Stop {
  let (host, before) = s.row(row)
  self.place(s, host, { ..path, hops: [..before, ..path.hops], })
}

///|
/// A column as it stands, where a condition may ask it so.
fn Print::plain(self : Print, place : Place) -> String raise @run.Stop {
  if place.ty.personal() {
    raise Broken(
      "\{place.host.entity}.\{place.column} is personal, and it is not said what counts once it was erased",
    )
  }
  if place.ty.secret() && !self.may_compare_secret {
    raise Broken(
      "\{place.host.entity}.\{place.column} is secret, and nothing goes by it",
    )
  }
  place.sql()
}

///|
/// The operation with both parts brought to the same number of digits after the point.
fn Print::both(
  self : Print,
  s : Scope,
  a : @plan.Ast,
  b : @plan.Ast,
) -> (String, String) raise @run.Stop {
  let to = wider(@eval.scale(a), @eval.scale(b))
  (self.at_scale(s, a, to), self.at_scale(s, b, to))
}

///|
fn wider(a : Int32?, b : Int32?) -> Int32? {
  match (a, b) {
    (Some(x), Some(y)) => Some(if x < y { y } else { x })
    (None, y) => y
    (x, None) => x
  }
}

///|
/// A decimal is kept as the number without its point, so one with fewer digits is made longer.
fn Print::at_scale(
  self : Print,
  s : Scope,
  x : @plan.Ast,
  to : Int32?,
) -> String raise @run.Stop {
  let shown = match x {
    Apply(Add | Sub | Times, _) => self.exact(self.sum(s, x, to))
    _ => self.longer(self.show(s, x), @eval.scale(x), to, self.most(x, to))
  }
  closed(shown)
}

///|
/// The same before it is made sure that it is not too large. That is done once for all of a sum: once
/// it is no whole number any more, it stays none.
fn Print::sum(
  self : Print,
  s : Scope,
  x : @plan.Ast,
  to : Int32?,
) -> String raise @run.Stop {
  let has = @eval.scale(x)
  let most = self.most(x, has)
  let shown = match x {
    Apply(Add, [a, b]) =>
      "(\{self.sum(s, a, has)} + \{self.apart(self.sum(s, b, has), most)})"
    Apply(Sub, [a, b]) =>
      "(\{self.sum(s, a, has)} - \{self.apart(self.sum(s, b, has), most)})"
    Apply(Times, [a, n]) =>
      "(\{self.sum(s, a, has)} * \{self.apart(self.sum(s, n, None), most)})"
    _ => self.show(s, x)
  }
  match self.to_make_longer(has, to) {
    None => shown
    Some(by) => "(\{shown} * \{self.apart(by, self.most(x, to))})"
  }
}

///|
/// A part of an operation that may come to `most`. PostgreSQL works out what is the same for every
/// row before it has any, also where a condition never lets it come to that, and refuses the whole
/// statement if it is too large. It does not do so with what a `SELECT` has.
fn Print::apart(self : Print, shown : String, most : Double?) -> String {
  if self.dialect is Postgres && most is Some(n) && n >= 9.0e18 {
    "(SELECT \{shown})"
  } else {
    shown
  }
}

///|
/// How large this may be with so many digits after the point, where it may be known before there is
/// a row; none where it takes one.
fn Print::most(self : Print, x : @plan.Ast, to : Int32?) -> Double? {
  let size = (v : @plan.Value) => {
    match v {
      Int(n) => n.to_double().abs()
      _ => 0.0
    }
  }
  let has = @eval.scale(x)
  let either = (a : @plan.Ast, b : @plan.Ast) => {
    match (self.most(a, has), self.most(b, has)) {
      (Some(a), Some(b)) => Some(@cmp.maximum(a, b))
      (None, b) => b
      (a, None) => a
    }
  }
  let both = (a : @plan.Ast, b : @plan.Ast, f : (Double, Double) -> Double) => {
    guard self.most(a, @eval.scale(a)) is Some(a) &&
      self.most(b, @eval.scale(b)) is Some(b) else {
      return None
    }
    Some(f(a, b))
  }
  let most = match x {
    Lit(Int(n) | Span(n) | Decimal(n, _)) => Some(size(Int(n)))
    Lit(Forever) => Some(size(Int(FOREVER)))
    Lit(_) => Some(0.0)
    Now => Some(size(Int(self.now)))
    Arg(name, _) => Some(size(self.args.get(name).unwrap_or(Null)))
    Claim(name, _) =>
      Some(
        self.by.claims
        .iter()
        .find_first(c => c.0 == name)
        .map_or(0.0, c => size(c.2)),
      )
    Apply(If, [_, a, b]) | Apply(OrElse | OrErased | OrHidden, [a, b]) =>
      either(a, b)
    Apply(Opened, [a]) => self.most(a, has)
    Apply(Add | Sub, [a, b]) =>
      match (self.most(a, has), self.most(b, has)) {
        (Some(a), Some(b)) => Some(a + b)
        _ => None
      }
    Apply(Later | Since, [a, b]) => both(a, b, (a, b) => a + b)
    Apply(Times, [a, b]) => both(a, b, (a, b) => a * b)
    Apply(Over(_), [a, n, zero]) =>
      match (both(a, n, (a, _) => a), self.most(zero, has)) {
        (Some(a), Some(zero)) => Some(@cmp.maximum(a, zero))
        (Some(a), None) | (None, Some(a)) => Some(a)
        _ => None
      }
    _ => None
  }
  guard most is Some(most) else { return None }
  let mut out = most
  if (has, to) is (Some(has), Some(to)) {
    for _ in has..<to {
      out *= 10.0
    }
  }
  Some(out)
}

///|
/// A whole number, or an error where it is too large. SQLite goes over to a number with a point
/// there and does not say so; the one thing it does refuse is the opposite of the smallest number.
fn Print::exact(self : Print, shown : String) -> String {
  match self.dialect {
    Postgres => shown
    Sqlite =>
      self.once([shown], v => {
        "CASE WHEN typeof(\{v[0]}) = 'real' THEN abs(-9223372036854775807 - 1) ELSE \{v[0]} END"
      })
  }
}

///|
/// Whether an id is in a list, which is one parameter however long it is: PostgreSQL takes 65535 in
/// one statement, and SQLite half as many.
fn Print::in_list(self : Print, shown : String, list : String) -> String {
  match self.dialect {
    Sqlite => "\{shown} IN (SELECT value FROM json_each(\{list}))"
    // Not `= ANY` of an array, which goes through all of it for each row.
    Postgres => "\{shown} IN (SELECT jsonb_array_elements_text(\{list}::jsonb))"
  }
}

///|
/// The same of these ids of an entity. The name tells the list from others in the same statement.
fn Print::one_of(
  self : Print,
  host : Host,
  ids : Array[String],
  name : String,
) -> String raise @run.Stop {
  let list = self.bind(
    "ids \{name}",
    List(Id(host.entity)),
    Many(ids.map(id => Text(id))),
  )
  self.in_list(id_of(host.at), list)
}

///|
/// Something that speaks of these more than once and has them worked out once: there may be another
/// table to go through in one of them, and one stands in the other.
fn Print::once(
  self : Print,
  shown : Array[String],
  f : (Array[String]) -> String,
) -> String {
  // A column, a parameter or a number is there already.
  if shown.iter().all(x => !x.contains(" ")) {
    return f(shown)
  }
  let at = self.name("v")
  let cols = shown.mapi((i, x) => "\{x} AS a\{i}")
  let out = f(shown.mapi((i, _) => "\{at}.a\{i}"))
  "(SELECT \{out} FROM (SELECT \{cols.join(", ")}) \{at})"
}

///|
fn Print::longer(
  self : Print,
  shown : String,
  has : Int32?,
  to : Int32?,
  most : Double?,
) -> String {
  match self.to_make_longer(has, to) {
    None => shown
    Some(by) => self.exact("(\{shown} * \{self.apart(by, most)})")
  }
}

///|
fn Print::to_make_longer(self : Print, has : Int32?, to : Int32?) -> String? {
  guard (has, to) is (Some(has), Some(to)) && has < to else { return None }
  let mut by = 1L
  for _ in has..<to {
    by *= 10L
  }
  Some(self.whole(by))
}

///|
/// An expression as it can stand in any other.
fn Print::show(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  closed(self.bare(s, x))
}

///|
fn Print::bare(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  match x {
    Lit(v) =>
      match v {
        NoValue => "NULL"
        Empty => raise Broken("a read asks for a list with nothing in it")
        Text(t) | Choice(t) => self.text(t)
        Int(n) | Span(n) | Decimal(n, _) => self.whole(n)
        Bool(b) => self.truth(b)
        Forever => self.whole(FOREVER)
        // Every one has a place of its own, for two may differ in no more than the value.
        Of(ty, v) => self.bind("written \{self.binds.length()}", ty, v)
      }
    Cell(row, path) => self.plain(self.cell(s, row, path))
    IdOf(row) => {
      let (host, before) = s.row(row)
      id_of(self.walk(s, host, before, s.loose).0.at)
    }
    Mine(path) => self.my(s, path)
    MineId =>
      match s.me {
        Nobody => self.bind("caller", Text(0, 0), Text(self.by.id))
        Layer(layer) => self.caller(layer)
        At(host) => id_of(host.at)
      }
    Claim(name, ty) => {
      let said = self.by.claims.iter().find_first(c => c.0 == name && c.1 == ty)
      self.bind("claim \{name}", ty, said.map_or(Null, c => c.2))
    }
    Now | EvenLate(_) => self.bind("now", Time, Int(self.now))
    IsLive(who, id) => self.is_live(s, who, id)
    Held(h) => self.show(s.held(h), h.body)
    Arg(name, ty) =>
      self.bind(
        "arg \{self.args_of}\{name}",
        ty,
        self.args.get(name).unwrap_or(Null),
      )
    IfGiven(_, _) =>
      raise Broken("a condition on an argument that nobody has settled")
    Setting(name, _) => raise not_yet("the setting \{name}")
    Received => raise not_yet("when it was received (received)")
    Newborn(_) =>
      raise not_yet("whether a row was made in this dispatch (newborn)")
    Answer(name, _) => raise not_yet("the column \{name} of an answer (answer)")
    HowMany(_) => raise not_yet("how many rows there are in a set")
    Beside(b) => self.beside(s, b)
    Apply(op, parts) => self.apply(s, op, parts)
  }
}

///|
/// The rows a named condition speaks of.
fn Scope::held(self : Scope, h : @plan.HeldPlan) -> Scope raise @run.Stop {
  let (host, before) = self.row(h.on)
  { ..self, host: Some((host, [..before, ..h.at])), }
}

///|
fn Print::apply(
  self : Print,
  s : Scope,
  op : @plan.Op,
  parts : Array[@plan.Ast],
) -> String raise @run.Stop {
  let x : @plan.Ast = Apply(op, parts)
  match (op, parts) {
    (And, _) => self.all(self.each(s, parts_under(op, parts)))
    (Or, _) => self.any(self.each(s, parts_under(op, parts)))
    (Not, [a]) => negated(self.show(s, a))
    (Equal, [a, b]) => {
      let (a, b) = self.both(s, a, b)
      "\{a} = \{b}"
    }
    (Less, [a, b]) => {
      let (a, b) = self.both(s, a, b)
      "\{a} < \{b}"
    }
    (AtMost, [a, b]) => {
      let (a, b) = self.both(s, a, b)
      "\{a} <= \{b}"
    }
    (In, [a, Arg(_, ty) as list]) if ty.bare() is List(_) =>
      self.in_list(self.show(s, a), self.show(s, list))
    (In, [_]) => self.truth(false)
    (In, [a, .. all]) if all.iter().all(x => @eval.scale(x) == @eval.scale(a)) =>
      "\{self.show(s, a)} IN (\{self.each(s, all.to_owned()).join(", ")})"
    // Each has to be brought to as many digits as the first, and may be too large for that.
    (In, [a, .. all]) => self.apply(s, Or, all.map(x => Apply(Equal, [a, x])))
    (Contains, [a, b]) => {
      let (a, b) = (self.show(s, a), self.show(s, b))
      match self.dialect {
        Sqlite => "instr(lower(\{a}), lower(\{b})) > 0"
        // Only the letters A to Z are made small, whatever the language of the database.
        Postgres =>
          "strpos(lower(\{a} COLLATE \"C\"), lower(\{b} COLLATE \"C\")) > 0"
      }
    }
    (IsNone, [a]) => self.none(s, a)
    // Both are asked, so what is null under them never comes out of it.
    (Known(true), [a, b]) => self.any([self.none(s, a), self.show(s, b)])
    (Known(false), [a, b]) =>
      self.all([negated(self.none(s, a)), self.show(s, b)])
    (UnlessErased(true), [a, b]) =>
      self.any([self.erased(s, a), self.show(s, b)])
    (UnlessErased(false), [a, b]) =>
      self.all([negated(self.erased(s, a)), self.show(s, b)])
    (There, [a]) => self.show(s, a)
    (Opened, [a]) => self.opened(s, a)
    (OrElse, [a, b]) => {
      let (a, b) = self.both(s, a, b)
      "COALESCE(\{a}, \{b})"
    }
    (OrErased, [a, b]) => {
      let to = wider(@eval.scale(a), @eval.scale(b))
      let value = self.longer(self.opened(s, a), @eval.scale(a), to, None)
      "CASE WHEN \{self.erased(s, a)} THEN \{self.at_scale(s, b, to)} ELSE \{value} END"
    }
    (If, [c, a, b]) => {
      let c = self.show(s, c)
      let (a, b) = self.both(s, a, b)
      "CASE WHEN \{c} THEN \{a} ELSE \{b} END"
    }
    (OrHidden, [Cell(Line, path) as a, b]) => {
      let (a, b) = self.both(s, a, b)
      "CASE WHEN \{self.seen(s, path)} THEN \{a} ELSE \{b} END"
    }
    (Add | Sub | Times, [_, _]) => self.at_scale(s, x, @eval.scale(x))
    (Over(round), [a, n, zero]) => {
      let has = @eval.scale(a)
      let to = wider(has, @eval.scale(zero))
      let zero = self.at_scale(s, zero, to)
      let most = self.most(Apply(op, [a, n, Lit(NoValue)]), to)
      let n = self.apart(self.show(s, n), most)
      self.once([self.show(s, a), n], v => {
        // It is rounded to the digits of what is divided, not to those of the other value.
        let out = self.exact("(\{over(v[0], v[1], round)})")
        "CASE WHEN \{v[1]} = 0 THEN \{zero} ELSE \{self.longer(out, has, to, most)} END"
      })
    }
    // A moment later than the last one is the last one.
    (Later, [a, b]) => {
      let last = self.whole(FOREVER)
      let b = self.apart(self.show(s, b), self.most(x, None))
      self.once([self.show(s, a), b], v => {
        let (a, b) = (v[0], v[1])
        "CASE WHEN \{a} = \{last} OR (\{b} > 0 AND \{a} > \{last} - \{b}) THEN \{last} ELSE \{self.exact("(\{a} + \{b})")} END"
      })
    }
    (Since, [a, b]) => {
      let last = self.whole(FOREVER)
      let b = self.apart(self.show(s, b), self.most(x, None))
      self.once([self.show(s, a), b], v => {
        let (a, b) = (v[0], v[1])
        "CASE WHEN \{b} < 0 AND \{a} > \{last} + \{b} THEN \{last} ELSE \{self.exact("(\{a} - \{b})")} END"
      })
    }
    (DateOf | WeekdayOf | MinuteOfDay | MomentOf | DaysAfter, _) =>
      raise not_yet(
        "the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days)",
      )
    (Digest(_), _) => raise not_yet("a digest (digest)")
    (OrKeep, _) => raise not_yet("what a payload leaves as it is (or_keep)")
    _ => raise Broken("an operation with the wrong parts")
  }
}

///|
fn Print::each(
  self : Print,
  s : Scope,
  parts : Array[@plan.Ast],
) -> Array[String] raise @run.Stop {
  let out = []
  for x in parts {
    out.push(self.show(s, x))
  }
  out
}

///|
/// Both databases cut a division off towards zero and give the rest the sign of what is divided, so
/// one text does for both. Not `round()`, which does not go to the even one from the middle.
fn over(a : String, n : String, round : @plan.Round) -> String {
  let same = "(\{a} < 0) = (\{n} < 0)"
  let fix = match round {
    Down => " - CASE WHEN \{a} % \{n} <> 0 AND NOT (\{same}) THEN 1 ELSE 0 END"
    Up => " + CASE WHEN \{a} % \{n} <> 0 AND \{same} THEN 1 ELSE 0 END"
    HalfEven => {
      // Both below zero: the smallest number has no opposite.
      let rest = "-ABS(\{a} % \{n})"
      let to_next = "CASE WHEN \{n} < 0 THEN \{n} ELSE -\{n} END + ABS(\{a} % \{n})"
      " + CASE WHEN \{rest} < \{to_next} OR (\{rest} = \{to_next} AND (\{a} / \{n}) % 2 <> 0) THEN CASE WHEN \{same} THEN 1 ELSE -1 END ELSE 0 END"
    }
  }
  "\{a} / \{n}\{fix}"
}

///|
/// What another table has. The rows there go by the policies first, and these by who is calling.
fn Print::beside(
  self : Print,
  s : Scope,
  b : @plan.BesidePlan,
) -> String raise @run.Stop {
  let (inner, conds) = self.those(s, b)
  let found = inner.found(self.from(b.entity), b.number, conds)
  match b.asked {
    There => "EXISTS (SELECT 1 \{found})"
    HowMany => "(SELECT COUNT(*) \{found})"
  }
}

///|
/// The rows of another table that are asked for, in a `FROM` of their own.
fn Print::those(
  self : Print,
  s : Scope,
  b : @plan.BesidePlan,
) -> (Scope, Array[String]) raise @run.Stop {
  let host = { at: self.name("x"), entity: b.entity, }
  let inner = {
    ..s,
    joins: [],
    loose: false,
    beside: [..s.beside, (b.number, host)],
  }
  let conds = [self.show(inner, b.where_)]
  if b.under is Some(under) {
    conds.push(self.any_lets_through(inner.joins, under, host, loose=false))
  }
  (inner, conds)
}

///|
/// `FROM` and `WHERE` of the rows of the table beside with this number.
fn Scope::found(
  self : Scope,
  table : String,
  number : Int32,
  conds : Array[String],
) -> String {
  let at = match self.beside.rev_iter().find_first(b => b.0 == number) {
    Some(b) => b.1.at
    None => abort("a table beside that was not entered")
  }
  from_where(table, at, self.joins, conds)
}

///|
fn from_where(
  table : String,
  at : String,
  joins : Array[Join],
  conds : Array[String],
) -> String {
  let joins = joins.map(j => " \{j.text}").join("")
  let conds = conds.map(closed).join(" AND ")
  "FROM \{table} \{at}\{joins} WHERE \{conds}"
}

///|
/// The expression with the arguments that are left out taken out of it, where one can be; `None`
/// where nothing is left.
fn settle(x : @plan.Ast, args : @plan.Cells) -> @plan.Ast? {
  match x {
    IfGiven(name, y) =>
      if args.get(name).unwrap_or(Null) is Null {
        None
      } else {
        settle(y, args)
      }
    Apply(Not, [a]) => settle(a, args).map(a => Apply(Not, [a]))
    Apply(And | Or as op, parts) =>
      match parts_under(op, parts).filter_map(p => settle(p, args)) {
        [] => None
        [one] => Some(one)
        some => Some(Apply(op, some))
      }
    // Under anything else a condition stands where it is asked for its answer.
    Apply(op, parts) => Some(Apply(op, parts.map(p => settled(p, args))))
    Beside(b) => Some(Beside({ ..b, where_: settled(b.where_, args), }))
    IsLive(who, id) => Some(IsLive(who, settled(id, args)))
    _ => Some(x)
  }
}

///|
/// A condition of which nothing is left holds.
fn settled(x : @plan.Ast, args : @plan.Cells) -> @plan.Ast {
  settle(x, args).unwrap_or(Lit(Bool(true)))
}

///|
/// The parts that all have to hold.
fn conjuncts(x : @plan.Ast) -> Array[@plan.Ast] {
  parts_of(And, x).filter(x => !(x is Lit(Bool(true))))
}
