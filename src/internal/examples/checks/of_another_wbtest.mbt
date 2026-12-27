// The last of what was written of one is said to be of another.

///|
priv struct Warden {
  here : @m.Field[Warden, Glow, @m.Staged]
}

///|
let warden_pen : @m.Pen[Warden] = @m.pen(@m.name("Warden"), c => {
  here: c.state("here", all=[On, Off], born=[On]),
})

///|
let warden : @m.Entity[Warden] = warden_pen.entity()

///|
priv struct Guest {
  here : @m.Field[Guest, Glow, @m.Staged]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  here: c.state("here", all=[On, Off], born=[On]),
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
priv struct Lodge {
  warden : @m.Field[Lodge, @m.Id[Warden], @m.Link]
  last : @m.Field[Lodge, @m.Personal[String]?, @m.Derived]
}

///|
let lodge_pen : @m.Pen[Lodge] = @m.pen(@m.name("Lodge"), c => {
  let warden = c.refers("warden_id", warden.name)
  {
    warden,
    last: c.held_by(c.derived("last", @m.opt(@m.personal(few_words))), warden),
  }
})

///|
let lodge : @m.Entity[Lodge] = lodge_pen.entity()

///|
/// Written in the book of a lodge by `By`.
priv struct Quip[By] {
  lodge : @m.Field[Quip[By], @m.Id[Lodge], @m.Link]
  by : @m.Field[Quip[By], @m.Id[By], @m.Link]
  text : @m.Field[Quip[By], @m.Personal[String], @m.Fixed]
  nr : @m.Field[Quip[By], Int64, @m.Fixed]
}

///|
priv struct Quips[By] {
  lodge : @m.Field[Quips[By], @m.Id[Lodge], @m.Told]
  by : @m.Field[Quips[By], @m.Id[By], @m.Told]
  text : @m.Field[Quips[By], @m.Personal[String], @m.Told]
}

///|
/// `of_warden`: what is written is of the warden, whoever has. `greets`: whoever writes looks for him too.
fn[By] book(
  by : @m.Entity[By],
  of_warden~ : Bool = false,
  greets~ : Bool = false,
) -> Array[@m.Module] {
  let quip_pen : @m.Pen[Quip[By]] = @m.pen(@m.name("Quip"), c => {
    let lodge_id = c.refers("lodge_id", lodge.name)
    let writer = c.refers("by_id", by.name)
    let text = c.col("text", @m.personal(few_words))
    {
      lodge: lodge_id,
      by: writer,
      text: if of_warden {
        c.held_by(text, lodge_id.then(lodge.f.warden))
      } else {
        c.held_by(text, writer)
      },
      nr: c.col("nr", @m.int),
    }
  })
  let quip : @m.Entity[Quip[By]] = quip_pen.entity()
  let quips : @m.Interaction[Quips[By], Unit, @m.System] = @m.interaction(
    "Quips",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let writer = i.arg_id(
        "by_id",
        by.name,
        @m.anyones().on_its_own(why="anybody may"),
      )
      {
        lodge: i.arg_id(
          "lodge_id",
          lodge.name,
          @m.anyones().on_its_own(why="anybody may"),
        ),
        by: writer,
        text: i.held_by(i.arg("text", @m.personal(few_words)), writer),
      }
    },
  )
  [
    @m.module_(
      "lodges",
      [warden.part(), guest.part(), lodge.part(), quip.part(), quips.part()],
      wires=w => {
        w.when_asked(quips, (i, _) => {
          [
            @m.at(lodge, e => @m.by_id(e[i.lodge]), (_, e) => {
              @m.always(
                quip_pen.births(_ => {
                  [
                    quip.f.lodge.from(e[i.lodge]),
                    quip.f.by.from(e[i.by]),
                    quip.f.text.from(e[i.text]),
                    quip.f.nr.from(@m.lit(1L)),
                  ]
                }),
              )
            }),
          ]
        })
        if greets {
          w.on(quip.born(), [
            @m.at(warden, e => @m.by_id(e[quip.f.lodge.then(lodge.f.warden)]), (
              w,
              _,
            ) => {
              @m.always(
                warden_pen.apply(
                  w.moves(
                    warden.f.here,
                    from=[On, Off],
                    to=On,
                    or_refuse=@m.refusal("out", status=409),
                  ),
                ),
              )
            }),
          ])
        }
        w.compute(
          lodge.f.last,
          @m.latest(quip, by=quip.f.lodge, value=r => r[quip.f.text], order=r => {
            r[quip.f.nr]
          }),
        )
      },
    ),
  ]
}

///|
let of_another : Array[Example] = [
  no(
    "of_another",
    "a guest writes, and it is said to be the warden's",
    book(guest),
    [
      "C18 Lodge.last: is said to be of Lodge.warden_id, a Warden, and is computed from what is of Quip.by_id, a Guest: whoever writes a Quip holds the one and not the other, so nothing of it could be written. Say with held_by(..) that it is of whom the Quip is of, or leave out what is personal with or_erased(..)",
    ],
  ),
  yes(
    "of_another_perhaps",
    "wardens write, and one of them may be the warden of the lodge",
    book(warden),
  ),
  yes(
    "of_another_greeted",
    "guests write, and the warden is looked for too",
    book(guest, greets=true),
  ),
  yes(
    "of_another_agreed",
    "guests write, and what they write is the warden's",
    book(guest, of_warden=true),
  ),
]
