// The last of the loads that are open or done, told of the bin they stand in; and then all loads of a yard go from
// open to done. Nothing the last one is told by has changed.

///|
struct Bin {
  yard : @m.Field[Bin, @m.Id[Hall], @m.Link]
  last : @m.Field[Bin, Int64?, @m.Derived]
}

///|
let bin_pen : @m.Pen[Bin] = @m.pen(@m.name("Bin"), c => {
  yard: c.refers("yard_id", hall.name),
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let bin : @m.Entity[Bin] = bin_pen.entity()

///|
struct Load {
  yard : @m.Field[Load, @m.Id[Hall], @m.Link]
  bin : @m.Field[Load, @m.Id[Bin], @m.Link]
  nr : @m.Field[Load, Int64, @m.Fixed]
  weight : @m.Field[Load, Int64, @m.Mutable]
  state : @m.Field[Load, Phase, @m.Staged]
}

///|
let load_pen : @m.Pen[Load] = @m.pen(@m.name("Load"), c => {
  yard: c.refers("yard_id", hall.name),
  bin: c.refers("bin_id", bin.name),
  nr: c.col("nr", @m.int),
  weight: c.mutable("weight", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let load : @m.Entity[Load] = load_pen.entity()

///|
struct FillsBins {
  many : @m.Field[FillsBins, Int64, @m.Told]
  /// All in one bin, or each in its own.
  one : @m.Field[FillsBins, Bool, @m.Told]
  yards : @m.Appends[FillsBins, Hall]
  bins : @m.Appends[FillsBins, Bin]
  loads : @m.Appends[FillsBins, Load]
}

///|
let fills_bins : @m.Interaction[FillsBins, Unit, @m.System] = @m.interaction(
  "FillsBins",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    one: i.arg("one", @m.bool),
    yards: i.appends(hall),
    bins: i.appends(bin),
    loads: i.appends(load),
  },
  decide=(ctx, args, i) => {
    let at = hall_pen.numbered(ctx, i.yards, [hall.f.state.born(Open)])
    let first = bin_pen.numbered(ctx, i.bins, [bin.f.yard.to(at.id())])
    let out = [at.row(), first.row()]
    for nr in 0L..<args[i.many] {
      let mut its = first
      if nr > 0L && !args[i.one] {
        its = bin_pen.numbered(ctx, i.bins, [bin.f.yard.to(at.id())])
        out.push(its.row())
      }
      out.push(
        load_pen.row(i.loads, [
          load.f.yard.to(at.id()),
          load.f.bin.to(its.id()),
          load.f.nr.to(nr),
          load.f.weight.to(1L),
          load.f.state.born(Open),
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
/// By what a load counts: always; as long as it is open or done; once it has ended; as long as it weighs anything.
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
/// `another`: each that is done leaves one more in its bin, which is open.
fn only_state(counts : Counts_, another~ : Bool = false) -> @m.Module {
  @m.module_(
    "only_state",
    [
      hall.part(),
      reeve.part(),
      patron.part(),
      plot.part(),
      bin.part(),
      load.part(),
      fills_bins.part(),
      finishes.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      let value = (x : @m.Raw[Load, @m.Plain]) => x[load.f.nr]
      let order = value
      let by = load.f.bin
      let of = match counts {
        Always_ => @m.latest(load, by~, value~, order~)
        OpenOrDone =>
          @m.latest(load, by~, value~, order~, where_=x => {
            x[load.f.state].among([Open, Done])
          })
        Ended_ =>
          @m.latest(load, by~, value~, order~, where_=x => {
            x[load.f.state].among([Ended])
          })
        TooLarge =>
          @m.latest(
            load,
            by~,
            value=x => x[load.f.nr].times(@m.lit(3_000_000_000_000_000_000L)),
            // The one with the least number is the last.
            order=x => @m.lit(0L) - x[load.f.nr],
            where_=x => x[load.f.state].among([Open, Done]),
          )
        Heavy =>
          @m.latest(load, by~, value~, order~, where_=x => {
            x[load.f.weight].more(@m.lit(0L))
          })
      }
      w.compute(bin.f.last, of)
      w.compute(hall.f.total, @m.count(load, by=load.f.yard))
      w.when_asked(finishes, (i, _) => {
        [
          @m.each(
            load,
            within=load.f.yard,
            of=e => e[i.yard],
            missing=not_found,
            where_=(_, _) => @m.lit(true),
            // The new ones are of the yard as well.
            through?=if another {
              Some(load_pen.rows_in_turn(by=[load.f.nr.rising()]))
            } else {
              None
            },
            (x, _) => {
              let more = [x.set(load.f.weight, x[load.f.weight] + @m.lit(1L))]
              if another {
                more.push(
                  load_pen.born(_ => {
                    [
                      load.f.yard.from(x[load.f.yard]),
                      load.f.bin.from(x[load.f.bin]),
                      load.f.nr.from(x[load.f.nr] + @m.lit(1_000L)),
                      load.f.weight.from(@m.lit(0L)),
                      load.f.state.born(Open),
                    ]
                  }),
                )
              }
              @m.always(
                load_pen.apply(
                  x.moves(load.f.state, from=[Open], to=Done, or_refuse=over),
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
/// What is wrong once all loads of a yard are done: read more often where there are more of them, or told wrongly.
async fn all_done(another : Bool) -> Array[String] {
  let wrong = []
  for counts in [Always_, OpenOrDone, Ended_, Heavy] {
    for one in [true, false] {
      let all = []
      for many in [1, 4, 12, 60, 150] {
        let under : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
        let yard = Yard::open(under, only_state(counts, another~), [])
        let system = yard.door.system("the yard")
        let at = yard.does(fills_bins, system, [
            fills_bins.f.many.to(many.to_int64()),
            fills_bins.f.one.to(one),
          ]).born
          .iter()
          .find_first(r => r.entity == "Hall")
          .unwrap().id
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(finishes, system, [finishes.f.yard.to(@m.Id::parse(at))]),
          )
        })
        // By hand: the last of those of the bin that count.
        let fits = match counts {
          Ended_ => "o.\"state\" = 'ended'"
          Heavy => "o.\"weight\" > 0"
          _ => "1 = 1"
        }
        let rows = yard.watched.under.query(
          "SELECT count(*) FROM \"Load\" l JOIN \"Bin\" b ON b.\"id\" = l.\"bin_id\" WHERE l.\"state\" = 'done' AND coalesce(b.\"last\", -1) = (SELECT coalesce(max(o.\"nr\"), -1) FROM \"Load\" o WHERE o.\"bin_id\" = b.\"id\" AND \{fits})",
          [],
        )
        all.push((many, sent))
        assert_eq(rows[0].get_at(0), Some(Int(many.to_int64())))
        under.close()
      }
      if told_apart(all) is Some(why) {
        wrong.push("\{@debug.to_string(counts)}, all in one bin \{one}: \{why}")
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
/// Nobody asks what is taken of a load that is not the last of its bin, so it may be more than can be told.
async test "what cannot be told of a row that is not the last keeps nobody from writing it" {
  let yard = Yard::open(
    @driver.SqliteDriver::open_memory(),
    only_state(TooLarge),
    [],
  )
  let system = yard.door.system("the yard")
  try {
    let at = yard.does(fills_bins, system, [
        fills_bins.f.many.to(5L),
        fills_bins.f.one.to(true),
      ]).born
      .iter()
      .find_first(r => r.entity == "Hall")
      .unwrap().id
    ignore(yard.does(finishes, system, [finishes.f.yard.to(@m.Id::parse(at))]))
    let rows = yard.watched.under.query(
      "SELECT count(*) FROM \"Load\" l JOIN \"Bin\" b ON b.\"id\" = l.\"bin_id\" WHERE l.\"state\" = 'done' AND b.\"last\" = 0",
      [],
    )
    assert_eq(rows[0].get_at(0), Some(Int(5L)))
  } catch {
    @run.Stop::Broken(why) => fail(why)
    error => raise error
  }
}
