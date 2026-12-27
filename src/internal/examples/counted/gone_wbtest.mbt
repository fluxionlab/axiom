// Rows that are gone by the time their turn comes, for one before them has taken them along. What a rule goes by
// is read, locked and drawn for all of them beforehand, when they are all still there. How many statements that
// takes does not go by how many there are, nor by how many of them have gone.

///|
struct Cellar {
  sum : @m.Field[Cellar, Int64, @m.Derived]
  last : @m.Field[Cellar, Int64?, @m.Derived]
  state : @m.Field[Cellar, Phase, @m.Staged]
}

///|
let cellar_pen : @m.Pen[Cellar] = @m.pen(@m.name("Cellar"), c => {
  sum: c.derived("sum", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let cellar : @m.Entity[Cellar] = cellar_pen.entity()

///|
/// What a crate hangs on.
struct Hook {
  told : @m.Field[Hook, Int64, @m.Mutable]
  weight : @m.Field[Hook, Int64, @m.Fixed]
}

///|
let hook_pen : @m.Pen[Hook] = @m.pen(@m.name("Hook"), c => {
  told: c.mutable("told", @m.int),
  weight: c.col("weight", @m.int),
})

///|
let hook : @m.Entity[Hook] = hook_pen.entity()

///|
struct Crate {
  cellar : @m.Field[Crate, @m.Id[Cellar], @m.Link]
  hook : @m.Field[Crate, @m.Id[Hook], @m.Link]
  /// It goes with the one it is in, and with the one it is tied to.
  inside : @m.Field[Crate, @m.Id[Crate]?, @m.Link]
  tied : @m.Field[Crate, @m.Id[Crate]?, @m.Link]
  nr : @m.Field[Crate, Int64, @m.Fixed]
  sort : @m.Field[Crate, Int64, @m.Fixed]
  /// The same as `sort`, and it may change.
  n : @m.Field[Crate, Int64, @m.Mutable]
  state : @m.Field[Crate, Phase, @m.Staged]
}

///|
let crate_name : @m.Name[Crate] = @m.name("Crate")

///|
let crate_pen : @m.Pen[Crate] = @m.pen(
  crate_name,
  c => {
    cellar: c.refers("cellar_id", cellar.name),
    hook: c.refers("hook_id", hook.name),
    inside: c.refers_opt("inside_id", crate_name, on_remove=@m.RemoveToo),
    tied: c.refers_opt("tied_id", crate_name, on_remove=@m.RemoveToo),
    nr: c.col("nr", @m.int),
    sort: c.col("sort", @m.int),
    n: c.mutable("n", @m.int),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  keys=c => [@m.key([c.cellar.col(), c.nr.col()], or_refuse=over)],
)

///|
let crate : @m.Entity[Crate] = crate_pen.entity()

///|
/// Numbered within the cellar.
struct Chit {
  cellar : @m.Field[Chit, @m.Id[Cellar], @m.Link]
  no : @m.Field[Chit, Int64, @m.Stamped]
  nr : @m.Field[Chit, Int64, @m.Fixed]
}

///|
let chit_pen : @m.Pen[Chit] = @m.pen(@m.name("Chit"), c => {
  let cellar = c.refers("cellar_id", cellar.name)
  {
    cellar,
    no: c.sequence("no", within=[cellar.col()]),
    nr: c.col("nr", @m.int),
  }
})

///|
let chit : @m.Entity[Chit] = chit_pen.entity()

///|
struct Stock {
  many : @m.Field[Stock, Int64, @m.Told]
  nested : @m.Field[Stock, Bool, @m.Told]
  cellars : @m.Appends[Stock, Cellar]
  hooks : @m.Appends[Stock, Hook]
  crates : @m.Appends[Stock, Crate]
}

///|
/// A cellar with so many times three crates: one, one that is in the first and tied to it where it is `nested`,
/// and one that is in none.
let stock : @m.Interaction[Stock, Unit, @m.System] = @m.interaction(
  "Stock",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    nested: i.arg("nested", @m.bool),
    cellars: i.appends(cellar),
    hooks: i.appends(hook),
    crates: i.appends(crate),
  },
  decide=(ctx, args, i) => {
    let at = cellar_pen.numbered(ctx, i.cellars, [cellar.f.state.born(Open)])
    let out = [at.row()]
    let f = crate.f
    for n in 0L..<args[i.many] {
      let mut first : @m.Id[Crate]? = None
      for sort in 0L..<3L {
        let h = hook_pen.numbered(ctx, i.hooks, [
          hook.f.told.to(0L),
          hook.f.weight.to(sort),
        ])
        let along = if sort == 1L && args[i.nested] { first } else { None }
        let x = crate_pen.numbered(ctx, i.crates, [
          f.cellar.to(at.id()),
          f.hook.to(h.id()),
          f.inside.to(along),
          f.tied.to(along),
          f.nr.to(3L * n + sort),
          f.sort.to(sort),
          f.n.to(sort),
          f.state.born(Open),
        ])
        if sort == 0L {
          first = Some(x.id())
        }
        out.append([h.row(), x.row()])
      }
    }
    out
  },
)

///|
struct Clears {
  cellar : @m.Field[Clears, @m.Id[Cellar], @m.Told]
}

///|
fn clears(name : String) -> @m.Interaction[Clears, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    cellar: i.arg_id("cellar_id", cellar.name, @m.anyones()),
  })
}

///|
/// Every crate is removed, one after the other.
let clears_all : @m.Interaction[Clears, Unit, @m.System] = clears("ClearsAll")

///|
/// The first of each three is removed, and for each of the others a chit is made.
let clears_first : @m.Interaction[Clears, Unit, @m.System] = clears(
  "ClearsFirst",
)

///|
/// The cellar is ended, behind which the door is shut, and so is every crate. Of each that has the first of its three removed, the hook told, and the crate with the
/// next number looked for: where that is not there, a chit is made.
let ends_all : @m.Interaction[Clears, Unit, @m.System] = clears("EndsAll")

///|
/// Of every crate but the first of each three it goes by the hook what is done: which way it goes, and
/// what is written.
let weighs_each : @m.Interaction[Clears, Unit, @m.System] = clears("WeighsEach")

///|
/// The same one after the other, and for one of the two a numbered chit is made.
let weighs_in_turn : @m.Interaction[Clears, Unit, @m.System] = clears(
  "WeighsInTurn",
)

///|
fn each_by_its_hook(i : Clears, in_turn : Bool) -> @m.Step[Clears] {
  let f = crate.f
  let weight = f.hook.then(hook.f.weight)
  @m.each(
    crate,
    within=f.cellar,
    of=e => e[i.cellar],
    where_=(x, _) => x[f.sort].at_least(@m.lit(1L)),
    through?=if in_turn {
      Some(chit_pen.rows_in_turn(by=[f.nr.rising()]))
    } else {
      None
    },
    door=@m.still_open(why="a cellar is filled once"),
    (x, e) => {
      @m.when(
        x[weight].at_least(@m.lit(2L)),
        crate_pen.apply(x.set(f.n, x[weight] + @m.lit(5L))),
      ).otherwise(
        if in_turn {
          chit_pen.births(_ => {
            [chit.f.cellar.from(e[i.cellar]), chit.f.nr.from(x[weight])]
          })
        } else {
          crate_pen.apply(x.set(f.n, x[weight]))
        },
      )
    },
  )
}

///|
/// Goes through the crates of the cellar in the order of their numbers.
fn each_crate(
  i : Clears,
  cases : (@m.Host[Crate, Clears], @m.Event[Crate, Clears]) -> @m.Cases[
    Crate,
    Clears,
  ],
  through~ : @m.Through[Crate] = crate_pen.rows_in_turn(by=[crate.f.nr.rising()]),
) -> @m.Step[Clears] {
  @m.each(
    crate,
    within=crate.f.cellar,
    of=e => e[i.cellar],
    where_=(x, _) => x[crate.f.state].among([Open]),
    through~,
    door=@m.still_open(why="a cellar is filled once"),
    cases,
  )
}

///|
let nested : @m.Module = @m.module_(
  "nested",
  [
    cellar.part(),
    hook.part(),
    crate.part(),
    chit.part(),
    stock.part(),
    clears_all.part(),
    clears_first.part(),
    ends_all.part(),
    weighs_each.part(),
    weighs_in_turn.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    let f = crate.f
    w.compute(cellar.f.sum, @m.sum(crate, by=f.cellar, value=x => x[f.n]))
    w.compute(
      cellar.f.last,
      @m.latest(crate, by=f.cellar, value=x => x[f.nr], order=x => x[f.nr]),
    )
    w.when_asked(clears_all, (i, _) => {
      [each_crate(i, (x, _) => @m.always(crate_pen.apply(x.remove())))]
    })
    w.when_asked(clears_first, (i, _) => {
      [
        // One that is removed takes others along, and each chit has the next number.
        each_crate(
          i,
          through=chit_pen.also_in_turn(
            crate_pen.rows_in_turn(by=[f.nr.rising()]),
          ),
          (x, e) => {
            @m.when(x[f.sort].equals(@m.lit(0L)), crate_pen.apply(x.remove())).otherwise(
              chit_pen.births(_ => {
                [chit.f.cellar.from(e[i.cellar]), chit.f.nr.from(x[f.nr])]
              }),
            )
          },
        ),
      ]
    })
    w.when_asked(weighs_each, (i, _) => [each_by_its_hook(i, false)])
    w.when_asked(weighs_in_turn, (i, _) => [each_by_its_hook(i, true)])
    w.when_asked(ends_all, (i, _) => {
      [
        @m.at(
          cellar,
          e => @m.by_id(e[i.cellar], missing=@m.refuse(not_found)),
          (h, _) => goes(cellar_pen, h, cellar.f.state, Ended),
        ),
      ]
    })
    w.on(cellar.f.state.enters(Ended), [
      @m.each(
        crate,
        within=f.cellar,
        of=e => e.id(),
        where_=(x, _) => x[f.state].among([Open]),
        through=crate_pen.rows_in_turn(by=[f.nr.rising()]),
        door=@m.closed(
          (e, _) => e[cellar.f.state].among([Ended]),
          or_refuse=over,
        ),
        (x, _) => goes(crate_pen, x, f.state, Ended),
      ),
    ])
    w.on(f.state.enters(Ended), [
      @m.at(
        crate,
        e => @m.by_id(e.id(), missing=@m.skip(why="it went along")),
        (x, e) => {
          crate_pen.in_turn(
            place=0,
            by=[e[f.nr].first_least()],
            @m.when(x[f.sort].equals(@m.lit(0L)), crate_pen.apply(x.remove())).otherwise(
              @m.skip(why="it stays"),
            ),
          )
        },
      ),
      @m.at(hook, e => @m.by_id(e[f.hook]), (h, e) => {
        // Several crates may hang on one hook: the last of them is what it was told of.
        hook_pen.in_turn(
          by=[e[f.nr].first_least()],
          crate_pen.in_turn(
            place=1,
            by=[e[f.nr].first_least()],
            @m.always(
              hook_pen.apply(h.set(hook.f.told, e.was(f.n) + @m.lit(1L))),
            ),
          ),
        )
      }),
      @m.at(
        crate,
        e => {
          @m.by_key(
            [f.cellar.matches(e[f.cellar]), f.nr.matches(e[f.nr] + @m.lit(1L))],
            missing=chit_pen.births(_ => {
              [chit.f.cellar.from(e[f.cellar]), chit.f.nr.from(e[f.nr])]
            }),
          )
        },
        // It looks for a crate, of which those before it may have taken one away, and makes a chit with a number.
        (_, _) => {
          chit_pen.in_turn(
            place=2,
            crate_pen.in_turn(place=2, @m.always(@m.skip(why="it is there"))),
          )
        },
      ),
    ])
  },
)

///|
test "nothing is wrong with crates in one another" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([nested.plan(cap)]).map(f => "\{f.check} \{f.at}: \{f.what}"),
    [],
  )
}

///|
/// What a cellar has come to: the crates that are left, what is computed of them, the hooks that were told, and
/// the chits with the greatest of their numbers.
async fn Yard::cellar(self : Yard, id : String) -> String {
  let crates = "FROM \"Crate\" WHERE \"cellar_id\" = c.\"id\""
  let chits = "FROM \"Chit\" WHERE \"cellar_id\" = c.\"id\""
  let sql = "SELECT 'crates ' || (SELECT count(*) \{crates}) || '; sum ' || \"sum\" || '; last ' || coalesce(\"last\", -1) || '; chits ' || (SELECT count(*) \{chits}) || ' up to ' || (SELECT coalesce(max(\"no\"), 0) \{chits}) || '; told ' || (SELECT count(*) FROM \"Hook\" WHERE \"told\" > 0) || ';' FROM \"Cellar\" c WHERE c.\"id\" = '\{id}'"
  guard self.watched.under.query(sql, []) is [row] &&
    row.get_at(0) is Some(Text(says)) else {
    fail("the cellar is gone")
  }
  says
}

///|
/// How many times three crates there are: what is written of them is to be in one statement, for a hundred and fifty too.
fn threes(many : Int32) -> Int32 {
  (many + 2) / 3
}

///|
/// The same where the second of each three goes along with the first and where it does not: for one, for twenty and
/// for a hundred and fifty it takes the same statements, and each time it comes to what it should. `gone` and `there`: what
/// it comes to, by how many.
async fn takes_the_same_gone(
  what : String,
  by : @m.Interaction[Clears, Unit, @m.System],
  gone : (Int32) -> String,
  there : (Int32) -> String,
) -> Unit {
  on_both(under => Yard::open(under, nested, []), async fn(yard) {
    let mut hooks = 0
    for along in [true, false] {
      takes_the_same(
        yard,
        "\{what}, \{if along { "a third gone along" } else { "each with its turn" }}",
        async fn(many) {
          let many = threes(many)
          let id = yard.does(stock, yard.door.system("the yard"), [
              stock.f.many.to(many.to_int64()),
              stock.f.nested.to(along),
            ]).born[0].id
          let sent = yard.watched.during(() => {
            ignore(
              yard.does(by, yard.door.system("the yard"), [
                by.f.cellar.to(@m.Id::parse(id)),
              ]),
            )
          })
          if by.name == ends_all.name {
            hooks += 3 * many
          }
          assert_true(yard.cellar(id).contains("told \{hooks};"))
          (sent, yard.cellar(id))
        },
        n => [if along { gone(threes(n)) } else { there(threes(n)) }],
      )
    }
  })
}

///|
/// The set is read when all are there. One that has gone has no turn, and nothing is read for it once more.
async test "all are removed one after the other, and some have gone along" {
  let nothing = "crates 0; sum 0; last -1; chits 0 up to 0;"
  takes_the_same_gone("cleared", clears_all, _ => nothing, _ => nothing)
}

///|
/// A number is drawn beforehand for each that could need one. Those that are left over go back, and the
/// numbers that are given have none missing among them.
async test "a number for each whose turn comes, and some have gone along" {
  takes_the_same_gone(
    "numbered chits",
    clears_first,
    n => "crates \{n}; sum \{2 * n}; last \{3 * n - 1}; chits \{n} up to \{n};",
    n => {
      "crates \{2 * n}; sum \{3 * n}; last \{3 * n - 1}; chits \{2 * n} up to \{2 * n};"
    },
  )
}

///|
/// What caused the rules of a layer has gone in that very layer: they still have what stood in it, their locks are
/// taken all at once, and whoever looks for it by its key does not find it. Nor has it come in through a door.
async test "rules whose cause has gone along with another" {
  takes_the_same_gone(
    "rules of what has gone",
    ends_all,
    n => {
      "crates \{n}; sum \{2 * n}; last \{3 * n - 1}; chits \{2 * n} up to \{2 * n};"
    },
    n => {
      "crates \{2 * n}; sum \{3 * n}; last \{3 * n - 1}; chits \{n} up to \{n};"
    },
  )
}

///|
/// One rule goes through a set, and what it does with each goes by the row that one points at.
async test "each of a set goes by what it points at" {
  let comes_to = (n : Int32, chits : Int32) => {
    "crates \{3 * n}; sum \{8 * n}; last \{3 * n - 1}; chits \{chits} up to \{chits};"
  }
  takes_the_same_gone(
    "each by what it points at",
    weighs_each,
    n => comes_to(n, 0),
    n => comes_to(n, 0),
  )
  takes_the_same_gone(
    "each by what it points at, in turn",
    weighs_in_turn,
    n => comes_to(n, n),
    n => comes_to(n, n),
  )
}
