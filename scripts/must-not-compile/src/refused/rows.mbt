///|
/// Rows a payload names, as they are to be written. All of this compiles.
pub struct Slip {
  shop : @m.Field[Slip, @m.Id[Shop], @m.Link]
  holder : @m.Field[Slip, @m.Id[User], @m.Link]
  code : @m.Field[Slip, @m.Secret[String], @m.Fixed]
  used : @m.Field[Slip, Int64, @m.Mutable]
}

///|
pub let slip_pen : @m.Pen[Slip] = @m.pen(
  @m.name("Slip"),
  c => {
    shop: c.refers("shop_id", shop.name),
    holder: c.refers("holder_id", user.name),
    code: c.col(
      "code",
      @m.secret(
        @m.not_personal(@m.text(least=8, most=8), why="made at random"),
      ),
    ),
    used: c.mutable("used", @m.int),
  },
  keys=c => [@m.key([c.shop.col(), c.holder.col()], or_refuse=nope)],
)

///|
pub let slip : @m.Entity[Slip] = slip_pen.entity()

///|
pub(all) enum Tie {
  Holder
  Owner
}

///|
pub impl @m.Choice for Tie with fn text(self) {
  match self {
    Holder => "holder"
    Owner => "owner"
  }
}

///|
/// The same condition can be that of several interactions.
pub fn held(
  s : @m.Line[Slip, @m.Reader],
  me : @m.Me[@m.Reader, User],
) -> @m.Expr[Slip, @m.Reader, Bool] {
  s[slip.f.holder].equals(me.id())
}

///|
pub fn[I] ties() -> @m.Whose[I, Slip, User, @m.Way[Tie]] {
  @m.mine_by([
    (Tie::Holder, held),
    (
      Owner,
      (s, me) => {
        s.has(seat, x => {
          x[seat.f.shop].equals(s[slip.f.shop]) &
          x[seat.f.who].equals(me.id()) &
          x.id().equals(x.id()) &
          x.holds_at(seat.f.who, active)
        })
      },
    ),
  ])
}

///|
pub let active : @m.Condition[User] = @m.condition("active", of=user, u => {
  u[user.f.active]
})

///|
pub struct Use {
  shop : @m.Field[Use, @m.Id[Shop], @m.Told]
  slip : @m.Field[Use, @m.Id[Slip], @m.Way[Tie]]
  maybe : @m.Field[Use, @m.Id[Slip]?, @m.Told]
  many : @m.Field[Use, Array[@m.Id[Slip]], @m.Told]
  row : @m.Field[Use, @m.Id[Slip], @m.Found]
  code : @m.Field[Use, @m.Secret[String], @m.Told]
  by_code : @m.Field[Use, @m.Id[Slip], @m.Told]
}

///|
pub let use_ : @m.Interaction[Use, Unit, User] = @m.interaction("Use", who=person, i => {
  let shop_ = i.arg_id("shop_id", shop.name, @m.anyones())
  let code = i.arg("code", @m.secret(@m.text(least=8, most=8)))
  {
    shop: shop_,
    slip: i.arg_id(
      "slip_id",
      slip.name,
      ties()
      .never_mine(held)
      .fits(shop_, (s, x) => s[slip.f.shop].equals(x.id()))
      .on_its_own(why="a try"),
    ),
    maybe: i.arg_id_opt("maybe_id", slip.name, @m.mine(held)),
    many: i.arg_ids("many", slip.name, @m.mine(held), may_repeat=true),
    row: i.arg_row("row_id", slip.name, missing=nope, on_its_own="a try"),
    code,
    by_code: i.arg_id("coded_id", slip.name, @m.by_code(slip.f.code, code)),
  }
}, outcome=@m.done())

///|
pub struct Line {
  slip : @m.Field[Line, @m.Id[Slip], @m.Told]
  n : @m.Field[Line, Int64, @m.Told]
}

///|
pub let line : @m.Record[Line] = @m.record(person, i => {
  slip: i.arg_id("slip_id", slip.name, @m.mine(held)),
  n: i.arg("n", @m.int),
})

///|
pub struct Lines {
  lines : @m.Field[Lines, Array[@m.Args[Line]], @m.Told]
}

///|
pub let use_all : @m.Interaction[Lines, Unit, User] = @m.interaction(
  "UseAll",
  who=person,
  i => { lines: i.arg("lines", @m.list(line.ty)), }, outcome=@m.done())

///|
/// Whose it is cannot be left out, and cannot be passed over.
fn unsaid(i : @m.Asks[Use, User], u : Use) -> Unit {
  ignore(i.arg_id("s", slip.name)) //! 4080
  ignore(i.arg_id_opt("s", slip.name)) //! 4080
  ignore(i.arg_ids("s", slip.name)) //! 4080
  // There is no type for an id: one only comes with `arg_id`.
  ignore(i.arg("s", @m.id_of(slip.name))) //! 4021
  ignore(i.arg("s", @m.list(@m.id_of(slip.name)))) //! 4021
  ignore(i.arg("s", slip.name)) //! 4014
  ignore(i.arg("s", u.slip.ty)) //! 4091
  // Whose it is is named where it is said, so that it is not taken for the answer.
  ignore(i.arg_row("s", slip.name, @m.mine(held), missing=nope)) //! 4080
  // An answer of its own is for anybody's row: of one that has to be his, that it is not would be told.
  ignore(i.arg_id("s", slip.name, @m.mine(held), missing=nope)) //! 4085
  // That it stands alone does not say whose it is.
  ignore(i.arg_id("s", slip.name, @m.on_its_own(why="a try"))) //! 4021
  // To fit one that may be left out says nothing where it is.
  ignore(i.arg_id("s", slip.name, @m.anyones().fits(u.maybe, (_, _) => @m.lit(true)))) //! 4014 4018
  ignore(i.arg_id("s", slip.name, @m.anyones().fits(u.many, (_, _) => @m.lit(true)))) //! 4014 4018
  // An item of a payload is not a column, and a column is not an item of the payload.
  ignore(i.arg_id("s", slip.name, @m.anyones().fits(slip.f.shop, (_, _) => @m.lit(true)))) //! 4014 4018
  ignore(i.arg_id("s", slip.name, @m.by_code(u.code, u.code))) //! 4014 4018
  ignore(i.arg_id("s", slip.name, @m.by_code(slip.f.used, u.code))) //! 4014 4018
}

///|
/// The row of the condition, him and the other row are each what they are.
fn[I] taken_for_another(i : @m.Asks[I, User]) -> Unit {
  let _ : @m.Whose[I, Shop, User, @m.Told] = @m.mine(held) //! 4014
  ignore(i.arg_id("s", shop.name, @m.mine(held))) //! 4014
  let _ : @m.Whose[I, Slip, Seat, @m.Told] = @m.mine(held) //! 4014
  // Which way it was is only kept where there are several.
  let _ : @m.Whose[I, Slip, User, @m.Way[Tie]] = @m.mine(held) //! 4014
  let _ : @m.Whose[I, Slip, User, @m.Told] = ties() //! 4014
}

///|
fn beside(s : @m.Line[Slip, @m.Reader], h : @m.Host[Slip, @m.Plain]) -> Unit {
  // The row looked for is one of that entity, and says what it is asked.
  ignore(s.has(seat, x => x[slip.f.holder].equals(x.id()))) //! 4014 4018
  ignore(s.has(seat, x => x.id())) //! 4014
  ignore(s.has(seat, x => x[seat.f.who.then(user.f.active)]))
  ignore(s.has(shop, x => x[shop.f.helper.maybe_now_then(user.f.name)].is_none()))
  ignore(s.has(seat, x => x.holds(active))) //! 4014
  ignore(s.has(seat, x => x.holds_at(seat.f.now, active))) //! 4014 4018
  // A row under a lock has nothing beside it: that is a policy, or whose a named row is.
  ignore(h.has(seat, _ => @m.lit(true))) //! 4015
  ignore(@m.condition("c", of=slip, s => s.has(seat, _ => @m.lit(true)))) //! 4015
}

///|
/// A record is only had from `record`, and a payload is not one.
fn made(l : Line) -> Unit {
  let _ : @m.Record[Line] = { f: l, ty: line.ty, } //! 4033 4036
  let _ : @m.Type[@m.Args[Use]] = line.ty //! 4014
  ignore(@m.record(_ => ())) //! 4014 4080
  let _ : @m.Found = { unit: (), } //! 4036
}

///|
/// A version is that of a row of one entity, and is told of the item that names such a row.
fn looked(
  slips : @m.Version[Slip],
  shops : @m.Version[Shop],
  q : @m.Wants[Lines, Slip],
) -> Array[@m.Looked[Use]] {
  let _ : @m.Field[Lines, @m.Version[Slip], @m.Shown] = q.version()
  let _ : @m.Field[Lines, @m.Version[Shop], @m.Shown] = q.version() //! 4014
  let _ : @m.Field[Lines, @m.Version[Shop], @m.Shown] = q.version_of("s", slip.f.shop)
  let _ : @m.Field[Lines, @m.Version[Slip], @m.Shown] = q.version_of("s", slip.f.shop) //! 4014 4018
  ignore(use_.f.shop.looked_at(slips)) //! 4014
  ignore(use_.f.many.looked_at(slips)) //! 4014
  ignore(use_.f.shop.looked_at(1)) //! 4014
  ignore(slips == shops) //! 4014
  [
    use_.f.slip.looked_at(slips),
    use_.f.shop.looked_at(shops),
    line.f.slip.looked_at(slips), //! 4014
  ]
}

///|
/// Whether there is such a row at all, seen or not, is for a policy to ask, and not for a query.
fn there_is(
  his : @m.Line[Slip, @m.Reader],
  asked : @m.Line[Slip, Lines],
  under : Array[@m.Grant[Shop]],
) -> Unit {
  ignore(his.has(shop, x => x.id().equals(his[slip.f.shop])))
  ignore(asked.has_visible(under, _ => @m.lit(true)))
  ignore(asked.has(shop, _ => @m.lit(true))) //! 4014
}
