// What the three applications have no use for.

///|
struct Pairing {
  slot : @m.Field[Pairing, @m.Id[Slot], @m.Link]
  a : @m.Field[Pairing, @m.Id[User], @m.Link]
  b : @m.Field[Pairing, @m.Id[User], @m.Link]
  no : @m.Field[Pairing, Int64, @m.Stamped]
  hint : @m.Field[Pairing, String, @m.Fixed]
  at : @m.Field[Pairing, @m.Time, @m.Mutable]
  games : @m.Field[Pairing, Int64, @m.Kept]
}

///|
let themselves : @m.Refusal = @m.refusal("nobody_plays_themselves", status=422)

///|
let paired : @m.Refusal = @m.refusal("already_paired", status=409)

///|
let too_late : @m.Refusal = @m.refusal("too_late", status=409)

///|
let not_paired : @m.Refusal = @m.refusal("pairing_not_found", status=404)

///|
let pairing_pen : @m.Pen[Pairing] = @m.pen(
  @m.name("Pairing"),
  c => {
    let slot = c.refers("slot_id", slot.name, on_remove=RemoveToo)
    {
      slot,
      a: c.refers("a", user.name),
      b: c.refers("b", user.name),
      no: c.sequence("no", within=[slot.col()]),
      hint: c.col("hint", public_(@m.text(least=0, most=200))),
      at: c.mutable("at", @m.time),
      games: c.kept("games", @m.int, starts=0),
    }
  },
  keys=p => {
    [
      @m.key(
        [p.slot.col(), p.hint.col()],
        replays=true,
        gives_back=[p.no.col()],
        or_refuse=paired,
      ),
      @m.pair_key(p.a, p.b, itself=RefusedAs(themselves), or_refuse=paired),
    ]
  },
  checks=p => {
    [@m.check(x => x[p.games].at_least(@m.lit(0)), or_refuse=too_late)]
  },
)

///|
let pairing : @m.Entity[Pairing] = pairing_pen.entity()

///|
/// The screen that shows who plays whom. The decision hands over no row of this kind, so a rule can take the one
/// that is there or make it without its being said who is first.
struct Board {
  slot : @m.Field[Board, @m.Id[Slot], @m.Link]
  screen : @m.Field[Board, String, @m.Fixed]
  a : @m.Field[Board, @m.Id[User], @m.Link]
  b : @m.Field[Board, @m.Id[User], @m.Link]
  no : @m.Field[Board, Int64, @m.Stamped]
  at : @m.Field[Board, @m.Time, @m.Mutable]
}

///|
let board_pen : @m.Pen[Board] = @m.pen(
  @m.name("Board"),
  c => {
    let slot = c.refers("slot_id", slot.name, on_remove=RemoveToo)
    {
      slot,
      screen: c.col("screen", public_(@m.text(least=0, most=20))),
      a: c.refers("a", user.name),
      b: c.refers("b", user.name),
      no: c.sequence("no", within=[slot.col()]),
      at: c.mutable("at", @m.time),
    }
  },
  keys=b => {
    [
      @m.key(
        [b.slot.col(), b.screen.col()],
        replays=true,
        gives_back=[b.no.col()],
        or_refuse=paired,
      ),
      @m.pair_key(b.a, b.b, itself=RefusedAs(themselves), or_refuse=paired),
    ]
  },
)

///|
let board : @m.Entity[Board] = board_pen.entity()

///|
let hint_key : @m.DigestKey = @m.digest_key("hints")

///|
let most_games : @m.Setting[Int64] = @m.setting("most_games", @m.int)

///|
struct Leg {
  minutes : @m.Field[Leg, Int64, @m.Told]
}

///|
let leg : @m.Record[Leg] = @m.record(
  @m.anyone,
  i => { minutes: i.arg("minutes", @m.int), },
  checks=l => [@m.check(x => x[l.minutes].more(@m.lit(0)), or_refuse=too_late)],
)

///|
struct Pair {
  slot : @m.Field[Pair, @m.Id[Slot], @m.Told]
  other : @m.Field[Pair, @m.Id[User], @m.Told]
  hint : @m.Field[Pair, @m.Personal[String], @m.Told]
  screen : @m.Field[Pair, String, @m.Told]
  leg : @m.Field[Pair, @m.Args[Leg], @m.Told]
  slots : @m.Protects[Pair, Slot]
  held : @m.Protects[Pair, Booking]
  others : @m.ProtectsSet[Pair, Pairing, Slot]
  pairings : @m.Appends[Pair, Pairing]
  hints : @m.Digests[Pair]
  too_late : @m.Refuses[Pair]
}

///|
/// What the decision does, for the tests to set.
priv enum Doing {
  AsItShould
  ReadsMore
  GivesTwice
  GivesTooLong
}

///|
let doing : Ref[Doing] = { val: AsItShould, }

///|
/// With somebody else, unless there are too many pairings already.
let pair : @m.Interaction[Pair, @m.OrNumber[SlotState], User] = @m.interaction(
  "Pair",
  who=me,
  outcome=slot.outcome_or_number(s => s.state),
  i => {
    slot: i.arg_id("slot_id", slot.name, @m.anyones(), seen=true),
    other: i.arg_id("other", user.name, @m.anyones()),
    hint: i.arg("hint", @m.personal(@m.text(least=1, most=20))),
    screen: i.arg("screen", @m.text(least=0, most=20), only_noted=true),
    leg: i.arg("leg", leg.ty),
    slots: i.protects(slot, s => [s.capacity.as_read(why="it never grows")]),
    held: i.protects(
      booking,
      b => [b.state.col()],
      by=b => [b.guest.col(), b.slot.col()],
      while_=b => b.state.in_([Held]),
    ),
    others: i.protects_set(
      pairing,
      within=p => p.slot,
      where_=(p, _) => p[pairing.f.games].less(@m.lit(3)),
      may_leave_out=p => [p.a.col()],
      order_by=p => [p.at.falling()],
      p => [p.hint.col()],
    ),
    pairings: i.appends(pairing),
    hints: i.digests(hint_key),
    too_late: i.refuses(too_late),
  },
  needs=(i, _) => {
    [
      @m.need(
        slot,
        e => @m.by_id(e[i.slot], missing=@m.refuse(no_slot)),
        (s, _) => s[slot.f.capacity].less(most_games.now()),
        or_refuse=too_late,
        as_read="only closing it matters",
      ),
    ]
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.slots, args[i.slot]) is Some(on) else {
      raise ctx.refuse(i.too_late)
    }
    let held = ctx.one_by(i.held, [
      booking.f.slot.equal_to(args[i.slot]),
      booking.f.guest.equal_to(ctx.me()),
    ])
    let others = ctx.all(
      i.others,
      args[i.slot],
      except=@m.without(pairing.f.a, args[i.other]),
    )
    if held is None ||
      others.length().to_int64() >= on[slot.f.capacity] ||
      others.length().to_int64() >= ctx.setting(most_games) {
      raise ctx.refuse(i.too_late)
    }
    if doing.val is ReadsMore {
      ignore(on[slot.f.title])
    }
    let hint = ctx.digest(i.hints, args[i.hint])
    let cells = [
      pairing.f.slot.to(args[i.slot]),
      pairing.f.a.to(ctx.me()),
      pairing.f.b.to(args[i.other]),
      pairing.f.hint.to(
        if doing.val is GivesTooLong {
          hint.repeat(300)
        } else {
          hint
        },
      ),
      pairing.f.at.to(ctx.now()),
    ]
    if doing.val is GivesTwice {
      cells.push(pairing.f.at.to(ctx.received()))
    }
    let row = pairing_pen.numbered(ctx, i.pairings, cells)
    [row.row()]
  },
)

///|
fn pair_rules(i : Pair, me : @m.Me[Pair, User]) -> Array[@m.Step[Pair]] {
  [
    @m.at(
      board,
      e => {
        board_pen.or_born(
          [board.f.slot.matches(e[i.slot]), board.f.screen.matches(e[i.screen])],
          [
            board.f.a.from(me.id()),
            board.f.b.from(e[i.other]),
            board.f.at.from(e.now()),
          ],
        )
      },
      (p, _) => {
        @m.when(p.newborn(), @m.skip()).otherwise(
          board_pen.apply(p.set(board.f.at, p.received())),
        )
      },
    ),
    @m.at(
      booking,
      e => {
        @m.by_key_while(
          [booking.f.slot.matches(e[i.slot]), booking.f.guest.matches(me.id())],
          booking.f.state.in_([Held]),
          missing=@m.refuse(no_booking),
        )
      },
      (b, _) => @m.always(booking_pen.apply(b.remove())),
    ),
  ]
}

///|
let pairings : @m.Module = @m.module_(
  "pairings",
  [pairing.part(), board.part(), pair.part(), most_games.part()],
  wires=w => w.when_asked(pair, pair_rules),
)
