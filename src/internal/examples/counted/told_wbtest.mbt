// What is told by many rows of the one they stand at, and by that one of each of them: how many they are, what they
// come to, the last of them, and how high it is there. How many statements it takes must not go by how many rows
// there are, however they come to stand there and whatever becomes of them.

///|
/// How it is told where a load stands: by the bin it was made for, by the one it points at now, or by the one that has
/// the number that is written on it. Or besides by a pile, which is there as long as any load has its number.
#derive(Eq, @debug.Debug)
priv enum Stands {
  Made
  Now
  Alike
  Piled
}

///|
#derive(Eq, @debug.Debug)
priv enum Becomes {
  /// They are handed over by the decision.
  Come
  /// Each is worth something else; is brought to the next bin; is taken from the bin and set nowhere; is no longer
  /// counted; is removed.
  Differ
  Move
  Aside
  End
  Go
  /// Nothing becomes of them, but the bins are higher.
  Rise
  /// The bins they belong to are only made now.
  Found
}

///|
/// Whether what is told is read: not at all, by a rule in the layer after, or by a check of the bins and of the loads.
#derive(Eq, @debug.Debug)
priv enum Heard {
  Nobody
  After
  Checks
}

///|
#derive(Eq, @debug.Debug)
priv struct Telling {
  stands : Stands
  becomes : Becomes
  /// All of them in one bin and brought to one other, or each in one of its own.
  one : Bool
  heard : Heard
  /// Those whose words they are have been erased before.
  erased : Bool
}

///|
struct Bin {
  yard : @m.Field[Bin, @m.Id[Hall], @m.Link]
  spot : @m.Field[Bin, Int64, @m.Fixed]
  high : @m.Field[Bin, Int64, @m.Mutable]
  many : @m.Field[Bin, Int64, @m.Derived]
  worth : @m.Field[Bin, Int64, @m.Derived]
  last : @m.Field[Bin, Int64?, @m.Derived]
  word : @m.Field[Bin, String?, @m.Derived]
}

///|
struct Pile {
  yard : @m.Field[Pile, @m.Id[Hall], @m.Link]
  spot : @m.Field[Pile, Int64, @m.Fixed]
  many : @m.Field[Pile, Int64, @m.Derived]
  worth : @m.Field[Pile, Int64, @m.Derived]
  last : @m.Field[Pile, Int64?, @m.Derived]
  word : @m.Field[Pile, String?, @m.Derived]
}

///|
fn piles(load : @m.Entity[Load]) -> @m.Entity[Pile] {
  @m.projection(
    @m.name("Pile"),
    of=load,
    many="many",
    (g, many) => {
      yard: g.by_ref("yard_id", load.f.yard),
      spot: g.maybe_by("spot", load.f.spot),
      many,
      worth: g.derived("worth", @m.int),
      last: g.derived("last", @m.opt(@m.int)),
      word: g.derived("word", @m.opt(plain(0, 200))),
    },
    where_=x => x[load.f.state].among([Open, Done]),
  )
}

///|
fn Telling::bins(self : Telling) -> @m.Pen[Bin] {
  @m.pen(
    @m.name("Bin"),
    c => {
      yard: c.refers("yard_id", hall.name),
      spot: c.col("spot", @m.int),
      high: c.mutable("high", @m.int),
      many: c.derived("many", @m.int),
      worth: c.derived("worth", @m.int),
      last: c.derived("last", @m.opt(@m.int)),
      word: c.derived("word", @m.opt(plain(0, 200))),
    },
    keys=c => [@m.key([c.yard.col(), c.spot.col()], or_refuse=full)],
    checks=c => {
      if self.heard is Checks {
        [@m.check(b => b[c.many].at_most(@m.lit(99L)), or_refuse=full)]
      } else {
        []
      }
    },
  )
}

///|
struct Load {
  yard : @m.Field[Load, @m.Id[Hall], @m.Link]
  bin : @m.Field[Load, @m.Id[Bin], @m.Link]
  next : @m.Field[Load, @m.Id[Bin], @m.Link]
  now : @m.Field[Load, @m.Points[Bin]?, @m.Mutable]
  spot : @m.Field[Load, Int64?, @m.Mutable]
  nr : @m.Field[Load, Int64, @m.Fixed]
  n : @m.Field[Load, Int64, @m.Mutable]
  each : @m.Field[Load, Int64, @m.Fixed]
  writer : @m.Field[Load, @m.Id[Patron], @m.Link]
  word : @m.Field[Load, @m.Personal[String], @m.Fixed]
  high : @m.Field[Load, Int64?, @m.Derived]
  /// How many there are where it is now.
  with_ : @m.Field[Load, Int64?, @m.Derived]
  seen : @m.Field[Load, Int64, @m.Kept]
  state : @m.Field[Load, Phase, @m.Staged]
}

///|
fn Telling::loads(self : Telling, bin : @m.Entity[Bin]) -> @m.Pen[Load] {
  @m.pen(
    @m.name("Load"),
    c => {
      let writer = c.refers("writer_id", patron.name)
      {
        yard: c.refers("yard_id", hall.name),
        bin: c.refers("bin_id", bin.name),
        next: c.refers("next_id", bin.name),
        now: c.mutable(
          "now_id",
          @m.opt(@m.points_to(bin.name, why="it is moved about")),
        ),
        spot: c.mutable("spot", @m.opt(@m.int)),
        nr: c.col("nr", @m.int),
        n: c.mutable("n", @m.int),
        each: c.col("each", @m.int),
        writer,
        word: c.held_by(
          c.col("word", @m.personal(@m.text(least=1, most=200))),
          writer,
        ),
        high: c.derived("high", @m.opt(@m.int)),
        with_: c.derived("with", @m.opt(@m.int)),
        seen: c.kept("seen", @m.int, starts=0L),
        state: c.state("state", all=[Open, Done, Ended], born=[Open]),
      }
    },
    checks=c => {
      if self.heard is Checks {
        [
          @m.check(
            l => l[c.high].or(@m.lit(0L)).at_most(@m.lit(99L)),
            or_refuse=full,
          ),
        ]
      } else {
        []
      }
    },
  )
}

///|
struct Yards {
  many : @m.Field[Yards, Int64, @m.Told]
  one : @m.Field[Yards, Bool, @m.Told]
  yards : @m.Appends[Yards, Hall]
  patrons : @m.Appends[Yards, Patron]
  bins : @m.Appends[Yards, Bin]
}

///|
struct Loads {
  yard : @m.Field[Loads, @m.Id[Hall], @m.Told]
  bins : @m.Field[Loads, Array[@m.Id[Bin]], @m.Told]
  nexts : @m.Field[Loads, Array[@m.Id[Bin]], @m.Told]
  writers : @m.Field[Loads, Array[@m.Id[Patron]], @m.Told]
  k : @m.Field[Loads, Int64, @m.Told]
  /// The number on the first of them.
  spot : @m.Field[Loads, Int64, @m.Told]
  /// How many bins there are to be made.
  more : @m.Field[Loads, Int64, @m.Told]
  /// Only where it hands any over: no rule is before or after what a decision hands over.
  loads : @m.Appends[Loads, Load]?
  made : @m.Appends[Loads, Bin]?
}

///|
priv struct Hearth_ {
  module_ : @m.Module
  yards : @m.Interaction[Yards, Unit, @m.System]
  comes : @m.Interaction[Loads, Unit, @m.System]
  runs : @m.Interaction[Loads, Unit, @m.System]
}

///|
fn Telling::module_(self : Telling) -> Hearth_ {
  let bin_pen = self.bins()
  let bin = bin_pen.entity()
  let load_pen = self.loads(bin)
  let load = load_pen.entity()
  let (b, l) = (bin.f, load.f)
  let pile = piles(load)
  // A yard with two rows of bins, and with as many people as there will be loads.
  let yards : @m.Interaction[Yards, Unit, @m.System] = @m.interaction(
    "Yards",
    who=@m.system,
    outcome=@m.done(),
    i => {
      many: i.arg("many", @m.int),
      one: i.arg("one", @m.bool),
      yards: i.appends(hall),
      patrons: i.appends(patron),
      bins: i.appends(bin),
    },
    decide=(ctx, args, i) => {
      let at = hall_pen.numbered(ctx, i.yards, [hall.f.state.born(Open)])
      let out = [at.row()]
      for nr in 0L..<args[i.many] {
        let p = patron_pen.numbered(ctx, i.patrons, [
          patron.f.name.to(@m.Personal::of("Bea")),
          patron.f.state.born(Open),
        ])
        out.push(p.row())
        guard nr == 0L || !args[i.one] else { continue }
        for k in 0L..<2L {
          out.push(
            bin_pen.row(i.bins, [
              b.yard.to(at.id()),
              b.spot.to(nr * 2L + k),
              b.high.to(1L),
            ]),
          )
        }
      }
      out
    },
  )
  let loads_of = (name : String, hands : Bool, makes : Bool) => {
    @m.interaction(
      name,
      who=@m.system,
      outcome=@m.done(),
      i => {
        let why = "nobody asks for the yard here"
        {
          yard: i.arg_id("yard_id", hall.name, @m.anyones()),
          bins: i.arg_ids("bin_ids", bin.name, @m.anyones().on_its_own(why~)),
          nexts: i.arg_ids("next_ids", bin.name, @m.anyones().on_its_own(why~)),
          writers: i.arg_ids(
            "writer_ids",
            patron.name,
            @m.anyones().on_its_own(why~),
          ),
          k: i.arg("k", @m.int),
          spot: i.arg("spot", @m.int),
          more: i.arg("more", @m.int),
          loads: if hands {
            Some(i.appends(load))
          } else {
            None
          },
          made: if makes {
            Some(i.appends(bin))
          } else {
            None
          },
        }
      },
      decide=(_, args, i) => {
        let made = []
        for nr in 0L..<args[i.more] {
          made.push(
            bin_pen.row(i.made.unwrap(), [
              b.yard.to(args[i.yard]),
              b.spot.to(args[i.spot] + nr * 2L),
              b.high.to(1L),
            ]),
          )
        }
        guard i.loads is Some(loads) else { return made }
        args[i.writers].mapi((nr, writer) => {
          let at = args[i.bins][nr % args[i.bins].length()]
          load_pen.row(loads, [
            l.yard.to(args[i.yard]),
            l.bin.to(at),
            l.next.to(args[i.nexts][nr % args[i.nexts].length()]),
            l.now.to(Some(at.pointer())),
            l.spot.to(
              Some(args[i.spot] + (nr % args[i.bins].length()).to_int64() * 2L),
            ),
            l.nr.to(args[i.k] + nr.to_int64()),
            l.n.to(2L),
            l.each.to(3L),
            l.writer.to(writer),
            l.word.to(@m.Personal::of("a word")),
            l.state.born(Open),
          ])
        })
      },
    )
  }
  let comes : @m.Interaction[Loads, Unit, @m.System] = loads_of(
    "Comes", true, false,
  )
  let runs : @m.Interaction[Loads, Unit, @m.System] = loads_of(
    "Runs",
    self.becomes is Come,
    self.becomes is Found,
  )
  let through = (
    w : @m.Wiring,
    does : (@m.Host[Load, Loads]) -> Array[@m.Effect[Load, Loads]],
  ) => {
    w.when_asked(runs, (i, _) => {
      [
        @m.each(
          load,
          within=l.yard,
          of=e => e[i.yard],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (x, _) => {
            let all = does(x)
            @m.always(load_pen.apply(all[0], more=all[1:].to_owned()))
          },
        ),
      ]
    })
  }
  let done = (x : @m.Host[Load, Loads]) => {
    x.moves(l.state, from=[Open], to=Done, or_refuse=over)
  }
  let module_ = @m.module_(
    "telling",
    [
      hall.part(),
      reeve.part(),
      patron.part(),
      bin.part(),
      load.part(),
      yards.part(),
      comes.part(),
      runs.part(),
      leaves.part(),
      @m.unfinished_goes_to(@m.system).part(),
      ..if self.stands is Piled {
        [pile.part()]
      } else {
        []
      },
    ],
    wires=w => {
      let where_ = (x : @m.Raw[Load, @m.Plain]) => {
        x[l.state].among([Open, Done])
      }
      let order = (x : @m.Raw[Load, @m.Plain]) => x[l.nr]
      let worth = (x : @m.Raw[Load, @m.Plain]) => x[l.n].times(x[l.each])
      let word = (x : @m.Raw[Load, @m.Plain]) => x[l.word].or_erased(@m.lit(""))
      let last = (x : @m.Raw[Load, @m.Plain]) => x[l.n]
      match self.stands {
        Made => {
          let by = l.bin
          w.compute(b.many, @m.count(load, by~, where_~))
          w.compute(b.worth, @m.sum(load, by~, value=worth, where_~))
          w.compute(b.last, @m.latest(load, by~, value=last, order~, where_~))
          w.compute(b.word, @m.latest(load, by~, value=word, order~, where_~))
        }
        Now => {
          let by = l.now.maybe_pointed()
          w.compute(b.many, @m.count(load, by~, where_~))
          w.compute(b.worth, @m.sum(load, by~, value=worth, where_~))
          w.compute(b.last, @m.latest(load, by~, value=last, order~, where_~))
          w.compute(b.word, @m.latest(load, by~, value=word, order~, where_~))
        }
        Alike | Piled => {
          let by = @m.alike(l.spot.maybe_is_in(b.spot), more=[
            l.yard.is_in(b.yard),
          ])
          w.compute(b.many, @m.count(load, by~, where_~))
          w.compute(b.worth, @m.sum(load, by~, value=worth, where_~))
          w.compute(b.last, @m.latest(load, by~, value=last, order~, where_~))
          w.compute(b.word, @m.latest(load, by~, value=word, order~, where_~))
        }
      }
      if self.stands is Piled {
        let p = pile.f
        let by = @m.alike(l.spot.maybe_is_in(p.spot), more=[
          l.yard.is_in(p.yard),
        ])
        w.compute(p.worth, @m.sum(load, by~, value=worth, where_~))
        w.compute(p.last, @m.latest(load, by~, value=last, order~, where_~))
        w.compute(p.word, @m.latest(load, by~, value=word, order~, where_~))
      }
      w.compute(l.high, @m.lookup(l.now.maybe_now_then(b.high)))
      w.compute(l.with_, @m.lookup(l.now.maybe_now_then(b.many)))
      // Those of the hall that the other examples use.
      w.compute(hall.f.total, @m.count(load, by=l.yard))
      w.when_asked(leaves, (i, _) => {
        [
          @m.at(
            patron,
            e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
            (x, _) => goes(patron_pen, x, patron.f.state, Done),
          ),
        ]
      })
      match self.becomes {
        Come | Found => ()
        Differ => through(w, x => [x.set(l.n, x[l.n] + @m.lit(1L)), done(x)])
        Move =>
          through(w, x => {
            [
              x.set(l.now, @m.some(x[l.next].pointer())),
              x.set(l.spot, @m.some(x[l.spot].or(@m.lit(0L)) + @m.lit(1L))),
              done(x),
            ]
          })
        Aside =>
          through(w, x => {
            [x.set(l.now, @m.none()), x.set(l.spot, @m.none()), done(x)]
          })
        End =>
          through(w, x => {
            [x.moves(l.state, from=[Open], to=Ended, or_refuse=over)]
          })
        Go => through(w, x => [x.remove()])
        Rise =>
          w.when_asked(runs, (i, _) => {
            [
              @m.each(
                bin,
                within=b.yard,
                of=e => e[i.yard],
                missing=not_found,
                where_=(_, _) => @m.lit(true),
                (x, _) => {
                  @m.always(
                    bin_pen.apply(x.set(b.high, x[b.high] + @m.lit(1L))),
                  )
                },
              ),
            ]
          })
      }
      if self.heard is After {
        for to in [Open, Done, Ended] {
          w.on(l.state.enters(to), [
            @m.at(load, _ => @m.own_row(), (x, _) => {
              let many = match self.stands {
                Made => x[l.bin.then(b.many)]
                Now | Alike | Piled => x[l.with_].or(@m.lit(0L))
              }
              @m.always(
                load_pen.apply(x.set(l.seen, many + x[l.high].or(@m.lit(0L)))),
              )
            }),
          ])
        }
      }
    },
  )
  { module_, yards, comes, runs, }
}

///|
/// All there are.
fn all_tellings() -> Array[Telling] {
  let out = []
  for stands in [Stands::Made, Now, Alike, Piled] {
    for becomes in [Becomes::Come, Differ, Move, Aside, End, Go, Rise, Found] {
      for one in [true, false] {
        for heard in [Heard::Nobody, After, Checks] {
          // No layer comes after where nothing enters anything.
          guard !(heard is After && becomes is (Go | Rise | Found)) else {
            continue
          }
          // Whoever refers to one refers to one that is there.
          guard !(becomes is Found && !(stands is (Alike | Piled))) else {
            continue
          }
          for erased in [false, true] {
            // Of whoever is erased nothing more is written.
            guard !(erased && becomes is Come) else { continue }
            out.push({ stands, becomes, one, heard, erased, })
          }
        }
      }
    }
  }
  out
}

///|
/// What it sends when it is about so many loads, and what is wrong afterwards.
async fn Telling::sends(
  self : Telling,
  under : &@driver.DatabaseDriver,
  many : Int32,
) -> (Array[Sent], Array[String]) {
  let its = self.module_()
  let yard = Yard::open(under, its.module_, [])
  let system = yard.door.system("the yard")
  let born = yard.does(its.yards, system, [
      its.yards.f.many.to(many.to_int64()),
      its.yards.f.one.to(self.one),
    ]).born
  let of = (entity : String) => {
    born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
  }
  let at = of("Hall")[0]
  let bins = of("Bin")
  let writers = of("Patron")
  let does = async fn(
    which : @m.Interaction[Loads, Unit, @m.System],
    k : Int64,
    spot : Int64,
    more : Int32,
  ) {
    let half = (nr : Int32) => {
      let out = []
      for i, id in bins {
        if i % 2 == nr {
          out.push(@m.Id::parse(id))
        }
      }
      out
    }
    ignore(
      yard.does(which, system, [
        which.f.yard.to(@m.Id::parse(at)),
        which.f.bins.to(half(0)),
        which.f.nexts.to(half(1)),
        which.f.writers.to(writers.map(id => @m.Id::parse(id))),
        which.f.k.to(k),
        which.f.spot.to(spot),
        which.f.more.to(more.to_int64()),
      ]),
    )
  }
  // Of those that have no bin yet, none has this number.
  let first = if self.becomes is Found { 1000L } else { 0L }
  does(its.comes, 1L, first, 0)
  if self.erased {
    for id in writers {
      ignore(yard.does(leaves, system, [leaves.f.patron.to(@m.Id::parse(id))]))
    }
  }
  let sent = yard.watched.during(() => {
    does(
      its.runs,
      100L,
      // A number no load has had, so that there is no pile either.
      if self is { stands: Piled, becomes: Come, .. } {
        2000L
      } else {
        first
      },
      if self.becomes is Found {
        bins.length() / 2
      } else {
        0
      },
    )
  })
  let wrong = []
  let count = async fn(what : String, sql : String, wanted : Int32) {
    guard yard.watched.under.query(sql, []) is [row] &&
      row.get_at(0) is Some(Int(n)) else {
      fail("nothing is said")
    }
    if n != wanted.to_int64() {
      wrong.push("\{what} \{n}, not \{wanted}")
    }
  }
  let (of, wanted) = match self.becomes {
    Come => ("\"nr\" >= 100 AND \"state\" = 'open'", many)
    Differ => ("\"n\" = 3 AND \"state\" = 'done'", many)
    Move => ("\"now_id\" = \"next_id\" AND \"state\" = 'done'", many)
    Aside => ("\"now_id\" IS NULL AND \"state\" = 'done'", many)
    End => ("\"state\" = 'ended'", many)
    Go => ("1 = 1", 0)
    Rise => ("\"state\" = 'open'", many)
    Found =>
      (
        "EXISTS (SELECT 1 FROM \"Bin\" b WHERE b.\"yard_id\" = \"Load\".\"yard_id\" AND b.\"spot\" = \"Load\".\"spot\" AND b.\"many\" > 0)",
        many,
      )
  }
  count("done", "SELECT count(*) FROM \"Load\" WHERE \{of}", wanted)
  let by = if self.stands is Made { "bin_id" } else { "now_id" }
  let of_it = if self.stands is (Alike | Piled) {
    "l.\"yard_id\" = b.\"yard_id\" AND l.\"spot\" = b.\"spot\""
  } else {
    "l.\"\{by}\" = b.\"id\""
  }
  let there = "FROM \"Load\" l WHERE \{of_it} AND l.\"state\" <> 'ended'"
  let last = (what : String) => {
    "(SELECT l.\"\{what}\" \{there} ORDER BY l.\"nr\" DESC LIMIT 1)"
  }
  let wrong_of = (what : String) => {
    "SELECT count(*) FROM \"\{what}\" b WHERE b.\"many\" <> (SELECT count(*) \{there}) OR b.\"worth\" <> (SELECT coalesce(sum(l.\"n\" * l.\"each\"), 0) \{there}) OR coalesce(b.\"last\", -1) <> coalesce(\{last("n")}, -1) OR coalesce(b.\"word\", '') <> coalesce(\{last("word")}, '')"
  }
  count("told wrong", wrong_of("Bin"), 0)
  if self.stands is Piled {
    count("told wrong of piles", wrong_of("Pile"), 0)
    count(
      "loads without a pile",
      "SELECT count(*) FROM \"Load\" l WHERE l.\"spot\" IS NOT NULL AND l.\"state\" <> 'ended' AND NOT EXISTS (SELECT 1 FROM \"Pile\" b WHERE \{of_it})",
      0,
    )
    count(
      "piles of nothing",
      "SELECT count(*) FROM \"Pile\" b WHERE NOT EXISTS (SELECT 1 \{there})",
      0,
    )
  }
  if self.heard is After {
    // All stand where they stood when the layer began.
    let high = "(SELECT b.\"high\" FROM \"Bin\" b WHERE b.\"id\" = l.\"now_id\")"
    let its = "(SELECT b.\"many\" FROM \"Bin\" b WHERE b.\"id\" = l.\"\{by}\")"
    count(
      "seen wrong",
      "SELECT count(*) FROM \"Load\" l WHERE l.\"seen\" <> coalesce(\{its}, 0) + coalesce(\{high}, 0)\{if self.becomes is Come { " AND l.\"nr\" >= 100" } else { "" }}",
      0,
    )
  }
  let whole = yard.watched.paths.whole(under)
  if whole is [_, ..] {
    wrong.push("read from one end to the other: \{whole.join("; ")}")
  }
  under.close()
  (sent, wrong)
}

///|
async test "whatever becomes of the rows that tell something, it takes as many statements for one as for twelve" {
  let uneven = []
  let undone = []
  let all = all_tellings()
  for one in all {
    let sent = []
    let name = @debug.to_string(one)
    for many in [1, 4, 12] {
      let (its, wrong) = one.sends(@driver.SqliteDriver::open_memory(), many) catch {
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
      if wrong is [_, ..] {
        undone.push("\{name} \{many}: \{wrong.join("; ")}")
        break
      }
      sent.push((many, its))
    }
    if sent.length() == 3 && told_apart(sent) is Some(why) {
      uneven.push("\{name} \{why}")
    }
  }
  println(
    "gone through, \{all.length()} in all: not done \{undone.length()}, uneven \{uneven.length()}",
  )
  let wrong = [..undone, ..uneven]
  assert_true(
    wrong.is_empty(),
    msg="\{wrong.length()} of \{all.length()}:\n\{wrong[:wrong.length().min(5)].to_owned().join("\n")}",
  )
}
