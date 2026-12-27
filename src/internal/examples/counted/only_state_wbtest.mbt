// The last of the sacks that are open or done, told of the barn they stand in; and then all sacks of a yard go from
// open to done. Nothing the last one is told by has changed.

///|
struct Barn {
  yard : @m.Field[Barn, @m.Id[Hall], @m.Link]
  last : @m.Field[Barn, Int64?, @m.Derived]
}

///|
let barn_pen : @m.Pen[Barn] = @m.pen(@m.name("Barn"), c => {
  yard: c.refers("yard_id", hall.name),
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let barn : @m.Entity[Barn] = barn_pen.entity()

///|
struct Sack {
  yard : @m.Field[Sack, @m.Id[Hall], @m.Link]
  barn : @m.Field[Sack, @m.Id[Barn], @m.Link]
  nr : @m.Field[Sack, Int64, @m.Fixed]
  weight : @m.Field[Sack, Int64, @m.Mutable]
  state : @m.Field[Sack, Phase, @m.Staged]
}

///|
let sack_pen : @m.Pen[Sack] = @m.pen(@m.name("Sack"), c => {
  yard: c.refers("yard_id", hall.name),
  barn: c.refers("barn_id", barn.name),
  nr: c.col("nr", @m.int),
  weight: c.mutable("weight", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let sack : @m.Entity[Sack] = sack_pen.entity()

///|
struct FillsBarns {
  many : @m.Field[FillsBarns, Int64, @m.Told]
  /// All in one barn, or each in its own.
  one : @m.Field[FillsBarns, Bool, @m.Told]
  yards : @m.Appends[FillsBarns, Hall]
  barns : @m.Appends[FillsBarns, Barn]
  sacks : @m.Appends[FillsBarns, Sack]
}

///|
let fills_barns : @m.Interaction[FillsBarns, Unit, @m.System] = @m.interaction(
  "FillsBarns",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    one: i.arg("one", @m.bool),
    yards: i.appends(hall),
    barns: i.appends(barn),
    sacks: i.appends(sack),
  },
  decide=(ctx, args, i) => {
    let at = hall_pen.numbered(ctx, i.yards, [hall.f.state.born(Open)])
    let first = barn_pen.numbered(ctx, i.barns, [barn.f.yard.to(at.id())])
    let out = [at.row(), first.row()]
    for nr in 0L..<args[i.many] {
      let mut its = first
      if nr > 0L && !args[i.one] {
        its = barn_pen.numbered(ctx, i.barns, [barn.f.yard.to(at.id())])
        out.push(its.row())
      }
      out.push(
        sack_pen.row(i.sacks, [
          sack.f.yard.to(at.id()),
          sack.f.barn.to(its.id()),
          sack.f.nr.to(nr),
          sack.f.weight.to(1L),
          sack.f.state.born(Open),
        ]),
      )
    }
    out
  },
)

///|
struct Finishes {
  yard : @m.Field[Finishes, @m.Id[Hall], @m.Told]
}

///|
let finishes : @m.Interaction[Finishes, Unit, @m.System] = @m.interaction(
  "Finishes",
  who=@m.system,
  outcome=@m.done(),
  i => { yard: i.arg_id("yard_id", hall.name, @m.anyones()), },
)

///|
/// By what a sack counts: always; as long as it is open or done; once it has ended; as long as it weighs anything.
#derive(@debug.Debug)
priv enum Counts_ {
  Always_
  OpenOrDone
  Ended_
  Heavy
  /// As long as it is open or done, and what would be taken of most is more than a number can be.
  TooLarge
}

///|
/// `another`: each that is done leaves one more in its barn, which is open.
fn only_state(counts : Counts_, another~ : Bool = false) -> @m.Module {
  @m.module_(
    "only_state",
    [
      hall.part(),
      reeve.part(),
      patron.part(),
      plot.part(),
      barn.part(),
      sack.part(),
      fills_barns.part(),
      finishes.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      let value = (x : @m.Raw[Sack, @m.Plain]) => x[sack.f.nr]
      let order = value
      let by = sack.f.barn
      let of = match counts {
        Always_ => @m.latest(sack, by~, value~, order~)
        OpenOrDone =>
          @m.latest(sack, by~, value~, order~, where_=x => {
            x[sack.f.state].among([Open, Done])
          })
        Ended_ =>
          @m.latest(sack, by~, value~, order~, where_=x => {
            x[sack.f.state].among([Ended])
          })
        TooLarge =>
          @m.latest(
            sack,
            by~,
            value=x => x[sack.f.nr].times(@m.lit(3_000_000_000_000_000_000L)),
            // The one with the least number is the last.
            order=x => @m.lit(0L) - x[sack.f.nr],
            where_=x => x[sack.f.state].among([Open, Done]),
          )
        Heavy =>
          @m.latest(sack, by~, value~, order~, where_=x => {
            x[sack.f.weight].more(@m.lit(0L))
          })
      }
      w.compute(barn.f.last, of)
      w.compute(hall.f.total, @m.count(sack, by=sack.f.yard))
      w.when_asked(finishes, (i, _) => {
        [
          @m.each(
            sack,
            within=sack.f.yard,
            of=e => e[i.yard],
            missing=not_found,
            where_=(_, _) => @m.lit(true),
            // The new ones are of the yard as well.
            through?=if another {
              Some(sack_pen.rows_in_turn(by=[sack.f.nr.rising()]))
            } else {
              None
            },
            (x, _) => {
              let more = [x.set(sack.f.weight, x[sack.f.weight] + @m.lit(1L))]
              if another {
                more.push(
                  sack_pen.born(_ => {
                    [
                      sack.f.yard.from(x[sack.f.yard]),
                      sack.f.barn.from(x[sack.f.barn]),
                      sack.f.nr.from(x[sack.f.nr] + @m.lit(1_000L)),
                      sack.f.weight.from(@m.lit(0L)),
                      sack.f.state.born(Open),
                    ]
                  }),
                )
              }
              @m.always(
                sack_pen.apply(
                  x.moves(sack.f.state, from=[Open], to=Done, or_refuse=over),
                  more~,
                ),
              )
            },
          ),
        ]
      })
    },
  )
}

///|
/// What is wrong once all sacks of a yard are done: read more often where there are more of them, or told wrongly.
async fn all_done(another : Bool) -> Array[String] {
  let wrong = []
  for counts in [Always_, OpenOrDone, Ended_, Heavy] {
    for one in [true, false] {
      let all = []
      for many in [1, 4, 12, 60, 150] {
        let under : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
        let yard = Yard::open(under, only_state(counts, another~), [])
        let system = yard.door.system("the yard")
        let at = yard.does(fills_barns, system, [
            fills_barns.f.many.to(many.to_int64()),
            fills_barns.f.one.to(one),
          ]).born
          .iter()
          .find_first(r => r.entity == "Hall")
          .unwrap().id
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(finishes, system, [finishes.f.yard.to(@m.Id::parse(at))]),
          )
        })
        // By hand: the last of those of the barn that count.
        let fits = match counts {
          Ended_ => "o.\"state\" = 'ended'"
          Heavy => "o.\"weight\" > 0"
          _ => "1 = 1"
        }
        let rows = yard.watched.under.query(
          "SELECT count(*) FROM \"Sack\" l JOIN \"Barn\" b ON b.\"id\" = l.\"barn_id\" WHERE l.\"state\" = 'done' AND coalesce(b.\"last\", -1) = (SELECT coalesce(max(o.\"nr\"), -1) FROM \"Sack\" o WHERE o.\"barn_id\" = b.\"id\" AND \{fits})",
          [],
        )
        all.push((many, sent))
        assert_eq(rows[0].get_at(0), Some(Int(many.to_int64())))
        under.close()
      }
      if told_apart(all) is Some(why) {
        wrong.push(
          "\{@debug.to_string(counts)}, all in one barn \{one}: \{why}",
        )
      }
    }
  }
  wrong
}

///|
async test "only the state is another, and what is told is not looked for again" {
  assert_eq(all_done(false), [])
}

///|
/// The new one is open, so it counts by three of the four, and by one it does not.
async test "a new row that does not count is no reason to look for the last again" {
  assert_eq(all_done(true), [])
}

///|
/// Nobody asks what is taken of a sack that is not the last of its barn, so it may be more than can be told.
async test "what cannot be told of a row that is not the last keeps nobody from writing it" {
  let yard = Yard::open(
    @driver.SqliteDriver::open_memory(),
    only_state(TooLarge),
    [],
  )
  let system = yard.door.system("the yard")
  try {
    let at = yard.does(fills_barns, system, [
        fills_barns.f.many.to(5L),
        fills_barns.f.one.to(true),
      ]).born
      .iter()
      .find_first(r => r.entity == "Hall")
      .unwrap().id
    ignore(yard.does(finishes, system, [finishes.f.yard.to(@m.Id::parse(at))]))
    let rows = yard.watched.under.query(
      "SELECT count(*) FROM \"Sack\" l JOIN \"Barn\" b ON b.\"id\" = l.\"barn_id\" WHERE l.\"state\" = 'done' AND b.\"last\" = 0",
      [],
    )
    assert_eq(rows[0].get_at(0), Some(Int(5L)))
  } catch {
    @run.Stop::Broken(why) => fail(why)
    error => raise error
  }
}
