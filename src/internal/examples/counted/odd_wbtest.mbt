// One at a time, whatever else can hang on a row or be done with it: each of these hangs on, or is done to, one row,
// and then on four and on twelve of them.

///|
#derive(Eq, @debug.Debug)
priv enum Odd {
  // A rule goes through all of them, and has another way of choosing them.
  SetLive
  AnyOrder
  AtLeastOne
  FirstFew
  WithNew
  // What it does with each hangs on something.
  WhenTwo
  WhenLive
  WhenJudged
  IfGiven
  // Each comes to a state, and something has to hold then.
  GateOwn
  GateTwo
  GateLive
  // Each is changed, and something has to hold of it as it is kept.
  CheckOne
  CheckTwo
  // Many causes, and each is about an urn that may be there.
  MaybeOne
  // The decision goes by all of those whose warden counts.
  DecidesByLive
  // The decision writes many anew.
  Anew
  // Many are made that are held by their keys, or that somebody stands behind.
  KeyWhile
  KeyBack
  KeyPair
  Apart
  OneOf
  DoorLive
  BodyAfar
  // Many are taken away at which something might point that must not lose them.
  Refused
  // Each is the earliest of its warden.
  Earliest
}

///|
let all_odd : Array[Odd] = each_there_is(SetLive, x => {
  match x {
    SetLive => Some(AnyOrder)
    AnyOrder => Some(AtLeastOne)
    AtLeastOne => Some(FirstFew)
    FirstFew => Some(WithNew)
    WithNew => Some(WhenTwo)
    WhenTwo => Some(WhenLive)
    WhenLive => Some(WhenJudged)
    WhenJudged => Some(IfGiven)
    IfGiven => Some(GateOwn)
    GateOwn => Some(GateTwo)
    GateTwo => Some(GateLive)
    GateLive => Some(CheckOne)
    CheckOne => Some(CheckTwo)
    CheckTwo => Some(MaybeOne)
    MaybeOne => Some(DecidesByLive)
    DecidesByLive => Some(Anew)
    Anew => Some(KeyWhile)
    KeyWhile => Some(KeyBack)
    KeyBack => Some(KeyPair)
    KeyPair => Some(Apart)
    Apart => Some(OneOf)
    OneOf => Some(DoorLive)
    DoorLive => Some(BodyAfar)
    BodyAfar => Some(Refused)
    Refused => Some(Earliest)
    Earliest => None
  }
})

///|
struct Elder {
  owner : @m.Field[Elder, @m.Id[Patron], @m.Link]
  firm : @m.Field[Elder, Int64, @m.Fixed]
  level : @m.Field[Elder, Int64, @m.Mutable]
}

///|
let elder_pen : @m.Pen[Elder] = @m.pen(@m.name("Elder"), c => {
  owner: c.refers("owner_id", patron.name),
  firm: c.col("firm", @m.int),
  level: c.mutable("level", @m.int),
})

///|
let elder : @m.Entity[Elder] = elder_pen.entity()

///|
struct Warden {
  elder : @m.Field[Warden, @m.Id[Elder], @m.Link]
  firm : @m.Field[Warden, Int64, @m.Fixed]
  least : @m.Field[Warden, Int64?, @m.Derived]
  state : @m.Field[Warden, Phase, @m.Staged]
}

///|
let warden_pen : @m.Pen[Warden] = @m.pen(@m.name("Warden"), c => {
  elder: c.refers("elder_id", elder.name),
  firm: c.col("firm", @m.int),
  least: c.derived("least", @m.opt(@m.int)),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let warden : @m.Entity[Warden] = warden_pen.entity()

///|
let wardens : @m.Who[Warden] = @m.callers("warden", of=warden, live=me => {
  [(me[warden.f.state].among([Open]), over)]
})

///|
let elders : @m.Who[Elder] = @m.callers("elder", of=elder, live=me => {
  [(me[elder.f.level].at_least(@m.lit(0L)), over)]
})

///|
struct Rack {
  n : @m.Field[Rack, Int64, @m.Mutable]
}

///|
let rack_pen : @m.Pen[Rack] = @m.pen(@m.name("Rack"), c => {
  n: c.mutable("n", @m.int),
})

///|
let rack : @m.Entity[Rack] = rack_pen.entity()

///|
struct Urn {
  rack : @m.Field[Urn, @m.Id[Rack], @m.Link]
  warden : @m.Field[Urn, @m.Id[Warden], @m.Link]
  second : @m.Field[Urn, @m.Id[Warden], @m.Link]
  maybe : @m.Field[Urn, @m.Id[Warden]?, @m.Link]
  k : @m.Field[Urn, Int64, @m.Fixed]
  n : @m.Field[Urn, Int64, @m.Mutable]
  from : @m.Field[Urn, @m.Time, @m.Fixed]
  until : @m.Field[Urn, @m.Time, @m.Fixed]
  body : @m.Field[Urn, @m.Personal[String], @m.Fixed]?
  state : @m.Field[Urn, Phase, @m.Staged]
}

///|
fn Odd::urns(self : Odd) -> @m.Pen[Urn] {
  @m.pen(
    @m.name("Urn"),
    c => {
      let warden_ = c.refers("warden_id", warden.name)
      {
        rack: c.refers("rack_id", rack.name),
        warden: warden_,
        second: c.refers("second_id", warden.name),
        maybe: c.refers_opt("maybe_id", warden.name),
        k: c.col("k", @m.int),
        n: c.mutable("n", @m.int),
        from: c.col("from", @m.time),
        until: c.col("until", @m.time),
        body: if self is BodyAfar {
          Some(
            c.held_by(
              c.col("body", @m.personal(@m.text(least=1, most=200))),
              warden_.then(warden.f.elder).then(elder.f.owner),
            ),
          )
        } else {
          None
        },
        state: c.state("state", all=[Open, Done, Ended], born=[Open]),
      }
    },
    keys=c => {
      match self {
        KeyWhile =>
          [
            @m.key(
              [c.warden.col(), c.k.col()],
              while_=c.state.in_([Open]),
              or_refuse=over,
            ),
          ]
        KeyBack =>
          [
            @m.key(
              [c.warden.col(), c.k.col()],
              replays=true,
              gives_back=[c.n.col()],
              or_refuse=over,
            ),
          ]
        KeyPair =>
          [
            @m.pair_key(
              c.warden,
              c.second,
              itself=RefusedAs(full),
              or_refuse=over,
            ),
          ]
        _ => []
      }
    },
    gates=c => {
      let gate = (
        holds : (@m.Host[Urn, @m.Plain]) -> @m.Expr[Urn, @m.Plain, Bool],
      ) => [@m.gate(c.state, Done, holds, or_refuse=full)]
      match self {
        GateOwn => gate(h => h[c.n].at_least(@m.lit(0L)))
        GateTwo =>
          gate(h => {
            h[c.warden.then(warden.f.elder).then(elder.f.level)].at_least(
              @m.lit(0L),
            )
          })
        GateLive => gate(h => wardens.is_live(h[c.warden]))
        _ => []
      }
    },
    checks=c => {
      match self {
        CheckOne =>
          [
            @m.check(
              h => h[c.warden.then(warden.f.firm)].at_least(@m.lit(0L)),
              or_refuse=full,
            ),
          ]
        CheckTwo =>
          [
            @m.check(
              h => {
                h[c.warden.then(warden.f.elder).then(elder.f.firm)].at_least(
                  @m.lit(0L),
                )
              },
              or_refuse=full,
            ),
          ]
        _ => []
      }
    },
    apart=c => {
      if self is Apart {
        [
          @m.no_overlap(
            [c.warden.col()],
            from=c.from,
            until=c.until,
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
/// A lid must not lose its urn.
struct Lid {
  urn : @m.Field[Lid, @m.Id[Urn], @m.Link]
}

///|
/// A tag is on a warden or on an elder.
struct Plaque {
  k : @m.Field[Plaque, Int64, @m.Fixed]
  on : @m.OneOf[Plaque]
  warden : @m.Field[Plaque, @m.Id[Warden]?, @m.Picked]
  elder : @m.Field[Plaque, @m.Id[Elder]?, @m.Picked]
}

///|
let plaque_pen : @m.Pen[Plaque] = @m.pen(
  @m.name("Plaque"),
  c => {
    let on = c.points_to_one()
    {
      k: c.col("k", @m.int),
      on,
      warden: on.refers("warden_id", warden.name),
      elder: on.refers("elder_id", elder.name),
    }
  },
  keys=c => c.on.keys(per=[c.k.col()], or_refuse=over),
)

///|
struct Sets_up {
  many : @m.Field[Sets_up, Int64, @m.Told]
  racks : @m.Appends[Sets_up, Rack]
  patrons : @m.Appends[Sets_up, Patron]
  elders : @m.Appends[Sets_up, Elder]
  wardens : @m.Appends[Sets_up, Warden]
}

///|
/// A rack, and so many wardens and one more, each with an elder of its own, and each of these with somebody behind it.
let sets_up : @m.Interaction[Sets_up, Unit, @m.System] = @m.interaction(
  "SetsUp",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    racks: i.appends(rack),
    patrons: i.appends(patron),
    elders: i.appends(elder),
    wardens: i.appends(warden),
  },
  decide=(ctx, args, i) => {
    let out = [rack_pen.row(i.racks, [rack.f.n.to(1L)])]
    for _ in 0L..<=args[i.many] {
      let p = patron_pen.numbered(ctx, i.patrons, [
        patron.f.name.to(@m.Personal::of("Bea")),
        patron.f.state.born(Open),
      ])
      let e = elder_pen.numbered(ctx, i.elders, [
        elder.f.owner.to(p.id()),
        elder.f.firm.to(1L),
        elder.f.level.to(1L),
      ])
      out.append([
        p.row(),
        e.row(),
        warden_pen.row(i.wardens, [
          warden.f.elder.to(e.id()),
          warden.f.firm.to(1L),
          warden.f.state.born(Open),
        ]),
      ])
    }
    out
  },
)

///|
/// What an urn is to become: the decision has seen it, and hands over what it makes of it.
struct Redone {
  urn : @m.Field[Redone, @m.Id[Urn], @m.Link]
  n : @m.Field[Redone, Int64, @m.Fixed]
}

///|
let redone_pen : @m.Pen[Redone] = @m.pen(@m.name("Redone"), c => {
  urn: c.refers("urn_id", @m.name("Urn")),
  n: c.col("n", @m.int),
})

///|
let redone : @m.Entity[Redone] = redone_pen.entity()

///|
struct Stirs {
  rack : @m.Field[Stirs, @m.Id[Rack], @m.Told]
  wardens : @m.Field[Stirs, Array[@m.Id[Warden]], @m.Told]
  second : @m.Field[Stirs, @m.Id[Warden], @m.Told]
  urns : @m.Field[Stirs, Array[@m.Id[Urn]], @m.Told]
  k : @m.Field[Stirs, Int64, @m.Told]
  edit : @m.Field[Stirs, @m.Edit[Int64], @m.Told]
  set : @m.ProtectsSet[Stirs, Urn, Rack]?
  /// Only where it does put some there: a rule that goes through them would have to come before or after these.
  rows : @m.Appends[Stirs, Urn]?
  plaques : @m.Appends[Stirs, Plaque]
  redone : @m.Appends[Stirs, Redone]
}

///|
/// Puts an urn on the rack for each of these wardens, unless they are only to be gone by, or to be written anew.
fn Odd::stirs(
  self : Odd,
  name : String,
  pen : @m.Pen[Urn],
  makes~ : Bool,
) -> @m.Interaction[Stirs, Unit, @m.System] {
  let urn = pen.entity()
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      rack: i.arg_id("rack_id", rack.name, @m.anyones()),
      wardens: i.arg_ids(
        "warden_ids",
        warden.name,
        @m.anyones().on_its_own(why="nobody asks for the elder here"),
      ),
      second: i.arg_id(
        "second_id",
        warden.name,
        @m.anyones().on_its_own(why="nobody asks for the elder here"),
      ),
      urns: i.arg_ids(
        "urn_ids",
        urn.name,
        @m.anyones().on_its_own(why="nobody asks for the rack here"),
      ),
      k: i.arg("k", @m.int),
      edit: i.arg("edit", @m.edit(@m.int)),
      set: if self is DecidesByLive && !makes {
        Some(
          i.protects_set(
            urn,
            within=x => x.rack,
            where_=(x, _) => wardens.is_live(x[urn.f.warden]),
            x => [x.k.col()],
          ),
        )
      } else if self is Anew && !makes {
        Some(
          i.protects_set(
            urn,
            within=x => x.rack,
            where_=(_, _) => @m.lit(true),
            x => [x.n.col()],
          ),
        )
      } else {
        None
      },
      rows: if makes {
        Some(i.appends(urn))
      } else {
        None
      },
      plaques: i.appends(plaque_pen.entity()),
      redone: i.appends(redone),
    },
    decide=(ctx, args, i) => {
      let f = urn.f
      let out = []
      if i.set is Some(set) {
        let there = ctx.all(set, args[i.rack])
        if self is Anew {
          for old in there {
            guard args[i.urns].contains(old.id()) else { continue }
            out.push(
              redone_pen.row(i.redone, [
                redone.f.urn.to(old.id()),
                redone.f.n.to(old[f.n] + 1L),
              ]),
            )
          }
        }
      }
      if self is OneOf && !makes {
        for id in args[i.wardens] {
          let f = plaque_pen.entity().f
          out.push(
            plaque_pen.row(
              i.plaques,
              [f.k.to(args[i.k]), ..f.on.to(f.warden, id)],
            ),
          )
        }
      }
      if i.rows is Some(rows) {
        for id in args[i.wardens] {
          let cells = [
            f.rack.to(args[i.rack]),
            f.warden.to(id),
            f.second.to(args[i.second]),
            f.maybe.to(if self is MaybeOne { Some(id) } else { None }),
            f.k.to(args[i.k]),
            f.n.to(1L),
            f.from.to(@m.at_ms(1000L * args[i.k])),
            f.until.to(@m.at_ms(1000L * args[i.k] + 500L)),
            f.state.born(Open),
          ]
          if f.body is Some(body) {
            cells.push(body.to(@m.Personal::of("a word")))
          }
          out.push(pen.row(rows, cells))
        }
      }
      out
    },
  )
}

///|
/// What the second dispatch does: it makes as many again, or goes through those that are there.
fn Odd::makes(self : Odd) -> Bool {
  self is (KeyWhile | KeyBack | KeyPair | Apart | DoorLive | BodyAfar)
}

///|
fn Odd::module_(
  self : Odd,
) -> (
  @m.Module,
  @m.Interaction[Stirs, Unit, @m.System],
  @m.Interaction[Stirs, Unit, @m.System],
) {
  let pen = self.urns()
  let urn = pen.entity()
  let f = urn.f
  let lid = @m.pen(@m.name("Lid"), c => {
    urn: c.refers("urn_id", urn.name, on_remove=@m.Refuse),
  }).entity()
  let fills = self.stirs("Fills", pen, makes=true)
  let stirs = self.stirs("Stirs", pen, makes=self.makes())
  let more = (x : @m.Host[Urn, Stirs]) => x.set(f.n, x[f.n] + @m.lit(1L))
  let through = (i : Stirs) => {
    let plain = (x : @m.Host[Urn, Stirs], _ : @m.Event[Urn, Stirs]) => {
      @m.always(pen.apply(more(x)))
    }
    let all = (_ : @m.Raw[Urn, Stirs], _ : @m.Event[Urn, Stirs]) => @m.lit(true)
    let of = (e : @m.Event[Urn, Stirs]) => e[i.rack]
    let within = f.rack
    let with_ = (
      does : (@m.Host[Urn, Stirs], @m.Event[Urn, Stirs]) -> @m.Cases[Urn, Stirs],
    ) => @m.each(urn, within~, of~, missing=not_found, where_=all, does)
    let when = (cond : (@m.Host[Urn, Stirs]) -> @m.Expr[Urn, Stirs, Bool]) => {
      with_((x, _) => {
        @m.when(cond(x), pen.apply(more(x))).otherwise(@m.skip(why="it is not"))
      })
    }
    match self {
      SetLive =>
        @m.each(
          urn,
          within~,
          of~,
          missing=not_found,
          where_=(x, _) => wardens.is_live(x[f.warden]),
          plain,
        )
      AnyOrder =>
        @m.each(
          urn,
          within~,
          of~,
          missing=not_found,
          where_=all,
          through=@m.any_order(why="each does the same"),
          plain,
        )
      AtLeastOne =>
        @m.each(
          urn,
          within~,
          of~,
          missing=not_found,
          if_none=Some(not_found),
          where_=all,
          plain,
        )
      FirstFew =>
        @m.each(
          urn,
          within~,
          of~,
          missing=not_found,
          where_=all,
          through=@m.only_first(100, by=f.n.falling(), more=[f.k.rising()]),
          plain,
        )
      WithNew =>
        @m.each(
          urn,
          within~,
          of~,
          missing=not_found,
          where_=all,
          rows=@m.WithNew,
          plain,
        )
      WhenTwo =>
        when(x => {
          x[f.warden.then(warden.f.elder).then(elder.f.level)].at_least(
            @m.lit(0L),
          )
        })
      WhenLive => when(x => wardens.is_live(x[f.warden]))
      WhenJudged =>
        with_((x, _) => {
          @m.when_judged(
            "not_less",
            f.n,
            i.k,
            (n, k) => n <= k,
            pen.apply(more(x)),
          ).otherwise(@m.skip(why="it is less"))
        })
      IfGiven =>
        with_((x, e) => @m.always(pen.apply(x.set_if_given(f.n, e[i.edit]))))
      GateOwn | GateTwo | GateLive =>
        with_((x, _) => goes(pen, x, f.state, Done))
      Refused => with_((x, _) => @m.always(pen.apply(x.remove())))
      _ => with_(plain)
    }
  }
  let module_ = @m.module_(
    "odd",
    [
      patron.part(),
      elder.part(),
      warden.part(),
      rack.part(),
      urn.part(),
      lid.part(),
      plaque_pen.entity().part(),
      redone.part(),
      sets_up.part(),
      fills.part(),
      stirs.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.compute(
        warden.f.least,
        @m.earliest(urn, by=f.warden, value=x => x[f.n], order=x => {
          if self is Earliest {
            x[f.n]
          } else {
            x[f.k]
          }
        }),
      )
      match self {
        DecidesByLive | OneOf => ()
        Anew => {
          let over = @m.over_what_came_between(why="the decision has seen it")
          w.on(redone.born(), [
            @m.at(urn, e => @m.by_id(e[redone.f.urn]), (x, e) => {
              pen.in_turn(
                @m.always(pen.apply(x.set(f.n, e[redone.f.n], over~))),
              )
            }),
          ])
        }
        MaybeOne =>
          w.when_asked(stirs, (i, _) => {
            [
              @m.each(
                urn,
                within=f.rack,
                of=e => e[i.rack],
                missing=not_found,
                where_=(_, _) => @m.lit(true),
                (x, _) => goes(pen, x, f.state, Done),
              ),
            ]
          })
        _ if self.makes() => ()
        _ => w.when_asked(stirs, (i, _) => [through(i)])
      }
      if self is MaybeOne {
        w.on(f.state.enters(Done), [
          @m.at(
            warden,
            e => @m.by_maybe(e[f.maybe], none=@m.skip(why="there is none")),
            (x, _) => {
              warden_pen.in_turn(goes(warden_pen, x, warden.f.state, Done))
            },
          ),
        ])
      }
      if self is DoorLive {
        w.on(warden.f.state.enters(Ended), [
          @m.each(
            urn,
            within=f.warden,
            of=e => e.id(),
            where_=(x, _) => x[f.state].among([Open]),
            door=@m.closed(
              (p, _) => elders.is_live(p[warden.f.elder]).negate(),
              or_refuse=over,
            ),
            (x, _) => goes(pen, x, f.state, Ended),
          ),
        ])
      }
    },
  )
  (module_, fills, stirs)
}

///|
/// What it sends when it is about so many, and how many of them have come to what was to be done to them.
async fn Odd::sends(
  self : Odd,
  under : &@driver.DatabaseDriver,
  many : Int32,
) -> (Array[Sent], Int64) {
  let (module_, fills, stirs) = self.module_()
  let yard = Yard::open(under, module_, [])
  let system = yard.door.system("the yard")
  let born = yard.does(sets_up, system, [sets_up.f.many.to(many.to_int64())]).born
  let of = (entity : String) => {
    born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
  }
  let at = of("Rack")[0]
  let all = of("Warden")
  let second = all[many]
  all.truncate(many)
  let does = async fn(
    which : @m.Interaction[Stirs, Unit, @m.System],
    k : Int64,
    urns : Array[String],
    all : Array[String],
  ) {
    yard.does(which, system, [
      which.f.rack.to(@m.Id::parse(at)),
      which.f.wardens.to(all.map(id => @m.Id::parse(id))),
      which.f.second.to(@m.Id::parse(second)),
      which.f.urns.to(urns.map(id => @m.Id::parse(id))),
      which.f.k.to(k),
      which.f.edit.to(@m.To(2L)),
    ])
  }
  // There are no two of the same pair.
  let urns = does(fills, 1L, [], if self is KeyPair { [] } else { all }).born.map(r => {
      r.id
    },
  )
  let sent = yard.watched.during(() => {
    ignore(does(stirs, if self is KeyBack { 1L } else { 2L }, urns, all))
  })
  let sql = match self {
    KeyBack => "SELECT count(*) FROM \"Urn\" WHERE \"k\" = 1"
    _ if self.makes() => "SELECT count(*) FROM \"Urn\" WHERE \"k\" = 2"
    OneOf => "SELECT count(*) FROM \"Plaque\" WHERE \"warden_id\" IS NOT NULL"
    GateOwn | GateTwo | GateLive =>
      "SELECT count(*) FROM \"Urn\" WHERE \"state\" = 'done'"
    MaybeOne => "SELECT count(*) FROM \"Warden\" WHERE \"state\" = 'done'"
    Refused => "SELECT \{many} - count(*) FROM \"Urn\""
    DecidesByLive => "SELECT count(*) FROM \"Urn\" WHERE \"n\" = 1"
    _ => "SELECT count(*) FROM \"Urn\" WHERE \"n\" = 2"
  }
  guard yard.watched.under.query(sql, []) is [row] &&
    row.get_at(0) is Some(Int(done)) else {
    fail("nothing is said")
  }
  yard.watched.under.close()
  (sent, done)
}

///|
async test "each of the odd ones takes as many statements for one row as for twelve" {
  let wrong = []
  let on = async fn(
    name : String,
    open : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
  ) {
    for one in all_odd {
      let sent = []
      // Where there is one only, it is handed back, and read for that.
      for many in (if one is KeyBack { [2, 4, 12] } else { [1, 4, 12] }) {
        open(async fn(under) {
          let (its, done) = one.sends(under, many)
          if done == many.to_int64() {
            sent.push((many, its))
          } else {
            wrong.push(
              "\{@debug.to_string(one)} on \{name}: \{done} of \{many}",
            )
          }
        }) catch {
          @run.Stop::Refused(why, at~, ..) =>
            wrong.push(
              "\{@debug.to_string(one)} on \{name}: \{why.code} at \{at}",
            )
          error => wrong.push("\{@debug.to_string(one)} on \{name}: \{error}")
        }
      }
      if sent.length() == 3 && told_apart(sent) is Some(why) {
        wrong.push("\{@debug.to_string(one)} on \{name} \{why}")
      }
    }
  }
  on("SQLite", run => run(@driver.SqliteDriver::open_memory()))
  on("PostgreSQL", run => {
    @bench.on_postgres("odd", async fn(url) {
      run(@driver.PostgresDriver::open(url, max_connections=2))
    })
  })
  assert_true(
    wrong.is_empty(),
    msg="\{wrong.length()}:\n\{wrong.map(w => w[:w.length().min(500)].to_owned()).join("\n")}",
  )
}
