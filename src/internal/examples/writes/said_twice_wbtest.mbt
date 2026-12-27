// The same thing is said twice: by asking whether the very row still counts, and by writing out what that asks.
// Wherever it is said and whatever it goes by, the two come to the same: what is answered, what is stored, what
// is on record and what is locked. Or the first is not opened, and it is told why. Each case is an application of
// its own in which nothing else goes by the same columns: what stands beside it could bring the locks along.

///|
/// Where the condition is written.
#derive(Eq, Debug)
priv enum Stands {
  Counted
  Summed
  Last
  First
  /// What the last one is worth, and which of them is the last.
  Valued
  Ranked
  Checked
  /// The rows of a sweep behind which the door is shut, and of one behind which it is not.
  Closing
  Sweeping
  /// The rows a decision has read all of.
  Reading
  /// The rows of which there must be none.
  Lacking
}

///|
/// What the condition goes by.
#derive(Eq, Debug)
priv enum Goes {
  Stored
  /// The same, in a smaller group.
  Smaller
  /// The same, by way of another who that is the very row.
  Nested
  LookedUp
  /// How many rows point at it.
  OwnTotal
  /// Another row, which this one points at.
  AnothersRow
}

///|
struct Gang {
  most : @m.Field[Gang, Int64, @m.Mutable]
  over : @m.Field[Gang, Bool, @m.Mutable]
  total : @m.Field[Gang, Int64, @m.Derived]
  at_end : @m.Field[Gang, Int64?, @m.Derived]
}

///|
struct Chief {
  slips : @m.Field[Chief, Int64, @m.Mutable]
}

///|
struct Digger {
  gang : @m.Field[Digger, @m.Id[Gang], @m.Link]
  chief : @m.Field[Digger, @m.Id[Chief], @m.Link]
  slips : @m.Field[Digger, Int64, @m.Mutable]
  worth : @m.Field[Digger, Int64, @m.Fixed]
  paid : @m.Field[Digger, Int64, @m.Mutable]
  most : @m.Field[Digger, Int64, @m.Derived]
  scars : @m.Field[Digger, Int64, @m.Derived]
}

///|
struct Scar {
  of : @m.Field[Scar, @m.Id[Digger], @m.Link]
}

///|
/// How many the decision has found.
struct Headcount {
  gang : @m.Field[Headcount, @m.Id[Gang], @m.Link]
  n : @m.Field[Headcount, Int64, @m.Fixed]
}

///|
let headcount : @m.Pen[Headcount] = @m.pen(@m.name("Headcount"), c => {
  gang: c.refers("gang_id", gang_of(Checked).entity().name),
  n: c.col("n", @m.int),
})

///|
let over_full : @m.Refusal = @m.refusal("too_many")

///|
let is_over : @m.Refusal = @m.refusal("is_over")

///|
let chief_pen : @m.Pen[Chief] = @m.pen(@m.name("Chief"), c => {
  slips: c.mutable("slips", @m.int),
})

///|
let chief : @m.Entity[Chief] = chief_pen.entity()

///|
/// All the declarations of one case. A column that nothing in it needs is not declared.
priv struct Case {
  stands : Stands
  goes : Goes
  through : Bool
  gang : @m.Entity[Gang]
  digger : @m.Entity[Digger]
  scar : @m.Entity[Scar]
  gangs : @m.Pen[Gang]
  diggers : @m.Pen[Digger]
  scars : @m.Pen[Scar]
}

///|
/// `bounded`: there are at most 100 of those who count.
fn gang_of(stands : Stands, bounded~ : Bool = false) -> @m.Pen[Gang] {
  let build = (total : Bool, at_end : Bool, other : Gang?) => {
    @m.pen(
      @m.name("Gang"),
      c => {
        most: c.mutable("most", @m.int),
        over: c.mutable("over", @m.bool),
        total: match other {
          Some(f) if !total => f.total
          _ => c.derived("total", @m.int)
        },
        at_end: match other {
          Some(f) if !at_end => f.at_end
          _ => c.derived("at_end", @m.opt(@m.int))
        },
      },
      checks=g => {
        if bounded && total && !(other is None) {
          [@m.check(x => x[g.total].at_most(@m.lit(100)), or_refuse=over_full)]
        } else {
          []
        }
      },
    )
  }
  build(
    stands is (Counted | Summed),
    stands is (Last | First | Valued | Ranked),
    Some(build(true, true, None).entity().f),
  )
}

///|
fn digger_of(
  gang : @m.Entity[Gang],
  goes : Goes,
  checks : (Digger) -> Array[@m.Check[Digger]],
) -> @m.Pen[Digger] {
  let build = (
    all : Bool,
    other : Digger?,
    checks : (Digger) -> Array[@m.Check[Digger]],
  ) => {
    @m.pen(
      @m.name("Digger"),
      c => {
        gang: c.refers("gang_id", gang.name),
        chief: c.refers("chief_id", chief.name),
        slips: c.mutable("slips", @m.int),
        worth: c.col("worth", @m.int),
        paid: c.mutable("paid", @m.int),
        most: match other {
          Some(f) if !all && goes != LookedUp => f.most
          _ => c.derived("most", @m.int)
        },
        scars: match other {
          Some(f) if !all && goes != OwnTotal => f.scars
          _ => c.derived("scars", @m.int)
        },
      },
      checks~,
    )
  }
  build(false, Some(build(true, None, _ => []).entity().f), checks)
}

///|
/// The condition as `live=` or `only` says it, of the row itself or of whom it points at.
fn[H, V] Goes::counts(
  self : Goes,
  digger : @m.Entity[Digger],
  id : @m.Expr[H, V, @m.Id[Digger]],
  chief_id : () -> @m.Expr[H, V, @m.Id[Chief]],
) -> @m.Expr[H, V, Bool] {
  let f = digger.f
  let live = (
    cond : (@m.Me[@m.Plain, Digger]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
  ) => @m.callers("digger", of=digger, live=me => [(cond(me), shut_)])
  // What he is worth never changes, so that nothing but the smaller group goes by his slips.
  let all = live(me => me[f.worth].less(@m.lit(1000)))
  let careful = all.only(
    "careful",
    me => me[f.slips].less(@m.lit(3)),
    or_refuse=shut_,
  )
  match self {
    Stored => live(me => me[f.slips].less(@m.lit(3))).is_live(id)
    Smaller => careful.is_live(id)
    Nested =>
      all
      .only("vouched", me => careful.is_live(me.id()), or_refuse=shut_)
      .is_live(id)
    LookedUp => live(me => me[f.slips].at_most(me[f.most])).is_live(id)
    OwnTotal => live(me => me[f.scars].less(@m.lit(2))).is_live(id)
    AnothersRow =>
      chiefs
      .only("careful", me => me[chief.f.slips].less(@m.lit(3)), or_refuse=shut_)
      .is_live(chief_id())
  }
}

///|
/// Whether it can be written out at all. In a total and in what a set is chosen by, neither what is computed nor
/// another row can: the types do not let it.
fn can_be_written(stands : Stands, goes : Goes) -> Bool {
  goes is (Stored | Smaller | Nested) ||
  (stands is Checked && goes is (LookedUp | OwnTotal))
}

///|
fn Case::of(
  stands : Stands,
  goes : Goes,
  through : Bool,
  bounded~ : Bool = false,
) -> Case {
  let gangs = gang_of(stands, bounded~)
  let gang = gangs.entity()
  let bare = digger_of(gang, goes, _ => []).entity()
  let diggers = digger_of(gang, goes, p => {
    if stands != Checked {
      return []
    }
    [
      @m.check(
        x => {
          if through {
            goes.counts(bare, x.id(), () => x[p.chief])
          } else {
            match goes {
              LookedUp => x[p.slips].at_most(x[p.most])
              OwnTotal => x[p.scars].less(@m.lit(2))
              _ => x[p.slips].less(@m.lit(3))
            }
          }
        },
        or_refuse=over_full,
      ),
    ]
  })
  let digger = diggers.entity()
  let scars : @m.Pen[Scar] = @m.pen(@m.name("Scar"), c => {
    of: c.refers("digger_id", digger.name, on_remove=RemoveToo),
  })
  {
    stands,
    goes,
    through,
    gang,
    digger,
    scar: scars.entity(),
    gangs,
    diggers,
    scars,
  }
}

///|
/// The condition, of a row among several.
fn[V] Case::fits(
  self : Case,
  p : @m.Raw[Digger, V],
) -> @m.Expr[Digger, V, Bool] {
  let f = self.digger.f
  if self.through {
    self.goes.counts(self.digger, p.id(), () => p[f.chief])
  } else {
    p[f.slips].less(@m.lit(3))
  }
}

///|
/// What an interaction of these cases names: a row, another one, and a number.
struct Does[A, B] {
  of : @m.Field[Does[A, B], @m.Id[A], @m.Told]
  also : @m.Field[Does[A, B], @m.Id[B], @m.Told]
  n : @m.Field[Does[A, B], Int64, @m.Told]
}

///|
fn[A, B] does(
  name : String,
  a : @m.Entity[A],
  b : @m.Entity[B],
) -> @m.Interaction[Does[A, B], Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    of: i.arg_id("of_id", a.name, @m.anyones()),
    also: i.arg_id(
      "also_id",
      b.name,
      @m.anyones().on_its_own(why="they need not belong together"),
    ),
    n: i.arg("n", @m.int),
  })
}

///|
fn Case::slips(
  self : Case,
) -> @m.Interaction[Does[Digger, Digger], Unit, @m.System] {
  does("Slips", self.digger, self.digger)
}

///|

///|
/// His slips are so many from now on.
fn Case::slips_rules(
  self : Case,
  i : Does[Digger, Digger],
) -> Array[@m.Step[Does[Digger, Digger]]] {
  let f = self.digger.f
  [
    @m.at(self.digger, e => @m.by_id(e[i.of]), (p, e) => {
      @m.always(self.diggers.apply(p.set(f.slips, e[i.n])))
    }),
  ]
}

///|
fn Case::both_slip(
  self : Case,
) -> @m.Interaction[Does[Digger, Digger], Unit, @m.System] {
  does("BothSlip", self.digger, self.digger)
}

///|

///|
/// Two rules, each about a row of its own.
fn Case::both_slip_rules(
  self : Case,
  i : Does[Digger, Digger],
) -> Array[@m.Step[Does[Digger, Digger]]] {
  let f = self.digger.f
  [
    @m.at(self.digger, e => @m.by_id(e[i.of]), (p, e) => {
      self.diggers.in_turn(
        place=0,
        @m.always(self.diggers.apply(p.set(f.slips, e[i.n]))),
      )
    }),
    @m.at(self.digger, e => @m.by_id(e[i.also]), (p, e) => {
      self.diggers.in_turn(
        place=1,
        @m.always(self.diggers.apply(p.set(f.slips, e[i.n]))),
      )
    }),
  ]
}

///|
fn Case::raises(
  self : Case,
) -> @m.Interaction[Does[Gang, Gang], Unit, @m.System] {
  does("Raises", self.gang, self.gang)
}

///|

///|
fn Case::raises_rules(
  self : Case,
  i : Does[Gang, Gang],
) -> Array[@m.Step[Does[Gang, Gang]]] {
  [
    @m.at(self.gang, e => @m.by_id(e[i.of]), (p, e) => {
      @m.always(self.gangs.apply(p.set(self.gang.f.most, e[i.n])))
    }),
  ]
}

///|
fn Case::is_scarred(
  self : Case,
) -> @m.Interaction[Does[Digger, Digger], Unit, @m.System] {
  does("IsScarred", self.digger, self.digger)
}

///|

///|
fn Case::is_scarred_rules(
  self : Case,
  i : Does[Digger, Digger],
) -> Array[@m.Step[Does[Digger, Digger]]] {
  [
    @m.at(self.digger, e => @m.by_id(e[i.of]), (_, e) => {
      @m.always(self.scars.births(_ => [self.scar.f.of.from(e[i.of])]))
    }),
  ]
}

///|
fn Case::heals(
  self : Case,
) -> @m.Interaction[Does[Scar, Scar], Unit, @m.System] {
  does("Heals", self.scar, self.scar)
}

///|

///|
fn Case::heals_rules(
  self : Case,
  i : Does[Scar, Scar],
) -> Array[@m.Step[Does[Scar, Scar]]] {
  [
    @m.at(self.scar, e => @m.by_id(e[i.of]), (p, _) => {
      @m.always(self.scars.apply(p.remove()))
    }),
  ]
}

///|
let chief_slips : @m.Interaction[Does[Chief, Chief], Unit, @m.System] = does(
  "ChiefSlips", chief, chief,
)

///|
fn chief_slips_rules(
  i : Does[Chief, Chief],
  _ : @m.Me[Does[Chief, Chief], @m.System],
) -> Array[@m.Step[Does[Chief, Chief]]] {
  [
    @m.at(chief, e => @m.by_id(e[i.of]), (p, e) => {
      @m.always(chief_pen.apply(p.set(chief.f.slips, e[i.n])))
    }),
  ]
}

///|
fn Case::joins(
  self : Case,
) -> @m.Interaction[Does[Gang, Chief], Unit, @m.System] {
  does("Joins", self.gang, chief)
}

///|

///|
fn Case::joins_rules(
  self : Case,
  i : Does[Gang, Chief],
) -> Array[@m.Step[Does[Gang, Chief]]] {
  let f = self.digger.f
  [
    @m.at(self.gang, e => @m.by_id(e[i.of]), (_, e) => {
      @m.always(
        self.diggers.births(_ => {
          [
            f.gang.from(e[i.of]),
            f.chief.from(e[i.also]),
            f.slips.from(e[i.n]),
            f.worth.from(e[i.n]),
            f.paid.from(@m.lit(0L)),
          ]
        }),
      )
    }),
  ]
}

///|
fn Case::leaves(
  self : Case,
) -> @m.Interaction[Does[Digger, Digger], Unit, @m.System] {
  does("Leaves", self.digger, self.digger)
}

///|

///|
fn Case::leaves_rules(
  self : Case,
  i : Does[Digger, Digger],
) -> Array[@m.Step[Does[Digger, Digger]]] {
  [
    @m.at(self.digger, e => @m.by_id(e[i.of]), (p, _) => {
      @m.always(self.diggers.apply(p.remove()))
    }),
  ]
}

///|
fn Case::pays(self : Case) -> @m.Interaction[Does[Gang, Gang], Unit, @m.System] {
  let gang = self.gang
  does("Pays", gang, gang)
}

///|

///|
/// Everybody who counts is paid. Where the door is shut behind them, the gang is over with it.
fn Case::pays_rules(
  self : Case,
  i : Does[Gang, Gang],
) -> Array[@m.Step[Does[Gang, Gang]]] {
  let (gang, f) = (self.gang, self.digger.f)
  let pay = @m.each(
    self.digger,
    within=f.gang,
    of=e => e[i.of],
    where_=(p, _) => self.fits(p),
    through=@m.any_order(why="each by itself"),
    door=if self.stands is Closing {
      @m.closed((g, _) => g[gang.f.over], or_refuse=is_over)
    } else {
      @m.still_open(why="they are paid again another day")
    },
    (p, e) => @m.always(self.diggers.apply(p.set(f.paid, e[i.n]))),
  )
  if self.stands is Closing {
    [
      @m.at(gang, e => @m.by_id(e[i.of]), (g, _) => {
        @m.always(self.gangs.apply(g.set(gang.f.over, @m.lit(true))))
      }),
      pay,
    ]
  } else {
    [pay]
  }
}

///|
struct LooksOver {
  gang : @m.Field[LooksOver, @m.Id[Gang], @m.Told]
  all : @m.ProtectsSet[LooksOver, Digger, Gang]
  finds : @m.Appends[LooksOver, Headcount]
}

///|
fn Case::looks(self : Case) -> @m.Interaction[LooksOver, Unit, @m.System] {
  @m.interaction(
    "LooksOver",
    who=@m.system,
    outcome=@m.done(),
    i => {
      gang: i.arg_id("gang_id", self.gang.name, @m.anyones()),
      all: i.protects_set(
        self.digger,
        within=p => p.gang,
        where_=(p, _) => self.fits(p),
        p => [p.worth.col()],
      ),
      finds: i.appends_one(headcount.entity()),
    },
    decide=(ctx, args, i) => {
      [
        headcount.row(i.finds, [
          headcount.entity().f.gang.to(args[i.gang]),
          headcount.entity().f.n.to(
            ctx.all(i.all, args[i.gang]).length().to_int64(),
          ),
        ]),
      ]
    },
  )
}

///|
struct Alone {
  gang : @m.Field[Alone, @m.Id[Gang], @m.Told]
}

///|
/// A chief names a gang in which he has somebody, and nobody counts.
let chiefs : @m.Who[Chief] = @m.callers(
  "chief",
  of=chief,
  never_stops="he is always asked",
)

///|
fn Case::is_alone(self : Case) -> @m.Interaction[Alone, Unit, Chief] {
  let f = self.digger.f
  @m.interaction("IsAlone", who=chiefs, outcome=@m.done(), i => {
    gang: i.arg_id(
      "gang_id",
      self.gang.name,
      @m.mine((g, me) => {
        g.has(self.digger, p => {
          p[f.gang].equals(g.id()) & p[f.chief].equals(me.id())
        }) &
        g
        .has(self.digger, p => {
          p[f.gang].equals(g.id()) &
          (if self.through {
            self.goes.counts(self.digger, p.id(), () => p[f.chief])
          } else {
            p[f.slips].less(@m.lit(3))
          })
        })
        .negate()
      }),
    ),
  })
}

///|
fn Case::modules(self : Case) -> Array[@m.Module] {
  let (gang, digger, scar, f) = (
    self.gang,
    self.digger,
    self.scar,
    self.digger.f,
  )
  let parts = [
    chief.part(),
    gang.part(),
    digger.part(),
    scar.part(),
    self.slips().part(),
    self.both_slip().part(),
    self.joins().part(),
    self.leaves().part(),
  ]
  match self.goes {
    LookedUp => parts.push(self.raises().part())
    OwnTotal => parts.append([self.is_scarred().part(), self.heals().part()])
    AnothersRow => parts.push(chief_slips.part())
    Stored | Smaller | Nested => ()
  }
  match self.stands {
    Closing | Sweeping => parts.push(self.pays().part())
    Reading => parts.append([headcount.entity().part(), self.looks().part()])
    Lacking => parts.push(self.is_alone().part())
    Counted | Summed | Last | First | Valued | Ranked | Checked => ()
  }
  [
    @m.module_("gangs", parts, wires=w => {
      w.when_asked(self.slips(), (i, _) => self.slips_rules(i))
      w.when_asked(self.both_slip(), (i, _) => self.both_slip_rules(i))
      w.when_asked(self.joins(), (i, _) => self.joins_rules(i))
      w.when_asked(self.leaves(), (i, _) => self.leaves_rules(i))
      if self.stands is (Closing | Sweeping) {
        w.when_asked(self.pays(), (i, _) => self.pays_rules(i))
      }
      match self.goes {
        LookedUp => w.when_asked(self.raises(), (i, _) => self.raises_rules(i))
        OwnTotal => {
          w.when_asked(self.is_scarred(), (i, _) => self.is_scarred_rules(i))
          w.when_asked(self.heals(), (i, _) => self.heals_rules(i))
        }
        AnothersRow => w.when_asked(chief_slips, chief_slips_rules)
        Stored | Smaller | Nested => ()
      }
      let where_ = (p : @m.Raw[Digger, @m.Plain]) => self.fits(p)
      let worth = (p : @m.Raw[Digger, @m.Plain]) => p[f.worth]
      match self.stands {
        Counted => w.compute(gang.f.total, @m.count(digger, by=f.gang, where_~))
        Summed =>
          w.compute(
            gang.f.total,
            @m.sum(digger, by=f.gang, value=x => x[f.worth], where_~),
          )
        Last =>
          w.compute(
            gang.f.at_end,
            @m.latest(digger, by=f.gang, value=worth, order=worth, where_~),
          )
        First =>
          w.compute(
            gang.f.at_end,
            @m.earliest(digger, by=f.gang, value=worth, order=worth, where_~),
          )
        Valued =>
          w.compute(
            gang.f.at_end,
            @m.latest(
              digger,
              by=f.gang,
              value=p => @m.choose(self.fits(p), p[f.worth], @m.lit(0L)),
              order=worth,
            ),
          )
        Ranked =>
          w.compute(
            gang.f.at_end,
            @m.latest(digger, by=f.gang, value=worth, order=p => {
              @m.choose(self.fits(p), p[f.worth], p[f.worth] - @m.lit(1000L))
            }),
          )
        _ => ()
      }
      match self.goes {
        LookedUp => w.compute(f.most, @m.lookup(f.gang.then(gang.f.most)))
        OwnTotal => w.compute(f.scars, @m.count(scar, by=scar.f.of))
        _ => ()
      }
    }),
  ]
}

///|
/// A case that is open, with what has come of it so far.
priv struct Tried {
  case : Case
  t : @trial.Trial
  gang : @m.Id[Gang]
  chiefs : Array[@m.Id[Chief]]
  said : Array[String]
  mut over : Bool
  mut round : Int64
  /// The dispatches whose record has been read.
  read : Map[String, Unit]
}

///|
/// Whether the row counts, told from the rows that are there now and from nothing that is kept.
async fn Tried::counts(self : Tried, p : @m.Row[Digger]) -> Bool {
  let f = self.case.digger.f
  match self.case.goes {
    Stored | Smaller | Nested => p[f.slips] < 3
    LookedUp =>
      p[f.slips] <=
      self.t.row(self.case.gang, self.gang).unwrap()[self.case.gang.f.most]
    OwnTotal => {
      let scar = self.case.scar
      self.t.rows(scar).filter(s => s[scar.f.of] == p.id()).length() < 2
    }
    AnothersRow => self.t.row(chief, p[f.chief]).unwrap()[chief.f.slips] < 3
  }
}

///|
/// What there is, and what is wrong with it.
async fn Tried::looks(self : Tried) -> String {
  let { case, t, .. } = self
  let f = case.digger.f
  let all = t.rows(case.digger)
  let fits = []
  for p in all {
    if self.counts(p) {
      fits.push(p)
    }
  }
  let gang = t.row(case.gang, self.gang).unwrap()
  let worth = fits.map(p => p[f.worth])
  worth.sort()
  let has : (String, String)? = match case.stands {
    Counted => Some(("\{gang[case.gang.f.total]}", "\{fits.length()}"))
    Summed =>
      Some(
        (
          "\{gang[case.gang.f.total]}",
          "\{worth.fold(init=0L, (a, b) => a + b)}",
        ),
      )
    Last =>
      Some(
        (
          @debug.to_string(gang[case.gang.f.at_end]),
          @debug.to_string(worth.last()),
        ),
      )
    First =>
      Some(
        (
          @debug.to_string(gang[case.gang.f.at_end]),
          @debug.to_string(worth.get(0)),
        ),
      )
    Valued | Ranked => {
      let every = all.map(p => p[f.worth])
      every.sort()
      let last = if case.stands is Valued {
        every.last().map(n => if worth.contains(n) { n } else { 0 })
      } else {
        // Those who count come after all the others.
        match worth.last() {
          Some(n) => Some(n)
          None => every.last()
        }
      }
      Some((@debug.to_string(gang[case.gang.f.at_end]), @debug.to_string(last)))
    }
    Checked => Some(("\{fits.length()} right", "\{all.length()} right"))
    Closing =>
      if self.over {
        let unpaid = fits.filter(p => p[f.paid] == 0).length()
        Some(("\{unpaid} in and not paid", "0 in and not paid"))
      } else {
        None
      }
    Sweeping => {
      let paid = all.filter(p => p[f.paid] == self.round).length()
      Some(("\{paid} paid", "\{fits.length()} paid"))
    }
    Reading => {
      let n = t.rows(headcount.entity()).map(x => x[headcount.entity().f.n])
      Some(("\{n.fold(init=0L, (a, b) => a + b)} found", "\{self.round} found"))
    }
    Lacking => None
  }
  let rows = all.map(p => "\{p[f.worth]}:\{p[f.slips]}/\{p[f.paid]}")
  rows.sort()
  let rows = rows.join(" ")
  match has {
    Some((it, right)) if it != right => "WRONG \{it}, and not \{right}; \{rows}"
    Some((it, _)) => "\{it}; \{rows}"
    None => "\{rows}"
  }
}

///|
/// Does it, and what is chosen by the condition after it.
async fn Tried::do_(self : Tried, what : String, f : async () -> Unit) -> Unit {
  let answer = code(f)
  let { case, t, .. } = self
  let by = t.door().system("the clerk")
  match case.stands {
    Sweeping => {
      let pays = case.pays()
      self.round += 1
      ignore(
        t
        .app()
        .dispatch(pays, by~, [
          pays.f.of.to(self.gang),
          pays.f.also.to(self.gang),
          pays.f.n.to(self.round),
        ]),
      )
    }
    Reading => {
      let looks = case.looks()
      ignore(t.app().dispatch(looks, by~, [looks.f.gang.to(self.gang)]))
      for p in t.rows(case.digger) {
        if self.counts(p) {
          self.round += 1
        }
      }
    }
    Lacking => {
      let ask = case.is_alone()
      let he = t
        .door()
        .signed_in(chiefs, self.chiefs[0], until=start.plus(@m.days(30)))
      self.said.push(
        "alone: \{code(() => ignore(t.app().dispatch(ask, by=he, [ask.f.gang.to(self.gang)])))}",
      )
    }
    _ => ()
  }
  self.said.push("\{what}: \{answer}, \{self.looks()}\{self.on_record()}")
}

///|
/// What the last dispatches have left on record: of each column what it was, what it is, and which rules did it.
/// The ids are others each time.
async fn Tried::on_record(self : Tried) -> String {
  let out = []
  let new = []
  for
    r in self.t.under().env.driver.query(
      "SELECT \"event\", \"entity\", \"column\", \"what\", \"was\", \"now\", \"hidden\", \"by\" FROM \"_Change_\"",
      [],
    ) {
    guard r.values is [Text(event), Text(entity), Text(column), .. rest] else {
      fail("eight columns")
    }
    if !self.read.contains(event) {
      new.push(event)
      if !column.has_suffix("_id") {
        out.push(
          "\n  on record \{entity}.\{column} \{rest.map(v => @debug.to_string(v)).join(", ")}",
        )
      }
    }
  }
  new.each(event => self.read[event] = ())
  out.sort()
  out.join("")
}

///|
async fn[A, B] Tried::asks(
  self : Tried,
  ask : @m.Interaction[Does[A, B], Unit, @m.System],
  of : @m.Id[A],
  also : @m.Id[B],
  n : Int64,
) -> Unit {
  ignore(
    self.t
    .app()
    .dispatch(ask, by=self.t.door().system("the clerk"), [
      ask.f.of.to(of),
      ask.f.also.to(also),
      ask.f.n.to(n),
    ]),
  )
}

///|
async fn Case::tried(self : Case, store : @app.Store) -> Tried {
  self.tried_in(@trial.Trial::open(self.modules(), store~, starts_at=start))
}

///|
async fn Case::tried_in(self : Case, t : @trial.Trial) -> Tried {
  let gang = t.seed(self.gang, [
    @trial.holds(self.gang.f.most, 5L),
    @trial.holds(self.gang.f.over, false),
  ])
  let one = async fn() { t.seed(chief, [@trial.holds(chief.f.slips, 0L)]) }
  let chiefs = [one(), one()]
  {
    case: self,
    t,
    gang,
    chiefs,
    said: [],
    over: false,
    round: 0L,
    read: Map([]),
  }
}

///|
async fn Tried::digger(
  self : Tried,
  worth : Int64,
  slips : Int64,
  chief : Int32,
) -> @m.Id[Digger] {
  let f = self.case.digger.f
  self.t.seed(self.case.digger, [
    @trial.holds(f.gang, self.gang),
    @trial.holds(f.chief, self.chiefs[chief]),
    @trial.holds(f.slips, slips),
    @trial.holds(f.worth, worth),
    @trial.holds(f.paid, 0L),
  ])
}

///|
/// Everything that can make a row count, or count no more: it is written, it comes and goes, what it copies from
/// above is written, what it adds up comes and goes, and whom it points at is written.
async fn Tried::all_ways(
  self : Tried,
  a : @m.Id[Digger],
  b : @m.Id[Digger],
) -> Unit {
  let case = self.case
  let slips = async fn(who, n : Int64) {
    self.do_("slips \{n}", () => self.asks(case.slips(), who, who, n))
  }
  for n in [2L, 5L, 1L] {
    slips(b, n)
  }
  self.do_("both slip", () => self.asks(case.both_slip(), a, b, 9L))
  self.do_("both are back", () => self.asks(case.both_slip(), a, b, 0L))
  match case.goes {
    LookedUp => {
      slips(b, 4L)
      for n in [1L, 6L, 0L, 5L] {
        self.do_("most \{n}", () => {
          self.asks(case.raises(), self.gang, self.gang, n)
        })
      }
    }
    OwnTotal => {
      for _ in 0..<3 {
        self.do_("a scar", () => self.asks(case.is_scarred(), b, b, 0L))
      }
      for scar in self.t.rows(case.scar) {
        self.do_("one heals", () => {
          self.asks(case.heals(), scar.id(), scar.id(), 0L)
        })
      }
    }
    AnothersRow =>
      for n in [5L, 1L] {
        self.do_("the chief slips \{n}", () => {
          self.asks(chief_slips, self.chiefs[1], self.chiefs[1], n)
        })
      }
    Stored | Smaller | Nested => ()
  }
  for n in [7L, 2L] {
    self.do_("one joins with \{n}", () => {
      self.asks(case.joins(), self.gang, self.chiefs[1], n)
    })
  }
  self.do_("one leaves", () => self.asks(case.leaves(), a, a, 0L))
}

///|
/// All that comes of one case, a line for each thing done, and what is on record of the total.
async fn Case::comes_to(self : Case, store : @app.Store) -> Array[String] {
  let tried = self.tried(store)
  let (a, b) = (tried.digger(10L, 0L, 0), tried.digger(20L, 0L, 1))
  let c = tried.digger(30L, 9L, 1) catch { _ => a }
  tried.all_ways(a, b)
  // Two alike: neither of them alone makes the first or the last another, and both together do. What the last of
  // two alike is worth hangs on their ids, and those are others each time.
  if self.stands != Valued {
    let alike = if self.stands is First { 1L } else { 40L }
    let (d, e) = (tried.digger(alike, 0L, 0), tried.digger(alike, 0L, 0))
    tried.do_("both of two alike slip", () => {
      tried.asks(self.both_slip(), d, e, 9L)
    })
    tried.do_("both of two alike are back", () => {
      tried.asks(self.both_slip(), d, e, 0L)
    })
  }
  if self.stands is Closing {
    let pays = self.pays()
    tried.over = true
    tried.do_("it is over", () => tried.asks(pays, tried.gang, tried.gang, 1L))
    // He was not among them.
    tried.do_("one more is in", () => tried.asks(self.slips(), c, c, 0L))
    tried.all_ways(b, c)
  }
  tried.t.close()
  tried.said
}

///|
/// What each dispatch that writes the rows holds, told by the ways the rows are found. That a row it writes is
/// there to be read as well says nothing: it is held already.
fn locks_of(modules : Array[@m.Module]) -> Array[String] {
  let out = []
  for root in @check.program(plans(modules)).roots {
    guard root.root is Asked(name) &&
      !["Pays", "LooksOver", "IsAlone"].contains(name) else {
      continue
    }
    fn way(line : Int32) -> String {
      match root.rows[line].reach {
        Told(node~, IdOf(Event)) | Row(node~) => "node \{node}"
        Told(node~, Cell(Event | Was, path)) => "node \{node}.\{path.text()}"
        Along(line~, hop) | Through(line~, hop) => "\{way(line)}.\{hop.via}"
        Within(line~, column) => "all with \{column} = \{way(line)}"
        x => @debug.to_string(x)
      }
    }

    for i, row in root.rows {
      let it = way(i)
      let held = row.strength is Share &&
        (
          (it.has_prefix("node ") && !it.contains(".")) ||
          root.rows
          .mapi((j, other) => other.strength is Change && way(j) == it)
          .contains(true)
        )
      if !held {
        out.push(
          "\{name}: \{row.entity} \{@debug.to_string(row.strength)} \{@debug.to_string(row.why)}, \{it}, \{@debug.to_string(row.when)}",
        )
      }
    }
  }
  out
}

///|
/// Where the two differ, and whatever is wrong with either; none where they come to the same.
async fn compared(
  stands : Stands,
  goes : Goes,
  on : async (async (@app.Store) -> Unit) -> Unit,
) -> Array[String] {
  let asked = Case::of(stands, goes, true)
  let wrong = []
  let comes = async fn(case : Case) {
    let out = []
    on(async fn(store) { out.append(case.comes_to(store)) }) catch {
      error => out.push("broken: \{told_of(error)}")
    }
    out
  }
  let mine = comes(asked)
  wrong.append(mine.filter(s => s.contains("WRONG") || s.contains("broken")))
  guard can_be_written(stands, goes) else { return wrong }
  let written = Case::of(stands, goes, false)
  let its = comes(written)
  let compare = (mine : Array[String], its : Array[String]) => {
    let n = if mine.length() > its.length() {
      mine.length()
    } else {
      its.length()
    }
    for i in 0..<n {
      if mine.get(i) != its.get(i) {
        wrong.push(
          "asked: \{mine.get(i).unwrap_or("")} | written out: \{its.get(i).unwrap_or("")}",
        )
      }
    }
  }
  compare(mine, its)
  compare(locks_of(asked.modules()), locks_of(written.modules()))
  wrong
}

///|
/// Why it is not opened; none where it is.
fn not_opened(stands : Stands, goes : Goes) -> String? {
  let who = if goes is AnothersRow { "chief" } else { "digger" }
  let (asks, changes) = match goes {
    Stored | Smaller | Nested => ("", "")
    LookedUp =>
      ("asks Digger.most, which is computed itself", "when that one changes")
    OwnTotal =>
      ("asks Digger.scars, which is computed itself", "when that one changes")
    AnothersRow => ("asks whether chief still counts", "when he no longer does")
  }
  match stands {
    Lacking =>
      Some(
        "C30 IsAlone.gang_id, mine: asks that there is no Digger, and asks whether \{who} still counts. That may only go by the columns of Digger itself, for the anchor row does not guard who counts: write out what is meant of him by columns of Digger",
      )
    _ if asks == "" => None
    Sweeping | Reading => None
    Checked =>
      if goes is AnothersRow {
        Some(
          "C8 Digger: a check of its rows \{asks}. A check holds at any time, and no row is asked again \{changes}. If it only has to hold when the row is written, ask it in the rule that writes it: when(.., ..).otherwise(refuse(..))",
        )
      } else {
        None
      }
    Closing =>
      Some(
        "C8 Pays#2: chooses the Digger it goes through by a condition that \{asks}, and shuts the door behind them. Whether one more comes in is asked when that Digger is written, and not \{changes}: choose them by columns Digger is given itself, or say with door=still_open(..) that others may come in",
      )
    Counted | Summed | Last | First | Valued | Ranked => {
      let column = if stands is (Counted | Summed) { "total" } else { "at_end" }
      Some(
        "C8 Gang.\{column}: \{asks}, and is not computed anew \{changes}: it can only go by columns Digger is given itself",
      )
    }
  }
}

///|
let everywhere : Array[Stands] = [
  Counted,
  Summed,
  Last,
  First,
  Valued,
  Ranked,
  Checked,
  Closing,
  Sweeping,
  Reading,
  Lacking,
]

///|
let by_anything : Array[Goes] = [
  Stored,
  Smaller,
  Nested,
  LookedUp,
  OwnTotal,
  AnothersRow,
]

///|
async test "whether the row still counts comes to the same as what it asks, wherever it is said, or is not opened" {
  let wrong = []
  let opened = []
  for stands in everywhere {
    for goes in by_anything {
      let at = "\{@debug.to_string(stands)} by \{@debug.to_string(goes)}"
      let found = @app.check_all(Case::of(stands, goes, true).modules()).map(f => {
        "\{f}"
      })
      let wants = not_opened(stands, goes)
      if found !=
        (match wants {
          Some(why) => [why]
          None => []
        }) {
        wrong.push("\{at}: at opening \{@debug.to_string(found)}")
      }
      guard found is [] else { continue }
      opened.push(at)
      for
        one in compared(stands, goes, async fn(f) { f(@app.sqlite(":memory:")) }) {
        wrong.push("\{at} on SQLite: \{one}")
      }
      for
        one in compared(stands, goes, async fn(f) {
          @bench.on_postgres("said_twice", async fn(url) {
            f(@app.postgres(url))
          })
        }) {
        wrong.push("\{at} on PostgreSQL: \{one}")
      }
    }
  }
  assert_eq(wrong.map(s => "\n\{s}").join(""), "")
  assert_eq(opened.length(), 38)
}

///|
/// Many at once: some make a row count and some make it count no more, and where they are gone through, somebody
/// does that and shuts the door in the middle of it. When all is quiet it is right.
async test "whether the row still counts is told rightly while many write at once" {
  let at_once = async fn(case : Case, store : @app.Store) {
    let tried = case.tried(store)
    let f = case.digger.f
    let slips = case.slips()
    let wrong = []
    for round in 0..<20 {
      let gang = tried.t.seed(case.gang, [
        @trial.holds(case.gang.f.most, 5L),
        @trial.holds(case.gang.f.over, false),
      ])
      let all = Array::makei(5, i => i)
      let here = { ..tried, gang, over: false, }
      let ids = []
      for i in all {
        ids.push(
          here.digger(
            10L * (i + 1).to_int64(),
            if (i + round) % 2 == 0 {
              0L
            } else {
              9L
            },
            0,
          ),
        )
      }
      let said = []
      @async.with_task_group(group => {
        for i, id in ids {
          group.spawn_bg(async fn() {
            said.push(
              code(() => {
                here.asks(
                  slips,
                  id,
                  id,
                  if (i + round) % 2 == 0 {
                    9L
                  } else {
                    0L
                  },
                )
              }),
            )
          })
        }
        if case.stands is Closing {
          let pays = case.pays()
          group.spawn_bg(async fn() {
            said.push(code(() => here.asks(pays, gang, gang, 1L)))
          })
        }
      })
      here.over = case.stands is Closing
      for one in said {
        if !["done", "is_over"].contains(one) {
          wrong.push("round \{round}: \{one}")
        }
      }
      // Of this gang alone.
      let looks = here.looks()
      if looks.contains("WRONG") {
        wrong.push("round \{round}: \{looks}")
      }
      for id in ids {
        let leaves = case.leaves()
        here.asks(leaves, id, id, 0L)
      }
      ignore(f)
    }
    tried.t.close()
    assert_eq(wrong, [])
  }
  for stands in ([Counted, Closing] : Array[Stands]) {
    for goes in ([Stored, Nested] : Array[Goes]) {
      let case = Case::of(stands, goes, true)
      let at = "\{@debug.to_string(stands)} by \{@debug.to_string(goes)}"
      at_once(case, @app.sqlite(":memory:")) catch {
        error => fail("\{at} on SQLite: \{told_of(error)}")
      }
      @bench.on_postgres("said_at_once", async fn(url) {
        at_once(case, @app.postgres(url))
      }) catch {
        error => fail("\{at} on PostgreSQL: \{told_of(error)}")
      }
    }
  }
}

///|
/// What a decision has read of one row, and what follows from it.
struct Reckons {
  digger : @m.Field[Reckons, @m.Id[Digger], @m.Told]
  one : @m.Protects[Reckons, Digger]
}

///|
/// Whether he counts by his slips, so that what they are made says whether he does.
fn Goes::by_slips(self : Goes) -> Bool {
  self is (Stored | Smaller | Nested | LookedUp)
}

///|
/// The condition, of the row a rule is about.
fn[V] Case::fits_host(
  self : Case,
  p : @m.Host[Digger, V],
) -> @m.Expr[Digger, V, Bool] {
  let f = self.digger.f
  if self.through {
    return self.goes.counts(self.digger, p.id(), () => p[f.chief])
  }
  match self.goes {
    Stored | Smaller | Nested => p[f.slips].less(@m.lit(3))
    LookedUp => p[f.slips].at_most(p[f.most])
    OwnTotal => p[f.scars].less(@m.lit(2))
    AnothersRow => p[f.chief.then(chief.f.slips)].less(@m.lit(3))
  }
}

///|
/// The decision has read his slips, and then rules make them others by whether he counts: one that says what they
/// are, or two that each add to them. Which of the two is first is said only where it makes no difference to whether he
/// counts.
fn Case::reckons(
  self : Case,
  read : Bool,
) -> @m.Interaction[Reckons, Unit, @m.System] {
  let f = self.digger.f
  @m.interaction(
    "Reckons",
    who=@m.system,
    outcome=@m.done(),
    i => {
      digger: i.arg_id("digger_id", self.digger.name, @m.anyones()),
      one: i.protects(self.digger, p => {
        [if read { p.slips.col() } else { p.worth.col() }]
      }),
    },
    decide=(ctx, args, i) => {
      ignore(ctx.one(i.one, args[i.digger]))
      []
    },
  )
}

///|
fn Case::reckons_rules(
  self : Case,
  i : Reckons,
  adds : Bool,
) -> Array[@m.Step[Reckons]] {
  let f = self.digger.f

  let rule = (
    value : (@m.Host[Digger, Reckons]) -> @m.Expr[Digger, Reckons, Int64],
  ) => {
    (p : @m.Host[Digger, Reckons]) => {
      @m.always(self.diggers.apply(p.set(f.slips, value(p))))
    }
  }
  let his = (cases : (@m.Host[Digger, Reckons]) -> @m.Cases[Digger, Reckons]) => {
    @m.at(self.digger, e => @m.by_id(e[i.digger]), (p, _) => cases(p))
  }
  if adds {
    let more = (counts : Int64, not : Int64, place : Int32) => {
      let adds = rule(p => {
        p[f.slips] + @m.choose(self.fits_host(p), @m.lit(counts), @m.lit(not))
      })
      // Who is first makes a difference where he counts no more after the first of them.
      if self.goes.by_slips() {
        his(adds)
      } else {
        his(p => self.diggers.in_turn(place~, adds(p)))
      }
    }
    [more(3L, 1L, 0), more(4L, 9L, 1)]
  } else {
    [his(rule(p => @m.choose(self.fits_host(p), @m.lit(8L), @m.lit(2L))))]
  }
}

///|
/// What comes of it: the answer, and what is there after it with what is on record.
async fn Case::reckoned(
  self : Case,
  read : Bool,
  adds : Bool,
  store : @app.Store,
) -> String {
  let ask = self.reckons(read)
  let f = self.digger.f
  let modules = [
    @m.module_(
      "gangs",
      [
        chief.part(),
        self.gang.part(),
        self.digger.part(),
        self.scar.part(),
        ask.part(),
      ],
      wires=w => {
        w.when_asked(ask, (i, _) => self.reckons_rules(i, adds))
        match self.goes {
          LookedUp =>
            w.compute(f.most, @m.lookup(f.gang.then(self.gang.f.most)))
          OwnTotal => w.compute(f.scars, @m.count(self.scar, by=self.scar.f.of))
          _ => ()
        }
      },
    ),
  ]
  let unsaid = unsaid_of(modules)
  let t = opened_unsaid(modules, store)
  let gang = t.seed(self.gang, [
    @trial.holds(self.gang.f.most, 5L),
    @trial.holds(self.gang.f.over, false),
  ])
  let he = t.seed(chief, [@trial.holds(chief.f.slips, 0L)])
  let tried : Tried = {
    case: self,
    t,
    gang,
    chiefs: [he],
    said: [],
    over: false,
    round: 0L,
    read: Map([]),
  }
  let id = tried.digger(1L, 0L, 0)
  let said = code(() => {
    ignore(
      t
      .app()
      .dispatch(ask, by=t.door().system("the clerk"), [ask.f.digger.to(id)]),
    )
  })
  let slips = t.row(self.digger, id).unwrap()[f.slips]
  let record = tried.on_record()
  t.close()
  "\{unsaid}\{no_ids(said)}; he has \{slips}\{record}"
}

///|
/// Of whom the check at the start asks which is first, or nothing.
fn unsaid_of(modules : Array[@m.Module]) -> String raise {
  @app.check_all(modules)
  .map(found => {
    guard found.check == "C73.who_is_first" else {
      fail("not opened: \{found}")
    }
    "\{found}; "
  })
  .join("")
}

///|
/// Opened though it is asked for more than is said, to see that a dispatch asks for no more than the start has.
async fn opened_unsaid(
  modules : Array[@m.Module],
  store : @app.Store,
) -> @trial.Trial {
  @trial.Trial::open_as(
    modules,
    @kernel.Cap::for_what_is_unsaid(),
    store~,
    starts_at=start,
  )
}

///|
/// The ids are others each time.
fn no_ids(said : String) -> String {
  said
  .split(" ")
  .map(w => if w.length() >= 32 { "(id)\{w[32:]}" } else { w.to_owned() })
  .collect()
  .join(" ")
}

///|
async test "what a rule makes of a column by whether the row counts is told like what it asks, and what a decision went by is not made another behind its back" {
  let wrong = []
  let on = async fn(
    db : String,
    on : async (async (@app.Store) -> Unit) -> Unit,
  ) {
    for goes in by_anything {
      for read in [true, false] {
        for adds in [false, true] {
          let of = async fn(through : Bool) {
            let mut out = ""
            on(async fn(store) {
              out = Case::of(Sweeping, goes, through).reckoned(
                read, adds, store,
              )
            })
            out
          }
          let (mine, its) = (of(true), of(false))
          let by_slips = goes.by_slips()
          let wants = if adds && by_slips {
            // Each of the two goes by what the other makes. That is told at the start already, and an application like
            // this is not opened.
            "C73.who_is_first Reckons#1 ; Reckons#2: when Reckons is asked, both have to do with Digger.slips, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Digger, the first with place=0 and the other with place=1: the other finds what the first has done; broken: NEEDS-ORDER "
          } else if read && adds {
            // The second is told of: it has written last.
            "broken: it went by Digger (id).slips, and then Reckons#2 has changed that; nothing that refuses asks for it"
          } else if read && by_slips {
            "broken: it went by Digger (id).slips, and then Reckons#1 has changed that; nothing that refuses asks for it"
          } else if adds {
            "done; he has 7"
          } else {
            "done; he has 8"
          }
          let at = "\n\{@debug.to_string(goes)} on \{db}, read \{read}, two that add \{adds}"
          if mine != its {
            wrong.push("\{at}: asked: \{mine} | written out: \{its}")
          }
          if !mine.has_prefix(wants) ||
            (wants.contains("broken: ") && !mine.contains("; he has 0")) {
            wrong.push("\{at}: \{mine} | and not \{wants}")
          }
        }
      }
    }
  }
  on("SQLite", async fn(f) { f(@app.sqlite(":memory:")) })
  on("PostgreSQL", async fn(f) {
    @bench.on_postgres("reckons", async fn(url) { f(@app.postgres(url)) })
  })
  assert_eq(wrong.join(""), "")
}

///|
/// How a decision has read what counts: the total of it, or the rows themselves.
struct Totals {
  gang : @m.Field[Totals, @m.Id[Gang], @m.Told]
  digger : @m.Field[Totals, @m.Id[Digger], @m.Told]
  one : @m.Protects[Totals, Gang]
}

///|
struct Batches {
  gang : @m.Field[Batches, @m.Id[Gang], @m.Told]
  digger : @m.Field[Batches, @m.Id[Digger], @m.Told]
  all : @m.ProtectsSet[Batches, Digger, Gang]
}

///|
/// What follows from the decision: he has one slip more, or 9 of them, or there is one more of them, be it born or
/// one who did not count before, or he has five more, and so counts no more.
fn[V] Case::follows(
  self : Case,
  how : Int32,
  gang : @m.Field[V, @m.Id[Gang], @m.Told],
  digger : @m.Field[V, @m.Id[Digger], @m.Told],
) -> @m.Step[V] {
  let f = self.digger.f
  if how == 2 {
    return @m.at(self.digger, e => @m.by_id(e[digger]), (p, e) => {
      @m.always(
        self.diggers.births(_ => {
          [
            f.gang.from(e[gang]),
            f.chief.from(p[f.chief]),
            f.slips.from(@m.lit(0L)),
            f.worth.from(@m.lit(1L)),
            f.paid.from(@m.lit(0L)),
          ]
        }),
      )
    })
  }
  @m.at(self.digger, e => @m.by_id(e[digger]), (p, _) => {
    @m.always(
      self.diggers.apply(
        if how == 0 {
          p.set(f.slips, p[f.slips] + @m.lit(1L))
        } else if how == 3 {
          p.set(f.slips, @m.lit(1L))
        } else if how == 4 {
          p.set(f.slips, p[f.slips] + @m.lit(5L))
        } else {
          p.set(f.slips, @m.lit(9L))
        },
      ),
    )
  })
}

///|
async test "what a decision went by is watched alike, be it a total of those who count or all of them" {
  let comes = async fn(
    goes : Goes,
    through : Bool,
    total : Bool,
    how : Int32,
    counted_after : Bool,
  ) {
    let case = Case::of(
      if total || counted_after {
        Counted
      } else {
        Reading
      },
      goes,
      through,
      bounded=counted_after,
    )
    let by_total : @m.Interaction[Totals, Unit, @m.System] = @m.interaction(
      "ByTotal",
      who=@m.system,
      outcome=@m.done(),
      i => {
        gang: i.arg_id("gang_id", case.gang.name, @m.anyones()),
        digger: i.arg_id(
          "digger_id",
          case.digger.name,
          @m.anyones().on_its_own(why="only a try"),
        ),
        one: i.protects(case.gang, g => [g.total.col()]),
      },
      decide=(ctx, args, i) => {
        ignore(ctx.one(i.one, args[i.gang]).map(g => g[case.gang.f.total]))
        []
      },
    )
    let by_batch : @m.Interaction[Batches, Unit, @m.System] = @m.interaction(
      "ByBatch",
      who=@m.system,
      outcome=@m.done(),
      i => {
        gang: i.arg_id("gang_id", case.gang.name, @m.anyones()),
        digger: i.arg_id(
          "digger_id",
          case.digger.name,
          @m.anyones().on_its_own(why="only a try"),
        ),
        all: i.protects_set(
          case.digger,
          within=p => p.gang,
          where_=(p, _) => case.fits(p),
          p => [p.slips.col()],
        ),
      },
      decide=(ctx, args, i) => {
        ignore(ctx.all(i.all, args[i.gang]).map(p => p[case.digger.f.slips]))
        []
      },
    )
    let modules = [
      @m.module_(
        "gangs",
        [
          chief.part(),
          case.gang.part(),
          case.digger.part(),
          if total {
            by_total.part()
          } else {
            by_batch.part()
          },
        ],
        wires=w => {
          if total {
            w.when_asked(by_total, (i, _) => {
              [case.follows(how, i.gang, i.digger)]
            })
          } else {
            w.when_asked(by_batch, (i, _) => {
              [case.follows(how, i.gang, i.digger)]
            })
          }
          if case.stands is Counted {
            w.compute(
              case.gang.f.total,
              @m.count(case.digger, by=case.digger.f.gang, where_=p => {
                case.fits(p)
              }),
            )
          }
        },
      ),
    ]
    let t = @trial.Trial::open(
      modules,
      store=@app.sqlite(":memory:"),
      starts_at=start,
    )
    let tried : Tried = {
      case,
      t,
      gang: t.seed(case.gang, [
        @trial.holds(case.gang.f.most, 5L),
        @trial.holds(case.gang.f.over, false),
      ]),
      chiefs: [t.seed(chief, [@trial.holds(chief.f.slips, 0L)])],
      said: [],
      over: false,
      round: 0L,
      read: Map([]),
    }
    let id = tried.digger(5L, if how == 3 { 9L } else { 0L }, 0)
    let by = t.door().system("the clerk")
    let said = code(() => {
      if total {
        ignore(
          t
          .app()
          .dispatch(by_total, by~, [
            by_total.f.gang.to(tried.gang),
            by_total.f.digger.to(id),
          ]),
        )
      } else {
        ignore(
          t
          .app()
          .dispatch(by_batch, by~, [
            by_batch.f.gang.to(tried.gang),
            by_batch.f.digger.to(id),
          ]),
        )
      }
    })
    let rows = t.rows(case.digger).map(p => p[case.digger.f.slips])
    t.close()
    "\{no_ids(said)}; \{@debug.to_string(rows)}"
  }
  // Whether it goes through, first where nothing asks again, and then where there may be at most 100 of them, so
  // that their total is asked for when it has become another.
  let goes_through = (total : Bool, how : Int32, after : Bool) => {
    match (total, how) {
      // They are as many as they were.
      (true, 0) => true
      (true, _) => after
      // It was read of the row, and nobody asks for that again.
      (false, 0) => false
      // What does not go by what it was may be written over it.
      (false, 1) => true
      // One more of them has to be counted, be it a new one or one who was there before and has not counted.
      (false, _) => after
    }
  }
  let wrong = []
  for goes in ([Stored, Smaller, Nested] : Array[Goes]) {
    for total in [true, false] {
      for how in 0..<5 {
        for after in [false, true] {
          let its = comes(goes, false, total, how, after) catch {
            error => told_of(error)
          }
          let mine = comes(goes, true, total, how, after) catch {
            error => told_of(error)
          }
          if mine != its ||
            mine.has_prefix("done") != goes_through(total, how, after) {
            wrong.push(
              "\n\{@debug.to_string(goes)}, total \{total}, \{how}, asked again \{after}: asked: \{mine} | written out: \{its}",
            )
          }
        }
      }
    }
  }
  assert_eq(wrong.join(""), "")
}

///|
struct Two {
  of : @m.Field[Two, @m.Id[Digger], @m.Told]
  also : @m.Field[Two, @m.Id[Digger], @m.Told]
  gang : @m.Field[Two, @m.Id[Gang], @m.Told]
}

///|
/// Two rules, of which one or both may change what the total goes by, or ask for the total.
fn Case::two_of(self : Case) -> @m.Interaction[Two, Unit, @m.System] {
  let on_its_own = @m.anyones().on_its_own(why="they need not belong together")
  @m.interaction("Two", who=@m.system, outcome=@m.done(), i => {
    of: i.arg_id("of_id", self.digger.name, on_its_own),
    also: i.arg_id("also_id", self.digger.name, on_its_own),
    gang: i.arg_id("gang_id", self.gang.name, @m.anyones()),
  })
}

///|
/// `in_turn`: it is said that the first of them comes first. Else it is not, and that is on purpose.
fn Case::two_of_rules(
  self : Case,
  i : Two,
  first : Int32,
  second : Int32,
  in_turn~ : Bool,
) -> Array[@m.Step[Two]] {
  let (gang, f) = (self.gang, self.digger.f)

  [first, second].mapi((place, which) => {
    let of_digger = (
      of : @m.Field[Two, @m.Id[Digger], @m.Told],
      then : (@m.Host[Digger, Two]) -> @m.Then[Digger, Two],
    ) => {
      @m.at(self.digger, e => @m.by_id(e[of]), (p, _) => {
        let cases = @m.always(then(p))
        if !in_turn {
          return cases
        }
        // His scars go with him, and of those only a scar says who takes them away first.
        self.diggers.in_turn(
          place~,
          if which == 4 {
            self.scars.in_turn(place~, cases)
          } else {
            cases
          },
        )
      })
    }
    let slips = (of : @m.Field[Two, @m.Id[Digger], @m.Told], n : Int64) => {
      of_digger(of, p => self.diggers.apply(p.set(f.slips, @m.lit(n))))
    }
    match which {
      0 => slips(i.of, 9L)
      1 => slips(i.also, 9L)
      2 => slips(i.of, 1L)
      3 => slips(i.also, 1L)
      4 => of_digger(i.also, p => self.diggers.apply(p.remove()))
      _ =>
        @m.at(gang, e => @m.by_id(e[i.gang]), (g, _) => {
          let cases = @m.always(
            self.gangs.apply(
              g.set(
                gang.f.over,
                if self.stands is (Counted | Summed) {
                  g[gang.f.total].less(@m.lit(2L))
                } else {
                  g[gang.f.at_end].is_none()
                },
              ),
            ),
          )
          // A digger says it to those that move his total, and the gang to those that write into it.
          if in_turn {
            self.diggers.in_turn(place~, self.gangs.in_turn(place~, cases))
          } else {
            cases
          }
        })
    }
  })
}

///|
async test "of two rules that meet in a total it is told that they do, and what comes of them, whichever way it asks what one of them writes" {
  let wrong = []
  let ends : Map[String, Int32] = Map([])
  let comes = async fn(
    case : Case,
    first : Int32,
    second : Int32,
    slips : Int64,
    in_turn : Bool,
  ) {
    let two = case.two_of()
    let modules = [
      ..case.modules(),
      @m.module_("two", [two.part()], wires=w => {
        w.when_asked(two, (i, _) => {
          case.two_of_rules(i, first, second, in_turn~)
        })
      }),
    ]
    let unsaid = unsaid_of(modules)
    let t = opened_unsaid(modules, @app.sqlite(":memory:"))
    let tried = { ..case.tried_in(t), over: false, }
    let (a, b) = (tried.digger(10L, slips, 0), tried.digger(20L, slips, 1))
    let said = code(() => {
      ignore(
        t
        .app()
        .dispatch(two, by=t.door().system("the clerk"), [
          two.f.of.to(a),
          two.f.also.to(b),
          two.f.gang.to(tried.gang),
        ]),
      )
    })
    // What a dispatch asks for the start has asked for: else it stops with other words.
    if said.contains("NOT-FORESEEN") ||
      said.contains("NEEDS-ORDER") != (unsaid != "") {
      fail("\{first} and \{second} at \{slips}: \{said}")
    }
    let looks = "\{unsaid}\{no_ids(said)}; \{tried.looks()} \{t.row(case.gang, tried.gang).unwrap()[case.gang.f.over]}\{tried.on_record()}"
    t.close()
    looks
  }
  for stands in ([Counted, Summed, Last, First, Valued, Ranked] : Array[Stands]) {
    for first in 0..<6 {
      for second in 0..<6 {
        for how in [(0L, false), (0L, true), (9L, true)] {
          let (slips, in_turn) = how
          let its = comes(
            Case::of(stands, Stored, false),
            first,
            second,
            slips,
            in_turn,
          )
          let end = if its.has_prefix("C73.who_is_first") {
            "not said"
          } else {
            its.split(";").next().map_or("", s => s.to_owned())
          }
          ends[end] = ends.get(end).unwrap_or(0) + 1
          for goes in ([Stored, Nested] : Array[Goes]) {
            let mine = comes(
              Case::of(stands, goes, true),
              first,
              second,
              slips,
              in_turn,
            )
            if mine != its {
              wrong.push(
                "\n\{@debug.to_string(stands)} by \{@debug.to_string(goes)}, \{first} and \{second} at \{slips}, in turn \{in_turn}: asked: \{mine} | written out: \{its}",
              )
            }
          }
        }
      }
    }
  }
  assert_eq(wrong.join(""), "")
  inspect(
    @debug.to_string(ends),
    content=(
      #|{ "not said": 216, "done": 396, "not_found": 36 }
    ),
  )
}

///|
/// Whoever calls holds his row so that he goes on counting; who writes what that goes by has to wait for him.
struct Digs {
  gang : @m.Field[Digs, @m.Id[Gang], @m.Told]
}

///|
test "whoever writes what a caller counts by waits for him, be it asked by way of whether he counts as another" {
  let locks = (nested : Bool) => {
    let case = Case::of(Counted, Stored, false)
    let f = case.digger.f
    let all = @m.callers("digger", of=case.digger, live=me => {
      [(me[f.worth].less(@m.lit(1000)), shut_)]
    })
    let careful = all.only(
      "careful",
      me => me[f.slips].less(@m.lit(3)),
      or_refuse=shut_,
    )
    let who = if nested {
      all.only("vouched", me => careful.is_live(me.id()), or_refuse=shut_)
    } else {
      careful
    }
    let digs : @m.Interaction[Digs, Unit, Digger] = @m.interaction(
      "Digs",
      who~,
      outcome=@m.done(),
      i => { gang: i.arg_id("gang_id", case.gang.name, @m.anyones()), },
    )
    let modules = [
      @m.module_(
        "gangs",
        [
          chief.part(),
          gang_of(Checked).entity().part(),
          case.digger.part(),
          case.slips().part(),
          case.leaves().part(),
          digs.part(),
        ],
        wires=w => {
          w.when_asked(case.slips(), (i, _) => case.slips_rules(i))
          w.when_asked(case.leaves(), (i, _) => case.leaves_rules(i))
        },
      ),
    ]
    assert_eq(@app.check_all(modules).map(f => "\{f}"), [])
    locks_of(modules).filter(l => l.has_prefix("Slips: "))
  }
  // Strong enough to wait for whoever only holds him so that he goes on counting.
  assert_eq(locks(false), [
    "Slips: Digger Strong Host, Hosts(node=0, rule=\"Slips#1\"), Round(0)",
  ])
  assert_eq(locks(true), locks(false))
}
