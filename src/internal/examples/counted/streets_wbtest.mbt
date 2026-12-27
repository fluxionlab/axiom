// Two sets in one another: the houses of a street, and the rooms of each. Whether the door of a house is shut
// is told by its keeper, and what is written for a house points at what its keeper points at.

///|
struct Office {
  nr : @m.Field[Office, Int64, @m.Fixed]
}

///|
let office_pen : @m.Pen[Office] = @m.pen(@m.name("Office"), c => {
  nr: c.col("nr", @m.int),
})

///|
let office : @m.Entity[Office] = office_pen.entity()

///|
struct Keeper {
  office : @m.Field[Keeper, @m.Id[Office], @m.Link]
  keys : @m.Field[Keeper, Int64, @m.Fixed]
}

///|
let keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  office: c.refers("office_id", office.name),
  keys: c.col("keys", @m.int),
})

///|
let keeper : @m.Entity[Keeper] = keeper_pen.entity()

///|
struct Street {
  state : @m.Field[Street, Phase, @m.Staged]
}

///|
let street_pen : @m.Pen[Street] = @m.pen(@m.name("Street"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let street : @m.Entity[Street] = street_pen.entity()

///|
struct House {
  street : @m.Field[House, @m.Id[Street], @m.Link]
  /// What the last chamber is, and what the last is that is written of it: the second goes by an order the
  /// database does not know.
  last : @m.Field[House, Int64?, @m.Derived]
  words : @m.Field[House, Int64?, @m.Derived]
  keeper : @m.Field[House, @m.Id[Keeper], @m.Link]
  since : @m.Field[House, @m.Time, @m.Fixed]
  state : @m.Field[House, Phase, @m.Staged]
}

///|
let house_pen : @m.Pen[House] = @m.pen(@m.name("House"), c => {
  street: c.refers("street_id", street.name),
  last: c.derived("last", @m.opt(@m.int)),
  words: c.derived("words", @m.opt(@m.int)),
  keeper: c.refers("keeper_id", keeper.name),
  since: c.col("since", @m.time),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let house : @m.Entity[House] = house_pen.entity()

///|
struct Chamber {
  house : @m.Field[Chamber, @m.Id[House], @m.Link]
  nr : @m.Field[Chamber, Int64, @m.Fixed]
  state : @m.Field[Chamber, Phase, @m.Staged]
}

///|
let chamber_pen : @m.Pen[Chamber] = @m.pen(@m.name("Chamber"), c => {
  house: c.refers("house_id", house.name),
  nr: c.col("nr", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let chamber : @m.Entity[Chamber] = chamber_pen.entity()

///|
struct Notice {
  house : @m.Field[Notice, @m.Id[House], @m.Link]
  office : @m.Field[Notice, @m.Id[Office], @m.Link]
}

///|
let notice_pen : @m.Pen[Notice] = @m.pen(@m.name("Notice"), c => {
  house: c.refers("house_id", house.name),
  office: c.refers("office_id", office.name),
})

///|
let notice : @m.Entity[Notice] = notice_pen.entity()

///|
struct Lays {
  many : @m.Field[Lays, Int64, @m.Told]
  offices : @m.Appends[Lays, Office]
  keepers : @m.Appends[Lays, Keeper]
  streets : @m.Appends[Lays, Street]
  houses : @m.Appends[Lays, House]
  chambers : @m.Appends[Lays, Chamber]
}

///|
/// A street of so many houses, each with a keeper of its own, who has an office of their own, and one chamber.
let lays : @m.Interaction[Lays, Unit, @m.System] = @m.interaction(
  "Lays",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    offices: i.appends(office),
    keepers: i.appends(keeper),
    streets: i.appends(street),
    houses: i.appends(house),
    chambers: i.appends(chamber),
  },
  decide=(ctx, args, i) => {
    let at = street_pen.numbered(ctx, i.streets, [street.f.state.born(Open)])
    let out = [at.row()]
    for n in 0L..<args[i.many] {
      let o = office_pen.numbered(ctx, i.offices, [office.f.nr.to(n)])
      let k = keeper_pen.numbered(ctx, i.keepers, [
        keeper.f.office.to(o.id()),
        keeper.f.keys.to(1L),
      ])
      let h = house_pen.numbered(ctx, i.houses, [
        house.f.street.to(at.id()),
        house.f.keeper.to(k.id()),
        house.f.since.to(@m.at_ms(1_600_000_000_000L)),
        house.f.state.born(Open),
      ])
      out.append([
        o.row(),
        k.row(),
        h.row(),
        chamber_pen.row(i.chambers, [
          chamber.f.house.to(h.id()),
          chamber.f.nr.to(1L),
          chamber.f.state.born(Open),
        ]),
      ])
    }
    out
  },
)

///|
/// How many keys somebody has counted who has walked through a street.
struct Walk {
  street : @m.Field[Walk, @m.Id[Street], @m.Link]
  keys : @m.Field[Walk, Int64, @m.Fixed]
}

///|
let walk_pen : @m.Pen[Walk] = @m.pen(@m.name("Walk"), c => {
  street: c.refers("street_id", street.name),
  keys: c.col("keys", @m.int),
})

///|
let walk : @m.Entity[Walk] = walk_pen.entity()

///|
struct Walks {
  street : @m.Field[Walks, @m.Id[Street], @m.Told]
  keepers : @m.Field[Walks, Array[@m.Id[Keeper]], @m.Told]
  one : @m.Protects[Walks, Keeper]
  set : @m.ProtectsSet[Walks, House, Street]
  walks : @m.Appends[Walks, Walk]
}

///|
/// Counts the keys of the keepers it is told of, or where it is told of none, of those of the houses, whom only
/// the decision comes to know. `each`: it asks for one after the other.
fn walks(name : String, each : Bool) -> @m.Interaction[Walks, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      street: i.arg_id("street_id", street.name, @m.anyones()),
      keepers: i.arg_ids(
        "keeper_ids",
        keeper.name,
        @m.anyones().on_its_own(
          why="nobody asks for the office of a keeper here",
        ),
      ),
      one: i.protects(keeper, k => [k.keys.col()]),
      set: i.protects_set(
        house,
        within=h => h.street,
        may_grow="a street is laid once",
        h => [h.keeper.col()],
      ),
      walks: i.appends(walk),
    },
    decide=(ctx, args, i) => {
      let mut who = args[i.keepers]
      if who.is_empty() {
        who = ctx.all(i.set, args[i.street]).map(h => h[house.f.keeper])
      }
      let found = if each {
        let out = []
        for id in who {
          out.push(ctx.one(i.one, id))
        }
        out
      } else {
        ctx.many(i.one, who)
      }
      let mut sum = 0L
      for k in found {
        if k is Some(k) {
          sum += k[keeper.f.keys]
        }
      }
      [
        walk_pen.row(i.walks, [
          walk.f.street.to(args[i.street]),
          walk.f.keys.to(sum),
        ]),
      ]
    },
  )
}

///|
let walks_at_once : @m.Interaction[Walks, Unit, @m.System] = walks(
  "WalksAtOnce", false,
)

///|
let walks_each : @m.Interaction[Walks, Unit, @m.System] = walks(
  "WalksEach", true,
)

///|
struct Shuts {
  street : @m.Field[Shuts, @m.Id[Street], @m.Told]
}

///|
let shuts : @m.Interaction[Shuts, Unit, @m.System] = @m.interaction(
  "Shuts",
  who=@m.system,
  outcome=@m.done(),
  i => { street: i.arg_id("street_id", street.name, @m.anyones()), },
)

///|
/// Its moment is there from the beginning, and it waits for a keeper who has no key: there is none.
let house_is_left : @m.Timer[House] = @m.timer(
  "HouseIsLeft",
  of=house,
  at=h => h.since,
  while_=h => {
    h[house.f.keeper.then(keeper.f.keys)].at_most(@m.lit(0L)) &
    h[house.f.state].among([Open])
  },
)

///|
fn[V] on_house_is_left(
  h : @m.Host[House, V],
  _ : @m.Event[House, V],
) -> @m.Cases[House, V] {
  goes(house_pen, h, house.f.state, Ended)
}

///|
let streets : @m.Module = streets_with([])

///|
fn streets_with(
  more : Array[@m.Part],
  wires~ : (@m.Wiring) -> Unit = _ => (),
) -> @m.Module {
  @m.module_(
    "streets",
    [
      ..more,
      office.part(),
      keeper.part(),
      street.part(),
      house.part(),
      chamber.part(),
      notice.part(),
      walk.part(),
      lays.part(),
      walks_at_once.part(),
      walks_each.part(),
      shuts.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      wires(w)
      w.compute(
        house.f.last,
        @m.latest(chamber, by=chamber.f.house, value=x => x[chamber.f.nr], order=x => {
          x[chamber.f.nr]
        }),
      )
      w.compute(
        house.f.words,
        @m.latest(chamber, by=chamber.f.house, value=x => x[chamber.f.nr], order=x => {
          x[chamber.f.nr] + @m.lit(1L)
        }),
      )
      w.when_asked(shuts, (i, _) => {
        [
          @m.at(
            street,
            e => @m.by_id(e[i.street], missing=@m.refuse(not_found)),
            (s, _) => goes(street_pen, s, street.f.state, Ended),
          ),
        ]
      })
      w.on(street.f.state.enters(Ended), [
        @m.each(
          house,
          within=house.f.street,
          of=e => e.id(),
          where_=(h, _) => h[house.f.state].among([Open]),
          door=@m.closed(
            (s, _) => s[street.f.state].among([Ended]),
            or_refuse=over,
          ),
          (h, _) => goes(house_pen, h, house.f.state, Ended),
        ),
      ])
      w.on(house.f.state.enters(Ended), [
        @m.each(
          chamber,
          within=chamber.f.house,
          of=e => e.id(),
          where_=(c, _) => c[chamber.f.state].among([Open]),
          door=@m.closed(
            (h, _) => {
              h[house.f.state].among([Ended]) &
              h[house.f.keeper.then(keeper.f.keys)].at_least(@m.lit(1L))
            },
            or_refuse=over,
          ),
          (c, e) => {
            chamber_pen.in_turn(
              by=[e[house.f.since].first_least()],
              goes(chamber_pen, c, chamber.f.state, Ended),
            )
          },
        ),
        @m.at(house, e => @m.by_id(e.id()), (h, _) => {
          @m.always(
            notice_pen.births(_ => {
              [
                notice.f.house.from(h.id()),
                notice.f.office.from(h[house.f.keeper.then(keeper.f.office)]),
              ]
            }),
          )
        }),
      ])
    },
  )
}

///|
test "nothing is wrong with a street and its houses" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([streets.plan(cap)]).map(f => {
      "\{f.check} \{f.at}: \{f.what}"
    }),
    [],
  )
}

///|
async fn Yard::street(self : Yard, id : String) -> String {
  let sql = "SELECT 'last ' || (SELECT coalesce(sum(\"last\" * 10 + \"words\"), 0) FROM \"House\" WHERE \"street_id\" = s.\"id\") || '; ended ' || (SELECT count(*) FROM \"Chamber\" c JOIN \"House\" h ON h.\"id\" = c.\"house_id\" WHERE h.\"street_id\" = s.\"id\" AND c.\"state\" = 'ended') || '; notices ' || (SELECT count(DISTINCT n.\"office_id\") FROM \"Notice\" n JOIN \"House\" h ON h.\"id\" = n.\"house_id\" WHERE h.\"street_id\" = s.\"id\") FROM \"Street\" s WHERE s.\"id\" = '\{id}'"
  guard self.watched.under.query(sql, []) is [row] &&
    row.get_at(0) is Some(Text(says)) else {
    fail("the street is gone")
  }
  says
}

///|
/// Lays a street of so many houses: which it is, and what was sent.
async fn Yard::lays(self : Yard, many : Int32) -> (String, Array[Sent]) {
  let mut id = ""
  let sent = self.watched.during(() => {
    id = self.does(lays, self.door.system("the yard"), [
        lays.f.many.to(many.to_int64()),
      ]).born[0].id
  })
  (id, sent)
}

///|
/// Many rows are made, each with rows of its own that something of it is taken from: whoever has just been made has
/// none in the database, and nobody looks there.
async test "rows are made together with those that what they show is taken from" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    takes_the_same(
      yard,
      "a street is laid, and each house shows its last chamber",
      async fn(many) {
        let (id, sent) = yard.lays(many)
        (sent, yard.street(id))
      },
      n => ["last \{11 * n}; ended 0; notices 0"],
    )
  })
}

///|
/// Each house goes through a set of its own behind a door of its own, and the notice for it points at an office
/// that is two rows away.
async test "sets in one another, behind doors that another row tells of" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    takes_the_same(
      yard,
      "a street is shut, and each house",
      async fn(many) {
        let (id, _) = yard.lays(many)
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(shuts, yard.door.system("the yard"), [
              shuts.f.street.to(@m.Id::parse(id)),
            ]),
          )
        })
        (sent, yard.street(id))
      },
      n => ["last \{11 * n}; ended \{n}; notices \{n}"],
    )
  })
}

///|
/// Somebody walks through a street of so many houses, and is told of the keepers or finds them. `shared`: in a
/// transaction of the application.
async fn Yard::walks(
  self : Yard,
  by : @m.Interaction[Walks, Unit, @m.System],
  many : Int32,
  told~ : Bool,
  shared~ : Bool,
) -> (Array[Sent], String) {
  let (id, _) = self.lays(many)
  let keepers = if told { self.keepers(id) } else { [] }
  let cause : @run.Cause = Asked(
    interaction=by.name,
    by=self.door.system("the yard").plan(self.cap),
    cells=by.payload(
      [by.f.street.to(@m.Id::parse(id)), by.f.keepers.to(keepers)],
      self.cap,
    ),
    seen=Map([]),
  )
  let sent = self.watched.during(() => {
    if shared {
      @engine.together(self.engine, within=60_000L, async fn(run) {
        ignore(@engine.step(run, cause))
      })
    } else {
      ignore(@engine.dispatch(self.engine, cause))
    }
  })
  (sent, self.keys_counted(id))
}

///|
fn who_was_met(told : Bool, shared : Bool) -> String {
  "\{if told { "told of them" } else { "found by it" }}\{if shared { ", in a transaction of the application" } else { "" }}"
}

///|
let ways_to_walk : Array[(Bool, Bool)] = [
  (true, false),
  (false, false),
  (true, true),
  (false, true),
]

///|
/// A decision asks for many rows, those it is told of and those it comes to know. In one question they take the
/// same statements however many they are.
async test "a decision asks for many rows at once" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    for way in ways_to_walk {
      let (told, shared) = way
      takes_the_same(
        yard,
        "a decision asks for many at once, \{who_was_met(told, shared)}",
        many => yard.walks(walks_at_once, many, told~, shared~),
        n => ["\{n} keys"],
      )
    }
  })
}

///|
/// One that asks for one after the other is asked for them one after the other. Each question takes the same
/// few statements, whatever was asked before it.
async test "a decision asks for one row after the other" {
  on_both(under => Yard::open(under, streets, []), async fn(yard) {
    for way in ways_to_walk {
      let (told, shared) = way
      let took = []
      for many in [1, 20, 150] {
        let (sent, says) = yard.walks(walks_each, many, told~, shared~)
        assert_eq(says, "\{many} keys")
        took.push(sent.length())
      }
      let each = (took[1] - took[0]) / 19
      guard (took[1] - took[0], took[2] - took[1]) == (19 * each, 130 * each) &&
        each <= 3 else {
        fail("\{who_was_met(told, shared)}: \{@debug.to_string(took)}")
      }
    }
  })
}

///|
/// The moment of so many has come, and their condition says no: that is seen for all of them at once.
async test "timers whose moment has come and that wait" {
  on_both(
    under => {
      let wires = (w : @m.Wiring) => {
        w.on(house_is_left.due(), [
          @m.at(house, _ => @m.own_row(), on_house_is_left),
        ])
      }
      Yard::open(under, streets_with([house_is_left.part()], wires~), [])
    },
    async fn(yard) {
      takes_the_same(
        yard,
        "a round in which so many timers wait",
        async fn(many) {
          ignore(yard.lays(many))
          let halt = @run.Halt::new()
          let sent = yard.watched.during(() => {
            assert_eq(yard.worker.due_round(halt).did, 0)
          })
          (sent, "")
        },
        _ => [],
      )
    },
  )
}

///|
async fn Yard::keepers(self : Yard, street : String) -> Array[@m.Id[Keeper]] {
  self.watched.under
  .query(
    "SELECT \"keeper_id\" FROM \"House\" WHERE \"street_id\" = '\{street}'",
    [],
  )
  .map(row => {
    guard row.get_at(0) is Some(Text(id)) else { abort("no id") }
    @m.Id::parse(id)
  })
}

///|
async fn Yard::keys_counted(self : Yard, street : String) -> String {
  guard self.watched.under.query(
      "SELECT \"keys\" || ' keys' FROM \"Walk\" WHERE \"street_id\" = '\{street}'",
      [],
    )
    is [row] &&
    row.get_at(0) is Some(Text(says)) else {
    fail("nobody has walked")
  }
  says
}
