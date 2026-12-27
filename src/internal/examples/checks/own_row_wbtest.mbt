// What is computed of rows and kept, and what is checked of a row when it is written, goes by the row alone.
// Everything that may be another without the row being written is put in every place there is.

///|
priv struct Dock {
  n : @m.Field[Dock, Int64, @m.Derived]
  last : @m.Field[Dock, Int64?, @m.Derived]
  length : @m.Field[Dock, Int64, @m.Fixed]
  depth : @m.Field[Dock, Int64, @m.Mutable]
  keeper : @m.Field[Dock, @m.Personal[String], @m.Fixed]
}

///|
let dock_pen : @m.Pen[Dock] = @m.pen(@m.name("Dock"), c => {
  n: c.derived("n", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  length: c.col("length", @m.int),
  depth: c.mutable("depth", @m.int),
  keeper: c.col("keeper", @m.personal(@m.text(least=0, most=20))),
})

///|
let dock : @m.Entity[Dock] = dock_pen.entity()

///|
priv struct Pilot {
  n : @m.Field[Pilot, Int64, @m.Mutable]
}

///|
let pilot_row_pen : @m.Pen[Pilot] = @m.pen(@m.name("Pilot"), c => {
  n: c.mutable("n", @m.int),
})

///|
let pilot_row : @m.Entity[Pilot] = pilot_row_pen.entity()

///|
/// A boat has an account of its own.
priv struct Boat {
  dock : @m.Field[Boat, @m.Id[Dock], @m.Link]
  pilot : @m.Field[Boat, @m.Id[Pilot], @m.Link]
  n : @m.Field[Boat, Int64, @m.Mutable]
  since : @m.Field[Boat, @m.Time, @m.Mutable]
  mark : @m.Field[Boat, @m.Personal[String], @m.Fixed]
}

///|
fn boat_checked(
  check : (@m.Host[Boat, @m.Plain], Boat) -> @m.Expr[Boat, @m.Plain, Bool],
) -> @m.Pen[Boat] {
  @m.pen(
    @m.name("Boat"),
    c => {
      dock: c.refers("dock_id", dock.name),
      pilot: c.refers("pilot_id", pilot_row.name),
      n: c.mutable("n", @m.int),
      since: c.mutable("since", @m.time),
      mark: c.col("mark", @m.personal(@m.text(least=0, most=20))),
    },
    checks=b => {
      [@m.check(x => check(x, b), or_refuse=@m.refusal("not_so", status=409))]
    },
  )
}

///|
let boat_pen : @m.Pen[Boat] = boat_checked((_, _) => @m.lit(true))

///|
let boat : @m.Entity[Boat] = boat_pen.entity()

///|
let gone_off : @m.Refusal = @m.refusal("gone_off", status=403)

///|
fn pilots(
  live : (@m.Me[@m.Plain, Pilot]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
) -> @m.Who[Pilot] {
  @m.callers("pilot", of=pilot_row, live=me => [(live(me), gone_off)])
}

///|
fn boats(
  live : (@m.Me[@m.Plain, Boat]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
) -> @m.Who[Boat] {
  @m.callers("boat", of=boat, live=me => [(live(me), gone_off)])
}

///|
/// What is asked of a boat.
priv enum Goes {
  Holds(@m.Condition[Boat])
  /// Whether its pilot still counts.
  Steered(@m.Who[Pilot])
  /// Whether it still counts itself.
  Counts(@m.Who[Boat])
}

///|
fn goes(
  when : (@m.Host[Boat, @m.Named]) -> @m.Expr[Boat, @m.Named, Bool],
) -> Goes {
  Holds(@m.condition("goes", of=boat, when))
}

///|
fn Goes::of_host(
  self : Goes,
  x : @m.Host[Boat, @m.Plain],
  b : Boat,
) -> @m.Expr[Boat, @m.Plain, Bool] {
  match self {
    Holds(c) => x.holds(c)
    Steered(who) => who.is_live(x[b.pilot])
    Counts(who) => who.is_live(x.id())
  }
}

///|
fn[V] Goes::of_line(self : Goes, x : @m.Raw[Boat, V]) -> @m.Expr[Boat, V, Bool] {
  match self {
    Holds(c) => x.holds(c)
    Steered(who) => who.is_live(x[boat.f.pilot])
    Counts(who) => who.is_live(x.id())
  }
}

///|
/// The places of a total, each with this in it. What is added up is a column of the row and nothing else.
fn each_total(goes : Goes) -> Array[(String, String, (@m.Wiring) -> Unit)] {
  let by = boat.f.dock
  let n = x => (x : @m.Raw[Boat, @m.Plain])[boat.f.n]
  let or_none = x => @m.choose(goes.of_line(x), n(x), @m.lit(0))
  let where_ = x => goes.of_line(x)
  let (many, last) = (dock.f.n, dock.f.last)
  [
    (
      "which are counted",
      "Dock.n",
      w => w.compute(many, @m.count(boat, by~, where_~)),
    ),
    (
      "which are added up",
      "Dock.n",
      w => w.compute(many, @m.sum(boat, by~, value=boat.f.n, where_~)),
    ),
    (
      "which can be the last",
      "Dock.last",
      w => w.compute(last, @m.latest(boat, by~, value=n, order=n, where_~)),
    ),
    (
      "the value of the last",
      "Dock.last",
      w => w.compute(last, @m.latest(boat, by~, value=or_none, order=n)),
    ),
    (
      "which is the last",
      "Dock.last",
      w => w.compute(last, @m.latest(boat, by~, value=n, order=or_none)),
    ),
    (
      "which can be the first",
      "Dock.last",
      w => w.compute(last, @m.earliest(boat, by~, value=n, order=n, where_~)),
    ),
    (
      "the value of the first",
      "Dock.last",
      w => w.compute(last, @m.earliest(boat, by~, value=or_none, order=n)),
    ),
    (
      "which is the first",
      "Dock.last",
      w => w.compute(last, @m.earliest(boat, by~, value=n, order=or_none)),
    ),
  ]
}

///|
/// Goes through the boats of a dock, and shuts the door behind them.
priv struct Sails {
  dock : @m.Field[Sails, @m.Id[Dock], @m.Told]
}

///|
fn sails(goes : Goes, door : @m.Shut[Boat, Dock]) -> @m.Module {
  let ask : @m.Interaction[Sails, Unit, @m.System] = @m.interaction(
    "Sails",
    who=@m.system,
    outcome=@m.done(),
    i => { dock: i.arg_id("dock_id", dock.name, @m.anyones()), },
  )
  @m.module_("sailing", [ask.part()], wires=w => {
    w.when_asked(ask, (i, _) => {
      [
        @m.each(
          boat,
          within=boat.f.dock,
          of=e => e[i.dock],
          // What it asks of what has caused it is the same for all of them.
          where_=(b, e) => goes.of_line(b) & e[i.dock].equals(e[i.dock]),
          door~,
          (b, _) => @m.always(boat_pen.apply(b.set(boat.f.n, @m.lit(0L)))),
        ),
      ]
    })
  })
}

///|
/// What is told of it for what it goes by; of anything else nothing is asked here.
fn kept_by_others(
  boat : @m.Entity[Boat],
  wires : (@m.Wiring) -> Unit,
  more~ : Array[@m.Module] = [],
) -> Array[String] {
  @app.check_all(
    [
      @m.module_(
        "docks",
        [dock.part(), pilot_row.part(), boat.part(), most.part()],
        wires~,
      ),
      ..more,
    ],
  )
  .map(f => "\{f}")
  .filter(f => {
    (f.has_prefix("C8 ") || f.has_prefix("C72 ")) &&
    !f.contains("nothing computes it")
  })
}

///|
/// Something that is asked, and what is told of it: by a total, and by a check of the row. Of each the
/// beginning, with what it goes by and when that is another; nothing where it may be asked.
let each_goes : Array[(String, Goes, Array[String], Array[String])] = {
  let alike = (about : String, goes : Goes, told : Array[String]) => {
    (about, goes, told, told)
  }
  let counts = "asks whether pilot still counts | when he no longer does"
  let time = "asks what time it is | as time goes by"
  let given = "the setting most"
  [
    alike("a column of its own", goes(b => b[boat.f.n].less(@m.lit(3))), []),
    alike("its own id", goes(b => b.id().equals(b.id())), []),
    alike("where it hangs", goes(b => b[boat.f.dock].equals(b[boat.f.dock])), []),
    alike("what the clock says", goes(b => b[boat.f.since].at_most(b.now())), [
      time,
    ]),
    alike(
      "what the clock says, however late",
      goes(b => b[boat.f.since].at_most(b.now(even_late="a try"))),
      [time],
    ),
    alike(
      "when it was received",
      goes(b => b[boat.f.since].at_most(b.received())),
      ["asks when what is done was received | when something else is received"],
    ),
    alike("whether it is new", goes(b => b.newborn()), [
      "asks whether the row was made in this dispatch | once the dispatch is over",
    ]),
    alike("a setting", goes(b => b[boat.f.n].less(most.now())), [given]),
    alike(
      "a digest",
      goes(b => b[boat.f.mark].digest(@m.digest_key("salt")).equals(@m.lit("x"))),
      ["the digest key salt"],
    ),
    alike(
      "a column above that changes",
      goes(b => b[boat.f.dock.then(dock.f.depth)].less(@m.lit(3))),
      [
        "asks Dock.depth of the row Boat.dock_id refers to | when that one changes",
      ],
    ),
    alike(
      "a column above that is computed",
      goes(b => b[boat.f.dock.then(dock.f.n)].less(@m.lit(3))),
      ["asks Dock.n of the row Boat.dock_id refers to | when that one changes"],
    ),
    alike(
      "a column above that is erased one day",
      goes(b => {
        b[boat.f.dock.then(dock.f.keeper)].unless_erased(
          k => k.equals(@m.lit("x")),
          if_erased=true,
        )
      }),
      [
        "asks Dock.keeper of the row Boat.dock_id refers to | when that one changes",
      ],
    ),
    (
      "a column above that never changes",
      goes(b => b[boat.f.dock.then(dock.f.length)].less(@m.lit(3))),
      [
        "asks Dock.length of the row Boat.dock_id refers to | when that one changes",
      ],
      [],
    ),
    alike(
      "whether another still counts",
      Steered(pilots(me => me[pilot_row.f.n].less(@m.lit(3)))),
      [counts],
    ),
    alike(
      "whether another still counts, by a setting",
      Steered(pilots(me => me[pilot_row.f.n].less(most.now()))),
      [counts, given],
    ),
    alike(
      "whether another still counts, by the clock",
      Steered(pilots(me => me.now().at_most(me.now()))),
      [counts],
    ),
    alike(
      "whether it still counts itself",
      Counts(boats(me => me[boat.f.n].less(@m.lit(3)))),
      [],
    ),
    alike(
      "whether it still counts itself, by a setting",
      Counts(boats(me => me[boat.f.n].less(most.now()))),
      [given],
    ),
    alike(
      "whether it still counts itself, by the clock",
      Counts(boats(me => me[boat.f.since].at_most(me.now()))),
      [time],
    ),
    alike(
      "whether it still counts itself, by a column above",
      Counts(boats(me => me[boat.f.dock.then(dock.f.depth)].less(@m.lit(3)))),
      [
        "asks Dock.depth of the row Boat.dock_id refers to | when that one changes",
      ],
    ),
    alike(
      "whether it still counts itself, by what the caller has with him",
      Counts(
        boats(me => {
          me
          .claim(@m.claim("rank", @m.int))
          .known(r => r.less(@m.lit(3)), if_none=false)
        }),
      ),
      ["asks what the caller has with him | when somebody else does"],
    ),
    alike(
      "whether it still counts itself, by whether another does",
      Counts(
        boats(me => {
          pilots(me => me[pilot_row.f.n].less(@m.lit(3))).is_live(
            me[boat.f.pilot],
          )
        }),
      ),
      [counts],
    ),
    alike(
      "whether it still counts itself, acting for another, who goes by a setting",
      Counts(
        @m.acting(
          "boat",
          of=boat,
          through=boat.f.pilot,
          as_=pilots(me => me[pilot_row.f.n].less(most.now())),
          live=me => [(me[boat.f.n].less(@m.lit(3)), gone_off)],
        ),
      ),
      ["asks whether boat still counts | when he no longer does", given],
    ),
  ]
}

///|
/// Where it is a column of another row, whoever changes that has to ask as well.
fn ever_after(asks : StringView) -> String {
  match asks.split(" of the row ").collect() {
    [column, _] =>
      "; if ever after, ask it as well in each rule that changes \{column.strip_prefix("asks ").unwrap_or(column)}"
    _ => ""
  }
}

///|
test "what is kept goes by the row alone, and whatever else it asks is told, wherever it is written" {
  let wrong = []
  let see = (at : String, found : Array[String], wanted : Array[String]) => {
    found.sort()
    wanted.sort()
    if found != wanted {
      wrong.push("\{at}:\n\{found.join("\n")}\nand not:\n\{wanted.join("\n")}")
    }
  }
  for one in each_goes {
    let (about, goes, of_total, of_check) = one
    for place in each_total(goes) {
      let (at, column, wires) = place
      see(
        "\{about}, \{at}",
        kept_by_others(boat, wires),
        of_total.map(what => {
          match what.split(" | ").collect() {
            [asks, changes] =>
              "C8 \{column}: \{asks}, and is not computed anew \{changes}: it can only go by columns Boat is given itself"
            _ =>
              "C72 \{column}: it is computed, and goes by \{what}, which may be another the next time the application is opened, and what is stored already would stay as it is: \{in_total}"
          }
        }),
      )
    }
    let shut : @m.Shut[Boat, Dock] = @m.closed(
      (_, b) => b[boat.f.n].less(@m.lit(0L)),
      or_refuse=gone_off,
    )
    see(
      "\{about}, behind a door that is shut",
      kept_by_others(boat, _ => (), more=[sails(goes, shut)]),
      of_total.map(what => {
        match what.split(" | ").collect() {
          [asks, changes] =>
            "C8 Sails#1: chooses the Boat it goes through by a condition that \{asks}, and shuts the door behind them. Whether one more comes in is asked when that Boat is written, and not \{changes}: choose them by columns Boat is given itself, or say with door=still_open(..) that others may come in"
          _ =>
            "C72 Sails#1: which rows it goes through, and shuts the door behind, goes by \{what}, which may be another the next time the application is opened, and what is stored already would stay as it is: choose them by columns of the row itself, or say with door=still_open(..) that others may come in"
        }
      }),
    )
    see(
      "\{about}, behind a door that is open",
      kept_by_others(boat, _ => (), more=[
        sails(goes, @m.still_open(why="only a try")),
      ]),
      [],
    )
    see(
      "\{about}, a check of the row",
      kept_by_others(boat_checked((x, b) => goes.of_host(x, b)).entity(), _ => {
        ()
      }),
      of_check.map(what => {
        match what.split(" | ").collect() {
          [asks, changes] =>
            "C8 Boat: a check of its rows \{asks}. A check holds at any time, and no row is asked again \{changes}. If it only has to hold when the row is written, ask it in the rule that writes it: when(.., ..).otherwise(refuse(..))\{ever_after(asks)}"
          _ =>
            "C72 Boat: a check of its rows goes by \{what}, which may be another the next time the application is opened, and what is stored already would stay as it is: \{in_check}"
        }
      }),
    )
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n\n")}")
  }
}
