///|
/// A column is computed or written, never both, and takes values of its own type.
pub fn computes(
  w : @m.Wiring,
  m : Marked,
  marked : @m.Entity[Marked],
  by : @m.Field[Marked, @m.Id[Shop], @m.Link],
  c : @m.Columns[Shop],
) -> Unit {
  let from = m.past_fixed
  w.compute(m.derived, @m.lookup(from))
  w.compute(m.fixed, @m.lookup(from)) //! 4014
  w.compute(m.mutable, @m.lookup(from)) //! 4014
  w.compute(m.kept, @m.lookup(from)) //! 4014
  w.compute(m.staged, @m.lookup(from)) //! 4014
  w.compute(m.stamped, @m.lookup(from)) //! 4014
  // A sum is of a column that is stored in the row that is counted.
  ignore(@m.sum(marked, by~, value=x => x[m.mutable]))
  ignore(@m.sum(marked, by~, value=x => x[m.past_mutable])) //! 4018
  ignore(@m.sum(marked, by~, value=x => x[m.now])) //! 4018
  // What a column starts with is of its type.
  ignore(c.kept("n", @m.int, starts=0))
  ignore(c.kept("n", @m.int, starts="0")) //! 4014
  ignore(c.kept("t", @m.text(least=0, most=9), starts="0"))
  ignore(c.kept("t", @m.text(least=0, most=9), starts=@m.at_ms(0))) //! 4014
}

///|
/// A rule sets the columns of the row it is about, and no others.
pub fn sets(
  h : @m.Host[Shop, Order],
  yes : @m.Expr[Shop, Order, Bool],
  yes_too : @m.Expr[User, Order, Bool],
) -> Unit {
  ignore(h.set(shop.f.open, yes))
  ignore(h.set(user.f.active, yes)) //! 4014 4018
  ignore(h.set(shop.f.open, yes_too)) //! 4014
}
