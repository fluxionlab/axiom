// A note is of the one who wrote it, and he shares it with one other. Whose it is decides what is hidden, who has looked,
// and with whom it goes.

///|
priv struct Pal {
  nick : @m.Field[Pal, @m.Personal[String], @m.Fixed]
  there : @m.Field[Pal, Aboard, @m.Staged]
}

///|
let pal_pen : @m.Pen[Pal] = @m.pen(@m.name("Pal"), c => {
  nick: c.held_by_itself(c.col("nick", @m.personal(short))),
  there: c.erases(c.state("there", all=[On, Off], born=[On]), on=[Off]),
})

///|
let pal : @m.Entity[Pal] = pal_pen.entity()

///|
let pals : @m.Who[Pal] = @m.callers("pal", of=pal, live=p => {
  [(p[pal.f.there].among([On]), ashore_already)]
})

///|
priv struct Note {
  by : @m.Field[Note, @m.Id[Pal], @m.Link]
  to : @m.Field[Note, @m.Id[Pal], @m.Link]
  words : @m.Field[Note, @m.Personal[String], @m.Fixed]
  pin : @m.Field[Note, @m.Personal[@m.Secret[String]], @m.Fixed]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  let by = c.refers("by_id", pal.name)
  let to = c.refers("to_id", pal.name)
  let words = c.held_by(c.col("words", @m.on_record(short)), by)
  let pin = c.held_by(c.col("pin", @m.personal(@m.secret(short))), by)
  { by, to, words: c.shared_with(words, to), pin: c.shared_with(pin, to), }
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
let notes_shown : @m.Grant[Note] = @m.grant(
  "notes_shown",
  of=note,
  to=pals,
  allows=(_, _) => @m.lit(true),
  shows=n => [n.words.see(), n.pin.see()],
)

///|
priv struct Notes {
  words : @m.Field[Notes, @m.Personal[String], @m.Shown]
  pin : @m.Field[Notes, @m.Visible[@m.Personal[@m.Secret[String]]], @m.Shown]
}

///|
let notes : @m.Query[Notes] = @m.query(
  "notes",
  of=note,
  under=[notes_shown],
  at_most=10,
  q => {
    words: q.shows("words", note.f.words),
    pin: q.shows_if_visible("pin", note.f.pin),
  },
  order=(n, _, _) => @m.sorted([n.id().asc()]),
)

///|
priv struct Pal_goes {
  pal : @m.Field[Pal_goes, @m.Id[Pal], @m.Told]
}

///|
let pal_goes : @m.Interaction[Pal_goes, Unit, @m.System] = @m.interaction(
  "PalGoes",
  who=@m.system,
  outcome=@m.done(),
  i => { pal: i.arg_id("pal_id", pal.name, @m.anyones()), },
)

///|
async fn a_shared_note(store : @app.Store) -> Unit {
  let modules = [
    @m.module_(
      "notes",
      [pal.part(), note.part(), notes.part(), pal_goes.part()],
      wires=w => {
        w.when_asked(pal_goes, (i, _) => {
          [
            @m.at(pal, e => @m.by_id(e[i.pal]), (p, _) => {
              @m.always(
                pal_pen.apply(
                  p.moves(
                    pal.f.there,
                    from=[On],
                    to=Off,
                    or_refuse=ashore_already,
                  ),
                ),
              )
            }),
          ]
        })
      },
    ),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let a_pal = async fn(nick : String) {
    t.seed(pal, [
      @trial.holds(pal.f.nick, @m.Personal::of(nick)),
      @trial.holds(pal.f.there, On),
    ])
  }
  let (ann, bob, cat) = (a_pal("ann"), a_pal("bob"), a_pal("cat"))
  ignore(
    t.seed(note, [
      @trial.holds(note.f.by, ann),
      @trial.holds(note.f.to, bob),
      @trial.holds(note.f.words, @m.Personal::of("hello")),
      @trial.holds(note.f.pin, @m.Personal::of(@m.Secret::of("1234"))),
    ]),
  )
  let looks = async fn() {
    t.under().env.driver.query("SELECT \"id\" FROM \"_Access_\"", []).length()
  }
  // What he sees of it, and how often that he has looked is put on record.
  let sees = async fn(who : @m.Id[Pal]) {
    let before = looks()
    let page = t
      .app()
      .ask(notes, by=t.door().signed_in(pals, who, until=@m.at_ms(1000L)), [])
    let row = page.rows[0]
    let words = match row[notes.f.words] {
      Known(words) => words
      Erased => "erased"
    }
    let pin = match row[notes.f.pin] {
      Visible(Known(pin)) => pin.expose()
      Visible(Erased) => "erased"
      Hidden => "hidden"
    }
    "\{words}, \{pin}, on record \{looks() - before}"
  }
  let goes = async fn(who : @m.Id[Pal]) {
    ignore(
      t
      .app()
      .dispatch(pal_goes, by=t.door().system("the desk"), [
        pal_goes.f.pal.to(who),
      ]),
    )
  }
  let told = [sees(ann), sees(bob), sees(cat)]
  goes(bob)
  told.push(sees(ann))
  told.push(sees(cat))
  goes(ann)
  told.push(sees(cat))
  @debug.assert_eq(told, [
    // Hers, and shared with him: neither look is put on record, and both see the pin.
    "hello, 1234, on record 0", "hello, 1234, on record 0", "hello, hidden, on record 1",
    // He has gone with whom it was shared, and it is hers still.
     "hello, 1234, on record 0", "hello, hidden, on record 1",
    // She has gone, and it with her.
     "erased, hidden, on record 0",
  ])
  let kept = t.rows(note)[0]
  @debug.assert_eq(
    (kept[note.f.words] is Erased, kept[note.f.pin] is Erased),
    (true, true),
  )
  t.close()
}

///|
async test "whose a note is, and with whom it is shared" {
  a_shared_note(@app.sqlite(":memory:"))
}

///|
async test "whose a note is, and with whom it is shared, on PostgreSQL" {
  @bench.on_postgres("shared", async fn(url) {
    a_shared_note(@app.postgres(url))
  })
}
