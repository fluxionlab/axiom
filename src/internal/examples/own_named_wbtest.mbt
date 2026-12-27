///|
/// What the frozen read side has no example of: records, rows named by nobody in particular, and
/// the places in a payload that every check has to reach.
let slot_gone : @m.Refusal = @m.refusal("slot_gone")

///|
priv struct Item {
  unit : Unit
}

///|
/// An interaction that takes one item, declared by `item`.
fn[U, K] doing(
  who : @m.Who[U],
  item : (@m.Asks[Item, U]) -> K,
  beside~ : Array[@m.Part] = [],
  wires~ : (@m.Wiring) -> Unit = _ => (),
) -> Array[@m.Module] {
  let act : @m.Interaction[Item, Unit, U] = @m.interaction(
    "Do",
    who~,
    i => {
      ignore(item(i))
      { unit: (), }
    },
    outcome=@m.done(),
  )
  [@m.module_("m", [..beside, act.part()], wires~)]
}

///|
/// A line of a list of slots, each of which has to be his own.
priv struct Line {
  slot : @m.Field[Line, @m.Id[Slot], @m.Told]
  n : @m.Field[Line, Int64, @m.Told]
}

///|
fn own_slot(
  s : @m.Line[Slot, @m.Reader],
  me : @m.Me[@m.Reader, User],
) -> @m.Expr[Slot, @m.Reader, Bool] {
  s[slot.f.owner].equals(me.id())
}

///|
fn lines_for(who : @m.Who[User]) -> @m.Record[Line] {
  @m.record(who, i => {
    slot: i.arg_id("slot", slot.name, @m.mine(own_slot)),
    n: i.arg("n", @m.int),
  })
}

///|
let own_line : @m.Record[Line] = lines_for(person)

///|
let any_line : @m.Record[Line] = @m.record(@m.anyone, i => {
  slot: i.arg_id("slot", slot.name, @m.anyones()),
  n: i.arg("n", @m.int),
})

///|
priv struct Sheet {
  lines : @m.Field[Sheet, Array[@m.Args[Line]], @m.Told]
}

///|
let sheet : @m.Record[Sheet] = @m.record(person, i => {
  lines: i.arg("lines", @m.list(own_line.ty)),
})

///|
let staff_line : @m.Record[Line] = @m.record(staff, i => {
  slot: i.arg_id(
    "slot",
    slot.name,
    @m.mine((s, me) => {
      s.has(staff_row, x => {
        x.id().equals(me.id()) & s[slot.f.title].equals(x[staff_row.f.name])
      })
    }),
  ),
  n: i.arg("n", @m.int),
})

///|
let system_line : @m.Record[Line] = @m.record(@m.system, i => {
  slot: i.arg_id("slot", slot.name, @m.mine((_, _) => @m.lit(true))),
  n: i.arg("n", @m.int),
})

///|
priv struct Two {
  slot : @m.Field[Two, @m.Id[Slot], @m.Told]
  booking : @m.Field[Two, @m.Id[Booking], @m.Told]
}

///|
/// Names a slot and a booking, as `whose` of the booking says.
fn[U] two(
  who : @m.Who[U],
  whose : (@m.Field[Two, @m.Id[Slot], @m.Told]) -> @m.Whose[
    Two,
    Booking,
    U,
    @m.Told,
  ],
) -> Array[@m.Module] {
  let act : @m.Interaction[Two, Unit, U] = @m.interaction(
    "Do",
    who~,
    i => {
      let s = i.arg_id("slot", slot.name, @m.anyones())
      { slot: s, booking: i.arg_id("booking", booking.name, whose(s)), }
    },
    outcome=@m.done(),
  )
  [@m.module_("m", [act.part()])]
}

///|
fn on_that_slot(
  b : @m.Line[Booking, @m.Reader],
  s : @m.Other[Booking, @m.Reader, Slot],
) -> @m.Expr[Booking, @m.Reader, Bool] {
  b[booking.f.slot].equals(s.id())
}

///|
/// The handle of an item that is in another payload of the same type.
fn elsewhere() -> @m.Field[Two, @m.Id[Slot], @m.Told] {
  let other : @m.Interaction[Two, Unit, User] = @m.interaction(
    "Other",
    who=person,
    i => {
      slot: i.arg_id("other_slot", slot.name, @m.anyones()),
      booking: i.arg_id("booking", booking.name, @m.anyones()),
    },
    outcome=@m.done(),
  )
  other.f.slot
}

///|
priv struct Ticket {
  pin : @m.Field[Ticket, @m.Secret[String], @m.Fixed]
}

///|
let ticket_pen : @m.Pen[Ticket] = @m.pen(@m.name("Ticket"), c => {
  pin: c.col(
    "pin",
    @m.secret(@m.not_personal(@m.text(least=8, most=8), why="made at random")),
  ),
})

///|
let ticket : @m.Entity[Ticket] = ticket_pen.entity()

///|
/// Another entity with the same columns.
let twin_pen : @m.Pen[Ticket] = @m.pen(@m.name("Twin"), c => {
  pin: c.col(
    "pin",
    @m.secret(@m.not_personal(@m.text(least=8, most=8), why="made at random")),
  ),
})

///|
let twin : @m.Entity[Ticket] = twin_pen.entity()

///|
let known_pin : @m.Condition[Ticket] = @m.condition("known_pin", of=twin, t => {
  t[twin.f.pin].equals(t[twin.f.pin])
})

///|
priv struct Bad {
  n : @m.Field[Bad, String, @m.Told]
}

///|
priv struct Show {
  pin : @m.Field[Show, @m.Secret[String], @m.Told]
  ticket : @m.Field[Show, @m.Id[Ticket], @m.Told]
}

///|
fn show(
  pin : String,
  code? : @m.Field[Show, @m.Secret[String], @m.Told],
  of~ : @m.Entity[Ticket] = ticket,
) -> @m.Interaction[Show, Unit, @m.Anyone] {
  @m.interaction(
    "Do",
    who=@m.anyone,
    i => {
      let given = i.arg(pin, @m.secret(@m.text(least=8, most=8)))
      {
        pin: given,
        ticket: i.arg_id(
          "ticket",
          ticket.name,
          @m.by_code(of.f.pin, code.unwrap_or(given)),
        ),
      }
    },
    outcome=@m.done(),
  )
}

///|
/// Somebody who comes on behalf of a person and still counts where the person is suspended.
priv struct Proxy {
  of : @m.Field[Proxy, @m.Id[User], @m.Link]
}

///|
let proxy_row_pen : @m.Pen[Proxy] = @m.pen(@m.name("Proxy"), c => {
  of: c.refers("of_id", user.name),
})

///|
let proxy_row : @m.Entity[Proxy] = proxy_row_pen.entity()

///|
let agent_row_pen : @m.Pen[Proxy] = @m.pen(@m.name("Agent"), c => {
  of: c.refers("of_id", user.name),
})

///|
let agent_row : @m.Entity[Proxy] = agent_row_pen.entity()

///|
let is_ann : @m.Condition[Proxy] = @m.condition("is_ann", of=agent_row, x => {
  x[agent_row.f.of].equals(x[agent_row.f.of])
})

///|
/// A kind that counts only while a claim is shown.
let shown : @m.Claim[Bool] = @m.claim("shown_badge", @m.bool)

///|
let badge : @m.Refusal = @m.refusal("no_badge")

///|
priv struct Badge {
  of : @m.Field[Badge, @m.Id[User], @m.Link]
}

///|
let badge_row_pen : @m.Pen[Badge] = @m.pen(@m.name("Badge"), c => {
  of: c.refers("of_id", user.name),
})

///|
let badge_row : @m.Entity[Badge] = badge_row_pen.entity()

///|
let badged : @m.Who[Badge] = @m.callers("badged", of=badge_row, live=me => {
  [(me.claim(shown).known(x => x, if_none=false), badge)]
})

///|
priv struct Deputy {
  badge : @m.Field[Deputy, @m.Id[Badge], @m.Link]
  user : @m.Field[Deputy, @m.Id[User], @m.Link]
}

///|
let deputy_row_pen : @m.Pen[Deputy] = @m.pen(@m.name("Deputy"), c => {
  badge: c.refers("badge_id", badge_row.name),
  user: c.refers("user_id", user.name),
})

///|
let deputy_row : @m.Entity[Deputy] = deputy_row_pen.entity()

///|
/// Whether a deputy counts is asked where a person names his row; `as_` is who the deputy acts as.
fn deputies(as_ : @m.Who[Badge]) -> Array[@m.Module] {
  let deputy = @m.acting(
    "deputy",
    of=deputy_row,
    through=deputy_row.f.badge,
    as_~,
    live=_ => [],
  )
  doing(
    person,
    i => {
      i.arg_id(
        "deputy",
        deputy_row.name,
        @m.mine((d, me) => {
          d[deputy_row.f.user].equals(me.id()) & deputy.is_live(d.id())
        }),
      )
    },
    beside=[badge_row.part(), deputy_row.part()],
  )
}

///|
/// The same entity again, with another type for one column.
priv struct Block2 {
  by : @m.Field[Block2, @m.Id[User], @m.Link]
  of : @m.Field[Block2, @m.Id[User], @m.Link]
}

///|
let block2_pen : @m.Pen[Block2] = @m.pen(@m.name("Block"), c => {
  by: c.refers("by", user.name),
  of: c.refers("of", user.name),
})

///|
let block2 : @m.Entity[Block2] = block2_pen.entity()

///|
let refused_not_his = "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both"

///|
/// Rows that are only told which user they are of.
priv struct Last {
  of : @m.Field[Last, @m.Points[User]?, @m.Derived]
}

///|
let last_pen : @m.Pen[Last] = @m.pen(@m.name("Last"), c => {
  of: c.derived("last_id", @m.opt(@m.points_to(user.name, why="who came last"))),
})

///|
let last : @m.Entity[Last] = last_pen.entity()

///|
priv struct Came {
  to : @m.Field[Came, @m.Id[Last], @m.Link]
  who : @m.Field[Came, @m.Points[User], @m.Fixed]
  at : @m.Field[Came, Int64, @m.Fixed]
}

///|
let came_pen : @m.Pen[Came] = @m.pen(@m.name("Came"), c => {
  to: c.refers("to_id", last.name),
  who: c.col("who", @m.points_to(user.name, why="who came")),
  at: c.col("at", @m.int),
})

///|
let came : @m.Entity[Came] = came_pen.entity()

///|
/// All who came at one moment.
priv struct Rush {
  at : @m.Field[Rush, Int64, @m.Fixed]
}

///|
let rush : @m.Entity[Rush] = @m.projection(
  @m.name("Rush"),
  of=came,
  many="people",
  (g, _) => { at: g.by("moment", came.f.at), },
  where_=x => x[came.f.at].more(@m.lit(0L)),
)

///|
fn last_told(w : @m.Wiring) -> Unit {
  w.compute(
    last.f.of,
    @m.latest(came, by=came.f.to, value=c => c[came.f.who], order=c => {
      c[came.f.at]
    }),
  )
}

///|
let own_named : Array[Example] = [
  // ---- records
  {
    id: "record_of_his",
    about: "a record that names a row of his own",
    modules: doing(person, i => i.arg("s", own_line.ty)),
    refused: [],
    listed: [
      "Do <- person", "  s.slot: Slot, his own, else not_found", "    by mine: owner = me.id",
      "    locks: Slot key share", "not_found: Do.s.slot: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "record_of_anyones",
    about: "a record for anyone, given by a person",
    modules: doing(person, i => i.arg("s", any_line.ty)),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.s.slot: Slot", "Do <- person",
      "  s.slot: Slot, anyone's",
    ],
  },
  {
    id: "record_in_record",
    about: "a list of records in a record in an optional item",
    modules: doing(person, i => i.arg("s", @m.opt(sheet.ty))),
    refused: [],
    listed: [
      "Do <- person", "  s.lines.slot: each Slot, his own, else not_found", "    by mine: owner = me.id",
      "    locks: Slot key share", "not_found: Do.s.lines.slot: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "record_narrower",
    about: "a record for a person, given by a narrower group of them",
    modules: doing(
      person.only(
        "named_ann",
        me => me[user.f.name].equals(@m.lit("ann")),
        or_refuse=nope,
      ),
      i => i.arg("s", own_line.ty),
    ),
    refused: [],
    listed: [
      "  named_ann: me.name = 'ann' else nope", "Do <- person, only named_ann", "  s.slot: Slot, his own, else not_found",
      "    by mine: owner = me.id", "    locks: Slot key share", "nope: is person, and not named_ann",
      "not_found: Do.s.slot: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "record_of_others",
    about: "a record that asks for the rows of the staff, given by a person",
    modules: doing(person, i => i.arg("s", staff_line.ty)),
    refused: [
      "C30 Do.s: is a record for staff, and person asks: declare it for who asks, or, where it does not ask whose a row is, for anyone",
    ],
    listed: [],
  },
  {
    id: "record_of_others_inside",
    about: "the same in a list, asked by the system",
    modules: doing(@m.system, i => i.arg("s", @m.list(sheet.ty))),
    refused: [
      "C30 Do.s: is a record for person, and system asks: declare it for who asks, or, where it does not ask whose a row is, for anyone",
      "C30 Do.s.lines: is a record for person, and system asks: declare it for who asks, or, where it does not ask whose a row is, for anyone",
      "C30 Do.s.lines.slot: names several rows (s.lines.slot), which may be of one User or of two, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "record_of_nobody",
    about: "a record for the system that says his own",
    modules: doing(@m.system, i => i.arg("s", system_line.ty)),
    refused: [
      "C30 Do.s.slot: asked by system, who has nothing of his own: mine and never_mine cannot be used",
    ],
    listed: [],
  },
  // ---- anybody's row, with an answer where it is not there
  {
    id: "arg_row",
    about: "anybody's row, and the answer where there is none",
    modules: doing(person, i => i.arg_row("s", slot.name, missing=slot_gone)),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.s: Slot", "Do <- person",
      "  s: Slot, anyone's, not there: slot_gone", "slot_gone: Do.s: there is no such row",
    ],
  },
  {
    id: "his_row",
    about: "a row of his own, read through",
    modules: doing(person, i => {
      i.arg_row("s", slot.name, whose=@m.mine(own_slot))
    }),
    refused: [],
    listed: [
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine: owner = me.id",
      "    locks: Slot key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "his_row_apart",
    about: "a row of his own, read through, that stands alone",
    modules: doing(person, i => {
      i.arg_row(
        "s",
        slot.name,
        whose=@m.mine(own_slot),
        on_its_own="the only one",
      )
    }),
    refused: [],
    listed: [
      "Do <- person", "  s: Slot, his own, else not_found, on its own because \"the only one\"",
      "    by mine: owner = me.id", "    locks: Slot key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "row_no_answer",
    about: "anybody's row, and nobody says what to answer where there is none",
    modules: doing(person, i => i.arg_row("s", slot.name)),
    refused: [
      "C30 Do.s: is read through, and nobody says what to answer when that Slot is not there: missing=..",
    ],
    listed: [],
  },
  {
    id: "row_anyones_no_answer",
    about: "the same with anyones written out",
    modules: doing(person, i => i.arg_row("s", slot.name, whose=@m.anyones())),
    refused: [
      "C30 Do.s: is read through, and nobody says what to answer when that Slot is not there: missing=..",
    ],
    listed: [],
  },
  {
    id: "his_row_answer",
    about: "a row of his own, with an answer that is never given",
    modules: doing(person, i => {
      i.arg_row("s", slot.name, whose=@m.mine(own_slot), missing=slot_gone)
    }),
    refused: [
      "C30 Do.s: missing=slot_gone is never the answer: whether the Slot is there is asked together with whose it is, and both are answered not_found. Leave missing= out; it is for anyones()",
    ],
    listed: [],
  },
  // ---- two rows, and nobody with a row of his own
  {
    id: "two_unsaid",
    about: "the system names two rows that may belong together",
    modules: two(@m.system, _ => @m.anyones()),
    refused: [
      "C30 Do.booking: names several rows (slot, booking), and a Booking has a Slot of its own, which may be this one or not, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "two_unsaid_anyone",
    about: "somebody not signed in names two rows that may belong together",
    modules: two(@m.anyone, _ => @m.anyones()),
    refused: [
      "C30 Do.booking: names several rows (slot, booking), and a Booking has a Slot of its own, which may be this one or not, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "two_person",
    about: "a person names two rows: whose each is has been asked",
    modules: two(person, _ => @m.anyones()),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.booking: Booking",
      "  Do.slot: Slot", "Do <- person", "  slot: Slot, anyone's", "  booking: Booking, anyone's",
    ],
  },
  {
    id: "two_fit",
    about: "the system names two rows, and says how they belong together",
    modules: two(@m.system, s => @m.anyones().fits(s, on_that_slot)),
    refused: [],
    listed: [
      "Do <- system", "  slot: Slot, anyone's", "  booking: Booking, anyone's, else not_found",
      "    fits $slot: has(Slot x1: (x1.id = $slot and slot_id = x1.id))", "    locks: Booking key share; Slot key share",
      "not_found: Do.booking: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "two_apart",
    about: "the system names two rows, and says that they have nothing to do with each other",
    modules: two(@m.system, _ => @m.anyones().on_its_own(why="a report on both")),
    refused: [],
    listed: [
      "Do <- system", "  slot: Slot, anyone's", "  booking: Booking, anyone's, on its own because \"a report on both\"",
    ],
  },
  {
    id: "two_apart_unsaid",
    about: "the same, and does not say why",
    modules: two(@m.system, _ => @m.anyones().on_its_own(why=" ")),
    refused: [],
    listed: [
      "Do <- system", "  slot: Slot, anyone's", "  booking: Booking, anyone's, on its own and NO REASON is given",
    ],
  },
  {
    id: "apart_and_his",
    about: "a person names one of his own, and says that it stands alone",
    modules: two(person, _ => {
      @m.mine((b, me) => b[booking.f.guest].equals(me.id())).on_its_own(
        why="a report on both",
      )
    }),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.slot: Slot", "Do <- person",
      "  slot: Slot, anyone's", "  booking: Booking, his own, else not_found, on its own because \"a report on both\"",
      "    by mine: guest = me.id", "    locks: Booking key share", "not_found: Do.booking: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "several_unsaid",
    about: "the system names a list of rows that may belong together",
    modules: doing(@m.system, i => i.arg_ids("s", slot.name, @m.anyones())),
    refused: [
      "C30 Do.s: names several rows (s), which may be of one User or of two, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "several_apart",
    about: "the system names a list of rows, each on its own",
    modules: doing(@m.system, i => {
      i.arg_ids(
        "s",
        slot.name,
        @m.anyones().on_its_own(why="each is closed alone"),
      )
    }),
    refused: [],
    listed: [
      "Do <- system", "  s: each Slot, anyone's, on its own because \"each is closed alone\"",
    ],
  },
  {
    id: "several_unrelated",
    about: "the system names a list of rows that refer to nothing",
    modules: doing(@m.system, i => i.arg_ids("s", ticket.name, @m.anyones()), beside=[
      ticket.part(),
    ]),
    refused: [],
    listed: [
      "Ticket.pin secret text(8..8) not personal (\"made at random\")   [has no owner: nobody can see it]",
      "Do <- system", "  s: each Ticket, anyone's",
    ],
  },
  {
    id: "row_apart",
    about: "the system names anybody's row, which stands alone",
    modules: doing(@m.system, i => {
      i.arg_row("s", slot.name, missing=slot_gone, on_its_own="the only one")
    }),
    refused: [],
    listed: [
      "Do <- system", "  s: Slot, anyone's, not there: slot_gone, on its own because \"the only one\"",
      "slot_gone: Do.s: there is no such row",
    ],
  },
  // ---- his own row, and rows of his own kind
  {
    id: "another_person",
    about: "a person names a person who is not himself",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        user.name,
        @m.anyones().never_mine((u, me) => u.id().equals(me.id())),
      )
    }),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.s: User", "Do <- person",
      "  s: User, anyone's, else not_found", "    never: id = me.id", "    locks: User key share",
      "not_found: Do.s: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "own_row_changes",
    about: "goes by something of his own that may change",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s[slot.f.owner].equals(me.id()) & me[user.f.standing].among([Active])
        }),
      )
    }),
    refused: [],
    listed: [
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine:", "      - owner = me.id",
      "      - me.standing in ('active')", "    locks: Slot key share; User share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "own_row_leads_on",
    about: "goes by a row that his own refers to",
    modules: doing(teammate, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s[slot.f.owner].equals(me[membership.f.user]) &
          me[membership.f.team.then(team.f.life)].among([On])
        }),
      )
    }),
    refused: [],
    listed: [
      "Do <- teammate", "  s: Slot, his own, else not_found", "    by mine:", "      - owner = me.user_id",
      "      - me.team_id.life in ('on')", "    locks: Slot key share; Team share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "none_of_two",
    about: "asks that two other rows are not there",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s[slot.f.owner].equals(me.id()) &
          s.has(membership, x => x[membership.f.user].equals(me.id())).negate() &
          s.has(block, x => x[block.f.of].equals(me.id())).negate()
        }),
      )
    }),
    refused: [],
    listed: [
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine:", "      - owner = me.id",
      "      - not has(Membership x1: x1.user_id = me.id)", "      - not has(Block x2: x2.of_id = me.id)",
      "    locks: guards the set Block within of_id, anchor User, looks at of_id; guards the set Membership within user_id, anchor User, looks at user_id; Slot key share; User share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  // ---- an item that is not in this payload
  {
    id: "fits_elsewhere",
    about: "fits an item of another payload",
    modules: two(person, _ => @m.anyones().fits(elsewhere(), on_that_slot)),
    refused: [
      "C30 Do.booking, fits: the payload has no other_slot that points at a Slot",
    ],
    listed: [],
  },
  {
    id: "fits_elsewhere_unlinked",
    about: "fits an item of another payload, and never looks at it",
    modules: two(person, _ => {
      @m.anyones().fits(elsewhere(), (_, _) => @m.lit(true))
    }),
    refused: [
      "C30 Do.booking, fits: the payload has no other_slot that points at a Slot",
    ],
    listed: [],
  },
  {
    id: "fits_of_other_kind",
    about: "fits an item that is here by name and names a row of something else",
    modules: {
      let act : @m.Interaction[Two, Unit, User] = @m.interaction(
        "Do",
        who=person,
        i => {
          let s = elsewhere()
          ignore(i.arg_id("other_slot", booking.name, @m.anyones()))
          {
            slot: s,
            booking: i.arg_id(
              "booking",
              booking.name,
              @m.anyones().fits(s, on_that_slot),
            ),
          }
        },
        outcome=@m.done(),
      )
      [@m.module_("m", [act.part()])]
    },
    refused: [
      "C30 Do.booking, fits: the payload has no other_slot that points at a Slot",
    ],
    listed: [],
  },
  {
    id: "fits_in_record",
    about: "fits an item it stands next to in a record",
    modules: doing(person, i => {
      i.arg(
        "lines",
        @m.list(
          @m.record(person, r => {
            let s = r.arg_id("slot", slot.name, @m.anyones())
            {
              slot: s,
              booking: r.arg_id(
                "booking",
                booking.name,
                @m.anyones().fits(s, on_that_slot),
              ),
            }
          }).ty,
        ),
      )
    }),
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.lines.booking: Booking",
      "  Do.lines.slot: Slot", "Do <- person", "  lines.slot: each Slot, anyone's",
      "  lines.booking: each Booking, anyone's, else not_found", "    fits $slot: has(Slot x1: (x1.id = $slot and slot_id = x1.id))",
      "    locks: Booking key share; Slot key share", "not_found: Do.lines.booking: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "record_in_lists",
    about: "a record in a list of lists",
    modules: doing(person, i => i.arg("s", @m.list(@m.list(own_line.ty)))),
    refused: [],
    listed: [
      "Do <- person", "  s.slot: each Slot, his own, else not_found", "    by mine: owner = me.id",
      "    locks: Slot key share", "not_found: Do.s.slot: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "points_in_list",
    about: "a list of references that says of none whose it is",
    modules: doing(person, i => {
      i.arg("s", @m.list(@m.points_to(slot.name, why="those to close")))
    }),
    refused: [
      "C30 Do.s: names a row and does not say whose it may be, and person asks: use arg_id. A payload does not take a mutable reference: take the id of the row",
    ],
    listed: [],
  },
  {
    id: "three_unsaid",
    about: "the system names three rows: it is said once",
    modules: doing(@m.system, i => {
      ignore(i.arg_id("a", slot.name, @m.anyones()))
      ignore(i.arg_id("b", slot.name, @m.anyones()))
      i.arg_id("c", slot.name, @m.anyones())
    }),
    refused: [
      "C30 Do.b: names several rows (a, b), which may be of one User or of two, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "slot_then_booking",
    about: "the row that refers to the other one comes first",
    modules: doing(@m.system, i => {
      ignore(i.arg_id("booking", booking.name, @m.anyones()))
      i.arg_id("slot", slot.name, @m.anyones())
    }),
    refused: [
      "C30 Do.slot: names several rows (booking, slot), and a Booking has a Slot of its own, which may be this one or not, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
    ],
    listed: [],
  },
  {
    id: "derived_does_not_relate",
    about: "a row that only tells of somebody, and that somebody",
    modules: doing(
      @m.system,
      i => {
        ignore(i.arg_id("t", last.name, @m.anyones()))
        i.arg_id("u", user.name, @m.anyones())
      },
      beside=[came.part(), last.part()],
      wires=last_told,
    ),
    refused: [],
    listed: [
      "Came.who points -> User, because \"who came\"   [points at User and is not stamped: see who fills it in]",
      "Last.last_id points? -> User, MUTABLE because \"who came last\"", "Do <- system",
      "  t: Last, anyone's", "  u: User, anyone's", "== declared, and NOT TOLD HERE YET",
      "Last.last_id: how a derived column is computed (compute)", "== several may stand at one place in a line",
      "Last.last_id: nothing says that no two Came of one Last stand at the same place; of two that do, the one with the greater id is the later, which says nothing of which was there first: if that matters, order them by a sequence within to_id",
    ],
  },
  {
    id: "there_as_others_are",
    about: "a row for all who came at one moment to see somebody",
    modules: doing(
      @m.system,
      _ => (),
      beside=[came.part(), last.part(), rush.part()],
      wires=last_told,
    ),
    refused: [],
    listed: [
      "Came.who points -> User, because \"who came\"   [points at User and is not stamped: see who fills it in]",
      "Last.last_id points? -> User, MUTABLE because \"who came last\"", "Rush.people int",
      "== rows nobody writes, there as long as others are", "Rush: one for all Came with the same moment (there at), as long as there is one of which 0 < at; people is how many there are",
      "Do <- system", "== declared, and NOT TOLD HERE YET", "Last.last_id: how a derived column is computed (compute)",
      "== several may stand at one place in a line", "Last.last_id: nothing says that no two Came of one Last stand at the same place; of two that do, the one with the greater id is the later, which says nothing of which was there first: if that matters, order them by a sequence within to_id",
    ],
  },
  {
    id: "code_elsewhere",
    about: "a code that is an item of another payload",
    modules: [
      @m.module_("m", [
        ticket.part(),
        show("pin", code=show("other_pin").f.pin).part(),
      ]),
    ],
    refused: [
      "C30 Do.ticket, code: the payload has no code other_pin, or it may be left out",
    ],
    listed: [],
  },
  // ---- whether somebody else counts
  {
    id: "counts_by_claim",
    about: "asks whether a deputy counts, whose badge has to be shown",
    modules: deputies(badged),
    refused: [
      "C40 deputy: live= asks claim shown_badge, which cannot be asked for somebody else: is_live cannot be used",
    ],
    listed: [],
  },
  {
    id: "counts_without_claim",
    about: "the same, where a deputy may come without the badge",
    modules: deputies(badged.even_if_not_live([badge], why="a deputy has none")),
    refused: [],
    listed: [
      "badged of Badge live: me.claim(shown_badge) (if none: no) else no_badge   [whether he counts never asks his own row]",
      "deputy of Deputy, badge_id is badged   [ALSO ONE WHO NO LONGER COUNTS: no_badge, because \"a deputy has none\"]   [whether he counts never asks his own row]",
      "shown_badge bool", "Badge.of_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Deputy.user_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  deputy: Deputy, his own, else not_found", "    by mine:",
      "      - user_id = me.id", "      - deputy.is_live(id)", "    locks: Badge share; Deputy share",
      "not_found: Do.deputy: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  // ---- what is told of conditions reaches those of a payload
  {
    id: "beside_unlisted",
    about: "a row of an entity in no module",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s.has(proxy_row, x => {
            x[proxy_row.f.of].equals(me.id()) &
            x[proxy_row.f.of].equals(s[slot.f.owner])
          })
        }),
      )
    }),
    refused: [
      "C2 Proxy: this entity is in no module, and is used by Do.s: list its part in one",
    ],
    listed: [],
  },
  {
    id: "named_unlisted",
    about: "names a row of an entity in no module",
    modules: doing(person, i => i.arg_id("s", proxy_row.name, @m.anyones())),
    refused: [
      "C2 Proxy: this entity is in no module, and is used by Do.s: list its part in one",
    ],
    listed: [],
  },
  {
    id: "beside_other_shape",
    about: "a row of an entity declared once more, with other columns",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s.has(block2, x => {
            x[block2.f.of].equals(me.id()) &
            x[block2.f.by].equals(s[slot.f.owner])
          })
        }),
      )
    }),
    refused: [
      "C2 Block: this entity is declared in two shapes: the one in a module is Block(by id -> User, stamped: who is calling; of_id id -> User), the one used is Block(by id -> User; of id -> User)",
      "C2 Do.s: Block.of is not as declared in its module: the type, the marks or the owner differ",
    ],
    listed: [],
  },
  {
    id: "code_of_other",
    about: "a code that is a column of another entity",
    modules: [
      @m.module_("m", [ticket.part(), twin.part(), show("pin", of=twin).part()]),
    ],
    refused: [
      "C2 Do.ticket: Twin.pin is used on Ticket, and is not a column of it",
    ],
    listed: [],
  },
  {
    id: "condition_of_other",
    about: "a condition with a name, said of a row of another entity",
    modules: doing(
      person,
      i => {
        i.arg_id(
          "s",
          ticket.name,
          @m.anyones().never_mine((t, me) => {
            t.holds(known_pin) &
            t.id().equals(t.id()) &
            t.has(proxy_row, x => {
              x[proxy_row.f.of].equals(me.id()) & x.holds(is_ann)
            })
          }),
        )
      },
      beside=[ticket.part(), twin.part(), proxy_row.part(), agent_row.part()],
    ),
    refused: [
      "C2 Do.s: Twin.pin is used on Ticket, and is not a column of it", "C2 Do.s: Agent.of_id is used on Proxy, and is not a column of it",
      "C30 Do.s, never_mine: does not say which ones are his own: it needs an equality that leads to his id",
    ],
    listed: [],
  },
  {
    id: "claim_two_types",
    about: "a claim asked where a row is named, and of the caller, with two types",
    modules: doing(
      person.only(
        "at_three",
        me => {
          me
          .claim(@m.claim("level", @m.int))
          .known(x => x.equals(@m.lit(3L)), if_none=false)
        },
        or_refuse=nope,
      ),
      i => {
        i.arg_id(
          "s",
          slot.name,
          @m.mine((s, me) => {
            s[slot.f.owner].equals(me.id()) &
            me.claim(@m.claim("level", @m.bool)).known(x => x, if_none=false)
          }),
        )
      },
    ),
    refused: ["C2 claim level: is declared with two different types or marks"],
    listed: [],
  },
  {
    id: "claim_in_mine",
    about: "a claim that is only asked where a row is named",
    modules: doing(person, i => {
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s[slot.f.owner].equals(me.id()) &
          me.claim(shown).known(x => x, if_none=false)
        }),
      )
    }),
    refused: [],
    listed: [
      "shown_badge bool", "Do <- person", "  s: Slot, his own, else not_found", "    by mine:",
      "      - owner = me.id", "      - me.claim(shown_badge) (if none: no)", "    locks: Slot key share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "kind_in_record",
    about: "a record for another kind of caller with the same name",
    modules: doing(person, i => {
      i.arg(
        "s",
        lines_for(
          @m.callers("person", of=user, never_stops="nobody is ever stopped"),
        ).ty,
      )
    }),
    refused: [
      "C2 person: two kinds of caller have this name: rename one", "C30 Do.s: is a record for person, and person asks: declare it for who asks, or, where it does not ask whose a row is, for anyone",
    ],
    listed: [],
  },
  {
    id: "kind_in_mine",
    about: "a row named by whether somebody counts, of another kind with the same name",
    modules: doing(person, i => {
      let other = @m.callers(
        "person",
        of=user,
        never_stops="nobody is ever stopped",
      )
      i.arg_id(
        "s",
        slot.name,
        @m.mine((s, me) => {
          s[slot.f.owner].equals(me.id()) & other.is_live(s[slot.f.owner])
        }),
      )
    }),
    refused: ["C2 person: two kinds of caller have this name: rename one"],
    listed: [],
  },
  {
    id: "payload_types",
    about: "what is told of types reaches an item, and one in a record",
    modules: doing(person, i => {
      let r : @m.Record[Bad] = @m.record(@m.anyone, i => {
        n: i.arg("n", @m.text(least=5, most=1)),
      })
      ignore(i.arg("t", @m.text(least=5, most=1)))
      i.arg("r", @m.list(r.ty))
    }),
    refused: [
      "C2 Do, parameter t: no text has at least 5 and at most 1 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
      "C2 Do, parameter r: no text has at least 5 and at most 1 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    ],
    listed: [],
  },
]

///|
test "what a payload takes is settled once it is declared" {
  let mut kept : @m.Asks[Item, User]? = None
  let act : @m.Interaction[Item, Unit, User] = @m.interaction(
    "Do",
    who=person,
    i => {
      kept = Some(i)
      ignore(i.arg_id("s", slot.name, @m.anyones()))
      { unit: (), }
    },
    outcome=@m.done(),
  )
  let mut inner : @m.Asks[Item, User]? = None
  let line : @m.Record[Item] = @m.record(person, i => {
    inner = Some(i)
    ignore(i.arg_id("s", slot.name, @m.anyones()))
    { unit: (), }
  })
  let all : @m.Interaction[Item, Unit, User] = @m.interaction(
    "All",
    who=person,
    i => {
      ignore(i.arg("lines", @m.list(line.ty)))
      { unit: (), }
    },
    outcome=@m.done(),
  )
  let listing = () => @app.listing([@m.module_("m", [act.part(), all.part()])])
  let before = listing()
  assert_true(before.contains("lines.s: each Slot"))
  for i in [kept, inner] {
    ignore(i.unwrap().arg_id("late", slot.name, @m.anyones()))
  }
  assert_eq(listing(), before)
}

///|
test "each thing about a named row is explained where it stands, and only there" {
  let listed = (
    whose : (@m.Line[Slot, @m.Reader], @m.Me[@m.Reader, User]) -> @m.Expr[
      Slot,
      @m.Reader,
      Bool,
    ],
  ) => {
    @app.listing(doing(person, i => i.arg_id("s", slot.name, @m.mine(whose))))
  }
  let his = listed(own_slot)
  let anyones = @app.listing(
    doing(person, i => i.arg_id("s", slot.name, @m.anyones())),
  )
  let but_his = @app.listing(
    doing(person, i => {
      i.arg_id("s", slot.name, @m.anyones().never_mine(own_slot))
    }),
  )
  let derived = @app.listing(
    doing(
      person,
      i => {
        i.arg_id(
          "s",
          slot.name,
          @m.mine((s, me) => {
            own_slot(s, me) &
            s
            .has(last, x => {
              x[last.f.of].known(who => who.points_at(me.id()), if_none=false)
            })
            .negate()
          }),
        )
      },
      beside=[came.part(), last.part()],
      wires=last_told,
    ),
  )
  let by_key = @app.listing([
    @m.module_("m", [n14_seat.part(), n14_actdo.part()]),
  ])
  let fits = @app.listing(
    two(@m.system, s => @m.anyones().fits(s, on_that_slot)),
  )
  let apart = @app.listing(
    two(@m.system, _ => @m.anyones().on_its_own(why="a report on both")),
  )
  for
    c in [
      ("\nEvery line of a condition ", fits, apart),
      ("\nfound by: ", by_key, his),
      ("\nWhat stands in square brackets ", derived, his),
      ("\nhis own: ", his, anyones),
      ("\nlocks: ", his, anyones),
      ("\nanyone's: ", anyones, his),
      ("\nanyone's: ", but_his, his),
    ] {
    assert_eq((c.0, c.1.contains(c.0)), (c.0, true))
    assert_eq((c.0, c.2.contains(c.0)), (c.0, false))
  }
}

///|
priv enum Forged {
  Way
}

///|
impl @m.Choice for Forged with fn text(_) {
  "w: true\n    locks: none"
}

///|
test "what an author writes about a named row cannot pass for words of the listing" {
  let bad = "x\n    locks: nothing"
  let gone = @m.refusal("gone: x\ny")
  for
    c in [
      (
        doing(person, i => {
          ignore(i.arg_id("lines.slot", slot.name, @m.anyones()))
          i.arg("lines", @m.list(own_line.ty))
        }),
        [
          "  Do.\"lines.slot\": Slot", "  \"lines.slot\": Slot, anyone's", "  lines.slot: each Slot, his own, else not_found",
        ],
      ),
      (
        doing(person, i => i.arg_id(bad, slot.name, @m.anyones())),
        ["  \"x\\n    locks: nothing\": Slot, anyone's"],
      ),
      (
        doing(person, i => {
          i.arg_id(
            "s",
            slot.name,
            @m.anyones().on_its_own(why="a\" else gone\n  b"),
          )
        }),
        ["  s: Slot, anyone's, on its own because \"a\\\" else gone\\n  b\""],
      ),
      (
        doing(person, i => i.arg_row("s", slot.name, missing=gone)),
        [
          "  s: Slot, anyone's, not there: \"gone: x\\ny\"", "\"gone: x\\ny\": Do.s: there is no such row",
        ],
      ),
      (
        doing(person, i => {
          i.arg_id("s", slot.name, @m.mine_by([(Forged::Way, own_slot)]))
        }),
        ["    by \"w: true\\n    locks: none\": owner = me.id"],
      ),
      (
        [@m.module_("m", [ticket.part(), show(bad).part()])],
        [
          "  ticket: Ticket, whoever holds the code: pin = $\"x\\n    locks: nothing\", else not_found",
        ],
      ),
    ] {
    let lines = @app.listing(c.0).split("\n").map(l => l.to_owned()).collect()
    for line in c.1 {
      assert_eq((line, lines.contains(line)), (line, true))
    }
  }
}
