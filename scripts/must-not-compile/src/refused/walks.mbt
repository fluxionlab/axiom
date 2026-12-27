///|
pub fn walks(
  h : @m.Host[Shop, Order],
  raw : @m.Raw[Shop, Order],
  after : @m.After[Shop, Order],
  line : @m.Line[Shop, @m.Reader],
  me : @m.Me[Order, Shop],
  reader : @m.Me[@m.Reader, User],
) -> Unit {
  let s = shop.f
  // A rule does not ask what a changeable reference points at now.
  ignore(h[s.helper.maybe_now_then(user.f.name)]) //! 4018
  // Nor through the caller.
  ignore(me[s.helper.maybe_now_then(user.f.name)]) //! 4018
  // Nor through a condition with a name.
  ignore(
    @m.condition("c", of=shop, x => {
      ignore(x[s.helper.maybe_now_then(user.f.name)]) //! 4018
      x[s.open].equals(x[s.open])
    }),
  )
  // A changeable reference is not walked with `then`.
  ignore(s.helper.then(user.f.name)) //! 4014 4018
  // A walk cannot go on after a step that may change.
  ignore(order.f.shop.then(s.helper.maybe_now_then(user.f.name))) //! 4018
  // A reference taken where it is there has no value.
  ignore(h[s.parent.present()]) //! 4018
  ignore(line[s.parent.present()]) //! 4018
  // Filters over many rows and rows after a change ask only what is stored in the row.
  ignore(raw[s.owner.then(user.f.name)]) //! 4018
  ignore(after[s.owner.then(user.f.name)]) //! 4018
  // Only a column of the row itself goes into a key.
  ignore(s.owner.then(user.f.name).col()) //! 4018
  // The caller of one declaration is not the caller of another.
  ignore(h[s.owner].equals(reader.id())) //! 4014
  // A column of another entity.
  ignore(h[user.f.name]) //! 4014 4018
  // An id of another entity.
  ignore(line[s.owner].equals(line.id())) //! 4014
}

///|
/// Whom one is counted to may be moved. Neither whose a row is nor through which rows a rule goes may.
pub fn moved(
  w : @m.Wiring,
  many : @m.Field[User, Int64, @m.Derived],
  name : @m.Field[Shop, String?, @m.Derived],
  phone : @m.Field[Shop, @m.Personal[String], @m.Mutable],
  shops : @m.Entity[Shop],
  c : @m.Columns[Shop],
  at : @m.Entity[Shop],
  of_ : (@m.Event[Shop, Order]) -> @m.Expr[Shop, Order, @m.Id[User]],
  then : @m.Then[Shop, Order],
) -> Unit {
  let s = shop.f
  let by = s.helper.maybe_pointed()
  w.compute(many, @m.count(shops, by~))
  w.compute(many, @m.count(shops, by=s.helper)) //! 4014 4018
  w.compute(name, @m.lookup(s.helper.maybe_now_then(user.f.name)))
  w.compute(name, @m.lookup(s.open)) //! 4014 4018
  ignore(c.held_by(phone, s.owner))
  ignore(c.held_by(phone, by)) //! 4018
  let all = (_ : @m.Raw[Shop, Order], _ : @m.Event[Shop, Order]) => @m.lit(true)
  let cases = (_ : @m.Host[Shop, Order], _ : @m.Event[Shop, Order]) => @m.always(then)
  ignore(@m.each(at, within=s.owner, of=of_, where_=all, cases))
  ignore(@m.each(at, within=by, of=of_, where_=all, cases)) //! 4018
}

///|
/// A condition with a name is about a row and those it refers to, never about who is calling.
pub fn conditions(me : @m.Me[@m.Plain, User], h : @m.Host[Shop, @m.Plain]) -> Unit {
  let s = shop.f
  ignore(@m.condition("a", of=shop, x => x[s.owner].equals(me.id()))) //! 4014
  ignore(@m.condition("b", of=shop, _ => h[s.open])) //! 4014
}

///|
/// Columns with a mark that does not let them be walked, asked or written once.
pub struct Odd {
  shop : @m.Field[Order, @m.Id[Shop], @m.Derived]
  up : @m.Field[Shop, @m.Id[Shop]?, @m.Derived]
  owner : @m.Field[Shop, @m.Id[User], @m.Derived]
  taken : @m.Field[Shop, @m.Points[User]?, @m.Present[@m.Link]]
  once : @m.Field[User, @m.Id[Unit], @m.Once]
  boss : @m.Field[User, @m.Points[User]?, @m.Mutable]
}

///|
pub fn odd_walks(
  odd : Odd,
  h : @m.Host[Order, Order],
  l : @m.Line[Order, @m.Reader],
  e : @m.Event[Order, Shop],
) -> Unit {
  let s = shop.f
  // A reference that is computed changes: it is not walked, not even where it is optional.
  ignore(odd.owner.then(user.f.name)) //! 4018
  ignore(odd.up.maybe_then(s.open)) //! 4018
  ignore(odd.up.maybe_then_opt(s.parent)) //! 4018
  ignore(odd.up.present()) //! 4018
  ignore(h.holds_at(odd.shop, is_open)) //! 4018
  ignore(l.holds_at(odd.shop, is_open)) //! 4018
  // An optional step does not lead on to one that may change.
  ignore(s.parent.maybe_then(s.helper.maybe_now_then(user.f.name))) //! 4018
  ignore(s.parent.maybe_then_opt(s.helper.maybe_now_then(user.f.name))) //! 4018
  // What only says whose a row is has no value to be read.
  ignore(odd.taken.maybe_now_then(user.f.name)) //! 4018
  ignore(s.helper.maybe_now_then(odd.once)) //! 4018
  ignore(odd.taken.written_once()) //! 4018
  // Only the last step is written once: one before it may still lead elsewhere.
  ignore(s.helper.maybe_now_then(odd.boss).written_once()) //! 4018
  // Only a reference is written once.
  ignore(s.open.written_once()) //! 4018
  // The row that caused a rule has no computed column to ask, and `was` is for what changes.
  ignore(e[odd.owner]) //! 4018
  ignore(e.was(s.owner)) //! 4018
}

///|
/// The kernel keeps the marks to itself: an application cannot give one of its own to them.
pub struct Mine {
  unit : Unit
}

///|
pub impl @m.InRule for Mine //! 4145

///|
/// The plan has no types to keep an application right, so it cannot be had.
pub fn plan(x : @m.Field[Shop, Bool, @m.Mutable]) -> String {
  x.name //! 4014 4091
}

///|
pub struct Page {
  no : @m.Field[Page, Int64, @m.Fixed]
  name : @m.Field[Page, String, @m.Fixed]
  turned : @m.Field[Page, Int64, @m.Mutable]
  marks : @m.Field[Page, Int64, @m.Derived]
  /// Of a mark.
  maybe : @m.Field[Page, Int64?, @m.Mutable]
}

///|
/// To which row one is counted by what they have in common. It tells nothing else, and is no reference.
pub fn alike(
  w : @m.Wiring,
  page : @m.Entity[Page],
  name : @m.Field[Shop, String?, @m.Derived],
  raw : @m.Raw[Page, Order],
  h : @m.Host[Page, Order],
  within : @m.Expr[Page, Order, @m.Id[Page]],
  then : @m.Then[Page, Order],
) -> Unit {
  let p = page.f
  let by = @m.alike(p.turned.is_in(p.no))
  w.compute(p.marks, @m.count(page, by~))
  w.compute(p.marks, @m.count(page, by=@m.alike(p.maybe.maybe_is_in(p.no), more=[p.no.is_in(p.no)])))
  // What is empty is the same as nothing.
  ignore(p.maybe.is_in(p.no)) //! 4014 4018
  // Of another type.
  ignore(p.turned.is_in(p.name)) //! 4014 4018
  // What it is counted to does not become another while it is there.
  ignore(p.no.is_in(p.turned)) //! 4018
  ignore(p.no.is_in(p.marks)) //! 4018
  // Nor is it counted by what is counted.
  ignore(p.marks.is_in(p.no)) //! 4018
  // It has no value, and nothing is reached by it.
  ignore(raw[by]) //! 4018
  ignore(h[by]) //! 4018
  ignore(h[by.then(p.no)]) //! 4018
  w.compute(name, @m.lookup(by)) //! 4014 4018
  let all = (_ : @m.Raw[Page, Order], _ : @m.Event[Page, Order]) => @m.lit(true)
  let cases = (_ : @m.Host[Page, Order], _ : @m.Event[Page, Order]) => @m.always(then)
  ignore(@m.each(page, within=by, of=_ => within, where_=all, cases)) //! 4018
}

///|
/// Of all pages with one number.
pub struct Pile {
  no : @m.Field[Pile, Int64, @m.Fixed]
  many : @m.Field[Pile, Int64, @m.Derived]
}

///|
/// A row that is there because others are is of those, and nobody changes it.
pub fn stands(
  g : @m.InCommon[Pile, Page],
  page : @m.Entity[Page],
  pile : @m.Entity[Pile],
  shop : @m.Entity[Shop],
  h : @m.Host[Pile, Order],
) -> Unit {
  let p = page.f
  ignore(g.by("no", p.no))
  ignore(g.maybe_by("no", p.maybe))
  // As long as that may be empty it has to say so.
  ignore(g.maybe_by("no", p.no)) //! 4014 4018
  // By a column of another entity.
  ignore(g.by("open", shop.f.open)) //! 4014 4018
  // By what is computed itself.
  ignore(g.by("no", p.marks)) //! 4018
  // By a reference that is none.
  ignore(g.by_ref("no", p.no)) //! 4014 4018
  // It is asked for how many there are, and that is not told by a rule.
  ignore(h[pile.f.many])
  ignore(h.set(pile.f.many, h[pile.f.many])) //! 4018
  ignore(h.set(pile.f.no, h[pile.f.no])) //! 4018
}
