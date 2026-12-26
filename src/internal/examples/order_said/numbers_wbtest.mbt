// What is given the next number of its group, by rules of which nothing says who is first.

///|
priv struct Room {
  n : @m.Field[Room, Int64, @m.Fixed]
}

///|
let room : @m.Entity[Room] = @m.entity(@m.name("Room"), c => {
  n: c.col("n", @m.int),
})

///|
let page_name : @m.Name[Page] = @m.name("Page")

///|
priv struct Page {
  room : @m.Field[Page, @m.Id[Room], @m.Link]
  pinned : @m.Field[Page, @m.Id[Page]?, @m.Link]
  k : @m.Field[Page, Int64, @m.Fixed]
}

///|
let page : @m.Entity[Page] = @m.entity(
  page_name,
  c => {
    room: c.refers("room_id", room.name),
    pinned: c.refers_opt("pinned_id", page_name),
    k: c.col("k", @m.int),
  },
  keys=p => [@m.key([p.k.col()], or_refuse=bad_game)],
)

///|
priv struct Note {
  room : @m.Field[Note, @m.Id[Room], @m.Link]
  says : @m.Field[Note, Int64, @m.Fixed]
  no : @m.Field[Note, Int64, @m.Stamped]
}

///|
let note : @m.Entity[Note] = @m.entity(@m.name("Note"), c => {
  let room = c.refers("room_id", room.name)
  {
    room,
    says: c.col("says", @m.int),
    no: c.sequence("no", within=[room.col()]),
  }
})

///|
priv struct Puts {
  room : @m.Field[Puts, @m.Id[Room], @m.Told]
  rows : @m.Appends[Puts, Page]
}

///|
let put_ : @m.Interaction[Puts, Unit, @m.System] = @m.interaction(
  "Puts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    room: i.arg_id("room_id", room.name, @m.anyones()),
    rows: i.appends(page),
  },
  decide=(_, _, _) => [],
  does=(_, _) => [],
)

///|
/// What is told of the one rule that each page handed over causes.
fn of_pages(step : @m.Step[Page]) -> Array[String] {
  let m = @m.module_(
    "pages",
    [room.part(), page.part(), note.part(), put_.part()],
    wires=w => w.on(page.born(), [step]),
  )
  let out = []
  for rules in @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())])) {
    for layer in rules.layers() {
      for x, i in layer {
        for one in rules.alone(i) {
          out.push(one.text())
        }
        for j in layer[x:] {
          if rules.pair(i, j) is Some(one) {
            out.push(one.text())
          }
        }
      }
    }
  }
  out
}

///|
fn one_number(found : Array[String]) -> Unit raise {
  guard found is [one] && one.contains("meet in the next number Note.no") else {
    fail("they have to meet in the number, and it says \{found.join("; ")}")
  }
}

///|
/// Which of them gets the lesser number hangs on who is first. It is so as well where the number is given
/// because there is no row: the page is pinned to nobody, or no page has the number a hundred higher.
test "two that are given the next number in one room" {
  let makes = (e : @m.Event[Page, Page]) => {
    @m.apply(
      @m.born(note, _ => {
        [note.f.room.from(e[page.f.room]), note.f.says.from(e[page.f.k])]
      }),
    )
  }
  let own = of_pages(
    @m.at(page, _ => @m.own_row(), (_, e) => @m.always(makes(e))),
  )
  one_number(own)
  let nobody = of_pages(
    @m.at(page, e => @m.by_maybe(e[page.f.pinned], none=makes(e)), (_, _) => {
      @m.always(@m.skip(why="it is pinned"))
    }),
  )
  one_number(nobody)
  let missing = of_pages(
    @m.at(
      page,
      e => {
        @m.by_key(
          [page.f.k.matches(e[page.f.k] + @m.lit(100L))],
          missing=makes(e),
        )
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    ),
  )
  one_number(missing)
}
