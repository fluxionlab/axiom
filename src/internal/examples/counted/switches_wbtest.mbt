// Every way of coming by many rows, together with everything that can hang on each of them: what the decision has
// gone by, what a door, a set and a check are told by, whose the content is, and what is told by the rows. How many
// statements it takes must not go by how many rows there are, whichever of these come together.

///|
/// How the many are dealt with.
#derive(Eq, @debug.Debug)
priv enum Deals {
  /// They are handed over by the decision.
  Hands
  /// They are handed over once more, and are there already.
  Again
  /// One rule goes through all of them and changes a number, or their state, or takes them away, or makes them point
  /// at another row.
  Changes
  Enters
  Removes
  Points
  /// Many causes, and each makes one, makes sure of one, or goes through those below it.
  Makes
  Sure
  Below
}

///|
/// How far away what tells is: not asked at all, on the row itself, one row up, two rows up.
#derive(Eq, @debug.Debug)
priv enum Far {
  Not
  Own
  One
  Two
}

///|
/// What the decision has gone by.
#derive(Eq, @debug.Debug)
priv enum Looks {
  Nothing
  /// All crops of the hall for which something holds that is so far away.
  Set(Far)
  /// The same, and of each what is looked up in the row above.
  Seen
  /// Each plot by its id, and what is told by its crops.
  Plots
}

///|
#derive(Eq, @debug.Debug)
priv enum Whose {
  Nobodys
  Somebodys
  /// Of somebody who was erased before.
  Erased
}

///|
#derive(Eq, @debug.Debug)
priv struct Switches {
  deals : Deals
  looks : Looks
  door : Far
  among : Far
  check : Bool
  whose : Whose
  /// Whether something is told by the crops: how many of a hall, and the latest of a plot.
  told : Bool
}

///|
struct Hall {
  total : @m.Field[Hall, Int64, @m.Derived]
  state : @m.Field[Hall, Phase, @m.Staged]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  total: c.derived("total", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
struct Reeve {
  level : @m.Field[Reeve, Int64, @m.Mutable]
}

///|
let reeve_pen : @m.Pen[Reeve] = @m.pen(@m.name("Reeve"), c => {
  level: c.mutable("level", @m.int),
})

///|
let reeve : @m.Entity[Reeve] = reeve_pen.entity()

///|
struct Plot {
  hall : @m.Field[Plot, @m.Id[Hall], @m.Link]
  reeve : @m.Field[Plot, @m.Id[Reeve], @m.Link]
  owner : @m.Field[Plot, @m.Id[Patron], @m.Link]
  level : @m.Field[Plot, Int64, @m.Mutable]
  last : @m.Field[Plot, Int64?, @m.Derived]
  state : @m.Field[Plot, Phase, @m.Staged]
}

///|
let plot_pen : @m.Pen[Plot] = @m.pen(@m.name("Plot"), c => {
  hall: c.refers("hall_id", hall.name),
  reeve: c.refers("reeve_id", reeve.name),
  owner: c.refers("owner_id", patron.name),
  level: c.mutable("level", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let plot : @m.Entity[Plot] = plot_pen.entity()

///|
struct Crop {
  hall : @m.Field[Crop, @m.Id[Hall], @m.Link]
  plot : @m.Field[Crop, @m.Id[Plot], @m.Link]
  k : @m.Field[Crop, Int64, @m.Fixed]
  n : @m.Field[Crop, Int64, @m.Kept]
  body : @m.Field[Crop, @m.Personal[String], @m.Fixed]?
  seen : @m.Field[Crop, Int64, @m.Derived]
  now : @m.Field[Crop, @m.Points[Plot]?, @m.Kept]
  state : @m.Field[Crop, Phase, @m.Staged]
}

///|
fn Switches::crops(self : Switches) -> @m.Pen[Crop] {
  @m.pen(
    @m.name("Crop"),
    c => {
      let on = c.refers("plot_id", plot.name)
      {
        hall: c.refers("hall_id", hall.name),
        plot: on,
        k: c.col("k", @m.int),
        n: c.kept("n", @m.int, starts=1L),
        body: if self.whose is Nobodys {
          None
        } else {
          Some(
            c.held_by(
              c.col("body", @m.personal(@m.text(least=1, most=200))),
              on.then(plot.f.owner),
            ),
          )
        },
        seen: c.derived("seen", @m.int),
        now: c.kept(
          "now_id",
          @m.opt(@m.points_to(plot.name, why="it is moved about")),
          starts=None,
        ),
        state: c.state("state", all=[Open, Done, Ended], born=[Open]),
      }
    },
    keys=c => [@m.key([c.plot.col(), c.k.col()], replays=true, or_refuse=over)],
    checks=c => {
      if self.check {
        [@m.check(h => h[c.seen].at_most(@m.lit(9L)), or_refuse=full)]
      } else {
        []
      }
    },
  )
}

///|
/// What holds of every crop there is. Over a reference it is asked by a condition that has a name.
fn[V] Far::of_crop(
  self : Far,
  crop : @m.Entity[Crop],
  x : @m.Raw[Crop, V],
) -> @m.Expr[Crop, V, Bool] {
  match self {
    Not => @m.lit(true)
    Own => x[crop.f.k].at_least(@m.lit(0L))
    One =>
      x.holds(
        @m.condition("on_a_plot", of=crop, x => {
          x[crop.f.plot.then(plot.f.level)].at_least(@m.lit(0L))
        }),
      )
    Two =>
      x.holds(
        @m.condition("under_a_reeve", of=crop, x => {
          x[crop.f.plot.then(plot.f.reeve).then(reeve.f.level)].at_least(
            @m.lit(0L),
          )
        }),
      )
  }
}

///|
struct Farms {
  many : @m.Field[Farms, Int64, @m.Told]
  halls : @m.Appends[Farms, Hall]
  reeves : @m.Appends[Farms, Reeve]
  patrons : @m.Appends[Farms, Patron]
  plots : @m.Appends[Farms, Plot]
}

///|
/// A hall with so many plots, each of somebody else and with a reeve of its own.
let farms : @m.Interaction[Farms, Unit, @m.System] = @m.interaction(
  "Farms",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    halls: i.appends(hall),
    reeves: i.appends(reeve),
    patrons: i.appends(patron),
    plots: i.appends(plot),
  },
  decide=(ctx, args, i) => {
    let at = hall_pen.numbered(ctx, i.halls, [hall.f.state.born(Open)])
    let out = [at.row()]
    for _ in 0L..<args[i.many] {
      let r = reeve_pen.numbered(ctx, i.reeves, [reeve.f.level.to(1L)])
      let p = patron_pen.numbered(ctx, i.patrons, [
        patron.f.name.to(@m.Personal::of("Bea")),
        patron.f.state.born(Open),
      ])
      out.append([
        r.row(),
        p.row(),
        plot_pen.row(i.plots, [
          plot.f.hall.to(at.id()),
          plot.f.reeve.to(r.id()),
          plot.f.owner.to(p.id()),
          plot.f.level.to(1L),
          plot.f.state.born(Open),
        ]),
      ])
    }
    out
  },
)

///|
struct Runs {
  hall : @m.Field[Runs, @m.Id[Hall], @m.Told]
  plots : @m.Field[Runs, Array[@m.Id[Plot]], @m.Told]
  k : @m.Field[Runs, Int64, @m.Told]
  set : @m.ProtectsSet[Runs, Crop, Hall]?
  each : @m.Protects[Runs, Plot]?
  /// Only where it does hand over some: a rule that goes through them would have to come before or after these.
  rows : @m.Appends[Runs, Crop]?
}

///|
/// Goes by what it is to look at first, and then hands over a crop of this number for each of the plots that are
/// named, if that is how they are dealt with.
fn Switches::runs(
  self : Switches,
  name : String,
  pen : @m.Pen[Crop],
  hands~ : Bool,
) -> @m.Interaction[Runs, Unit, @m.System] {
  let crop = pen.entity()
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      let set = (far : Far, columns : (Crop) -> Array[@m.Col[Crop]]) => {
        Some(
          i.protects_set(
            crop,
            within=x => x.hall,
            where_=(x, _) => far.of_crop(crop, x),
            may_grow="what it adds itself is no news to it",
            columns,
          ),
        )
      }
      {
        hall: i.arg_id("hall_id", hall.name, @m.anyones()),
        plots: i.arg_ids(
          "plot_ids",
          plot.name,
          @m.anyones().on_its_own(why="nobody asks for the hall of a plot here"),
        ),
        k: i.arg("k", @m.int),
        set: match self.looks {
          Set(far) => set(far, x => [x.k.col()])
          Seen => set(Not, x => [x.k.col(), x.seen.col()])
          _ => None
        },
        each: if self.looks is Plots {
          Some(i.protects(plot, p => [p.level.col()]))
        } else {
          None
        },
        rows: if hands {
          Some(i.appends(crop))
        } else {
          None
        },
      }
    },
    decide=(ctx, args, i) => {
      if i.set is Some(set) {
        ignore(ctx.all(set, args[i.hall]))
      }
      if i.each is Some(each) {
        ignore(ctx.many(each, args[i.plots]))
      }
      guard i.rows is Some(rows) else { return [] }
      args[i.plots].map(at => {
        let cells = [
          crop.f.hall.to(args[i.hall]),
          crop.f.plot.to(at),
          crop.f.k.to(args[i.k]),
          crop.f.state.born(Open),
        ]
        if crop.f.body is Some(body) {
          cells.push(body.to(@m.Personal::of("a word")))
        }
        pen.row(rows, cells)
      })
    },
  )
}

///|
fn Switches::module_(
  self : Switches,
) -> (
  @m.Module,
  @m.Interaction[Runs, Unit, @m.System],
  @m.Interaction[Runs, Unit, @m.System],
) {
  let pen = self.crops()
  let crop = pen.entity()
  let quiet = { ..self, looks: Nothing, }
  let sows = quiet.runs("Sows", pen, hands=true)
  let runs = self.runs("Runs", pen, hands=self.deals is (Hands | Again))
  let through = (
    w : @m.Wiring,
    does : (@m.Host[Crop, Runs]) -> @m.Cases[Crop, Runs],
  ) => {
    w.when_asked(runs, (i, _) => {
      [
        @m.each(
          crop,
          within=crop.f.hall,
          of=e => e[i.hall],
          missing=not_found,
          where_=(x, _) => self.among.of_crop(crop, x),
          (x, _) => does(x),
        ),
      ]
    })
  }
  let by_plot = (w : @m.Wiring, step : @m.Step[Plot]) => {
    w.when_asked(runs, (i, _) => {
      [
        @m.each(
          plot,
          within=plot.f.hall,
          of=e => e[i.hall],
          missing=not_found,
          where_=(p, _) => p[plot.f.state].among([Open]),
          (p, _) => goes(plot_pen, p, plot.f.state, Done),
        ),
      ]
    })
    w.on(plot.f.state.enters(Done), [step])
  }
  let module_ = @m.module_(
    "switches",
    [
      hall.part(),
      reeve.part(),
      patron.part(),
      plot.part(),
      crop.part(),
      farms.part(),
      sows.part(),
      runs.part(),
      leaves.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.compute(crop.f.seen, @m.lookup(crop.f.plot.then(plot.f.level)))
      w.compute(
        hall.f.total,
        @m.count(crop, by=crop.f.hall, where_=x => {
          if self.told {
            x[crop.f.state].among([Open])
          } else {
            @m.lit(true)
          }
        }),
      )
      w.compute(
        plot.f.last,
        @m.latest(crop, by=crop.f.plot, value=x => x[crop.f.n], order=x => {
          x[crop.f.k]
        }),
      )
      w.when_asked(leaves, (i, _) => {
        [
          @m.at(
            patron,
            e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
            (x, _) => goes(patron_pen, x, patron.f.state, Done),
          ),
        ]
      })
      match self.deals {
        Hands | Again => ()
        Changes =>
          through(w, x => {
            @m.always(pen.apply(x.set(crop.f.n, x[crop.f.n] + @m.lit(1L))))
          })
        Enters => through(w, x => goes(pen, x, crop.f.state, Done))
        Removes => through(w, x => @m.always(pen.apply(x.remove())))
        Points =>
          through(w, x => {
            @m.always(
              pen.apply(x.set(crop.f.now, @m.some(x[crop.f.plot].pointer()))),
            )
          })
        Makes =>
          by_plot(
            w,
            @m.at(plot, _ => @m.own_row(), (p, _) => {
              pen.in_turn(
                @m.always(
                  pen.births(h => {
                    let cells = [
                      crop.f.hall.from(h[plot.f.hall]),
                      crop.f.plot.from(p.id()),
                      crop.f.k.from(@m.lit(3L)),
                      crop.f.state.born(Open),
                    ]
                    if crop.f.body is Some(body) {
                      cells.push(body.from(p[plot.f.owner.then(patron.f.name)]))
                    }
                    cells
                  }),
                ),
              )
            }),
          )
        Sure =>
          by_plot(
            w,
            @m.at(
              crop,
              e => {
                @m.by_key(
                  [crop.f.plot.matches(e.id()), crop.f.k.matches(@m.lit(1L))],
                  missing=@m.refuse(not_found),
                )
              },
              (x, _) => {
                pen.in_turn(
                  @m.always(
                    pen.apply(x.set(crop.f.n, x[crop.f.n] + @m.lit(1L))),
                  ),
                )
              },
            ),
          )
        Below =>
          by_plot(
            w,
            @m.each(
              crop,
              within=crop.f.plot,
              of=e => e.id(),
              where_=(x, _) => self.among.of_crop(crop, x),
              (x, _) => {
                pen.in_turn(
                  @m.always(
                    pen.apply(x.set(crop.f.n, x[crop.f.n] + @m.lit(1L))),
                  ),
                )
              },
            ),
          )
      }
      if !(self.door is Not) {
        // Never shut; whether it is has to be told of every plot a crop comes to.
        w.on(plot.f.state.enters(Ended), [
          @m.each(
            crop,
            within=crop.f.plot,
            of=e => e.id(),
            where_=(x, _) => x[crop.f.state].among([Open]),
            door=@m.closed(
              (p, _) => {
                let level = match self.door {
                  Two => p[plot.f.reeve.then(reeve.f.level)]
                  _ => p[plot.f.level]
                }
                level.at_least(@m.lit(9L)) | p[plot.f.state].among([Ended])
              },
              or_refuse=over,
            ),
            (x, _) => goes(pen, x, crop.f.state, Ended),
          ),
        ])
      }
    },
  )
  (module_, sows, runs)
}

///|
/// All there are, those with little in them first.
fn all_switches() -> Array[Switches] {
  let out = []
  for
    deals in [
      Deals::Hands,
      Again,
      Changes,
      Enters,
      Removes,
      Points,
      Makes,
      Sure,
      Below,
    ] {
    for
      looks in [
        Looks::Nothing,
        Set(Not),
        Set(Own),
        Set(One),
        Set(Two),
        Seen,
        Plots,
      ] {
      for door in [Far::Not, One, Two] {
        for among in [Far::Not, Own, One, Two] {
          // Only where a rule goes through a set.
          guard among is Not || !(deals is (Hands | Again | Makes | Sure)) else {
            continue
          }
          for check in [false, true] {
            for whose in [Whose::Nobodys, Somebodys, Erased] {
              // What is told once more cannot be held against what has been erased.
              guard !(deals is Again && whose is Erased) else { continue }
              for told in [false, true] {
                out.push({ deals, looks, door, among, check, whose, told, })
              }
            }
          }
        }
      }
    }
  }
  out
}

///|
/// How much hangs on the rows beside what is done to them.
fn Switches::weight(self : Switches) -> Int32 {
  [
    !(self.looks is Nothing),
    !(self.door is Not),
    !(self.among is Not),
    self.check,
    !(self.whose is Nobodys),
    self.told,
  ]
  .iter()
  .filter(on => on)
  .count()
}

///|
/// What it sends when it is about so many rows, and how many of them have come to what was to be done to them.
async fn Switches::sends(
  self : Switches,
  under : &@driver.DatabaseDriver,
  many : Int32,
) -> (Array[Sent], Int64) {
  let (module_, sows, runs) = self.module_()
  let yard = Yard::open(under, module_, [])
  let system = yard.door.system("the yard")
  let born = yard.does(farms, system, [farms.f.many.to(many.to_int64())]).born
  let of = (entity : String) => {
    born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
  }
  let at = of("Hall")[0]
  let plots = of("Plot")
  if self.whose is Erased {
    for id in of("Patron") {
      ignore(yard.does(leaves, system, [leaves.f.patron.to(@m.Id::parse(id))]))
    }
  }
  let does = async fn(
    which : @m.Interaction[Runs, Unit, @m.System],
    k : Int64,
  ) {
    yard.does(which, system, [
      which.f.hall.to(@m.Id::parse(at)),
      which.f.plots.to(plots.map(id => @m.Id::parse(id))),
      which.f.k.to(k),
    ])
  }
  ignore(does(sows, 1L))
  let sent = yard.watched.during(() => {
    ignore(does(runs, if self.deals is Hands { 2L } else { 1L }))
  })
  let (of, left) = match self.deals {
    Hands => ("\"k\" = 2", 2)
    // None has come beside those that were there.
    Again => ("\"k\" = 1", 1)
    Changes | Sure | Below => ("\"n\" = 2", 1)
    Enters => ("\"state\" = 'done'", 1)
    Removes => ("1 = 0", 0)
    Points => ("\"now_id\" = \"plot_id\"", 1)
    Makes => ("\"k\" = 3", 2)
  }
  guard yard.watched.under.query(
      "SELECT count(CASE WHEN \{of} THEN 1 END), count(*) FROM \"Crop\"",
      [],
    )
    is [row] &&
    (row.get_at(0), row.get_at(1)) is (Some(Int(done)), Some(Int(all))) else {
    fail("nothing is said")
  }
  yard.watched.under.close()
  let all_there = all == (left * many).to_int64()
  (
    sent,
    if !all_there {
      -1L
    } else if self.deals is Removes {
      many.to_int64()
    } else {
      done
    },
  )
}

///|
/// `AXIOM_SWITCHES`: `n/m`, every m-th of all there are from the n-th on; otherwise those where no more than two
/// things hang on the rows. `AXIOM_SWITCHES_ON=pg`: on PostgreSQL.
async test "whichever come together, it takes as many statements for one row as for twelve" {
  let all = all_switches()
  let some = match @env.get_env_var("AXIOM_SWITCHES") {
    Some(part) => {
      guard part.split("/").to_array() is [n, m] else { fail("n/m") }
      let (n, m) = (@string.parse_int(n), @string.parse_int(m))
      let out = []
      for i, one in all {
        if i % m == n {
          out.push(one)
        }
      }
      out
    }
    None => all.filter(one => one.weight() <= 2)
  }
  let on_pg = @env.get_env_var("AXIOM_SWITCHES_ON") is Some("pg")
  let on = async fn(
    run : async (&@driver.DatabaseDriver) -> (Array[Sent], Int64),
  ) -> (Array[Sent], Int64) {
    guard on_pg else { return run(@driver.SqliteDriver::open_memory()) }
    let mut out = ([], 0L)
    let mut opened = false
    @bench.on_postgres("switches", async fn(url) {
      opened = true
      out = run(@driver.PostgresDriver::open(url, max_connections=2))
    })
    guard opened else { fail("PostgreSQL is asked for and is not there") }
    out
  }
  let uneven = []
  // Those that did not come to what was to be done have shown nothing by taking the same.
  let undone = []
  for one in some {
    let sent = []
    let name = @debug.to_string(one)
    for many in [1, 4, 12] {
      let (its, done) = on(under => one.sends(under, many)) catch {
        @run.Stop::Refused(why, at~, ..) => {
          undone.push("\{name} \{many}: refused, \{why.code} at \{at}")
          break
        }
        @run.Stop::Broken(why) | @run.Stop::Again(why) => {
          undone.push("\{name} \{many}: \{why}")
          break
        }
        error => {
          undone.push("\{name} \{many}: \{error}")
          break
        }
      }
      if done != many.to_int64() {
        undone.push("\{name} \{many}: done to \{done}")
        break
      }
      sent.push((many, its))
    }
    if sent.length() == 3 && told_apart(sent) is Some(why) {
      uneven.push("\{name} \{why}")
    }
  }
  if @env.get_env_var("AXIOM_SWITCHES") is Some(_) {
    println(
      "SWITCHES \{some.length()} of \{all.length()}, not done \{undone.length()}, uneven \{uneven.length()}",
    )
    for one in undone {
      println("UNDONE \{one}")
    }
    for one in uneven {
      println("UNEVEN \{one}")
    }
  }
  let wrong = [..undone, ..uneven]
  assert_true(
    wrong.is_empty(),
    msg="\{wrong.length()} of \{some.length()}:\n\{wrong[:wrong.length().min(5)].to_owned().join("\n")}",
  )
}
