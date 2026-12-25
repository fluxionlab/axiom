// Who is calling, as part of a statement: `_me` has one row always, which tells whether he is who he
// says and whether each kind of caller that is asked about applies.

///|
/// Whether one kind of caller applies: the column `name` of `_me` is 0, or one more than the place
/// in `codes` of why not.
priv struct Why {
  name : String
  who : @plan.WhoPlan
  layer : Int32
  codes : Array[@plan.RefusalPlan]
}

///|
let sign_in_required : @plan.RefusalPlan = {
  code: "sign_in_required",
  status: 401,
}

///|
let sign_in_expired : @plan.RefusalPlan = {
  code: "sign_in_expired",
  status: 401,
}

///|
let not_allowed : @plan.RefusalPlan = { code: "not_allowed", status: 403, }

///|
/// What can be told of him without the database.
fn greet(by : @plan.ByPlan, now : Int64, at : String) -> Unit raise @run.Stop {
  if by.until is Some(until) && now >= until {
    raise Refused(sign_in_expired, at~, about=None)
  }
  if by.layers.iter().any(l => !l.hung) {
    raise Refused(not_allowed, at~, about=None)
  }
}

///|
/// The answer where nothing here is for his kind of caller.
fn nobody_for(by : @plan.ByPlan) -> @plan.RefusalPlan {
  if by.kind is Anyone && by.layers.is_empty() {
    sign_in_required
  } else {
    not_allowed
  }
}

///|
/// Which of his layers is this kind of caller; none where he is not of that kind. `greet` has made
/// sure that below one who acts for somebody there is somebody.
fn layer_of(by : @plan.ByPlan, who : @plan.WhoPlan) -> Int32? {
  guard who.of is Some(e) else { return None }
  by.layers.search_by(l => l.name == who.name && l.of == e.name)
}

///|
/// Whether this kind of caller is the one who calls. Then where he is found, and which of `whys`
/// tells whether he applies: none where nothing is asked of him.
fn Print::enter(self : Print, who : @plan.WhoPlan) -> (Int32?, Caller)? {
  match who.kind {
    Anyone => Some((None, Nobody))
    Account =>
      layer_of(self.by, who).map(layer => {
        (Some(self.why(who, layer)), Layer(layer))
      })
    System | Outside =>
      if who.kind == self.by.kind && who.name == self.by.name {
        Some((None, Nobody))
      } else {
        None
      }
  }
}

///|
/// The place in `whys` of this kind of caller, each asked once in a statement.
fn Print::why(self : Print, who : @plan.WhoPlan, layer : Int32) -> Int32 {
  match self.whys.search_by(w => w.who == who) {
    Some(i) => i
    None => {
      let name = "_why\{self.whys.length() + 1}"
      self.whys.push({ name, who, layer, codes: codes(who), })
      self.whys.length() - 1
    }
  }
}

///|
/// The condition that he applies.
fn Print::applies(self : Print, why : Int32) -> String {
  "(SELECT \{self.whys[why].name} FROM _me) = 0"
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
/// The answers of `Print::what_holds`, in the same order.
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
fn Print::what_holds(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  layer : Int32,
) -> Array[String] raise @run.Stop {
  let out = ["\{id_of("m\{layer}")} IS NOT NULL"]
  if who.layer is Some(l) {
    out.push(
      "m\{layer}.\{@names.column(l.through.column)} = \{id_of("m\{layer - 1}")}",
    )
    out.append(self.what_holds(s, l.as_, layer - 1))
  }
  let me : Caller = At({ at: "m\{layer}", entity: self.by.layers[layer].of, })
  for t in asked(who) {
    out.push(self.show({ ..s, me, }, t.cond))
  }
  out
}

///|
/// Whether every layer he comes with is what it says. A policy that is for anybody does not ask
/// whether he counts, and still nobody comes as somebody he is not.
fn admission(by : @plan.ByPlan) -> Array[(String, @plan.RefusalPlan)] {
  let out = []
  for i, l in by.layers {
    out.push(("\{id_of("m\{i}")} IS NOT NULL", l.gone))
    if l.through is Some((via, name)) {
      let fits = i > 0 && by.layers[i - 1].name == name
      out.push(
        (
          if fits {
            "m\{i}.\{@names.column(via)} = \{id_of("m\{i - 1}")}"
          } else {
            "1 = 0"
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
fn Print::first_failing(self : Print, conds : Array[String]) -> String {
  if conds.is_empty() {
    return "0"
  }
  let arms = conds.mapi((i, c) => "WHEN \{self.fails(c)} THEN \{i + 1}")
  "CASE \{arms.join(" ")} ELSE 0 END"
}

///|
/// The `_me` of the statement, once everything else of it is there: only then is it known what is
/// asked of him. It starts from a row of its own, so there is one also where his is not.
fn Print::me(self : Print) -> String raise @run.Stop {
  let s = Scope::new(Nobody, nothing, loose=true)
  let first = self.first_failing(admission(self.by).map(a => a.0))
  let version = self.bind("version", Text(0, 0), Text(self.program.fingerprint))
  let cols = [
    "(SELECT e.\"current\" FROM \{@names.kernel_table(Engine)} e WHERE e.\"fingerprint\" = \{version}) AS _current",
    "\{first} AS _admit",
  ]
  // While these are printed nothing is added to either list: in here his rows are at hand.
  for w in self.whys {
    cols.push(
      "\{self.first_failing(self.what_holds(s, w.who, w.layer))} AS \{w.name}",
    )
  }
  for m in self.mine {
    let host = { at: "m\{m.0}", entity: self.by.layers[m.0].of, }
    let asked = match m.1 {
      Value(path) => self.place(s, host, path).sql()
      Erased(path) => self.gone_from(s, self.place(s, host, path))
      NoRow(path) => self.no_row(self.place(s, host, path))
    }
    cols.push("\{asked} AS \{m.2}")
  }
  let from = ["(SELECT 1 AS one) one"]
  for i, l in self.by.layers {
    from.push(
      "LEFT JOIN \{self.from(l.of)} m\{i} ON \{id_of("m\{i}")} = \{self.caller(i)}",
    )
  }
  for j in s.joins {
    from.push(j.text)
  }
  "_me AS (\n  SELECT \{cols.join(",\n         ")}\n    FROM \{from.join("\n    ")}\n)"
}

///|
/// The id of the layer. It is bound as it is: where he is not that row, he is not admitted.
fn Print::caller(self : Print, layer : Int32) -> String raise @run.Stop {
  let l = self.by.layers[layer]
  self.bind("caller \{layer}", Id(l.of), Text(l.id))
}

///|
/// A column of the caller, where a condition may ask it so.
fn Print::my(
  self : Print,
  s : Scope,
  path : @plan.Path,
) -> String raise @run.Stop {
  if path.ty.personal() || path.ty.secret() {
    raise Broken(
      "\{path.text()} of the caller is personal or secret, and it is asked as if it were not",
    )
  }
  match s.me {
    Nobody => raise Broken("a read asks a caller nobody is")
    At(host) => self.place({ ..s, loose: true, }, host, path).sql()
    Layer(layer) => self.fetched(layer, Value(path))
  }
}

///|
/// What is asked of the caller outside of `_me` is fetched once, by itself: to the database it is a
/// constant then, and an index over whose rows they are serves, their order included.
fn Print::fetched(self : Print, layer : Int32, what : OfMine) -> String {
  let name = match
    self.mine.iter().find_first(m => m.0 == layer && m.1 == what) {
    Some(m) => m.2
    None => {
      let name = self.name("_my")
      self.mine.push((layer, what, name))
      name
    }
  }
  "(SELECT \{name} FROM _me)"
}

///|
/// Whether somebody else counts: the same as is asked of him when he calls.
fn Print::is_live(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  id : @plan.Ast,
) -> String raise @run.Stop {
  let (host, inner, conds) = self.somebody(s, who, id)
  "EXISTS (SELECT 1 \{from_where(self.from(host.entity), host.at, inner.joins, conds)})"
}

///|
/// The row of somebody else, and what has to hold of him, in a `FROM` of its own.
fn Print::somebody(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  id : @plan.Ast,
) -> (Host, Scope, Array[String]) raise @run.Stop {
  guard who.of is Some(of) else {
    raise Broken("it is asked whether somebody counts who has no row")
  }
  let host = { at: self.name("x"), entity: of.name, }
  let inner = Scope::new(At(host), nothing)
  let conds = [
    "\{id_of(host.at)} = \{self.show(s, id)}",
    ..self.counts(inner, who, host),
  ]
  (host, inner, conds)
}

///|
/// What is asked of the caller of this kind who has this row, and of the layers below. Nothing is
/// let through here: that is for the one who calls.
fn Print::counts(
  self : Print,
  s : Scope,
  who : @plan.WhoPlan,
  host : Host,
) -> Array[String] raise @run.Stop {
  let out = []
  for t in who.terms() {
    out.push(self.show({ ..s, me: At(host), }, t.cond))
  }
  if who.layer is Some(l) && l.as_.of is Some(below) {
    let hop : @plan.Hop = {
      via: l.through.column,
      to: below.name,
      maybe: false,
      now: false,
    }
    let (next, _) = self.walk(s, host, [hop], false)
    out.append(self.counts(s, l.as_, next))
  }
  out
}

///|
/// The number the database gives where something is refused, and 0 where it is not.
fn place_of(row : @driver.SqlRow, name : String) -> Int32 raise @run.Stop {
  guard row.get(name) is Some(v) && v.as_int() is Some(n) else {
    raise Broken("a read has come back without \{name}")
  }
  n.to_int()
}

///|
/// The columns that tell of him, once `_me` is there: whether the database is still for this version
/// of the application, whether he is who he says, and whether each of `whys` holds.
fn Print::of_him(self : Print) -> Array[String] {
  ["_me._current", "_me._admit", ..self.whys.map(w => "_me.\{w.name}")]
}

///|
/// Makes sure of the first two. An application of an old version goes by the policies of then.
fn admitted(
  row : @driver.SqlRow,
  by : @plan.ByPlan,
  at : String,
) -> Unit raise @run.Stop {
  guard row.get("_current") is Some(Int(1L)) else { raise Outdated }
  match place_of(row, "_admit") {
    0 => ()
    n => raise Refused(admission(by)[n - 1].1, at~, about=None)
  }
}

///|
/// Whether one of these kinds of caller applies, each by its place in `whys`, or where nothing is
/// asked none. If none does, he gets the answer of the first that is his kind; where none is,
/// whoever is not signed in is asked to do so.
fn judge(
  row : @driver.SqlRow,
  by : @plan.ByPlan,
  whys : Array[Why],
  kinds : Array[Int32?],
  at : String,
) -> Unit raise @run.Stop {
  admitted(row, by, at)
  let mut first : @plan.RefusalPlan? = None
  for kind in kinds {
    guard kind is Some(i) else { return }
    match place_of(row, whys[i].name) {
      0 => return
      n => if first is None { first = Some(whys[i].codes[n - 1]) }
    }
  }
  raise Refused(first.unwrap_or(nobody_for(by)), at~, about=None)
}
