// Many rows are handed over that are of somebody who was erased long ago, and each comes in behind a door. Whether
// it would come in as it will be kept is asked of the rows as they were when it came.

///|
struct Slots {
  state : @m.Field[Slots, Phase, @m.Staged]
}

///|
let slots_pen : @m.Pen[Slots] = @m.pen(@m.name("Slots"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let slots : @m.Entity[Slots] = slots_pen.entity()

///|
struct Memo {
  slots : @m.Field[Memo, @m.Id[Slots], @m.Link]
  folio : @m.Field[Memo, @m.Id[Folio], @m.Link]
  body : @m.Field[Memo, @m.Personal[String], @m.Fixed]
  state : @m.Field[Memo, Phase, @m.Staged]
}

///|
let memo_pen : @m.Pen[Memo] = @m.pen(@m.name("Memo"), c => {
  let on = c.refers("folio_id", folio.name)
  {
    slots: c.refers("slots_id", slots.name),
    folio: on,
    body: c.held_by(
      c.col("body", @m.personal(@m.text(least=1, most=200))),
      on.then(folio.f.owner),
    ),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  }
})

///|
let memo : @m.Entity[Memo] = memo_pen.entity()

///|
struct Begins {
  many : @m.Field[Begins, Int64, @m.Told]
  slots : @m.Appends[Begins, Slots]
  patrons : @m.Appends[Begins, Patron]
  folios : @m.Appends[Begins, Folio]
}

///|
let begins : @m.Interaction[Begins, Unit, @m.System] = @m.interaction(
  "Begins",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    slots: i.appends(slots),
    patrons: i.appends(patron),
    folios: i.appends(folio),
  },
  decide=(ctx, args, i) => {
    let out = [slots_pen.row(i.slots, [slots.f.state.born(Open)])]
    for _ in 0L..<args[i.many] {
      let p = patron_pen.numbered(ctx, i.patrons, [
        patron.f.name.to(@m.Personal::of("Bea")),
        patron.f.state.born(Open),
      ])
      out.append([p.row(), folio_pen.row(i.folios, [folio.f.owner.to(p.id())])])
    }
    out
  },
)

///|
struct Memos {
  slots : @m.Field[Memos, @m.Id[Slots], @m.Told]
  folios : @m.Field[Memos, Array[@m.Id[Folio]], @m.Told]
  all : @m.ProtectsSet[Memos, Memo, Slots]?
  rows : @m.Appends[Memos, Memo]
}

///|
/// `looks`: it goes by all memos there are, and is then gone through once before anything is held.
fn memos_so(
  name : String,
  looks : Bool,
) -> @m.Interaction[Memos, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      slots: i.arg_id("slots_id", slots.name, @m.anyones()),
      folios: i.arg_ids(
        "folio_ids",
        folio.name,
        @m.anyones().on_its_own(why="each memo is of whoever has its folio"),
      ),
      all: if looks {
        Some(
          i.protects_set(
            memo,
            within=x => x.slots,
            may_grow="these are the ones it adds",
            x => [x.folio.col()],
          ),
        )
      } else {
        None
      },
      rows: i.appends(memo),
    },
    decide=(ctx, args, i) => {
      if i.all is Some(all) {
        ignore(ctx.all(all, args[i.slots]))
      }
      args[i.folios].map(at => {
        memo_pen.row(i.rows, [
          memo.f.slots.to(args[i.slots]),
          memo.f.folio.to(at),
          memo.f.body.to(@m.Personal::of("a memo")),
          memo.f.state.born(Open),
        ])
      })
    },
  )
}

///|
let memos : @m.Interaction[Memos, Unit, @m.System] = memos_so("Memos", false)

///|
let looks_and_adds_memos : @m.Interaction[Memos, Unit, @m.System] = memos_so(
  "LooksAndAddsMemos", true,
)

///|
struct Closes {
  slots : @m.Field[Closes, @m.Id[Slots], @m.Told]
}

///|
let closes : @m.Interaction[Closes, Unit, @m.System] = @m.interaction(
  "Closes",
  who=@m.system,
  outcome=@m.done(),
  i => { slots: i.arg_id("slots_id", slots.name, @m.anyones()), },
)

///|
let memos_of_the_erased : @m.Module = memos_where(x => {
  x[memo.f.state].among([Open])
})

///|
/// A memo with nothing in it may come in where one with something may not.
let memos_with_something : @m.Module = memos_where(x => {
  x[memo.f.state].among([Open]) &
  x[memo.f.body].or_erased(@m.lit("nothing")).equals(@m.lit("a memo"))
})

///|
/// `among`: which of them end with their slots.
fn memos_where(
  among : (@m.Raw[Memo, Slots]) -> @m.Expr[Memo, Slots, Bool],
) -> @m.Module {
  @m.module_(
    "memos",
    [
      patron.part(),
      folio.part(),
      slots.part(),
      memo.part(),
      begins.part(),
      memos.part(),
      looks_and_adds_memos.part(),
      closes.part(),
      leaves.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(leaves, (i, _) => {
        [
          @m.at(
            patron,
            e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
            (x, _) => goes(patron_pen, x, patron.f.state, Done),
          ),
        ]
      })
      w.when_asked(closes, (i, _) => {
        [
          @m.at(
            slots,
            e => @m.by_id(e[i.slots], missing=@m.refuse(not_found)),
            (x, _) => goes(slots_pen, x, slots.f.state, Ended),
          ),
        ]
      })
      w.on(slots.f.state.enters(Ended), [
        @m.each(
          memo,
          within=memo.f.slots,
          of=e => e.id(),
          where_=(x, _) => among(x),
          door=@m.closed(
            (s, _) => s[slots.f.state].among([Ended]),
            or_refuse=over,
          ),
          (x, _) => goes(memo_pen, x, memo.f.state, Ended),
        ),
      ])
    },
  )
}

///|
async test "many are handed over that are of somebody erased before, behind a door" {
  handed_over(
    memos_of_the_erased, "memos, each of somebody erased before, behind a door",
    false,
  )
}

///|
/// The door is shut, and by what is given each would be too late. By what is kept of it, none is.
async test "many come too late by what is given, and none by what is kept" {
  handed_over(
    memos_with_something, "memos, each too late but for what is left of it", true,
  )
}

///|
async fn handed_over(module_ : @m.Module, what : String, shut : Bool) -> Unit {
  for one in [(memos, what), (looks_and_adds_memos, "\{what}, looked at first")] {
    handed_over_by(module_, one.0, one.1, shut)
  }
}

///|
async fn handed_over_by(
  module_ : @m.Module,
  by : @m.Interaction[Memos, Unit, @m.System],
  what : String,
  shut : Bool,
) -> Unit {
  on_both(under => Yard::open(under, module_, []), async fn(yard) {
    let system = yard.door.system("the yard")
    takes_the_same(
      yard,
      what,
      async fn(many) {
        let born = yard.does(begins, system, [begins.f.many.to(many.to_int64())]).born
        let of = (entity : String) => {
          born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
        }
        for id in of("Patron") {
          ignore(
            yard.does(leaves, system, [leaves.f.patron.to(@m.Id::parse(id))]),
          )
        }
        let at = of("Slots")[0]
        if shut {
          ignore(
            yard.does(closes, system, [closes.f.slots.to(@m.Id::parse(at))]),
          )
        }
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(by, system, [
              by.f.slots.to(@m.Id::parse(at)),
              by.f.folios.to(of("Folio").map(id => @m.Id::parse(id))),
            ]),
          )
        })
        guard yard.watched.under.query(
            "SELECT count(*) || ' with nothing in it' FROM \"Memo\" WHERE \"slots_id\" = '\{at}' AND \"body\" IS NULL",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("nothing is said")
        }
        (sent, says)
      },
      n => ["\{n} with nothing in it"],
    )
  })
}
