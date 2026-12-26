// Random rules over the chairs of a room, written in two ways: what has to hold is asked by the arm, or
// by the set. Both have to come to the same, and so has the list turned round, a request for an order
// included. Where every rule says where it stands, what comes of it is worked out by hand.

///|
struct Room {
  most : @m.Field[Room, Int64, @m.Mutable]
  sum : @m.Field[Room, Int64, @m.Derived]
}

///|
let room : @m.Entity[Room] = @m.entity(@m.name("Room"), c => {
  most: c.mutable("most", @m.int),
  sum: c.derived("sum", @m.int),
})

///|
struct Chair {
  room : @m.Field[Chair, @m.Id[Room], @m.Link]
  k : @m.Field[Chair, Int64, @m.Fixed]
  n : @m.Field[Chair, Int64, @m.Mutable]
  st : @m.Field[Chair, St, @m.Staged]
}

///|
let chair : @m.Entity[Chair] = @m.entity(
  @m.name("Chair"),
  c => {
    room: c.refers("room_id", room.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    st: c.state("st", all=all_st, born=[P]),
  },
  keys=c => [@m.key([c.room.col(), c.k.col()], or_refuse=no)],
)

///|
struct Nudge {
  room : @m.Field[Nudge, @m.Id[Room], @m.Link]
  nth : @m.Field[Nudge, Int64, @m.Fixed]
  by : @m.Field[Nudge, Int64, @m.Fixed]
}

///|
let nudge : @m.Entity[Nudge] = @m.entity(@m.name("Nudge"), c => {
  room: c.refers("room_id", room.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
struct NudgeAll {
  room : @m.Field[NudgeAll, @m.Id[Room], @m.Told]
  by : @m.Field[NudgeAll, Array[Int64], @m.Told]
  rows : @m.Appends[NudgeAll, Nudge]
}

///|
let nudge_all : @m.Interaction[NudgeAll, Unit, @m.System] = @m.interaction(
  "NudgeAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    room: i.arg_id("room_id", room.name, @m.anyones()),
    by: i.arg("by", @m.list(@m.int)),
    rows: i.appends(nudge),
  },
  decide=(_, args, i) => {
    let all = args[i.by]
    Array::makei(all.length(), n => {
      i.rows.row([
        nudge.f.room.to(args[i.room]),
        nudge.f.nth.to(n.to_int64()),
        nudge.f.by.to(all[n]),
      ])
    })
  },
  does=(_, _) => [],
)

///|
/// What has to hold of a chair.
enum If_ {
  Below(Int64)
  Free
  BelowBy
  BelowLimit
  SumBelow(Int64)
}

///|
enum Do_ {
  Add(Int64)
  AddBy
  Put(Int64)
  PutK
  Take
  Go
}

///|
enum Rule_ {
  Through(If_, Do_, Which)
  Limit(Int64)
  LimitBy
  NewChair(Int64)
  /// Looked for by its key; where there is none it is refused, or nothing is done.
  AtKey(Int64, Do_, Bool)
  /// Taken where there is one, made where there is none.
  Make(Int64, Do_)
}

///|
struct Which {
  take : Int32?
  must : Bool
  old : Bool
  falling : Bool
}

///|
struct One {
  rule : Rule_
  place : Int32?
}

///|
fn k_text(k : Int64) -> String {
  if k == 0L {
    "nth+6"
  } else {
    "\{k}"
  }
}

///|
fn Do_::text(self : Do_) -> String {
  match self {
    Add(n) => "n+=\{n}"
    AddBy => "n+=by"
    Put(n) => "n=\{n}"
    PutK => "n=k"
    Take => "take"
    Go => "gone"
  }
}

///|
fn Do_::effect(
  self : Do_,
  x : @m.Host[Chair, Nudge],
  e : @m.Event[Chair, Nudge],
) -> @m.Effect[Chair, Nudge] {
  let f = chair.f
  match self {
    Add(n) => x.set(f.n, x[f.n] + @m.lit(n))
    AddBy => x.set(f.n, x[f.n] + e[nudge.f.by])
    Put(n) => x.set(f.n, @m.lit(n))
    PutK => x.set(f.n, x[f.k])
    Take => x.moves(f.st, from=[P], to=H, or_refuse=no)
    Go => x.remove()
  }
}

///|
fn k_of(k : Int64, e : @m.Event[Chair, Nudge]) -> @m.Expr[Chair, Nudge, Int64] {
  if k == 0L {
    e[nudge.f.nth] + @m.lit(6L)
  } else {
    @m.lit(k)
  }
}

///|
fn One::text(self : One) -> String {
  let how = match self.rule {
    Through(i, d, w) => {
      let i = match i {
        Below(n) => "n<\{n}"
        Free => "free"
        BelowBy => "n<by"
        BelowLimit => "k<limit"
        SumBelow(n) => "sum<\{n}"
      }
      let d = match d {
        Add(n) => "n+=\{n}"
        AddBy => "n+=by"
        Put(n) => "n=\{n}"
        PutK => "n=k"
        Take => "take"
        Go => "gone"
      }
      "each \{i}: \{d}" +
      (if w.take is Some(n) { " take \{n}" } else { "" }) +
      (if w.must { " at least one" } else { "" }) +
      (if w.old { " old" } else { "" }) +
      (if w.falling { " falling" } else { "" })
    }
    Limit(n) => "limit=\{n}"
    LimitBy => "limit=by"
    NewChair(_) => "new chair"
    AtKey(k, d, must) =>
      "at k=\{k_text(k)}: \{d.text()}" + (if must { " or refuse" } else { "" })
    Make(k, d) => "make k=\{k_text(k)}: \{d.text()}"
  }
  match self.place {
    Some(p) => "\{how} @\{p}"
    None => how
  }
}

///|
fn on_room(
  cases : (@m.Host[Room, Nudge], @m.Event[Room, Nudge]) -> @m.Cases[Room, Nudge],
) -> @m.Step[Nudge] {
  @m.at(room, e => @m.by_id(e[nudge.f.room]), cases)
}

///|
fn One::step(self : One, on_set : Bool) -> @m.Step[Nudge] {
  let f = chair.f
  let step = match self.rule {
    Through(if_, do_, which) => {
      let holds_raw = (d : @m.Raw[Chair, Nudge], e : @m.Event[Chair, Nudge]) => {
        match if_ {
          Below(n) => d[f.n].less(@m.lit(n))
          Free => d[f.st].among([P])
          BelowBy => d[f.n].less(e[nudge.f.by])
          BelowLimit => d[f.k].less(e[nudge.f.room.then(room.f.most)])
          SumBelow(_) => @m.lit(true)
        }
      }
      let holds = (x : @m.Host[Chair, Nudge], e : @m.Event[Chair, Nudge]) => {
        match if_ {
          Below(n) => x[f.n].less(@m.lit(n))
          Free => x[f.st].among([P])
          BelowBy => x[f.n].less(e[nudge.f.by])
          BelowLimit => x[f.k].less(e[nudge.f.room.then(room.f.most)])
          SumBelow(n) => x[f.room.then(room.f.sum)].less(@m.lit(n))
        }
      }
      // Only the row itself can be asked by the set, and how many to take goes by what the set asks.
      let on_set = if if_ is SumBelow(_) {
        false
      } else {
        on_set || which.take is Some(_) || which.must
      }
      let order_by = if which.falling {
        [f.k.falling()]
      } else {
        [f.k.rising()]
      }
      let rows = if which.old { @m.OnlyOld } else { @m.WithNew }
      @m.each(
        chair,
        within=f.room,
        of=e => e[nudge.f.room],
        if_none=if which.must { Some(no) } else { None },
        where_=(d, e) => if on_set { holds_raw(d, e) } else { @m.lit(true) },
        order_by~,
        rows~,
        take?=which.take,
        (x, e) => {
          let then = @m.apply(do_.effect(x, e))
          if on_set {
            @m.always(then)
          } else {
            @m.when(holds(x, e), then).otherwise(@m.skip(why="not one of them"))
          }
        },
      )
    }
    Limit(n) =>
      on_room((x, _) => @m.always(@m.apply(x.set(room.f.most, @m.lit(n)))))
    LimitBy =>
      on_room((x, e) => @m.always(@m.apply(x.set(room.f.most, e[nudge.f.by]))))
    AtKey(k, do_, must) =>
      @m.at(
        chair,
        e => {
          @m.by_key(
            [f.room.matches(e[nudge.f.room]), f.k.matches(k_of(k, e))],
            missing=if must {
              @m.refuse(no)
            } else {
              @m.skip(why="there is none")
            },
          )
        },
        (x, e) => @m.always(@m.apply(do_.effect(x, e))),
      )
    Make(k, do_) =>
      @m.at(
        chair,
        e => {
          @m.or_born(
            [f.room.matches(e[nudge.f.room]), f.k.matches(k_of(k, e))],
            [f.n.from(@m.lit(0L)), f.st.born(P)],
          )
        },
        (x, e) => @m.always(@m.apply(do_.effect(x, e))),
      )
    NewChair(i) =>
      on_room((x, e) => {
        @m.always(
          @m.apply(
            @m.born(chair, _ => {
              [
                f.room.from(x.id()),
                f.k.from(e[nudge.f.nth] + @m.lit(6L + i * 10L)),
                f.n.from(@m.lit(0L)),
                f.st.born(P),
              ]
            }),
          ),
        )
      })
  }
  match self.place {
    Some(place) =>
      step.in_turn(place~, by=(e : @m.Event[Chair, Nudge]) => {
        [e[nudge.f.nth].first_least()]
      })
    None => step
  }
}

///|
fn Do_::by_hand(
  self : Do_,
  row : (Int64, Int64, String),
  by : Int64,
) -> (Int64, Int64, String) {
  let (k, m, st) = row
  match self {
    Add(x) => (k, m + x, st)
    AddBy => (k, m + by, st)
    Put(x) => (k, x, st)
    PutK => (k, k, st)
    // Taken already, by another one of these: that is what was asked for.
    Take => (k, m, "h")
    Go => (k, m, "gone")
  }
}

///|
/// One after the other, as it is said: by place, then by the place in the payload.
fn by_hand(
  ones : Array[One],
  by : Array[Int64],
  chairs : Array[(Int64, Int64)],
  limit : Int64,
) -> String {
  let mut limit = limit
  let rows : Array[(Int64, Int64, String)] = chairs.map(s => (s.0, s.1, "p"))
  // To make a row and to take it away again in one dispatch is not let through.
  let made : Array[Int64] = []
  let sweep = () => {
    let bad = rows.any(row => row.2 == "gone" && made.contains(row.0))
    rows.retain(row => row.2 != "gone")
    bad
  }
  let turns = []
  for i, one in ones {
    for nth, n in by {
      turns.push((one.place.unwrap_or(0), nth, i, n))
    }
  }
  turns.sort_by((a, b) => if a.0 != b.0 { a.0 - b.0 } else { a.1 - b.1 })
  for turn in turns {
    let (_, nth, i, n) = turn
    match ones[i].rule {
      Limit(x) => limit = x
      LimitBy => limit = n
      NewChair(i) => {
        made.push(nth.to_int64() + 6L + i * 10L)
        rows.push((nth.to_int64() + 6L + i * 10L, 0L, "p"))
      }
      Through(if_, do_, which) => {
        rows.sort_by((a, b) => {
          if which.falling {
            b.0.compare(a.0)
          } else {
            a.0.compare(b.0)
          }
        })
        let mut left = which.take.unwrap_or(1000)
        let before = left
        for at, row in rows {
          let (k, m, st) = row
          let yes = match if_ {
            Below(x) => m < x
            Free => st == "p"
            BelowBy => m < n
            BelowLimit => k < limit
            SumBelow(x) => rows.fold(init=0L, (s, r) => s + r.1) < x
          }
          if which.old && made.contains(k) {
            continue
          }
          if !yes || left == 0 {
            continue
          }
          left -= 1
          rows[at] = do_.by_hand((k, m, st), n)
        }
        if which.must && left == before {
          return "refused"
        }
        if sweep() {
          return "refused"
        }
      }
      AtKey(k, do_, must) => {
        let k = if k == 0L { nth.to_int64() + 6L } else { k }
        match rows.search_by(row => row.0 == k) {
          Some(at) => rows[at] = do_.by_hand(rows[at], n)
          None => if must { return "refused" }
        }
        if sweep() {
          return "refused"
        }
      }
      Make(k, do_) => {
        let k = if k == 0L { nth.to_int64() + 6L } else { k }
        if rows.search_by(row => row.0 == k) is None {
          made.push(k)
          rows.push((k, 0L, "p"))
        }
        let at = rows.search_by(row => row.0 == k).unwrap()
        rows[at] = do_.by_hand(rows[at], n)
        if sweep() {
          return "refused"
        }
      }
    }
  }
  rows.sort_by((a, b) => {
    if a.0 != b.0 {
      a.0.compare(b.0)
    } else if a.1 != b.1 {
      a.1.compare(b.1)
    } else {
      a.2.compare(b.2)
    }
  })
  for i in 1..<rows.length() {
    if rows[i].0 == rows[i - 1].0 {
      return "refused"
    }
  }
  "\{rows.map(r => "\{r.0} \{r.1} \{r.2}").join(", ")} | \{limit}"
}

///|
async fn done_by(
  store : @app.Store,
  ones : Array[One],
  on_set : Bool,
  by : Array[Int64],
  chairs : Array[(Int64, Int64)],
  limit : Int64,
) -> String {
  let m = @m.module_(
    "chairs",
    [room.part(), nudge.part(), chair.part(), nudge_all.part()],
    wires=w => {
      w.compute(
        room.f.sum,
        @m.sum(chair, by=chair.f.room, value=chair.f.n, where_=_ => @m.lit(true)),
      )
      w.on(nudge.born(), ones.map(one => one.step(on_set)))
    },
  )
  let trial = @trial.Trial::open([m], store~, starts_at=start)
  let id = trial.seed(room, [@trial.holds(room.f.most, limit)])
  for one in chairs {
    ignore(
      trial.seed(chair, [
        @trial.holds(chair.f.room, id),
        @trial.holds(chair.f.k, one.0),
        @trial.holds(chair.f.n, one.1),
        @trial.holds(chair.f.st, P),
      ]),
    )
  }
  let got = outcome(
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(nudge_all, by=trial.door().system("c"), [
          nudge_all.f.room.to(id),
          nudge_all.f.by.to(by),
        ]),
      )
    },
    async fn() {
      let chairs = found(
        trial,
        "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Chair")} ORDER BY \"k\", \"n\", \"st\"",
      )
      "\{chairs} | \{found(trial, "SELECT \"most\" FROM \{@names.table("Room")}")}"
    },
  )
  let late = held_late(trial)
  trial.close()
  let got = if got == "made and removed" { "refused" } else { got }
  "\{got}\{late}"
}

///|
async test "asked by the arm and asked by the set are one business" {
  let tries = Tries::new("chairs")
  for seed in tries.first..<(tries.first + tries.many) {
    let dice = Dice::new(seed, 17UL)
    let how_said = dice.roll(4)
    let all_said = how_said < 2
    let ones = Array::makei(1 + dice.roll(3), i => {
      let what = () => {
        match dice.roll(6) {
          0 => Add(1L + dice.roll(2).to_int64())
          1 => AddBy
          2 => Put(dice.roll(5).to_int64())
          3 => PutK
          4 => Go
          _ => Take
        }
      }
      let which_k = () => {
        match dice.roll(3) {
          0 => 0L
          1 => 1L
          _ => 3L
        }
      }
      let rule = match dice.roll(11) {
        8 | 9 => AtKey(which_k(), what(), dice.roll(2) == 0)
        10 => Make(which_k(), what())
        0 => NewChair(i.to_int64())
        1 => Limit(dice.roll(8).to_int64())
        2 => LimitBy
        _ => {
          let if_ = match dice.roll(5) {
            4 => SumBelow(1L + dice.roll(12).to_int64())
            0 => Below(1L + dice.roll(4).to_int64())
            1 => Free
            2 => BelowBy
            _ => BelowLimit
          }
          let do_ = what()
          let take = if !(if_ is SumBelow(_)) && dice.roll(4) == 0 {
            Some(1 + dice.roll(2))
          } else {
            None
          }
          let must = !(if_ is SumBelow(_)) && dice.roll(5) == 0
          Through(if_, do_, {
            take,
            must,
            old: dice.roll(5) == 0,
            falling: dice.roll(4) == 0,
          })
        }
      }
      {
        rule,
        place: if all_said {
          Some(i)
        } else if how_said == 2 && dice.roll(2) == 0 {
          Some(dice.roll(2))
        } else {
          None
        },
      }
    })
    // The order of the list says nothing.
    if dice.roll(2) == 0 {
      ones.rev_in_place()
    }
    let by = Array::makei(1 + dice.roll(2), _ => 1L + dice.roll(5).to_int64())
    let chairs = Array::makei(1 + dice.roll(3), i => {
      (1L + 2L * i.to_int64(), dice.roll(5).to_int64())
    })
    let limit = dice.roll(7).to_int64()
    let run = (on_set : Bool) => {
      tries.on(async fn(store) {
        (done_by(store, ones, on_set, by, chairs, limit), false)
      }).0
    }
    let (arm, set) = (run(false), run(true))
    ones.rev_in_place()
    let turned = run(true)
    ones.rev_in_place()
    let show = "\{seed} [\{ones.map(o => o.text()).join("; ")}] by \{@debug.to_string(by)} chairs \{@debug.to_string(chairs)} limit \{limit}"
    if arm != set {
      tries.differs(
        "\{show}\n  asked by the arm \{arm}\n  by the set       \{set}",
      )
    }
    if turned != set {
      tries.differs("\{show}\n  as listed \{set}\n  turned    \{turned}")
    }
    if all_said {
      let hand = by_hand(ones, by, chairs, limit)
      if set != hand {
        tries.differs("\{show}\n  got     \{set}\n  by hand \{hand}")
      }
    }
    let end = if set.contains("BROKEN") {
      tries.differs("\{show}\n  \{set}")
      "broken"
    } else if set is ("needs an order" | "refused") {
      set
    } else {
      "done"
    }
    tries.note("\{if all_said { "all said" } else { "not all said" }}: \{end}")
  }
  tries.ends([
    "all said: done", "all said: refused", "not all said: done", "not all said: needs an order",
  ])
}
