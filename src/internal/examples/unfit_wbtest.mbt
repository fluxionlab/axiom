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
let unfit : Array[Example] = [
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
  for modules in [key, labelled("fits"), recorded(1)] {
    @debug.assert_eq(@app.check_all([bookings, ..modules]), [])
  }
}
