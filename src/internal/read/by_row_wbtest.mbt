// The answers of a read worked out row by row in memory. It is written from the rules and knows
// nothing of the statements: whatever the two do not agree in is a mistake of one of them.

///|
priv struct World {
  program : @plan.Program
  /// By entity and id.
  rows : Map[String, Map[String, @plan.Cells]]
  /// Who is being erased.
  erasing : Array[@land.Owner]
  now : Int64
}

///|
/// A row, or none where a reference led nowhere.
priv struct Spot {
  entity : String
  id : String?
}

///|
/// A statement refused, or that would be an error.
priv suberror Told {
  Refused(String)
  Nonsense(String)
}

///|
/// What the words of an expression stand for.
priv struct Eye {
  world : World
  by : @plan.ByPlan
  me : Spot
  line : Spot
  host : Spot
  beside : Array[(Int32, Spot)]
  args : @plan.Cells
  /// Whether he sees this column of `line`.
  sees : (@plan.Path) -> Bool
}

///|
let nowhere : Spot = { entity: "", id: None, }

///|
fn World::row(self : World, spot : Spot) -> @plan.Cells? {
  guard spot.id is Some(id) else { return None }
  self.rows.get(spot.entity).bind(rows => rows.get(id))
}

///|
/// What stands in the column, with what was erased and who is being erased told as gone.
fn World::cell(
  self : World,
  spot : Spot,
  column : String,
) -> @plan.Value raise Told {
  guard self.row(spot) is Some(row) else { return Null }
  if column == "id" {
    return Text(spot.id.unwrap())
  }
  for d in self.program.derived {
    if d.entity == spot.entity &&
      d.column == column &&
      d.formula is Lookup(path) {
      return self.walk(spot, path)
    }
  }
  let entity = self.program.entity(spot.entity).unwrap()
  guard entity.column(column) is Some(c) else {
    raise Nonsense("\{spot.entity} has no \{column}")
  }
  // Where nothing was computed there is nothing of anybody.
  let nothing = c.ty is Opt(_) && row[column] is Null
  if c.ty.personal() && !nothing {
    for o in c.owners {
      if !o.shared &&
        self.walk(spot, o.path) is Text(id) &&
        self.erasing.contains({ kind: o.to, id, }) {
        return Gone
      }
    }
  }
  row[column]
}

///|
fn World::follow(
  self : World,
  from : Spot,
  hops : Array[@plan.Hop],
) -> Spot raise Told {
  let mut at = from
  for hop in hops {
    at = {
      entity: hop.to,
      id: if self.cell(at, hop.via) is Text(id) {
        Some(id)
      } else {
        None
      },
    }
  }
  at
}

///|
fn World::walk(
  self : World,
  from : Spot,
  path : @plan.Path,
) -> @plan.Value raise Told {
  self.cell(self.follow(from, path.hops), path.column)
}

///|
fn Eye::spot(self : Eye, row : @plan.Row) -> Spot raise Told {
  match row {
    Line => self.line
    Host => self.host
    Beside(n) =>
      match self.beside.rev_iter().find_first(b => b.0 == n) {
        Some(b) => b.1
        None => raise Nonsense("no such row beside")
      }
    _ => raise Nonsense("a row of a dispatch")
  }
}

///|
/// Arguments that are left out take their conditions with them.
fn without(x : @plan.Ast, args : @plan.Cells) -> @plan.Ast? {
  match x {
    IfGiven(name, x) =>
      if args.get(name) is (None | Some(Null)) {
        None
      } else {
        without(x, args)
      }
    Apply(Not, [a]) => without(a, args).map(a => Apply(Not, [a]))
    Apply(And, parts) => joined(And, parts, args)
    Apply(Or, parts) => joined(Or, parts, args)
    x => Some(x)
  }
}

///|
fn joined(
  op : @plan.Op,
  parts : Array[@plan.Ast],
  args : @plan.Cells,
) -> @plan.Ast? {
  let left = parts.filter_map(p => without(p, args))
  if left.is_empty() {
    None
  } else {
    Some(Apply(op, left))
  }
}

///|
/// A condition with what is left of it. Only `true` holds.
fn Eye::holds(self : Eye, x : @plan.Ast) -> Bool raise Told {
  match without(x, self.args) {
    None => true
    Some(x) => self.value(x) == Bool(true)
  }
}

///|
/// Numbers are worked out without a limit and have to fit in the end.
fn fits(n : @bigint.BigInt) -> @plan.Value raise Told {
  let most = @bigint.BigInt::from_int64(9223372036854775807L)
  guard n <= most && n >= -most - 1N else { raise Nonsense("too large") }
  Int(n.to_int64())
}

///|
fn Eye::number(self : Eye, x : @plan.Ast) -> @bigint.BigInt raise Told {
  guard self.value(x) is Int(n) else { raise Nonsense("no number") }
  @bigint.BigInt::from_int64(n)
}

///|
/// The digits after the point of what this comes to.
fn digits(x : @plan.Ast) -> Int32 {
  fn of(ty : @plan.TypePlan) {
    if ty.bare() is Decimal(_, n) {
      n
    } else {
      0
    }
  }

  let most = (xs : Array[@plan.Ast]) => {
    xs.iter().fold(init=0, (n, x) => @cmp.maximum(n, digits(x)))
  }
  match x {
    Cell(_, p) | Mine(p) => of(p.ty)
    Arg(_, ty) | Claim(_, ty) => of(ty)
    Lit(Decimal(_, n)) => n
    Apply(Times | There | Opened, [a, ..]) => digits(a)
    Apply(Add | Sub | OrElse | OrErased | OrHidden, parts) => most(parts)
    Apply(Over(_), [a, _, b]) | Apply(If, [_, a, b]) => most([a, b])
    _ => 0
  }
}

///|
/// The same value with this many digits after the point.
fn Eye::at(self : Eye, x : @plan.Ast, to : Int32) -> @plan.Value raise Told {
  match self.value(x) {
    Int(n) => {
      let mut n = @bigint.BigInt::from_int64(n)
      for _ in digits(x)..<to {
        n = n * 10N
      }
      fits(n)
    }
    v => v
  }
}

///|
/// Less than, the same as, or greater: texts by their code points.
fn in_order(a : @plan.Value, b : @plan.Value) -> Int32 raise Told {
  match (a, b) {
    (Int(a), Int(b)) => a.compare(b)
    (Bool(a), Bool(b)) => a.compare(b)
    (Text(a), Text(b)) => {
      let (a, b) = (a.iter().collect(), b.iter().collect())
      for i, c in a {
        guard b.get(i) is Some(d) else { return 1 }
        if c != d {
          return c.to_int().compare(d.to_int())
        }
      }
      if a.length() == b.length() {
        0
      } else {
        -1
      }
    }
    _ => raise Nonsense("two that cannot be put in order")
  }
}

///|
fn small_letters(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    out.write_char(
      if c is ('A'..<='Z') {
        (c.to_int() + 32).unsafe_to_char()
      } else {
        c
      },
    )
  }
  out.to_string()
}

///|
fn Eye::value(self : Eye, x : @plan.Ast) -> @plan.Value raise Told {
  match x {
    Lit(NoValue) => Null
    Lit(Empty) => Many([])
    Lit(Text(s) | Choice(s)) => Text(s)
    Lit(Int(n) | Span(n) | Decimal(n, _)) => Int(n)
    Lit(Bool(b)) => Bool(b)
    Lit(Forever) => Int(9223372036854775807L)
    Lit(Of(_, v)) => v
    Now | EvenLate(_) => Int(self.world.now)
    Setting(_, _) | Received | Answer(_, _) | Newborn(_) | HowMany(_) =>
      abort("no read asks that")
    Cell(row, path) => self.world.walk(self.spot(row), path)
    IdOf(row) => self.world.cell(self.spot(row), "id")
    Mine(path) => self.world.walk(self.me, path)
    MineId => Text(self.me.id.unwrap())
    Claim(name, ty) =>
      match self.by.claims.iter().find_first(c => c.0 == name && c.1 == ty) {
        Some(c) => c.2
        None => Null
      }
    Arg(name, _) => self.args[name]
    IsLive(who, id) => {
      guard self.value(id) is Text(id) else { return Bool(false) }
      Bool(self.counts(who, { entity: who.of.unwrap().name, id: Some(id), }))
    }
    Held(h) => {
      let host = self.world.follow(self.spot(h.on), h.at)
      { ..self, host, }.value(h.body)
    }
    IfGiven(_, _) => Bool(self.holds(x))
    Beside(b) => {
      let mut n = 0
      for id, _ in self.world.rows[b.entity] {
        let there = { entity: b.entity, id: Some(id), }
        let eye = { ..self, beside: [..self.beside, (b.number, there)], }
        let seen = match b.under {
          None => true
          Some(under) => {
            let eye = { ..self, line: there, }
            under.iter().any(p => eye.lets(p))
          }
        }
        if seen && eye.holds(b.where_) {
          n += 1
        }
      }
      match b.asked {
        There => Bool(n > 0)
        HowMany => Int(n.to_int64())
      }
    }
    Apply(op, parts) => self.apply(op, parts)
  }
}

///|
fn Eye::apply(
  self : Eye,
  op : @plan.Op,
  parts : Array[@plan.Ast],
) -> @plan.Value raise Told {
  let most = (xs : Array[@plan.Ast]) => {
    xs.iter().fold(init=0, (n, x) => @cmp.maximum(n, digits(x)))
  }
  match (op, parts) {
    (And, _) => {
      for x in parts {
        if !self.holds(x) {
          return Bool(false)
        }
      }
      Bool(true)
    }
    (Or, _) => {
      for x in parts {
        if self.holds(x) {
          return Bool(true)
        }
      }
      Bool(false)
    }
    (Not, [a]) => Bool(!self.holds(a))
    (IsNone, [a]) => Bool(self.value(a) is Null)
    (Known(none), [a, b]) =>
      Bool(if self.value(a) is Null { none } else { self.holds(b) })
    (UnlessErased(gone), [a, b]) =>
      Bool(if self.value(a) is Gone { gone } else { self.holds(b) })
    (There | Opened, [a]) => self.value(a)
    (Equal, [a, b]) => {
      let to = most(parts)
      let (a, b) = (self.at(a, to), self.at(b, to))
      Bool(!(a is Null) && a == b)
    }
    (Less, [a, b]) => {
      let to = most(parts)
      Bool(in_order(self.at(a, to), self.at(b, to)) < 0)
    }
    (AtMost, [a, b]) => {
      let to = most(parts)
      Bool(in_order(self.at(a, to), self.at(b, to)) <= 0)
    }
    (In, [a, Arg(name, ty)]) if ty.bare() is List(_) => {
      let a = self.value(a)
      Bool(self.args[name] is Many(all) && all.contains(a))
    }
    (In, [a, .. all]) => {
      for b in all {
        if self.holds(Apply(Equal, [a, b])) {
          return Bool(true)
        }
      }
      Bool(false)
    }
    (Contains, [a, b]) => {
      guard (self.value(a), self.value(b)) is (Text(a), Text(b)) else {
        raise Nonsense("no texts")
      }
      Bool(small_letters(a).contains(small_letters(b)))
    }
    (OrElse, [a, b]) => {
      let to = most(parts)
      match self.at(a, to) {
        Null => self.at(b, to)
        v => v
      }
    }
    (OrErased, [a, b]) => {
      let to = most(parts)
      match self.at(a, to) {
        Gone => self.at(b, to)
        v => v
      }
    }
    (OrHidden, [Cell(Line, path) as a, b]) => {
      let to = most(parts)
      if (self.sees)(path) {
        self.at(a, to)
      } else {
        self.at(b, to)
      }
    }
    (If, [c, a, b]) => {
      let to = most([a, b])
      self.at(if self.holds(c) { a } else { b }, to)
    }
    (Add, [a, b]) => {
      let to = most(parts)
      guard (self.at(a, to), self.at(b, to)) is (Int(a), Int(b)) else {
        raise Nonsense("no numbers")
      }
      fits(@bigint.BigInt::from_int64(a) + @bigint.BigInt::from_int64(b))
    }
    (Sub, [a, b]) => {
      let to = most(parts)
      guard (self.at(a, to), self.at(b, to)) is (Int(a), Int(b)) else {
        raise Nonsense("no numbers")
      }
      fits(@bigint.BigInt::from_int64(a) - @bigint.BigInt::from_int64(b))
    }
    (Times, [a, n]) => fits(self.number(a) * self.number(n))
    (Later, [a, b]) => {
      let (a, b) = (self.number(a), self.number(b))
      let last = @bigint.BigInt::from_int64(9223372036854775807L)
      if a == last || a + b > last {
        Int(9223372036854775807L)
      } else {
        fits(a + b)
      }
    }
    (Since, [a, b]) => {
      let out = self.number(a) - self.number(b)
      let last = @bigint.BigInt::from_int64(9223372036854775807L)
      if out > last {
        Int(9223372036854775807L)
      } else {
        fits(out)
      }
    }
    (Over(round), [a, n, zero]) => {
      let to = most([a, zero])
      let n = self.number(n)
      if n == 0N {
        return self.at(zero, to)
      }
      // The exact result lies from `low` up to, and not including, the next.
      let mut a = self.number(a)
      let mut n = n
      if n < 0N {
        a = -a
        n = -n
      }
      let left = (a % n + n) % n
      let low = (a - left) / n
      let up = match round {
        Down => false
        Up => left > 0N
        HalfEven => left * 2N > n || (left * 2N == n && !(low % 2N == 0N))
      }
      let mut out = if up { low + 1N } else { low }
      for _ in digits(parts[0])..<to {
        out = out * 10N
      }
      fits(out)
    }
    _ => raise Nonsense("an operation no read has")
  }
}

///|
/// Whether somebody else counts, on this layer and every one below. What a layer below is declared to let
/// through is no matter; what is let through where it is asked, on the first, says nothing of him.
fn Eye::counts(
  self : Eye,
  who : @plan.WhoPlan,
  me : Spot,
  below~ : Bool = false,
) -> Bool raise Told {
  guard self.world.row(me) is Some(_) else { return false }
  for t in who.live {
    let waived = below &&
      who.waiver is Some(w) &&
      w.codes.contains(t.or_refuse.code)
    if !waived && !{ ..self, me, }.holds(t.cond) {
      return false
    }
  }
  for o in who.only {
    if !{ ..self, me, }.holds(o.term.cond) {
      return false
    }
  }
  match who.layer {
    None => true
    Some(l) => {
      guard self.world.cell(me, l.through.column) is Text(id) else {
        return false
      }
      self.counts(
        l.as_,
        { entity: l.as_.of.unwrap().name, id: Some(id), },
        below=true,
      )
    }
  }
}

///|
/// A kind of caller, asked of him: he is not of that kind, he does not apply and why, or he does.
priv enum Asking {
  NotHis
  No(String)
  /// As which row; the layers he then comes with, and whether each of them counts.
  Yes(Spot, Array[@land.Owner], Bool)
}

///|
fn Eye::asks(self : Eye, who : @plan.WhoPlan) -> Asking raise Told {
  match who.kind {
    Anyone => Yes(nowhere, [], false)
    System | Outside =>
      if who.kind == self.by.kind && who.name == self.by.name {
        Yes(nowhere, [], false)
      } else {
        NotHis
      }
    Account => {
      for i, l in self.by.layers {
        if l.name == who.name && l.of == who.of.unwrap().name {
          return self.layer(who, i)
        }
      }
      NotHis
    }
  }
}

///|
fn told_refusal(r : @plan.RefusalPlan) -> String {
  "\{r.code} \{r.status}"
}

///|
fn Eye::layer(self : Eye, who : @plan.WhoPlan, at : Int32) -> Asking raise Told {
  let l = self.by.layers[at]
  let me = { entity: l.of, id: Some(l.id), }
  let gone = match who.live {
    [] => "sign_in_required 401"
    [t, ..] => told_refusal(t.or_refuse)
  }
  guard self.world.row(me) is Some(_) else { return No(gone) }
  let mut below = []
  let mut alive = true
  if who.layer is Some(down) {
    guard at > 0 &&
      self.world.cell(me, down.through.column) ==
      Text(self.by.layers[at - 1].id) else {
      return No(gone)
    }
    match self.layer(down.as_, at - 1) {
      Yes(_, layers, counts) => {
        below = layers
        alive = counts
      }
      other => return other
    }
  }
  let eye = { ..self, me, }
  for t in who.live {
    if !eye.holds(t.cond) {
      let waived = who.waiver is Some(w) && w.codes.contains(t.or_refuse.code)
      if !waived {
        return No(told_refusal(t.or_refuse))
      }
      alive = false
    }
  }
  for o in who.only {
    if !eye.holds(o.term.cond) {
      return No(told_refusal(o.term.or_refuse))
    }
  }
  Yes(me, [..below, { kind: l.of, id: l.id, }], alive)
}

///|
/// Whether this policy lets `line` through.
fn Eye::lets(self : Eye, p : @plan.PolicyPlan) -> Bool raise Told {
  self.asks(p.who) is Yes(me, _, _) && { ..self, me, }.holds(p.where_)
}

///|
fn shows_it(p : @plan.PolicyPlan, path : @plan.Path) -> Bool {
  if path.column == "id" && path.hops.is_empty() {
    return !p.shows.is_empty()
  }
  p.shows.iter().any(s => s.path.text() == path.text())
}

///|
/// One row he sees: what it is ordered by, each show, and the looks at it.
priv struct Hit {
  id : String
  keys : Array[(@plan.Value, Bool)]
  shows : Array[Shown]
  looks : Array[String]
}

///|
/// Whether he is who he says, on every layer. Whether he counts is not asked here.
fn World::admits(self : World, by : @plan.ByPlan) -> Unit raise Told {
  if by.until is Some(until) && self.now >= until {
    raise Refused("sign_in_expired 401")
  }
  for i, l in by.layers {
    let me = { entity: l.of, id: Some(l.id), }
    guard l.hung else { raise Refused("not_allowed 403") }
    guard self.row(me) is Some(_) else { raise Refused(told_refusal(l.gone)) }
    if l.through is Some((via, name)) {
      guard i > 0 &&
        by.layers[i - 1].name == name &&
        self.cell(me, via) == Text(by.layers[i - 1].id) else {
        raise Refused(told_refusal(l.gone))
      }
    }
  }
}

///|
/// All that a query brings him, in order, as if there were no pages.
fn World::asks(
  self : World,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Array[Hit] raise Told {
  let eye : Eye = {
    world: self,
    by,
    me: nowhere,
    line: nowhere,
    host: nowhere,
    beside: [],
    args,
    sees: _ => false,
  }
  self.admits(by)
  let applying = []
  let mine = []
  let alive = []
  let mut why = None
  for p in query.under {
    match eye.asks(p.who) {
      NotHis => ()
      No(code) => if why is None { why = Some(code) }
      Yes(_, layers, counts) => {
        applying.push(p)
        mine.append(layers)
        if counts {
          alive.append(layers)
        }
      }
    }
  }
  if applying.is_empty() {
    raise Refused(
      why.unwrap_or(
        if by.kind is Anyone && by.layers.is_empty() {
          "sign_in_required 401"
        } else {
          "not_allowed 403"
        },
      ),
    )
  }
  let order = match query.order {
    Sorted(by) => by
    Chosen(arg, each) => {
      guard args[arg] is Text(chosen) else { raise Nonsense("no order") }
      each.iter().find_first(o => o.0 == chosen).unwrap().1
    }
    Nearest(_, ..) => raise Nonsense("the nearest")
  }
  // What only some policies show may be asked for only by those who see it.
  let given = []
  if_given(query.where_, args, false, given)
  if query.order is Chosen(_, _) {
    for s in order {
      if_given(s.by, args, true, given)
    }
  }
  for path in given {
    if !applying.iter().all(p => shows_it(p, path)) {
      raise Refused("filter_not_allowed 403")
    }
  }
  for a in query.args {
    guard a.visible_by is Some(under) else { continue }
    let ids = match args[a.name] {
      Text(_) as one => [one]
      Many(all) => all
      _ => []
    }
    for id in ids {
      guard id is Text(id) else { continue }
      let there = {
        entity: a.ty.points_to().unwrap_or(query.entity),
        id: Some(id),
      }
      guard self.row(there) is Some(_) &&
        { ..eye, line: there, }.any_lets(under) else {
        raise Refused("not_found 404")
      }
    }
  }
  let out : Array[Hit] = []
  for id, _ in self.rows[query.entity] {
    let line = { entity: query.entity, id: Some(id), }
    let seen = []
    for p in query.under {
      if { ..eye, line, }.lets(p) {
        seen.push(p)
      }
    }
    if seen.is_empty() {
      continue
    }
    let sees = (path : @plan.Path) => seen.iter().any(p => shows_it(p, path))
    let eye = { ..eye, line, sees, }
    if !eye.holds(query.where_) {
      continue
    }
    let shows = []
    let looks = []
    for show in query.shows {
      match show.what {
        Id => shows.push(Shown::Value(Text(id)))
        // Every row was written once.
        Version(None) => shows.push(Value(Text("1.\{id}")))
        Version(Some(path)) =>
          shows.push(
            Value(
              match self.walk(line, path) {
                Text(id) => Text("1.\{id}")
                _ => Null
              },
            ),
          )
        Told(x, ty) => {
          let v = match without(x, args) {
            Some(x) => eye.value(x)
            None => Bool(true)
          }
          ignore(ty)
          shows.push(Value(v))
        }
        Column(path, if_visible~) => {
          let holder = self.follow(line, path.hops)
          let owners = self.owners(holder, path.column)
          let his = (of : Array[@land.Owner]) => {
            owners.iter().any(o => of.contains(o.0))
          }
          let may = sees(path) && (!path.ty.secret() || his(alive))
          if !may {
            guard if_visible else {
              raise Nonsense("\{show.name} is not for him")
            }
            shows.push(Hidden)
            continue
          }
          let v = self.walk(line, path)
          shows.push(Value(v))
          let of_nobody = v is Null &&
            self.program.entity(holder.entity).bind(e => e.column(path.column))
            is Some({ ty: Opt(_), .. })
          if self.on_record(path) &&
            !(v is Gone) &&
            !of_nobody &&
            holder.id is Some(at) &&
            !his(mine) {
            let whose = owners.filter(o => !o.1).map(o => o.0)
            let at = "\{path.column} of \{holder.entity} \{at} by \{query.entity} \{id}"
            if whose.is_empty() {
              looks.push(at)
            }
            for o in whose {
              looks.push("\{at}, of \{o.kind} \{o.id}")
            }
          }
        }
      }
    }
    if query.on_record {
      looks.push("* of \{query.entity} \{id} by \{query.entity} \{id}")
    }
    let keys = []
    for s in order {
      let x = without(s.by, args)
      keys.push(
        (
          match x {
            Some(x) => eye.value(x)
            None => Bool(true)
          },
          s.desc,
        ),
      )
    }
    keys.push((Text(id), order.last().map_or(false, s => s.desc)))
    out.push({ id, keys, shows, looks, })
  }
  // Put in one after the other, each before the first that comes after it.
  let sorted : Array[Hit] = []
  for hit in out {
    let mut at = 0
    while at < sorted.length() && !before(hit, sorted[at]) {
      at += 1
    }
    sorted.insert(at, hit)
  }
  sorted
}

///|
fn before(a : Hit, b : Hit) -> Bool raise Told {
  for i, key in a.keys {
    let c = in_order(key.0, b.keys[i].0)
    if c != 0 {
      return (c < 0) != key.1
    }
  }
  false
}

///|
fn Eye::any_lets(
  self : Eye,
  under : Array[@plan.PolicyPlan],
) -> Bool raise Told {
  for p in under {
    if self.lets(p) {
      return true
    }
  }
  false
}

///|
/// Whether whoever looks at this column is written down: where it is taken from above, that one may
/// say so too.
fn World::on_record(self : World, path : @plan.Path) -> Bool {
  let entity = match path.hops {
    [] => path.from
    [.., last] => last.to
  }
  for d in self.program.derived {
    if d.entity == entity &&
      d.column == path.column &&
      d.formula is Lookup(above) &&
      self.on_record(above) {
      return true
    }
  }
  path.ty.on_record()
}

///|
/// Whose the column of this row is, and whether it was only shared with him.
fn World::owners(
  self : World,
  spot : Spot,
  column : String,
) -> Array[(@land.Owner, Bool)] raise Told {
  let out = []
  for d in self.program.derived {
    if d.entity == spot.entity &&
      d.column == column &&
      d.formula is Lookup(path) {
      return self.owners(self.follow(spot, path.hops), path.column)
    }
  }
  guard self.program.entity(spot.entity) is Some(e) &&
    e.column(column) is Some(c) else {
    return out
  }
  for o in c.owners {
    if self.walk(spot, o.path) is Text(id) {
      out.push(({ kind: o.to, id, }, o.shared))
    }
  }
  out
}

///|
/// The columns that are only asked for where an argument is given.
fn if_given(
  x : @plan.Ast,
  args : @plan.Cells,
  given : Bool,
  out : Array[@plan.Path],
) -> Unit {
  match x {
    IfGiven(name, y) =>
      if !(args[name] is Null) {
        if_given(y, args, true, out)
      }
    Cell(Line, path) => if given { out.push(path) }
    // It says itself what counts where it is hidden.
    Apply(OrHidden, [_, b]) => if_given(b, args, given, out)
    Apply(_, parts) =>
      for p in parts {
        if_given(p, args, given, out)
      }
    Beside(b) => if_given(b.where_, args, given, out)
    IsLive(_, id) => if_given(id, args, given, out)
    Held({ on: Line, at, body, .. }) if given =>
      body.walk(y => {
        if y is Cell(Host, path) {
          out.push({ ..path, hops: [..at, ..path.hops], })
        }
      })
    _ => ()
  }
}
