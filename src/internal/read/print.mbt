// A query as one statement: who is calling and whether he counts, the rows that the policies let
// through, and what he may see of each. All of it is read at one moment.
//
//   WITH _me AS (…),         one row always: whether he is admitted, whether each policy is for him
//        _hit AS (…)         a branch for each policy, the rows it lets through in their order
//   SELECT … FROM _me LEFT JOIN _hit … LEFT JOIN the rows themselves
//
// The names that stand here for something of the kernel begin with `_`, as no name of an application
// does. Those of rows (`r`, `j1`, `x2`) only stand before a point.

///|
/// A parameter in the text of a statement until all of it is there. No other text has this character.
const MARK : Char = '\u{1}'

///|
/// The last moment there is, `Lit::Forever`. As `eval` has it.
const FOREVER : String = "9223372036854775807"

///|
/// A statement that can be run.
priv struct Statement {
  text : String
  binds : Array[@driver.SqlValue]
  /// Whether he is who he says: the column `_admit` is 0, or one more than the place in here of why not.
  admission : Array[@plan.RefusalPlan]
  whys : Array[Why]
  /// The policies that are for this kind of caller, each with its place in `whys`; none where it
  /// asks nothing of him.
  applied : Array[Int32?]
  /// The entities it reads.
  entities : Array[String]
}

///|
/// Whether one kind of caller applies: the column `name` is 0, or one more than the place in
/// `codes` of why not.
priv struct Why {
  name : String
  who : @plan.WhoPlan
  layer : Int32
  codes : Array[@plan.RefusalPlan]
}

///|
priv struct Print {
  dialect : @driver.Dialect
  program : @plan.Program
  by : @plan.ByPlan
  query : @plan.QueryPlan
  args : @plan.Cells
  now : Int64
  binds : Array[(String, @plan.TypePlan, @driver.SqlValue)]
  whys : Array[Why]
  /// Columns of the caller that are asked outside of `_me`: of which layer, which, and the name it
  /// has in `_me`.
  mine : Array[(Int32, @plan.Path, String)]
  entities : Array[String]
  mut names : Int32
}

///|
/// Where the caller is found.
priv enum Caller {
  /// Nobody the condition could ask about.
  Nobody
  /// Outside of `_me`: this layer.
  Layer(Int32)
  /// Where the row itself is at hand, by this name.
  At(String)
}

///|
/// What the rows an expression speaks of are called, in one `FROM`.
priv struct Scope {
  /// The way walked, the name of the row there, and the join.
  joins : Array[(String, String, String)]
  /// The row on the left may be missing, so every join is a `LEFT JOIN`.
  loose : Bool
  me : Caller
  line : String
  /// The row a named condition is said of.
  host : (String, Array[@plan.Hop])?
  beside : Array[(Int32, String)]
}

///|
fn Scope::new(
  me : Caller,
  line~ : String = "r",
  loose~ : Bool = false,
) -> Scope {
  { joins: [], loose, me, line, host: None, beside: [], }
}

///|
fn Print::new(
  dialect : @driver.Dialect,
  program : @plan.Program,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  now : Int64,
) -> Print {
  {
    dialect,
    program,
    by,
    query,
    args,
    now,
    binds: [],
    whys: [],
    mine: [],
    entities: [],
    names: 0,
  }
}

///|
fn not_yet(what : String) -> @run.Stop {
  Broken("\{what}: not written yet")
}

///|
fn Print::name(self : Print, start : String) -> String {
  self.names += 1
  "\{start}\{self.names}"
}

///|
/// The table of an entity, and that it is read.
fn Print::from(self : Print, entity : String) -> String {
  if !self.entities.contains(entity) {
    self.entities.push(entity)
  }
  table(entity)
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
      self.binds.push((name, ty, bound(ty, value)))
      self.binds.length() - 1
    }
  }
  "\{MARK}\{at}\{MARK}"
}

///|
/// The statement with its parameters in place: those that stand in it, in the order PostgreSQL wants
/// them numbered. It refuses one it is given and that does not stand there.
fn Print::finished(
  self : Print,
  text : String,
) -> (String, Array[@driver.SqlValue]) {
  let out = StringBuilder()
  let used : Array[Int32] = []
  let binds = []
  let mut at = 0
  for part in text.split(MARK.to_string()) {
    // Between two marks stands the number of a parameter.
    if at % 2 == 0 {
      out.write_view(part)
    } else {
      let i = @string.parse_int(part) catch { _ => abort("a torn parameter") }
      let (_, ty, value) = self.binds[i]
      let placeholder = match self.dialect {
        Sqlite => {
          binds.push(value)
          "?"
        }
        Postgres => {
          let number = match used.search(i) {
            Some(n) => n + 1
            None => {
              used.push(i)
              binds.push(value)
              used.length()
            }
          }
          "$\{number}"
        }
      }
      out.write_string(typed(self.dialect, ty, placeholder))
    }
    at += 1
  }
  (out.to_string(), binds)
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
/// The column at the end of a way from the row named `at`. Each way is joined once.
fn Print::column(
  self : Print,
  s : Scope,
  at : String,
  path : @plan.Path,
) -> String raise @run.Stop {
  if path.ty.personal() {
    raise not_yet("personal data in a query (\{path.text()})")
  }
  if path.ty.secret() {
    raise not_yet("a secret in a query (\{path.text()})")
  }
  "\{self.walk(s, at, path.hops)}.\{column(path.column)}"
}

///|
/// The name of the row the hops lead to.
fn Print::walk(
  self : Print,
  s : Scope,
  at : String,
  hops : Array[@plan.Hop],
) -> String {
  let mut at = at
  let mut maybe = s.loose
  for hop in hops {
    maybe = maybe || hop.maybe
    let way = "\{at}.\{hop.via}"
    at = match s.joins.iter().find_first(j => j.0 == way) {
      Some(j) => j.1
      None => {
        let next = self.name("j")
        let join = if maybe { "LEFT JOIN" } else { "JOIN" }
        s.joins.push(
          (
            way,
            next,
            "\{join} \{self.from(hop.to)} \{next} ON \{next}.\{column("id")} = \{at}.\{column(hop.via)}",
          ),
        )
        next
      }
    }
  }
  at
}

///|
/// The name of a row an expression speaks of, and what is walked from there before its own way.
fn Print::row(
  _self : Print,
  s : Scope,
  row : @plan.Row,
) -> (String, Array[@plan.Hop]) raise @run.Stop {
  match row {
    Line => (s.line, [])
    Host if s.host is Some(host) => host
    Beside(n) if s.beside.rev_iter().find_first(b => b.0 == n) is Some(b) =>
      (b.1, [])
    _ => raise Broken("a read speaks of a row it does not have")
  }
}

///|
/// The id of the layer. It is bound as it is: where he is not that row, he is not admitted.
fn Print::caller(self : Print, layer : Int32) -> String raise @run.Stop {
  let l = self.by.layers[layer]
  self.bind("caller \{layer}", Id(l.of), Text(l.id))
}

///|
/// A column of the caller. It is fetched once, by itself: to the database it is a constant then, and
/// an index over whose rows they are serves, their order included.
fn Print::my(
  self : Print,
  s : Scope,
  path : @plan.Path,
) -> String raise @run.Stop {
  match s.me {
    Nobody => raise Broken("a read asks a caller nobody is")
    At(name) => self.column({ ..s, loose: true, }, name, path)
    Layer(layer) => {
      let name = match
        self.mine.iter().find_first(m => m.0 == layer && m.1 == path) {
        Some(m) => m.2
        None => {
          let name = self.name("my")
          self.mine.push((layer, path, name))
          name
        }
      }
      "(SELECT \{name} FROM _me)"
    }
  }
}

///|
/// Whether this kind of caller is the one who calls. Then his layer, and the condition under which
/// he applies, which is empty where nothing is asked of him.
fn Print::enter(self : Print, who : @plan.WhoPlan) -> (String, Caller)? {
  match who.kind {
    Anyone => Some(("", Nobody))
    Account => {
      guard self.by.layers.search_by(l => {
          l.name == who.name && who.of is Some(e) && l.of == e.name
        })
        is Some(layer) else {
        None
      }
      // Below a layer that acts for somebody there is somebody; if not, it is not that layer.
      if who.layers().length() > layer + 1 {
        return None
      }
      Some(("(SELECT \{self.why(who, layer)} FROM _me) = 0", Layer(layer)))
    }
    System | Outside =>
      if who.kind == self.by.kind && who.name == self.by.name {
        Some(("", Nobody))
      } else {
        None
      }
  }
}

///|
fn Print::why(self : Print, who : @plan.WhoPlan, layer : Int32) -> String {
  if self.whys.iter().find_first(w => w.who == who) is Some(w) {
    return w.name
  }
  let name = "_why\{self.whys.length() + 1}"
  self.whys.push({ name, who, layer, codes: codes(who), })
  name
}

///|
let sign_in_required : @plan.RefusalPlan = {
  code: "sign_in_required",
  status: 401,
}

///|
/// The answer where his row is not there or points at somebody else.
fn gone(who : @plan.WhoPlan) -> @plan.RefusalPlan {
  match who.live {
    [first, ..] => first.or_refuse
    [] => sign_in_required
  }
}

///|
/// What is asked of this layer, those let through all the same left aside.
fn asked(who : @plan.WhoPlan) -> Array[@plan.TermPlan] {
  let waived = who.waiver.map_or([], w => w.codes)
  [
    ..who.live.filter(t => !waived.contains(t.or_refuse.code)),
    ..who.only.map(o => o.term),
  ]
}

///|
/// The answers of `Print::fails`, in the same order.
fn codes(who : @plan.WhoPlan) -> Array[@plan.RefusalPlan] {
  let out = [gone(who)]
  if who.layer is Some(l) {
    out.push(gone(who))
    out.append(codes(l.as_))
  }
  out.append(asked(who).map(t => t.or_refuse))
  out
}

///|
/// What has to hold of him: his row is there, it points at the layer below, that one counts, and
/// then what is asked of this one. Only inside of `_me`.
fn Print::fails(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  layer : Int32,
) -> Array[String] raise @run.Stop {
  let out = ["m\{layer}.\{column("id")} IS NOT NULL"]
  if who.layer is Some(l) {
    out.push(
      "m\{layer}.\{column(l.through.column)} = m\{layer - 1}.\{column("id")}",
    )
    out.append(self.fails(s, l.as_, layer - 1))
  }
  for t in asked(who) {
    out.push(self.show({ ..s, me: At("m\{layer}"), }, t.cond))
  }
  out
}

///|
/// Whether every layer he comes with is what it says. A policy that is for anybody does not ask
/// whether he counts, and still nobody comes as somebody he is not.
fn admission(by : @plan.ByPlan) -> Array[(String, @plan.RefusalPlan)] {
  let out = []
  for i, l in by.layers {
    out.push(("m\{i}.\{column("id")} IS NOT NULL", l.gone))
    if l.through is Some((via, name)) {
      let fits = i > 0 && by.layers[i - 1].name == name
      out.push(
        (
          if fits {
            "m\{i}.\{column(via)} = m\{i - 1}.\{column("id")}"
          } else {
            "FALSE"
          },
          l.gone,
        ),
      )
    }
  }
  out
}

///|
/// The place of the first that does not hold, from 1, or 0. What is null does not hold either.
fn first_failing(conds : Array[String]) -> String {
  if conds.is_empty() {
    return "0"
  }
  let arms = conds.mapi((i, c) => "WHEN (\{c}) IS NOT TRUE THEN \{i + 1}")
  "CASE \{arms.join(" ")} ELSE 0 END"
}

///|
/// The `_me` of the statement, once everything else of it is there: only then is it known what is
/// asked of him. It starts from a row of its own, so there is one also where his is not.
fn Print::me(self : Print) -> String raise @run.Stop {
  let s = Scope::new(Nobody, loose=true)
  let cols = ["\{first_failing(admission(self.by).map(a => a.0))} AS _admit"]
  // What is asked in here may be about still another kind of caller, but never of this one.
  for w in self.whys {
    cols.push("\{first_failing(self.fails(s, w.who, w.layer))} AS \{w.name}")
  }
  for m in self.mine {
    cols.push("\{self.column(s, "m\{m.0}", m.1)} AS \{m.2}")
  }
  let from = ["(SELECT 1 AS one) one"]
  for i, l in self.by.layers {
    from.push(
      "LEFT JOIN \{self.from(l.of)} m\{i} ON m\{i}.\{column("id")} = \{self.caller(i)}",
    )
  }
  for j in s.joins {
    from.push(j.2)
  }
  "_me AS (\n  SELECT \{cols.join(",\n         ")}\n    FROM \{from.join("\n    ")}\n)"
}

///|
fn Print::show(
  self : Print,
  s : Scope,
  x : @plan.Ast,
) -> String raise @run.Stop {
  match x {
    Lit(v) =>
      match v {
        NoValue => "NULL"
        Text(t) | Choice(t) => self.text(t)
        // In brackets, as two signs in a row begin a comment.
        Int(n) | Span(n) => if n < 0L { "(\{n})" } else { n.to_string() }
        Bool(b) => if b { "TRUE" } else { "FALSE" }
        Forever => FOREVER
        Decimal(_, _) => raise not_yet("a number with a point in a query")
      }
    Cell(row, path) => {
      let (at, before) = self.row(s, row)
      self.column(s, self.walk(s, at, before), path)
    }
    IdOf(row) => {
      let (at, before) = self.row(s, row)
      "\{self.walk(s, at, before)}.\{column("id")}"
    }
    Mine(path) => self.my(s, path)
    MineId =>
      match s.me {
        Nobody => self.bind("caller", Text(0, 0), Text(self.by.id))
        Layer(layer) => self.caller(layer)
        At(name) => "\{name}.\{column("id")}"
      }
    Claim(name, ty) => {
      let said = self.by.claims.iter().find_first(c => c.0 == name && c.1 == ty)
      self.bind("claim \{name}", ty, said.map_or(Null, c => c.2))
    }
    Now => self.bind("now", Time, Int(self.now))
    IsLive(who, id) => self.is_live(s, who, id)
    Held(h) => {
      let (at, before) = self.row(s, h.on)
      self.show({ ..s, host: Some((at, [..before, ..h.at])), }, h.body)
    }
    Arg(name, ty) =>
      self.bind("arg \{name}", ty, self.args.get(name).unwrap_or(Null))
    IfGiven(_, _) =>
      raise Broken("a condition on an argument that nobody has settled")
    Beside(b) => self.beside(s, b)
    Apply(op, parts) => self.apply(s, op, parts)
  }
}

///|
fn Print::apply(
  self : Print,
  s : Scope,
  op : @plan.Op,
  parts : Array[@plan.Ast],
) -> String raise @run.Stop {
  let said = []
  for x in parts {
    // What is asked of a column he may not see is looked at apart.
    said.push(self.show(s, x))
  }
  match (op, said) {
    (And, _) => "(\{said.join(" AND ")})"
    (Or, _) => "(\{said.join(" OR ")})"
    (Not, [a]) => "NOT (\{a})"
    (Equal, [a, b]) => "\{a} = \{b}"
    (Less, [a, b]) => "\{a} < \{b}"
    (AtMost, [a, b]) => "\{a} <= \{b}"
    (In, [a, list]) if parts[1] is Arg(_, ty) && ty.bare() is List(_) =>
      match self.dialect {
        Sqlite => "\{a} IN (SELECT value FROM json_each(\{list}))"
        Postgres =>
          "\{a} = ANY (ARRAY(SELECT jsonb_array_elements_text(\{list}::jsonb)))"
      }
    (In, [_]) => "FALSE"
    (In, [a, .. all]) => "\{a} IN (\{all.join(", ")})"
    (Contains, [a, b]) =>
      match self.dialect {
        Sqlite => "instr(lower(\{a}), lower(\{b})) > 0"
        // Only the letters A to Z are made small, whatever the language of the database.
        Postgres =>
          "strpos(lower(\{a} COLLATE \"C\"), lower(\{b} COLLATE \"C\")) > 0"
      }
    (IsNone, [a]) => "\{a} IS NULL"
    // Both are asked, so what is null under them never comes out of it.
    (Known(true), [a, b]) => "(\{a} IS NULL OR \{b})"
    (Known(false), [a, b]) => "(\{a} IS NOT NULL AND \{b})"
    (There, [a]) => a
    (OrElse, [a, b]) => "COALESCE(\{a}, \{b})"
    (If, [c, a, b]) => "CASE WHEN \{c} THEN \{a} ELSE \{b} END"
    (OrHidden, [a, b]) =>
      match parts[0] {
        Cell(Line, path) =>
          "CASE WHEN \{self.seen(s, path)} THEN \{a} ELSE \{b} END"
        _ => raise Broken("only a column of the row can be hidden")
      }
    (Add, [a, b]) => "(\{a} + \{b})"
    (Sub, [a, b]) => "(\{a} - \{b})"
    (Times, [a, n]) => "(\{a} * \{n})"
    (Over(round), [a, n, zero]) => over(a, n, zero, round)
    // A moment later than the last one is the last one.
    (Later, [a, b]) =>
      "CASE WHEN \{a} = \{FOREVER} OR (\{b} > 0 AND \{a} > \{FOREVER} - \{b}) THEN \{FOREVER} ELSE \{a} + \{b} END"
    (Since, [a, b]) =>
      "CASE WHEN \{b} < 0 AND \{a} > \{FOREVER} + \{b} THEN \{FOREVER} ELSE \{a} - \{b} END"
    (UnlessErased(_) | Opened | OrErased, _) =>
      raise not_yet("personal data in a query")
    (OrKeep | Digest(_), _) => raise Broken("an operation that no read has")
    _ => raise Broken("an operation with the wrong number of parts")
  }
}

///|
/// Both databases cut a division off towards zero and give the rest the sign of what is divided, so
/// one text does for both. Not `round()`, which does not go to the even one from the middle.
fn over(a : String, n : String, zero : String, round : @plan.Round) -> String {
  let same = "(\{a} < 0) = (\{n} < 0)"
  let fix = match round {
    Down => " - CASE WHEN \{a} % \{n} <> 0 AND NOT (\{same}) THEN 1 ELSE 0 END"
    Up => " + CASE WHEN \{a} % \{n} <> 0 AND \{same} THEN 1 ELSE 0 END"
    HalfEven => {
      let rest = "ABS(\{a} % \{n})"
      let to_next = "ABS(\{n}) - \{rest}"
      " + CASE WHEN \{rest} > \{to_next} OR (\{rest} = \{to_next} AND (\{a} / \{n}) % 2 <> 0) THEN CASE WHEN \{same} THEN 1 ELSE -1 END ELSE 0 END"
    }
  }
  "(CASE WHEN \{n} = 0 THEN \{zero} ELSE \{a} / \{n}\{fix} END)"
}

///|
/// Whether somebody else counts: the same as is asked of him when he calls.
fn Print::is_live(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  id : @plan.Ast,
) -> String raise @run.Stop {
  guard who.of is Some(of) else {
    raise Broken("is_live of somebody who has no row")
  }
  let at = self.name("x")
  let inner = Scope::new(At(at))
  let conds = [
    "\{at}.\{column("id")} = \{self.show(s, id)}",
    ..self.counts(inner, who, at),
  ]
  self.exists(of.name, at, inner, conds)
}

///|
/// What is asked of the caller of this kind whose row has the name `at`, and of the layers below.
/// Nothing is let through here: that is for the one who calls.
fn Print::counts(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  at : String,
) -> Array[String] raise @run.Stop {
  let out = []
  for t in who.terms() {
    out.push(self.show({ ..s, me: At(at), }, t.cond))
  }
  if who.layer is Some(l) {
    let hop : @plan.Hop = {
      via: l.through.column,
      to: l.as_.of.map_or("", e => e.name),
      maybe: false,
      now: false,
    }
    out.append(self.counts(s, l.as_, self.walk(s, at, [hop])))
  }
  out
}

///|
fn Print::exists(
  self : Print,
  entity : String,
  at : String,
  s : Scope,
  conds : Array[String],
) -> String {
  "EXISTS (SELECT 1 \{self.those(entity, at, s, conds)})"
}

///|
fn Print::those(
  self : Print,
  entity : String,
  at : String,
  s : Scope,
  conds : Array[String],
) -> String {
  let joins = s.joins.map(j => " \{j.2}").join("")
  "FROM \{self.from(entity)} \{at}\{joins} WHERE \{conds.join(" AND ")}"
}

///|
/// What another table has. The rows there go by the policies first, and these by who is calling.
fn Print::beside(
  self : Print,
  s : Scope,
  b : @plan.BesidePlan,
) -> String raise @run.Stop {
  let at = self.name("x")
  let inner = {
    ..s,
    joins: [],
    loose: false,
    beside: [..s.beside, (b.number, at)],
  }
  let conds = [self.show(inner, b.where_)]
  if b.under is Some(under) {
    conds.push(self.any_lets_through(inner.joins, under, at, loose=false))
  }
  match b.asked {
    There => self.exists(b.entity, at, inner, conds)
    HowMany => "(SELECT COUNT(*) \{self.those(b.entity, at, inner, conds)})"
  }
}

///|
/// One of these policies lets the row named `at` through. A policy speaks of that row and of the
/// caller, and of nothing around it.
fn Print::any_lets_through(
  self : Print,
  joins : Array[(String, String, String)],
  under : Array[@plan.PolicyPlan],
  at : String,
  loose~ : Bool,
) -> String raise @run.Stop {
  let any = []
  for p in under {
    if self.enter(p.who) is Some((applies, me)) {
      let own = self.show(
        { ..Scope::new(me, line=at, loose~), joins, },
        p.where_,
      )
      any.push(if applies == "" { own } else { "(\{applies} AND \{own})" })
    }
  }
  if any.is_empty() {
    "FALSE"
  } else {
    "(\{any.join(" OR ")})"
  }
}

///|
/// Whether one of the policies that show this column lets the row through.
fn Print::seen(
  self : Print,
  s : Scope,
  path : @plan.Path,
) -> String raise @run.Stop {
  let under = self.query.under.filter(p => {
    p.shows.iter().any(c => same_column(c.path, path))
  })
  self.any_lets_through(s.joins, under, s.line, loose=s.loose)
}

///|
/// The same column at the end of the same way.
fn same_column(a : @plan.Path, b : @plan.Path) -> Bool {
  a.column == b.column &&
  a.hops.length() == b.hops.length() &&
  a.hops.zip(b.hops).iter().all(h => h.0.via == h.1.via)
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
      match parts.filter_map(p => settle(p, args)) {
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
  match x {
    Lit(Bool(true)) => []
    Apply(And, parts) => parts.map(conjuncts).flatten()
    _ => [x]
  }
}
