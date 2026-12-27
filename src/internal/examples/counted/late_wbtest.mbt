// Rows that are made out of rows which are new themselves: one rule makes a bud for each bulb of a bed, and the next
// goes through the buds, the new ones too, and makes sure of a leaf for each by its key.

///|
struct Bed {
  buds : @m.Field[Bed, Int64, @m.Derived]
}

///|
let bed_pen : @m.Pen[Bed] = @m.pen(@m.name("Bed"), c => {
  buds: c.derived("buds", @m.int),
})

///|
let bed : @m.Entity[Bed] = bed_pen.entity()

///|
struct Bulb {
  bed : @m.Field[Bulb, @m.Id[Bed], @m.Link]
  nr : @m.Field[Bulb, Int64, @m.Fixed]
}

///|
let bulb_pen : @m.Pen[Bulb] = @m.pen(@m.name("Bulb"), c => {
  bed: c.refers("bed_id", bed.name),
  nr: c.col("nr", @m.int),
})

///|
let bulb : @m.Entity[Bulb] = bulb_pen.entity()

///|
struct Shoot {
  bed : @m.Field[Shoot, @m.Id[Bed], @m.Link]
  nr : @m.Field[Shoot, Int64, @m.Fixed]
  n : @m.Field[Shoot, Int64, @m.Mutable]
}

///|
fn leafy(name : String) -> @m.Pen[Shoot] {
  @m.pen(
    @m.name(name),
    c => {
      bed: c.refers("bed_id", bed.name),
      nr: c.col("nr", @m.int),
      n: c.mutable("n", @m.int),
    },
    keys=c => [@m.key([c.bed.col(), c.nr.col()], replays=false, or_refuse=over)],
  )
}

///|
let bud_pen : @m.Pen[Shoot] = leafy("Bud")

///|
let late_leaf_pen : @m.Pen[Shoot] = leafy("Leaf")

///|
struct Plants {
  many : @m.Field[Plants, Int64, @m.Told]
  beds : @m.Appends[Plants, Bed]
  bulbs : @m.Appends[Plants, Bulb]
}

///|
let plants : @m.Interaction[Plants, Unit, @m.System] = @m.interaction(
  "Plants",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    beds: i.appends(bed),
    bulbs: i.appends(bulb),
  },
  decide=(ctx, args, i) => {
    let one = bed_pen.numbered(ctx, i.beds, [])
    let out = [one.row()]
    for n in 0L..<args[i.many] {
      out.push(
        bulb_pen.row(i.bulbs, [bulb.f.bed.to(one.id()), bulb.f.nr.to(n)]),
      )
    }
    out
  },
)

///|
struct Rains {
  bed : @m.Field[Rains, @m.Id[Bed], @m.Told]
}

///|
let rains : @m.Interaction[Rains, Unit, @m.System] = @m.interaction(
  "Rains",
  who=@m.system,
  outcome=@m.done(),
  i => { bed: i.arg_id("bed_id", bed.name, @m.anyones()), },
)

///|
let garden : @m.Module = @m.module_(
  "garden",
  [
    bed.part(),
    bulb.part(),
    bud_pen.entity().part(),
    late_leaf_pen.entity().part(),
    plants.part(),
    rains.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    let (b, l) = (bud_pen.entity().f, late_leaf_pen.entity().f)
    w.compute(bed.f.buds, @m.count(bud_pen.entity(), by=b.bed))
    w.when_asked(rains, (i, _) => {
      [
        @m.each(
          bulb,
          within=bulb.f.bed,
          of=e => e[i.bed],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (x, _) => {
            bud_pen.in_turn(
              place=0,
              @m.always(
                bud_pen.births(_ => {
                  [
                    b.bed.from(x[bulb.f.bed]),
                    b.nr.from(x[bulb.f.nr]),
                    b.n.from(@m.lit(0L)),
                  ]
                }),
              ),
            )
          },
        ),
        @m.each(
          bud_pen.entity(),
          within=b.bed,
          of=e => e[i.bed],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          rows=@m.WithNew,
          (x, _) => {
            bud_pen.in_turn(
              place=1,
              @m.always(
                late_leaf_pen.births(_ => {
                  [
                    l.bed.from(x[b.bed]),
                    l.nr.from(x[b.nr]),
                    l.n.from(@m.lit(0L)),
                  ]
                }),
              ),
            )
          },
        ),
      ]
    })
  },
)

///|
/// Of the two hundred ways in which new rows are made out of new ones that are foretold, this is one, however many
/// rows there are.
async test "a row for each new one, which another rule has made in the same layer" {
  let all : Map[String, Array[(Int32, Array[Sent])]] = Map([])
  for many in [1, 150, 300] {
    on_both(under => Yard::open(under, garden, []), async fn(yard) {
      let system = yard.door.system("the yard")
      let at = yard.does(plants, system, [plants.f.many.to(many.to_int64())]).born[0].id
      let sent = yard.watched.during(() => {
        ignore(yard.does(rains, system, [rains.f.bed.to(@m.Id::parse(at))]))
      })
      let found = yard.watched.under.query("SELECT count(*) FROM \"Leaf\"", [])
      guard found is [row] && row.get_at(0) is Some(Int(n)) else {
        fail("nothing is said")
      }
      assert_eq(n, many.to_int64())
      all
      .get_or_init(@debug.to_string(yard.watched.under.dialect()), () => [])
      .push((many, sent))
    })
  }
  for name, sent in all {
    guard sent is [one, more, most] else { fail(name) }
    assert_eq((name, told_apart([one, more])), (name, None))
    // They are written two hundred at a time. Whatever is held is held at once.
    let held = (sent : Array[Sent]) => {
      sent.iter().filter(s => kind_of(s.sql) == Lock).count()
    }
    assert_eq((name, held(most.1)), (name, held(one.1)))
    assert_true(most.1.length() <= 2 * one.1.length())
  }
}

///|
/// What is done with the row a key leads to.
#derive(Debug)
priv enum Then_ {
  Says
  /// Where something holds of the row above it, which nobody holds.
  WhereAbove
  /// What stands in the row above it.
  AsAbove
  Makes_
  /// The key leads to none, and the row is made.
  Sure_
  /// All are on one stove, and the number is what that one has heard in the end: every knock writes it.
  OneStove
  /// The key leads to none, and something else is made.
  Instead
  /// The one before it changes the number by which the next goes.
  Moves_
}

///|
/// Its number never changes.
struct Hob {
  k : @m.Field[Hob, Int64, @m.Fixed]
}

///|
let hob_pen : @m.Pen[Hob] = @m.pen(@m.name("Hob"), c => {
  k: c.col("k", @m.int),
})

///|
let hob : @m.Entity[Hob] = hob_pen.entity()

///|
struct Stove {
  heard : @m.Field[Stove, Int64, @m.Mutable]
}

///|
let stove_pen : @m.Pen[Stove] = @m.pen(@m.name("Stove"), c => {
  heard: c.mutable("heard", @m.int),
})

///|
let stove : @m.Entity[Stove] = stove_pen.entity()

///|
/// Found by its tag.
struct Pot {
  stove : @m.Field[Pot, @m.Id[Stove], @m.Link]
  hob : @m.Field[Pot, @m.Id[Hob], @m.Link]
  tag : @m.Field[Pot, Int64, @m.Fixed]
  heard : @m.Field[Pot, Int64, @m.Mutable]
  said : @m.Field[Pot, Int64, @m.Mutable]
}

///|
let pot_pen : @m.Pen[Pot] = @m.pen(
  @m.name("Pot"),
  c => {
    stove: c.refers("stove_id", stove.name),
    hob: c.refers("hob_id", hob.name),
    tag: c.col("tag", @m.int),
    heard: c.mutable("heard", @m.int),
    said: c.mutable("said", @m.int),
  },
  keys=c => [@m.key([c.tag.col()], replays=false, or_refuse=over)],
)

///|
let pot : @m.Entity[Pot] = pot_pen.entity()

///|
struct Crumb {
  tag : @m.Field[Crumb, Int64, @m.Fixed]
}

///|
let crumb_pen : @m.Pen[Crumb] = @m.pen(
  @m.name("Crumb"),
  c => { tag: c.col("tag", @m.int), },
  keys=c => [@m.key([c.tag.col()], replays=false, or_refuse=over)],
)

///|
let crumb : @m.Entity[Crumb] = crumb_pen.entity()

///|
/// One for each crumb.
struct Trivet {
  tag : @m.Field[Trivet, Int64, @m.Fixed]
}

///|
let trivet_pen : @m.Pen[Trivet] = @m.pen(
  @m.name("Trivet"),
  c => { tag: c.col("tag", @m.int), },
  keys=c => [@m.key([c.tag.col()], replays=false, or_refuse=over)],
)

///|
let trivet : @m.Entity[Trivet] = trivet_pen.entity()

///|
struct Knock {
  pot : @m.Field[Knock, @m.Id[Pot], @m.Link]
}

///|
let knock_pen : @m.Pen[Knock] = @m.pen(@m.name("Knock"), c => {
  pot: c.refers("pot_id", pot.name),
})

///|
let knock : @m.Entity[Knock] = knock_pen.entity()

///|
struct Cooks {
  tags : @m.Field[Cooks, Array[Int64], @m.Told]
  /// All on one stove.
  one : @m.Field[Cooks, Bool, @m.Told]
  /// What the stove of each has heard already.
  heard : @m.Field[Cooks, Array[Int64], @m.Told]
  hobs : @m.Appends[Cooks, Hob]
  stoves : @m.Appends[Cooks, Stove]
  pots : @m.Appends[Cooks, Pot]
}

///|
/// A pot for each tag, on a stove of its own that has heard so much; all on one: what is said of the first.
let cooks : @m.Interaction[Cooks, Unit, @m.System] = @m.interaction(
  "Cooks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    tags: i.arg("tags", @m.list(@m.int)),
    one: i.arg("one", @m.bool),
    heard: i.arg("heard", @m.list(@m.int)),
    hobs: i.appends(hob),
    stoves: i.appends(stove),
    pots: i.appends(pot),
  },
  decide=(ctx, args, i) => {
    let out = []
    let shared = stove_pen.numbered(ctx, i.stoves, [
      stove.f.heard.to(args[i.heard][0]),
    ])
    out.push(shared.row())
    for at, n in args[i.tags] {
      let above = hob_pen.numbered(ctx, i.hobs, [hob.f.k.to(7L)])
      out.push(above.row())
      let on = if args[i.one] {
        shared
      } else {
        let on = stove_pen.numbered(ctx, i.stoves, [
          stove.f.heard.to(args[i.heard][at]),
        ])
        out.push(on.row())
        on
      }
      out.push(
        pot_pen.row(i.pots, [
          pot.f.stove.to(on.id()),
          pot.f.hob.to(above.id()),
          pot.f.tag.to(n),
          // Of its own, or all who knock would first look for the same.
          pot.f.heard.to(-1L - n),
          pot.f.said.to(0L),
        ]),
      )
    }
    out
  },
)

///|
struct Visits {
  pots : @m.Field[Visits, Array[@m.Id[Pot]], @m.Told]
  knocks : @m.Appends[Visits, Knock]
}

///|
let visits : @m.Interaction[Visits, Unit, @m.System] = @m.interaction(
  "Visits",
  who=@m.system,
  outcome=@m.done(),
  i => {
    pots: i.arg_ids(
      "pot_ids",
      pot.name,
      @m.anyones().on_its_own(why="any may be knocked at"),
    ),
    knocks: i.appends(knock),
  },
  decide=(_, args, i) => {
    args[i.pots].map(p => knock_pen.row(i.knocks, [knock.f.pot.to(p)]))
  },
)

///|
struct Fills {
  tag : @m.Field[Fills, Int64, @m.Told]
  stove : @m.Field[Fills, @m.Id[Stove], @m.Told]
  hob : @m.Field[Fills, @m.Id[Hob], @m.Told]
}

///|
/// Puts a pot with this tag there, unless there is a trivet with it.
let fills : @m.Interaction[Fills, Unit, @m.System] = @m.interaction(
  "Fills",
  who=@m.system,
  outcome=@m.done(),
  i => {
    tag: i.arg("tag", @m.int),
    stove: i.arg_id("stove_id", stove.name, @m.anyones()),
    hob: i.arg_id("hob_id", hob.name, @m.anyones()),
  },
)

///|
/// Each knock is heard by the stove, and by the pot as many as its stove has heard. That number is the tag of another
/// one: which one cannot be told before both are done.
fn Then_::kitchen(self : Then_) -> @m.Module {
  @m.module_(
    "kitchen",
    [
      hob.part(),
      stove.part(),
      pot.part(),
      crumb.part(),
      trivet.part(),
      knock.part(),
      cooks.part(),
      visits.part(),
      fills.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(fills, (i, _) => {
        [
          @m.at(
            trivet,
            e => {
              @m.by_key(
                [trivet.f.tag.matches(e[i.tag])],
                missing=pot_pen.births(_ => {
                  [
                    pot.f.stove.from(e[i.stove]),
                    pot.f.hob.from(e[i.hob]),
                    pot.f.tag.from(e[i.tag]),
                    pot.f.heard.from(@m.lit(-1L)),
                    pot.f.said.from(@m.lit(0L)),
                  ]
                }),
              )
            },
            (_, _) => @m.always(@m.skip(why="there is a trivet")),
          ),
        ]
      })
      if self is Instead {
        w.on(crumb.born(), [
          @m.at(crumb, _ => @m.own_row(), (c, _) => {
            @m.always(
              trivet_pen.births(_ => [trivet.f.tag.from(c[crumb.f.tag])]),
            )
          }),
        ])
      }
      let heard = (e : @m.Event[Pot, Knock]) => {
        if self is OneStove {
          e[knock.f.pot.then(pot.f.stove).then(stove.f.heard)] +
          e[knock.f.pot.then(pot.f.tag)]
        } else {
          e[knock.f.pot.then(pot.f.heard)]
        }
      }
      let leads = (then_ : (@m.Host[Pot, Knock]) -> @m.Cases[Pot, Knock]) => {
        @m.at(
          pot,
          e => {
            @m.by_key(
              [pot.f.tag.matches(heard(e))],
              missing=if self is Instead {
                crumb_pen.births(_ => [crumb.f.tag.from(heard(e))])
              } else {
                @m.refuse(not_found)
              },
            )
          },
          (p, e) => {
            let cases = pot_pen.in_turn(
              place=2,
              by=if self is Moves_ {
                [e[knock.f.pot.then(pot.f.tag)].first_least()]
              } else {
                []
              },
              then_(p),
            )
            // Which pot it is, is told by the stove itself.
            let cases = if self is OneStove {
              stove_pen.in_turn(place=2, cases)
            } else {
              cases
            }
            // Of each there is one crumb.
            if self is (Instead | Makes_) {
              crumb_pen.in_turn(place=2, cases)
            } else {
              cases
            }
          },
        )
      }
      let says = (p : @m.Host[Pot, Knock], n : @m.Expr[Pot, Knock, Int64]) => {
        pot_pen.apply(p.set(pot.f.said, n))
      }
      let hears = [
        @m.at(stove, e => @m.by_id(e[knock.f.pot.then(pot.f.stove)]), (s, _) => {
          stove_pen.in_turn(
            place=0,
            @m.always(
              stove_pen.apply(
                s.set(stove.f.heard, s[stove.f.heard] + @m.lit(1L)),
              ),
            ),
          )
        }),
        @m.at(pot, e => @m.by_id(e[knock.f.pot]), (p, _) => {
          // It goes by what the stove has heard, and what the pot has heard is gone by after it.
          stove_pen.in_turn(
            place=1,
            pot_pen.in_turn(
              place=1,
              @m.always(
                pot_pen.apply(
                  p.set(pot.f.heard, p[pot.f.stove.then(stove.f.heard)]),
                ),
              ),
            ),
          )
        }),
      ]
      if self is OneStove {
        ignore(hears.pop())
      }
      w.on(
        knock.born(),
        [
          ..hears,
          match self {
            Says | OneStove | Instead =>
              leads(p => @m.always(says(p, @m.lit(7L))))
            Moves_ =>
              leads(p => {
                @m.always(
                  pot_pen.apply(p.set(pot.f.said, @m.lit(7L)), more=[
                    p.set(pot.f.heard, p[pot.f.heard] + @m.lit(1000L)),
                  ]),
                )
              })
            WhereAbove =>
              leads(p => {
                @m.when(
                  p[pot.f.hob.then(hob.f.k)].at_least(@m.lit(7L)),
                  says(p, @m.lit(7L)),
                ).otherwise(@m.skip(why="it is not"))
              })
            AsAbove =>
              leads(p => @m.always(says(p, p[pot.f.hob.then(hob.f.k)])))
            Makes_ =>
              leads(p => {
                @m.always(
                  crumb_pen.births(_ => [crumb.f.tag.from(p[pot.f.tag])]),
                )
              })
            Sure_ =>
              @m.at(
                crumb,
                (e : @m.Event[Crumb, Knock]) => {
                  crumb_pen.or_born(
                    [crumb.f.tag.matches(e[knock.f.pot.then(pot.f.heard)])],
                    [],
                  )
                },
                (_, _) => {
                  crumb_pen.in_turn(
                    place=2,
                    pot_pen.in_turn(
                      place=2,
                      @m.always(@m.skip(why="it is there")),
                    ),
                  )
                },
              )
          },
        ],
      )
    },
  )
}

///|
/// What so many visits send, once it is seen that each has come to what it should.
async fn Then_::sends(self : Then_, yard : Yard, many : Int32) -> Array[Sent] {
  let system = yard.door.system("the yard")
  let tags = Array::makei(many, i => i.to_int64())
  let led = if self is OneStove { 1000L + many.to_int64() } else { 1000L }
  let tags = [..tags, ..tags.map(n => n + led)]
  let ids = yard.does(cooks, system, [
      cooks.f.tags.to(tags),
      cooks.f.one.to(self is OneStove),
      cooks.f.heard.to(
        tags.map(n => if self is OneStove { 1000L } else { n + 999L }),
      ),
    ]).born
    .filter(r => r.entity == "Pot")
    .map(r => @m.Id::parse(r.id))
  let sent = yard.watched.during(() => {
    ignore(yard.does(visits, system, [visits.f.pots.to(ids[:many].to_owned())]))
  })
  let found = yard.watched.under.query(
    "SELECT (SELECT count(*) FROM \"Pot\" WHERE \"said\" = 7 AND \"tag\" >= 1000) + (SELECT count(*) FROM \"Crumb\" WHERE \"tag\" >= 1000)",
    [],
  )
  guard found is [row] && row.get_at(0) is Some(Int(n)) else {
    fail("nothing is said")
  }
  let name = @debug.to_string(self)
  assert_eq((name, n), (name, many.to_int64()))
  sent
}

///|
/// So the row is held only when its turn has come, and yet not one by one: once those before them are done it can be
/// told of all.
async test "each looks for a row by a number that rules before it write in the same layer" {
  let wrong = []
  for one in [Says, WhereAbove, AsAbove, Makes_, Sure_] {
    let all : Map[String, Array[(Int32, Array[Sent])]] = Map([])
    for many in [1, 4, 40] {
      on_both(under => Yard::open(under, one.kitchen(), []), async fn(yard) {
        all
        .get_or_init(@debug.to_string(yard.watched.under.dialect()), () => [])
        .push((many, one.sends(yard, many)))
      })
    }
    for name, sent in all {
      if told_apart(sent) is Some(why) {
        wrong.push("\{@debug.to_string(one)} on \{name} \{why}")
      }
    }
  }
  assert_true(wrong.is_empty(), msg=wrong.join("\n"))
}

///|
/// Where more than so many may each have written it, what the number will be is not worked out before they have. It is
/// a few statements more from there on, and not one for each.
async test "each looks for a row by a number that all of them write" {
  let all : Map[String, Array[(Int32, Array[Sent])]] = Map([])
  for many in [4, 40, 150] {
    on_both(under => Yard::open(under, OneStove.kitchen(), []), async fn(yard) {
      all
      .get_or_init(@debug.to_string(yard.watched.under.dialect()), () => [])
      .push((many, OneStove.sends(yard, many)))
    })
  }
  for name, sent in all {
    guard sent is [few, more, most] else { fail(name) }
    assert_eq((name, told_apart([more, most])), (name, None))
    assert_true(
      most.1.length() <= few.1.length() + 6,
      msg="\{name}: \{few.1.length()}, \{most.1.length()}",
    )
  }
}

///|
struct Tub {
  n : @m.Field[Tub, Int64, @m.Fixed]
}

///|
let tub_pen : @m.Pen[Tub] = @m.pen(@m.name("Tub"), c => {
  n: c.col("n", @m.int),
})

///|
let tub : @m.Entity[Tub] = tub_pen.entity()

///|
struct Duck {
  tub : @m.Field[Duck, @m.Id[Tub], @m.Link]
  n : @m.Field[Duck, Int64, @m.Fixed]
}

///|
let duck_pen : @m.Pen[Duck] = @m.pen(
  @m.name("Duck"),
  c => { tub: c.refers("tub_id", tub.name), n: c.col("n", @m.int), },
  keys=c => [@m.key([c.tub.col(), c.n.col()], replays=false, or_refuse=over)],
)

///|
let duck : @m.Entity[Duck] = duck_pen.entity()

///|
struct Bathes {
  many : @m.Field[Bathes, Int64, @m.Told]
  tubs : @m.Appends[Bathes, Tub]
  ducks : @m.Appends[Bathes, Duck]
}

///|
let bathes : @m.Interaction[Bathes, Unit, @m.System] = @m.interaction(
  "Bathes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    tubs: i.appends(tub),
    ducks: i.appends(duck),
  },
  decide=(ctx, args, i) => {
    let one = tub_pen.numbered(ctx, i.tubs, [tub.f.n.to(0L)])
    let out = [one.row()]
    for n in 0L..<args[i.many] {
      out.push(duck_pen.row(i.ducks, [duck.f.tub.to(one.id()), duck.f.n.to(n)]))
    }
    out
  },
)

///|
struct Doubles {
  tub : @m.Field[Doubles, @m.Id[Tub], @m.Told]
}

///|
let doubles : @m.Interaction[Doubles, Unit, @m.System] = @m.interaction(
  "Doubles",
  who=@m.system,
  outcome=@m.done(),
  i => { tub: i.arg_id("tub_id", tub.name, @m.anyones()), },
)

///|
/// Eight rules, one after the other, and each makes one more of every duck there is by then: the last does so in as many
/// ways as there are choices among those before it.
let pool : @m.Module = @m.module_(
  "pool",
  [
    tub.part(),
    duck.part(),
    bathes.part(),
    doubles.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.when_asked(doubles, (i, _) => {
      Array::makei(8, place => {
        @m.each(
          duck,
          within=duck.f.tub,
          of=e => e[i.tub],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          rows=@m.WithNew,
          through=duck_pen.rows_in_turn(by=[duck.f.n.rising()]),
          (d, _) => {
            duck_pen.in_turn(
              place~,
              @m.always(
                duck_pen.births(_ => {
                  [
                    duck.f.tub.from(d[duck.f.tub]),
                    duck.f.n.from(d[duck.f.n] + @m.lit(1000L << place)),
                  ]
                }),
              ),
            )
          },
        )
      })
    })
  },
)

///|
/// One of them can come of the others in hundreds of ways, and only two hundred are foretold. All are made for all
/// that, and what was not foretold is held for all at once when its turn has come.
async test "there are more ways to make rows out of new ones than are foretold" {
  let all : Map[String, Array[(Int32, Array[Sent])]] = Map([])
  for many in [1, 2, 3] {
    on_both(under => Yard::open(under, pool, []), async fn(yard) {
      let system = yard.door.system("the yard")
      let at = yard.does(bathes, system, [bathes.f.many.to(many.to_int64())]).born[0].id
      let sent = yard.watched.during(() => {
        ignore(yard.does(doubles, system, [doubles.f.tub.to(@m.Id::parse(at))]))
      })
      assert_eq(yard.rows_of("Duck"), many * 256)
      all
      .get_or_init(@debug.to_string(yard.watched.under.dialect()), () => [])
      .push((many, sent))
    })
  }
  for name, sent in all {
    guard sent is [(_, few), .., (_, most)] else { fail(name) }
    // Rows go to the database two hundred at a time, and there are five hundred more of them.
    assert_true(
      most.length() <= few.length() + 12,
      msg="\{name}: \{few.length()}, \{most.length()}",
    )
  }
}
