///|
/// Kinds of caller, as they are to be written. All of this compiles.
pub let nope : @m.Refusal = @m.refusal("nope", status=409)

///|
pub let person : @m.Who[User] = @m.callers("person", of=user, live=me => {
  [(me[user.f.active], nope)]
})

///|
pub struct Seat {
  who : @m.Field[Seat, @m.Id[User], @m.Link]
  now : @m.Field[Seat, @m.Points[User], @m.Mutable]
  maybe : @m.Field[Seat, @m.Id[User]?, @m.Link]
  shop : @m.Field[Seat, @m.Id[Shop], @m.Link]
}

///|
pub let seat_pen : @m.Pen[Seat] = @m.pen(@m.name("Seat"), c => {
  who: c.refers("who_id", user.name),
  now: c.mutable("now_id", @m.points_to(user.name, why="only who sits there")),
  maybe: c.refers_opt("maybe_id", user.name),
  shop: c.refers("shop_id", shop.name),
})

///|
pub let seat : @m.Entity[Seat] = seat_pen.entity()

///|
pub let second : @m.Claim[Bool] = @m.claim("second", @m.bool)

///|
pub let sitting : @m.Who[Seat] = @m.acting(
  "sitting",
  of=seat,
  through=seat.f.who,
  as_=person,
  live=me => {
    [
      (me.claim(second).known(x => x, if_none=false), nope),
      (person.is_live(me[seat.f.who]), nope),
      (me[seat.f.who.then(user.f.active)], nope),
    ]
  },
)

///|
pub fn comes(door : @m.Door, until : @m.Time) -> @m.By[Seat] raise {
  door
  .signed_in(person, @m.Id::parse("a"), until~, claims=[second.claimed(true)])
  .acting(sitting, @m.Id::parse("b"))
}

///|
/// Who is calling cannot be made up, and neither can the door.
fn made_up() -> Unit {
  let _ : @m.By[User] = { plan: @m.not_signed_in, door: None, } //! 4033 4036
  let _ : @m.Door = { same: Ref(()), } //! 4033 4036
  let _ : @m.Who[User] = @m.anyone //! 4014
  let _ : @m.By[User] = @m.not_signed_in //! 4014
}

///|
/// Which row is his goes by a column that is there and is his row's.
fn through() -> Unit {
  let far = seat.f.shop.then(shop.f.owner)
  ignore(@m.acting("a", of=seat, through=far, as_=person, live=_ => [])) //! 4018
  ignore(@m.acting("a", of=seat, through=seat.f.now, as_=person, live=_ => [])) //! 4014 4018
  ignore(@m.acting("a", of=seat, through=seat.f.maybe, as_=person, live=_ => [])) //! 4014 4018
  ignore(
    @m.acting("a", of=seat, through=seat.f.maybe.present(), as_=person, live=_ => []), //! 4018
  )
  ignore(@m.acting("a", of=seat, through=seat.f.shop, as_=person, live=_ => [])) //! 4014
  ignore(@m.acting("a", of=seat, through=shop.f.owner, as_=person, live=_ => [])) //! 4014 4018
}

///|
/// What is asked of him is asked of his own row, and a claim may be missing.
fn asked(door : @m.Door) -> Unit raise {
  ignore(person.only("a", me => me[shop.f.open], or_refuse=nope)) //! 4014 4018
  ignore(person.only("a", me => me[user.f.phone].equals(@m.lit("1")), or_refuse=nope)) //! 4014 4018 4018
  ignore(person.only("a", me => me.claim(second), or_refuse=nope)) //! 4014
  ignore(second.claimed("yes")) //! 4014
  ignore(door.outside(person)) //! 4014
}
