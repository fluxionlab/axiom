// What another system reports with something personal in it, of whom it knows only the number: he is the one with this
// number now, not one who had it before.

///|
priv enum Aboard {
  On
  Off
}

///|
impl @m.Choice for Aboard with fn text(self) {
  match self {
    On => "on"
    Off => "off"
  }
}

///|
impl @m.State for Aboard with fn next(self) {
  match self {
    On => [Off]
    Off => []
  }
}

///|
priv struct Guest {
  cabin : @m.Field[Guest, Int64, @m.Fixed]
  name : @m.Field[Guest, @m.Personal[String], @m.Mutable]
  aboard : @m.Field[Guest, Aboard, @m.Staged]
}

///|
let cabin_taken : @m.Refusal = @m.refusal("cabin_taken")

///|
let ashore_already : @m.Refusal = @m.refusal("ashore_already")

///|
let guest_pen : @m.Pen[Guest] = @m.pen(
  @m.name("Guest"),
  c => {
    cabin: c.col("cabin", @m.int),
    name: c.held_by_itself(c.mutable("name", @m.personal(short))),
    aboard: c.erases(c.state("aboard", all=[On, Off], born=[On]), on=[Off]),
  },
  keys=g => {
    [@m.key([g.cabin.col()], while_=g.aboard.in_([On]), or_refuse=cabin_taken)]
  },
)

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
priv struct Overheard {
  digests : @m.Digests[Overheard]
  nr : @m.Field[Overheard, Int64, @m.Told]
  cabin : @m.Field[Overheard, Int64, @m.Told]
  words : @m.Field[Overheard, @m.Personal[String], @m.Told]
}

///|
let overheard : @m.Interaction[Overheard, Unit, @m.System] = @m.interaction(
  "Overheard",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let cabin = i.arg("cabin", @m.int)
    {
      digests: i.digests(@m.digest_key("told")),
      nr: i.arg("nr", @m.int),
      cabin,
      words: i.held_by_one(
        i.arg("words", @m.personal(short)),
        guest,
        by=g => [g.cabin.told_by(cabin)],
        while_=g => g.aboard.in_([On]),
      ),
    }
  },
  once=@m.reported(i => [i.nr.col()]),
)

///|
priv struct Goes_ashore {
  guest : @m.Field[Goes_ashore, @m.Id[Guest], @m.Told]
}

///|
let goes_ashore : @m.Interaction[Goes_ashore, Unit, @m.System] = @m.interaction(
  "GoesAshore",
  who=@m.system,
  outcome=@m.done(),
  i => { guest: i.arg_id("guest_id", guest.name, @m.anyones()), },
)

///|
async fn what_is_kept(store : @app.Store) -> Unit {
  let modules = [
    @m.module_(
      "guests",
      [
        guest.part(),
        overheard.part(),
        goes_ashore.part(),
        @m.unfinished_goes_to(@m.system).part(),
      ],
      wires=w => {
        w.when_asked(goes_ashore, (i, _) => {
          [
            @m.at(guest, e => @m.by_id(e[i.guest]), (g, _) => {
              @m.always(
                guest_pen.apply(
                  g.moves(
                    guest.f.aboard,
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
  let by = t.door().system("the deck")
  let comes = async fn(name : String) {
    t.seed(guest, [
      @trial.holds(guest.f.cabin, 7L),
      @trial.holds(guest.f.name, @m.Personal::of(name)),
      @trial.holds(guest.f.aboard, On),
    ])
  }
  let hears = async fn(nr : Int64) {
    ignore(
      t
      .app()
      .dispatch(overheard, by~, [
        overheard.f.nr.to(nr),
        overheard.f.cabin.to(7L),
        overheard.f.words.to(@m.Personal::of("HEARD \{nr}")),
      ]),
    )
  }
  let leaves = async fn(id : @m.Id[Guest]) {
    ignore(t.app().dispatch(goes_ashore, by~, [goes_ashore.f.guest.to(id)]))
  }
  let kept = async fn() -> Array[Int32] {
    let out = []
    for nr in 1..<=3 {
      let rows = t.under().env.driver.query(
        "SELECT 1 FROM \{@names.kernel_table(Personal)} WHERE \"value\" LIKE '%HEARD \{nr}%'",
        [],
      )
      if rows is [_, ..] {
        out.push(nr)
      }
    }
    out
  }
  let ann = comes("Ann")
  hears(1L)
  @debug.assert_eq(kept(), [1])
  leaves(ann)
  @debug.assert_eq(kept(), [])
  // The cabin is another's now: what is heard is of him, though she has had the number too.
  let bob = comes("Bob")
  hears(2L)
  @debug.assert_eq(kept(), [2])
  leaves(bob)
  @debug.assert_eq(kept(), [])
  // It is nobody's now.
  hears(3L)
  @debug.assert_eq(kept(), [])
  t.close()
}

///|
async test "what is reported by a number is of whoever has it now" {
  what_is_kept(@app.sqlite(":memory:"))
}

///|
async test "what is reported by a number is of whoever has it now, on PostgreSQL" {
  @bench.on_postgres("by_number", async fn(url) {
    what_is_kept(@app.postgres(url))
  })
}
