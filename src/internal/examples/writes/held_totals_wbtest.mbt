// What the lock on the row a total is kept in is for. Two dispatches, each on a connection of its own, put a
// coin into the same box; the box is the only row they have in common, and no rule is about it.
//
// How many there are is written as so many more than there were, and the database adds that to what is there: it
// comes out right without the lock. Whoever reads the total has a lock of his own for that. What is written
// as it was worked out does need the lock: which of the coins is the last; and so does what is judged of the
// total before it is written, where the database cannot judge it once more.

///|
let box_full : @m.Refusal = @m.refusal("box_full", status=409)

///|
let too_many : @m.Refusal = @m.refusal("too_many", status=409)

///|
/// `each`: how many coins there may be in each box that stands in it.
struct Rack {
  each : @m.Field[Rack, Int64, @m.Fixed]
}

///|
let rack_pen : @m.Pen[Rack] = @m.pen(@m.name("Rack"), c => {
  each: c.col("each", @m.int),
})

///|
let rack : @m.Entity[Rack] = rack_pen.entity()

///|
/// `n`: how many coins are in it. `last`: the number on the one with the greatest `at`. `most`: what the
/// box itself says of how many there may be. That check is the database's as well; the other one, which asks
/// the rack, is not.
struct Box {
  rack : @m.Field[Box, @m.Id[Rack], @m.Link]
  most : @m.Field[Box, Int64, @m.Fixed]
  n : @m.Field[Box, Int64, @m.Derived]
  last : @m.Field[Box, Int64?, @m.Derived]
}

///|
let box__pen : @m.Pen[Box] = @m.pen(
  @m.name("Box"),
  c => {
    rack: c.refers("rack_id", rack.name),
    most: c.col("most", @m.int),
    n: c.derived("n", @m.int),
    last: c.derived("last", @m.opt(@m.int)),
  },
  checks=b => {
    [
      @m.check(x => x[b.n].at_most(x[b.most]), or_refuse=box_full),
      @m.check(
        x => x[b.n].at_most(x[b.rack.then(rack.f.each)]),
        or_refuse=too_many,
      ),
    ]
  },
)

///|
let box_ : @m.Entity[Box] = box__pen.entity()

///|
struct Coin {
  box_ : @m.Field[Coin, @m.Id[Box], @m.Link]
  at : @m.Field[Coin, Int64, @m.Fixed]
  no : @m.Field[Coin, Int64, @m.Fixed]
}

///|
let coin_pen : @m.Pen[Coin] = @m.pen(@m.name("Coin"), c => {
  box_: c.refers("box_id", box_.name),
  at: c.col("at", @m.int),
  no: c.col("no", @m.int),
})

///|
let coin : @m.Entity[Coin] = coin_pen.entity()

///|
/// Somebody who puts a coin in looks how many there are then. `saw` is that.
struct Glance {
  box_ : @m.Field[Glance, @m.Id[Box], @m.Link]
  no : @m.Field[Glance, Int64, @m.Fixed]
  saw : @m.Field[Glance, Int64, @m.Mutable]
}

///|
let glance_pen : @m.Pen[Glance] = @m.pen(@m.name("Glance"), c => {
  box_: c.refers("box_id", box_.name),
  no: c.col("no", @m.int),
  saw: c.mutable("saw", @m.int),
})

///|
let glance : @m.Entity[Glance] = glance_pen.entity()

///|
struct PutIn {
  box_ : @m.Field[PutIn, @m.Id[Box], @m.Told]
  at : @m.Field[PutIn, Int64, @m.Told]
  no : @m.Field[PutIn, Int64, @m.Told]
  coins : @m.Appends[PutIn, Coin]
}

///|
let adds : @m.Interaction[PutIn, Unit, @m.System] = @m.interaction(
  "Adds",
  who=@m.system,
  outcome=@m.done(),
  i => {
    box_: i.arg_id("box_id", box_.name, @m.anyones()),
    at: i.arg("at", @m.int),
    no: i.arg("no", @m.int),
    coins: i.appends(coin),
  },
  decide=(_, args, i) => {
    [
      coin_pen.row(i.coins, [
        coin.f.box_.to(args[i.box_]),
        coin.f.at.to(args[i.at]),
        coin.f.no.to(args[i.no]),
      ]),
    ]
  },
)

///|
struct PutInAndLook {
  box_ : @m.Field[PutInAndLook, @m.Id[Box], @m.Told]
  at : @m.Field[PutInAndLook, Int64, @m.Told]
  no : @m.Field[PutInAndLook, Int64, @m.Told]
  coins : @m.Appends[PutInAndLook, Coin]
  glances : @m.Appends[PutInAndLook, Glance]
}

///|
let adds_and_reads : @m.Interaction[PutInAndLook, Unit, @m.System] = @m.interaction(
  "AddsAndReads",
  who=@m.system,
  outcome=@m.done(),
  i => {
    box_: i.arg_id("box_id", box_.name, @m.anyones()),
    at: i.arg("at", @m.int),
    no: i.arg("no", @m.int),
    coins: i.appends(coin),
    glances: i.appends(glance),
  },
  decide=(_, args, i) => {
    [
      coin_pen.row(i.coins, [
        coin.f.box_.to(args[i.box_]),
        coin.f.at.to(args[i.at]),
        coin.f.no.to(args[i.no]),
      ]),
      glance_pen.row(i.glances, [
        glance.f.box_.to(args[i.box_]),
        glance.f.no.to(args[i.no]),
        glance.f.saw.to(0L),
      ]),
    ]
  },
)

///|
let boxes_ : @m.Module = @m.module_(
  "boxes",
  [
    rack.part(),
    box_.part(),
    coin.part(),
    glance.part(),
    adds.part(),
    adds_and_reads.part(),
  ],
  wires=w => {
    let (b, c, g) = (box_.f, coin.f, glance.f)
    w.compute(b.n, @m.count(coin, by=c.box_))
    w.compute(
      b.last,
      @m.latest(coin, by=c.box_, value=x => x[c.no], order=x => x[c.at]),
    )
    w.on(glance.born(), [
      @m.at(glance, _ => @m.own_row(), (x, _) => {
        @m.always(glance_pen.apply(x.set(g.saw, x[g.box_.then(b.n)])))
      }),
    ])
  },
)

///|
/// Two that meet at one box: which of the interactions, and the `at` of the coin. The numbers on the coins
/// are 1 and 2. `needs_it`: without the lock it comes to what neither order comes to.
priv struct AtOneBox {
  what : String
  most : Int64
  each : Int64
  first : (String, Int64)
  second : (String, Int64)
  needs_it : Bool
}

///|
let at_one_box : Array[AtOneBox] = {
  let plain = {
    what: "",
    most: 9L,
    each: 9L,
    first: ("Adds", 5L),
    second: ("Adds", 3L),
    needs_it: false,
  }
  [
    { ..plain, what: "how many there are", },
    {
      ..plain,
      what: "how many there are, and the one that comes to it first reads it",
      first: ("AddsAndReads", 3L),
      second: ("Adds", 5L),
    },
    {
      ..plain,
      what: "how many there are, and the other one reads it",
      second: ("AddsAndReads", 3L),
    },
    { ..plain, what: "the box says that there is room for one", most: 1L, },
    {
      ..plain,
      what: "the rack says that there is room for one",
      each: 1L,
      needs_it: true,
    },
    {
      ..plain,
      what: "which is the last",
      first: ("Adds", 3L),
      second: ("Adds", 5L),
      needs_it: true,
    },
  ]
}

///|
async fn AtOneBox::box_for_it(self : AtOneBox, t : @trial.Trial) -> @m.Id[Box] {
  let on = t.seed(rack, [@trial.holds(rack.f.each, self.each)])
  t.seed(box_, [
    @trial.holds(box_.f.rack, on),
    @trial.holds(box_.f.most, self.most),
  ])
}

///|
async fn AtOneBox::puts_in(
  self : AtOneBox,
  t : @trial.Trial,
  engine : @engine.Engine,
  into : @m.Id[Box],
  no : Int64,
) -> String {
  let (interaction, at) = if no == 1L { self.first } else { self.second }
  ignore(
    @engine.dispatch(
      engine,
      Asked(
        interaction~,
        by={
          kind: System,
          name: "system",
          id: "the clerk",
          claims: [],
          layers: [],
          until: None,
        },
        cells={
          "box_id": Text(into.text(t.under().env.cap)),
          "at": Int(at),
          "no": Int(no),
        },
        seen={},
      ),
    ),
  ) catch {
    @run.Stop::Refused(_) => return "refused"
    error => raise error
  }
  "in"
}

///|
async fn box_now(t : @trial.Trial, into : @m.Id[Box]) -> String {
  let (b, g) = (box_.f, glance.f)
  let now = t.rows(box_).filter(x => x.id() == into)[0]
  let saw = t
    .rows(glance)
    .filter(x => x[g.box_] == into)
    .map(x => ", \{x[g.no]} saw \{x[g.saw]}")
  "\{now[b.n]} in it, the last is \{now[b.last].unwrap_or(0L)}\{saw.join("")}"
}

///|
/// One after the other.
async fn AtOneBox::in_line(
  self : AtOneBox,
  t : @trial.Trial,
  order : Array[Int64],
) -> String {
  let into = self.box_for_it(t)
  let said = { 1L: "", 2L: "" }
  for no in order {
    said[no] = self.puts_in(t, t.under(), into, no)
  }
  "\{said[1L]}, \{said[2L]}; \{box_now(t, into)}"
}

///|
/// The second begins when the first has worked out everything and written nothing. With the lock it stands
/// before it until the first is through.
async fn AtOneBox::with_the_lock(
  self : AtOneBox,
  t : @trial.Trial,
) -> (String, Bool) {
  let into = self.box_for_it(t)
  let one = @bench.Stops::new(p => p is BeforeLanding)
  let two = @bench.Stops::new(_ => false)
  let mut passed = false
  let said = ["", ""]
  @async.with_task_group(async fn(group) {
    let first = group.spawn(() => {
      self.puts_in(t, t.under().probed(one.probe()), into, 1L)
    })
    ignore(one.reached())
    let second = group.spawn(() => {
      self.puts_in(t, t.under().probed(two.probe()), into, 2L)
    })
    @async.sleep(300)
    passed = two.seen().iter().any(p => p is BeforeLanding)
    one.let_go()
    said[0] = first.wait()
    said[1] = second.wait()
  })
  ("\{said[0]}, \{said[1]}; \{box_now(t, into)}", passed)
}

///|
/// Without the lock both work out everything, and only then the second writes, and the first after it. Where
/// the first has read the total, the second has to wait for that lock: then the first writes meanwhile.
async fn AtOneBox::without_the_lock(
  self : AtOneBox,
  t : @trial.Trial,
) -> String {
  let into = self.box_for_it(t)
  let engine = (stops : @bench.Stops) => {
    let without = t.under().env.program.rows_for(Total)
    t.under().probed(stops.probe(without~, unchecked=true))
  }
  let one = @bench.Stops::new(p => p is BeforeLanding)
  let two = @bench.Stops::new(p => p is BeforeLanding)
  let said = ["", ""]
  @async.with_task_group(async fn(group) {
    let first = group.spawn(() => self.puts_in(t, engine(one), into, 1L))
    ignore(one.reached())
    let second = group.spawn(() => self.puts_in(t, engine(two), into, 2L))
    ignore(two.reached())
    two.let_go()
    if self.first.0 == "AddsAndReads" {
      @async.sleep(300)
    } else {
      said[1] = second.wait()
    }
    one.let_go()
    said[0] = first.wait()
    said[1] = second.wait()
  })
  "\{said[0]}, \{said[1]}; \{box_now(t, into)}"
}

///|
async test "the row a total is kept in is held, for what is worked out from it and written as it is" {
  @bench.on_postgres("held_totals", async fn(url) {
    let t = @trial.Trial::open(
      [boxes_],
      store=@app.postgres(url),
      starts_at=start,
    )
    let wrong = []
    @async.with_timeout(60_000, async fn() {
      for one in at_one_box {
        let orders = [one.in_line(t, [1L, 2L]), one.in_line(t, [2L, 1L])]
        let (with_it, passed) = one.with_the_lock(t)
        if with_it != orders[0] || passed {
          wrong.push(
            "\{one.what}: with the lock it comes to \{with_it}, and has to come to \{orders[0]}\{if passed { "; nobody waited" } else { "" }}",
          )
        }
        let without = one.without_the_lock(t)
        if orders.contains(without) == one.needs_it {
          wrong.push(
            "\{one.what}: without the lock it comes to \{without}; the orders come to \{orders.join(" / ")}",
          )
        }
      }
    })
    t.close()
    assert_eq(wrong, [])
  })
}
