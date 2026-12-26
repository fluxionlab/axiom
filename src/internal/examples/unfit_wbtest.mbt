// What is seen while something is declared, and no plan can hold.

///|
let no_mark : @m.Refusal = @m.refusal("no_mark", status=404)

///|
priv struct Mark {
  slot : @m.Field[Mark, @m.Id[Slot], @m.Link]
  label : @m.Field[Mark, String, @m.Fixed]
}

///|
let mark : @m.Entity[Mark] = @m.entity(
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
    @m.or_born(
      [mark.f.slot.matches(e.id()), mark.f.label.matches(@m.lit("new"))],
      [mark.f.label.to(label)],
    )
  })
}

///|
fn recorded(times : Int32) -> Array[@m.Module] {
  Array::makei(times, i => {
    let parts = if i == 0 { [mark.part()] } else { [] }
    @m.module_("m\{i}", parts, wires=w => w.each_dispatch(mark, _ => []))
  })
}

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
  let p : @m.Process[Slot, Seated] = @m.process(
    "Seating",
    of=slot,
    state=s => s.state,
    starts=[Open],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { seat: c.group("seat", seat), },
    completed=_ => [closed()],
    failed=[closed()],
    unknown=Closed,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="it is settled by hand"),
  )
  [@m.module_("s", [p.part()])]
}

///|
fn[V] closed() -> @m.Step[V] {
  @m.at(slot, _ => @m.own_row(), (s, _) => {
    @m.always(
      @m.apply(s.moves(slot.f.state, from=[Open], to=Closed, or_refuse=short)),
    )
  })
}

///|
let unfit : Array[Example] = [
  refused(
    "answer_checked_elsewhere",
    "a check of an answer that asks another row",
    seated((s, h) => h[s.paid].at_least(h[s.slot.then(slot.f.price)])),
    [
      "C60 Seating: a check of a group in its receipt goes through a reference to another row, and what is asked of an answer is asked of the answer alone: ask it in a rule, or take the check out of the group",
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
  refused(
    "two_records",
    "two functions that write the same record",
    recorded(2),
    ["C29 Mark: two functions make the record of every dispatch in it"],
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
  for modules in [key, labelled("fits"), recorded(1), answer] {
    @debug.assert_eq(@app.check_all([bookings, ..modules]), [])
  }
}
