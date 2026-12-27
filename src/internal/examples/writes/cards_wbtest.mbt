// What may be absent, what is somebody's and what is secret, one in the other: every way to write it, to
// empty it and to take it from another row.

///|
priv struct Holder {
  tel : @m.Field[Holder, @m.Personal[String?], @m.Mutable]
  live : @m.Field[Holder, Bool, @m.Mutable]
  /// The number on the last card he had.
  last : @m.Field[Holder, @m.Personal[String]?, @m.Derived]
  first : @m.Field[Holder, @m.Personal[String]?, @m.Derived]
  ends : @m.Field[Holder, @m.Time?, @m.Derived]
}

///|
priv struct Card {
  holder : @m.Field[Card, @m.Id[Holder], @m.Link]
  stands_for : @m.Field[Card, @m.Id[Card]?, @m.Link]
  number : @m.Field[Card, @m.Personal[String?], @m.Mutable]
  pin : @m.Field[Card, @m.Secret[String]?, @m.Mutable]
  pin_was : @m.Field[Card, String?, @m.Mutable]
  used_by : @m.Field[Card, @m.Points[Holder]?, @m.Mutable]
  marks : @m.Field[Card, Array[Int64], @m.Kept]
  look : @m.Field[Card, Json, @m.Mutable]
  ends : @m.Field[Card, @m.Time?, @m.Mutable]
  /// The number of the card it stands for.
  before : @m.Field[Card, @m.Personal[String]?, @m.Derived]
}

///|
let digits : @m.Type[String] = @m.text(least=1, most=20)

///|
let holder_name : @m.Name[Holder] = @m.name("Holder")

///|
let card_name : @m.Name[Card] = @m.name("Card")

///|
let holder_pen : @m.Pen[Holder] = @m.pen(holder_name, c => {
  tel: c.held_by_itself(c.mutable("tel", @m.personal(@m.opt(digits)))),
  live: c.mutable("live", @m.bool),
  last: c.held_by_itself(c.derived("last", @m.opt(@m.personal(digits)))),
  first: c.held_by_itself(c.derived("first", @m.opt(@m.personal(digits)))),
  ends: c.derived("ends", @m.opt(@m.time)),
})

///|
let holder : @m.Entity[Holder] = holder_pen.entity()

///|
let card_pen : @m.Pen[Card] = @m.pen(card_name, c => {
  let holder = c.refers("holder_id", holder_name)
  {
    holder,
    stands_for: c.refers_opt("stands_for_id", card_name),
    number: c.held_by(c.mutable("number", @m.personal(@m.opt(digits))), holder),
    pin: c.mutable(
      "pin",
      @m.opt(@m.secret(@m.not_personal(digits, why="made at random"))),
    ),
    pin_was: c.mutable(
      "pin_was",
      @m.opt(@m.not_personal(@m.text(least=0, most=200), why="a digest")),
    ),
    used_by: c.mutable(
      "used_by",
      @m.opt(@m.points_to(holder_name, why="who has it in hand just now")),
    ),
    marks: c.kept("marks", @m.list(@m.int), starts=[]),
    look: c.mutable("look", @m.not_personal(@m.json, why="colours")),
    ends: c.mutable("ends", @m.opt(@m.time)),
    before: c.held_by(c.derived("before", @m.opt(@m.personal(digits))), holder),
  }
})

///|
let card : @m.Entity[Card] = card_pen.entity()

///|
let pins : @m.DigestKey = @m.digest_key("pins")

///|
let holders : @m.Who[Holder] = @m.callers("holder", of=holder, live=u => {
  [(u[holder.f.live], @m.refusal("closed", status=403))]
})

///|
priv struct Blank {
  card : @m.Field[Blank, @m.Id[Card], @m.Told]
  to : @m.Field[Blank, @m.Id[Holder]?, @m.Told]
  tel : @m.Field[Blank, @m.Personal[String], @m.Told]
}

///|
/// Everything on it goes, and what is there certain comes into columns that may be empty.
let blank : @m.Interaction[Blank, Unit, Holder] = @m.interaction(
  "Blank",
  who=holders,
  outcome=@m.done(),
  i => {
    card: i.arg_id(
      "card_id",
      card_name,
      @m.mine((c, me) => c[card.f.holder].equals(me.id())),
    ),
    to: i.arg_id_opt("to", holder_name, @m.anyones()),
    tel: i.arg("tel", @m.personal(digits)),
  },
)

///|
fn blank_rules(i : Blank, me : @m.Me[Blank, Holder]) -> Array[@m.Step[Blank]] {
  [
    @m.at(card, e => @m.by_id(e[i.card]), (c, e) => {
      @m.always(
        card_pen.apply(c.set(card.f.number, @m.none().as_personal()), more=[
          c.set(card.f.pin, @m.none()),
          c.set(card.f.pin_was, c[card.f.pin].digest_opt(pins)),
          c.set(card.f.used_by, e[i.to].pointer_opt()),
          c.set(card.f.marks, @m.empty()),
          c.set(card.f.look, @m.lit(({ "plain": true } : Json))),
        ]),
      )
    }),
    @m.at(holder, _ => @m.by_id(me.id()), (h, e) => {
      @m.always(
        holder_pen.apply(h.set(holder.f.tel, e[i.tel].inside(t => @m.some(t)))),
      )
    }),
  ]
}

///|
let cards : @m.Module = @m.module_(
  "cards",
  [holder.part(), card.part(), blank.part()],
  wires=w => {
    w.when_asked(blank, blank_rules)
    let by = card.f.holder
    w.compute(
      holder.f.last,
      @m.latest_personal_opt(card, by~, value=c => c[card.f.number], order=c => {
        c[card.f.ends].or(@m.forever())
      }),
    )
    w.compute(
      holder.f.first,
      @m.earliest_personal_opt(card, by~, value=c => c[card.f.number], order=c => {
        c[card.f.ends].or(@m.forever())
      }),
    )
    w.compute(
      holder.f.ends,
      @m.latest_opt(card, by~, value=c => c[card.f.ends], order=c => {
        c[card.f.ends].or(@m.forever())
      }),
    )
    w.compute(
      card.f.before,
      @m.lookup(card.f.stands_for.maybe_then_personal_opt(card.f.number)),
    )
  },
)

///|
test "what may be absent and is somebody's or secret can be written, emptied and taken from another row" {
  @debug.assert_eq(@app.check_all([cards]), [])
}
