// Why a row is held, for all that the other applications have no case of: somebody acting for another,
// a person who is erased, a column copied from above, a key that changes hands.

///|
priv enum Standing {
  Welcome
  Left
}

///|
impl @m.Choice for Standing with fn text(self) {
  match self {
    Welcome => "welcome"
    Left => "left"
  }
}

///|
impl @m.State for Standing with fn next(self) {
  match self {
    Welcome => [Left]
    Left => []
  }
}

///|
struct Reader {
  name : @m.Field[Reader, @m.Personal[String], @m.Mutable]
  strikes : @m.Field[Reader, Int64, @m.Derived]
  standing : @m.Field[Reader, Standing, @m.Staged]
}

///|
let gone : @m.Refusal = @m.refusal("gone", status=404)

///|
let not_now : @m.Refusal = @m.refusal("not_now", status=409)

///|
let barred : @m.Refusal = @m.refusal("barred", status=403)

///|
let short : @m.Type[String] = public_(@m.text(least=0, most=200))

///|
let reader_pen : @m.Pen[Reader] = @m.pen(@m.name("Reader"), c => {
  name: c.held_by_itself(
    c.mutable("name", @m.personal(@m.text(least=1, most=200))),
  ),
  strikes: c.derived("strikes", @m.int),
  standing: c.erases(c.state("standing", all=[Welcome, Left], born=[Welcome]), on=[
    Left,
  ]),
})

///|
let reader : @m.Entity[Reader] = reader_pen.entity()

///|
let readers : @m.Who[Reader] = @m.callers("readers", of=reader, live=me => {
  [
    (me[reader.f.standing].among([Welcome]), barred),
    (me[reader.f.strikes].less(@m.lit(3)), barred),
  ]
})

///|
struct Town {
  libraries : @m.Field[Town, Int64, @m.Derived]
}

///|
let town_pen : @m.Pen[Town] = @m.pen(
  @m.name("Town"),
  c => { libraries: c.derived("libraries", @m.int), },
  checks=t => {
    [@m.check(x => x[t.libraries].at_most(@m.lit(1000)), or_refuse=not_now)]
  },
)

///|
let town : @m.Entity[Town] = town_pen.entity()

///|
struct Library {
  town : @m.Field[Library, @m.Id[Town], @m.Link]
  most : @m.Field[Library, Int64, @m.Mutable]
  loans : @m.Field[Library, Int64, @m.Derived]
}

///|
let library_pen : @m.Pen[Library] = @m.pen(@m.name("Library"), c => {
  town: c.refers("town_id", town.name),
  most: c.mutable("most", @m.int),
  loans: c.derived("loans", @m.int),
})

///|
let library : @m.Entity[Library] = library_pen.entity()

///|
/// Who minds a library, for whom he acts.
struct Keeper {
  reader : @m.Field[Keeper, @m.Id[Reader], @m.Link]
  library : @m.Field[Keeper, @m.Id[Library], @m.Link]
  hired : @m.Field[Keeper, Bool, @m.Mutable]
}

///|
let keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  reader: c.refers("reader_id", reader.name),
  library: c.refers("library_id", library.name),
  hired: c.mutable("hired", @m.bool),
})

///|
let keeper : @m.Entity[Keeper] = keeper_pen.entity()

///|
let keepers : @m.Who[Keeper] = @m.acting(
  "keepers",
  of=keeper,
  through=keeper.f.reader,
  as_=readers,
  live=me => {
    [
      (me[keeper.f.hired], barred),
      (me[keeper.f.library.then(library.f.most)].more(@m.lit(0)), barred),
    ]
  },
)

///|
struct Loan {
  library : @m.Field[Loan, @m.Id[Library], @m.Link]
  reader : @m.Field[Loan, @m.Id[Reader], @m.Link]
  shelf : @m.Field[Loan, String, @m.Mutable]
  days : @m.Field[Loan, Int64, @m.Mutable]
  most : @m.Field[Loan, Int64, @m.Derived]
  due : @m.Field[Loan, @m.Time, @m.Mutable]
  slip : @m.Field[Loan, @m.Secret[String], @m.Fixed]
  note : @m.Field[Loan, @m.Personal[String], @m.Mutable]
}

///|
let loan_pen : @m.Pen[Loan] = @m.pen(
  @m.name("Loan"),
  c => {
    let to = c.refers("reader_id", reader.name)
    {
      library: c.refers("library_id", library.name, on_remove=RemoveToo),
      reader: to,
      shelf: c.mutable("shelf", short),
      days: c.mutable("days", @m.int),
      most: c.derived("most", @m.int),
      due: c.mutable("due", @m.time),
      slip: c.col("slip", @m.secret(short)),
      note: c.held_by(
        c.mutable("note", @m.personal(@m.text(least=0, most=200))),
        to,
      ),
    }
  },
  keys=l => [@m.key([l.library.col(), l.shelf.col()], or_refuse=not_now)],
  checks=l => [@m.check(x => x[l.days].at_most(x[l.most]), or_refuse=not_now)],
)

///|
let loan : @m.Entity[Loan] = loan_pen.entity()

///|
struct Strike {
  reader : @m.Field[Strike, @m.Id[Reader], @m.Link]
  about : @m.Field[Strike, @m.Personal[String], @m.Fixed]
}

///|
/// Kept with the loan it was given for; what is said in it is the reader's.
let strike_pen : @m.Pen[Strike] = @m.pen(@m.name("Strike"), c => {
  let to = c.refers("reader_id", reader.name)
  {
    reader: to,
    about: c.held_by(
      c.col("about", @m.personal(@m.text(least=0, most=200))),
      to,
    ),
  }
})

///|
let strike : @m.Entity[Strike] = strike_pen.entity()

///|
struct Lend {
  library : @m.Field[Lend, @m.Id[Library], @m.Told]
  reader : @m.Field[Lend, @m.Id[Reader], @m.Told]
  loans : @m.Appends[Lend, Loan]
}

///|
/// Only to somebody who still counts and has no strike.
let lend : @m.Interaction[Lend, Unit, Keeper] = @m.interaction(
  "Lend",
  who=keepers,
  outcome=@m.done(),
  i => {
    library: i.arg_id(
      "library_id",
      library.name,
      @m.mine((l, me) => l.id().equals(me[keeper.f.library])),
    ),
    reader: i.arg_id("reader_id", reader.name, @m.anyones()),
    loans: i.appends(loan),
  },
  decide=(ctx, args, i) => {
    [
      loan_pen.row(i.loans, [
        loan.f.library.to(args[i.library]),
        loan.f.reader.to(args[i.reader]),
        loan.f.shelf.to("a"),
        loan.f.days.to(1),
        loan.f.due.to(ctx.now()),
        loan.f.slip.to(@m.Secret::of("")),
        loan.f.note.to(@m.Personal::of("")),
      ]),
    ]
  },
)

///|
struct Leave {
  why : @m.Field[Leave, String, @m.Told]
}

///|
let leave : @m.Interaction[Leave, Unit, Reader] = @m.interaction(
  "Leave",
  who=readers,
  outcome=@m.done(),
  i => { why: i.arg("why", @m.text(least=0, most=200)), },
)

///|
fn leave_rules(_ : Leave, me : @m.Me[Leave, Reader]) -> Array[@m.Step[Leave]] {
  [
    @m.at(reader, _ => @m.by_id(me.id(), missing=@m.refuse(gone)), (r, _) => {
      @m.always(
        reader_pen.apply(
          r.moves(reader.f.standing, from=[Welcome], to=Left, or_refuse=not_now),
        ),
      )
    }),
  ]
}

///|
struct Strikes {
  loan : @m.Field[Strikes, @m.Id[Loan], @m.Told]
  other : @m.Field[Strikes, @m.Id[Library], @m.Told]
  about : @m.Field[Strikes, @m.Personal[String], @m.Told]
}

///|
/// The loan has to be of that library, and there is no strike against its reader yet.
let give_strike : @m.Interaction[Strikes, Unit, Keeper] = @m.interaction(
  "GiveStrike",
  who=keepers,
  outcome=@m.done(),
  i => {
    let other = i.arg_id(
      "library_id",
      library.name,
      @m.mine((l, me) => l.id().equals(me[keeper.f.library])),
    )
    {
      other,
      loan: i.arg_id(
        "loan_id",
        loan.name,
        @m.mine((l, me) => {
          l[loan.f.library].equals(me[keeper.f.library]) &
          readers.is_live(l[loan.f.reader]) &
          l
          .has(strike, s => s[strike.f.reader].equals(l[loan.f.reader]))
          .negate()
        }).fits(other, (l, o) => {
          l[loan.f.library].equals(o.id()) & o[library.f.most].more(@m.lit(0))
        }),
      ),
      about: i.arg("about", @m.personal(@m.text(least=0, most=200))),
    }
  },
)

///|
fn give_strike_rules(
  i : Strikes,
  _ : @m.Me[Strikes, Keeper],
) -> Array[@m.Step[Strikes]] {
  [
    @m.at(loan, e => @m.by_id(e[i.loan], missing=@m.refuse(gone)), (l, e) => {
      @m.always(
        strike_pen.births(_ => {
          [
            strike.f.reader.from(l[loan.f.reader]),
            strike.f.about.from(e[i.about]),
          ]
        }),
      )
    }),
  ]
}

///|
struct Tidy {
  library : @m.Field[Tidy, @m.Id[Library], @m.Told]
  shelf : @m.Field[Tidy, String, @m.Told]
}

///|
/// Everything goes to one shelf, and the library lends for longer.
let tidy : @m.Interaction[Tidy, Unit, Keeper] = @m.interaction(
  "Tidy",
  who=keepers,
  outcome=@m.done(),
  i => {
    library: i.arg_id(
      "library_id",
      library.name,
      @m.mine((l, me) => l.id().equals(me[keeper.f.library])),
    ),
    shelf: i.arg("shelf", @m.text(least=0, most=200)),
  },
)

///|
fn tidy_rules(i : Tidy, _ : @m.Me[Tidy, Keeper]) -> Array[@m.Step[Tidy]] {
  [
    @m.each(
      loan,
      within=loan.f.library,
      of=e => e[i.library],
      where_=(l, _) => l[loan.f.days].more(@m.lit(3)),
      through=loan_pen.rows_in_turn(loan.f.days.rising()),
      door=@m.still_open(why="the next tidying takes it"),
      (l, e) => @m.always(loan_pen.apply(l.set(loan.f.shelf, e[i.shelf]))),
    ),
    @m.at(library, e => @m.by_id(e[i.library]), (l, _) => {
      @m.always(library_pen.apply(l.set(library.f.most, @m.lit(30))))
    }),
  ]
}

///|
struct Close {
  library : @m.Field[Close, @m.Id[Library], @m.Told]
}

///|
let close : @m.Interaction[Close, Unit, Keeper] = @m.interaction(
  "Close",
  who=keepers,
  outcome=@m.done(),
  i => {
    library: i.arg_id(
      "library_id",
      library.name,
      @m.mine((l, me) => l.id().equals(me[keeper.f.library])),
    ),
  },
)

///|
fn close_rules(i : Close, _ : @m.Me[Close, Keeper]) -> Array[@m.Step[Close]] {
  [
    @m.at(library, e => @m.by_id(e[i.library], missing=@m.refuse(gone)), (l, _) => {
      @m.always(library_pen.apply(l.remove()))
    }),
  ]
}

///|
/// A library that lends nothing any more asks for nothing back.
let overdue : @m.Timer[Loan] = @m.timer("Overdue", of=loan, at=l => l.due, while_=l => {
  l[loan.f.library.then(library.f.most)].more(@m.lit(0))
})

///|
struct Browse {
  library : @m.Field[Browse, @m.Id[Library], @m.Way[Tie]]
}

///|
priv enum Tie {
  Minds
  AtTheDoor
}

///|
impl @m.Choice for Tie with fn text(self) {
  match self {
    Minds => "minds"
    AtTheDoor => "at_the_door"
  }
}

///|
/// Whoever minds it, or has the loan from the shelf at the door.
let browse : @m.Interaction[Browse, Unit, Reader] = @m.interaction(
  "Browse",
  who=readers,
  outcome=@m.done(),
  i => {
    library: i.arg_id(
      "library_id",
      library.name,
      @m.mine_by([
        (
          Minds,
          (l, me) => {
            l.has(keeper, k => {
              k[keeper.f.reader].equals(me.id()) &
              k[keeper.f.library].equals(l.id()) &
              k[keeper.f.hired]
            })
          },
        ),
        (
          AtTheDoor,
          (l, me) => {
            l.has(loan, x => {
              x[loan.f.library].equals(l.id()) &
              x[loan.f.shelf].equals(@m.lit("door")) &
              x[loan.f.reader].equals(me.id())
            })
          },
        ),
      ]),
    ),
  },
)

///|
struct Bring {
  slip : @m.Field[Bring, @m.Secret[String], @m.Told]
  loan : @m.Field[Bring, @m.Id[Loan], @m.Told]
  library : @m.Field[Bring, @m.Id[Library], @m.Found]
}

///|
/// Whoever has the slip that went with it.
let bring : @m.Interaction[Bring, Unit, @m.Anyone] = @m.interaction(
  "Bring",
  who=@m.anyone,
  outcome=@m.done(),
  i => {
    let slip = i.arg("slip", @m.secret(short))
    {
      slip,
      loan: i.arg_id(
        "loan_id",
        loan.name,
        @m.by_code(loan.f.slip, slip).on_its_own(why="any library takes it"),
      ),
      library: i.arg_row(
        "library_id",
        library.name,
        missing=gone,
        on_its_own="any library takes it",
      ),
    }
  },
  needs=(i, _) => {
    [
      @m.need(
        loan,
        e => @m.by_id(e[i.loan], missing=@m.refuse(gone)),
        (l, _) => l[loan.f.library.then(library.f.most)].more(@m.lit(0)),
        or_refuse=not_now,
      ),
    ]
  },
)

///|
let libraries : @m.Module = @m.module_(
  "libraries",
  [
    reader.part(),
    town.part(),
    library.part(),
    keeper.part(),
    loan.part(),
    strike.part(),
    lend.part(),
    leave.part(),
    give_strike.part(),
    tidy.part(),
    close.part(),
    browse.part(),
    bring.part(),
    overdue.part(),
  ],
  wires=w => {
    w.when_asked(close, close_rules)
    w.when_asked(tidy, tidy_rules)
    w.when_asked(give_strike, give_strike_rules)
    w.when_asked(leave, leave_rules)
    w.on(overdue.due(), [
      @m.at(loan, _ => @m.own_row(), (l, _) => {
        @m.always(
          loan_pen.apply(
            l.set(loan.f.days, l[loan.f.library.then(library.f.most)]),
          ),
        )
      }),
    ])
    w.compute(reader.f.strikes, @m.count(strike, by=strike.f.reader))
    w.compute(library.f.loans, @m.count(loan, by=loan.f.library))
    w.compute(town.f.libraries, @m.count(library, by=library.f.town))
    w.compute(loan.f.most, @m.lookup(loan.f.library.then(library.f.most)))
  },
)
