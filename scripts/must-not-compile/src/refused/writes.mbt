///|
/// What rules and decisions write and read. A line without a number compiles; one with it stands next
/// to it and differs in the one column that may not be there.
pub struct Till {
  shop : @m.Field[Till, @m.Id[Shop], @m.Link]
  loose : @m.Field[Till, @m.Id[Shop], @m.Fixed]
  no : @m.Field[Till, Int64, @m.Mutable]
  fixed : @m.Field[Till, Int64, @m.Fixed]
  sum : @m.Field[Till, Int64, @m.Derived]
  now : @m.Field[Till, Int64, @m.WalkedNow]
  open : @m.Field[Till, Bool, @m.Mutable]
  at : @m.Field[Till, @m.Time, @m.Mutable]
  last : @m.Field[Till, @m.Time, @m.Derived]
}

///|
pub fn cells(t : Till, e : @m.Expr[Till, Order, Int64]) -> Unit {
  let given : Array[@m.Cell[Till, Order, Till]] = [
    t.no.to(1),
    t.sum.to(1), //! 4018
    t.no.from(e),
    t.sum.from(e), //! 4018
  ]
  let found : Array[@m.Match[Till, Order, Till]] = [
    t.no.matches(e),
    t.sum.matches(e), //! 4018
  ]
  ignore(t.no.equal_to(1))
  ignore(t.sum.equal_to(1)) //! 4018
  ignore(given)
  ignore(found)
}

///|
pub fn decisions(
  t : Till,
  args : @m.Args[Till],
  row : @m.Row[Till],
  told : @m.Field[Till, Int64, @m.Told],
  shop : @m.Id[Shop],
) -> Unit raise {
  ignore(args[told])
  ignore(args[t.no]) //! 4018
  ignore(row[t.sum])
  ignore(row[t.now]) //! 4018
  ignore(@m.without(t.shop, shop))
  ignore(@m.without(t.loose, shop)) //! 4018
  ignore(t.sum.as_read(why="it was"))
  ignore(t.now.as_read(why="it was")) //! 4018
}

///|
pub fn reads(asks : @m.Asks[Unit, User], till : @m.Entity[Till]) -> Unit {
  ignore(asks.protects_set(till, within=t => t.shop, _ => []))
  ignore(asks.protects_set(till, within=t => t.loose, _ => [])) //! 4018
}

///|
pub struct Tilt {
  state : @m.Field[Tilt, Tie, @m.Staged]
}

///|
/// A choice that says nothing of where it goes on to is no state.
pub fn outcomes(tilt : @m.Entity[Tilt]) -> Unit {
  ignore(tilt.outcome(t => t.state)) //! 4018
  ignore(tilt.outcome_or_number(t => t.state)) //! 4018
  ignore(tilt.f.state.ignored()) //! 4018
}

///|
pub fn pairs(
  link : @m.Field[Till, @m.Id[User], @m.Link],
  loose : @m.Field[Till, @m.Id[User], @m.Fixed],
) -> Unit {
  ignore(@m.pair_key(link, link, itself=Allowed, or_refuse=nope))
  ignore(@m.pair_key(loose, link, itself=Allowed, or_refuse=nope)) //! 4018
  ignore(@m.pair_key(link, loose, itself=Allowed, or_refuse=nope)) //! 4018
}

///|
pub struct Lodging {
  who : @m.Field[Lodging, @m.Id[User], @m.Link]
  from : @m.Field[Lodging, @m.Time, @m.Mutable]
  until : @m.Field[Lodging, @m.Time?, @m.Mutable]
  worked_out : @m.Field[Lodging, @m.Time, @m.Derived]
  private_ : @m.Field[Lodging, @m.Personal[@m.Time], @m.Mutable]
  hidden : @m.Field[Lodging, @m.Secret[@m.Time], @m.Mutable]
  length : @m.Field[Lodging, @m.Span, @m.Mutable]
}

///|
/// Erased, an end would be as if there were none; and what is computed may change without the row.
pub fn lodgings(l : Lodging) -> Unit {
  let one = [l.who.col()]
  ignore(@m.no_overlap(one, from=l.from, until=l.until, or_refuse=nope))
  ignore(@m.no_overlap(one, from=l.from, until=l.worked_out, or_refuse=nope)) //! 4018
  ignore(@m.no_overlap(one, from=l.private_, until=l.until, or_refuse=nope)) //! 4018
  ignore(@m.no_overlap(one, from=l.from, until=l.hidden, or_refuse=nope)) //! 4018
  ignore(@m.no_overlap(one, from=l.from, until=l.length, or_refuse=nope)) //! 4018
}

///|
pub fn timers(till : @m.Entity[Till]) -> Unit {
  let on = (t : @m.Host[Till, @m.Plain]) => t[till.f.open]
  ignore(@m.timer("T", of=till, at=t => t.at, while_=on))
  ignore(@m.timer("T", of=till, at=t => t.no, while_=on)) //! 4018
  ignore(@m.timer("T", of=till, at=t => t.last, while_=on)) //! 4018
}

///|
pub fn rules(
  t : Till,
  h : @m.Host[Till, Till],
  one : @m.Expr[Till, Till, Int64],
  edit : @m.Expr[Till, Till, @m.Edit[Int64]],
  then : @m.Then[Till, Till],
) -> Unit {
  ignore(h.set(t.no, one))
  ignore(h.set(t.fixed, one)) //! 4018
  ignore(h.set_if_given(t.no, edit))
  ignore(h.set_if_given(t.fixed, edit)) //! 4018
  let same = (a : Int64, b : Int64) => a == b
  let open = @m.when(@m.lit(true), then)
  ignore(open.when_judged("same", t.sum, t.no, same, then))
  ignore(open.when_judged("same", t.now, t.no, same, then)) //! 4018
  ignore(open.when_judged("same", t.sum, t.sum, same, then)) //! 4018
  ignore(@m.when_judged("same", t.now, t.no, same, then)) //! 4018
  ignore(@m.when_judged("same", t.sum, t.sum, same, then)) //! 4018
}

///|
/// A reference stays what it was at birth. One that may be put elsewhere says nothing of which row a
/// rule is about, and a set is never gone through by it.
pub fn references(
  t : Till,
  user : @m.Entity[User],
  boss : @m.Field[Till, @m.Points[User], @m.Mutable],
  clerk : @m.Field[Till, @m.Id[User], @m.Link],
  h : @m.Host[Till, Till],
  e : @m.Event[User, Till],
  other : @m.Expr[Till, Till, @m.Id[Shop]],
  cases : (@m.Host[User, Till], @m.Event[User, Till]) -> @m.Cases[User, Till],
) -> Unit {
  ignore(h.set(t.shop, other)) //! 4018
  ignore(@m.at(user, _ => @m.by_id(e[clerk]), cases))
  ignore(@m.at(user, _ => @m.by_id(e[boss]), cases)) //! 4014 4018
}

///|
pub fn answers(t : Till, e : @m.Event[Till, @m.Answer[Till, Till]]) -> Unit {
  ignore(e.answer(t.no))
  ignore(e.answer(t.sum)) //! 4018
}

///|
pub fn orders(t : Till) -> Unit {
  ignore(t.no.rising())
  ignore(t.open.rising()) //! 4018
  ignore(t.sum.rising()) //! 4018
  ignore(t.no.falling())
  ignore(t.open.falling()) //! 4018
  ignore(t.sum.falling()) //! 4018
}

///|
/// Who writes a row says which of two rows, and of two rules, is first; and what an outcome of something
/// outside does, it does to the row it is about.
pub fn who_is_first(
  till_pen : @m.Pen[Till],
  order_pen : @m.Pen[Order],
  till_cases : @m.Cases[Till, Order],
  given : @m.InTurn[Till, Order],
  of_another : @m.InTurn[Order, Order],
) -> Unit {
  let t = till_pen.entity().f
  ignore(order_pen.in_turn(till_cases, place=1, by=[given]))
  ignore(order_pen.in_turn(till_cases, place=1, by=[of_another])) //! 4014
  let by_no : @m.Through[Till] = order_pen.rows_in_turn(by=[t.no.rising()])
  let of_orders : @m.Through[Order] = by_no //! 4014
  let by_sum : @m.Through[Till] = order_pen.rows_in_turn(by=[t.sum.rising()]) //! 4018
  ignore(@m.only_first(3, by=t.no.rising()))
  ignore(@m.only_first(3)) //! 4086
  ignore(by_no)
  ignore(of_orders)
  ignore(by_sum)
  ignore(@m.turned_does(completed=(_, _, _) => till_cases)) //! 4014
}

///|
pub fn sweeps(
  till : @m.Entity[Till],
  of_ : (@m.Event[Till, Order]) -> @m.Expr[Till, Order, @m.Id[Shop]],
  then : @m.Then[Till, Order],
) -> Unit {
  let all = (t : @m.Raw[Till, Order], _ : @m.Event[Till, Order]) => t[till.f.open]
  let cases = (_ : @m.Host[Till, Order], _ : @m.Event[Till, Order]) => {
    @m.always(then)
  }
  let link = till.f.shop
  let loose = till.f.loose
  ignore(@m.each(till, within=link, of=of_, missing=nope, if_none=None, where_=all, cases))
  ignore(@m.each(till, within=loose, of=of_, missing=nope, if_none=None, where_=all, cases)) //! 4018
  let some = @m.any_few(3, why="any will do")
  let all_ = @m.any_order(why="each is apart")
  ignore(@m.each(till, within=link, of=of_, missing=nope, if_none=None, where_=all, through=some, cases))
  ignore(@m.each(till, within=link, of=of_, missing=nope, if_none=None, where_=all, through=some, through=all_, cases)) //! 4084
}

///|
pub fn formulas(till : @m.Entity[Till]) -> Unit {
  let t = till.f
  let no = (r : @m.Raw[Till, @m.Plain]) => r[t.no]
  let open = (r : @m.Raw[Till, @m.Plain]) => r[t.open]
  ignore(@m.count(till, by=t.shop))
  ignore(@m.count(till, by=t.loose)) //! 4018
  ignore(@m.sum(till, by=t.shop, value=x => x[t.no]))
  ignore(@m.sum(till, by=t.shop, value=x => x[t.open])) //! 4018
  ignore(@m.sum(till, by=t.loose, value=x => x[t.no])) //! 4018
  ignore(@m.sum(till, by=t.shop, value=x => x[t.sum])) //! 4018
  ignore(@m.latest(till, by=t.shop, value=no, order=no))
  ignore(@m.latest(till, by=t.shop, value=no, order=open)) //! 4018
  ignore(@m.latest(till, by=t.loose, value=no, order=no)) //! 4018
  ignore(@m.earliest(till, by=t.shop, value=no, order=no))
  ignore(@m.earliest(till, by=t.shop, value=no, order=open)) //! 4018
  ignore(@m.earliest(till, by=t.loose, value=no, order=no)) //! 4018
}

///|
pub struct Tin {
  name : @m.Field[Tin, @m.Personal[String], @m.Mutable]
  maybe : @m.Field[Tin, @m.Personal[String?], @m.Mutable]
  plain : @m.Field[Tin, String, @m.Mutable]
  code : @m.Field[Tin, @m.Secret[String], @m.Mutable]
  count : @m.Field[Tin, Int64, @m.Kept]
  fixed : @m.Field[Tin, Int64, @m.Fixed]
}

///|
/// What is somebody's or secret does not come out of its word by being changed or emptied.
pub fn taken_out(
  h : @m.Host[Tin, Tin],
  t : Tin,
  k : @m.DigestKey,
) -> Array[@m.Effect[Tin, Tin]] {
  [
    h.set(t.maybe, h[t.name].inside(x => @m.some(x))),
    h.set(t.plain, h[t.name].inside(x => x)), //! 4014
    // Nor by what lets something else through.
    h.set(t.plain, h[t.name], over=@m.over_what_came_between()), //! 4014 4018
    h.set(t.name, @m.lit("none").as_personal()),
    h.set(t.name, h[t.name].as_personal()), //! 4014
    h.set(t.code, @m.lit("1234")), //! 4014 4018
    h.set(t.plain, h[t.code].digest(k)),
    h.set(t.plain, h[t.plain].digest(k)), //! 4018
    h.set(t.plain, h[t.maybe].digest(k)), //! 4018
  ]
}

///|
/// A row to be made is given what is given at birth, by the one who writes such rows.
pub fn made_by_a_decision(
  makes : @m.Appends[Tin, Tin],
  of_another : @m.Appends[Tin, Till],
  tin_pen : @m.Pen[Tin],
  t : Tin,
) -> Unit raise {
  ignore(tin_pen.row(makes, [t.plain.to("a"), t.fixed.to(1)]))
  ignore(tin_pen.row(makes, [t.count.to(1)])) //! 4018
  ignore(tin_pen.row(of_another, [])) //! 4014
}

///|
/// Only of what can become something else has anybody to say which value a rule goes by.
pub fn goes_by_old(
  s : @m.Step[Tin],
  tin : @m.Entity[Tin],
  t : Tin,
  told : @m.Field[Tin, Int64, @m.Told],
) -> Unit {
  ignore(s.as_read(t.count).as_read(t.plain, why="as it was").as_read(tin))
  ignore(s.as_read(t.fixed)) //! 4018
  ignore(s.as_read(told)) //! 4018
  ignore(s.as_read("count")) //! 4018
}
