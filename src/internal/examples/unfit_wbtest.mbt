// What is seen while something is declared, and no plan can hold.

///|
let no_mark : @m.Refusal = @m.refusal("no_mark", status=404)

///|
priv struct Mark {
  slot : @m.Field[Mark, @m.Id[Slot], @m.Link]
  label : @m.Field[Mark, String, @m.Fixed]
}

///|
let mark_pen : @m.Pen[Mark] = @m.pen(
  @m.name("Mark"),
  c => {
    slot: c.refers("slot_id", slot.name),
    label: c.col(
      "label",
      @m.not_personal(@m.text(least=1, most=5), why="one of a few words"),
    ),
  },
  keys=m => [@m.key([m.slot.col(), m.label.col()], or_refuse=no_mark)],
)

///|
let mark : @m.Entity[Mark] = mark_pen.entity()

///|
/// A rule on every new slot, about the mark `find` leads to.
fn marking(
  find : (@m.Event[Mark, Slot]) -> @m.Target[Mark, Slot],
) -> Array[@m.Module] {
  [
    @m.module_("m", [mark.part()], wires=w => {
      w.on(slot.born(), [
        @m.at(mark, find, (_, _) => @m.always(@m.skip(why="it is enough"))),
      ])
    }),
  ]
}

///|
fn labelled(label : String) -> Array[@m.Module] {
  marking(e => {
    mark_pen.or_born(
      [mark.f.slot.matches(e.id()), mark.f.label.matches(@m.lit("new"))],
      [mark.f.label.to(label)],
    )
  })
}

///|

///|
priv struct Seat {
  slot : @m.Field[Seat, @m.Id[Slot], @m.Link]
  paid : @m.Field[Seat, Int64, @m.Fixed]
}

///|
let short : @m.Refusal = @m.refusal("short", status=422)

///|
priv struct Seated {
  seat : @m.Placed[Seated, Seat, @m.Fixed]
}

///|
/// The other side answers with a group in which this holds.
fn seated(
  holds : (Seat, @m.Host[Seat, @m.Plain]) -> @m.Expr[Seat, @m.Plain, Bool],
) -> Array[@m.Module] {
  let seat : @m.Group[Seat] = @m.group(
    "Seat",
    c => { slot: c.refers("slot_id", slot.name), paid: c.col("paid", @m.int), },
    checks=s => [@m.check(h => holds(s, h), or_refuse=short)],
  )
  let p : @m.Process[Slot, Seated] = slot_pen.process(
    "Seating",
    state=s => s.state,
    starts=[Open],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { seat: c.group("seat", seat), },
    completed=(_, s, _) => closed(s),
    failed=(s, _) => closed(s),
    unknown=Closed,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="it is settled by hand"),
  )
  [@m.module_("s", [p.part()])]
}

///|
priv struct Taken {
  by : @m.Field[Taken, @m.Id[User], @m.Link]
}

///|
priv struct TakenBy {
  taken : @m.Placed[TakenBy, Taken, @m.Fixed]
}

///|
/// It answers who has taken it, and he is to be one who counts.
fn taken_by_one_who_counts() -> Array[@m.Module] {
  let taken : @m.Group[Taken] = @m.group(
    "Taken",
    c => { by: c.refers("by_id", user.name), },
    checks=t => [@m.check(h => person.is_live(h[t.by]), or_refuse=short)],
  )
  let p : @m.Process[Slot, TakenBy] = slot_pen.process(
    "Taking",
    state=s => s.state,
    starts=[Open],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { taken: c.group("taken", taken), },
    completed=(_, s, _) => closed(s),
    failed=(s, _) => closed(s),
    unknown=Closed,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="it is settled by hand"),
  )
  [@m.module_("t", [p.part()])]
}

///|
priv struct Row_ {
  slot : @m.Field[Row_, @m.Id[Slot], @m.Found]
  paid : @m.Field[Row_, Int64, @m.Told]
}

///|
priv struct Listed {
  rows : @m.Field[Listed, Array[@m.Args[Row_]], @m.Fixed]
}

///|
/// The same of a record.
fn listed_answer() -> Array[@m.Module] {
  let row : @m.Record[Row_] = @m.record(
    @m.anyone,
    i => {
      slot: i.arg_row("slot", slot.name, missing=short),
      paid: i.arg("paid", @m.int),
    },
    checks=r => {
      [
        @m.check(
          h => h[r.paid].at_least(h[r.slot.then(slot.f.price)]),
          or_refuse=short,
        ),
      ]
    },
  )
  let p : @m.Process[Slot, Listed] = slot_pen.process(
    "Listing",
    state=s => s.state,
    starts=[Open],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { rows: c.col("rows", @m.list(row.ty)), },
    completed=(_, s, _) => closed(s),
    failed=(s, _) => closed(s),
    unknown=Closed,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="it is settled by hand"),
  )
  [@m.module_("l", [p.part()])]
}

///|
fn[V] closed(s : @m.Host[Slot, V]) -> @m.Cases[Slot, V] {
  @m.always(
    slot_pen.apply(
      s.moves(slot.f.state, from=[Open], to=Closed, or_refuse=short),
    ),
  )
}

///|
/// One that names a row, and nothing in it is personal.
struct Spot {
  slot : @m.Field[Spot, @m.Id[Slot], @m.Link]
}

///|
let spot : @m.Group[Spot] = @m.group("Spot", c => {
  slot: c.refers("slot_id", slot.name),
})

///|
/// An entity that has one group and nothing else.
fn[P, K] with_group(
  place : (@m.Columns[Unit]) -> @m.Placed[Unit, P, K],
) -> Array[@m.Module] {
  let holder_pen : @m.Pen[Unit] = @m.pen(@m.name("Holder"), c => {
    ignore(place(c))
  })
  let holder : @m.Entity[Unit] = holder_pen.entity()
  [@m.module_("m", [holder.part()])]
}

///|
fn asking(items : (@m.Asks[Unit, @m.Anyone]) -> Unit) -> @m.Part {
  let act : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
    "Act",
    who=@m.anyone,
    items,
    outcome=@m.done(),
  )
  act.part()
}

///|
/// Rules for an interaction that no module holds.
fn given_elsewhere() -> Array[@m.Module] {
  let act : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
    "Act",
    who=@m.anyone,
    _ => (),
    outcome=@m.done(),
  )
  [@m.module_("m", [], wires=w => w.when_asked(act, (_, _) => []))]
}

///|
priv struct Lease {
  until : @m.Field[Lease, @m.Time, @m.Mutable]
}

///|
/// It says what is done once a lease has run out, and has the timer or has not.
fn leased(held : Bool) -> Array[@m.Module] {
  let lease : @m.Pen[Lease] = @m.pen(@m.name("Lease"), c => {
    until: c.mutable("until", @m.time),
  })
  let leases = lease.entity()
  let lapse = @m.timer("Lapse", of=leases, at=l => l.until, while_=_ => {
    @m.lit(true)
  })
  [
    @m.module_("m", [leases.part(), ..if held { [lapse.part()] } else { [] }], wires=w => {
      w.on(lapse.due(), [
        @m.at(leases, _ => @m.own_row(), (l, _) => {
          @m.always(lease.apply(l.remove()))
        }),
      ])
    }),
  ]
}

///|
/// A slot that is new gets its title, in the turn `turn` gives.
fn titled(
  turn : (@m.Cases[Slot, Slot], @m.Host[Slot, Slot], @m.Event[Slot, Slot]) -> @m.Cases[
    Slot,
    Slot,
  ],
) -> Array[@m.Module] {
  [
    @m.module_("m", [], wires=w => {
      w.on(slot.born(), [
        @m.at(slot, _ => @m.own_row(), (s, e) => {
          let cases = @m.always(
            slot_pen.apply(s.set(slot.f.title, @m.lit("new"))),
          )
          turn(cases, s, e)
        }),
      ])
    }),
  ]
}

///|
let unfit : Array[Example] = [
  refused(
    "turn_given_twice",
    "one pen gives a rule two turns",
    titled((cases, _, _) => {
      slot_pen.in_turn(place=2, slot_pen.in_turn(place=1, cases))
    }),
    [
      "C64 m: Slot born#1: the pen of Slot gives it a turn twice: only one can be meant",
    ],
  ),
  refused(
    "turn_by_its_row",
    "a turn that goes by the row the rule is about",
    titled((cases, s, _) => {
      slot_pen.in_turn(by=[s[slot.f.price].first_least()], cases)
    }),
    [
      "C2 m: Slot born#1: Slot.price is used where there is no row to read it of",
    ],
  ),
  refused(
    "due_nowhere",
    "rules for a timer that no module holds",
    leased(false),
    [
      "C1 Lapse: module m says what is done when it is due, and no module holds this timer: it would never be done. Put the timer among the parts of a module",
    ],
  ),
  refused(
    "answer_checked_elsewhere_in_record",
    "a check of a record in an answer that asks another row",
    listed_answer(),
    [
      "C60 Listing: a check of a group or a record in its receipt goes through a reference to another row, and what is asked of an answer is asked of the answer alone: ask it in a rule, or take the check out",
    ],
  ),
  refused(
    "answer_checked_elsewhere",
    "a check of an answer that asks another row",
    seated((s, h) => h[s.paid].at_least(h[s.slot.then(slot.f.price)])),
    [
      "C60 Seating: a check of a group or a record in its receipt goes through a reference to another row, and what is asked of an answer is asked of the answer alone: ask it in a rule, or take the check out",
    ],
  ),
  refused(
    "answer_checked_for_who_counts",
    "a check of an answer that asks whether somebody counts",
    taken_by_one_who_counts(),
    [
      "C60 Taking: a check of a group or a record in its receipt goes through a reference to another row, and what is asked of an answer is asked of the answer alone: ask it in a rule, or take the check out",
    ],
  ),
  refused(
    "given_elsewhere",
    "rules for an interaction the module does not hold",
    given_elsewhere(),
    [
      "C1 Act: module m gives it rules, and it is no part of that module: they would never be done. Give them with when_asked in the module that holds it",
    ],
  ),
  refused(
    "read_by_no_key",
    "a decision reads a row by columns that are not a key",
    [
      @m.module_("m", [
        mark.part(),
        asking(i => {
          ignore(i.protects(mark, m => [m.label.col()], by=m => [m.slot.col()]))
        }),
      ]),
    ],
    ["C2 Act: it reads a Mark by (slot_id), which is not one of its keys"],
  ),
  refused(
    "nothing_personal_in_group",
    "a group is somebody's, and nothing in it is personal",
    with_group(c => c.group("at", spot).held_by_itself()),
    ["C18 Holder.at: is said to be somebody's, and nothing in Spot is personal"],
  ),
  refused(
    "reference_that_changes",
    "a group that changes has a reference in it",
    with_group(c => c.mutable_group("at", spot)),
    [
      "C60 Holder.at: Spot.slot_id is a reference, and a reference never changes: place the group with group(..), or take the reference out of it",
    ],
  ),
  refused(
    "row_named_by_group",
    "a payload takes a group that names a row",
    [
      @m.module_("m", [
        asking(i => {
          let at : @m.Placed[Unit, Spot, @m.Told] = i.group("at", spot)
          ignore(at)
        }),
      ]),
    ],
    [
      "C60 Act.at: Spot.slot_id names a row, and a payload says whose that row has to be: take it out of the group and ask for it with arg_id(..) or arg_row(..)",
    ],
  ),
  refused(
    "not_for_a_group",
    "a group with a column that belongs to one entity",
    with_group(c => {
      c.group("at", @m.group("Tag", c => ignore(c.mutable("n", @m.int))))
    }),
    [
      "C60 Tag.n: a group holds plain columns and references, col(..) and refers(..): states, stamps, counted and computed columns belong to one entity, and whether a column may change is said where the group is placed, group(..) or mutable_group(..)",
    ],
  ),
  refused(
    "owner_inside_group",
    "a group that says itself whose it is",
    with_group(c => {
      c
      .group(
        "at",
        @m.group("Tag", c => {
          ignore(
            c.held_by_itself(
              c.col("text", @m.personal(@m.text(least=0, most=9))),
            ),
          )
        }),
      )
      .held_by_itself()
    }),
    [
      "C60 Tag.text: whose it is is said where the group is placed, group(..).held_by(..), and not in the group",
    ],
  ),
  refused(
    "no_such_key",
    "a row is looked for by columns that are not a key",
    marking(e => {
      @m.by_key([mark.f.slot.matches(e.id())], missing=@m.refuse(no_mark))
    }),
    [
      "C2 m: Slot born#1: a Mark is looked for by (slot_id), which is not one of its keys",
    ],
  ),
  refused(
    "does_not_fit",
    "a text that is too long for its column",
    labelled("far too long"),
    [
      "C3 m: Slot born#1: Mark.label is given a value that is not text of at most 5 characters",
    ],
  ),
]

///|
test "the same where nothing is wrong with it" {
  let key = marking(e => {
    @m.by_key(
      // The order they are told in makes no difference.
      [mark.f.label.matches(@m.lit("new")), mark.f.slot.matches(e.id())],
      missing=@m.refuse(no_mark),
    )
  })
  let answer = seated((s, h) => h[s.paid].at_least(@m.lit(1)))
  let turn = titled((cases, _, e) => {
    slot_pen.in_turn(place=1, by=[e[slot.f.price].first_greatest()], cases)
  })
  for modules in [key, labelled("fits"), answer, turn, leased(true)] {
    @debug.assert_eq(@app.check_all([bookings, ..modules]), [])
  }
}

///|
test "an answer is held to nothing but itself" {
  let mut n = 0
  for x in unfit {
    if x.id.has_prefix("answer_checked") {
      n += 1
      assert_eq(
        @app.check_all([bookings, ..x.modules]).map(f => "\{f}"),
        x.refused,
        msg=x.id,
      )
    }
  }
  assert_eq(n, 3)
}
