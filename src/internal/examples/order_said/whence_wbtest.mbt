// Where the number comes from that a new row has, and whether two conditions on it may be told apart by that. Every
// place it may come from has a line here. The engine goes by the same (`Guess::lasts` there and here).

///|
let no_tray : @m.Refusal = @m.refusal("no_tray", status=409)

///|
struct Tray {
  fix : @m.Field[Tray, Int64, @m.Fixed]
  most : @m.Field[Tray, Int64, @m.Mutable]
  all : @m.Field[Tray, Int64, @m.Derived]
  lid : @m.Field[Tray, Lid, @m.Staged]
}

///|
let tray_pen : @m.Pen[Tray] = @m.pen(@m.name("Tray"), c => {
  fix: c.col("fix", @m.int),
  most: c.mutable("most", @m.int),
  all: c.derived("all", @m.int),
  lid: c.state("lid", all=[Open, Shut], born=[Open]),
})

///|
let tray : @m.Entity[Tray] = tray_pen.entity()

///|
#derive(Eq)
priv enum Lid {
  Open
  Shut
}

///|
impl @m.Choice for Lid with fn text(self) {
  match self {
    Open => "open"
    Shut => "shut"
  }
}

///|
impl @m.State for Lid with fn next(self) {
  match self {
    Open => [Shut]
    Shut => []
  }
}

///|
struct Bean {
  tray : @m.Field[Bean, @m.Id[Tray], @m.Link]
  k : @m.Field[Bean, Int64, @m.Fixed]
  own : @m.Field[Bean, Int64, @m.Fixed]
  lid : @m.Field[Bean, Lid, @m.Staged]
  /// Looked up in the tray.
  lim : @m.Field[Bean, Int64, @m.Derived]
  cap : @m.Field[Bean, Int64, @m.Derived]
  n : @m.Field[Bean, Int64, @m.Mutable]
  /// Born with one, unless it is said otherwise.
  q : @m.Field[Bean, Int64, @m.Kept]
  m : @m.Field[Bean, Int64, @m.Mutable]
}

///|
let bean_pen : @m.Pen[Bean] = @m.pen(
  @m.name("Bean"),
  c => {
    tray: c.refers("tray_id", tray.name),
    k: c.col("k", @m.int),
    own: c.col("own", @m.int),
    lid: c.state("lid", all=[Open, Shut], born=[Open, Shut]),
    lim: c.derived("lim", @m.int),
    cap: c.derived("cap", @m.int),
    n: c.mutable("n", @m.int),
    q: c.kept("q", @m.int, starts=1),
    m: c.mutable("m", @m.int),
  },
  keys=c => [@m.key([c.tray.col(), c.k.col()], or_refuse=no_tray)],
)

///|
let bean : @m.Entity[Bean] = bean_pen.entity()

///|
struct Cook {
  rank : @m.Field[Cook, Int64, @m.Fixed]
  mood : @m.Field[Cook, Int64, @m.Mutable]
}

///|
let cook_row_pen : @m.Pen[Cook] = @m.pen(@m.name("Cook"), c => {
  rank: c.col("rank", @m.int),
  mood: c.mutable("mood", @m.int),
})

///|
let cook_row : @m.Entity[Cook] = cook_row_pen.entity()

///|
let cook : @m.Who[Cook] = @m.callers(
  "cook",
  of=cook_row,
  never_stops="for this example",
)

///|
let is_open : @m.Condition[Bean] = @m.condition("is_open", of=bean, x => {
  x[bean.f.lid].among([Open])
})

///|
let badge : @m.Claim[Bool] = @m.claim("badge", @m.bool)

///|
let usual : @m.Setting[Int64] = @m.setting("usual", @m.int)

///|
struct Sow {
  here : @m.Field[Sow, @m.Id[Tray], @m.Found]
  one : @m.Field[Sow, @m.Id[Bean], @m.Found]
  n : @m.Field[Sow, Int64, @m.Told]
  more : @m.Field[Sow, @m.Edit[Int64], @m.Told]
  by : @m.Field[Sow, @m.Id[Cook], @m.Found]
}

///|
/// What another system answers with, asked how much is in a tray.
struct Weight {
  much : @m.Field[Weight, Int64, @m.Fixed]
}

///|
/// What causes the rules of the second layer.
struct Slip {
  tray : @m.Field[Slip, @m.Id[Tray], @m.Link]
  firm : @m.Field[Slip, Int64, @m.Fixed]
  loose : @m.Field[Slip, Int64, @m.Mutable]
}

///|
let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
  tray: c.refers("tray_id", tray.name),
  firm: c.col("firm", @m.int),
  loose: c.mutable("loose", @m.int),
})

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
/// One makes a bean born with this number and goes on with it. After it, at one place, two go through the new ones: the
/// one does something to those with fewer than two, the other to the rest.
fn[V] sown(
  here : (@m.Event[Bean, V]) -> @m.Expr[Bean, V, @m.Id[Tray]],
  n : (@m.Event[Bean, V]) -> @m.Expr[Bean, V, Int64],
  goes_on? : (@m.Host[Bean, V], @m.Event[Bean, V]) -> @m.Effect[Bean, V],
  goes_by~ : (@m.Host[Bean, V]) -> @m.Expr[Bean, V, Int64] = x => x[bean.f.n],
) -> Array[@m.Step[V]] {
  let f = bean.f
  [
    ..gone_through(here, goes_by),
    @m.at(
      bean,
      e => {
        bean_pen.or_born([f.tray.matches(here(e)), f.k.matches(@m.lit(7L))], [
          f.own.from(@m.lit(5L)),
          f.lid.born(Open),
          f.n.from(n(e)),
          f.m.from(@m.lit(0L)),
        ])
      },
      (x, e) => {
        bean_pen.in_turn(
          place=0,
          @m.always(
            match goes_on {
              Some(goes_on) => bean_pen.apply(goes_on(x, e))
              None => @m.skip(why="it is there")
            },
          ),
        )
      },
    ),
  ]
}

///|
/// The two that go through the new ones.
fn[V] gone_through(
  here : (@m.Event[Bean, V]) -> @m.Expr[Bean, V, @m.Id[Tray]],
  goes_by : (@m.Host[Bean, V]) -> @m.Expr[Bean, V, Int64],
) -> Array[@m.Step[V]] {
  let f = bean.f
  let skip = @m.skip(why="it is for the other")
  let goes_through = (few : Bool) => {
    @m.each(
      bean,
      within=f.tray,
      of=here,
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each on its own"),
      (x, _) => {
        let new_and_few = x.newborn() & goes_by(x).less(@m.lit(2L))
        bean_pen.in_turn(
          place=1,
          if few {
            @m.when(new_and_few, bean_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
              skip,
            )
          } else {
            @m.when(new_and_few, skip)
            .when(x.newborn(), bean_pen.apply(x.set(f.m, @m.lit(2L))))
            .otherwise(skip)
          },
        )
      },
    )
  }
  [goes_through(true), goes_through(false)]
}

///|
/// Whether the two are told apart.
fn apart(
  asked : (Sow, @m.Me[Sow, Cook]) -> Array[@m.Step[Sow]],
  noted~ : Array[@m.Step[Slip]] = [],
  root~ : String = "Sow is asked",
) -> Bool raise {
  match told_of_the_last(asked, noted, root) {
    "nothing to say" => true
    "other places: one row has caused both" => false
    other => fail(other)
  }
}

///|
/// What is told of the first two of the last layer.
fn told_of_the_last(
  asked : (Sow, @m.Me[Sow, Cook]) -> Array[@m.Step[Sow]],
  noted : Array[@m.Step[Slip]],
  root : String,
) -> String raise {
  let weigh : @m.Process[Tray, Weight] = tray_pen.process(
    "Weigh",
    state=t => t.lid,
    starts=[Open],
    sends=_ => [],
    retry=@m.retry(times=1, within=@m.minutes(1)),
    receipt=c => { much: c.col("much", @m.int), },
    // The number of the answer is known only here, and is handed on in a row.
    completed=(w, t, e) => {
      @m.always(
        tray_pen.apply(t.moves(tray.f.lid, from=[Open], to=Shut), more=[
          slip_pen.born(_ => {
            [
              slip.f.tray.from(t.id()),
              slip.f.firm.from(@m.lit(0L)),
              slip.f.loose.from(e.answer(w.much)),
            ]
          }),
        ]),
      )
    },
    failed=(_, _) => @m.always(@m.skip(why="for this example")),
    unknown=Shut,
    look_up=@m.never_look_up(why="for this example"),
    turned=@m.turned_only_recorded(why="for this example"),
  )
  let sow : @m.Interaction[Sow, Unit, Cook] = @m.interaction(
    "Sow",
    who=cook,
    outcome=@m.done(),
    i => {
      here: i.arg_row("here", tray.name, missing=no_tray),
      one: i.arg_row("one", bean.name, missing=no_tray),
      n: i.arg("n", @m.int),
      more: i.arg("more", @m.edit(@m.int)),
      by: i.arg_row("by", cook_row.name, missing=no_tray),
    },
  )
  let m = @m.module_(
    "beans",
    [
      tray.part(),
      bean.part(),
      cook_row.part(),
      slip.part(),
      usual.part(),
      sow.part(),
      weigh.part(),
    ],
    wires=w => {
      w.when_asked(sow, asked)
      w.compute(tray.f.all, @m.count(bean, by=bean.f.tray))
      w.compute(bean.f.lim, @m.lookup(bean.f.tray.then(tray.f.fix)))
      w.compute(bean.f.cap, @m.lookup(bean.f.tray.then(tray.f.most)))
      if !(noted is []) {
        w.on(slip.born(), noted)
      }
    },
  )
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard @meet.Rules::of(program).iter().find_first(r => r.root() == root)
    is Some(rules) else {
    fail("no rules of \{root}")
  }
  let layers = rules.layers()
  guard layers[layers.length() - 1] is [i, j, ..] else { fail("not two rules") }
  tells(rules.pair(i, j))
}

///|
/// What the number is born with.
fn born_with(
  n : (Sow, @m.Me[Sow, Cook], @m.Event[Bean, Sow]) -> @m.Expr[Bean, Sow, Int64],
) -> Bool raise {
  apart((i, me) => sown(e => e[i.here], e => n(i, me, e)))
}

///|
/// One makes a bean and writes into it, the other goes through those with fewer than two.
fn[V] made_and_written(
  here : (@m.Event[Bean, V]) -> @m.Expr[Bean, V, @m.Id[Tray]],
  does : (@m.Host[Bean, V], @m.Event[Bean, V]) -> @m.Effect[Bean, V],
) -> Array[@m.Step[V]] {
  let f = bean.f
  [
    @m.at(
      bean,
      e => {
        bean_pen.or_born([f.tray.matches(here(e)), f.k.matches(@m.lit(7L))], [
          f.own.from(@m.lit(5L)),
          f.lid.born(Open),
          f.n.from(@m.lit(9L)),
          f.m.from(@m.lit(8L)),
        ])
      },
      (x, e) => @m.always(bean_pen.apply(does(x, e))),
    ),
    @m.each(
      bean,
      within=f.tray,
      of=here,
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each on its own"),
      (x, _) => {
        @m.when(
          x.newborn() & x[f.n].less(@m.lit(2L)),
          bean_pen.apply(x.remove()),
        ).otherwise(@m.skip(why="there are enough"))
      },
    ),
  ]
}

///|
/// What the one that makes it writes into it at once. It is born with nine, and of whoever goes through those with fewer
/// than two nothing is said: whether he meets the one that makes it is told by what is written into it.
fn goes_on_with(
  does : (Sow, @m.Host[Bean, Sow], @m.Event[Bean, Sow]) -> @m.Effect[Bean, Sow],
) -> Bool raise {
  let told = told_of_the_last(
    (i, _) => made_and_written(e => e[i.here], (x, e) => does(i, x, e)),
    [],
    "Sow is asked",
  )
  told == "nothing to say"
}

///|
/// The same where what is written stands in a row that was handed over before: whoever goes by that row writes it.
fn rewritten_with(
  n : (@m.Event[Bean, Slip]) -> @m.Expr[Bean, Slip, Int64],
) -> Bool raise {
  let told = told_of_the_last(
    (i, _) => [hands_a_slip(i)],
    made_and_written(e => e[slip.f.tray], (x, e) => {
      x.set(bean.f.n, n(e), over=@m.over_what_came_between())
    }),
    "Sow is asked",
  )
  told == "nothing to say"
}

///|
/// The numbers of the payload, in a row.
fn hands_a_slip(i : Sow) -> @m.Step[Sow] {
  @m.at(tray, e => @m.by_id(e[i.here]), (x, e) => {
    @m.always(
      slip_pen.births(_ => {
        [
          slip.f.tray.from(x.id()),
          slip.f.firm.from(e[i.n]),
          slip.f.loose.from(e[i.n]),
        ]
      }),
    )
  })
}

///|
/// The same in the second layer, where a row has caused the rules, and not the payload.
fn noted(
  n : (@m.Event[Bean, Slip]) -> @m.Expr[Bean, Slip, Int64],
) -> Bool raise {
  apart((i, _) => [hands_a_slip(i)], noted=sown(e => e[slip.f.tray], n))
}

///|
test "by a number a new row is born with" {
  let zone = @m.lit(@m.zone("UTC"))
  // Written out, and what is worked out of nothing else.
  inspect(born_with((_, _, _) => @m.lit(1L)), content="true")
  inspect(born_with((_, _, _) => @m.lit(1L) + @m.lit(0L)), content="true")
  // Not given at all: what is declared for that is written out as well.
  inspect(
    apart((i, _) => {
      sown(e => e[i.here], _ => @m.lit(9L), goes_by=x => x[bean.f.q])
    }),
    content="true",
  )
  // What never changes of a row. A state stands as the layer has found it. A total, and what is looked up, cannot be
  // taken from there: that is for the types to say.
  inspect(born_with((i, _, e) => e[i.here.then(tray.f.fix)]), content="true")
  inspect(born_with((i, _, e) => e[i.one.then(bean.f.own)]), content="true")
  inspect(
    born_with((i, _, e) => {
      @m.choose(e[i.one.then(bean.f.lid)].among([Open]), @m.lit(1L), @m.lit(3L))
    }),
    content="true",
  )
  // What may be changed, though nobody does.
  inspect(born_with((i, _, e) => e[i.here.then(tray.f.most)]), content="false")
  inspect(born_with((i, _, e) => e[i.one.then(bean.f.n)]), content="false")
  // What the payload says, and what is worked out of it.
  inspect(born_with((i, _, e) => e[i.n]), content="false")
  inspect(born_with((i, _, e) => e[i.n] + @m.lit(1L)), content="false")
  // Whoever calls is another each time, whatever never changes of him; and so are his credentials.
  inspect(born_with((_, me, _) => me[cook_row.f.rank]), content="false")
  inspect(born_with((_, me, _) => me[cook_row.f.mood]), content="false")
  inspect(
    born_with((_, me, _) => {
      @m.choose(
        me.claim(badge).known(x => x, if_none=false),
        @m.lit(1L),
        @m.lit(3L),
      )
    }),
    content="false",
  )
  // The time, and what the application was opened with.
  inspect(born_with((_, _, e) => e.now().minute_of_day(zone)), content="false")
  inspect(
    born_with((_, _, e) => e.now(even_late="as it is then").minute_of_day(zone)),
    content="false",
  )
  inspect(
    born_with((_, _, e) => e.received().minute_of_day(zone)),
    content="false",
  )
  inspect(born_with((_, _, _) => usual.now()), content="false")
}

///|
test "by a number the one that makes a row writes into it at once" {
  let f = bean.f
  inspect(goes_on_with((_, x, _) => x.set(f.m, @m.lit(1L))), content="true")
  inspect(goes_on_with((_, x, _) => x.set(f.n, @m.lit(1L))), content="false")
  inspect(goes_on_with((_, x, _) => x.set(f.n, @m.lit(3L))), content="true")
  // It is born with what is written out, and nobody has written it since.
  inspect(goes_on_with((_, x, _) => x.set(f.n, x[f.own])), content="true")
  inspect(goes_on_with((_, x, _) => x.set(f.n, x[f.m])), content="true")
  // It never changes, and may be anything.
  inspect(goes_on_with((_, x, _) => x.set(f.n, x[f.lim])), content="false")
  // Looked up where it may be changed; a total; what the payload says.
  inspect(goes_on_with((_, x, _) => x.set(f.n, x[f.cap])), content="false")
  inspect(
    goes_on_with((_, x, _) => x.set(f.n, x[f.tray.then(tray.f.all)])),
    content="false",
  )
  inspect(goes_on_with((i, x, e) => x.set(f.n, e[i.n])), content="false")
  // By a condition with a name, by whether it is new, and by whether somebody counts.
  let one_if = (yes : @m.Expr[Bean, Sow, Bool]) => {
    @m.choose(yes, @m.lit(3L), @m.lit(4L))
  }
  inspect(
    goes_on_with((_, x, _) => x.set(f.n, one_if(x.holds(is_open)))),
    content="false",
  )
  inspect(
    goes_on_with((_, x, _) => x.set(f.n, one_if(x.newborn()))),
    content="false",
  )
  inspect(
    goes_on_with((i, x, e) => x.set(f.n, one_if(cook.is_live(e[i.by])))),
    content="false",
  )
  // What is added to may be more by then; what may be given, or not, is not known.
  inspect(
    goes_on_with((_, x, _) => x.set(f.n, x[f.n] + @m.lit(1L))),
    content="false",
  )
  inspect(
    goes_on_with((i, x, e) => x.set_if_given(f.n, e[i.more])),
    content="false",
  )
  // What was handed over in a row, and is written into the bean by whoever goes by that row.
  inspect(rewritten_with(e => e[slip.f.loose]), content="false")
}

///|
test "by a number that is taken from the row that has caused it" {
  inspect(noted(e => e[slip.f.firm]), content="true")
  inspect(noted(e => e[slip.f.loose]), content="false")
  inspect(noted(e => e[slip.f.tray.then(tray.f.fix)]), content="true")
  inspect(noted(e => e[slip.f.tray.then(tray.f.most)]), content="false")
}

///|
test "by a number that one before the two has written into it" {
  // The engine does not go by it either: whoever is before the two may have written that column, and that is all it
  // keeps of him.
  inspect(
    apart((i, _) => {
      sown(e => e[i.here], _ => @m.lit(9L), goes_on=(x, _) => {
        x.set(bean.f.n, @m.lit(1L))
      })
    }),
    content="false",
  )
}

///|
test "by a number that another system has answered with" {
  // It is in the row by which the rules go, and may have been written since.
  let answered = (n : (@m.Event[Bean, Slip]) -> @m.Expr[Bean, Slip, Int64]) => {
    apart(
      (_, _) => [],
      noted=sown(e => e[slip.f.tray], n),
      root="Weigh is completed",
    )
  }
  // The next answer says another number, and so does what is worked out of it.
  inspect(answered(e => e[slip.f.loose]), content="false")
  inspect(answered(e => e[slip.f.loose] + @m.lit(1L)), content="false")
  // What is written out is so whatever the answer says.
  inspect(answered(_ => @m.lit(1L)), content="true")
}
